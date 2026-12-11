// Attendance events (atend_eventos) as plain Portuguese sentences for the manager's timeline.
// Events carry no personal data, and only fields that exist in the event are used: never invent text.
import { STATUS_LABEL } from "./atend";

const FIXED = {
  entrada_registrada: "Entrada registrada",
  entrada_repetida: "O cliente voltou a entrar em contato",
  prioritario: "Atendimento marcado como prioritário",
  distribuicao_pedida: "Distribuição pedida",
  distribuicao_pausada: "Distribuição pausada (fora do horário)",
  distribuicao_retomada: "Distribuição retomada",
  ciclo_reiniciado: "Novo ciclo de distribuição iniciado",
  aguardando_corretor: "Aguardando um corretor ficar livre",
  fora_do_horario: "Fora do horário de operação",
  retorno_mesmo_corretor: "O lead voltou ao mesmo corretor",
  redistribuido: "Lead redistribuído para outro corretor",
  devolvido_roleta: "Gestor devolveu o lead à roleta",
  convite_enviado: "Convite enviado a um corretor",
  convite_aceito: "Corretor aceitou o convite",
  convite_recusado: "Corretor recusou o convite",
  convite_expirado: "Convite expirou sem resposta",
  convite_nao_entregue: "Convite não chegou ao corretor",
  comprovacao_recebida: "Print do primeiro contato recebido",
  comprovacao_em_revisao: "Print enviado para revisão do gestor",
  comprovacao_sem_efeito: "Pedido de print sem efeito",
  falha_registrada: "Gestor registrou falha de atendimento",
  atendimento_assumido: "Gestor atribuiu o atendimento a um corretor",
  lacuna: "A IA registrou uma pergunta sem resposta",
  ia_falhou: "A IA não conseguiu responder",
  alerta_repetido: "Alerta ao gestor repetido",
  saida_enviada: "Mensagem enviada",
  saida_falhou: "Falha ao enviar mensagem",
  saida_obsoleta: "Mensagem descartada por perder a validade",
  saida_parada: "Envio de mensagem interrompido",
  saida_marcar_ignorado: "Mensagem marcada como ignorada",
  erro_varredura: "Erro na rotina automática de distribuição",
  conta_vinculada: "Conta vinculada a um corretor",
  conta_desvinculada: "Conta desvinculada de um corretor",
  corretor_salvo: "Cadastro de corretor salvo",
  corretores_reordenados: "Ordem dos corretores alterada",
  config_alterada: "Configuração alterada",
  lacuna_respondida: "Pergunta sem resposta foi respondida",
};

const DECISAO = { aprovada: "Gestor aprovou o print", rejeitada: "Gestor rejeitou o print" };
const REVISAO = { confirmada: "Ocorrência confirmada pelo gestor", descartada: "Ocorrência descartada pelo gestor" };

const own = (o, k) => (Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined);
const isNum = (v) => typeof v === "number" && Number.isFinite(v);
const status = (s) => (typeof s === "string" && s ? own(STATUS_LABEL, s) || s : "");

const ATOR = { gestor: "Gestor", corretor: "Corretor" };

// `ator` (column of atend_eventos) is optional: only "marco" uses it, to say who marked.
export function rotuloEvento(tipo, dados, ator) {
  if (typeof tipo !== "string" || !tipo) return "—";
  const d = dados && typeof dados === "object" ? dados : {};
  if (own(FIXED, tipo)) return FIXED[tipo];
  switch (tipo) {
    case "ciclo_sem_aceite":
      return isNum(d.ciclo) ? `Ninguém aceitou o lead no ciclo ${d.ciclo}` : "Ninguém aceitou o lead neste ciclo";
    case "status_alterado": {
      const de = status(d.de);
      const para = status(d.para);
      return de && para ? `Status: ${de} → ${para}` : "Status alterado";
    }
    case "marco": {
      const m = status(d.marco);
      const quem = own(ATOR, ator);
      if (!m) return "Marco registrado";
      return quem ? `${quem} marcou: ${m}` : `Marcado como: ${m}`;
    }
    case "comprovacao_decidida":
      return own(DECISAO, d.decisao) || "Gestor decidiu sobre o print";
    case "ocorrencia_revisada":
      return own(REVISAO, d.status) || "Ocorrência revisada pelo gestor";
    default:
      return tipo;
  }
}
