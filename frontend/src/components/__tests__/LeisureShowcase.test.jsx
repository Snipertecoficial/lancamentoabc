import React, { act } from "react";
import { createRoot } from "react-dom/client";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

const mockOpen = jest.fn(() => true);
jest.mock("@/components/LeadCaptureProvider", () => ({ useLeadCapture: () => ({ open: mockOpen }) }));
jest.mock("@/lib/whatsapp", () => ({ scrollToLeadForm: jest.fn() }));

const LeisureShowcase = require("../immersive/LeisureShowcase").default;
const { LEISURE_SHOWCASE } = require("@/data/leisureShowcase");

let root, container;
beforeEach(async () => {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => { root.render(<LeisureShowcase />); });
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  mockOpen.mockClear();
});
const $ = (s) => container.querySelector(s);
const tiles = () => [...$('[data-testid="leisure-grid"]').querySelectorAll("button")];

test("abas por categoria com a contagem, sem emoji, e a grade troca ao escolher outra", async () => {
  LEISURE_SHOWCASE.forEach((c) => expect($(`[data-testid="leisure-tab-${c.id}"]`).textContent).toContain(c.title));
  expect(container.textContent).not.toMatch(/[\u{1F300}-\u{1FAFF}]/u);
  expect(tiles()).toHaveLength(LEISURE_SHOWCASE[0].items.length);
  await act(async () => { $('[data-testid="leisure-tab-indoor"]').click(); });
  expect(tiles()).toHaveLength(LEISURE_SHOWCASE.find((c) => c.id === "indoor").items.length);
  expect($('[data-testid="leisure-tab-indoor"]').getAttribute("aria-selected")).toBe("true");
});

test("imagens servidas pelo próprio site, otimizadas", () => {
  tiles().forEach((b) => expect(b.querySelector("img").getAttribute("src")).toMatch(/^\/exp\/lazer\/[a-z0-9-]+-800\.webp(\?v=\d+)?$/));
});

test("cada foto mostra o enquadramento escolhido no recorte da grade (pessoa, banheira, rede)", () => {
  const items = LEISURE_SHOWCASE[0].items;
  expect(items.some((it) => it.pos)).toBe(true);
  tiles().forEach((b, i) => expect(b.querySelector("img").style.objectPosition).toBe(items[i].pos || ""));
});

test("tocar num espaço abre em tela cheia; setas navegam; Esc fecha", async () => {
  await act(async () => { tiles()[1].click(); });
  const dialog = () => document.querySelector('[data-testid="leisure-viewer"]');
  expect(dialog().textContent).toContain(LEISURE_SHOWCASE[0].items[1].name);
  await act(async () => { window.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight" })); });
  expect(dialog().textContent).toContain(LEISURE_SHOWCASE[0].items[2].name);
  await act(async () => { window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" })); });
  expect(dialog()).toBeNull();
});

test("os botões de visita abrem o formulário com a origem da galeria", async () => {
  await act(async () => { $('[data-testid="leisure-cta"]').click(); });
  expect(mockOpen).toHaveBeenCalledWith({ source: "exp-lazer" });
  await act(async () => { tiles()[0].click(); });
  const visit = [...document.querySelector('[data-testid="leisure-viewer"]').querySelectorAll("button")].find((b) => b.textContent.includes("pessoalmente"));
  await act(async () => { visit.click(); });
  expect(mockOpen).toHaveBeenCalledWith({ source: "exp-lazer-viewer" });
  expect(document.querySelector('[data-testid="leisure-viewer"]')).toBeNull();
});
