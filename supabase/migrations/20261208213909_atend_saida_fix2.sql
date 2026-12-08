-- Distribuicao de leads / Tarefa 7, correcao 2: aviso ao n8n assinado com HMAC.
-- O segredo cru nunca entra em net.http_request_queue (a fila e legivel por roles que o postgres nao consegue
-- revogar, porque os privilegios do pg_net sao do supabase_admin). Vai so a assinatura:
--   x-atend-ts  = segundos epoch (texto)
--   x-atend-sig = hex(HMAC-SHA256(chave = atend_n8n_secret, mensagem = ts || '.' || corpo))
-- O corpo segue so {"evento":"saida"}. Leitura do Vault continua dentro do bloco de excecao.
-- O gatilho atend_avisar_n8n so chama esta funcao; ela e a unica que monta o pedido.

create or replace function public.atend_enviar_aviso_n8n() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_url text;
  v_segredo text;
  v_corpo jsonb := '{"evento":"saida"}'::jsonb;
  v_ts text;
begin
  begin
    select s.decrypted_secret into v_url from vault.decrypted_secrets s where s.name = 'atend_n8n_url';
    select s.decrypted_secret into v_segredo from vault.decrypted_secrets s where s.name = 'atend_n8n_secret';
    if coalesce(btrim(v_url), '') = '' or coalesce(v_segredo, '') = '' then
      return;
    end if;
    v_ts := extract(epoch from now())::bigint::text;
    -- assina o texto exato que o pg_net grava como corpo (jsonb::text, ex.: {"evento": "saida"})
    perform net.http_post(
      url := btrim(v_url),
      body := v_corpo,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-atend-ts', v_ts,
        'x-atend-sig', encode(extensions.hmac(v_ts || '.' || v_corpo::text, v_segredo, 'sha256'), 'hex')));
  exception when others then
    -- a fila nao pode travar a operacao: a linha segue pendente e a varredura avisa de novo. So o codigo do erro.
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (null, 'aviso_n8n_falhou', 'sistema', jsonb_build_object('sqlstate', sqlstate));
  end;
end $$;

comment on function public.atend_enviar_aviso_n8n() is
  'Aviso sem conteudo ao n8n (POST, corpo {"evento":"saida"}), assinado com HMAC. Contrato de verificacao no n8n (Fase 2): '
  '1) ler os cabecalhos x-atend-ts e x-atend-sig e o corpo CRU recebido (bytes exatos, sem re-serializar o JSON); '
  '2) recusar se faltar algum, se x-atend-ts nao for inteiro ou se |agora_epoch_s - x-atend-ts| > 300; '
  '3) recalcular hex(HMAC-SHA256(chave = segredo atend_n8n_secret, mensagem = x-atend-ts || ''.'' || corpo_cru)); '
  '4) comparar com x-atend-sig em tempo constante (ex.: crypto.timingSafeEqual sobre buffers de mesmo tamanho; '
  'tamanho diferente = recusa); 5) so entao chamar atend_saida_pegar. O aviso nao traz dados: '
  'repeticao dentro da janela so faz o n8n pegar a fila de novo (pegar e idempotente por skip locked).';

revoke execute on function public.atend_enviar_aviso_n8n() from public, anon, authenticated, service_role;
