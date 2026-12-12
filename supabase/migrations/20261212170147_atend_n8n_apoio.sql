-- IA de leads / n8n Tarefa 1: funcoes de apoio para os fluxos n8n. O n8n so chama `select public.atend_*(...)`;
-- o segredo HMAC (Vault, atend_n8n_secret) nunca sai do banco: o banco assina e confere.
-- Todas security definer, search_path vazio, executaveis so por n8n_atend e service_role.

-- 1. Quem escreveu: corretor (ativo ou nao) ou nao. Nunca devolve nome nem telefone.
create or replace function public.atend_remetente(p_telefone text)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_id uuid;
begin
  select c.id into v_id from public.atend_corretores c where c.whatsapp_e164 = btrim(p_telefone);
  if v_id is null then
    return jsonb_build_object('corretor', false);
  end if;
  return jsonb_build_object('corretor', true, 'corretor_id', v_id);
end $$;

-- 2. Erro de fluxo n8n vira evento (sem atendimento), mascarado e sem repetir o mesmo fluxo+no em 10 min.
--    atend_evento_unico compara dados->>'passo', entao 'passo' leva fluxo e no.
create or replace function public.atend_erro_n8n(p_fluxo text, p_no text, p_mensagem text)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.atend_evento_unico(
    null, 'erro_n8n',
    jsonb_build_object(
      'fluxo', p_fluxo,
      'no', p_no,
      'mensagem', left(public.atend_mascarar(p_mensagem), 500),
      'passo', coalesce(p_fluxo, '') || ' | ' || coalesce(p_no, '')),
    interval '10 minutes');
end $$;

-- 3. Confere o aviso assinado pelo n8n: hex(HMAC-SHA256(ts || '.' || corpo)), janela de 300 s,
--    comparacao em tempo constante (digests). Segredo ausente ou ts invalido -> false, sem excecao.
create or replace function public.atend_aviso_ok(p_ts text, p_corpo text, p_sig text)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  v_segredo text;
  v_esperada text;
begin
  if p_ts is null or p_corpo is null or p_sig is null or p_ts !~ '^[0-9]{1,12}$' then
    return false;
  end if;
  if abs(extract(epoch from now())::bigint - p_ts::bigint) > 300 then
    return false;
  end if;
  select s.decrypted_secret into v_segredo from vault.decrypted_secrets s where s.name = 'atend_n8n_secret';
  if coalesce(v_segredo, '') = '' then
    return false;
  end if;
  v_esperada := encode(extensions.hmac(p_ts || '.' || p_corpo, v_segredo, 'sha256'), 'hex');
  return extensions.digest(v_esperada, 'sha256') = extensions.digest(p_sig, 'sha256');
end $$;

-- 4. Assina o hash de um print para o upload (mesmo formato que atend_assinatura_ok / atend-prints confere).
create or replace function public.atend_assinar(p_hash text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_segredo text;
  v_ts text := extract(epoch from now())::bigint::text;
begin
  if p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'atend_assinar: hash invalido' using errcode = '22023';
  end if;
  select s.decrypted_secret into v_segredo from vault.decrypted_secrets s where s.name = 'atend_n8n_secret';
  if coalesce(v_segredo, '') = '' then
    raise exception 'atend_assinar: segredo nao configurado' using errcode = '22023';
  end if;
  return jsonb_build_object('ts', v_ts,
    'sig', encode(extensions.hmac(v_ts || '.' || p_hash, v_segredo, 'sha256'), 'hex'));
end $$;

revoke execute on function public.atend_remetente(text), public.atend_erro_n8n(text, text, text),
  public.atend_aviso_ok(text, text, text), public.atend_assinar(text) from public, anon, authenticated;
grant execute on function public.atend_remetente(text), public.atend_erro_n8n(text, text, text),
  public.atend_aviso_ok(text, text, text), public.atend_assinar(text) to n8n_atend, service_role;
