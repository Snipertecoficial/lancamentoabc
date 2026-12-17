import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
  useNavigate: () => jest.fn(),
}), { virtual: true });

// Records the options every useQuery call receives, so the polling setup can be checked.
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

const OperacaoPage = require("../pages/OperacaoPage").default;
const { EnvProvider } = require("../EnvContext");
const { periodRange } = require("../lib/period");

const has = (q, ...call) => q.calls.some((c) => JSON.stringify(c) === JSON.stringify(call));
const byTable = (t) => mockQueries.filter((q) => q.table === t);

const RESUMO = {
  recebidos: 12, distribuidos: 10, aceitos: 8, comprovados: 5, sem_aceite: 2, sem_comprovacao: 1, redistribuidos: 3,
  velocidade_corretor_s: { media: 45, mediana: 30 },
  espera_lead_s: { media: 200, mediana: 125 },
  primeiro_contato_s: { media: 3700, mediana: 600 },
};
const RESUMO_VAZIO = {
  recebidos: 0, distribuidos: 0, aceitos: 0, comprovados: 0, sem_aceite: 0, sem_comprovacao: 0, redistribuidos: 0,
  velocidade_corretor_s: { media: null, mediana: null },
  espera_lead_s: { media: null, mediana: null },
  primeiro_contato_s: { media: null, mediana: null },
};

let resumo, filas, failTable;
function defaultRespond(q) {
  if (q.rpc === "atend_resumo") return resumo;
  if (failTable === q.table) return { data: null, count: null, error: { message: "boom" } };
  return filas[q.table] || { data: [], count: 0, error: null };
}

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
    root.render(<QueryClientProvider client={client}><EnvProvider><OperacaoPage /></EnvProvider></QueryClientProvider>);
  });
  await flush();
}

beforeEach(() => {
  sessionStorage.clear();
  mockQueries.length = 0;
  mockRpcCalls.length = 0;
  mockQueryOptions.length = 0;
  failTable = null;
  resumo = { data: RESUMO, error: null };
  filas = {
    atend_atendimentos: { data: [{ id: "a1", status: "prioritario", origem: "whatsapp", entrada_em: "2026-12-10T12:00:00Z" }], count: 7, error: null },
    atend_comprovacoes: { data: [{ id: "c1", atendimento_id: "a2", recebida_em: "2026-12-10T13:00:00Z", resultado_auto: "duvidoso" }], count: 1, error: null },
    atend_ocorrencias: { data: [{ id: "o1", atendimento_id: "a3", tipo: "nao_aceitou", ocorrida_em: "2026-12-10T14:00:00Z" }], count: 2, error: null },
    atend_lacunas: { data: [{ id: 9, pergunta: "Aceita financiamento?", ocorrencias: 4 }], count: 1, error: null },
  };
  mockRespond = defaultRespond;
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  client.clear();
});

test("atend_resumo receives env and the period range", async () => {
  await mount();
  const r = periodRange({ period: "hoje" });
  expect(mockRpcCalls).toEqual([{ name: "atend_resumo", args: { p_env: "production", p_de: r.fromIso, p_ate: r.toIso, p_corretor: null, p_origem: null } }]);
});

test("KPIs show counts with their caption and times through formatDuracao", async () => {
  await mount();
  const text = container.textContent;
  expect(text).toContain("Recebidos");
  expect(text).toContain("Atendimentos que entraram no período.");
  expect(text).toContain("Sem comprovação");
  expect(text).toContain("Quem não confirmou o contato (inclui redistribuídos) ou cujo prazo do print venceu sem print.");
  expect(text).toContain("30 s");
  expect(text).toContain("2 min 05 s");
  expect(text).toContain("1 h 01 min");
  expect(text).not.toContain("Sem dados no período");
});

test("period without attendances: 'Sem dados no período' and '—', never 0 s or NaN", async () => {
  resumo = { data: RESUMO_VAZIO, error: null };
  await mount();
  const text = container.textContent;
  expect(text).toContain("Sem dados no período");
  expect(text).toContain("—");
  expect(text).not.toContain("0 s");
  expect(text).not.toContain("NaN");
  expect(text).not.toContain("undefined");
});

