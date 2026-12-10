-- IA de leads Fase 2a / Tarefa 1: menos ruido de eventos.
-- Registrar mudanca, nao tick: erro_varredura repetido vira um evento por janela de 15 min (por atendimento e passo),
-- e aguardando_corretor so e gravado na transicao (primeira vez desde a ultima mudanca de status do atendimento).

create index if not exists atend_eventos_tipo_idx on public.atend_eventos (tipo, criado_em);

-- insere o evento so se nao houver outro igual (mesmo atendimento, tipo e dados->>'passo') dentro da janela;
-- devolve se inseriu
create or replace function public.atend_evento_unico(p_atendimento uuid, p_tipo text, p_dados jsonb, p_janela interval)
returns boolean
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from public.atend_eventos e
             where e.atendimento_id is not distinct from p_atendimento and e.tipo = p_tipo
               and e.dados ->> 'passo' is not distinct from p_dados ->> 'passo'
               and e.criado_em > now() - p_janela) then
    return false;
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (p_atendimento, p_tipo, 'sistema', p_dados);
  return true;
end $$;

revoke execute on function public.atend_evento_unico(uuid, text, jsonb, interval) from public, anon, authenticated;
grant execute on function public.atend_evento_unico(uuid, text, jsonb, interval) to service_role;

