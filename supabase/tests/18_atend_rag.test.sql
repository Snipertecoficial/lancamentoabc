-- IA de leads Fase 2a / Tarefa 3: RAG com validade, busca com nota minima, lacunas e mascara de dados pessoais (pgTAP).
-- Autocontido, nao deixa dados: tudo roda dentro de um bloco revertido (ROLLBACK_TESTS).
-- Os embeddings sao vetores sinteticos de 1536 dimensoes montados em SQL (nenhuma API).
-- Os testes olham so os titulos e ids que criaram.
create extension if not exists pgtap with schema extensions;

-- vetor unitario na posicao p1; se p2 vier, soma v2 nessa posicao (quase igual / parcialmente parecido)
create or replace function pg_temp.vec(p1 int, p2 int default null, v2 float8 default 0) returns extensions.vector
language sql as $$
  select (array_agg(case when i = p1 then 1.0 when i = p2 then v2 else 0.0 end order by i)::real[])::extensions.vector(1536)
    from generate_series(1, 1536) i;
$$;

-- trecho no formato do salvar
create or replace function pg_temp.trecho(p_ordem int, p_conteudo text, p_emb extensions.vector) returns jsonb
language sql as $$
  select jsonb_build_object('ordem', p_ordem, 'conteudo', p_conteudo, 'embedding', p_emb::text::jsonb, 'tokens', 10);
$$;

-- documento no formato do salvar (valido por 30 dias por padrao)
create or replace function pg_temp.doc(p_titulo text, p_valido date default null) returns jsonb
language sql as $$
  select jsonb_build_object('titulo', p_titulo, 'fonte', 'teste t18', 'responsavel', 'Gestor Teste',
                            'valido_ate', coalesce(p_valido, (now() at time zone 'America/Sao_Paulo')::date + 30),
                            'usar_quando', 'quando perguntarem do teste', 'nao_usar_para', 'preco');
$$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  d1 uuid; d1b uuid;
  r jsonb;
  at1 uuid;
  l1 bigint; l2 bigint; l3 bigint; l4 bigint; l5 bigint;
  ctx jsonb;
  ts text := 'T18 documento um';
