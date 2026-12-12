// Regras que só fazem sentido nos moldes (antes de injetar os módulos).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { umaLibPorCode } from './regras.mjs';

const dir = join(dirname(fileURLToPath(import.meta.url)), '..', 'moldes');
for (const arq of readdirSync(dir).filter((a) => a.endsWith('.json'))) {
  test(`${arq}: no máximo um {{lib:}} por nó Code`, () => {
    assert.deepEqual(umaLibPorCode(JSON.parse(readFileSync(join(dir, arq), 'utf8')), arq), []);
  });
}
