-- IA de leads Fase 3 / Tarefa 3: devolver a roleta e corretor anterior fora da proxima volta (pgTAP).
-- Self-contained, nada fica no banco: tudo num bloco que termina em ROLLBACK_TESTS. Telefones +5511900023xxx, env 'staging'.
create extension if not exists pgtap with schema extensions;

-- simula o JWT de um usuario e deixa o papel authenticated ate o proximo reset role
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

-- devolve a roleta como o usuario e devolve o jsonb da funcao
create or replace function pg_temp.devolver(p_uid uuid, p_at uuid, p_obs text) returns jsonb
language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.como(p_uid);
  r := public.atend_devolver_roleta(p_at, p_obs);
  reset role;
  return r;
end $$;

-- atendimento novo (lead proprio) ja aceito pelo corretor, no ciclo 1, sem convite nem comprovacao
create or replace function pg_temp.mkat(p_fone text, p_corretor uuid) returns uuid
language plpgsql as $$
declare v_at uuid;
begin
  v_at := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone,
            'nome', 'Cliente T23', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
  update public.atend_atendimentos
    set status = 'aceito', corretor_id = p_corretor, ciclo = 1, aceito_em = now() - interval '1 hour'
    where id = v_at;
  return v_at;
end $$;

-- ninguem ocupado: fecha convites abertos e vence comprovacoes pendentes dos corretores do teste
create or replace function pg_temp.livres() returns void
language plpgsql as $$
begin
  update public.atend_convites set respondido_em = now(), resultado = 'recusou'
    where respondido_em is null and corretor_id in (select id from public.atend_corretores where nome like '% T23');
  update public.atend_comprovacoes set vence_em = now() - interval '1 second'
    where recebida_em is null and vence_em > now()
      and corretor_id in (select id from public.atend_corretores where nome like '% T23');
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ug uuid := '00000000-0000-0000-0000-0000000023a1';  -- gestor
  u1 uuid := '00000000-0000-0000-0000-0000000023a2';  -- corretor 1 (o dono que perde o lead)
  c1 uuid := '00000000-0000-0000-0000-0000000023c1';
  c2 uuid := '00000000-0000-0000-0000-0000000023c2';
  c3 uuid := '00000000-0000-0000-0000-0000000023c3';
  g1 text := '+5511900023091';
  obs text := 'cliente pediu outro corretor, fone 11 98765-4321';
  atp uuid; ata uuid; atx uuid; atb uuid; atc uuid; ate uuid; atf uuid; atg uuid;
  ka uuid; kc uuid;
  r jsonb;
  v_n int;
