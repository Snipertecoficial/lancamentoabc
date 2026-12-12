import fs from "fs";
import path from "path";
import { PARA_QUE_SERVE } from "../ParaQueServe";

// Cada tela que usa <ParaQueServe tela="..."> precisa ter texto no mapa.
test("toda tela do painel com 'Para que serve' tem texto", () => {
  const dir = path.join(__dirname, "..", "pages");
  const usadas = fs.readdirSync(dir).flatMap((f) =>
    [...fs.readFileSync(path.join(dir, f), "utf8").matchAll(/<ParaQueServe tela="(\w+)"/g)].map((m) => m[1]));
  expect(usadas.length).toBe(11);
  for (const t of usadas) expect(PARA_QUE_SERVE[t]).toEqual(expect.stringMatching(/.{40,}/));
});
