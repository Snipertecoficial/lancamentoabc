-- Distribuicao de leads / Tarefa 6: varredura de prazos (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
-- now() fica parado dentro da transacao: os vencimentos sao simulados com update ... = now() - intervalo.
-- Contagens e asserções olham so os atendimentos criados pelo teste (pg_temp.t13_ids), entao o teste nao depende de
-- haver ou nao leads reais. Atencao: enquanto roda (menos de 1 s), a varredura chamada pelo teste trava a linha de
-- atend_roleta e as linhas reais que estiverem vencidas (o job do cron as pula com skip locked; tudo e revertido).
-- Como os testes 10 a 12, supoe que nao ha outros corretores ativos alem dos de teste.
create extension if not exists pgtap with schema extensions;

create temp table if not exists t13_ids (id uuid primary key);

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

-- roda a varredura e devolve as contagens SO dos atendimentos do teste, lidas da trilha (cada acao contada pela
-- varredura deixa exatamente um evento identificavel). Confere tambem que o retorno da funcao bate com a trilha
-- de todos os atendimentos tocados nesta chamada.
create or replace function pg_temp.varre() returns jsonb
language plpgsql as $$
declare
  v_ini bigint;
  g jsonb;
  todos jsonb;
  meus jsonb;
begin
  select coalesce(max(id), 0) into v_ini from public.atend_eventos;
  g := public.atend_varrer_prazos();
  select jsonb_build_object(
      'convites_expirados', count(*) filter (where e.tipo in ('convite_expirado', 'fora_do_horario', 'convite_nao_entregue')),
      'comprovacoes_vencidas', count(*) filter (where e.tipo in ('comprovacao_sem_efeito', 'comprovacao_em_revisao')
                                                  or (e.tipo = 'redistribuido' and e.ator = 'sistema')),
      'ciclos_reiniciados', count(*) filter (where e.tipo = 'ciclo_reiniciado'),
      'alertas', count(*) filter (where e.tipo = 'alerta_repetido'),
      'distribuicoes_iniciadas', count(*) filter (where e.tipo = 'distribuicao_retomada'
                                                    or (e.tipo = 'status_alterado' and e.dados ->> 'para' = 'distribuindo'
                                                        and e.dados ->> 'de' in ('novo', 'em_conversa'))),
      'encerrados', count(*) filter (where e.tipo = 'status_alterado' and e.dados ->> 'para' = 'encerrado_auto')),
    jsonb_build_object(
      'convites_expirados', count(*) filter (where t.id is not null and e.tipo in ('convite_expirado', 'fora_do_horario', 'convite_nao_entregue')),
      'comprovacoes_vencidas', count(*) filter (where t.id is not null and (e.tipo in ('comprovacao_sem_efeito', 'comprovacao_em_revisao')
                                                  or (e.tipo = 'redistribuido' and e.ator = 'sistema'))),
      'ciclos_reiniciados', count(*) filter (where t.id is not null and e.tipo = 'ciclo_reiniciado'),
      'alertas', count(*) filter (where t.id is not null and e.tipo = 'alerta_repetido'),
      'distribuicoes_iniciadas', count(*) filter (where t.id is not null and (e.tipo = 'distribuicao_retomada'
                                                    or (e.tipo = 'status_alterado' and e.dados ->> 'para' = 'distribuindo'
                                                        and e.dados ->> 'de' in ('novo', 'em_conversa')))),
      'encerrados', count(*) filter (where t.id is not null and e.tipo = 'status_alterado' and e.dados ->> 'para' = 'encerrado_auto'))
    into todos, meus
    from public.atend_eventos e left join pg_temp.t13_ids t on t.id = e.atendimento_id
    where e.id > v_ini and e.criado_em = now();   -- so os eventos desta transacao (o job pode gravar em paralelo)
  if (g - 'saidas_paradas') is distinct from todos then   -- saidas_paradas (passo 8, Tarefa 7) e testada no 14
    raise exception 'retorno da varredura (%) nao bate com a trilha (%)', g, todos;
  end if;
  return meus;
end $$;

-- nova entrada, ainda sem distribuir (o id entra no escopo do teste)
create or replace function pg_temp.ent(p_fone text, p_nome text, p_origem text default 'whatsapp') returns uuid
language plpgsql as $$
declare v uuid;
begin
  v := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone, 'nome', p_nome,
                                                          'origem', p_origem)) ->> 'atendimento_id')::uuid;
  insert into pg_temp.t13_ids values (v);
  return v;
