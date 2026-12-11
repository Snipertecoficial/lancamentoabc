import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

const AT = "aaaaaaaa-0000-0000-0000-000000000001";
const CORR1 = "cccccccc-0000-0000-0000-000000000001";
const CORR2 = "cccccccc-0000-0000-0000-000000000002";
const COMP1 = "dddddddd-0000-0000-0000-000000000001";
const OCO1 = "eeeeeeee-0000-0000-0000-000000000001";

jest.mock("react-router-dom", () => ({
  Link: ({ to, children, ...p }) => <a href={to} {...p}>{children}</a>,
  useParams: () => ({ id: "aaaaaaaa-0000-0000-0000-000000000001" }),
}), { virtual: true });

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

const mockAbrirPrint = jest.fn();
jest.mock("../lib/print", () => ({ abrirPrint: (...a) => mockAbrirPrint(...a) }));

const AtendimentoPage = require("../pages/AtendimentoPage").default;

const baseAt = (over) => ({
  id: AT, status: "aceito", origem: "whatsapp", prioritario: false, corretor_id: CORR1,
  resumo_ia: "Quer 3 dormitórios perto do metrô.", interesse: { dormitorios: "3", vagas: "" },
  ciclo: 2, entrada_em: "2026-12-10T12:00:00Z", distribuicao_iniciada_em: "2026-12-10T12:05:00Z",
  aceito_em: "2026-12-10T12:10:00Z", comprovado_em: null, cliente_respondeu_em: null, concluido_em: null,
  corretor: { nome: "Carla Corretora" },
  ...over,
});
const EVENTOS = [
  { id: 1, tipo: "entrada_registrada", ator: "sistema", dados: { origem: "whatsapp" }, criado_em: "2026-12-10T12:00:00Z" },
  { id: 2, tipo: "status_alterado", ator: "sistema", dados: { de: "distribuindo", para: "aceito" }, criado_em: "2026-12-10T12:10:00Z" },
  { id: 3, tipo: "coisa_nova", ator: "sistema", dados: null, criado_em: "2026-12-10T12:11:00Z" },
];
const CONVITES = [
  { id: "v1", corretor_id: CORR1, ciclo: 2, enviado_em: "2026-12-10T12:05:00Z", respondido_em: "2026-12-10T12:10:00Z", resultado: "aceitou", corretor: { nome: "Carla Corretora" } },
  { id: "v2", corretor_id: CORR2, ciclo: 1, enviado_em: "2026-12-10T11:55:00Z", respondido_em: null, resultado: null, corretor: { nome: "Davi Dois" } },
];
const COMP = (over) => ({
  id: COMP1, corretor_id: CORR1, pedida_em: "2026-12-10T12:10:00Z", vence_em: "2026-12-10T12:40:00Z",
  recebida_em: "2026-12-10T12:20:00Z", storage_path: "p/a.png", arquivo_apagado_em: null,
  descricao_ia: { remetente: "Carla", mensagem_enviada: true }, resultado_auto: "duvidoso",
  decisao: null, decidido_em: null, corretor: { nome: "Carla Corretora" },
  ...over,
});
const OCO = (over) => ({
  id: OCO1, corretor_id: CORR1, tipo: "nao_confirmou", ocorrida_em: "2026-12-10T13:00:00Z",
  prazo_s: 600, tempo_resposta_s: null, status: "pendente_revisao", observacao: null, corretor: { nome: "Carla Corretora" },
  ...over,
});
const MSGS = [
  { id: 1, direcao: "entrada", autor: "lead", tipo: "texto", texto: "Oi, quero saber do apartamento", criado_em: "2026-12-10T12:00:30Z" },
  { id: 2, direcao: "saida", autor: "ia", tipo: "texto", texto: "Olá! Posso ajudar.", criado_em: "2026-12-10T12:01:00Z" },
  { id: 3, direcao: "entrada", autor: "lead", tipo: "imagem", texto: null, criado_em: "2026-12-10T12:02:00Z" },
];

