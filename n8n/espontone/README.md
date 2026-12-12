# Kit n8n da Espontone

Fluxos do n8n (IA de atendimento de leads) versionados como moldes, montados e testados sem tocar o n8n.

## Regra zero: Vitallmente intocável
O n8n do dono é compartilhado com a Vitallmente. Nenhum fluxo, credencial, pasta, tag ou execução da Vitallmente é lido, alterado, ativado, executado ou usado. Tudo da Espontone começa com `Espontone | `. O teste de estrutura barra qualquer texto com "vitall".

## Como montar
Da raiz do repositório:

    node scripts/n8n-montar.mjs

Lê `moldes/*.json`, troca nos nós Code `{{lib:<arquivo>}}` pelo conteúdo de `lib/<arquivo>.js` (sem a linha `module.exports`) e `{{prompt:<nome>}}` por uma string JS com `prompts/<nome>.md`, e grava `dist/`. Marcador sem arquivo: sai com código 1 e o nome do marcador.

## Como testar

    node scripts/n8n-montar.mjs && node --test "n8n/espontone/**/*.test.mjs"

Observação: no Node 24 `node --test <pasta>/` falha (trata a pasta como módulo); use o glob entre aspas. Sem dependência npm.

As regras ficam em `test/regras.mjs` (funções que devolvem problemas com arquivo + nó); `estrutura.test.mjs` as aplica a todo `dist/*.json` e `regras.test.mjs` prova com fixtures ruins que cada regra pega o caso certo. A lista de credenciais permitidas é a constante `CREDENCIAIS_PERMITIDAS` em `regras.mjs`. Convenção dos módulos `lib/`: terminam com UMA linha `module.exports = { a, b };`. `dist/` é versionado (exceção no `.gitignore`).

## Como importar (feito pelo dono)
1. No n8n, Workflows > Import from File, escolhendo `dist/<fluxo>.json`.
2. Em cada nó, escolher a credencial `Espontone | ...` (os moldes trazem só o nome, sem id).
3. No `Espontone | 00 Erro` nada a ligar além da credencial; nos demais fluxos, apontar Settings > Error workflow para ele.
4. Fluxos chegam inativos; ativar é decisão do dono, depois de colar as chaves.

## Fontes dos nós (código-fonte oficial do n8n, branch master)
- `n8n-nodes-base.errorTrigger`: typeVersion 1 (`ErrorTrigger.node.ts`, `version: 1`).
- `n8n-nodes-base.code`: typeVersion 2 (`Code.node.ts`, `version: [1, 2]`, `defaultVersion: 2`).
- `n8n-nodes-base.postgres`: typeVersion 2.9 (`Postgres.node.ts`, `defaultVersion: 2.9`); operação `executeQuery`, valores por `options.queryReplacement`. Ajustar se o servidor 2.45 não aceitar 2.9.
Base: github.com/n8n-io/n8n, `packages/nodes-base/nodes/`. Não foi possível conferir página de docs.n8n.io com typeVersion; a fonte do código foi usada.
