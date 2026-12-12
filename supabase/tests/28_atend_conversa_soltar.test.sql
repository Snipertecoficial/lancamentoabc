-- IA de leads / n8n Tarefa 5 (Ruling R13): atend_conversa_soltar solta a posse da conversa sem responder (pgTAP).
-- Caso de uso: o lead mandou so figurinha/imagem/tipo nao suportado, a pergunta fica vazia e o 02 Conversa nao responde.
-- Sem soltar, a posse venceria 3 vezes e o banco marcaria ia_falhou e distribuiria.
-- Autocontido: tudo termina em ROLLBACK_TESTS. Telefones +5511900028xxx, env 'staging'.
-- now() fica parado na transacao: posse vencida e "mensagem depois da pegada" sao simuladas com update.
create extension if not exists pgtap with schema extensions;

create temp table if not exists t28_ids (id uuid primary key);

create or replace function pg_temp.ent(p_fone text) returns uuid
language plpgsql as $$
declare v uuid;
begin
  v := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone, 'nome', 'Lead T28',
                                                          'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
  insert into pg_temp.t28_ids values (v) on conflict do nothing;
  return v;
end $$;

create or replace function pg_temp.lead(p_at uuid, p_texto text) returns void
language sql as $$
  select public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', p_at, 'direcao', 'entrada', 'autor', 'lead',
                                                            'texto', p_texto));
$$;

-- pega a conversa do atendimento (vence o agrupar antes) e devolve o token
create or replace function pg_temp.pega(p_at uuid) returns int
language plpgsql as $$
declare v jsonb;
begin
  update public.atend_atendimentos a set responder_apos = now() - interval '1 second' where a.id = p_at;
  select x into v from jsonb_array_elements(public.atend_conversa_pegar(1000)) x
    where (x ->> 'atendimento_id')::uuid = p_at;
  return (v ->> 'token')::int;
end $$;

create or replace function pg_temp.estado(p_at uuid) returns text
language sql as $$
  select a.resposta_tentativas || ' ' || coalesce((a.responder_apos - now())::text, 'nulo')
    from public.atend_atendimentos a where a.id = p_at;
$$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  at1 uuid; at2 uuid; at3 uuid;
  tk int; tk2 int;
begin
  begin
    out := out || extensions.plan(19);

    update public.atend_config set horario_operacao = null, agrupar_s = 8, resposta_posse_s = 60,
      resposta_max_tentativas = 3, ia_max_respostas_dia_telefone = 60, ia_max_respostas_dia = 1000000;

    -- ===== assinatura, seguranca e permissoes =====
    out := out || extensions.is(to_regprocedure('public.atend_conversa_soltar(uuid,integer)') is not null, true,
      'atend_conversa_soltar(uuid, integer) existe');
    out := out || extensions.is((select pg_get_function_result(p.oid) from pg_proc p
        where p.oid = to_regprocedure('public.atend_conversa_soltar(uuid,integer)')), 'boolean', 'devolve boolean');
    out := out || extensions.is((select p.prosecdef and p.proconfig @> array['search_path=""'] from pg_proc p
        where p.oid = to_regprocedure('public.atend_conversa_soltar(uuid,integer)')), true,
      'security definer com search_path vazio');
    out := out || extensions.is(has_function_privilege('n8n_atend', 'public.atend_conversa_soltar(uuid,integer)', 'execute')
        and has_function_privilege('service_role', 'public.atend_conversa_soltar(uuid,integer)', 'execute'), true,
      'n8n_atend e service_role executam');
    out := out || extensions.is(has_function_privilege('anon', 'public.atend_conversa_soltar(uuid,integer)', 'execute')
        or has_function_privilege('authenticated', 'public.atend_conversa_soltar(uuid,integer)', 'execute')
        or has_function_privilege('public', 'public.atend_conversa_soltar(uuid,integer)', 'execute'), false,
      'anon, authenticated e PUBLIC nao executam');

    -- ===== token diferente: false e nada muda =====
    at1 := pg_temp.ent('+5511900028001');
    perform pg_temp.lead(at1, 'oi');
    tk := pg_temp.pega(at1);
    out := out || extensions.is(pg_temp.estado(at1), '1 00:01:00', 'pegar: posse aberta (tentativas 1, 60 s)');
    out := out || extensions.is(public.atend_conversa_soltar(at1, tk + 1), false, 'token diferente -> false');
    out := out || extensions.is(pg_temp.estado(at1), '1 00:01:00', 'token diferente: posse intacta');

    -- ===== token da posse: solta =====
    out := out || extensions.is(public.atend_conversa_soltar(at1, tk), true, 'token da posse -> true');
    out := out || extensions.is(pg_temp.estado(at1), '0 nulo', 'soltar: tentativas 0 e responder_apos nulo');
    out := out || extensions.is(public.atend_conversa_soltar(at1, tk), false, 'posse ja solta -> false');
    out := out || extensions.is((select count(*)::int from public.atend_eventos e
        where e.atendimento_id = at1 and e.tipo in ('ia_falhou', 'distribuicao_pedida')), 0,
      'soltar nao gera ia_falhou nem pede distribuicao');
    out := out || extensions.is((select a.status from public.atend_atendimentos a where a.id = at1), 'em_conversa',
      'soltar nao muda o status');

    -- a proxima posse continua com token novo (o contador so cresce)
    perform pg_temp.lead(at1, 'mais uma');
    tk2 := pg_temp.pega(at1);
    out := out || extensions.is(tk2, tk + 1, 'proxima posse: token anterior + 1');

    -- ===== lead escreveu depois do inicio da posse: reagenda pelo agrupar_s =====
    at2 := pg_temp.ent('+5511900028002');
    perform pg_temp.lead(at2, 'oi');
    tk := pg_temp.pega(at2);
    update public.atend_atendimentos a set resposta_pega_em = now() - interval '5 seconds' where a.id = at2;
    perform pg_temp.lead(at2, 'chegou durante a posse');
    out := out || extensions.is(public.atend_conversa_soltar(at2, tk), true, 'com mensagem nova: true');
    out := out || extensions.is(pg_temp.estado(at2), '0 00:00:08', 'com mensagem nova: tentativas 0 e responder_apos = agora + agrupar_s');

    -- ===== token de posse antiga (posse vencida e pega de novo) =====
    at3 := pg_temp.ent('+5511900028003');
    perform pg_temp.lead(at3, 'oi');
    tk := pg_temp.pega(at3);
    tk2 := pg_temp.pega(at3);
    out := out || extensions.is(public.atend_conversa_soltar(at3, tk), false, 'token de posse antiga -> false');
    out := out || extensions.is(pg_temp.estado(at3), '2 00:01:00', 'token antigo: a posse atual fica intacta');

    -- ===== atendimento inexistente =====
    out := out || extensions.is(public.atend_conversa_soltar('00000000-0000-0000-0000-000000028999', 1), false,
      'atendimento inexistente -> false');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
