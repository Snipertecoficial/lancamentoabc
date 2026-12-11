-- IA de leads Fase 2a: correcoes da revisao final (final-review.md).
-- I1: atend_contexto passa o primeiro nome do lead pela mascara. Se a mascara muda o termo, ou se o termo tem digito
--     ou @, o nome vai nulo (a IA nao cumprimenta "Ola, [e-mail]").
-- Triagem 17 (T3): atend_mascarar_jsonb troca numero JSON (nao texto) com 8 ou mais digitos por "[número]".
-- M1: o token de posse da conversa deixa de ser resposta_tentativas (que volta a 0) e passa a ser o contador
--     resposta_token, que so cresce: um token nunca se repete entre posses do mesmo atendimento. O contrato com o n8n
--     nao muda (o pegar devolve 'token', o n8n repassa ao registrar; o token continua opcional).
-- Funcoes recriadas a partir do corpo vivo, mudando so o necessario; permissoes reafirmadas iguais as de antes.

-- ===================================================================================================================
-- 1. token monotonico da posse
--    resposta_token: numero da ultima posse entregue pelo pegar (token da posse atual); nunca volta a zero.
--    Linhas com posse em andamento herdam a tentativa atual, para o token ja entregue continuar valido.
-- ===================================================================================================================
alter table public.atend_atendimentos add column if not exists resposta_token bigint not null default 0;
update public.atend_atendimentos a set resposta_token = a.resposta_tentativas
  where a.resposta_token = 0 and a.resposta_tentativas > 0;

