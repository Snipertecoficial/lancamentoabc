import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

const mockQueryOptions = [];
jest.mock("@tanstack/react-query", () => {
  const actual = jest.requireActual("@tanstack/react-query");
  return { ...actual, useQuery: (o) => { mockQueryOptions.push(o); return actual.useQuery(o); } };
});

const mockRpcCalls = [];
let mockRespond;
jest.mock("../supabase", () => ({
  supabase: {
    rpc(name, args) {
      mockRpcCalls.push({ name, args });
      return Promise.resolve().then(() => mockRespond({ rpc: name, args }));
    },
  },
}));

const ConfigPage = require("../pages/ConfigPage").default;

const GESTOR = "+5511940383680";
const GESTOR2 = "+5511988887777";
const CONFIG = {
  prazo_aceite_s: 60,
  prazo_comprovacao_s: 120,
  max_ciclos: 3,
  pausa_ciclo_s: 300,
  retorno_mesmo_corretor_dias: 7,
  horario_operacao: { seg: [["08:00", "18:00"]] },
  gestores_whatsapp: [GESTOR],
};

let R;
function defaultRespond(q) {
  const r = R.rpc[q.rpc];
  return (typeof r === "function" ? r(q.args) : r) || { data: null, error: null };
}
const rpcCalls = (name) => mockRpcCalls.filter((c) => c.name === name);
const salvos = () => rpcCalls("atend_config_salvar").map((c) => c.args.p);

let root, container, client;
async function flush() {
  for (let i = 0; i < 5; i += 1) {
    // eslint-disable-next-line no-await-in-loop
    await act(async () => { await new Promise((r) => setTimeout(r, 0)); });
  }
}
async function mount() {
  client = new QueryClient({ defaultOptions: { queries: { retry: false, gcTime: 0 } } });
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => {
    root.render(<QueryClientProvider client={client}><ConfigPage /></QueryClientProvider>);
  });
  await flush();
}
beforeEach(() => {
  mockRpcCalls.length = 0;
  mockQueryOptions.length = 0;
  R = { rpc: { atend_config_ler: { data: CONFIG, error: null }, atend_config_salvar: { data: null, error: null } } };
  mockRespond = defaultRespond;
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  client.clear();
  jest.restoreAllMocks();
});

const text = () => container.textContent;
// Lookups assert that the element exists, so a missing feature fails by assertion, not by TypeError.
const achar = (el, nome) => { expect(el ? "existe" : `${nome} ausente`).toBe("existe"); return el; };
const btn = (label) => [...container.querySelectorAll("button")].find((b) => b.textContent === label);
const byAria = (label) => container.querySelector(`[aria-label="${label}"]`);
const field = (label) => achar([...container.querySelectorAll("label")].find((l) => l.textContent.trim() === label), `campo ${label}`).control;
async function click(el) { achar(el, "elemento do clique"); await act(async () => { el.click(); }); await flush(); }
async function type(el, value) {
  achar(el, "campo");
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(el, value);
    el.dispatchEvent(new Event("input", { bubbles: true }));
  });
}
const aviso = () => achar(container.querySelector('[data-testid="aviso-acao"]'), "aviso");

const CAMPOS = [
  ["Prazo de aceite (segundos)", "60", "10", "300"],
  ["Prazo de comprovação (segundos)", "120", "30", "600"],
  ["Máximo de ciclos", "3", "1", "10"],
  ["Pausa entre ciclos (segundos)", "300", "60", "3600"],
  ["Retorno ao mesmo corretor (dias)", "7", "1", "90"],
];

