-- Ativação do lado do banco (autorizada pelo dono em 10/12).
-- Os valores secretos são gerados AQUI DENTRO e nunca aparecem em arquivo, log ou chat.
-- Cada ambiente (produção, local de teste) ganha os seus próprios valores.
do $$
declare
  v_senha text;
begin
  -- 1. Segredo HMAC do aviso banco -> n8n (o n8n confere x-atend-sig com ele).
  if not exists (select 1 from vault.secrets where name = 'atend_n8n_secret') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'),
      'atend_n8n_secret', 'HMAC-SHA256 do aviso banco->n8n (x-atend-ts/x-atend-sig)');
  end if;

  -- 2. Senha do papel n8n_atend: gerada e guardada no Vault. O papel SEGUE NOLOGIN;
  --    o login só é ligado quando a conexão do n8n for configurada (Fase 2).
  if not exists (select 1 from vault.secrets where name = 'atend_n8n_db_senha') then
    v_senha := encode(extensions.gen_random_bytes(24), 'hex');
    perform vault.create_secret(v_senha, 'atend_n8n_db_senha', 'senha do papel n8n_atend (conexão Postgres do n8n)');
    execute format('alter role n8n_atend password %L', v_senha);
  end if;
end $$;

-- 3. Limpeza diária do histórico do pg_cron (a varredura de 5 s gera ~17 mil linhas/dia).
--    Mantém 7 dias, para auditoria. Só apaga registros de execução, nunca jobs.
select cron.schedule('atend-limpar-log-cron', '20 6 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$);
