import { shouldStartLite, isSlowSeeking } from "../liteMode";

const env = ({ reduce = false, saveData = false, deviceMemory } = {}) => ({
  matchMedia: (q) => ({ matches: reduce && q.includes("reduce") }),
  navigator: { connection: { saveData }, ...(deviceMemory !== undefined ? { deviceMemory } : {}) },
});

test("modo leve liga com reduzir movimento, economia de dados ou aparelho com 2 GB ou menos", () => {
  expect(shouldStartLite(env({ reduce: true }))).toBe(true);
  expect(shouldStartLite(env({ saveData: true }))).toBe(true);
  expect(shouldStartLite(env({ deviceMemory: 2 }))).toBe(true);
  expect(shouldStartLite(env({ deviceMemory: 1 }))).toBe(true);
});

test("modo leve fica desligado sem nenhum critério (inclusive no Safari, sem deviceMemory)", () => {
  expect(shouldStartLite(env({ deviceMemory: 8 }))).toBe(false);
  expect(shouldStartLite(env())).toBe(false);
});

test("busca lenta: média das últimas 8 acima de 120 ms; precisa de pelo menos 8 amostras", () => {
  expect(isSlowSeeking(Array(8).fill(200))).toBe(true);
  expect(isSlowSeeking(Array(8).fill(50))).toBe(false);
  expect(isSlowSeeking(Array(5).fill(500))).toBe(false);
  expect(isSlowSeeking([...Array(7).fill(50), 1000])).toBe(true); // média 168 ms
});