describe("carregamento", () => {
  test("mostra os sete campos com os valores atuais, limites e explicação curta", async () => {
    await mount();
    CAMPOS.forEach(([label, valor, min, max]) => {
      const el = field(label);
      expect(el.type).toBe("number");
      expect(el.value).toBe(valor);
      expect(el.min).toBe(min);
      expect(el.max).toBe(max);
      expect(el.getAttribute("aria-describedby")).toBeTruthy();
      expect(document.getElementById(el.getAttribute("aria-describedby")).textContent.length).toBeGreaterThan(10);
    });
    expect(achar(byAria("Segunda faixa 1 início"), "faixa").value).toBe("08:00");
    expect(achar(byAria("WhatsApp do gestor 1"), "gestor 1").value).toBe(GESTOR);
    expect(text()).not.toMatch(/undefined|NaN|null/);
  });

  test("lê pela rpc atend_config_ler e atualiza a cada 20 s sem segundo plano", async () => {
    await mount();
    expect(rpcCalls("atend_config_ler")).toHaveLength(1);
    mockQueryOptions.forEach((o) => {
      expect(o.refetchInterval).toBe(20_000);
      expect(o.refetchIntervalInBackground).toBe(false);
    });
  });

  test("erro ao carregar mostra o LoadError", async () => {
    R.rpc.atend_config_ler = { data: null, error: { message: "boom" } };
    await mount();
    expect(achar(container.querySelector('[role="alert"]'), "alerta").textContent).toContain("Não foi possível carregar a configuração.");
    expect(btn("Salvar")).toBeUndefined();
  });

  test("o WhatsApp dos gestores não vai para a chave da consulta", async () => {
    await mount();
    expect(JSON.stringify(mockQueryOptions.map((o) => o.queryKey))).not.toContain("+55");
  });
});

describe("avisos de campo vazio", () => {
  test("sem horário de operação: a roleta funciona 24 h", async () => {
    R.rpc.atend_config_ler = { data: { ...CONFIG, horario_operacao: null }, error: null };
    await mount();
    expect(text()).toContain("Sem horário definido: a roleta funciona 24 h");
    expect(text()).toContain("Sempre aberta (24 h)");
  });

  test("com horário definido o aviso não aparece", async () => {
    await mount();
    expect(text()).not.toContain("a roleta funciona 24 h");
  });

  test("sem gestores: ninguém recebe os alertas do vigia", async () => {
    R.rpc.atend_config_ler = { data: { ...CONFIG, gestores_whatsapp: [] }, error: null };
    await mount();
    expect(text()).toContain("Nenhum gestor vai receber os alertas do vigia.");
  });

  test("com gestores o aviso não aparece", async () => {
    await mount();
    expect(text()).not.toContain("Nenhum gestor vai receber");
  });
});

describe("validação", () => {
  test.each([
    ["Prazo de aceite (segundos)", "9", "de 10 a 300"],
    ["Prazo de aceite (segundos)", "301", "de 10 a 300"],
    ["Máximo de ciclos", "0", "de 1 a 10"],
    ["Pausa entre ciclos (segundos)", "3601", "de 60 a 3600"],
    ["Retorno ao mesmo corretor (dias)", "91", "de 1 a 90"],
    ["Prazo de comprovação (segundos)", "", "de 30 a 600"],
    ["Máximo de ciclos", "2.5", "de 1 a 10"],
  ])("%s = '%s' bloqueia o salvar com mensagem e não chama a rpc", async (label, valor, faixa) => {
    await mount();
    await type(field(label), valor);
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(0);
    const el = field(label);
    expect(el.getAttribute("aria-invalid")).toBe("true");
    expect(achar(document.getElementById(`${el.id}-erro`), "erro do campo").textContent).toContain(faixa);
  });

  test("WhatsApp de gestor fora do E.164 bloqueia com mensagem", async () => {
    await mount();
    await type(byAria("WhatsApp do gestor 1"), "11940383680");
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(0);
    expect(text()).toContain("Informe o WhatsApp com + e código do país, só números. Ex.: +5511940383680.");
  });

  test("horário de operação sem nenhuma faixa bloqueia com mensagem", async () => {
    await mount();
    await click(byAria("Remover faixa 1 de Segunda"));
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(0);
    expect(text()).toContain("O horário de operação precisa de pelo menos uma faixa.");
  });

  test("faixa com hora inválida bloqueia o salvar", async () => {
    await mount();
    await type(byAria("Segunda faixa 1 fim"), "7");
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(0);
    expect(text()).toContain("Corrija o horário de operação");
  });
});

