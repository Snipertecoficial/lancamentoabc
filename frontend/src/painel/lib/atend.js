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
  "comprovacao ja decidida": "Este print já foi decidido ou ficou sem efeito.",
  "redistribuir so vale ao rejeitar": "Só é possível redistribuir ao rejeitar o print.",
  "decisao deve ser aprovada ou rejeitada": "Escolha aprovar ou rejeitar.",
  "ocorrencia inexistente": "Esta ocorrência não existe mais.",
  "status deve ser confirmada ou descartada": "Escolha confirmar ou descartar.",
  "Atendimento nao encontrado": "Atendimento não encontrado.",
  // Broker registration and access accounts.
  "nome deve ter de 2 a 80 caracteres": "O nome deve ter de 2 a 80 caracteres.",
  "WhatsApp fora do formato E.164": "Informe o WhatsApp com + e código do país, só números. Ex.: +5511940383680.",
  "nome e WhatsApp sao obrigatorios": "Informe o nome e o WhatsApp.",
  "corretor inexistente": "Este corretor não existe mais.",
  "ids repetidos ou nulos": "A lista de corretores mudou. Recarregue a página e tente de novo.",
  "Papel invalido": "Escolha o papel: gestor ou corretor.",
  "Corretor exige o cadastro do corretor": "Escolha o corretor desta conta.",
  "Gestor nao leva cadastro de corretor": "Conta de gestor não é ligada a um corretor.",
  "Conta nao encontrada: crie a conta no Supabase Auth primeiro": "Conta não encontrada. Crie a conta no Supabase (Authentication → Add user) primeiro.",
  "Esta conta ja e admin": "Esta conta já é admin.",
  "Corretor nao encontrado": "Corretor não encontrado.",
  "Este corretor ja esta ligado a outra conta": "Este corretor já está ligado a outra conta.",
  "Conta sem acesso ao painel": "Esta conta já não tem acesso ao painel.",
  "Conta admin nao pode ser desligada aqui": "Conta admin não pode ser desligada aqui.",
  // Schedule validator (database trigger), prefix "atend:".
  "horario invalido (esperado objeto por dia)": "Horário inválido: esperado um objeto com os dias.",
  "horario invalido (dia ou faixas)": "Horário inválido: dia desconhecido ou faixas mal formadas.",
  'horario invalido (faixa deve ser ["HH:MM","HH:MM"])': "Horário inválido: cada faixa deve ter início e fim no formato HH:MM.",
  "horario invalido (hora fora do formato HH:MM)": "Horário inválido: use HH:MM, de 00:00 a 23:59 (o fim pode ser 24:00).",
  "horario invalido (inicio deve ser antes do fim)": "Horário inválido: o início deve ser antes do fim.",
  "horario de operacao sem nenhuma janela": "O horário de operação precisa de pelo menos uma faixa.",
  // Operation settings (atend_config_salvar) and knowledge gaps (atend_lacuna_responder).
  "entrada invalida": "Os dados enviados são inválidos. Recarregue a página e tente de novo.",
  "campo nao permitido": "A configuração tem um campo que não pode ser alterado aqui.",
  "gestores_whatsapp deve ser uma lista": "A lista de gestores é inválida. Recarregue a página e tente de novo.",
  "numero de gestor fora do formato E.164": "Há um WhatsApp de gestor fora do formato. Use + e código do país, só números. Ex.: +5511940383680.",
  "a resposta deve ter de 3 a 4000 caracteres": "A resposta deve ter de 3 a 4000 caracteres.",
  "lacuna inexistente": "Esta pergunta não existe mais.",
};

// "<chave> deve ser um inteiro de A a B" (atend_config_salvar): the limits come inside the message.
const CAMPO_CONFIG = {
  prazo_aceite_s: "O prazo de aceite",
  prazo_comprovacao_s: "O prazo de comprovação",
  max_ciclos: "O máximo de ciclos",
  pausa_ciclo_s: "A pausa entre ciclos",
  retorno_mesmo_corretor_dias: "O retorno ao mesmo corretor",
};
const LIMITE_CONFIG = /^(\w+) deve ser um inteiro de (\d+) a (\d+)$/;

// Supabase/PostgREST error -> message in Portuguese for the screen.
export function traduzirErro(error) {
  const code = error && error.code;
  if (!code) return "Sem conexão com o servidor. Tente de novo.";
  if (code === "42501") return "Você não tem permissão para esta ação.";
  if (code === "23505") return "Já existe um corretor com esse WhatsApp.";
  if (code === "22023" && error.message) {
    const msg = error.message.replace(/^atend(_\w+)?:\s*/, "");
    if (MENSAGEM_22023[msg]) return MENSAGEM_22023[msg];
    const lim = LIMITE_CONFIG.exec(msg);
    if (lim && CAMPO_CONFIG[lim[1]]) return `${CAMPO_CONFIG[lim[1]]} deve ser um número inteiro de ${lim[2]} a ${lim[3]}.`;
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