let R;
function defaultRespond(q) {
  if (q.rpc) {
    const r = R.rpc[q.rpc];
    return (typeof r === "function" ? r(q.args) : r) || { data: null, error: null };
  }
  return R.table[q.table] || { data: [], error: null };
}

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
    root.render(<QueryClientProvider client={client}><AtendimentoPage /></QueryClientProvider>);
  });
  await flush();
}
beforeEach(() => {
  mockQueries.length = 0;
  mockRpcCalls.length = 0;
  mockAbrirPrint.mockReset();
  R = {
    rpc: { atend_cliente: { data: [{ nome: "Ana Souza", telefone: "+5511940383680", email: "ana@exemplo.com" }], error: null } },
    table: {
      atend_atendimentos: { data: baseAt(), error: null },
      atend_eventos: { data: EVENTOS, error: null },
      atend_convites: { data: CONVITES, error: null },
      atend_comprovacoes: { data: [COMP()], error: null },
      atend_ocorrencias: { data: [OCO()], error: null },
      atend_mensagens: { data: MSGS, error: null },
      atend_corretores: { data: [{ id: CORR1, nome: "Carla Corretora" }, { id: CORR2, nome: "Davi Dois" }], error: null },
    },
  };
  mockRespond = defaultRespond;
  window.open = jest.fn();
});
afterEach(async () => {
  await act(async () => { root.unmount(); });
  container.remove();
});

const btn = (text) => [...container.querySelectorAll("button")].find((b) => b.textContent === text);
async function click(el) { await act(async () => { el.click(); }); await flush(); }
async function type(el, value) {
  await act(async () => {
    const set = Object.getOwnPropertyDescriptor(el.constructor.prototype, "value").set;
    set.call(el, value);
    el.dispatchEvent(new Event(el.tagName === "SELECT" ? "change" : "input", { bubbles: true }));
  });
}
const text = () => container.textContent;
const rpcCalls = (name) => mockRpcCalls.filter((c) => c.name === name);
const fetchesOf = (table) => mockQueries.filter((q) => q.table === table).length;
const section = (label) => container.querySelector(`section[aria-label="${label}"]`);

describe("cabeçalho e dados", () => {
  test("mostra status, origem, corretor, carimbos, resumo e interesse", async () => {
    await mount();
    expect(text()).toContain("Aceito");
    expect(text()).toContain("WhatsApp");
    expect(text()).toContain("Carla Corretora");
    expect(text()).toContain("Quer 3 dormitórios perto do metrô.");
    expect(text()).toContain("Dormitorios");
    expect(text()).not.toContain("Vagas");
    expect(text()).not.toMatch(/undefined|NaN|null/);
    const q = mockQueries.find((x) => x.table === "atend_atendimentos");
    expect(q.calls).toContainEqual(["eq", "id", AT]);
    expect(q.calls.find((c) => c[0] === "select")[1]).toContain("atend_corretores!corretor_id(nome)");
  });

  test("dados do cliente vêm só de atend_cliente", async () => {
    await mount();
    expect(rpcCalls("atend_cliente")).toEqual([{ name: "atend_cliente", args: { p_atendimento: AT } }]);
    const cliente = section("Cliente").textContent;
    expect(cliente).toContain("Ana Souza");
    expect(cliente).toContain("ana@exemplo.com");
    expect(cliente).toContain("94038-3680");
  });

  test("atend_cliente 42501: o bloco Cliente mostra a permissão e o resto da página funciona", async () => {
    R.rpc.atend_cliente = { data: null, error: { code: "42501", message: "Sem acesso aos dados do cliente" } };
    await mount();
    expect(section("Cliente").textContent).toContain("Você não tem permissão para esta ação.");
    expect(text()).toContain("Quer 3 dormitórios perto do metrô.");
    expect(text()).toContain("Entrada registrada");
  });

  test("atendimento inexistente", async () => {
    R.table.atend_atendimentos = { data: null, error: null };
    await mount();
    expect(text()).toContain("Atendimento não encontrado.");
  });

  test("erro ao carregar o atendimento mostra tentar de novo", async () => {
    R.table.atend_atendimentos = { data: null, error: { code: "XX000" } };
    await mount();
    expect(text()).toContain("Não foi possível carregar o atendimento.");
    expect(btn("Tentar de novo")).toBeDefined();
  });

  test("sem resumo e sem dono mostra traços, nunca undefined", async () => {
    R.table.atend_atendimentos = { data: baseAt({ resumo_ia: null, interesse: null, corretor_id: null, corretor: null, aceito_em: null, status: "distribuindo" }), error: null };
    await mount();
    expect(text()).toContain("Sem resumo da IA.");
    expect(text()).not.toMatch(/undefined|NaN|null/);
  });
});

