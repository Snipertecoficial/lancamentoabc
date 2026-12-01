// Copies a site lead into RD Station CRM as a new deal (API v1, token per CRM user in the query string).
// Best effort: the lead is already saved in the Radar; a failure here only logs, never with personal data.

export type CrmLead = {
  name: string;
  phone_e164: string;
  email: string | null;
  intent: "morar" | "investir" | null;
  submitted_at?: string; // when the visitor sent the form (RD only records when it receives the conversion)
  session?: Record<string, string | null | undefined>; // the visit's utm_*, gclid/gbraid/wbraid, referrer, device
};

const RD_CRM_DEALS = "https://crm.rdstation.com/api/v1/deals";
const TIMEOUT_MS = 8000;

export function rdCrmDealBody(lead: CrmLead) {
  return {
    deal: { name: `${lead.name} — Site lançamento SA/SBC${lead.intent ? ` (${lead.intent})` : ""}` },
    contacts: [{
      name: lead.name,
      phones: [{ phone: lead.phone_e164, type: "cellphone" }],
      emails: lead.email ? [{ email: lead.email }] : [],
    }],
  };
}

export async function sendToRdCrm(
  token: string,
  lead: CrmLead,
  fetchFn: typeof fetch = fetch,
): Promise<boolean> {
  try {
    const res = await fetchFn(`${RD_CRM_DEALS}?token=${encodeURIComponent(token)}`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json" },
      body: JSON.stringify(rdCrmDealBody(lead)),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!res.ok) {
      console.error(`rd-crm: HTTP ${res.status}`);
      return false;
    }
    return true;
  } catch {
    console.error("rd-crm: falha de rede");
    return false;
  }
}

// leads.rd_crm_sent_at marks a lead as delivered; the claim is atomic so two senders never post the same lead.
export type CrmStore = {
  claimLeadForCrm(id: string): Promise<boolean>;
  releaseLeadForCrm(id: string): Promise<void>;
};

export async function deliverOnce(
  lead: CrmLead & { id: string },
  store: CrmStore,
  send: (lead: CrmLead) => Promise<boolean>,
): Promise<"sent" | "skipped" | "failed"> {
  if (!await store.claimLeadForCrm(lead.id)) return "skipped";
  const { id: _id, ...crmLead } = lead;
  if (await send(crmLead)) return "sent";
  await store.releaseLeadForCrm(lead.id); // the sync job retries it later
  return "failed";
}

// RD Station Marketing: the same conversion the site's old RD form ("espontone") made. The public token is
// the one RD prints inside that form's embed code, so it is not a secret. RD requires an e-mail.
export const RD_PUBLIC_TOKEN = "70ff915e8266c1c9bba4c33106127a2d";
const RD_CONVERSIONS = "https://api.rd.services/platform/conversions";

export async function sendToRdMarketing(
  publicToken: string,
  lead: CrmLead,
  fetchFn: typeof fetch = fetch,
): Promise<boolean> {
  if (!lead.email) return false;
  try {
    const res = await fetchFn(`${RD_CONVERSIONS}?api_key=${encodeURIComponent(publicToken)}`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json" },
      body: JSON.stringify({ event_type: "CONVERSION", event_family: "CDP", payload: rdMarketingPayload(lead) }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!res.ok) {
      console.error(`rd-marketing: HTTP ${res.status}`);
      return false;
    }
    return true;
  } catch {
    console.error("rd-marketing: falha de rede");
    return false;
  }
}

const DEVICE_TAG: Record<string, string> = { mobile: "celular", tablet: "tablet", desktop: "computador" };

/** "lead-29-11-2026-17h40" in Brasília time. */
function dateTag(iso: string): string {
  const f = new Intl.DateTimeFormat("pt-BR", {
    timeZone: "America/Sao_Paulo", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).formatToParts(new Date(iso));
  const v = (t: string) => f.find((x) => x.type === t)!.value;
  return `lead-${v("day")}-${v("month")}-${v("year")}-${v("hour")}h${v("minute")}`;
}

/** The conversion sent to RD: contact, where the visit came from, intent, device and when the form was sent. */
export function rdMarketingPayload(lead: CrmLead): Record<string, unknown> {
  const s = lead.session ?? {};
  const fromAds = !!(s.gclid || s.gbraid || s.wbraid);
  let referrerHost = "";
  try { referrerHost = s.referrer ? new URL(s.referrer).hostname.replace(/^www\./, "") : ""; } catch { /* bad referrer */ }
  const source = s.utm_source || (fromAds ? "google" : referrerHost || "direto");
  const medium = s.utm_medium || (fromAds ? "cpc" : "");
  const tags = ["site-lancamento"];
  if (fromAds) tags.push("google-ads");
  if (lead.intent) tags.push(lead.intent);
  if (s.device && DEVICE_TAG[s.device]) tags.push(DEVICE_TAG[s.device]);
  if (lead.submitted_at) tags.push(dateTag(lead.submitted_at));
  return {
    conversion_identifier: "espontone",
    name: lead.name,
    email: lead.email,
    mobile_phone: lead.phone_e164,
    traffic_source: source,
    ...(medium ? { traffic_medium: medium } : {}),
    ...(s.utm_campaign ? { traffic_campaign: s.utm_campaign } : {}),
    ...(s.utm_term || s.keyword ? { traffic_value: s.utm_term || s.keyword } : {}),
    tags,
  };
}
