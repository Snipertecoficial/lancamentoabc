-- Distribuicao de leads / Tarefa 1: esquema, papeis e configuracao.
-- Somente objetos novos atend_*, mais profiles (check de role + corretor_id).

create table public.atend_corretores (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  whatsapp_e164 text not null unique,
  user_id uuid references auth.users (id),
  ativo boolean not null default true,
  ordem int not null default 0,
  disponibilidade jsonb,            -- {"seg":[["08:00","18:00"]],...}; nulo = sempre
  plantao boolean not null default false,
  criado_em timestamptz not null default now()
);
create index atend_corretores_user_id_idx on public.atend_corretores (user_id);

-- profiles: novos papeis + vinculo ao corretor
alter table public.profiles drop constraint profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'gestor', 'corretor'));
alter table public.profiles add column corretor_id uuid references public.atend_corretores (id);
create index profiles_corretor_id_idx on public.profiles (corretor_id);

create table public.atend_config (
  id boolean primary key default true check (id),
  prazo_aceite_s int not null default 30,
  prazo_comprovacao_s int not null default 60,
  varredura_s int not null default 5,
  pausa_ciclo_s int not null default 300,
  max_ciclos int not null default 3,
  alerta_repetido_s int not null default 900,
  silencio_lead_s int not null default 600,
  form_sem_resposta_s int not null default 900,
  retorno_mesmo_corretor_dias int not null default 30,
  fechamento_auto_dias int not null default 30,
  saida_parada_s int not null default 120,
  retencao_prints_dias int not null default 90,
  horario_operacao jsonb,           -- mesmo formato da disponibilidade; nulo = sempre
  gestores_whatsapp text[] not null default '{}'
);
insert into public.atend_config default values;

create table public.atend_roleta (
  id boolean primary key default true check (id),
  ultimo_corretor_id uuid references public.atend_corretores (id),
  atualizado_em timestamptz not null default now()
);
insert into public.atend_roleta default values;

create table public.atend_atendimentos (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid not null references public.leads (id),
  env text not null check (env in ('staging', 'production')),
  origem text not null check (origem in ('whatsapp', 'form', 'meta', 'google')),
  campanha text,
  utm jsonb,
  gclid text,
  codigo_site text,
  empreendimento text,
  interesse jsonb,                  -- imovel, regiao, dormitorios, faixa, objetivo
  resumo_ia text,
  pediu_humano boolean not null default false,
  status text not null default 'novo' check (status in
    ('novo','em_conversa','distribuindo','prioritario','aceito','comprovado','cliente_respondeu','concluido','encerrado_auto')),
  prioritario boolean not null default false,
  corretor_id uuid references public.atend_corretores (id),
  contato_anterior_corretor_id uuid references public.atend_corretores (id),
  ciclo int not null default 0,
  proximo_ciclo_em timestamptz,
  distribuir_em timestamptz,
  ultima_atividade_em timestamptz,
  ultimo_alerta_em timestamptz,
  entrada_em timestamptz not null default now(),
  distribuicao_iniciada_em timestamptz,
  aceito_em timestamptz,
  comprovado_em timestamptz,
  cliente_respondeu_em timestamptz,
  concluido_em timestamptz
);
create unique index atend_atendimentos_lead_aberto_uq on public.atend_atendimentos (lead_id)
  where status not in ('concluido', 'encerrado_auto');
create index atend_atendimentos_corretor_idx on public.atend_atendimentos (corretor_id);
create index atend_atendimentos_status_idx on public.atend_atendimentos (status);

create table public.atend_convites (
  id uuid primary key default gen_random_uuid(),
  atendimento_id uuid not null references public.atend_atendimentos (id),
  corretor_id uuid not null references public.atend_corretores (id),
  ciclo int not null default 1,
  enviado_em timestamptz not null default now(),
  vence_em timestamptz not null,
  respondido_em timestamptz,
  resultado text check (resultado in ('aceitou', 'recusou', 'expirou')),
  wa_message_id text
);
create unique index atend_convites_aberto_uq on public.atend_convites (atendimento_id)
  where respondido_em is null;
create index atend_convites_corretor_idx on public.atend_convites (corretor_id);
create index atend_convites_atendimento_idx on public.atend_convites (atendimento_id);

create table public.atend_comprovacoes (
  id uuid primary key default gen_random_uuid(),
  atendimento_id uuid not null references public.atend_atendimentos (id),
  corretor_id uuid not null references public.atend_corretores (id),
  pedida_em timestamptz not null default now(),
  vence_em timestamptz not null,
  recebida_em timestamptz,
  storage_path text,
  descricao_ia jsonb,
  resultado_auto text check (resultado_auto in ('valido', 'duvidoso', 'invalido')),
  decisao text check (decisao in ('aprovada', 'rejeitada')),
  decidido_por uuid references auth.users (id),
  decidido_em timestamptz
);
create index atend_comprovacoes_atendimento_idx on public.atend_comprovacoes (atendimento_id);
create index atend_comprovacoes_corretor_idx on public.atend_comprovacoes (corretor_id);

