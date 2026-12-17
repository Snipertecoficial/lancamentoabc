-- Distribuicao de leads / Tarefa 8: papel do n8n, permissoes e auditoria de leads sem dono (pgTAP).
-- Self-contained, leaves no data behind: tudo acontece num bloco que termina em ROLLBACK_TESTS.
-- Os leads de teste usam telefones +5511900015xxx e env 'staging'. Nenhuma senha e criada para n8n_atend.
create extension if not exists pgtap with schema extensions;

-- conta linhas da view como o usuario indicado (o papel volta a postgres no fim)
create or replace function pg_temp.aud(p_uid uuid, p_ids uuid[]) returns int
language plpgsql as $$
declare n int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  set local role authenticated;
  select count(*)::int into n from public.atend_auditoria_sem_dono where atendimento_id = any (p_ids);
  reset role;
  return n;
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  a_pri uuid; a_dist uuid; a_novo uuid; a_vel uuid; a_par uuid;
  ug uuid := '00000000-0000-0000-0000-0000000015b1';
  uc uuid := '00000000-0000-0000-0000-0000000015b2';
  c1 uuid := '00000000-0000-0000-0000-0000000015a1';
  v_rows int;
begin
  begin
    out := out || extensions.plan(31);

    -- ===== papel =====
    out := out || extensions.is((select count(*)::int from pg_roles where rolname = 'n8n_atend'), 1, 'papel n8n_atend existe');
    out := out || extensions.is((select rolcanlogin from pg_roles where rolname = 'n8n_atend'), false,
      'n8n_atend nasce sem login (o dono ativa com senha propria)');
    out := out || extensions.is((select count(*)::int from pg_roles r
        where r.rolname in ('anon', 'authenticated', 'service_role') and pg_has_role('n8n_atend', r.oid, 'member')), 0,
      'n8n_atend nao e membro de anon, authenticated nem service_role');
    out := out || extensions.is(has_schema_privilege('n8n_atend', 'public', 'usage'), true, 'n8n_atend: usage no schema public');

    -- ===== funcoes: exatamente as 8 de entrada + as 5 da conversa e do RAG (Fase 2a, Tarefas 2 e 3) + as 4 de apoio ao n8n
    --        + atend_conversa_soltar (n8n Tarefa 5) =====
    out := out || extensions.is((select string_agg(p.proname, ',' order by p.proname) from pg_proc p
        where p.pronamespace = 'public'::regnamespace and p.proname like 'atend\_%'
          and has_function_privilege('n8n_atend', p.oid, 'execute')),
      'atend_assinar,atend_atualizar_interesse,atend_aviso_ok,atend_buscar,atend_conhecimento_salvar,atend_contexto,atend_conversa_pegar,atend_conversa_soltar,atend_erro_n8n,atend_lacuna_registrar,atend_pedir_distribuicao,atend_registrar_comprovacao,atend_registrar_entrada,atend_registrar_mensagem,atend_remetente,atend_responder_convite,atend_saida_marcar,atend_saida_pegar,atend_status_entrega',
      'n8n_atend executa exatamente as 8 funcoes de entrada, as 5 da conversa/RAG, as 4 de apoio ao n8n o soltar da conversa e o aviso de entrega da 360dialog (nada herdado de PUBLIC)');
    out := out || extensions.is(has_function_privilege('n8n_atend', 'public.atend_responder_convite(uuid,text,text,text)', 'execute'), true,
      'n8n_atend executa atend_responder_convite');
    out := out || extensions.is(has_function_privilege('n8n_atend', 'public.atend_saida_marcar(bigint,integer,boolean,text,text)', 'execute')
        and to_regprocedure('public.atend_saida_marcar(bigint,boolean,text,text)') is null, true,
      'n8n_atend executa o atend_saida_marcar novo (com p_tentativa); a assinatura antiga nao existe');
    out := out || extensions.is(has_function_privilege('n8n_atend', 'public.atend_revisar_comprovacao(uuid,text,boolean,text)', 'execute'), false,
      'n8n_atend nao executa atend_revisar_comprovacao (so o gestor)');
    out := out || extensions.is(has_function_privilege('n8n_atend', 'public.atend_varrer_prazos()', 'execute'), false,
      'n8n_atend nao executa atend_varrer_prazos (so o cron)');

    -- ===== tabelas: nenhum privilegio direto =====
    out := out || extensions.is(has_table_privilege('n8n_atend', 'public.leads', 'select'), false, 'n8n_atend sem select em leads');
    out := out || extensions.is(has_table_privilege('n8n_atend', 'public.atend_atendimentos', 'select'), false,
      'n8n_atend sem select em atend_atendimentos');
    out := out || extensions.is((select count(*)::int from pg_class c
        where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p', 'f')
          and (has_table_privilege('n8n_atend', c.oid, 'select,insert,update,delete,truncate,references,trigger'))), 0,
      'n8n_atend sem nenhum privilegio em tabela ou view do schema public');

    -- ===== anon e funcoes atend_ =====
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname like 'atend\_%' and has_function_privilege('anon', p.oid, 'execute')), 0,
      'anon sem execute em nenhuma funcao atend_');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname like 'atend\_%' and has_function_privilege('public', p.oid, 'execute')), 0,
      'PUBLIC sem execute em nenhuma funcao atend_');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname like 'atend\_%'
        and (not p.prosecdef or p.proconfig is distinct from array['search_path=""']))
      , 0, 'todas as funcoes atend_ sao security definer com search_path vazio');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname like 'atend\_%') >= 25, true, 'o conjunto atend_ conferido nao esta vazio (>= 25 funcoes)');

    -- ===== view atend_auditoria_sem_dono =====
    out := out || extensions.is((select coalesce((select 'security_invoker=true' = any (c.reloptions)), false)
        from pg_class c where c.oid = to_regclass('public.atend_auditoria_sem_dono')), true,
      'view atend_auditoria_sem_dono e security_invoker');
    out := out || extensions.is((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns
        where table_schema = 'public' and table_name = 'atend_auditoria_sem_dono'), 'atendimento_id,status,desde',
      'view expoe so id, status e carimbo de hora (sem nome nem telefone)');
    out := out || extensions.is(has_table_privilege('anon', 'public.atend_auditoria_sem_dono', 'select'), false, 'anon sem select na view');
    out := out || extensions.is(has_table_privilege('authenticated', 'public.atend_auditoria_sem_dono', 'select'), true,
      'authenticated com select na view (a RLS filtra)');

    -- gestor e corretor (M5: so o gestor ve linhas na view)
    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t15@example.invalid'), (uc, 'authenticated', 'authenticated', 'c-t15@example.invalid');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id) values (c1, 'Corretor T15', '+5511900015801', uc);
    insert into public.profiles(user_id, role, corretor_id) values (ug, 'gestor', null), (uc, 'corretor', c1);

    -- sementes: prioritario ha 11 min sem alerta; distribuindo ha 11 min sem alerta; novo ha 11 min; prioritario ha 5 min
    a_pri := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900015001',
      'nome', 'T8 Pri', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a_dist := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900015002',
      'nome', 'T8 Dist', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a_novo := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900015003',
      'nome', 'T8 Novo', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    a_vel := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900015004',
      'nome', 'T8 Recente', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;

    update public.atend_atendimentos set status = 'prioritario', prioritario = true where id = a_pri;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados, criado_em)
      values (a_pri, 'status_alterado', 'sistema', jsonb_build_object('de', 'em_conversa', 'para', 'prioritario'), now() - interval '11 minutes');
    update public.atend_atendimentos set status = 'distribuindo', ciclo = 1 where id = a_dist;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados, criado_em)
      values (a_dist, 'status_alterado', 'sistema', jsonb_build_object('de', 'em_conversa', 'para', 'distribuindo'), now() - interval '11 minutes');
    update public.atend_atendimentos set entrada_em = now() - interval '11 minutes' where id = a_novo;
    update public.atend_atendimentos set status = 'prioritario', prioritario = true where id = a_vel;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados, criado_em)
      values (a_vel, 'status_alterado', 'sistema', jsonb_build_object('de', 'em_conversa', 'para', 'prioritario'), now() - interval '5 minutes');

    out := out || extensions.is(pg_temp.aud(ug, array[a_pri]), 1, 'prioritario ha 11 min sem alerta: 1 linha');
    out := out || extensions.is(pg_temp.aud(ug, array[a_dist]), 1, 'distribuindo ha 11 min sem alerta: 1 linha');
    out := out || extensions.is(pg_temp.aud(ug, array[a_novo, a_vel]), 0, 'novo ha 11 min e prioritario ha 5 min: nenhuma linha');

    -- F4: novo/em_conversa sem atividade ha mais de 30 min tambem aparece
    a_par := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511900015005',
      'nome', 'T8 Parado', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    update public.atend_atendimentos set status = 'em_conversa', ultima_atividade_em = now() - interval '31 minutes' where id = a_par;
    out := out || extensions.is(pg_temp.aud(ug, array[a_par]), 1, 'em_conversa sem atividade ha 31 min: 1 linha');
    update public.atend_atendimentos set ultima_atividade_em = now() - interval '29 minutes' where id = a_par;
    out := out || extensions.is(pg_temp.aud(ug, array[a_par]), 0, 'em_conversa sem atividade ha 29 min: nenhuma linha');
    update public.atend_atendimentos set ultima_atividade_em = now() - interval '31 minutes' where id = a_par;

    -- alerta anterior a entrada no status nao conta
    insert into public.atend_saida (atendimento_id, destino, template, parametros, criado_em)
      values (a_pri, '+5511900015999', 'alerta_gestor', jsonb_build_object('tipo', 'ciclo_sem_aceite'), now() - interval '20 minutes');
    out := out || extensions.is(pg_temp.aud(ug, array[a_pri]), 1, 'alerta de antes da entrada no status nao conta: continua 1 linha');

    -- alerta depois da entrada no status zera a linha (so do atendimento alertado)
    insert into public.atend_saida (atendimento_id, destino, template, parametros, criado_em)
      values (a_pri, '+5511900015999', 'alerta_gestor', jsonb_build_object('tipo', 'ciclo_sem_aceite'), now() - interval '10 minutes');
    out := out || extensions.is(pg_temp.aud(ug, array[a_pri]), 0, 'com alerta_gestor registrado desde a entrada: 0 linhas');
    out := out || extensions.is(pg_temp.aud(ug, array[a_dist]), 1, 'o alerta de um atendimento nao zera o outro');

    -- M5: corretor (e o proprio dono da conexao, sem perfil) nao ve linhas
    out := out || extensions.is(pg_temp.aud(uc, array[a_dist, a_par]), 0, 'corretor ve 0 linhas na view (so gestor)');
    update public.atend_atendimentos set corretor_id = c1 where id in (a_dist, a_par);   -- a RLS deixaria o dono ler as linhas
    out := out || extensions.is(pg_temp.aud(uc, array[a_dist, a_par]), 0, 'corretor dono dos atendimentos tambem ve 0 linhas na view');

    -- RLS: usuario autenticado que nao e gestor nem corretor nao ve nada pela view
    perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
    set local role authenticated;
    select count(*)::int into v_rows from public.atend_auditoria_sem_dono;
    reset role;
    out := out || extensions.is(v_rows, 0, 'autenticado sem papel de gestor ve 0 linhas na view (RLS das tabelas)');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
