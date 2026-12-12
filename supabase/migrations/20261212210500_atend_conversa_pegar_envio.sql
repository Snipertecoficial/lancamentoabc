-- IA de leads / n8n Tarefa 5: atend_conversa_pegar passa a devolver o que o 02 Conversa precisa para enviar a resposta.
-- Antes o item era {atendimento_id, token, contexto}, e nem o contexto (mascarado, vai ao modelo) nem outra funcao do
-- n8n_atend dava o telefone do lead: o fluxo nao tinha para onde mandar a resposta.
-- Mudanca: cada item ganha, FORA do contexto,
--   telefone_e164 = leads.phone_e164 do lead do atendimento (destino do envio pela 360dialog);
--   wa_message_id = wa_message_id da ultima mensagem do lead (entrada/lead) com id, para o "digitando"; nulo se nao houver.
-- O contexto continua igual (sem telefone). Funcao recriada do corpo vivo (20261211170741), mudando so o item;
-- permissoes reafirmadas iguais as de antes.

create or replace function public.atend_conversa_pegar(p_limite int)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_at public.atend_atendimentos;
  v_total int;
  v_lead int;
  v_gestor text;
  v_itens jsonb := '[]'::jsonb;
  v_n int := 0;
begin
  if p_limite is null or p_limite < 1 then
    raise exception 'atend_conversa_pegar: p_limite deve ser >= 1' using errcode = '22023';
  end if;

  select count(*) into v_total from public.atend_mensagens m
    where m.direcao = 'saida' and m.autor = 'ia' and m.criado_em > now() - interval '24 hours';
  if v_total >= v_cfg.ia_max_respostas_dia then
    if exists (select 1 from public.atend_atendimentos a
               where a.responder_apos <= now() and not a.ia_pausada
                 and a.status in ('novo', 'em_conversa', 'distribuindo', 'prioritario', 'aceito', 'comprovado',
                                  'cliente_respondeu')) then
      -- serializa chamadas simultaneas para nao duplicar o alerta
      perform pg_advisory_xact_lock(hashtext('atend_limite_ia_total'));
      if not exists (select 1 from public.atend_saida s
                     where s.template = 'alerta_gestor' and s.parametros ->> 'tipo' = 'limite_ia_total'
                       and s.criado_em > now() - make_interval(secs => v_cfg.alerta_repetido_s)) then
        foreach v_gestor in array v_cfg.gestores_whatsapp loop
          insert into public.atend_saida (destino, template, parametros)
            values (v_gestor, 'alerta_gestor', jsonb_build_object('tipo', 'limite_ia_total', 'limite', v_cfg.ia_max_respostas_dia));
        end loop;
      end if;
    end if;
    return v_itens;
  end if;

  for v_at in
    select a.* from public.atend_atendimentos a
    where a.responder_apos <= now() and not a.ia_pausada
      and a.status in ('novo', 'em_conversa', 'distribuindo', 'prioritario', 'aceito', 'comprovado', 'cliente_respondeu')
    order by a.responder_apos
    for update of a skip locked
  loop
    -- nunca passa do limite total nesta chamada
    exit when v_n >= least(p_limite, v_cfg.ia_max_respostas_dia - v_total);

    select count(*) into v_lead from public.atend_mensagens m
      join public.atend_atendimentos a on a.id = m.atendimento_id
      where a.lead_id = v_at.lead_id and m.direcao = 'saida' and m.autor = 'ia'
        and m.criado_em > now() - interval '24 hours';
    if v_lead >= v_cfg.ia_max_respostas_dia_telefone then
      update public.atend_atendimentos a set responder_apos = null, resposta_tentativas = 0 where a.id = v_at.id;
      perform public.atend_evento_unico(v_at.id, 'limite_ia_lead',
                                        jsonb_build_object('limite', v_cfg.ia_max_respostas_dia_telefone), interval '1 day');
      perform public.atend_pedir_distribuicao(v_at.id, 'limite_ia');
      continue;
    end if;

    if v_at.resposta_tentativas >= v_cfg.resposta_max_tentativas then
      -- tentativas zeradas: a proxima mensagem do lead recomeca do zero
      update public.atend_atendimentos a set responder_apos = null, resposta_tentativas = 0 where a.id = v_at.id;
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'ia_falhou', 'sistema', jsonb_build_object('tentativas', v_at.resposta_tentativas));
      if v_at.corretor_id is null then
        perform public.atend_pedir_distribuicao(v_at.id, 'ia_falhou');
      end if;
      continue;
    end if;

    update public.atend_atendimentos a
      set resposta_tentativas = a.resposta_tentativas + 1,
          resposta_token = a.resposta_token + 1,
          responder_apos = now() + make_interval(secs => v_cfg.resposta_posse_s),
          resposta_pega_em = now()
      where a.id = v_at.id;
    v_itens := v_itens || jsonb_build_array(jsonb_build_object(
      'atendimento_id', v_at.id, 'token', v_at.resposta_token + 1, 'contexto', public.atend_contexto(v_at.id),
      'telefone_e164', (select l.phone_e164 from public.leads l where l.id = v_at.lead_id),
      'wa_message_id', (select m.wa_message_id from public.atend_mensagens m
                        where m.atendimento_id = v_at.id and m.direcao = 'entrada' and m.autor = 'lead'
                          and m.wa_message_id is not null
                        order by m.criado_em desc, m.id desc limit 1)));
    v_n := v_n + 1;
  end loop;
  return v_itens;
end $function$;

revoke execute on function public.atend_conversa_pegar(int) from public, anon, authenticated;
grant execute on function public.atend_conversa_pegar(int) to service_role, n8n_atend;
