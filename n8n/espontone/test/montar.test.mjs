import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..', 'scripts', 'n8n-montar.mjs');

function base(jsCode, libs = {}, prompts = {}) {
  const b = mkdtempSync(join(tmpdir(), 'n8n-montar-'));
  for (const d of ['moldes', 'lib', 'prompts']) mkdirSync(join(b, d));
  for (const [n, c] of Object.entries(libs)) writeFileSync(join(b, 'lib', `${n}.js`), c);
  for (const [n, c] of Object.entries(prompts)) writeFileSync(join(b, 'prompts', `${n}.md`), c);
  const fluxo = { name: 'Espontone | T', nodes: [{ name: 'c', type: 'n8n-nodes-base.code', parameters: { jsCode } }] };
  writeFileSync(join(b, 'moldes', 't.json'), JSON.stringify(fluxo));
  return b;
}
const rodar = (b) => spawnSync(process.execPath, [script, b], { encoding: 'utf8' });

test('marcador de lib vira o código sem module.exports', () => {
  const b = base('{{lib:soma}}\nreturn soma(1,2);', { soma: 'function soma(a,b){return a+b;}\nmodule.exports = { soma };\n' });
  const r = rodar(b);
  assert.equal(r.status, 0, r.stderr);
  const code = JSON.parse(readFileSync(join(b, 'dist', 't.json'), 'utf8')).nodes[0].parameters.jsCode;
  assert.match(code, /function soma/);
  assert.doesNotMatch(code, /module\.exports/);
  assert.doesNotMatch(code, /\{\{lib:/);
});

test('marcador de prompt vira string JS', () => {
  const b = base('const p = {{prompt:oi}};', {}, { oi: 'linha "um"\nlinha dois' });
  assert.equal(rodar(b).status, 0);
  const code = JSON.parse(readFileSync(join(b, 'dist', 't.json'), 'utf8')).nodes[0].parameters.jsCode;
  assert.equal(new Function(`${code}; return p;`)(), 'linha "um"\nlinha dois');
});

test('marcador inexistente sai com código 1 e diz o nome', () => {
  const r = rodar(base('{{lib:naoexiste}}'));
  assert.equal(r.status, 1);
  assert.match(r.stderr, /\{\{lib:naoexiste\}\}/);
});
