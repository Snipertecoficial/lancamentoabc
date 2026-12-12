// Testes das próprias regras: a fixture boa passa; cada fixture ruim falha na regra certa.
import test from 'node:test';
import assert from 'node:assert/strict';
import { regras, aplicar, umaLibPorCode } from './regras.mjs';

const boa = () => ({
  name: 'Espontone | 99 Teste',
  nodes: [
    { name: 'Entrada', type: 'n8n-nodes-base.webhook', typeVersion: 2, parameters: { authentication: 'headerAuth' },
      credentials: { httpHeaderAuth: { name: 'Espontone | Webhook 360dialog' } } },
    { name: 'Formulario', type: 'n8n-nodes-base.formTrigger', parameters: { authentication: 'basicAuth' },
      credentials: { httpBasicAuth: { name: 'Espontone | Formulário base' } } },
    { name: 'Codigo', type: 'n8n-nodes-base.code', parameters: { jsCode: 'return [{ json: {} }];' } },
    { name: 'Enviar', type: 'n8n-nodes-base.httpRequest',
      parameters: { sendHeaders: true, headerParameters: { parameters: [{ name: 'D360-API-KEY', value: '={{ $credentials.x }}' }] } },
      credentials: { httpHeaderAuth: { name: 'Espontone | 360dialog' } } },
    { name: 'Banco', type: 'n8n-nodes-base.postgres',
      parameters: { operation: 'executeQuery', query: 'select public.atend_exemplo($1, $2);', options: { queryReplacement: '={{ [$json.a, $json.b] }}' } },
      credentials: { postgres: { name: 'Espontone | Banco (n8n_atend)' } } },
  ],
  connections: {},
  active: false,
  pinData: {},
  settings: { timezone: 'America/Sao_Paulo', saveDataSuccessExecution: 'none', saveDataErrorExecution: 'all', saveManualExecutions: false },
});

const banco = (f) => f.nodes.find((n) => n.name === 'Banco');
const ruins = {
  'postgres v2.9 (acima do servidor)': ['versaoDoServidor', (f) => { banco(f).typeVersion = 2.9; }],
  'tipo de nó desconhecido': ['versaoDoServidor', (f) => { f.nodes[2].type = 'n8n-nodes-base.naoExiste'; }],
  'sk-proj': ['segredos', (f) => { f.nodes[2].parameters.jsCode = "const k='sk-proj-abcdefghijklmnop1234';"; }],
  'D360 formato n8n name/value': ['segredos', (f) => { f.nodes[3].parameters.headerParameters.parameters[0].value = 'abc'; }],
  'D360 name/value no texto': ['segredos', (f) => { f.nodes[2].parameters.jsCode = '{"name":"D360-API-KEY","value":"abc"}'; }],
  'D360 escapado em jsCode': ['segredos', (f) => { f.nodes[2].parameters.jsCode = 'const h = { "D360-API-KEY": "abc" };'; }],
  'query com ; extra': ['postgres', (f) => { banco(f).parameters.query = 'select public.atend_x($1); truncate t'; }],
  'query com {{ sem aspas': ['postgres', (f) => { banco(f).parameters.query = 'select public.atend_x({{ $json.a }})'; }],
  'query com insert': ['postgres', (f) => { banco(f).parameters.query = 'select public.atend_x($1) from (insert into t values (1)) z'; }],
  'duas chamadas atend': ['postgres', (f) => { banco(f).parameters.query = 'select public.atend_a(public.atend_b($1))'; }],
  'credencial fora da lista': ['credenciais', (f) => { f.nodes[3].credentials.httpHeaderAuth.name = 'Outra | Chave'; }],
  'postgres sem credencial': ['credenciais', (f) => { delete banco(f).credentials; }],
  'webhook sem headerAuth': ['webhookComAuth', (f) => { f.nodes[0].parameters.authentication = 'none'; }],
  'formTrigger sem auth': ['formComAuth', (f) => { f.nodes[1].parameters.authentication = 'none'; }],
  'marcador restante': ['codeSemMarcador', (f) => { f.nodes[2].parameters.jsCode = '{{lib:x}}'; }],
  'vitall': ['semVitallmente', (f) => { f.nodes[2].parameters.jsCode = '// copiado da Vitallmente'; }],
  'telefone fixo 13': ['semTelefone', (f) => { f.nodes[2].parameters.jsCode = "const t='5511987654321';"; }],
  'telefone celular 11': ['semTelefone', (f) => { f.nodes[2].parameters.jsCode = "const t='11987654321';"; }],
  'telefone +55': ['semTelefone', (f) => { f.nodes[2].parameters.jsCode = "const t='+55 11 98765-4321';"; }],
  'tipo supabase': ['tiposProibidos', (f) => { f.nodes.push({ name: 'S', type: 'n8n-nodes-base.supabase', parameters: {} }); }],
  'tipo vectorStore': ['tiposProibidos', (f) => { f.nodes.push({ name: 'V', type: '@n8n/n8n-nodes-langchain.vectorStoreSupabase', parameters: {} }); }],
  'tipo postgresTool': ['tiposProibidos', (f) => { f.nodes.push({ name: 'P', type: '@n8n/n8n-nodes-langchain.postgresTool', parameters: {} }); }],
  'tipo executeCommand': ['tiposProibidos', (f) => { f.nodes.push({ name: 'E', type: 'n8n-nodes-base.executeCommand', parameters: {} }); }],
  'tipo mySql': ['tiposProibidos', (f) => { f.nodes.push({ name: 'M', type: 'n8n-nodes-base.mySql', parameters: {} }); }],
  'errorWorkflow preenchido': ['settings', (f) => { f.settings.errorWorkflow = 'abc123'; }],
  'active true': ['inativoSemPin', (f) => { f.active = true; }],
};

