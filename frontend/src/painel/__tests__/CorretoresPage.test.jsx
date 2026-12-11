import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
}), { virtual: true });

let mockPapel = "gestor";
jest.mock("../RequirePapel", () => ({ usePainelUser: () => ({ papel: mockPapel }) }));

const mockQueryOptions = [];
jest.mock("@tanstack/react-query", () => {
  const actual = jest.requireActual("@tanstack/react-query");
  return { ...actual, useQuery: (o) => { mockQueryOptions.push(o); return actual.useQuery(o); } };
});

const mockQueries = [];
const mockRpcCalls = [];
let mockRespond;
jest.mock("../supabase", () => ({
  supabase: {
    from(table) {
      const q = { table, calls: [] };
      mockQueries.push(q);
      const b = new Proxy({}, {
        get(_, prop) {
          if (prop === "then") return (ok, ko) => Promise.resolve().then(() => mockRespond(q)).then(ok, ko);
          return (...args) => { q.calls.push([prop, ...args]); return b; };
        },
      });
      return b;
    },
    rpc(name, args) {
      mockRpcCalls.push({ name, args });
      return Promise.resolve().then(() => mockRespond({ rpc: name, args }));
    },
  },
}));

const CorretoresPage = require("../pages/CorretoresPage").default;

const C1 = "cccccccc-0000-0000-0000-000000000001";
const C2 = "cccccccc-0000-0000-0000-000000000002";
const C3 = "cccccccc-0000-0000-0000-000000000003";
const U1 = "uuuuuuuu-0000-0000-0000-000000000001";
const U2 = "uuuuuuuu-0000-0000-0000-000000000002";
const L1 = "aaaaaaaa-0000-0000-0000-000000000001";
const L2 = "aaaaaaaa-0000-0000-0000-000000000002";

const CORRETORES = [
  { id: C1, nome: "Carla Corretora", whatsapp_e164: "+5511940383680", ativo: true, plantao: false, ordem: 10, disponibilidade: null },
  { id: C2, nome: "Davi Dois", whatsapp_e164: "+5511988887777", ativo: true, plantao: true, ordem: 20, disponibilidade: { seg: [["08:00", "18:00"]] } },
  { id: C3, nome: "Eva Inativa", whatsapp_e164: "+5511977776666", ativo: false, plantao: false, ordem: 30, disponibilidade: null },
];
const CONTAS = [
  { user_id: U1, email: "gestora@exemplo.com", papel: "gestor", corretor_id: null, corretor_nome: null },
  { user_id: U2, email: "carla@exemplo.com", papel: "corretor", corretor_id: C1, corretor_nome: "Carla Corretora" },
];
const ABERTOS = [
  { id: L1, status: "aceito", aceito_em: "2026-12-10T12:10:00Z" },
  { id: L2, status: "comprovado", aceito_em: "2026-12-10T13:00:00Z" },
];

let R;
function defaultRespond(q) {
  if (q.rpc) {
    const r = R.rpc[q.rpc];
    return (typeof r === "function" ? r(q.args) : r) || { data: null, error: null };
  }
  const r = R.table[q.table];
  return (typeof r === "function" ? r(q) : r) || { data: [], error: null };
}
const rpcCalls = (name) => mockRpcCalls.filter((c) => c.name === name);

let root, container, client;
async function flush() {
  for (let i = 0; i < 5; i += 1) {
    // eslint-disable-next-line no-await-in-loop
    await act(async () => { await new Promise((r) => setTimeout(r, 0)); });
  }
}
async function mount() {
  client = new QueryClient({ defaultOptions: { queries: { retry: false, gcTime: 0 } } });
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  await act(async () => {
    root.render(<QueryClientProvider client={client}><CorretoresPage /></QueryClientProvider>);
  });
  await flush();
}
beforeEach(() => {
  mockPapel = "gestor";
  mockQueries.length = 0;
  mockRpcCalls.length = 0;
  mockQueryOptions.length = 0;
  R = {
    rpc: {
      atend_corretor_salvar: { data: "novo-id", error: null },
      atend_corretores_reordenar: { data: null, error: null },
      atend_corretor_abertos: { data: ABERTOS, error: null },
      atend_contas_painel: { data: CONTAS, error: null },
      atend_vincular_conta: { data: U1, error: null },
      atend_desvincular_conta: { data: null, error: null },
    },
    table: { atend_corretores: { data: CORRETORES, error: null } },
  };
  mockRespond = defaultRespond;
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
  client.clear();
  jest.restoreAllMocks();
});