end $$;

create or replace function pg_temp.msg(p_at uuid, p_autor text, p_wa text) returns void
language sql as $$
  select public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', p_at,
    'direcao', case when p_autor = 'lead' then 'entrada' else 'saida' end, 'autor', p_autor, 'texto', 'oi', 'wa_message_id', p_wa));
$$;

-- simula o n8n entregando o convite: pega a linha de saida do convite e marca como enviada com o token de posse
-- (a tentativa que o pegar devolveria). Sem isso o convite vencido conta como nao entregue (F1).
create or replace function pg_temp.entrega(p_conv uuid) returns void
language plpgsql as $$
declare v_id bigint; v_t int;
begin
  update public.atend_saida s set estado = 'enviando', tentativas = s.tentativas + 1, enviado_em = now()
    where s.template = 'convite_corretor' and s.parametros ->> 'convite_id' = p_conv::text and s.estado = 'pendente'
    returning s.id, s.tentativas into v_id, v_t;
  perform public.atend_saida_marcar(v_id, v_t, true, null, 'wamid.T13-entrega');
end $$;

-- erro simulado (F3): ocorrencia do atendimento indicado em t13.falha falha na gravacao
create or replace function pg_temp.t13_falha() returns trigger
language plpgsql as $$
begin
  if new.atendimento_id::text = current_setting('t13.falha', true) then
    raise exception 'falha simulada';
  end if;
  return new;
end $$;

-- libera os corretores de teste: fecha convites e comprovacoes abertos. Como ninguem e chamado em seguida (nao e
-- uma recusa de verdade), tira os leads do teste sem dono do caminho da retomada na abertura (passo 4b).
create or replace function pg_temp.limpa() returns void
language sql as $$
  update public.atend_atendimentos set distribuir_em = null
    where id in (select id from pg_temp.t13_ids) and corretor_id is null and status in ('distribuindo', 'prioritario');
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
  at11 uuid; at12 uuid; at13 uuid; at14 uuid; at15 uuid; at16 uuid; at17 uuid;
  at18 uuid; at19 uuid; at20 uuid; at21 uuid; at22 uuid; at23 uuid; conv21 uuid; conv22 uuid; sid bigint;
