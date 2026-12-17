-- Ajustes de coerencia com o escopo (17/12): nome do perfil e campanha na entrada, entrega completa ao corretor e
-- aviso de "nao entregue" da 360dialog (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
-- Como os testes 10 a 14, supoe que nao ha outros corretores ativos alem do de teste.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  pg text := '+5511900031901';
  c1 uuid := '00000000-0000-0000-0000-0000000031a1';
  fc1 text := '+5511900031801';
  at1 uuid; at2 uuid; at3 uuid; conv1 uuid; conv2 uuid; s1 bigint;
  r jsonb; e jsonb;
begin
  begin
    out := out || extensions.plan(21);

    update public.atend_config set gestores_whatsapp = array[pg], horario_operacao = null;
    insert into public.atend_corretores (id, nome, whatsapp_e164, ordem) values (c1, 'Corretor T31', fc1, 1);
    insert into public.atend_corretores (id, nome, whatsapp_e164, ordem, ativo) values ('00000000-0000-0000-0000-0000000031ff', 'Corretor T31 anterior', '+5511900031802', 2, false);

    -- ===== entrada: campanha e nome do perfil =====
    r := public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933310001',
           'nome', 'Ana Souza', 'origem', 'form', 'utm', jsonb_build_object('utm_source', 'google', 'utm_campaign', 'lancamento-dez')));
    at1 := (r ->> 'atendimento_id')::uuid;
    out := out || extensions.is((select campanha from public.atend_atendimentos where id = at1), 'lancamento-dez',
      'campanha vem de utm_campaign');

    r := public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933310002',
           'origem', 'whatsapp', 'campanha', 'campanha-explicita', 'utm', jsonb_build_object('utm_campaign', 'outra')));
    out := out || extensions.is((select campanha from public.atend_atendimentos where id = (r ->> 'atendimento_id')::uuid),
      'campanha-explicita', 'campanha explicita tem prioridade sobre utm_campaign');

    r := public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933310003', 'origem', 'whatsapp'));
    out := out || extensions.ok((select campanha from public.atend_atendimentos where id = (r ->> 'atendimento_id')::uuid) is null,
      'sem utm nem campanha: campanha nula');

    r := public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933310004',
           'nome', 'Bruno Perfil', 'origem', 'whatsapp'));
    out := out || extensions.is((select name from public.leads where env = 'staging' and phone_e164 = '+5511933310004'),
      'Bruno Perfil', 'lead novo do WhatsApp guarda o nome do perfil');

    r := public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933310001',
           'nome', 'Aninha do Zap', 'origem', 'whatsapp'));
    out := out || extensions.is(r ->> 'rota', 'ja_aberto', 'mesmo telefone: atendimento ja aberto');
    out := out || extensions.is((select name from public.leads where env = 'staging' and phone_e164 = '+5511933310001'),
      'Ana Souza', 'nome do perfil nao sobrescreve o nome do formulario');

    r := public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933310005',
           'nome', '   ', 'origem', 'whatsapp'));
    out := out || extensions.ok((select name from public.leads where env = 'staging' and phone_e164 = '+5511933310005') is null,
      'nome so de espacos vira nulo');

    -- ===== aviso de entrega da 360dialog =====
    conv1 := (public.atend_iniciar_distribuicao(at1) ->> 'convite_id')::uuid;
    out := out || extensions.ok(conv1 is not null, 'convite criado para o corretor de teste');
    select id into s1 from public.atend_saida where template = 'convite_corretor' and parametros ->> 'convite_id' = conv1::text;
    update public.atend_saida set estado = 'enviando', tentativas = 1 where id = s1;
    perform public.atend_saida_marcar(s1, 1, true, null, ' wamid.T31a ');
    out := out || extensions.is((select wa_message_id from public.atend_saida where id = s1), 'wamid.T31a',
      'marcar guarda o id da mensagem na linha de saida');

    perform public.atend_status_entrega('wamid.T31a', 'delivered', null);
    perform public.atend_status_entrega('wamid.T31a', 'read', null);
    out := out || extensions.is((select estado from public.atend_saida where id = s1), 'enviada', 'delivered/read nao mudam nada');

    perform public.atend_status_entrega('wamid.desconhecido', 'failed', 'x');
    perform public.atend_status_entrega(null, 'failed', 'x');
    out := out || extensions.pass('failed de mensagem desconhecida ou sem id e ignorado sem erro');

    perform public.atend_status_entrega('wamid.T31a', 'failed', '131026 Message undeliverable 5511987654321');
    out := out || extensions.is((select estado from public.atend_saida where id = s1), 'falhou', 'failed: a linha vira falha');
    out := out || extensions.is((select erro from public.atend_saida where id = s1), 'nao_entregue: 131026 Message undeliverable ********',
      'erro guardado sem numero longo');
    out := out || extensions.ok((select vence_em <= now() from public.atend_convites where id = conv1),
      'failed de convite aberto: o convite vence agora');
    out := out || extensions.is((select count(*)::int from public.atend_saida where template = 'alerta_gestor' and destino = pg
        and parametros ->> 'tipo' = 'saida_falhou' and (parametros ->> 'saida_id')::bigint = s1), 1, 'gestor e alertado');

    perform public.atend_status_entrega('wamid.T31a', 'failed', 'repetido');
    out := out || extensions.is((select count(*)::int from public.atend_saida where template = 'alerta_gestor'
        and (parametros ->> 'saida_id')::bigint = s1), 1, 'failed repetido nao alerta de novo');

    -- now() fica parado na transacao: simula os segundos ate a proxima varredura
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv1;
    perform public.atend_varrer_prazos();
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'convite_nao_entregue'), 1,
      'varredura fecha o convite como nao entregue');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at1 and corretor_id = c1), 0,
      'corretor nao leva ocorrencia por mensagem que nao chegou');

    -- ===== entrega ao corretor no aceite =====
    r := public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933310006',
           'nome', 'Carla Dias', 'origem', 'form', 'empreendimento', 'Residencial Teste',
           'utm', jsonb_build_object('utm_campaign', 'campanha-c')));
    at2 := (r ->> 'atendimento_id')::uuid;
    conv2 := (public.atend_iniciar_distribuicao(at2) ->> 'convite_id')::uuid;
    r := public.atend_responder_convite(conv2, fc1, 'aceitar', 'wamid.T31b');
    e := r -> 'entrega';
    out := out || extensions.is(r ->> 'resultado', 'aceito', 'aceite ok');
    out := out || extensions.is(jsonb_build_array(e ->> 'origem', e ->> 'campanha', e ->> 'empreendimento', e -> 'contato_anterior'),
      jsonb_build_array('form', 'campanha-c', 'Residencial Teste', false), 'entrega traz origem, campanha, empreendimento e contato_anterior');

    -- redistribuido por nao confirmar: o proximo corretor e avisado na entrega
    update public.atend_atendimentos set contato_anterior_corretor_id = '00000000-0000-0000-0000-0000000031ff' where id = at2;
    r := public.atend_responder_convite(conv2, fc1, 'aceitar', 'wamid.T31b');
    out := out || extensions.is(r -> 'entrega' -> 'contato_anterior', 'true'::jsonb, 'contato anterior de outro corretor: true na entrega');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
