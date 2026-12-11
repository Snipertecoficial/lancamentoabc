-- IA de leads Fase 3 / Tarefa 1: papel do painel e ligacao de contas (pgTAP).
-- Self-contained, nada fica no banco: tudo num bloco que termina em ROLLBACK_TESTS. Telefones +5511900021xxx, env 'staging'.
create extension if not exists pgtap with schema extensions;

-- simula o JWT de um usuario (null = sem usuario) e deixa o papel authenticated ate o proximo reset role
create or replace function pg_temp.como(p_uid uuid) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  set local role authenticated;
end $$;

create or replace function pg_temp.papel(p_uid uuid) returns text
language plpgsql as $$
declare r text;
begin
  perform pg_temp.como(p_uid);
  r := public.atend_painel_papel();
  reset role;
  return r;
end $$;

-- executa uma instrucao como o usuario e devolve o SQLSTATE (ou 'ok'); a mensagem fica em pg_temp.ult_msg
create table pg_temp.ult_msg (m text);
create or replace function pg_temp.erro(p_uid uuid, p_sql text) returns text
language plpgsql as $$
begin
  delete from pg_temp.ult_msg;
  perform pg_temp.como(p_uid);
  begin
    execute p_sql;
  exception when others then
    reset role;
    insert into pg_temp.ult_msg values (sqlerrm);
    return sqlstate;
  end;
  reset role;
  return 'ok';
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ua uuid := '00000000-0000-0000-0000-0000000021a1';  -- admin
  ug uuid := '00000000-0000-0000-0000-0000000021a2';  -- gestor
  uc uuid := '00000000-0000-0000-0000-0000000021a3';  -- corretor ativo
  ui uuid := '00000000-0000-0000-0000-0000000021a4';  -- corretor inativo com atendimento em andamento
  uj uuid := '00000000-0000-0000-0000-0000000021a5';  -- corretor inativo sem atendimento em andamento
  us uuid := '00000000-0000-0000-0000-0000000021a6';  -- perfil corretor sem corretor_id
  un uuid := '00000000-0000-0000-0000-0000000021a7';  -- sem profiles
  uv uuid := '00000000-0000-0000-0000-0000000021a8';  -- conta nova a vincular
  c1 uuid := '00000000-0000-0000-0000-0000000021c1';
  c2 uuid := '00000000-0000-0000-0000-0000000021c2';
  c3 uuid := '00000000-0000-0000-0000-0000000021c3';
  c4 uuid := '00000000-0000-0000-0000-0000000021c4';
  at1 uuid;
  v_uid uuid;
  v_n int;
  v_dados jsonb;
