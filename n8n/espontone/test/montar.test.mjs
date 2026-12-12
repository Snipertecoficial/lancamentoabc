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

test('module.exports em várias linhas sai com 1 explicando a convenção', () => {
  const r = rodar(base('{{lib:m}}', { m: 'function a(){}\nmodule.exports = {\n  a,\n};\n' }));
  assert.equal(r.status, 1);
  assert.match(r.stderr, /convenção/);
});

test('sobra de exports. no módulo sai com 1', () => {
  const r = rodar(base('{{lib:m}}', { m: 'exports.a = 1;\nmodule.exports = { b: 2 };\n' }));
  assert.equal(r.status, 1);
  assert.match(r.stderr, /convenção/);
});

test('nome de marcador fora de [a-z0-9-] sai com 1', () => {
  const r = rodar(base('{{lib:../segredo}}'));
  assert.equal(r.status, 1);
  assert.match(r.stderr, /marcador inválido/);
});

test('nome com maiúscula ou sublinhado em prompt também falha', () => {
  assert.equal(rodar(base('{{prompt:Meu_Prompt}}')).status, 1);
});

test('00-erro: mascara dígitos longos e e-mails antes do corte', async () => {
  const { readFileSync } = await import('node:fs');
  const f = JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), '..', 'dist', '00-erro.json'), 'utf8'));
  const code = f.nodes.find((n) => n.name === 'Resumir erro').parameters.jsCode;
  const entrada = { workflow: { name: 'W' }, execution: { lastNodeExecuted: 'N', error: { message: 'falhou joao@ex.com fone 11987654321 ok' } } };
  const fn = new Function('$input', code);
  const saida = fn({ first: () => ({ json: entrada }) })[0].json;
  assert.equal(saida.mensagem, 'falhou ***@*** fone *** ok');
});

test('marcador de json vira o JSON da pasta base, sem espaços', () => {
  const b = base('const t = {{json:dados}};');
  writeFileSync(join(b, 'dados.json'), JSON.stringify({ a: { b: [1, 'x'] } }, null, 2));
  assert.equal(rodar(b).status, 0);
  const code = JSON.parse(readFileSync(join(b, 'dist', 't.json'), 'utf8')).nodes[0].parameters.jsCode;
  assert.equal(code, 'const t = {"a":{"b":[1,"x"]}};');
});

test('marcador de json sem arquivo sai com 1 e diz o nome', () => {
  const r = rodar(base('{{json:nada}}'));
  assert.equal(r.status, 1);
  assert.match(r.stderr, /\{\{json:nada\}\}/);
});
