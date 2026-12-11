-- IA de leads Fase 2a / Tarefa 5: vigia a cada minuto e auditoria sem dono por funcao (pgTAP).
-- Self-contained, leaves no data behind: tudo acontece num bloco que termina em ROLLBACK_TESTS.
-- now() fica parado dentro da transacao: atrasos sao simulados com criado_em = now() - intervalo.
-- Os sinais do vigia sao globais: como os testes 13 e 17, supoe producao quieta (nenhum lead sem dono, nenhuma
-- saida parada e nenhum erro/aviso falho nos ultimos 15 min de fora do teste). Alertas e eventos contados sao so os
-- criados pelo teste (id acima do maior id antes do teste). Telefones de teste: +5511900020xxx, env 'staging'.
create extension if not exists pgtap with schema extensions;

-- sinais esperados
create or replace function pg_temp.sin(p_sem int default 0, p_par int default 0, p_err int default 0, p_av int default 0)
returns jsonb language sql as $$
  select jsonb_build_object('sem_dono', p_sem, 'saida_parada', p_par, 'erros_15min', p_err, 'aviso_falhou_15min', p_av);
$$;

-- alertas do vigia de um tipo criados pelo teste
create or replace function pg_temp.alertas(p_tipo text) returns int
language sql as $$
  select count(*)::int from public.atend_saida s
  where s.id > current_setting('t20.max_saida')::bigint and s.template = 'alerta_gestor' and s.parametros ->> 'tipo' = p_tipo;
$$;

-- eventos vigia criados pelo teste
create or replace function pg_temp.ev_vigia() returns int
language sql as $$
  select count(*)::int from public.atend_eventos e
  where e.id > current_setting('t20.max_ev')::bigint and e.tipo = 'vigia';
$$;

-- linhas de atend_auditoria_linhas() de um atendimento, com o JWT e o papel indicados (volta a postgres sem JWT)
create or replace function pg_temp.linhas(p_papel text, p_uid uuid, p_at uuid) returns int
language plpgsql as $$
declare n int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', p_papel)::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  if p_papel = 'service_role' then set local role service_role; else set local role authenticated; end if;
  select count(*)::int into n from public.atend_auditoria_linhas() l where l.atendimento_id = p_at;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  return n;
end $$;

-- linhas da view de um atendimento como gestor autenticado (volta a postgres sem JWT)
create or replace function pg_temp.view_gestor(p_uid uuid, p_at uuid) returns int
language plpgsql as $$
declare n int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  set local role authenticated;
  select count(*)::int into n from public.atend_auditoria_sem_dono v where v.atendimento_id = p_at;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  return n;
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  pg text := '+5511900020901';
  ug uuid := '00000000-0000-0000-0000-0000000020b1';
  uc uuid := '00000000-0000-0000-0000-0000000020b2';
  c1 uuid := '00000000-0000-0000-0000-0000000020a1';
  a_dist uuid;
  sid bigint;
  r jsonb;
  ev text;