begin
  begin
    out := out || extensions.plan(52);

    -- ===== mascara =====
    out := out || extensions.is(public.atend_mascarar('me liga 11 98765-4321 ou a@b.com'), 'me liga [número] ou [e-mail]',
      'atend_mascarar: telefone e e-mail');
    out := out || extensions.is(public.atend_mascarar('fone (11) 98765-4321 e +55 11 98765.4321'), 'fone [número] e [número]',
      'atend_mascarar: parenteses, mais, pontos e hifens');
    out := out || extensions.is(public.atend_mascarar('quero 2 quartos, 85 m2 e vaga 12'), 'quero 2 quartos, 85 m2 e vaga 12',
      'atend_mascarar: numeros curtos ficam');
    out := out || extensions.is(public.atend_mascarar(null), null::text, 'atend_mascarar: nulo continua nulo');
    out := out || extensions.is(public.atend_mascarar_jsonb('{"a":"ligar 11 98765-4321","b":["x@y.com",3],"c":{"d":"ok"},"n":12345678901}'::jsonb),
      '{"a":"ligar [número]","b":["[e-mail]",3],"c":{"d":"ok"},"n":"[número]"}'::jsonb,
      'atend_mascarar_jsonb: textos e numeros longos, em qualquer nivel');
    out := out || extensions.is(public.atend_mascarar_jsonb('{"x":12345678,"y":1234567,"z":[11987654321.5,85],"w":-5511987654321,"b":true}'::jsonb),
      '{"x":"[número]","y":1234567,"z":["[número]",85],"w":"[número]","b":true}'::jsonb,
      'atend_mascarar_jsonb: numero JSON com 8 ou mais digitos vira "[número]"; curtos e booleanos ficam');

    -- ===== esquema =====
    out := out || extensions.is((select string_agg(column_name || '=' || column_default, ',' order by column_name)
        from information_schema.columns where table_schema = 'public' and table_name = 'atend_config' and is_nullable = 'NO'
          and column_name in ('rag_k', 'rag_nota_min', 'lacuna_mesma_min')),
      'lacuna_mesma_min=0.85,rag_k=4,rag_nota_min=0.30', 'atend_config: 3 colunas novas not null com os padroes');
    out := out || extensions.is((select count(*)::int from pg_constraint where conrelid = 'public.atend_config'::regclass and contype = 'c'
        and pg_get_constraintdef(oid) ~ '^CHECK \(\((rag_k > 0|\(rag_nota_min >= \(0\)::numeric\) AND \(rag_nota_min <= \(1\)::numeric\)|\(lacuna_mesma_min >= \(0\)::numeric\) AND \(lacuna_mesma_min <= \(1\)::numeric\))\)\)$'),
      3, 'atend_config: rag_k > 0 e as duas notas entre 0 e 1');
    out := out || extensions.throws_ok('update public.atend_config set rag_nota_min = 1.5', '23514', null, 'rag_nota_min fora de 0..1 e recusada');
    out := out || extensions.is((select count(*)::int from pg_class c where c.relnamespace = 'public'::regnamespace and c.relrowsecurity
        and c.relname in ('atend_conhecimento', 'atend_trechos', 'atend_lacunas')), 3, 'RLS ligada nas 3 tabelas');
    out := out || extensions.is((select count(*)::int from pg_policy p where p.polcmd = 'r'
        and p.polrelid in ('public.atend_conhecimento'::regclass, 'public.atend_trechos'::regclass, 'public.atend_lacunas'::regclass)
        and pg_get_expr(p.polqual, p.polrelid) ~ 'atend_is_gestor'), 3, 'gestor le as 3 tabelas (policy de select)');
    out := out || extensions.is((select count(*)::int from pg_policy p
        where p.polrelid in ('public.atend_conhecimento'::regclass, 'public.atend_trechos'::regclass, 'public.atend_lacunas'::regclass)
          and p.polcmd <> 'r'), 0, 'ninguem escreve direto: sem policy de escrita');
    out := out || extensions.is((select count(*)::int from pg_indexes where schemaname = 'public' and tablename = 'atend_trechos'
        and indexdef ~ 'hnsw' and indexdef ~ 'vector_cosine_ops'), 1, 'atend_trechos: indice HNSW vector_cosine_ops');

    -- ===== salvar e buscar =====
    d1 := public.atend_conhecimento_salvar(pg_temp.doc(ts), jsonb_build_array(
        pg_temp.trecho(1, 'trecho 1 sobre a obra', pg_temp.vec(1)),
        pg_temp.trecho(2, 'trecho 2 sobre o bairro', pg_temp.vec(2)),
        pg_temp.trecho(3, 'trecho 3 sobre o lazer', pg_temp.vec(3, 2, 0.5))));
    out := out || extensions.is((select count(*)::int from public.atend_trechos where conhecimento_id = d1), 3, 'salvar: 3 trechos gravados');

    r := public.atend_buscar(pg_temp.vec(2));
    out := out || extensions.is(r -> 0 ->> 'conteudo', 'trecho 2 sobre o bairro', 'buscar: o trecho 2 vem primeiro');
    out := out || extensions.is(round((r -> 0 ->> 'nota')::numeric, 3), 1.000, 'buscar: nota 1 para o vetor igual');
    out := out || extensions.is(r -> 1 ->> 'conteudo', 'trecho 3 sobre o lazer', 'buscar: o parecido (nota ~0,45) vem em segundo');
    out := out || extensions.is(jsonb_array_length(r), 2, 'buscar: o trecho 1 (ortogonal, nota 0) fica abaixo da nota minima');
    out := out || extensions.is((select string_agg(k, ',' order by k) from jsonb_object_keys(r -> 0) k),
      'conteudo,nota,titulo,trecho_id,valido_ate', 'buscar: item so com trecho_id, titulo, conteudo, nota e valido_ate');
    out := out || extensions.is(r -> 0 ->> 'titulo', ts, 'buscar: titulo do documento no item');
    out := out || extensions.is(public.atend_buscar(pg_temp.vec(9)), '[]'::jsonb, 'buscar: vetor ortogonal devolve lista vazia');

    update public.atend_config set rag_k = 1;
    out := out || extensions.is(jsonb_array_length(public.atend_buscar(pg_temp.vec(2))), 1, 'buscar: no maximo rag_k itens');
    update public.atend_config set rag_k = 4, rag_nota_min = 0.9;
    out := out || extensions.is(jsonb_array_length(public.atend_buscar(pg_temp.vec(2))), 1, 'buscar: respeita rag_nota_min');
    update public.atend_config set rag_nota_min = 0.30;

    update public.atend_conhecimento set valido_ate = (now() at time zone 'America/Sao_Paulo')::date where id = d1;
    out := out || extensions.is(jsonb_array_length(public.atend_buscar(pg_temp.vec(2))), 2, 'buscar: valido_ate de hoje (fuso SP) ainda vale');
    update public.atend_conhecimento set valido_ate = (now() at time zone 'America/Sao_Paulo')::date - 1 where id = d1;
    out := out || extensions.is(public.atend_buscar(pg_temp.vec(2)), '[]'::jsonb, 'buscar: documento vencido nao e usado');
    update public.atend_conhecimento set valido_ate = (now() at time zone 'America/Sao_Paulo')::date + 30 where id = d1;

    -- salvar de novo com o mesmo titulo: troca os trechos
    d1b := public.atend_conhecimento_salvar(pg_temp.doc(ts), jsonb_build_array(
        pg_temp.trecho(1, 'nova versao 1', pg_temp.vec(4)),
        pg_temp.trecho(2, 'nova versao 2', pg_temp.vec(5))));
    out := out || extensions.is(d1b, d1, 'salvar de novo: mesmo id (upsert por titulo)');
    out := out || extensions.is((select count(*)::int from public.atend_trechos where conhecimento_id = d1), 2,
      'salvar de novo: trechos da nova versao, nao a soma');
    out := out || extensions.is((select count(*)::int from public.atend_conhecimento where titulo = ts), 1, 'salvar de novo: um documento so');
    out := out || extensions.is(public.atend_buscar(pg_temp.vec(2)), '[]'::jsonb, 'salvar de novo: o trecho antigo nao aparece mais');

    -- recusas (22023)
    out := out || extensions.throws_ok(format('select public.atend_conhecimento_salvar(%L::jsonb, %L::jsonb)',
        pg_temp.doc('T18 com preco'), jsonb_build_array(pg_temp.trecho(1, 'apartamentos a partir de R$ 300 mil', pg_temp.vec(6)))),
      '22023', null, 'salvar: conteudo com R$ e recusado');
    out := out || extensions.throws_ok(format('select public.atend_conhecimento_salvar(%L::jsonb, %L::jsonb)',
        pg_temp.doc('T18 com fone'), jsonb_build_array(pg_temp.trecho(1, 'fale com a gente em (11) 98765-4321', pg_temp.vec(6)))),
      '22023', null, 'salvar: conteudo com telefone e recusado');
    out := out || extensions.throws_ok(format('select public.atend_conhecimento_salvar(%L::jsonb, %L::jsonb)',
        pg_temp.doc('T18 com email'), jsonb_build_array(pg_temp.trecho(1, 'escreva para vendas@exemplo.com', pg_temp.vec(6)))),
      '22023', null, 'salvar: conteudo com e-mail e recusado');
    out := out || extensions.throws_ok(format('select public.atend_conhecimento_salvar(%L::jsonb, %L::jsonb)',
        pg_temp.doc('T18 vencido', (now() at time zone 'America/Sao_Paulo')::date - 1), jsonb_build_array(pg_temp.trecho(1, 'texto', pg_temp.vec(6)))),
      '22023', null, 'salvar: valido_ate no passado e recusado');
    out := out || extensions.throws_ok(format('select public.atend_conhecimento_salvar(%L::jsonb, %L::jsonb)',
        (pg_temp.doc('T18 sem validade') - 'valido_ate'), jsonb_build_array(pg_temp.trecho(1, 'texto', pg_temp.vec(6)))),
      '22023', null, 'salvar: valido_ate vazio e recusado');
    out := out || extensions.is((select count(*)::int from public.atend_conhecimento where titulo like 'T18 %' and titulo <> ts), 0,
      'salvar recusado: nada gravado');

    -- ===== lacunas =====
    at1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511918000001', 'nome', 'Lia T18',
                                                              'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    l1 := public.atend_lacuna_registrar(at1, 'qual o valor do condominio? me liga 11 98765-4321', pg_temp.vec(50, 51, 0.01));
    l2 := public.atend_lacuna_registrar(at1, 'quanto e o condominio', pg_temp.vec(50, 51, 0.02));
    l3 := public.atend_lacuna_registrar(at1, 'condominio quanto custa', pg_temp.vec(50, 51, 0.03));
    out := out || extensions.is(l1 = l2 and l2 = l3, true, 'lacuna: 3 perguntas parecidas voltam o mesmo id');
    out := out || extensions.is((select count(*)::int || ' ' || min(ocorrencias) from public.atend_lacunas where id = l1), '1 3',
      'lacuna: 1 linha com ocorrencias = 3');
    out := out || extensions.is((select pergunta ~ '\d{8,}' or pergunta like '%11 98765%' from public.atend_lacunas where id = l1), false,
      'lacuna: a pergunta guardada nao tem telefone');
    out := out || extensions.is((select pergunta from public.atend_lacunas where id = l1), 'qual o valor do condominio? me liga [número]',
      'lacuna: pergunta guardada ja mascarada');
    out := out || extensions.is((select estado || ' ' || (primeiro_atendimento_id = at1)::text from public.atend_lacunas where id = l1),
      'aberta true', 'lacuna: estado aberta e primeiro atendimento');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'lacuna'
        and dados = jsonb_build_object('lacuna_id', l1)), 3, 'lacuna: um evento por chamada, so com {lacuna_id}');
    l4 := public.atend_lacuna_registrar(at1, 'tem piscina aquecida', pg_temp.vec(60));
    out := out || extensions.is(l4 <> l1, true, 'lacuna: vetor diferente abre outra linha');
    out := out || extensions.is((select count(*)::int from public.atend_lacunas where id in (l1, l4)), 2, 'lacuna: duas linhas ao todo');
    update public.atend_lacunas set estado = 'resolvida', resposta = 'R$ nao entra aqui, so teste' where id = l1;
    l5 := public.atend_lacuna_registrar(at1, 'condominio de novo', pg_temp.vec(50, 51, 0.01));
    out := out || extensions.is(l5 <> l1, true, 'lacuna: so agrupa em lacuna aberta (a resolvida fica de fora)');

    -- ===== contexto mascarado (T2 recriado) =====
    perform public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', at1, 'direcao', 'entrada', 'autor', 'lead',
      'texto', 'me liga 11 98765-4321 ou a@b.com'));
    update public.atend_atendimentos set resumo_ia = 'ligar 11 98765-4321 depois',
      interesse = '{"obs": "escrever para a@b.com", "tel": ["11 98765-4321"], "tipo": "apartamento"}' where id = at1;
    ctx := public.atend_contexto(at1);
    out := out || extensions.is((select e ->> 'texto' from jsonb_array_elements(ctx -> 'mensagens') e where e ->> 'texto' like 'me liga%'),
      'me liga [número] ou [e-mail]', 'contexto: mensagem do lead sai com [número] e [e-mail]');
    out := out || extensions.is(ctx ->> 'resumo_ia', 'ligar [número] depois', 'contexto: resumo_ia mascarado');
    out := out || extensions.is(ctx -> 'interesse',
      '{"obs": "escrever para [e-mail]", "tel": ["[número]"], "tipo": "apartamento"}'::jsonb, 'contexto: textos do interesse mascarados');
    out := out || extensions.is(ctx::text ~ '\d{8,}|@', false, 'contexto: o JSON inteiro nao casa com \d{8,}|@');

    -- ===== permissoes =====
    out := out || extensions.is((select string_agg(p.proname || ':' || has_function_privilege('n8n_atend', p.oid, 'execute')::text
          || has_function_privilege('service_role', p.oid, 'execute')::text
          || has_function_privilege('anon', p.oid, 'execute')::text
          || has_function_privilege('authenticated', p.oid, 'execute')::text, ',' order by p.proname)
        from pg_proc p where p.pronamespace = 'public'::regnamespace
          and p.proname in ('atend_buscar', 'atend_lacuna_registrar', 'atend_conhecimento_salvar', 'atend_contexto')),
      'atend_buscar:truetruefalsefalse,atend_conhecimento_salvar:truetruefalsefalse,atend_contexto:truetruefalsefalse,atend_lacuna_registrar:truetruefalsefalse',
      'n8n_atend e service_role executam; anon e authenticated nao (buscar, salvar, lacuna, contexto)');
    out := out || extensions.is((select string_agg(p.proname || ':' || has_function_privilege('n8n_atend', p.oid, 'execute')::text
          || has_function_privilege('service_role', p.oid, 'execute')::text
          || has_function_privilege('anon', p.oid, 'execute')::text
          || has_function_privilege('authenticated', p.oid, 'execute')::text, ',' order by p.proname)
        from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('atend_mascarar', 'atend_mascarar_jsonb')),
      'atend_mascarar:falsetruefalsefalse,atend_mascarar_jsonb:falsetruefalsefalse', 'mascara: service_role sim; n8n_atend, anon e authenticated nao');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_buscar', 'atend_lacuna_registrar', 'atend_conhecimento_salvar', 'atend_contexto')
        and p.prosecdef and p.proconfig = array['search_path=""']), 4, 'security definer com search_path vazio nas 4 funcoes');
    out := out || extensions.is((select count(*)::int from information_schema.role_table_grants
        where table_schema = 'public' and table_name in ('atend_conhecimento', 'atend_trechos', 'atend_lacunas') and grantee = 'anon'), 0,
      'anon sem nenhum privilegio nas 3 tabelas');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
