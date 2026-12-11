import { STATUS_LABEL, OCORRENCIA_LABEL, OCORRENCIA_STATUS_LABEL, formatDuracao, traduzirErro, paresInteresse } from "../lib/atend";

test("status labels cover the 9 statuses in Portuguese", () => {
  expect(STATUS_LABEL).toEqual({
    novo: "Novo",
    em_conversa: "Em conversa",
    distribuindo: "Distribuindo",
    prioritario: "Prioritário",
    aceito: "Aceito",
    comprovado: "Contato comprovado",
    cliente_respondeu: "Cliente respondeu",
    concluido: "Concluído",
    encerrado_auto: "Encerrado (sem atividade)",
  });
});

test("ocorrencia labels", () => {
  expect(Object.values(OCORRENCIA_LABEL)).toEqual(["Não aceitou", "Recusou", "Não mandou o print", "Print inválido", "Falha de atendimento"]);
  expect(Object.values(OCORRENCIA_STATUS_LABEL)).toEqual(["Registrada", "Pendente de revisão", "Confirmada", "Descartada"]);
});

describe("formatDuracao", () => {
  test.each([
    [null, "—"],
    [undefined, "—"],
    [0, "0 s"],
    [45, "45 s"],
    [59, "59 s"],
    [60, "1 min 00 s"],
    [185, "3 min 05 s"],
    [3599, "59 min 59 s"],
    [3600, "1 h 00 min"],
    [4320, "1 h 12 min"],
  ])("%p -> %p", (s, out) => {
    expect(formatDuracao(s)).toBe(out);
  });
});

describe("traduzirErro", () => {
  test("42501 -> permission", () => {
    expect(traduzirErro({ code: "42501", message: "x" })).toBe("Você não tem permissão para esta ação.");
  });
  test("23505 -> duplicate WhatsApp", () => {
    expect(traduzirErro({ code: "23505" })).toBe("Já existe um corretor com esse WhatsApp.");
  });
  test("22023 -> database message with the first letter capitalised", () => {
    expect(traduzirErro({ code: "22023", message: "atendimento já foi devolvido" })).toBe("Atendimento já foi devolvido");
  });
  test("22023 strips the internal atend_xxx: prefix", () => {
    expect(traduzirErro({ code: "22023", message: "atend_marcar: algo novo" })).toBe("Algo novo");
  });
  test("22023 known messages map to accented Portuguese", () => {
    expect(traduzirErro({ code: "22023", message: "atend_marcar: comprovacao pendente" })).toBe("Envie o print do primeiro contato antes de concluir.");
    expect(traduzirErro({ code: "22023", message: "atend_marcar: atendimento inexistente, sem dono ou encerrado" })).toBe("Este atendimento não está mais com você ou já foi encerrado.");
  });
  test("no code -> connection message", () => {
    expect(traduzirErro({ message: "Failed to fetch" })).toBe("Sem conexão com o servidor. Tente de novo.");
    expect(traduzirErro(new TypeError("Failed to fetch"))).toBe("Sem conexão com o servidor. Tente de novo.");
    expect(traduzirErro(null)).toBe("Sem conexão com o servidor. Tente de novo.");
  });
  test("other codes -> generic", () => {
    expect(traduzirErro({ code: "XX000", message: "boom" })).toBe("Não foi possível concluir. Tente de novo.");
  });
});

describe("traduzirErro: ações do gestor (corridas)", () => {
  test.each([
    ["atend_devolver_roleta: atendimento inexistente, sem dono ou fora de andamento", "Este atendimento não está mais em andamento com um corretor."],
    ["atend_devolver_roleta: observacao obrigatoria", "Escreva a observação."],
    ["atend_assumir: corretor inexistente ou inativo", "Este corretor não está mais ativo."],
    ["atend_assumir: atendimento inexistente ou encerrado", "Este atendimento não existe ou já foi encerrado."],
    ["atend_registrar_falha: atendimento inexistente ou sem dono", "Este atendimento não existe ou está sem corretor."],
    ["atend_revisar_comprovacao: comprovacao inexistente", "Esta comprovação não existe mais."],
    ["atend_revisar_comprovacao: comprovacao ja decidida", "Esta comprovação já foi decidida."],
    ["atend_revisar_ocorrencia: ocorrencia inexistente", "Esta ocorrência não existe mais."],
    ["Atendimento nao encontrado", "Atendimento não encontrado."],
  ])("%s", (message, esperado) => {
    expect(traduzirErro({ code: "22023", message })).toBe(esperado);
  });
});

describe("paresInteresse", () => {
  test("mantém só pares com valor, com rótulo legível", () => {
    expect(paresInteresse({ dormitorios_min: 3, vagas: "", fumante: false, extras: ["a", " ", "b"], aninhado: { x: 1 }, nulo: null }))
      .toEqual([["Dormitorios min", "3"], ["Fumante", "Não"], ["Extras", "a, b"]]);
  });
  test("null, lista e texto viram lista vazia", () => {
    expect(paresInteresse(null)).toEqual([]);
    expect(paresInteresse([1])).toEqual([]);
    expect(paresInteresse("x")).toEqual([]);
  });
});
