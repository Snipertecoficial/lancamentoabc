-- IA de leads Fase 2a / Tarefa 4: prints - bucket privado, assinatura do upload e retencao (pgTAP).
-- Autocontido, nao deixa dados: tudo roda dentro de um bloco revertido (ROLLBACK_TESTS).
-- O segredo atend_n8n_secret e trocado por um segredo de teste so dentro da transacao revertida; o worker do
-- pg_net so le pedidos confirmados, entao o pedido de limpeza enfileirado aqui nunca sai.
-- As contagens olham so os caminhos e ids criados pelo teste (prefixo t19/).
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  seg text := 'segredo-teste-t19';
  h text := encode(extensions.digest('corpo-t19', 'sha256'), 'hex');
  ts text; ts_velho text; ts_futuro text; sig text; sig_errada text;
  c1 uuid := '00000000-0000-0000-0000-0000000019a1';
  at1 uuid; at2 uuid;
  q0 bigint;
  n int;
begin
  begin
    out := out || extensions.plan(26);

    -- ===== bucket =====
    out := out || extensions.is((select public from storage.buckets where id = 'atend-comprovacoes'), false,
      'bucket atend-comprovacoes existe e e privado');
    out := out || extensions.is((select file_size_limit from storage.buckets where id = 'atend-comprovacoes'), 5242880::bigint,
      'bucket: limite de 5 MB');
    out := out || extensions.is((select allowed_mime_types from storage.buckets where id = 'atend-comprovacoes'),
      array['image/jpeg', 'image/png', 'image/webp'],
      'bucket: so jpeg, png e webp');
    out := out || extensions.is((select count(*)::int from pg_policies where schemaname = 'storage'
        and (coalesce(qual, '') || coalesce(with_check, '')) like '%atend-comprovacoes%'
        and not (policyname = 'atend_prints_ler' and cmd = 'SELECT' and roles = '{authenticated}')), 0,
      'bucket: so a policy atend_prints_ler (select, authenticated) toca o bucket; nada para anon nem escrita');

    -- ===== assinatura (segredo de teste so dentro da transacao) =====
    delete from vault.secrets where name = 'atend_n8n_secret';
    perform vault.create_secret(seg, 'atend_n8n_secret');
    ts := extract(epoch from now())::bigint::text;
    sig := encode(extensions.hmac(ts || '.' || h, seg, 'sha256'), 'hex');
    sig_errada := (case when left(sig, 1) = '0' then '1' else '0' end) || substr(sig, 2);
    ts_velho := (extract(epoch from now())::bigint - 301)::text;
    ts_futuro := (extract(epoch from now())::bigint + 301)::text;

    out := out || extensions.is(public.atend_assinatura_ok(ts, h, sig), true,
      'assinatura: HMAC certo de ts.hash -> true');
    out := out || extensions.is(public.atend_assinatura_ok(ts, h, sig_errada), false,
      'assinatura: 1 caractere trocado -> false');
    out := out || extensions.is(public.atend_assinatura_ok(ts_velho, h,
        encode(extensions.hmac(ts_velho || '.' || h, seg, 'sha256'), 'hex')), false,
      'assinatura: ts de 301 s atras (assinado certo) -> false');
    out := out || extensions.is(public.atend_assinatura_ok(ts_futuro, h,
        encode(extensions.hmac(ts_futuro || '.' || h, seg, 'sha256'), 'hex')), false,
      'assinatura: ts de 301 s no futuro -> false');
    out := out || extensions.is(coalesce(public.atend_assinatura_ok(ts, h, null), false)
        or coalesce(public.atend_assinatura_ok('abc', h, sig), false), false,
      'assinatura: sig nula ou ts nao numerico -> false');

    -- ===== permissoes =====
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('n8n_atend', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        from pg_proc p where p.oid = 'public.atend_assinatura_ok(text,text,text)'::regprocedure), true,
      'atend_assinatura_ok: so service_role executa');
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('n8n_atend', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        from pg_proc p where p.oid = 'public.atend_prints_vencidos(integer)'::regprocedure), true,
      'atend_prints_vencidos: so service_role executa');
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('n8n_atend', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        from pg_proc p where p.oid = 'public.atend_prints_marcar_apagados(text[])'::regprocedure), true,
      'atend_prints_marcar_apagados: so service_role executa');
    out := out || extensions.is((select not has_function_privilege('public', p.oid, 'execute')
        and not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('n8n_atend', p.oid, 'execute')
        and not has_function_privilege('service_role', p.oid, 'execute')
        from pg_proc p where p.oid = 'public.atend_prints_pedir_limpeza()'::regprocedure), true,
      'atend_prints_pedir_limpeza: ninguem executa (so o pg_cron, como dono)');

    -- ===== retencao =====
    out := out || extensions.is((select data_type from information_schema.columns where table_schema = 'public'
        and table_name = 'atend_comprovacoes' and column_name = 'arquivo_apagado_em'), 'timestamp with time zone',
      'coluna atend_comprovacoes.arquivo_apagado_em timestamptz');

    insert into public.atend_corretores (id, nome, whatsapp_e164, ordem) values (c1, 'Corretor T19', '+5511900019801', 1);
    at1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511919000001',
      'nome', 'Lead Um T19', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    at2 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511919000002',
      'nome', 'Lead Dois T19', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    insert into public.atend_comprovacoes (atendimento_id, corretor_id, pedida_em, vence_em, recebida_em, storage_path) values
      (at1, c1, now() - interval '91 days', now() - interval '91 days', now() - interval '91 days', 't19/vencido.png'),
      (at2, c1, now() - interval '89 days', now() - interval '89 days', now() - interval '89 days', 't19/recente.png');

    out := out || extensions.is(public.atend_prints_vencidos(200) ? 't19/vencido.png', true,
      'vencidos: print de 91 dias aparece');
    out := out || extensions.is(public.atend_prints_vencidos(200) ? 't19/recente.png', false,
      'vencidos: print de 89 dias nao aparece');
    out := out || extensions.is(public.atend_prints_marcar_apagados(array['t19/vencido.png', 't19/nao-existe.png']), 1,
      'marcar_apagados: marca so o caminho que existe e devolve 1');
    out := out || extensions.is(public.atend_prints_vencidos(200) ? 't19/vencido.png', false,
      'vencidos: depois de marcar_apagados, o print sai da lista');

    -- ===== upload orfao (objeto no bucket sem comprovacao) tambem vence =====
    insert into storage.objects (bucket_id, name, created_at) values
      ('atend-comprovacoes', 't19/orfao-velho.png', now() - interval '91 days'),
      ('atend-comprovacoes', 't19/orfao-novo.png', now() - interval '89 days'),
      ('atend-comprovacoes', 't19/recente.png', now() - interval '91 days');
    out := out || extensions.is(public.atend_prints_vencidos(200) ? 't19/orfao-velho.png', true,
      'vencidos: upload orfao de 91 dias aparece');
    out := out || extensions.is(public.atend_prints_vencidos(200) ? 't19/orfao-novo.png', false,
      'vencidos: upload orfao de 89 dias nao aparece');
    out := out || extensions.is(public.atend_prints_vencidos(200) ? 't19/recente.png', false,
      'vencidos: objeto antigo com comprovacao recebida ha 89 dias nao e orfao e nao aparece');

    -- ===== job e pedido assinado de limpeza =====
    out := out || extensions.is((select schedule from cron.job where jobname = 'atend-limpar-prints'), '30 6 * * *',
      'job atend-limpar-prints existe, 06:30 UTC (03:30 em SP)');
    out := out || extensions.is((select count(*)::int from vault.secrets where name = 'atend_funcoes_url'), 1,
      'Vault: atend_funcoes_url existe');

    select coalesce(max(id), 0) into q0 from net.http_request_queue;
    perform public.atend_prints_pedir_limpeza();
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0 and method = 'POST'
        and url = 'https://cnsmmwbqfbaimwexmtkx.supabase.co/functions/v1/atend-prints/limpar'), 1,
      'limpeza: 1 POST para /functions/v1/atend-prints/limpar');
    out := out || extensions.is((select public.atend_assinatura_ok(headers ->> 'x-atend-ts',
        encode(extensions.digest('', 'sha256'), 'hex'), headers ->> 'x-atend-sig')
        from net.http_request_queue where id > q0), true,
      'limpeza: assinatura valida sobre sha256hex("")');
    out := out || extensions.is((select position(seg in headers::text || coalesce(convert_from(body, 'UTF8'), '')) = 0
        from net.http_request_queue where id > q0), true,
      'limpeza: o segredo nunca entra no pedido');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
