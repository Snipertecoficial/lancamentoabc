-- Distribuicao de leads / Tarefa 6: varredura de prazos (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
-- now() fica parado dentro da transacao: os vencimentos sao simulados com update ... = now() - intervalo.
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

-- contagens esperadas da varredura
create or replace function pg_temp.cnt(p_conv int default 0, p_comp int default 0, p_ciclo int default 0,
                                       p_alerta int default 0, p_dist int default 0, p_enc int default 0) returns jsonb
language sql as $$
  select jsonb_build_object('convites_expirados', p_conv, 'comprovacoes_vencidas', p_comp, 'ciclos_reiniciados', p_ciclo,
                            'alertas', p_alerta, 'distribuicoes_iniciadas', p_dist, 'encerrados', p_enc);
$$;

-- nova entrada, ainda sem distribuir
create or replace function pg_temp.ent(p_fone text, p_nome text, p_origem text default 'whatsapp') returns uuid
language sql as $$
  select (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone, 'nome', p_nome,
                                                            'origem', p_origem)) ->> 'atendimento_id')::uuid;
$$;

create or replace function pg_temp.msg(p_at uuid, p_autor text, p_wa text) returns void
language sql as $$
  select public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', p_at,
    'direcao', case when p_autor = 'lead' then 'entrada' else 'saida' end, 'autor', p_autor, 'texto', 'oi', 'wa_message_id', p_wa));
$$;

-- libera os corretores de teste: fecha convites e comprovacoes abertos
create or replace function pg_temp.limpa() returns void
language sql as $$
  update public.atend_convites set respondido_em = now(), resultado = 'recusou'
    where respondido_em is null and corretor_id in (select id from public.atend_corretores where nome like '% T13');
  update public.atend_comprovacoes set decisao = 'aprovada', decidido_em = now()
    where decisao is null and corretor_id in (select id from public.atend_corretores where nome like '% T13');
$$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ca uuid := '00000000-0000-0000-0000-0000000013a1';
  cb uuid := '00000000-0000-0000-0000-0000000013a2';
  cc uuid := '00000000-0000-0000-0000-0000000013a3';
  cd uuid := '00000000-0000-0000-0000-0000000013a4';
  ug uuid := '00000000-0000-0000-0000-0000000013b1';
  pa text := '+5511900013001';
  pb text := '+5511900013002';
  pc text := '+5511900013003';
  pg text := '+5511900013901';
  r jsonb; conv uuid; comp uuid; amanha text; abre timestamptz; ev text;
  at1 uuid; at2 uuid; at3 uuid; at4 uuid; at5 uuid; at6 uuid; at7 uuid; at8 uuid; at9 uuid; at10 uuid;
  at11 uuid; at12 uuid; at13 uuid; at14 uuid; at15 uuid;
