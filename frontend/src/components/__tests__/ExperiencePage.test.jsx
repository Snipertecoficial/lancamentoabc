import React, { act } from "react";
import { createRoot } from "react-dom/client";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock("react-router-dom", () => ({ useNavigate: () => jest.fn(), Link: ({ children }) => children }), { virtual: true });

const mockTrack = jest.fn();
jest.mock("@/lib/radar", () => ({ track: (...a) => mockTrack(...a), isRadarEnabled: () => true, chatCode: () => "A1B2C3" }));

const mockWa = jest.fn();
jest.mock("@/lib/whatsapp", () => ({ openWhatsAppDirect: (...a) => mockWa(...a), scrollToLeadForm: jest.fn() }));

const mockOpen = jest.fn(() => true);
jest.mock("@/components/LeadCaptureProvider", () => ({
  __esModule: true,
  LeadCaptureProvider: ({ children }) => children,
  useLeadCapture: () => ({ open: mockOpen, isOpen: false }),
}));

let mockLite = false;
jest.mock("@/lib/immersive/liteMode", () => ({ shouldStartLite: () => mockLite }));

const mockMounts = [];
const mockDestroy = jest.fn();
jest.mock("@/lib/immersive/scrubEngine", () => ({
  mountScrollWorld: (el, config) => { mockMounts.push(config); return { destroy: mockDestroy }; },
}));

const stub = (id) => () => require("react").createElement("section", { id }, id);
jest.mock("@/components/immersive/TourVideoSection", () => ({ __esModule: true, default: stub("tour") }));
jest.mock("@/components/immersive/LeisureShowcase", () => ({ __esModule: true, default: stub("lazer") }));
jest.mock("@/components/LocationSection", () => ({ __esModule: true, default: stub("localizacao") }));
jest.mock("@/components/FinalForm", () => ({ __esModule: true, default: stub("contato") }));
jest.mock("@/components/FAQ", () => ({ __esModule: true, default: stub("faq") }));
jest.mock("@/components/Footer", () => ({ __esModule: true, default: () => null }));
jest.mock("@/components/CookieConsent", () => ({ __esModule: true, default: () => null }));

const ExperiencePage = require("../ExperiencePage").default;
const { EXP_MESSAGES } = require("@/data/immersiveScenes");

let root, container;
async function mount() {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => { root.render(<ExperiencePage />); });
}
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  mockMounts.length = 0;
  [mockTrack, mockWa, mockOpen, mockDestroy].forEach((m) => m.mockClear());
  mockLite = false;
  jest.useRealTimers();
});

const button = (text) => [...container.querySelectorAll("button")].find((b) => b.textContent.includes(text));

test("a página traz a viagem, a barra de contato e as seções de tour em vídeo, lazer, localização, formulário e FAQ", async () => {
  await mount();
  expect(mockMounts).toHaveLength(1);
  ["tour", "lazer", "localizacao", "contato", "faq"].forEach((id) => expect(container.querySelector(`#${id}`)).not.toBeNull());
  expect(button("Receber condições no WhatsApp")).toBeTruthy();
  expect(button("Receber tabela")).toBeTruthy();
});

test("barra: WhatsApp abre a conversa com a mensagem da experiência; contato abre o formulário", async () => {
  await mount();
  await act(async () => { button("Receber condições no WhatsApp").click(); });
  expect(mockWa).toHaveBeenCalledWith(EXP_MESSAGES.bar, "exp-bar");
  await act(async () => { button("Receber tabela").click(); });
  expect(mockOpen).toHaveBeenCalledWith({ source: "exp-bar" });
});

test("botões das cenas: WhatsApp com a mensagem da cena, formulário com a origem da cena, rolagem até o lazer", async () => {
  await mount();
  const cfg = mockMounts[0];
  const idx = (id) => cfg.sections.findIndex((s) => s.id === id);
  await act(async () => { cfg.onCta(idx("exp-apartamento"), "primary"); });
  expect(mockWa).toHaveBeenCalledWith(EXP_MESSAGES.apartamento, "exp-apartamento");
  await act(async () => { cfg.onCta(idx("exp-fogo"), "primary"); });
  expect(mockOpen).toHaveBeenCalledWith({ source: "exp-fogo" });
  const lazer = container.querySelector("#lazer");
  lazer.scrollIntoView = jest.fn();
  await act(async () => { cfg.onCta(idx("exp-bar"), "primary"); });
  expect(lazer.scrollIntoView).toHaveBeenCalled();
  await act(async () => { cfg.onCta(idx("exp-planta"), "secondary"); });
  expect(mockWa).toHaveBeenCalledWith(EXP_MESSAGES.planta, "exp-planta");
});

test("cada cena vira section_view no Radar com o tempo que a pessoa ficou nela", async () => {
  jest.useFakeTimers();
  jest.setSystemTime(new Date("2026-12-01T12:00:00Z"));
  await mount();
  const cfg = mockMounts[0];
  await act(async () => { cfg.onSection(0); });
  jest.setSystemTime(new Date("2026-12-01T12:00:04Z"));
  await act(async () => { cfg.onSection(1); });
  expect(mockTrack).toHaveBeenCalledWith("section_view", { seconds: 4 }, { section: "exp-chegada" });
});

test("sair da página desmonta o motor", async () => {
  await mount();
  await act(async () => { root.unmount(); });
  expect(mockDestroy).toHaveBeenCalled();
  root = createRoot(container); // afterEach unmounts again
});

test("modo leve: aparelho fraco começa sem vídeo; busca lenta remonta sem vídeo", async () => {
  mockLite = true;
  await mount();
  expect(mockMounts[0].lite).toBe(true);
  mockLite = false;
  await act(async () => { root.unmount(); });
  root = createRoot(container);
  mockMounts.length = 0;
  await act(async () => { root.render(<ExperiencePage />); });
  expect(mockMounts[0].lite).toBe(false);
  await act(async () => { mockMounts[0].onSlow(); });
  expect(mockDestroy).toHaveBeenCalled();
  expect(mockMounts[mockMounts.length - 1].lite).toBe(true);
});
