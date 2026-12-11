import { assert, assertEquals, assertMatch } from "jsr:@std/assert@1";
import { type AtendPrintsDeps, handleAtendPrints, MAX_BYTES } from "./handler.ts";
import { sha256Hex } from "../_shared/hash.ts";

const BASE = "https://exemplo.invalid/functions/v1/atend-prints";
const TS = "1796000000";
const SIG = "a".repeat(64);
const CORPO = new TextEncoder().encode("CORPO-PNG-T19-NAO-PODE-IR-PARA-LOG");

function fakeDeps(over: Partial<AtendPrintsDeps> = {}) {
  const calls = {
    verificar: [] as [string, string, string][],
    upload: [] as [string, Uint8Array, string][],
    vencidos: [] as number[],
    remover: [] as string[][],
    marcar: [] as string[][],
  };
  const deps: AtendPrintsDeps = {
    verificar: (ts, hash, sig) => {
      calls.verificar.push([ts, hash, sig]);
      return Promise.resolve(true);
    },
    upload: (path, bytes, type) => {
      calls.upload.push([path, bytes, type]);
      return Promise.resolve();
    },
    vencidos: (n) => {
      calls.vencidos.push(n);
      return Promise.resolve(["2026/09/a.png", "2026/09/b.jpg"]);
    },
    remover: (paths) => {
      calls.remover.push(paths);
      return Promise.resolve();
    },
    marcar: (paths) => {
      calls.marcar.push(paths);
      return Promise.resolve(paths.length);
    },
    ...over,
  };
  return { deps, calls };
}

function pedido(rota: string, corpo: Uint8Array<ArrayBuffer> | null, tipo = "image/png", assinado = true) {
  const headers = new Headers();
  if (tipo) headers.set("content-type", tipo);
  if (assinado) {
    headers.set("x-atend-ts", TS);
    headers.set("x-atend-sig", SIG);
  }
  return new Request(`${BASE}/${rota}`, { method: "POST", headers, body: corpo });
}

Deno.test("upload sem assinatura -> 401 e nada é verificado nem gravado", async () => {
  const { deps, calls } = fakeDeps();
  const r = await handleAtendPrints(pedido("upload", CORPO, "image/png", false), deps);
  assertEquals(r.status, 401);
  assertEquals(calls.verificar.length, 0);
  assertEquals(calls.upload.length, 0);
});

Deno.test("upload com verificar falso -> 401 e o upload não é chamado", async () => {
  const { deps, calls } = fakeDeps({ verificar: () => Promise.resolve(false) });
  const r = await handleAtendPrints(pedido("upload", CORPO), deps);
  assertEquals(r.status, 401);
  assertEquals(calls.upload.length, 0);
});

Deno.test("upload: verificar recebe ts, sha256hex do corpo e sig", async () => {
  const { deps, calls } = fakeDeps();
  await handleAtendPrints(pedido("upload", CORPO), deps);
  const esperado = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", CORPO)),
    (b) => b.toString(16).padStart(2, "0")).join("");
  assertEquals(calls.verificar, [[TS, esperado, SIG]]);
});

// corpo em stream que registra quanto foi puxado (prova se o handler leu ou não o corpo)
function corpoEspiao(pedaco: number, total = Infinity) {
  const estado = { puxados: 0, cancelado: false };
  const stream = new ReadableStream<Uint8Array>({
    pull(c) {
      if (estado.puxados >= total) return c.close();
      estado.puxados += pedaco;
      c.enqueue(new Uint8Array(pedaco));
    },
    cancel() {
      estado.cancelado = true;
    },
  }, { highWaterMark: 0 }); // sem pré-leitura: só conta o que o handler de fato puxar
  return { stream, estado };
}

function pedidoStream(stream: ReadableStream<Uint8Array>, assinado: boolean) {
  const headers = new Headers({ "content-type": "image/png" });
  if (assinado) {
    headers.set("x-atend-ts", TS);
    headers.set("x-atend-sig", SIG);
  }
  return new Request(`${BASE}/upload`, { method: "POST", headers, body: stream });
}

Deno.test("upload sem assinatura -> 401 sem ler o corpo", async () => {
  const { deps, calls } = fakeDeps();
  const { stream, estado } = corpoEspiao(64 * 1024, 1024 * 1024);
  const r = await handleAtendPrints(pedidoStream(stream, false), deps);
  assertEquals(r.status, 401);
  assertEquals(estado.puxados, 0);
  assertEquals(calls.verificar.length + calls.upload.length, 0);
});

Deno.test("upload com assinatura malformada -> 401 sem ler o corpo nem chamar verificar", async () => {
  const { deps, calls } = fakeDeps();
  const { stream, estado } = corpoEspiao(64 * 1024, 1024 * 1024);
  const req = pedidoStream(stream, false);
  req.headers.set("x-atend-ts", TS);
  req.headers.set("x-atend-sig", "nao-e-hex");
  const r = await handleAtendPrints(req, deps);
  assertEquals(r.status, 401);
  assertEquals(estado.puxados, 0);
  assertEquals(calls.verificar.length, 0);
});

Deno.test("upload: corpo de 20 MB -> 413 parando no teto, sem verificar nem gravar", async () => {
  const { deps, calls } = fakeDeps();
  const pedaco = 64 * 1024;
  const { stream, estado } = corpoEspiao(pedaco, 4 * MAX_BYTES);
  const r = await handleAtendPrints(pedidoStream(stream, true), deps);
  assertEquals(r.status, 413);
  // para no primeiro pedaço que passa de MAX_BYTES + 1: nunca puxa mais que isso
  assert(estado.puxados <= MAX_BYTES + 1 + pedaco, `puxou ${estado.puxados} bytes`);
  assert(estado.cancelado, "o stream deveria ser cancelado");
  assertEquals(calls.verificar.length + calls.upload.length, 0);
});

