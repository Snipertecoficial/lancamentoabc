-- Distribuicao de leads / revisao final da Fase 1 (rodada unica de correcoes).
-- Itens: F1 (convite so corre o prazo depois de entregue), F2 (ocupado nao e ciclo esgotado), F3 (validacao de horario
-- e varredura que nao aborta), F4 (lead parado sem dono), F5 (repeticao do aceite devolve a entrega), F6 (desempate do
-- rodizio), F7 (convite com lista branca e RLS so do dono), F8 (concluir exige comprovacao), F10 (saida com posse),
-- M1-M7. Toda funcao parte do corpo mais recente; travas sempre atendimento -> convite/comprovacao -> (saida) -> roleta.
-- Eventos, parametros de saida e avisos HTTP levam so ids e enums (nenhum nome, telefone ou texto livre).

-- ===================================================================================================================
-- F3. Validacao de horario: formato aceito por atend_em_horario; horario_operacao exige pelo menos uma janela.
-- ===================================================================================================================
create function public.atend_validar_horario(p jsonb, p_exige_janela boolean) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_dia text;
  v_faixas jsonb;
  f jsonb;
  n int := 0;
begin
  if p is null or jsonb_typeof(p) = 'null' then
    return;  -- nulo = sempre
  end if;
  if jsonb_typeof(p) <> 'object' then
    raise exception 'atend: horario invalido (esperado objeto por dia)' using errcode = '22023';
  end if;
  for v_dia, v_faixas in select e.key, e.value from jsonb_each(p) e loop
    if v_dia not in ('dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sab') or jsonb_typeof(v_faixas) <> 'array' then
      raise exception 'atend: horario invalido (dia ou faixas)' using errcode = '22023';
    end if;
    for f in select value from jsonb_array_elements(v_faixas) loop
      if jsonb_typeof(f) <> 'array' or jsonb_array_length(f) <> 2
         or jsonb_typeof(f -> 0) <> 'string' or jsonb_typeof(f -> 1) <> 'string' then
        raise exception 'atend: horario invalido (faixa deve ser ["HH:MM","HH:MM"])' using errcode = '22023';
      end if;
      if (f ->> 0) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or (f ->> 1) !~ '^(([01][0-9]|2[0-3]):[0-5][0-9]|24:00)$' then
        raise exception 'atend: horario invalido (hora fora do formato HH:MM)' using errcode = '22023';
      end if;
      if (f ->> 0)::time >= (f ->> 1)::time then
        raise exception 'atend: horario invalido (inicio deve ser antes do fim)' using errcode = '22023';
      end if;
      n := n + 1;
    end loop;
  end loop;
  if p_exige_janela and n = 0 then
    raise exception 'atend: horario de operacao sem nenhuma janela' using errcode = '22023';
  end if;
end $$;

create function public.atend_validar_horario_trg() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_table_name = 'atend_config' then
    perform public.atend_validar_horario(new.horario_operacao, true);
  else
    perform public.atend_validar_horario(new.disponibilidade, false);
  end if;
  return new;
end $$;

create trigger atend_config_validar_horario before insert or update of horario_operacao on public.atend_config
  for each row execute function public.atend_validar_horario_trg();
create trigger atend_corretores_validar_disponibilidade before insert or update of disponibilidade on public.atend_corretores
  for each row execute function public.atend_validar_horario_trg();

-- ===================================================================================================================
-- M6. Convite: respondido_em e resultado andam juntos (todos os caminhos ja gravam os dois).
-- ===================================================================================================================
alter table public.atend_convites
  add constraint atend_convites_resposta_check check ((respondido_em is null) = (resultado is null));

-- ===================================================================================================================
-- F7. Corretor so le o atendimento de que e dono (o convite segue visivel em atend_convites).
-- ===================================================================================================================
drop policy atend_atendimentos_select on public.atend_atendimentos;
create policy atend_atendimentos_select on public.atend_atendimentos for select to authenticated
  using ((select public.atend_is_gestor()) or corretor_id = (select public.atend_meu_corretor()));