const text = () => container.textContent;
const btn = (label, within = container) => [...within.querySelectorAll("button")].find((b) => b.textContent === label);
const byAria = (label) => container.querySelector(`[aria-label="${label}"]`);
const field = (label) => [...container.querySelectorAll("label")].find((l) => l.textContent.trim() === label).control;
const linha = (id) => container.querySelector(`li[data-corretor="${id}"]`);
const nomes = () => [...container.querySelectorAll("li[data-corretor]")].map((li) => li.querySelector("a").textContent);
async function click(el) { await act(async () => { el.click(); }); await flush(); }
async function type(el, value) {
  await act(async () => {
    const set = Object.getOwnPropertyDescriptor(el.constructor.prototype, "value").set;
    set.call(el, value);
    el.dispatchEvent(new Event(el.tagName === "SELECT" ? "change" : "input", { bubbles: true }));
  });
}
const payload = () => rpcCalls("atend_corretor_salvar").map((c) => c.args.p);

describe("lista", () => {
  test("mostra nome com link para o perfil, WhatsApp, ativo, plantão e a ordem", async () => {
    await mount();
    expect(nomes()).toEqual(["Carla Corretora", "Davi Dois", "Eva Inativa"]);
    expect(linha(C1).querySelector("a").getAttribute("href")).toBe(`/painel/operacao/corretores/${C1}`);
    expect(linha(C1).textContent).toContain("+5511940383680");
    expect(linha(C1).textContent).toContain("Ativo");
    expect(linha(C1).textContent).toContain("Ordem 1");
    expect(linha(C2).textContent).toContain("Plantão");
    expect(linha(C3).textContent).toContain("Inativo");
    expect(linha(C3).textContent).toContain("Ordem 3");
    expect(linha(C1).textContent).not.toContain("Plantão");
    expect(text()).not.toMatch(/undefined|NaN|null/);
  });

  test("consulta todos (inclusive inativos) por ordem", async () => {
    await mount();
    const q = mockQueries.find((x) => x.table === "atend_corretores");
    expect(q.calls).toContainEqual(["order", "ordem", { ascending: true }]);
    expect(q.calls).toContainEqual(["order", "id", { ascending: true }]);
    expect(q.calls.some((c) => c[0] === "order" && c[1] === "nome")).toBe(false);
    expect(q.calls.some((c) => c[0] === "eq" && c[1] === "ativo")).toBe(false);
  });

  test("sem corretores: estado vazio", async () => {
    R.table.atend_corretores = { data: [], error: null };
    await mount();
    expect(text()).toContain("Nenhum corretor cadastrado.");
  });

  test("erro ao carregar mostra o LoadError", async () => {
    R.table.atend_corretores = { data: null, error: { message: "boom" } };
    await mount();
    expect(container.querySelector('[role="alert"]').textContent).toContain("Não foi possível carregar os corretores.");
  });

  test("toda consulta atualiza a cada 20 s e não em segundo plano", async () => {
    mockPapel = "admin";
    await mount();
    expect(mockQueryOptions.length).toBeGreaterThanOrEqual(2);
    mockQueryOptions.forEach((o) => {
      expect(o.refetchInterval).toBe(20000);
      expect(o.refetchIntervalInBackground).toBe(false);
    });
  });
});

