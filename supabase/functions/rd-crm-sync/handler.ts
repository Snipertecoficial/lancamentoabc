import { type CrmLead, type CrmStore, deliverOnce } from "../_shared/rdcrm.ts";

export type SyncDeps = CrmStore & { listPendingCrmLeads(): Promise<(CrmLead & { id: string })[]> };

/** Sends production leads not yet in RD Station CRM (old ones, and any whose first send failed). */
export async function syncPendingLeads(
  token: string | undefined,
  deps: SyncDeps,
  send: (lead: CrmLead) => Promise<boolean>,
): Promise<{ skipped?: "no_token"; sent: number; failed: number }> {
  if (!token) return { skipped: "no_token", sent: 0, failed: 0 };
  let sent = 0, failed = 0;
  for (const lead of await deps.listPendingCrmLeads()) {
    const r = await deliverOnce(lead, deps, send);
    if (r === "sent") sent++;
    if (r === "failed") failed++;
  }
  return { sent, failed };
}
