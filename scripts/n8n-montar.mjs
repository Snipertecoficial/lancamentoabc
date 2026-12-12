// Monta moldes -> dist: injeta lib/*.js, prompts/*.md e <base>/*.json ({{json:nome}}) nos nós Code.
// Uso: node scripts/n8n-montar.mjs [pastaBase]   (padrão: n8n/espontone)
import { readFileSync, writeFileSync, readdirSync, mkdirSync, existsSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const RE_LIB = /\{\{lib:([^}]*)\}\}/g;
const RE_PROMPT = /\{\{prompt:([^}]*)\}\}/g;
const RE_JSON = /\{\{json:([^}]*)\}\}/g;
const RE_NOME_OK = /^[a-z0-9-]+$/;
const CONVENCAO = 'convenção: o módulo termina com UMA linha "module.exports = { a, b };" (tudo na mesma linha) e não usa exports.';

export function semExports(codigo, nome = '') {
  const linhas = codigo.split(/\r?\n/);
  const alvo = linhas.filter((l) => /^\s*module\.exports\s*=/.test(l));
  if (alvo.some((l) => !/=\s*\{.*\}\s*;?\s*$/.test(l))) {
    throw new Error(`módulo "${nome}": module.exports em mais de uma linha. ${CONVENCAO}`);
  }
  const r = linhas.filter((l) => !alvo.includes(l)).join('\n').trim();
  if (/module\.exports|\bexports\./.test(r)) {
    throw new Error(`módulo "${nome}": sobrou module.exports/exports. depois de remover a linha final. ${CONVENCAO}`);
  }
  return r;
}

function nomeValido(nome, marcador) {
  if (!RE_NOME_OK.test(nome)) throw new Error(`marcador inválido: ${marcador} (use só [a-z0-9-])`);
  return nome;
}

function ler(caminho, marcador) {
  if (!existsSync(caminho)) throw new Error(`marcador sem arquivo: ${marcador} (${caminho})`);
  return readFileSync(caminho, 'utf8');
}

export function injetar(jsCode, base) {
  let r = jsCode.replace(RE_LIB, (m, nome) => semExports(ler(join(base, 'lib', `${nomeValido(nome, m)}.js`), m), nome));
  r = r.replace(RE_PROMPT, (m, nome) => JSON.stringify(ler(join(base, 'prompts', `${nomeValido(nome, m)}.md`), m)));
  // {{json:nome}} vira o conteúdo de <base>/nome.json em uma linha (feito por último: o JSON injetado não é relido)
  r = r.replace(RE_JSON, (m, nome) => JSON.stringify(JSON.parse(ler(join(base, `${nomeValido(nome, m)}.json`), m))));
  return r;
}

export function montar(base) {
  const pasta = join(base, 'moldes');
  mkdirSync(join(base, 'dist'), { recursive: true });
  const feitos = [];
  for (const arq of readdirSync(pasta).filter((f) => f.endsWith('.json')).sort()) {
    const fluxo = JSON.parse(readFileSync(join(pasta, arq), 'utf8'));
    for (const no of fluxo.nodes ?? []) {
      if (no.type === 'n8n-nodes-base.code' && typeof no.parameters?.jsCode === 'string') {
        no.parameters.jsCode = injetar(no.parameters.jsCode, base);
      }
    }
    writeFileSync(join(base, 'dist', arq), JSON.stringify(fluxo, null, 2) + '\n');
    feitos.push(arq);
  }
  return feitos;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const raiz = resolve(dirname(fileURLToPath(import.meta.url)), '..');
  const base = process.argv[2] ? resolve(process.argv[2]) : join(raiz, 'n8n', 'espontone');
  try {
    const feitos = montar(base);
    console.log(`montados ${feitos.length} fluxo(s): ${feitos.join(', ')}`);
  } catch (e) {
    console.error(`ERRO: ${e.message}`);
    process.exit(1);
  }
}