describe("reordenar", () => {
  test("Subir envia a lista COMPLETA (com o inativo) na ordem nova", async () => {
    await mount();
    await click(byAria("Subir Davi Dois"));
    expect(rpcCalls("atend_corretores_reordenar")).toEqual([{ name: "atend_corretores_reordenar", args: { p_ids: [C2, C1, C3] } }]);
  });

  test("Descer envia a lista completa na ordem nova", async () => {
    await mount();
    await click(byAria("Descer Carla Corretora"));
    expect(rpcCalls("atend_corretores_reordenar")[0].args.p_ids).toEqual([C2, C1, C3]);
  });

  test("o primeiro não sobe e o último não desce", async () => {
    await mount();
    expect(byAria("Subir Carla Corretora").disabled).toBe(true);
    expect(byAria("Descer Eva Inativa").disabled).toBe(true);
    expect(byAria("Subir Davi Dois").disabled).toBe(false);
  });

  test("a ordem nova aparece depois de recarregar", async () => {
    R.rpc.atend_corretores_reordenar = () => {
      R.table.atend_corretores = { data: [CORRETORES[1], CORRETORES[0], CORRETORES[2]], error: null };
      return { data: null, error: null };
    };
    await mount();
    await click(byAria("Subir Davi Dois"));
    expect(nomes()).toEqual(["Davi Dois", "Carla Corretora", "Eva Inativa"]);
  });

  test("corrida: a lista mudou e a rpc recusa; o erro fica na página e a lista é recarregada", async () => {
    R.rpc.atend_corretores_reordenar = () => {
      R.table.atend_corretores = { data: [CORRETORES[0], CORRETORES[1]], error: null };
      return { data: null, error: { code: "22023", message: "atend_corretores_reordenar: corretor inexistente" } };
    };
    await mount();
    await click(byAria("Subir Davi Dois"));
    expect(container.querySelector('[data-testid="aviso-acao"]').textContent).toContain("Este corretor não existe mais.");
    expect(container.querySelector('[data-testid="aviso-acao"]').getAttribute("role")).toBe("alert");
    expect(nomes()).toEqual(["Carla Corretora", "Davi Dois"]);
  });
});