describe("salvar", () => {
  test("envia só os campos alterados, como inteiros", async () => {
    await mount();
    await type(field("Prazo de aceite (segundos)"), "90");
    await type(field("Máximo de ciclos"), "5");
    await click(btn("Salvar"));
    expect(salvos()).toEqual([{ prazo_aceite_s: 90, max_ciclos: 5 }]);
    expect(typeof salvos()[0].prazo_aceite_s).toBe("number");
  });

  test("campo alterado e devolvido ao valor original não vai no jsonb", async () => {
    await mount();
    await type(field("Prazo de aceite (segundos)"), "90");
    await type(field("Prazo de aceite (segundos)"), "60");
    await type(field("Máximo de ciclos"), "4");
    await click(btn("Salvar"));
    expect(salvos()).toEqual([{ max_ciclos: 4 }]);
  });

  test("sem nenhuma alteração não chama a rpc e avisa", async () => {
    await mount();
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(0);
    expect(aviso().textContent).toContain("Nada foi alterado");
  });

  test("gestores: adicionar e remover envia a lista completa", async () => {
    await mount();
    await click(btn("Adicionar gestor"));
    await type(byAria("WhatsApp do gestor 2"), "+55 (11) 98888-7777");
    R.rpc.atend_config_ler = { data: { ...CONFIG, gestores_whatsapp: [GESTOR, GESTOR2] }, error: null };
    await click(btn("Salvar"));
    expect(salvos()).toEqual([{ gestores_whatsapp: [GESTOR, GESTOR2] }]);
    await click(byAria("Remover gestor 1"));
    await click(btn("Salvar"));
    expect(salvos()[1]).toEqual({ gestores_whatsapp: [GESTOR2] });
  });

  test("remover o último gestor envia lista vazia e mostra o aviso", async () => {
    await mount();
    await click(byAria("Remover gestor 1"));
    expect(text()).toContain("Nenhum gestor vai receber os alertas do vigia.");
    await click(btn("Salvar"));
    expect(salvos()).toEqual([{ gestores_whatsapp: [] }]);
  });

  test("horário: editar uma faixa envia o jsonb novo; 'Sempre aberta' envia null", async () => {
    await mount();
    await type(byAria("Segunda faixa 1 fim"), "20:00");
    await click(btn("Salvar"));
    expect(salvos()[0]).toEqual({ horario_operacao: { seg: [["08:00", "20:00"]] } });
    const sempre = [...container.querySelectorAll("input[type=checkbox]")].find((c) => c.parentElement.textContent.includes("Sempre aberta (24 h)"));
    await click(sempre);
    await click(btn("Salvar"));
    expect(salvos()[1]).toEqual({ horario_operacao: null });
  });

  test("sucesso: aviso no nível da página e a configuração é lida de novo", async () => {
    await mount();
    await type(field("Máximo de ciclos"), "4");
    R.rpc.atend_config_ler = { data: { ...CONFIG, max_ciclos: 4 }, error: null };
    await click(btn("Salvar"));
    expect(aviso().textContent).toContain("Configuração salva");
    expect(rpcCalls("atend_config_ler").length).toBeGreaterThanOrEqual(2);
    expect(field("Máximo de ciclos").value).toBe("4");
    // The new baseline is the saved value: saving again with no edit sends nothing.
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(1);
  });

  test("não registra o WhatsApp dos gestores no console", async () => {
    const spies = ["log", "info", "warn", "error"].map((m) => jest.spyOn(console, m).mockImplementation(() => {}));
    await mount();
    await click(byAria("Remover gestor 1"));
    await click(btn("Salvar"));
    spies.forEach((s) => s.mock.calls.forEach((args) => expect(JSON.stringify(args)).not.toContain("+5511")));
  });
});

