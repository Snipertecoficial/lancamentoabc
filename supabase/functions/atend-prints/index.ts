import { createClient } from "npm:@supabase/supabase-js@2";
import { handleAtendPrints } from "./handler.ts";

// Liga as dependências do handler ao supabase-js com a service role do ambiente (mesmo padrão de submit-lead).
const BUCKET = "atend-comprovacoes";
const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});
const check = (error: { message: string } | null) => {
  if (error) throw new Error(error.message);
};

const deps = {
  async verificar(ts: string, hash: string, sig: string) {
    const { data, error } = await sb.rpc("atend_assinatura_ok", { p_ts: ts, p_hash: hash, p_sig: sig });
    check(error);
    return data === true;
  },
  async upload(path: string, bytes: Uint8Array, type: string) {
    check((await sb.storage.from(BUCKET).upload(path, bytes, { contentType: type, upsert: false })).error);
  },
  async vencidos(n: number) {
    const { data, error } = await sb.rpc("atend_prints_vencidos", { p_limite: n });
    check(error);
    return (data ?? []) as string[];
  },
  async remover(paths: string[]) {
    check((await sb.storage.from(BUCKET).remove(paths)).error);
  },
  async marcar(paths: string[]) {
    const { data, error } = await sb.rpc("atend_prints_marcar_apagados", { p_paths: paths });
    check(error);
    return data as number;
  },
};

Deno.serve((req) => handleAtendPrints(req, deps));
