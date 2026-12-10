-- IA de leads Fase 2a / Tarefa 1: menos ruido de eventos (pgTAP).
-- Self-contained, nao deixa dados: tudo acontece num bloco que termina em rollback.
-- Contagens olham so os atendimentos criados pelo teste (pg_temp.t16_ids). Como os testes 10 a 13, supoe que nao ha
-- outros corretores ativos alem dos de teste (os demais sao desativados dentro da transacao, que e revertida).
create extension if not exists pgtap with schema extensions;

create temp table if not exists t16_ids (id uuid primary key);

create or replace function pg_temp.ent(p_fone text, p_nome text) returns uuid
language plpgsql as $$
declare v uuid;
begin
  v := (public.atend_registrar_entrada(jsonb_build_object('env', 'staging', 'telefone_e164', p_fone, 'nome', p_nome,
                                                          'origem', 'meta')) ->> 'atendimento_id')::uuid;
  insert into pg_temp.t16_ids values (v);
  return v;
end $$;

-- simula o n8n entregando o convite (sem isso o convite vencido conta como nao entregue)
create or replace function pg_temp.entrega(p_conv uuid) returns void
language plpgsql as $$
declare v_id bigint; v_t int;
begin
  update public.atend_saida s set estado = 'enviando', tentativas = s.tentativas + 1, enviado_em = now()
    where s.template = 'convite_corretor' and s.parametros ->> 'convite_id' = p_conv::text and s.estado = 'pendente'
    returning s.id, s.tentativas into v_id, v_t;
  perform public.atend_saida_marcar(v_id, v_t, true, null, 'wamid.T16-entrega');
end $$;

-- erro simulado: a gravacao de ocorrencia do atendimento indicado em t16.falha falha
create or replace function pg_temp.t16_falha() returns trigger
language plpgsql as $$
begin
  if new.atendimento_id::text = current_setting('t16.falha', true) then
    raise exception 'falha simulada';
  end if;
  return new;
end $$;

create or replace function pg_temp.run_tests() returns setof text
language plpgsql as $$
declare
  out text[] := '{}';
  ca uuid := '00000000-0000-0000-0000-0000000016a1';
  cb uuid := '00000000-0000-0000-0000-0000000016a2';
  at1 uuid; at2 uuid; at3 uuid; conv uuid; r jsonb;
