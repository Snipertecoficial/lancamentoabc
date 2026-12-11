import { supabase } from "../supabase";

// Opens the proof-of-contact print through a 60 s signed link.
// -> { url } | { erro: "indisponivel" | "falha" }. A missing object (deleted after 90 days) is not a failure.
export async function abrirPrint(path) {
  if (!path) return { erro: "indisponivel" };
  try {
    const { data, error } = await supabase.storage.from("atend-comprovacoes").createSignedUrl(path, 60);
    if (error) {
      const status = Number(error.statusCode ?? error.status);
      const gone = status === 400 || status === 404 || /object not found/i.test(String(error.message || ""));
      return { erro: gone ? "indisponivel" : "falha" };
    }
    if (!data || !data.signedUrl) return { erro: "falha" };
    return { url: data.signedUrl };
  } catch {
    return { erro: "falha" };
  }
}
