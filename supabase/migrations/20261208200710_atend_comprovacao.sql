-- Distribuicao de leads / Tarefa 5: comprovacao de contato, revisao do gestor e marcacoes do corretor.
-- Somente funcoes novas atend_*. A descricao do print (nome/numero visivel) e dado pessoal: fica so em
-- atend_comprovacoes.descricao_ia; eventos levam apenas ids e enums; o arquivo e caminho de storage, nunca URL publica.

-- Normaliza texto para comparar sem acento e sem diferenciar caixa (unaccent nao esta instalado).
create function public.atend_norm(p text) returns text
language sql immutable set search_path = ''
as $$
  select lower(translate(coalesce(p, ''),
    'ÁÀÂÃÄáàâãäÉÈÊËéèêëÍÌÎÏíìîïÓÒÔÕÖóòôõöÚÙÛÜúùûüÇçÑñ',
    'AAAAAaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCcNn'));
$$;

-- n8n -> banco: liga a imagem a comprovacao aberta do corretor e classifica a descricao do modelo de visao.
create function public.atend_registrar_comprovacao(p_telefone_corretor text, p_arquivo text, p_descricao jsonb)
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
    -- julgamento da IA: so pendente de revisao; uma ocorrencia por comprovacao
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
    update public.atend_atendimentos a
      set status = 'comprovado', comprovado_em = now(), ultima_atividade_em = now()
      where a.id = v_at.id and a.status = 'aceito' and a.corretor_id = v_cor;
    if found then
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'status_alterado', 'sistema', jsonb_build_object('de', 'aceito', 'para', 'comprovado'));
    end if;
  end if;

  return jsonb_build_object('resultado_auto', v_res, 'atendimento_id', v_at.id);
end $$;

-- Gestor: aprova ou rejeita a comprovacao; rejeitar confirma a ocorrencia e, se pedido, redistribui.
create function public.atend_revisar_comprovacao(p_comprovacao uuid, p_decisao text, p_redistribuir boolean, p_obs text)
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
      set status = 'comprovado', comprovado_em = now(), ultima_atividade_em = now()
      where a.id = v_at.id and a.status = 'aceito' and a.corretor_id = v_comp.corretor_id;
    if found then
      insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
        values (v_at.id, 'status_alterado', 'gestor', jsonb_build_object('de', 'aceito', 'para', 'comprovado'));
    end if;
    return jsonb_build_object('decisao', 'aprovada', 'redistribuido', false);
  end if;

  -- rejeitada: o gestor confirma a ocorrencia por julgamento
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

  -- so redistribui se o lead ainda esta com o corretor da comprovacao e nao foi comprovado/encerrado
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

-- Gestor: confirma ou descarta uma ocorrencia.
create function public.atend_revisar_ocorrencia(p_ocorrencia uuid, p_status text, p_obs text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_at uuid;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_revisar_ocorrencia: acesso negado' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('confirmada', 'descartada') then
    raise exception 'atend_revisar_ocorrencia: status deve ser confirmada ou descartada' using errcode = '22023';
  end if;
  update public.atend_ocorrencias o
    set status = p_status, revisor_id = v_uid, revisado_em = now(), observacao = coalesce(p_obs, o.observacao)
    where o.id = p_ocorrencia
    returning o.atendimento_id into v_at;
  if not found then
    raise exception 'atend_revisar_ocorrencia: ocorrencia inexistente' using errcode = '22023';
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at, 'ocorrencia_revisada', 'gestor', jsonb_build_object('ocorrencia_id', p_ocorrencia, 'status', p_status));
end $$;

-- Gestor: registra falha de atendimento contra o dono atual do lead.
create function public.atend_registrar_falha(p_atendimento uuid, p_obs text)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_at public.atend_atendimentos;
  v_id uuid;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_registrar_falha: acesso negado' using errcode = '42501';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found or v_at.corretor_id is null then
    raise exception 'atend_registrar_falha: atendimento inexistente ou sem dono' using errcode = '22023';
  end if;
  insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, status, revisor_id, revisado_em, observacao)
    values (v_at.id, v_at.corretor_id, 'falha_atendimento', now(), 'confirmada', v_uid, now(), p_obs)
    returning id into v_id;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'falha_registrada', 'gestor', jsonb_build_object('ocorrencia_id', v_id, 'corretor_id', v_at.corretor_id));
  return v_id;
