-- Distribuicao de leads / Tarefa 4: resposta ao convite, aceite atomico e recusa (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ca uuid := '00000000-0000-0000-0000-0000000011a1';
  cb uuid := '00000000-0000-0000-0000-0000000011a2';
  cc uuid := '00000000-0000-0000-0000-0000000011a3';
  pa text := '+5511900011001';
  pb text := '+5511900011002';
  pc text := '+5511900011003';
  ph1 text := '+5511933340001';
  ph2 text := '+5511933340002';
  ph3 text := '+5511933340003';
  r jsonb; at1 uuid; at2 uuid; at3 uuid; conv1 uuid; conv2 uuid; conv3 uuid; n int; s text;
  ts timestamptz; ts2 timestamptz; ent jsonb;
begin
  begin
    out := out || extensions.plan(69);

    insert into public.atend_corretores(id, nome, whatsapp_e164, ordem) values
      (ca, 'Corretor A11', pa, 1), (cb, 'Corretor B11', pb, 2), (cc, 'Corretor C11', pc, 3);
    update public.atend_roleta set ultimo_corretor_id = cc;
    update public.atend_config set gestores_whatsapp = '{}', horario_operacao = null;

    -- ===== aceite =====
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph1,'nome','Maria Silva','origem','meta'));
    at1 := (r->>'atendimento_id')::uuid;
    perform public.atend_atualizar_interesse(at1, '{"regiao":"centro","objetivo":"morar"}'::jsonb, 'Quer apto no centro');
    r := public.atend_iniciar_distribuicao(at1);
    conv1 := (r->>'convite_id')::uuid;
    out := out || extensions.is((r->>'corretor_id')::uuid, ca, 'preparo: convite 1 vai para A');
    update public.atend_atendimentos set prioritario = true where id = at1;   -- M7: lead marcado prioritario antes do aceite

    r := public.atend_responder_convite(conv1, pa, 'aceitar', 'wamid.T11-1');
    out := out || extensions.is(r->>'resultado', 'aceito', 'aceitar: resultado aceito');
    out := out || extensions.is((r->>'atendimento_id')::uuid, at1, 'aceitar: devolve o atendimento');
    select status into s from public.atend_atendimentos where id = at1;
    out := out || extensions.is(s, 'aceito', 'aceitar: atendimento em status aceito');
    out := out || extensions.is((select corretor_id from public.atend_atendimentos where id = at1), ca, 'aceitar: atendimento com dono A');
    out := out || extensions.is((select aceito_em from public.atend_atendimentos where id = at1), now(), 'aceitar: aceito_em gravado');
    out := out || extensions.is((select prioritario from public.atend_atendimentos where id = at1), false, 'aceitar pela roleta: prioritario volta a false');
    out := out || extensions.is((select resultado from public.atend_convites where id = conv1), 'aceitou', 'aceitar: convite resultado aceitou');
    out := out || extensions.is((select respondido_em from public.atend_convites where id = conv1), now(), 'aceitar: convite respondido_em gravado');
    out := out || extensions.is((select wa_message_id from public.atend_convites where id = conv1), 'wamid.T11-1', 'aceitar: wa_message_id gravado no convite');
    out := out || extensions.is((select count(*)::int from public.atend_comprovacoes where atendimento_id = at1), 1, 'aceitar: 1 comprovacao criada');
    select pedida_em, vence_em into ts, ts2 from public.atend_comprovacoes where atendimento_id = at1;
    out := out || extensions.is(ts2 - ts, interval '60 seconds', 'aceitar: comprovacao vence 60 s depois de pedida');
    out := out || extensions.is((select corretor_id from public.atend_comprovacoes where atendimento_id = at1), ca, 'aceitar: comprovacao do corretor A');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'convite_aceito'), 1, 'aceitar: 1 evento convite_aceito');

    ent := r -> 'entrega';
    out := out || extensions.is(ent ->> 'telefone_e164', ph1, 'entrega: telefone do lead');
    out := out || extensions.is(ent ->> 'nome', 'Maria Silva', 'entrega: nome do lead');
    out := out || extensions.is(ent ->> 'link_wa', 'https://wa.me/5511933340001', 'entrega: link do WhatsApp so com digitos');
    out := out || extensions.is(ent ->> 'resumo', 'Quer apto no centro', 'entrega: resumo');
    out := out || extensions.is(ent -> 'interesse', '{"regiao":"centro","objetivo":"morar"}'::jsonb, 'entrega: interesse');
    out := out || extensions.is((ent ->> 'prazo_comprovacao_s')::int, 60, 'entrega: prazo de comprovacao');

    -- LGPD: nome e telefone do lead so na entrega
    out := out || extensions.is(position(ph1 in (select string_agg(dados::text, ' ') from public.atend_eventos where atendimento_id = at1)), 0,
      'LGPD: eventos sem telefone do lead');
    out := out || extensions.is(position('Maria' in (select string_agg(dados::text, ' ') from public.atend_eventos where atendimento_id = at1)), 0,
      'LGPD: eventos sem nome do lead');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at1 and tipo = 'convite_aceito'),
      jsonb_build_object('convite_id', conv1, 'corretor_id', ca), 'evento convite_aceito so com ids');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at1 and template <> 'convite_corretor'), 0,
      'aceitar: nenhum aviso novo na saida');

    -- webhook repetido
    r := public.atend_responder_convite(conv1, pa, 'aceitar', 'wamid.T11-1');
    out := out || extensions.is(r->>'resultado', 'ja_respondido', 'repeticao (mesmo wamid): ja_respondido');
    out := out || extensions.is(r -> 'entrega', ent, 'repeticao do aceite pelo mesmo corretor: devolve a mesma entrega (replay)');
    r := public.atend_responder_convite(conv1, pa, 'aceitar', 'wamid.T11-OUTRO');
    out := out || extensions.is(r->>'resultado', 'ja_respondido', 'repeticao (outro wamid, convite ja respondido): ja_respondido');
    out := out || extensions.is(r -> 'entrega', ent, 'repeticao com outro wamid do mesmo corretor: mesma entrega');
    r := public.atend_responder_convite(conv1, pb, 'aceitar', 'wamid.T11-OUTRO2');
    out := out || extensions.is(r->>'resultado', 'nao_e_seu', 'outro corretor (B) no convite ja aceito por A: nao_e_seu');
    out := out || extensions.ok(not (r ? 'entrega'), 'outro corretor: sem entrega');
    r := public.atend_responder_convite(conv1, pa, 'recusar', 'wamid.T11-3');
    out := out || extensions.is(r->>'resultado', 'ja_respondido', 'recusar convite ja aceito: ja_respondido');
    out := out || extensions.ok(not (r ? 'entrega'), 'recusar convite ja aceito: sem entrega');
    out := out || extensions.is((select count(*)::int from public.atend_comprovacoes where atendimento_id = at1), 1, 'repeticao: ainda 1 comprovacao');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'convite_aceito'), 1, 'repeticao: ainda 1 evento convite_aceito');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at1), 0, 'repeticao: nenhuma ocorrencia');

    -- ===== nao_e_seu / expirou =====
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph2,'nome','Joao Souza','origem','whatsapp'));
    at2 := (r->>'atendimento_id')::uuid;
    r := public.atend_iniciar_distribuicao(at2);
    conv2 := (r->>'convite_id')::uuid;
    out := out || extensions.is((r->>'corretor_id')::uuid, cb, 'preparo: convite 2 vai para B (A com comprovacao pendente)');

    r := public.atend_responder_convite(conv2, pc, 'aceitar', 'wamid.T11-4');
    out := out || extensions.is(r->>'resultado', 'nao_e_seu', 'outro corretor (C) no convite de B: nao_e_seu');
    out := out || extensions.ok(not (r ? 'entrega'), 'nao_e_seu: sem entrega');
    r := public.atend_responder_convite(conv2, '+5511999999999', 'aceitar', 'wamid.T11-5');
    out := out || extensions.is(r->>'resultado', 'nao_e_seu', 'telefone desconhecido: nao_e_seu');
    out := out || extensions.is((select respondido_em is null from public.atend_convites where id = conv2), true, 'nao_e_seu: convite segue aberto');
    out := out || extensions.is((select corretor_id is null from public.atend_atendimentos where id = at2), true, 'nao_e_seu: atendimento sem dono');

    -- wamid ja visto em outro convite: ja_respondido sem tocar neste convite (ramo isolado)
    r := public.atend_responder_convite(conv2, pb, 'aceitar', 'wamid.T11-1');
    out := out || extensions.is(r->>'resultado', 'ja_respondido', 'wamid ja processado em outro convite: ja_respondido');
    out := out || extensions.is((select respondido_em is null from public.atend_convites where id = conv2), true, 'wamid repetido: convite segue aberto');

    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv2;
    r := public.atend_responder_convite(conv2, pb, 'aceitar', 'wamid.T11-6');
    out := out || extensions.is(r->>'resultado', 'expirou', 'aceitar apos o prazo: expirou');
    out := out || extensions.is((select respondido_em is null from public.atend_convites where id = conv2), true, 'expirou: convite com respondido_em nulo');
    out := out || extensions.is((select corretor_id is null from public.atend_atendimentos where id = at2), true, 'expirou: atendimento sem dono');
    out := out || extensions.is((select count(*)::int from public.atend_comprovacoes where atendimento_id = at2), 0, 'expirou: nenhuma comprovacao');
    r := public.atend_responder_convite(conv2, pb, 'recusar', 'wamid.T11-7');
    out := out || extensions.is(r->>'resultado', 'expirou', 'recusar apos o prazo: expirou');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at2), 0, 'recusar apos o prazo: nenhuma ocorrencia');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at2), 1, 'recusar apos o prazo: nenhum convite novo');

    -- ===== recusa =====
    update public.atend_convites set vence_em = now() + interval '30 seconds' where id = conv2;
    r := public.atend_responder_convite(conv2, pb, 'recusar', 'wamid.T11-8');
    out := out || extensions.is(r->>'resultado', 'recusado', 'recusar: resultado recusado');
    out := out || extensions.is((select resultado from public.atend_convites where id = conv2), 'recusou', 'recusar: convite resultado recusou');
    out := out || extensions.is((select wa_message_id from public.atend_convites where id = conv2), 'wamid.T11-8', 'recusar: wa_message_id gravado no convite');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at2 and corretor_id = cb
      and tipo = 'recusou' and status = 'registrada' and fila_prioritaria = false), 1, 'recusar (ciclo 1): 1 ocorrencia recusou registrada, fora da fila prioritaria');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at2 and tipo = 'convite_recusado'), 1, 'recusar: 1 evento convite_recusado');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = at2 and respondido_em is null), cc,
      'recusar: novo convite aberto para o proximo corretor (C)');
    out := out || extensions.is((select corretor_id is null from public.atend_atendimentos where id = at2), true, 'recusar: atendimento segue sem dono');

    -- ciclo 2: recusa entra na fila prioritaria
    update public.atend_convites set respondido_em = now(), resultado = 'expirou' where atendimento_id = at2 and respondido_em is null;
    update public.atend_atendimentos set ciclo = 2 where id = at2;
    r := public.atend_convidar_proximo(at2);
    conv3 := (r->>'convite_id')::uuid;
    out := out || extensions.is((r->>'corretor_id')::uuid, cb, 'preparo: ciclo 2 convida B de novo');
    r := public.atend_responder_convite(conv3, pb, 'recusar', 'wamid.T11-9');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at2 and corretor_id = cb
      and tipo = 'recusou' and fila_prioritaria), 1, 'recusar (ciclo 2): ocorrencia na fila prioritaria');

    -- convite ja encerrado pela varredura (respondido_em + resultado expirou): corretor tardio recebe expirou
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em, respondido_em, resultado)
      values (at2, cb, 2, now() - interval '1 second', now(), 'expirou') returning id into conv3;
    r := public.atend_responder_convite(conv3, pb, 'aceitar', 'wamid.T11-13');
    out := out || extensions.is(r->>'resultado', 'expirou', 'convite encerrado pela varredura: expirou (nao ja_respondido)');
    out := out || extensions.is((select corretor_id is null from public.atend_atendimentos where id = at2), true, 'varredura: atendimento segue sem dono');

    -- ===== atendimento que nao esta mais distribuindo =====
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph3,'origem','whatsapp'));
    at3 := (r->>'atendimento_id')::uuid;
    update public.atend_atendimentos set status = 'distribuindo', ciclo = 1 where id = at3;
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em) values (at3, cb, 1, now() + interval '30 seconds')
      returning id into conv1;
    update public.atend_atendimentos set status = 'comprovado', corretor_id = ca where id = at3;
    r := public.atend_responder_convite(conv1, pb, 'recusar', 'wamid.T11-10');
    out := out || extensions.is(r->>'resultado', 'expirou', 'recusar em atendimento ja com dono: expirou');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at3), 1, 'atendimento com dono: nenhum convite novo');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at3), 0, 'atendimento com dono: nenhuma ocorrencia');
    r := public.atend_responder_convite(conv1, pb, 'aceitar', 'wamid.T11-11');
    out := out || extensions.is(r->>'resultado', 'expirou', 'aceitar em atendimento ja com dono: expirou');
    out := out || extensions.is((select corretor_id from public.atend_atendimentos where id = at3), ca, 'atendimento com dono: dono inalterado');

    -- ===== validacao e permissoes =====
    out := out || extensions.throws_ok($q$select public.atend_responder_convite(gen_random_uuid(), '+5511900011001', 'talvez', 'x')$q$,
      '22023', null, 'resposta invalida levanta erro');
    r := public.atend_responder_convite(gen_random_uuid(), pa, 'aceitar', 'wamid.T11-12');
    out := out || extensions.is(r->>'resultado', 'nao_e_seu', 'convite inexistente: nao_e_seu');
    out := out || extensions.is((select bool_and(not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute'))
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'atend_responder_convite'),
      true, 'atend_responder_convite: so service_role executa');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
