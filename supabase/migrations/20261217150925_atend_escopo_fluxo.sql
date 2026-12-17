-- Ajustes de coerencia com o escopo (17/12): nome do perfil do WhatsApp e campanha na entrada; entrega ao corretor com
-- origem, campanha, empreendimento e aviso de contato anterior; aviso de "nao entregue" da 360dialog nao pune o corretor.

alter table public.atend_saida add column if not exists wa_message_id text;
create index if not exists atend_saida_wa_message_id_idx on public.atend_saida (wa_message_id) where wa_message_id is not null;

CREATE OR REPLACE FUNCTION public.atend_registrar_entrada(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_env text := p ->> 'env';
  v_tel text := nullif(btrim(p ->> 'telefone_e164'), '');
  v_origem text := p ->> 'origem';
  v_lead uuid;
  v_primeiro text;
  v_aberto public.atend_atendimentos;
  v_ant public.atend_atendimentos;
  v_dono public.atend_corretores;
  v_id uuid;
  v_rota text;
  v_nome text := left(nullif(btrim(p ->> 'nome'), ''), 80);
  v_campanha text := left(coalesce(nullif(btrim(p ->> 'campanha'), ''), nullif(btrim(p -> 'utm' ->> 'utm_campaign'), '')), 200);
begin
  if v_env is null or v_env not in ('staging', 'production') or v_tel is null
     or v_origem is null or v_origem not in ('whatsapp', 'form', 'meta', 'google') then
    raise exception 'atend_registrar_entrada: env, telefone_e164 e origem validos sao obrigatorios' using errcode = '22023';
  end if;

  -- nome do perfil do WhatsApp so entra quando o lead ainda nao tem nome (nao sobrescreve o do formulario)
  if v_origem = 'whatsapp' and v_nome is not null and exists (
       select 1 from public.leads l where l.env = v_env and l.phone_e164 = v_tel and nullif(btrim(l.name), '') is not null) then
    v_nome := null;
  end if;
  v_lead := public.record_lead(v_env, v_tel, v_tel, v_nome, p ->> 'email', null, null, null);
  select nullif(split_part(btrim(coalesce(l.name, '')), ' ', 1), '') into v_primeiro
    from public.leads l where l.id = v_lead;

  -- serializa entradas simultaneas do mesmo lead
  perform pg_advisory_xact_lock(hashtextextended(v_lead::text, 0));

  select * into v_aberto from public.atend_atendimentos a
    where a.lead_id = v_lead and a.status not in ('concluido', 'encerrado_auto');
  if found then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_aberto.id, 'entrada_repetida', 'sistema', jsonb_build_object('origem', v_origem));
    return jsonb_build_object('atendimento_id', v_aberto.id, 'lead_id', v_lead,
                              'rota', 'ja_aberto', 'corretor_id', v_aberto.corretor_id);
  end if;

  select * into v_ant from public.atend_atendimentos a
    where a.lead_id = v_lead and a.corretor_id is not null
      and exists (select 1 from public.atend_corretores c where c.id = a.corretor_id and c.ativo)
      and coalesce(a.ultima_atividade_em, a.entrada_em) >= now() - make_interval(days => v_cfg.retorno_mesmo_corretor_dias)
    order by coalesce(a.ultima_atividade_em, a.entrada_em) desc limit 1;

  if found then
    v_rota := 'mesmo_corretor';
    insert into public.atend_atendimentos (lead_id, env, origem, utm, gclid, codigo_site, empreendimento, campanha, status,
                                           corretor_id, contato_anterior_corretor_id, aceito_em, ultima_atividade_em)
      values (v_lead, v_env, v_origem, p -> 'utm', p ->> 'gclid', p ->> 'codigo_site', p ->> 'empreendimento', v_campanha,
              'aceito', v_ant.corretor_id, v_ant.corretor_id, now(), now())
      returning id into v_id;
    select * into v_dono from public.atend_corretores c where c.id = v_ant.corretor_id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_id, 'retorno_mesmo_corretor', 'sistema',
              jsonb_build_object('corretor_id', v_ant.corretor_id, 'atendimento_anterior_id', v_ant.id, 'origem', v_origem));
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (v_id, v_dono.whatsapp_e164, 'aviso_corretor', jsonb_build_object('primeiro_nome', v_primeiro));
    return jsonb_build_object('atendimento_id', v_id, 'lead_id', v_lead, 'rota', v_rota, 'corretor_id', v_ant.corretor_id);
  end if;

  v_rota := 'nova';
  begin
    insert into public.atend_atendimentos (lead_id, env, origem, utm, gclid, codigo_site, empreendimento, campanha, status,
                                           ultima_atividade_em, distribuir_em)
      values (v_lead, v_env, v_origem, p -> 'utm', p ->> 'gclid', p ->> 'codigo_site', p ->> 'empreendimento', v_campanha,
              'novo', now(),
              case when v_origem = 'form' then now() + make_interval(secs => v_cfg.form_sem_resposta_s) end)
      returning id into v_id;
  exception when unique_violation then
    select * into v_aberto from public.atend_atendimentos a
      where a.lead_id = v_lead and a.status not in ('concluido', 'encerrado_auto');
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_aberto.id, 'entrada_repetida', 'sistema', jsonb_build_object('origem', v_origem));
    return jsonb_build_object('atendimento_id', v_aberto.id, 'lead_id', v_lead,
                              'rota', 'ja_aberto', 'corretor_id', v_aberto.corretor_id);
  end;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_id, 'entrada_registrada', 'sistema', jsonb_build_object('origem', v_origem));
  if v_origem = 'form' then
    insert into public.atend_saida (atendimento_id, destino, template, parametros)
      values (v_id, v_tel, 'abertura_lead_form', jsonb_build_object('nome', v_primeiro));
  end if;
  return jsonb_build_object('atendimento_id', v_id, 'lead_id', v_lead, 'rota', v_rota, 'corretor_id', null);
