import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

const C1 = "cccccccc-0000-0000-0000-000000000001";

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
  useParams: () => ({ id: "cccccccc-0000-0000-0000-000000000001" }),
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

const CorretorPage = require("../pages/CorretorPage").default;
const { EnvProvider } = require("../EnvContext");
const { periodRange } = require("../lib/period");

const RESUMO = {
  recebidos: 12, distribuidos: 10, aceitos: 8, comprovados: 5, sem_aceite: 0, sem_comprovacao: 1, redistribuidos: 3,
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
const PERFIL = {
  convites: { recebidos: 9, aceitos: 5, recusados: 3, expirados: 1 },
  ocorrencias: [
    { tipo: "nao_aceitou", status: "pendente_revisao", n: 2 },
    { tipo: "recusou", status: "confirmada", n: 4 },
  ],
};
const PERFIL_VAZIO = { convites: { recebidos: 0, aceitos: 0, recusados: 0, expirados: 0 }, ocorrencias: [] };

let R;
function defaultRespond(q) {
  if (q.rpc) {
    const r = R.rpc[q.rpc];
    return (typeof r === "function" ? r(q.args) : r) || { data: null, error: null };
  }
  return R.table[q.table] || { data: null, error: null };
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
    root.render(<QueryClientProvider client={client}><EnvProvider><CorretorPage /></EnvProvider></QueryClientProvider>);
  });
  await flush();
}
beforeEach(() => {
  sessionStorage.clear();
  mockQueries.length = 0;
  mockRpcCalls.length = 0;
  mockQueryOptions.length = 0;
  R = {
    rpc: { atend_resumo: { data: RESUMO, error: null }, atend_perfil_corretor: { data: PERFIL, error: null } },
    table: { atend_corretores: { data: { id: C1, nome: "Carla Corretora", whatsapp_e164: "+5511940383680", ativo: true, plantao: false }, error: null } },
  };
  mockRespond = defaultRespond;
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  client.clear();
});

const text = () => container.textContent;
const section = (label) => container.querySelector(`section[aria-label="${label}"]`);

test("consulta as duas rpcs com p_corretor, o ambiente e o período de 30 dias", async () => {
  await mount();
  const r = periodRange({ period: "30d" });
  expect(rpcCalls("atend_resumo")).toEqual([{ name: "atend_resumo", args: { p_env: "production", p_de: r.fromIso, p_ate: r.toIso, p_corretor: C1 } }]);
  expect(rpcCalls("atend_perfil_corretor")).toEqual([{ name: "atend_perfil_corretor", args: { p_corretor: C1, p_env: "production", p_de: r.fromIso, p_ate: r.toIso } }]);
});

test("o ambiente escolhido (staging) vai para as duas rpcs", async () => {
  sessionStorage.setItem("radar-painel-env", "staging");
  await mount();
  expect(rpcCalls("atend_resumo")[0].args.p_env).toBe("staging");
  expect(rpcCalls("atend_perfil_corretor")[0].args.p_env).toBe("staging");
});

test("mostra o nome do corretor e o link de volta para a lista", async () => {
  await mount();
  expect(container.querySelector("h1").textContent).toBe("Carla Corretora");
  const q = mockQueries.find((x) => x.table === "atend_corretores");
  expect(q.calls).toContainEqual(["eq", "id", C1]);
  expect([...container.querySelectorAll("a")].map((a) => a.getAttribute("href"))).toContain("/painel/operacao/corretores");
});

test("KPIs do corretor com legenda, sem 'Sem aceite' (conta pelo dono atual)", async () => {
  await mount();
  const kpis = section("Indicadores").textContent;
  expect(kpis).toContain("Recebidos");
  expect(kpis).toContain("Atendimentos que entraram no período.");
  expect(kpis).toContain("Sem comprovação");
  expect(kpis).not.toContain("Sem aceite");
  expect(kpis).toContain("30 s");
  expect(kpis).toContain("2 min 05 s");
  expect(kpis).toContain("Do envio do convite ao clique em aceitar, contando cada convite aceito.");
  expect(kpis).toContain("conta os atendimentos que hoje estão com este corretor");
  expect(text()).not.toContain("Sem dados no período");
});

