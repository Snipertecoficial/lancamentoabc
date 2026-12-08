-- Correcao do F10 (20261208223302): no atend_saida_pegar, um convite_corretor com parametros nulo dava
-- "not (... and null ...)" = null e a linha nunca era pega. Linha sem convite_id e tratada como nao convite.
create or replace function public.atend_saida_pegar(p_limite int default 20) returns setof public.atend_saida
language sql security definer set search_path = ''
as $$
  with u as (
    update public.atend_saida s
      set estado = 'enviando', tentativas = s.tentativas + 1, enviado_em = now()
      where s.id = any (array(select p.id from public.atend_saida p
                              where p.estado = 'pendente' and p.tentativas < 3
                                and not (p.template = 'convite_corretor' and coalesce(p.parametros ? 'convite_id', false)
                                         and not exists (select 1 from public.atend_convites c
                                                         where c.atendimento_id = p.atendimento_id
                                                           and c.id::text = p.parametros ->> 'convite_id'
                                                           and c.respondido_em is null))
                              order by p.criado_em, p.id
                              limit p_limite
                              for update skip locked))
      returning s.*
  )
  select * from u order by u.criado_em, u.id;
$$;

revoke execute on function public.atend_saida_pegar(int) from public, anon, authenticated;
grant execute on function public.atend_saida_pegar(int) to service_role, n8n_atend;
