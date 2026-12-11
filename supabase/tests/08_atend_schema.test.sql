-- Distribuicao de leads / Tarefa 1: esquema, papeis e config (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  gestor_uid uuid := '00000000-0000-0000-0000-0000000008a1';
  corr_a_uid uuid := '00000000-0000-0000-0000-0000000008a2';
  corr_b_uid uuid := '00000000-0000-0000-0000-0000000008a3';
  plain_uid  uuid := '00000000-0000-0000-0000-0000000008a4';
  corr_a uuid := '00000000-0000-0000-0000-0000000008b1';
  corr_b uuid := '00000000-0000-0000-0000-0000000008b2';
  lead_1 uuid := '00000000-0000-0000-0000-0000000008c1';
  lead_2 uuid := '00000000-0000-0000-0000-0000000008c2';
  at_1 uuid := '00000000-0000-0000-0000-0000000008d1';  -- dono: corretor A
  at_2 uuid := '00000000-0000-0000-0000-0000000008d2';  -- sem dono, convite aberto para B
  t text; n int; st text; anon_any boolean := false;
begin
  begin
    out := out || extensions.plan(47);

    insert into auth.users(id, aud, role, email) values
      (gestor_uid, 'authenticated', 'authenticated', 't8-gestor@example.test'),
      (corr_a_uid, 'authenticated', 'authenticated', 't8-a@example.test'),
      (corr_b_uid, 'authenticated', 'authenticated', 't8-b@example.test'),
      (plain_uid,  'authenticated', 'authenticated', 't8-plain@example.test');
    insert into public.atend_corretores(id, nome, whatsapp_e164, user_id, ordem) values
      (corr_a, 'Corretor A teste', '+5511900000001', corr_a_uid, 1),
      (corr_b, 'Corretor B teste', '+5511900000002', corr_b_uid, 2);
    insert into public.profiles(user_id, role, corretor_id) values
      (gestor_uid, 'gestor', null),
      (corr_a_uid, 'corretor', corr_a),
      (corr_b_uid, 'corretor', corr_b);
    insert into public.leads(id, env, phone_e164) values
      (lead_1, 'staging', '+5511911110001'), (lead_2, 'staging', '+5511911110002');
    insert into public.atend_atendimentos(id, lead_id, env, origem, status, corretor_id) values
      (at_1, lead_1, 'staging', 'whatsapp', 'aceito', corr_a),
      (at_2, lead_2, 'staging', 'form', 'distribuindo', null);
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em) values
      (at_2, corr_b, 1, now() + interval '30 seconds');
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em, respondido_em, resultado) values
      (at_1, corr_a, 1, now() - interval '1 minute', now() - interval '90 seconds', 'aceitou');
    insert into public.atend_mensagens(atendimento_id, direcao, autor, tipo, texto) values
      (at_1, 'entrada', 'lead', 'texto', 'msg do atendimento 1'),
      (at_2, 'entrada', 'lead', 'texto', 'msg do atendimento 2');
    insert into public.atend_comprovacoes(atendimento_id, corretor_id, vence_em) values
      (at_1, corr_a, now() + interval '60 seconds'), (at_2, corr_b, now() + interval '60 seconds');
    insert into public.atend_ocorrencias(atendimento_id, corretor_id, tipo) values
      (at_1, corr_a, 'falha_atendimento'), (at_2, corr_b, 'nao_aceitou');
    insert into public.atend_saida(atendimento_id, destino, template) values (at_2, '+5511900000002', 'convite_corretor');
    insert into public.atend_eventos(atendimento_id, tipo, ator) values
      (at_1, 'aceito', 'corretor'), (at_2, 'convite_enviado', 'sistema');

    -- estrutura
    out := out || extensions.is(
      (select array_agg(c.relname::text order by c.relname) from pg_class c join pg_namespace s on s.oid = c.relnamespace
        where s.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity and c.relname like 'atend\_%'),
      array['atend_atendimentos', 'atend_comprovacoes', 'atend_config', 'atend_conhecimento', 'atend_convites',
            'atend_corretores', 'atend_eventos', 'atend_lacunas', 'atend_mensagens', 'atend_ocorrencias',
            'atend_roleta', 'atend_saida', 'atend_trechos'],
      'RLS ligada nas 13 tabelas atend_');
    for t in select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace
             where s.nspname = 'public' and c.relkind = 'r' and c.relname like 'atend\_%' loop
      anon_any := anon_any or has_table_privilege('anon', 'public.' || t, 'select');
    end loop;
    out := out || extensions.is(anon_any, false, 'anon sem select em nenhuma tabela atend_');
    out := out || extensions.is(
      (select count(*)::int from information_schema.columns where table_schema = 'public'
         and table_name = 'atend_atendimentos' and column_name = 'contato_anterior_corretor_id'),
      1, 'atend_atendimentos tem contato_anterior_corretor_id');
    select count(*) into n from public.atend_config;
    out := out || extensions.is(n, 1, 'atend_config semeada com uma linha');
    select count(*) into n from public.atend_roleta;
    out := out || extensions.is(n, 1, 'atend_roleta semeada com uma linha');
    begin insert into public.atend_config(id) values (false); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '23514', 'atend_config recusa segunda linha');

    begin update public.atend_config set prazo_aceite_s = 0; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '23514', 'atend_config recusa prazo_aceite_s = 0');

    -- config
    out := out || extensions.is(
      (select (c.prazo_aceite_s, c.prazo_comprovacao_s)::text from public.atend_cfg() c),
      '(30,60)', 'atend_cfg(): aceite 30 s e comprovacao 60 s');

    -- profiles
    out := out || extensions.is(
      (select count(*)::int from public.profiles where user_id in (gestor_uid, corr_a_uid, corr_b_uid)),
      3, 'profiles aceita gestor e corretor');
    begin insert into public.profiles(user_id, role) values (plain_uid, 'dono'); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '23514', 'profiles recusa role dono');

    -- indices unicos parciais
    begin insert into public.atend_atendimentos(lead_id, env, origem, status) values (lead_1, 'staging', 'form', 'novo'); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '23505', '2o atendimento aberto para o mesmo lead e recusado');
    begin insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em) values (at_2, corr_a, 1, now() + interval '30 seconds'); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '23505', '2o convite aberto para o mesmo atendimento e recusado');

    -- M6: respondido_em e resultado andam juntos
    begin insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em, respondido_em)
      values (at_1, corr_b, 1, now(), now()); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '23514', 'convite com respondido_em sem resultado e recusado (check)');
    begin insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em, resultado)
      values (at_1, corr_b, 1, now(), 'expirou'); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '23514', 'convite com resultado sem respondido_em e recusado (check)');

    -- F3: horario_operacao e disponibilidade validados na gravacao (formato do atend_em_horario)
    begin update public.atend_config set horario_operacao = '{}'::jsonb; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'horario_operacao vazio {} e recusado');
    begin update public.atend_config set horario_operacao = '{"seg":[],"ter":[]}'::jsonb; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'horario_operacao com todas as janelas vazias e recusado');
    begin update public.atend_config set horario_operacao = '{"segunda":[["08:00","18:00"]]}'::jsonb; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'horario_operacao com dia desconhecido e recusado');
    begin update public.atend_config set horario_operacao = '{"seg":[["8h","18:00"]]}'::jsonb; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'horario_operacao com hora fora de HH:MM e recusado');
    begin update public.atend_config set horario_operacao = '{"seg":[["18:00","08:00"]]}'::jsonb; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'horario_operacao com inicio depois do fim e recusado');
    begin update public.atend_config set horario_operacao = '{"seg":"08:00-18:00"}'::jsonb; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'horario_operacao com faixa que nao e lista e recusado');
    begin update public.atend_config set horario_operacao = '"sempre"'::jsonb; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'horario_operacao que nao e objeto e recusado');
    begin update public.atend_config set horario_operacao = '{"seg":[["08:00","12:00"],["13:00","18:00"]],"sab":[["09:00","24:00"]]}'::jsonb;
      st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, 'none', 'horario_operacao valido (duas faixas, ate 24:00) e aceito');
    begin update public.atend_config set horario_operacao = null; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, 'none', 'horario_operacao nulo (sempre) e aceito');
    begin update public.atend_corretores set disponibilidade = '{}'::jsonb where id = corr_a; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, 'none', 'disponibilidade {} (nunca disponivel) e aceita');
    begin update public.atend_corretores set disponibilidade = '{"seg":[["08:00"]]}'::jsonb where id = corr_a; st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'disponibilidade com faixa incompleta e recusada');
    begin insert into public.atend_corretores(nome, whatsapp_e164, disponibilidade)
      values ('Corretor X teste', '+5511900000009', '{"dom":[["10:00","09:00"]]}'::jsonb); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '22023', 'corretor novo com disponibilidade invalida e recusado');
    update public.atend_corretores set disponibilidade = null where id = corr_a;

    -- gestor
    perform set_config('request.jwt.claims', json_build_object('sub', gestor_uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', gestor_uid::text, true);
    set local role authenticated;
    select count(*) into n from public.atend_atendimentos where id in (at_1, at_2);
    out := out || extensions.is(n, 2, 'gestor ve os 2 atendimentos');
    select count(*) into n from public.atend_config;
    out := out || extensions.is(n, 1, 'gestor ve atend_config');
    reset role;

    -- corretor A
    perform set_config('request.jwt.claims', json_build_object('sub', corr_a_uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', corr_a_uid::text, true);
    set local role authenticated;
    select count(*) into n from public.atend_atendimentos where id in (at_1, at_2);
    out := out || extensions.is(n, 1, 'corretor A ve so o atendimento dele');
    select count(*) into n from public.atend_convites where atendimento_id in (at_1, at_2);
    out := out || extensions.is(n, 1, 'corretor A ve so o convite dele');
    select count(*) into n from public.atend_mensagens where atendimento_id in (at_1, at_2);
    out := out || extensions.is(n, 1, 'corretor A ve so as mensagens do atendimento dele');
    select count(*) into n from public.atend_comprovacoes where corretor_id = corr_a;
    out := out || extensions.is(n, 1, 'corretor A ve a comprovacao dele');
    select count(*) into n from public.atend_comprovacoes where corretor_id = corr_b;
    out := out || extensions.is(n, 0, 'corretor A nao ve comprovacao de B');
    select count(*) into n from public.atend_ocorrencias where corretor_id = corr_a;
    out := out || extensions.is(n, 1, 'corretor A ve a ocorrencia dele');
    select count(*) into n from public.atend_ocorrencias where corretor_id = corr_b;
    out := out || extensions.is(n, 0, 'corretor A nao ve ocorrencia de B');
    select count(*) into n from public.atend_eventos where atendimento_id = at_1;
    out := out || extensions.is(n, 1, 'corretor A ve os eventos do atendimento dele');
    select count(*) into n from public.atend_eventos where atendimento_id = at_2;
    out := out || extensions.is(n, 0, 'corretor A nao ve eventos de atendimento alheio');
    select count(*) into n from public.atend_saida;
    out := out || extensions.is(n, 0, 'corretor A nao ve atend_saida');
    select count(*) into n from public.atend_config;
    out := out || extensions.is(n, 0, 'corretor A nao ve atend_config');
    out := out || extensions.is((select array_agg(id) from public.atend_corretores where id in (corr_a, corr_b)),
      array[corr_a], 'corretor A ve so a propria linha em atend_corretores');
    begin perform public.atend_cfg(); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '42501', 'corretor A nao executa atend_cfg()');
    begin insert into public.atend_atendimentos(lead_id, env, origem, status) values (lead_2, 'staging', 'form', 'novo'); st := 'none';
    exception when others then st := sqlstate; end;
    out := out || extensions.is(st, '42501', 'authenticated nao escreve em atend_atendimentos');
    reset role;

    -- corretor B: convite aberto em at_2 (sem dono)
    perform set_config('request.jwt.claims', json_build_object('sub', corr_b_uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', corr_b_uid::text, true);
    set local role authenticated;
    select count(*) into n from public.atend_atendimentos where id = at_2;
    out := out || extensions.is(n, 0, 'corretor B com convite aberto nao ve o atendimento (so o dono ve)');
    select count(*) into n from public.atend_convites where atendimento_id = at_2;
    out := out || extensions.is(n, 1, 'corretor B continua vendo o proprio convite aberto');
    select count(*) into n from public.atend_mensagens where atendimento_id = at_2;
    out := out || extensions.is(n, 0, 'corretor B com convite aberto nao ve as mensagens');
    reset role;
    update public.atend_convites set respondido_em = now(), resultado = 'recusou'
      where atendimento_id = at_2 and corretor_id = corr_b;
    set local role authenticated;
    select count(*) into n from public.atend_atendimentos where id = at_2;
    out := out || extensions.is(n, 0, 'corretor B perde o atendimento depois de recusar');
    reset role;

    -- autenticado sem perfil
    perform set_config('request.jwt.claims', json_build_object('sub', plain_uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', plain_uid::text, true);
    set local role authenticated;
    select count(*) into n from public.atend_atendimentos where id in (at_1, at_2);
    out := out || extensions.is(n, 0, 'autenticado sem perfil ve 0 atendimentos');
    reset role;

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
