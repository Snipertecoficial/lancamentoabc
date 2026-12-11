// Labels and helpers shared by the attendance screens (manager and broker panels).

export const STATUS_LABEL = {
  novo: "Novo",
  em_conversa: "Em conversa",
  distribuindo: "Distribuindo",
  prioritario: "Prioritário",
  aceito: "Aceito",
  comprovado: "Contato comprovado",
  cliente_respondeu: "Cliente respondeu",
  concluido: "Concluído",
  encerrado_auto: "Encerrado (sem atividade)",
};

export const OCORRENCIA_LABEL = {
  nao_aceitou: "Não aceitou",
  recusou: "Recusou",
  nao_confirmou: "Não mandou o print",
  comprovacao_invalida: "Print inválido",
  falha_atendimento: "Falha de atendimento",
};

export const OCORRENCIA_STATUS_LABEL = {
  registrada: "Registrada",
  pendente_revisao: "Pendente de revisão",
  confirmada: "Confirmada",
  descartada: "Descartada",
};

const pad2 = (n) => String(n).padStart(2, "0");

// Seconds -> "45 s" | "3 min 05 s" | "1 h 12 min". No sample (null) is "—", never 0.
export function formatDuracao(s) {
  if (s === null || s === undefined || Number.isNaN(Number(s))) return "—";
  const total = Math.max(0, Math.round(Number(s)));
  if (total < 60) return `${total} s`;
  if (total < 3600) return `${Math.floor(total / 60)} min ${pad2(total % 60)} s`;
  return `${Math.floor(total / 3600)} h ${pad2(Math.floor((total % 3600) / 60))} min`;
}

// Known database messages (22023), without the internal "atend_xxx:" prefix, in Portuguese.
const MENSAGEM_22023 = {
  "comprovacao pendente": "Envie o print do primeiro contato antes de concluir.",
  "atendimento inexistente, sem dono ou encerrado": "Este atendimento não está mais com você ou já foi encerrado.",
};

// Supabase/PostgREST error -> message in Portuguese for the screen.
export function traduzirErro(error) {
  const code = error && error.code;
  if (!code) return "Sem conexão com o servidor. Tente de novo.";
  if (code === "42501") return "Você não tem permissão para esta ação.";
  if (code === "23505") return "Já existe um corretor com esse WhatsApp.";
  if (code === "22023" && error.message) {
    const msg = error.message.replace(/^atend_\w+:\s*/, "");
    if (MENSAGEM_22023[msg]) return MENSAGEM_22023[msg];
    return msg.charAt(0).toUpperCase() + msg.slice(1);
  }
  return "Não foi possível concluir. Tente de novo.";
}