begin
  begin
    out := out || extensions.plan(130);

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
    -- F1a: o prazo do convite recomeca quando o n8n confirma a entrega
    update public.atend_convites set vence_em = now() + interval '5 seconds' where id = conv;
    perform pg_temp.entrega(conv);
    out := out || extensions.is((select vence_em from public.atend_convites where id = conv), now() + interval '30 seconds',
      'entrega confirmada (marcar ok com a tentativa): vence_em = agora + prazo_aceite_s');
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    r := pg_temp.varre();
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
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'convite: segunda varredura com tudo 0');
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
    r := pg_temp.varre();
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
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'sem arquivo: segunda varredura com tudo 0');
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
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(), 'comprovacao de dono antigo: ja encerrada pelo assumir (M1), a varredura nao a trata');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at2), 0,
      'dono mudou: nenhuma nao_confirmou');
    out := out || extensions.is((select status || '/' || corretor_id::text from public.atend_atendimentos where id = at2), 'aceito/' || cd::text,
      'dono mudou: lead segue aceito com D');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at2), 1, 'dono mudou: nenhum convite novo');
    out := out || extensions.is((select decisao is null and decidido_em = now() from public.atend_comprovacoes where id = comp), true,
      'dono mudou: comprovacao antiga encerrada sem decisao');
    out := out || extensions.is((select ator || ' ' || dados::text from public.atend_eventos where atendimento_id = at2 and tipo = 'comprovacao_sem_efeito'),
      'gestor ' || jsonb_build_object('comprovacao_id', comp)::text, 'evento comprovacao_sem_efeito (do assumir) so com id');
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'dono mudou: segunda varredura com tudo 0');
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
    r := pg_temp.varre();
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
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'com arquivo: segunda varredura com tudo 0');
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
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 1), 'pausa vencida no ciclo 1: ciclos_reiniciados = 1');
    out := out || extensions.is((select ciclo || '/' || status || '/' || (proximo_ciclo_em is null)::text from public.atend_atendimentos where id = at5),
      '2/distribuindo/true', 'ciclo 2, distribuindo, pausa limpa');
    select id into conv from public.atend_convites where atendimento_id = at5 and respondido_em is null;
    out := out || extensions.is((select corretor_id::text || '/' || ciclo from public.atend_convites where id = conv), ca::text || '/2',
      'novo convite do ciclo 2 (A pode ser chamado de novo)');
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'ciclo: segunda varredura com tudo 0');
    perform pg_temp.entrega(conv);
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    r := pg_temp.varre();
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
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(), 'ciclo 3 esgotado, alerta ha 14 min: tudo 0');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at6 and template = 'alerta_gestor'), 0,
      'ciclo 3: sem alerta antes de 15 min');
    update public.atend_atendimentos set ultimo_alerta_em = now() - interval '16 minutes' where id = at6;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 1), 'ciclo 3, alerta ha 16 min: alertas = 1');
    out := out || extensions.is((select parametros from public.atend_saida where atendimento_id = at6 and destino = pg and template = 'alerta_gestor'),
      jsonb_build_object('tipo', 'sem_aceite_repetido', 'ciclo', 3), 'um alerta_gestor repetido, so enums');
    out := out || extensions.is((select ultimo_alerta_em from public.atend_atendimentos where id = at6), now(), 'ultimo_alerta_em atualizado');
    out := out || extensions.is((select ciclo || '/' || status from public.atend_atendimentos where id = at6), '3/prioritario',
      'ciclo 3: segue prioritario, sem novo ciclo');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at6), 0, 'ciclo 3: nenhum convite novo');
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'ciclo 3: segunda varredura com tudo 0');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at6 and template = 'alerta_gestor'), 1,
      'ciclo 3: segunda varredura nao repete o alerta');

    -- ===== 7. distribuir_em vencido =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at7 := pg_temp.ent('+5511933360007', 'Olga Reis');
    perform pg_temp.msg(at7, 'lead', 'wamid.T13-7');
    update public.atend_atendimentos set distribuir_em = now() - interval '1 second' where id = at7;
    at8 := pg_temp.ent('+5511933360008', 'Paula Dias', 'form');
    update public.atend_atendimentos set distribuir_em = now() - interval '1 second' where id = at8;
    r := pg_temp.varre();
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
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'distribuir_em: segunda varredura com tudo 0');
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
    at23 := pg_temp.ent('+5511933360023', 'Gina Rios');
    update public.atend_atendimentos set entrada_em = now() - interval '11 minutes' where id = at23;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(), 'silencio: so agenda a distribuicao (nenhuma contagem)');
    out := out || extensions.is((select distribuir_em from public.atend_atendimentos where id = at9), now(),
      'silencio de 11 min apos resposta da IA: distribuir_em = agora (horario aberto)');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at9 and tipo = 'distribuicao_pedida'),
      jsonb_build_object('motivo', 'silencio'), 'silencio: evento distribuicao_pedida com motivo silencio');
    -- F4: a ultima mensagem e do lead e a IA nao respondeu (IA/n8n parados): distribui
    out := out || extensions.is((select distribuir_em from public.atend_atendimentos where id = at10), now(),
      'ultima mensagem do lead sem resposta da IA ha 11 min: distribuir_em = agora');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at10 and tipo = 'distribuicao_pedida'),
      jsonb_build_object('motivo', 'ia_sem_resposta'), 'ia_sem_resposta: evento distribuicao_pedida com o motivo');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at23 and tipo = 'distribuicao_pedida')
        || jsonb_build_object('agendado', (select distribuir_em = now() from public.atend_atendimentos where id = at23)),
      jsonb_build_object('motivo', 'sem_mensagem', 'agendado', true), 'novo sem nenhuma mensagem ha 11 min: distribui (sem_mensagem)');
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 0, 3), 'silencio, ia_sem_resposta e sem_mensagem: a varredura seguinte inicia as 3');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at9), 'distribuindo', 'silencio: distribuindo');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at9 and tipo = 'distribuicao_pedida'), 1,
      'silencio: evento nao se repete');
    perform pg_temp.limpa();

    -- ===== 9. encerramento automatico =====
    at11 := pg_temp.ent('+5511933360011', 'Tais Vidal');
    at12 := pg_temp.ent('+5511933360012', 'Ugo Lima');
    update public.atend_atendimentos set ultima_atividade_em = now() - interval '31 days' where id = at11;
    update public.atend_atendimentos set ultima_atividade_em = now() - interval '29 days' where id = at12;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 0, 0, 1), '31 dias sem atividade: encerrados = 1');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at11), 'encerrado_auto', '31 dias: encerrado_auto');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at12), 'novo', '29 dias: segue aberto');
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'encerramento: segunda varredura com tudo 0');

    -- ===== 10. fora do horario de operacao: pausa no ciclo 2 e retomada na abertura =====
    update public.atend_roleta set ultimo_corretor_id = cd;
    at13 := pg_temp.ent('+5511933360013', 'Vania Cruz', 'meta');
    update public.atend_atendimentos set status = 'prioritario', prioritario = true, ciclo = 1,
      proximo_ciclo_em = now() - interval '1 second' where id = at13;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 1), 'preparo: lead 13 entra no ciclo 2');
    select id into conv from public.atend_convites where atendimento_id = at13 and respondido_em is null;
    out := out || extensions.is((select corretor_id::text || '/' || ciclo from public.atend_convites where id = conv), ca::text || '/2',
      'preparo: convite do ciclo 2 vai para A');
    at14 := pg_temp.ent('+5511933360014', 'Wagner Sa', 'meta');
    update public.atend_atendimentos set status = 'prioritario', prioritario = true, ciclo = 1,
      proximo_ciclo_em = now() - interval '1 second' where id = at14;
    at15 := pg_temp.ent('+5511933360015', 'Xenia Faria', 'meta');
    update public.atend_atendimentos set distribuir_em = now() - interval '1 second' where id = at15;
    -- so amanha tem faixa: hoje esta fechado e a proxima abertura e amanha 08:00 (Sao Paulo)
    amanha := (array['dom','seg','ter','qua','qui','sex','sab'])[extract(dow from ((now() at time zone 'America/Sao_Paulo')::date + 1))::int + 1];
    abre := (((now() at time zone 'America/Sao_Paulo')::date + 1) + time '08:00') at time zone 'America/Sao_Paulo';
    update public.atend_config set horario_operacao = jsonb_build_object(amanha, jsonb_build_array(jsonb_build_array('08:00', '18:00')));
    perform pg_temp.entrega(conv);
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(1), 'fora do horario: so o convite vencido e fechado');
    out := out || extensions.is((select resultado || '/' || (respondido_em = now())::text from public.atend_convites where id = conv), 'expirou/true',
      'fora do horario: convite fechado como expirou');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at13), 0, 'fora do horario: nenhuma ocorrencia');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at13 and respondido_em is null), 0,
      'fora do horario: nenhum convite novo');
    out := out || extensions.is((select distribuir_em from public.atend_atendimentos where id = at13), abre,
      'fora do horario: distribuir_em = proxima abertura (amanha 08:00)');
    out := out || extensions.is((select ciclo || '/' || status || '/' || (proximo_ciclo_em is null)::text from public.atend_atendimentos where id = at13),
      '2/distribuindo/true', 'fora do horario: pausa mantem ciclo 2 e status (nao volta ao ciclo 1)');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at13 and tipo = 'fora_do_horario'),
      jsonb_build_object('convite_id', conv, 'corretor_id', ca, 'ciclo', 2), 'evento fora_do_horario so com ids');
    out := out || extensions.is((select ciclo || '/' || status from public.atend_atendimentos where id = at14), '1/prioritario',
      'fora do horario: ciclo nao reinicia');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at15), 'novo',
      'fora do horario: distribuicao agendada nao inicia');
    r := public.atend_responder_convite(conv, pa, 'aceitar', 'wamid.T13-late10');
    out := out || extensions.is(r->>'resultado', 'expirou', 'toque tardio fora do horario: expirou');
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'fora do horario: segunda varredura com tudo 0');

    -- abertura: os leads 14 e 15 saem do caminho; o 13 retoma no ciclo 2, sem alerta falso
    update public.atend_config set horario_operacao = null;
    update public.atend_atendimentos set status = 'concluido' where id in (at14, at15);
    update public.atend_atendimentos set distribuir_em = now() - interval '1 second' where id = at13;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 0, 1), 'abertura: distribuicoes_iniciadas = 1 (retomada)');
    out := out || extensions.is((select ciclo || '/' || status from public.atend_atendimentos where id = at13), '2/distribuindo',
      'abertura: segue no ciclo 2');
    out := out || extensions.is((select corretor_id::text || '/' || ciclo from public.atend_convites where atendimento_id = at13 and respondido_em is null),
      cb::text || '/2', 'abertura: convite para B no ciclo 2 (A ja foi chamado neste ciclo)');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at13 and tipo = 'ciclo_sem_aceite')
        + (select count(*)::int from public.atend_saida where atendimento_id = at13 and template = 'alerta_gestor'), 0,
      'abertura: nenhum ciclo_sem_aceite nem alerta_gestor falso');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at13 and tipo = 'distribuicao_retomada'),
      jsonb_build_object('ciclo', 2), 'evento distribuicao_retomada so com o ciclo');
    out := out || extensions.is(pg_temp.varre(), pg_temp.cnt(), 'abertura: segunda varredura com tudo 0');

    -- ===== 11. comprovacao encerrada pela varredura nao esconde outra ainda em revisao =====
    perform pg_temp.limpa();
    update public.atend_roleta set ultimo_corretor_id = cd;
    at16 := pg_temp.ent('+5511933360016', 'Yara Dias', 'meta');
    r := public.atend_iniciar_distribuicao(at16);
    r := public.atend_responder_convite((r->>'convite_id')::uuid, pa, 'aceitar', 'wamid.T13-16');
    r := public.atend_registrar_comprovacao(pa, 'prints/t13-16a.jpg', pg_temp.dsc('Yara', null, true, true, false));
    out := out || extensions.is(r->>'resultado_auto', 'duvidoso', 'preparo: print duvidoso de A no lead 16 (em revisao)');
    update public.atend_comprovacoes set pedida_em = now() - interval '5 minutes' where atendimento_id = at16;
    update public.atend_roleta set ultimo_corretor_id = cd;
    at17 := pg_temp.ent('+5511933360017', 'Zeca Lins', 'meta');
    r := public.atend_iniciar_distribuicao(at17);
    r := public.atend_responder_convite((r->>'convite_id')::uuid, pa, 'aceitar', 'wamid.T13-17');
    out := out || extensions.is(r->>'resultado', 'aceito', 'preparo: A aceita o lead 17');
    update public.atend_comprovacoes set vence_em = now() - interval '1 second' where atendimento_id = at17;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 1), 'lead 17 sem arquivo: comprovacao encerrada pela varredura');
    r := public.atend_registrar_comprovacao(pa, 'prints/t13-16b.jpg', pg_temp.dsc('Yara', null));
    out := out || extensions.is((r->>'resultado_auto') || '/' || (r->>'atendimento_id'), 'valido/' || at16::text,
      'novo print de A cai na comprovacao em revisao do lead 16, nao na encerrada do 17');
    out := out || extensions.is((select status from public.atend_atendimentos where id = at16), 'comprovado', 'lead 16 comprovado');

    -- ===== 12. F1: convite nunca entregue (n8n parado) nao pune o corretor =====
    perform pg_temp.limpa();
    update public.atend_roleta set ultimo_corretor_id = cd;
    at18 := pg_temp.ent('+5511933360018', 'Bruna Paz', 'meta');
    r := public.atend_iniciar_distribuicao(at18);
    conv := (r->>'convite_id')::uuid;
    select id into sid from public.atend_saida where template = 'convite_corretor' and parametros ->> 'convite_id' = conv::text;
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(1), 'convite nao entregue: fechado pela varredura (conta como convite vencido)');
    out := out || extensions.is((select resultado || '/' || (respondido_em = now())::text from public.atend_convites where id = conv),
      'expirou/true', 'nao entregue: convite fechado no formato da varredura');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at18), 0,
      'nao entregue: nenhuma ocorrencia (o corretor nunca recebeu o convite)');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at18 and tipo = 'convite_nao_entregue'),
      jsonb_build_object('convite_id', conv, 'corretor_id', ca, 'ciclo', 1), 'evento convite_nao_entregue so com ids');
    out := out || extensions.is((select estado from public.atend_saida where id = sid)
        || '/' || (select count(*)::int from public.atend_eventos where tipo = 'saida_falhou' and dados ->> 'saida_id' = sid::text),
      'falhou/1', 'nao entregue: a linha velha do convite falha (nao reenvia), com evento saida_falhou');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at18 and template = 'alerta_gestor'), 0,
      'nao entregue: sem alerta ao gestor');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = at18 and respondido_em is null), cb,
      'nao entregue: o lead segue para o proximo (B)');

    -- ===== 13. F2: 2 leads e 1 corretor livre: o 2o espera sem alerta e e convidado quando o corretor se libera =====
    perform pg_temp.limpa();
    update public.atend_corretores set ativo = false where id in (cb, cc, cd);
    update public.atend_roleta set ultimo_corretor_id = cd;
    at19 := pg_temp.ent('+5511933360019', 'Celia Ramos', 'meta');
    r := public.atend_iniciar_distribuicao(at19);
    conv := (r->>'convite_id')::uuid;
    out := out || extensions.is((r->>'corretor_id')::uuid, ca, 'preparo: lead 19 vai para A (unico ativo)');
    at20 := pg_temp.ent('+5511933360020', 'Dora Leite', 'meta');
    r := public.atend_iniciar_distribuicao(at20);
    out := out || extensions.is((r->>'aguardando_corretor')::boolean, true, '2o lead com A ocupado: aguardando_corretor');
    out := out || extensions.is((select status || '/' || prioritario::text || '/' || (proximo_ciclo_em is null)::text
        || '/' || (distribuir_em = now())::text from public.atend_atendimentos where id = at20),
      'distribuindo/false/true/true', 'aguardando: distribuindo, sem prioritario nem pausa, retomada agendada');
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(), 'A com convite aberto: a varredura tenta e o lead 20 segue aguardando');
    r := public.atend_responder_convite(conv, pa, 'aceitar', 'wamid.T13-19');
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(), 'A com comprovacao aberta: segue aguardando');
    out := out || extensions.is((select count(*)::int from public.atend_convites where atendimento_id = at20), 0,
      'aguardando: nenhum convite enquanto A esta ocupado');
    r := public.atend_registrar_comprovacao(pa, 'prints/t13-19.jpg', pg_temp.dsc('Celia', null));
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(0, 0, 0, 0, 1), 'A livre: a varredura retoma o lead 20');
    out := out || extensions.is((select corretor_id from public.atend_convites where atendimento_id = at20 and respondido_em is null), ca,
      'lead 20 recebe o convite de A quando ele se libera');
    out := out || extensions.is((select count(*)::int from public.atend_saida where atendimento_id = at20 and template = 'alerta_gestor')
        + (select count(*)::int from public.atend_eventos where atendimento_id = at20 and tipo = 'ciclo_sem_aceite'), 0,
      'lead que esperou: nenhum alerta nem ciclo_sem_aceite');
    update public.atend_corretores set ativo = true where id in (cb, cc, cd);

    -- ===== 14. F3: erro numa iteracao vira erro_varredura e a varredura segue =====
    perform pg_temp.limpa();
    update public.atend_roleta set ultimo_corretor_id = cd;
    at21 := pg_temp.ent('+5511933360021', 'Elsa Moura', 'meta');
    conv21 := (public.atend_iniciar_distribuicao(at21) ->> 'convite_id')::uuid;
    at22 := pg_temp.ent('+5511933360022', 'Fabi Nobre', 'meta');
    conv22 := (public.atend_iniciar_distribuicao(at22) ->> 'convite_id')::uuid;
    perform pg_temp.entrega(conv21);
    perform pg_temp.entrega(conv22);
    update public.atend_convites set vence_em = now() - interval '1 second' where id in (conv21, conv22);
    create trigger t13_falha before insert on public.atend_ocorrencias for each row execute function pg_temp.t13_falha();
    perform set_config('t13.falha', at21::text, true);
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(1), 'erro no lead 21: a varredura nao aborta e trata o lead 22');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at21 and tipo = 'erro_varredura'),
      jsonb_build_object('passo', 1, 'sqlstate', 'P0001'), 'evento erro_varredura so com o passo e o sqlstate');
    out := out || extensions.is((select respondido_em is null from public.atend_convites where id = conv21), true,
      'iteracao com erro e desfeita: o convite do lead 21 segue aberto');
    out := out || extensions.is((select count(*)::int from public.atend_ocorrencias where atendimento_id = at22 and tipo = 'nao_aceitou'), 1,
      'lead 22 tratado normalmente (ocorrencia nao_aceitou)');
    perform set_config('t13.falha', '', true);
    r := pg_temp.varre();
    out := out || extensions.is(r, pg_temp.cnt(1), 'sem o erro: a varredura seguinte trata o lead 21');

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
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'atend_registrar_comprovacao'),
      true, 'atend_registrar_comprovacao: so service_role, security definer, search_path vazio');
    select string_agg(dados::text, ' ') into ev from public.atend_eventos
      where atendimento_id in (select id from pg_temp.t13_ids);
    select ev || ' ' || string_agg(parametros::text, ' ') into ev from public.atend_saida
      where template = 'alerta_gestor' and atendimento_id in (select id from pg_temp.t13_ids);
    out := out || extensions.is(ev ~ '(Rita|Sara|Tina|Ugo|Vera|Ines|Olga|Paula|Rosa|Suely|Tais|Vania|Wagner|Xenia|Yara|Zeca|Bruna|Celia|Dora|Elsa|Fabi|Gina|5511933360|prints/)', false,
      'LGPD: eventos e alertas sem nome, telefone nem arquivo do lead');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