begin
  begin
    out := out || extensions.plan(48);

    perform set_config('request.jwt.claims', '', true);
    perform set_config('request.jwt.claim.sub', '', true);
    update public.atend_config set gestores_whatsapp = array[pg], alerta_repetido_s = 900, saida_parada_s = 120,
      horario_operacao = null;
    perform set_config('t20.max_saida', (select coalesce(max(id), 0) from public.atend_saida)::text, true);
    perform set_config('t20.max_ev', (select coalesce(max(id), 0) from public.atend_eventos)::text, true);

    -- ===== nada errado =====
    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(), 'nada errado: todos os sinais 0');
    out := out || extensions.is((select count(*)::int from public.atend_saida s
        where s.id > current_setting('t20.max_saida')::bigint), 0, 'nada errado: nenhum alerta');
    out := out || extensions.is(pg_temp.ev_vigia(), 0, 'nada errado: nenhum evento vigia (sem transicao)');

    -- ===== sem dono: distribuindo ha 11 min sem alerta =====
    a_dist := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900020001',
      'nome', 'T20 Dist', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    update public.atend_atendimentos set status = 'distribuindo', ciclo = 1 where id = a_dist;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados, criado_em)
      values (a_dist, 'status_alterado', 'sistema', jsonb_build_object('de', 'em_conversa', 'para', 'distribuindo'),
              now() - interval '11 minutes');
    perform set_config('t20.max_ev', (select coalesce(max(id), 0) from public.atend_eventos)::text, true);

    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(1), 'distribuindo ha 11 min sem alerta: sem_dono = 1');
    out := out || extensions.is(pg_temp.alertas('vigia_sem_dono'), 1, '1 alerta_gestor vigia_sem_dono');
    out := out || extensions.is((select s.destino || '|' || coalesce(s.atendimento_id::text, 'sem_atendimento') || '|' ||
        (s.parametros ->> 'quantidade') from public.atend_saida s
        where s.id > current_setting('t20.max_saida')::bigint and s.parametros ->> 'tipo' = 'vigia_sem_dono'),
      pg || '|sem_atendimento|1', 'alerta vai ao gestor, sem atendimento, com a quantidade');
    out := out || extensions.is(pg_temp.ev_vigia(), 1, 'sem_dono de 0 para 1: grava 1 evento vigia');
    out := out || extensions.is((select e.dados from public.atend_eventos e
        where e.id > current_setting('t20.max_ev')::bigint and e.tipo = 'vigia'), pg_temp.sin(1),
      'evento vigia leva os quatro sinais');

    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(1), 'chamar de novo: sem_dono continua 1');
    out := out || extensions.is(pg_temp.alertas('vigia_sem_dono'), 1, 'chamar de novo: continua 1 alerta');
    out := out || extensions.is(pg_temp.ev_vigia(), 1, 'chamar de novo: nenhum evento vigia novo (sem transicao)');

    -- alerta do vigia mais velho que alerta_repetido_s: alerta de novo
    update public.atend_saida s set criado_em = now() - interval '901 seconds', estado = 'enviada'
      where s.id > current_setting('t20.max_saida')::bigint and s.parametros ->> 'tipo' = 'vigia_sem_dono';
    r := public.atend_vigia();
    out := out || extensions.is(pg_temp.alertas('vigia_sem_dono'), 2, 'passado alerta_repetido_s: novo alerta vigia_sem_dono');
    update public.atend_saida s set estado = 'enviada'
      where s.id > current_setting('t20.max_saida')::bigint and s.parametros ->> 'tipo' = 'vigia_sem_dono';

    -- ===== Ruling D: quem enxerga a auditoria =====
    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t20@example.invalid'), (uc, 'authenticated', 'authenticated', 'c-t20@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id) values (c1, 'Corretor T20', '+5511900020801', uc);
    insert into public.profiles(user_id, role, corretor_id) values (ug, 'gestor', null), (uc, 'corretor', c1);

    out := out || extensions.is((select count(*)::int from public.atend_auditoria_sem_dono v where v.atendimento_id = a_dist), 0,
      'como postgres sem JWT a view continua vazia (nao e gestor)');
    out := out || extensions.is((select count(*)::int from public.atend_auditoria_linhas() l where l.atendimento_id = a_dist), 1,
      'como postgres sem JWT (pg_cron) atend_auditoria_linhas() enxerga a linha');
    out := out || extensions.is((select l.status from public.atend_auditoria_linhas() l where l.atendimento_id = a_dist), 'distribuindo',
      'a linha traz o status');
    out := out || extensions.is(pg_temp.linhas('authenticated', ug, a_dist), 1, 'gestor autenticado: atend_auditoria_linhas() enxerga a linha');
    out := out || extensions.is(pg_temp.view_gestor(ug, a_dist), 1, 'gestor autenticado: a view mostra a linha');
    out := out || extensions.is(pg_temp.linhas('authenticated', uc, a_dist), 0, 'corretor autenticado: atend_auditoria_linhas() vazia');
    update public.atend_atendimentos set corretor_id = c1 where id = a_dist;   -- dono pela RLS, continua sem ver
    out := out || extensions.is(pg_temp.linhas('authenticated', uc, a_dist), 0,
      'corretor dono do atendimento: atend_auditoria_linhas() continua vazia');
    update public.atend_atendimentos set corretor_id = null where id = a_dist;
    out := out || extensions.is(pg_temp.linhas('authenticated', gen_random_uuid(), a_dist), 0,
      'autenticado sem perfil: atend_auditoria_linhas() vazia');
    out := out || extensions.is(pg_temp.linhas('service_role', null, a_dist), 1, 'service_role: atend_auditoria_linhas() enxerga a linha');
    out := out || extensions.is((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns
        where table_schema = 'public' and table_name = 'atend_auditoria_sem_dono'), 'atendimento_id,status,desde',
      'view mantem as colunas atendimento_id, status, desde');

    -- ===== saida parada (Ruling E) =====
    insert into public.atend_saida (destino, template, parametros, criado_em)
      values ('+5511900020802', 'aviso_corretor', '{}'::jsonb, now() - interval '3 minutes') returning id into sid;
    insert into public.atend_saida (destino, template, parametros)
      values (pg, 'alerta_gestor', jsonb_build_object('tipo', 'saida_parada', 'saida_id', sid));
    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(1, 1), 'saida pendente ha 3 min: saida_parada = 1');
    out := out || extensions.is(pg_temp.alertas('vigia_saida_parada'), 0,
      'ja ha alerta_gestor de saida_parada dentro de alerta_repetido_s: sem vigia_saida_parada');
    out := out || extensions.is(pg_temp.ev_vigia(), 2, 'saida_parada de 0 para 1: novo evento vigia');

    update public.atend_saida s set criado_em = now() - interval '901 seconds', estado = 'enviada'
      where s.id > current_setting('t20.max_saida')::bigint and s.parametros ->> 'tipo' = 'saida_parada';
    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(1, 1), 'alerta de saida_parada velho: saida_parada continua 1');
    out := out || extensions.is(pg_temp.alertas('vigia_saida_parada'), 1, 'sem alerta recente de saida_parada: 1 vigia_saida_parada');
    r := public.atend_vigia();
    out := out || extensions.is(pg_temp.alertas('vigia_saida_parada'), 1, 'chamar de novo: continua 1 vigia_saida_parada');
    out := out || extensions.is(pg_temp.ev_vigia(), 2, 'sem transicao: nenhum evento vigia novo');

    -- ===== erros e avisos falhos nos ultimos 15 min =====
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados, criado_em)
      values (null, 'erro_varredura', 'sistema', jsonb_build_object('passo', 99, 'sqlstate', 'P0001'), now() - interval '16 minutes'),
             (null, 'aviso_n8n_falhou', 'sistema', jsonb_build_object('sqlstate', 'P0001'), now() - interval '16 minutes');
    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(1, 1), 'erro e aviso falho de 16 min atras nao contam');
    out := out || extensions.is(pg_temp.alertas('vigia_erros_15min') + pg_temp.alertas('vigia_aviso_falhou_15min'), 0,
      'erro e aviso velhos: nenhum alerta');

    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (null, 'erro_varredura', 'sistema', jsonb_build_object('passo', 99, 'sqlstate', 'P0001'));
    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(1, 1, 1), 'erro_varredura agora: erros_15min = 1');
    out := out || extensions.is(pg_temp.alertas('vigia_erros_15min'), 1, '1 alerta vigia_erros_15min');
    out := out || extensions.is(pg_temp.ev_vigia(), 3, 'erros_15min de 0 para 1: novo evento vigia');

    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (null, 'aviso_n8n_falhou', 'sistema', jsonb_build_object('sqlstate', 'P0001'));
    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(1, 1, 1, 1), 'aviso_n8n_falhou agora: aviso_falhou_15min = 1');
    out := out || extensions.is(pg_temp.alertas('vigia_aviso_falhou_15min'), 1, '1 alerta vigia_aviso_falhou_15min');
    out := out || extensions.is(pg_temp.ev_vigia(), 4, 'aviso_falhou_15min de 0 para 1: novo evento vigia');

    -- ===== tudo volta a 0: um evento vigia na volta, depois silencio =====
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (a_dist, pg, 'alerta_gestor', jsonb_build_object('tipo', 'ciclo_sem_aceite'));
    update public.atend_saida s set estado = 'enviada' where s.id > current_setting('t20.max_saida')::bigint;
    update public.atend_eventos e set criado_em = now() - interval '16 minutes'
      where e.id > current_setting('t20.max_ev')::bigint and e.tipo in ('erro_varredura', 'aviso_n8n_falhou');
    r := public.atend_vigia();
    out := out || extensions.is(r, pg_temp.sin(), 'tudo resolvido: todos os sinais 0');
    out := out || extensions.is(pg_temp.ev_vigia(), 5, 'sinais voltam a 0: grava 1 evento vigia');
    r := public.atend_vigia();
    out := out || extensions.is(pg_temp.ev_vigia(), 5, 'chamar de novo com tudo 0: nenhum evento vigia novo');

    -- LGPD: eventos vigia e alertas do vigia sem telefone nem e-mail
    select string_agg(e.dados::text, ' ') into ev from public.atend_eventos e
      where e.id > current_setting('t20.max_ev')::bigint and e.tipo = 'vigia';
    select ev || ' ' || string_agg(s.parametros::text, ' ') into ev from public.atend_saida s
      where s.id > current_setting('t20.max_saida')::bigint and s.parametros ->> 'tipo' like 'vigia\_%';
    out := out || extensions.is(ev ~ '[0-9]{8,}' or ev ~ '@', false, 'eventos vigia e alertas do vigia sem telefone nem e-mail');

    -- ===== job e permissoes =====
    out := out || extensions.is((select count(*)::int from cron.job where jobname = 'atend-vigia' and schedule = '* * * * *'), 1,
      'job atend-vigia agendado a cada minuto');
    out := out || extensions.is((select command from cron.job where jobname = 'atend-vigia'), 'select public.atend_vigia()',
      'job chama atend_vigia');
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('public', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']
      from pg_proc p where p.oid = 'public.atend_vigia()'::regprocedure),
      true, 'atend_vigia: so service_role, security definer, search_path vazio');
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('public', p.oid, 'execute')
        and not has_function_privilege('n8n_atend', p.oid, 'execute')
        and has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']
      from pg_proc p where p.oid = 'public.atend_auditoria_linhas()'::regprocedure),
      true, 'atend_auditoria_linhas: authenticated e service_role, security definer, search_path vazio');

    -- ===== mascaramento: agora security definer, mesmo comportamento =====
    out := out || extensions.is((select bool_and(p.prosecdef and p.proconfig = array['search_path=""']
        and not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute'))
      from pg_proc p where p.oid in ('public.atend_mascarar(text)'::regprocedure, 'public.atend_mascarar_jsonb(jsonb)'::regprocedure)),
      true, 'atend_mascarar e atend_mascarar_jsonb: security definer, search_path vazio, so service_role');
    out := out || extensions.is(public.atend_mascarar('ligue 11 98765-4321 ou a@b.com'), 'ligue [número] ou [e-mail]',
      'atend_mascarar continua mascarando telefone e e-mail');
    out := out || extensions.is(public.atend_mascarar_jsonb('{"a": ["fone 11987654321", 3]}'::jsonb),
      '{"a": ["fone [número]", 3]}'::jsonb, 'atend_mascarar_jsonb continua mascarando por dentro do json');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
