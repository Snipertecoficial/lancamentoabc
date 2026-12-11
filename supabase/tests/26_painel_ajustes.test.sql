-- IA de leads Fase 3 / ajustes da revisao final (pgTAP): assumir zera carimbos, revisar comprovacao ja decidida,
-- print_em_revisao e ator do devolver. Self-contained, tudo termina em ROLLBACK_TESTS. Telefones +5511900026xxx.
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

-- atendimento novo (lead proprio) ja aceito pelo corretor, ciclo 1, com os dois carimbos preenchidos
create or replace function pg_temp.mkat(p_fone text, p_corretor uuid) returns uuid
language plpgsql as $$
declare v_at uuid;
begin
  v_at := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone,
            'nome', 'Cliente T26', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
  update public.atend_atendimentos
    set status = 'cliente_respondeu', corretor_id = p_corretor, ciclo = 1, aceito_em = now() - interval '1 hour',
        comprovado_em = now() - interval '50 minutes', cliente_respondeu_em = now() - interval '40 minutes'
    where id = v_at;
  return v_at;
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ug uuid := '00000000-0000-0000-0000-0000000026a1';  -- gestor
  ua uuid := '00000000-0000-0000-0000-0000000026a2';  -- admin
  u1 uuid := '00000000-0000-0000-0000-0000000026a3';  -- corretor 1
  c1 uuid := '00000000-0000-0000-0000-0000000026c1';
  c2 uuid := '00000000-0000-0000-0000-0000000026c2';
  c3 uuid := '00000000-0000-0000-0000-0000000026c3';
  a1 uuid; a2 uuid; a3 uuid; a4 uuid; a5 uuid; a6 uuid; a7 uuid;
  k3 uuid; k4 uuid; k5 uuid;
  r jsonb;
begin
  begin
    out := out || extensions.plan(12);

    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t26@example.invalid'),
      (ua, 'authenticated', 'authenticated', 'admin-t26@example.invalid'),
      (u1, 'authenticated', 'authenticated', 'c1-t26@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ativo, ordem) values
      (c1, 'Corretor Um T26', '+5511900026801', u1, true, 1),
      (c2, 'Corretor Dois T26', '+5511900026802', null, true, 2),
      (c3, 'Corretor Tres T26', '+5511900026803', null, true, 3);
    insert into public.profiles(user_id, role, corretor_id) values (ug, 'gestor', null), (ua, 'admin', null), (u1, 'corretor', c1);
    update public.atend_config set gestores_whatsapp = array['+5511900026091'], horario_operacao = null;

    -- ===== I1: assumir =====
    a1 := pg_temp.mkat('+5511900026001', c1);
    perform pg_temp.como(ug);
    perform public.atend_assumir(a1, c2);
    reset role;
    out := out || extensions.is((select comprovado_em is null from public.atend_atendimentos where id = a1), true,
      'assumir com outro corretor: comprovado_em zerado');
    out := out || extensions.is((select cliente_respondeu_em is null from public.atend_atendimentos where id = a1), true,
      'assumir com outro corretor: cliente_respondeu_em zerado');

    a2 := pg_temp.mkat('+5511900026002', c1);
    perform pg_temp.como(ug);
    perform public.atend_assumir(a2, c1);
    reset role;
    out := out || extensions.is((select comprovado_em is not null from public.atend_atendimentos where id = a2), true,
      'assumir com o mesmo corretor: comprovado_em mantido');
    out := out || extensions.is((select cliente_respondeu_em is not null from public.atend_atendimentos where id = a2), true,
      'assumir com o mesmo corretor: cliente_respondeu_em mantido');

    -- ===== I2: revisar comprovacao ja decidida ou sem efeito =====
    a3 := pg_temp.mkat('+5511900026003', c1);
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em, recebida_em, storage_path, resultado_auto, decidido_em)
      values (a3, c1, now() + interval '1 hour', now() - interval '1 minute', 'p26/a.jpg', 'invalido', now()) returning id into k3;
    perform pg_temp.como(ug);
    r := public.atend_revisar_comprovacao(k3, 'rejeitada', true, 'tarde demais');
    reset role;
    out := out || extensions.is(r ->> 'ja_decidida', 'true', 'revisar comprovacao sem efeito (decidido_em, sem decisao): ja_decidida');
    out := out || extensions.is((select decisao is null and decidido_por is null from public.atend_comprovacoes where id = k3), true,
      'revisar comprovacao sem efeito: nenhuma decisao gravada');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = a3), 0,
      'revisar comprovacao sem efeito: nenhuma ocorrencia criada');

    a4 := pg_temp.mkat('+5511900026004', c1);
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em, recebida_em, storage_path, resultado_auto, decisao, decidido_em)
      values (a4, c1, now() + interval '1 hour', now() - interval '1 minute', 'p26/b.jpg', 'invalido', 'aprovada', now()) returning id into k4;
    perform pg_temp.como(ug);
    r := public.atend_revisar_comprovacao(k4, 'rejeitada', false, null);
    reset role;
    out := out || extensions.is(r ->> 'ja_decidida' || '|' || (r ->> 'decisao'), 'true|aprovada',
      'revisar comprovacao ja decidida: ja_decidida e a decisao anterior');

    -- ===== I3: print_em_revisao =====
    a5 := pg_temp.mkat('+5511900026005', c1);
    update public.atend_atendimentos set env = 'production' where id = a5;
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em, recebida_em, storage_path, resultado_auto)
      values (a5, c1, now() + interval '1 hour', now() - interval '1 minute', 'p26/c.jpg', 'duvidoso') returning id into k5;
    out := out || extensions.is(pg_temp.valor(u1, format('select print_em_revisao::text from public.atend_meus_atendimentos() where id = %L', a5)),
      'true', 'print_em_revisao: verdadeiro com print duvidoso sem decisao');
    update public.atend_comprovacoes set decidido_em = now() where id = k5;
    out := out || extensions.is(pg_temp.valor(u1, format('select print_em_revisao::text from public.atend_meus_atendimentos() where id = %L', a5)),
      'false', 'print_em_revisao: falso quando a comprovacao ja foi decidida (sem efeito)');

    -- ===== M6: ator do devolver =====
    a6 := pg_temp.mkat('+5511900026006', c1);
    perform pg_temp.como(ua);
    perform public.atend_devolver_roleta(a6, 'admin devolvendo');
    reset role;
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = a6 and tipo = 'devolvido_roleta' and ator = 'admin'), 1,
      'devolver feito por admin grava ator admin');
    a7 := pg_temp.mkat('+5511900026007', c1);
    perform pg_temp.como(ug);
    perform public.atend_devolver_roleta(a7, 'gestor devolvendo');
    reset role;
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = a7 and tipo = 'devolvido_roleta' and ator = 'gestor'), 1,
      'devolver feito por gestor grava ator gestor');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
