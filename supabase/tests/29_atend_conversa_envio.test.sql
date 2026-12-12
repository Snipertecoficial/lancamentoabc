-- IA de leads / n8n Tarefa 5: atend_conversa_pegar devolve, fora do contexto, o que o n8n precisa para enviar
-- a resposta: telefone_e164 do lead e wa_message_id da ultima mensagem do lead (para o "digitando") (pgTAP).
-- O contexto (o que vai ao modelo) continua sem telefone. Autocontido: ROLLBACK_TESTS. Telefones +5511900029xxx.
create extension if not exists pgtap with schema extensions;

create or replace function pg_temp.ent(p_fone text) returns uuid
language sql as $$
  select (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone, 'nome', 'Lead T29',
                                                            'origem', 'whatsapp')) ->> 'atendimento_id')::uuid;
$$;

create or replace function pg_temp.msg(p_at uuid, p_autor text, p_texto text, p_wa text) returns void
language sql as $$
  select public.atend_registrar_mensagem(jsonb_build_object('atendimento_id', p_at,
    'direcao', case when p_autor = 'lead' then 'entrada' else 'saida' end, 'autor', p_autor, 'texto', p_texto,
    'wa_message_id', p_wa));
$$;

create or replace function pg_temp.pega(p_at uuid) returns jsonb
language plpgsql as $$
declare v jsonb;
begin
  update public.atend_atendimentos a set responder_apos = now() - interval '1 second' where a.id = p_at;
  select x into v from jsonb_array_elements(public.atend_conversa_pegar(1000)) x
    where (x ->> 'atendimento_id')::uuid = p_at;
  return v;
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  at1 uuid; at2 uuid;
  r jsonb;
begin
  begin
    out := out || extensions.plan(7);

    update public.atend_config set horario_operacao = null, agrupar_s = 8, resposta_posse_s = 60,
      resposta_max_tentativas = 3, ia_max_respostas_dia_telefone = 60, ia_max_respostas_dia = 1000000;

    at1 := pg_temp.ent('+5511900029001');
    perform pg_temp.msg(at1, 'lead', 'primeira', 'wamid.t29.1');
    perform pg_temp.msg(at1, 'ia', 'resposta', 'wamid.t29.ia');
    perform pg_temp.msg(at1, 'lead', 'segunda', 'wamid.t29.2');
    -- criado_em em ordem (now() fica parado na transacao)
    update public.atend_mensagens m set criado_em = now() - make_interval(secs => 10 - x.n)
      from (select id, row_number() over (order by id) n from public.atend_mensagens where atendimento_id = at1) x
      where m.id = x.id;
    r := pg_temp.pega(at1);

    out := out || extensions.is(r ->> 'telefone_e164', '+5511900029001', 'pegar: item traz o telefone_e164 do lead');
    out := out || extensions.is(r ->> 'wa_message_id', 'wamid.t29.2', 'pegar: wa_message_id da ultima mensagem do lead');
    out := out || extensions.is((r -> 'contexto')::text !~ '29001' and (r -> 'contexto') ? 'mensagens', true,
      'pegar: o contexto continua sem o telefone');
    out := out || extensions.is((select string_agg(k, ',' order by k) from jsonb_object_keys(r) k),
      'atendimento_id,contexto,telefone_e164,token,wa_message_id', 'pegar: chaves do item');
    out := out || extensions.is((r ->> 'token')::int, 1, 'pegar: token continua igual');

    -- ultima mensagem do lead sem wa_message_id: vem nulo (o n8n pula o digitando)
    at2 := pg_temp.ent('+5511900029002');
    perform pg_temp.msg(at2, 'lead', 'sem id', null);
    r := pg_temp.pega(at2);
    out := out || extensions.is(r -> 'wa_message_id', 'null'::jsonb, 'pegar: sem wa_message_id do lead -> null');
    out := out || extensions.is(r ->> 'telefone_e164', '+5511900029002', 'pegar: telefone do segundo lead');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