test('fixture boa passa em todas as regras', () => assert.deepEqual(aplicar(boa(), 'boa.json'), []));

for (const [nome, [regra, quebrar]] of Object.entries(ruins)) {
  test(`fixture ruim "${nome}" falha na regra ${regra}`, () => {
    const f = boa();
    quebrar(f);
    const problemas = regras[regra](f, 'ruim.json');
    assert.ok(problemas.length > 0, `regra ${regra} não pegou`);
    assert.match(problemas[0], /ruim\.json/);
  });
}

test('03-print.json exige saveDataErrorExecution none', () => {
  assert.ok(regras.settings(boa(), '03-print.json').length > 0);
});

test('R8: dois {{lib:}} no mesmo Code falham; um passa', () => {
  const f = boa();
  f.nodes[2].parameters.jsCode = '{{lib:a}}\n{{lib:b}}';
  const p = umaLibPorCode(f, 'ruim.json');
  assert.ok(p.length > 0);
  assert.match(p[0], /ruim\.json/);
  f.nodes[2].parameters.jsCode = '{{lib:a}}\nreturn [];';
  assert.deepEqual(umaLibPorCode(f, 'ok.json'), []);
});

// Exceção registrada (Tarefa 7): o webhook do 04 Saída é assinado pelo banco (HMAC), não usa headerAuth.
test('webhook sem auth só passa em 04-saida.json e só se o próximo nó chama atend_aviso_ok', () => {
  const f = boa();
  f.nodes[0].parameters.authentication = 'none';
  f.nodes.push({ name: 'Conferir', type: 'n8n-nodes-base.postgres',
    parameters: { operation: 'executeQuery', query: 'select public.atend_aviso_ok($1,$2,$3)', options: { queryReplacement: '={{ [1, 2, 3] }}' } },
    credentials: { postgres: { name: 'Espontone | Banco (n8n_atend)' } } });
  f.connections = { Entrada: { main: [[{ node: 'Conferir', type: 'main', index: 0 }]] } };
  assert.deepEqual(regras.webhookComAuth(f, '04-saida.json'), []);
  assert.ok(regras.webhookComAuth(f, '01-entrada.json').length > 0, 'outro arquivo não tem a exceção');
  f.nodes.find((n) => n.name === 'Conferir').parameters.query = 'select public.atend_saida_pegar($1)';
  assert.ok(regras.webhookComAuth(f, '04-saida.json').length > 0, 'próximo nó não confere a assinatura');
  f.nodes.find((n) => n.name === 'Conferir').parameters.query = 'select public.atend_aviso_ok($1,$2,$3)';
  f.connections.Entrada.main[0].push({ node: 'Codigo', type: 'main', index: 0 });
  assert.ok(regras.webhookComAuth(f, '04-saida.json').length > 0, 'webhook também alimenta outro nó sem conferir');
  f.connections = {};
  assert.ok(regras.webhookComAuth(f, '04-saida.json').length > 0, 'webhook sem nenhum nó depois');
});

test('codeSemMarcador também pega {{json: restante', () => {
  const f = boa();
  f.nodes[2].parameters.jsCode = 'const t = {{json:templates}};';
  assert.ok(regras.codeSemMarcador(f, 'ruim.json').length > 0);
});