Deno.test("upload: corpo de exatamente 5 MB em pedaços -> 200", async () => {
  const { deps, calls } = fakeDeps();
  const { stream } = corpoEspiao(1024 * 1024, MAX_BYTES);
  const r = await handleAtendPrints(pedidoStream(stream, true), deps);
  assertEquals(r.status, 200);
  assertEquals(calls.upload[0][1].byteLength, MAX_BYTES);
});

Deno.test("upload text/plain -> 415 e o upload não é chamado", async () => {
  const { deps, calls } = fakeDeps();
  const r = await handleAtendPrints(pedido("upload", CORPO, "text/plain"), deps);
  assertEquals(r.status, 415);
  assertEquals(calls.upload.length, 0);
});

Deno.test("upload de 5 MB + 1 byte -> 413 e o upload não é chamado", async () => {
  const { deps, calls } = fakeDeps();
  assertEquals(MAX_BYTES, 5 * 1024 * 1024);
  const r = await handleAtendPrints(pedido("upload", new Uint8Array(MAX_BYTES + 1)), deps);
  assertEquals(r.status, 413);
  assertEquals(calls.upload.length, 0);
});

Deno.test("upload válido -> 200 {path} em AAAA/MM/<uuid>.<ext> e grava os bytes com o tipo", async () => {
  for (const [tipo, ext] of [["image/png", "png"], ["image/jpeg", "jpg"], ["image/webp", "webp"]]) {
    const { deps, calls } = fakeDeps();
    const r = await handleAtendPrints(pedido("upload", CORPO, tipo), deps);
    assertEquals(r.status, 200);
    const { path } = await r.json();
    assertMatch(path, /^\d{4}\/\d{2}\/[0-9a-f-]{36}\.(jpg|png|webp)$/);
    assert(path.endsWith("." + ext));
    assertEquals(calls.upload.length, 1);
    assertEquals(calls.upload[0][0], path);
    assertEquals(calls.upload[0][1], CORPO);
    assertEquals(calls.upload[0][2], tipo);
  }
});

Deno.test("limpar: assinatura sobre sha256hex(\"\"), remove os vencidos e marca", async () => {
  const { deps, calls } = fakeDeps();
  const r = await handleAtendPrints(pedido("limpar", null, ""), deps);
  assertEquals(r.status, 200);
  assertEquals(await r.json(), { apagados: 2 });
  assertEquals(calls.verificar, [[TS, await sha256Hex(""), SIG]]);
  assertEquals(calls.vencidos, [200]);
  assertEquals(calls.remover, [["2026/09/a.png", "2026/09/b.jpg"]]);
  assertEquals(calls.marcar, [["2026/09/a.png", "2026/09/b.jpg"]]);
});

Deno.test("limpar com verificar falso -> 401 e nada é removido", async () => {
  const { deps, calls } = fakeDeps({ verificar: () => Promise.resolve(false) });
  const r = await handleAtendPrints(pedido("limpar", null, ""), deps);
  assertEquals(r.status, 401);
  assertEquals(calls.vencidos.length + calls.remover.length + calls.marcar.length, 0);
});

Deno.test("limpar: se remover falha, não marca como apagado (500)", async () => {
  const { deps, calls } = fakeDeps({ remover: () => Promise.reject(new Error("falha storage")) });
  const r = await handleAtendPrints(pedido("limpar", null, ""), deps);
  assertEquals(r.status, 500);
  assertEquals(calls.marcar.length, 0);
});

Deno.test("limpar sem vencidos -> {apagados: 0} sem chamar remover", async () => {
  const { deps, calls } = fakeDeps({ vencidos: () => Promise.resolve([]) });
  const r = await handleAtendPrints(pedido("limpar", null, ""), deps);
  assertEquals(await r.json(), { apagados: 0 });
  assertEquals(calls.remover.length + calls.marcar.length, 0);
});

Deno.test("rota desconhecida -> 404; GET -> 405", async () => {
  const { deps } = fakeDeps();
  assertEquals((await handleAtendPrints(pedido("outra", CORPO), deps)).status, 404);
  assertEquals((await handleAtendPrints(new Request(`${BASE}/upload`), deps)).status, 405);
});

Deno.test("nenhum console.* recebe o corpo, a assinatura nem o ts (spy)", async () => {
  const vistos: string[] = [];
  const metodos = ["log", "info", "warn", "error", "debug"] as const;
  const originais = metodos.map((m) => console[m]);
  for (const m of metodos) console[m] = (...args: unknown[]) => vistos.push(args.map((a) => String(a)).join(" "));
  try {
    const cenarios: Partial<AtendPrintsDeps>[] = [
      {},
      { verificar: () => Promise.resolve(false) },
      { verificar: () => Promise.reject(new Error("falha rpc")) },
      { upload: () => Promise.reject(new Error("falha storage")) },
      { remover: () => Promise.reject(new Error("falha storage")) },
    ];
    for (const over of cenarios) {
      const { deps } = fakeDeps(over);
      await handleAtendPrints(pedido("upload", CORPO), deps);
      await handleAtendPrints(pedido("upload", CORPO, "text/plain"), deps);
      await handleAtendPrints(pedido("limpar", null, ""), deps);
    }
  } finally {
    metodos.forEach((m, i) => (console[m] = originais[i]));
  }
  assert(vistos.length > 0, "o spy não capturou nada (os cenários de falha deveriam logar)");
  const tudo = vistos.join("\n");
  assert(!tudo.includes("CORPO-PNG-T19"), "corpo apareceu no log");
  assert(!tudo.includes(SIG), "assinatura apareceu no log");
  assert(!tudo.includes(TS), "ts apareceu no log");
});