describe("linha do tempo, convites, conversa", () => {
  test("eventos em ordem, com rótulo em português e tipo desconhecido como está", async () => {
    await mount();
    const items = [...section("Linha do tempo").querySelectorAll("li")].map((li) => li.textContent);
    expect(items).toHaveLength(3);
    expect(items[0]).toContain("Entrada registrada");
    expect(items[1]).toContain("Status: Distribuindo → Aceito");
    expect(items[2]).toContain("coisa_nova");
    const q = mockQueries.find((x) => x.table === "atend_eventos");
    expect(q.calls).toContainEqual(["order", "criado_em", { ascending: true }]);
  });

  test("convites: corretor, ciclo, resultado e tempo de resposta (— sem resposta)", async () => {
    await mount();
    const items = [...section("Convites").querySelectorAll("li")].map((li) => li.textContent);
    expect(items).toHaveLength(2);
    expect(items[0]).toContain("Carla Corretora");
    expect(items[0]).toContain("Ciclo 2");
    expect(items[0]).toContain("Aceitou");
    expect(items[0]).toContain("5 min 00 s");
    expect(items[1]).toContain("Davi Dois");
    expect(items[1]).toContain("Aguardando resposta");
    expect(items[1]).not.toContain("Tempo de resposta");
    expect(items[0]).toContain("Tempo de resposta");
  });

  test("convite expirado ou sem resultado não mostra tempo de resposta", async () => {
    R.table.atend_convites = { data: [
      { id: "v3", corretor_id: CORR1, ciclo: 1, enviado_em: "2026-12-10T12:05:00Z", respondido_em: "2026-12-10T12:06:00Z", resultado: "expirou", corretor: { nome: "Eva Expirou" } },
      { id: "v4", corretor_id: CORR2, ciclo: 1, enviado_em: "2026-12-10T12:05:00Z", respondido_em: "2026-12-10T12:07:00Z", resultado: "recusou", corretor: { nome: "Rui Recusou" } },
    ], error: null };
    await mount();
    const items = [...section("Convites").querySelectorAll("li")].map((li) => li.textContent);
    expect(items[0]).toContain("Expirou");
    expect(items[0]).not.toContain("Tempo de resposta");
    expect(items[1]).toContain("Recusou");
    expect(items[1]).toContain("2 min 00 s");
  });

  test("conversa: autor, hora e texto; mídia sem texto mostra o tipo", async () => {
    await mount();
    const conversa = section("Conversa").textContent;
    expect(conversa).toContain("Cliente");
    expect(conversa).toContain("Oi, quero saber do apartamento");
    expect(conversa).toContain("IA");
    expect(conversa).toContain("Olá! Posso ajudar.");
    expect(conversa).toContain("[imagem]");
  });

  test("seções vazias dizem que não há dados, sem inventar", async () => {
    R.table.atend_convites = { data: [], error: null };
    R.table.atend_mensagens = { data: [], error: null };
    R.table.atend_comprovacoes = { data: [], error: null };
    R.table.atend_ocorrencias = { data: [], error: null };
    await mount();
    expect(section("Convites").textContent).toContain("Nenhum convite.");
    expect(section("Conversa").textContent).toContain("Nenhuma mensagem.");
    expect(section("Comprovações").textContent).toContain("Nenhuma comprovação.");
    expect(section("Ocorrências").textContent).toContain("Nenhuma ocorrência.");
  });

  test("uma seção com erro não derruba as outras", async () => {
    R.table.atend_mensagens = { data: null, error: { code: "XX000" } };
    await mount();
    expect(section("Conversa").textContent).toContain("Não foi possível carregar a conversa.");
    expect(text()).toContain("Entrada registrada");
  });

  test("consultas atualizam sozinhas a cada 20 s, só em primeiro plano", async () => {
    await mount();
    const queries = client.getQueryCache().getAll().filter((q) => q.queryKey[0] === "atend_detalhe");
    expect(queries.length).toBeGreaterThanOrEqual(7);
    queries.forEach((q) => {
      expect(q.options.refetchInterval).toBe(20_000);
      expect(q.options.refetchIntervalInBackground).toBe(false);
    });
  });
});

