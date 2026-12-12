import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
}), { virtual: true });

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

const mockAbrirPrint = jest.fn();
jest.mock("../lib/print", () => ({ abrirPrint: (...a) => mockAbrirPrint(...a) }));

const MeusLeadsPage = require("../pages/MeusLeadsPage").default;

const A1 = "aaaaaaaa-0000-0000-0000-000000000001";
const mk = (over) => ({
  id: A1, status: "aceito", origem: "roleta",
  entrada_em: "2026-12-10T12:00:00Z", aceito_em: new Date(Date.now() - 5 * 60 * 1000).toISOString(),
  comprovado_em: null, cliente_respondeu_em: null, concluido_em: null,
  resumo_ia: "Quer 3 dormitórios perto do metrô.", interesse: { dormitorios: "3", vagas: "" },
  cliente_nome: "Ana Souza", cliente_telefone: "+55 (11) 94038-3680", cliente_email: null,
  print_pendente: false, print_em_revisao: false, print_path: null,
  ...over,
});
const ROWS = [
  mk({ id: "a1", cliente_nome: "Ana Andamento", status: "aceito", print_pendente: true }),
  mk({ id: "a2", cliente_nome: "Bia Revisao", status: "comprovado", print_em_revisao: true, print_path: "p/b.png" }),
  mk({ id: "a3", cliente_nome: "Caio Historico", status: "concluido", concluido_em: "2026-12-10T15:00:00Z" }),
  mk({ id: "a4", cliente_nome: "Davi Auto", status: "encerrado_auto" }),
  mk({ id: "a5", cliente_nome: "Eva Respondeu", status: "cliente_respondeu" }),
];
const OCORRS = [
  { id: "o1", atendimento_id: "a1", corretor_id: "c1", tipo: "nao_confirmou", ocorrida_em: "2026-12-10T15:00:00Z", prazo_s: 600, tempo_resposta_s: null, status: "confirmada", observacao: "Sem print no prazo." },
];

let rowsResult, ocorrResult, marcarResult;
function defaultRespond(q) {
  if (q.rpc === "atend_meus_atendimentos") return rowsResult;
  if (q.rpc === "atend_marcar") return marcarResult;
  if (q.table === "atend_ocorrencias") return ocorrResult;
  return { data: null, error: new Error("unexpected") };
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
    root.render(<QueryClientProvider client={client}><MeusLeadsPage /></QueryClientProvider>);
  });
  await flush();
}
beforeEach(() => {
  mockQueries.length = 0;
  mockRpcCalls.length = 0;
  mockAbrirPrint.mockReset();
  rowsResult = { data: ROWS, error: null };
  ocorrResult = { data: OCORRS, error: null };
  marcarResult = { data: null, error: null };
  mockRespond = defaultRespond;
  window.open = jest.fn();
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
});

const btn = (text) => [...container.querySelectorAll("button")].find((b) => b.textContent === text);
const tab = (name) => [...container.querySelectorAll('[role="tab"]')].find((t) => t.textContent === name);
async function click(el) { await act(async () => { el.click(); }); await flush(); }
const text = () => container.textContent;

test("calls atend_meus_atendimentos and starts on Em andamento (aceito_em, not history)", async () => {
  await mount();
  expect(mockRpcCalls[0]).toEqual({ name: "atend_meus_atendimentos", args: undefined });
  expect(text()).toContain("Ana Andamento");
  expect(text()).toContain("Bia Revisao");
  expect(text()).toContain("Eva Respondeu");
  expect(text()).not.toContain("Caio Historico");
  expect(text()).not.toContain("Davi Auto");
  expect(text()).toContain("Aceito");
  expect(text()).toContain("Aceito há 5 min");
});

test("each tab filters", async () => {
  await mount();
  await click(tab("Pendências"));
  expect(text()).toContain("Mande o print do primeiro contato no WhatsApp da Espontone");
  expect(text()).toContain("Seu print está em revisão pelo gestor");
  expect(text()).toContain("Ana Andamento");
  expect(text()).toContain("Bia Revisao");
  expect(text()).not.toContain("Eva Respondeu");
  await click(tab("Histórico"));
  expect(text()).toContain("Caio Historico");
  expect(text()).toContain("Davi Auto");
  expect(text()).not.toContain("Ana Andamento");
});

test("empty states", async () => {
  rowsResult = { data: [], error: null };
  await mount();
  expect(text()).toContain("Nenhum lead em andamento.");
  await click(tab("Pendências"));
  expect(text()).toContain("Nenhuma pendência.");
  await click(tab("Histórico"));
  expect(text()).toContain("Nenhum lead no histórico.");
});

