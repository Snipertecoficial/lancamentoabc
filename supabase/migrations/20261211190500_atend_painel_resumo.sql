-- IA de leads Fase 3 / Tarefa 5: resumo da operacao (KPIs do gestor) e perfil do corretor.
-- Somente objetos novos atend_*, so leitura. So gestor/admin (42501 para os demais); entrada invalida sai com 22023.
-- Base = coorte de atendimentos que ENTRARAM no periodo (entrada_em >= p_de e < p_ate), no env pedido (spec 6A).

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
  )
  select jsonb_build_object(
    'recebidos', (select count(*) from c),
    'distribuidos', (select count(*) from c where c.distribuicao_iniciada_em is not null),
    'aceitos', (select count(*) from c where c.aceito_em is not null),
    'comprovados', (select count(*) from c where c.comprovado_em is not null),
    'sem_aceite', (select count(*) from c where c.distribuicao_iniciada_em is not null and c.aceito_em is null),
    'sem_comprovacao', (select count(*) from c
      where c.aceito_em is not null and c.comprovado_em is null
        and exists (select 1 from public.atend_comprovacoes p
                    where p.atendimento_id = c.id and p.corretor_id = c.corretor_id
                      and p.recebida_em is null and p.vence_em < now())),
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

-- Perfil do corretor no periodo: convites por resultado (por enviado_em) e ocorrencias por tipo/status (por ocorrida_em).
create or replace function public.atend_perfil_corretor(
  p_corretor uuid, p_env text, p_de timestamptz, p_ate timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_conv jsonb;
  v_ocor jsonb;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_perfil_corretor: acesso negado' using errcode = '42501';
  end if;
  if p_env is null or p_env not in ('production', 'staging') then
    raise exception 'atend_perfil_corretor: ambiente invalido' using errcode = '22023';
  end if;
  if p_de is null or p_ate is null or p_de >= p_ate then
    raise exception 'atend_perfil_corretor: periodo invalido' using errcode = '22023';
  end if;
  if p_corretor is null or not exists (select 1 from public.atend_corretores k where k.id = p_corretor) then
    raise exception 'atend_perfil_corretor: corretor inexistente' using errcode = '22023';
  end if;

  select jsonb_build_object(
    'recebidos', count(*),
    'aceitos', count(*) filter (where cv.resultado = 'aceitou'),
    'recusados', count(*) filter (where cv.resultado = 'recusou'),
    'expirados', count(*) filter (where cv.resultado = 'expirou'))
  into v_conv
  from public.atend_convites cv
  join public.atend_atendimentos a on a.id = cv.atendimento_id
  where cv.corretor_id = p_corretor and a.env = p_env and cv.enviado_em >= p_de and cv.enviado_em < p_ate;

  select coalesce(jsonb_agg(jsonb_build_object('tipo', x.tipo, 'status', x.status, 'n', x.n) order by x.tipo, x.status), '[]'::jsonb)
  into v_ocor
  from (
    select o.tipo, o.status, count(*) as n
    from public.atend_ocorrencias o
    join public.atend_atendimentos a on a.id = o.atendimento_id
    where o.corretor_id = p_corretor and a.env = p_env and o.ocorrida_em >= p_de and o.ocorrida_em < p_ate
    group by o.tipo, o.status
  ) x;

  return jsonb_build_object('convites', v_conv, 'ocorrencias', v_ocor);
end $$;

revoke execute on function public.atend_resumo(text, timestamptz, timestamptz, uuid, text) from public, anon;
revoke execute on function public.atend_perfil_corretor(uuid, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.atend_resumo(text, timestamptz, timestamptz, uuid, text) to authenticated, service_role;
grant execute on function public.atend_perfil_corretor(uuid, text, timestamptz, timestamptz) to authenticated, service_role;
