-- IA de leads Fase 2a / Tarefa 2, correcao 1 (revisao):
-- I1: sob a trava total de gasto da IA, a varredura nao avisa o n8n (o pegar devolveria [] a cada 5 s).
-- I2: o token de posse passa a ser conferido na resposta da IA (p ->> 'token', opcional). Resposta atrasada de uma
--     posse vencida fica registrada, mas nao mexe na posse atual; evento resposta_atrasada.
-- Funcoes recriadas a partir do corpo vivo; permissoes reafirmadas iguais as de antes.

-- 1. atend_registrar_mensagem: mudanca = conferencia do token de posse na resposta da IA
create or replace function public.atend_registrar_mensagem(p jsonb)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_at uuid := (p ->> 'atendimento_id')::uuid;
  v_linhas int;
  v_ia boolean := coalesce(p ->> 'direcao' = 'saida' and p ->> 'autor' = 'ia', false);
  v_token int := nullif(p ->> 'token', '')::int;
  v_tentativas int;
begin
  if not exists (select 1 from public.atend_atendimentos a where a.id = v_at) then
    raise exception 'atend_registrar_mensagem: atendimento inexistente' using errcode = '22023';
  end if;

  insert into public.atend_mensagens (atendimento_id, direcao, autor, tipo, texto, midia, wa_message_id, fontes)
    values (v_at, p ->> 'direcao', p ->> 'autor', coalesce(p ->> 'tipo', 'texto'), p ->> 'texto',
            p -> 'midia', nullif(p ->> 'wa_message_id', ''),
            case when v_ia and jsonb_typeof(p -> 'fontes') = 'array'
                 then array(select jsonb_array_elements_text(p -> 'fontes')::bigint) end)
    on conflict (wa_message_id) where wa_message_id is not null do nothing;
  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then
    return jsonb_build_object('inserida', false);
  end if;

  -- atendimento encerrado: a mensagem fica registrada, mas nao reabre nem renova a atividade
  update public.atend_atendimentos a set ultima_atividade_em = now()
    where a.id = v_at and a.status not in ('concluido', 'encerrado_auto');
  if found and p ->> 'direcao' = 'entrada' and p ->> 'autor' = 'lead' then
    update public.atend_atendimentos a set status = 'em_conversa' where a.id = v_at and a.status = 'novo';
    if found then
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at, 'status_alterado', 'sistema', jsonb_build_object('de', 'novo', 'para', 'em_conversa'));
    end if;
    -- agrupar: a IA responde agrupar_s depois da ultima mensagem; nunca encurta uma posse em andamento
    update public.atend_atendimentos a
      set responder_apos = greatest(a.responder_apos, now() + make_interval(secs => (public.atend_cfg()).agrupar_s))
      where a.id = v_at;
  end if;

  -- token de posse (opcional): resposta da IA com token diferente da tentativa atual e de uma posse ja vencida e
  -- retomada por outro worker. A mensagem fica (ja foi enviada), mas a posse atual nao e tocada.
  if v_ia and v_token is not null then
    select a.resposta_tentativas into v_tentativas from public.atend_atendimentos a where a.id = v_at for update;
    if v_token <> v_tentativas then
      perform public.atend_evento_unico(v_at, 'resposta_atrasada',
                                        jsonb_build_object('token', v_token, 'tentativa_atual', v_tentativas),
                                        interval '15 minutes');
      return jsonb_build_object('inserida', true);
    end if;
  end if;

  -- resposta da IA: a posse acabou. Se o lead escreveu depois do inicio da posse, essas mensagens ainda pedem
  -- resposta (ultima + agrupar_s); senao, nada a responder.
  if v_ia then
    update public.atend_atendimentos a
      set resposta_tentativas = 0,
          responder_apos = (select max(m.criado_em) + make_interval(secs => (public.atend_cfg()).agrupar_s)
                            from public.atend_mensagens m
                            where m.atendimento_id = a.id and m.direcao = 'entrada' and m.autor = 'lead'
                              and m.criado_em > a.resposta_pega_em)
      where a.id = v_at;
  end if;
  return jsonb_build_object('inserida', true);