describe("criar e editar", () => {
  test("criar envia nome, WhatsApp normalizado, ordem no fim, ativo, plantão e disponibilidade nula", async () => {
    await mount();
    await click(btn("Novo corretor"));
    await type(field("Nome"), "  Fábio Novo ");
    await type(field("WhatsApp"), "+55 (11) 94038-3681");
    await click(btn("Salvar"));
    expect(payload()).toEqual([
      { nome: "Fábio Novo", whatsapp_e164: "+5511940383681", ordem: 40, ativo: true, plantao: false, disponibilidade: null },
    ]);
  });

  test("depois de salvar o formulário fecha e a lista é recarregada", async () => {
    await mount();
    const antes = mockQueries.filter((q) => q.table === "atend_corretores").length;
    await click(btn("Novo corretor"));
    await type(field("Nome"), "Fábio Novo");
    await type(field("WhatsApp"), "+5511940383681");
    await click(btn("Salvar"));
    expect(container.querySelector("form")).toBeNull();
    expect(mockQueries.filter((q) => q.table === "atend_corretores").length).toBeGreaterThan(antes);
  });

  test("a disponibilidade por dia vai como jsonb no salvar", async () => {
    await mount();
    await click(btn("Novo corretor"));
    await type(field("Nome"), "Fábio Novo");
    await type(field("WhatsApp"), "+5511940383681");
    await click(field("Sempre disponível"));
    await click(byAria("Adicionar faixa em Segunda"));
    await type(byAria("Segunda faixa 1 início"), "09:00");
    await click(field("Plantão"));
    await click(btn("Salvar"));
    expect(payload()[0].disponibilidade).toEqual({ seg: [["09:00", "18:00"]] });
    expect(payload()[0].plantao).toBe(true);
  });

  test("faixa inválida: erro junto ao campo e nada é enviado", async () => {
    await mount();
    await click(btn("Novo corretor"));
    await type(field("Nome"), "Fábio Novo");
    await type(field("WhatsApp"), "+5511940383681");
    await click(field("Sempre disponível"));
    await click(byAria("Adicionar faixa em Segunda"));
    await type(byAria("Segunda faixa 1 início"), "19:00");
    await click(btn("Salvar"));
    expect(text()).toContain("O início deve ser antes do fim.");
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
  });

  test("WhatsApp fora do formato e nome curto: erro no campo e nada é enviado", async () => {
    await mount();
    await click(btn("Novo corretor"));
    await type(field("Nome"), "A");
    await type(field("WhatsApp"), "11940383681");
    await click(btn("Salvar"));
    expect(text()).toContain("O nome deve ter de 2 a 80 caracteres.");
    expect(text()).toContain("Informe o WhatsApp com + e código do país, só números. Ex.: +5511940383680.");
    expect(field("WhatsApp").getAttribute("aria-invalid")).toBe("true");
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
  });

  test("23505: 'Já existe um corretor com esse WhatsApp.' e o formulário continua aberto", async () => {
    R.rpc.atend_corretor_salvar = { data: null, error: { code: "23505", message: "duplicate key value" } };
    await mount();
    await click(btn("Novo corretor"));
    await type(field("Nome"), "Fábio Novo");
    await type(field("WhatsApp"), "+5511940383680");
    await click(btn("Salvar"));
    expect(container.querySelector("form")).not.toBeNull();
    expect(container.querySelector("form [role=alert]").textContent).toContain("Já existe um corretor com esse WhatsApp.");
    expect(field("Nome").value).toBe("Fábio Novo");
  });

  test("editar preenche o formulário e envia só id e o campo alterado", async () => {
    await mount();
    await click(byAria("Editar Davi Dois"));
    expect(field("Nome").value).toBe("Davi Dois");
    expect(field("WhatsApp").value).toBe("+5511988887777");
    expect(field("Plantão").checked).toBe(true);
    expect(field("Sempre disponível").checked).toBe(false);
    expect(byAria("Segunda faixa 1 início").value).toBe("08:00");
    await type(field("Nome"), "Davi Silva");
    await click(btn("Salvar"));
    expect(payload()).toEqual([{ id: C2, nome: "Davi Silva" }]);
  });

  test("editar várias coisas envia só essas chaves", async () => {
    await mount();
    await click(byAria("Editar Davi Dois"));
    await type(field("WhatsApp"), "+55 11 98888-0000");
    await click(field("Plantão"));
    await type(byAria("Segunda faixa 1 fim"), "17:00");
    await click(btn("Salvar"));
    expect(payload()).toEqual([
      { id: C2, whatsapp_e164: "+5511988880000", plantao: false, disponibilidade: { seg: [["08:00", "17:00"]] } },
    ]);
  });

  test("passar para 'sempre disponível' envia disponibilidade null", async () => {
    await mount();
    await click(byAria("Editar Davi Dois"));
    await click(field("Sempre disponível"));
    await click(btn("Salvar"));
    expect(payload()).toEqual([{ id: C2, disponibilidade: null }]);
  });

  test("nada alterado: não chama a rpc e fecha o formulário", async () => {
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await click(btn("Salvar"));
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
    expect(container.querySelector("form")).toBeNull();
  });

  test("espaços no nome e WhatsApp formatado igual ao salvo contam como nada alterado", async () => {
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await type(field("Nome"), "  Carla Corretora ");
    await type(field("WhatsApp"), "+55 (11) 94038-3680");
    await click(btn("Salvar"));
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
  });

  test("Novo corretor só aparece com a lista carregada", async () => {
    R.table.atend_corretores = { data: null, error: { message: "boom" } };
    await mount();
    expect(btn("Novo corretor")).toBeUndefined();
  });

  test("cancelar fecha o formulário sem enviar", async () => {
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await click(btn("Cancelar"));
    expect(container.querySelector("form")).toBeNull();
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
  });
});

