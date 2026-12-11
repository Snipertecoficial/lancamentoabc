import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
}), { virtual: true });

const mockQueryOptions = [];
jest.mock("@tanstack/react-query", () => {
  const actual = jest.requireActual("@tanstack/react-query");
  return { ...actual, useQuery: (o) => { mockQueryOptions.push(o); return actual.useQuery(o); } };
});

const mockQueries = [];
const mockRpcCalls = [];
let mockRespond;
jest.mock("../supabase", () => ({
  supabase: {
    from(table) {
      const q = { table, calls: [] };
      mockQueries.push(q);
      const b = new Proxy({}, {
        get(_, prop) {
          if (prop === "then") return (ok, ko) => Promise.resolve().then(() => mockRespond(q)).then(ok, ko);
          return (...args) => { q.calls.push([prop, ...args]); return b; };
        },
      });
      return b;
    },
    rpc(name, args) {
      mockRpcCalls.push({ name, args });
      return Promise.resolve().then(() => mockRespond({ rpc: name, args }));
    },
  },
}));

const ConhecimentoPage = require("../pages/ConhecimentoPage").default;

const ABERTAS = [
  { id: 7, pergunta: "Aceita financiamento pela Caixa?", ocorrencias: 5, estado: "aberta", resposta: null, atualizado_em: "2026-12-10T12:00:00Z" },
  { id: 9, pergunta: "Tem vaga para dois carros?", ocorrencias: 1, estado: "aberta", resposta: null, atualizado_em: "2026-12-10T13:00:00Z" },
];
const RESOLVIDAS = [
  { id: 3, pergunta: "O condomínio aceita pets?", ocorrencias: 2, estado: "resolvida", resposta: "Aceita pets de pequeno porte.", atualizado_em: "2026-12-09T15:30:00Z" },
  { id: 4, pergunta: "Qual o horário da portaria?", ocorrencias: 1, estado: "resolvida", resposta: "A portaria funciona 24 h.", atualizado_em: "2026-12-09T16:00:00Z" },
];
const DOCS = [
  { id: "d1", titulo: "Lacuna 4", fonte: "Painel", responsavel: "Gestora", valido_ate: "2099-01-01", atualizado_em: "2026-12-09T17:00:00Z" },
  { id: "d2", titulo: "Tabela de obras", fonte: "Planilha da construtora", responsavel: "Marcos", valido_ate: "2020-03-05", atualizado_em: "2026-11-01T10:00:00Z" },
];

let R;
function lacunas(q) {
  const estado = (q.calls.find((c) => c[0] === "eq" && c[1] === "estado") || [])[2];
  return estado === "aberta" ? R.abertas : R.resolvidas;
}
function defaultRespond(q) {
  if (q.rpc) {
    const r = R.rpc[q.rpc];
    return (typeof r === "function" ? r(q.args) : r) || { data: null, error: null };
  }
  if (q.table === "atend_lacunas") return lacunas(q);
  return R.docs;
}
const rpcCalls = (name) => mockRpcCalls.filter((c) => c.name === name);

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
    root.render(<QueryClientProvider client={client}><ConhecimentoPage /></QueryClientProvider>);
  });
  await flush();
}
beforeEach(() => {
  mockQueries.length = 0;
  mockRpcCalls.length = 0;
  mockQueryOptions.length = 0;
  R = {
    abertas: { data: ABERTAS, error: null },
    resolvidas: { data: RESOLVIDAS, error: null },
    docs: { data: DOCS, error: null },
    rpc: { atend_lacuna_responder: { data: null, error: null } },
  };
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
const painel = (label) => achar(container.querySelector(`section[aria-label="${label}"]`), `painel ${label}`);
const btn = (label, within = container) => [...within.querySelectorAll("button")].find((b) => b.textContent === label);
const item = (id) => painel("Perguntas sem resposta").querySelector(`li[data-lacuna="${id}"]`);
const resp = (id) => painel("Respondidas").querySelector(`li[data-lacuna="${id}"]`);
async function click(el) { achar(el, "elemento do clique"); await act(async () => { el.click(); }); await flush(); }
async function type(el, value) {
  achar(el, "campo");
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(el, value);
    el.dispatchEvent(new Event("input", { bubbles: true }));
  });
}
const campo = (id) => achar(achar(item(id), `lacuna ${id}`).querySelector("textarea"), "resposta");

