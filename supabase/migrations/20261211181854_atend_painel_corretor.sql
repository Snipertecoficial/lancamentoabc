-- IA de leads Fase 3 / Tarefa 2: dados do cliente, leads do corretor e leitura do print no painel.
-- Somente objetos novos atend_*. A policy de select de atend_atendimentos ja e so do dono
-- (20261208223302_atend_revisao_final.sql); o corretor so convidado nao le a linha, nem o resumo.

-- 1. Dados pessoais do cliente: so gestor/admin ou o corretor dono do atendimento.
create or replace function public.atend_cliente(p_atendimento uuid)
returns table(nome text, telefone text, email text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_dono uuid;
  v_lead uuid;
begin
  select a.corretor_id, a.lead_id into v_dono, v_lead from public.atend_atendimentos a where a.id = p_atendimento;
  if not (select public.atend_is_gestor()) then
    if not found or v_dono is null or v_dono is distinct from (select public.atend_meu_corretor()) then
      raise exception 'Sem acesso aos dados do cliente' using errcode = '42501';
    end if;
  elsif not found then
    raise exception 'Atendimento nao encontrado' using errcode = '22023';
  end if;
  return query
    select l.name, coalesce(l.phone_e164, l.phone_raw), l.email
    from public.leads l where l.id = v_lead;
end $$;

-- 2. Leads do corretor logado (producao, so os dele), com o estado do print. So corretor.
create or replace function public.atend_meus_atendimentos()
returns table(id uuid, status text, origem text, entrada_em timestamptz, aceito_em timestamptz,
  comprovado_em timestamptz, cliente_respondeu_em timestamptz, concluido_em timestamptz, resumo_ia text,
  interesse jsonb, cliente_nome text, cliente_telefone text, cliente_email text,
  print_pendente boolean, print_em_revisao boolean, print_path text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_meu uuid := (select public.atend_meu_corretor());
begin
  if v_meu is null then
    raise exception 'Somente o corretor lista os proprios leads' using errcode = '42501';
  end if;
  return query
    select a.id, a.status, a.origem, a.entrada_em, a.aceito_em, a.comprovado_em, a.cliente_respondeu_em,
           a.concluido_em, a.resumo_ia, a.interesse, l.name, coalesce(l.phone_e164, l.phone_raw), l.email,
           exists (select 1 from public.atend_comprovacoes c
                    where c.atendimento_id = a.id and c.corretor_id = a.corretor_id
                      and c.decisao is null and c.decidido_em is null and c.recebida_em is null),
           exists (select 1 from public.atend_comprovacoes c
                    where c.atendimento_id = a.id and c.corretor_id = a.corretor_id
                      and c.recebida_em is not null and c.resultado_auto in ('duvidoso', 'invalido') and c.decisao is null),
           (select c.storage_path from public.atend_comprovacoes c
             where c.atendimento_id = a.id and c.corretor_id = a.corretor_id
               and c.recebida_em is not null and c.storage_path is not null
             order by c.recebida_em desc limit 1)
    from public.atend_atendimentos a
    join public.leads l on l.id = a.lead_id
    where a.corretor_id = v_meu and a.env = 'production'
    order by (a.status in ('concluido', 'encerrado_auto')), a.aceito_em desc nulls last, a.entrada_em desc;
end $$;

revoke execute on function public.atend_cliente(uuid) from public, anon;
revoke execute on function public.atend_meus_atendimentos() from public, anon;
grant execute on function public.atend_cliente(uuid) to authenticated, service_role;
grant execute on function public.atend_meus_atendimentos() to authenticated, service_role;

-- 3. Leitura do print (bucket privado): gestor ve todos; corretor ve so o print da comprovacao dele
--    em atendimento que e dele. O painel abre por link assinado de 60 s.
create policy atend_prints_ler on storage.objects for select to authenticated using (
  bucket_id = 'atend-comprovacoes' and (
    (select public.atend_is_gestor())
    or exists (
      select 1
        from public.atend_comprovacoes c
        join public.atend_atendimentos a on a.id = c.atendimento_id
       where c.storage_path = storage.objects.name
         and a.corretor_id = (select public.atend_meu_corretor())
         and c.corretor_id = a.corretor_id
    )
  )
);
