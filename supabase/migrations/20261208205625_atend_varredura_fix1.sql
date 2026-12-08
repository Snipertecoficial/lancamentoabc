-- Distribuicao de leads / Tarefa 6, correcao 1:
-- 1. passo 2 rele a comprovacao sob trava (atendimento -> comprovacao) e pula a que deixou de se qualificar;
-- 2. convite vencido fora do horario so pausa a distribuicao (mantem status e ciclo); na abertura o passo 4b retoma
--    pelo atend_convidar_proximo no mesmo ciclo (quem ja foi chamado no ciclo segue fora, regra normal da roleta);
-- 3. atend_registrar_comprovacao ignora comprovacao encerrada pela varredura (decidido_em sem decisao).
-- Travas: sempre o atendimento primeiro. Eventos e saida levam so ids e enums.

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

  return jsonb_build_object('convites_expirados', n_conv, 'comprovacoes_vencidas', n_comp, 'ciclos_reiniciados', n_ciclo,
                            'alertas', n_alerta, 'distribuicoes_iniciadas', n_dist, 'encerrados', n_enc);
end $$;

-- Tarefa 5 (correcao 1) com um ajuste: a comprovacao aberta exige tambem decidido_em nulo, para que uma
-- comprovacao encerrada pela varredura nao esconda outra, mais antiga, ainda em revisao.
create or replace function public.atend_registrar_comprovacao(p_telefone_corretor text, p_arquivo text, p_descricao jsonb)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_cor uuid;
  v_comp public.atend_comprovacoes;
  v_at public.atend_atendimentos;
  v_lead public.leads;
  v_print_ok boolean;
  v_print_nao boolean;
  v_rest_ok boolean;
  v_first text;
  v_nv text;
  v_dig text;
  v_ldig text;
  v_nome_ok boolean;
  v_num_ok boolean;
  v_res text;
  v_desc jsonb;
begin
  if p_arquivo is null or btrim(p_arquivo) = '' or p_arquivo ~* '^[a-z][a-z0-9+.-]*://' then
    raise exception 'atend_registrar_comprovacao: arquivo deve ser caminho de storage' using errcode = '22023';
  end if;
  if p_descricao is null or jsonb_typeof(p_descricao) <> 'object' then
    raise exception 'atend_registrar_comprovacao: descricao deve ser objeto' using errcode = '22023';
  end if;

  select c.id into v_cor from public.atend_corretores c where c.whatsapp_e164 = btrim(p_telefone_corretor);
  if v_cor is null then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;
  select * into v_comp from public.atend_comprovacoes c
    where c.corretor_id = v_cor and c.decisao is null and c.decidido_em is null order by c.pedida_em desc limit 1;
  if not found then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;

  -- travas na ordem das outras funcoes: atendimento primeiro
  select * into v_at from public.atend_atendimentos a where a.id = v_comp.atendimento_id for update;
  select * into v_comp from public.atend_comprovacoes c where c.id = v_comp.id for update;
  if v_comp.decisao is not null or v_comp.decidido_em is not null then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;
  -- so o dono atual, com o atendimento ainda em comprovacao (aceito ou cliente_respondeu)
  if v_at.corretor_id is distinct from v_cor or v_at.status not in ('aceito', 'cliente_respondeu') then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;
  -- prazo vale so para a PRIMEIRA imagem; depois de uma imagem no prazo, o reenvio segue aceito ate a decisao
  if v_comp.recebida_em is null and v_comp.vence_em < now() then
    return jsonb_build_object('sem_comprovacao_aberta', true, 'motivo', 'fora_do_prazo');
  end if;

  select * into v_lead from public.leads l where l.id = v_at.lead_id;
  v_print_ok := p_descricao -> 'e_print_whatsapp' = 'true'::jsonb;
  v_print_nao := p_descricao -> 'e_print_whatsapp' = 'false'::jsonb;
  v_rest_ok := p_descricao -> 'ultima_msg_enviada_pelo_dono' = 'true'::jsonb and p_descricao -> 'legivel' = 'true'::jsonb;

  v_first := split_part(btrim(public.atend_norm(v_lead.name)), ' ', 1);
  v_nv := btrim(public.atend_norm(p_descricao ->> 'nome_visivel'));
  v_nome_ok := v_first <> '' and v_nv <> '' and position(v_first in v_nv) > 0;
  v_dig := regexp_replace(coalesce(p_descricao ->> 'numero_visivel', ''), '\D', '', 'g');
  v_ldig := regexp_replace(coalesce(v_lead.phone_e164, ''), '\D', '', 'g');
  v_num_ok := length(v_dig) >= 4 and length(v_ldig) >= 4 and right(v_dig, 4) = right(v_ldig, 4);

  v_res := case
    when v_print_nao then 'invalido'
    when v_print_ok and v_rest_ok and (v_nome_ok or v_num_ok) then 'valido'
    else 'duvidoso' end;

  v_desc := jsonb_build_object(
    'e_print_whatsapp', p_descricao -> 'e_print_whatsapp',
    'nome_visivel', p_descricao -> 'nome_visivel',
    'numero_visivel', p_descricao -> 'numero_visivel',
    'ultima_msg_enviada_pelo_dono', p_descricao -> 'ultima_msg_enviada_pelo_dono',
    'legivel', p_descricao -> 'legivel');

  update public.atend_comprovacoes c
    set recebida_em = now(), storage_path = btrim(p_arquivo), descricao_ia = v_desc, resultado_auto = v_res
    where c.id = v_comp.id;

  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'comprovacao_recebida', 'sistema',
            jsonb_build_object('comprovacao_id', v_comp.id, 'resultado_auto', v_res));

  if v_res = 'invalido' then
    if not exists (select 1 from public.atend_ocorrencias o
                   where o.comprovacao_id = v_comp.id and o.tipo = 'comprovacao_invalida') then
      insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                            comprovacao_id, status)
        values (v_at.id, v_cor, 'comprovacao_invalida', now(), v_cfg.prazo_comprovacao_s,
                greatest(0, extract(epoch from now() - v_comp.pedida_em))::int, v_comp.id, 'pendente_revisao');
    end if;
  elsif v_res = 'valido' then
    update public.atend_ocorrencias o
      set status = 'descartada', revisado_em = now()
      where o.comprovacao_id = v_comp.id and o.tipo = 'comprovacao_invalida' and o.status = 'pendente_revisao';
    update public.atend_comprovacoes c set decisao = 'aprovada', decidido_em = now() where c.id = v_comp.id;
    -- comprovado_em sempre gravado; o status so avanca a partir de aceito
    update public.atend_atendimentos a
      set comprovado_em = coalesce(a.comprovado_em, now()),
          status = case when a.status = 'aceito' then 'comprovado' else a.status end,
          ultima_atividade_em = now()
      where a.id = v_at.id and a.corretor_id = v_cor and a.status in ('aceito', 'cliente_respondeu');
    if v_at.status = 'aceito' then
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', 'aceito', 'para', 'comprovado'));
    end if;
  end if;

  return jsonb_build_object('resultado_auto', v_res, 'atendimento_id', v_at.id);
end $$;

revoke execute on function public.atend_varrer_prazos() from public, anon, authenticated;
grant execute on function public.atend_varrer_prazos() to service_role;
revoke execute on function public.atend_registrar_comprovacao(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.atend_registrar_comprovacao(text, text, jsonb) to service_role;
