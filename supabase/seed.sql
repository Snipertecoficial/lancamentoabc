-- Seed SÓ do banco local (supabase db reset). Nunca roda em produção.
-- Os segredos do Vault que as migrations precisam já nascem nelas com valores aleatórios locais
-- (atend_n8n_secret, atend_n8n_db_senha); os testes criam os seus próprios. Nada de produção aqui.

-- Jobs do pg_cron ficam pausados no ambiente local:
--  * banco quieto para os testes (13, 17 e 20 supõem nenhum atendimento em andamento);
--  * o job atend-limpar-prints faria POST para a URL das Edge Functions de produção, que a migration
--    grava no Vault (atend_funcoes_url). Pausado, o banco local nunca chama a produção.
-- Os jobs continuam existindo com o mesmo nome, agenda e comando, que é o que os testes conferem.
select cron.alter_job(jobid, active := false) from cron.job;
