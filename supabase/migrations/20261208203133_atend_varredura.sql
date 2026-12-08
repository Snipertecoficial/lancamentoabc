-- Distribuicao de leads / Tarefa 6: varredura de prazos (pg_cron a cada 5 s).
-- Somente objetos novos atend_* e o job atend-varrer-prazos. Execucao so por service_role (e pelo cron, como dono).
-- Travas: sempre o atendimento primeiro (for update skip locked), depois convite/comprovacao; a roleta fica
-- dentro de atend_convidar_proximo. Eventos e saida levam so ids e enums.

create function public.atend_varrer_prazos() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_aberto boolean := public.atend_em_horario(v_cfg.horario_operacao, now());
  v_at public.atend_atendimentos;
  v_conv public.atend_convites;
  v_comp public.atend_comprovacoes;
  v_status text;
  v_gestor text;
  n_conv int := 0;
  n_comp int := 0;
  n_ciclo int := 0;
  n_alerta int := 0;
  n_dist int := 0;
  n_enc int := 0;
begin
  -- 1. convites vencidos (fora do horario: fecha sem ocorrencia e agenda para a abertura)
  for v_at in
    select a.* from public.atend_atendimentos a
    where exists (select 1 from public.atend_convites c
                  where c.atendimento_id = a.id and c.respondido_em is null and c.vence_em < now())
    for update of a skip locked
  loop
    update public.atend_convites c
      set respondido_em = now(), resultado = 'expirou'
      where c.atendimento_id = v_at.id and c.respondido_em is null and c.vence_em < now()
      returning * into v_conv;
    continue when not found;
    n_conv := n_conv + 1;

    if v_aberto then
      insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                            status, fila_prioritaria)
        values (v_at.id, v_conv.corretor_id, 'nao_aceitou', now(), v_cfg.prazo_aceite_s, null, 'registrada', v_at.ciclo > 1);
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'convite_expirado', 'sistema',
                jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id, 'ciclo', v_conv.ciclo));
      if v_at.corretor_id is null and v_at.status in ('distribuindo', 'prioritario') then
        perform public.atend_convidar_proximo(v_at.id);
      end if;
    else
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'fora_do_horario', 'sistema',
                jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_conv.corretor_id, 'ciclo', v_conv.ciclo));
      if v_at.corretor_id is null and v_at.status in ('distribuindo', 'prioritario') then
        -- volta para antes da distribuicao: o passo 4 recomeca na abertura
        v_status := case when exists (select 1 from public.atend_mensagens m
                                      where m.atendimento_id = v_at.id and m.autor = 'lead' and m.direcao = 'entrada')
                         then 'em_conversa' else 'novo' end;
        update public.atend_atendimentos a
          set status = v_status, distribuir_em = public.atend_proxima_abertura(now()), proximo_ciclo_em = null
          where a.id = v_at.id;
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', v_status));
      end if;
    end if;
  end loop;

  -- passos 2 a 4 criam convites ou ocorrencias: so no horario de operacao
  if v_aberto then
    -- 2. comprovacoes vencidas e ainda nao tratadas
    for v_comp in
      select p.* from public.atend_comprovacoes p
        join public.atend_atendimentos a on a.id = p.atendimento_id
      where p.decisao is null and p.decidido_em is null and p.vence_em < now()
        and not (p.recebida_em is not null
                 and exists (select 1 from public.atend_eventos e
                             where e.atendimento_id = p.atendimento_id and e.tipo = 'comprovacao_em_revisao'
                               and e.dados ->> 'comprovacao_id' = p.id::text))
      for update of a skip locked
    loop
      select * into v_at from public.atend_atendimentos a where a.id = v_comp.atendimento_id;
      n_comp := n_comp + 1;

      if v_at.corretor_id is distinct from v_comp.corretor_id or v_at.status not in ('aceito', 'cliente_respondeu') then
        -- o lead mudou de dono ou de estado: a comprovacao perdeu o efeito; encerra sem decisao e sem ocorrencia
        update public.atend_comprovacoes c set decidido_em = now() where c.id = v_comp.id;
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'comprovacao_sem_efeito', 'sistema', jsonb_build_object('comprovacao_id', v_comp.id));

      elsif v_comp.recebida_em is null then
        -- prazo vencido sem nenhuma imagem: fato, ocorrencia registrada e redistribuicao (spec 8.4 item 8)
        insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                              comprovacao_id, status)
          values (v_at.id, v_comp.corretor_id, 'nao_confirmou', now(), v_cfg.prazo_comprovacao_s, null, v_comp.id, 'registrada');
        update public.atend_comprovacoes c set decidido_em = now() where c.id = v_comp.id;
        update public.atend_atendimentos a
          set contato_anterior_corretor_id = a.corretor_id, corretor_id = null, status = 'prioritario',
              prioritario = true, proximo_ciclo_em = null
          where a.id = v_at.id;
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'prioritario'));
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'redistribuido', 'sistema',
                  jsonb_build_object('comprovacao_id', v_comp.id, 'corretor_anterior_id', v_comp.corretor_id,
                                     'motivo', 'nao_confirmou'));
        foreach v_gestor in array v_cfg.gestores_whatsapp loop
          insert into public.atend_saida (atendimento_id, destino, template, parametros)
            values (v_at.id, v_gestor, 'alerta_gestor',
                    jsonb_build_object('tipo', 'nao_confirmou', 'corretor_id', v_comp.corretor_id));
        end loop;
        perform public.atend_convidar_proximo(v_at.id);

      else
        -- chegou imagem julgada invalida/duvidosa: o lead fica com o corretor e vai para a revisao (spec 8.4 item 9)
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'comprovacao_em_revisao', 'sistema',
                  jsonb_build_object('comprovacao_id', v_comp.id, 'resultado_auto', v_comp.resultado_auto));
      end if;
    end loop;

    -- 3. prioritarios com a pausa vencida: novo ciclo, ou so o alerta repetido depois do ultimo ciclo
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status = 'prioritario' and a.corretor_id is null and a.proximo_ciclo_em <= now()
        and not exists (select 1 from public.atend_convites c where c.atendimento_id = a.id and c.respondido_em is null)
      for update of a skip locked
    loop
      if v_at.ciclo < v_cfg.max_ciclos then
        update public.atend_atendimentos a
          set ciclo = a.ciclo + 1, status = 'distribuindo', proximo_ciclo_em = null
          where a.id = v_at.id;
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', 'prioritario', 'para', 'distribuindo'));
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'ciclo_reiniciado', 'sistema', jsonb_build_object('ciclo', v_at.ciclo + 1));
        perform public.atend_convidar_proximo(v_at.id);
        n_ciclo := n_ciclo + 1;
      elsif v_at.ultimo_alerta_em is null
            or v_at.ultimo_alerta_em < now() - make_interval(secs => v_cfg.alerta_repetido_s) then
        update public.atend_atendimentos a set ultimo_alerta_em = now() where a.id = v_at.id;
        foreach v_gestor in array v_cfg.gestores_whatsapp loop
          insert into public.atend_saida (atendimento_id, destino, template, parametros)
            values (v_at.id, v_gestor, 'alerta_gestor', jsonb_build_object('tipo', 'sem_aceite_repetido', 'ciclo', v_at.ciclo));
        end loop;
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'alerta_repetido', 'sistema', jsonb_build_object('ciclo', v_at.ciclo));
        n_alerta := n_alerta + 1;
      end if;
    end loop;

    -- 4. distribuicao agendada vencida (inclui o formulario sem resposta)
    for v_at in
      select a.* from public.atend_atendimentos a
      where a.status in ('novo', 'em_conversa') and a.distribuir_em <= now()
      for update of a skip locked
    loop
      if v_at.origem = 'form' and not exists (select 1 from public.atend_mensagens m
                                              where m.atendimento_id = v_at.id and m.autor = 'lead' and m.direcao = 'entrada') then
        insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
          values (v_at.id, 'distribuicao_pedida', 'sistema', jsonb_build_object('motivo', 'form_sem_resposta'));
      end if;
      perform public.atend_iniciar_distribuicao(v_at.id);
      n_dist := n_dist + 1;
    end loop;
  end if;

  -- 5. silencio: o lead parou de responder depois da ultima mensagem da IA (agenda; o passo 4 inicia)
  for v_at in
    select a.* from public.atend_atendimentos a
    where a.status = 'em_conversa' and a.distribuir_em is null
      and exists (select 1 from public.atend_mensagens m
                  where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada')
      and not exists (select 1 from public.atend_mensagens m
                      where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada'
                        and m.criado_em >= now() - make_interval(secs => v_cfg.silencio_lead_s))
      and exists (select 1 from public.atend_mensagens i
                  where i.atendimento_id = a.id and i.autor = 'ia'
                    and not exists (select 1 from public.atend_mensagens m
                                    where m.atendimento_id = a.id and m.autor = 'lead' and m.direcao = 'entrada'
                                      and m.criado_em > i.criado_em))
    for update of a skip locked
  loop
    perform public.atend_pedir_distribuicao(v_at.id, 'silencio');
  end loop;

  -- 6. encerramento automatico por falta de atividade
  for v_at in
    select a.* from public.atend_atendimentos a
    where a.status not in ('concluido', 'encerrado_auto')
      and coalesce(a.ultima_atividade_em, a.entrada_em) < now() - make_interval(days => v_cfg.fechamento_auto_dias)
    for update of a skip locked
  loop
    update public.atend_convites c
      set respondido_em = now(), resultado = 'expirou'
      where c.atendimento_id = v_at.id and c.respondido_em is null;
    update public.atend_atendimentos a set status = 'encerrado_auto', proximo_ciclo_em = null where a.id = v_at.id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'encerrado_auto'));
    n_enc := n_enc + 1;
  end loop;

  return jsonb_build_object('convites_expirados', n_conv, 'comprovacoes_vencidas', n_comp, 'ciclos_reiniciados', n_ciclo,
                            'alertas', n_alerta, 'distribuicoes_iniciadas', n_dist, 'encerrados', n_enc);
end $$;

revoke execute on function public.atend_varrer_prazos() from public, anon, authenticated;
grant execute on function public.atend_varrer_prazos() to service_role;

-- job idempotente: remove o anterior (se houver) e agenda de novo
do $$
begin
  if exists (select 1 from cron.job where jobname = 'atend-varrer-prazos') then
    perform cron.unschedule('atend-varrer-prazos');
  end if;
  perform cron.schedule('atend-varrer-prazos', '5 seconds', 'select public.atend_varrer_prazos()');
end $$;
