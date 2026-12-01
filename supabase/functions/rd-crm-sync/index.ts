import { createDb } from "../_shared/db.ts";
import { sendToRdCrm } from "../_shared/rdcrm.ts";
import { syncPendingLeads } from "./handler.ts";

// Sends the leads still missing in RD CRM. Safe to call any time: each lead is claimed before it is sent.
const db = createDb(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  const token = Deno.env.get("RD_CRM_TOKEN");
  try {
    const r = await syncPendingLeads(token, db, (lead) => sendToRdCrm(token!, lead));
    return Response.json({ ok: true, ...r });
  } catch {
    console.error("rd-crm-sync failed");
    return Response.json({ ok: false }, { status: 500 });
  }
});