end $$;

CREATE OR REPLACE FUNCTION public.atend_responder_convite(p_convite uuid, p_telefone_corretor text, p_resposta text, p_wa_message_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_conv public.atend_convites;
  v_cor uuid;
  v_at public.atend_atendimentos;
  v_lead public.leads;
  v_comp uuid;
  v_resultado text;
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

  if v_conv.respondido_em is not null and v_conv.resultado = 'aceitou' and p_resposta = 'aceitar'
     and v_at.corretor_id = v_cor and v_at.status in ('aceito', 'comprovado', 'cliente_respondeu') then
    -- F5: o mesmo corretor repete o aceite (o n8n pode ter falhado depois do primeiro): devolve a mesma entrega
    v_resultado := 'ja_respondido';
  else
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

    if p_resposta = 'recusar' then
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
    end if;

    update public.atend_atendimentos a
      set corretor_id = v_cor, status = 'aceito', aceito_em = now(), ultima_atividade_em = now(), proximo_ciclo_em = null,
          prioritario = false
      where a.id = v_at.id and a.corretor_id is null;
    insert into public.atend_comprovacoes (atendimento_id, corretor_id, pedida_em, vence_em)
      values (v_at.id, v_cor, now(), now() + make_interval(secs => v_cfg.prazo_comprovacao_s))
      returning id into v_comp;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', v_at.status, 'para', 'aceito'));
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'convite_aceito', 'corretor',
              jsonb_build_object('convite_id', v_conv.id, 'corretor_id', v_cor));
    v_resultado := 'aceito';
  end if;

  select * into v_lead from public.leads l where l.id = v_at.lead_id;
  return jsonb_build_object(
    'resultado', v_resultado,
    'atendimento_id', v_at.id,
    'entrega', jsonb_build_object(
      'nome', v_lead.name,
      'telefone_e164', v_lead.phone_e164,
      'link_wa', 'https://wa.me/' || regexp_replace(coalesce(v_lead.phone_e164, ''), '\D', '', 'g'),
      'resumo', v_at.resumo_ia,
      'interesse', v_at.interesse,
      'origem', v_at.origem,
      'campanha', v_at.campanha,
      'empreendimento', v_at.empreendimento,
      'contato_anterior', v_at.contato_anterior_corretor_id is not null and v_at.contato_anterior_corretor_id <> v_cor,
      'prazo_comprovacao_s', v_cfg.prazo_comprovacao_s));
end $$;