-- ===================================================================================================================
-- F4 (motivos novos). Base: 20261208193401_atend_entrada.sql.
-- ===================================================================================================================
create or replace function public.atend_pedir_distribuicao(p_atendimento uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
  v_novo timestamptz;
begin
  if p_motivo is null or p_motivo not in ('pediu_humano', 'interesse_claro', 'silencio', 'form_sem_resposta',
                                          'ia_sem_resposta', 'sem_mensagem') then
    raise exception 'atend_pedir_distribuicao: motivo invalido' using errcode = '22023';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found then
    raise exception 'atend_pedir_distribuicao: atendimento inexistente' using errcode = '22023';
  end if;
  -- ja distribuindo/aceito/encerrado, ou prazo ja vencido: nao empurra o prazo
  if v_at.status not in ('novo', 'em_conversa') or (v_at.distribuir_em is not null and v_at.distribuir_em <= now()) then
    return jsonb_build_object('distribuir_em', v_at.distribuir_em);
  end if;
  v_novo := public.atend_proxima_abertura(now());
  update public.atend_atendimentos a
    set distribuir_em = v_novo, pediu_humano = a.pediu_humano or p_motivo = 'pediu_humano'
    where a.id = p_atendimento;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (p_atendimento, 'distribuicao_pedida', 'sistema', jsonb_build_object('motivo', p_motivo));
  return jsonb_build_object('distribuir_em', v_novo);
end $$;

-- ===================================================================================================================
-- Roleta: F2, F6, F7 (lista branca), M2, e convite_id nos parametros (liga a linha de saida ao convite, F1/F10).
-- Base: 20261208194747_atend_roleta.sql.
-- ===================================================================================================================
create or replace function public.atend_convidar_proximo(p_atendimento uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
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
end $$;

-- ===================================================================================================================
-- Resposta ao convite: F5 (repeticao do aceite pelo mesmo corretor devolve a mesma entrega) e M7 (prioritario = false).
-- Base: 20261208195758_atend_resposta_fix1.sql. Nome e telefone do lead so no retorno `entrega`.
-- ===================================================================================================================
create or replace function public.atend_responder_convite(
  p_convite uuid, p_telefone_corretor text, p_resposta text, p_wa_message_id text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_conv public.atend_convites;
  v_cor uuid;
  v_at public.atend_atendimentos;
  v_lead public.leads;
  v_comp uuid;
  v_resultado text;
begin
  if p_resposta is null or p_resposta not in ('aceitar', 'recusar') then
    raise exception 'atend_responder_convite: resposta deve ser aceitar ou recusar' using errcode = '22023';
  end if;

  select * into v_conv from public.atend_convites c where c.id = p_convite;
  if not found then
    return jsonb_build_object('resultado', 'nao_e_seu', 'atendimento_id', null);
  end if;

  select c.id into v_cor from public.atend_corretores c where c.whatsapp_e164 = btrim(p_telefone_corretor);
  if v_cor is null or v_cor <> v_conv.corretor_id then
    return jsonb_build_object('resultado', 'nao_e_seu', 'atendimento_id', v_conv.atendimento_id);
  end if;

  -- mesma ordem de travas da roleta: atendimento primeiro
  select * into v_at from public.atend_atendimentos a where a.id = v_conv.atendimento_id for update;
  select * into v_conv from public.atend_convites c where c.id = p_convite;

  -- convite encerrado pela varredura: o corretor chegou tarde, nao e repeticao
  if v_conv.respondido_em is not null and v_conv.resultado = 'expirou' then
    return jsonb_build_object('resultado', 'expirou', 'atendimento_id', v_at.id);
  end if;

  if v_conv.respondido_em is not null and v_conv.resultado = 'aceitou' and p_resposta = 'aceitar'
     and v_at.corretor_id = v_cor and v_at.status in ('aceito', 'comprovado', 'cliente_respondeu') then
    -- F5: o mesmo corretor repete o aceite (o n8n pode ter falhado depois do primeiro): devolve a mesma entrega
    v_resultado := 'ja_respondido';
  else
    -- webhook repetido: convite ja respondido ou mesmo id de mensagem ja processado
    if v_conv.respondido_em is not null
       or (p_wa_message_id is not null
           and exists (select 1 from public.atend_convites c where c.wa_message_id = p_wa_message_id)) then
      return jsonb_build_object('resultado', 'ja_respondido', 'atendimento_id', v_at.id);
    end if;

    -- atendimento que ja tem dono ou saiu da distribuicao: o convite perdeu o efeito
    if v_at.corretor_id is not null or v_at.status not in ('distribuindo', 'prioritario') then
      return jsonb_build_object('resultado', 'expirou', 'atendimento_id', v_at.id);
    end if;

    -- guarda atomica: so responde quem e o corretor do convite, ainda aberto e dentro do prazo
    update public.atend_convites c
      set respondido_em = now(),
          resultado = case p_resposta when 'aceitar' then 'aceitou' else 'recusou' end,
          wa_message_id = p_wa_message_id
      where c.id = p_convite and c.respondido_em is null and now() <= c.vence_em and c.corretor_id = v_cor
      returning * into v_conv;
    if not found then
      return jsonb_build_object('resultado', 'expirou', 'atendimento_id', v_at.id);
    end if;

    if p_resposta = 'recusar' then
      -- recusa: ocorrencia registrada (fato) e segue a roleta
      insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                            status, fila_prioritaria)
        values (v_at.id, v_cor, 'recusou', now(), v_cfg.prazo_aceite_s,
                greatest(0, extract(epoch from now() - v_conv.enviado_em))::int, 'registrada', v_at.ciclo > 1);
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'convite_recusado', 'corretor',
                jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_cor, 'ciclo', v_conv.ciclo));
      perform public.atend_convidar_proximo(v_at.id);
      return jsonb_build_object('resultado', 'recusado', 'atendimento_id', v_at.id);
    end if;

    update public.atend_atendimentos a
      set corretor_id = v_cor, status = 'aceito', aceito_em = now(), ultima_atividade_em = now(), proximo_ciclo_em = null,
          prioritario = false
      where a.id = v_at.id and a.corretor_id is null;
    insert into public.atend_comprovacoes (atendimento_id, corretor_id, pedida_em, vence_em)
      values (v_at.id, v_cor, now(), now() + make_interval(secs => v_cfg.prazo_comprovacao_s))
      returning id into v_comp;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'aceito'));
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'convite_aceito', 'corretor',
              jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_cor));
    v_resultado := 'aceito';
  end if;

  select * into v_lead from public.leads l where l.id = v_at.lead_id;
  return jsonb_build_object(
    'resultado', v_resultado,
    'atendimento_id', v_at.id,
    'entrega', jsonb_build_object(
      'nome', v_lead.name,
      'telefone_e164', v_lead.phone_e164,
      'link_wa', 'https://wa.me/' || regexp_replace(coalesce(v_lead.phone_e164, ''), '\D', '', 'g'),
      'resumo', v_at.resumo_ia,
      'interesse', v_at.interesse,
      'prazo_comprovacao_s', v_cfg.prazo_comprovacao_s));
