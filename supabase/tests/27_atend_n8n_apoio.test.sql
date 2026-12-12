-- IA de leads / n8n Tarefa 1: apoio do banco para os fluxos n8n (pgTAP): atend_remetente, atend_erro_n8n,
-- atend_aviso_ok e atend_assinar. Autocontido, tudo termina em ROLLBACK_TESTS.
-- O segredo atend_n8n_secret e trocado por um segredo de teste so dentro da transacao revertida.
-- Telefones +5511900027xxx; fluxo de teste 'Espontone | t27'.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  seg text := 'segredo-teste-t27';
  c1 uuid := '27a1b2c3-d4e5-4f60-8a7b-9c0d1e2f3a4b';
  h text := repeat('a', 64);
  ts text; ts_velho text; sig_corpo text; r jsonb;
  corpo text := '{"evento": "saida"}';
  fn text;
begin
  begin
    out := out || extensions.plan(25);

    delete from vault.secrets where name = 'atend_n8n_secret';
    perform vault.create_secret(seg, 'atend_n8n_secret');

    -- ===== atend_remetente =====
    insert into public.atend_corretores (id, nome, whatsapp_e164, ativo)
      values (c1, 'Corretor T27', '+5511900027001', false);
    r := public.atend_remetente('+5511900027001');
    out := out || extensions.is((r ->> 'corretor')::boolean, true, 'remetente: corretor (mesmo inativo) -> corretor true');
    out := out || extensions.is((r ->> 'corretor_id')::uuid, c1, 'remetente: devolve o id do corretor');
    out := out || extensions.is(public.atend_remetente('  +5511900027001 ') ->> 'corretor', 'true', 'remetente: ignora espacos nas pontas');
    out := out || extensions.is(public.atend_remetente('+5511900027999'), '{"corretor": false}'::jsonb,
      'remetente: telefone qualquer -> {"corretor": false}');
    out := out || extensions.is(public.atend_remetente(null), '{"corretor": false}'::jsonb, 'remetente: nulo -> {"corretor": false}');
    out := out || extensions.is(r::text !~ '\d{8,}' and r::text not like '%Corretor T27%', true,
      'remetente: o JSON nao traz telefone nem nome');

    -- ===== atend_erro_n8n =====
    perform public.atend_erro_n8n('Espontone | t27', 'HTTP 360', 'falhou para 5511999998888');
    out := out || extensions.is((select count(*)::int from public.atend_eventos
      where tipo = 'erro_n8n' and dados ->> 'fluxo' = 'Espontone | t27'), 1, 'erro_n8n: grava 1 evento');
    out := out || extensions.is((select dados ->> 'mensagem' !~ '\d{8,}' from public.atend_eventos
      where tipo = 'erro_n8n' and dados ->> 'fluxo' = 'Espontone | t27'), true, 'erro_n8n: mensagem mascarada');
    out := out || extensions.is((select ator || coalesce(atendimento_id::text, '-') from public.atend_eventos
      where tipo = 'erro_n8n' and dados ->> 'fluxo' = 'Espontone | t27'), 'sistema-', 'erro_n8n: ator sistema, sem atendimento');
    perform public.atend_erro_n8n('Espontone | t27', 'HTTP 360', 'falhou para 5511999998888');
    out := out || extensions.is((select count(*)::int from public.atend_eventos
      where tipo = 'erro_n8n' and dados ->> 'fluxo' = 'Espontone | t27'), 1, 'erro_n8n: repeticao do mesmo fluxo e no em 10 min nao duplica');
    perform public.atend_erro_n8n('Espontone | t27', 'Outro no', 'falhou');
    out := out || extensions.is((select count(*)::int from public.atend_eventos
      where tipo = 'erro_n8n' and dados ->> 'fluxo' = 'Espontone | t27'), 2, 'erro_n8n: outro no do mesmo fluxo grava');
    perform public.atend_erro_n8n('Espontone | t27', 'Longo', repeat('x', 900));
    out := out || extensions.is((select length(dados ->> 'mensagem') from public.atend_eventos
      where tipo = 'erro_n8n' and dados ->> 'no' = 'Longo'), 500, 'erro_n8n: mensagem cortada em 500 caracteres');

    -- ===== atend_assinar / atend_assinatura_ok =====
    r := public.atend_assinar(h);
    out := out || extensions.is(public.atend_assinatura_ok(r ->> 'ts', h, r ->> 'sig'), true,
      'assinar: o par ts/sig e aceito por atend_assinatura_ok');
    out := out || extensions.is(r::text not like '%' || seg || '%', true, 'assinar: nunca devolve o segredo');
    out := out || extensions.throws_ok($q$select public.atend_assinar('xyz')$q$, '22023', null,
      'assinar: hash fora de 64 hex minusculos -> 22023');

    -- ===== atend_aviso_ok =====
    ts := extract(epoch from now())::bigint::text;
    sig_corpo := encode(extensions.hmac(ts || '.' || corpo, seg, 'sha256'), 'hex');
    out := out || extensions.is(public.atend_aviso_ok(ts, corpo, sig_corpo), true, 'aviso_ok: HMAC certo -> true');
    out := out || extensions.is(public.atend_aviso_ok(ts, corpo,
        (case when left(sig_corpo, 1) = '0' then '1' else '0' end) || substr(sig_corpo, 2)), false, 'aviso_ok: sig trocada -> false');
    ts_velho := (extract(epoch from now())::bigint - 400)::text;
    out := out || extensions.is(public.atend_aviso_ok(ts_velho, corpo,
        encode(extensions.hmac(ts_velho || '.' || corpo, seg, 'sha256'), 'hex')), false, 'aviso_ok: ts de 400 s atras -> false');
    out := out || extensions.is(public.atend_aviso_ok('abc', corpo, sig_corpo), false, 'aviso_ok: ts invalido -> false, sem excecao');
    delete from vault.secrets where name = 'atend_n8n_secret';
    out := out || extensions.is(public.atend_aviso_ok(ts, corpo, sig_corpo), false, 'aviso_ok: segredo ausente -> false, sem excecao');

    -- ===== permissoes =====
    foreach fn in array array['atend_remetente(text)', 'atend_erro_n8n(text,text,text)',
                              'atend_aviso_ok(text,text,text)', 'atend_assinar(text)'] loop
      out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
          and not has_function_privilege('authenticated', p.oid, 'execute')
          and not has_function_privilege('public', p.oid, 'execute')
          and has_function_privilege('n8n_atend', p.oid, 'execute')
          and has_function_privilege('service_role', p.oid, 'execute')
          from pg_proc p where p.oid = ('public.' || fn)::regprocedure), true,
        fn || ': so n8n_atend e service_role executam');
    end loop;
    out := out || extensions.is((select count(*)::int from pg_proc p
        where p.pronamespace = 'public'::regnamespace
          and p.proname in ('atend_remetente', 'atend_erro_n8n', 'atend_aviso_ok', 'atend_assinar')
          and p.prosecdef and p.proconfig @> array['search_path=""']), 4,
      'as quatro sao security definer com search_path vazio');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
