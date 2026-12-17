import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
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

const OcorrenciasPage = require("../pages/OcorrenciasPage").default;
const { EnvProvider } = require("../EnvContext");
const { periodRange } = require("../lib/period");

const O1 = "eeeeeeee-0000-0000-0000-000000000001";
const O2 = "eeeeeeee-0000-0000-0000-000000000002";
const A1 = "aaaaaaaa-0000-0000-0000-000000000001";
const A2 = "aaaaaaaa-0000-0000-0000-000000000002";
const C1 = "cccccccc-0000-0000-0000-000000000001";
const C2 = "cccccccc-0000-0000-0000-000000000002";

const oco = (over) => ({
  id: O1, atendimento_id: A1, corretor_id: C1, tipo: "nao_aceitou", ocorrida_em: "2026-12-10T14:00:00Z", prazo_s: 600,
  tempo_resposta_s: null, status: "pendente_revisao", observacao: null, corretor: { nome: "Carla Corretora" },
  ...over,
});
const LINHAS = [
  oco(),
  oco({ id: O2, atendimento_id: A2, corretor_id: C2, tipo: "falha_atendimento", status: "registrada", corretor: { nome: "Davi Dois" }, observacao: "Demorou a responder" }),
  oco({ id: "eeeeeeee-0000-0000-0000-000000000003", tipo: "recusou", status: "confirmada" }),
];

let R;
function defaultRespond(q) {
  if (q.rpc) {
    const r = R.rpc[q.rpc];
    return (typeof r === "function" ? r(q.args) : r) || { data: null, error: null };
  }
  const r = R.table[q.table];
  return (typeof r === "function" ? r(q) : r) || { data: [], count: 0, error: null };
}
const has = (q, ...call) => q.calls.some((c) => JSON.stringify(c) === JSON.stringify(call));
const lists = () => mockQueries.filter((q) => q.table === "atend_ocorrencias");
const lastList = () => lists()[lists().length - 1];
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
    root.render(<QueryClientProvider client={client}><EnvProvider><OcorrenciasPage /></EnvProvider></QueryClientProvider>);
  });
  await flush();
}
beforeEach(() => {
  sessionStorage.clear();
  mockQueries.length = 0;
  mockRpcCalls.length = 0;
  mockQueryOptions.length = 0;
  R = {
    rpc: { atend_revisar_ocorrencia: { data: null, error: null } },
    table: {
      atend_ocorrencias: { data: LINHAS, count: 3, error: null },
      atend_corretores: { data: [{ id: C1, nome: "Carla Corretora" }, { id: C2, nome: "Davi Dois" }], error: null },
    },
  };
  mockRespond = defaultRespond;
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  client.clear();
});

const text = () => container.textContent;
const linha = (id) => [...container.querySelectorAll("li")].find((li) => li.getAttribute("data-ocorrencia") === id);
const btnIn = (el, label) => [...el.querySelectorAll("button")].find((b) => b.textContent === label);
async function click(el) { await act(async () => { el.click(); }); await flush(); }
async function type(el, value) {
  await act(async () => {
    const set = Object.getOwnPropertyDescriptor(el.constructor.prototype, "value").set;
    set.call(el, value);
    el.dispatchEvent(new Event(el.tagName === "SELECT" ? "change" : "input", { bubbles: true }));
  });
  await flush();
}
const sel = (label) => container.querySelector(`select[aria-label="${label}"]`);

