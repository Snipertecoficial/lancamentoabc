import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
  useNavigate: () => jest.fn(),
}), { virtual: true });

const mockQueries = [];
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
  },
}));

const AtendimentosPage = require("../pages/AtendimentosPage").default;
const { EnvProvider } = require("../EnvContext");
const { periodRange } = require("../lib/period");

const has = (q, ...call) => q.calls.some((c) => JSON.stringify(c) === JSON.stringify(call));
const lists = () => mockQueries.filter((q) => q.table === "atend_atendimentos");
const lastList = () => lists()[lists().length - 1];

const ROW = {
  id: "11111111-1111-1111-1111-111111111111", status: "aceito", origem: "whatsapp", prioritario: false,
  entrada_em: "2026-12-10T12:00:00Z", aceito_em: "2026-12-10T12:05:00Z", comprovado_em: null,
  corretor: { nome: "Bruno Corretor" },
};

let listResult, corretoresResult;
function defaultRespond(q) {
  if (q.table === "atend_corretores") return corretoresResult;
  return listResult;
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
    root.render(<QueryClientProvider client={client}><EnvProvider><AtendimentosPage /></EnvProvider></QueryClientProvider>);
  });
  await flush();
}
async function choose(label, value) {
  const el = container.querySelector(`select[aria-label="${label}"]`);
  await act(async () => {
    const setter = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, "value").set;
    setter.call(el, value);
    el.dispatchEvent(new Event("change", { bubbles: true }));
  });
  await flush();
}

beforeEach(() => {
  sessionStorage.clear();
  mockQueries.length = 0;
  listResult = { data: [ROW], count: 1, error: null };
  corretoresResult = { data: [{ id: "cor-1", nome: "Bruno Corretor" }], error: null };
  mockRespond = defaultRespond;
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  client.clear();
});

test("list is scoped by env and period, ordered, and takes the first 50", async () => {
  await mount();
  const r = periodRange({ period: "7d" });
  const q = lastList();
  expect(has(q, "eq", "env", "production")).toBe(true);
  expect(has(q, "gte", "entrada_em", r.fromIso)).toBe(true);
  expect(has(q, "lt", "entrada_em", r.toIso)).toBe(true);
  expect(has(q, "order", "entrada_em", { ascending: false })).toBe(true);
  expect(has(q, "range", 0, 49)).toBe(true);
  expect(q.calls.find((c) => c[0] === "select")[1]).not.toMatch(/lead|nome_cliente|phone|email/);
});

test("staging env is used when selected", async () => {
  sessionStorage.setItem("radar-painel-env", "staging");
  await mount();
  expect(has(lastList(), "eq", "env", "staging")).toBe(true);
});

test("filters apply to the query and go back to page 1", async () => {
  await mount();
  await choose("Status", "prioritario");
  await choose("Corretor", "cor-1");
  await choose("Origem", "meta");
  const box = container.querySelector('input[type="checkbox"]');
  await act(async () => { box.click(); });
  await flush();
  const q = lastList();
  expect(has(q, "eq", "status", "prioritario")).toBe(true);
  expect(has(q, "eq", "corretor_id", "cor-1")).toBe(true);
  expect(has(q, "eq", "origem", "meta")).toBe(true);
  expect(has(q, "eq", "prioritario", true)).toBe(true);
  expect(has(q, "range", 0, 49)).toBe(true);
});

test("row shows status, origin, broker, dashes for empty times, and links to the detail", async () => {
  await mount();
  const a = container.querySelector('a[href="/painel/operacao/atendimentos/11111111-1111-1111-1111-111111111111"]');
  expect(a).not.toBeNull();
  const text = container.textContent;
  expect(text).toContain("Aceito");
  expect(text).toContain("WhatsApp");
  expect(text).toContain("Bruno Corretor");
  expect(text).toContain("—");
  expect(text).not.toContain("undefined");
  expect(text).not.toContain("null");
});

test("next page asks for range 50-99", async () => {
  listResult = { data: [ROW], count: 120, error: null };
  await mount();
  expect(container.textContent).toContain("1–50 de 120");
  const next = [...container.querySelectorAll("button")].find((b) => b.textContent.includes("Próxima"));
  await act(async () => { next.click(); });
  await flush();
  expect(has(lastList(), "range", 50, 99)).toBe(true);
});

test("no rows: 'Sem dados no período'", async () => {
  listResult = { data: [], count: 0, error: null };
  await mount();
  expect(container.textContent).toContain("Sem dados no período");
});

test("load error shows LoadError", async () => {
  listResult = { data: null, count: null, error: { message: "boom" } };
  await mount();
  expect(container.querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar os atendimentos.");
});
