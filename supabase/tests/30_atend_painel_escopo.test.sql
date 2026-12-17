-- Painel x escopo: sem_comprovacao do resumo (redistribuido por nao_confirmou) e atend_meus_convites (pgTAP).
-- Self-contained, nada fica no banco: tudo num bloco que termina em ROLLBACK_TESTS. Telefones +5511900030xxx.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.como(p_uid uuid) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  set local role authenticated;
end $$;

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
  ug uuid := '00000000-0000-0000-0000-0000000030a2';  -- gestor
  u1 uuid := '00000000-0000-0000-0000-0000000030a3';  -- corretor 1
  u2 uuid := '00000000-0000-0000-0000-0000000030a4';  -- corretor 2
  c1 uuid := '00000000-0000-0000-0000-0000000030c1';
  c2 uuid := '00000000-0000-0000-0000-0000000030c2';
  a1 uuid; a2 uuid; a3 uuid; a4 uuid; a5 uuid;
  d0 constant timestamptz := '2020-03-01 12:00:00+00';
  jan text := '''production'', ''2020-03-01 00:00+00'', ''2020-03-02 00:00+00''';
begin
  begin
    out := out || extensions.plan(13);

    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t30@example.invalid'),
      (u1, 'authenticated', 'authenticated', 'c1-t30@example.invalid'),
      (u2, 'authenticated', 'authenticated', 'c2-t30@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ativo) values
      (c1, 'Corretor Um T30', '+5511900030801', u1, true),
      (c2, 'Corretor Dois T30', '+5511900030802', u2, true);
    insert into public.profiles(user_id, role, corretor_id) values
      (ug, 'gestor', null), (u1, 'corretor', c1), (u2, 'corretor', c2);

    a1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900030001', 'nome', 'Ana T30', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a2 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900030002', 'nome', 'Bia T30', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a3 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900030003', 'nome', 'Caio T30', 'origem', 'form')) ->> 'atendimento_id')::uuid;
    a4 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900030004', 'nome', 'Davi T30', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a5 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900030005', 'nome', 'Eva T30', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;

    -- a1: c1 nao confirmou e o lead foi redistribuido para c2, que ainda esta no prazo do print
    update public.atend_atendimentos set env = 'production', entrada_em = d0, status = 'aceito', corretor_id = c2,
      distribuicao_iniciada_em = d0, aceito_em = d0 + interval '2 minutes' where id = a1;
    -- a2: c1 tem ocorrencia nao_confirmou E comprovacao vencida sem imagem (nao pode contar duas vezes)
    update public.atend_atendimentos set env = 'production', entrada_em = d0, status = 'aceito', corretor_id = c1,
      distribuicao_iniciada_em = d0, aceito_em = d0 + interval '30 seconds' where id = a2;
    -- a3 (form): so comprovacao vencida sem imagem
    update public.atend_atendimentos set env = 'production', entrada_em = d0, status = 'aceito', corretor_id = c1,
      distribuicao_iniciada_em = d0, aceito_em = d0 + interval '30 seconds' where id = a3;
    -- a4: convite ainda aberto, comprovacao no prazo
    update public.atend_atendimentos set env = 'production', entrada_em = d0, status = 'aceito', corretor_id = c1,
      distribuicao_iniciada_em = d0, aceito_em = d0 + interval '30 seconds' where id = a4;
    -- a5: staging com nao_confirmou (nao entra em producao)
    update public.atend_atendimentos set entrada_em = d0, corretor_id = c1 where id = a5;

    insert into public.atend_comprovacoes(atendimento_id, corretor_id, pedida_em, vence_em) values
      (a1, c2, d0 + interval '2 minutes', '2031-01-01 00:00:00+00'),
      (a2, c1, d0 + interval '30 seconds', d0 + interval '10 minutes'),
      (a3, c1, d0 + interval '30 seconds', d0 + interval '10 minutes'),
      (a4, c1, d0 + interval '30 seconds', '2031-01-01 00:00:00+00');
    insert into public.atend_ocorrencias(atendimento_id, corretor_id, tipo, ocorrida_em, status) values
      (a1, c1, 'nao_confirmou', d0 + interval '1 minute', 'registrada'),
      (a2, c1, 'nao_confirmou', d0 + interval '1 minute', 'registrada'),
      (a5, c1, 'nao_confirmou', d0, 'registrada');

    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, enviado_em, vence_em, respondido_em, resultado) values
      (a1, c1, 1, d0, d0 + interval '60 seconds', d0 + interval '20 seconds', 'aceitou'),
      (a1, c2, 2, d0 + interval '90 seconds', d0 + interval '150 seconds', d0 + interval '120 seconds', 'aceitou'),
      (a2, c1, 1, d0 + interval '10 seconds', d0 + interval '70 seconds', d0 + interval '70 seconds', 'expirou'),
      (a3, c1, 1, d0 + interval '20 seconds', d0 + interval '80 seconds', d0 + interval '30 seconds', 'recusou'),
      (a5, c1, 1, d0, d0 + interval '60 seconds', d0 + interval '10 seconds', 'aceitou');
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, enviado_em, vence_em) values
      (a4, c1, 1, d0 + interval '30 seconds', '2031-01-01 00:00:00+00');

    -- ===== (a) sem_comprovacao =====
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s)->>''sem_comprovacao'')', jan)), '3',
      'sem_comprovacao: a1 (nao_confirmou, redistribuido), a2 (as duas coisas, conta uma vez) e a3 (so vencida); a4 e o staging nao contam');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, %L)->>''sem_comprovacao'')', jan, c1)), '3',
      'sem_comprovacao: filtro do corretor da ocorrencia (c1) traz a1, mesmo ele nao sendo o dono atual');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, %L)->>''sem_comprovacao'')', jan, c2)), '0',
      'sem_comprovacao: c2 e dono de a1 mas esta no prazo e a ocorrencia e de c1');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, null, ''form'')->>''sem_comprovacao'')', jan)), '1',
      'sem_comprovacao: filtro de origem restringe (so a3)');
    out := out || extensions.is(pg_temp.valor(ug, 'select (public.atend_resumo(''staging'', ''2020-03-01'', ''2020-03-02'')->>''sem_comprovacao'')'), '1',
      'sem_comprovacao: staging conta so o proprio nao_confirmou');
    out := out || extensions.is(pg_temp.valor(ug, 'select (public.atend_resumo(''production'', ''2000-01-01'', ''2000-01-02'')->>''sem_comprovacao'')'), '0',
      'sem_comprovacao: periodo vazio da 0');

    -- ===== (b) atend_meus_convites =====
    out := out || extensions.is(pg_temp.erro(ug, 'select * from public.atend_meus_convites()'), '42501', 'convites: quem nao e corretor recebe 42501');
    out := out || extensions.is(has_function_privilege('anon', 'public.atend_meus_convites(timestamptz,timestamptz)', 'execute')
        or has_function_privilege('public', 'public.atend_meus_convites(timestamptz,timestamptz)', 'execute'), false, 'convites: anon e PUBLIC nao executam');
    out := out || extensions.is(pg_temp.valor(u1, 'select count(*) from public.atend_meus_convites()'), '4',
      'convites: c1 ve os 4 de producao (aceito, vencido, recusado, aguardando), sem o de staging');
    out := out || extensions.is(pg_temp.valor(u2, 'select count(*) from public.atend_meus_convites()'), '1', 'convites: c2 ve so o proprio');
    out := out || extensions.is(pg_temp.valor(u1, 'select string_agg(coalesce(resultado, ''aberto''), '','' order by enviado_em desc) from public.atend_meus_convites()'),
      'aberto,recusou,expirou,aceitou', 'convites: do mais recente para o mais antigo, aberto sem resultado');
    out := out || extensions.is(pg_temp.valor(u1, 'select count(*) from public.atend_meus_convites(''2020-03-01 12:00:25+00'', null)'), '1',
      'convites: p_de filtra pelo envio (so o aberto, enviado em 12:00:30)');
    out := out || extensions.is(pg_temp.valor(u1, 'select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = ''public'' and p.proname = ''atend_meus_convites'' and p.proargnames::text ~ ''(nome|telefone)'''), '0',
      'convites: nenhum campo de nome ou telefone do lead');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
