-- Dados de demonstração do painel de atendimento. SÓ para o Supabase LOCAL (Docker).
-- Carregado por scripts/painel-demo-local.ps1, que recusa rodar fora de 127.0.0.1/localhost.
-- A senha dos 3 usuários chega pela variável do psql :'senha' (nada de senha neste arquivo).
-- Reexecutável: apaga a demonstração anterior antes de inserir.
-- Rode DEPOIS da bateria de testes: os testes 13, 17 e 20 supõem o banco sem atendimentos.

\set ON_ERROR_STOP on
\if :{?senha}
\else
  \echo 'Falta -v senha=... (o script PowerShell passa)'
  \quit 3
\endif

begin;

-- ===== 0. limpeza da demonstração anterior =====
create temp table d_cor on commit drop as
  select c.id from public.atend_corretores c where c.whatsapp_e164 like '+5511980000%';
create temp table d_ids on commit drop as
  select a.id from public.atend_atendimentos a
  where a.lead_id in (select l.id from public.leads l where l.phone_e164 like '+5511990000%')
     or a.corretor_id in (select id from d_cor)
     or a.contato_anterior_corretor_id in (select id from d_cor);

-- FKs para atend_atendimentos / atend_corretores / atend_comprovacoes: saída, roleta, eventos, mensagens,
-- ocorrências, comprovações, convites e lacunas (inclusive linhas criadas depois, ao usar o painel na demo)
update public.atend_roleta set ultimo_corretor_id = null where ultimo_corretor_id in (select id from d_cor);
delete from public.atend_saida where atendimento_id in (select id from d_ids);
delete from public.atend_eventos where atendimento_id in (select id from d_ids) or dados->>'demo' = 'true';
delete from public.atend_mensagens where atendimento_id in (select id from d_ids);
delete from public.atend_ocorrencias where atendimento_id in (select id from d_ids) or corretor_id in (select id from d_cor);
delete from public.atend_comprovacoes where atendimento_id in (select id from d_ids) or corretor_id in (select id from d_cor);
delete from public.atend_convites where atendimento_id in (select id from d_ids) or corretor_id in (select id from d_cor);
delete from public.atend_lacunas where primeiro_atendimento_id in (select id from d_ids) or pergunta like '[demo]%';
delete from public.atend_atendimentos where id in (select id from d_ids);
delete from public.leads where phone_e164 like '+5511990000%';
delete from public.atend_conhecimento where titulo like '[demo]%';
delete from public.profiles where user_id in (select id from auth.users where email like '%@demo.local');
update public.atend_corretores set user_id = null where user_id in (select id from auth.users where email like '%@demo.local');
delete from public.atend_corretores where id in (select id from d_cor);
delete from auth.identities where user_id in (select id from auth.users where email like '%@demo.local');
delete from auth.users where email like '%@demo.local';

-- ===== 1. usuários (login por senha no GoTrue local) =====
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change, email_change_token_new, email_change_token_current,
  phone_change, phone_change_token, reauthentication_token)
select '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email,
  extensions.crypt(:'senha', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now(),
  '', '', '', '', '', '', '', ''
from (values
  ('00000005-0000-4000-8000-000000000001'::uuid, 'admin@demo.local'),
  ('00000005-0000-4000-8000-000000000002'::uuid, 'gestor@demo.local'),
  ('00000005-0000-4000-8000-000000000003'::uuid, 'corretor@demo.local')
) as u(id, email);

insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), u.id, u.id::text, 'email',
  jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true, 'phone_verified', false),
  now(), now(), now()
from auth.users u where u.email like '%@demo.local';

-- ===== 2. corretores (4) e perfis =====
insert into public.atend_corretores (id, nome, whatsapp_e164, user_id, ativo, ordem, plantao) values
  ('00000003-0000-4000-8000-000000000001', 'Carlos Demo',     '+5511980000001', '00000005-0000-4000-8000-000000000003', true, 1, true),
  ('00000003-0000-4000-8000-000000000002', 'Fernanda Demo',   '+5511980000002', null, true, 2, false),
  ('00000003-0000-4000-8000-000000000003', 'Rafael Demo',     '+5511980000003', null, true, 3, false),
  ('00000003-0000-4000-8000-000000000004', 'Juliana Demo',    '+5511980000004', null, false, 4, false);

insert into public.profiles (user_id, role, corretor_id) values
  ('00000005-0000-4000-8000-000000000001', 'admin', null),
  ('00000005-0000-4000-8000-000000000002', 'gestor', null),
  ('00000005-0000-4000-8000-000000000003', 'corretor', '00000003-0000-4000-8000-000000000001');