describe("comprovações", () => {
  test("resultado automático, descrição em pares, Ver print e as três decisões", async () => {
    await mount();
    const s = section("Comprovações");
    expect(s.textContent).toContain("Carla Corretora");
    expect(s.textContent).toContain("Duvidoso");
    expect(s.textContent).toContain("Remetente");
    expect(s.textContent).toContain("Mensagem enviada");
    expect(s.textContent).toContain("Sim");
    ["Ver print", "Aprovar", "Rejeitar", "Rejeitar e redistribuir"].forEach((t) => {
      expect([...s.querySelectorAll("button")].some((b) => b.textContent === t)).toBe(true);
    });
  });

  test("Aprovar chama a rpc certa depois da confirmação e recarrega a página", async () => {
    await mount();
    const antes = fetchesOf("atend_atendimentos");
    await click(btn("Aprovar"));
    expect(rpcCalls("atend_revisar_comprovacao")).toHaveLength(0);
    await click(btn("Sim, aprovar"));
    expect(rpcCalls("atend_revisar_comprovacao")).toEqual([
      { name: "atend_revisar_comprovacao", args: { p_comprovacao: COMP1, p_decisao: "aprovada", p_redistribuir: false, p_obs: null } },
    ]);
    expect(fetchesOf("atend_atendimentos")).toBeGreaterThan(antes);
  });

  test("Rejeitar e Rejeitar e redistribuir", async () => {
    await mount();
    await click(btn("Rejeitar"));
    await click(btn("Sim, rejeitar"));
    expect(rpcCalls("atend_revisar_comprovacao")[0].args).toEqual({ p_comprovacao: COMP1, p_decisao: "rejeitada", p_redistribuir: false, p_obs: null });
    await click(btn("Rejeitar e redistribuir"));
    await click(btn("Sim, rejeitar e redistribuir"));
    expect(rpcCalls("atend_revisar_comprovacao")[1].args).toEqual({ p_comprovacao: COMP1, p_decisao: "rejeitada", p_redistribuir: true, p_obs: null });
  });

  test("rejeitar leva a observação opcional como p_obs; aprovar segue sem ela", async () => {
    await mount();
    await click(btn("Rejeitar"));
    const campo = container.querySelector("textarea");
    expect(campo).not.toBeNull();
    expect(btn("Sim, rejeitar").disabled).toBe(false);
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(campo, "  print de outra conversa ");
      campo.dispatchEvent(new Event("input", { bubbles: true }));
    });
    await click(btn("Sim, rejeitar"));
    expect(rpcCalls("atend_revisar_comprovacao")[0].args).toEqual({ p_comprovacao: COMP1, p_decisao: "rejeitada", p_redistribuir: false, p_obs: "print de outra conversa" });
    await click(btn("Aprovar"));
    expect(container.querySelector("textarea")).toBeNull();
  });

  test("redistribuir só aparece quando a rpc de fato redistribui (aceito, mesmo corretor)", async () => {
    R.table.atend_atendimentos = { data: baseAt({ status: "comprovado" }), error: null };
    await mount();
    const nomes = [...section("Comprovações").querySelectorAll("button")].map((b) => b.textContent);
    expect(nomes).toContain("Rejeitar");
    expect(nomes).not.toContain("Rejeitar e redistribuir");
  });

  test("já decidida: sem botões e com a decisão", async () => {
    R.table.atend_comprovacoes = { data: [COMP({ decisao: "aprovada", decidido_em: "2026-12-10T12:30:00Z" })], error: null };
    await mount();
    const s = section("Comprovações");
    expect(s.textContent).toContain("Aprovada");
    expect([...s.querySelectorAll("button")].map((b) => b.textContent)).toEqual(["Ver print"]);
  });

  test("sem efeito (decidida_em sem decisão) e ainda sem print: sem botões de decisão", async () => {
    R.table.atend_comprovacoes = { data: [
      COMP({ id: "c2", decidido_em: "2026-12-10T12:30:00Z" }),
      COMP({ id: "c3", recebida_em: null, storage_path: null, resultado_auto: null }),
    ], error: null };
    await mount();
    const s = section("Comprovações");
    expect(s.textContent).toContain("Sem efeito");
    expect(s.textContent).toContain("Aguardando o print");
    expect([...s.querySelectorAll("button")].map((b) => b.textContent)).toEqual(["Ver print"]);
  });

  test("corrida: a comprovação já foi decidida por outro gestor", async () => {
    R.rpc.atend_revisar_comprovacao = { data: { ja_decidida: true, decisao: "rejeitada" }, error: null };
    await mount();
    const antes = fetchesOf("atend_comprovacoes");
    await click(btn("Aprovar"));
    await click(btn("Sim, aprovar"));
    expect(text()).toContain("Este print já foi decidido ou ficou sem efeito.");
    expect(fetchesOf("atend_comprovacoes")).toBeGreaterThan(antes);
  });

  test("Ver print abre o link assinado sem opener", async () => {
    const aberta = {};
    window.open.mockReturnValue(aberta);
    mockAbrirPrint.mockResolvedValue({ url: "https://signed/x" });
    await mount();
    await click(btn("Ver print"));
    expect(mockAbrirPrint).toHaveBeenCalledWith("p/a.png");
    expect(window.open).toHaveBeenCalledWith("https://signed/x", "_blank");
    expect(aberta.opener).toBeNull();
  });

  test("Review Focus 4: print que não existe mais mostra o texto", async () => {
    mockAbrirPrint.mockResolvedValue({ erro: "indisponivel" });
    await mount();
    await click(btn("Ver print"));
    expect(section("Comprovações").textContent).toContain("O print não está mais disponível.");
    expect(window.open).not.toHaveBeenCalled();
  });

  test("print apagado (arquivo_apagado_em) já diz que não está disponível, sem chamar o storage", async () => {
    R.table.atend_comprovacoes = { data: [COMP({ arquivo_apagado_em: "2026-12-11T00:00:00Z" })], error: null };
    await mount();
    expect(section("Comprovações").textContent).toContain("O print não está mais disponível.");
    expect(btn("Ver print")).toBeUndefined();
    expect(mockAbrirPrint).not.toHaveBeenCalled();
  });

  test("pop-up bloqueado: avisa e oferece o link", async () => {
    window.open.mockReturnValue(null);
    mockAbrirPrint.mockResolvedValue({ url: "https://signed/y" });
    await mount();
    await click(btn("Ver print"));
    expect(section("Comprovações").textContent).toContain("Não foi possível abrir o print.");
    expect(section("Comprovações").querySelector('a[href="https://signed/y"]').textContent).toBe("Abrir print");
  });
});

