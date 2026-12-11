-- IA de leads Fase 3 / Tarefa 4: cadastro de corretor, configuracao e resposta de lacuna pelo painel (pgTAP).
-- Self-contained, nada fica no banco: tudo num bloco que termina em ROLLBACK_TESTS. Telefones +5511900024xxx.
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
  ug uuid := '00000000-0000-0000-0000-0000000024a2';  -- gestor
  ua uuid := '00000000-0000-0000-0000-0000000024a1';  -- admin
  u1 uuid := '00000000-0000-0000-0000-0000000024a3';  -- corretor
  c1 uuid := '00000000-0000-0000-0000-0000000024c1';
  cx uuid := '00000000-0000-0000-0000-0000000024c2';  -- corretor sem atendimento
  n1 uuid; n2 uuid;
  at1 uuid; at2 uuid; at3 uuid; at4 uuid; at5 uuid;
  l1 bigint; l2 bigint;
  v_antes timestamptz := now() - interval '1 day';
  v_cfg0 jsonb;
  v_ev jsonb;
  v_lim record;
begin
  begin
    out := out || extensions.plan(98);

    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t24@example.invalid'),
      (ua, 'authenticated', 'authenticated', 'admin-t24@example.invalid'),
      (u1, 'authenticated', 'authenticated', 'c1-t24@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ativo) values
      (c1, 'Corretor Um T24', '+5511900024801', u1, true),
      (cx, 'Corretor Sem Lead T24', '+5511900024802', null, true);
    insert into public.profiles(user_id, role, corretor_id) values
      (ug, 'gestor', null), (ua, 'admin', null), (u1, 'corretor', c1);

    -- ===== corretor nao executa nenhuma das seis (42501); anon e PUBLIC tambem nao =====
    out := out || extensions.is(pg_temp.erro(u1, 'select public.atend_corretor_salvar(''{"nome":"Fulano T24","whatsapp_e164":"+5511900024899"}''::jsonb)'), '42501', 'salvar: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, format('select public.atend_corretores_reordenar(array[%L]::uuid[])', c1)), '42501', 'reordenar: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, 'select public.atend_config_ler()'), '42501', 'config_ler: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, 'select public.atend_config_salvar(''{"max_ciclos":4}''::jsonb)'), '42501', 'config_salvar: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, 'select public.atend_lacuna_responder(1, ''Resposta qualquer'')'), '42501', 'lacuna_responder: corretor recebe 42501');
    out := out || extensions.is(pg_temp.erro(u1, format('select * from public.atend_corretor_abertos(%L)', c1)), '42501', 'abertos: corretor recebe 42501');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_corretor_salvar', 'atend_corretores_reordenar', 'atend_config_ler', 'atend_config_salvar',
                          'atend_lacuna_responder', 'atend_corretor_abertos')
        and has_function_privilege('authenticated', p.oid, 'execute') and has_function_privilege('service_role', p.oid, 'execute')
        and not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('public', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']), 6,
      'grants: as seis sao security definer, search_path vazio, authenticated e service_role executam, anon e PUBLIC nao');

    -- ===== atend_corretor_salvar: criar =====
    perform pg_temp.como(ug);
    n1 := public.atend_corretor_salvar(jsonb_build_object('nome', '  Maria Nova T24  ', 'whatsapp_e164', '+5511900024811'));
    n2 := public.atend_corretor_salvar(jsonb_build_object('nome', 'Joao Pleno T24', 'whatsapp_e164', '+5511900024812', 'ordem', 7,
      'ativo', false, 'plantao', true, 'disponibilidade', '{"seg":[["08:00","18:00"]]}'::jsonb));
    reset role;
    out := out || extensions.is((select nome || '|' || whatsapp_e164 || '|' || ativo || '|' || ordem || '|' || plantao || '|' || coalesce(disponibilidade::text, 'nulo') || '|' || coalesce(user_id::text, 'nulo')
        from public.atend_corretores where id = n1),
      'Maria Nova T24|+5511900024811|true|0|false|nulo|nulo', 'salvar: cria com nome aparado e defaults da tabela');
    out := out || extensions.is((select ordem || '|' || ativo || '|' || plantao || '|' || (disponibilidade -> 'seg' -> 0 ->> 1)
        from public.atend_corretores where id = n2), '7|false|true|18:00', 'salvar: cria com todos os campos enviados');
    out := out || extensions.is((select ator || '|' || (atendimento_id is null) from public.atend_eventos
        where tipo = 'corretor_salvo' and dados ->> 'corretor_id' = n1::text), 'gestor|true', 'salvar: evento corretor_salvo com ator gestor e sem atendimento');
    out := out || extensions.is((select dados from public.atend_eventos where tipo = 'corretor_salvo' and dados ->> 'corretor_id' = n2::text),
      jsonb_build_object('corretor_id', n2, 'campos', jsonb_build_array('nome', 'ordem', 'ativo', 'plantao', 'disponibilidade')),
      'salvar: evento da criacao lista os campos enviados, sem o WhatsApp');

    -- ===== atend_corretor_salvar: editar so as chaves enviadas =====
    perform pg_temp.como(ua);
    perform public.atend_corretor_salvar(jsonb_build_object('id', n2, 'nome', 'Joao Senior T24', 'ordem', 9));
    reset role;
    out := out || extensions.is((select nome || '|' || whatsapp_e164 || '|' || ordem || '|' || ativo || '|' || plantao || '|' || (disponibilidade -> 'seg' -> 0 ->> 0)
        from public.atend_corretores where id = n2),
      'Joao Senior T24|+5511900024812|9|false|true|08:00', 'salvar: edita so nome e ordem; o resto fica como estava');
    out := out || extensions.is((select dados from public.atend_eventos where tipo = 'corretor_salvo' and ator = 'admin'
        and dados ->> 'corretor_id' = n2::text),
      jsonb_build_object('corretor_id', n2, 'campos', jsonb_build_array('nome', 'ordem')),
      'salvar: evento da edicao (ator admin) lista corretor_id e so as chaves enviadas');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where tipo = 'corretor_salvo' and dados::text like '%5511900024%'), 0,
      'salvar: o WhatsApp nunca vai para o evento');
    perform pg_temp.como(ug);
    perform public.atend_corretor_salvar(jsonb_build_object('id', n2, 'disponibilidade', null));
    perform public.atend_corretor_salvar(jsonb_build_object('id', n2, 'ativo', true));
    reset role;
    out := out || extensions.is((select coalesce(disponibilidade::text, 'nulo') || '|' || ativo from public.atend_corretores where id = n2), 'nulo|true',
      'salvar: disponibilidade null limpa a janela (sempre) e ativo e editavel');
    perform pg_temp.como(ug);
    perform public.atend_corretor_salvar(jsonb_build_object('id', n2, 'whatsapp_e164', '+5511900024813'));
    reset role;
    out := out || extensions.is((select whatsapp_e164 from public.atend_corretores where id = n2), '+5511900024813', 'salvar: o WhatsApp tambem se edita');

    -- ===== atend_corretor_salvar: erros =====
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Outro T24","whatsapp_e164":"+5511900024811"}''::jsonb)'), '23505',
      'salvar: WhatsApp repetido na criacao -> 23505');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_corretor_salvar(jsonb_build_object(''id'', %L, ''whatsapp_e164'', ''+5511900024811''))', n2)), '23505',
      'salvar: WhatsApp repetido na edicao -> 23505');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"A","whatsapp_e164":"+5511900024820"}''::jsonb)'), '22023', 'salvar: nome de 1 caractere -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"   ","whatsapp_e164":"+5511900024820"}''::jsonb)'), '22023', 'salvar: nome so de espacos -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_corretor_salvar(jsonb_build_object(''nome'', %L, ''whatsapp_e164'', ''+5511900024820''))', repeat('x', 81))), '22023', 'salvar: nome de 81 caracteres -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_corretor_salvar(jsonb_build_object(''nome'', %L, ''whatsapp_e164'', ''+5511900024820''))', repeat('x', 80))), 'ok', 'salvar: nome de 80 caracteres passa');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"5511900024821"}''::jsonb)'), '22023', 'salvar: WhatsApp sem + -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"+5511900024"}''::jsonb)'), '22023', 'salvar: WhatsApp curto demais -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"+0511900024821"}''::jsonb)'), '22023', 'salvar: WhatsApp comecando com 0 -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"+55 11 90002 4821"}''::jsonb)'), '22023', 'salvar: WhatsApp com espacos -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"+5511900024822","ordem":-1}''::jsonb)'), '22023', 'salvar: ordem negativa -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"+5511900024822","ordem":"2"}''::jsonb)'), '22023', 'salvar: ordem que nao e numero -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"+5511900024822","ativo":"sim"}''::jsonb)'), '22023', 'salvar: ativo que nao e booleano -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Mais T24","whatsapp_e164":"+5511900024822","disponibilidade":{"seg":[["18:00","08:00"]]}}''::jsonb)'), '22023', 'salvar: disponibilidade invalida (gatilho) -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"whatsapp_e164":"+5511900024823"}''::jsonb)'), '22023', 'salvar: criar sem nome -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''{"nome":"Sem Zap T24"}''::jsonb)'), '22023', 'salvar: criar sem WhatsApp -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_corretor_salvar(jsonb_build_object(''id'', %L, ''nome'', ''Fantasma T24''))', gen_random_uuid())), '22023', 'salvar: editar id inexistente -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_corretor_salvar(jsonb_build_object(''id'', %L, ''user_id'', %L))', n2, ug)), '22023', 'salvar: chave fora da lista (user_id) -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretor_salvar(''[]''::jsonb)'), '22023', 'salvar: entrada que nao e objeto -> 22023');
    out := out || extensions.is((select count(*)::int from public.atend_corretores where whatsapp_e164 in ('+5511900024820', '+5511900024821', '+5511900024822', '+5511900024823')
        and nome <> repeat('x', 80)), 0, 'salvar: nenhuma tentativa invalida deixou corretor para tras');

    -- ===== atend_corretores_reordenar =====
    perform pg_temp.como(ug);
    perform public.atend_corretores_reordenar(array[n2, c1, n1]);
    reset role;
    out := out || extensions.is((select ordem from public.atend_corretores where id = n2) || '|' || (select ordem from public.atend_corretores where id = c1)
        || '|' || (select ordem from public.atend_corretores where id = n1), '10|20|30', 'reordenar: cada id ganha posicao x 10 na ordem do array');
    perform pg_temp.como(ug);
    perform public.atend_corretores_reordenar(array[n1, n2]);
    reset role;
    out := out || extensions.is((select ordem from public.atend_corretores where id = n1) || '|' || (select ordem from public.atend_corretores where id = n2)
        || '|' || (select ordem from public.atend_corretores where id = c1), '10|20|20',
      'reordenar: subconjunto muda so os ids enviados (o c1 fica como estava)');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_corretores_reordenar(array[%L, %L]::uuid[])', n2, gen_random_uuid())), '22023', 'reordenar: id inexistente -> 22023');
    out := out || extensions.is((select ordem from public.atend_corretores where id = n2), 20, 'reordenar: id inexistente nao aplica nada (n2 continua em 20)');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_corretores_reordenar(array[%L, %L]::uuid[])', n1, n1)), '22023', 'reordenar: id repetido -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_corretores_reordenar(null)'), '22023', 'reordenar: array nulo -> 22023');
    out := out || extensions.is((select ator || '|' || (dados -> 'corretor_ids' ->> 0) || '|' || (atendimento_id is null) from public.atend_eventos
        where tipo = 'corretores_reordenados' order by id limit 1),
      'gestor|' || n2 || '|true', 'reordenar: grava evento corretores_reordenados com os ids na ordem');

    -- ===== atend_config_ler =====
    perform pg_temp.como(ug);
    v_cfg0 := public.atend_config_ler();
    reset role;
    out := out || extensions.is((select array_agg(k order by k) from jsonb_object_keys(v_cfg0) k),
      array['gestores_whatsapp', 'horario_operacao', 'max_ciclos', 'pausa_ciclo_s', 'prazo_aceite_s', 'prazo_comprovacao_s', 'retorno_mesmo_corretor_dias'],
      'config_ler: devolve exatamente as sete chaves');
    out := out || extensions.is(v_cfg0 -> 'max_ciclos', to_jsonb((select max_ciclos from public.atend_config)), 'config_ler: o valor e o da tabela');
    out := out || extensions.is(jsonb_typeof(v_cfg0 -> 'gestores_whatsapp'), 'array', 'config_ler: gestores_whatsapp e array');

    -- ===== atend_config_salvar: faixas =====
    for v_lim in select * from (values
      ('prazo_aceite_s', 10, 300), ('prazo_comprovacao_s', 30, 600), ('max_ciclos', 1, 10),
      ('pausa_ciclo_s', 60, 3600), ('retorno_mesmo_corretor_dias', 1, 90)) t(chave, minimo, maximo) loop
      out := out || extensions.is(
        pg_temp.erro(ug, format('select public.atend_config_salvar(jsonb_build_object(%L, %s))', v_lim.chave, v_lim.minimo - 1)) || '|' ||
        pg_temp.erro(ug, format('select public.atend_config_salvar(jsonb_build_object(%L, %s))', v_lim.chave, v_lim.maximo + 1)),
        '22023|22023', 'config_salvar: ' || v_lim.chave || ' abaixo do minimo e acima do maximo -> 22023');
      out := out || extensions.is(
        pg_temp.erro(ug, format('select public.atend_config_salvar(jsonb_build_object(%L, %s))', v_lim.chave, v_lim.minimo)) || '|' ||
        pg_temp.erro(ug, format('select public.atend_config_salvar(jsonb_build_object(%L, %s))', v_lim.chave, v_lim.maximo)),
        'ok|ok', 'config_salvar: ' || v_lim.chave || ' aceita os dois limites');
    end loop;
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"max_ciclos":"3"}''::jsonb)'), '22023', 'config_salvar: numero em texto -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"max_ciclos":2.5}''::jsonb)'), '22023', 'config_salvar: numero fracionado -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"varredura_s":5}''::jsonb)'), '22023', 'config_salvar: chave fora da lista (varredura_s) -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"max_ciclos":4,"varredura_s":5}''::jsonb)'), '22023', 'config_salvar: uma chave fora da lista derruba a chamada inteira');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"horario_operacao":{"seg":[]}}''::jsonb)'), '22023', 'config_salvar: horario_operacao sem nenhuma janela -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"horario_operacao":{"seg":[["18:00","08:00"]]}}''::jsonb)'), '22023', 'config_salvar: horario_operacao invalido -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"gestores_whatsapp":["11900024831"]}''::jsonb)'), '22023', 'config_salvar: gestor fora do formato E.164 -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"gestores_whatsapp":"+5511900024831"}''::jsonb)'), '22023', 'config_salvar: gestores_whatsapp que nao e array -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{"gestores_whatsapp":[5511900024831]}''::jsonb)'), '22023', 'config_salvar: gestor que nao e texto -> 22023');

    -- ===== atend_config_salvar: grava so o enviado e registra antes/depois =====
    update public.atend_config set prazo_aceite_s = 30, prazo_comprovacao_s = 60, max_ciclos = 3, pausa_ciclo_s = 300,
      retorno_mesmo_corretor_dias = 30, horario_operacao = null, gestores_whatsapp = '{}';
    delete from public.atend_eventos where tipo = 'config_alterada';
    perform pg_temp.como(ug);
    perform public.atend_config_salvar('{"prazo_aceite_s":45,"max_ciclos":3}'::jsonb);
    reset role;
    out := out || extensions.is((select prazo_aceite_s || '|' || prazo_comprovacao_s || '|' || max_ciclos || '|' || pausa_ciclo_s || '|' || retorno_mesmo_corretor_dias from public.atend_config),
      '45|60|3|300|30', 'config_salvar: grava so as chaves enviadas');
    select dados into v_ev from public.atend_eventos where tipo = 'config_alterada' order by id desc limit 1;
    out := out || extensions.is(v_ev, '{"antes":{"prazo_aceite_s":30},"depois":{"prazo_aceite_s":45}}'::jsonb,
      'config_salvar: evento com antes/depois so das chaves que mudaram (max_ciclos igual fica de fora)');
    out := out || extensions.is((select ator || '|' || (atendimento_id is null) from public.atend_eventos where tipo = 'config_alterada' order by id desc limit 1), 'gestor|true',
      'config_salvar: evento com ator gestor e sem atendimento');
    perform pg_temp.como(ug);
    perform public.atend_config_salvar('{"prazo_aceite_s":45}'::jsonb);
    reset role;
    out := out || extensions.is((select count(*)::int from public.atend_eventos where tipo = 'config_alterada'), 1, 'config_salvar: salvar o mesmo valor nao gera evento');

    perform pg_temp.como(ug);
    perform public.atend_config_salvar('{"gestores_whatsapp":["+5511900024831","+5511900024832"],"horario_operacao":{"seg":[["08:00","18:00"]]}}'::jsonb);
    reset role;
    out := out || extensions.is((select gestores_whatsapp from public.atend_config), array['+5511900024831', '+5511900024832'], 'config_salvar: grava os gestores');
    out := out || extensions.is((select horario_operacao -> 'seg' -> 0 ->> 0 from public.atend_config), '08:00', 'config_salvar: grava o horario de operacao');
    select dados into v_ev from public.atend_eventos where tipo = 'config_alterada' order by id desc limit 1;
    out := out || extensions.is(v_ev -> 'antes' -> 'gestores_whatsapp', '0'::jsonb, 'config_salvar: evento traz so a contagem de gestores antes');
    out := out || extensions.is(v_ev -> 'depois' -> 'gestores_whatsapp', '2'::jsonb, 'config_salvar: evento traz so a contagem de gestores depois');
    out := out || extensions.is(v_ev::text like '%5511900024%', false, 'config_salvar: nenhum numero de gestor em claro no evento');
    out := out || extensions.is(v_ev -> 'antes' -> 'horario_operacao', 'null'::jsonb, 'config_salvar: horario_operacao nulo antes aparece como null no evento');

    perform pg_temp.como(ug);
    perform public.atend_config_salvar('{"horario_operacao":null,"gestores_whatsapp":[]}'::jsonb);
    reset role;
    out := out || extensions.is((select coalesce(horario_operacao::text, 'nulo') || '|' || cardinality(gestores_whatsapp) from public.atend_config), 'nulo|0',
      'config_salvar: horario_operacao null volta ao sempre e a lista de gestores pode esvaziar');
    perform pg_temp.como(ug);
    perform public.atend_config_salvar('{"gestores_whatsapp":["+5511900024831","+5511900024832"]}'::jsonb);
    perform public.atend_config_salvar('{"gestores_whatsapp":["+5511900024832","+5511900024831"]}'::jsonb);
    reset role;
    out := out || extensions.is((select count(*)::int from public.atend_eventos where tipo = 'config_alterada' and dados::text like '%5511900024%'), 0,
      'config_salvar: em nenhum evento aparece numero de gestor');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''{}''::jsonb)'), 'ok', 'config_salvar: objeto vazio nao faz nada e nao falha');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_config_salvar(''[]''::jsonb)'), '22023', 'config_salvar: entrada que nao e objeto -> 22023');

    -- ===== atend_lacuna_responder =====
    insert into public.atend_lacunas(pergunta, embedding, criado_em, atualizado_em)
      values ('Qual o prazo de entrega?', array_fill(0, array[1536])::extensions.vector, v_antes, v_antes) returning id into l1;
    perform pg_temp.como(ug);
    perform public.atend_lacuna_responder(l1, '   A entrega e em dezembro de 2028.   ');
    reset role;
    out := out || extensions.is((select estado || '|' || resposta from public.atend_lacunas where id = l1), 'resolvida|A entrega e em dezembro de 2028.',
      'lacuna: grava a resposta aparada e marca como resolvida');
    out := out || extensions.is((select atualizado_em > v_antes and criado_em = v_antes from public.atend_lacunas where id = l1), true,
      'lacuna: atualizado_em avanca e criado_em fica');
    out := out || extensions.is((select ator || '|' || (dados::text) || '|' || (atendimento_id is null) from public.atend_eventos where tipo = 'lacuna_respondida' order by id desc limit 1),
      'gestor|' || jsonb_build_object('lacuna_id', l1)::text || '|true', 'lacuna: evento lacuna_respondida so com o lacuna_id');
    update public.atend_lacunas set atualizado_em = v_antes where id = l1;
    perform pg_temp.como(ug);
    perform public.atend_lacuna_responder(l1, 'Nova resposta, agora com data de janeiro de 2029.');
    reset role;
    out := out || extensions.is((select estado || '|' || resposta || '|' || (atualizado_em > v_antes) from public.atend_lacunas where id = l1),
      'resolvida|Nova resposta, agora com data de janeiro de 2029.|true', 'lacuna: pode responder de novo e sobrescreve');
    insert into public.atend_lacunas(pergunta, embedding, estado, resposta)
      values ('Outra pergunta T24', array_fill(0, array[1536])::extensions.vector, 'aberta', null) returning id into l2;
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_lacuna_responder(%s, ''ab'')', l2)), '22023', 'lacuna: resposta de 2 caracteres -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_lacuna_responder(%s, ''   ab   '')', l2)), '22023', 'lacuna: 2 caracteres depois de aparar -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_lacuna_responder(%s, null)', l2)), '22023', 'lacuna: resposta nula -> 22023');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_lacuna_responder(%s, %L)', l2, repeat('x', 4001))), '22023', 'lacuna: 4001 caracteres -> 22023');
    out := out || extensions.is((select estado from public.atend_lacunas where id = l2), 'aberta', 'lacuna: resposta invalida nao resolve a lacuna');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_lacuna_responder(%s, %L)', l2, repeat('x', 4000))), 'ok', 'lacuna: 4000 caracteres passa');
    out := out || extensions.is(pg_temp.erro(ug, format('select public.atend_lacuna_responder(%s, ''abc'')', l2)), 'ok', 'lacuna: 3 caracteres passa');
    out := out || extensions.is(pg_temp.erro(ug, 'select public.atend_lacuna_responder(999999999, ''Resposta valida'')'), '22023', 'lacuna: lacuna inexistente -> 22023');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where tipo = 'lacuna_respondida'), 4,
      'lacuna: so as quatro respostas validas geraram evento');

    -- ===== atend_corretor_abertos =====
    at1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900024001', 'nome', 'Ana Cliente T24', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at2 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900024002', 'nome', 'Bia Cliente T24', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at3 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900024003', 'nome', 'Caio Cliente T24', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at4 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900024004', 'nome', 'Davi Cliente T24', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at5 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900024005', 'nome', 'Eva Cliente T24', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    update public.atend_atendimentos set status = 'aceito', corretor_id = c1, aceito_em = now() - interval '2 hours' where id = at1;
    update public.atend_atendimentos set status = 'comprovado', corretor_id = c1, aceito_em = now() - interval '1 hour' where id = at2;
    update public.atend_atendimentos set status = 'concluido', corretor_id = c1, aceito_em = now() - interval '3 hours', concluido_em = now() where id = at3;
    update public.atend_atendimentos set status = 'encerrado_auto', corretor_id = c1, aceito_em = now() - interval '4 hours' where id = at4;
    update public.atend_atendimentos set status = 'aceito', corretor_id = cx, aceito_em = now() where id = at5;
    out := out || extensions.is(pg_temp.valor(ug, format('select array_agg(id order by aceito_em)::text from public.atend_corretor_abertos(%L)', c1)),
      '{' || at1 || ',' || at2 || '}', 'abertos: so os em andamento do corretor (fora concluido, encerrado_auto e os de outro)');
    out := out || extensions.is(pg_temp.valor(ug, format('select string_agg(status, '','' order by aceito_em) from public.atend_corretor_abertos(%L)', c1)),
      'aceito,comprovado', 'abertos: devolve o status');
    out := out || extensions.is(pg_temp.valor(ug, format('select count(*)::text from public.atend_corretor_abertos(%L) where aceito_em is not null', c1)), '2', 'abertos: devolve aceito_em');
    out := out || extensions.is(pg_temp.valor(ua, format('select count(*)::text from public.atend_corretor_abertos(%L)', c1)), '2', 'abertos: admin tambem executa');
    out := out || extensions.is(pg_temp.valor(ug, format('select count(*)::text from public.atend_corretor_abertos(%L)', n1)), '0', 'abertos: corretor sem atendimento devolve vazio');
    out := out || extensions.is(pg_temp.valor(ug, format('select count(*)::text from public.atend_corretor_abertos(%L)', gen_random_uuid())), '0', 'abertos: corretor inexistente devolve vazio');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
