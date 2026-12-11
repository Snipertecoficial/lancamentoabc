-- IA de leads Fase 3 / Tarefa 5: resumo do gestor e perfil do corretor (pgTAP).
-- Self-contained, nada fica no banco: tudo num bloco que termina em ROLLBACK_TESTS. Telefones +5511900025xxx.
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
  ug uuid := '00000000-0000-0000-0000-0000000025a2';  -- gestor
  u1 uuid := '00000000-0000-0000-0000-0000000025a3';  -- corretor 1
  u2 uuid := '00000000-0000-0000-0000-0000000025a4';  -- corretor 2
  u3 uuid := '00000000-0000-0000-0000-0000000025a5';  -- corretor 3 (sem nada)
  c1 uuid := '00000000-0000-0000-0000-0000000025c1';
  c2 uuid := '00000000-0000-0000-0000-0000000025c2';
  c3 uuid := '00000000-0000-0000-0000-0000000025c3';
  a1 uuid; a2 uuid; a3 uuid; a4 uuid; a5 uuid; a6 uuid; a7 uuid; a8 uuid; a9 uuid; a10 uuid; a11 uuid;
  d0 constant text := '2020-03-01 12:00:00+00';
  jan text := '''production'', ''2020-03-01 00:00+00'', ''2020-03-02 00:00+00''';
  k1 uuid; k2 uuid;
