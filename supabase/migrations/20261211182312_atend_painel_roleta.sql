-- IA de leads Fase 3 / Tarefa 3: devolver o atendimento a roleta, com o corretor anterior fora da proxima volta.
-- Somente objetos atend_*. Nenhuma ocorrencia e criada para o corretor anterior.

-- 1. atend_convidar_proximo: corpo vigente de 20261210213022_atend_eventos_ruido.sql (igual ao pg_get_functiondef do banco
--    local). Unica mudanca: contato_anterior_corretor_id fica fora da escolha do corretor e do ramo F2 (nunca conta
--    como alguem por quem vale esperar). Vale para toda redistribuicao (devolver a roleta, print rejeitado com
--    redistribuir, nao_confirmou) e para as voltas seguintes do atendimento, ate uma nova redistribuicao trocar o
--    contato anterior. Grants nao mudam (so service_role).
create or replace function public.atend_convidar_proximo(p_atendimento uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_at public.atend_atendimentos;
  v_ultimo uuid;
  v_ordem_ultimo int;
  v_c public.atend_corretores;
  v_ant text;
  v_conv public.atend_convites;
  v_gestor text;
  v_interesse jsonb;
begin
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found then
    raise exception 'atend_convidar_proximo: atendimento inexistente' using errcode = '22023';
  end if;

  -- convite ja aberto neste atendimento: devolve o mesmo (idempotente)
  select * into v_conv from public.atend_convites c where c.atendimento_id = p_atendimento and c.respondido_em is null;
  if found then
    return jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id);
  end if;

  -- M2: fora do horario de operacao nao convida nem alerta; o passo 4b da varredura retoma na abertura
  if not public.atend_em_horario(v_cfg.horario_operacao, now()) then
    update public.atend_atendimentos a
      set distribuir_em = public.atend_proxima_abertura(now()), proximo_ciclo_em = null
      where a.id = p_atendimento;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (p_atendimento, 'distribuicao_pausada', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
    return jsonb_build_object('fora_do_horario', true);
  end if;

  -- a roleta e uma so: serializa quem escolhe o proximo
  select r.ultimo_corretor_id into v_ultimo from public.atend_roleta r for update;
  select c.ordem into v_ordem_ultimo from public.atend_corretores c where c.id = v_ultimo;

  -- F6: o ponteiro e a linha (ordem, id); ordem igual nao prende o rodizio no mesmo corretor. Ponteiro nulo = ordem natural.
  select c.* into v_c from public.atend_corretores c
    where c.ativo
      and public.atend_em_horario(c.disponibilidade, now())
      and not exists (select 1 from public.atend_convites v where v.corretor_id = c.id and v.respondido_em is null)
      and not exists (select 1 from public.atend_comprovacoes p
                      where p.corretor_id = c.id and p.recebida_em is null and p.vence_em > now())
      and not exists (select 1 from public.atend_convites v
                      where v.atendimento_id = p_atendimento and v.ciclo = v_at.ciclo and v.corretor_id = c.id)
      and c.id is distinct from v_at.contato_anterior_corretor_id
    order by (c.ordem, c.id) <= (v_ordem_ultimo, v_ultimo), c.ordem, c.id
    limit 1;

  if found then
    insert into public.atend_convites (atendimento_id, corretor_id, ciclo, enviado_em, vence_em)
      values (p_atendimento, v_c.id, v_at.ciclo, now(), now() + make_interval(secs => v_cfg.prazo_aceite_s))
      returning * into v_conv;
    update public.atend_roleta set ultimo_corretor_id = v_c.id, atualizado_em = now();

    if v_at.contato_anterior_corretor_id is not null then
      select a.nome into v_ant from public.atend_corretores a where a.id = v_at.contato_anterior_corretor_id;
    end if;
    -- F7: so chaves de qualificacao, valores escalares em texto curto (80); nada de nome/telefone antes do aceite
    select jsonb_object_agg(e.key, left(e.value #>> '{}', 80)) into v_interesse
      from jsonb_each(case when jsonb_typeof(v_at.interesse) = 'object' then v_at.interesse else '{}'::jsonb end) e
      where e.key in ('imovel', 'tipo', 'empreendimento', 'regiao', 'dormitorios', 'faixa', 'objetivo', 'prazo')
        and jsonb_typeof(e.value) in ('string', 'number', 'boolean');
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (p_atendimento, v_c.whatsapp_e164, 'convite_corretor',
              jsonb_build_object(
                'convite_id', v_conv.id,
                'interesse', v_interesse,
                'origem', v_at.origem,
                'prazo_s', v_cfg.prazo_aceite_s,
                'botoes', jsonb_build_array(
                  jsonb_build_object('texto', 'ACEITAR LEAD', 'payload', 'aceitar:' || v_conv.id),
                  jsonb_build_object('texto', 'RECUSAR', 'payload', 'recusar:' || v_conv.id))
              ) || case when v_ant is not null then jsonb_build_object('contato_anterior', v_ant) else '{}'::jsonb end);
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (p_atendimento, 'convite_enviado', 'sistema',
              jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_c.id, 'ciclo', v_at.ciclo));
    return jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_c.id);
  end if;

  -- F2: ninguem livre, mas ha quem so esta ocupado (convite ou comprovacao aberta) e ainda nao foi chamado neste ciclo.
  -- Nao e ciclo esgotado: sem prioritario, sem alerta e sem pausa; o passo 4b tenta de novo a cada varredura.
  if exists (select 1 from public.atend_corretores c
             where c.ativo
               and public.atend_em_horario(c.disponibilidade, now())
               and not exists (select 1 from public.atend_convites v
                               where v.atendimento_id = p_atendimento and v.ciclo = v_at.ciclo and v.corretor_id = c.id)
               and c.id is distinct from v_at.contato_anterior_corretor_id
               and (exists (select 1 from public.atend_convites v where v.corretor_id = c.id and v.respondido_em is null)
                    or exists (select 1 from public.atend_comprovacoes p
                               where p.corretor_id = c.id and p.recebida_em is null and p.vence_em > now()))) then
    update public.atend_atendimentos a
      set distribuir_em = case when a.distribuir_em is null or a.distribuir_em > now() then now() else a.distribuir_em end,
          proximo_ciclo_em = null
      where a.id = p_atendimento;
    -- evento so na transicao: primeira espera desde a ultima mudanca de status deste atendimento
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      select p_atendimento, 'aguardando_corretor', 'sistema', jsonb_build_object('ciclo', v_at.ciclo)
      where not exists (select 1 from public.atend_eventos e
                        where e.atendimento_id = p_atendimento and e.tipo = 'aguardando_corretor'
                          and e.id > coalesce((select max(s.id) from public.atend_eventos s
                                               where s.atendimento_id = p_atendimento and s.tipo = 'status_alterado'), 0));
    return jsonb_build_object('aguardando_corretor', true);
  end if;

  -- ninguem elegivel (ou todos ja convidados neste ciclo): prioritario, pausa e alerta
  update public.atend_atendimentos a
    set status = 'prioritario', prioritario = true,
        proximo_ciclo_em = now() + make_interval(secs => v_cfg.pausa_ciclo_s),
        ultimo_alerta_em = now()
    where a.id = p_atendimento;
  if v_at.status <> 'prioritario' then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (p_atendimento, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'prioritario'));
  end if;
  foreach v_gestor in array v_cfg.gestores_whatsapp loop
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (p_atendimento, v_gestor, 'alerta_gestor',
              jsonb_build_object('tipo', 'ciclo_sem_aceite', 'ciclo', v_at.ciclo));
  end loop;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (p_atendimento, 'ciclo_sem_aceite', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
  return jsonb_build_object('sem_elegivel', true);
end $function$;

-- 2. Devolver a roleta (gestor/admin): o lead volta como prioritario, sem pausa, no ciclo seguinte. Convite e comprovacao
--    abertos sao encerrados sem punicao, como em atend_assumir (20261208223302_atend_revisao_final.sql). Os carimbos do
--    dono anterior (comprovado_em, cliente_respondeu_em) sao zerados; o historico fica nos eventos. A obs e
--    obrigatoria e vai mascarada para o evento.
create or replace function public.atend_devolver_roleta(p_atendimento uuid, p_obs text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
  v_obs text := nullif(btrim(p_obs), '');
  v_dist jsonb;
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
    select v_at.id, 'comprovacao_sem_efeito', 'gestor', jsonb_build_object('comprovacao_id', f.id) from f;
  update public.atend_atendimentos a
    set contato_anterior_corretor_id = a.corretor_id, corretor_id = null, status = 'prioritario', prioritario = true,
        ciclo = a.ciclo + 1, proximo_ciclo_em = null, ultima_atividade_em = now(),
        comprovado_em = null, cliente_respondeu_em = null
    where a.id = v_at.id;
  if v_at.status <> 'prioritario' then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'gestor', jsonb_build_object('de', v_at.status, 'para', 'prioritario'));
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'devolvido_roleta', 'gestor',
            jsonb_build_object('corretor_anterior_id', v_at.corretor_id, 'obs', public.atend_mascarar(v_obs)));

  v_dist := public.atend_convidar_proximo(v_at.id);
  return jsonb_build_object('distribuicao', v_dist);
end $$;

revoke execute on function public.atend_devolver_roleta(uuid, text) from public, anon;
grant execute on function public.atend_devolver_roleta(uuid, text) to authenticated, service_role;
