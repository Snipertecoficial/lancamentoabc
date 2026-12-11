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
  test("22023 of atend_config_salvar and atend_lacuna_responder in Portuguese", () => {
    const t = (message) => traduzirErro({ code: "22023", message });
    expect(t("atend_config_salvar: prazo_aceite_s deve ser um inteiro de 10 a 300")).toBe("O prazo de aceite deve ser um número inteiro de 10 a 300.");
    expect(t("atend_config_salvar: retorno_mesmo_corretor_dias deve ser um inteiro de 1 a 90")).toBe("O retorno ao mesmo corretor deve ser um número inteiro de 1 a 90.");
    expect(t("atend_config_salvar: numero de gestor fora do formato E.164")).toBe("Há um WhatsApp de gestor fora do formato. Use + e código do país, só números. Ex.: +5511940383680.");
    expect(t("atend_config_salvar: gestores_whatsapp deve ser uma lista")).toBe("A lista de gestores é inválida. Recarregue a página e tente de novo.");
    expect(t("atend_config_salvar: entrada invalida")).toBe("Os dados enviados são inválidos. Recarregue a página e tente de novo.");
    expect(t("atend_config_salvar: campo nao permitido")).toBe("A configuração tem um campo que não pode ser alterado aqui.");
    expect(t("atend: horario de operacao sem nenhuma janela")).toBe("O horário de operação precisa de pelo menos uma faixa.");
    expect(t("atend_lacuna_responder: a resposta deve ter de 3 a 4000 caracteres")).toBe("A resposta deve ter de 3 a 4000 caracteres.");
    expect(t("atend_lacuna_responder: lacuna inexistente")).toBe("Esta pergunta não existe mais.");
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
    ["atend_revisar_comprovacao: comprovacao ja decidida", "Este print já foi decidido ou ficou sem efeito."],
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

describe("traduzirErro: corretores e contas de acesso", () => {
  test.each([
    ["atend_corretor_salvar: nome deve ter de 2 a 80 caracteres", "O nome deve ter de 2 a 80 caracteres."],
    ["atend_corretor_salvar: WhatsApp fora do formato E.164", "Informe o WhatsApp com + e código do país, só números. Ex.: +5511940383680."],
    ["atend_corretor_salvar: nome e WhatsApp sao obrigatorios", "Informe o nome e o WhatsApp."],
    ["atend_corretor_salvar: corretor inexistente", "Este corretor não existe mais."],
    ["atend_corretores_reordenar: corretor inexistente", "Este corretor não existe mais."],
    ["atend_corretores_reordenar: ids repetidos ou nulos", "A lista de corretores mudou. Recarregue a página e tente de novo."],
    ["Papel invalido", "Escolha o papel: gestor ou corretor."],
    ["Corretor exige o cadastro do corretor", "Escolha o corretor desta conta."],
    ["Gestor nao leva cadastro de corretor", "Conta de gestor não é ligada a um corretor."],
    ["Conta nao encontrada: crie a conta no Supabase Auth primeiro", "Conta não encontrada. Crie a conta no Supabase (Authentication → Add user) primeiro."],
    ["Esta conta ja e admin", "Esta conta já é admin."],
    ["Corretor nao encontrado", "Corretor não encontrado."],
    ["Este corretor ja esta ligado a outra conta", "Este corretor já está ligado a outra conta."],
    ["Conta sem acesso ao painel", "Esta conta já não tem acesso ao painel."],
    ["Conta admin nao pode ser desligada aqui", "Conta admin não pode ser desligada aqui."],
  ])("22023 %s", (message, esperado) => {
    expect(traduzirErro({ code: "22023", message })).toBe(esperado);
  });
});

describe("traduzirErro: validador de horário (prefixo atend:)", () => {
  test.each([
    ["atend: horario invalido (esperado objeto por dia)", "Horário inválido: esperado um objeto com os dias."],
    ["atend: horario invalido (dia ou faixas)", "Horário inválido: dia desconhecido ou faixas mal formadas."],
    ["atend: horario invalido (faixa deve ser [\"HH:MM\",\"HH:MM\"])", "Horário inválido: cada faixa deve ter início e fim no formato HH:MM."],
    ["atend: horario invalido (hora fora do formato HH:MM)", "Horário inválido: use HH:MM, de 00:00 a 23:59 (o fim pode ser 24:00)."],
    ["atend: horario invalido (inicio deve ser antes do fim)", "Horário inválido: o início deve ser antes do fim."],
    ["atend: horario de operacao sem nenhuma janela", "O horário de operação precisa de pelo menos uma faixa."],
  ])("22023 %s", (message, esperado) => {
    expect(traduzirErro({ code: "22023", message })).toBe(esperado);
  });
  test("prefixo atend_xxx: continua sendo removido", () => {
    expect(traduzirErro({ code: "22023", message: "atend_marcar: algo novo" })).toBe("Algo novo");
  });
});
