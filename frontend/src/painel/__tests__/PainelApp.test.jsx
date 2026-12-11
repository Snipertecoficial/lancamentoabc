import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

// react-router-dom v7 cannot be resolved by this Jest, so the router is a minimal stand-in that
// matches the declared <Route>s against mockPath (the Layout route is skipped: it only draws chrome).
let mockPath = "/painel";
jest.mock("react-router-dom", () => {
  const R = require("react");
  const Route = () => null;
  const matches = (pattern, path) => new RegExp(`^${pattern.replace(/:[^/]+/g, "[^/]+")}$`).test(path);
  const Routes = ({ children }) => {
    const layout = R.Children.toArray(children)[0];
    const routes = R.Children.toArray(layout.props.children).map((c) => c.props);
    const hit = routes.find((r) => (r.index ? mockPath === "/painel" : r.path !== "*" && matches(`/painel/${r.path}`, mockPath)))
      || routes.find((r) => r.path === "*");
    return hit.element;
  };
  return {
    Routes,
    Route,
    Navigate: ({ to }) => <div data-testid="navigate" data-to={to} />,
    Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
    useNavigate: () => jest.fn(),
    useParams: () => ({ id: "aaaaaaaa-0000-0000-0000-000000000001" }),
  };
}, { virtual: true });

jest.mock("../Layout", () => ({ __esModule: true, default: () => null }));
jest.mock("../noindex", () => ({ useNoIndex: () => {} }));
jest.mock("../head", () => ({ usePanelTitle: () => {}, useViewportFitCover: () => {} }));
jest.mock("../pages/FunilPage", () => ({ __esModule: true, default: () => <div data-testid="funil" /> }));

const mockAuth = {
  getSession: jest.fn(),
  signOut: jest.fn(),
  onAuthStateChange: jest.fn(),
};
const mockRpc = jest.fn();
jest.mock("../supabase", () => ({
  supabase: {
    auth: mockAuth,
    rpc: (...a) => mockRpc(...a),
    from() {
      const b = new Proxy({}, {
        get(_, prop) {
          if (prop === "then") return (ok, ko) => Promise.resolve({ data: [], count: 0, error: null }).then(ok, ko);
          if (prop === "maybeSingle") return () => Promise.resolve({ data: null, error: null });
          return () => b;
        },
      });
      return b;
    },
  },
}));

const PainelApp = require("../PainelApp").default;

let root, container, client;
async function open(path, papel) {
  mockPath = path;
  // CRA resets mock implementations before each test, so everything is set here.
  mockAuth.onAuthStateChange.mockReturnValue({ data: { subscription: { unsubscribe: jest.fn() } } });
  mockAuth.signOut.mockResolvedValue({ error: null });
  mockAuth.getSession.mockResolvedValue({ data: { session: { user: { email: "u@x.com" } } }, error: null });
  mockRpc.mockImplementation((name) => Promise.resolve(
    name === "atend_painel_papel" ? { data: papel, error: null }
      : name === "atend_contas_painel" ? { data: [], error: null }
        : { data: { recebidos: 0 }, error: null },
  ));
  client = new QueryClient({ defaultOptions: { queries: { retry: false, gcTime: 0 } } });
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => { root.render(<QueryClientProvider client={client}><PainelApp /></QueryClientProvider>); });
  for (let i = 0; i < 5; i += 1) {
    // eslint-disable-next-line no-await-in-loop
    await act(async () => { await new Promise((r) => setTimeout(r, 0)); });
  }
}
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  client.clear();
});

const navTo = () => { const n = container.querySelector('[data-testid="navigate"]'); return n && n.getAttribute("data-to"); };
const visaoGeral = () => [...container.querySelectorAll("h1")].some((h) => h.textContent === "Visão geral");

test("corretor on /painel/funil is sent to meus-leads and never sees the funnel", async () => {
  await open("/painel/funil", "corretor");
  expect(navTo()).toBe("/painel/meus-leads");
  expect(container.querySelector('[data-testid="funil"]')).toBeNull();
});

