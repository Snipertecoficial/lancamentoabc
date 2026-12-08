-- Distribuicao de leads / Tarefa 3: roleta sequencial com ponteiro e elegibilidade.
-- Somente funcoes novas atend_*; execucao so por service_role.

create function public.atend_convidar_proximo(p_atendimento uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_at public.atend_atendimentos;
  v_ultimo uuid;
  v_ordem_ultimo int;
  v_c public.atend_corretores;
  v_ant text;
  v_conv public.atend_convites;
  v_gestor text;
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

  -- a roleta e uma so: serializa quem escolhe o proximo
  select r.ultimo_corretor_id into v_ultimo from public.atend_roleta r for update;
  select c.ordem into v_ordem_ultimo from public.atend_corretores c where c.id = v_ultimo;

  select c.* into v_c from public.atend_corretores c
    where c.ativo
      and public.atend_em_horario(c.disponibilidade, now())
      and not exists (select 1 from public.atend_convites v where v.corretor_id = c.id and v.respondido_em is null)
      and not exists (select 1 from public.atend_comprovacoes p
                      where p.corretor_id = c.id and p.recebida_em is null and p.vence_em > now())
      and not exists (select 1 from public.atend_convites v
                      where v.atendimento_id = p_atendimento and v.ciclo = v_at.ciclo and v.corretor_id = c.id)
    order by (v_ordem_ultimo is not null and c.ordem <= v_ordem_ultimo), c.ordem, c.id
    limit 1;

  if found then
    insert into public.atend_convites (atendimento_id, corretor_id, ciclo, enviado_em, vence_em)
      values (p_atendimento, v_c.id, v_at.ciclo, now(), now() + make_interval(secs => v_cfg.prazo_aceite_s))
      returning * into v_conv;
    update public.atend_roleta set ultimo_corretor_id = v_c.id, atualizado_em = now();

    if v_at.contato_anterior_corretor_id is not null then
      select a.nome into v_ant from public.atend_corretores a where a.id = v_at.contato_anterior_corretor_id;
    end if;
    -- convite sem nome nem telefone do lead
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (p_atendimento, v_c.whatsapp_e164, 'convite_corretor',
              jsonb_build_object(
                'interesse', v_at.interesse,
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
end $$;

create function public.atend_iniciar_distribuicao(p_atendimento uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
begin
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found then
    raise exception 'atend_iniciar_distribuicao: atendimento inexistente' using errcode = '22023';
  end if;
  if v_at.status not in ('novo', 'em_conversa') then
    return jsonb_build_object('ignorado', true, 'status', v_at.status);
  end if;

  update public.atend_atendimentos a
    set status = 'distribuindo', ciclo = 1, distribuicao_iniciada_em = now(), proximo_ciclo_em = null
    where a.id = p_atendimento;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (p_atendimento, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'distribuindo'));
  return public.atend_convidar_proximo(p_atendimento);
end $$;

revoke execute on function public.atend_convidar_proximo(uuid) from public, anon, authenticated;
revoke execute on function public.atend_iniciar_distribuicao(uuid) from public, anon, authenticated;
grant execute on function public.atend_convidar_proximo(uuid) to service_role;
grant execute on function public.atend_iniciar_distribuicao(uuid) to service_role;