begin
  begin
    out := out || extensions.plan(25);

    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t25@example.invalid'),
      (u1, 'authenticated', 'authenticated', 'c1-t25@example.invalid'),
      (u2, 'authenticated', 'authenticated', 'c2-t25@example.invalid'),
      (u3, 'authenticated', 'authenticated', 'c3-t25@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ativo) values
      (c1, 'Corretor Um T25', '+5511900025801', u1, true),
      (c2, 'Corretor Dois T25', '+5511900025802', u2, true),
      (c3, 'Corretor Tres T25', '+5511900025803', u3, true);
    insert into public.profiles(user_id, role, corretor_id) values
      (ug, 'gestor', null), (u1, 'corretor', c1), (u2, 'corretor', c2), (u3, 'corretor', c3);

    a1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025001', 'nome', 'Ana T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a2 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025002', 'nome', 'Bia T25', 'origem', 'form')) ->> 'atendimento_id')::uuid;
    a3 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025003', 'nome', 'Caio T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a4 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025004', 'nome', 'Davi T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a5 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025005', 'nome', 'Eva T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a6 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025006', 'nome', 'Fabio T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;

    a7 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025007', 'nome', 'Gil T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a8 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025008', 'nome', 'Hana T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a9 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025009', 'nome', 'Ivo T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a10 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025010', 'nome', 'Jose T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a11 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900025011', 'nome', 'Kleber T25', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;

    -- a7, a8, a9: aceitos em 30 s, sem comprovado_em; so diferem na comprovacao (inseridas abaixo)
    update public.atend_atendimentos set env = 'production', entrada_em = d0::timestamptz, status = 'aceito',
      distribuicao_iniciada_em = d0::timestamptz, aceito_em = d0::timestamptz + interval '30 seconds',
      corretor_id = case id when a7 then c1 when a8 then c2 else c1 end where id in (a7, a8, a9);
    -- a10, a11: outra janela (2021-03-01), para provar o arredondamento da media: convites de 10 s e 11 s
    update public.atend_atendimentos set env = 'production', entrada_em = '2021-03-01 12:00:00+00'::timestamptz, corretor_id = c3,
      status = 'aceito', distribuicao_iniciada_em = '2021-03-01 12:00:00+00'::timestamptz,
      aceito_em = '2021-03-01 12:00:30+00'::timestamptz where id in (a10, a11);

    -- a1: whatsapp, c1, distribuido 12:00:00, aceito 12:00:30, comprovado 12:05:30; convite aceito em 12 s
    update public.atend_atendimentos set env = 'production', entrada_em = d0::timestamptz, corretor_id = c1, status = 'comprovado',
      distribuicao_iniciada_em = d0::timestamptz, aceito_em = d0::timestamptz + interval '30 seconds',
      comprovado_em = d0::timestamptz + interval '330 seconds' where id = a1;
    -- a2: form, c2, distribuido, aceito 12:01:30, sem comprovacao (prazo vencido); c1 expirou antes, c2 aceitou em 20 s
    update public.atend_atendimentos set env = 'production', entrada_em = d0::timestamptz, corretor_id = c2, status = 'aceito',
      distribuicao_iniciada_em = d0::timestamptz, aceito_em = d0::timestamptz + interval '90 seconds' where id = a2;
    -- a3: whatsapp, distribuido, ninguem aceitou; c1 recusou; voltou a roleta (evento)
    update public.atend_atendimentos set env = 'production', entrada_em = d0::timestamptz, status = 'prioritario',
      distribuicao_iniciada_em = d0::timestamptz where id = a3;
    -- a4: so recebido
    update public.atend_atendimentos set env = 'production', entrada_em = d0::timestamptz where id = a4;
    -- a5: staging dentro da janela
    update public.atend_atendimentos set entrada_em = d0::timestamptz, distribuicao_iniciada_em = d0::timestamptz where id = a5;
    -- a6: producao, mas entrou antes da janela
    update public.atend_atendimentos set env = 'production', entrada_em = '2020-02-28 12:00:00+00'::timestamptz, corretor_id = c1,
      status = 'aceito', distribuicao_iniciada_em = '2020-02-28 12:00:00+00'::timestamptz,
      aceito_em = '2020-02-28 12:00:05+00'::timestamptz where id = a6;

    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, enviado_em, vence_em, respondido_em, resultado) values
      (a1, c1, 1, d0::timestamptz, d0::timestamptz + interval '60 seconds', d0::timestamptz + interval '12 seconds', 'aceitou'),
      (a2, c1, 1, d0::timestamptz, d0::timestamptz + interval '60 seconds', d0::timestamptz + interval '60 seconds', 'expirou'),
      (a2, c2, 2, d0::timestamptz + interval '70 seconds', d0::timestamptz + interval '130 seconds', d0::timestamptz + interval '90 seconds', 'aceitou'),
      (a3, c1, 1, d0::timestamptz, d0::timestamptz + interval '60 seconds', d0::timestamptz + interval '30 seconds', 'recusou'),
      (a6, c1, 1, '2020-02-28 12:00:00+00'::timestamptz, '2020-02-28 12:01:00+00'::timestamptz, '2020-02-28 12:00:05+00'::timestamptz, 'aceitou'),
      (a7, c1, 1, d0::timestamptz, d0::timestamptz + interval '60 seconds', d0::timestamptz + interval '40 seconds', 'aceitou'),
      (a10, c3, 1, '2021-03-01 12:00:00+00'::timestamptz, '2021-03-01 12:01:00+00'::timestamptz, '2021-03-01 12:00:10+00'::timestamptz, 'aceitou'),
      (a11, c3, 1, '2021-03-01 12:00:00+00'::timestamptz, '2021-03-01 12:01:00+00'::timestamptz, '2021-03-01 12:00:11+00'::timestamptz, 'aceitou');
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, pedida_em, vence_em) values
      (a1, c1, d0::timestamptz + interval '30 seconds', d0::timestamptz + interval '10 minutes'),
      (a2, c2, d0::timestamptz + interval '90 seconds', d0::timestamptz + interval '10 minutes');
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, pedida_em, vence_em, recebida_em) values
      (a7, c1, d0::timestamptz + interval '30 seconds', d0::timestamptz + interval '10 minutes', d0::timestamptz + interval '100 seconds');  -- print recebido, sem decisao: nao conta
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, pedida_em, vence_em) values
      (a8, c1, d0::timestamptz, d0::timestamptz + interval '5 minutes'),                    -- antiga, de outro corretor, vencida
      (a8, c2, d0::timestamptz + interval '30 seconds', '2031-01-01 00:00:00+00'::timestamptz), -- do dono atual, dentro do prazo
      (a9, c1, d0::timestamptz + interval '30 seconds', '2031-01-01 00:00:00+00'::timestamptz); -- do dono atual, dentro do prazo
    insert into public.atend_eventos(atendimento_id, tipo, ator, dados) values (a3, 'devolvido_roleta', 'gestor', '{}'::jsonb);

    insert into public.atend_ocorrencias(atendimento_id, corretor_id, tipo, ocorrida_em, status) values
      (a2, c1, 'nao_aceitou', d0::timestamptz + interval '1 minute', 'registrada'),
      (a3, c1, 'recusou', d0::timestamptz + interval '2 minutes', 'registrada'),
      (a1, c1, 'recusou', d0::timestamptz + interval '3 minutes', 'registrada'),
      (a3, c1, 'recusou', d0::timestamptz + interval '4 minutes', 'confirmada'),
      (a6, c1, 'recusou', '2020-02-28 12:00:00+00'::timestamptz, 'registrada'),   -- fora do periodo
      (a5, c1, 'nao_aceitou', d0::timestamptz, 'registrada');                      -- staging

    -- ===== permissoes e entrada =====
    out := out || extensions.is(pg_temp.erro(u1, format('select public.atend_resumo(%s)', jan)), '42501', 'resumo: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, format('select public.atend_perfil_corretor(%L, %s)', c1, jan)), '42501', 'perfil: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_resumo(%s)', jan)), 'ok', 'resumo: gestor executa');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_resumo(''dev'', ''2020-03-01'', ''2020-03-02'')'), '22023', 'resumo: env invalido da 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_resumo(''production'', ''2020-03-02'', ''2020-03-02'')'), '22023', 'resumo: p_de >= p_ate da 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_perfil_corretor(%L, %s)', gen_random_uuid(), jan)), '22023', 'perfil: corretor inexistente da 22023');
    out := out || extensions.is(has_function_privilege('anon', 'public.atend_resumo(text,timestamptz,timestamptz,uuid,text)', 'execute')
        or has_function_privilege('public', 'public.atend_resumo(text,timestamptz,timestamptz,uuid,text)', 'execute'), false, 'resumo: anon e PUBLIC nao executam');
    out := out || extensions.is(has_function_privilege('anon', 'public.atend_perfil_corretor(uuid,text,timestamptz,timestamptz)', 'execute')
        or has_function_privilege('public', 'public.atend_perfil_corretor(uuid,text,timestamptz,timestamptz)', 'execute'), false, 'perfil: anon e PUBLIC nao executam');

    -- ===== periodo vazio =====
    out := out || extensions.is(pg_temp.valor(ug, 'select public.atend_resumo(''production'', ''2000-01-01'', ''2000-01-02'')::text'),
      ('{"recebidos":0,"distribuidos":0,"aceitos":0,"comprovados":0,"sem_aceite":0,"sem_comprovacao":0,"redistribuidos":0,'
       '"velocidade_corretor_s":{"media":null,"mediana":null},"espera_lead_s":{"media":null,"mediana":null},'
       '"primeiro_contato_s":{"media":null,"mediana":null}}')::jsonb::text,
      'resumo: periodo vazio tem contagens 0 e tempos null');

    -- ===== cenario =====
    out := out || extensions.is(pg_temp.valor(ug, format('select public.atend_resumo(%s)::text', jan)),
      ('{"recebidos":7,"distribuidos":6,"aceitos":5,"comprovados":1,"sem_aceite":1,"sem_comprovacao":1,"redistribuidos":2,'
       '"velocidade_corretor_s":{"media":24,"mediana":20},"espera_lead_s":{"media":42,"mediana":30},'
       '"primeiro_contato_s":{"media":300,"mediana":300}}')::jsonb::text,
      'resumo: contagens e tempos batem com o cenario');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s)->''velocidade_corretor_s''->>''media'')', jan)), '24', 'resumo: velocidade media 24 s (12, 20 e 40)');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s)->''velocidade_corretor_s''->>''mediana'')', jan)), '20', 'resumo: velocidade mediana 20 s, diferente da media');
    out := out || extensions.is(pg_temp.valor(ug, 'select (public.atend_resumo(''production'', ''2021-03-01'', ''2021-03-02'')->''velocidade_corretor_s'')::text'),
      '{"media":11,"mediana":11}'::jsonb::text, 'resumo: media 10,5 s arredonda para 11 s inteiros');

    out := out || extensions.is(pg_temp.valor(ug, 'select (public.atend_resumo(''production'', ''2020-02-27'', ''2020-02-29'')->>''recebidos'')'), '1',
      'resumo: so conta quem entrou no periodo (a6 aparece so na janela dele)');
    out := out || extensions.is(pg_temp.valor(ug, 'select (public.atend_resumo(''staging'', ''2020-03-01'', ''2020-03-02'')->>''recebidos'')'), '1',
      'resumo: staging ve so o proprio atendimento');
    out := out || extensions.is(pg_temp.valor(ug, 'select (public.atend_resumo(''staging'', ''2020-03-01'', ''2020-03-02'')->>''aceitos'')'), '0',
      'resumo: staging nao enxerga os aceitos de producao');

    -- ===== filtros =====
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, %L)->>''recebidos'')', jan, c1)), '3', 'resumo: filtro de corretor restringe');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, null, ''form'')->>''recebidos'')', jan)), '1', 'resumo: filtro de origem restringe');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, %L, ''form'')->>''recebidos'')', jan, c1)), '0', 'resumo: os dois filtros juntos se somam');

    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, %L)->>''sem_comprovacao'')', jan, c1)), '0',
      'sem_comprovacao: print recebido sem decisao (a7) e comprovacao ainda no prazo (a9) nao contam');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_resumo(%s, %L)->>''sem_comprovacao'')', jan, c2)), '1',
      'sem_comprovacao: so a2 conta; a8 tem comprovacao vencida de outro corretor, mas a do dono atual esta no prazo');

    -- ===== perfil =====
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_perfil_corretor(%L, %s)->''convites'')::text', c1, jan)),
      '{"recebidos":4,"aceitos":2,"recusados":1,"expirados":1}'::jsonb::text, 'perfil: convites contados por resultado, so do periodo');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_perfil_corretor(%L, %s)->''ocorrencias'')::text', c1, jan)),
      '[{"tipo":"nao_aceitou","status":"registrada","n":1},{"tipo":"recusou","status":"confirmada","n":1},{"tipo":"recusou","status":"registrada","n":2}]'::jsonb::text,
      'perfil: ocorrencias por tipo e status, so do periodo e do env');
    out := out || extensions.is(pg_temp.valor(ug, format('select public.atend_perfil_corretor(%L, %s)::text', c3, jan)),
      '{"convites":{"recebidos":0,"aceitos":0,"recusados":0,"expirados":0},"ocorrencias":[]}'::jsonb::text, 'perfil: corretor sem movimento fica zerado');
    out := out || extensions.is(pg_temp.valor(ug, format('select (public.atend_perfil_corretor(%L, %s)->''convites'')::text', c2, jan)),
      '{"recebidos":1,"aceitos":1,"recusados":0,"expirados":0}'::jsonb::text, 'perfil: outro corretor tem a propria contagem');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
