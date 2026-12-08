-- Distribuicao de leads / Tarefa 2, correcao 1: guarda de nulos, dono ativo no retorno, mensagem so renova atendimento aberto.

create or replace function public.atend_registrar_entrada(p jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_env text := p ->> 'env';
  v_tel text := nullif(btrim(p ->> 'telefone_e164'), '');
  v_origem text := p ->> 'origem';
  v_lead uuid;
  v_primeiro text;
  v_aberto public.atend_atendimentos;
  v_ant public.atend_atendimentos;
  v_dono public.atend_corretores;
  v_id uuid;
  v_rota text;
begin
  if v_env is null or v_env not in ('staging', 'production') or v_tel is null
     or v_origem is null or v_origem not in ('whatsapp', 'form', 'meta', 'google') then
    raise exception 'atend_registrar_entrada: env, telefone_e164 e origem validos sao obrigatorios' using errcode = '22023';
  end if;

  v_lead := public.record_lead(v_env, v_tel, v_tel, p ->> 'nome', p ->> 'email', null, null, null);
  select nullif(split_part(btrim(coalesce(l.name, '')), ' ', 1), '') into v_primeiro
    from public.leads l where l.id = v_lead;

  -- serializa entradas simultaneas do mesmo lead
  perform pg_advisory_xact_lock(hashtextextended(v_lead::text, 0));

  select * into v_aberto from public.atend_atendimentos a
    where a.lead_id = v_lead and a.status not in ('concluido', 'encerrado_auto');
  if found then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_aberto.id, 'entrada_repetida', 'sistema', jsonb_build_object('origem', v_origem));
    return jsonb_build_object('atendimento_id', v_aberto.id, 'lead_id', v_lead,
                              'rota', 'ja_aberto', 'corretor_id', v_aberto.corretor_id);
  end if;

  select * into v_ant from public.atend_atendimentos a
    where a.lead_id = v_lead and a.corretor_id is not null
      and exists (select 1 from public.atend_corretores c where c.id = a.corretor_id and c.ativo)
      and coalesce(a.ultima_atividade_em, a.entrada_em) >= now() - make_interval(days => v_cfg.retorno_mesmo_corretor_dias)
    order by coalesce(a.ultima_atividade_em, a.entrada_em) desc limit 1;

  if found then
    v_rota := 'mesmo_corretor';
    insert into public.atend_atendimentos (lead_id, env, origem, utm, gclid, codigo_site, empreendimento, status,
                                           corretor_id, contato_anterior_corretor_id, aceito_em, ultima_atividade_em)
      values (v_lead, v_env, v_origem, p -> 'utm', p ->> 'gclid', p ->> 'codigo_site', p ->> 'empreendimento',
              'aceito', v_ant.corretor_id, v_ant.corretor_id, now(), now())
      returning id into v_id;
    select * into v_dono from public.atend_corretores c where c.id = v_ant.corretor_id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_id, 'retorno_mesmo_corretor', 'sistema',
              jsonb_build_object('corretor_id', v_ant.corretor_id, 'atendimento_anterior_id', v_ant.id, 'origem', v_origem));
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (v_id, v_dono.whatsapp_e164, 'aviso_corretor', jsonb_build_object('primeiro_nome', v_primeiro));
    return jsonb_build_object('atendimento_id', v_id, 'lead_id', v_lead, 'rota', v_rota, 'corretor_id', v_ant.corretor_id);
  end if;

  v_rota := 'nova';
  begin
    insert into public.atend_atendimentos (lead_id, env, origem, utm, gclid, codigo_site, empreendimento, status,
                                           ultima_atividade_em, distribuir_em)
      values (v_lead, v_env, v_origem, p -> 'utm', p ->> 'gclid', p ->> 'codigo_site', p ->> 'empreendimento',
              'novo', now(),
              case when v_origem = 'form' then now() + make_interval(secs => v_cfg.form_sem_resposta_s) end)
      returning id into v_id;
  exception when unique_violation then
    select * into v_aberto from public.atend_atendimentos a
      where a.lead_id = v_lead and a.status not in ('concluido', 'encerrado_auto');
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_aberto.id, 'entrada_repetida', 'sistema', jsonb_build_object('origem', v_origem));
    return jsonb_build_object('atendimento_id', v_aberto.id, 'lead_id', v_lead,
                              'rota', 'ja_aberto', 'corretor_id', v_aberto.corretor_id);
  end;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_id, 'entrada_registrada', 'sistema', jsonb_build_object('origem', v_origem));
  if v_origem = 'form' then
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (v_id, v_tel, 'abertura_lead_form', jsonb_build_object('nome', v_primeiro));
  end if;
  return jsonb_build_object('atendimento_id', v_id, 'lead_id', v_lead, 'rota', v_rota, 'corretor_id', null);
end $$;

create or replace function public.atend_registrar_mensagem(p jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_at uuid := (p ->> 'atendimento_id')::uuid;
  v_linhas int;
begin
  if not exists (select 1 from public.atend_atendimentos a where a.id = v_at) then
    raise exception 'atend_registrar_mensagem: atendimento inexistente' using errcode = '22023';
  end if;

  insert into public.atend_mensagens (atendimento_id, direcao, autor, tipo, texto, midia, wa_message_id)
    values (v_at, p ->> 'direcao', p ->> 'autor', coalesce(p ->> 'tipo', 'texto'), p ->> 'texto',
            p -> 'midia', nullif(p ->> 'wa_message_id', ''))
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
  end if;
  return jsonb_build_object('inserida', true);
end $$;