CREATE OR REPLACE FUNCTION public.atend_saida_marcar(p_id bigint, p_tentativa integer, p_ok boolean, p_erro text, p_wa_message_id text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_s public.atend_saida;
  v_at_id uuid;
  v_tpl text;
begin
  if p_ok is null or p_tentativa is null then
    raise exception 'atend_saida_marcar: p_ok e p_tentativa obrigatorios' using errcode = '22023';
  end if;
  select s.atendimento_id, s.template into v_at_id, v_tpl from public.atend_saida s where s.id = p_id;
  if v_tpl = 'convite_corretor' and v_at_id is not null then
    perform 1 from public.atend_atendimentos a where a.id = v_at_id for update;
  end if;
  select * into v_s from public.atend_saida s where s.id = p_id for update;
  if not found or v_s.estado <> 'enviando' or v_s.tentativas <> p_tentativa then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_s.atendimento_id, 'saida_marcar_ignorado', 'sistema',
              jsonb_build_object('saida_id', p_id, 'tentativa', p_tentativa, 'estado', v_s.estado));
    return;
  end if;

  if p_ok then
    update public.atend_saida s set estado = 'enviada', enviado_em = now(), wa_message_id = nullif(btrim(p_wa_message_id), '')
      where s.id = v_s.id;
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_s.atendimento_id, 'saida_enviada', 'sistema',
              jsonb_build_object('saida_id', v_s.id, 'wa_message_id', nullif(btrim(p_wa_message_id), '')));
    if v_s.template = 'convite_corretor' then
      -- o prazo de aceite conta a partir da entrega, nao da criacao da linha
      update public.atend_convites c set vence_em = now() + make_interval(secs => v_cfg.prazo_aceite_s)
        where c.atendimento_id = v_s.atendimento_id and c.id::text = v_s.parametros ->> 'convite_id'
          and c.respondido_em is null;
    end if;
    return;
  end if;

  if v_s.tentativas < 3 then
    update public.atend_saida s
      set estado = 'pendente', erro = left(regexp_replace(p_erro, '[0-9]{8,}', '********', 'g'), 500), enviado_em = null
      where s.id = v_s.id;
    return;
  end if;
  perform public.atend_saida_falhar(v_s, p_erro);
end $$;

-- Aviso de entrega da 360dialog (webhook statuses[]). So 'failed' muda algo: a mensagem que a API aceitou nao chegou
-- ao aparelho. A linha vira falha (com alerta ao gestor, exceto quando a propria linha e um alerta) e, se era um convite
-- ainda aberto, o convite vence agora: a varredura o fecha como nao entregue, sem ocorrencia, e chama o proximo.
create or replace function public.atend_status_entrega(p_wa_message_id text, p_status text, p_erro text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_s public.atend_saida;
  v_at_id uuid;
  v_tpl text;
begin
  if nullif(btrim(p_wa_message_id), '') is null or p_status is distinct from 'failed' then
    return;
  end if;
  select s.atendimento_id, s.template into v_at_id, v_tpl from public.atend_saida s
    where s.wa_message_id = btrim(p_wa_message_id) order by s.id desc limit 1;
  if not found then
    return;
  end if;
  -- mesma ordem de travas das outras funcoes: atendimento primeiro
  if v_at_id is not null then
    perform 1 from public.atend_atendimentos a where a.id = v_at_id for update;
  end if;
  select * into v_s from public.atend_saida s
    where s.wa_message_id = btrim(p_wa_message_id) order by s.id desc limit 1 for update;
  if v_s.estado <> 'enviada' then
    return;
  end if;
  perform public.atend_saida_falhar(v_s, 'nao_entregue: ' || coalesce(left(p_erro, 200), 'sem detalhe'));
  if v_s.template = 'convite_corretor' then
    update public.atend_convites c set vence_em = now()
      where c.atendimento_id = v_s.atendimento_id and c.id::text = v_s.parametros ->> 'convite_id'
        and c.respondido_em is null and c.vence_em > now();
  end if;
end $$;

revoke execute on function public.atend_status_entrega(text, text, text) from public, anon, authenticated;
grant execute on function public.atend_status_entrega(text, text, text) to n8n_atend, service_role;
