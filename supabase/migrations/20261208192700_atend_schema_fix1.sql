-- Distribuicao de leads / Tarefa 1, correcao 1: isolamento por papel, indices de FK e CHECKs da config.

-- 1. atend_cfg() so para quem roda como dono (funcoes security definer internas) e service_role.
revoke execute on function public.atend_cfg() from authenticated;

-- 2. Corretor so enxerga atendimento em que e dono ou tem convite ABERTO.
drop policy atend_atendimentos_corretor_select on public.atend_atendimentos;
create policy atend_atendimentos_corretor_select on public.atend_atendimentos for select to authenticated
  using (
    corretor_id = (select public.atend_meu_corretor())
    or exists (select 1 from public.atend_convites c
               where c.atendimento_id = atend_atendimentos.id
                 and c.corretor_id = (select public.atend_meu_corretor())
                 and c.respondido_em is null)
  );

-- Mensagens (dados do lead) so para o dono do atendimento, nunca por convite.
drop policy atend_mensagens_corretor_select on public.atend_mensagens;
create policy atend_mensagens_corretor_select on public.atend_mensagens for select to authenticated
  using (exists (select 1 from public.atend_atendimentos a
                 where a.id = atend_mensagens.atendimento_id
                   and a.corretor_id = (select public.atend_meu_corretor())));

-- 3. Indices nas FKs que ficaram sem indice.
create index atend_atendimentos_lead_idx on public.atend_atendimentos (lead_id);
create index atend_atendimentos_contato_anterior_idx on public.atend_atendimentos (contato_anterior_corretor_id);
create index atend_ocorrencias_comprovacao_idx on public.atend_ocorrencias (comprovacao_id);
create index atend_roleta_ultimo_corretor_idx on public.atend_roleta (ultimo_corretor_id);

-- 4. Prazos, minutos e dias da config devem ser positivos.
alter table public.atend_config
  add constraint atend_config_prazo_aceite_s_check check (prazo_aceite_s > 0),
  add constraint atend_config_prazo_comprovacao_s_check check (prazo_comprovacao_s > 0),
  add constraint atend_config_varredura_s_check check (varredura_s > 0),
  add constraint atend_config_pausa_ciclo_s_check check (pausa_ciclo_s > 0),
  add constraint atend_config_max_ciclos_check check (max_ciclos > 0),
  add constraint atend_config_alerta_repetido_s_check check (alerta_repetido_s > 0),
  add constraint atend_config_silencio_lead_s_check check (silencio_lead_s > 0),
  add constraint atend_config_form_sem_resposta_s_check check (form_sem_resposta_s > 0),
  add constraint atend_config_retorno_mesmo_corretor_dias_check check (retorno_mesmo_corretor_dias > 0),
  add constraint atend_config_fechamento_auto_dias_check check (fechamento_auto_dias > 0),
  add constraint atend_config_saida_parada_s_check check (saida_parada_s > 0),
  add constraint atend_config_retencao_prints_dias_check check (retencao_prints_dias > 0);
