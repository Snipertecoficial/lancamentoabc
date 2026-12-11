import React, { act } from "react";
import { createRoot } from "react-dom/client";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

// react-router-dom v7 ships only an "exports" map, which this Jest (27) cannot resolve.
jest.mock("react-router-dom", () => ({
  Navigate: ({ to, replace }) => <div data-testid="navigate" data-to={to} data-replace={String(!!replace)} />,
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
}), { virtual: true });

// Real auth hook over a fake Supabase client: the gate is tested end to end.
const mockAuth = {
  getSession: jest.fn(),
  signOut: jest.fn(() => Promise.resolve({ error: null })),
  onAuthStateChange: jest.fn(),
};
const mockRpc = jest.fn();
jest.mock("../supabase", () => ({ supabase: { auth: mockAuth, rpc: (...a) => mockRpc(...a) } }));

const { default: RequirePapel, usePainelUser, SoPapel, inicioDoPapel } = require("../RequirePapel");

let root, container, authListener;
async function mount(node) {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => { root.render(node); });
}
beforeEach(() => {
  mockAuth.getSession.mockReset();
  mockAuth.signOut.mockClear();
  mockRpc.mockReset();
  mockAuth.onAuthStateChange.mockImplementation((cb) => {
    authListener = cb;
    return { data: { subscription: { unsubscribe: jest.fn() } } };
  });
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
});

function signedIn(papel, email = "u@x.com") {
  mockAuth.getSession.mockResolvedValue({ data: { session: { user: { email } } }, error: null });
  mockRpc.mockResolvedValue({ data: papel, error: null });
}

function Secret() {
  const { user, papel } = usePainelUser();
  return <p data-testid="secret">dados de {user && user.email} ({papel})</p>;
}
const tree = <RequirePapel><Secret /></RequirePapel>;
const navTo = () => container.querySelector('[data-testid="navigate"]');
const secret = () => container.querySelector('[data-testid="secret"]');

test("loading -> skeleton, no children", async () => {
  mockAuth.getSession.mockReturnValue(new Promise(() => {}));
  await mount(tree);
  expect(container.querySelector('[data-testid="painel-loading"]')).not.toBeNull();
  expect(secret()).toBeNull();
});

test("anon -> redirects to /login, no children", async () => {
  mockAuth.getSession.mockResolvedValue({ data: { session: null }, error: null });
  await mount(tree);
  expect(navTo().getAttribute("data-to")).toBe("/login");
  expect(navTo().getAttribute("data-replace")).toBe("true");
  expect(secret()).toBeNull();
});

test("denied (papel null) -> 'Acesso não autorizado', no children", async () => {
  signedIn(null);
  await mount(tree);
  expect(container.textContent).toContain("Acesso não autorizado");
  expect(secret()).toBeNull();
  expect(container.querySelector('a[href="/login"]')).not.toBeNull();
});

test.each(["admin", "gestor", "corretor"])("%s -> children with user and papel in context", async (papel) => {
  signedIn(papel, "dono@x.com");
  await mount(tree);
  expect(secret().textContent).toBe(`dados de dono@x.com (${papel})`);
});

test("Review Focus 1: role revoked while the session is open -> 'Acesso não autorizado' on the next TOKEN_REFRESHED", async () => {
  signedIn("corretor");
  await mount(tree);
  expect(secret()).not.toBeNull();
  mockRpc.mockResolvedValue({ data: null, error: null });
  await act(async () => {
    authListener("TOKEN_REFRESHED", { user: { email: "u@x.com" } });
    await new Promise((r) => setTimeout(r, 5));
  });
  expect(container.textContent).toContain("Acesso não autorizado");
  expect(secret()).toBeNull();
  expect(mockAuth.signOut).toHaveBeenCalledWith({ scope: "local" });
});

describe("inicioDoPapel", () => {
  test("home of each role", () => {
    expect(inicioDoPapel("admin")).toBe("/painel");
    expect(inicioDoPapel("gestor")).toBe("/painel/operacao");
    expect(inicioDoPapel("corretor")).toBe("/painel/meus-leads");
  });
});

describe("SoPapel", () => {
  const guarded = (papeis) => (
    <RequirePapel><SoPapel papeis={papeis}><Secret /></SoPapel></RequirePapel>
  );

  test("papel in the list -> children", async () => {
    signedIn("gestor");
    await mount(guarded(["admin", "gestor"]));
    expect(secret()).not.toBeNull();
    expect(navTo()).toBeNull();
  });

  test("gestor on an admin-only route -> Navigate to /painel/operacao", async () => {
    signedIn("gestor");
    await mount(guarded(["admin"]));
    expect(navTo().getAttribute("data-to")).toBe("/painel/operacao");
    expect(navTo().getAttribute("data-replace")).toBe("true");
    expect(secret()).toBeNull();
  });

  test("corretor on an admin/gestor route -> Navigate to /painel/meus-leads", async () => {
    signedIn("corretor");
    await mount(guarded(["admin", "gestor"]));
    expect(navTo().getAttribute("data-to")).toBe("/painel/meus-leads");
    expect(secret()).toBeNull();
  });
});