begin
  begin
    out := out || extensions.plan(92);

    insert into public.atend_corretores(id, nome, whatsapp_e164, ordem) values
      (ca, 'Corretor A T13', pa, 1), (cb, 'Corretor B T13', pb, 2), (cc, 'Corretor C T13', pc, 3),
      (cd, 'Corretor D T13', '+5511900013004', 4);
    update public.atend_config set gestores_whatsapp = array[pg], horario_operacao = null, prazo_aceite_s = 30,
      prazo_comprovacao_s = 60, pausa_ciclo_s = 300, max_ciclos = 3, alerta_repetido_s = 900, silencio_lead_s = 600,
      fechamento_auto_dias = 30;
    insert into auth.users(id, aud, role, email) values (ug, 'authenticated', 'authenticated', 'gestor-t13@example.invalid');
    insert into public.profiles(user_id, role, corretor_id) values (ug, 'gestor', null);

    -- ===== 1. convite vencido =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at1 := pg_temp.ent('+5511933360001', 'Rita Gomes', 'meta');
    r := public.atend_iniciar_distribuicao(at1);
    conv := (r->>'convite_id')::uuid;
    out := out || extensions.is((r->>'corretor_id')::uuid, ca, 'preparo: convite do lead 1 vai para A');
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(1), 'convite vencido: convites_expirados = 1, demais 0');
    out := out || extensions.is((select resultado || '/' || (respondido_em = now())::text from public.atend_convites where id = conv),
      'expirou/true', 'convite vencido: resultado expirou, respondido_em = now()');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at1), 1, 'convite vencido: 1 ocorrencia');
    out := out || extensions.is((select tipo || '/' || status || '/' || corretor_id::text || '/' || prazo_s || '/' || fila_prioritaria::text
        || '/' || (tempo_resposta_s is null)::text from public.atend_ocorrencias where atendimento_id = at1),
      'nao_aceitou/registrada/' || ca::text || '/30/false/true',
      'ocorrencia nao_aceitou registrada de A, prazo_s 30, ciclo 1 fora da fila prioritaria, tempo_resposta_s nulo');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = at1 and respondido_em is null), cb,
      'convite vencido: novo convite para o proximo (B)');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at1 and tipo = 'convite_expirado'),
      jsonb_build_object('convite_id', conv, 'corretor_id', ca, 'ciclo', 1), 'evento convite_expirado so com ids');
    r := public.atend_responder_convite(conv, pa, 'aceitar', 'wamid.T13-late1');
    out := out || extensions.is(r->>'resultado', 'expirou', 'toque tardio de A depois da varredura: expirou');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'convite: segunda varredura com tudo 0');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at1), 1,
      'convite: segunda varredura nao duplica ocorrencia');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at1), 2,
      'convite: segunda varredura nao cria convite');

    -- ===== 2. comprovacao vencida sem arquivo =====
    r := public.atend_responder_convite((select id from public.atend_convites where atendimento_id = at1 and respondido_em is null),
           pb, 'aceitar', 'wamid.T13-2');
    out := out || extensions.is(r->>'resultado', 'aceito', 'preparo: B aceita o lead 1');
    select id into comp from public.atend_comprovacoes where atendimento_id = at1;
    update public.atend_comprovacoes set vence_em = now() - interval '1 second' where id = comp;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 1), 'comprovacao vencida sem arquivo: comprovacoes_vencidas = 1');
    out := out || extensions.is((select tipo || '/' || status || '/' || corretor_id::text || '/' || comprovacao_id::text || '/' || prazo_s
        || '/' || (tempo_resposta_s is null)::text from public.atend_ocorrencias where atendimento_id = at1 and tipo = 'nao_confirmou'),
      'nao_confirmou/registrada/' || cb::text || '/' || comp::text || '/60/true', 'ocorrencia nao_confirmou registrada de B, ligada a comprovacao');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at1), 'prioritario', 'sem arquivo: atendimento prioritario');
    out := out || extensions.is((select corretor_id is null and prioritario from public.atend_atendimentos where id = at1), true,
      'sem arquivo: dono zerado e marcado prioritario');
    out := out || extensions.is((select contato_anterior_corretor_id from public.atend_atendimentos where id = at1), cb, 'sem arquivo: contato anterior = B');
    out := out || extensions.is((select ciclo from public.atend_atendimentos where id = at1), 1, 'sem arquivo: ciclo mantido');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = at1 and respondido_em is null), cc,
      'sem arquivo: novo convite para C (A e B ja chamados no ciclo)');
    out := out || extensions.is((select parametros->>'contato_anterior' from public.atend_saida
        where atendimento_id = at1 and destino = pc and template = 'convite_corretor'), 'Corretor B T13', 'convite novo leva contato_anterior');
    out := out || extensions.is((select parametros from public.atend_saida where atendimento_id = at1 and destino = pg and template = 'alerta_gestor'),
      jsonb_build_object('tipo', 'nao_confirmou', 'corretor_id', cb), 'alerta_gestor nao_confirmou na saida, so ids e enums');
    out := out || extensions.is((select decisao is null and decidido_em = now() from public.atend_comprovacoes where id = comp), true,
      'sem arquivo: comprovacao encerrada pela varredura, sem decisao');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'sem arquivo: segunda varredura com tudo 0');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at1 and tipo = 'nao_confirmou'), 1,
      'sem arquivo: segunda varredura nao duplica nao_confirmou');
    perform pg_temp.limpa();

    -- ===== 3. comprovacao de dono antigo (gestor assumiu) =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at2 := pg_temp.ent('+5511933360002', 'Sara Pinto', 'meta');
    r := public.atend_iniciar_distribuicao(at2);
    r := public.atend_responder_convite((r->>'convite_id')::uuid, pa, 'aceitar', 'wamid.T13-3');
    out := out || extensions.is(r->>'resultado', 'aceito', 'preparo: A aceita o lead 2');
    select id into comp from public.atend_comprovacoes where atendimento_id = at2;
    perform pg_temp.sess(ug);
    set local role authenticated;
    perform public.atend_assumir(at2, cd);
    reset role;
    update public.atend_comprovacoes set vence_em = now() - interval '1 second' where id = comp;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 1), 'comprovacao de dono antigo: tratada uma vez');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at2), 0,
      'dono mudou: nenhuma nao_confirmou');
    out := out || extensions.is((select status || '/' || corretor_id::text from public.atend_atendimentos where id = at2), 'aceito/' || cd::text,
      'dono mudou: lead segue aceito com D');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at2), 1, 'dono mudou: nenhum convite novo');
    out := out || extensions.is((select decisao is null and decidido_em = now() from public.atend_comprovacoes where id = comp), true,
      'dono mudou: comprovacao antiga encerrada sem decisao');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at2 and tipo = 'comprovacao_sem_efeito'),
      jsonb_build_object('comprovacao_id', comp), 'evento comprovacao_sem_efeito so com id');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'dono mudou: segunda varredura com tudo 0');
    perform pg_temp.limpa();

    -- ===== 4. comprovacao vencida com arquivo duvidoso / invalido =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at3 := pg_temp.ent('+5511933360003', 'Tina Rocha', 'meta');
    r := public.atend_iniciar_distribuicao(at3);
    r := public.atend_responder_convite((r->>'convite_id')::uuid, pa, 'aceitar', 'wamid.T13-4');
    r := public.atend_registrar_comprovacao(pa, 'prints/t13-4.jpg', pg_temp.dsc('Tina', null, true, true, false));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'preparo: print duvidoso de A no prazo');
    at4 := pg_temp.ent('+5511933360004', 'Ugo Prado', 'meta');
    r := public.atend_iniciar_distribuicao(at4);
    r := public.atend_responder_convite((r->>'convite_id')::uuid, pb, 'aceitar', 'wamid.T13-5');
    r := public.atend_registrar_comprovacao(pb, 'prints/t13-5.jpg', pg_temp.dsc('Ugo', null, false));
    out := out || extensions.is(r->>'resultado_auto', 'invalido', 'preparo: print invalido de B no prazo');
    update public.atend_comprovacoes set vence_em = now() - interval '1 second' where atendimento_id in (at3, at4);
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 2), 'com arquivo: comprovacoes_vencidas = 2');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at3), 0, 'duvidoso: nenhuma ocorrencia');
    out := out || extensions.is((select string_agg(tipo || '/' || status, ',') from public.atend_ocorrencias where atendimento_id = at4),
      'comprovacao_invalida/pendente_revisao', 'invalido: so a ocorrencia pendente de revisao, nenhuma por prazo');
    out := out || extensions.is((select status || '/' || corretor_id::text from public.atend_atendimentos where id = at3), 'aceito/' || ca::text,
      'duvidoso: o lead fica com A');
    out := out || extensions.is((select status || '/' || corretor_id::text from public.atend_atendimentos where id = at4), 'aceito/' || cb::text,
      'invalido: o lead fica com B');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at3 and tipo = 'comprovacao_em_revisao'),
      jsonb_build_object('comprovacao_id', (select id from public.atend_comprovacoes where atendimento_id = at3), 'resultado_auto', 'duvidoso'),
      'evento comprovacao_em_revisao so com id e enum');
    out := out || extensions.is((select decisao is null and decidido_em is null from public.atend_comprovacoes where atendimento_id = at3), true,
      'duvidoso: comprovacao segue aberta para o gestor');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'com arquivo: segunda varredura com tudo 0');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id in (at3, at4) and tipo = 'comprovacao_em_revisao'), 2,
      'comprovacao_em_revisao emitido uma vez por comprovacao');
    perform pg_temp.limpa();

    -- ===== 5. prioritario com proximo_ciclo_em passado =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at5 := pg_temp.ent('+5511933360005', 'Vera Lopes', 'meta');
    r := public.atend_iniciar_distribuicao(at5);   -- A chamado no ciclo 1
    perform pg_temp.limpa();
    update public.atend_atendimentos set status = 'prioritario', prioritario = true, proximo_ciclo_em = now() - interval '1 second' where id = at5;
    update public.atend_roleta set ultimo_corretor_id = cd;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 1), 'pausa vencida no ciclo 1: ciclos_reiniciados = 1');
    out := out || extensions.is((select ciclo || '/' || status || '/' || (proximo_ciclo_em is null)::text from public.atend_atendimentos where id = at5),
      '2/distribuindo/true', 'ciclo 2, distribuindo, pausa limpa');
    select id into conv from public.atend_convites where atendimento_id = at5 and respondido_em is null;
    out := out || extensions.is((select corretor_id::text || '/' || ciclo from public.atend_convites where id = conv), ca::text || '/2',
      'novo convite do ciclo 2 (A pode ser chamado de novo)');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'ciclo: segunda varredura com tudo 0');
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(1), 'convite do ciclo 2 vencido: convites_expirados = 1');
    out := out || extensions.is((select fila_prioritaria from public.atend_ocorrencias where atendimento_id = at5 and tipo = 'nao_aceitou'), true,
      'ocorrencia do ciclo 2 com fila_prioritaria = true');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = at5 and respondido_em is null), cb,
      'ciclo 2 segue para B');
    perform pg_temp.limpa();

    -- ===== 6. ciclo 3 esgotado =====
    at6 := pg_temp.ent('+5511933360006', 'Ines Prado', 'meta');
    update public.atend_atendimentos set status = 'prioritario', prioritario = true, ciclo = 3,
      proximo_ciclo_em = now() - interval '1 second', ultimo_alerta_em = now() - interval '14 minutes' where id = at6;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(), 'ciclo 3 esgotado, alerta ha 14 min: tudo 0');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at6 and template = 'alerta_gestor'), 0,
      'ciclo 3: sem alerta antes de 15 min');
    update public.atend_atendimentos set ultimo_alerta_em = now() - interval '16 minutes' where id = at6;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 1), 'ciclo 3, alerta ha 16 min: alertas = 1');
    out := out || extensions.is((select parametros from public.atend_saida where atendimento_id = at6 and destino = pg and template = 'alerta_gestor'),
      jsonb_build_object('tipo', 'sem_aceite_repetido', 'ciclo', 3), 'um alerta_gestor repetido, so enums');
    out := out || extensions.is((select ultimo_alerta_em from public.atend_atendimentos where id = at6), now(), 'ultimo_alerta_em atualizado');
    out := out || extensions.is((select ciclo || '/' || status from public.atend_atendimentos where id = at6), '3/prioritario',
      'ciclo 3: segue prioritario, sem novo ciclo');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at6), 0, 'ciclo 3: nenhum convite novo');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'ciclo 3: segunda varredura com tudo 0');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at6 and template = 'alerta_gestor'), 1,
      'ciclo 3: segunda varredura nao repete o alerta');

    -- ===== 7. distribuir_em vencido =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at7 := pg_temp.ent('+5511933360007', 'Olga Reis');
    perform pg_temp.msg(at7, 'lead', 'wamid.T13-7');
    update public.atend_atendimentos set distribuir_em = now() - interval '1 second' where id = at7;
    at8 := pg_temp.ent('+5511933360008', 'Paula Dias', 'form');
    update public.atend_atendimentos set distribuir_em = now() - interval '1 second' where id = at8;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 0, 2), 'distribuir_em vencido: distribuicoes_iniciadas = 2');
    out := out || extensions.is((select status || '/' || ciclo from public.atend_atendimentos where id = at7), 'distribuindo/1',
      'em_conversa vira distribuindo no ciclo 1');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at7 and respondido_em is null), 1,
      'em_conversa: convite enviado');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at8), 'distribuindo', 'form sem resposta: distribuindo');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at8 and tipo = 'distribuicao_pedida'),
      jsonb_build_object('motivo', 'form_sem_resposta'), 'form sem resposta: motivo form_sem_resposta no evento');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at7 and tipo = 'distribuicao_pedida'), 0,
      'lead que respondeu: sem evento form_sem_resposta');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'distribuir_em: segunda varredura com tudo 0');
    perform pg_temp.limpa();

    -- ===== 8. silencio do lead =====
    at9 := pg_temp.ent('+5511933360009', 'Rosa Melo');
    perform pg_temp.msg(at9, 'lead', 'wamid.T13-9a');
    perform pg_temp.msg(at9, 'ia', 'wamid.T13-9b');
    update public.atend_mensagens set criado_em = now() - interval '11 minutes' where atendimento_id = at9 and autor = 'lead';
    update public.atend_mensagens set criado_em = now() - interval '10 minutes' where atendimento_id = at9 and autor = 'ia';
    at10 := pg_temp.ent('+5511933360010', 'Suely Neri');
    perform pg_temp.msg(at10, 'lead', 'wamid.T13-10a');
    perform pg_temp.msg(at10, 'ia', 'wamid.T13-10b');
    update public.atend_mensagens set criado_em = now() - interval '11 minutes' where atendimento_id = at10 and autor = 'lead';
    update public.atend_mensagens set criado_em = now() - interval '12 minutes' where atendimento_id = at10 and autor = 'ia';
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(), 'silencio: so agenda a distribuicao (nenhuma contagem)');
    out := out || extensions.is((select distribuir_em from public.atend_atendimentos where id = at9), now(),
      'silencio de 11 min apos resposta da IA: distribuir_em = agora (horario aberto)');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at9 and tipo = 'distribuicao_pedida'),
      jsonb_build_object('motivo', 'silencio'), 'silencio: evento distribuicao_pedida com motivo silencio');
    out := out || extensions.is((select distribuir_em is null from public.atend_atendimentos where id = at10), true,
      'IA falou antes da ultima mensagem do lead: nao distribui');
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 0, 1), 'silencio: a varredura seguinte inicia a distribuicao');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at9), 'distribuindo', 'silencio: distribuindo');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at9 and tipo = 'distribuicao_pedida'), 1,
      'silencio: evento nao se repete');
    perform pg_temp.limpa();

    -- ===== 9. encerramento automatico =====
    at11 := pg_temp.ent('+5511933360011', 'Tais Vidal');
    at12 := pg_temp.ent('+5511933360012', 'Ugo Lima');
    update public.atend_atendimentos set ultima_atividade_em = now() - interval '31 days' where id = at11;
    update public.atend_atendimentos set ultima_atividade_em = now() - interval '29 days' where id = at12;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 0, 0, 1), '31 dias sem atividade: encerrados = 1');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at11), 'encerrado_auto', '31 dias: encerrado_auto');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at12), 'novo', '29 dias: segue aberto');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'encerramento: segunda varredura com tudo 0');

    -- ===== 10. fora do horario de operacao =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at13 := pg_temp.ent('+5511933360013', 'Vania Cruz', 'meta');
    r := public.atend_iniciar_distribuicao(at13);
    conv := (r->>'convite_id')::uuid;
    at14 := pg_temp.ent('+5511933360014', 'Wagner Sa', 'meta');
    update public.atend_atendimentos set status = 'prioritario', prioritario = true, ciclo = 1,
      proximo_ciclo_em = now() - interval '1 second' where id = at14;
    at15 := pg_temp.ent('+5511933360015', 'Xenia Faria', 'meta');
    update public.atend_atendimentos set distribuir_em = now() - interval '1 second' where id = at15;
    -- so amanha tem faixa: hoje esta fechado e a proxima abertura e amanha 08:00 (Sao Paulo)
    amanha := (array['dom','seg','ter','qua','qui','sex','sab'])[extract(dow from ((now() at time zone 'America/Sao_Paulo')::date + 1))::int + 1];
    abre := (((now() at time zone 'America/Sao_Paulo')::date + 1) + time '08:00') at time zone 'America/Sao_Paulo';
    update public.atend_config set horario_operacao = jsonb_build_object(amanha, jsonb_build_array(jsonb_build_array('08:00', '18:00')));
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    r := public.atend_varrer_prazos();
    out := out || extensions.is(r, pg_temp.cnt(1), 'fora do horario: so o convite vencido e fechado');
    out := out || extensions.is((select resultado || '/' || (respondido_em = now())::text from public.atend_convites where id = conv), 'expirou/true',
      'fora do horario: convite fechado como expirou');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at13), 0, 'fora do horario: nenhuma ocorrencia');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at13 and respondido_em is null), 0,
      'fora do horario: nenhum convite novo');
    out := out || extensions.is((select distribuir_em from public.atend_atendimentos where id = at13), abre,
      'fora do horario: distribuir_em = proxima abertura (amanha 08:00)');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at13), 'novo',
      'fora do horario: volta para novo (sem mensagem do lead) e o passo 4 retoma na abertura');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at13 and tipo = 'fora_do_horario'),
      jsonb_build_object('convite_id', conv, 'corretor_id', ca, 'ciclo', 1), 'evento fora_do_horario so com ids');
    out := out || extensions.is((select ciclo || '/' || status from public.atend_atendimentos where id = at14), '1/prioritario',
      'fora do horario: ciclo nao reinicia');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at15), 'novo',
      'fora do horario: distribuicao agendada nao inicia');
    r := public.atend_responder_convite(conv, pa, 'aceitar', 'wamid.T13-late10');
    out := out || extensions.is(r->>'resultado', 'expirou', 'toque tardio fora do horario: expirou');
    out := out || extensions.is(public.atend_varrer_prazos(), pg_temp.cnt(), 'fora do horario: segunda varredura com tudo 0');
    update public.atend_config set horario_operacao = null;

    -- ===== job, permissoes e LGPD =====
    out := out || extensions.is((select count(*)::int from cron.job where jobname = 'atend-varrer-prazos' and schedule = '5 seconds'), 1,
      'job atend-varrer-prazos agendado a cada 5 seconds');
    out := out || extensions.is((select command from cron.job where jobname = 'atend-varrer-prazos'), 'select public.atend_varrer_prazos()',
      'job chama atend_varrer_prazos');
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'atend_varrer_prazos'),
      true, 'atend_varrer_prazos: so service_role, security definer, search_path vazio');
    select string_agg(dados::text, ' ') into ev from public.atend_eventos
      where atendimento_id in (at1, at2, at3, at4, at5, at6, at7, at8, at9, at10, at11, at12, at13, at14, at15);
    select ev || ' ' || string_agg(parametros::text, ' ') into ev from public.atend_saida
      where template = 'alerta_gestor' and atendimento_id in (at1, at2, at3, at4, at5, at6, at7, at8, at9, at10, at11, at12, at13, at14, at15);
    out := out || extensions.is(ev ~ '(Rita|Sara|Tina|Ugo|Vera|Ines|Olga|Paula|Rosa|Suely|Tais|Vania|Wagner|Xenia|5511933360|prints/)', false,
      'LGPD: eventos e alertas sem nome, telefone nem arquivo do lead');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
