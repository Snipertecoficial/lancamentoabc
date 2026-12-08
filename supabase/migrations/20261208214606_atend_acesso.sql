-- Distribuicao de leads / Tarefa 8: papel do n8n, funcoes atend_ uniformes e auditoria de leads sem dono.

-- 1) Papel do n8n: sem login e sem senha (o dono ativa no SQL Editor com senha propria:
--    alter role n8n_atend login password '<senha>';). So executa as 8 funcoes de entrada; nenhum acesso direto a tabela.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'n8n_atend') then
    create role n8n_atend nologin;
  end if;
end $$;

grant usage on schema public to n8n_atend;

grant execute on function
  public.atend_registrar_entrada(jsonb),
  public.atend_registrar_mensagem(jsonb),
  public.atend_atualizar_interesse(uuid, jsonb, text),
  public.atend_pedir_distribuicao(uuid, text),
  public.atend_responder_convite(uuid, text, text, text),
  public.atend_registrar_comprovacao(text, text, jsonb),
  public.atend_saida_pegar(integer),
  public.atend_saida_marcar(bigint, boolean, text, text)
to n8n_atend;

-- 2) Toda funcao atend_ passa a ser security definer com search_path vazio (sem mudar corpo nem permissoes).
alter function public.atend_em_horario(jsonb, timestamptz) security definer set search_path = '';
alter function public.atend_norm(text) security definer set search_path = '';

-- 3) Auditoria: atendimentos em distribuindo/prioritario ha mais de 10 min sem alerta_gestor registrado desde a
--    entrada nesse status (entrada = ultimo status_alterado para o status atual). Meta: zero linhas. Sem nome nem telefone.
create view public.atend_auditoria_sem_dono with (security_invoker = true) as
select a.id as atendimento_id, a.status, d.desde
from public.atend_atendimentos a
cross join lateral (
  select coalesce(
    (select max(e.criado_em) from public.atend_eventos e
      where e.atendimento_id = a.id and e.tipo = 'status_alterado' and e.dados ->> 'para' = a.status),
    a.distribuicao_iniciada_em, a.entrada_em) as desde
) d
where a.status in ('distribuindo', 'prioritario')
  and d.desde < now() - interval '10 minutes'
  and not exists (
    select 1 from public.atend_saida s
    where s.atendimento_id = a.id and s.template = 'alerta_gestor' and s.criado_em >= d.desde);

revoke all on public.atend_auditoria_sem_dono from public, anon, authenticated;
grant select on public.atend_auditoria_sem_dono to authenticated;