-- ===================================================================================================================
-- 2. atend_mascarar_jsonb: mudanca = numero com 8 ou mais digitos vira "[número]"
-- ===================================================================================================================
create or replace function public.atend_mascarar_jsonb(p jsonb)
returns jsonb
language sql
immutable
security definer
set search_path = ''
as $$
  select case jsonb_typeof(p)
    when 'string' then to_jsonb(public.atend_mascarar(p #>> '{}'))
    when 'number' then case when length(regexp_replace(p #>> '{}', '[^0-9]', '', 'g')) >= 8
                            then to_jsonb('[número]'::text) else p end
    when 'object' then (select coalesce(jsonb_object_agg(e.k, public.atend_mascarar_jsonb(e.v)), '{}'::jsonb) from jsonb_each(p) e(k, v))
    when 'array' then (select coalesce(jsonb_agg(public.atend_mascarar_jsonb(t.v) order by t.o), '[]'::jsonb)
                       from jsonb_array_elements(p) with ordinality t(v, o))
    else p end;
$$;

revoke execute on function public.atend_mascarar_jsonb(jsonb) from public, anon, authenticated;
grant execute on function public.atend_mascarar_jsonb(jsonb) to service_role;

-- ===================================================================================================================
-- 3. atend_contexto: mudanca = lead_primeiro_nome pela mascara (nulo se a mascara mudar o termo ou se houver digito/@)
-- ===================================================================================================================
create or replace function public.atend_contexto(p_atendimento uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_at public.atend_atendimentos;
begin
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento;
  if not found then
    raise exception 'atend_contexto: atendimento inexistente' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'mensagens', coalesce((select jsonb_agg(jsonb_build_object('autor', u.autor, 'tipo', u.tipo,
                                                              'texto', left(public.atend_mascarar(u.texto), v_cfg.ia_max_chars))
                                            order by u.criado_em, u.id)
                           from (select m.autor, m.tipo, m.texto, m.criado_em, m.id from public.atend_mensagens m
                                 where m.atendimento_id = p_atendimento
                                 order by m.criado_em desc, m.id desc limit 20) u), '[]'::jsonb),
    'interesse', public.atend_mascarar_jsonb(v_at.interesse),
    'resumo_ia', public.atend_mascarar(v_at.resumo_ia),
    'status', v_at.status,
    'pediu_humano', v_at.pediu_humano,
    'corretor_primeiro_nome', (select nullif(split_part(btrim(c.nome), ' ', 1), '')
                               from public.atend_corretores c where c.id = v_at.corretor_id),
    'lead_primeiro_nome', (select case when t.n !~ '[0-9@]' and public.atend_mascarar(t.n) = t.n then t.n end
                           from (select nullif(split_part(btrim(coalesce(l.name, '')), ' ', 1), '') as n
                                 from public.leads l where l.id = v_at.lead_id) t),
    'agora_local', to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
    'em_horario', public.atend_em_horario(v_cfg.horario_operacao, now()),
    'proxima_abertura', to_char(public.atend_proxima_abertura(now()) at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'));
end $$;

revoke execute on function public.atend_contexto(uuid) from public, anon, authenticated;
grant execute on function public.atend_contexto(uuid) to service_role, n8n_atend;

-- ===================================================================================================================
-- 4. atend_conversa_pegar: mudanca = cada posse soma 1 em resposta_token, e esse e o token devolvido
-- ===================================================================================================================
create or replace function public.atend_conversa_pegar(p_limite int)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_at public.atend_atendimentos;
  v_total int;
  v_lead int;
  v_gestor text;
  v_itens jsonb := '[]'::jsonb;
  v_n int := 0;
begin
  if p_limite is null or p_limite < 1 then
    raise exception 'atend_conversa_pegar: p_limite deve ser >= 1' using errcode = '22023';
  end if;

  select count(*) into v_total from public.atend_mensagens m
    where m.direcao = 'saida' and m.autor = 'ia' and m.criado_em > now() - interval '24 hours';
  if v_total >= v_cfg.ia_max_respostas_dia then
    if exists (select 1 from public.atend_atendimentos a
               where a.responder_apos <= now() and not a.ia_pausada
                 and a.status in ('novo', 'em_conversa', 'distribuindo', 'prioritario', 'aceito', 'comprovado',
                                  'cliente_respondeu')) then
      -- serializa chamadas simultaneas para nao duplicar o alerta
      perform pg_advisory_xact_lock(hashtext('atend_limite_ia_total'));
      if not exists (select 1 from public.atend_saida s
                     where s.template = 'alerta_gestor' and s.parametros ->> 'tipo' = 'limite_ia_total'
                       and s.criado_em > now() - make_interval(secs => v_cfg.alerta_repetido_s)) then
        foreach v_gestor in array v_cfg.gestores_whatsapp loop
          insert into public.atend_saida (destino, template, parametros)
            values (v_gestor, 'alerta_gestor', jsonb_build_object('tipo', 'limite_ia_total', 'limite', v_cfg.ia_max_respostas_dia));
        end loop;
      end if;
    end if;
    return v_itens;
  end if;

  for v_at in
    select a.* from public.atend_atendimentos a
    where a.responder_apos <= now() and not a.ia_pausada
      and a.status in ('novo', 'em_conversa', 'distribuindo', 'prioritario', 'aceito', 'comprovado', 'cliente_respondeu')
    order by a.responder_apos
    for update of a skip locked
  loop
    -- nunca passa do limite total nesta chamada
    exit when v_n >= least(p_limite, v_cfg.ia_max_respostas_dia - v_total);

    select count(*) into v_lead from public.atend_mensagens m
      join public.atend_atendimentos a on a.id = m.atendimento_id
      where a.lead_id = v_at.lead_id and m.direcao = 'saida' and m.autor = 'ia'
        and m.criado_em > now() - interval '24 hours';
    if v_lead >= v_cfg.ia_max_respostas_dia_telefone then
      update public.atend_atendimentos a set responder_apos = null, resposta_tentativas = 0 where a.id = v_at.id;
      perform public.atend_evento_unico(v_at.id, 'limite_ia_lead',
                                        jsonb_build_object('limite', v_cfg.ia_max_respostas_dia_telefone), interval '1 day');
      perform public.atend_pedir_distribuicao(v_at.id, 'limite_ia');
      continue;
    end if;

    if v_at.resposta_tentativas >= v_cfg.resposta_max_tentativas then
      -- tentativas zeradas: a proxima mensagem do lead recomeca do zero
      update public.atend_atendimentos a set responder_apos = null, resposta_tentativas = 0 where a.id = v_at.id;
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'ia_falhou', 'sistema', jsonb_build_object('tentativas', v_at.resposta_tentativas));
      if v_at.corretor_id is null then
        perform public.atend_pedir_distribuicao(v_at.id, 'ia_falhou');
      end if;
      continue;
    end if;

    update public.atend_atendimentos a
      set resposta_tentativas = a.resposta_tentativas + 1,
          resposta_token = a.resposta_token + 1,
          responder_apos = now() + make_interval(secs => v_cfg.resposta_posse_s),
          resposta_pega_em = now()
      where a.id = v_at.id;
    v_itens := v_itens || jsonb_build_array(jsonb_build_object(
      'atendimento_id', v_at.id, 'token', v_at.resposta_token + 1, 'contexto', public.atend_contexto(v_at.id)));
    v_n := v_n + 1;
  end loop;
  return v_itens;
end $function$;

revoke execute on function public.atend_conversa_pegar(int) from public, anon, authenticated;
grant execute on function public.atend_conversa_pegar(int) to service_role, n8n_atend;

-- ===================================================================================================================
-- 5. atend_registrar_mensagem: mudanca = o token da resposta da IA e conferido contra resposta_token (e so vale com a
--    posse aberta, resposta_tentativas > 0, como antes); o evento resposta_atrasada leva token e token_atual
-- ===================================================================================================================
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
  v_token bigint := nullif(p ->> 'token', '')::bigint;
  v_token_atual bigint;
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

  -- token de posse (opcional): resposta da IA com token diferente do da posse atual (ou sem posse aberta) e de uma
  -- posse ja vencida ou encerrada. O token so cresce, entao o de uma posse antiga nunca coincide com o da atual.
  -- A mensagem fica (ja foi enviada), mas a posse atual nao e tocada.
  if v_ia and v_token is not null then
    select a.resposta_token, a.resposta_tentativas into v_token_atual, v_tentativas
      from public.atend_atendimentos a where a.id = v_at for update;
    if v_token <> v_token_atual or v_tentativas = 0 then
      perform public.atend_evento_unico(v_at, 'resposta_atrasada',
                                        jsonb_build_object('token', v_token, 'token_atual', v_token_atual),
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
