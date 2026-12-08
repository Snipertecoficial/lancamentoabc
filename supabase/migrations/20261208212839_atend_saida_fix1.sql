-- Distribuicao de leads / Tarefa 7, correcao 1:
-- 1. limite de tentativas: linha presa em 'enviando' (o n8n enviou e nao marcou) na 3a tentativa vira 'falhou' na
--    varredura, pelo mesmo caminho do atend_saida_marcar (atend_saida_falhar); o pegar nunca entrega linha com 3 ou
--    mais tentativas. Sem isso a mesma mensagem podia sair para sempre;
-- 2. saida_parada grava o estado no momento da deteccao (antes de a linha presa voltar a fila);
-- 3. indice parcial para o marcador saida_parada (uma vez por linha);
-- 4. leitura do Vault dentro do bloco de excecao do aviso: falha no Vault nunca aborta o insert da saida;
-- 5. comentario do gatilho corrigido (os alertas a varios gestores saem em inserts separados).
-- Passos 1-7/4b da varredura sem mudanca; so o passo 8 muda. Eventos so com ids e enums.

create index atend_eventos_saida_parada_idx on public.atend_eventos ((dados ->> 'saida_id')) where tipo = 'saida_parada';

comment on trigger atend_saida_avisar_n8n on public.atend_saida is
  'Um aviso sem conteudo ao n8n por comando de insert (um insert de varias linhas gera um so aviso; os alertas a varios gestores saem em inserts separados, um aviso por insert).';

create or replace function public.atend_enviar_aviso_n8n() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_url text;
  v_segredo text;