describe("perguntas sem resposta", () => {
  test("lista só as abertas, da mais frequente para a menos, com as ocorrências", async () => {
    await mount();
    const q = achar(mockQueries.find((x) => x.table === "atend_lacunas" && x.calls.some((c) => c[0] === "eq" && c[2] === "aberta")), "consulta das abertas");
    expect(q.calls).toContainEqual(["eq", "estado", "aberta"]);
    expect(q.calls).toContainEqual(["order", "ocorrencias", { ascending: false }]);
    expect(painel("Perguntas sem resposta").textContent).toContain("Aceita financiamento pela Caixa?");
    expect(achar(item(7), "lacuna 7").textContent).toContain("5 vezes");
    expect(achar(item(9), "lacuna 9").textContent).toContain("1 vez");
    expect(achar(item(9), "lacuna 9").textContent).not.toContain("1 vezes");
    expect(text()).not.toMatch(/undefined|NaN|null/);
  });

  test("seleciona só colunas leves, sem o embedding", async () => {
    await mount();
    const selects = mockQueries.map((q) => q.calls.find((c) => c[0] === "select")).filter(Boolean);
    expect(selects.length).toBeGreaterThanOrEqual(3);
    selects.forEach((c) => expect(c[1]).not.toMatch(/embedding|\*/));
  });

  test("responder chama a rpc com a resposta sem espaços nas pontas e a lacuna sai das abertas", async () => {
    await mount();
    R.abertas = { data: [ABERTAS[1]], error: null };
    R.resolvidas = { data: [{ ...ABERTAS[0], estado: "resolvida", resposta: "Aceita." }, ...RESOLVIDAS], error: null };
    await type(campo(7), "  Aceita, com entrada de 20%.  ");
    await click(btn("Salvar resposta", item(7)));
    expect(rpcCalls("atend_lacuna_responder")).toEqual([
      { name: "atend_lacuna_responder", args: { p_lacuna: 7, p_resposta: "Aceita, com entrada de 20%." } },
    ]);
    expect(item(7)).toBeNull();
    expect(item(9)).not.toBeNull();
    expect(resp(7).textContent).toContain("Aceita financiamento pela Caixa?");
  });

  test("o aviso de sucesso fica no nível da página e sobrevive ao recarregamento", async () => {
    await mount();
    R.abertas = { data: [ABERTAS[1]], error: null };
    await type(campo(7), "Aceita.");
    await click(btn("Salvar resposta", item(7)));
    const aviso = achar(container.querySelector('[data-testid="aviso-acao"]'), "aviso");
    expect(aviso.textContent).toContain("Resposta salva");
    expect(aviso.closest("li")).toBeNull();
    expect(aviso.closest('section[aria-label="Perguntas sem resposta"]')).toBeNull();
  });

  test("resposta curta demais bloqueia com mensagem e não chama a rpc", async () => {
    await mount();
    await type(campo(7), "  ab  ");
    await click(btn("Salvar resposta", item(7)));
    expect(rpcCalls("atend_lacuna_responder")).toHaveLength(0);
    expect(achar(item(7), "lacuna 7").textContent).toContain("A resposta deve ter de 3 a 4000 caracteres.");
  });

  test("resposta longa demais bloqueia a mesma forma", async () => {
    await mount();
    await type(campo(7), "x".repeat(4001));
    await click(btn("Salvar resposta", item(7)));
    expect(rpcCalls("atend_lacuna_responder")).toHaveLength(0);
    expect(achar(item(7), "lacuna 7").textContent).toContain("A resposta deve ter de 3 a 4000 caracteres.");
  });

  test("erro 22023 do banco aparece traduzido, no aviso da página, e o texto digitado fica", async () => {
    R.rpc.atend_lacuna_responder = { data: null, error: { code: "22023", message: "atend_lacuna_responder: lacuna inexistente" } };
    await mount();
    await type(campo(7), "Aceita.");
    await click(btn("Salvar resposta", item(7)));
    const aviso = achar(container.querySelector('[role="alert"][data-testid="aviso-acao"]'), "alerta");
    expect(aviso.textContent).toContain("Esta pergunta não existe mais.");
    expect(text()).not.toContain("lacuna_responder");
    expect(campo(7).value).toBe("Aceita.");
  });

  test("sem perguntas abertas: estado vazio", async () => {
    R.abertas = { data: [], error: null };
    await mount();
    expect(painel("Perguntas sem resposta").textContent).toContain("Nenhuma pergunta sem resposta.");
  });
});