describe("lista e filtros", () => {
  test("Com print só quando a imagem chegou (nao_confirmou com comprovação sem imagem é Sem print)", async () => {
    R.table.atend_ocorrencias = { data: [
      oco({ tipo: "nao_confirmou", comprovacao_id: "cc-1", comprovacao: { recebida_em: null } }),
      oco({ id: O2, comprovacao_id: "cc-2", comprovacao: { recebida_em: "2026-12-10T14:01:00Z" } }),
    ], count: 2, error: null };
    await mount();
    expect(lists()[0].calls.find((c) => c[0] === "select")[1]).toContain("comprovacao:atend_comprovacoes(recebida_em)");
    expect(linha(O1).textContent).toContain("Sem print");
    expect(linha(O2).textContent).toContain("Com print");
  });

  test("consulta pelo env, pendentes por padrão e 30 dias por ocorrida_em", async () => {
    await mount();
    const q = lists()[0];
    const r = periodRange({ period: "30d" });
    expect(q.calls.find((c) => c[0] === "select")[1]).toContain("atend_atendimentos!inner(env)");
    expect(has(q, "eq", "atend_atendimentos.env", "production")).toBe(true);
    expect(has(q, "in", "status", ["registrada", "pendente_revisao"])).toBe(true);
    expect(has(q, "gte", "ocorrida_em", r.fromIso)).toBe(true);
    expect(has(q, "lt", "ocorrida_em", r.toIso)).toBe(true);
    expect(has(q, "order", "ocorrida_em", { ascending: false })).toBe(true);
    expect(q.calls.some((c) => c[0] === "eq" && c[1] === "tipo")).toBe(false);
    expect(q.calls.some((c) => c[0] === "eq" && c[1] === "corretor_id")).toBe(false);
  });

  test("o seletor de ambiente muda o filtro para staging", async () => {
    sessionStorage.setItem("radar-painel-env", "staging");
    await mount();
    expect(has(lists()[0], "eq", "atend_atendimentos.env", "staging")).toBe(true);
  });

  test("cada linha mostra tipo, corretor, status, data e link para o atendimento", async () => {
    await mount();
    const l1 = linha(O1);
    expect(l1.textContent).toContain("Não aceitou");
    expect(l1.textContent).toContain("Carla Corretora");
    expect(l1.textContent).toContain("Pendente de revisão");
    expect(l1.textContent).toContain("10/12");
    expect(l1.querySelector("a").getAttribute("href")).toBe(`/painel/operacao/atendimentos/${A1}`);
    expect(linha(O2).textContent).toContain("Demorou a responder");
    expect(linha(O2).querySelector("a").getAttribute("href")).toBe(`/painel/operacao/atendimentos/${A2}`);
    expect(text()).not.toMatch(/undefined|NaN|null/);
  });

  test("filtros de tipo, status e corretor refazem a consulta", async () => {
    await mount();
    await type(sel("Tipo"), "recusou");
    expect(has(lastList(), "eq", "tipo", "recusou")).toBe(true);
    await type(sel("Corretor"), C2);
    expect(has(lastList(), "eq", "corretor_id", C2)).toBe(true);
    await type(sel("Status"), "confirmada");
    expect(has(lastList(), "eq", "status", "confirmada")).toBe(true);
    await type(sel("Status"), "");
    expect(lastList().calls.some((c) => (c[0] === "eq" || c[0] === "in") && c[1] === "status")).toBe(false);
  });

  test("a lista de corretores do filtro vem de atend_corretores", async () => {
    await mount();
    const nomes = [...sel("Corretor").querySelectorAll("option")].map((o) => o.textContent);
    expect(nomes).toEqual(["Todos os corretores", "Carla Corretora", "Davi Dois"]);
  });

  test("escolher outro período refaz a consulta com o intervalo novo", async () => {
    await mount();
    const radio = [...container.querySelectorAll('[role="radio"]')].find((b) => b.textContent === "7 dias");
    await click(radio);
    const r = periodRange({ period: "7d" });
    expect(has(lastList(), "gte", "ocorrida_em", r.fromIso)).toBe(true);
    expect(has(lastList(), "lt", "ocorrida_em", r.toIso)).toBe(true);
  });

  test("sem ocorrências: 'Sem dados no período', sem número inventado", async () => {
    R.table.atend_ocorrencias = { data: [], count: 0, error: null };
    await mount();
    expect(text()).toContain("Sem dados no período");
    expect(text()).not.toMatch(/undefined|NaN/);
  });

  test("mais linhas do que a página mostra: avisa para refinar os filtros", async () => {
    R.table.atend_ocorrencias = { data: LINHAS, count: 250, error: null };
    await mount();
    expect(has(lists()[0], "range", 0, 99)).toBe(true);
    expect(text()).toContain("Mostrando 3 de 250");
  });

  test("erro ao carregar mostra o LoadError e tentar de novo", async () => {
    R.table.atend_ocorrencias = { data: null, count: null, error: { message: "boom" } };
    await mount();
    expect(container.querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar as ocorrências.");
    expect(btnIn(container, "Tentar de novo")).toBeDefined();
  });

  test("atualiza a cada 20 s e não em segundo plano", async () => {
    await mount();
    expect(mockQueryOptions.length).toBeGreaterThanOrEqual(1);
    mockQueryOptions.filter((o) => o.queryKey[0] === "atend_ocorrencias_lista").forEach((o) => {
      expect(o.refetchInterval).toBe(20000);
      expect(o.refetchIntervalInBackground).toBe(false);
    });
    expect(mockQueryOptions.some((o) => o.queryKey[0] === "atend_ocorrencias_lista")).toBe(true);
  });
});

describe("revisar", () => {
  test("só as abertas (registrada e pendente) têm Confirmar e Descartar", async () => {
    await mount();
    expect(btnIn(linha(O1), "Confirmar")).toBeDefined();
    expect(btnIn(linha(O2), "Descartar")).toBeDefined();
    expect(btnIn(linha("eeeeeeee-0000-0000-0000-000000000003"), "Confirmar")).toBeUndefined();
  });

  test("Confirmar pede confirmação na página e chama a rpc com p_obs nulo", async () => {
    await mount();
    await click(btnIn(linha(O1), "Confirmar"));
    expect(rpcCalls("atend_revisar_ocorrencia")).toHaveLength(0);
    await click(btnIn(linha(O1), "Sim, confirmar"));
    expect(rpcCalls("atend_revisar_ocorrencia")).toEqual([
      { name: "atend_revisar_ocorrencia", args: { p_ocorrencia: O1, p_status: "confirmada", p_obs: null } },
    ]);
  });

  test("Descartar exige observação e a envia sem espaços nas pontas", async () => {
    await mount();
    await click(btnIn(linha(O1), "Descartar"));
    expect(btnIn(linha(O1), "Sim, descartar").disabled).toBe(true);
    await type(linha(O1).querySelector("textarea"), "  Corretor estava em visita  ");
    await click(btnIn(linha(O1), "Sim, descartar"));
    expect(rpcCalls("atend_revisar_ocorrencia")).toEqual([
      { name: "atend_revisar_ocorrencia", args: { p_ocorrencia: O1, p_status: "descartada", p_obs: "Corretor estava em visita" } },
    ]);
  });

  test("depois de revisar, a lista é recarregada", async () => {
    await mount();
    const antes = lists().length;
    await click(btnIn(linha(O1), "Confirmar"));
    await click(btnIn(linha(O1), "Sim, confirmar"));
    expect(lists().length).toBeGreaterThan(antes);
  });

  test("a linha sai do filtro 'pendente' ao confirmar: sem alerta e sem a linha", async () => {
    R.rpc.atend_revisar_ocorrencia = () => {
      R.table.atend_ocorrencias = { data: LINHAS.slice(1), count: 2, error: null };
      return { data: null, error: null };
    };
    await mount();
    await click(btnIn(linha(O1), "Confirmar"));
    await click(btnIn(linha(O1), "Sim, confirmar"));
    expect(linha(O1)).toBeUndefined();
    expect(linha(O2)).toBeDefined();
    expect(container.querySelector('[data-testid="aviso-acao"]')).toBeNull();
  });

  test("corrida: outro gestor já tratou e a linha sumiu; o erro continua na página", async () => {
    R.rpc.atend_revisar_ocorrencia = () => {
      R.table.atend_ocorrencias = { data: LINHAS.slice(1), count: 2, error: null };
      return { data: null, error: { code: "22023", message: "atend_revisar_ocorrencia: ocorrencia inexistente" } };
    };
    await mount();
    await click(btnIn(linha(O1), "Confirmar"));
    await click(btnIn(linha(O1), "Sim, confirmar"));
    expect(linha(O1)).toBeUndefined();
    const aviso = container.querySelector('[data-testid="aviso-acao"]');
    expect(aviso.getAttribute("role")).toBe("alert");
    expect(aviso.textContent).toContain("Esta ocorrência não existe mais.");
  });

  test("erro de permissão aparece em português e a linha continua com os botões", async () => {
    R.rpc.atend_revisar_ocorrencia = { data: null, error: { code: "42501", message: "acesso negado" } };
    await mount();
    await click(btnIn(linha(O1), "Descartar"));
    await type(linha(O1).querySelector("textarea"), "ok");
    await click(btnIn(linha(O1), "Sim, descartar"));
    expect(container.querySelector('[data-testid="aviso-acao"]').textContent).toContain("Você não tem permissão para esta ação.");
    expect(linha(O1)).toBeDefined();
  });

  test("fechar o aviso o remove; uma nova ação bem-sucedida também o limpa", async () => {
    R.rpc.atend_revisar_ocorrencia = { data: null, error: { code: "42501", message: "x" } };
    await mount();
    await click(btnIn(linha(O1), "Confirmar"));
    await click(btnIn(linha(O1), "Sim, confirmar"));
    expect(container.querySelector('[data-testid="aviso-acao"]')).not.toBeNull();
    R.rpc.atend_revisar_ocorrencia = { data: null, error: null };
    await click(btnIn(linha(O2), "Confirmar"));
    await click(btnIn(linha(O2), "Sim, confirmar"));
    expect(container.querySelector('[data-testid="aviso-acao"]')).toBeNull();
    R.rpc.atend_revisar_ocorrencia = { data: null, error: { code: "42501", message: "x" } };
    await click(btnIn(linha(O1), "Sim, confirmar")); // the box stays open after a failure
    expect(container.querySelector('[data-testid="aviso-acao"]')).not.toBeNull();
    await click(btnIn(container.querySelector('[data-testid="aviso-acao"]'), "Fechar aviso"));
    expect(container.querySelector('[data-testid="aviso-acao"]')).toBeNull();
  });
});