begin
  begin
    select s.decrypted_secret into v_url from vault.decrypted_secrets s where s.name = 'atend_n8n_url';
    select s.decrypted_secret into v_segredo from vault.decrypted_secrets s where s.name = 'atend_n8n_secret';
    if coalesce(btrim(v_url), '') = '' or coalesce(v_segredo, '') = '' then
      return;
    end if;
    perform net.http_post(
      url := btrim(v_url),
      body := '{"evento":"saida"}'::jsonb,
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-atend-secret', v_segredo));
  exception when others then
    -- a fila nao pode travar a operacao: a linha segue pendente e a varredura avisa de novo. So o codigo do erro.
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (null, 'aviso_n8n_falhou', 'sistema', jsonb_build_object('sqlstate', sqlstate));
  end;
end $$;

-- falha definitiva de uma linha de saida ja travada pelo chamador (marcar na 3a falha; varredura na 3a tentativa presa)
create function public.atend_saida_falhar(p_s public.atend_saida, p_erro text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_gestor text;
begin
  update public.atend_saida s set estado = 'falhou', erro = left(p_erro, 500), enviado_em = null where s.id = p_s.id;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (p_s.atendimento_id, 'saida_falhou', 'sistema',
            jsonb_build_object('saida_id', p_s.id, 'template', p_s.template, 'tentativas', p_s.tentativas));
  -- alerta_gestor que falha fica so no evento: outro alerta geraria alertas sem fim
  if p_s.template is distinct from 'alerta_gestor' then
    foreach v_gestor in array v_cfg.gestores_whatsapp loop
      insert into public.atend_saida (atendimento_id, destino, template, parametros)
        values (p_s.atendimento_id, v_gestor, 'alerta_gestor', jsonb_build_object('tipo', 'saida_falhou', 'saida_id', p_s.id));
    end loop;
  end if;
end $$;

-- o pegar nunca entrega linha com 3 tentativas ou mais
create or replace function public.atend_saida_pegar(p_limite int default 20) returns setof public.atend_saida
language sql security definer set search_path = ''
as $$
  with u as (
    update public.atend_saida s
      set estado = 'enviando', tentativas = s.tentativas + 1, enviado_em = now()
      where s.id = any (array(select p.id from public.atend_saida p
                              where p.estado = 'pendente' and p.tentativas < 3
                              order by p.criado_em, p.id
                              limit p_limite
                              for update skip locked))
      returning s.*
  )
  select * from u order by u.criado_em, u.id;
$$;

create or replace function public.atend_saida_marcar(p_id bigint, p_ok boolean, p_erro text, p_wa_message_id text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_s public.atend_saida;
begin
  if p_ok is null then
    raise exception 'atend_saida_marcar: p_ok obrigatorio' using errcode = '22023';
  end if;
  select * into v_s from public.atend_saida s where s.id = p_id for update;
  if not found then
    return;
  end if;

  if p_ok then
    if v_s.estado not in ('enviando', 'pendente') then
      return;
    end if;
    update public.atend_saida s set estado = 'enviada', enviado_em = now() where s.id = v_s.id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_s.atendimento_id, 'saida_enviada', 'sistema',
              jsonb_build_object('saida_id', v_s.id, 'wa_message_id', nullif(btrim(p_wa_message_id), '')));
    return;
  end if;

  if v_s.estado <> 'enviando' then
    return;
  end if;
  if v_s.tentativas < 3 then
    update public.atend_saida s set estado = 'pendente', erro = left(p_erro, 500), enviado_em = null where s.id = v_s.id;
    return;
  end if;
  perform public.atend_saida_falhar(v_s, p_erro);
end $$;

-- Tarefa 7 com o passo 8 corrigido; passos 1-7/4b sem mudanca.
create or replace function public.atend_varrer_prazos() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_aberto boolean := public.atend_em_horario(v_cfg.horario_operacao, now());
  v_at public.atend_atendimentos;
  v_conv public.atend_convites;
  v_comp public.atend_comprovacoes;
  v_gestor text;
  n_conv int := 0;
  n_comp int := 0;
  n_ciclo int := 0;
  n_alerta int := 0;
  n_dist int := 0;
  n_enc int := 0;
  v_saida public.atend_saida;
  n_parada int := 0;
  n_volta int := 0;
begin
  -- 1. convites vencidos (fora do horario: fecha sem ocorrencia e pausa ate a abertura)
  for v_at in
    select a.* from public.atend_atendimentos a
    where exists (select 1 from public.atend_convites c
                  where c.atendimento_id = a.id and c.respondido_em is null and c.vence_em < now())
    for update of a skip locked
  loop
    update public.atend_convites c
      set respondido_em = now(), resultado = 'expirou'
      where c.atendimento_id = v_at.id and c.respondido_em is null and c.vence_em < now()
      returning * into v_conv;
    continue when not found;
    n_conv := n_conv + 1;

    if v_aberto then
      insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                            status, fila_prioritaria)
        values (v_at.id, v_conv.corretor_id, 'nao_aceitou', now(), v_cfg.prazo_aceite_s, null, 'registrada', v_at.ciclo > 1);
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'convite_expirado', 'sistema',
                jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id, 'ciclo', v_conv.ciclo));
      if v_at.corretor_id is null and v_at.status in ('distribuindo', 'prioritario') then
        perform public.atend_convidar_proximo(v_at.id);
      end if;
    else
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'fora_do_horario', 'sistema',
                jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id, 'ciclo', v_conv.ciclo));
      if v_at.corretor_id is null and v_at.status in ('distribuindo', 'prioritario') then
        -- pausa: status e ciclo ficam; o passo 4b retoma na abertura
        update public.atend_atendimentos a
          set distribuir_em = public.atend_proxima_abertura(now()), proximo_ciclo_em = null
          where a.id = v_at.id;
      end if;
    end if;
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
      -- com o atendimento travado, rele e trava a comprovacao: uma imagem pode ter chegado depois do snapshot
      select * into v_comp from public.atend_comprovacoes c where c.id = v_comp.id for update;
      continue when v_comp.decisao is not null or v_comp.decidido_em is not null or v_comp.vence_em >= now()
        or (v_comp.recebida_em is not null
            and exists (select 1 from public.atend_eventos e
                        where e.atendimento_id = v_comp.atendimento_id and e.tipo = 'comprovacao_em_revisao'
                          and e.dados ->> 'comprovacao_id' = v_comp.id::text));
      select * into v_at from public.atend_atendimentos a where a.id = v_comp.atendimento_id;
      n_comp := n_comp + 1;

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
    end loop;

    -- 3. prioritarios com a pausa vencida: novo ciclo, ou so o alerta repetido depois do ultimo ciclo
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status = 'prioritario' and a.corretor_id is null and a.proximo_ciclo_em <= now()
        and not exists (select 1 from public.atend_convites c where c.atendimento_id = a.id and c.respondido_em is null)
      for update of a skip locked
    loop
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
    end loop;

    -- 4b. retomada na abertura: distribuicao pausada fora do horario (sem dono, sem convite aberto, sem pausa de ciclo)
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status in ('distribuindo', 'prioritario') and a.corretor_id is null
        and a.proximo_ciclo_em is null and a.distribuir_em <= now()
        and not exists (select 1 from public.atend_convites c where c.atendimento_id = a.id and c.respondido_em is null)
      for update of a skip locked
    loop
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'distribuicao_retomada', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
      perform public.atend_convidar_proximo(v_at.id);
      n_dist := n_dist + 1;
    end loop;

    -- 4. distribuicao agendada vencida (inclui o formulario sem resposta)
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status in ('novo', 'em_conversa') and a.distribuir_em <= now()
      for update of a skip locked
    loop
      if v_at.origem = 'form' and not exists (select 1 from public.atend_mensagens m
                                              where m.atendimento_id = v_at.id and m.autor = 'lead' and m.direcao = 'entrada') then
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'distribuicao_pedida', 'sistema', jsonb_build_object('motivo', 'form_sem_resposta'));
      end if;
      perform public.atend_iniciar_distribuicao(v_at.id);
      n_dist := n_dist + 1;
    end loop;
  end if;

  -- 5. silencio: o lead parou de responder depois da ultima mensagem da IA (agenda; o passo 4 inicia)
  for v_at in
    select a.* from public.atend_atendimentos a
    where a.status = 'em_conversa' and a.distribuir_em is null
      and exists (select 1 from public.atend_mensagens m
                  where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada')
      and not exists (select 1 from public.atend_mensagens m
                      where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada'
                        and m.criado_em >= now() - make_interval(secs => v_cfg.silencio_lead_s))
      and exists (select 1 from public.atend_mensagens i
                  where i.atendimento_id = a.id and i.autor = 'ia'
                    and not exists (select 1 from public.atend_mensagens m
                                    where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada'
                                      and m.criado_em > i.criado_em))
    for update of a skip locked
  loop
    perform public.atend_pedir_distribuicao(v_at.id, 'silencio');
  end loop;

  -- 6. encerramento automatico por falta de atividade
  for v_at in
    select a.* from public.atend_atendimentos a
    where a.status not in ('concluido', 'encerrado_auto')
      and coalesce(a.ultima_atividade_em, a.entrada_em) < now() - make_interval(days => v_cfg.fechamento_auto_dias)
    for update of a skip locked
  loop
    update public.atend_convites c
      set respondido_em = now(), resultado = 'expirou'
      where c.atendimento_id = v_at.id and c.respondido_em is null;
    update public.atend_atendimentos a set status = 'encerrado_auto', proximo_ciclo_em = null where a.id = v_at.id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'encerrado_auto'));
    n_enc := n_enc + 1;
  end loop;

  -- 8. saida parada: pendente/enviando criada ha mais de saida_parada_s ganha o evento saida_parada (uma vez por linha,
  --    com o estado no momento da deteccao). Depois, enviando ha mais de 1 min sem retorno do n8n: na 3a tentativa vira
  --    falhou pelo mesmo caminho do atend_saida_marcar (alerta_gestor nao gera outro alerta); antes disso volta a
  --    pendente. Se algo parou ou voltou a fila, o n8n recebe novo aviso.
  for v_saida in
    select s.* from public.atend_saida s
    where s.estado in ('pendente', 'enviando') and s.criado_em < now() - make_interval(secs => v_cfg.saida_parada_s)
      and not exists (select 1 from public.atend_eventos e
                      where e.tipo = 'saida_parada' and e.dados ->> 'saida_id' = s.id::text)
    for update of s skip locked
  loop
    -- rele a trilha com a linha travada: outra varredura pode ter gravado o evento depois do snapshot
    continue when exists (select 1 from public.atend_eventos e
                          where e.tipo = 'saida_parada' and e.dados ->> 'saida_id' = v_saida.id::text);
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_saida.atendimento_id, 'saida_parada', 'sistema',
              jsonb_build_object('saida_id', v_saida.id, 'template', v_saida.template, 'estado', v_saida.estado));
    n_parada := n_parada + 1;
  end loop;

  for v_saida in
    select s.* from public.atend_saida s
    where s.estado = 'enviando' and coalesce(s.enviado_em, s.criado_em) < now() - interval '1 minute'
    for update of s skip locked
  loop
    if v_saida.tentativas >= 3 then
      perform public.atend_saida_falhar(v_saida, 'sem_retorno_do_n8n');
    else
      update public.atend_saida s set estado = 'pendente', enviado_em = null where s.id = v_saida.id;
      n_volta := n_volta + 1;
    end if;
  end loop;

  if n_parada > 0 or n_volta > 0 then
    perform public.atend_enviar_aviso_n8n();
  end if;

  return jsonb_build_object('convites_expirados', n_conv, 'comprovacoes_vencidas', n_comp, 'ciclos_reiniciados', n_ciclo,
                            'alertas', n_alerta, 'distribuicoes_iniciadas', n_dist, 'encerrados', n_enc,
                            'saidas_paradas', n_parada);
end $$;

revoke execute on function public.atend_enviar_aviso_n8n() from public, anon, authenticated, service_role;
revoke execute on function public.atend_saida_falhar(public.atend_saida, text) from public, anon, authenticated, service_role;
revoke execute on function public.atend_saida_pegar(int) from public, anon, authenticated;
revoke execute on function public.atend_saida_marcar(bigint, boolean, text, text) from public, anon, authenticated;
grant execute on function public.atend_saida_pegar(int) to service_role;
grant execute on function public.atend_saida_marcar(bigint, boolean, text, text) to service_role;
revoke execute on function public.atend_varrer_prazos() from public, anon, authenticated;
grant execute on function public.atend_varrer_prazos() to service_role;
