-- IA de leads Fase 2a / Tarefa 5: vigia a cada minuto, auditoria sem dono por funcao e mascaramento como definer.

-- ===================================================================================================================
-- 1. atend_auditoria_linhas(): mesmo predicado e mesmas colunas da view atend_auditoria_sem_dono (sem nome nem
--    telefone), sem a clausula do gestor. Ruling D: JWT de quem nao e gestor (authenticated de corretor ou sem perfil)
--    recebe conjunto vazio; gestor, service_role e sessao sem JWT (pg_cron / postgres) recebem tudo.
-- ===================================================================================================================
create or replace function public.atend_auditoria_linhas()
returns table(atendimento_id uuid, status text, desde timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_papel text := auth.jwt() ->> 'role';
begin
  if v_papel is not null and v_papel <> 'service_role' and not public.atend_is_gestor() then
    return;
  end if;
  return query
  select a.id, a.status, d.desde
  from public.atend_atendimentos a
  cross join lateral (
    select case when a.status in ('novo', 'em_conversa') then coalesce(a.ultima_atividade_em, a.entrada_em)
      else coalesce(
        (select max(e.criado_em) from public.atend_eventos e
          where e.atendimento_id = a.id and e.tipo = 'status_alterado' and e.dados ->> 'para' = a.status),
        a.distribuicao_iniciada_em, a.entrada_em) end as desde
  ) d
  where (a.status in ('distribuindo', 'prioritario')
         and d.desde < now() - interval '10 minutes'
         and not exists (
           select 1 from public.atend_saida s
           where s.atendimento_id = a.id and s.template = 'alerta_gestor' and s.criado_em >= d.desde))
     or (a.status in ('novo', 'em_conversa') and d.desde < now() - interval '30 minutes');
end $$;

revoke execute on function public.atend_auditoria_linhas() from public, anon, authenticated;
grant execute on function public.atend_auditoria_linhas() to authenticated, service_role;

-- a view continua so do gestor, security_invoker, com as mesmas colunas (atendimento_id, status, desde) e permissoes
create or replace view public.atend_auditoria_sem_dono with (security_invoker = true) as
select * from public.atend_auditoria_linhas() where (select public.atend_is_gestor());

-- ===================================================================================================================
-- 2. atend_vigia(): sinais {sem_dono, saida_parada, erros_15min, aviso_falhou_15min}. Para cada sinal acima de zero,
--    um alerta_gestor tipo 'vigia_<sinal>' por gestor, no maximo um a cada alerta_repetido_s. Ruling E: saida_parada
--    so alerta se nao houver alerta_gestor tipo 'saida_parada' dentro de alerta_repetido_s. Evento 'vigia' (sem
--    atendimento, so as contagens) apenas na transicao: algum sinal passa de 0 para mais de 0, ou volta a 0. O estado
--    anterior e o dados do ultimo evento 'vigia' (nenhum evento = tudo 0). Fora isso, so leitura.
-- ===================================================================================================================
create or replace function public.atend_vigia()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_janela interval := make_interval(secs => v_cfg.alerta_repetido_s);
  v_sinais text[] := array['sem_dono', 'saida_parada', 'erros_15min', 'aviso_falhou_15min'];
  v_r jsonb;
  v_ant jsonb;
  v_sinal text;
  v_n int;
  v_gestor text;
  v_mudou boolean := false;
begin
  -- serializa vigias simultaneos (cron e chamada manual): sem alerta nem evento duplicado
  perform pg_advisory_xact_lock(hashtext('atend_vigia'));

  v_r := jsonb_build_object(
    'sem_dono', (select count(*) from public.atend_auditoria_linhas()),
    'saida_parada', (select count(*) from public.atend_saida s
                     where s.estado in ('pendente', 'enviando')
                       and s.criado_em < now() - make_interval(secs => v_cfg.saida_parada_s)),
    'erros_15min', (select count(*) from public.atend_eventos e
                    where e.tipo = 'erro_varredura' and e.criado_em > now() - interval '15 minutes'),
    'aviso_falhou_15min', (select count(*) from public.atend_eventos e
                           where e.tipo = 'aviso_n8n_falhou' and e.criado_em > now() - interval '15 minutes'));

  foreach v_sinal in array v_sinais loop
    v_n := (v_r ->> v_sinal)::int;
    continue when v_n = 0;
    continue when exists (select 1 from public.atend_saida s
                          where s.template = 'alerta_gestor' and s.parametros ->> 'tipo' = 'vigia_' || v_sinal
                            and s.criado_em > now() - v_janela);
    continue when v_sinal = 'saida_parada'
              and exists (select 1 from public.atend_saida s
                          where s.template = 'alerta_gestor' and s.parametros ->> 'tipo' = 'saida_parada'
                            and s.criado_em > now() - v_janela);
    foreach v_gestor in array v_cfg.gestores_whatsapp loop
      insert into public.atend_saida (destino, template, parametros)
        values (v_gestor, 'alerta_gestor', jsonb_build_object('tipo', 'vigia_' || v_sinal, 'quantidade', v_n));
    end loop;
  end loop;

  select e.dados into v_ant from public.atend_eventos e
    where e.tipo = 'vigia' order by e.criado_em desc, e.id desc limit 1;
  foreach v_sinal in array v_sinais loop
    if (coalesce((v_ant ->> v_sinal)::int, 0) > 0) <> ((v_r ->> v_sinal)::int > 0) then
      v_mudou := true;
    end if;
  end loop;
  if v_mudou then
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados) values (null, 'vigia', 'sistema', v_r);
  end if;

  return v_r;
end $$;

revoke execute on function public.atend_vigia() from public, anon, authenticated;
grant execute on function public.atend_vigia() to service_role;

-- job a cada minuto (idempotente)
do $$
begin
  if exists (select 1 from cron.job where jobname = 'atend-vigia') then
    perform cron.unschedule('atend-vigia');
  end if;
  perform cron.schedule('atend-vigia', '* * * * *', 'select public.atend_vigia()');
end $$;

-- ===================================================================================================================
-- 3. atend_mascarar e atend_mascarar_jsonb: mesmos corpos, agora security definer com search_path vazio (Global
--    Constraints; teste 15). Permissoes conferidas ao vivo antes: so postgres e service_role.
-- ===================================================================================================================
create or replace function public.atend_mascarar(p text)
returns text
language sql
immutable
security definer
set search_path = ''
as $$
  select regexp_replace(
           regexp_replace(p, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[e-mail]', 'g'),
           '\+?\(?[0-9]([[:space:].()-]*[0-9]){7,}', '[número]', 'g');
$$;

create or replace function public.atend_mascarar_jsonb(p jsonb)
returns jsonb
language sql
immutable
security definer
set search_path = ''
as $$
  select case jsonb_typeof(p)
    when 'string' then to_jsonb(public.atend_mascarar(p #>> '{}'))
    when 'object' then (select coalesce(jsonb_object_agg(e.k, public.atend_mascarar_jsonb(e.v)), '{}'::jsonb) from jsonb_each(p) e(k, v))
    when 'array' then (select coalesce(jsonb_agg(public.atend_mascarar_jsonb(t.v) order by t.o), '[]'::jsonb)
                       from jsonb_array_elements(p) with ordinality t(v, o))
    else p end;
$$;

revoke execute on function public.atend_mascarar(text) from public, anon, authenticated;
revoke execute on function public.atend_mascarar_jsonb(jsonb) from public, anon, authenticated;
grant execute on function public.atend_mascarar(text) to service_role;
grant execute on function public.atend_mascarar_jsonb(jsonb) to service_role;
