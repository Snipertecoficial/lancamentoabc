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

export const ORIGEM_LABEL = { whatsapp: "WhatsApp", form: "Formulário", meta: "Meta", google: "Google" };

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
  // Manager actions (race between two managers, or the data changed since the page was loaded).
  "observacao obrigatoria": "Escreva a observação.",
  "atendimento inexistente, sem dono ou fora de andamento": "Este atendimento não está mais em andamento com um corretor.",
  "atendimento inexistente ou encerrado": "Este atendimento não existe ou já foi encerrado.",
  "atendimento inexistente ou sem dono": "Este atendimento não existe ou está sem corretor.",
  "corretor inexistente ou inativo": "Este corretor não está mais ativo.",
  "comprovacao inexistente": "Esta comprovação não existe mais.",
  "comprovacao ja decidida": "Esta comprovação já foi decidida.",
  "redistribuir so vale ao rejeitar": "Só é possível redistribuir ao rejeitar o print.",
  "decisao deve ser aprovada ou rejeitada": "Escolha aprovar ou rejeitar.",
  "ocorrencia inexistente": "Esta ocorrência não existe mais.",
  "status deve ser confirmada ou descartada": "Escolha confirmar ou descartar.",
  "Atendimento nao encontrado": "Atendimento não encontrado.",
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

// "dormitorios_min" -> "Dormitorios min"
const rotulo = (k) => { const s = String(k).replace(/_/g, " "); return s.charAt(0).toUpperCase() + s.slice(1); };

// A jsonb field (interesse, descricao_ia) comes as null or an object: keep only the [label, value] pairs that have a value.
export function paresInteresse(interesse) {
  if (!interesse || typeof interesse !== "object" || Array.isArray(interesse)) return [];
  return Object.entries(interesse).flatMap(([k, v]) => {
    let valor = v;
    if (Array.isArray(v)) valor = v.filter((x) => x !== null && x !== undefined && String(x).trim() !== "").join(", ");
    else if (typeof v === "boolean") valor = v ? "Sim" : "Não";
    else if (v && typeof v === "object") return [];
    if (valor === null || valor === undefined || String(valor).trim() === "") return [];
    return [[rotulo(k), String(valor)]];
  });
}
