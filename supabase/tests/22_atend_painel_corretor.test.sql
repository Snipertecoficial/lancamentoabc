-- IA de leads Fase 3 / Tarefa 2: dados do cliente, leads do corretor e leitura do print (pgTAP).
-- Self-contained, nada fica no banco: tudo num bloco que termina em ROLLBACK_TESTS. Telefones +5511900022xxx.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.como(p_uid uuid) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  set local role authenticated;
end $$;

-- executa uma instrucao como o usuario e devolve o SQLSTATE (ou 'ok')
create or replace function pg_temp.erro(p_uid uuid, p_sql text) returns text
language plpgsql as $$
begin
  perform pg_temp.como(p_uid);
  begin
    execute p_sql;
  exception when others then
    reset role;
    return sqlstate;
  end;
  reset role;
  return 'ok';
end $$;

-- resultado escalar (texto) de uma consulta executada como o usuario
create or replace function pg_temp.valor(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare r text;
begin
  perform pg_temp.como(p_uid);
  execute p_sql into r;
  reset role;
  return r;
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ug uuid := '00000000-0000-0000-0000-0000000022a2';  -- gestor
  u1 uuid := '00000000-0000-0000-0000-0000000022a3';  -- corretor 1 (dono de at1, at2, at3, at4; convidado em at5 e at6)
  u2 uuid := '00000000-0000-0000-0000-0000000022a4';  -- corretor 2 (dono de at5 e at6)
  u3 uuid := '00000000-0000-0000-0000-0000000022a5';  -- corretor 3 (sem nada)
  c1 uuid := '00000000-0000-0000-0000-0000000022c1';
  c2 uuid := '00000000-0000-0000-0000-0000000022c2';
  c3 uuid := '00000000-0000-0000-0000-0000000022c3';
  at1 uuid; at2 uuid; at3 uuid; at4 uuid; at5 uuid; at6 uuid;
  k1 uuid; k2 uuid; k3 uuid;
  v_lead uuid;
begin
  begin
    out := out || extensions.plan(35);

    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t22@example.invalid'),
      (u1, 'authenticated', 'authenticated', 'c1-t22@example.invalid'),
      (u2, 'authenticated', 'authenticated', 'c2-t22@example.invalid'),
      (u3, 'authenticated', 'authenticated', 'c3-t22@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ativo) values
      (c1, 'Corretor Um T22', '+5511900022801', u1, true),
      (c2, 'Corretor Dois T22', '+5511900022802', u2, true),
      (c3, 'Corretor Tres T22', '+5511900022803', u3, true);
    insert into public.profiles(user_id, role, corretor_id) values
      (ug, 'gestor', null), (u1, 'corretor', c1), (u2, 'corretor', c2), (u3, 'corretor', c3);

    -- seis atendimentos (leads distintos); entram como staging e os de producao sao ajustados depois
    at1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900022001', 'nome', 'Ana Cliente T22', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at2 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900022002', 'nome', 'Bia Cliente T22', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at3 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900022003', 'nome', 'Caio Cliente T22', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at4 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900022004', 'nome', 'Davi Cliente T22', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at5 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900022005', 'nome', 'Eva Cliente T22', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at6 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900022006', 'nome', 'Fabio Cliente T22', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;

    update public.atend_atendimentos set env = 'production', status = 'aceito', corretor_id = c1,
      aceito_em = now() - interval '2 hours', resumo_ia = 'Resumo da Ana', interesse = '{"regiao":"Centro"}'::jsonb where id = at1;
    update public.atend_atendimentos set env = 'production', status = 'concluido', corretor_id = c1,
      aceito_em = now() - interval '1 hour', concluido_em = now() where id = at2;
    update public.atend_atendimentos set status = 'aceito', corretor_id = c1, aceito_em = now() where id = at3;   -- staging: nunca aparece
    update public.atend_atendimentos set env = 'production', status = 'aceito', corretor_id = c1,
      aceito_em = now() - interval '1 day' where id = at4;
    update public.atend_atendimentos set env = 'production', status = 'aceito', corretor_id = c2, aceito_em = now() where id = at5;
    update public.atend_atendimentos set env = 'production', status = 'aceito', corretor_id = c2, aceito_em = now() where id = at6;

    select lead_id into v_lead from public.atend_atendimentos where id = at1;
    update public.leads set email = 'ana@t22.example.invalid' where id = v_lead;

    -- c1 so foi convidado em at5 (convite aberto) e em at6 (convite expirado)
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, enviado_em, vence_em, respondido_em, resultado) values
      (at5, c1, 1, now(), now() + interval '30 seconds', null, null),
      (at6, c1, 1, now() - interval '5 minutes', now() - interval '4 minutes', now() - interval '4 minutes', 'expirou');

    -- ===== atend_cliente =====
    out := out || extensions.is(pg_temp.valor(ug, format('select nome || ''|'' || telefone || ''|'' || email from public.atend_cliente(%L)', at1)),
      'Ana Cliente T22|+5511900022001|ana@t22.example.invalid', 'cliente: gestor recebe nome, telefone e e-mail');
    out := out || extensions.is(pg_temp.valor(u1, format('select nome || ''|'' || telefone || ''|'' || email from public.atend_cliente(%L)', at1)),
      'Ana Cliente T22|+5511900022001|ana@t22.example.invalid', 'cliente: corretor dono recebe os dados');
    out := out || extensions.is(pg_temp.erro(u1, format('select * from public.atend_cliente(%L)', at5)), '42501',
      'cliente: corretor so convidado (convite aberto) recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, format('select * from public.atend_cliente(%L)', at6)), '42501',
      'cliente: corretor so convidado (convite expirado) recebe 42501');
    out := out || extensions.is(pg_temp.erro(u3, format('select * from public.atend_cliente(%L)', at1)), '42501',
      'cliente: corretor de outro atendimento recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, format('select * from public.atend_cliente(%L)', gen_random_uuid())), '42501',
      'cliente: atendimento inexistente para corretor da 42501 (nao revela existencia)');
    out := out || extensions.is(pg_temp.erro(ug, format('select * from public.atend_cliente(%L)', gen_random_uuid())), '22023',
      'cliente: atendimento inexistente para gestor da 22023');
    out := out || extensions.is(has_function_privilege('anon', 'public.atend_cliente(uuid)', 'execute')
        or has_function_privilege('public', 'public.atend_cliente(uuid)', 'execute'), false, 'cliente: anon e PUBLIC nao executam');

    -- ===== atend_meus_atendimentos =====
    out := out || extensions.is(pg_temp.erro(ug, 'select * from public.atend_meus_atendimentos()'), '42501',
      'meus: gestor recebe 42501');
    out := out || extensions.is(has_function_privilege('anon', 'public.atend_meus_atendimentos()', 'execute')
        or has_function_privilege('public', 'public.atend_meus_atendimentos()', 'execute'), false, 'meus: anon e PUBLIC nao executam');

    perform pg_temp.como(u1);
    out := out || extensions.is((select array_agg(id) from public.atend_meus_atendimentos()), array[at1, at4, at2],
      'meus: so os dele em producao; em andamento primeiro, depois aceito_em desc');
    out := out || extensions.is((select count(*)::int from public.atend_meus_atendimentos() where id in (at5, at6)), 0,
      'meus: nunca devolve atendimento em que foi so convidado');
    out := out || extensions.is((select count(*)::int from public.atend_meus_atendimentos() where id = at3), 0,
      'meus: nao devolve atendimento de staging');
    out := out || extensions.is((select cliente_nome || '|' || cliente_telefone || '|' || cliente_email || '|' || resumo_ia || '|' || (interesse ->> 'regiao') || '|' || origem
        from public.atend_meus_atendimentos() where id = at1), 'Ana Cliente T22|+5511900022001|ana@t22.example.invalid|Resumo da Ana|Centro|whatsapp',
      'meus: traz cliente, resumo, interesse e origem do atendimento dele');
    reset role;

    -- sem comprovacao nenhuma
    out := out || extensions.is(pg_temp.valor(u1, format('select print_pendente::text || print_em_revisao::text || coalesce(print_path, ''nulo'') from public.atend_meus_atendimentos() where id = %L', at4)),
      'falsefalsenulo', 'print: sem comprovacao tudo falso e path nulo');

    -- comprovacao pedida e ainda nao recebida
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em) values (at1, c1, now() + interval '1 minute') returning id into k1;
    out := out || extensions.is(pg_temp.valor(u1, format('select print_pendente::text || print_em_revisao::text || coalesce(print_path, ''nulo'') from public.atend_meus_atendimentos() where id = %L', at1)),
      'truefalsenulo', 'print: comprovacao pedida e nao recebida -> pendente');

    -- recebida e duvidosa, sem decisao
    update public.atend_comprovacoes set recebida_em = now() - interval '10 minutes', storage_path = 'p22/a.jpg', resultado_auto = 'duvidoso' where id = k1;
    out := out || extensions.is(pg_temp.valor(u1, format('select print_pendente::text || print_em_revisao::text || coalesce(print_path, ''nulo'') from public.atend_meus_atendimentos() where id = %L', at1)),
      'falsetruep22/a.jpg', 'print: recebida duvidosa sem decisao -> em revisao e path do print');

    -- invalida tambem entra em revisao
    update public.atend_comprovacoes set resultado_auto = 'invalido' where id = k1;
    out := out || extensions.is(pg_temp.valor(u1, format('select print_em_revisao::text from public.atend_meus_atendimentos() where id = %L', at1)),
      'true', 'print: recebida invalida sem decisao -> em revisao');

    -- uma segunda, mais recente e valida: o path passa a ser o dela; a primeira ainda segura a revisao
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em, recebida_em, storage_path, resultado_auto)
      values (at1, c1, now() + interval '1 minute', now() - interval '1 minute', 'p22/b.jpg', 'valido') returning id into k2;
    out := out || extensions.is(pg_temp.valor(u1, format('select print_em_revisao::text || coalesce(print_path, ''nulo'') from public.atend_meus_atendimentos() where id = %L', at1)),
      'truep22/b.jpg', 'print: path e o da comprovacao recebida mais recente');

    -- decidida a primeira: sai da revisao
    update public.atend_comprovacoes set decisao = 'rejeitada', decidido_em = now() where id = k1;
    out := out || extensions.is(pg_temp.valor(u1, format('select print_pendente::text || print_em_revisao::text from public.atend_meus_atendimentos() where id = %L', at1)),
      'falsefalse', 'print: decidida a revisao, nada pendente');

    out := out || extensions.is(pg_temp.valor(u3, 'select count(*)::text from public.atend_meus_atendimentos()'), '0',
      'meus: corretor sem atendimentos recebe lista vazia');

    -- ===== leitura direta de atend_atendimentos pelo corretor (nome antes de aceitar) =====
    out := out || extensions.is(pg_temp.valor(u1, format('select count(*)::text from public.atend_atendimentos where id in (%L, %L)', at5, at6)), '0',
      'rls: corretor so convidado le 0 linhas de atend_atendimentos');
    out := out || extensions.is(pg_temp.valor(u2, format('select count(*)::text from public.atend_atendimentos where id in (%L, %L)', at5, at6)), '2',
      'rls: o dono continua lendo o proprio atendimento');

    -- ===== policy de leitura do print em storage.objects =====
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em, recebida_em, storage_path, resultado_auto)
      values (at5, c1, now() + interval '1 minute', now(), 'p22/c.jpg', 'valido') returning id into k3;   -- corretor da comprovacao difere do dono do atendimento
    insert into storage.buckets(id, name, public) values ('outro-bucket-t22', 'outro-bucket-t22', false);
    insert into storage.objects(bucket_id, name) values
      ('atend-comprovacoes', 'p22/a.jpg'),
      ('atend-comprovacoes', 'p22/c.jpg'),
      ('atend-comprovacoes', 'p22/orfa.jpg'),
      ('outro-bucket-t22', 'p22/a.jpg');

    out := out || extensions.is(pg_temp.valor(ug, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'' and name = ''p22/a.jpg'''), '1',
      'storage: gestor le o print');
    out := out || extensions.is(pg_temp.valor(u1, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'' and name = ''p22/a.jpg'''), '1',
      'storage: corretor dono do atendimento da comprovacao le o print');
    out := out || extensions.is(pg_temp.valor(u2, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'' and name = ''p22/a.jpg'''), '0',
      'storage: outro corretor nao le o print');
    out := out || extensions.is(pg_temp.valor(u3, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'''), '0',
      'storage: corretor sem atendimento nao le nenhum print');
    out := out || extensions.is(pg_temp.valor(u1, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'' and name = ''p22/orfa.jpg'''), '0',
      'storage: arquivo sem comprovacao nao e lido por corretor');
    out := out || extensions.is(pg_temp.valor(ug, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'' and name = ''p22/orfa.jpg'''), '1',
      'storage: gestor le ate arquivo sem comprovacao');
    out := out || extensions.is(pg_temp.valor(u1, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'' and name = ''p22/c.jpg'''), '0',
      'storage: comprovacao de corretor que nao e o dono do atendimento nao libera o print');
    out := out || extensions.is(pg_temp.valor(u2, 'select count(*)::text from storage.objects where bucket_id = ''atend-comprovacoes'' and name = ''p22/c.jpg'''), '0',
      'storage: dono do atendimento tambem nao le print de comprovacao de outro corretor');
    out := out || extensions.is(pg_temp.valor(ug, 'select count(*)::text from storage.objects where bucket_id = ''outro-bucket-t22'''), '0',
      'storage: objeto de outro bucket nao e liberado ao gestor');
    out := out || extensions.is(pg_temp.valor(u1, 'select count(*)::text from storage.objects where bucket_id = ''outro-bucket-t22'''), '0',
      'storage: objeto de outro bucket nao e liberado ao corretor');
    out := out || extensions.is((select count(*)::int from pg_policies where schemaname = 'storage' and tablename = 'objects'
        and policyname = 'atend_prints_ler' and cmd = 'SELECT' and roles = '{authenticated}'), 1,
      'storage: policy atend_prints_ler e de select para authenticated');

    -- ===== grants =====
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_cliente', 'atend_meus_atendimentos')
        and has_function_privilege('authenticated', p.oid, 'execute') and p.prosecdef and p.proconfig = array['search_path=""']), 2,
      'authenticated executa as duas, security definer com search_path vazio');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