-- ===== 3. leads e atendimentos (15, todos os status) =====
create temp table d_spec on commit drop as
select * from (values
  -- n, nome, status, corretor, origem, ciclo, prioritario, pediu_humano, minutos atrás (entrada)
  (1,  'Ana Paula Souza',  'novo',              0, 'form',     0, false, false, 3),
  (2,  'Bruno Martins',    'em_conversa',       0, 'whatsapp', 0, false, false, 12),
  (3,  'Maria Aparecida Fernandes de Albuquerque Montenegro Vasconcelos Figueiredo Neto', 'em_conversa', 0, 'meta', 0, false, true, 25),
  (4,  'Carla Dias',       'distribuindo',      0, 'google',   1, false, false, 8),
  (5,  'Diego Ferreira',   'distribuindo',      0, 'whatsapp', 2, false, false, 20),
  (6,  'Elaine Costa',     'prioritario',       2, 'form',     3, true,  false, 70),
  (7,  'Fabio Gomes',      'aceito',            1, 'whatsapp', 1, false, false, 35),
  (8,  'Gabriela Lima',    'aceito',            2, 'meta',     1, false, false, 90),
  (9,  'Henrique Alves',   'comprovado',        1, 'google',   1, false, false, 180),
  (10, 'Isabela Rocha',    'comprovado',        3, 'whatsapp', 1, false, false, 240),
  (11, 'Joao Pedro Nunes', 'comprovado',        4, 'form',     1, false, false, 300),
  (12, 'Karen Teixeira',   'cliente_respondeu', 1, 'whatsapp', 1, false, false, 600),
  (13, 'Lucas Barbosa',    'cliente_respondeu', 2, 'meta',     1, false, false, 900),
  (14, 'Marina Cardoso',   'concluido',         1, 'form',     1, false, false, 2880),
  (15, 'Nelson Prado',     'encerrado_auto',    3, 'google',   3, false, false, 4320)
) as t(n, nome, status, corr, origem, ciclo, prio, humano, min_atras);