-- atend_convidar_proximo: unica mudanca = o ramo aguardando_corretor passa a gravar o evento, so na transicao
create or replace function public.atend_convidar_proximo(p_atendimento uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_at public.atend_atendimentos;
  v_ultimo uuid;
  v_ordem_ultimo int;
  v_c public.atend_corretores;
  v_ant text;
  v_conv public.atend_convites;
  v_gestor text;
  v_interesse jsonb;
begin
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found then
    raise exception 'atend_convidar_proximo: atendimento inexistente' using errcode = '22023';
  end if;

  -- convite ja aberto neste atendimento: devolve o mesmo (idempotente)
  select * into v_conv from public.atend_convites c where c.atendimento_id = p_atendimento and c.respondido_em is null;
  if found then
    return jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id);
  end if;

  -- M2: fora do horario de operacao nao convida nem alerta; o passo 4b da varredura retoma na abertura
  if not public.atend_em_horario(v_cfg.horario_operacao, now()) then
    update public.atend_atendimentos a
      set distribuir_em = public.atend_proxima_abertura(now()), proximo_ciclo_em = null
      where a.id = p_atendimento;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (p_atendimento, 'distribuicao_pausada', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
    return jsonb_build_object('fora_do_horario', true);
  end if;

  -- a roleta e uma so: serializa quem escolhe o proximo
  select r.ultimo_corretor_id into v_ultimo from public.atend_roleta r for update;
  select c.ordem into v_ordem_ultimo from public.atend_corretores c where c.id = v_ultimo;

  -- F6: o ponteiro e a linha (ordem, id); ordem igual nao prende o rodizio no mesmo corretor. Ponteiro nulo = ordem natural.
  select c.* into v_c from public.atend_corretores c
    where c.ativo
      and public.atend_em_horario(c.disponibilidade, now())
      and not exists (select 1 from public.atend_convites v where v.corretor_id = c.id and v.respondido_em is null)
      and not exists (select 1 from public.atend_comprovacoes p
                      where p.corretor_id = c.id and p.recebida_em is null and p.vence_em > now())
      and not exists (select 1 from public.atend_convites v
                      where v.atendimento_id = p_atendimento and v.ciclo = v_at.ciclo and v.corretor_id = c.id)
    order by (c.ordem, c.id) <= (v_ordem_ultimo, v_ultimo), c.ordem, c.id
    limit 1;

  if found then
    insert into public.atend_convites (atendimento_id, corretor_id, ciclo, enviado_em, vence_em)
      values (p_atendimento, v_c.id, v_at.ciclo, now(), now() + make_interval(secs => v_cfg.prazo_aceite_s))
      returning * into v_conv;
    update public.atend_roleta set ultimo_corretor_id = v_c.id, atualizado_em = now();

    if v_at.contato_anterior_corretor_id is not null then
      select a.nome into v_ant from public.atend_corretores a where a.id = v_at.contato_anterior_corretor_id;
    end if;
    -- F7: so chaves de qualificacao, valores escalares em texto curto (80); nada de nome/telefone antes do aceite
    select jsonb_object_agg(e.key, left(e.value #>> '{}', 80)) into v_interesse
      from jsonb_each(case when jsonb_typeof(v_at.interesse) = 'object' then v_at.interesse else '{}'::jsonb end) e
      where e.key in ('imovel', 'tipo', 'empreendimento', 'regiao', 'dormitorios', 'faixa', 'objetivo', 'prazo')
        and jsonb_typeof(e.value) in ('string', 'number', 'boolean');
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (p_atendimento, v_c.whatsapp_e164, 'convite_corretor',
              jsonb_build_object(
                'convite_id', v_conv.id,
                'interesse', v_interesse,
                'origem', v_at.origem,
                'prazo_s', v_cfg.prazo_aceite_s,
                'botoes', jsonb_build_array(
                  jsonb_build_object('texto', 'ACEITAR LEAD', 'payload', 'aceitar:' || v_conv.id),
                  jsonb_build_object('texto', 'RECUSAR', 'payload', 'recusar:' || v_conv.id))
              ) || case when v_ant is not null then jsonb_build_object('contato_anterior', v_ant) else '{}'::jsonb end);
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (p_atendimento, 'convite_enviado', 'sistema',
              jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_c.id, 'ciclo', v_at.ciclo));
    return jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_c.id);
  end if;

  -- F2: ninguem livre, mas ha quem so esta ocupado (convite ou comprovacao aberta) e ainda nao foi chamado neste ciclo.
  -- Nao e ciclo esgotado: sem prioritario, sem alerta e sem pausa; o passo 4b tenta de novo a cada varredura.
  if exists (select 1 from public.atend_corretores c
             where c.ativo
               and public.atend_em_horario(c.disponibilidade, now())
               and not exists (select 1 from public.atend_convites v
                               where v.atendimento_id = p_atendimento and v.ciclo = v_at.ciclo and v.corretor_id = c.id)
               and (exists (select 1 from public.atend_convites v where v.corretor_id = c.id and v.respondido_em is null)
                    or exists (select 1 from public.atend_comprovacoes p
                               where p.corretor_id = c.id and p.recebida_em is null and p.vence_em > now()))) then
    update public.atend_atendimentos a
      set distribuir_em = case when a.distribuir_em is null or a.distribuir_em > now() then now() else a.distribuir_em end,
          proximo_ciclo_em = null
      where a.id = p_atendimento;
    -- evento so na transicao: primeira espera desde a ultima mudanca de status deste atendimento
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      select p_atendimento, 'aguardando_corretor', 'sistema', jsonb_build_object('ciclo', v_at.ciclo)
      where not exists (select 1 from public.atend_eventos e
                        where e.atendimento_id = p_atendimento and e.tipo = 'aguardando_corretor'
                          and e.id > coalesce((select max(s.id) from public.atend_eventos s
                                               where s.atendimento_id = p_atendimento and s.tipo = 'status_alterado'), 0));
    return jsonb_build_object('aguardando_corretor', true);
  end if;

  -- ninguem elegivel (ou todos ja convidados neste ciclo): prioritario, pausa e alerta
  update public.atend_atendimentos a
    set status = 'prioritario', prioritario = true,
        proximo_ciclo_em = now() + make_interval(secs => v_cfg.pausa_ciclo_s),
        ultimo_alerta_em = now()
    where a.id = p_atendimento;
  if v_at.status <> 'prioritario' then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (p_atendimento, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'prioritario'));
  end if;
  foreach v_gestor in array v_cfg.gestores_whatsapp loop
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (p_atendimento, v_gestor, 'alerta_gestor',
              jsonb_build_object('tipo', 'ciclo_sem_aceite', 'ciclo', v_at.ciclo));
  end loop;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (p_atendimento, 'ciclo_sem_aceite', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
  return jsonb_build_object('sem_elegivel', true);
end $function$;

-- atend_varrer_prazos: corpo vivo, mudando so os inserts de erro_varredura (agora via atend_evento_unico, janela de 15 min)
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

  return jsonb_build_object('convites_expirados', n_conv, 'comprovacoes_vencidas', n_comp, 'ciclos_reiniciados', n_ciclo,
                            'alertas', n_alerta, 'distribuicoes_iniciadas', n_dist, 'encerrados', n_enc,
                            'saidas_paradas', n_parada);
end $function$;