test("corretor on /painel/operacao is sent to meus-leads and never sees the overview", async () => {
  await open("/painel/operacao", "corretor");
  expect(navTo()).toBe("/painel/meus-leads");
  expect(visaoGeral()).toBe(false);
});

test("gestor on /painel/funil is redirected to the operation home", async () => {
  await open("/painel/funil", "gestor");
  expect(navTo()).toBe("/painel/operacao");
  expect(container.querySelector('[data-testid="funil"]')).toBeNull();
});

test("gestor on /painel/operacao sees the overview", async () => {
  await open("/painel/operacao", "gestor");
  expect(navTo()).toBeNull();
  expect(visaoGeral()).toBe(true);
});

test("gestor on /painel/operacao/atendimentos sees the list", async () => {
  await open("/painel/operacao/atendimentos", "gestor");
  expect(navTo()).toBeNull();
  expect([...container.querySelectorAll("h1")].some((h) => h.textContent === "Atendimentos")).toBe(true);
});

test("gestor on /painel/operacao/atendimentos/:id sees the attendance detail", async () => {
  await open("/painel/operacao/atendimentos/aaaaaaaa-0000-0000-0000-000000000001", "gestor");
  expect(navTo()).toBeNull();
  expect([...container.querySelectorAll("h1")].some((h) => h.textContent === "Detalhe do atendimento")).toBe(true);
});

test("corretor on /painel/operacao/atendimentos/:id is sent to the broker screen", async () => {
  await open("/painel/operacao/atendimentos/aaaaaaaa-0000-0000-0000-000000000001", "corretor");
  expect(navTo()).toBe("/painel/meus-leads");
  expect([...container.querySelectorAll("h1")].some((h) => h.textContent === "Detalhe do atendimento")).toBe(false);
});

const h1 = (t) => [...container.querySelectorAll("h1")].some((h) => h.textContent === t);

test("gestor on /painel/operacao/ocorrencias sees the occurrences list, not the placeholder", async () => {
  await open("/painel/operacao/ocorrencias", "gestor");
  expect(navTo()).toBeNull();
  expect(h1("Ocorrências")).toBe(true);
  expect(container.textContent).not.toContain("Em construção");
});

test("gestor on /painel/operacao/corretores sees the brokers without the accounts block", async () => {
  await open("/painel/operacao/corretores", "gestor");
  expect(navTo()).toBeNull();
  expect(h1("Corretores")).toBe(true);
  expect(container.querySelector('section[aria-label="Contas de acesso"]')).toBeNull();
});

test("admin on /painel/operacao/corretores also gets the accounts block", async () => {
  await open("/painel/operacao/corretores", "admin");
  expect(navTo()).toBeNull();
  expect(container.querySelector('section[aria-label="Contas de acesso"]')).not.toBeNull();
});

test("gestor on /painel/operacao/corretores/:id sees the broker profile", async () => {
  await open("/painel/operacao/corretores/aaaaaaaa-0000-0000-0000-000000000001", "gestor");
  expect(navTo()).toBeNull();
  expect(container.textContent).not.toContain("Em construção");
  expect(container.textContent).toContain("Corretor não encontrado.");
});

test.each([["conhecimento", "Conhecimento"], ["config", "Configuração"]])(
  "gestor on /painel/operacao/%s sees the screen, not the placeholder", async (rota, titulo) => {
    await open(`/painel/operacao/${rota}`, "gestor");
    expect(navTo()).toBeNull();
    expect(h1(titulo)).toBe(true);
    expect(container.textContent).not.toContain("Em construção");
  },
);

test.each(["ocorrencias", "corretores", "corretores/aaaaaaaa-0000-0000-0000-000000000001", "conhecimento", "config"])(
  "corretor on /painel/operacao/%s is sent to the broker screen", async (rota) => {
    await open(`/painel/operacao/${rota}`, "corretor");
    expect(navTo()).toBe("/painel/meus-leads");
  },
);

test("admin keeps the funnel", async () => {
  await open("/painel/funil", "admin");
  expect(navTo()).toBeNull();
  expect(container.querySelector('[data-testid="funil"]')).not.toBeNull();
});
