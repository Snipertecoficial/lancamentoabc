-- Tarefa 8, avisos do get_advisors sobre objetos atend_ (sem mudar o comportamento):
-- 1) indices nas duas chaves estrangeiras sem indice
create index atend_comprovacoes_decidido_por_idx on public.atend_comprovacoes (decidido_por);
create index atend_ocorrencias_revisor_idx on public.atend_ocorrencias (revisor_id);

-- 2) uma unica politica de select por tabela (gestor OU dono da linha), no lugar de duas permissivas
drop policy atend_atendimentos_gestor_select on public.atend_atendimentos;
drop policy atend_atendimentos_corretor_select on public.atend_atendimentos;
create policy atend_atendimentos_select on public.atend_atendimentos for select to authenticated
  using ((select public.atend_is_gestor())
    or corretor_id = (select public.atend_meu_corretor())
    or exists (select 1 from public.atend_convites c
               where c.atendimento_id = atend_atendimentos.id
                 and c.corretor_id = (select public.atend_meu_corretor()) and c.respondido_em is null));

drop policy atend_comprovacoes_gestor_select on public.atend_comprovacoes;
drop policy atend_comprovacoes_corretor_select on public.atend_comprovacoes;
create policy atend_comprovacoes_select on public.atend_comprovacoes for select to authenticated
  using ((select public.atend_is_gestor()) or corretor_id = (select public.atend_meu_corretor()));

drop policy atend_convites_gestor_select on public.atend_convites;
drop policy atend_convites_corretor_select on public.atend_convites;
create policy atend_convites_select on public.atend_convites for select to authenticated
  using ((select public.atend_is_gestor()) or corretor_id = (select public.atend_meu_corretor()));

drop policy atend_corretores_gestor_select on public.atend_corretores;
drop policy atend_corretores_proprio_select on public.atend_corretores;
create policy atend_corretores_select on public.atend_corretores for select to authenticated
  using ((select public.atend_is_gestor()) or id = (select public.atend_meu_corretor()));

drop policy atend_eventos_gestor_select on public.atend_eventos;
drop policy atend_eventos_corretor_select on public.atend_eventos;
create policy atend_eventos_select on public.atend_eventos for select to authenticated
  using ((select public.atend_is_gestor())
    or exists (select 1 from public.atend_atendimentos a
               where a.id = atend_eventos.atendimento_id and a.corretor_id = (select public.atend_meu_corretor())));

drop policy atend_mensagens_gestor_select on public.atend_mensagens;
drop policy atend_mensagens_corretor_select on public.atend_mensagens;
create policy atend_mensagens_select on public.atend_mensagens for select to authenticated
  using ((select public.atend_is_gestor())
    or exists (select 1 from public.atend_atendimentos a
               where a.id = atend_mensagens.atendimento_id and a.corretor_id = (select public.atend_meu_corretor())));

drop policy atend_ocorrencias_gestor_select on public.atend_ocorrencias;
drop policy atend_ocorrencias_corretor_select on public.atend_ocorrencias;
create policy atend_ocorrencias_select on public.atend_ocorrencias for select to authenticated
  using ((select public.atend_is_gestor()) or corretor_id = (select public.atend_meu_corretor()));
