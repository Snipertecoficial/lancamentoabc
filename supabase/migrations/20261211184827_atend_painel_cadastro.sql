-- IA de leads Fase 3 / Tarefa 4: cadastro de corretor, configuracao e resposta de lacuna pelo painel.
-- Somente objetos novos atend_*. Todas as funcoes sao so de gestor/admin (42501 para os demais); entrada invalida
-- sai com 22023. Eventos sem atendimento (atendimento_id nulo) e sem dado pessoal: o WhatsApp do corretor e os
-- numeros dos gestores nunca vao para o evento; a resposta da lacuna tambem nao (so o id).

-- Ator do evento: 'admin' para o admin, 'gestor' para o resto (so gestor/admin chegam aqui).
create or replace function public.atend_ator_painel() returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce((select 'admin' from public.profiles p where p.user_id = (select auth.uid()) and p.role = 'admin' limit 1), 'gestor');
$$;

-- 1. Criar (sem id) ou editar (com id) um corretor. Na criacao so nome e whatsapp_e164 sao obrigatorios; os demais
--    campos usam o default da tabela, a menos que venham no json. Na edicao so as chaves enviadas mudam.
--    WhatsApp repetido propaga a violacao do unique (SQLSTATE 23505).
create or replace function public.atend_corretor_salvar(p jsonb)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_id uuid;
  v_novo boolean;
  v_chave text;
  v_campos jsonb;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_corretor_salvar: acesso negado' using errcode = '42501';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'atend_corretor_salvar: entrada invalida' using errcode = '22023';
  end if;
  for v_chave in select k from jsonb_object_keys(p) k loop
    if v_chave not in ('id', 'nome', 'whatsapp_e164', 'ordem', 'ativo', 'plantao', 'disponibilidade') then
      raise exception 'atend_corretor_salvar: campo nao permitido' using errcode = '22023';
    end if;
  end loop;

  if p ? 'nome' and (jsonb_typeof(p -> 'nome') <> 'string' or char_length(btrim(p ->> 'nome')) not between 2 and 80) then
    raise exception 'atend_corretor_salvar: nome deve ter de 2 a 80 caracteres' using errcode = '22023';
  end if;
  if p ? 'whatsapp_e164' and (jsonb_typeof(p -> 'whatsapp_e164') <> 'string' or (p ->> 'whatsapp_e164') !~ '^\+[1-9][0-9]{10,14}$') then
    raise exception 'atend_corretor_salvar: WhatsApp fora do formato E.164' using errcode = '22023';
  end if;
  if p ? 'ordem' and (jsonb_typeof(p -> 'ordem') <> 'number' or (p ->> 'ordem') !~ '^[0-9]{1,9}$') then
    raise exception 'atend_corretor_salvar: ordem deve ser um inteiro maior ou igual a zero' using errcode = '22023';
  end if;
  if p ? 'ativo' and jsonb_typeof(p -> 'ativo') <> 'boolean' then
    raise exception 'atend_corretor_salvar: ativo deve ser verdadeiro ou falso' using errcode = '22023';
  end if;
  if p ? 'plantao' and jsonb_typeof(p -> 'plantao') <> 'boolean' then
    raise exception 'atend_corretor_salvar: plantao deve ser verdadeiro ou falso' using errcode = '22023';
  end if;

  v_novo := coalesce(jsonb_typeof(p -> 'id'), 'null') = 'null';
  if v_novo then
    if not (p ? 'nome' and p ? 'whatsapp_e164') then
      raise exception 'atend_corretor_salvar: nome e WhatsApp sao obrigatorios' using errcode = '22023';
    end if;
    insert into public.atend_corretores (nome, whatsapp_e164)
      values (btrim(p ->> 'nome'), p ->> 'whatsapp_e164')
      returning id into v_id;
  else
    if jsonb_typeof(p -> 'id') <> 'string' or (p ->> 'id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'atend_corretor_salvar: id invalido' using errcode = '22023';
    end if;
    v_id := (p ->> 'id')::uuid;
    perform 1 from public.atend_corretores c where c.id = v_id for update;
    if not found then
      raise exception 'atend_corretor_salvar: corretor inexistente' using errcode = '22023';
    end if;
    if p ? 'nome' or p ? 'whatsapp_e164' then
      update public.atend_corretores c
        set nome = case when p ? 'nome' then btrim(p ->> 'nome') else c.nome end,
            whatsapp_e164 = case when p ? 'whatsapp_e164' then p ->> 'whatsapp_e164' else c.whatsapp_e164 end
        where c.id = v_id;
    end if;
  end if;

  -- demais campos (criacao e edicao): so os enviados; disponibilidade e validada pelo gatilho
  if p ? 'ordem' then
    update public.atend_corretores c set ordem = (p ->> 'ordem')::int where c.id = v_id;
  end if;
  if p ? 'ativo' then
    update public.atend_corretores c set ativo = (p ->> 'ativo')::boolean where c.id = v_id;
  end if;
  if p ? 'plantao' then
    update public.atend_corretores c set plantao = (p ->> 'plantao')::boolean where c.id = v_id;
  end if;
  if p ? 'disponibilidade' then
    update public.atend_corretores c
      set disponibilidade = case when jsonb_typeof(p -> 'disponibilidade') = 'null' then null else p -> 'disponibilidade' end
      where c.id = v_id;
  end if;

  select coalesce(jsonb_agg(k.chave order by k.o), '[]'::jsonb) into v_campos
    from unnest(array['nome', 'ordem', 'ativo', 'plantao', 'disponibilidade']) with ordinality k(chave, o)
    where p ? k.chave;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (null, 'corretor_salvo', public.atend_ator_painel(), jsonb_build_object('corretor_id', v_id, 'campos', v_campos));
  return v_id;
end $$;

-- 2. Reordenar: ordem = posicao x 10 (posicao a partir de 1), so para os ids enviados. Tudo ou nada.
create or replace function public.atend_corretores_reordenar(p_ids uuid[])
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_n int := cardinality(p_ids);
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_corretores_reordenar: acesso negado' using errcode = '42501';
  end if;
  if p_ids is null then
    raise exception 'atend_corretores_reordenar: lista obrigatoria' using errcode = '22023';
  end if;
  if v_n = 0 then
    return;
  end if;
  if (select count(distinct x) from unnest(p_ids) x) <> v_n then
    raise exception 'atend_corretores_reordenar: ids repetidos ou nulos' using errcode = '22023';
  end if;
  if (select count(*) from public.atend_corretores c where c.id = any (p_ids)) <> v_n then
    raise exception 'atend_corretores_reordenar: corretor inexistente' using errcode = '22023';
  end if;
  update public.atend_corretores c set ordem = t.pos * 10
    from unnest(p_ids) with ordinality t(id, pos)
    where c.id = t.id;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (null, 'corretores_reordenados', public.atend_ator_painel(), jsonb_build_object('corretor_ids', to_jsonb(p_ids)));
end $$;

-- 3. Configuracao: leitura so dos sete campos editaveis (atend_cfg() nao e chamavel pelo painel).
create or replace function public.atend_config_ler()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v public.atend_config := public.atend_cfg();
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_config_ler: acesso negado' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'prazo_aceite_s', v.prazo_aceite_s,
    'prazo_comprovacao_s', v.prazo_comprovacao_s,
    'max_ciclos', v.max_ciclos,
    'pausa_ciclo_s', v.pausa_ciclo_s,
    'retorno_mesmo_corretor_dias', v.retorno_mesmo_corretor_dias,
    'horario_operacao', v.horario_operacao,
    'gestores_whatsapp', to_jsonb(v.gestores_whatsapp));
