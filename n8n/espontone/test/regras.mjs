// Regras de estrutura dos fluxos n8n (sem test(): importado por estrutura.test.mjs e regras.test.mjs).
// Cada regra recebe (fluxo, arquivo) e devolve a lista de problemas, com arquivo + nó.

export const CREDENCIAIS_PERMITIDAS = [
  'Espontone | Banco (n8n_atend)',
  'Espontone | 360dialog',
  'Espontone | OpenAI',
  'Espontone | Webhook 360dialog',
  'Espontone | Formulário base',
];
export const ARQUIVO_SEM_LOG_DE_ERRO = '03-print.json';
// Único webhook sem headerAuth: o do 04 Saída, assinado pelo banco (HMAC), cujo único nó seguinte confere a assinatura.
export const ARQUIVO_WEBHOOK_ASSINADO = '04-saida.json';
const TIPOS_PROIBIDOS = [
  'n8n-nodes-base.supabase',
  'n8n-nodes-base.executeCommand',
  'n8n-nodes-base.mySql',
];
const RE_TIPO_PROIBIDO = /postgresTool|toolPostgres|vectorStore|memoryPostgres/i;
const RE_QUERY_OK = /^\s*select\s+(\*\s+from\s+)?public\.atend_[a-z0-9_]+\(/i;
const RE_QUERY_PROIBIDA = /\b(insert|update|delete|drop|alter|truncate|copy|grant|revoke|create|call|do|execute)\b/i;
const RE_CHAMADA_ATEND = /public\.atend_[a-z0-9_]+\(/gi;
const RE_SK = /sk-(proj-|svcacct-)?[A-Za-z0-9_-]{20,}/;
// D360-API-KEY seguido de valor literal: {"D360-API-KEY":"x"}, {"name":"D360-API-KEY","value":"x"} e as versões escapadas dentro de jsCode
const RE_D360_LITERAL = /D360-API-KEY(?:\\*["'])?\s*(?::|,\s*\\*["']value\\*["']\s*:)\s*\\*["'][^=\\"'\s]/i;

// Versão máxima de cada tipo de nó no n8n do dono (lida em /types/nodes.json em 12/12/2026).
// Tipo fora desta lista ou versão acima dela aparece como "nó não instalado" ao importar.
export const VERSAO_MAXIMA = {
  'n8n-nodes-base.code': 2, 'n8n-nodes-base.crypto': 2, 'n8n-nodes-base.errorTrigger': 1,
  'n8n-nodes-base.executeWorkflow': 1.4, 'n8n-nodes-base.executeWorkflowTrigger': 1.3,
  'n8n-nodes-base.formTrigger': 2.6, 'n8n-nodes-base.httpRequest': 4.5, 'n8n-nodes-base.if': 2.4,
  'n8n-nodes-base.merge': 3.2, 'n8n-nodes-base.noOp': 1, 'n8n-nodes-base.postgres': 2.8,
  'n8n-nodes-base.respondToWebhook': 1.5, 'n8n-nodes-base.scheduleTrigger': 1.4, 'n8n-nodes-base.set': 3.5,
  'n8n-nodes-base.splitInBatches': 3, 'n8n-nodes-base.splitOut': 1.1, 'n8n-nodes-base.stickyNote': 1,
  'n8n-nodes-base.switch': 3.5, 'n8n-nodes-base.wait': 1.1, 'n8n-nodes-base.webhook': 2.2,
};

const nos = (f) => f.nodes ?? [];
const onde = (arq, no) => `${arq}${no ? ` [nó "${no.name}"]` : ''}`;
const textos = (f) => JSON.stringify(f);

function cabecalhos(no) {
  const p = no.parameters ?? {};
  return [...(p.headerParameters?.parameters ?? []), ...(p.options?.headers?.parameters ?? [])];
}

// Webhook com authentication "none" só vale em ARQUIVO_WEBHOOK_ASSINADO e só se o único nó depois dele é o Postgres atend_aviso_ok.
function webhookAssinado(f, arq, webhook) {
  if (arq !== ARQUIVO_WEBHOOK_ASSINADO || webhook.parameters?.authentication !== 'none') return false;
  const seguintes = (f.connections?.[webhook.name]?.main ?? []).flat().map((d) => d.node);
  if (seguintes.length !== 1) return false;
  const no = nos(f).find((n) => n.name === seguintes[0]);
  return no?.type === 'n8n-nodes-base.postgres' && /^\s*select\s+public\.atend_aviso_ok\(/i.test(no.parameters?.query ?? '');
}

export const regras = {
  versaoDoServidor: (f, arq) => nos(f).filter((n) => !(n.type in VERSAO_MAXIMA) || n.typeVersion > VERSAO_MAXIMA[n.type])
    .map((n) => `${onde(arq, n)}: ${n.type} v${n.typeVersion} não existe no n8n do dono`),
  nome: (f, arq) => (String(f.name).startsWith('Espontone | ') ? [] : [`${onde(arq)}: name deve começar com "Espontone | "`]),
  semVitallmente: (f, arq) => (/vitall/i.test(textos(f)) ? [`${onde(arq)}: contém "vitall"`] : []),
  inativoSemPin: (f, arq) => {
    const p = [];
    if (f.active !== false) p.push(`${onde(arq)}: active deve ser false`);
    if (f.pinData && Object.keys(f.pinData).length) p.push(`${onde(arq)}: pinData deve ser vazio`);
    return p;
  },
  settings: (f, arq) => {
    const s = f.settings ?? {};
    const p = [];
    if (s.timezone !== 'America/Sao_Paulo') p.push(`${onde(arq)}: settings.timezone`);
    if (s.saveDataSuccessExecution !== 'none') p.push(`${onde(arq)}: saveDataSuccessExecution deve ser "none"`);
    if (s.saveManualExecutions !== false) p.push(`${onde(arq)}: saveManualExecutions deve ser false`);
    const esperado = arq === ARQUIVO_SEM_LOG_DE_ERRO ? 'none' : 'all';
    if (s.saveDataErrorExecution !== esperado) p.push(`${onde(arq)}: saveDataErrorExecution deve ser "${esperado}"`);
    if (s.errorWorkflow) p.push(`${onde(arq)}: errorWorkflow deve estar ausente/vazio nos moldes (o controlador preenche no n8n)`);
    return p;
  },
  credenciais: (f, arq) => nos(f).flatMap((n) => {
    const p = Object.entries(n.credentials ?? {}).flatMap(([tipo, c]) =>
      CREDENCIAIS_PERMITIDAS.includes(c?.name) ? [] : [`${onde(arq, n)}: credencial "${c?.name}" (${tipo}) fora da lista permitida`]);
    if (n.type === 'n8n-nodes-base.postgres' && !n.credentials?.postgres?.name) p.push(`${onde(arq, n)}: nó Postgres sem credencial`);
    return p;
  }),
  tiposProibidos: (f, arq) => nos(f)
    .filter((n) => TIPOS_PROIBIDOS.includes(n.type) || RE_TIPO_PROIBIDO.test(n.type ?? ''))
    .map((n) => `${onde(arq, n)}: tipo de nó proibido (${n.type})`),
  postgres: (f, arq) => nos(f).filter((n) => n.type === 'n8n-nodes-base.postgres').flatMap((n) => {
    const p = [];
    const q = n.parameters?.query ?? '';
    const semFim = q.replace(/;\s*$/, '');
    if (n.parameters?.operation !== 'executeQuery') p.push(`${onde(arq, n)}: operation deve ser executeQuery`);
    if (!RE_QUERY_OK.test(q)) p.push(`${onde(arq, n)}: query deve ser select public.atend_*(...)`);
    if (q.includes('{{')) p.push(`${onde(arq, n)}: query não pode conter {{ (use $1, $2 e queryReplacement)`);
    if (semFim.includes(';')) p.push(`${onde(arq, n)}: query com mais de um comando (; fora do final)`);
    if (RE_QUERY_PROIBIDA.test(q)) p.push(`${onde(arq, n)}: query com palavra proibida (insert/update/delete/drop/alter/truncate/copy/grant/revoke/create/call/do/execute)`);
    if ((q.match(RE_CHAMADA_ATEND) ?? []).length !== 1) p.push(`${onde(arq, n)}: query deve ter exatamente uma chamada public.atend_*(`);
    if (!n.parameters?.options?.queryReplacement) p.push(`${onde(arq, n)}: valores devem ir em options.queryReplacement`);
    return p;
  }),
  webhookComAuth: (f, arq) => nos(f).filter((n) => n.type === 'n8n-nodes-base.webhook' && n.parameters?.authentication !== 'headerAuth' && !webhookAssinado(f, arq, n))
    .map((n) => `${onde(arq, n)}: webhook sem authentication "headerAuth"`),
  formComAuth: (f, arq) => nos(f).filter((n) => n.type === 'n8n-nodes-base.formTrigger' && (!n.parameters?.authentication || n.parameters.authentication === 'none'))
    .map((n) => `${onde(arq, n)}: formTrigger sem autenticação`),
  segredos: (f, arq) => {
    const t = textos(f);
    const p = [];
    if (RE_SK.test(t)) p.push(`${onde(arq)}: parece chave OpenAI (sk-...)`);
    if (RE_D360_LITERAL.test(t)) p.push(`${onde(arq)}: D360-API-KEY com valor literal no texto`);
    for (const n of nos(f).filter((x) => x.type === 'n8n-nodes-base.httpRequest')) {
      for (const h of cabecalhos(n)) {
        if (/^d360-api-key$/i.test(h.name ?? '') && !String(h.value ?? '').startsWith('=')) {
          p.push(`${onde(arq, n)}: header D360-API-KEY com valor fixo (use a credencial Header Auth ou uma expressão "=")`);
        }
      }
    }
    return p;
  },
  semTelefone: (f, arq) => {
    const t = textos(f);
    const p = [];
    if (/\b\d{10,13}\b/.test(t)) p.push(`${onde(arq)}: sequência de 10-13 dígitos (telefone fixo?)`);
    if (/\+55\s?\d{2}\s?9?\d{4}-?\d{4}/.test(t)) p.push(`${onde(arq)}: telefone +55`);
    return p;
  },
  codeSemMarcador: (f, arq) => nos(f).filter((n) => n.type === 'n8n-nodes-base.code' && /\{\{(lib|prompt|json):/.test(n.parameters?.jsCode ?? ''))
    .map((n) => `${onde(arq, n)}: marcador {{lib:/{{prompt:/{{json: não substituído`),
};

export function aplicar(fluxo, arq) {
  return Object.entries(regras).flatMap(([nome, r]) => r(fluxo, arq).map((m) => `[${nome}] ${m}`));
}

// R8: cada nó Code recebe no máximo um {{lib:...}}. Vale para os MOLDES (no dist os marcadores já foram trocados).
export function umaLibPorCode(fluxo, arq) {
  return nos(fluxo)
    .filter((n) => n.type === 'n8n-nodes-base.code' && (String(n.parameters?.jsCode ?? '').match(/\{\{lib:/g) ?? []).length > 1)
    .map((n) => `${onde(arq, n)}: mais de um {{lib:}} no mesmo nó Code (máx. 1)`);
}
