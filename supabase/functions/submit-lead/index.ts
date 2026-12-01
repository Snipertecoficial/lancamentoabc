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
const deps = { ...db, forwardLead, allowedOrigins: allowedOrigins(env), ipSalt: await ipSalt(env) };

Deno.serve((req) => handleSubmitLead(req, deps));
