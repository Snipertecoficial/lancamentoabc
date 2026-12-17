-- Painel x escopo do cliente: (1) sem_comprovacao do resumo passa a contar tambem quem foi redistribuido por nao
-- confirmar; (2) atend_meus_convites: o corretor ve os convites que recebeu (aceitos, recusados, vencidos).
-- Base de atend_resumo = 20261211185701_atend_painel_resumo.sql (unica definicao vigente); so o indicador sem_comprovacao muda.

create or replace function public.atend_resumo(
  p_env text, p_de timestamptz, p_ate timestamptz, p_corretor uuid default null, p_origem text default null)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_res jsonb;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_resumo: acesso negado' using errcode = '42501';
  end if;
  if p_env is null or p_env not in ('production', 'staging') then
    raise exception 'atend_resumo: ambiente invalido' using errcode = '22023';
  end if;
  if p_de is null or p_ate is null or p_de >= p_ate then
    raise exception 'atend_resumo: periodo invalido' using errcode = '22023';
  end if;

  with c as (
    select a.id, a.corretor_id, a.distribuicao_iniciada_em, a.aceito_em, a.comprovado_em
    from public.atend_atendimentos a
    where a.env = p_env and a.entrada_em >= p_de and a.entrada_em < p_ate
      and (p_corretor is null or a.corretor_id = p_corretor)
      and (p_origem is null or a.origem = p_origem)
  ),
  vel as (  -- velocidade do corretor: envio ate o clique do convite aceito
    select extract(epoch from (cv.respondido_em - cv.enviado_em)) as s
    from public.atend_convites cv join c on c.id = cv.atendimento_id
    where cv.resultado = 'aceitou' and cv.respondido_em is not null
  ),
  espera as (
    select extract(epoch from (c.aceito_em - c.distribuicao_iniciada_em)) as s
    from c where c.aceito_em is not null and c.distribuicao_iniciada_em is not null
  ),
  contato as (
    select extract(epoch from (c.comprovado_em - c.aceito_em)) as s
    from c where c.comprovado_em is not null and c.aceito_em is not null
  ),
  semc as (  -- sem comprovacao: ocorrencia nao_confirmou OU dono atual com comprovacao vencida sem imagem e sem decisao
    select a.id
    from public.atend_atendimentos a
    where a.env = p_env and a.entrada_em >= p_de and a.entrada_em < p_ate
      and (p_origem is null or a.origem = p_origem)
      and (
        exists (select 1 from public.atend_ocorrencias o
                where o.atendimento_id = a.id and o.tipo = 'nao_confirmou'
                  and (p_corretor is null or o.corretor_id = p_corretor))
        or (
          (p_corretor is null or a.corretor_id = p_corretor)
          and a.aceito_em is not null and a.comprovado_em is null
          and exists (select 1 from public.atend_comprovacoes p
                      where p.atendimento_id = a.id and p.corretor_id = a.corretor_id
                        and p.recebida_em is null and p.decisao is null and p.vence_em < now())
        )
      )
  )
  select jsonb_build_object(
    'recebidos', (select count(*) from c),
    'distribuidos', (select count(*) from c where c.distribuicao_iniciada_em is not null),
    'aceitos', (select count(*) from c where c.aceito_em is not null),
    'comprovados', (select count(*) from c where c.comprovado_em is not null),
    'sem_aceite', (select count(*) from c where c.distribuicao_iniciada_em is not null and c.aceito_em is null),
    'sem_comprovacao', (select count(*) from semc),
    'redistribuidos', (select count(*) from c
      where (select count(distinct cv.corretor_id) from public.atend_convites cv where cv.atendimento_id = c.id) >= 2
         or exists (select 1 from public.atend_eventos e
                    where e.atendimento_id = c.id and e.tipo in ('devolvido_roleta', 'redistribuido'))),
    'velocidade_corretor_s', (select jsonb_build_object(
      'media', round(avg(s))::int, 'mediana', round((percentile_cont(0.5) within group (order by s))::numeric)::int) from vel),
    'espera_lead_s', (select jsonb_build_object(
      'media', round(avg(s))::int, 'mediana', round((percentile_cont(0.5) within group (order by s))::numeric)::int) from espera),
    'primeiro_contato_s', (select jsonb_build_object(
      'media', round(avg(s))::int, 'mediana', round((percentile_cont(0.5) within group (order by s))::numeric)::int) from contato)
  ) into v_res;
  return v_res;
end $$;

-- Convites do corretor logado (producao), do mais recente para o mais antigo. Sem dados do lead: o corretor so
-- recebe nome e telefone dos leads que aceitou (atend_meus_atendimentos).
create or replace function public.atend_meus_convites(p_de timestamptz default null, p_ate timestamptz default null)
returns table(convite_id uuid, atendimento_id uuid, enviado_em timestamptz, vence_em timestamptz,
              respondido_em timestamptz, resultado text, ciclo int, origem text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_meu uuid := (select public.atend_meu_corretor());
begin
  if v_meu is null then
    raise exception 'Somente o corretor lista os proprios convites' using errcode = '42501';
  end if;
  return query
    select cv.id, cv.atendimento_id, cv.enviado_em, cv.vence_em, cv.respondido_em, cv.resultado, cv.ciclo, a.origem
    from public.atend_convites cv
    join public.atend_atendimentos a on a.id = cv.atendimento_id
    where cv.corretor_id = v_meu and a.env = 'production'
      and (p_de is null or cv.enviado_em >= p_de)
      and (p_ate is null or cv.enviado_em < p_ate)
    order by cv.enviado_em desc, cv.id
    limit 200;
end $$;

revoke execute on function public.atend_resumo(text, timestamptz, timestamptz, uuid, text) from public, anon;
revoke execute on function public.atend_meus_convites(timestamptz, timestamptz) from public, anon;
grant execute on function public.atend_resumo(text, timestamptz, timestamptz, uuid, text) to authenticated, service_role;
grant execute on function public.atend_meus_convites(timestamptz, timestamptz) to authenticated, service_role;