end $$;

-- ===================================================================================================================
-- M3. Nome no print por palavra inteira. Base: 20261208205625_atend_varredura_fix1.sql (atend_registrar_comprovacao).
-- ===================================================================================================================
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

  -- M3: primeiro nome do lead como palavra inteira do nome visivel (sem acento/caixa): "Ana" nao casa com "Mariana"
  v_first := coalesce((array_remove(regexp_split_to_array(public.atend_norm(v_lead.name), '[^a-z0-9]+'), ''))[1], '');
  v_nome_ok := v_first <> ''
    and v_first = any (regexp_split_to_array(public.atend_norm(p_descricao ->> 'nome_visivel'), '[^a-z0-9]+'));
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

-- ===================================================================================================================
-- M1. Assumir fecha tambem as comprovacoes abertas (sem decisao, sem ocorrencia). Base: 20261208200710_atend_comprovacao.sql.
-- ===================================================================================================================
create or replace function public.atend_assumir(p_atendimento uuid, p_corretor uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_assumir: acesso negado' using errcode = '42501';
  end if;
  if not exists (select 1 from public.atend_corretores c where c.id = p_corretor and c.ativo) then
    raise exception 'atend_assumir: corretor inexistente ou inativo' using errcode = '22023';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found or v_at.status in ('concluido', 'encerrado_auto') then
    raise exception 'atend_assumir: atendimento inexistente ou encerrado' using errcode = '22023';
  end if;

  update public.atend_convites c
    set respondido_em = now(), resultado = 'expirou'
    where c.atendimento_id = v_at.id and c.respondido_em is null;
  -- comprovacao pedida ao dono anterior perde o efeito: nao pune nem redistribui o lead que o gestor atribuiu
  with f as (
    update public.atend_comprovacoes c set decidido_em = now()
      where c.atendimento_id = v_at.id and c.decisao is null and c.decidido_em is null
      returning c.id
  )
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    select v_at.id, 'comprovacao_sem_efeito', 'gestor', jsonb_build_object('comprovacao_id', f.id) from f;
  update public.atend_atendimentos a
    set corretor_id = p_corretor, status = 'aceito', aceito_em = now(), prioritario = false,
        proximo_ciclo_em = null, ultima_atividade_em = now()
    where a.id = v_at.id;
  if v_at.status <> 'aceito' then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'gestor', jsonb_build_object('de', v_at.status, 'para', 'aceito'));
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'atendimento_assumido', 'gestor', jsonb_build_object('corretor_id', p_corretor));
end $$;

