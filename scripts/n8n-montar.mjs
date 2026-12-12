// Monta moldes -> dist: injeta lib/*.js e prompts/*.md nos nós Code.
// Uso: node scripts/n8n-montar.mjs [pastaBase]   (padrão: n8n/espontone)
import { readFileSync, writeFileSync, readdirSync, mkdirSync, existsSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const RE_LIB = /\{\{lib:([A-Za-z0-9_-]+)\}\}/g;
const RE_PROMPT = /\{\{prompt:([A-Za-z0-9_-]+)\}\}/g;

export function semExports(codigo) {
  return codigo.split(/\r?\n/).filter((l) => !/^\s*module\.exports\s*=/.test(l)).join('\n').trim();
}

function ler(caminho, marcador) {
  if (!existsSync(caminho)) throw new Error(`marcador sem arquivo: ${marcador} (${caminho})`);
  return readFileSync(caminho, 'utf8');
}

export function injetar(jsCode, base) {
  let r = jsCode.replace(RE_LIB, (m, nome) => semExports(ler(join(base, 'lib', `${nome}.js`), m)));
  r = r.replace(RE_PROMPT, (m, nome) => JSON.stringify(ler(join(base, 'prompts', `${nome}.md`), m)));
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
