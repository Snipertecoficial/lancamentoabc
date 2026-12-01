import { assertEquals } from "jsr:@std/assert@1";
import { syncPendingLeads } from "./handler.ts";

const pending = [
  { id: "A", name: "Ana", phone_e164: "+5511900000001", email: null, intent: null },
  { id: "B", name: "Bia", phone_e164: "+5511900000002", email: "b@x.com", intent: null },
];

function deps(claimable: string[]) {
  const sent: string[] = [];
  return {
    sent,
    d: {
      listPendingCrmLeads: () => Promise.resolve(pending),
      claimLeadForCrm: (id: string) => Promise.resolve(claimable.includes(id)),
      releaseLeadForCrm: () => Promise.resolve(),
    },
  };
}

Deno.test("sem token nao envia nada nem consulta o banco", async () => {
  let listed = false;
  const { d } = deps(["A", "B"]);
  const r = await syncPendingLeads(undefined, { ...d, listPendingCrmLeads: () => { listed = true; return Promise.resolve(pending); } }, () => Promise.resolve(true));
  assertEquals(r, { skipped: "no_token", sent: 0, failed: 0 });
  assertEquals(listed, false);
});

Deno.test("com token envia os pendentes que conseguir reservar e conta as falhas", async () => {
  const { d } = deps(["A", "B"]);
  const sent: string[] = [];
  const r = await syncPendingLeads("tok", d, (l) => { sent.push(l.name); return Promise.resolve(l.name === "Ana"); });
  assertEquals(sent, ["Ana", "Bia"]);
  assertEquals(r, { sent: 1, failed: 1 });
});

Deno.test("lead ja reservado por outro envio nao vai de novo", async () => {
  const { d } = deps(["B"]);
  const sent: string[] = [];
  const r = await syncPendingLeads("tok", d, (l) => { sent.push(l.name); return Promise.resolve(true); });
  assertEquals(sent, ["Bia"]);
  assertEquals(r, { sent: 1, failed: 0 });
});
