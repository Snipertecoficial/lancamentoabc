-- IA de leads / n8n Tarefa 5 (Ruling R13): o n8n solta a posse da conversa sem responder.
-- Quando a pergunta do lead fica vazia (so figurinha, imagem ou tipo nao suportado), o 02 Conversa nao responde.
-- Sem esta funcao a posse venceria resposta_max_tentativas vezes e o banco marcaria ia_falhou e distribuiria.
-- Mesma semantica do token em atend_registrar_mensagem: so vale o token da posse atual (resposta_token) com a posse
-- aberta (resposta_tentativas > 0). Token diferente, posse ja fechada ou atendimento inexistente: false, nada muda.
-- Soltar: tentativas 0; responder_apos nulo, salvo se o lead escreveu depois do inicio da posse (resposta_pega_em):
-- ai reagenda para agora + agrupar_s, para essas mensagens ainda serem respondidas.

create or replace function public.atend_conversa_soltar(p_atendimento uuid, p_token int)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_at public.atend_atendimentos;
begin
  select * into v_at from public.atend_atendimentos a where a.id = p_atendimento for update;
  if not found or p_token is null or v_at.resposta_token <> p_token or v_at.resposta_tentativas = 0 then
    return false;
  end if;

  update public.atend_atendimentos a
    set resposta_tentativas = 0,
        responder_apos = case
          when exists (select 1 from public.atend_mensagens m
                       where m.atendimento_id = a.id and m.direcao = 'entrada' and m.autor = 'lead'
                         and m.criado_em > a.resposta_pega_em)
          then now() + make_interval(secs => (public.atend_cfg()).agrupar_s)
        end
    where a.id = p_atendimento;
  return true;
end $$;

revoke execute on function public.atend_conversa_soltar(uuid, int) from public, anon, authenticated;
grant execute on function public.atend_conversa_soltar(uuid, int) to n8n_atend, service_role;