-- ===================================================================================================================
-- F8. Corretor nao conclui com comprovacao pendente (gestor pode). Base: 20261208200710_atend_comprovacao.sql.
-- ===================================================================================================================
create or replace function public.atend_marcar(p_atendimento uuid, p_marco text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
  v_gestor boolean := public.atend_is_gestor();
  v_meu uuid := public.atend_meu_corretor();
begin
  if p_marco is null or p_marco not in ('cliente_respondeu', 'concluido') then
    raise exception 'atend_marcar: marco invalido' using errcode = '22023';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not v_gestor and (not found or v_at.corretor_id is null or v_at.corretor_id is distinct from v_meu) then
    raise exception 'atend_marcar: acesso negado' using errcode = '42501';
  end if;
  if not found or v_at.corretor_id is null or v_at.status = 'encerrado_auto' then
    raise exception 'atend_marcar: atendimento inexistente, sem dono ou encerrado' using errcode = '22023';
  end if;
  if p_marco = 'concluido' and not v_gestor and v_at.comprovado_em is null
     and exists (select 1 from public.atend_comprovacoes c
                 where c.atendimento_id = v_at.id and c.decisao is null and c.decidido_em is null) then
    raise exception 'atend_marcar: comprovacao pendente' using errcode = '22023';
  end if;

  if p_marco = 'cliente_respondeu' then
    update public.atend_atendimentos a
      set cliente_respondeu_em = coalesce(a.cliente_respondeu_em, now()),
          status = case when a.status in ('aceito', 'comprovado') then 'cliente_respondeu' else a.status end,
          ultima_atividade_em = now()
      where a.id = v_at.id;
  else
    update public.atend_atendimentos a
      set concluido_em = coalesce(a.concluido_em, now()), status = 'concluido', ultima_atividade_em = now()
      where a.id = v_at.id;
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'marco', case when v_gestor then 'gestor' else 'corretor' end, jsonb_build_object('marco', p_marco));
end $$;

-- ===================================================================================================================
-- Saida: F1a, F10, M4. Base: 20261208212839_atend_saida_fix1.sql.
-- ===================================================================================================================
-- falha definitiva de uma linha de saida ja travada pelo chamador. p_alertar = false: sem alerta ao gestor (convite
-- velho nao entregue). M4: sequencias de 8+ digitos (telefones) mascaradas antes do corte em 500.
drop function public.atend_saida_falhar(public.atend_saida, text);
create function public.atend_saida_falhar(p_s public.atend_saida, p_erro text, p_alertar boolean default true) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_gestor text;
begin
  update public.atend_saida s
    set estado = 'falhou', erro = left(regexp_replace(p_erro, '[0-9]{8,}', '********', 'g'), 500), enviado_em = null
    where s.id = p_s.id;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (p_s.atendimento_id, 'saida_falhou', 'sistema',
            jsonb_build_object('saida_id', p_s.id, 'template', p_s.template, 'tentativas', p_s.tentativas));
  -- alerta_gestor que falha fica so no evento: outro alerta geraria alertas sem fim
  if coalesce(p_alertar, true) and p_s.template is distinct from 'alerta_gestor' then
    foreach v_gestor in array v_cfg.gestores_whatsapp loop
      insert into public.atend_saida (atendimento_id, destino, template, parametros)
        values (p_s.atendimento_id, v_gestor, 'alerta_gestor', jsonb_build_object('tipo', 'saida_falhou', 'saida_id', p_s.id));
    end loop;
  end if;