test("convites: recebidos, aceitos, recusados e expirados", async () => {
  await mount();
  const s = section("Convites");
  const cards = [...s.querySelectorAll("li")].map((li) => li.textContent);
  expect(cards).toHaveLength(4);
  expect(cards[0]).toContain("Recebidos");
  expect(cards[0]).toContain("9");
  expect(cards[1]).toContain("Aceitos");
  expect(cards[1]).toContain("5");
  expect(cards[2]).toContain("Recusados");
  expect(cards[2]).toContain("3");
  expect(cards[3]).toContain("Expirados");
  expect(cards[3]).toContain("1");
});

test("ocorrências por tipo e status", async () => {
  await mount();
  const itens = [...section("Ocorrências").querySelectorAll("li")].map((li) => li.textContent);
  expect(itens).toHaveLength(2);
  expect(itens[0]).toContain("Não aceitou");
  expect(itens[0]).toContain("Pendente de revisão");
  expect(itens[0]).toContain("2");
  expect(itens[1]).toContain("Recusou");
  expect(itens[1]).toContain("Confirmada");
  expect(itens[1]).toContain("4");
});

test("período sem atendimentos: 'Sem dados no período', tempos '—', nunca 0 s nem NaN", async () => {
  R.rpc.atend_resumo = { data: RESUMO_VAZIO, error: null };
  R.rpc.atend_perfil_corretor = { data: PERFIL_VAZIO, error: null };
  await mount();
  expect(section("Indicadores").textContent).toContain("Sem dados no período");
  expect(section("Convites").textContent).toContain("Sem dados no período");
  expect(section("Ocorrências").textContent).toContain("Sem dados no período");
  expect(section("Indicadores").textContent).toContain("—");
  expect(text()).not.toMatch(/0 s|NaN|undefined/);
});

test("trocar o período refaz as duas rpcs com o intervalo novo e mostra os dados novos", async () => {
  R.rpc.atend_resumo = (args) => ({ data: args.p_de === periodRange({ period: "7d" }).fromIso ? { ...RESUMO, recebidos: 77 } : RESUMO, error: null });
  await mount();
  const radio = [...container.querySelectorAll('[role="radio"]')].find((b) => b.textContent === "7 dias");
  await act(async () => { radio.click(); });
  await flush();
  const r = periodRange({ period: "7d" });
  expect(rpcCalls("atend_resumo").pop().args).toEqual({ p_env: "production", p_de: r.fromIso, p_ate: r.toIso, p_corretor: C1 });
  expect(rpcCalls("atend_perfil_corretor").pop().args).toEqual({ p_corretor: C1, p_env: "production", p_de: r.fromIso, p_ate: r.toIso });
  expect(section("Indicadores").textContent).toContain("77");
});

test("erro em atend_resumo: LoadError só nos indicadores", async () => {
  R.rpc.atend_resumo = { data: null, error: { code: "XX000", message: "boom" } };
  await mount();
  expect(section("Indicadores").querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar os indicadores.");
  expect(section("Convites").querySelector('[role="alert"]')).toBeNull();
  expect(section("Convites").textContent).toContain("Recebidos");
});

test("erro em atend_perfil_corretor: LoadError em convites e ocorrências, indicadores seguem", async () => {
  R.rpc.atend_perfil_corretor = { data: null, error: { code: "XX000", message: "boom" } };
  await mount();
  expect(section("Convites").querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar os convites.");
  expect(section("Ocorrências").querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar as ocorrências.");
  expect(section("Indicadores").textContent).toContain("Recebidos");
});

test("corretor que não existe", async () => {
  R.table.atend_corretores = { data: null, error: null };
  await mount();
  expect(text()).toContain("Corretor não encontrado.");
});

test("toda consulta atualiza a cada 20 s e não em segundo plano", async () => {
  await mount();
  expect(mockQueryOptions.length).toBeGreaterThanOrEqual(3);
  mockQueryOptions.forEach((o) => {
    expect(o.refetchInterval).toBe(20000);
    expect(o.refetchIntervalInBackground).toBe(false);
  });
});
