-- IA de leads Fase 3 / Tarefa 1: papel de quem entrou no painel e ligacao de contas de gestor e corretor.
-- Somente objetos novos atend_*. O e-mail nunca vai para atend_eventos.

-- 1. Papel de quem esta logado: 'admin' | 'gestor' | 'corretor' | null.
--    Corretor so conta se tiver corretor_id e estiver ativo; inativo ainda entra enquanto tiver atendimento em andamento.
create or replace function public.atend_painel_papel() returns text
language sql stable security definer set search_path = ''
as $$
  select case
    when p.role in ('admin', 'gestor') then p.role
    when p.role = 'corretor' and c.id is not null
         and (c.ativo or exists (select 1 from public.atend_atendimentos a
                                 where a.corretor_id = c.id and a.status not in ('concluido', 'encerrado_auto')))
      then 'corretor'
    else null
  end
  from public.profiles p
  left join public.atend_corretores c on c.id = p.corretor_id
  where p.user_id = (select auth.uid());
$$;

-- 2. Vincula (ou re-vincula) uma conta ja criada no Auth como gestor ou corretor. So admin.
create or replace function public.atend_vincular_conta(p_email text, p_papel text, p_corretor uuid default null)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_user uuid;
  v_dono uuid;
  v_role text;
begin
  if not (select public.is_admin()) then
    raise exception 'Somente o admin liga contas' using errcode = '42501';
  end if;
  if p_papel is null or p_papel not in ('gestor', 'corretor') then
    raise exception 'Papel invalido' using errcode = '22023';
  end if;
  if p_papel = 'corretor' and p_corretor is null then
    raise exception 'Corretor exige o cadastro do corretor' using errcode = '22023';
  end if;
  if p_papel = 'gestor' and p_corretor is not null then
    raise exception 'Gestor nao leva cadastro de corretor' using errcode = '22023';
  end if;

  select u.id into v_user from auth.users u where lower(u.email) = lower(btrim(p_email)) limit 1;
  if v_user is null then
    raise exception 'Conta nao encontrada: crie a conta no Supabase Auth primeiro' using errcode = '22023';
  end if;

  select p.role into v_role from public.profiles p where p.user_id = v_user;
  if v_role = 'admin' then
    raise exception 'Esta conta ja e admin' using errcode = '22023';
  end if;

  if p_papel = 'corretor' then
    select c.user_id into v_dono from public.atend_corretores c where c.id = p_corretor for update;
    if not found then
      raise exception 'Corretor nao encontrado' using errcode = '22023';
    end if;
    if v_dono is not null and v_dono <> v_user then
      raise exception 'Este corretor ja esta ligado a outra conta' using errcode = '22023';
    end if;
  end if;

  update public.atend_corretores set user_id = null where user_id = v_user;
  insert into public.profiles (user_id, role, corretor_id)
    values (v_user, p_papel, p_corretor)
    on conflict (user_id) do update set role = excluded.role, corretor_id = excluded.corretor_id;
  if p_papel = 'corretor' then
    update public.atend_corretores set user_id = v_user where id = p_corretor;
  end if;

  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (null, 'conta_vinculada', 'admin', jsonb_build_object('papel', p_papel, 'corretor_id', p_corretor));
  return v_user;
end $$;

-- 3. Desliga a conta: apaga o perfil e solta o corretor. Nunca mexe em admin. So admin.
create or replace function public.atend_desvincular_conta(p_user uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_role text;
  v_corretor uuid;
begin
  if not (select public.is_admin()) then
    raise exception 'Somente o admin desliga contas' using errcode = '42501';
  end if;
  select p.role, p.corretor_id into v_role, v_corretor from public.profiles p where p.user_id = p_user;
  if not found then
    raise exception 'Conta sem acesso ao painel' using errcode = '22023';
  end if;
  if v_role = 'admin' then
    raise exception 'Conta admin nao pode ser desligada aqui' using errcode = '22023';
  end if;

  delete from public.profiles where user_id = p_user;
  update public.atend_corretores set user_id = null where user_id = p_user;

  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
    values (null, 'conta_desvinculada', 'admin', jsonb_build_object('papel', v_role, 'corretor_id', v_corretor));
end $$;

-- 4. Lista as contas de gestor e corretor para a tela do admin. So admin.
create or replace function public.atend_contas_painel()
returns table(user_id uuid, email text, papel text, corretor_id uuid, corretor_nome text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (select public.is_admin()) then
    raise exception 'Somente o admin lista as contas' using errcode = '42501';
  end if;
  return query
    select p.user_id, u.email::text, p.role, p.corretor_id, c.nome
    from public.profiles p
    join auth.users u on u.id = p.user_id
    left join public.atend_corretores c on c.id = p.corretor_id
    where p.role in ('gestor', 'corretor')
    order by p.role, u.email;
end $$;

revoke execute on function public.atend_painel_papel() from public, anon;
revoke execute on function public.atend_vincular_conta(text, text, uuid) from public, anon;
revoke execute on function public.atend_desvincular_conta(uuid) from public, anon;
revoke execute on function public.atend_contas_painel() from public, anon;
grant execute on function public.atend_painel_papel() to authenticated, service_role;
grant execute on function public.atend_vincular_conta(text, text, uuid) to authenticated, service_role;
grant execute on function public.atend_desvincular_conta(uuid) to authenticated, service_role;
grant execute on function public.atend_contas_painel() to authenticated, service_role;