insert into public.leads (id, env, phone_e164, phone_raw, name, email)
select ('00000001-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid, 'production',
  '+55119900000' || lpad(n::text, 2, '0'), '(11) 99000-00' || lpad(n::text, 2, '0'),
  nome, 'cliente' || n || '@demo.local'
from d_spec;

insert into public.atend_atendimentos (id, lead_id, env, origem, campanha, empreendimento, interesse, resumo_ia,
  pediu_humano, status, prioritario, corretor_id, ciclo, entrada_em, distribuicao_iniciada_em, aceito_em,
  comprovado_em, cliente_respondeu_em, concluido_em, ultima_atividade_em)
select ('00000002-0000-4000-8000-' || lpad(s.n::text, 12, '0'))::uuid,
  ('00000001-0000-4000-8000-' || lpad(s.n::text, 12, '0'))::uuid,
  'production', s.origem,
  case s.origem when 'meta' then 'campanha-demo-meta' when 'google' then 'campanha-demo-busca' else null end,
  'Empreendimento Demo ' || (1 + s.n % 3),
  jsonb_build_object('imovel', 'Apartamento', 'regiao', 'Zona Sul', 'dormitorios', 2 + s.n % 2, 'objetivo', 'morar'),
  case when s.n = 3 then
    'Cliente com perfil de compra para moradia própria, família de quatro pessoas, procura apartamento de três dormitórios com duas vagas de garagem e lazer completo, pediu para falar com uma pessoa depois de perguntar sobre financiamento, prazo de entrega, taxa de condomínio estimada, possibilidade de usar o FGTS na entrada e se o empreendimento aceita permuta de um imóvel menor já quitado na mesma região, informando ainda que a visita só é possível aos sábados pela manhã e que prefere contato por mensagem em vez de ligação.'
  when s.n = 1 then null
  else 'Interessado em ' || (2 + s.n % 2) || ' dormitórios na Zona Sul para morar. Conversa em andamento.' end,
  s.humano, s.status, s.prio,
  case when s.corr = 0 then null else ('00000003-0000-4000-8000-' || lpad(s.corr::text, 12, '0'))::uuid end,
  s.ciclo,
  now() - make_interval(mins => s.min_atras),
  case when s.status not in ('novo','em_conversa') then now() - make_interval(mins => s.min_atras - 2) end,
  case when s.status in ('aceito','comprovado','cliente_respondeu','concluido') then now() - make_interval(mins => s.min_atras - 3) end,
  case when s.status in ('comprovado','cliente_respondeu','concluido') then now() - make_interval(mins => s.min_atras - 4) end,
  case when s.status in ('cliente_respondeu','concluido') then now() - make_interval(mins => s.min_atras - 5) end,
  case when s.status in ('concluido','encerrado_auto') then now() - make_interval(mins => s.min_atras - 6) end,
  now() - make_interval(mins => greatest(s.min_atras - 6, 1))
from d_spec s;

-- ===== 4. convites (aceitos, recusados, expirados e abertos) =====
-- n, corretor, ciclo, resultado (null = aberto), minutos atrás
insert into public.atend_convites (atendimento_id, corretor_id, ciclo, enviado_em, vence_em, respondido_em, resultado)
select ('00000002-0000-4000-8000-' || lpad(c.n::text, 12, '0'))::uuid,
  ('00000003-0000-4000-8000-' || lpad(c.corr::text, 12, '0'))::uuid, c.ciclo,
  now() - make_interval(mins => c.atras),
  case when c.resultado is null then now() + interval '20 seconds' else now() - make_interval(mins => c.atras) + interval '30 seconds' end,
  case when c.resultado is null then null else now() - make_interval(mins => c.atras) + interval '25 seconds' end,
  c.resultado
from (values
  (4, 3, 1, 'expirou', 7),   (4, 2, 1, null, 0),
  (5, 1, 1, 'expirou', 19),  (5, 4, 1, 'recusou', 18), (5, 3, 2, null, 0),
  (6, 2, 1, 'recusou', 69),  (6, 3, 2, 'expirou', 55), (6, 1, 3, 'expirou', 40),
  (7, 1, 1, 'aceitou', 35),  (8, 2, 1, 'aceitou', 90),
  (9, 1, 1, 'aceitou', 180), (10, 3, 1, 'aceitou', 240), (11, 4, 1, 'aceitou', 300),
  (12, 1, 1, 'aceitou', 600),(13, 2, 1, 'aceitou', 900), (14, 1, 1, 'aceitou', 2880),
  (15, 3, 1, 'expirou', 4320),(15, 2, 2, 'expirou', 4300),(15, 4, 3, 'recusou', 4280)
) as c(n, corr, ciclo, resultado, atras);

-- ===== 5. comprovações (válidas, duvidosas, inválidas, pendente, vencida) =====
-- storage_path: 'demo/print-demo.png' existe no bucket (o script envia); 'demo/print-inexistente.png' NÃO existe
insert into public.atend_comprovacoes (id, atendimento_id, corretor_id, pedida_em, vence_em, recebida_em, storage_path,
  descricao_ia, resultado_auto, decisao, decidido_por, decidido_em, arquivo_apagado_em)
select ('00000004-0000-4000-8000-' || lpad(c.k::text, 12, '0'))::uuid,
  ('00000002-0000-4000-8000-' || lpad(c.n::text, 12, '0'))::uuid,
  ('00000003-0000-4000-8000-' || lpad(c.corr::text, 12, '0'))::uuid,
  now() - make_interval(mins => c.atras), 
  case when c.k = 1 then now() + interval '45 seconds' else now() - make_interval(mins => c.atras) + interval '60 seconds' end,
  case when c.path is not null then now() - make_interval(mins => c.atras) + interval '20 seconds' end,
  c.path,
  case when c.auto is not null then jsonb_build_object('resumo', 'Print de conversa de WhatsApp com o cliente', 'mensagens', 3) end,
  c.auto, c.decisao,
  case when c.decisao is not null then '00000005-0000-4000-8000-000000000002'::uuid end,
  case when c.decisao is not null then now() - make_interval(mins => c.atras) + interval '5 minutes' end,
  case when c.apagado then now() - interval '1 day' end
from (values
  -- k, n, corr, minutos atrás, path, resultado_auto, decisao, apagado
  (1,  7,  1, 35,   null,                           null,       null,       false), -- pedida, ainda no prazo
  (2,  8,  2, 90,   null,                           null,       null,       false), -- vencida sem print
  (3,  9,  1, 180,  'demo/print-demo.png',          'valido',   null,       false),
  (4,  10, 3, 240,  'demo/print-demo.png',          'duvidoso', null,       false),
  (5,  11, 4, 300,  'demo/print-inexistente.png',   'invalido', null,       false), -- print indisponível
  (6,  12, 1, 610,  'demo/print-apagado.png',       'invalido', 'rejeitada', true),
  (7,  12, 1, 600,  'demo/print-demo.png',          'valido',   'aprovada', false),
  (8,  13, 2, 900,  'demo/print-demo.png',          'valido',   null,       false),
  (9,  14, 1, 2880, 'demo/print-demo.png',          'valido',   'aprovada', false)
) as c(k, n, corr, atras, path, auto, decisao, apagado);

-- ===== 6. ocorrências (todos os tipos e status) =====
insert into public.atend_ocorrencias (atendimento_id, corretor_id, tipo, ocorrida_em, prazo_s, tempo_resposta_s,
  comprovacao_id, status, revisor_id, revisado_em, observacao, fila_prioritaria)
select ('00000002-0000-4000-8000-' || lpad(o.n::text, 12, '0'))::uuid,
  ('00000003-0000-4000-8000-' || lpad(o.corr::text, 12, '0'))::uuid,
  o.tipo, now() - make_interval(mins => o.atras), o.prazo, o.tempo,
  case when o.comp is not null then ('00000004-0000-4000-8000-' || lpad(o.comp::text, 12, '0'))::uuid end,
  o.status,
  case when o.status in ('confirmada','descartada') then '00000005-0000-4000-8000-000000000002'::uuid end,
  case when o.status in ('confirmada','descartada') then now() - make_interval(mins => o.atras - 10) end,
  case when o.status = 'descartada' then 'Cliente já tinha sido atendido por outro canal.' end,
  o.fila
from (values
  -- n, corr, tipo, minutos atrás, prazo, tempo, comprovacao k, status, fila
  (5,  1, 'nao_aceitou',          19,   30, null, null, 'registrada',       false),
  (5,  4, 'recusou',              18,   30, 5,    null, 'registrada',       false),
  (6,  2, 'recusou',              69,   30, 8,    null, 'confirmada',       false),
  (6,  3, 'nao_aceitou',          55,   30, null, null, 'pendente_revisao', true),
  (8,  2, 'nao_confirmou',        89,   60, null, 2,    'pendente_revisao', true),
  (11, 4, 'comprovacao_invalida', 299,  60, 20,   5,    'pendente_revisao', false),
  (12, 1, 'comprovacao_invalida', 609,  60, 20,   6,    'confirmada',       false),
  (14, 1, 'falha_atendimento',    2800, null, null, null, 'confirmada',     false),
  (15, 3, 'nao_aceitou',          4320, 30, null, null, 'descartada',       false)
) as o(n, corr, tipo, atras, prazo, tempo, comp, status, fila);

-- ===== 7. conversa e linha do tempo (sem dado pessoal em eventos) =====
insert into public.atend_mensagens (atendimento_id, direcao, autor, tipo, texto, criado_em)
select ('00000002-0000-4000-8000-' || lpad(m.n::text, 12, '0'))::uuid, m.dir, m.autor, 'texto', m.texto,
  now() - make_interval(mins => m.atras)
from (values
  (2, 'entrada', 'lead', 'Oi, vi o anúncio de vocês. Ainda tem apartamento de 2 dormitórios?', 12),
  (2, 'saida',   'ia',   'Olá! Tem sim. Posso te passar as opções na Zona Sul. Você procura para morar ou investir?', 11),
  (2, 'entrada', 'lead', 'Para morar, com duas vagas se possível.', 10),
  (3, 'entrada', 'lead', 'Quero falar com uma pessoa, por favor.', 25),
  (3, 'saida',   'sistema', 'Pedido de atendimento humano registrado.', 24)
) as m(n, dir, autor, texto, atras);

insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
select a.id, e.tipo, e.ator, jsonb_build_object('demo', true)
from public.atend_atendimentos a
cross join (values ('entrada_registrada', 'sistema'), ('distribuicao_pedida', 'sistema')) as e(tipo, ator)
where a.lead_id in (select id from public.leads where phone_e164 like '+5511990000%')
  and (e.tipo = 'entrada_registrada' or a.status not in ('novo', 'em_conversa'));

-- ===== 8. lacunas (abertas e resolvida) e documentos (um vencido) =====
insert into public.atend_lacunas (pergunta, embedding, primeiro_atendimento_id, ocorrencias, estado, resposta)
select l.pergunta, array_fill(l.v::real, array[1536])::extensions.vector, l.atend, l.oc, l.estado, l.resposta
from (values
  ('[demo] Qual é o prazo de entrega, o valor estimado da taxa de condomínio e se o empreendimento aceita permuta de imóvel quitado na mesma região, e também se é possível usar o FGTS tanto na entrada quanto na amortização das parcelas durante a obra?',
    0.11, ('00000002-0000-4000-8000-' || lpad('3', 12, '0'))::uuid, 4, 'aberta', null),
  ('[demo] O condomínio tem espaço para pets?',
    0.22, ('00000002-0000-4000-8000-' || lpad('2', 12, '0'))::uuid, 2, 'aberta', null),
  ('[demo] Tem estacionamento para visitantes?',
    0.33, ('00000002-0000-4000-8000-' || lpad('9', 12, '0'))::uuid, 1, 'resolvida',
    'Sim, o empreendimento tem vagas rotativas para visitantes no térreo.')
) as l(pergunta, v, atend, oc, estado, resposta);

insert into public.atend_conhecimento (titulo, fonte, responsavel, valido_ate, usar_quando, nao_usar_para) values
  ('[demo] Tabela de condições de pagamento', 'planilha-demo', 'Gestor Demo', current_date - 20,
   'Cliente pergunta sobre forma de pagamento.', 'Qualquer valor ou preço.'),
  ('[demo] Plantas e metragens', 'book-demo', 'Gestor Demo', current_date + 90,
   'Cliente pergunta sobre tamanho ou planta.', null);

commit;