end $$;

-- o pegar nunca entrega linha com 3 tentativas ou mais, nem convite cujo convite ja nao esta aberto (F10)
create or replace function public.atend_saida_pegar(p_limite int default 20) returns setof public.atend_saida
language sql security definer set search_path = ''
as $$
  with u as (
    update public.atend_saida s
      set estado = 'enviando', tentativas = s.tentativas + 1, enviado_em = now()
      where s.id = any (array(select p.id from public.atend_saida p
                              where p.estado = 'pendente' and p.tentativas < 3
                                and not (p.template = 'convite_corretor' and p.parametros ? 'convite_id'
                                         and not exists (select 1 from public.atend_convites c
                                                         where c.atendimento_id = p.atendimento_id
                                                           and c.id::text = p.parametros ->> 'convite_id'
                                                           and c.respondido_em is null))
                              order by p.criado_em, p.id
                              limit p_limite
                              for update skip locked))
      returning s.*
  )
  select * from u order by u.criado_em, u.id;
$$;

-- F10: marcar exige a tentativa devolvida pelo pegar (token de posse). So age em linha 'enviando' com aquele numero de
-- tentativas; qualquer outra chamada e no-op com evento saida_marcar_ignorado. F1a: entrega confirmada de um convite
-- ainda aberto reinicia o prazo do convite. Convite: trava o atendimento antes da linha (mesma ordem da varredura).
drop function public.atend_saida_marcar(bigint, boolean, text, text);
create function public.atend_saida_marcar(p_id bigint, p_tentativa int, p_ok boolean, p_erro text, p_wa_message_id text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_s public.atend_saida;
  v_at_id uuid;
  v_tpl text;
begin
  if p_ok is null or p_tentativa is null then
    raise exception 'atend_saida_marcar: p_ok e p_tentativa obrigatorios' using errcode = '22023';
  end if;
  select s.atendimento_id, s.template into v_at_id, v_tpl from public.atend_saida s where s.id = p_id;
  if v_tpl = 'convite_corretor' and v_at_id is not null then
    perform 1 from public.atend_atendimentos a where a.id = v_at_id for update;
  end if;
  select * into v_s from public.atend_saida s where s.id = p_id for update;
  if not found or v_s.estado <> 'enviando' or v_s.tentativas <> p_tentativa then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_s.atendimento_id, 'saida_marcar_ignorado', 'sistema',
              jsonb_build_object('saida_id', p_id, 'tentativa', p_tentativa, 'estado', v_s.estado));
    return;
  end if;

  if p_ok then
    update public.atend_saida s set estado = 'enviada', enviado_em = now() where s.id = v_s.id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_s.atendimento_id, 'saida_enviada', 'sistema',
              jsonb_build_object('saida_id', v_s.id, 'wa_message_id', nullif(btrim(p_wa_message_id), '')));
    if v_s.template = 'convite_corretor' then
      -- o prazo de aceite conta a partir da entrega, nao da criacao da linha
      update public.atend_convites c set vence_em = now() + make_interval(secs => v_cfg.prazo_aceite_s)
        where c.atendimento_id = v_s.atendimento_id and c.id::text = v_s.parametros ->> 'convite_id'
          and c.respondido_em is null;
    end if;
    return;
  end if;

  if v_s.tentativas < 3 then
    update public.atend_saida s
      set estado = 'pendente', erro = left(regexp_replace(p_erro, '[0-9]{8,}', '********', 'g'), 500), enviado_em = null
      where s.id = v_s.id;
    return;
  end if;
  perform public.atend_saida_falhar(v_s, p_erro);
end $$;