describe("desativar", () => {
  test("desmarcar Ativo com lead aberto lista os leads com link e o aviso, e consulta a rpc", async () => {
    await mount();
    await click(byAria("Editar Carla Corretora"));
    expect(rpcCalls("atend_corretor_abertos")).toHaveLength(0);
    await click(field("Ativo"));
    expect(rpcCalls("atend_corretor_abertos")).toEqual([{ name: "atend_corretor_abertos", args: { p_corretor: C1 } }]);
    expect(text()).toContain("Ele sai da roleta, mas continua vendo estes leads até concluir ou até você reatribuir");
    const links = [...container.querySelectorAll("ul[aria-label='Leads em andamento'] a")].map((a) => a.getAttribute("href"));
    expect(links).toEqual([`/painel/operacao/atendimentos/${L1}`, `/painel/operacao/atendimentos/${L2}`]);
    expect(container.querySelector("ul[aria-label='Leads em andamento']").textContent).toContain("Aceito");
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
  });

  test("Salvar pede confirmação e só então desativa (ativo false)", async () => {
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await click(field("Ativo"));
    await click(btn("Salvar"));
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
    expect(text()).toContain("2 leads em andamento");
    await click(btn("Sim, desativar"));
    expect(payload()).toEqual([{ id: C1, ativo: false }]);
  });

  test("Voltar na confirmação não salva", async () => {
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await click(field("Ativo"));
    await click(btn("Salvar"));
    await click(btn("Voltar"));
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
    expect(btn("Sim, desativar")).toBeUndefined();
  });

  test("sem lead aberto: sem aviso e salva direto", async () => {
    R.rpc.atend_corretor_abertos = { data: [], error: null };
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await click(field("Ativo"));
    expect(text()).not.toContain("Ele sai da roleta");
    await click(btn("Salvar"));
    expect(payload()).toEqual([{ id: C1, ativo: false }]);
  });

  test("falha ao verificar os leads abertos: avisa e não deixa salvar a desativação", async () => {
    R.rpc.atend_corretor_abertos = { data: null, error: { code: "XX000", message: "boom" } };
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await click(field("Ativo"));
    expect(text()).toContain("Não foi possível verificar os leads em andamento.");
    await click(btn("Salvar"));
    expect(rpcCalls("atend_corretor_salvar")).toHaveLength(0);
  });

  test("reativar um inativo não consulta os leads abertos", async () => {
    await mount();
    await click(byAria("Editar Eva Inativa"));
    await click(field("Ativo"));
    await click(btn("Salvar"));
    expect(rpcCalls("atend_corretor_abertos")).toHaveLength(0);
    expect(payload()).toEqual([{ id: C3, ativo: true }]);
  });

  test("erro ao salvar na confirmação aparece no formulário em português", async () => {
    R.rpc.atend_corretor_salvar = { data: null, error: { code: "22023", message: "atend_corretor_salvar: corretor inexistente" } };
    await mount();
    await click(byAria("Editar Carla Corretora"));
    await click(field("Ativo"));
    await click(btn("Salvar"));
    await click(btn("Sim, desativar"));
    expect(container.querySelector("form [role=alert]").textContent).toContain("Este corretor não existe mais.");
  });
});