describe("ocorrências", () => {
  test("Confirmar chama a rpc com confirmada, sem observação", async () => {
    await mount();
    expect(section("Ocorrências").textContent).toContain("Não mandou o print");
    expect(section("Ocorrências").textContent).toContain("Pendente de revisão");
    await click(btn("Confirmar"));
    await click(btn("Sim, confirmar"));
    expect(rpcCalls("atend_revisar_ocorrencia")).toEqual([
      { name: "atend_revisar_ocorrencia", args: { p_ocorrencia: OCO1, p_status: "confirmada", p_obs: null } },
    ]);
  });

  test("Descartar exige observação e a envia", async () => {
    await mount();
    await click(btn("Descartar"));
    expect(btn("Sim, descartar").disabled).toBe(true);
    await type(section("Ocorrências").querySelector("textarea"), "  O corretor avisou antes.  ");
    expect(btn("Sim, descartar").disabled).toBe(false);
    await click(btn("Sim, descartar"));
    expect(rpcCalls("atend_revisar_ocorrencia")).toEqual([
      { name: "atend_revisar_ocorrencia", args: { p_ocorrencia: OCO1, p_status: "descartada", p_obs: "O corretor avisou antes." } },
    ]);
  });

  test("ocorrência já revisada não oferece decisão, mostra a observação", async () => {
    R.table.atend_ocorrencias = { data: [OCO({ status: "descartada", observacao: "Justificada." })], error: null };
    await mount();
    const s = section("Ocorrências");
    expect(s.textContent).toContain("Descartada");
    expect(s.textContent).toContain("Justificada.");
    expect(s.querySelectorAll("button")).toHaveLength(0);
  });

  test("corrida: ocorrência já não existe mais mostra mensagem traduzida e recarrega", async () => {
    R.rpc.atend_revisar_ocorrencia = { data: null, error: { code: "22023", message: "atend_revisar_ocorrencia: ocorrencia inexistente" } };
    await mount();
    const antes = fetchesOf("atend_ocorrencias");
    await click(btn("Confirmar"));
    await click(btn("Sim, confirmar"));
    expect(text()).toContain("Esta ocorrência não existe mais.");
    expect(fetchesOf("atend_ocorrencias")).toBeGreaterThan(antes);
  });
});