-- ===================================================================================================================
-- Varredura: F1b (passo 1), F2 (passos 4/4b), F3 (cada iteracao isolada), F4 (passo 5), F10 (passo 8).
-- Base: 20261208212839_atend_saida_fix1.sql. Um erro numa iteracao vira o evento erro_varredura (ids + sqlstate) e a
-- varredura segue. Os contadores so sobem no fim de uma iteracao bem-sucedida.
-- ===================================================================================================================
create or replace function public.atend_varrer_prazos() returns jsonb
language plpgsql security definer set search_path = ''
as $$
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
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'erro_varredura', 'sistema', jsonb_build_object('passo', 1, 'sqlstate', sqlstate));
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
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values ((select c.atendimento_id from public.atend_comprovacoes c where c.id = v_comp_id), 'erro_varredura', 'sistema',
                  jsonb_build_object('passo', 2, 'comprovacao_id', v_comp_id, 'sqlstate', sqlstate));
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
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'erro_varredura', 'sistema', jsonb_build_object('passo', 3, 'sqlstate', sqlstate));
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
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'erro_varredura', 'sistema', jsonb_build_object('passo', '4b', 'sqlstate', sqlstate));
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
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'erro_varredura', 'sistema', jsonb_build_object('passo', 4, 'sqlstate', sqlstate));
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
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'erro_varredura', 'sistema', jsonb_build_object('passo', 5, 'sqlstate', sqlstate));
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
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'erro_varredura', 'sistema', jsonb_build_object('passo', 6, 'sqlstate', sqlstate));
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
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_saida.atendimento_id, 'erro_varredura', 'sistema',
                jsonb_build_object('passo', 8, 'saida_id', v_saida.id, 'sqlstate', sqlstate));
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
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_saida.atendimento_id, 'erro_varredura', 'sistema',
                jsonb_build_object('passo', 8, 'saida_id', v_saida.id, 'sqlstate', sqlstate));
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
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_saida.atendimento_id, 'erro_varredura', 'sistema',
                jsonb_build_object('passo', 8, 'saida_id', v_saida.id, 'sqlstate', sqlstate));
    end;
  end loop;

  if n_parada > 0 or n_volta > 0 then
    perform public.atend_enviar_aviso_n8n();
  end if;

  return jsonb_build_object('convites_expirados', n_conv, 'comprovacoes_vencidas', n_comp, 'ciclos_reiniciados', n_ciclo,
                            'alertas', n_alerta, 'distribuicoes_iniciadas', n_dist, 'encerrados', n_enc,
                            'saidas_paradas', n_parada);
end $$;

-- ===================================================================================================================
-- F4 + M5. Auditoria: tambem novo/em_conversa sem atividade ha mais de 30 min; so o gestor ve linhas.
-- Base: 20261208214606_atend_acesso.sql (mesmas colunas, sem PII).
-- ===================================================================================================================
create or replace view public.atend_auditoria_sem_dono with (security_invoker = true) as
select a.id as atendimento_id, a.status, d.desde
from public.atend_atendimentos a
cross join lateral (
  select case when a.status in ('novo', 'em_conversa') then coalesce(a.ultima_atividade_em, a.entrada_em)
    else coalesce(
      (select max(e.criado_em) from public.atend_eventos e
        where e.atendimento_id = a.id and e.tipo = 'status_alterado' and e.dados ->> 'para' = a.status),
      a.distribuicao_iniciada_em, a.entrada_em) end as desde
) d
where (select public.atend_is_gestor())
  and ((a.status in ('distribuindo', 'prioritario')
        and d.desde < now() - interval '10 minutes'
        and not exists (
          select 1 from public.atend_saida s
          where s.atendimento_id = a.id and s.template = 'alerta_gestor' and s.criado_em >= d.desde))
       or (a.status in ('novo', 'em_conversa') and d.desde < now() - interval '30 minutes'));

-- ===================================================================================================================
-- Permissoes: anon nada; n8n_atend executa exatamente as 8 funcoes de entrada (marcar com a assinatura nova).
-- ===================================================================================================================
revoke execute on function public.atend_validar_horario(jsonb, boolean) from public, anon, authenticated;
revoke execute on function public.atend_validar_horario_trg() from public, anon, authenticated;
revoke execute on function public.atend_saida_falhar(public.atend_saida, text, boolean) from public, anon, authenticated, service_role;
revoke execute on function public.atend_saida_marcar(bigint, int, boolean, text, text) from public, anon, authenticated;
grant execute on function public.atend_validar_horario(jsonb, boolean) to service_role;
grant execute on function public.atend_saida_marcar(bigint, int, boolean, text, text) to service_role, n8n_atend;
revoke execute on function public.atend_saida_pegar(int) from public, anon, authenticated;
grant execute on function public.atend_saida_pegar(int) to service_role;
revoke execute on function public.atend_varrer_prazos() from public, anon, authenticated;
grant execute on function public.atend_varrer_prazos() to service_role;
