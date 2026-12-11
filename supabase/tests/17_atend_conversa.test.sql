-- IA de leads Fase 2a / Tarefa 2: conversa agrupada, contexto sem PII, posse e travas de gasto (pgTAP).
-- Autocontido, nao deixa dados: tudo roda dentro de um bloco revertido (ROLLBACK_TESTS).
-- now() fica parado dentro da transacao: prazos vencidos e mensagens "antigas" sao simulados com update.
-- O atend_conversa_pegar pega tudo o que esta vencido; o teste olha so os atendimentos que criou (pg_temp.t17_ids).
-- Os segredos do Vault sao de teste (URL example.invalid) e so existem dentro da transacao revertida.
create extension if not exists pgtap with schema extensions;

create temp table if not exists t17_ids (id uuid primary key);

-- nova entrada pelo WhatsApp (o id entra no escopo do teste)
create or replace function pg_temp.ent(p_fone text, p_nome text, p_email text default null) returns uuid
language plpgsql as $$
declare v uuid;
begin
  v := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone, 'nome', p_nome,
                                                          'email', p_email, 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
  insert into pg_temp.t17_ids values (v) on conflict do nothing;
  return v;
end $$;

-- mensagem pelo caminho real (lead = entrada; ia = saida); devolve o id da mensagem
create or replace function pg_temp.msg(p_at uuid, p_autor text, p_texto text, p_fontes jsonb default null) returns bigint
language plpgsql as $$
declare v bigint;
begin
  perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', p_at,
    'direcao', case when p_autor = 'lead' then 'entrada' else 'saida' end, 'autor', p_autor, 'texto', p_texto,
    'fontes', p_fontes));
  select max(m.id) into v from public.atend_mensagens m where m.atendimento_id = p_at;
  return v;
end $$;

-- atend_conversa_pegar filtrado aos atendimentos do teste
create or replace function pg_temp.pega() returns jsonb
language plpgsql as $$
declare v jsonb;
begin
  select coalesce(jsonb_agg(x), '[]'::jsonb) into v
    from jsonb_array_elements(public.atend_conversa_pegar(1000)) x
    where (x ->> 'atendimento_id')::uuid in (select t.id from pg_temp.t17_ids t);
  return v;
end $$;

-- vence o prazo de agrupar/posse
create or replace function pg_temp.vence(p_at uuid) returns void
language sql as $$
  update public.atend_atendimentos a set responder_apos = now() - interval '1 second' where a.id = p_at;
$$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  pg text := '+5511900017901';
  at1 uuid; at2 uuid; at3 uuid; at4 uuid; at5 uuid; at6 uuid; at7 uuid; at8 uuid; at9 uuid; atn uuid;
  nomes text[] := array['ana@x.com Silva', '11987654321', '(11)98765-4321 Ana'];
  crus text[] := array['ana@x.com', '11987654321', '(11)98765-4321'];
  tk int;
  c1 uuid := '00000000-0000-0000-0000-0000000017c1';
  r jsonb; ctx jsonb;
  m1 bigint; m2 bigint; mi bigint;
  s0 bigint; q0 bigint;
