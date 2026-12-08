-- Distribuicao de leads / Tarefa 5, correcao 1: comprovacao so do dono atual, dentro do prazo, e comprovado_em sempre gravado.
-- A descricao do print e dado pessoal: so em atend_comprovacoes.descricao_ia; eventos so com ids/enums.

create or replace function public.atend_registrar_comprovacao(p_telefone_corretor text, p_arquivo text, p_descricao jsonb)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_cor uuid;
  v_comp public.atend_comprovacoes;
  v_at public.atend_atendimentos;
  v_lead public.leads;
  v_print_ok boolean;
  v_print_nao boolean;
  v_rest_ok boolean;
  v_first text;
  v_nv text;
  v_dig text;
  v_ldig text;
  v_nome_ok boolean;
  v_num_ok boolean;
  v_res text;
  v_desc jsonb;
begin
  if p_arquivo is null or btrim(p_arquivo) = '' or p_arquivo ~* '^[a-z][a-z0-9+.-]*://' then
    raise exception 'atend_registrar_comprovacao: arquivo deve ser caminho de storage' using errcode = '22023';
  end if;
  if p_descricao is null or jsonb_typeof(p_descricao) <> 'object' then
    raise exception 'atend_registrar_comprovacao: descricao deve ser objeto' using errcode = '22023';
  end if;

  select c.id into v_cor from public.atend_corretores c where c.whatsapp_e164 = btrim(p_telefone_corretor);
  if v_cor is null then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;
  select * into v_comp from public.atend_comprovacoes c
    where c.corretor_id = v_cor and c.decisao is null order by c.pedida_em desc limit 1;
  if not found then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;

  -- travas na ordem das outras funcoes: atendimento primeiro
  select * into v_at from public.atend_atendimentos a where a.id = v_comp.atendimento_id for update;
  select * into v_comp from public.atend_comprovacoes c where c.id = v_comp.id for update;
  if v_comp.decisao is not null then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;
  -- so o dono atual, com o atendimento ainda em comprovacao (aceito ou cliente_respondeu)
  if v_at.corretor_id is distinct from v_cor or v_at.status not in ('aceito', 'cliente_respondeu') then
    return jsonb_build_object('sem_comprovacao_aberta', true);
  end if;
  -- prazo vale so para a PRIMEIRA imagem; depois de uma imagem no prazo, o reenvio segue aceito ate a decisao
  if v_comp.recebida_em is null and v_comp.vence_em < now() then
    return jsonb_build_object('sem_comprovacao_aberta', true, 'motivo', 'fora_do_prazo');
  end if;

  select * into v_lead from public.leads l where l.id = v_at.lead_id;
  v_print_ok := p_descricao -> 'e_print_whatsapp' = 'true'::jsonb;
  v_print_nao := p_descricao -> 'e_print_whatsapp' = 'false'::jsonb;
  v_rest_ok := p_descricao -> 'ultima_msg_enviada_pelo_dono' = 'true'::jsonb and p_descricao -> 'legivel' = 'true'::jsonb;

  v_first := split_part(btrim(public.atend_norm(v_lead.name)), ' ', 1);
  v_nv := btrim(public.atend_norm(p_descricao ->> 'nome_visivel'));
  v_nome_ok := v_first <> '' and v_nv <> '' and position(v_first in v_nv) > 0;
  v_dig := regexp_replace(coalesce(p_descricao ->> 'numero_visivel', ''), '\D', '', 'g');
  v_ldig := regexp_replace(coalesce(v_lead.phone_e164, ''), '\D', '', 'g');
  v_num_ok := length(v_dig) >= 4 and length(v_ldig) >= 4 and right(v_dig, 4) = right(v_ldig, 4);

  v_res := case
    when v_print_nao then 'invalido'
    when v_print_ok and v_rest_ok and (v_nome_ok or v_num_ok) then 'valido'
    else 'duvidoso' end;

  v_desc := jsonb_build_object(
    'e_print_whatsapp', p_descricao -> 'e_print_whatsapp',
    'nome_visivel', p_descricao -> 'nome_visivel',
    'numero_visivel', p_descricao -> 'numero_visivel',
    'ultima_msg_enviada_pelo_dono', p_descricao -> 'ultima_msg_enviada_pelo_dono',
    'legivel', p_descricao -> 'legivel');

  update public.atend_comprovacoes c
    set recebida_em = now(), storage_path = btrim(p_arquivo), descricao_ia = v_desc, resultado_auto = v_res
    where c.id = v_comp.id;

  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'comprovacao_recebida', 'sistema',
            jsonb_build_object('comprovacao_id', v_comp.id, 'resultado_auto', v_res));

  if v_res = 'invalido' then
    if not exists (select 1 from public.atend_ocorrencias o
                   where o.comprovacao_id = v_comp.id and o.tipo = 'comprovacao_invalida') then
      insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
                                            comprovacao_id, status)
        values (v_at.id, v_cor, 'comprovacao_invalida', now(), v_cfg.prazo_comprovacao_s,
                greatest(0, extract(epoch from now() - v_comp.pedida_em))::int, v_comp.id, 'pendente_revisao');
    end if;
  elsif v_res = 'valido' then
    update public.atend_ocorrencias o
      set status = 'descartada', revisado_em = now()
      where o.comprovacao_id = v_comp.id and o.tipo = 'comprovacao_invalida' and o.status = 'pendente_revisao';
    update public.atend_comprovacoes c set decisao = 'aprovada', decidido_em = now() where c.id = v_comp.id;
    -- comprovado_em sempre gravado; o status so avanca a partir de aceito
    update public.atend_atendimentos a
      set comprovado_em = coalesce(a.comprovado_em, now()),
          status = case when a.status = 'aceito' then 'comprovado' else a.status end,
          ultima_atividade_em = now()
      where a.id = v_at.id and a.corretor_id = v_cor and a.status in ('aceito', 'cliente_respondeu');
    if v_at.status = 'aceito' then
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', 'aceito', 'para', 'comprovado'));
    end if;
  end if;

  return jsonb_build_object('resultado_auto', v_res, 'atendimento_id', v_at.id);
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
  if v_comp.decisao is not null then
    return jsonb_build_object('ja_decidida', true, 'decisao', v_comp.decisao);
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
