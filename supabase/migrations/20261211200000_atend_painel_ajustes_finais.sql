-- IA de leads Fase 3 / ajustes da revisao final. Somente funcoes atend_* ja existentes (create or replace, mesma assinatura,
-- mesmos grants). Cada corpo parte da definicao mais recente:
--   I1 atend_assumir: base 20261208223302_atend_revisao_final.sql; troca de corretor zera comprovado_em e cliente_respondeu_em.
--   I2 atend_revisar_comprovacao: base 20261208201451_atend_comprovacao_fix1.sql; decidida ou sem efeito devolve ja_decidida.
--   I3 atend_meus_atendimentos: base 20261211181854_atend_painel_corretor.sql; print_em_revisao exige decidido_em nulo.
--   M6 atend_devolver_roleta: base 20261211183737_atend_painel_roleta.sql; ator do evento vem de atend_ator_painel().

create or replace function public.atend_assumir(p_atendimento uuid, p_corretor uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_assumir: acesso negado' using errcode = '42501';
  end if;
  if not exists (select 1 from public.atend_corretores c where c.id = p_corretor and c.ativo) then
    raise exception 'atend_assumir: corretor inexistente ou inativo' using errcode = '22023';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found or v_at.status in ('concluido', 'encerrado_auto') then
    raise exception 'atend_assumir: atendimento inexistente ou encerrado' using errcode = '22023';
  end if;

  update public.atend_convites c
    set respondido_em = now(), resultado = 'expirou'
    where c.atendimento_id = v_at.id and c.respondido_em is null;
  -- comprovacao pedida ao dono anterior perde o efeito: nao pune nem redistribui o lead que o gestor atribuiu
  with f as (
    update public.atend_comprovacoes c set decidido_em = now()
      where c.atendimento_id = v_at.id and c.decisao is null and c.decidido_em is null
      returning c.id
  )
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    select v_at.id, 'comprovacao_sem_efeito', 'gestor', jsonb_build_object('comprovacao_id', f.id) from f;
  update public.atend_atendimentos a
    set corretor_id = p_corretor, status = 'aceito', aceito_em = now(), prioritario = false,
        proximo_ciclo_em = null, ultima_atividade_em = now(),
        comprovado_em = case when v_at.corretor_id is distinct from p_corretor then null else a.comprovado_em end,
        cliente_respondeu_em = case when v_at.corretor_id is distinct from p_corretor then null else a.cliente_respondeu_em end
    where a.id = v_at.id;
  if v_at.status <> 'aceito' then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'gestor', jsonb_build_object('de', v_at.status, 'para', 'aceito'));
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'atendimento_assumido', 'gestor', jsonb_build_object('corretor_id', p_corretor));
end $$;

create or replace function public.atend_revisar_comprovacao(p_comprovacao uuid, p_decisao text, p_redistribuir boolean, p_obs text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_cfg public.atend_config := public.atend_cfg();
  v_comp public.atend_comprovacoes;
  v_at public.atend_atendimentos;
  v_n int;
  v_dist jsonb;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_revisar_comprovacao: acesso negado' using errcode = '42501';
  end if;
  if p_decisao is null or p_decisao not in ('aprovada', 'rejeitada') then
    raise exception 'atend_revisar_comprovacao: decisao deve ser aprovada ou rejeitada' using errcode = '22023';
  end if;
  if p_decisao = 'aprovada' and coalesce(p_redistribuir, false) then
    raise exception 'atend_revisar_comprovacao: redistribuir so vale ao rejeitar' using errcode = '22023';
  end if;

  select * into v_comp from public.atend_comprovacoes c where c.id = p_comprovacao;
  if not found then
    raise exception 'atend_revisar_comprovacao: comprovacao inexistente' using errcode = '22023';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = v_comp.atendimento_id for update;
  select * into v_comp from public.atend_comprovacoes c where c.id = p_comprovacao for update;
  if v_comp.decisao is not null or v_comp.decidido_em is not null then
    return jsonb_strip_nulls(jsonb_build_object('ja_decidida', true, 'decisao', v_comp.decisao));
  end if;

  update public.atend_comprovacoes c
    set decisao = p_decisao, decidido_por = v_uid, decidido_em = now()
    where c.id = v_comp.id;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'comprovacao_decidida', 'gestor',
            jsonb_build_object('comprovacao_id', v_comp.id, 'decisao', p_decisao));

  if p_decisao = 'aprovada' then
    update public.atend_ocorrencias o
      set status = 'descartada', revisor_id = v_uid, revisado_em = now()
      where o.comprovacao_id = v_comp.id and o.tipo = 'comprovacao_invalida' and o.status = 'pendente_revisao';
    update public.atend_atendimentos a
      set comprovado_em = coalesce(a.comprovado_em, now()),
          status = case when a.status = 'aceito' then 'comprovado' else a.status end,
          ultima_atividade_em = now()
      where a.id = v_at.id and a.corretor_id = v_comp.corretor_id and a.status in ('aceito', 'cliente_respondeu');
    if v_at.status = 'aceito' and v_at.corretor_id = v_comp.corretor_id then
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'status_alterado', 'gestor', jsonb_build_object('de', 'aceito', 'para', 'comprovado'));
    end if;
    return jsonb_build_object('decisao', 'aprovada', 'redistribuido', false);
  end if;

  update public.atend_ocorrencias o
    set status = 'confirmada', revisor_id = v_uid, revisado_em = now(), observacao = p_obs
    where o.comprovacao_id = v_comp.id and o.tipo = 'comprovacao_invalida' and o.status = 'pendente_revisao';
  get diagnostics v_n = row_count;
  if v_n = 0 and not exists (select 1 from public.atend_ocorrencias o
                             where o.comprovacao_id = v_comp.id and o.tipo = 'comprovacao_invalida') then
    insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, comprovacao_id,
                                          status, revisor_id, revisado_em, observacao)
      values (v_at.id, v_comp.corretor_id, 'comprovacao_invalida', now(), v_cfg.prazo_comprovacao_s, v_comp.id,
              'confirmada', v_uid, now(), p_obs);
  end if;

  if coalesce(p_redistribuir, false) and v_at.status = 'aceito' and v_at.corretor_id = v_comp.corretor_id then
    update public.atend_atendimentos a
      set contato_anterior_corretor_id = a.corretor_id, corretor_id = null, status = 'prioritario',
          prioritario = true, proximo_ciclo_em = null, ultima_atividade_em = now()
      where a.id = v_at.id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'gestor', jsonb_build_object('de', 'aceito', 'para', 'prioritario'));
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'redistribuido', 'gestor',
              jsonb_build_object('comprovacao_id', v_comp.id, 'corretor_anterior_id', v_comp.corretor_id));
    v_dist := public.atend_convidar_proximo(v_at.id);
    return jsonb_build_object('decisao', 'rejeitada', 'redistribuido', true, 'distribuicao', v_dist);
  end if;
  return jsonb_build_object('decisao', 'rejeitada', 'redistribuido', false);
