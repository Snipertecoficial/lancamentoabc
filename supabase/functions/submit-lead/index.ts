import { createDb } from "../_shared/db.ts";
import { allowedOrigins, ipSalt } from "../_shared/config.ts";
import { type CrmLead, deliverOnce, RD_PUBLIC_TOKEN, sendToRdMarketing } from "../_shared/rdcrm.ts";
import { handleSubmitLead } from "./handler.ts";

declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined;

const env = (k: string) => Deno.env.get(k);
const db = createDb(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
// Each production lead with e-mail is also converted in RD Station Marketing (form "espontone") after the reply.
const forwardLead = (lead: CrmLead & { id: string }) => {
  if (!lead.email) return; // RD requires an e-mail
  const job = deliverOnce(lead, db, (l) => sendToRdMarketing(RD_PUBLIC_TOKEN, l)).catch(() => console.error("rd: falha ao marcar o lead"));
  if (typeof EdgeRuntime !== "undefined") EdgeRuntime.waitUntil(job);
};
// Lead roulette (atend): off until go-live, when the secret ATEND_FORM_ATIVO=1 is set (otherwise leads would queue
// opening messages that go out late, once the WhatsApp flows are switched on).
const registrarAtendimento = env("ATEND_FORM_ATIVO") === "1" ? db.registrarEntradaAtend : undefined;
const deps = { ...db, forwardLead, registrarAtendimento, allowedOrigins: allowedOrigins(env), ipSalt: await ipSalt(env) };

Deno.serve((req) => handleSubmitLead(req, deps));
