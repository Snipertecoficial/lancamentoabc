import { DIAS, erroFaixa, erroHorario } from "../lib/horario";

describe("erroFaixa", () => {
  test.each([
    ["08:00", "18:00"],
    ["00:00", "23:59"],
    ["08:00", "24:00"],
    ["23:58", "23:59"],
  ])("%s–%s é válida", (a, b) => expect(erroFaixa(a, b)).toBe(""));

  test.each([
    ["8:00", "18:00"],
    ["08:00", "6pm"],
    ["", ""],
    ["24:00", "24:00"],
    ["25:00", "26:00"],
    ["08:60", "09:00"],
  ])("%s–%s fora do formato", (a, b) => expect(erroFaixa(a, b)).toBe("Use o formato HH:MM, de 00:00 a 23:59 (o fim pode ser 24:00)."));

  test.each([["18:00", "08:00"], ["08:00", "08:00"]])("%s–%s: início antes do fim", (a, b) => {
    expect(erroFaixa(a, b)).toBe("O início deve ser antes do fim.");
  });
});

describe("erroHorario", () => {
  test("null (sempre) e objeto vazio são válidos", () => {
    expect(erroHorario(null)).toBe("");
    expect(erroHorario({})).toBe("");
  });
  test("faixas válidas passam", () => {
    expect(erroHorario({ seg: [["08:00", "12:00"], ["13:00", "18:00"]], sab: [["09:00", "13:00"]] })).toBe("");
  });
  test("faixa inválida devolve o erro dela", () => {
    expect(erroHorario({ seg: [["18:00", "08:00"]] })).toBe("O início deve ser antes do fim.");
  });
  test("dia desconhecido é recusado", () => {
    expect(erroHorario({ feriado: [["08:00", "12:00"]] })).not.toBe("");
  });
  test("DIAS lista os sete dias do banco", () => {
    expect(DIAS.map((d) => d.key).sort()).toEqual(["dom", "qua", "qui", "sab", "seg", "sex", "ter"]);
  });
});