begin
  begin
    out := out || extensions.plan(12);

    -- ===== estrutura =====
    out := out || extensions.has_index('public', 'atend_eventos', 'atend_eventos_tipo_idx', 'indice atend_eventos_tipo_idx existe');
    out := out || extensions.has_function('public', 'atend_evento_unico', array['uuid', 'text', 'jsonb', 'interval'],
      'atend_evento_unico(uuid, text, jsonb, interval) existe');

    insert into public.atend_corretores(id, nome, whatsapp_e164, ordem) values
      (ca, 'Corretor A T16', '+5511900016001', 1), (cb, 'Corretor B T16', '+5511900016002', 2);
    update public.atend_corretores set ativo = false where id not in (ca, cb);
    update public.atend_config set gestores_whatsapp = array['+5511900016901'], horario_operacao = null, prazo_aceite_s = 30,
      prazo_comprovacao_s = 60, pausa_ciclo_s = 300, max_ciclos = 3, alerta_repetido_s = 900, silencio_lead_s = 600,
      fechamento_auto_dias = 30;
    update public.atend_roleta set ultimo_corretor_id = cb;

    -- ===== atend_evento_unico: janela =====
    at1 := pg_temp.ent('+5511933360161', 'Lia Teste');
    out := out || extensions.is(public.atend_evento_unico(at1, 'erro_varredura', jsonb_build_object('passo', 1), interval '15 minutes'),
      true, 'evento_unico: primeira vez insere');
    out := out || extensions.is(public.atend_evento_unico(at1, 'erro_varredura', jsonb_build_object('passo', 1), interval '15 minutes'),
      false, 'evento_unico: repetido dentro da janela nao insere');
    out := out || extensions.is(public.atend_evento_unico(at1, 'erro_varredura', jsonb_build_object('passo', 2), interval '15 minutes'),
      true, 'evento_unico: outro passo insere');
    update public.atend_eventos set criado_em = now() - interval '16 minutes'
      where atendimento_id = at1 and tipo = 'erro_varredura' and dados ->> 'passo' = '1';
    out := out || extensions.is(public.atend_evento_unico(at1, 'erro_varredura', jsonb_build_object('passo', 1), interval '15 minutes'),
      true, 'evento_unico: fora da janela (16 min) insere de novo');
    out := out || extensions.is((select count(*)::int from public.atend_eventos
        where atendimento_id = at1 and tipo = 'erro_varredura' and dados ->> 'passo' = '1'), 2,
      'evento_unico: passo 1 tem 2 eventos depois da janela');

    -- ===== varredura: erro repetido vira um unico evento =====
    update public.atend_roleta set ultimo_corretor_id = cb;
    at2 := pg_temp.ent('+5511933360162', 'Mara Teste');
    conv := (public.atend_iniciar_distribuicao(at2) ->> 'convite_id')::uuid;
    perform pg_temp.entrega(conv);
    update public.atend_convites set vence_em = now() - interval '1 second' where id = conv;
    create trigger t16_falha before insert on public.atend_ocorrencias for each row execute function pg_temp.t16_falha();
    perform set_config('t16.falha', at2::text, true);
    perform public.atend_varrer_prazos();
    perform public.atend_varrer_prazos();
    perform public.atend_varrer_prazos();
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at2 and tipo = 'erro_varredura'), 1,
      '3 rodadas com o mesmo erro no passo 1: 1 evento erro_varredura');
    out := out || extensions.is((select dados from public.atend_eventos where atendimento_id = at2 and tipo = 'erro_varredura'),
      jsonb_build_object('passo', 1, 'sqlstate', 'P0001'), 'erro_varredura segue so com o passo e o sqlstate');
    perform set_config('t16.falha', '', true);
    drop trigger t16_falha on public.atend_ocorrencias;

    -- ===== aguardando_corretor: so na transicao =====
    update public.atend_convites set respondido_em = now(), resultado = 'recusou'
      where respondido_em is null and corretor_id in (ca, cb);
    update public.atend_corretores set ativo = false where id = cb;
    update public.atend_roleta set ultimo_corretor_id = cb;
    update public.atend_atendimentos set distribuir_em = null where id = at2;
    at3 := pg_temp.ent('+5511933360163', 'Nina Teste');
    perform public.atend_iniciar_distribuicao(at3);             -- A recebe o convite do lead 3
    at1 := pg_temp.ent('+5511933360164', 'Olga Teste');
    r := public.atend_iniciar_distribuicao(at1);               -- A ocupado: o lead espera
    perform public.atend_varrer_prazos();
    perform public.atend_varrer_prazos();
    perform public.atend_varrer_prazos();
    out := out || extensions.is((r ->> 'aguardando_corretor')::boolean, true, 'preparo: lead espera porque A esta ocupado');
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'aguardando_corretor'), 1,
      '3 rodadas com todos ocupados: 1 evento aguardando_corretor');
    insert into public.atend_eventos (atendimento_id, tipo, ator, dados)
      values (at1, 'status_alterado', 'sistema', jsonb_build_object('de', 'distribuindo', 'para', 'distribuindo'));
    perform public.atend_convidar_proximo(at1);
    out := out || extensions.is((select count(*)::int from public.atend_eventos where atendimento_id = at1 and tipo = 'aguardando_corretor'), 2,
      'depois de nova mudanca de status, a espera grava de novo (2 eventos)');

    out := out || array(select * from extensions.finish());
    raise exception 'ROLLBACK_TESTS';
  exception when raise_exception then
    if sqlerrm <> 'ROLLBACK_TESTS' then raise; end if;
  end;
  return query select unnest(out);
end $$;

select * from pg_temp.run_tests();