test("wa.me link carries only digits and opens safely; no link without digits", async () => {
  rowsResult = { data: [mk({ id: "w1" }), mk({ id: "w2", cliente_nome: "Sem Fone", cliente_telefone: null })], error: null };
  await mount();
  const links = [...container.querySelectorAll("a")].filter((a) => a.textContent.includes("Abrir no WhatsApp"));
  expect(links).toHaveLength(1);
  expect(links[0].getAttribute("href")).toBe("https://wa.me/5511940383680");
  expect(links[0].getAttribute("target")).toBe("_blank");
  expect(links[0].getAttribute("rel")).toBe("noopener noreferrer");
});

test("interesse shows only non-empty pairs; section omitted when nothing is left", async () => {
  rowsResult = { data: [mk({ id: "i1", interesse: { dormitorios: "3", vagas: "" , bairro: null } }), mk({ id: "i2", cliente_nome: "Zé", interesse: null, resumo_ia: null })], error: null };
  await mount();
  expect(text()).toContain("Dormitorios");
  expect(text()).toContain("3");
  expect(text()).not.toContain("Vagas");
  expect(text()).not.toContain("Bairro");
  expect(text()).not.toContain("undefined");
  expect(container.querySelectorAll("dl")).toHaveLength(1);
});

test("Cliente respondeu: confirm, then atend_marcar and refetch", async () => {
  rowsResult = { data: [mk({ id: "m1", status: "comprovado" })], error: null };
  await mount();
  await click(btn("Cliente respondeu"));
  expect(mockRpcCalls.filter((c) => c.name === "atend_marcar")).toHaveLength(0);
  const before = mockRpcCalls.filter((c) => c.name === "atend_meus_atendimentos").length;
  await click(btn("Confirmar"));
  expect(mockRpcCalls.filter((c) => c.name === "atend_marcar")).toEqual([
    { name: "atend_marcar", args: { p_atendimento: "m1", p_marco: "cliente_respondeu" } },
  ]);
  expect(mockRpcCalls.filter((c) => c.name === "atend_meus_atendimentos").length).toBeGreaterThan(before);
});

test("atend_marcar failure also reloads the list, so a lead that left the broker disappears", async () => {
  rowsResult = { data: [mk({ id: "f1", status: "aceito" })], error: null };
  marcarResult = { data: null, error: { code: "42501", message: "atend_marcar: acesso negado" } };
  await mount();
  const before = mockRpcCalls.filter((c) => c.name === "atend_meus_atendimentos").length;
  await click(btn("Atendimento concluído"));
  rowsResult = { data: [], error: null };
  await click(btn("Confirmar"));
  expect(mockRpcCalls.filter((c) => c.name === "atend_meus_atendimentos").length).toBeGreaterThan(before);
  expect(text()).not.toContain("Atendimento concluído");
});

test("action buttons only where they fit", async () => {
  rowsResult = { data: [mk({ id: "b1", status: "aceito" }), mk({ id: "b2", cliente_nome: "Resp", status: "cliente_respondeu" })], error: null };
  await mount();
  const labels = [...container.querySelectorAll("button")].map((b) => b.textContent);
  expect(labels.filter((l) => l === "Cliente respondeu")).toHaveLength(1);
  expect(labels.filter((l) => l === "Atendimento concluído")).toHaveLength(2);
});

test("db error 22023 'comprovacao pendente' is shown translated and the box stays open", async () => {
  rowsResult = { data: [mk({ id: "e1", status: "aceito" })], error: null };
  marcarResult = { data: null, error: { code: "22023", message: "atend_marcar: comprovacao pendente" } };
  await mount();
  await click(btn("Atendimento concluído"));
  await click(btn("Confirmar"));
  expect(container.querySelector('[role="alert"]').textContent).toBe("Envie o print do primeiro contato antes de concluir.");
});

test("Ver print: success opens the signed URL in a new tab and detaches the opener", async () => {
  rowsResult = { data: [mk({ id: "p1", print_path: "p/x.png" })], error: null };
  mockAbrirPrint.mockResolvedValue({ url: "https://signed/x" });
  const win = { opener: "parent" };
  window.open = jest.fn(() => win);
  await mount();
  await click(btn("Ver print"));
  expect(mockAbrirPrint).toHaveBeenCalledWith("p/x.png");
  expect(window.open).toHaveBeenCalledWith("https://signed/x", "_blank");
  expect(win.opener).toBeNull();
  expect(text()).not.toContain("Não foi possível abrir o print.");
});