begin
  begin
    out := out || extensions.plan(61);

    update public.atend_config set gestores_whatsapp = array[pg], horario_operacao = null, alerta_repetido_s = 900,
      agrupar_s = 8, resposta_posse_s = 60, resposta_max_tentativas = 3, ia_max_chars = 2000,
      ia_max_respostas_dia_telefone = 60, ia_max_respostas_dia = 1000000;

    -- ===== esquema =====
    out := out || extensions.is((select string_agg(column_name || '=' || column_default, ',' order by column_name)
        from information_schema.columns where table_schema = 'public' and table_name = 'atend_config' and is_nullable = 'NO'
          and column_name in ('agrupar_s', 'resposta_posse_s', 'resposta_max_tentativas', 'ia_max_chars',
                              'ia_max_respostas_dia_telefone', 'ia_max_respostas_dia')),
      'agrupar_s=8,ia_max_chars=2000,ia_max_respostas_dia=2000,ia_max_respostas_dia_telefone=60,resposta_max_tentativas=3,resposta_posse_s=60',
      'atend_config: 6 colunas novas not null com os padroes');
    out := out || extensions.is((select count(*)::int from pg_constraint where conrelid = 'public.atend_config'::regclass and contype = 'c'
        and pg_get_constraintdef(oid) ~ '^CHECK \(\((agrupar_s|resposta_posse_s|resposta_max_tentativas|ia_max_chars|ia_max_respostas_dia_telefone|ia_max_respostas_dia) > 0\)\)$'),
      6, 'atend_config: check > 0 nas 6 colunas novas');
    out := out || extensions.throws_ok('update public.atend_config set agrupar_s = 0', '23514', null, 'agrupar_s = 0 e recusado');
    out := out || extensions.is((select string_agg(table_name || '.' || column_name || ':' || data_type || ':' || is_nullable
                                                   || ':' || coalesce(column_default, '-'), ',' order by table_name, column_name)
        from information_schema.columns where table_schema = 'public'
          and ((table_name = 'atend_atendimentos' and column_name in ('responder_apos', 'resposta_tentativas', 'ia_pausada', 'resposta_pega_em'))
            or (table_name = 'atend_mensagens' and column_name = 'fontes'))),
      'atend_atendimentos.ia_pausada:boolean:NO:false,atend_atendimentos.responder_apos:timestamp with time zone:YES:-,'
        || 'atend_atendimentos.resposta_pega_em:timestamp with time zone:YES:-,atend_atendimentos.resposta_tentativas:integer:NO:0,'
        || 'atend_mensagens.fontes:ARRAY:YES:-',
      'colunas novas em atend_atendimentos e atend_mensagens');

    -- ===== agrupar: 5 mensagens do lead =====
    at1 := pg_temp.ent('+5511917000001', 'Lia Moura', 'lia.t17@example.com');
    perform pg_temp.msg(at1, 'lead', 'msg um');
    perform pg_temp.msg(at1, 'lead', 'msg dois');
    perform pg_temp.msg(at1, 'lead', 'msg tres');
    perform pg_temp.msg(at1, 'lead', 'msg quatro');
    perform pg_temp.msg(at1, 'lead', 'msg cinco');
    -- criado_em forcado em 0, 1, 2, 4 e 6 s (a ultima e agora)
    update public.atend_mensagens m set criado_em = now() - interval '6 seconds'
        + make_interval(secs => (array[0, 1, 2, 4, 6])[x.n])
      from (select id, row_number() over (order by id) n from public.atend_mensagens where atendimento_id = at1) x
      where m.id = x.id;
    out := out || extensions.is((select responder_apos from public.atend_atendimentos where id = at1),
      (select max(criado_em) + interval '8 seconds' from public.atend_mensagens where atendimento_id = at1),
      'agrupar: responder_apos = ultima mensagem + agrupar_s');
    out := out || extensions.is(pg_temp.pega(), '[]'::jsonb, 'agrupar: antes do prazo, lista vazia');
    perform pg_temp.vence(at1);
    r := pg_temp.pega();
    out := out || extensions.is(jsonb_array_length(r), 1, 'agrupar: depois do prazo, 1 item');
    out := out || extensions.is((r -> 0 ->> 'atendimento_id') || ' ' || (r -> 0 ->> 'token'), at1::text || ' 1',
      'pegar: item do atendimento com token 1');
    out := out || extensions.is((select string_agg(e ->> 'texto', ',' order by o) from jsonb_array_elements(r -> 0 -> 'contexto' -> 'mensagens')
        with ordinality as t(e, o)), 'msg um,msg dois,msg tres,msg quatro,msg cinco',
      'agrupar: as 5 mensagens no contexto, da mais antiga para a mais nova');
    out := out || extensions.is((select resposta_tentativas || ' ' || (responder_apos = now() + interval '60 seconds')::text
        || ' ' || (resposta_pega_em = now())::text from public.atend_atendimentos where id = at1), '1 true true',
      'pegar: tentativas 1, posse ate agora + resposta_posse_s, resposta_pega_em marcada');
    out := out || extensions.is(pg_temp.pega(), '[]'::jsonb, 'posse: a segunda chamada volta vazia');

    -- ===== posse vencida e falha da IA =====
    perform pg_temp.vence(at1);
    r := pg_temp.pega();
    out := out || extensions.is((r -> 0 ->> 'token')::int, 2, 'posse vencida: entregue de novo com token 2');
    perform pg_temp.vence(at1);
    r := pg_temp.pega();
    out := out || extensions.is((r -> 0 ->> 'token')::int, 3, 'posse vencida de novo: token 3');
    perform pg_temp.vence(at1);
    r := pg_temp.pega();
    out := out || extensions.is(r, '[]'::jsonb, '4a tentativa: nao entrega');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at1 and tipo = 'ia_falhou'),
      jsonb_build_object('tentativas', 3), '4a tentativa: evento ia_falhou (so a contagem)');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'distribuicao_pedida'
        and dados = jsonb_build_object('motivo', 'ia_falhou'))
        || ' ' || (select (distribuir_em is not null)::text from public.atend_atendimentos where id = at1),
      '1 true', '4a tentativa: distribuicao pedida com motivo ia_falhou e distribuir_em marcado');
    out := out || extensions.is((select coalesce(responder_apos::text, 'nulo') || ' ' || resposta_tentativas
        from public.atend_atendimentos where id = at1), 'nulo 0', '4a tentativa: responder_apos nulo e tentativas zeradas');

    -- ===== resposta da IA =====
    at2 := pg_temp.ent('+5511917000002', 'Rui Teles');
    m1 := pg_temp.msg(at2, 'lead', 'quero saber do apartamento');
    perform pg_temp.vence(at2);
    r := pg_temp.pega();
    out := out || extensions.is((r -> 0 ->> 'token')::int, 1, 'resposta: conversa pega com token 1');
    mi := pg_temp.msg(at2, 'ia', 'resposta da IA', '[1, 2]'::jsonb);
    out := out || extensions.is((select coalesce(a.responder_apos::text, 'nulo') || ' ' || a.resposta_tentativas || ' ' || m.fontes::text
        || ' ' || coalesce((select l.fontes::text from public.atend_mensagens l where l.id = m1), 'nulo')
        from public.atend_atendimentos a, public.atend_mensagens m where a.id = at2 and m.id = mi),
      'nulo 0 {1,2} nulo', 'resposta saida/ia: responder_apos nulo, tentativas 0, fontes gravado (so na mensagem da IA)');

    -- mensagem do lead durante a posse
    m1 := pg_temp.msg(at2, 'lead', 'e o preco');
    perform pg_temp.vence(at2);
    r := pg_temp.pega();
    m2 := pg_temp.msg(at2, 'lead', 'e a vaga');
    out := out || extensions.is((select responder_apos from public.atend_atendimentos where id = at2), now() + interval '60 seconds',
      'mensagem durante a posse: nao encurta a posse');
    -- a posse comecou ha 30 s; as mensagens ja respondidas chegaram antes, a nova 10 s atras
    update public.atend_atendimentos set resposta_pega_em = now() - interval '30 seconds' where id = at2;
    update public.atend_mensagens set criado_em = now() - interval '40 seconds' where atendimento_id = at2 and id < m2;
    update public.atend_mensagens set criado_em = now() - interval '10 seconds' where id = m2;
    perform pg_temp.msg(at2, 'ia', 'sobre o preco');
    out := out || extensions.is((select responder_apos::text || ' ' || resposta_tentativas from public.atend_atendimentos where id = at2),
      (now() - interval '2 seconds')::text || ' 0', 'lead falou durante a posse: responder_apos continua marcado (ultima + agrupar_s)');
    r := pg_temp.pega();
    out := out || extensions.is((r -> 0 ->> 'atendimento_id') || ' ' || (r -> 0 ->> 'token'), at2::text || ' 3',
      'lead falou durante a posse: a conversa volta a ser entregue (3a posse, token 3: o token nunca volta)');
    perform pg_temp.msg(at2, 'ia', 'sobre a vaga');

    -- ===== ia_pausada =====
    at3 := pg_temp.ent('+5511917000003', 'Ana Paz');
    perform pg_temp.msg(at3, 'lead', 'oi');
    update public.atend_atendimentos set ia_pausada = true where id = at3;
    perform pg_temp.vence(at3);
    out := out || extensions.is(pg_temp.pega(), '[]'::jsonb, 'ia_pausada: nunca entregue');
    out := out || extensions.is((select resposta_tentativas from public.atend_atendimentos where id = at3), 0,
      'ia_pausada: tentativas intactas');
    update public.atend_atendimentos set status = 'concluido', responder_apos = null where id = at3;

    -- ===== token de posse: resposta atrasada de uma posse vencida =====
    at8 := pg_temp.ent('+5511917000009', 'Edu Neves');
    perform pg_temp.msg(at8, 'lead', 'tem garagem');
    perform pg_temp.vence(at8);
    r := pg_temp.pega();
    out := out || extensions.is((r -> 0 ->> 'token')::int, 1, 'token: o worker A pega com token 1');
    perform pg_temp.vence(at8);
    r := pg_temp.pega();
    out := out || extensions.is((r -> 0 ->> 'token')::int, 2, 'token: posse de A vence e o worker B pega com token 2');
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at8, 'direcao', 'saida', 'autor', 'ia',
      'texto', 'resposta atrasada de A', 'token', 1));
    out := out || extensions.is((select (select count(*)::int from public.atend_mensagens m where m.atendimento_id = at8 and m.autor = 'ia')
        || ' ' || a.resposta_tentativas || ' ' || (a.responder_apos = now() + interval '60 seconds')::text
        || ' ' || (a.resposta_pega_em = now())::text from public.atend_atendimentos a where a.id = at8),
      '1 2 true true', 'token 1 atrasado: mensagem gravada, posse de B intacta (tentativas 2, responder_apos e resposta_pega_em)');
    out := out || extensions.is((select string_agg(dados::text, ',') from public.atend_eventos where atendimento_id = at8 and tipo = 'resposta_atrasada'),
      jsonb_build_object('token', 1, 'token_atual', 2)::text, 'token 1 atrasado: evento resposta_atrasada so com os numeros');
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at8, 'direcao', 'saida', 'autor', 'ia',
      'texto', 'resposta de B', 'token', 2));
    out := out || extensions.is((select coalesce(responder_apos::text, 'nulo') || ' ' || resposta_tentativas
        || ' ' || (select count(*)::int from public.atend_eventos e where e.atendimento_id = at8 and e.tipo = 'resposta_atrasada')
        from public.atend_atendimentos where id = at8), 'nulo 0 1', 'token 2 (posse atual): a posse e liberada, sem novo resposta_atrasada');
    update public.atend_atendimentos set status = 'concluido', responder_apos = null where id = at8;

    -- ===== token monotonico (ABA): a posse liberada nao recicla o token =====
    -- posse 1 com token 1, respondida e liberada; posse 2 nova. No esquema antigo a posse 2 tambem teria token 1,
    -- e uma resposta muito atrasada da posse 1 (token 1) liberaria a posse 2.
    at9 := pg_temp.ent('+5511917000010', 'Teo Ramos');
    perform pg_temp.msg(at9, 'lead', 'tem piscina');
    perform pg_temp.vence(at9);
    r := pg_temp.pega();
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at9, 'direcao', 'saida', 'autor', 'ia',
      'texto', 'resposta da posse 1', 'token', (r -> 0 ->> 'token')::int));
    perform pg_temp.msg(at9, 'lead', 'e academia');
    perform pg_temp.vence(at9);
    r := pg_temp.pega();
    tk := (r -> 0 ->> 'token')::int;
    out := out || extensions.is(tk, 2, 'token monotonico: a posse 2, depois de a posse 1 ser liberada, recebe token 2 (nao 1)');
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at9, 'direcao', 'saida', 'autor', 'ia',
      'texto', 'resposta muito atrasada da posse 1', 'token', 1));
    out := out || extensions.is((select a.resposta_tentativas || ' ' || (a.responder_apos = now() + interval '60 seconds')::text
        || ' ' || (a.resposta_pega_em = now())::text from public.atend_atendimentos a where a.id = at9),
      '1 true true', 'token antigo (1) da posse 1: a posse 2 continua de pe (tentativas, responder_apos e resposta_pega_em)');
    out := out || extensions.is((select string_agg(dados::text, ',') from public.atend_eventos where atendimento_id = at9 and tipo = 'resposta_atrasada'),
      jsonb_build_object('token', 1, 'token_atual', 2)::text, 'token antigo (1) da posse 1: evento resposta_atrasada');
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at9, 'direcao', 'saida', 'autor', 'ia',
      'texto', 'resposta da posse 2', 'token', tk));
    out := out || extensions.is((select coalesce(responder_apos::text, 'nulo') || ' ' || resposta_tentativas
        from public.atend_atendimentos where id = at9), 'nulo 0', 'token da posse 2: a posse 2 e liberada');
    update public.atend_atendimentos set status = 'concluido', responder_apos = null where id = at9;

    -- ===== atend_contexto =====
    insert into public.atend_corretores (id, nome, whatsapp_e164, ordem) values (c1, 'Carlos Pereira T17', '+5511900017801', 1);
    at5 := pg_temp.ent('+5511917000005', 'Bia Souza Lima', 'bia.t17@example.com');
    for i in 1..21 loop
      m1 := pg_temp.msg(at5, 'lead', 'curta ' || lpad(i::text, 2, '0'));
      update public.atend_mensagens set criado_em = now() - make_interval(secs => 100 - i) where id = m1;
    end loop;
    perform pg_temp.msg(at5, 'lead', repeat('a', 3000));
    perform pg_temp.msg(at5, 'ia', 'Ola Bia');
    update public.atend_atendimentos set corretor_id = c1, status = 'aceito', interesse = '{"tipo": "apartamento"}',
      resumo_ia = 'quer dois quartos' where id = at5;
    ctx := public.atend_contexto(at5);
    out := out || extensions.is((select count(*)::int || ' ' || min(e ->> 'texto') filter (where o = 1) || ' ' || min(e ->> 'texto') filter (where o = 20)
        from jsonb_array_elements(ctx -> 'mensagens') with ordinality as t(e, o)), '20 curta 04 Ola Bia',
      'contexto: as ultimas 20 mensagens, da mais antiga para a mais nova');
    out := out || extensions.is((select bool_and((select array_agg(k order by k) from jsonb_object_keys(e) k) = array['autor', 'texto', 'tipo'])
        from jsonb_array_elements(ctx -> 'mensagens') e), true, 'contexto: cada mensagem so com autor, tipo e texto');
    out := out || extensions.is((select length(e ->> 'texto') from jsonb_array_elements(ctx -> 'mensagens') e where e ->> 'texto' like 'aaa%'),
      2000, 'contexto: texto de 3000 chars sai com ia_max_chars (2000)');
    out := out || extensions.is(ctx::text ~ '\d{8,}|@', false, 'contexto: nenhum telefone nem e-mail no JSON inteiro');
    out := out || extensions.is(ctx ->> 'agora_local', to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
      'contexto: agora_local dd/mm/aaaa HH24:MI no fuso de SP');
    out := out || extensions.is(ctx -> 'em_horario', 'true'::jsonb, 'contexto: em_horario (horario nulo = sempre aberto)');
    out := out || extensions.is(ctx ->> 'proxima_abertura', to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
      'contexto: proxima_abertura em texto local (aberto = agora)');
    out := out || extensions.is((ctx ->> 'lead_primeiro_nome') || ' ' || (ctx ->> 'corretor_primeiro_nome') || ' ' || (ctx ->> 'status')
        || ' ' || (ctx ->> 'resumo_ia') || ' ' || (ctx -> 'interesse')::text || ' ' || (ctx ->> 'pediu_humano'),
      'Bia Carlos aceito quer dois quartos {"tipo": "apartamento"} false',
      'contexto: primeiros nomes, status, resumo_ia, interesse e pediu_humano');
    out := out || extensions.is((select array_agg(k order by k) from jsonb_object_keys(ctx) k),
      array['agora_local', 'corretor_primeiro_nome', 'em_horario', 'interesse', 'lead_primeiro_nome', 'mensagens', 'pediu_humano',
            'proxima_abertura', 'resumo_ia', 'status'],
      'contexto: so as chaves combinadas (sem telefone, e-mail nem ids)');
    out := out || extensions.is((select (public.atend_contexto(at1) -> 'corretor_primeiro_nome') = 'null'::jsonb), true,
      'contexto sem dono: corretor_primeiro_nome nulo');
    out := out || extensions.throws_ok('select public.atend_contexto(''00000000-0000-0000-0000-000000000000'')', '22023', null,
      'contexto de atendimento inexistente: erro 22023');
    update public.atend_atendimentos set status = 'concluido', responder_apos = null where id = at5;

    -- ===== primeiro nome do lead pela mascara: e-mail ou telefone no campo de nome vira nulo =====
    for i in 1..3 loop
      atn := pg_temp.ent('+55119170001' || lpad(i::text, 2, '0'), nomes[i]);
      ctx := public.atend_contexto(atn);
      out := out || extensions.is(coalesce(ctx ->> 'lead_primeiro_nome', 'nulo') || ' ' || (strpos(ctx::text, crus[i]) > 0)::text
          || ' ' || (ctx::text ~ '\d{8,}|@')::text,
        'nulo false false', 'contexto: nome "' || nomes[i] || '" da lead_primeiro_nome nulo e nada cru no JSON');
      update public.atend_atendimentos set status = 'concluido', responder_apos = null where id = atn;
    end loop;

    -- ===== trava por telefone =====
    update public.atend_config set ia_max_respostas_dia_telefone = 2;
    at6 := pg_temp.ent('+5511917000006', 'Caio Reis');
    perform pg_temp.msg(at6, 'lead', 'oi');
    perform pg_temp.msg(at6, 'ia', 'resposta 1');
    perform pg_temp.msg(at6, 'lead', 'e entao');
    perform pg_temp.msg(at6, 'ia', 'resposta 2');
    perform pg_temp.msg(at6, 'lead', 'mais uma');
    perform pg_temp.vence(at6);
    out := out || extensions.is(pg_temp.pega(), '[]'::jsonb, 'trava por telefone: no limite, nao entrega');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at6 and tipo = 'limite_ia_lead'), 1,
      'trava por telefone: evento limite_ia_lead');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at6 and tipo = 'distribuicao_pedida'
        and dados = jsonb_build_object('motivo', 'limite_ia'))
        || ' ' || (select (distribuir_em is not null)::text || ' ' || coalesce(responder_apos::text, 'nulo') from public.atend_atendimentos where id = at6),
      '1 true nulo', 'trava por telefone: distribuicao pedida (limite_ia) e responder_apos nulo');
    perform pg_temp.msg(at6, 'lead', 'alo');
    perform pg_temp.vence(at6);
    out := out || extensions.is(pg_temp.pega(), '[]'::jsonb, 'trava por telefone: segue sem entregar');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at6 and tipo = 'limite_ia_lead'), 1,
      'trava por telefone: limite_ia_lead uma vez por dia');
    update public.atend_config set ia_max_respostas_dia_telefone = 60;
    update public.atend_atendimentos set status = 'concluido', responder_apos = null where id = at6;

    -- ===== trava total =====
    update public.atend_config set ia_max_respostas_dia = 1;
    at7 := pg_temp.ent('+5511917000007', 'Davi Luz');
    perform pg_temp.msg(at7, 'lead', 'oi');
    perform pg_temp.vence(at7);
    select coalesce(max(id), 0) into s0 from public.atend_saida;
    out := out || extensions.is(pg_temp.pega(), '[]'::jsonb, 'trava total: nao entrega nenhuma');
    out := out || extensions.is((select resposta_tentativas || ' ' || (responder_apos < now())::text from public.atend_atendimentos where id = at7),
      '0 true', 'trava total: a conversa segue a espera, sem gastar tentativa');
    perform pg_temp.pega();
    out := out || extensions.is((select string_agg(destino || ' ' || template || ' ' || (parametros ->> 'tipo'), ',')
        from public.atend_saida where id > s0), pg || ' alerta_gestor limite_ia_total',
      'trava total: um so alerta_gestor limite_ia_total em duas chamadas');
    update public.atend_config set ia_max_respostas_dia = 1000000;

    -- ===== varredura: aviso ao n8n uma vez por rodada =====
    update public.atend_atendimentos set status = 'concluido', responder_apos = null where id in (select id from pg_temp.t17_ids);
    delete from vault.secrets where name in ('atend_n8n_url', 'atend_n8n_secret');
    perform vault.create_secret('https://example.invalid/atend', 'atend_n8n_url');
    perform vault.create_secret('segredo-teste-t17', 'atend_n8n_secret');
    at4 := pg_temp.ent('+5511917000004', 'Gil Mota');
    perform pg_temp.msg(at4, 'lead', 'oi');
    at7 := pg_temp.ent('+5511917000008', 'Ivo Lins');
    perform pg_temp.msg(at7, 'lead', 'oi');
    perform pg_temp.vence(at4);
    perform pg_temp.vence(at7);
    select coalesce(max(id), 0) into q0 from net.http_request_queue;
    perform public.atend_varrer_prazos();
    out := out || extensions.is((select count(*)::int || ' ' || min(convert_from(body, 'UTF8')) from net.http_request_queue where id > q0),
      '1 {"evento": "saida"}', 'varredura com 2 conversas vencidas: 1 aviso ao n8n na rodada');
    -- trava total atingida (ja ha respostas da IA nas ultimas 24 h): o pegar devolveria [], entao nao avisa
    update public.atend_config set ia_max_respostas_dia = 1;
    select coalesce(max(id), 0) into q0 from net.http_request_queue;
    perform public.atend_varrer_prazos();
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0), 0,
      'trava total atingida com conversas vencidas: a varredura nao avisa o n8n');
    update public.atend_config set ia_max_respostas_dia = 1000000;
    update public.atend_atendimentos set ia_pausada = true where id in (at4, at7);
    select coalesce(max(id), 0) into q0 from net.http_request_queue;
    perform public.atend_varrer_prazos();
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0), 0,
      'varredura so com conversas pausadas: nenhum aviso');

    -- ===== distribuicao: lista branca =====
    out := out || extensions.throws_ok(format('select public.atend_pedir_distribuicao(%L, %L)', at4, 'motivo_qualquer'), '22023', null,
      'pedir_distribuicao segue recusando motivo fora da lista');

    -- ===== permissoes =====
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.oid in ('public.atend_conversa_pegar(int)'::regprocedure, 'public.atend_contexto(uuid)'::regprocedure)
        and has_function_privilege('n8n_atend', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        and not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']), 2,
      'pegar e contexto: n8n_atend e service_role executam; anon e authenticated nao; security definer, search_path vazio');
    out := out || extensions.is((select string_agg(p.proname || ':' || has_function_privilege('n8n_atend', p.oid, 'execute')::text
          || has_function_privilege('service_role', p.oid, 'execute')::text
          || has_function_privilege('anon', p.oid, 'execute')::text
          || has_function_privilege('authenticated', p.oid, 'execute')::text, ',' order by p.proname)
        from pg_proc p where p.pronamespace = 'public'::regnamespace
          and p.proname in ('atend_registrar_mensagem', 'atend_pedir_distribuicao', 'atend_varrer_prazos')),
      'atend_pedir_distribuicao:truetruefalsefalse,atend_registrar_mensagem:truetruefalsefalse,atend_varrer_prazos:falsetruefalsefalse',
      'funcoes recriadas mantem os grants');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
