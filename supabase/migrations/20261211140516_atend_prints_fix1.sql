-- IA de leads Fase 2a / Tarefa 4, correção 1: a retenção também cobre upload órfão.
-- Um print enviado pela Edge Function mas nunca registrado em atend_comprovacoes (o n8n falhou entre o upload
-- e o atend_registrar_comprovacao) ficava no bucket para sempre. Agora entra na lista de vencidos quando o
-- objeto tem mais de retencao_prints_dias e nenhuma comprovação aponta para ele.
-- Mesma forma de saída (array jsonb de caminhos, mais antigos primeiro) e mesmo limite total.
-- atend_prints_marcar_apagados não muda: caminho órfão simplesmente não casa com nenhuma linha.
create or replace function public.atend_prints_vencidos(p_limite int)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_dias int := (public.atend_cfg()).retencao_prints_dias;
begin
  return coalesce((
    select jsonb_agg(x.caminho order by x.quando)
    from (
      select v.caminho, v.quando
      from (
        -- comprovações vencidas ainda não apagadas
        select c.storage_path as caminho, c.recebida_em as quando
        from public.atend_comprovacoes c
        where c.storage_path is not null
          and c.arquivo_apagado_em is null
          and c.recebida_em < now() - make_interval(days => v_dias)
        union all
        -- uploads órfãos: objeto antigo no bucket sem nenhuma comprovação com esse caminho
        select o.name, o.created_at
        from storage.objects o
        where o.bucket_id = 'atend-comprovacoes'
          and o.created_at < now() - make_interval(days => v_dias)
          and not exists (select 1 from public.atend_comprovacoes c where c.storage_path = o.name)
      ) v
      order by v.quando
      limit greatest(coalesce(p_limite, 0), 0)
    ) x), '[]'::jsonb);
end $$;

revoke execute on function public.atend_prints_vencidos(int) from public, anon, authenticated;
grant execute on function public.atend_prints_vencidos(int) to service_role;
