-- Distribuicao de leads / Tarefa 5: comprovacao, revisao do gestor e marcacoes do corretor (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
create extension if not exists pgtap with schema extensions;

-- descricao do modelo de visao (descreve, nao conclui)
create or replace function pg_temp.dsc(p_nome text, p_num text, p_print boolean default true,
                                       p_ult boolean default true, p_leg boolean default true) returns jsonb
language sql as $$
  select jsonb_build_object('e_print_whatsapp', p_print, 'nome_visivel', p_nome, 'numero_visivel', p_num,
                            'ultima_msg_enviada_pelo_dono', p_ult, 'legivel', p_leg);
$$;

-- simula o usuario autenticado (o papel e trocado fora, com set local role)
create or replace function pg_temp.sess(p_uid uuid) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
end $$;

-- cria atendimento ja aceito pelo corretor p_idx (1=A, 2=B, 3=C): deixa a comprovacao aberta
create or replace function pg_temp.mkat(p_nome text, p_fone text, p_idx int) returns uuid
language plpgsql as $$
declare
  ca uuid := '00000000-0000-0000-0000-0000000012a1';
  cb uuid := '00000000-0000-0000-0000-0000000012a2';
  cc uuid := '00000000-0000-0000-0000-0000000012a3';
  r jsonb; v_at uuid;
begin
  update public.atend_roleta set ultimo_corretor_id = case p_idx when 1 then cc when 2 then ca else cb end;
  r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164',p_fone,'nome',p_nome,'origem','meta'));
  v_at := (r->>'atendimento_id')::uuid;
  r := public.atend_iniciar_distribuicao(v_at);
  r := public.atend_responder_convite((r->>'convite_id')::uuid,
         case p_idx when 1 then '+5511900012001' when 2 then '+5511900012002' else '+5511900012003' end,
         'aceitar', 'wamid.T12-' || v_at::text);
  return v_at;
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ca uuid := '00000000-0000-0000-0000-0000000012a1';
  cb uuid := '00000000-0000-0000-0000-0000000012a2';
  cc uuid := '00000000-0000-0000-0000-0000000012a3';
  ug uuid := '00000000-0000-0000-0000-0000000012b1';
  ua uuid := '00000000-0000-0000-0000-0000000012b2';
  ub uuid := '00000000-0000-0000-0000-0000000012b3';
  pa text := '+5511900012001';
  pb text := '+5511900012002';
  pc text := '+5511900012003';
  r jsonb; r2 jsonb; at1 uuid; at2 uuid; at3 uuid; at4 uuid; at5 uuid; at6 uuid; at7 uuid; at8 uuid; at9 uuid;
  at10 uuid; at11 uuid; at12 uuid; at13 uuid; at14 uuid; comp14 uuid; at15 uuid;
  comp uuid; comp4 uuid; comp5 uuid; comp6 uuid; comp7 uuid; occ3 uuid; occ7 uuid; conv8 uuid; falha uuid;
  s text; n int; ev text;
begin
  begin
    out := out || extensions.plan(116);

    insert into public.atend_corretores(id, nome, whatsapp_e164, ordem) values
      (ca, 'Corretor A12', pa, 1), (cb, 'Corretor B12', pb, 2), (cc, 'Corretor C12', pc, 3);
    update public.atend_config set gestores_whatsapp = '{}', horario_operacao = null;
    insert into auth.users(id, aud, role, email) values
      (ug, 'authenticated', 'authenticated', 'gestor-t12@example.invalid'),
      (ua, 'authenticated', 'authenticated', 'a-t12@example.invalid'),
      (ub, 'authenticated', 'authenticated', 'b-t12@example.invalid');
    insert into public.profiles(user_id, role, corretor_id) values (ug, 'gestor', null), (ua, 'corretor', ca), (ub, 'corretor', cb);

    -- ===== valido por nome (sem acento / sem diferenciar caixa) =====
    at1 := pg_temp.mkat('Joao Silva', '+5511933350001', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-1.jpg', pg_temp.dsc('João', null));
    out := out || extensions.is(r->>'resultado_auto', 'valido', 'nome "João" vs lead "Joao Silva": valido');
    out := out || extensions.is((r->>'atendimento_id')::uuid, at1, 'valido: devolve o atendimento');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at1), 'comprovado', 'valido: atendimento comprovado');
    out := out || extensions.is((select comprovado_em from public.atend_atendimentos where id = at1), now(), 'valido: comprovado_em gravado');
    select id into comp from public.atend_comprovacoes where atendimento_id = at1;
    out := out || extensions.is((select decisao from public.atend_comprovacoes where id = comp), 'aprovada', 'valido: comprovacao aprovada automaticamente');
    out := out || extensions.is((select resultado_auto from public.atend_comprovacoes where id = comp), 'valido', 'valido: resultado_auto valido');
    out := out || extensions.is((select storage_path from public.atend_comprovacoes where id = comp), 'prints/t12-1.jpg', 'valido: caminho do arquivo gravado');
    out := out || extensions.is((select recebida_em from public.atend_comprovacoes where id = comp), now(), 'valido: recebida_em gravado');
    out := out || extensions.is((select descricao_ia->>'nome_visivel' from public.atend_comprovacoes where id = comp), 'João', 'valido: descricao guardada so na comprovacao');
    out := out || extensions.is((select decidido_por is null from public.atend_comprovacoes where id = comp), true, 'valido: decisao automatica sem usuario');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'comprovacao_recebida'), 1, 'valido: 1 evento comprovacao_recebida');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at1 and tipo = 'comprovacao_recebida'),
      jsonb_build_object('comprovacao_id', comp, 'resultado_auto', 'valido'), 'evento so com id e enum');
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-1b.jpg', pg_temp.dsc('João', null));
    out := out || extensions.is(r, '{"sem_comprovacao_aberta": true}'::jsonb, 'comprovacao ja decidida: sem_comprovacao_aberta');

    -- ===== valido por numero, sem nome =====
    at2 := pg_temp.mkat('Maria Lima', '+5511933350002', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-2.jpg', pg_temp.dsc(null, '+55 (11) 93335-0002'));
    out := out || extensions.is(r->>'resultado_auto', 'valido', 'numero visivel terminando em 0002, sem nome: valido');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at2), 'comprovado', 'valido por numero: atendimento comprovado');

    -- ===== invalido, depois valido =====
    at3 := pg_temp.mkat('Pedro Alves', '+5511933350003', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-3a.jpg', pg_temp.dsc('Pedro', null, false));
    out := out || extensions.is(r->>'resultado_auto', 'invalido', 'nao e print do WhatsApp: invalido');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at3
      and tipo = 'comprovacao_invalida' and status = 'pendente_revisao' and corretor_id = ca), 1, 'invalido: 1 ocorrencia pendente_revisao');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at3), 'aceito', 'invalido: atendimento segue aceito');
    select id into comp from public.atend_comprovacoes where atendimento_id = at3;
    out := out || extensions.is((select decisao is null from public.atend_comprovacoes where id = comp), true, 'invalido: comprovacao segue aberta');
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-3b.jpg', pg_temp.dsc('Pedro', null, false));
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at3), 1, 'segundo invalido: ainda 1 ocorrencia');
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-3c.jpg', pg_temp.dsc('Pedro Alves', null));
    out := out || extensions.is(r->>'resultado_auto', 'valido', 'envio valido apos invalido: valido');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at3 and status = 'descartada'), 1,
      'envio valido descarta a ocorrencia pendente');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at3), 'comprovado', 'valido apos invalido: comprovado');
    out := out || extensions.is((select resultado_auto || '/' || decisao from public.atend_comprovacoes where id = comp), 'valido/aprovada',
      'resultado substituido e aprovado');
    select id into occ3 from public.atend_ocorrencias where atendimento_id = at3;

    -- ===== duvidoso =====
    at4 := pg_temp.mkat('Ana Costa', '+5511933350004', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-4a.jpg', pg_temp.dsc('Ana', null, true, true, false));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'legivel=false: duvidoso');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at4), 'aceito', 'duvidoso: atendimento segue aceito');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at4), 0, 'duvidoso: nenhuma ocorrencia');
    select id into comp4 from public.atend_comprovacoes where atendimento_id = at4;
    out := out || extensions.is((select decisao is null from public.atend_comprovacoes where id = comp4), true, 'duvidoso: fica para revisao (sem decisao)');
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-4b.jpg', pg_temp.dsc('', null));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'nome vazio e sem numero: duvidoso (nao valida tudo)');
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-4c.jpg', pg_temp.dsc(null, ''));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'numero vazio e sem nome: duvidoso');
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-4d.jpg', pg_temp.dsc('Carlos', '+55 11 98888-7777'));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'nome e numero que nao conferem: duvidoso');
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-4e.jpg', pg_temp.dsc('Ana', null, true, false));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'ultima mensagem nao e do dono: duvidoso');
    -- M3: nome por palavra inteira: "Ana" (lead Ana Costa) nao casa com "Mariana"
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-4f.jpg', pg_temp.dsc('Mariana', null));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'nome visivel "Mariana" para a lead "Ana Costa": duvidoso (palavra inteira)');

    -- ===== sem comprovacao aberta / arquivo =====
    r := public.atend_registrar_comprovacao(pc, 'prints/t12-x.jpg', pg_temp.dsc('Ana', null));
    out := out || extensions.is(r, '{"sem_comprovacao_aberta": true}'::jsonb, 'corretor sem comprovacao aberta: sem_comprovacao_aberta');
    r := public.atend_registrar_comprovacao('+5511900099999', 'prints/t12-x.jpg', pg_temp.dsc('Ana', null));
    out := out || extensions.is(r, '{"sem_comprovacao_aberta": true}'::jsonb, 'telefone desconhecido: sem_comprovacao_aberta');
    out := out || extensions.throws_ok($q$select public.atend_registrar_comprovacao('+5511900012001', 'https://x.example/a.jpg', '{}'::jsonb)$q$,
      '22023', null, 'arquivo deve ser caminho de storage, nao URL');

    -- ===== corretor nao executa funcoes de gestor =====
    perform pg_temp.sess(ua);
    set local role authenticated;
    out := out || extensions.throws_ok(format($q$select public.atend_revisar_comprovacao(%L, 'aprovada', false, null)$q$, comp4),
      '42501', null, 'corretor chamando atend_revisar_comprovacao: 42501');
    out := out || extensions.throws_ok(format($q$select public.atend_revisar_ocorrencia(%L, 'confirmada', null)$q$, occ3),
      '42501', null, 'corretor chamando atend_revisar_ocorrencia: 42501');
    out := out || extensions.throws_ok(format($q$select public.atend_registrar_falha(%L, 'x')$q$, at1),
      '42501', null, 'corretor chamando atend_registrar_falha: 42501');
    out := out || extensions.throws_ok(format($q$select public.atend_assumir(%L, %L)$q$, at1, ca),
      '42501', null, 'corretor chamando atend_assumir: 42501');
    reset role;

    -- ===== marcacoes do corretor =====
    perform pg_temp.sess(ub);
    set local role authenticated;
    out := out || extensions.throws_ok(format($q$select public.atend_marcar(%L, 'cliente_respondeu')$q$, at1),
      '42501', null, 'corretor B marcando atendimento de A: 42501');
    reset role;
    perform pg_temp.sess(ua);
    set local role authenticated;
    out := out || extensions.throws_ok($q$select public.atend_marcar(gen_random_uuid(), 'concluido')$q$,
      '42501', null, 'corretor marcando atendimento inexistente: 42501 (sem vazar existencia)');
    out := out || extensions.throws_ok(format($q$select public.atend_marcar(%L, 'abc')$q$, at1),
      '22023', null, 'marco invalido: 22023');
    perform public.atend_marcar(at1, 'cliente_respondeu');
    reset role;
    out := out || extensions.is((select status from public.atend_atendimentos where id = at1), 'cliente_respondeu', 'dono marca cliente_respondeu: status');
    out := out || extensions.is((select cliente_respondeu_em from public.atend_atendimentos where id = at1), now(), 'dono marca cliente_respondeu: carimbo gravado');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at1 and tipo = 'marco'),
      jsonb_build_object('marco', 'cliente_respondeu'), 'evento marco so com o enum');
    perform pg_temp.sess(ug);
    set local role authenticated;
    perform public.atend_marcar(at1, 'concluido');
    reset role;
    out := out || extensions.is((select status from public.atend_atendimentos where id = at1), 'concluido', 'gestor marca concluido: status');
    out := out || extensions.is((select concluido_em from public.atend_atendimentos where id = at1), now(), 'gestor marca concluido: carimbo gravado');

    -- ===== gestor rejeita e redistribui =====
    update public.atend_roleta set ultimo_corretor_id = cc;   -- sem o ciclo, a ordem voltaria para A
    perform pg_temp.sess(ug);
    set local role authenticated;
    r := public.atend_revisar_comprovacao(comp4, 'rejeitada', true, 'print nao confere');
    reset role;
    out := out || extensions.is(r->>'redistribuido', 'true', 'rejeitar com redistribuir: redistribuido');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at4 and tipo = 'comprovacao_invalida'
      and status = 'confirmada' and corretor_id = ca and comprovacao_id = comp4 and revisor_id = ug and observacao = 'print nao confere'), 1,
      'rejeitar: ocorrencia comprovacao_invalida confirmada pelo gestor');
    out := out || extensions.is((select decisao from public.atend_comprovacoes where id = comp4), 'rejeitada', 'rejeitar: comprovacao rejeitada');
    out := out || extensions.is((select decidido_por from public.atend_comprovacoes where id = comp4), ug, 'rejeitar: decidido_por = gestor');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at4), 'prioritario', 'redistribuir: atendimento prioritario');
    out := out || extensions.is((select corretor_id is null from public.atend_atendimentos where id = at4), true, 'redistribuir: dono limpo');
    out := out || extensions.is((select contato_anterior_corretor_id from public.atend_atendimentos where id = at4), ca, 'redistribuir: contato anterior = A');
    out := out || extensions.is((select ciclo from public.atend_atendimentos where id = at4), 1, 'redistribuir: ciclo mantido');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = at4 and respondido_em is null), cb,
      'redistribuir: novo convite vai para B, nunca para o dono anterior');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at4 and corretor_id = ca), 1,
      'redistribuir: A nao recebeu convite novo');
    out := out || extensions.is((select parametros->>'contato_anterior' from public.atend_saida where atendimento_id = at4 and destino = pb),
      'Corretor A12', 'convite novo traz contato_anterior = nome do corretor anterior');
    out := out || extensions.is(position('Ana' in (select string_agg(parametros::text, ' ') from public.atend_saida where atendimento_id = at4)), 0,
      'LGPD: convite sem nome do lead');
    update public.atend_convites set respondido_em = now(), resultado = 'expirou' where atendimento_id = at4 and respondido_em is null;

    -- ===== gestor aprova (descarta ocorrencia pendente) =====
    at5 := pg_temp.mkat('Bia Souza', '+5511933350005', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-5.jpg', pg_temp.dsc('Bia', null, false));
    select id into comp5 from public.atend_comprovacoes where atendimento_id = at5;
    perform pg_temp.sess(ug);
    set local role authenticated;
    r := public.atend_revisar_comprovacao(comp5, 'aprovada', false, 'ok');
    r2 := public.atend_revisar_comprovacao(comp5, 'aprovada', false, 'ok');
    reset role;
    out := out || extensions.is(r->>'decisao', 'aprovada', 'aprovar: retorna a decisao');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at5 and status = 'descartada'), 1,
      'aprovar: ocorrencia pendente descartada');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at5), 'comprovado', 'aprovar: atendimento comprovado');
    out := out || extensions.is((select decidido_por from public.atend_comprovacoes where id = comp5), ug, 'aprovar: decidido_por = gestor');
    out := out || extensions.is(r2->>'ja_decidida', 'true', 'revisar comprovacao ja decidida: ja_decidida (idempotente)');

    -- ===== rejeicao sem redistribuir, e com atendimento ja comprovado =====
    at6 := pg_temp.mkat('Caio Lima', '+5511933350006', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-6.jpg', pg_temp.dsc('Caio', null, false));
    select id into comp6 from public.atend_comprovacoes where atendimento_id = at6;
    update public.atend_atendimentos set status = 'comprovado' where id = at6;
    perform pg_temp.sess(ug);
    set local role authenticated;
    r := public.atend_revisar_comprovacao(comp6, 'rejeitada', true, null);
    reset role;
    out := out || extensions.is(r->>'redistribuido', 'false', 'atendimento ja comprovado: nao redistribui');
    out := out || extensions.is((select corretor_id from public.atend_atendimentos where id = at6), ca, 'ja comprovado: dono inalterado');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at6), 1, 'ja comprovado: nenhum convite novo');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at6 and status = 'confirmada'), 1,
      'ja comprovado: rejeicao ainda confirma a ocorrencia');

    at7 := pg_temp.mkat('Davi Rocha', '+5511933350007', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-7.jpg', pg_temp.dsc('Davi', null, false));
    select id into comp7 from public.atend_comprovacoes where atendimento_id = at7;
    select id into occ7 from public.atend_ocorrencias where atendimento_id = at7;
    perform pg_temp.sess(ug);
    set local role authenticated;
    r := public.atend_revisar_comprovacao(comp7, 'rejeitada', false, null);
    reset role;
    out := out || extensions.is(r->>'redistribuido', 'false', 'rejeitar sem redistribuir: redistribuido false');
    out := out || extensions.is((select status || '/' || corretor_id::text from public.atend_atendimentos where id = at7), 'aceito/' || ca::text,
      'rejeitar sem redistribuir: lead segue com o corretor, aceito');
    out := out || extensions.is((select status from public.atend_ocorrencias where id = occ7), 'confirmada', 'rejeitar sem redistribuir: ocorrencia confirmada');

    -- ===== revisar ocorrencia =====
    perform pg_temp.sess(ug);
    set local role authenticated;
    perform public.atend_revisar_ocorrencia(occ7, 'descartada', 'revisao');
    out := out || extensions.throws_ok(format($q$select public.atend_revisar_ocorrencia(%L, 'registrada', null)$q$, occ7),
      '22023', null, 'status de revisao invalido: 22023');
    out := out || extensions.throws_ok($q$select public.atend_revisar_ocorrencia(gen_random_uuid(), 'confirmada', null)$q$,
      '22023', null, 'ocorrencia inexistente: 22023');
    reset role;
    out := out || extensions.is((select status || '/' || revisor_id::text || '/' || observacao from public.atend_ocorrencias where id = occ7),
      'descartada/' || ug::text || '/revisao', 'gestor descarta ocorrencia: status, revisor e observacao');
    out := out || extensions.is((select revisado_em from public.atend_ocorrencias where id = occ7), now(), 'gestor descarta ocorrencia: revisado_em gravado');

    -- ===== assumir =====
    update public.atend_roleta set ultimo_corretor_id = ca;
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164','+5511933350008','nome','Elisa Prado','origem','meta'));
    at8 := (r->>'atendimento_id')::uuid;
    r := public.atend_iniciar_distribuicao(at8);
    conv8 := (r->>'convite_id')::uuid;
    out := out || extensions.is((r->>'corretor_id')::uuid, cb, 'preparo: convite do lead 8 vai para B');
    perform pg_temp.sess(ug);
    set local role authenticated;
    perform public.atend_assumir(at8, cc);
    reset role;
    out := out || extensions.is((select corretor_id from public.atend_atendimentos where id = at8), cc, 'assumir: dono = C');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at8), 'aceito', 'assumir: status aceito');
    out := out || extensions.is((select aceito_em from public.atend_atendimentos where id = at8), now(), 'assumir: aceito_em gravado');
    out := out || extensions.is((select resultado from public.atend_convites where id = conv8), 'expirou', 'assumir: convite aberto fechado como expirou');
    out := out || extensions.is((select respondido_em from public.atend_convites where id = conv8), now(), 'assumir: convite com respondido_em');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at8), 0, 'assumir: nenhuma ocorrencia');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at8), 1, 'assumir: nenhum convite novo');
    r := public.atend_responder_convite(conv8, pb, 'aceitar', 'wamid.T12-late');
    out := out || extensions.is(r->>'resultado', 'expirou', 'toque tardio de B apos assumir: expirou');
    out := out || extensions.is((select corretor_id from public.atend_atendimentos where id = at8), cc, 'toque tardio: dono segue C');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at8 and tipo = 'atendimento_assumido'),
      jsonb_build_object('corretor_id', cc), 'evento atendimento_assumido so com id');
    r := public.atend_registrar_entrada(jsonb_build_object('env','staging','telefone_e164','+5511933350009','nome','Fabio Dias','origem','meta'));
    at9 := (r->>'atendimento_id')::uuid;
    perform pg_temp.sess(ug);
    set local role authenticated;
    out := out || extensions.throws_ok(format($q$select public.atend_assumir(%L, %L)$q$, at1, ca),
      '22023', null, 'assumir atendimento concluido: 22023');
    out := out || extensions.throws_ok(format($q$select public.atend_assumir(%L, gen_random_uuid())$q$, at8),
      '22023', null, 'assumir com corretor inexistente: 22023');

    -- ===== falha de atendimento =====
    falha := public.atend_registrar_falha(at8, 'demorou');
    out := out || extensions.throws_ok(format($q$select public.atend_registrar_falha(%L, 'x')$q$, at9),
      '22023', null, 'falha em atendimento sem dono: 22023');
    reset role;
    out := out || extensions.is((select tipo || '/' || status || '/' || corretor_id::text || '/' || revisor_id::text || '/' || observacao
      from public.atend_ocorrencias where id = falha), 'falha_atendimento/confirmada/' || cc::text || '/' || ug::text || '/demorou',
      'falha: ocorrencia falha_atendimento confirmada, do dono, pelo gestor');

    -- ===== correcao 1: dono atual, prazo da primeira imagem, comprovado_em =====
    -- imagem do corretor antigo depois do gestor assumir
    at10 := pg_temp.mkat('Gil Nunes', '+5511933350010', 2);
    perform pg_temp.sess(ug);
    set local role authenticated;
    perform public.atend_assumir(at10, cc);
    reset role;
    -- M1: assumir fecha a comprovacao pedida ao dono anterior, sem decisao e sem ocorrencia
    out := out || extensions.is((select decisao is null and decidido_em = now() from public.atend_comprovacoes where atendimento_id = at10), true,
      'assumir: comprovacao aberta do dono anterior encerrada sem decisao');
    out := out || extensions.is((select ator || ' ' || dados::text from public.atend_eventos where atendimento_id = at10 and tipo = 'comprovacao_sem_efeito'),
      'gestor ' || jsonb_build_object('comprovacao_id', (select id from public.atend_comprovacoes where atendimento_id = at10))::text,
      'assumir: evento comprovacao_sem_efeito (gestor), so com id');
    r := public.atend_registrar_comprovacao(pb, 'prints/t12-10.jpg', pg_temp.dsc('Gil', null, false));
    out := out || extensions.is(r, '{"sem_comprovacao_aberta": true}'::jsonb, 'imagem do corretor antigo apos assumir: sem_comprovacao_aberta');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at10), 0, 'corretor antigo: nenhuma ocorrencia');
    out := out || extensions.is((select status || '/' || corretor_id::text from public.atend_atendimentos where id = at10), 'aceito/' || cc::text,
      'corretor antigo: atendimento segue com o novo dono');
    out := out || extensions.is((select storage_path is null and recebida_em is null from public.atend_comprovacoes where atendimento_id = at10), true,
      'corretor antigo: nada gravado na comprovacao');

    -- primeira imagem fora do prazo: nada gravado
    at11 := pg_temp.mkat('Hugo Reis', '+5511933350011', 1);
    update public.atend_comprovacoes set vence_em = now() - interval '1 second' where atendimento_id = at11;
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-11.jpg', pg_temp.dsc('Hugo', null));
    out := out || extensions.is(r, '{"sem_comprovacao_aberta": true, "motivo": "fora_do_prazo"}'::jsonb, 'primeira imagem apos o prazo: fora_do_prazo');
    out := out || extensions.is((select storage_path is null and recebida_em is null and resultado_auto is null and decisao is null
      from public.atend_comprovacoes where atendimento_id = at11), true, 'fora_do_prazo: nada gravado na comprovacao');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at11 and tipo = 'comprovacao_recebida'), 0,
      'fora_do_prazo: nenhum evento comprovacao_recebida');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at11), 'aceito', 'fora_do_prazo: atendimento segue aceito');

    update public.atend_comprovacoes set decisao = 'rejeitada', decidido_em = now() where atendimento_id = at11;  -- evita duas abertas do mesmo corretor no mesmo instante

    -- reenvio depois do prazo, com primeira imagem no prazo: aceito
    at12 := pg_temp.mkat('Iara Melo', '+5511933350012', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-12a.jpg', pg_temp.dsc('Iara', null, true, true, false));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'preparo: primeira imagem no prazo e duvidosa');
    update public.atend_comprovacoes set vence_em = now() - interval '1 second' where atendimento_id = at12;
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-12b.jpg', pg_temp.dsc('Iara', null));
    out := out || extensions.is(r->>'resultado_auto', 'valido', 'reenvio apos o prazo (primeira imagem no prazo): aceito e valido');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at12), 'comprovado', 'reenvio apos o prazo: comprovado');

    -- print valido depois de cliente_respondeu: comprovado_em gravado, status nao regride
    at13 := pg_temp.mkat('Jose Lima', '+5511933350013', 1);
    perform pg_temp.sess(ua);
    set local role authenticated;
    perform public.atend_marcar(at13, 'cliente_respondeu');
    reset role;
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-13.jpg', pg_temp.dsc('Jose', null));
    out := out || extensions.is(r->>'resultado_auto', 'valido', 'print valido apos cliente_respondeu: valido');
    out := out || extensions.is((select comprovado_em from public.atend_atendimentos where id = at13), now(), 'apos cliente_respondeu: comprovado_em gravado');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at13), 'cliente_respondeu', 'apos cliente_respondeu: status nao regride');
    perform pg_temp.sess(ua);
    set local role authenticated;
    perform public.atend_marcar(at13, 'concluido');
    reset role;
    out := out || extensions.is((select status from public.atend_atendimentos where id = at13), 'concluido', 'corretor conclui depois de comprovado');

    -- gestor aprova depois de cliente_respondeu: comprovado_em gravado
    at14 := pg_temp.mkat('Lia Prado', '+5511933350014', 1);
    r := public.atend_registrar_comprovacao(pa, 'prints/t12-14.jpg', pg_temp.dsc('Lia', null, true, true, false));
    select id into comp14 from public.atend_comprovacoes where atendimento_id = at14;
    perform pg_temp.sess(ua);
    set local role authenticated;
    perform public.atend_marcar(at14, 'cliente_respondeu');
    reset role;
    perform pg_temp.sess(ug);
    set local role authenticated;
    perform public.atend_revisar_comprovacao(comp14, 'aprovada', false, null);
    reset role;
    out := out || extensions.is((select comprovado_em from public.atend_atendimentos where id = at14), now(), 'gestor aprova apos cliente_respondeu: comprovado_em gravado');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at14), 'cliente_respondeu', 'gestor aprova apos cliente_respondeu: status nao regride');

    -- ===== F8: corretor nao conclui com comprovacao pendente; gestor pode =====
    at15 := pg_temp.mkat('Rui Alves', '+5511933350015', 1);
    perform pg_temp.sess(ua);
    set local role authenticated;
    out := out || extensions.throws_ok(format($q$select public.atend_marcar(%L, 'concluido')$q$, at15),
      '22023', 'atend_marcar: comprovacao pendente', 'corretor conclui com comprovacao pendente: 22023');
    reset role;
    out := out || extensions.is((select status || '/' || (concluido_em is null)::text from public.atend_atendimentos where id = at15), 'aceito/true',
      'comprovacao pendente: atendimento segue aceito, sem concluido_em');
    perform pg_temp.sess(ug);
    set local role authenticated;
    perform public.atend_marcar(at15, 'concluido');
    reset role;
    out := out || extensions.is((select status from public.atend_atendimentos where id = at15), 'concluido', 'gestor conclui mesmo com comprovacao pendente');

    -- ===== permissoes =====
    out := out || extensions.is((select bool_and(not has_function_privilege('anon', p.oid, 'execute')
        and has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute'))
      from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_revisar_comprovacao','atend_revisar_ocorrencia','atend_registrar_falha','atend_assumir','atend_marcar')),
      true, 'funcoes de gestor e marcar: authenticated e service_role, nunca anon');
    out := out || extensions.is((select bool_and(not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute'))
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'atend_registrar_comprovacao'),
      true, 'atend_registrar_comprovacao: so service_role');

    -- ===== LGPD: eventos so com ids/enums =====
    select string_agg(dados::text, ' ') into ev from public.atend_eventos
      where atendimento_id in (at1, at2, at3, at4, at5, at6, at7, at8, at9);
    out := out || extensions.is(ev ~ '(Jo.o|Maria|Pedro|Ana|Bia|Caio|Davi|Elisa|5511933350|prints/|print nao|revisao|demorou)', false,
      'LGPD: eventos sem nome, telefone, arquivo nem texto livre');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