begin
  begin
    out := out || extensions.plan(49);

    insert into auth.users(id, aud, role, email) values
      (ua, 'authenticated', 'authenticated', 'admin-t21@example.invalid'),
      (ug, 'authenticated', 'authenticated', 'gestor-t21@example.invalid'),
      (uc, 'authenticated', 'authenticated', 'c-t21@example.invalid'),
      (ui, 'authenticated', 'authenticated', 'ci-t21@example.invalid'),
      (uj, 'authenticated', 'authenticated', 'cj-t21@example.invalid'),
      (us, 'authenticated', 'authenticated', 'cs-t21@example.invalid'),
      (un, 'authenticated', 'authenticated', 'sem-t21@example.invalid'),
      (uv, 'authenticated', 'authenticated', 'Corretor@X.com');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ativo) values
      (c1, 'Corretor Ativo T21', '+5511900021801', uc, true),
      (c2, 'Corretor Inativo Com T21', '+5511900021802', ui, false),
      (c3, 'Corretor Inativo Sem T21', '+5511900021803', uj, false),
      (c4, 'Corretor Livre T21', '+5511900021804', null, true);
    insert into public.profiles(user_id, role, corretor_id) values
      (ua, 'admin', null), (ug, 'gestor', null), (uc, 'corretor', c1), (ui, 'corretor', c2),
      (uj, 'corretor', c3), (us, 'corretor', null);

    at1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900021001',
      'nome', 'T21 Lead', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    update public.atend_atendimentos set status = 'aceito', corretor_id = c2 where id = at1;

    -- ===== atend_painel_papel =====
    out := out || extensions.is(pg_temp.papel(ua), 'admin', 'papel: admin');
    out := out || extensions.is(pg_temp.papel(ug), 'gestor', 'papel: gestor');
    out := out || extensions.is(pg_temp.papel(uc), 'corretor', 'papel: corretor ativo com corretor_id');
    out := out || extensions.is(pg_temp.papel(ui), 'corretor', 'papel: corretor inativo com atendimento em andamento continua corretor');
    out := out || extensions.is(pg_temp.papel(uj), null, 'papel: corretor inativo sem atendimento em andamento e null');
    update public.atend_atendimentos set status = 'concluido' where id = at1;
    out := out || extensions.is(pg_temp.papel(ui), null, 'papel: corretor inativo cujo atendimento concluiu vira null');
    update public.atend_atendimentos set status = 'encerrado_auto' where id = at1;
    out := out || extensions.is(pg_temp.papel(ui), null, 'papel: encerrado_auto tambem nao segura o acesso');
    out := out || extensions.is(pg_temp.papel(us), null, 'papel: perfil corretor sem corretor_id e null');
    out := out || extensions.is(pg_temp.papel(un), null, 'papel: usuario sem profiles e null');

    -- ===== atend_vincular_conta: permissao =====
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_vincular_conta(%L, %L, null)', 'x@y.z', 'gestor')),
      '42501', 'vincular: gestor recebe 42501');
    out := out || extensions.is(pg_temp.erro(uc, format('select public.atend_vincular_conta(%L, %L, %L)', 'x@y.z', 'corretor', c4)),
      '42501', 'vincular: corretor recebe 42501');

    -- ===== atend_vincular_conta: validacoes =====
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_vincular_conta(%L, %L, %L)', 'naoexiste-t21@example.invalid', 'corretor', c4)),
      '22023', 'vincular: e-mail inexistente da 22023');
    out := out || extensions.matches((select m from pg_temp.ult_msg), 'crie a conta', 'vincular: mensagem do e-mail inexistente orienta criar a conta');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_vincular_conta(%L, %L, null)', 'Corretor@X.com', 'corretor')),
      '22023', 'vincular: papel corretor sem p_corretor da 22023');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_vincular_conta(%L, %L, %L)', 'Corretor@X.com', 'gestor', c4)),
      '22023', 'vincular: papel gestor com p_corretor da 22023');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_vincular_conta(%L, %L, null)', 'Corretor@X.com', 'admin')),
      '22023', 'vincular: papel fora de gestor/corretor da 22023');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_vincular_conta(%L, %L, %L)', 'Corretor@X.com', 'corretor', gen_random_uuid())),
      '22023', 'vincular: corretor inexistente da 22023');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_vincular_conta(%L, %L, %L)', 'Corretor@X.com', 'corretor', c1)),
      '22023', 'vincular: corretor ja ligado a outra conta da 22023');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_vincular_conta(%L, %L, null)', 'admin-t21@example.invalid', 'gestor')),
      '22023', 'vincular: conta que ja e admin da 22023');
    out := out || extensions.is((select role from public.profiles where user_id = ua), 'admin', 'vincular: perfil do admin fica intacto');
    out := out || extensions.is((select count(*)::int from public.profiles where user_id = uv), 0, 'vincular: as tentativas invalidas nao criaram perfil');

    -- ===== atend_vincular_conta: caminho feliz =====
    perform pg_temp.como(ua);
    v_uid := public.atend_vincular_conta('corretor@x.COM', 'corretor', c4);   -- caixa diferente do cadastro
    reset role;
    out := out || extensions.is(v_uid, uv, 'vincular: devolve o user_id (e-mail sem diferenca de maiusculas)');
    out := out || extensions.is((select role from public.profiles where user_id = uv), 'corretor', 'vincular: cria profiles com role corretor');
    out := out || extensions.is((select corretor_id from public.profiles where user_id = uv), c4, 'vincular: profiles.corretor_id gravado');
    out := out || extensions.is((select user_id from public.atend_corretores where id = c4), uv, 'vincular: atend_corretores.user_id gravado');
    out := out || extensions.is(pg_temp.papel(uv), 'corretor', 'vincular: a conta ligada ja entra como corretor');

    select dados into v_dados from public.atend_eventos where tipo = 'conta_vinculada' order by id desc limit 1;
    out := out || extensions.is((select count(*)::int from public.atend_eventos where tipo = 'conta_vinculada' and atendimento_id is null and ator = 'admin'), 1,
      'vincular: evento conta_vinculada com atendimento_id nulo e ator admin');
    out := out || extensions.is(v_dados, jsonb_build_object('papel', 'corretor', 'corretor_id', c4), 'vincular: dados so com papel e corretor_id');
    out := out || extensions.is(position('x.com' in lower(v_dados::text)), 0, 'vincular: evento nao leva o e-mail');

    -- vincular de novo troca papel e corretor
    perform pg_temp.como(ua);
    perform public.atend_vincular_conta('Corretor@X.com', 'gestor');
    reset role;
    out := out || extensions.is((select role || ':' || coalesce(corretor_id::text, 'nulo') from public.profiles where user_id = uv), 'gestor:nulo',
      'vincular de novo: troca para gestor e zera corretor_id');
    out := out || extensions.is((select user_id from public.atend_corretores where id = c4), null, 'vincular de novo: solta o corretor anterior');
    perform pg_temp.como(ua);
    perform public.atend_vincular_conta('Corretor@X.com', 'corretor', c4);
    reset role;
    out := out || extensions.is((select role || ':' || corretor_id::text from public.profiles where user_id = uv), 'corretor:' || c4::text,
      'vincular de novo: volta a corretor com o corretor informado');

    -- ===== atend_desvincular_conta =====
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_desvincular_conta(%L)', uv)), '42501', 'desvincular: gestor recebe 42501');
    out := out || extensions.is(pg_temp.erro(uc, format('select public.atend_desvincular_conta(%L)', uv)), '42501', 'desvincular: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_desvincular_conta(%L)', ua)), '22023', 'desvincular: conta admin da 22023');
    out := out || extensions.is((select role from public.profiles where user_id = ua), 'admin', 'desvincular: perfil do admin continua la');
    out := out || extensions.is(pg_temp.erro(ua, format('select public.atend_desvincular_conta(%L)', un)), '22023', 'desvincular: conta sem perfil da 22023');
    perform pg_temp.como(ua);
    perform public.atend_desvincular_conta(uv);
    reset role;
    out := out || extensions.is((select count(*)::int from public.profiles where user_id = uv), 0, 'desvincular: apaga o profiles');
    out := out || extensions.is((select user_id from public.atend_corretores where id = c4), null, 'desvincular: limpa atend_corretores.user_id');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where tipo = 'conta_desvinculada' and atendimento_id is null and ator = 'admin'), 1,
      'desvincular: grava evento conta_desvinculada');
    out := out || extensions.is(pg_temp.papel(uv), null, 'desvincular: a conta perde o acesso');

    -- ===== atend_contas_painel =====
    out := out || extensions.is(pg_temp.erro(ug, 'select * from public.atend_contas_painel()'), '42501', 'contas: gestor recebe 42501');
    out := out || extensions.is(pg_temp.erro(uc, 'select * from public.atend_contas_painel()'), '42501', 'contas: corretor recebe 42501');
    perform pg_temp.como(ua);
    select count(*)::int into v_n from public.atend_contas_painel() where user_id in (ug, uc, ua);
    out := out || extensions.is(v_n, 2, 'contas: lista gestor e corretor, sem o admin');
    out := out || extensions.is((select email || '|' || papel || '|' || coalesce(corretor_nome, '') from public.atend_contas_painel() where user_id = uc),
      'c-t21@example.invalid|corretor|Corretor Ativo T21', 'contas: traz e-mail e nome do corretor');
    out := out || extensions.is((select email || '|' || papel || '|' || coalesce(corretor_nome, 'nulo') from public.atend_contas_painel() where user_id = ug),
      'gestor-t21@example.invalid|gestor|nulo', 'contas: gestor sem nome de corretor');
    reset role;

    -- ===== grants =====
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_painel_papel', 'atend_vincular_conta', 'atend_desvincular_conta', 'atend_contas_painel')), 4,
      'as quatro funcoes existem');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_painel_papel', 'atend_vincular_conta', 'atend_desvincular_conta', 'atend_contas_painel')
        and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('public', p.oid, 'execute'))), 0,
      'anon e PUBLIC nao executam nenhuma das quatro');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_painel_papel', 'atend_vincular_conta', 'atend_desvincular_conta', 'atend_contas_painel')
        and has_function_privilege('authenticated', p.oid, 'execute') and p.prosecdef
        and p.proconfig = array['search_path=""']), 4,
      'authenticated executa as quatro, todas security definer com search_path vazio');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
