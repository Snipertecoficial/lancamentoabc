// Regras de estrutura de todo dist/*.json. Cada regra é uma função reaproveitável
// que devolve a lista de problemas (com arquivo + nó), para crescer a cada fluxo novo.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

export const CREDENCIAIS_PERMITIDAS = [
  'Espontone | Banco (n8n_atend)',
  'Espontone | 360dialog',
  'Espontone | OpenAI',
  'Espontone | Webhook 360dialog',
  'Espontone | Formulário base',
];
const ARQUIVO_SEM_LOG_DE_ERRO = '03-print.json';
const RE_QUERY_OK = /^\s*select\s+(\*\s+from\s+)?public\.atend_[a-z0-9_]+\(/i;
const RE_QUERY_PROIBIDA = /\b(insert|update|delete|drop|alter)\b|'\{\{/i;

const nos = (f) => f.nodes ?? [];
const onde = (arq, no) => `${arq}${no ? ` [nó "${no.name}"]` : ''}`;
const textos = (f) => JSON.stringify(f);

export const regras = {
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
    return p;
  },
  credenciais: (f, arq) => nos(f).flatMap((n) =>
    Object.entries(n.credentials ?? {}).flatMap(([tipo, c]) =>
      CREDENCIAIS_PERMITIDAS.includes(c?.name) ? [] : [`${onde(arq, n)}: credencial "${c?.name}" (${tipo}) fora da lista permitida`])),
  postgres: (f, arq) => nos(f).filter((n) => n.type === 'n8n-nodes-base.postgres').flatMap((n) => {
    const p = [];
    const q = n.parameters?.query ?? '';
    if (n.parameters?.operation !== 'executeQuery') p.push(`${onde(arq, n)}: operation deve ser executeQuery`);
    if (!RE_QUERY_OK.test(q)) p.push(`${onde(arq, n)}: query deve ser select public.atend_*(...)`);
    if (RE_QUERY_PROIBIDA.test(q)) p.push(`${onde(arq, n)}: query com insert/update/delete/drop/alter ou '{{ concatenado`);
    if (!n.parameters?.options?.queryReplacement) p.push(`${onde(arq, n)}: valores devem ir em options.queryReplacement`);
    return p;
  }),
  webhookComAuth: (f, arq) => nos(f).filter((n) => n.type === 'n8n-nodes-base.webhook' && n.parameters?.authentication !== 'headerAuth')
    .map((n) => `${onde(arq, n)}: webhook sem authentication "headerAuth"`),
  semSegredoNemTelefone: (f, arq) => {
    const t = textos(f);
    const p = [];
    if (/sk-[A-Za-z0-9]{10,}/.test(t)) p.push(`${onde(arq)}: parece chave OpenAI`);
    if (/D360-API-KEY"\s*:\s*"[^=]/.test(t)) p.push(`${onde(arq)}: D360-API-KEY com valor fixo`);
    if (/\b\d{12,13}\b/.test(t)) p.push(`${onde(arq)}: número de 12-13 dígitos (telefone fixo?)`);
    return p;
  },
  codeSemMarcador: (f, arq) => nos(f).filter((n) => n.type === 'n8n-nodes-base.code' && /\{\{(lib|prompt):/.test(n.parameters?.jsCode ?? ''))
    .map((n) => `${onde(arq, n)}: marcador {{lib:/{{prompt: não substituído`),
};

const dir = join(dirname(fileURLToPath(import.meta.url)), '..', 'dist');
const arquivos = readdirSync(dir).filter((a) => a.endsWith('.json'));

test('existe ao menos um fluxo em dist', () => assert.ok(arquivos.length > 0));

for (const arq of arquivos) {
  const fluxo = JSON.parse(readFileSync(join(dir, arq), 'utf8'));
  for (const [nome, regra] of Object.entries(regras)) {
    test(`${arq}: ${nome}`, () => assert.deepEqual(regra(fluxo, arq), []));
  }
}