describe("erro do banco", () => {
  test("22023 de limite aparece traduzido e os valores digitados ficam", async () => {
    R.rpc.atend_config_salvar = { data: null, error: { code: "22023", message: "atend_config_salvar: prazo_aceite_s deve ser um inteiro de 10 a 300" } };
    await mount();
    await type(field("Prazo de aceite (segundos)"), "90");
    await click(btn("Salvar"));
    const a = achar(container.querySelector('[role="alert"][data-testid="aviso-acao"]'), "alerta");
    expect(a.textContent).toContain("O prazo de aceite deve ser um número inteiro de 10 a 300.");
    expect(text()).not.toContain("atend_config_salvar");
    expect(field("Prazo de aceite (segundos)").value).toBe("90");
  });

  test("22023 de horário sem janela aparece traduzido", async () => {
    R.rpc.atend_config_salvar = { data: null, error: { code: "22023", message: "atend: horario de operacao sem nenhuma janela" } };
    await mount();
    await type(field("Máximo de ciclos"), "4");
    await click(btn("Salvar"));
    expect(achar(container.querySelector('[role="alert"]'), "alerta").textContent).toContain("O horário de operação precisa de pelo menos uma faixa.");
  });

  test("42501 aparece como falta de permissão", async () => {
    R.rpc.atend_config_salvar = { data: null, error: { code: "42501", message: "atend_config_salvar: acesso negado" } };
    await mount();
    await type(field("Máximo de ciclos"), "4");
    await click(btn("Salvar"));
    expect(achar(container.querySelector('[role="alert"]'), "alerta").textContent).toContain("Você não tem permissão para esta ação.");
  });
});

describe("refetch em segundo plano", () => {
  const refetch = async () => { await act(async () => { await client.refetchQueries({ queryKey: ["atend_config_ler"] }); }); await flush(); };

  test("refetch que falha não troca o form pelo LoadError nem apaga o que foi digitado", async () => {
    await mount();
    await type(field("Máximo de ciclos"), "6");
    R.rpc.atend_config_ler = { data: null, error: { message: "boom" } };
    await refetch();
    expect(container.querySelector('[role="alert"]')).toBeNull();
    expect(field("Máximo de ciclos").value).toBe("6");
    expect(btn("Salvar")).toBeDefined();
  });

  test("config diferente no refetch: avisa, mantém a edição e 'Recarregar' refaz o baseline", async () => {
    await mount();
    expect(text()).not.toContain("A configuração mudou em outra sessão.");
    await type(field("Máximo de ciclos"), "6");
    R.rpc.atend_config_ler = { data: { ...CONFIG, prazo_aceite_s: 120 }, error: null };
    await refetch();
    expect(achar(container.querySelector('[data-testid="aviso-mudou"]'), "aviso de mudança").textContent).toContain("A configuração mudou em outra sessão.");
    expect(field("Máximo de ciclos").value).toBe("6");
    expect(field("Prazo de aceite (segundos)").value).toBe("60");
    await click(btn("Recarregar"));
    expect(container.querySelector('[data-testid="aviso-mudou"]')).toBeNull();
    expect(field("Prazo de aceite (segundos)").value).toBe("120");
    expect(field("Máximo de ciclos").value).toBe("3");
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(0);
  });

  test("refetch com a mesma config não mostra o aviso", async () => {
    await mount();
    await refetch();
    expect(container.querySelector('[data-testid="aviso-mudou"]')).toBeNull();
  });

  test("salvar com sucesso e o refetch seguinte falhando: o form mantém os valores salvos e não avisa nada", async () => {
    await mount();
    await type(field("Máximo de ciclos"), "4");
    R.rpc.atend_config_ler = { data: null, error: { message: "boom" } };
    await click(btn("Salvar"));
    expect(salvos()).toEqual([{ max_ciclos: 4 }]);
    expect(field("Máximo de ciclos").value).toBe("4");
    expect(container.querySelector('[data-testid="aviso-mudou"]')).toBeNull();
    expect(container.querySelector('[role="alert"]')).toBeNull();
    expect(aviso().textContent).toContain("Configuração salva");
    await click(btn("Salvar"));
    expect(rpcCalls("atend_config_salvar")).toHaveLength(1);
  });

  test("o próprio salvar não dispara o aviso de mudança", async () => {
    await mount();
    await type(field("Máximo de ciclos"), "4");
    R.rpc.atend_config_ler = { data: { ...CONFIG, max_ciclos: 4 }, error: null };
    await click(btn("Salvar"));
    expect(container.querySelector('[data-testid="aviso-mudou"]')).toBeNull();
  });
});