describe("respondidas", () => {
  test("selo 'Aguardando ingestão' só quando não há documento com o título 'Lacuna <id>'", async () => {
    await mount();
    const bloco = painel("Respondidas");
    expect(bloco.textContent).toContain("O condomínio aceita pets?");
    expect(bloco.textContent).toContain("Aceita pets de pequeno porte.");
    expect(achar(resp(3), "respondida 3").textContent).toContain("Aguardando ingestão");
    expect(achar(resp(4), "respondida 4").textContent).not.toContain("Aguardando ingestão");
  });

  test("o selo não some quando o refetch dos documentos falha", async () => {
    await mount();
    R.docs = { data: null, error: { message: "boom" } };
    await act(async () => { await client.refetchQueries({ queryKey: ["atend_conhecimento"] }); });
    await flush();
    expect(achar(resp(3), "respondida 3").textContent).toContain("Aguardando ingestão");
  });

  test("sem respondidas: estado vazio", async () => {
    R.resolvidas = { data: [], error: null };
    await mount();
    expect(painel("Respondidas").textContent).toContain("Nenhuma pergunta respondida ainda.");
  });
});

describe("documentos da base", () => {
  test("mostra título, fonte, responsável, validade e atualização, só leitura", async () => {
    await mount();
    const docs = painel("Documentos da base");
    expect(docs.textContent).toContain("Tabela de obras");
    expect(docs.textContent).toContain("Planilha da construtora");
    expect(docs.textContent).toContain("Marcos");
    expect(docs.textContent).toContain("05/03/2020");
    expect(docs.textContent).toContain("01/11/2026");
    expect(docs.querySelector("textarea, input, button")).toBeNull();
  });

  test("documento vencido fica destacado e o válido não", async () => {
    await mount();
    const vencido = achar(container.querySelector('li[data-doc="d2"]'), "doc d2");
    const valido = achar(container.querySelector('li[data-doc="d1"]'), "doc d1");
    expect(vencido.textContent).toContain("Vencido");
    expect(vencido.querySelector('[data-vencido="true"]')).not.toBeNull();
    expect(valido.textContent).not.toContain("Vencido");
    expect(valido.textContent).toContain("01/01/2099");
  });

  test("base vazia: estado vazio", async () => {
    R.docs = { data: [], error: null };
    await mount();
    expect(painel("Documentos da base").textContent).toContain("Nenhum documento na base.");
  });
});

describe("carregamento", () => {
  test("erro ao carregar as abertas mostra o LoadError só naquele bloco", async () => {
    R.abertas = { data: null, error: { message: "boom" } };
    await mount();
    expect(painel("Perguntas sem resposta").textContent).toContain("Não foi possível carregar as perguntas sem resposta.");
    expect(painel("Documentos da base").textContent).toContain("Tabela de obras");
  });

  test("refetch que falha mantém a lista e a resposta que estava sendo digitada", async () => {
    await mount();
    await type(campo(7), "Aceita, com entrada.");
    R.abertas = { data: null, error: { message: "boom" } };
    await act(async () => { await client.refetchQueries({ queryKey: ["atend_lacunas"] }); });
    await flush();
    expect(painel("Perguntas sem resposta").textContent).not.toContain("Não foi possível carregar");
    expect(campo(7).value).toBe("Aceita, com entrada.");
  });

  test("toda consulta atualiza a cada 20 s e não em segundo plano", async () => {
    await mount();
    expect(mockQueryOptions.length).toBeGreaterThanOrEqual(3);
    mockQueryOptions.forEach((o) => {
      expect(o.refetchInterval).toBe(20_000);
      expect(o.refetchIntervalInBackground).toBe(false);
    });
  });
});
