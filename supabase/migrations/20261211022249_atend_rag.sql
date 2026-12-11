-- IA de leads Fase 2a / Tarefa 3: base de conhecimento (RAG) com validade, busca com nota minima, lacunas e mascara de dados pessoais.
create extension if not exists vector with schema extensions;

-- ===== configuracao =====
alter table public.atend_config
  add column if not exists rag_k int not null default 4 check (rag_k > 0),
  add column if not exists rag_nota_min numeric not null default 0.30 check (rag_nota_min between 0 and 1),
  add column if not exists lacuna_mesma_min numeric not null default 0.85 check (lacuna_mesma_min between 0 and 1);

-- ===== tabelas =====
create table public.atend_conhecimento (
  id uuid primary key default gen_random_uuid(),
  titulo text not null unique,
  fonte text not null,
  responsavel text not null,
  valido_ate date not null,
  usar_quando text,
  nao_usar_para text,
  atualizado_em timestamptz not null default now()
);

create table public.atend_trechos (
  id bigserial primary key,
  conhecimento_id uuid not null references public.atend_conhecimento (id) on delete cascade,
  ordem int not null,
  conteudo text not null,
  embedding extensions.vector(1536) not null,
  tokens int
);
create index atend_trechos_conhecimento_idx on public.atend_trechos (conhecimento_id);
create index atend_trechos_embedding_idx on public.atend_trechos using hnsw (embedding extensions.vector_cosine_ops);