end $function$;

revoke execute on function public.atend_registrar_mensagem(jsonb) from public, anon, authenticated;
grant execute on function public.atend_registrar_mensagem(jsonb) to service_role, n8n_atend;

-- 2. atend_varrer_prazos: corpo vivo, mudando so o passo 9 (sem aviso sob a trava total)
CREATE OR REPLACE FUNCTION public.atend_varrer_prazos()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_aberto boolean := public.atend_em_horario(v_cfg.horario_operacao, now());
  v_at public.atend_atendimentos;
  v_conv public.atend_convites;
  v_comp public.atend_comprovacoes;
  v_comp_id uuid;
  v_gestor text;
  n_conv int := 0;
  n_comp int := 0;
  n_ciclo int := 0;
  n_alerta int := 0;
  n_dist int := 0;
  n_enc int := 0;
  v_saida public.atend_saida;
  v_tem_saida boolean;
  v_r jsonb;
  v_motivo text;
  n_parada int := 0;
  n_volta int := 0;
begin
  -- 1. convites vencidos. Convite cuja linha de saida nao foi entregue (n8n fora) fecha sem ocorrencia (o corretor
  --    nunca o recebeu) e a linha velha falha sem alerta. Fora do horario: fecha sem ocorrencia e pausa ate a abertura.
  for v_at in
    select a.* from public.atend_atendimentos a
    where exists (select 1 from public.atend_convites c
                  where c.atendimento_id = a.id and c.respondido_em is null and c.vence_em < now())
    for update of a skip locked
  loop
    begin
      update public.atend_convites c
        set respondido_em = now(), resultado = 'expirou'
        where c.atendimento_id = v_at.id and c.respondido_em is null and c.vence_em < now()
        returning * into v_conv;
      continue when not found;

      select * into v_saida from public.atend_saida s
        where s.atendimento_id = v_at.id and s.template = 'convite_corretor' and s.parametros ->> 'convite_id' = v_conv.id::text
        order by s.id desc limit 1
        for update;
      v_tem_saida := found;

      if not v_tem_saida or v_saida.estado <> 'enviada' then
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'convite_nao_entregue', 'sistema',
                  jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id, 'ciclo', v_conv.ciclo));
        if v_tem_saida and v_saida.estado in ('pendente', 'enviando') then
          perform public.atend_saida_falhar(v_saida, 'convite_nao_entregue', false);
        end if;
      elsif v_aberto then
        insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                              status, fila_prioritaria)
          values (v_at.id, v_conv.corretor_id, 'nao_aceitou', now(), v_cfg.prazo_aceite_s, null, 'registrada', v_at.ciclo > 1);
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'convite_expirado', 'sistema',
                  jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id, 'ciclo', v_conv.ciclo));
      else
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'fora_do_horario', 'sistema',
                  jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id, 'ciclo', v_conv.ciclo));
      end if;

      if v_at.corretor_id is null and v_at.status in ('distribuindo', 'prioritario') then
        if v_aberto then
          perform public.atend_convidar_proximo(v_at.id);
        else
          -- pausa: status e ciclo ficam; o passo 4b retoma na abertura
          update public.atend_atendimentos a
            set distribuir_em = public.atend_proxima_abertura(now()), proximo_ciclo_em = null
            where a.id = v_at.id;
        end if;
      end if;
      n_conv := n_conv + 1;
    exception when others then
      perform public.atend_evento_unico(v_at.id, 'erro_varredura', jsonb_build_object('passo', 1, 'sqlstate', sqlstate),
                                        interval '15 minutes');
    end;
  end loop;

  -- passos 2 a 4 criam convites ou ocorrencias: so no horario de operacao
  if v_aberto then
    -- 2. comprovacoes vencidas e ainda nao tratadas
    for v_comp in
      select p.* from public.atend_comprovacoes p
        join public.atend_atendimentos a on a.id = p.atendimento_id
      where p.decisao is null and p.decidido_em is null and p.vence_em < now()
        and not (p.recebida_em is not null
                 and exists (select 1 from public.atend_eventos e
                             where e.atendimento_id = p.atendimento_id and e.tipo = 'comprovacao_em_revisao'
                               and e.dados ->> 'comprovacao_id' = p.id::text))
      for update of a skip locked
    loop
      v_comp_id := v_comp.id;
      begin
        -- com o atendimento travado, rele e trava a comprovacao: uma imagem pode ter chegado depois do snapshot
        select * into v_comp from public.atend_comprovacoes c where c.id = v_comp_id for update;
        continue when v_comp.decisao is not null or v_comp.decidido_em is not null or v_comp.vence_em >= now()
          or (v_comp.recebida_em is not null
              and exists (select 1 from public.atend_eventos e
                          where e.atendimento_id = v_comp.atendimento_id and e.tipo = 'comprovacao_em_revisao'
                            and e.dados ->> 'comprovacao_id' = v_comp.id::text));
        select * into v_at from public.atend_atendimentos a where a.id = v_comp.atendimento_id;

        if v_at.corretor_id is distinct from v_comp.corretor_id or v_at.status not in ('aceito', 'cliente_respondeu') then
          -- o lead mudou de dono ou de estado: a comprovacao perdeu o efeito; encerra sem decisao e sem ocorrencia
          update public.atend_comprovacoes c set decidido_em = now() where c.id = v_comp.id;
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'comprovacao_sem_efeito', 'sistema', jsonb_build_object('comprovacao_id', v_comp.id));

        elsif v_comp.recebida_em is null then
          -- prazo vencido sem nenhuma imagem: fato, ocorrencia registrada e redistribuicao (spec 8.4 item 8)
          insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                                comprovacao_id, status)
            values (v_at.id, v_comp.corretor_id, 'nao_confirmou', now(), v_cfg.prazo_comprovacao_s, null, v_comp.id, 'registrada');
          update public.atend_comprovacoes c set decidido_em = now() where c.id = v_comp.id;
          update public.atend_atendimentos a
            set contato_anterior_corretor_id = a.corretor_id, corretor_id = null, status = 'prioritario',
                prioritario = true, proximo_ciclo_em = null
            where a.id = v_at.id;
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'prioritario'));
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'redistribuido', 'sistema',
                    jsonb_build_object('comprovacao_id', v_comp.id, 'corretor_anterior_id', v_comp.corretor_id,
                                       'motivo', 'nao_confirmou'));
          foreach v_gestor in array v_cfg.gestores_whatsapp loop
            insert into public.atend_saida (atendimento_id, destino, template, parametros)
              values (v_at.id, v_gestor, 'alerta_gestor',
                      jsonb_build_object('tipo', 'nao_confirmou', 'corretor_id', v_comp.corretor_id));
          end loop;
          perform public.atend_convidar_proximo(v_at.id);

        else
          -- chegou imagem julgada invalida/duvidosa: o lead fica com o corretor e vai para a revisao (spec 8.4 item 9)
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'comprovacao_em_revisao', 'sistema',
                    jsonb_build_object('comprovacao_id', v_comp.id, 'resultado_auto', v_comp.resultado_auto));
        end if;
        n_comp := n_comp + 1;
      exception when others then
        perform public.atend_evento_unico((select c.atendimento_id from public.atend_comprovacoes c where c.id = v_comp_id),
                                          'erro_varredura',
                                          jsonb_build_object('passo', 2, 'comprovacao_id', v_comp_id, 'sqlstate', sqlstate),
                                          interval '15 minutes');
      end;
    end loop;

    -- 3. prioritarios com a pausa vencida: novo ciclo, ou so o alerta repetido depois do ultimo ciclo
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status = 'prioritario' and a.corretor_id is null and a.proximo_ciclo_em <= now()
        and not exists (select 1 from public.atend_convites c where c.atendimento_id = a.id and c.respondido_em is null)
      for update of a skip locked
    loop
      begin
        if v_at.ciclo < v_cfg.max_ciclos then
          update public.atend_atendimentos a
            set ciclo = a.ciclo + 1, status = 'distribuindo', proximo_ciclo_em = null
            where a.id = v_at.id;
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', 'prioritario', 'para', 'distribuindo'));
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'ciclo_reiniciado', 'sistema', jsonb_build_object('ciclo', v_at.ciclo + 1));
          perform public.atend_convidar_proximo(v_at.id);
          n_ciclo := n_ciclo + 1;
        elsif v_at.ultimo_alerta_em is null
              or v_at.ultimo_alerta_em < now() - make_interval(secs => v_cfg.alerta_repetido_s) then
          update public.atend_atendimentos a set ultimo_alerta_em = now() where a.id = v_at.id;
          foreach v_gestor in array v_cfg.gestores_whatsapp loop
            insert into public.atend_saida (atendimento_id, destino, template, parametros)
              values (v_at.id, v_gestor, 'alerta_gestor', jsonb_build_object('tipo', 'sem_aceite_repetido', 'ciclo', v_at.ciclo));
          end loop;
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'alerta_repetido', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
          n_alerta := n_alerta + 1;
        end if;
      exception when others then
        perform public.atend_evento_unico(v_at.id, 'erro_varredura', jsonb_build_object('passo', 3, 'sqlstate', sqlstate),
                                          interval '15 minutes');
      end;
    end loop;

    -- 4b. retomada: distribuicao pausada fora do horario ou a espera de um corretor ocupado (sem dono, sem convite
    --     aberto, sem pausa de ciclo), mais antigo primeiro. Quem segue a espera nao gera evento nem contagem.
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status in ('distribuindo', 'prioritario') and a.corretor_id is null
        and a.proximo_ciclo_em is null and a.distribuir_em <= now()
        and not exists (select 1 from public.atend_convites c where c.atendimento_id = a.id and c.respondido_em is null)
      order by a.distribuir_em, a.entrada_em
      for update of a skip locked
    loop
      begin
        v_r := public.atend_convidar_proximo(v_at.id);
        if not (v_r ? 'aguardando_corretor') then
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'distribuicao_retomada', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
          n_dist := n_dist + 1;
        end if;
      exception when others then
        perform public.atend_evento_unico(v_at.id, 'erro_varredura', jsonb_build_object('passo', '4b', 'sqlstate', sqlstate),
                                          interval '15 minutes');
      end;
    end loop;

    -- 4. distribuicao agendada vencida (inclui o formulario sem resposta), mais antigo primeiro
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status in ('novo', 'em_conversa') and a.distribuir_em <= now()
      order by a.distribuir_em, a.entrada_em
      for update of a skip locked
    loop
      begin
        if v_at.origem = 'form' and not exists (select 1 from public.atend_mensagens m
                                                where m.atendimento_id = v_at.id and m.autor = 'lead' and m.direcao = 'entrada') then
          insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
            values (v_at.id, 'distribuicao_pedida', 'sistema', jsonb_build_object('motivo', 'form_sem_resposta'));
        end if;
        perform public.atend_iniciar_distribuicao(v_at.id);
        n_dist := n_dist + 1;
      exception when others then
        perform public.atend_evento_unico(v_at.id, 'erro_varredura', jsonb_build_object('passo', 4, 'sqlstate', sqlstate),
                                          interval '15 minutes');
      end;
    end loop;
  end if;

  -- 5. lead parado sem distribuicao agendada (agenda; o passo 4 inicia):
  --    silencio: o lead parou de responder depois da ultima mensagem da IA;
  --    ia_sem_resposta: a ultima mensagem e do lead, sem resposta da IA depois, ha mais de silencio_lead_s;
  --    sem_mensagem: nenhuma mensagem do lead desde a entrada, ha mais de silencio_lead_s.
  for v_at in
    select a.* from public.atend_atendimentos a
    where a.status in ('novo', 'em_conversa') and a.distribuir_em is null
      and ((exists (select 1 from public.atend_mensagens m
                    where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada')
            and not exists (select 1 from public.atend_mensagens m
                            where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada'
                              and m.criado_em >= now() - make_interval(secs => v_cfg.silencio_lead_s)))
           or (not exists (select 1 from public.atend_mensagens m
                           where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada')
               and a.entrada_em < now() - make_interval(secs => v_cfg.silencio_lead_s)))
    for update of a skip locked
  loop
    begin
      if not exists (select 1 from public.atend_mensagens m
                     where m.atendimento_id = v_at.id and m.autor = 'lead' and m.direcao = 'entrada') then
        v_motivo := 'sem_mensagem';
      elsif exists (select 1 from public.atend_mensagens i
                    where i.atendimento_id = v_at.id and i.autor = 'ia'
                      and not exists (select 1 from public.atend_mensagens m
                                      where m.atendimento_id = v_at.id and m.autor = 'lead' and m.direcao = 'entrada'
                                        and m.criado_em > i.criado_em)) then
        v_motivo := 'silencio';
      else
        v_motivo := 'ia_sem_resposta';
      end if;
      perform public.atend_pedir_distribuicao(v_at.id, v_motivo);
    exception when others then
      perform public.atend_evento_unico(v_at.id, 'erro_varredura', jsonb_build_object('passo', 5, 'sqlstate', sqlstate),
                                        interval '15 minutes');
    end;
  end loop;

  -- 6. encerramento automatico por falta de atividade
  for v_at in
    select a.* from public.atend_atendimentos a
    where a.status not in ('concluido', 'encerrado_auto')
      and coalesce(a.ultima_atividade_em, a.entrada_em) < now() - make_interval(days => v_cfg.fechamento_auto_dias)
    for update of a skip locked
  loop
    begin
      update public.atend_convites c
        set respondido_em = now(), resultado = 'expirou'
        where c.atendimento_id = v_at.id and c.respondido_em is null;
      update public.atend_atendimentos a set status = 'encerrado_auto', proximo_ciclo_em = null where a.id = v_at.id;
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'encerrado_auto'));
      n_enc := n_enc + 1;
    exception when others then
      perform public.atend_evento_unico(v_at.id, 'erro_varredura', jsonb_build_object('passo', 6, 'sqlstate', sqlstate),
                                        interval '15 minutes');
    end;
  end loop;

  -- 8. saida parada: pendente/enviando criada ha mais de saida_parada_s ganha o evento saida_parada (uma vez por linha,
  --    com o estado no momento da deteccao).
  for v_saida in
    select s.* from public.atend_saida s
    where s.estado in ('pendente', 'enviando') and s.criado_em < now() - make_interval(secs => v_cfg.saida_parada_s)
      and not exists (select 1 from public.atend_eventos e
                      where e.tipo = 'saida_parada' and e.dados ->> 'saida_id' = s.id::text)
    for update of s skip locked
  loop
    begin
      -- rele a trilha com a linha travada: outra varredura pode ter gravado o evento depois do snapshot
      continue when exists (select 1 from public.atend_eventos e
                            where e.tipo = 'saida_parada' and e.dados ->> 'saida_id' = v_saida.id::text);
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_saida.atendimento_id, 'saida_parada', 'sistema',
                jsonb_build_object('saida_id', v_saida.id, 'template', v_saida.template, 'estado', v_saida.estado));
      n_parada := n_parada + 1;
    exception when others then
      perform public.atend_evento_unico(v_saida.atendimento_id, 'erro_varredura',
                                        jsonb_build_object('passo', 8, 'saida_id', v_saida.id, 'sqlstate', sqlstate),
                                        interval '15 minutes');
    end;
  end loop;

  --    convite cujo convite ja nao esta aberto: nunca sai; encerra como falhou, sem alerta (F10).
  for v_saida in
    select s.* from public.atend_saida s
    where s.estado in ('pendente', 'enviando') and s.template = 'convite_corretor' and s.parametros ? 'convite_id'
      and not exists (select 1 from public.atend_convites c
                      where c.atendimento_id = s.atendimento_id and c.id::text = s.parametros ->> 'convite_id'
                        and c.respondido_em is null)
    for update of s skip locked
  loop
    begin
      update public.atend_saida s set estado = 'falhou', erro = 'convite_encerrado', enviado_em = null where s.id = v_saida.id;
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_saida.atendimento_id, 'saida_obsoleta', 'sistema',
                jsonb_build_object('saida_id', v_saida.id, 'convite_id', v_saida.parametros ->> 'convite_id'));
    exception when others then
      perform public.atend_evento_unico(v_saida.atendimento_id, 'erro_varredura',
                                        jsonb_build_object('passo', 8, 'saida_id', v_saida.id, 'sqlstate', sqlstate),
                                        interval '15 minutes');
    end;
  end loop;

  --    enviando ha mais de 1 min sem retorno do n8n. Mensagem ao lead (qualquer template que nao seja interno) nunca
  --    volta a fila: falhou com alerta ao gestor (o lead nao recebe duplicada). Interno (convite_corretor,
  --    aviso_corretor, alerta_gestor): na 3a tentativa falhou (alerta_gestor nao gera outro alerta); antes, pendente.
  for v_saida in
    select s.* from public.atend_saida s
    where s.estado = 'enviando' and coalesce(s.enviado_em, s.criado_em) < now() - interval '1 minute'
    for update of s skip locked
  loop
    begin
      if coalesce(v_saida.template, '') not in ('convite_corretor', 'aviso_corretor', 'alerta_gestor') then
        perform public.atend_saida_falhar(v_saida, 'sem_retorno_do_n8n');
      elsif v_saida.tentativas >= 3 then
        perform public.atend_saida_falhar(v_saida, 'sem_retorno_do_n8n');
      else
        update public.atend_saida s set estado = 'pendente', enviado_em = null where s.id = v_saida.id;
        n_volta := n_volta + 1;
      end if;
    exception when others then
      perform public.atend_evento_unico(v_saida.atendimento_id, 'erro_varredura',
                                        jsonb_build_object('passo', 8, 'saida_id', v_saida.id, 'sqlstate', sqlstate),
                                        interval '15 minutes');
    end;
  end loop;

  if n_parada > 0 or n_volta > 0 then
    perform public.atend_enviar_aviso_n8n();
  end if;

  -- 9. conversa com resposta vencida (agrupar ou posse) e IA nao pausada: um aviso ao n8n por rodada
  --    (se o passo 8 ja avisou nesta rodada, nao repete). Sob a trava total de gasto da IA (respostas da IA nas
  --    ultimas 24 h >= ia_max_respostas_dia) nao avisa: o pegar devolveria [] e o aviso so geraria trafego.
  begin
    if not (n_parada > 0 or n_volta > 0)
       and exists (select 1 from public.atend_atendimentos a
                   where a.responder_apos <= now() and not a.ia_pausada
                     and a.status in ('novo', 'em_conversa', 'distribuindo', 'prioritario', 'aceito', 'comprovado',
                                      'cliente_respondeu'))
       and (select count(*) from public.atend_mensagens m
            where m.direcao = 'saida' and m.autor = 'ia' and m.criado_em > now() - interval '24 hours')
           < v_cfg.ia_max_respostas_dia then
      perform public.atend_enviar_aviso_n8n();
    end if;
  exception when others then
    perform public.atend_evento_unico(null, 'erro_varredura', jsonb_build_object('passo', 9, 'sqlstate', sqlstate),
                                      interval '15 minutes');
  end;

  return jsonb_build_object('convites_expirados', n_conv, 'comprovacoes_vencidas', n_comp, 'ciclos_reiniciados', n_ciclo,
                            'alertas', n_alerta, 'distribuicoes_iniciadas', n_dist, 'encerrados', n_enc,
                            'saidas_paradas', n_parada);
end $function$;

revoke execute on function public.atend_varrer_prazos() from public, anon, authenticated;
grant execute on function public.atend_varrer_prazos() to service_role;