test("Ver print: indisponivel and falha show their text and never open a window", async () => {
  rowsResult = { data: [mk({ id: "p2", print_path: "p/x.png" })], error: null };
  mockAbrirPrint.mockResolvedValueOnce({ erro: "indisponivel" });
  await mount();
  await click(btn("Ver print"));
  expect(text()).toContain("O print não está mais disponível.");
  mockAbrirPrint.mockResolvedValueOnce({ erro: "falha" });
  await click(btn("Ver print"));
  expect(text()).toContain("Não foi possível abrir o print.");
  expect(text()).not.toContain("O print não está mais disponível.");
  expect(window.open).not.toHaveBeenCalled();
});

test("Ver print: window.open blocked (null) shows the message and a fallback link", async () => {
  rowsResult = { data: [mk({ id: "p3", print_path: "p/x.png" })], error: null };
  mockAbrirPrint.mockResolvedValue({ url: "https://signed/y" });
  window.open = jest.fn(() => null);
  await mount();
  await click(btn("Ver print"));
  expect(text()).toContain("Não foi possível abrir o print.");
  const a = [...container.querySelectorAll("a")].find((x) => x.textContent === "Abrir print");
  expect(a.getAttribute("href")).toBe("https://signed/y");
  expect(a.getAttribute("target")).toBe("_blank");
  expect(a.getAttribute("rel")).toBe("noopener noreferrer");
});

test("Pendências excludes concluido and encerrado_auto", async () => {
  rowsResult = { data: [
    mk({ id: "x1", cliente_nome: "Fechado Pend", status: "encerrado_auto", print_pendente: true }),
    mk({ id: "x2", cliente_nome: "Concl Pend", status: "concluido", print_em_revisao: true }),
    mk({ id: "x3", cliente_nome: "Ativo Pend", status: "aceito", print_pendente: true }),
  ], error: null };
  await mount();
  await click(tab("Pendências"));
  expect(text()).toContain("Ativo Pend");
  expect(text()).not.toContain("Fechado Pend");
  expect(text()).not.toContain("Concl Pend");
});

test("Atendimento concluído: confirm, then atend_marcar concluido and refetch", async () => {
  rowsResult = { data: [mk({ id: "c1", status: "aceito" })], error: null };
  await mount();
  const before = mockRpcCalls.filter((c) => c.name === "atend_meus_atendimentos").length;
  await click(btn("Atendimento concluído"));
  expect(mockRpcCalls.filter((c) => c.name === "atend_marcar")).toHaveLength(0);
  await click(btn("Confirmar"));
  expect(mockRpcCalls.filter((c) => c.name === "atend_marcar")).toEqual([
    { name: "atend_marcar", args: { p_atendimento: "c1", p_marco: "concluido" } },
  ]);
  expect(mockRpcCalls.filter((c) => c.name === "atend_meus_atendimentos").length).toBeGreaterThan(before);
});

test("no Ver print button without print_path", async () => {
  rowsResult = { data: [mk({ id: "n1", print_path: null })], error: null };
  await mount();
  expect(btn("Ver print")).toBeUndefined();
});

test("Minhas ocorrências: read-only list ordered by ocorrida_em desc", async () => {
  await mount();
  await click(tab("Minhas ocorrências"));
  const q = mockQueries.find((x) => x.table === "atend_ocorrencias");
  expect(q.calls).toContainEqual(["order", "ocorrida_em", { ascending: false }]);
  // No embed of atend_atendimentos: its RLS only shows the current owner, so an inner join would hide the
  // occurrences of leads the broker was only invited to or lost (most of them).
  expect(q.calls.find((c) => c[0] === "select")[1]).not.toContain("atend_atendimentos");
  expect(text()).toContain("Não mandou o print");
  expect(text()).toContain("Confirmada");
  expect(text()).toContain("10 min 00 s");
  expect(text()).toContain("Sem print no prazo.");
  expect(text()).toContain("—");
  expect(container.querySelectorAll('[role="tabpanel"] button')).toHaveLength(0);
});

test("ocorrências empty state", async () => {
  ocorrResult = { data: [], error: null };
  await mount();
  await click(tab("Minhas ocorrências"));
  expect(text()).toContain("Nenhuma ocorrência.");
});

test("load error offers retry", async () => {
  rowsResult = { data: null, error: { code: "XX", message: "x" } };
  await mount();
  expect(container.querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar");
  rowsResult = { data: ROWS, error: null };
  await click(btn("Tentar de novo"));
  expect(text()).toContain("Ana Andamento");
});