end $$;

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
                      and c.recebida_em is not null and c.resultado_auto in ('duvidoso', 'invalido') and c.decisao is null
                      and c.decidido_em is null),
           (select c.storage_path from public.atend_comprovacoes c
             where c.atendimento_id = a.id and c.corretor_id = a.corretor_id
               and c.recebida_em is not null and c.storage_path is not null
             order by c.recebida_em desc limit 1)
    from public.atend_atendimentos a
    join public.leads l on l.id = a.lead_id
    where a.corretor_id = v_meu and a.env = 'production'
    order by (a.status in ('concluido', 'encerrado_auto')), a.aceito_em desc nulls last, a.entrada_em desc;
end $$;

create or replace function public.atend_devolver_roleta(p_atendimento uuid, p_obs text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
  v_obs text := nullif(btrim(p_obs), '');
  v_dist jsonb;
  v_ator text := public.atend_ator_painel();
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_devolver_roleta: acesso negado' using errcode = '42501';
  end if;
  if v_obs is null then
    raise exception 'atend_devolver_roleta: observacao obrigatoria' using errcode = '22023';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found or v_at.corretor_id is null
     or v_at.status not in ('aceito', 'comprovado', 'cliente_respondeu', 'prioritario') then
    raise exception 'atend_devolver_roleta: atendimento inexistente, sem dono ou fora de andamento' using errcode = '22023';
  end if;

  update public.atend_convites c
    set respondido_em = now(), resultado = 'expirou'
    where c.atendimento_id = v_at.id and c.respondido_em is null;
  with f as (
    update public.atend_comprovacoes c set decidido_em = now()
      where c.atendimento_id = v_at.id and c.decisao is null and c.decidido_em is null
      returning c.id
  )
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    select v_at.id, 'comprovacao_sem_efeito', v_ator, jsonb_build_object('comprovacao_id', f.id) from f;
  update public.atend_atendimentos a
    set contato_anterior_corretor_id = a.corretor_id, corretor_id = null, status = 'prioritario', prioritario = true,
        ciclo = a.ciclo + 1, proximo_ciclo_em = null, ultima_atividade_em = now(),
        comprovado_em = null, cliente_respondeu_em = null
    where a.id = v_at.id;
  if v_at.status <> 'prioritario' then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', v_ator, jsonb_build_object('de', v_at.status, 'para', 'prioritario'));
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'devolvido_roleta', v_ator,
            jsonb_build_object('corretor_anterior_id', v_at.corretor_id, 'obs', public.atend_mascarar(v_obs)));

  v_dist := public.atend_convidar_proximo(v_at.id);
  return jsonb_build_object('distribuicao', v_dist);
end $$;

revoke execute on function public.atend_assumir(uuid, uuid) from public, anon;
revoke execute on function public.atend_revisar_comprovacao(uuid, text, boolean, text) from public, anon;
revoke execute on function public.atend_meus_atendimentos() from public, anon;
revoke execute on function public.atend_devolver_roleta(uuid, text) from public, anon;
grant execute on function public.atend_assumir(uuid, uuid) to authenticated, service_role;
grant execute on function public.atend_revisar_comprovacao(uuid, text, boolean, text) to authenticated, service_role;
grant execute on function public.atend_meus_atendimentos() to authenticated, service_role;
grant execute on function public.atend_devolver_roleta(uuid, text) to authenticated, service_role;