describe("ações do atendimento", () => {
  test("Devolver à roleta: observação obrigatória e rpc com os argumentos certos", async () => {
    await mount();
    const antes = fetchesOf("atend_atendimentos");
    await click(btn("Devolver à roleta"));
    expect(btn("Sim, devolver").disabled).toBe(true);
    await type(section("Ações do atendimento").querySelector("textarea"), "Corretor sumiu.");
    await click(btn("Sim, devolver"));
    expect(rpcCalls("atend_devolver_roleta")).toEqual([
      { name: "atend_devolver_roleta", args: { p_atendimento: AT, p_obs: "Corretor sumiu." } },
    ]);
    expect(fetchesOf("atend_atendimentos")).toBeGreaterThan(antes);
    expect(fetchesOf("atend_eventos")).toBeGreaterThan(1);
  });

  test("o aviso extra aparece em comprovado e cliente_respondeu, e não em aceito", async () => {
    await mount();
    await click(btn("Devolver à roleta"));
    expect(text()).not.toContain("O cliente pode já estar conversando com este corretor.");
    await act(async () => { root.unmount(); });
    container.remove();

    for (const status of ["comprovado", "cliente_respondeu"]) {
      R.table.atend_atendimentos = { data: baseAt({ status }), error: null };
      // eslint-disable-next-line no-await-in-loop
      await mount();
      // eslint-disable-next-line no-await-in-loop
      await click(btn("Devolver à roleta"));
      expect(text()).toContain("O cliente pode já estar conversando com este corretor.");
      // eslint-disable-next-line no-await-in-loop
      await act(async () => { root.unmount(); });
      container.remove();
    }
    await mount();
  });

  test("Registrar falha de atendimento: observação obrigatória", async () => {
    await mount();
    await click(btn("Registrar falha de atendimento"));
    expect(btn("Sim, registrar").disabled).toBe(true);
    await type(section("Ações do atendimento").querySelector("textarea"), "Demorou a responder.");
    await click(btn("Sim, registrar"));
    expect(rpcCalls("atend_registrar_falha")).toEqual([
      { name: "atend_registrar_falha", args: { p_atendimento: AT, p_obs: "Demorou a responder." } },
    ]);
  });

  test("Assumir/atribuir lista só corretores ativos, sem o dono atual, e chama atend_assumir", async () => {
    await mount();
    const q = mockQueries.find((x) => x.table === "atend_corretores");
    expect(q.calls).toContainEqual(["eq", "ativo", true]);
    const select = section("Ações do atendimento").querySelector("select");
    expect([...select.options].map((o) => o.textContent)).toEqual(["Escolha um corretor", "Davi Dois"]);
    expect(btn("Assumir/atribuir").disabled).toBe(true);
    await type(select, CORR2);
    await click(btn("Assumir/atribuir"));
    expect(text()).toContain("Davi Dois");
    await click(btn("Sim, assumir"));
    expect(rpcCalls("atend_assumir")).toEqual([
      { name: "atend_assumir", args: { p_atendimento: AT, p_corretor: CORR2 } },
    ]);
  });

  test("sem corretor ativo: botão desabilitado com explicação", async () => {
    R.table.atend_corretores = { data: [], error: null };
    await mount();
    expect(btn("Assumir/atribuir").disabled).toBe(true);
    expect(section("Ações do atendimento").textContent).toContain("Não há corretor ativo para receber este atendimento.");
    expect(section("Ações do atendimento").querySelector("select")).toBeNull();
  });

  test("sem dono: só assumir/atribuir, sem devolver nem falha", async () => {
    R.table.atend_atendimentos = { data: baseAt({ status: "distribuindo", corretor_id: null, corretor: null }), error: null };
    await mount();
    expect(btn("Assumir/atribuir")).toBeDefined();
    expect(btn("Devolver à roleta")).toBeUndefined();
    expect(btn("Registrar falha de atendimento")).toBeUndefined();
  });

  test("prioritário com dono pode devolver; em_conversa com dono não", async () => {
    R.table.atend_atendimentos = { data: baseAt({ status: "prioritario" }), error: null };
    await mount();
    expect(btn("Devolver à roleta")).toBeDefined();
    await act(async () => { root.unmount(); });
    container.remove();
    R.table.atend_atendimentos = { data: baseAt({ status: "em_conversa" }), error: null };
    await mount();
    expect(btn("Devolver à roleta")).toBeUndefined();
    expect(btn("Registrar falha de atendimento")).toBeDefined();
  });

  test.each(["concluido", "encerrado_auto"])("%s: não mostra ações do atendimento", async (status) => {
    R.table.atend_atendimentos = { data: baseAt({ status }), error: null };
    await mount();
    expect(section("Ações do atendimento")).toBeNull();
    expect(btn("Devolver à roleta")).toBeUndefined();
    expect(btn("Assumir/atribuir")).toBeUndefined();
    expect(btn("Registrar falha de atendimento")).toBeUndefined();
    expect(mockQueries.find((x) => x.table === "atend_corretores")).toBeUndefined();
  });

  test("Review Focus 3: corrida na devolução mostra erro claro e recarrega a página", async () => {
    R.rpc.atend_devolver_roleta = {
      data: null,
      error: { code: "22023", message: "atend_devolver_roleta: atendimento inexistente, sem dono ou fora de andamento" },
    };
    await mount();
    const antes = fetchesOf("atend_atendimentos");
    await click(btn("Devolver à roleta"));
    await type(section("Ações do atendimento").querySelector("textarea"), "Troca.");
    await click(btn("Sim, devolver"));
    expect(container.querySelector('[role="alert"]').textContent).toContain("Este atendimento não está mais em andamento com um corretor.");
    expect(rpcCalls("atend_devolver_roleta")).toHaveLength(1);
    expect(fetchesOf("atend_atendimentos")).toBeGreaterThan(antes);
  });

  test("corrida na atribuição: corretor ficou inativo", async () => {
    R.rpc.atend_assumir = { data: null, error: { code: "22023", message: "atend_assumir: corretor inexistente ou inativo" } };
    await mount();
    const antes = fetchesOf("atend_corretores");
    await type(section("Ações do atendimento").querySelector("select"), CORR2);
    await click(btn("Assumir/atribuir"));
    await click(btn("Sim, assumir"));
    expect(container.querySelector('[role="alert"]').textContent).toContain("Este corretor não está mais ativo.");
    expect(fetchesOf("atend_corretores")).toBeGreaterThan(antes);
  });

  test("sem permissão (42501) na ação mostra a mensagem de permissão", async () => {
    R.rpc.atend_registrar_falha = { data: null, error: { code: "42501", message: "atend_registrar_falha: acesso negado" } };
    await mount();
    await click(btn("Registrar falha de atendimento"));
    await type(section("Ações do atendimento").querySelector("textarea"), "x");
    await click(btn("Sim, registrar"));
    expect(container.querySelector('[role="alert"]').textContent).toContain("Você não tem permissão para esta ação.");
  });

  test("Review Focus 3: o erro de corrida sobrevive ao refetch que desmonta o botão (devolver)", async () => {
    R.rpc.atend_devolver_roleta = () => {
      // outro gestor devolveu primeiro: a página recarregada já não tem dono
      R.table.atend_atendimentos = { data: baseAt({ status: "prioritario", corretor_id: null, corretor: null }), error: null };
      return { data: null, error: { code: "22023", message: "atend_devolver_roleta: atendimento inexistente, sem dono ou fora de andamento" } };
    };
    await mount();
    await click(btn("Devolver à roleta"));
    await type(section("Ações do atendimento").querySelector("textarea"), "Troca.");
    await click(btn("Sim, devolver"));
    expect(btn("Devolver à roleta")).toBeUndefined();
    expect(container.querySelector('[role="alert"]').textContent).toContain("Este atendimento não está mais em andamento com um corretor.");
  });

  test("Review Focus 3: comprovação já decidida continua avisada depois que os botões somem", async () => {
    R.rpc.atend_revisar_comprovacao = () => {
      R.table.atend_comprovacoes = { data: [COMP({ decisao: "rejeitada", decidido_em: "2026-12-10T12:30:00Z" })], error: null };
      return { data: { ja_decidida: true, decisao: "rejeitada" }, error: null };
    };
    await mount();
    await click(btn("Aprovar"));
    await click(btn("Sim, aprovar"));
    expect(btn("Aprovar")).toBeUndefined();
    expect(container.querySelector('[role="alert"]').textContent).toContain("Este print já foi decidido ou ficou sem efeito.");
  });

  test("ocorrência que saiu da lista e corretor que ficou inativo também continuam avisados", async () => {
    R.rpc.atend_revisar_ocorrencia = () => {
      R.table.atend_ocorrencias = { data: [], error: null };
      return { data: null, error: { code: "22023", message: "atend_revisar_ocorrencia: ocorrencia inexistente" } };
    };
    await mount();
    await click(btn("Confirmar"));
    await click(btn("Sim, confirmar"));
    expect(container.querySelector('[role="alert"]').textContent).toContain("Esta ocorrência não existe mais.");
    await act(async () => { root.unmount(); });
    container.remove();

    R.table.atend_ocorrencias = { data: [OCO()], error: null };
    R.rpc.atend_assumir = () => {
      R.table.atend_corretores = { data: [], error: null };
      return { data: null, error: { code: "22023", message: "atend_assumir: corretor inexistente ou inativo" } };
    };
    await mount();
    await type(section("Ações do atendimento").querySelector("select"), CORR2);
    await click(btn("Assumir/atribuir"));
    await click(btn("Sim, assumir"));
    expect(section("Ações do atendimento").querySelector("select")).toBeNull();
    expect(container.querySelector('[role="alert"]').textContent).toContain("Este corretor não está mais ativo.");
  });

  test("o aviso da página some ao fazer outra ação ou ao fechar", async () => {
    R.rpc.atend_registrar_falha = { data: null, error: { code: "22023", message: "atend_registrar_falha: atendimento inexistente ou sem dono" } };
    await mount();
    await click(btn("Registrar falha de atendimento"));
    await type(section("Ações do atendimento").querySelector("textarea"), "x");
    await click(btn("Sim, registrar"));
    await click(btn("Cancelar"));
    const aviso = () => container.querySelector('[data-testid="aviso-acao"]');
    expect(aviso().textContent).toContain("Este atendimento não existe ou está sem corretor.");
    await click(btn("Fechar aviso"));
    expect(aviso()).toBeNull();
  });
});

describe("rejeitar e redistribuir", () => {
  test("redistribuido false: avisa que o lead não foi redistribuído", async () => {
    R.rpc.atend_revisar_comprovacao = { data: { decisao: "rejeitada", redistribuido: false }, error: null };
    await mount();
    await click(btn("Rejeitar e redistribuir"));
    await click(btn("Sim, rejeitar e redistribuir"));
    expect(container.querySelector('[role="alert"]').textContent).toContain("O print foi rejeitado, mas o lead não foi redistribuído: o atendimento mudou.");
  });

  test("redistribuido true e rejeitar simples não mostram esse aviso", async () => {
    R.rpc.atend_revisar_comprovacao = { data: { decisao: "rejeitada", redistribuido: true }, error: null };
    await mount();
    await click(btn("Rejeitar e redistribuir"));
    await click(btn("Sim, rejeitar e redistribuir"));
    expect(text()).not.toContain("não foi redistribuído");
    R.rpc.atend_revisar_comprovacao = { data: { decisao: "rejeitada", redistribuido: false }, error: null };
    await click(btn("Rejeitar"));
    await click(btn("Sim, rejeitar"));
    expect(text()).not.toContain("não foi redistribuído");
  });
});
