-- Distribuicao de leads / Tarefa 3: roleta sequencial com ponteiro e elegibilidade (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ca uuid := '00000000-0000-0000-0000-0000000010a1';
  cb uuid := '00000000-0000-0000-0000-0000000010a2';
  cc uuid := '00000000-0000-0000-0000-0000000010a3';
  ph1 text := '+5511933330001';
  ph2 text := '+5511933330002';
  ph3 text := '+5511933330003';
  ph4 text := '+5511933330004';
  g1 text := '+5511900010091';
  g2 text := '+5511900010092';
  r jsonb; at1 uuid; at2 uuid; at3 uuid; at4 uuid; conv uuid; n int; s text; ts timestamptz; ts2 timestamptz;
  p jsonb; dest text;
  e1 uuid := '00000000-0000-0000-0000-0000000010b1';
  e2 uuid := '00000000-0000-0000-0000-0000000010b2';
  e3 uuid := '00000000-0000-0000-0000-0000000010b3';
  escolhidos uuid[] := '{}'; at5 uuid; i int; amanha text; abre timestamptz;
begin
  begin
    out := out || extensions.plan(44);

    insert into public.atend_corretores(id, nome, whatsapp_e164, ordem) values
      (ca, 'Corretor A10', '+5511900010001', 1),
      (cb, 'Corretor B10', '+5511900010002', 2),
      (cc, 'Corretor C10', '+5511900010003', 3);
    update public.atend_roleta set ultimo_corretor_id = cb;
    update public.atend_config set gestores_whatsapp = array[g1, g2], horario_operacao = null;

    -- lead 1: roleta comeca depois do ponteiro (B) -> C
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph1,'nome','Maria Silva',
           'origem','meta'));
    at1 := (r->>'atendimento_id')::uuid;
    -- F7: so chaves de qualificacao entram no convite; nome/telefone/texto livre ficam de fora; valores ate 80 caracteres
    perform public.atend_atualizar_interesse(at1, jsonb_build_object('regiao', 'centro', 'objetivo', 'morar',
      'nome', 'Maria Silva', 'telefone', ph1, 'observacao', 'ligar a noite', 'empreendimento', repeat('E', 100),
      'dormitorios', 2), null);
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at1, 'wa_message_id','wamid.T10-1',
           'direcao','entrada','autor','lead','tipo','texto','texto','oi'));
    r := public.atend_iniciar_distribuicao(at1);
    conv := (r->>'convite_id')::uuid;
    out := out || extensions.is((r->>'corretor_id')::uuid, cc, 'iniciar: convite vai para C (depois do ponteiro B)');
    select status, ciclo into s, n from public.atend_atendimentos where id = at1;
    out := out || extensions.is(s, 'distribuindo', 'iniciar: status distribuindo');
    out := out || extensions.is(n, 1, 'iniciar: ciclo = 1');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at1), 1, 'iniciar: 1 convite criado');
    select enviado_em, vence_em into ts, ts2 from public.atend_convites where id = conv;
    out := out || extensions.is(ts2 - ts, interval '30 seconds', 'convite vence 30 s depois do envio');
    out := out || extensions.is((select ciclo from public.atend_convites where id = conv), 1, 'convite gravado no ciclo 1');
    out := out || extensions.is((select ultimo_corretor_id from public.atend_roleta), cc, 'ponteiro avanca para C');

    select destino, parametros into dest, p from public.atend_saida where atendimento_id = at1 and template = 'convite_corretor';
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at1 and template = 'convite_corretor'),
      1, 'saida: 1 convite_corretor');
    out := out || extensions.is(dest, '+5511900010003', 'saida: convite vai ao whatsapp de C');
    out := out || extensions.is(position(ph1 in p::text), 0, 'saida: parametros sem o telefone do lead');
    out := out || extensions.is(position('Maria' in p::text), 0, 'saida: parametros sem o nome do lead');
    out := out || extensions.is(position('oi' in (p -> 'interesse')::text), 0, 'saida: parametros sem texto de mensagem');
    out := out || extensions.is(p -> 'interesse', jsonb_build_object('regiao', 'centro', 'objetivo', 'morar',
      'empreendimento', repeat('E', 80), 'dormitorios', '2'),
      'saida: interesse so com chaves da lista branca, em texto cortado em 80 (sem nome, telefone nem observacao)');
    out := out || extensions.is(p ->> 'convite_id', conv::text, 'saida: convite_id nos parametros (liga a linha ao convite)');
    out := out || extensions.is(p ->> 'origem', 'meta', 'saida: origem do lead');
    out := out || extensions.ok(not (p ? 'contato_anterior'), 'saida: sem contato_anterior quando nao ha');
    out := out || extensions.is(p #>> '{botoes,0,payload}', 'aceitar:' || conv, 'botao aceitar leva o id do convite');
    out := out || extensions.is(p #>> '{botoes,1,payload}', 'recusar:' || conv, 'botao recusar leva o id do convite');

    select dados into p from public.atend_eventos where atendimento_id = at1 and tipo = 'convite_enviado';
    out := out || extensions.is(p, jsonb_build_object('convite_id', conv, 'corretor_id', cc, 'ciclo', 1),
      'evento convite_enviado so com ids');

    -- chamada repetida com convite aberto: devolve o mesmo, sem novo convite
    r := public.atend_convidar_proximo(at1);
    out := out || extensions.is((r->>'convite_id')::uuid, conv, 'convidar com convite aberto devolve o mesmo convite');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at1), 1,
      'convidar com convite aberto nao cria outro');

    -- iniciar fora de novo/em_conversa nao faz nada
    r := public.atend_iniciar_distribuicao(at1);
    out := out || extensions.is((r->>'ignorado')::boolean, true, 'iniciar em atendimento ja distribuindo e ignorado');

    -- A fora do horario, B com convite aberto em outro atendimento, C ja convidado no ciclo
    update public.atend_convites set respondido_em = now(), resultado = 'recusou' where id = conv;
    update public.atend_corretores set disponibilidade = '{}'::jsonb where id = ca;
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph2,'origem','whatsapp'));
    at2 := (r->>'atendimento_id')::uuid;
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em) values (at2, cb, 1, now() + interval '30 seconds');

    -- F2: B so esta ocupado (convite aberto em outro lead) e ainda nao foi chamado neste ciclo: aguarda, sem alerta
    r := public.atend_convidar_proximo(at1);
    out := out || extensions.is((r->>'aguardando_corretor')::boolean, true,
      'A fora do horario, B so ocupado, C ja convidado: aguardando_corretor (nao e ciclo esgotado)');
    out := out || extensions.is((select status || '/' || prioritario::text || '/' || (proximo_ciclo_em is null)::text
        || '/' || (distribuir_em = now())::text from public.atend_atendimentos where id = at1),
      'distribuindo/false/true/true', 'aguardando: segue distribuindo, sem prioritario nem pausa, retomada agendada para agora');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at1 and template = 'alerta_gestor')
        + (select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'ciclo_sem_aceite'), 0,
      'aguardando: nenhum alerta nem ciclo_sem_aceite');

    -- B tambem ja foi chamado neste ciclo: agora sim, ninguem elegivel
    insert into public.atend_convites(atendimento_id, corretor_id, ciclo, vence_em, respondido_em, resultado)
      values (at1, cb, 1, now(), now(), 'recusou');
    r := public.atend_convidar_proximo(at1);
    out := out || extensions.is((r->>'sem_elegivel')::boolean, true, 'A fora do horario, B e C ja convidados: sem_elegivel');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at1 and respondido_em is null), 0,
      'sem_elegivel: nenhum convite novo no atendimento');
    select status, proximo_ciclo_em, ultimo_alerta_em into s, ts, ts2 from public.atend_atendimentos where id = at1;
    out := out || extensions.is(s, 'prioritario', 'sem_elegivel: status prioritario');
    out := out || extensions.is(ts, now() + interval '5 minutes', 'sem_elegivel: proximo_ciclo_em = agora + 5 min');
    out := out || extensions.is(ts2, now(), 'sem_elegivel: ultimo_alerta_em gravado');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at1 and template = 'alerta_gestor'),
      2, 'sem_elegivel: 1 alerta_gestor por gestor');
    out := out || extensions.is((select array_agg(destino order by destino) from public.atend_saida
      where atendimento_id = at1 and template = 'alerta_gestor'), array[g1, g2], 'alertas vao aos gestores configurados');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'ciclo_sem_aceite'),
      1, 'sem_elegivel: evento ciclo_sem_aceite');

    -- contato anterior: A volta ao horario, B segue ocupado; roleta (ponteiro C) volta a A
    update public.atend_corretores set disponibilidade = null where id = ca;
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph3,'origem','whatsapp'));
    at3 := (r->>'atendimento_id')::uuid;
    update public.atend_atendimentos set contato_anterior_corretor_id = cb where id = at3;
    r := public.atend_iniciar_distribuicao(at3);
    out := out || extensions.is((r->>'corretor_id')::uuid, ca, 'roleta da a volta: depois de C vem A (B ocupado)');
    select parametros into p from public.atend_saida where atendimento_id = at3 and template = 'convite_corretor';
    out := out || extensions.is(p ->> 'contato_anterior', 'Corretor B10', 'convite leva o nome do corretor do contato anterior');

    -- nenhum corretor ativo: resultado imediato, sem convite
    update public.atend_corretores set ativo = false where id in (ca, cb, cc);
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph4,'origem','whatsapp'));
    at4 := (r->>'atendimento_id')::uuid;
    r := public.atend_iniciar_distribuicao(at4);
    out := out || extensions.is((r->>'sem_elegivel')::boolean, true, 'nenhum corretor ativo: sem_elegivel');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at4), 0,
      'nenhum corretor ativo: nenhum convite criado');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at4), 'prioritario',
      'nenhum corretor ativo: status prioritario');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at4 and template = 'alerta_gestor'),
      2, 'nenhum corretor ativo: alertas aos gestores');

    -- F6: tres corretores com a mesma ordem: tres leads seguidos vao para tres corretores diferentes
    insert into public.atend_corretores(id, nome, whatsapp_e164, ordem) values
      (e1, 'Corretor E1 T10', '+5511900010011', 0), (e2, 'Corretor E2 T10', '+5511900010012', 0),
      (e3, 'Corretor E3 T10', '+5511900010013', 0);
    update public.atend_roleta set ultimo_corretor_id = null;
    for i in 1..3 loop
      r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164','+551193333001' || i,'origem','whatsapp'));
      r := public.atend_iniciar_distribuicao((r->>'atendimento_id')::uuid);
      escolhidos := escolhidos || (r->>'corretor_id')::uuid;
      -- libera o corretor (recusa simulada) para o rodizio nao depender de ele estar ocupado
      update public.atend_convites set respondido_em = now(), resultado = 'recusou' where id = (r->>'convite_id')::uuid;
    end loop;
    out := out || extensions.is(escolhidos, array[e1, e2, e3], 'ordem igual (0,0,0): o rodizio passa por E1, E2 e E3');

    -- M2: fora do horario de operacao a roleta nao convida nem alerta; agenda a retomada para a abertura
    amanha := (array['dom','seg','ter','qua','qui','sex','sab'])[extract(dow from ((now() at time zone 'America/Sao_Paulo')::date + 1))::int + 1];
    abre := (((now() at time zone 'America/Sao_Paulo')::date + 1) + time '08:00') at time zone 'America/Sao_Paulo';
    update public.atend_config set horario_operacao = jsonb_build_object(amanha, jsonb_build_array(jsonb_build_array('08:00', '18:00')));
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164','+5511933330020','origem','whatsapp'));
    at5 := (r->>'atendimento_id')::uuid;
    r := public.atend_iniciar_distribuicao(at5);
    out := out || extensions.is((r->>'fora_do_horario')::boolean, true, 'fora do horario de operacao: fora_do_horario');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at5)
        + (select count(*)::int from public.atend_saida where atendimento_id = at5), 0, 'fora do horario: nenhum convite nem alerta');
    out := out || extensions.is((select status || '/' || (distribuir_em = abre)::text || '/' || prioritario::text
        from public.atend_atendimentos where id = at5), 'distribuindo/true/false',
      'fora do horario: segue distribuindo, distribuir_em = proxima abertura (amanha 08:00)');
    update public.atend_config set horario_operacao = null;

    -- permissoes: so service_role
    out := out || extensions.is((select bool_and(not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute'))
      from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_iniciar_distribuicao','atend_convidar_proximo')),
      true, 'funcoes da roleta: so service_role executa');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