end $$;

-- 4. Configuracao: grava so as chaves enviadas. O evento leva antes/depois das chaves que mudaram; dos gestores
--    vai so a contagem de numeros. Sem mudanca, sem evento.
create or replace function public.atend_config_salvar(p jsonb)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_ant public.atend_config;
  v_novo public.atend_config;
  v_lim record;
  v_chave text;
  v_item jsonb;
  v_gestores text[];
  v_antes jsonb := '{}'::jsonb;
  v_depois jsonb := '{}'::jsonb;
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_config_salvar: acesso negado' using errcode = '42501';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'atend_config_salvar: entrada invalida' using errcode = '22023';
  end if;
  for v_chave in select k from jsonb_object_keys(p) k loop
    if v_chave not in ('prazo_aceite_s', 'prazo_comprovacao_s', 'max_ciclos', 'pausa_ciclo_s',
                       'retorno_mesmo_corretor_dias', 'horario_operacao', 'gestores_whatsapp') then
      raise exception 'atend_config_salvar: campo nao permitido' using errcode = '22023';
    end if;
  end loop;

  select * into v_ant from public.atend_config for update;
  v_novo := v_ant;

  for v_lim in select * from (values
    ('prazo_aceite_s', 10, 300), ('prazo_comprovacao_s', 30, 600), ('max_ciclos', 1, 10),
    ('pausa_ciclo_s', 60, 3600), ('retorno_mesmo_corretor_dias', 1, 90)) t(chave, minimo, maximo) loop
    if p ? v_lim.chave then
      if jsonb_typeof(p -> v_lim.chave) <> 'number' or (p ->> v_lim.chave) !~ '^[0-9]{1,9}$'
         or (p ->> v_lim.chave)::int not between v_lim.minimo and v_lim.maximo then
        raise exception 'atend_config_salvar: % deve ser um inteiro de % a %', v_lim.chave, v_lim.minimo, v_lim.maximo
          using errcode = '22023';
      end if;
    end if;
  end loop;
  if p ? 'prazo_aceite_s' then v_novo.prazo_aceite_s := (p ->> 'prazo_aceite_s')::int; end if;
  if p ? 'prazo_comprovacao_s' then v_novo.prazo_comprovacao_s := (p ->> 'prazo_comprovacao_s')::int; end if;
  if p ? 'max_ciclos' then v_novo.max_ciclos := (p ->> 'max_ciclos')::int; end if;
  if p ? 'pausa_ciclo_s' then v_novo.pausa_ciclo_s := (p ->> 'pausa_ciclo_s')::int; end if;
  if p ? 'retorno_mesmo_corretor_dias' then v_novo.retorno_mesmo_corretor_dias := (p ->> 'retorno_mesmo_corretor_dias')::int; end if;

  if p ? 'gestores_whatsapp' then
    if jsonb_typeof(p -> 'gestores_whatsapp') <> 'array' then
      raise exception 'atend_config_salvar: gestores_whatsapp deve ser uma lista' using errcode = '22023';
    end if;
    v_gestores := '{}';
    for v_item in select value from jsonb_array_elements(p -> 'gestores_whatsapp') loop
      if jsonb_typeof(v_item) <> 'string' or (v_item #>> '{}') !~ '^\+[1-9][0-9]{10,14}$' then
        raise exception 'atend_config_salvar: numero de gestor fora do formato E.164' using errcode = '22023';
      end if;
      v_gestores := v_gestores || (v_item #>> '{}');
    end loop;
    v_novo.gestores_whatsapp := v_gestores;
  end if;
  -- horario_operacao: o gatilho atend_validar_horario_trg exige ao menos uma janela quando nao e nulo
  if p ? 'horario_operacao' then
    v_novo.horario_operacao := case when jsonb_typeof(p -> 'horario_operacao') = 'null' then null else p -> 'horario_operacao' end;
  end if;

  update public.atend_config c
    set prazo_aceite_s = v_novo.prazo_aceite_s,
        prazo_comprovacao_s = v_novo.prazo_comprovacao_s,
        max_ciclos = v_novo.max_ciclos,
        pausa_ciclo_s = v_novo.pausa_ciclo_s,
        retorno_mesmo_corretor_dias = v_novo.retorno_mesmo_corretor_dias,
        horario_operacao = v_novo.horario_operacao,
        gestores_whatsapp = v_novo.gestores_whatsapp
    where c.id;

  if v_novo.prazo_aceite_s is distinct from v_ant.prazo_aceite_s then
    v_antes := v_antes || jsonb_build_object('prazo_aceite_s', v_ant.prazo_aceite_s);
    v_depois := v_depois || jsonb_build_object('prazo_aceite_s', v_novo.prazo_aceite_s);
  end if;
  if v_novo.prazo_comprovacao_s is distinct from v_ant.prazo_comprovacao_s then
    v_antes := v_antes || jsonb_build_object('prazo_comprovacao_s', v_ant.prazo_comprovacao_s);
    v_depois := v_depois || jsonb_build_object('prazo_comprovacao_s', v_novo.prazo_comprovacao_s);
  end if;
  if v_novo.max_ciclos is distinct from v_ant.max_ciclos then
    v_antes := v_antes || jsonb_build_object('max_ciclos', v_ant.max_ciclos);
    v_depois := v_depois || jsonb_build_object('max_ciclos', v_novo.max_ciclos);
  end if;
  if v_novo.pausa_ciclo_s is distinct from v_ant.pausa_ciclo_s then
    v_antes := v_antes || jsonb_build_object('pausa_ciclo_s', v_ant.pausa_ciclo_s);
    v_depois := v_depois || jsonb_build_object('pausa_ciclo_s', v_novo.pausa_ciclo_s);
  end if;
  if v_novo.retorno_mesmo_corretor_dias is distinct from v_ant.retorno_mesmo_corretor_dias then
    v_antes := v_antes || jsonb_build_object('retorno_mesmo_corretor_dias', v_ant.retorno_mesmo_corretor_dias);
    v_depois := v_depois || jsonb_build_object('retorno_mesmo_corretor_dias', v_novo.retorno_mesmo_corretor_dias);
  end if;
  if v_novo.horario_operacao is distinct from v_ant.horario_operacao then
    v_antes := v_antes || jsonb_build_object('horario_operacao', v_ant.horario_operacao);
    v_depois := v_depois || jsonb_build_object('horario_operacao', v_novo.horario_operacao);
  end if;
  if v_novo.gestores_whatsapp is distinct from v_ant.gestores_whatsapp then
    v_antes := v_antes || jsonb_build_object('gestores_whatsapp', cardinality(v_ant.gestores_whatsapp));
    v_depois := v_depois || jsonb_build_object('gestores_whatsapp', cardinality(v_novo.gestores_whatsapp));
  end if;

  if v_depois <> '{}'::jsonb then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (null, 'config_alterada', public.atend_ator_painel(), jsonb_build_object('antes', v_antes, 'depois', v_depois));
  end if;
end $$;

-- 5. Responder uma lacuna do conhecimento: resposta de 3 a 4000 caracteres, lacuna vira 'resolvida'; pode responder de novo.
create or replace function public.atend_lacuna_responder(p_lacuna bigint, p_resposta text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_resposta text := btrim(p_resposta);
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_lacuna_responder: acesso negado' using errcode = '42501';
  end if;
  if v_resposta is null or char_length(v_resposta) not between 3 and 4000 then
    raise exception 'atend_lacuna_responder: a resposta deve ter de 3 a 4000 caracteres' using errcode = '22023';
  end if;
  update public.atend_lacunas l
    set resposta = v_resposta, estado = 'resolvida', atualizado_em = now()
    where l.id = p_lacuna;
  if not found then
    raise exception 'atend_lacuna_responder: lacuna inexistente' using errcode = '22023';
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (null, 'lacuna_respondida', public.atend_ator_painel(), jsonb_build_object('lacuna_id', p_lacuna));
end $$;

-- 6. Atendimentos em andamento de um corretor (para a tela reatribuir antes de desativar). Qualquer env.
create or replace function public.atend_corretor_abertos(p_corretor uuid)
returns table(id uuid, status text, aceito_em timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.atend_is_gestor() then
    raise exception 'atend_corretor_abertos: acesso negado' using errcode = '42501';
  end if;
  return query
    select a.id, a.status, a.aceito_em
    from public.atend_atendimentos a
    where a.corretor_id = p_corretor and a.status not in ('concluido', 'encerrado_auto')
    order by a.aceito_em nulls last, a.id;
end $$;

revoke execute on function public.atend_ator_painel() from public, anon, authenticated;
revoke execute on function public.atend_corretor_salvar(jsonb) from public, anon;
revoke execute on function public.atend_corretores_reordenar(uuid[]) from public, anon;
revoke execute on function public.atend_config_ler() from public, anon;
revoke execute on function public.atend_config_salvar(jsonb) from public, anon;
revoke execute on function public.atend_lacuna_responder(bigint, text) from public, anon;
revoke execute on function public.atend_corretor_abertos(uuid) from public, anon;
grant execute on function public.atend_corretor_salvar(jsonb) to authenticated, service_role;
grant execute on function public.atend_corretores_reordenar(uuid[]) to authenticated, service_role;
grant execute on function public.atend_config_ler() to authenticated, service_role;
grant execute on function public.atend_config_salvar(jsonb) to authenticated, service_role;
grant execute on function public.atend_lacuna_responder(bigint, text) to authenticated, service_role;
grant execute on function public.atend_corretor_abertos(uuid) to authenticated, service_role;