describe("contas de acesso", () => {
  test("gestor: o bloco não existe e a rpc de contas nunca é chamada", async () => {
    await mount();
    expect(text()).not.toContain("Contas de acesso");
    expect(container.querySelector('section[aria-label="Contas de acesso"]')).toBeNull();
    expect(rpcCalls("atend_contas_painel")).toHaveLength(0);
  });

  test("admin: lista e-mail, papel e corretor, e explica que a conta nasce no Supabase", async () => {
    mockPapel = "admin";
    await mount();
    const bloco = container.querySelector('section[aria-label="Contas de acesso"]');
    expect(bloco).not.toBeNull();
    expect(rpcCalls("atend_contas_painel")).toHaveLength(1);
    expect(bloco.textContent).toContain("gestora@exemplo.com");
    expect(bloco.textContent).toContain("carla@exemplo.com");
    expect(bloco.textContent).toContain("Corretor");
    expect(bloco.textContent).toContain("Carla Corretora");
    expect(bloco.textContent).toContain("Authentication");
    expect(bloco.textContent).toContain("Add user");
  });

  test("vincular corretor envia e-mail, papel e corretor", async () => {
    mockPapel = "admin";
    const spies = ["log", "info", "warn", "error"].map((m) => jest.spyOn(console, m).mockImplementation(() => {}));
    await mount();
    await type(field("E-mail da conta"), "  novo@exemplo.com ");
    await type(field("Papel"), "corretor");
    await type(field("Corretor da conta"), C2);
    await click(btn("Vincular"));
    expect(rpcCalls("atend_vincular_conta")).toEqual([
      { name: "atend_vincular_conta", args: { p_email: "novo@exemplo.com", p_papel: "corretor", p_corretor: C2 } },
    ]);
    expect(text()).toContain("Conta ligada ao painel.");
    expect(field("E-mail da conta").value).toBe("");
    spies.forEach((s) => s.mock.calls.forEach((args) => expect(JSON.stringify(args)).not.toContain("novo@exemplo.com")));
  });

  test("vincular gestor envia p_corretor nulo e não mostra o seletor de corretor", async () => {
    mockPapel = "admin";
    await mount();
    await type(field("E-mail da conta"), "novo@exemplo.com");
    await type(field("Papel"), "gestor");
    expect([...container.querySelectorAll("label")].some((l) => l.textContent.trim() === "Corretor da conta")).toBe(false);
    await click(btn("Vincular"));
    expect(rpcCalls("atend_vincular_conta")[0].args).toEqual({ p_email: "novo@exemplo.com", p_papel: "gestor", p_corretor: null });
  });

  test("e-mail inválido ou corretor não escolhido: erro no campo e nada é enviado", async () => {
    mockPapel = "admin";
    await mount();
    await type(field("E-mail da conta"), "sem-arroba");
    await click(btn("Vincular"));
    expect(text()).toContain("Informe um e-mail válido.");
    expect(field("E-mail da conta").getAttribute("aria-invalid")).toBe("true");
    await type(field("E-mail da conta"), "ok@exemplo.com");
    await type(field("Papel"), "corretor");
    await click(btn("Vincular"));
    expect(text()).toContain("Escolha o corretor desta conta.");
    expect(rpcCalls("atend_vincular_conta")).toHaveLength(0);
  });

  test("corretor já ligado a outra conta: mensagem em português no formulário", async () => {
    mockPapel = "admin";
    R.rpc.atend_vincular_conta = { data: null, error: { code: "22023", message: "Este corretor ja esta ligado a outra conta" } };
    await mount();
    await type(field("E-mail da conta"), "novo@exemplo.com");
    await type(field("Papel"), "corretor");
    await type(field("Corretor da conta"), C1);
    await click(btn("Vincular"));
    const bloco = container.querySelector('section[aria-label="Contas de acesso"]');
    expect(bloco.querySelector("form [role=alert]").textContent).toContain("Este corretor já está ligado a outra conta.");
    expect(field("E-mail da conta").value).toBe("novo@exemplo.com");
  });

  test("desligar pede confirmação e chama a rpc com o user_id; a conta sai da lista", async () => {
    mockPapel = "admin";
    R.rpc.atend_desvincular_conta = () => {
      R.rpc.atend_contas_painel = { data: [CONTAS[0]], error: null };
      return { data: null, error: null };
    };
    await mount();
    const li = container.querySelector(`li[data-conta="${U2}"]`);
    await click(btn("Desligar", li));
    expect(rpcCalls("atend_desvincular_conta")).toHaveLength(0);
    expect(li.textContent).toContain("carla@exemplo.com");
    await click(btn("Sim, desligar", li));
    expect(rpcCalls("atend_desvincular_conta")).toEqual([{ name: "atend_desvincular_conta", args: { p_user: U2 } }]);
    expect(container.querySelector(`li[data-conta="${U2}"]`)).toBeNull();
    expect(container.querySelector('[data-testid="aviso-contas"]')).toBeNull();
  });

  test("corrida: a conta já foi desligada por outro admin; o erro continua no bloco depois que a linha sumiu", async () => {
    mockPapel = "admin";
    R.rpc.atend_desvincular_conta = () => {
      R.rpc.atend_contas_painel = { data: [CONTAS[0]], error: null };
      return { data: null, error: { code: "22023", message: "Conta sem acesso ao painel" } };
    };
    await mount();
    const li = container.querySelector(`li[data-conta="${U2}"]`);
    await click(btn("Desligar", li));
    await click(btn("Sim, desligar", li));
    expect(container.querySelector(`li[data-conta="${U2}"]`)).toBeNull();
    const aviso = container.querySelector('[data-testid="aviso-contas"]');
    expect(aviso.getAttribute("role")).toBe("alert");
    expect(aviso.textContent).toContain("Esta conta já não tem acesso ao painel.");
  });

  test("erro ao carregar as contas mostra o LoadError só no bloco", async () => {
    mockPapel = "admin";
    R.rpc.atend_contas_painel = { data: null, error: { code: "42501", message: "x" } };
    await mount();
    const bloco = container.querySelector('section[aria-label="Contas de acesso"]');
    expect(bloco.textContent).toContain("Não foi possível carregar as contas.");
    expect(nomes()).toHaveLength(3);
  });
});
