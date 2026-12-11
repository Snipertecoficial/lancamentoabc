-- IA de leads Fase 2a / Tarefa 4: prints de comprovação — bucket privado, upload assinado e retenção.
-- Nenhum segredo aqui: a assinatura é conferida dentro do banco com o atend_n8n_secret do Vault.

-- 1. Bucket privado. Sem policy para anon/authenticated: só a service role (Edge Function atend-prints) acessa;
--    o painel usará link assinado (Fase 3).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('atend-comprovacoes', 'atend-comprovacoes', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- 2. URL base das Edge Functions (não é segredo, mas fica junto da configuração no Vault).
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'atend_funcoes_url') then
    perform vault.create_secret('https://cnsmmwbqfbaimwexmtkx.supabase.co/functions/v1',
      'atend_funcoes_url', 'URL base das Edge Functions do atendimento');
  end if;
end $$;

-- 3. Marca de quando o arquivo do print foi apagado do bucket.
alter table public.atend_comprovacoes add column if not exists arquivo_apagado_em timestamptz;

-- 4. Assinatura: hex(HMAC-SHA256(ts || '.' || hash)) com o segredo do Vault, janela de 300 s.
--    Comparação em tempo constante: compara os digests das duas strings, não as strings.
--    Nunca devolve o segredo; só true/false.
create or replace function public.atend_assinatura_ok(p_ts text, p_hash text, p_sig text)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  v_segredo text;
  v_esperada text;
begin
  if p_ts is null or p_hash is null or p_sig is null or p_ts !~ '^[0-9]{1,12}$' then
    return false;
  end if;
  if abs(extract(epoch from now())::bigint - p_ts::bigint) > 300 then
    return false;
  end if;
  select s.decrypted_secret into v_segredo from vault.decrypted_secrets s where s.name = 'atend_n8n_secret';
  if coalesce(v_segredo, '') = '' then
    return false;
  end if;
  v_esperada := encode(extensions.hmac(p_ts || '.' || p_hash, v_segredo, 'sha256'), 'hex');
  return extensions.digest(v_esperada, 'sha256') = extensions.digest(p_sig, 'sha256');
end $$;

revoke execute on function public.atend_assinatura_ok(text, text, text) from public, anon, authenticated;
grant execute on function public.atend_assinatura_ok(text, text, text) to service_role;

-- 5. Prints vencidos: recebidos há mais de retencao_prints_dias e ainda não apagados (mais antigos primeiro).
create or replace function public.atend_prints_vencidos(p_limite int)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_dias int := (public.atend_cfg()).retencao_prints_dias;
begin
  return coalesce((
    select jsonb_agg(x.storage_path order by x.recebida_em)
    from (
      select c.storage_path, c.recebida_em
      from public.atend_comprovacoes c
      where c.storage_path is not null
        and c.arquivo_apagado_em is null
        and c.recebida_em < now() - make_interval(days => v_dias)
      order by c.recebida_em
      limit greatest(coalesce(p_limite, 0), 0)
    ) x), '[]'::jsonb);
end $$;

revoke execute on function public.atend_prints_vencidos(int) from public, anon, authenticated;
grant execute on function public.atend_prints_vencidos(int) to service_role;

-- 6. Marca como apagados os caminhos já removidos do bucket; devolve quantas comprovações marcou.
create or replace function public.atend_prints_marcar_apagados(p_paths text[])
returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_n int;
begin
  update public.atend_comprovacoes c
    set arquivo_apagado_em = now()
    where c.storage_path = any (coalesce(p_paths, '{}'::text[])) and c.arquivo_apagado_em is null;
  get diagnostics v_n = row_count;
  return v_n;
end $$;

revoke execute on function public.atend_prints_marcar_apagados(text[]) from public, anon, authenticated;
grant execute on function public.atend_prints_marcar_apagados(text[]) to service_role;

-- 7. Pedido diário de limpeza: POST assinado (hash = sha256hex("")) para atend-prints/limpar.
--    Só o pg_cron (dono) chama; ninguém mais executa.
create or replace function public.atend_prints_pedir_limpeza()
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_url text;
  v_segredo text;
  v_ts text;
begin
  select s.decrypted_secret into v_url from vault.decrypted_secrets s where s.name = 'atend_funcoes_url';
  select s.decrypted_secret into v_segredo from vault.decrypted_secrets s where s.name = 'atend_n8n_secret';
  if coalesce(btrim(v_url), '') = '' or coalesce(v_segredo, '') = '' then
    return;
  end if;
  v_ts := extract(epoch from now())::bigint::text;
  perform net.http_post(
    url := rtrim(btrim(v_url), '/') || '/atend-prints/limpar',
    body := '{}'::jsonb,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-atend-ts', v_ts,
      'x-atend-sig', encode(extensions.hmac(v_ts || '.' || encode(extensions.digest('', 'sha256'), 'hex'),
                                            v_segredo, 'sha256'), 'hex')),
    timeout_milliseconds := 60000);
end $$;

revoke execute on function public.atend_prints_pedir_limpeza() from public, anon, authenticated, service_role;

-- 8. Job diário às 06:30 UTC (03:30 em São Paulo).
select cron.schedule('atend-limpar-prints', '30 6 * * *', $$select public.atend_prints_pedir_limpeza()$$);
