// Weekly availability ("horario") in the jsonb the database validates (atend_validar_horario):
// { seg: [["08:00","18:00"], ...], ... }. null means "always available".
export const DIAS = [
  { key: "seg", label: "Segunda" },
  { key: "ter", label: "Terça" },
  { key: "qua", label: "Quarta" },
  { key: "qui", label: "Quinta" },
  { key: "sex", label: "Sexta" },
  { key: "sab", label: "Sábado" },
  { key: "dom", label: "Domingo" },
];

const INICIO = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;
const FIM = /^(([01][0-9]|2[0-3]):[0-5][0-9]|24:00)$/;

// "" when the range is valid; otherwise the message for the field. Same rules as the database.
export function erroFaixa(inicio, fim) {
  if (!INICIO.test(inicio || "") || !FIM.test(fim || "")) return "Use o formato HH:MM, de 00:00 a 23:59 (o fim pode ser 24:00).";
  if (inicio >= fim) return "O início deve ser antes do fim.";
  return "";
}

// First error found in the whole value, or "".
export function erroHorario(value) {
  if (value === null || value === undefined) return "";
  if (typeof value !== "object" || Array.isArray(value)) return "Horário inválido.";
  const dias = DIAS.map((d) => d.key);
  for (const [dia, faixas] of Object.entries(value)) {
    if (!dias.includes(dia) || !Array.isArray(faixas)) return "Horário inválido.";
    for (const f of faixas) {
      if (!Array.isArray(f) || f.length !== 2) return "Horário inválido.";
      const e = erroFaixa(f[0], f[1]);
      if (e) return e;
    }
  }
  return "";
}
