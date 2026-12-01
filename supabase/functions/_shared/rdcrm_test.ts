import { assertEquals } from "jsr:@std/assert@1";
import { rdCrmDealBody, sendToRdCrm, deliverOnce, sendToRdMarketing, rdMarketingPayload } from "./rdcrm.ts";

const lead = { name: "Maria Silva", phone_e164: "+5511900000301", email: "m@x.com", intent: "morar" as const };

Deno.test("negociacao no RD CRM: nome com a origem, contato com celular e e-mail", () => {
  assertEquals(rdCrmDealBody(lead), {
    deal: { name: "Maria Silva — Site lançamento SA/SBC (morar)" },
    contacts: [{ name: "Maria Silva", phones: [{ phone: "+5511900000301", type: "cellphone" }], emails: [{ email: "m@x.com" }] }],
  });
  assertEquals(rdCrmDealBody({ ...lead, email: null, intent: null }), {
    deal: { name: "Maria Silva — Site lançamento SA/SBC" },
    contacts: [{ name: "Maria Silva", phones: [{ phone: "+5511900000301", type: "cellphone" }], emails: [] }],
  });
});

Deno.test("envia para a API v1 do RD CRM com o token na URL e devolve se deu certo", async () => {
  const calls: { url: string; init: RequestInit }[] = [];
  const ok = await sendToRdCrm("tok123", lead, (url, init) => {
    calls.push({ url: String(url), init: init! });
    return Promise.resolve(new Response("{}", { status: 200 }));
  });
  assertEquals(ok, true);
  assertEquals(calls[0].url, "https://crm.rdstation.com/api/v1/deals?token=tok123");
  assertEquals(calls[0].init.method, "POST");
  assertEquals(JSON.parse(String(calls[0].init.body)), rdCrmDealBody(lead));
});

Deno.test("recusa ou queda do RD vira false, sem lancar erro e sem dado pessoal no log", async () => {
  const logs: string[] = [];
  const orig = console.error;
  console.error = (...a: unknown[]) => logs.push(a.map(String).join(" "));
  try {
    assertEquals(await sendToRdCrm("tok", lead, () => Promise.resolve(new Response("no", { status: 401 }))), false);
    assertEquals(await sendToRdCrm("tok", lead, () => Promise.reject(new Error("rede caiu Maria"))), false);
  } finally {
    console.error = orig;
  }
  assertEquals(logs, ["rd-crm: HTTP 401", "rd-crm: falha de rede"]);
});

Deno.test("deliverOnce: envia so se conseguir reservar o lead; devolve a reserva se a RD falhar", async () => {
  const log: string[] = [];
  const store = (claimed: boolean) => ({
    claimLeadForCrm: (id: string) => { log.push(`claim ${id}`); return Promise.resolve(claimed); },
    releaseLeadForCrm: (id: string) => { log.push(`release ${id}`); return Promise.resolve(); },
  });
  const lead = { id: "L1", name: "Ana", phone_e164: "+5511900000001", email: null, intent: null };
  assertEquals(await deliverOnce(lead, store(true), () => Promise.resolve(true)), "sent");
  assertEquals(await deliverOnce(lead, store(false), () => Promise.resolve(true)), "skipped");
  assertEquals(await deliverOnce(lead, store(true), () => Promise.resolve(false)), "failed");
  assertEquals(log, ["claim L1", "claim L1", "claim L1", "release L1"]);
});

Deno.test("sendToRdMarketing: converte no formulario espontone com o token publico", async () => {
  const calls: [string, RequestInit][] = [];
  const ok = await sendToRdMarketing("PUB", lead, (u, i) => { calls.push([String(u), i!]); return Promise.resolve(new Response("{}", { status: 200 })); });
  assertEquals(ok, true);
  assertEquals(calls[0][0], "https://api.rd.services/platform/conversions?api_key=PUB");
  assertEquals(JSON.parse(String(calls[0][1].body)), {
    event_type: "CONVERSION",
    event_family: "CDP",
    payload: { conversion_identifier: "espontone", name: "Maria Silva", email: "m@x.com", mobile_phone: "+5511900000301", traffic_source: "direto", tags: ["site-lancamento", "morar"] },
  });
});

Deno.test("sendToRdMarketing: sem e-mail nao envia (a RD exige e-mail)", async () => {
  let called = false;
  const ok = await sendToRdMarketing("PUB", { ...lead, email: null }, () => { called = true; return Promise.resolve(new Response()); });
  assertEquals([ok, called], [false, false]);
});

Deno.test("rdMarketingPayload: leva origem, intencao, aparelho e data/hora do cadastro", () => {
  const p = rdMarketingPayload({
    ...lead,
    submitted_at: "2026-11-29T20:40:41Z",
    session: { gclid: "x", device: "mobile", referrer: "https://www.google.com/" },
  });
  assertEquals(p, {
    conversion_identifier: "espontone",
    name: "Maria Silva",
    email: "m@x.com",
    mobile_phone: "+5511900000301",
    traffic_source: "google",
    traffic_medium: "cpc",
    tags: ["site-lancamento", "google-ads", "morar", "celular", "lead-29-11-2026-17h40"],
  });
});

Deno.test("rdMarketingPayload: com UTM usa a UTM; sem nada fica direto", () => {
  const p = rdMarketingPayload({ ...lead, intent: null, session: { utm_source: "facebook", utm_medium: "social", utm_campaign: "lancamento", utm_term: "apartamento" } });
  assertEquals([p.traffic_source, p.traffic_medium, p.traffic_campaign, p.traffic_value, p.tags], ["facebook", "social", "lancamento", "apartamento", ["site-lancamento"]]);
  const d = rdMarketingPayload({ ...lead, intent: null, session: { referrer: "" } });
  assertEquals([d.traffic_source, d.tags], ["direto", ["site-lancamento"]]);
});
