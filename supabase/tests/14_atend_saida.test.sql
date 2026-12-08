-- Distribuicao de leads / Tarefa 7: fila de saida e aviso ao n8n (pgTAP).
-- Self-contained, leaves no data behind: everything happens inside a block that is rolled back.
-- Os segredos do Vault sao de teste (URL example.invalid) e so existem dentro da transacao revertida; o worker do
-- pg_net so le pedidos confirmados, entao nenhum pedido HTTP sai daqui.
-- Contagens olham so as linhas de saida criadas pelo teste. As linhas de teste da fila ficam com criado_em no ano
-- 2000 para serem as primeiras do atend_saida_pegar (ordem por criado_em).
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  pg text := '+5511900014901';
  q0 bigint; e0 bigint; s0 bigint;
  s_a bigint; s1 bigint; s2 bigint; s3 bigint; s4 bigint; s5 bigint; s6 bigint; s7 bigint; s8 bigint; s9 bigint; s10 bigint;
  r jsonb; ids bigint[]; ev text;
  v_url uuid;
  c1 uuid := '00000000-0000-0000-0000-0000000014a1';
  at1 uuid; conv uuid; s11 bigint; s12 bigint; s13 bigint; s14 bigint; s15 bigint; s16 bigint;
begin
  begin
    out := out || extensions.plan(74);

    update public.atend_config set gestores_whatsapp = array[pg], saida_parada_s = 120, horario_operacao = null;

    -- ===== extensao, funcoes, gatilho e permissoes =====
    out := out || extensions.is((select count(*)::int from pg_extension where extname = 'pg_net'), 1, 'pg_net instalado');
    out := out || extensions.is((select count(*)::int from pg_trigger t join pg_proc p on p.oid = t.tgfoid
        where t.tgrelid = 'public.atend_saida'::regclass and not t.tgisinternal and p.proname = 'atend_avisar_n8n'
          and (t.tgtype & 4) = 4 and (t.tgtype & 2) = 0), 1,
      'gatilho after insert em atend_saida chama atend_avisar_n8n');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_saida_pegar', 'atend_saida_marcar')
        and not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']), 2,
      'pegar e marcar: so service_role, security definer, search_path vazio');
    out := out || extensions.is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.proname in ('atend_avisar_n8n', 'atend_enviar_aviso_n8n')
        and not has_function_privilege('public', p.oid, 'execute')
        and not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']), 2,
      'funcoes de aviso: sem execute para public/anon/authenticated/service_role, security definer, search_path vazio');
    out := out || extensions.is((select not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.proconfig = array['search_path=""']
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'atend_varrer_prazos'),
      true, 'atend_varrer_prazos segue so service_role, security definer, search_path vazio');
    out := out || extensions.is((select count(*)::int from cron.job where jobname = 'atend-varrer-prazos'
        and schedule = '5 seconds' and command = 'select public.atend_varrer_prazos()'), 1, 'job da varredura intacto');

    -- ===== sem segredos no Vault: nenhum pedido HTTP =====
    delete from vault.secrets where name in ('atend_n8n_url', 'atend_n8n_secret');
    select coalesce(max(id), 0) into q0 from net.http_request_queue;
    insert into public.atend_saida (destino, template, texto) values ('+5511900014001', 'convite_corretor', 'Mensagem secreta T14')
      returning id into s_a;
    out := out || extensions.is((select estado || '/' || tentativas from public.atend_saida where id = s_a), 'pendente/0',
      'sem segredos: insert funciona (pendente, 0 tentativas)');
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0), 0,
      'sem segredos: nenhum pedido na fila do pg_net');

    -- so a URL: ainda falta o segredo, nada sai
    v_url := vault.create_secret('https://example.invalid/atend', 'atend_n8n_url');
    insert into public.atend_saida (destino, template) values ('+5511900014002', 'convite_corretor');
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0), 0,
      'so a URL no Vault: nenhum pedido na fila');

    -- ===== com os dois segredos: um aviso sem conteudo =====
    perform vault.create_secret('segredo-teste-t14', 'atend_n8n_secret');
    insert into public.atend_saida (destino, template, texto, parametros)
      values ('+5511900014003', 'convite_corretor', 'Mensagem secreta T14', jsonb_build_object('nome', 'Lia Moura'));
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0), 1,
      'com segredos: 1 pedido na fila do pg_net');
    out := out || extensions.is((select method || ' ' || url from net.http_request_queue where id > q0), 'POST https://example.invalid/atend',
      'aviso: POST para a URL do Vault');
    out := out || extensions.is((select convert_from(body, 'UTF8') from net.http_request_queue where id > q0), '{"evento": "saida"}',
      'aviso: corpo e so {"evento":"saida"}');
    out := out || extensions.is((select convert_from(body, 'UTF8') ~ '(Mensagem|secreta|Lia|5511900014|segredo)' from net.http_request_queue where id > q0),
      false, 'aviso: corpo sem texto, destino, parametros nem segredo');
    out := out || extensions.is((select not (headers ? 'x-atend-secret') and position('segredo-teste-t14' in headers::text) = 0
        from net.http_request_queue where id > q0), true,
      'aviso: segredo nunca entra na fila (sem x-atend-secret, sem o segredo nos cabecalhos)');
    out := out || extensions.is((select coalesce(headers ->> 'x-atend-sig', 'sem assinatura') from net.http_request_queue where id > q0),
      (select encode(extensions.hmac((headers ->> 'x-atend-ts') || '.' || convert_from(body, 'UTF8'), 'segredo-teste-t14', 'sha256'), 'hex')
         from net.http_request_queue where id > q0),
      'aviso: x-atend-sig = HMAC-SHA256 hex de ts.corpo com o segredo do Vault');
    out := out || extensions.is((select headers ->> 'x-atend-ts' ~ '^[0-9]+$'
        and abs((headers ->> 'x-atend-ts')::bigint - extract(epoch from now())::bigint) <= 5
        from net.http_request_queue where id > q0), true,
      'aviso: x-atend-ts = segundos epoch de agora');
    out := out || extensions.is((select headers::text ~ '(Mensagem|Lia|5511900014)' from net.http_request_queue where id > q0), false,
      'aviso: cabecalhos sem conteudo da mensagem');

    -- um insert de varias linhas gera um so aviso (gatilho por comando)
    select max(id) into q0 from net.http_request_queue;
    insert into public.atend_saida (destino, template) values ('+5511900014004', 'alerta_gestor'), ('+5511900014005', 'alerta_gestor');
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0), 1,
      'insert de 2 linhas: 1 aviso');

    -- URL que o pg_net recusa: o insert nao falha, nada sai e fica so um evento com o codigo do erro
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    select max(id) into q0 from net.http_request_queue;
    perform vault.update_secret(v_url, 'nao e uma url');
    insert into public.atend_saida (destino, template) values ('+5511900014006', 'convite_corretor') returning id into s_a;
    out := out || extensions.is((select estado from public.atend_saida where id = s_a), 'pendente', 'URL invalida: insert nao falha');
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0), 0, 'URL invalida: nenhum pedido');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where id > e0 and tipo = 'aviso_n8n_falhou'
        and atendimento_id is null and dados ? 'sqlstate' and (select count(*) from jsonb_object_keys(dados)) = 1), 1,
      'URL invalida: 1 evento aviso_n8n_falhou so com o sqlstate');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where id > e0 and dados::text ~ '(nao e uma url|segredo|example)'), 0,
      'URL invalida: evento sem URL nem segredo');
    perform vault.update_secret(v_url, 'https://example.invalid/atend');

    -- ===== atend_saida_pegar =====
    insert into public.atend_saida (destino, template, texto, criado_em) values
      ('+5511900014011', 'convite_corretor', 'Mensagem secreta T14', '2000-01-01 00:00:01+00'),
      ('+5511900014012', 'convite_corretor', null, '2000-01-01 00:00:02+00');
    -- pendente com 3 tentativas (a mais antiga de todas): o pegar nunca a entrega
    insert into public.atend_saida (destino, template, tentativas, criado_em)
      values ('+5511900014010', 'convite_corretor', 3, '1999-01-01 00:00:00+00');
    select id into s1 from public.atend_saida where destino = '+5511900014011';
    select id into s2 from public.atend_saida where destino = '+5511900014012';
    select array_agg(id) into ids from public.atend_saida_pegar(1);
    out := out || extensions.is(ids, array[s1], 'pegar(1): devolve a linha pendente mais antiga com menos de 3 tentativas');
    out := out || extensions.is((select estado || '/' || tentativas from public.atend_saida where destino = '+5511900014010'), 'pendente/3',
      'pegar: linha com 3 tentativas nunca e entregue');
    out := out || extensions.is((select estado || '/' || tentativas || '/' || (enviado_em = now())::text from public.atend_saida where id = s1),
      'enviando/1/true', 'pegar: enviando, tentativas 1, enviado_em marca a tomada');
    select array_agg(id) into ids from public.atend_saida_pegar(1);
    out := out || extensions.is(ids, array[s2], 'pegar(1) de novo: nao devolve a mesma linha');

    -- ===== atend_saida_marcar: falhas =====
    perform public.atend_saida_marcar(s1, 1, false, 'erro-provedor ' || repeat('x', 600), null);
    out := out || extensions.is((select estado || '/' || tentativas || '/' || length(erro) || '/' || (enviado_em is null)::text
        from public.atend_saida where id = s1), 'pendente/1/500/true', 'falha 1: volta a pendente, erro cortado em 500');
    select array_agg(id) into ids from public.atend_saida_pegar(1);
    out := out || extensions.is(ids, array[s1], 'falha 1: a linha volta a ser pega');
    perform public.atend_saida_marcar(s1, 2, false, 'erro-provedor 2', null);
    out := out || extensions.is((select estado || '/' || tentativas from public.atend_saida where id = s1), 'pendente/2', 'falha 2: pendente');
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    select max(id) into s0 from public.atend_saida;
    select array_agg(id) into ids from public.atend_saida_pegar(1);
    perform public.atend_saida_marcar(s1, 3, false, 'erro-provedor 3', null);
    out := out || extensions.is((select estado || '/' || tentativas || '/' || erro from public.atend_saida where id = s1),
      'falhou/3/erro-provedor 3', 'falha 3: falhou, erro so na linha');
    out := out || extensions.is((select dados from public.atend_eventos where id > e0 and tipo = 'saida_falhou'),
      jsonb_build_object('saida_id', s1, 'template', 'convite_corretor', 'tentativas', 3), 'falha 3: evento saida_falhou so com id e enums');
    out := out || extensions.is((select count(*)::int from public.atend_saida where id > s0 and template = 'alerta_gestor'), 1,
      'falha 3: 1 alerta_gestor');
    out := out || extensions.is((select destino || ' ' || parametros::text || ' ' || estado from public.atend_saida where id > s0 and template = 'alerta_gestor'),
      pg || ' ' || jsonb_build_object('tipo', 'saida_falhou', 'saida_id', s1)::text || ' pendente', 'alerta_gestor para o gestor, so ids e enums');
    perform public.atend_saida_marcar(s1, 3, false, 'erro-provedor 4', null);
    perform public.atend_saida_marcar(s1, 3, true, null, 'wamid.T14-tarde');
    out := out || extensions.is((select estado || '/' || tentativas || '/' || erro from public.atend_saida where id = s1),
      'falhou/3/erro-provedor 3', 'marcar repetido em linha falhou: nada muda');
    out := out || extensions.is((select count(*)::int from public.atend_saida where id > s0 and template = 'alerta_gestor'), 1,
      'marcar repetido: nenhum alerta novo');

    -- alerta_gestor que falha: so o evento, nunca outro alerta (sem laco)
    insert into public.atend_saida (destino, template, parametros, tentativas, criado_em)
      values (pg, 'alerta_gestor', jsonb_build_object('tipo', 'nao_confirmou'), 2, '2000-01-01 00:00:00+00') returning id into s3;
    select max(id) into s0 from public.atend_saida;
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    select array_agg(id) into ids from public.atend_saida_pegar(1);
    out := out || extensions.is(ids, array[s3], 'preparo: alerta_gestor pego (3a tentativa)');
    perform public.atend_saida_marcar(s3, 3, false, 'erro-provedor', null);
    out := out || extensions.is((select estado from public.atend_saida where id = s3), 'falhou', 'alerta_gestor na 3a falha: falhou');
    out := out || extensions.is((select dados from public.atend_eventos where id > e0 and tipo = 'saida_falhou'),
      jsonb_build_object('saida_id', s3, 'template', 'alerta_gestor', 'tentativas', 3), 'alerta_gestor falhou: evento registrado');
    out := out || extensions.is((select count(*)::int from public.atend_saida where id > s0), 0, 'alerta_gestor falhou: nenhum alerta novo');

    -- ===== atend_saida_marcar: sucesso =====
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    perform public.atend_saida_marcar(s2, 1, true, null, 'wamid.T14-ok');
    out := out || extensions.is((select estado || '/' || (enviado_em = now())::text || '/' || tentativas from public.atend_saida where id = s2),
      'enviada/true/1', 'sucesso: enviada com enviado_em');
    out := out || extensions.is((select dados from public.atend_eventos where id > e0 and tipo = 'saida_enviada'),
      jsonb_build_object('saida_id', s2, 'wa_message_id', 'wamid.T14-ok'), 'sucesso: evento saida_enviada com o wa_message_id');
    perform public.atend_saida_marcar(s2, 1, true, null, 'wamid.T14-ok');
    perform public.atend_saida_marcar(s2, 1, false, 'erro-provedor', null);
    out := out || extensions.is((select estado || '/' || tentativas || '/' || (erro is null)::text from public.atend_saida where id = s2),
      'enviada/1/true', 'marcar repetido em linha enviada: nada muda');
    out := out || extensions.is((select string_agg(tipo || ' ' || dados::text, ', ' order by id) from public.atend_eventos where id > e0),
      'saida_enviada ' || jsonb_build_object('saida_id', s2, 'wa_message_id', 'wamid.T14-ok')::text
        || ', saida_marcar_ignorado ' || jsonb_build_object('saida_id', s2, 'tentativa', 1, 'estado', 'enviada')::text
        || ', saida_marcar_ignorado ' || jsonb_build_object('saida_id', s2, 'tentativa', 1, 'estado', 'enviada')::text,
      'marcar repetido: so eventos saida_marcar_ignorado (ids e enums)');
    out := out || extensions.throws_ok(format('select public.atend_saida_marcar(%s, 1, null, null, null)', s2), '22023', null,
      'p_ok nulo: erro 22023');
    out := out || extensions.throws_ok(format('select public.atend_saida_marcar(%s, null, true, null, null)', s2), '22023', null,
      'p_tentativa nula: erro 22023');
    out := out || extensions.is(to_regprocedure('public.atend_saida_marcar(bigint, boolean, text, text)') is null, true,
      'assinatura antiga do marcar (sem tentativa) nao existe mais');

    -- ===== F10: token de posse =====
    -- linha pendente (nunca pega): marcar(true) nao a suprime
    insert into public.atend_saida (destino, template) values ('+5511900014031', 'aviso_corretor') returning id into s11;
    perform public.atend_saida_marcar(s11, 0, true, null, 'wamid.T14-fantasma');
    out := out || extensions.is((select estado || '/' || tentativas from public.atend_saida where id = s11), 'pendente/0',
      'marcar(true) em linha pendente: no-op (a linha continua na fila)');
    -- linha enviando com outra tentativa: marcar com a tentativa velha e ignorado
    update public.atend_saida set estado = 'enviando', tentativas = 2, enviado_em = now() where id = s11;
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    perform public.atend_saida_marcar(s11, 1, true, null, 'wamid.T14-velho');
    out := out || extensions.is((select estado from public.atend_saida where id = s11), 'enviando', 'marcar com tentativa velha: linha segue enviando');
    out := out || extensions.is((select dados from public.atend_eventos where id > e0 and tipo = 'saida_marcar_ignorado'),
      jsonb_build_object('saida_id', s11, 'tentativa', 1, 'estado', 'enviando'), 'marcar com tentativa velha: evento saida_marcar_ignorado so com ids');
    -- M4: erro do provedor com telefone: digitos mascarados antes de gravar
    perform public.atend_saida_marcar(s11, 2, false, 'numero +5511987654321 invalido', null);
    out := out || extensions.is((select estado || '/' || erro from public.atend_saida where id = s11), 'pendente/numero +******** invalido',
      'erro com 8+ digitos: telefone mascarado na linha');
    update public.atend_saida set estado = 'enviando', tentativas = 3, enviado_em = now() where id = s11;
    perform public.atend_saida_marcar(s11, 3, false, 'destino 11987654321 bloqueado', null);
    out := out || extensions.is((select estado || '/' || erro from public.atend_saida where id = s11), 'falhou/destino ******** bloqueado',
      'falha definitiva: telefone mascarado tambem no caminho do atend_saida_falhar');

    -- ===== passo 8 da varredura =====
    -- as linhas de teste sem relacao com o passo 8 saem do caminho
    update public.atend_saida set estado = 'enviada' where destino like '+55119000140%' and estado in ('pendente', 'enviando');
    insert into public.atend_saida (destino, template, texto, criado_em)
      values ('+5511900014021', 'convite_corretor', 'Mensagem secreta T14', now() - interval '3 minutes') returning id into s4;
    insert into public.atend_saida (destino, template, estado, tentativas, criado_em, enviado_em)
      values ('+5511900014022', 'convite_corretor', 'enviando', 1, now() - interval '90 seconds', now() - interval '61 seconds')
      returning id into s5;
    insert into public.atend_saida (destino, template, estado, tentativas, criado_em, enviado_em)
      values ('+5511900014023', 'convite_corretor', 'enviando', 1, now() - interval '3 minutes', now() - interval '30 seconds')
      returning id into s6;
    insert into public.atend_saida (destino, template, parametros, criado_em)
      values (pg, 'alerta_gestor', jsonb_build_object('tipo', 'nao_confirmou'), now() - interval '3 minutes') returning id into s7;
    insert into public.atend_saida (destino, template, criado_em)
      values ('+5511900014024', 'convite_corretor', now() - interval '119 seconds');
    -- presas em enviando ha 2 min ja na 3a tentativa (o n8n enviou e nao marcou): falhou, nunca volta a fila
    insert into public.atend_saida (destino, template, estado, tentativas, criado_em, enviado_em)
      values ('+5511900014025', 'convite_corretor', 'enviando', 3, now() - interval '90 seconds', now() - interval '2 minutes')
      returning id into s8;
    insert into public.atend_saida (destino, template, parametros, estado, tentativas, criado_em, enviado_em)
      values (pg, 'alerta_gestor', jsonb_build_object('tipo', 'nao_confirmou'), 'enviando', 3, now() - interval '90 seconds',
              now() - interval '2 minutes')
      returning id into s9;
    -- parada (3 min) e presa em enviando ha 2 min na 1a tentativa: o evento guarda o estado real (enviando) e a linha volta
    insert into public.atend_saida (destino, template, estado, tentativas, criado_em, enviado_em)
      values ('+5511900014026', 'convite_corretor', 'enviando', 1, now() - interval '3 minutes', now() - interval '2 minutes')
      returning id into s10;
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    select max(id) into s0 from public.atend_saida;
    select max(id) into q0 from net.http_request_queue;
    r := public.atend_varrer_prazos();
    out := out || extensions.is((r ->> 'saidas_paradas')::int,
      (select count(*)::int from public.atend_eventos where id > e0 and tipo = 'saida_parada'), 'retorno saidas_paradas bate com a trilha');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where id > e0 and tipo = 'saida_parada'
        and (dados ->> 'saida_id')::bigint in (s4, s5, s6, s7, s8, s9, s10)), 4,
      'varredura: 4 saida_parada (pendente, enviando, alerta e enviando devolvida, todas com mais de 2 min)');
    out := out || extensions.is((select dados from public.atend_eventos where id > e0 and tipo = 'saida_parada' and dados ->> 'saida_id' = s4::text),
      jsonb_build_object('saida_id', s4, 'template', 'convite_corretor', 'estado', 'pendente'), 'saida_parada so com id e enums');
    out := out || extensions.is((select dados ->> 'estado' from public.atend_eventos where id > e0 and tipo = 'saida_parada' and dados ->> 'saida_id' = s6::text),
      'enviando', 'saida_parada tambem para linha enviando');
    out := out || extensions.is((select estado || '/' || tentativas || '/' || (enviado_em is null)::text from public.atend_saida where id = s5),
      'pendente/1/true', 'enviando ha mais de 1 min volta a pendente (tentativas mantidas)');
    out := out || extensions.is((select estado from public.atend_saida where id = s6), 'enviando', 'enviando ha 30 s segue enviando');
    out := out || extensions.is((select dados ->> 'estado' from public.atend_eventos where id > e0 and tipo = 'saida_parada' and dados ->> 'saida_id' = s10::text),
      'enviando', 'saida_parada guarda o estado na deteccao (enviando), antes de a linha voltar a fila');
    out := out || extensions.is((select estado || '/' || tentativas from public.atend_saida where id = s10), 'pendente/1',
      'enviando ha 2 min na 1a tentativa volta a pendente');
    out := out || extensions.is((select estado || '/' || tentativas || '/' || erro || '/' || (enviado_em is null)::text from public.atend_saida where id = s8),
      'falhou/3/sem_retorno_do_n8n/true', 'enviando ha 2 min na 3a tentativa: falhou, nao volta a fila');
    out := out || extensions.is((select dados from public.atend_eventos where id > e0 and tipo = 'saida_falhou' and dados ->> 'saida_id' = s8::text),
      jsonb_build_object('saida_id', s8, 'template', 'convite_corretor', 'tentativas', 3), 'falhou pela varredura: evento saida_falhou igual ao do marcar');
    out := out || extensions.is((select string_agg(template || ' ' || destino || ' ' || parametros::text, ',') from public.atend_saida where id > s0),
      'alerta_gestor ' || pg || ' ' || jsonb_build_object('tipo', 'saida_falhou', 'saida_id', s8)::text,
      'passo 8: so 1 alerta_gestor novo, o da linha que falhou (nenhum para alerta parado ou falho)');
    out := out || extensions.is((select estado || '/' || tentativas from public.atend_saida where id = s9)
        || '/' || (select count(*)::int from public.atend_eventos where id > e0 and tipo = 'saida_falhou' and dados ->> 'saida_id' = s9::text),
      'falhou/3/1', 'alerta_gestor preso na 3a tentativa: falhou com evento, sem outro alerta');
    out := out || extensions.is((select count(*)::int from net.http_request_queue where id > q0) >= 1
        and (select bool_and(convert_from(body, 'UTF8') = '{"evento": "saida"}') from net.http_request_queue where id > q0), true,
      'varredura: novo aviso ao n8n, sem conteudo');
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    r := public.atend_varrer_prazos();
    out := out || extensions.is((select count(*)::int from public.atend_eventos where id > e0 and tipo = 'saida_parada'
        and (dados ->> 'saida_id')::bigint in (s4, s5, s6, s7, s8, s9, s10)), 0, 'segunda varredura: nenhum saida_parada novo');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where id > e0 and tipo = 'saida_falhou'), 0,
      'segunda varredura: nenhuma falha nova (linha falhou nao volta)');
    out := out || extensions.is((select count(*)::int from pg_indexes where schemaname = 'public' and indexname = 'atend_eventos_saida_parada_idx'
        and indexdef like '%(dados ->> ''saida_id''::text)%' and indexdef like '%WHERE (tipo = ''saida_parada''::text)%'), 1,
      'indice parcial do marcador saida_parada existe');

    -- ===== F1a e F10 com convite de verdade =====
    insert into public.atend_corretores (id, nome, whatsapp_e164, ordem) values (c1, 'Corretor T14', '+5511900014801', 1);
    update public.atend_roleta set ultimo_corretor_id = null;
    at1 := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', '+5511933390001',
      'nome', 'Lia Moura', 'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
    conv := (public.atend_iniciar_distribuicao(at1) ->> 'convite_id')::uuid;
    select id into s12 from public.atend_saida where atendimento_id = at1 and template = 'convite_corretor';
    -- o n8n pega, demora a entregar e confirma: o prazo do convite recomeca na confirmacao
    update public.atend_convites set vence_em = now() + interval '5 seconds' where id = conv;
    update public.atend_saida set estado = 'enviando', tentativas = 1, enviado_em = now() where id = s12;
    perform public.atend_saida_marcar(s12, 1, true, null, 'wamid.T14-conv');
    out := out || extensions.is((select vence_em from public.atend_convites where id = conv), now() + interval '30 seconds',
      'convite entregue: vence_em = confirmacao + prazo_aceite_s');
    -- convite encerrado com a linha ainda na fila: o pegar nao a entrega e o passo 8 a encerra sem alerta
    update public.atend_convites set respondido_em = now(), resultado = 'recusou' where id = conv;
    update public.atend_saida set estado = 'pendente', tentativas = 1, enviado_em = null, criado_em = '1998-01-01 00:00:00+00' where id = s12;
    select array_agg(id) into ids from public.atend_saida_pegar(1);
    out := out || extensions.is(coalesce(s12 = any (ids), false), false, 'pegar nao entrega convite cujo convite ja foi encerrado');
    -- mensagem ao lead presa em enviando: nunca volta a fila (o lead nao recebe duplicada)
    insert into public.atend_saida (atendimento_id, destino, template, estado, tentativas, criado_em, enviado_em)
      values (at1, '+5511933390001', 'abertura_lead_form', 'enviando', 1, now() - interval '90 seconds', now() - interval '2 minutes')
      returning id into s13;
    -- mensagem interna presa na 1a tentativa: volta a fila (regra atual)
    insert into public.atend_saida (destino, template, estado, tentativas, criado_em, enviado_em)
      values ('+5511900014032', 'aviso_corretor', 'enviando', 1, now() - interval '90 seconds', now() - interval '2 minutes')
      returning id into s14;
    select coalesce(max(id), 0) into e0 from public.atend_eventos;
    select max(id) into s0 from public.atend_saida;
    r := public.atend_varrer_prazos();
    out := out || extensions.is((select estado || '/' || erro from public.atend_saida where id = s12)
        || ' ' || (select dados::text from public.atend_eventos where id > e0 and tipo = 'saida_obsoleta'),
      'falhou/convite_encerrado ' || jsonb_build_object('saida_id', s12, 'convite_id', conv)::text,
      'passo 8: convite obsoleto vira falhou com evento saida_obsoleta (so ids)');
    out := out || extensions.is((select estado || '/' || erro from public.atend_saida where id = s13), 'falhou/sem_retorno_do_n8n',
      'passo 8: abertura_lead_form presa na 1a tentativa vira falhou (nao volta a pendente)');
    out := out || extensions.is((select estado || '/' || tentativas from public.atend_saida where id = s14), 'pendente/1',
      'passo 8: aviso_corretor preso na 1a tentativa volta a pendente');
    out := out || extensions.is((select string_agg(template || ' ' || parametros::text, ',') from public.atend_saida where id > s0),
      'alerta_gestor ' || jsonb_build_object('tipo', 'saida_falhou', 'saida_id', s13)::text,
      'passo 8: so 1 alerta, o da mensagem ao lead (o convite obsoleto nao alerta)');

    -- ===== LGPD =====
    select string_agg(dados::text, ' ') into ev from public.atend_eventos
      where tipo in ('saida_parada', 'saida_falhou', 'saida_enviada', 'aviso_n8n_falhou', 'saida_marcar_ignorado', 'saida_obsoleta')
        and criado_em = now();
    select ev || ' ' || string_agg(parametros::text, ' ') into ev from public.atend_saida
      where template = 'alerta_gestor' and parametros ->> 'tipo' = 'saida_falhou';
    out := out || extensions.is(ev ~ '(Mensagem|secreta|erro-provedor|segredo|example\.invalid|5511900014|5511933390|987654321|Lia)', false,
      'LGPD: eventos e alertas sem texto, erro do provedor, destino, URL nem segredo');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