begin
  begin
    out := out || extensions.plan(48);

    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t23@example.invalid'),
      (u1, 'authenticated', 'authenticated', 'c1-t23@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ativo, ordem) values
      (c1, 'Corretor Um T23', '+5511900023801', u1, true, 1),
      (c2, 'Corretor Dois T23', '+5511900023802', null, true, 2),
      (c3, 'Corretor Tres T23', '+5511900023803', null, true, 3);
    insert into public.profiles(user_id, role, corretor_id) values (ug, 'gestor', null), (u1, 'corretor', c1);
    update public.atend_config set gestores_whatsapp = array[g1], horario_operacao = null;

    -- ===== permissoes e entrada =====
    atp := pg_temp.mkat('+5511900023001', c1);
    out := out || extensions.is(pg_temp.erro(u1, format('select public.atend_devolver_roleta(%L, %L)', atp, 'quero devolver')), '42501',
      'devolver: corretor (mesmo o dono) recebe 42501');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, '')), '22023',
      'devolver: obs vazia da 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, '   ')), '22023',
      'devolver: obs so com espacos da 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, null)', atp)), '22023',
      'devolver: obs nula da 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', gen_random_uuid(), 'x')), '22023',
      'devolver: atendimento inexistente da 22023');
    update public.atend_atendimentos set status = 'concluido', concluido_em = now() where id = atp;
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, 'x')), '22023',
      'devolver: concluido da 22023');
    update public.atend_atendimentos set status = 'encerrado_auto' where id = atp;
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, 'x')), '22023',
      'devolver: encerrado_auto da 22023');
    update public.atend_atendimentos set status = 'novo', concluido_em = null where id = atp;
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, 'x')), '22023',
      'devolver: novo da 22023 (mesmo com corretor_id)');
    update public.atend_atendimentos set status = 'em_conversa' where id = atp;
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, 'x')), '22023',
      'devolver: em_conversa da 22023');
    update public.atend_atendimentos set status = 'distribuindo' where id = atp;
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, 'x')), '22023',
      'devolver: distribuindo da 22023');
    update public.atend_atendimentos set status = 'prioritario', prioritario = true, corretor_id = null where id = atp;
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', atp, 'x')), '22023',
      'devolver: atendimento sem dono da 22023');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = atp)
        + (select count(*)::int from public.atend_eventos where atendimento_id = atp and tipo = 'devolvido_roleta'), 0,
      'devolver: chamadas recusadas nao criam convite nem evento');

    -- ===== efeitos: aceito, convite aberto do dono em outro atendimento e comprovacao aberta neste =====
    ata := pg_temp.mkat('+5511900023002', c1);
    atx := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900023003',
              'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    update public.atend_atendimentos set status = 'distribuindo', ciclo = 1 where id = atx;
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, enviado_em, vence_em)
      values (atx, c1, 1, now(), now() + interval '30 seconds');
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em)
      values (ata, c1, now() + interval '1 hour') returning id into ka;
    update public.atend_roleta set ultimo_corretor_id = c3;   -- pela ordem o proximo seria c1

    r := pg_temp.devolver(ug, ata, obs);
    out := out || extensions.is((select corretor_id is null from public.atend_atendimentos where id = ata), true,
      'devolver: dono limpo');
    out := out || extensions.is((select contato_anterior_corretor_id from public.atend_atendimentos where id = ata), c1,
      'devolver: contato anterior = antigo dono');
    out := out || extensions.is((select status || '|' || prioritario::text from public.atend_atendimentos where id = ata), 'prioritario|true',
      'devolver: status prioritario e prioritario = true');
    out := out || extensions.is((select ciclo from public.atend_atendimentos where id = ata), 2, 'devolver: ciclo + 1');
    out := out || extensions.is((select (decidido_em is not null)::text || '|' || coalesce(decisao, 'sem decisao')
        from public.atend_comprovacoes where id = ka), 'true|sem decisao', 'devolver: comprovacao aberta encerrada sem decisao');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = ata and tipo = 'comprovacao_sem_efeito'
        and ator = 'gestor' and dados = jsonb_build_object('comprovacao_id', ka)), 1, 'devolver: evento comprovacao_sem_efeito');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = ata or corretor_id = c1), 0,
      'devolver: nenhuma ocorrencia');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = ata and tipo = 'status_alterado'
        and ator = 'gestor' and dados = jsonb_build_object('de', 'aceito', 'para', 'prioritario')), 1, 'devolver: evento status_alterado');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = ata and tipo = 'devolvido_roleta' and ator = 'gestor'),
      jsonb_build_object('corretor_anterior_id', c1, 'obs', 'cliente pediu outro corretor, fone [número]'),
      'devolver: evento devolvido_roleta com corretor anterior e obs mascarada');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = ata and dados::text like '%98765%'), 0,
      'devolver: telefone da obs nao aparece cru em evento nenhum');
    out := out || extensions.is((r -> 'distribuicao' ->> 'corretor_id')::uuid, c2, 'devolver: distribuicao devolve o convite para outro corretor');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = ata and respondido_em is null and ciclo = 2), c2,
      'devolver: convite novo aberto no ciclo 2 para c2');
    out := out || extensions.is((select parametros ->> 'contato_anterior' from public.atend_saida where atendimento_id = ata and template = 'convite_corretor'),
      'Corretor Um T23', 'devolver: proximo corretor e avisado do contato anterior');
    out := out || extensions.is((select respondido_em is null from public.atend_convites where atendimento_id = atx and corretor_id = c1), true,
      'devolver: convite do antigo dono em outro atendimento continua aberto');

    -- ===== corrida: segunda chamada no mesmo atendimento, ja sem dono =====
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_devolver_roleta(%L, %L)', ata, 'de novo')), '22023',
      'corrida: segunda devolucao no mesmo atendimento da 22023');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = ata), 1,
      'corrida: segunda devolucao nao cria convite novo');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = ata and tipo = 'devolvido_roleta'), 1,
      'corrida: segunda devolucao nao grava evento');

    -- ===== o anterior livre e proximo da ordem continua fora =====
    perform pg_temp.livres();
    atb := pg_temp.mkat('+5511900023004', c1);
    update public.atend_roleta set ultimo_corretor_id = c3;   -- c1 livre e proximo da ordem
    r := pg_temp.devolver(ug, atb, 'devolvido pelo gestor');
    out := out || extensions.is((r -> 'distribuicao' ->> 'corretor_id')::uuid, c2, 'anterior livre: convite pula c1 e vai para c2');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = atb and corretor_id = c1), 0,
      'anterior livre: nenhum convite para o corretor anterior');

    -- ===== a exclusao vale nas voltas seguintes deste atendimento (ciclo + 1, como a varredura faz) =====
    update public.atend_convites set respondido_em = now(), resultado = 'expirou'
      where atendimento_id = atb and respondido_em is null;
    update public.atend_atendimentos set ciclo = ciclo + 1, status = 'distribuindo', proximo_ciclo_em = null where id = atb;
    update public.atend_roleta set ultimo_corretor_id = c3;   -- c1 livre e de novo o proximo da ordem
    r := public.atend_convidar_proximo(atb);
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = atb and respondido_em is null and ciclo = 3), c2,
      'ciclo seguinte: convite do ciclo 3 vai para c2, o anterior continua fora');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = atb and corretor_id = c1), 0,
      'ciclo seguinte: ainda nenhum convite para o corretor anterior');

    -- ===== mesma regra pelo caminho existente: print rejeitado com redistribuir =====
    perform pg_temp.livres();
    atc := pg_temp.mkat('+5511900023005', c1);
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em, recebida_em, storage_path, resultado_auto)
      values (atc, c1, now() + interval '1 hour', now() - interval '1 minute', 'p23/c.jpg', 'invalido') returning id into kc;
    update public.atend_roleta set ultimo_corretor_id = c3;
    perform pg_temp.como(ug);
    r := public.atend_revisar_comprovacao(kc, 'rejeitada', true, 'print nao confere');
    reset role;
    out := out || extensions.is((r -> 'distribuicao' ->> 'corretor_id')::uuid, c2, 'rejeitar e redistribuir: convite vai para c2');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = atc and corretor_id = c1), 0,
      'rejeitar e redistribuir: nenhum convite para o corretor anterior');

    -- ===== devolver a partir de comprovado: os carimbos do dono anterior sao zerados =====
    perform pg_temp.livres();
    atg := pg_temp.mkat('+5511900023008', c1);
    update public.atend_atendimentos set status = 'comprovado', comprovado_em = now() - interval '30 minutes',
      cliente_respondeu_em = now() - interval '10 minutes' where id = atg;
    update public.atend_roleta set ultimo_corretor_id = c3;
    r := pg_temp.devolver(ug, atg, 'cliente sem retorno');
    out := out || extensions.is((select (comprovado_em is null)::text || '|' || (cliente_respondeu_em is null)::text
        from public.atend_atendimentos where id = atg), 'true|true', 'comprovado: comprovado_em e cliente_respondeu_em zerados');
    out := out || extensions.is((select status from public.atend_atendimentos where id = atg), 'prioritario', 'comprovado: status prioritario');
    out := out || extensions.is((r -> 'distribuicao' ->> 'corretor_id')::uuid, c2, 'comprovado: convite vai para outro corretor');

    -- ===== unico corretor ativo e o anterior: ninguem elegivel =====
    perform pg_temp.livres();
    update public.atend_corretores set ativo = false where id in (c2, c3);
    ate := pg_temp.mkat('+5511900023006', c1);
    update public.atend_roleta set ultimo_corretor_id = c3;
    r := pg_temp.devolver(ug, ate, 'so sobrou ele');
    out := out || extensions.is((r -> 'distribuicao' ->> 'sem_elegivel')::boolean, true, 'unico corretor: sem_elegivel');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = ate), 0,
      'unico corretor: nenhum convite');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = ate and template = 'alerta_gestor'
        and destino = g1), 1, 'unico corretor: alerta_gestor na saida');
    out := out || extensions.is((select status from public.atend_atendimentos where id = ate), 'prioritario', 'unico corretor: segue prioritario');

    -- ===== unico corretor e o anterior, com print pendente neste atendimento: nao espera por ele =====
    perform pg_temp.livres();
    atf := pg_temp.mkat('+5511900023007', c1);
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em) values (atf, c1, now() + interval '1 hour');
    r := pg_temp.devolver(ug, atf, 'print nao veio');
    out := out || extensions.is((r -> 'distribuicao' ->> 'sem_elegivel')::boolean, true,
      'unico corretor com print pendente: sem_elegivel (nao aguardando_corretor)');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = atf and template = 'alerta_gestor'
        and destino = g1), 1, 'unico corretor com print pendente: alerta_gestor na saida');

    -- ===== grants =====
    out := out || extensions.is(has_function_privilege('anon', 'public.atend_devolver_roleta(uuid, text)', 'execute')
        or has_function_privilege('public', 'public.atend_devolver_roleta(uuid, text)', 'execute'), false,
      'devolver: anon e PUBLIC nao executam');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.oid = 'public.atend_devolver_roleta(uuid, text)'::regprocedure
        and has_function_privilege('authenticated', p.oid, 'execute') and has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']), 1,
      'devolver: authenticated e service_role executam, security definer com search_path vazio');
    out := out || extensions.is(has_function_privilege('authenticated', 'public.atend_convidar_proximo(uuid)', 'execute')
        or has_function_privilege('anon', 'public.atend_convidar_proximo(uuid)', 'execute'), false,
      'convidar_proximo: segue sem execute para authenticated e anon');
    out := out || extensions.is(has_function_privilege('service_role', 'public.atend_convidar_proximo(uuid)', 'execute'), true,
      'convidar_proximo: service_role segue executando');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
