-- Distribuicao de leads / Tarefa 2: entrada, mensagens e regra de "lead que volta" (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  corr uuid := '00000000-0000-0000-0000-0000000009b1';
  ph1 text := '+5511922220001';  -- entrada nova + repetida
  ph2 text := '+5511922220002';  -- volta apos 10 dias
  ph3 text := '+5511922220003';  -- volta apos 40 dias
  ph4 text := '+5511922220004';  -- formulario
  r jsonb; r2 jsonb; at1 uuid; atf uuid; v_nome text; lead2 uuid; lead3 uuid; n int; s text; ts timestamptz;
begin
  begin
    out := out || extensions.plan(42);

    insert into public.atend_corretores(id, nome, whatsapp_e164, ordem)
      values (corr, 'Corretor Teste 9', '+5511900009001', 1);

    -- 1a entrada
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph1,'nome','Maria Silva',
           'origem','whatsapp','codigo_site','a1b2c3'));
    at1 := (r->>'atendimento_id')::uuid;
    out := out || extensions.is(r->>'rota', 'nova', '1a entrada: rota nova');
    select status into s from public.atend_atendimentos where id = at1;
    out := out || extensions.is(s, 'novo', '1a entrada: status novo');
    select count(*) into n from public.leads where env = 'staging' and phone_e164 = ph1;
    out := out || extensions.is(n, 1, '1a entrada: 1 linha em leads');
    out := out || extensions.is(r->>'corretor_id', null, '1a entrada: sem corretor');
    select codigo_site into s from public.atend_atendimentos where id = at1;
    out := out || extensions.is(s, 'a1b2c3', 'codigo do site gravado');

    -- mesma entrada, outra origem
    r2 := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph1,'origem','form'));
    out := out || extensions.is(r2->>'rota', 'ja_aberto', 'repetida: rota ja_aberto');
    out := out || extensions.is(r2->>'atendimento_id', r->>'atendimento_id', 'repetida: mesmo atendimento');
    select count(*) into n from public.atend_atendimentos where lead_id = (r->>'lead_id')::uuid
      and status not in ('concluido','encerrado_auto');
    out := out || extensions.is(n, 1, 'repetida: ainda 1 atendimento aberto');
    select count(*) into n from public.atend_eventos where atendimento_id = at1 and tipo = 'entrada_repetida';
    out := out || extensions.is(n, 1, 'repetida: 1 evento entrada_repetida');
    select count(*) into n from public.atend_saida where atendimento_id = at1 and template = 'abertura_lead_form';
    out := out || extensions.is(n, 0, 'repetida via form: nao envia nova abertura');

    -- volta ao mesmo corretor (10 dias)
    lead2 := public.record_lead('staging', ph2, ph2, 'Joana Souza', null, null, null, null);
    insert into public.atend_atendimentos(lead_id, env, origem, status, corretor_id, ultima_atividade_em, concluido_em)
      values (lead2, 'staging', 'whatsapp', 'concluido', corr, now() - interval '10 days', now() - interval '10 days');
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph2,'origem','whatsapp'));
    out := out || extensions.is(r->>'rota', 'mesmo_corretor', '10 dias: rota mesmo_corretor');
    out := out || extensions.is((r->>'corretor_id')::uuid, corr, '10 dias: corretor_id igual ao anterior');
    select status into s from public.atend_atendimentos where id = (r->>'atendimento_id')::uuid;
    out := out || extensions.is(s, 'aceito', '10 dias: novo atendimento ja aceito');
    select count(*) into n from public.atend_saida where atendimento_id = (r->>'atendimento_id')::uuid
      and template = 'aviso_corretor' and estado = 'pendente';
    out := out || extensions.is(n, 1, '10 dias: 1 aviso_corretor pendente');
    select destino, parametros->>'primeiro_nome' into s, v_nome from public.atend_saida
      where atendimento_id = (r->>'atendimento_id')::uuid and template = 'aviso_corretor';
    out := out || extensions.is(s, '+5511900009001', '10 dias: aviso vai ao whatsapp do corretor');
    out := out || extensions.is(v_nome, 'Joana', '10 dias: aviso leva so o primeiro nome');
    select count(*) into n from public.atend_eventos where atendimento_id = (r->>'atendimento_id')::uuid
      and tipo = 'retorno_mesmo_corretor';
    out := out || extensions.is(n, 1, '10 dias: evento retorno_mesmo_corretor');

    -- passou do prazo (40 dias)
    lead3 := public.record_lead('staging', ph3, ph3, 'Pedro Lima', null, null, null, null);
    insert into public.atend_atendimentos(lead_id, env, origem, status, corretor_id, ultima_atividade_em, concluido_em)
      values (lead3, 'staging', 'whatsapp', 'concluido', corr, now() - interval '40 days', now() - interval '40 days');
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph3,'origem','whatsapp'));
    out := out || extensions.is(r->>'rota', 'nova', '40 dias: rota nova (roleta)');
    select status into s from public.atend_atendimentos where id = (r->>'atendimento_id')::uuid;
    out := out || extensions.is(s, 'novo', '40 dias: status novo');

    -- mensagens
    r := public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at1, 'wa_message_id','wamid.T9-1',
           'direcao','entrada','autor','lead','tipo','texto','texto','oi'));
    out := out || extensions.is((r->>'inserida')::boolean, true, 'mensagem nova inserida');
    r2 := public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at1, 'wa_message_id','wamid.T9-1',
           'direcao','entrada','autor','lead','tipo','texto','texto','oi'));
    out := out || extensions.is((r2->>'inserida')::boolean, false, 'mensagem repetida nao insere');
    select count(*) into n from public.atend_mensagens where wa_message_id = 'wamid.T9-1';
    out := out || extensions.is(n, 1, 'mensagem repetida: 1 linha');
    select status, ultima_atividade_em into s, ts from public.atend_atendimentos where id = at1;
    out := out || extensions.is(s, 'em_conversa', '1a mensagem do lead: novo vira em_conversa');
    out := out || extensions.is(ts, now(), 'mensagem atualiza ultima_atividade_em');
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at1, 'wa_message_id','wamid.T9-2',
           'direcao','saida','autor','ia','tipo','texto','texto','ola'));
    select status into s from public.atend_atendimentos where id = at1;
    out := out || extensions.is(s, 'em_conversa', 'mensagem da IA nao altera o status');

    -- interesse (merge)
    perform public.atend_atualizar_interesse(at1, '{"regiao":"centro"}'::jsonb, 'resumo 1');
    perform public.atend_atualizar_interesse(at1, '{"dormitorios":2}'::jsonb, null);
    out := out || extensions.is((select interesse from public.atend_atendimentos where id = at1),
      '{"regiao":"centro","dormitorios":2}'::jsonb, 'interesse faz merge');
    out := out || extensions.is((select resumo_ia from public.atend_atendimentos where id = at1),
      'resumo 1', 'resumo nulo nao apaga o anterior');

    -- formulario
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',ph4,'nome','Ana Costa','origem','form'));
    atf := (r->>'atendimento_id')::uuid;
    select count(*), min(destino) into n, s from public.atend_saida
      where atendimento_id = (r->>'atendimento_id')::uuid and template = 'abertura_lead_form' and estado = 'pendente';
    out := out || extensions.is(n, 1, 'form: 1 abertura_lead_form pendente');
    out := out || extensions.is(s, ph4, 'form: abertura vai ao telefone do lead');
    select distribuir_em into ts from public.atend_atendimentos where id = (r->>'atendimento_id')::uuid;
    out := out || extensions.is(ts, now() + interval '15 minutes', 'form: distribuir_em = agora + 15 min');

    -- LGPD: eventos so com ids e codigos
    select count(*) into n from public.atend_eventos
      where atendimento_id in (select id from public.atend_atendimentos where env = 'staging')
        and (dados::text ilike '%Maria%' or dados::text ilike '%Ana%' or dados::text ilike '%Joana%'
             or dados::text like '%+55%');
    out := out || extensions.is(n, 0, 'eventos sem nome, telefone ou texto de mensagem');

    -- distribuicao
    update public.atend_config set horario_operacao =
      '{"seg":[["08:00","20:00"]],"ter":[["08:00","20:00"]],"qua":[["08:00","20:00"]],"qui":[["08:00","20:00"]],"sex":[["08:00","20:00"]],"sab":[["08:00","20:00"]],"dom":[["08:00","20:00"]]}'::jsonb;
    out := out || extensions.is(public.atend_proxima_abertura('2026-12-09 22:00:00-03'::timestamptz),
      '2026-12-10 08:00:00-03'::timestamptz, '22:00 com operacao ate 20:00: proxima abertura 08:00 do dia seguinte');
    out := out || extensions.is(public.atend_proxima_abertura('2026-12-09 10:00:00-03'::timestamptz),
      '2026-12-09 10:00:00-03'::timestamptz, 'dentro do horario: devolve o proprio instante');
    out := out || extensions.is(public.atend_em_horario(null, now()), true, 'disponibilidade nula = sempre');

    -- janela que exclui "agora": proxima abertura e futura e e o que a funcao grava
    update public.atend_config set horario_operacao =
      '{"seg":[["03:00","03:01"]],"ter":[["03:00","03:01"]],"qua":[["03:00","03:01"]],"qui":[["03:00","03:01"]],"sex":[["03:00","03:01"]],"sab":[["03:00","03:01"]],"dom":[["03:00","03:01"]]}'::jsonb;
    r := public.atend_pedir_distribuicao(at1, 'pediu_humano');
    ts := (r->>'distribuir_em')::timestamptz;
    out := out || extensions.is(ts, public.atend_proxima_abertura(now()), 'pedir_distribuicao fora do horario grava a proxima abertura');
    out := out || extensions.ok(ts > now(), 'fora do horario: distribuir_em no futuro');
    out := out || extensions.is((select pediu_humano from public.atend_atendimentos where id = at1), true,
      'pediu_humano marca o atendimento');

    -- sem horario de operacao: distribui agora; chamada repetida nao empurra o prazo
    update public.atend_config set horario_operacao = null;
    r := public.atend_pedir_distribuicao(atf, 'interesse_claro');
    out := out || extensions.is((r->>'distribuir_em')::timestamptz, now(), 'sem horario de operacao: distribuir_em = agora');
    select distribuir_em into ts from public.atend_atendimentos where id = atf;
    out := out || extensions.is(ts, now(), 'distribuir_em gravado no atendimento (substitui o prazo do form)');
    select count(*) into n from public.atend_eventos where atendimento_id = atf and tipo = 'distribuicao_pedida'
      and dados->>'motivo' = 'interesse_claro';
    out := out || extensions.is(n, 1, 'pedido de distribuicao deixa evento com o motivo');
    out := out || extensions.throws_ok(format('select public.atend_pedir_distribuicao(%L, %L)', atf, 'qualquer'),
      '22023', null, 'motivo invalido e recusado');

    -- permissoes: so service_role
    out := out || extensions.is((select bool_and(not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute'))
      from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_registrar_entrada','atend_registrar_mensagem','atend_atualizar_interesse',
                          'atend_pedir_distribuicao','atend_em_horario','atend_proxima_abertura')),
      true, 'funcoes novas: so service_role executa');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