test("the four queues query with their filters, limited to 5, scoped by env", async () => {
  await mount();
  const prio = byTable("atend_atendimentos")[0];
  expect(has(prio, "eq", "env", "production")).toBe(true);
  expect(has(prio, "eq", "status", "prioritario")).toBe(true);
  expect(has(prio, "order", "entrada_em", { ascending: true })).toBe(true);
  expect(has(prio, "limit", 5)).toBe(true);

  const pr = byTable("atend_comprovacoes")[0];
  expect(pr.calls.find((c) => c[0] === "select")[1]).toContain("atend_atendimentos!inner(env)");
  expect(has(pr, "eq", "atend_atendimentos.env", "production")).toBe(true);
  expect(has(pr, "not", "recebida_em", "is", null)).toBe(true);
  expect(has(pr, "in", "resultado_auto", ["duvidoso", "invalido"])).toBe(true);
  expect(has(pr, "is", "decisao", null)).toBe(true);
  expect(has(pr, "is", "decidido_em", null)).toBe(true);

  const oc = byTable("atend_ocorrencias")[0];
  expect(oc.calls.find((c) => c[0] === "select")[1]).toContain("atend_atendimentos!inner(env)");
  expect(has(oc, "eq", "atend_atendimentos.env", "production")).toBe(true);
  expect(has(oc, "eq", "status", "pendente_revisao")).toBe(true);

  const la = byTable("atend_lacunas")[0];
  expect(has(la, "eq", "estado", "aberta")).toBe(true);
  expect(has(la, "order", "ocorrencias", { ascending: false })).toBe(true);
  expect(has(la, "limit", 5)).toBe(true);
});

test("queues show their count and link to the attendance detail", async () => {
  await mount();
  const hrefs = [...container.querySelectorAll("a")].map((a) => a.getAttribute("href"));
  expect(hrefs).toEqual(expect.arrayContaining([
    "/painel/operacao/atendimentos/a1",
    "/painel/operacao/atendimentos/a2",
    "/painel/operacao/atendimentos/a3",
  ]));
  const prio = container.querySelector('section[aria-label="Prioritários"]');
  expect(prio.textContent).toContain("7");
  expect(container.textContent).toContain("Print duvidoso");
  expect(container.textContent).toContain("Não aceitou");
  expect(container.textContent).toContain("Aceita financiamento?");
  expect(container.textContent).toContain("4 vezes");
});

test("changing the environment queries staging", async () => {
  sessionStorage.setItem("radar-painel-env", "staging");
  await mount();
  expect(mockRpcCalls[0].args.p_env).toBe("staging");
  expect(has(byTable("atend_atendimentos")[0], "eq", "env", "staging")).toBe(true);
  expect(has(byTable("atend_ocorrencias")[0], "eq", "atend_atendimentos.env", "staging")).toBe(true);
});

test("every query polls every 20 s and not in the background", async () => {
  await mount();
  expect(mockQueryOptions.length).toBeGreaterThanOrEqual(5);
  mockQueryOptions.filter((o) => o.queryKey[0] !== "atend_corretores_opcoes").forEach((o) => {
    expect(o.refetchInterval).toBe(20000);
    expect(o.refetchIntervalInBackground).toBe(false);
  });
});

test("a failed load shows the LoadError for that block", async () => {
  failTable = "atend_ocorrencias";
  await mount();
  const sec = container.querySelector('section[aria-label="Ocorrências pendentes"]');
  expect(sec.querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar as ocorrências.");
  expect(container.querySelector('section[aria-label="Prioritários"]').querySelector('[role="alert"]')).toBeNull();
});

test("resumo error shows the LoadError", async () => {
  resumo = { data: null, error: { message: "boom" } };
  await mount();
  expect(container.querySelector('section[aria-label="Indicadores"] [role="alert"]').textContent).toContain("Não foi possível carregar os indicadores.");
});

test("choosing another period asks the rpc for that range", async () => {
  await mount();
  const radio = [...container.querySelectorAll('[role="radio"]')].find((b) => b.textContent === "30 dias");
  await act(async () => { radio.click(); });
  await flush();
  const r = periodRange({ period: "30d" });
  expect(mockRpcCalls[mockRpcCalls.length - 1].args).toEqual({ p_env: "production", p_de: r.fromIso, p_ate: r.toIso, p_corretor: null, p_origem: null });
});

test("corretor and origem filters are passed to the rpc", async () => {
  await mount();
  const choose = async (label, value) => {
    const el = container.querySelector(`select[aria-label="${label}"]`);
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, "value").set.call(el, value);
      el.dispatchEvent(new Event("change", { bubbles: true }));
    });
    await flush();
  };
  await choose("Origem", "form");
  expect(mockRpcCalls[mockRpcCalls.length - 1].args).toMatchObject({ p_corretor: null, p_origem: "form" });
});