create table public.atend_ocorrencias (
  id uuid primary key default gen_random_uuid(),
  atendimento_id uuid not null references public.atend_atendimentos (id),
  corretor_id uuid not null references public.atend_corretores (id),
  tipo text not null check (tipo in
    ('nao_aceitou', 'recusou', 'nao_confirmou', 'comprovacao_invalida', 'falha_atendimento')),
  ocorrida_em timestamptz not null default now(),
  prazo_s int,
  tempo_resposta_s int,
  comprovacao_id uuid references public.atend_comprovacoes (id),
  status text not null default 'registrada' check (status in
    ('registrada', 'pendente_revisao', 'confirmada', 'descartada')),
  revisor_id uuid references auth.users (id),
  revisado_em timestamptz,
  observacao text,
  fila_prioritaria boolean not null default false
);
create index atend_ocorrencias_atendimento_idx on public.atend_ocorrencias (atendimento_id);
create index atend_ocorrencias_corretor_idx on public.atend_ocorrencias (corretor_id);

create table public.atend_mensagens (
  id bigserial primary key,
  atendimento_id uuid not null references public.atend_atendimentos (id),
  direcao text not null check (direcao in ('entrada', 'saida')),
  autor text not null check (autor in ('lead', 'ia', 'corretor', 'sistema', 'gestor')),
  tipo text not null default 'texto',
  texto text,
  midia jsonb,
  wa_message_id text,
  criado_em timestamptz not null default now()
);
create unique index atend_mensagens_wa_uq on public.atend_mensagens (wa_message_id)
  where wa_message_id is not null;
create index atend_mensagens_atendimento_idx on public.atend_mensagens (atendimento_id);

create table public.atend_saida (
  id bigserial primary key,
  atendimento_id uuid references public.atend_atendimentos (id),
  destino text not null,
  template text,
  texto text,
  parametros jsonb,
  estado text not null default 'pendente' check (estado in ('pendente', 'enviando', 'enviada', 'falhou')),
  tentativas int not null default 0,
  erro text,
  criado_em timestamptz not null default now(),
  enviado_em timestamptz
);
create index atend_saida_estado_idx on public.atend_saida (estado, criado_em);
create index atend_saida_atendimento_idx on public.atend_saida (atendimento_id);

create table public.atend_eventos (
  id bigserial primary key,
  atendimento_id uuid references public.atend_atendimentos (id),
  tipo text not null,
  ator text,
  dados jsonb,
  criado_em timestamptz not null default now()
);
create index atend_eventos_atendimento_idx on public.atend_eventos (atendimento_id, criado_em);

-- Funcoes de apoio (usadas pelas politicas de RLS)
create function public.atend_is_gestor() returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid()) and p.role in ('admin', 'gestor')
  );
$$;

create function public.atend_meu_corretor() returns uuid
language sql stable security definer set search_path = ''
as $$
  select p.corretor_id from public.profiles p
  where p.user_id = (select auth.uid()) and p.role = 'corretor';
$$;

create function public.atend_cfg() returns public.atend_config
language sql stable security definer set search_path = ''
as $$
  select c from public.atend_config c limit 1;
$$;

revoke all on function public.atend_is_gestor() from public, anon;
revoke all on function public.atend_meu_corretor() from public, anon;
revoke all on function public.atend_cfg() from public, anon;
grant execute on function public.atend_is_gestor() to authenticated, service_role;
grant execute on function public.atend_meu_corretor() to authenticated, service_role;
grant execute on function public.atend_cfg() to authenticated, service_role;

-- RLS: so select para authenticated; nenhuma politica de escrita; nada para anon.
do $$
declare t text;
begin
  foreach t in array array['atend_corretores','atend_config','atend_roleta','atend_atendimentos','atend_convites',
                           'atend_comprovacoes','atend_ocorrencias','atend_mensagens','atend_saida','atend_eventos']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('create policy %I on public.%I for select to authenticated using ((select public.atend_is_gestor()))',
      t || '_gestor_select', t);
  end loop;
end $$;
revoke all on sequence public.atend_mensagens_id_seq, public.atend_saida_id_seq, public.atend_eventos_id_seq from anon, authenticated;
grant all on sequence public.atend_mensagens_id_seq, public.atend_saida_id_seq, public.atend_eventos_id_seq to service_role;

-- Politicas do corretor (atend_config, atend_roleta, atend_saida: so gestor)
create policy atend_corretores_proprio_select on public.atend_corretores for select to authenticated
  using (id = (select public.atend_meu_corretor()));

create policy atend_atendimentos_corretor_select on public.atend_atendimentos for select to authenticated
  using (
    corretor_id = (select public.atend_meu_corretor())
    or exists (select 1 from public.atend_convites c
               where c.atendimento_id = atend_atendimentos.id and c.corretor_id = (select public.atend_meu_corretor()))
  );

create policy atend_convites_corretor_select on public.atend_convites for select to authenticated
  using (corretor_id = (select public.atend_meu_corretor()));
create policy atend_comprovacoes_corretor_select on public.atend_comprovacoes for select to authenticated
  using (corretor_id = (select public.atend_meu_corretor()));
create policy atend_ocorrencias_corretor_select on public.atend_ocorrencias for select to authenticated
  using (corretor_id = (select public.atend_meu_corretor()));

create policy atend_mensagens_corretor_select on public.atend_mensagens for select to authenticated
  using (exists (select 1 from public.atend_atendimentos a where a.id = atend_mensagens.atendimento_id));

-- Eventos: o corretor so ve a linha do tempo dos atendimentos de que e dono.
create policy atend_eventos_corretor_select on public.atend_eventos for select to authenticated
  using (exists (select 1 from public.atend_atendimentos a
                 where a.id = atend_eventos.atendimento_id and a.corretor_id = (select public.atend_meu_corretor())));
