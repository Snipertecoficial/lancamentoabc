-- Distribuicao de leads / Tarefa 2: entrada, mensagens e regra de "lead que volta".
-- Somente funcoes novas atend_*; execucao so por service_role.

-- Disponibilidade {"seg":[["08:00","18:00"]],...} no fuso America/Sao_Paulo; nulo = sempre.
create function public.atend_em_horario(p_disp jsonb, p_ts timestamptz) returns boolean
language plpgsql stable set search_path = ''
as $$
declare
  v_loc timestamp := p_ts at time zone 'America/Sao_Paulo';
  v_dia text := (array['dom','seg','ter','qua','qui','sex','sab'])[extract(dow from v_loc)::int + 1];
  v_t time := v_loc::time;
  v_faixas jsonb;
  f jsonb;
begin
  if p_disp is null or jsonb_typeof(p_disp) = 'null' then
    return true;
  end if;
  v_faixas := p_disp -> v_dia;
  if v_faixas is null or jsonb_typeof(v_faixas) <> 'array' then
    return false;
  end if;
  for f in select value from jsonb_array_elements(v_faixas) loop
    if v_t >= (f ->> 0)::time and v_t < (f ->> 1)::time then
      return true;
    end if;
  end loop;
  return false;
end $$;

-- Proximo instante em que a operacao esta aberta (o proprio p_ts se ja estiver).
create function public.atend_proxima_abertura(p_ts timestamptz) returns timestamptz
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_disp jsonb := (public.atend_cfg()).horario_operacao;
  v_loc timestamp := p_ts at time zone 'America/Sao_Paulo';
  v_dia text;
  v_data date;
  v_faixas jsonb;
  f jsonb;
  v_ini timestamp;
begin
  if public.atend_em_horario(v_disp, p_ts) then
    return p_ts;
  end if;
  for i in 0..7 loop
    v_data := v_loc::date + i;
    v_dia := (array['dom','seg','ter','qua','qui','sex','sab'])[extract(dow from v_data)::int + 1];
    v_faixas := v_disp -> v_dia;
    continue when v_faixas is null or jsonb_typeof(v_faixas) <> 'array';
    for f in select value from jsonb_array_elements(v_faixas) order by (value ->> 0)::time loop
      v_ini := v_data + (f ->> 0)::time;
      if v_ini > v_loc then
        return v_ini at time zone 'America/Sao_Paulo';
      end if;
    end loop;
  end loop;
  return p_ts;  -- horario sem nenhuma faixa: nao ha o que esperar
end $$;

create function public.atend_registrar_entrada(p jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_env text := p ->> 'env';
  v_tel text := nullif(btrim(p ->> 'telefone_e164'), '');
  v_origem text := p ->> 'origem';
  v_lead uuid;
  v_nome text;
  v_primeiro text;
  v_aberto public.atend_atendimentos;
  v_ant public.atend_atendimentos;
  v_dono public.atend_corretores;
  v_id uuid;
  v_rota text;
begin
  if v_env not in ('staging', 'production') or v_tel is null
     or v_origem not in ('whatsapp', 'form', 'meta', 'google') then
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

create function public.atend_registrar_mensagem(p jsonb) returns jsonb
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

  update public.atend_atendimentos a set ultima_atividade_em = now() where a.id = v_at;
  if p ->> 'direcao' = 'entrada' and p ->> 'autor' = 'lead' then
    update public.atend_atendimentos a set status = 'em_conversa' where a.id = v_at and a.status = 'novo';
    if found then
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at, 'status_alterado', 'sistema', jsonb_build_object('de', 'novo', 'para', 'em_conversa'));
    end if;
  end if;
  return jsonb_build_object('inserida', true);
end $$;

create function public.atend_atualizar_interesse(p_atendimento uuid, p_interesse jsonb, p_resumo text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  update public.atend_atendimentos a
    set interesse = coalesce(a.interesse, '{}'::jsonb) || coalesce(p_interesse, '{}'::jsonb),
        resumo_ia = coalesce(p_resumo, a.resumo_ia)
    where a.id = p_atendimento;
  if not found then
    raise exception 'atend_atualizar_interesse: atendimento inexistente' using errcode = '22023';
  end if;
end $$;

create function public.atend_pedir_distribuicao(p_atendimento uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
  v_novo timestamptz;
begin
  if p_motivo is null or p_motivo not in ('pediu_humano', 'interesse_claro', 'silencio', 'form_sem_resposta') then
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

revoke execute on function public.atend_em_horario(jsonb, timestamptz) from public, anon, authenticated;
revoke execute on function public.atend_proxima_abertura(timestamptz) from public, anon, authenticated;
revoke execute on function public.atend_registrar_entrada(jsonb) from public, anon, authenticated;
revoke execute on function public.atend_registrar_mensagem(jsonb) from public, anon, authenticated;
revoke execute on function public.atend_atualizar_interesse(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.atend_pedir_distribuicao(uuid, text) from public, anon, authenticated;
grant execute on function public.atend_em_horario(jsonb, timestamptz) to service_role;
grant execute on function public.atend_proxima_abertura(timestamptz) to service_role;
grant execute on function public.atend_registrar_entrada(jsonb) to service_role;
grant execute on function public.atend_registrar_mensagem(jsonb) to service_role;
grant execute on function public.atend_atualizar_interesse(uuid, jsonb, text) to service_role;
grant execute on function public.atend_pedir_distribuicao(uuid, text) to service_role;
