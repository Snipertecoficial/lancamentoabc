import { sha256Hex } from "../_shared/hash.ts";

// Prints de comprovação (Tarefa 4 da Fase 2a). A autenticação é a assinatura HMAC conferida no banco
// (atend_assinatura_ok): x-atend-sig = hex(HMAC-SHA256(ts + "." + sha256hex(corpo))) com o segredo do Vault.
// O log nunca leva corpo, cabeçalhos de assinatura nem telefone: só mensagens fixas.
export type AtendPrintsDeps = {
  verificar(ts: string, hash: string, sig: string): Promise<boolean>;
  upload(path: string, bytes: Uint8Array, type: string): Promise<void>;
  vencidos(n: number): Promise<string[]>;
  remover(paths: string[]): Promise<void>;
  marcar(paths: string[]): Promise<number>;
};

export const MAX_BYTES = 5 * 1024 * 1024;
const LIMPAR_LOTE = 200;
const EXTENSOES: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp" };
const TS_RE = /^\d{1,12}$/;
const SIG_RE = /^[0-9a-f]{64}$/;

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

async function sha256HexBytes(bytes: Uint8Array<ArrayBuffer>): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(buf), (b) => b.toString(16).padStart(2, "0")).join("");
}

// AAAA/MM no fuso de São Paulo
function anoMes(): string {
  const p = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo", year: "numeric", month: "2-digit" })
    .formatToParts(new Date());
  const v = (t: string) => p.find((x) => x.type === t)!.value;
  return `${v("year")}/${v("month")}`;
}

async function assinaturaOk(req: Request, hash: string, deps: AtendPrintsDeps): Promise<boolean> {
  const ts = req.headers.get("x-atend-ts") ?? "";
  const sig = req.headers.get("x-atend-sig") ?? "";
  if (!TS_RE.test(ts) || !SIG_RE.test(sig)) return false;
  return await deps.verificar(ts, hash, sig);
}

export async function handleAtendPrints(req: Request, deps: AtendPrintsDeps): Promise<Response> {
  if (req.method !== "POST") return json(405, { error: "metodo" });
  const rota = new URL(req.url).pathname.replace(/\/+$/, "");

  try {
    if (rota.endsWith("/upload")) {
      const bytes = new Uint8Array(await req.arrayBuffer());
      if (!(await assinaturaOk(req, await sha256HexBytes(bytes), deps))) return json(401, { error: "assinatura" });
      const tipo = (req.headers.get("content-type") ?? "").split(";")[0].trim().toLowerCase();
      const ext = EXTENSOES[tipo];
      if (!ext) return json(415, { error: "tipo" });
      if (bytes.byteLength > MAX_BYTES) return json(413, { error: "tamanho" });
      const path = `${anoMes()}/${crypto.randomUUID()}.${ext}`;
      await deps.upload(path, bytes, tipo);
      return json(200, { path });
    }

    if (rota.endsWith("/limpar")) {
      if (!(await assinaturaOk(req, await sha256Hex(""), deps))) return json(401, { error: "assinatura" });
      const paths = await deps.vencidos(LIMPAR_LOTE);
      if (paths.length === 0) return json(200, { apagados: 0 });
      await deps.remover(paths);
      return json(200, { apagados: await deps.marcar(paths) });
    }
  } catch {
    // mensagem fixa: o erro pode citar dados do pedido, então não vai para o log
    console.error("atend-prints: falha interna");
    return json(500, { error: "interno" });
  }

  return json(404, { error: "rota" });
}
