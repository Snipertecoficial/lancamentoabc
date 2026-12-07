import { snapTarget } from "../snap";

const base = { points: [0, 1000, 2000, 3000], tol: 10, minMove: 60, freeAbove: 3500 };
const t = (o) => snapTarget({ ...base, ...o });

test("rolar para baixo voa até a próxima parada", () => {
  expect(t({ y: 1100, dir: 1, moved: 100 })).toBe(2000);
  expect(t({ y: 1900, dir: 1, moved: 900 })).toBe(2000);
});

test("rolar para cima volta à parada anterior", () => {
  expect(t({ y: 1900, dir: -1, moved: -100 })).toBe(1000);
  expect(t({ y: 1100, dir: -1, moved: -900 })).toBe(1000);
});

test("um toque acidental volta à parada mais próxima", () => {
  expect(t({ y: 1040, dir: 1, moved: 40 })).toBe(1000);
  expect(t({ y: 1960, dir: -1, moved: -40 })).toBe(2000);
});

test("já parado numa parada: não mexe", () => {
  expect(t({ y: 2005, dir: 1, moved: 300 })).toBeNull();
});

test("depois da última parada: descer é livre, subir volta para ela", () => {
  expect(t({ y: 3200, dir: 1, moved: 200 })).toBeNull();
  expect(t({ y: 3200, dir: -1, moved: -200 })).toBe(3000);
  expect(t({ y: 3600, dir: -1, moved: -200 })).toBeNull(); // already in the page content
});
