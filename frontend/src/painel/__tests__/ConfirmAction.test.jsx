import React, { act } from "react";
import { createRoot } from "react-dom/client";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

const ConfirmAction = require("../ConfirmAction").default;

let root, container;
async function mount(props) {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => {
    root.render(<ConfirmAction label="Devolver à roleta" confirmLabel="Devolver" aviso="O lead volta para a fila." {...props} />);
  });
}
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
});

const btn = (text) => [...container.querySelectorAll("button")].find((b) => b.textContent === text);
async function type(el, value) {
  await act(async () => {
    const set = Object.getOwnPropertyDescriptor(el.constructor.prototype, "value").set;
    set.call(el, value);
    el.dispatchEvent(new Event("input", { bubbles: true }));
  });
}

test("closed by default: only the trigger button, no aviso", async () => {
  await mount({ onConfirm: jest.fn() });
  expect(btn("Devolver à roleta")).toBeDefined();
  expect(container.textContent).not.toContain("O lead volta para a fila.");
});

test("opens in place with the aviso; Cancelar closes without calling onConfirm", async () => {
  const onConfirm = jest.fn();
  await mount({ onConfirm });
  await act(async () => { btn("Devolver à roleta").click(); });
  expect(container.textContent).toContain("O lead volta para a fila.");
  await act(async () => { btn("Cancelar").click(); });
  expect(container.textContent).not.toContain("O lead volta para a fila.");
  expect(btn("Devolver à roleta")).toBeDefined();
  expect(onConfirm).not.toHaveBeenCalled();
});

test("Confirmar calls onConfirm and closes on success", async () => {
  const onConfirm = jest.fn(() => Promise.resolve());
  await mount({ onConfirm });
  await act(async () => { btn("Devolver à roleta").click(); });
  await act(async () => { btn("Devolver").click(); });
  expect(onConfirm).toHaveBeenCalledTimes(1);
  expect(container.textContent).not.toContain("O lead volta para a fila.");
});

test("pedeObs: Confirmar stays disabled while the note is empty, and onConfirm receives it", async () => {
  const onConfirm = jest.fn(() => Promise.resolve());
  await mount({ onConfirm, pedeObs: true, obsLabel: "Motivo" });
  await act(async () => { btn("Devolver à roleta").click(); });
  const field = container.querySelector("textarea, input");
  expect(container.textContent).toContain("Motivo");
  expect(btn("Devolver").disabled).toBe(true);
  await type(field, "   ");
  expect(btn("Devolver").disabled).toBe(true);
  await type(field, "Cliente pediu");
  expect(btn("Devolver").disabled).toBe(false);
  await act(async () => { btn("Devolver").click(); });
  expect(onConfirm).toHaveBeenCalledWith("Cliente pediu");
});

test("shows 'Enviando…' while onConfirm runs and disables the buttons", async () => {
  let resolve;
  const onConfirm = jest.fn(() => new Promise((r) => { resolve = r; }));
  await mount({ onConfirm });
  await act(async () => { btn("Devolver à roleta").click(); });
  await act(async () => { btn("Devolver").click(); });
  expect(container.textContent).toContain("Enviando…");
  expect(btn("Cancelar").disabled).toBe(true);
  await act(async () => { resolve(); });
  expect(container.textContent).not.toContain("Enviando…");
});

test("error is translated into role=alert and the confirmation stays open", async () => {
  const onConfirm = jest.fn(() => Promise.reject({ code: "42501", message: "nope" }));
  await mount({ onConfirm });
  await act(async () => { btn("Devolver à roleta").click(); });
  await act(async () => { btn("Devolver").click(); });
  expect(container.querySelector('[role="alert"]').textContent).toBe("Você não tem permissão para esta ação.");
  expect(container.textContent).toContain("O lead volta para a fila.");
  expect(btn("Devolver").disabled).toBe(false);
});
