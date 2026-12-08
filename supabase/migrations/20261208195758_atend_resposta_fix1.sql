-- Distribuicao de leads / Tarefa 4, correcao 1: convite ja encerrado pela varredura (resultado 'expirou') devolve expirou, nao ja_respondido.
-- Nome e telefone do lead aparecem apenas no retorno `entrega` (apos o aceite); nunca em eventos, saida ou logs.

create or replace function public.atend_responder_convite(
  p_convite uuid, p_telefone_corretor text, p_resposta text, p_wa_message_id text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_conv public.atend_convites;
  v_cor uuid;
  v_at public.atend_atendimentos;
  v_lead public.leads;
  v_comp uuid;
begin
  if p_resposta is null or p_resposta not in ('aceitar', 'recusar') then
    raise exception 'atend_responder_convite: resposta deve ser aceitar ou recusar' using errcode = '22023';
  end if;

  select * into v_conv from public.atend_convites c where c.id = p_convite;
  if not found then
    return jsonb_build_object('resultado', 'nao_e_seu', 'atendimento_id', null);
  end if;

  select c.id into v_cor from public.atend_corretores c where c.whatsapp_e164 = btrim(p_telefone_corretor);
  if v_cor is null or v_cor <> v_conv.corretor_id then
    return jsonb_build_object('resultado', 'nao_e_seu', 'atendimento_id', v_conv.atendimento_id);
  end if;

  -- mesma ordem de travas da roleta: atendimento primeiro
  select * into v_at from public.atend_atendimentos a where a.id = v_conv.atendimento_id for update;
  select * into v_conv from public.atend_convites c where c.id = p_convite;

  -- convite encerrado pela varredura: o corretor chegou tarde, nao e repeticao
  if v_conv.respondido_em is not null and v_conv.resultado = 'expirou' then
    return jsonb_build_object('resultado', 'expirou', 'atendimento_id', v_at.id);
  end if;

  -- webhook repetido: convite ja respondido ou mesmo id de mensagem ja processado
  if v_conv.respondido_em is not null
     or (p_wa_message_id is not null
         and exists (select 1 from public.atend_convites c where c.wa_message_id = p_wa_message_id)) then
    return jsonb_build_object('resultado', 'ja_respondido', 'atendimento_id', v_at.id);
  end if;

  -- atendimento que ja tem dono ou saiu da distribuicao: o convite perdeu o efeito
  if v_at.corretor_id is not null or v_at.status not in ('distribuindo', 'prioritario') then
    return jsonb_build_object('resultado', 'expirou', 'atendimento_id', v_at.id);
  end if;

  -- guarda atomica: so responde quem e o corretor do convite, ainda aberto e dentro do prazo
  update public.atend_convites c
    set respondido_em = now(),
        resultado = case p_resposta when 'aceitar' then 'aceitou' else 'recusou' end,
        wa_message_id = p_wa_message_id
    where c.id = p_convite and c.respondido_em is null and now() <= c.vence_em and c.corretor_id = v_cor
    returning * into v_conv;
  if not found then
    return jsonb_build_object('resultado', 'expirou', 'atendimento_id', v_at.id);
  end if;

  if p_resposta = 'aceitar' then
    update public.atend_atendimentos a
      set corretor_id = v_cor, status = 'aceito', aceito_em = now(), ultima_atividade_em = now(), proximo_ciclo_em = null
      where a.id = v_at.id and a.corretor_id is null;
    insert into public.atend_comprovacoes (atendimento_id, corretor_id, pedida_em, vence_em)
      values (v_at.id, v_cor, now(), now() + make_interval(secs => v_cfg.prazo_comprovacao_s))
      returning id into v_comp;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'aceito'));
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'convite_aceito', 'corretor',
              jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_cor));

    select * into v_lead from public.leads l where l.id = v_at.lead_id;
    return jsonb_build_object(
      'resultado', 'aceito',
      'atendimento_id', v_at.id,
      'entrega', jsonb_build_object(
        'nome', v_lead.name,
        'telefone_e164', v_lead.phone_e164,
        'link_wa', 'https://wa.me/' || regexp_replace(coalesce(v_lead.phone_e164, ''), '\D', '', 'g'),
        'resumo', v_at.resumo_ia,
        'interesse', v_at.interesse,
        'prazo_comprovacao_s', v_cfg.prazo_comprovacao_s));
  end if;

  -- recusa: ocorrencia registrada (fato) e segue a roleta
  insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                        status, fila_prioritaria)
    values (v_at.id, v_cor, 'recusou', now(), v_cfg.prazo_aceite_s,
            greatest(0, extract(epoch from now() - v_conv.enviado_em))::int, 'registrada', v_at.ciclo > 1);
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'convite_recusado', 'corretor',
            jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_cor, 'ciclo', v_conv.ciclo));
  perform public.atend_convidar_proximo(v_at.id);
  return jsonb_build_object('resultado', 'recusado', 'atendimento_id', v_at.id);
end $$;

