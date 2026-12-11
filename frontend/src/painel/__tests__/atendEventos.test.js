import { rotuloEvento } from "../lib/atendEventos";

const TIPOS_CONHECIDOS = [
  "entrada_registrada", "entrada_repetida", "status_alterado", "prioritario",
  "distribuicao_pedida", "distribuicao_pausada", "distribuicao_retomada", "aguardando_corretor", "fora_do_horario",
  "ciclo_reiniciado", "ciclo_sem_aceite", "retorno_mesmo_corretor", "redistribuido", "devolvido_roleta",
  "convite_enviado", "convite_aceito", "convite_recusado", "convite_expirado", "convite_nao_entregue",
  "comprovacao_recebida", "comprovacao_em_revisao", "comprovacao_decidida", "comprovacao_sem_efeito",
  "ocorrencia_revisada", "falha_registrada", "atendimento_assumido",
  "ia_falhou", "alerta_repetido", "marco", "lacuna",
  "saida_enviada", "saida_falhou", "saida_obsoleta", "saida_parada", "saida_marcar_ignorado",
  "erro_varredura",
  "conta_vinculada", "conta_desvinculada", "corretor_salvo", "corretores_reordenados", "config_alterada", "lacuna_respondida",
];

describe("rotuloEvento", () => {
  test("devolvido_roleta, conta_vinculada e status_alterado", () => {
    expect(rotuloEvento("devolvido_roleta", { corretor_anterior_id: "x", obs: "a" })).toBe("Gestor devolveu o lead à roleta");
    expect(rotuloEvento("conta_vinculada", { papel: "corretor", corretor_id: "x" })).toBe("Conta vinculada a um corretor");
    expect(rotuloEvento("status_alterado", { de: "aceito", para: "comprovado" })).toBe("Status: Aceito → Contato comprovado");
  });

  test("status_alterado sem dados ou com status novo não mostra undefined", () => {
    expect(rotuloEvento("status_alterado", null)).toBe("Status alterado");
    expect(rotuloEvento("status_alterado", { de: "aceito" })).toBe("Status alterado");
    expect(rotuloEvento("status_alterado", { de: "aceito", para: "arquivado" })).toBe("Status: Aceito → arquivado");
  });

  test("ciclo só aparece quando é número", () => {
    expect(rotuloEvento("ciclo_sem_aceite", { ciclo: 2 })).toBe("Ninguém aceitou o lead no ciclo 2");
    expect(rotuloEvento("ciclo_sem_aceite", {})).toBe("Ninguém aceitou o lead neste ciclo");
    expect(rotuloEvento("ciclo_sem_aceite", { ciclo: "x" })).toBe("Ninguém aceitou o lead neste ciclo");
  });

  test("decisões e revisões usam o valor do evento", () => {
    expect(rotuloEvento("comprovacao_decidida", { decisao: "aprovada" })).toBe("Gestor aprovou o print");
    expect(rotuloEvento("comprovacao_decidida", { decisao: "rejeitada" })).toBe("Gestor rejeitou o print");
    expect(rotuloEvento("comprovacao_decidida", {})).toBe("Gestor decidiu sobre o print");
    expect(rotuloEvento("ocorrencia_revisada", { status: "descartada" })).toBe("Ocorrência descartada pelo gestor");
    expect(rotuloEvento("ocorrencia_revisada", { status: "confirmada" })).toBe("Ocorrência confirmada pelo gestor");
    expect(rotuloEvento("ocorrencia_revisada", undefined)).toBe("Ocorrência revisada pelo gestor");
  });

  test("marco diz quem marcou e o quê; lacuna é da IA", () => {
    expect(rotuloEvento("marco", { marco: "cliente_respondeu" }, "corretor")).toBe("Corretor marcou: Cliente respondeu");
    expect(rotuloEvento("marco", { marco: "concluido" }, "gestor")).toBe("Gestor marcou: Concluído");
    expect(rotuloEvento("marco", { marco: "concluido" })).toBe("Marcado como: Concluído");
    expect(rotuloEvento("marco", {}, "corretor")).toBe("Marco registrado");
    expect(rotuloEvento("lacuna", { lacuna_id: 3 })).toBe("A IA registrou uma pergunta sem resposta");
  });

  test("tipo desconhecido mostra o próprio tipo", () => {
    expect(rotuloEvento("coisa_nova", { a: 1 })).toBe("coisa_nova");
    expect(rotuloEvento("", {})).toBe("—");
    expect(rotuloEvento(null, {})).toBe("—");
  });

  test.each(TIPOS_CONHECIDOS)("%s tem frase própria em português", (tipo) => {
    const frase = rotuloEvento(tipo, {});
    expect(frase).not.toBe(tipo);
    expect(frase).not.toMatch(/undefined|NaN|null|_/);
    expect(frase.length).toBeGreaterThan(5);
  });

  test("não monta texto com dado pessoal que venha no evento", () => {
    const frase = rotuloEvento("devolvido_roleta", { obs: "falei com Ana 11999998888", nome: "Ana" });
    expect(frase).not.toMatch(/Ana|9999/);
  });
});
