import React, { act, useState } from "react";
import { createRoot } from "react-dom/client";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

const HorarioEditor = require("../HorarioEditor").default;

let root, container, onChange;
async function mount(value) {
  onChange = jest.fn();
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => { root.render(<HorarioEditor value={value} onChange={onChange} />); });
}
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
});

const byLabel = (l) => container.querySelector(`[aria-label="${l}"]`);
const sempre = () => [...container.querySelectorAll("input[type=checkbox]")].find((c) => c.parentElement.textContent.includes("Sempre disponível"));
async function click(el) { await act(async () => { el.click(); }); }
async function type(el, value) {
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(el, value);
    el.dispatchEvent(new Event("input", { bubbles: true }));
  });
}

test("value null: 'Sempre disponível' marcado e nenhum campo de faixa", async () => {
  await mount(null);
  expect(sempre().checked).toBe(true);
  expect(container.querySelectorAll("input[type=text]")).toHaveLength(0);
});

test("desmarcar 'Sempre disponível' emite {} e marcar de novo emite null", async () => {
  await mount(null);
  await click(sempre());
  expect(onChange).toHaveBeenLastCalledWith({});
  await act(async () => { root.render(<HorarioEditor value={{ seg: [["08:00", "18:00"]] }} onChange={onChange} />); });
  expect(sempre().checked).toBe(false);
  await click(sempre());
  expect(onChange).toHaveBeenLastCalledWith(null);
});

test("mostra as faixas do jsonb por dia", async () => {
  await mount({ seg: [["08:00", "12:00"], ["13:00", "18:00"]] });
  expect(byLabel("Segunda faixa 1 início").value).toBe("08:00");
  expect(byLabel("Segunda faixa 1 fim").value).toBe("12:00");
  expect(byLabel("Segunda faixa 2 início").value).toBe("13:00");
  expect(byLabel("Terça faixa 1 início")).toBeNull();
  expect(container.textContent).toContain("Segunda");
  expect(container.textContent).toContain("Domingo");
});

test("editar o início emite o jsonb novo sem mutar o anterior", async () => {
  const value = { seg: [["08:00", "18:00"]] };
  await mount(value);
  await type(byLabel("Segunda faixa 1 início"), "09:30");
  expect(onChange).toHaveBeenLastCalledWith({ seg: [["09:30", "18:00"]] });
  expect(value).toEqual({ seg: [["08:00", "18:00"]] });
});

test("adicionar faixa num dia novo cria 08:00–18:00", async () => {
  await mount({ seg: [["08:00", "18:00"]] });
  await click(byLabel("Adicionar faixa em Terça"));
  expect(onChange).toHaveBeenLastCalledWith({ seg: [["08:00", "18:00"]], ter: [["08:00", "18:00"]] });
});

test("remover a última faixa tira o dia do jsonb", async () => {
  await mount({ seg: [["08:00", "18:00"]], ter: [["08:00", "18:00"]] });
  await click(byLabel("Remover faixa 1 de Segunda"));
  expect(onChange).toHaveBeenLastCalledWith({ ter: [["08:00", "18:00"]] });
});

test("faixa inválida mostra o erro junto ao campo", async () => {
  await mount({ seg: [["18:00", "08:00"]] });
  const inicio = byLabel("Segunda faixa 1 início");
  expect(inicio.getAttribute("aria-invalid")).toBe("true");
  const erro = container.querySelector(`[id="${inicio.getAttribute("aria-describedby")}"]`);
  expect(erro.textContent).toBe("O início deve ser antes do fim.");
});

test("faixa válida não mostra erro", async () => {
  await mount({ seg: [["08:00", "24:00"]] });
  expect(byLabel("Segunda faixa 1 início").getAttribute("aria-invalid")).toBe("false");
  expect(container.textContent).not.toContain("HH:MM");
});

test("sem nenhuma faixa avisa que o corretor não recebe leads", async () => {
  await mount({});
  expect(container.textContent).toContain("Sem faixas, o corretor não recebe leads.");
});

test("controlado por estado: digitar, adicionar e remover fluem de ponta a ponta", async () => {
  let last;
  function Harness() {
    const [v, setV] = useState({});
    last = v;
    return <HorarioEditor value={v} onChange={setV} />;
  }
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => { root.render(<Harness />); });
  await click(byLabel("Adicionar faixa em Sábado"));
  await type(byLabel("Sábado faixa 1 fim"), "13:00");
  expect(last).toEqual({ sab: [["08:00", "13:00"]] });
  await click(byLabel("Remover faixa 1 de Sábado"));
  expect(last).toEqual({});
});

test("rótulo da opção nula e aviso sem faixas podem ser trocados; o padrão continua o do corretor", async () => {
  await mount({});
  expect(container.textContent).toContain("Sempre disponível");
  expect(container.textContent).toContain("Sem faixas, o corretor não recebe leads.");
  await act(async () => {
    root.render(<HorarioEditor value={{}} onChange={onChange} rotuloSempre="Sempre aberta (24 h)" avisoSemFaixas="Sem faixas, a operação não abre." />);
  });
  expect(container.textContent).toContain("Sempre aberta (24 h)");
  expect(container.textContent).not.toContain("Sempre disponível");
  expect(container.textContent).toContain("Sem faixas, a operação não abre.");
  expect(container.textContent).not.toContain("o corretor não recebe leads");
});