create table public.atend_lacunas (
  id bigserial primary key,
  pergunta text not null, -- ja mascarada, nunca com telefone ou e-mail
  embedding extensions.vector(1536) not null,
  primeiro_atendimento_id uuid references public.atend_atendimentos (id),
  ocorrencias int not null default 1,
  estado text not null default 'aberta' check (estado in ('aberta', 'resolvida')),
  resposta text,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index atend_lacunas_aberta_idx on public.atend_lacunas (estado);

-- RLS: gestor le, ninguem escreve direto (a escrita passa pelas funcoes security definer)
alter table public.atend_conhecimento enable row level security;
alter table public.atend_trechos enable row level security;
alter table public.atend_lacunas enable row level security;

create policy atend_conhecimento_gestor_select on public.atend_conhecimento for select
  using ((select public.atend_is_gestor()));
create policy atend_trechos_gestor_select on public.atend_trechos for select
  using ((select public.atend_is_gestor()));
create policy atend_lacunas_gestor_select on public.atend_lacunas for select
  using ((select public.atend_is_gestor()));

revoke all on public.atend_conhecimento, public.atend_trechos, public.atend_lacunas from public, anon, authenticated;
revoke all on sequence public.atend_trechos_id_seq, public.atend_lacunas_id_seq from public, anon, authenticated;
grant select on public.atend_conhecimento, public.atend_trechos, public.atend_lacunas to authenticated;
grant all on public.atend_conhecimento, public.atend_trechos, public.atend_lacunas to service_role;
grant usage, select on sequence public.atend_trechos_id_seq, public.atend_lacunas_id_seq to service_role;

-- ===== mascara de dados pessoais =====
-- 8 ou mais digitos (com espacos, pontos, hifens ou parenteses entre eles) viram [número]; e-mails viram [e-mail].
create or replace function public.atend_mascarar(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(
           regexp_replace(p, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[e-mail]', 'g'),
           '\+?\(?[0-9]([[:space:].()-]*[0-9]){7,}', '[número]', 'g');
$$;

-- mesma mascara em todo texto de um jsonb (chaves e numeros ficam como estao)
create or replace function public.atend_mascarar_jsonb(p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select case jsonb_typeof(p)
    when 'string' then to_jsonb(public.atend_mascarar(p #>> '{}'))
    when 'object' then (select coalesce(jsonb_object_agg(e.k, public.atend_mascarar_jsonb(e.v)), '{}'::jsonb) from jsonb_each(p) e(k, v))
    when 'array' then (select coalesce(jsonb_agg(public.atend_mascarar_jsonb(t.v) order by t.o), '[]'::jsonb)
                       from jsonb_array_elements(p) with ordinality t(v, o))
    else p end;
$$;

revoke execute on function public.atend_mascarar(text), public.atend_mascarar_jsonb(jsonb) from public, anon, authenticated;
grant execute on function public.atend_mascarar(text), public.atend_mascarar_jsonb(jsonb) to service_role;

-- ===== salvar conhecimento =====
create or replace function public.atend_conhecimento_salvar(p_doc jsonb, p_trechos jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_valido date := nullif(p_doc ->> 'valido_ate', '')::date;
  v_id uuid;
  v_t jsonb;
begin
  if v_valido is null or v_valido < (now() at time zone 'America/Sao_Paulo')::date then
    raise exception 'atend_conhecimento_salvar: valido_ate vazio ou no passado' using errcode = '22023';
  end if;
  if jsonb_typeof(p_trechos) is distinct from 'array' or jsonb_array_length(p_trechos) = 0 then
    raise exception 'atend_conhecimento_salvar: trechos vazios' using errcode = '22023';
  end if;
  for v_t in select x from jsonb_array_elements(p_trechos) x loop
    if coalesce(v_t ->> 'conteudo', '') = '' then
      raise exception 'atend_conhecimento_salvar: trecho sem conteudo' using errcode = '22023';
    end if;
    if v_t ->> 'conteudo' ~ 'R\$' or public.atend_mascarar(v_t ->> 'conteudo') <> (v_t ->> 'conteudo') then
      raise exception 'atend_conhecimento_salvar: conteudo com preco, telefone ou e-mail' using errcode = '22023';
    end if;
  end loop;

  insert into public.atend_conhecimento as c (titulo, fonte, responsavel, valido_ate, usar_quando, nao_usar_para, atualizado_em)
  values (p_doc ->> 'titulo', p_doc ->> 'fonte', p_doc ->> 'responsavel', v_valido,
          p_doc ->> 'usar_quando', p_doc ->> 'nao_usar_para', now())
  on conflict (titulo) do update set fonte = excluded.fonte, responsavel = excluded.responsavel, valido_ate = excluded.valido_ate,
    usar_quando = excluded.usar_quando, nao_usar_para = excluded.nao_usar_para, atualizado_em = now()
  returning c.id into v_id;

  delete from public.atend_trechos where conhecimento_id = v_id;
  insert into public.atend_trechos (conhecimento_id, ordem, conteudo, embedding, tokens)
  select v_id, (x ->> 'ordem')::int, x ->> 'conteudo', (x ->> 'embedding')::extensions.vector(1536), nullif(x ->> 'tokens', '')::int
    from jsonb_array_elements(p_trechos) x;
  return v_id;
end $$;

-- ===== buscar =====
create or replace function public.atend_buscar(p_embedding extensions.vector(1536)) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object('trecho_id', b.id, 'titulo', b.titulo, 'conteudo', b.conteudo,
                                        'nota', b.nota, 'valido_ate', b.valido_ate) order by b.nota desc, b.id)
      from (select t.id, c.titulo, t.conteudo, c.valido_ate,
                   round((1 - (t.embedding OPERATOR(extensions.<=>) p_embedding))::numeric, 4) as nota
              from public.atend_trechos t
              join public.atend_conhecimento c on c.id = t.conhecimento_id
             where c.valido_ate >= (now() at time zone 'America/Sao_Paulo')::date
             order by t.embedding OPERATOR(extensions.<=>) p_embedding
             limit v_cfg.rag_k) b
     where b.nota >= v_cfg.rag_nota_min), '[]'::jsonb);
end $$;

-- ===== registrar lacuna =====
create or replace function public.atend_lacuna_registrar(p_atendimento uuid, p_pergunta text, p_embedding extensions.vector(1536))
returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_id bigint;
begin
  select l.id into v_id from public.atend_lacunas l
   where l.estado = 'aberta'
     and 1 - (l.embedding OPERATOR(extensions.<=>) p_embedding) >= v_cfg.lacuna_mesma_min
   order by l.embedding OPERATOR(extensions.<=>) p_embedding
   limit 1;
  if v_id is not null then
    update public.atend_lacunas set ocorrencias = ocorrencias + 1, atualizado_em = now() where id = v_id;
  else
    insert into public.atend_lacunas (pergunta, embedding, primeiro_atendimento_id)
    values (public.atend_mascarar(p_pergunta), p_embedding, p_atendimento)
    returning id into v_id;
  end if;
  insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
  values (p_atendimento, 'lacuna', 'ia', jsonb_build_object('lacuna_id', v_id));
  return v_id;
end $$;

revoke execute on function public.atend_conhecimento_salvar(jsonb, jsonb), public.atend_buscar(extensions.vector),
  public.atend_lacuna_registrar(uuid, text, extensions.vector) from public, anon, authenticated;
grant execute on function public.atend_conhecimento_salvar(jsonb, jsonb), public.atend_buscar(extensions.vector),
  public.atend_lacuna_registrar(uuid, text, extensions.vector) to service_role, n8n_atend;

-- ===== contexto da IA: mascara telefone e e-mail (recriado do corpo vivo; so muda a mascara) =====
create or replace function public.atend_contexto(p_atendimento uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cfg public.atend_config := public.atend_cfg();
  v_at public.atend_atendimentos;
begin
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento;
  if not found then
    raise exception 'atend_contexto: atendimento inexistente' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'mensagens', coalesce((select jsonb_agg(jsonb_build_object('autor', u.autor, 'tipo', u.tipo,
                                                              'texto', left(public.atend_mascarar(u.texto), v_cfg.ia_max_chars))
                                            order by u.criado_em, u.id)
                           from (select m.autor, m.tipo, m.texto, m.criado_em, m.id from public.atend_mensagens m
                                 where m.atendimento_id = p_atendimento
                                 order by m.criado_em desc, m.id desc limit 20) u), '[]'::jsonb),
    'interesse', public.atend_mascarar_jsonb(v_at.interesse),
    'resumo_ia', public.atend_mascarar(v_at.resumo_ia),
    'status', v_at.status,
    'pediu_humano', v_at.pediu_humano,
    'corretor_primeiro_nome', (select nullif(split_part(btrim(c.nome), ' ', 1), '')
                               from public.atend_corretores c where c.id = v_at.corretor_id),
    'lead_primeiro_nome', (select nullif(split_part(btrim(coalesce(l.name, '')), ' ', 1), '')
                           from public.leads l where l.id = v_at.lead_id),
    'agora_local', to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
    'em_horario', public.atend_em_horario(v_cfg.horario_operacao, now()),
    'proxima_abertura', to_char(public.atend_proxima_abertura(now()) at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'));
end $$;
