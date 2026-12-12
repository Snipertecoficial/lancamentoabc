// Aplica as regras de regras.mjs sobre todo dist/*.json.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { regras } from './regras.mjs';

const dir = join(dirname(fileURLToPath(import.meta.url)), '..', 'dist');
const arquivos = readdirSync(dir).filter((a) => a.endsWith('.json'));

test('existe ao menos um fluxo em dist', () => assert.ok(arquivos.length > 0));

for (const arq of arquivos) {
  const fluxo = JSON.parse(readFileSync(join(dir, arq), 'utf8'));
  for (const [nome, regra] of Object.entries(regras)) {
    test(`${arq}: ${nome}`, () => assert.deepEqual(regra(fluxo, arq), []));
  }
}