end $$;

-- Gestor: assume/atribui o lead. Fecha convites abertos no mesmo formato da varredura (expirou, sem ocorrencia),
-- para que um toque tardio responda "expirou". Nao convida ninguem.
create function public.atend_assumir(p_atendimento uuid, p_corretor uuid)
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
  update public.atend_atendimentos a
    set corretor_id = p_corretor, status = 'aceito', aceito_em = now(), prioritario = false,
        proximo_ciclo_em = null, ultima_atividade_em = now()
    where a.id = v_at.id;
  if v_at.status <> 'aceito' then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (v_at.id, 'status_alterado', 'gestor', jsonb_build_object('de', v_at.status, 'para', 'aceito'));
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'atendimento_assumido', 'gestor', jsonb_build_object('corretor_id', p_corretor));
end $$;

-- Corretor dono (ou gestor): marca "cliente respondeu" ou "concluido". Quem nao pode recebe 42501.
create function public.atend_marcar(p_atendimento uuid, p_marco text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
  v_gestor boolean := public.atend_is_gestor();
  v_meu uuid := public.atend_meu_corretor();
begin
  if p_marco is null or p_marco not in ('cliente_respondeu', 'concluido') then
    raise exception 'atend_marcar: marco invalido' using errcode = '22023';
  end if;
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not v_gestor and (not found or v_at.corretor_id is null or v_at.corretor_id is distinct from v_meu) then
    raise exception 'atend_marcar: acesso negado' using errcode = '42501';
  end if;
  if not found or v_at.corretor_id is null or v_at.status = 'encerrado_auto' then
    raise exception 'atend_marcar: atendimento inexistente, sem dono ou encerrado' using errcode = '22023';
  end if;

  if p_marco = 'cliente_respondeu' then
    update public.atend_atendimentos a
      set cliente_respondeu_em = coalesce(a.cliente_respondeu_em, now()),
          status = case when a.status in ('aceito', 'comprovado') then 'cliente_respondeu' else a.status end,
          ultima_atividade_em = now()
      where a.id = v_at.id;
  else
    update public.atend_atendimentos a
      set concluido_em = coalesce(a.concluido_em, now()), status = 'concluido', ultima_atividade_em = now()
      where a.id = v_at.id;
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (v_at.id, 'marco', case when v_gestor then 'gestor' else 'corretor' end, jsonb_build_object('marco', p_marco));
end $$;

revoke execute on function public.atend_norm(text) from public, anon, authenticated;
revoke execute on function public.atend_registrar_comprovacao(text, text, jsonb) from public, anon, authenticated;
revoke execute on function public.atend_revisar_comprovacao(uuid, text, boolean, text) from public, anon;
revoke execute on function public.atend_revisar_ocorrencia(uuid, text, text) from public, anon;
revoke execute on function public.atend_registrar_falha(uuid, text) from public, anon;
revoke execute on function public.atend_assumir(uuid, uuid) from public, anon;
revoke execute on function public.atend_marcar(uuid, text) from public, anon;
grant execute on function public.atend_norm(text) to service_role;
grant execute on function public.atend_registrar_comprovacao(text, text, jsonb) to service_role;
grant execute on function public.atend_revisar_comprovacao(uuid, text, boolean, text) to authenticated, service_role;
grant execute on function public.atend_revisar_ocorrencia(uuid, text, text) to authenticated, service_role;
grant execute on function public.atend_registrar_falha(uuid, text) to authenticated, service_role;
grant execute on function public.atend_assumir(uuid, uuid) to authenticated, service_role;
grant execute on function public.atend_marcar(uuid, text) to authenticated, service_role;
