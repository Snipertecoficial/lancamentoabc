// Fontes dos formatos (documentação oficial, lida em 2026-12-12). Fixtures em test/fixtures/, números trocados por fictícios/da doc.
// Webhook de mensagens (texto, áudio, imagem, botão de template, interactive.button_reply, figurinha, não suportada, status, referral/ctwa_clid):
//   https://developers.facebook.com/documentation/business-messaging/whatsapp/webhooks/reference/messages/{text,audio,image,button,interactive,sticker,unsupported,status}.md
// Reação e localização: a Meta publica só o esqueleto dos campos (reference/messages/{reaction,location}.md); as fixtures foram montadas a partir dele.
// BSUID (mensagem sem "from", só from_user_id): reference/messages/text.md (2º exemplo).
// 360dialog entrega o mesmo envelope entry[].changes[].value (field "messages"): https://docs.360dialog.com/docs/llms-full.txt (Sandbox > Inbound Message Event / Message Status Event).
// Envio: template com quick_reply (components[].type "button", sub_type "quick_reply", index, parameters[{type:"payload"}]) = exemplo da 360dialog (mesmo arquivo);
//   botões interativos: https://developers.facebook.com/documentation/business-messaging/whatsapp/messages/interactive-reply-buttons-messages.md
//   digitando/lida: https://developers.facebook.com/documentation/business-messaging/whatsapp/typing-indicators.md
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';

const require = createRequire(import.meta.url);
const w = require('../lib/whatsapp.js');
const fx = (n) => JSON.parse(readFileSync(new URL(`./fixtures/${n}.json`, import.meta.url), 'utf8'));

test('texto com Código do site vira codigo_site minúsculo', () => {
  const [m] = w.normalizar(fx('texto-codigo'));
  assert.equal(m.tipo, 'texto');
  assert.equal(m.telefone_e164, '+16505551234');
  assert.match(m.wa_message_id, /^wamid\./);
  assert.equal(m.codigo_site, 'a1b2c3');
  assert.match(m.texto, /Oi, quero saber mais/);
});

test('codigo_site: sem acento, sem caixa; ignora quando não é 6 hex', () => {
  const corpo = (t) => { const c = fx('texto-codigo'); c.entry[0].changes[0].value.messages[0].text.body = t; return c; };
  assert.equal(w.normalizar(corpo('codigo do site: ff00aa'))[0].codigo_site, 'ff00aa');
  assert.equal(w.normalizar(corpo('CÓDIGO DO SITE:   0F1E2D'))[0].codigo_site, '0f1e2d');
  assert.equal(w.normalizar(corpo('Código do site: A1B2C'))[0].codigo_site, undefined);
  assert.equal(w.normalizar(corpo('Código do site: A1B2C3D4'))[0].codigo_site, undefined);
  assert.equal(w.normalizar(corpo('oi'))[0].codigo_site, undefined);
  assert.equal(w.normalizar(corpo('Código  do   site : 0a0b0c'))[0].codigo_site, '0a0b0c');
});

test('texto vindo de anúncio guarda referral.ctwa_clid sem alterar', () => {
  const [m] = w.normalizar(fx('texto-anuncio'));
  assert.equal(m.tipo, 'texto');
  assert.match(m.ctwa_clid, /^Aff-n8ZTODiE79d22KtAwQKj9e_/);
  assert.equal(w.normalizar(fx('texto-codigo'))[0].ctwa_clid, undefined);
});

test('áudio traz midia_id e mime', () => {
  const [m] = w.normalizar(fx('audio'));
  assert.equal(m.tipo, 'audio');
  assert.equal(m.midia_id, '1908647269898587');
  assert.equal(m.mime, 'audio/ogg; codecs=opus');
});

test('imagem traz midia_id, mime e a legenda como texto', () => {
  const [m] = w.normalizar(fx('imagem'));
  assert.equal(m.tipo, 'imagem');
  assert.equal(m.midia_id, '1003383421387256');
  assert.equal(m.mime, 'image/jpeg');
  assert.equal(m.texto, 'Taj Mahal');
});

test('botão de template: payload e texto do botão', () => {
  const [m] = w.normalizar(fx('botao-template'));
  assert.equal(m.tipo, 'botao');
  assert.equal(m.botao_payload, 'aceitar:3f2b8c1e-5a4d-4e7f-9b1a-0c2d3e4f5a6b');
  assert.equal(m.texto, 'Aceitar');
});

test('interactive.button_reply: id vira botao_payload, título vira texto', () => {
  const [m] = w.normalizar(fx('interativo-button-reply'));
  assert.equal(m.tipo, 'botao');
  assert.equal(m.botao_payload, 'cancel-button');
  assert.equal(m.texto, 'Cancel');
});

test('status de entrega vira tipo status', () => {
  const r = w.normalizar(fx('status-entregue'));
  assert.equal(r.length, 1);
  assert.equal(r[0].tipo, 'status');
  assert.match(r[0].wa_message_id, /^wamid\./);
});

test('tipos inesperados viram "outro" sem quebrar (figurinha, reação, localização, não suportada)', () => {
  for (const n of ['figurinha', 'reacao', 'localizacao', 'nao-suportada']) {
    const r = w.normalizar(fx(n));
    assert.equal(r.length, 1, n);
    assert.equal(r[0].tipo, 'outro', n);
    assert.equal(r[0].telefone_e164, '+16505551234', n);
  }
});

test('webhook com 2 mensagens devolve 2 itens, cada um com seu telefone', () => {
  const r = w.normalizar(fx('duas-mensagens'));
  assert.deepEqual(r.map((m) => m.telefone_e164), ['+16505551234', '+16505555678']);
  assert.deepEqual(r.map((m) => m.texto), ['Primeira', 'Segunda']);
});

test('BSUID sem "from": telefone_e164 nulo, mensagem preservada', () => {
  const [m] = w.normalizar(fx('bsuid-sem-telefone'));
  assert.equal(m.telefone_e164, null);
  assert.equal(m.tipo, 'texto');
});

test('entradas vazias ou malformadas devolvem lista vazia', () => {
  for (const c of [null, undefined, {}, { entry: [] }, { entry: [{}] }, { entry: [{ changes: [{ value: {} }] }] }, 'x',
    { entry: [{ changes: [{ value: { messages: [null] } }] }] },
    { entry: [{ changes: [{ value: { statuses: [null] } }] }] }]) {
    assert.deepEqual(w.normalizar(c), []);
  }
});

test('corpoTexto: sem "+" no to', () => {
  assert.deepEqual(w.corpoTexto('+5511999990001', 'Oi'), {
    messaging_product: 'whatsapp', recipient_type: 'individual', to: '5511999990001', type: 'text', text: { body: 'Oi' },
  });
});

test('corpoTemplate com parâmetros e botões quick reply', () => {
  const c = w.corpoTemplate('+5511999990001', 'convite_lead', 'pt_BR', ['Ana', 'Casa 3 dorm'], ['aceitar:u1', 'recusar:u1']);
  assert.equal(c.messaging_product, 'whatsapp');
  assert.equal(c.to, '5511999990001');
  assert.equal(c.type, 'template');
  assert.deepEqual(c.template.name, 'convite_lead');
  assert.deepEqual(c.template.language, { code: 'pt_BR' });
  assert.deepEqual(c.template.components, [
    { type: 'body', parameters: [{ type: 'text', text: 'Ana' }, { type: 'text', text: 'Casa 3 dorm' }] },
    { type: 'button', sub_type: 'quick_reply', index: '0', parameters: [{ type: 'payload', payload: 'aceitar:u1' }] },
    { type: 'button', sub_type: 'quick_reply', index: '1', parameters: [{ type: 'payload', payload: 'recusar:u1' }] },
  ]);
});

test('corpoTemplate sem parâmetros nem botões não leva components', () => {
  const c = w.corpoTemplate('5511999990001', 'ola', 'pt_BR', []);
  assert.equal(c.template.components, undefined);
});

test('corpoBotoes: interactive reply buttons', () => {
  const c = w.corpoBotoes('+5511999990001', 'Quer?', [{ id: 'sim', titulo: 'Sim' }, { id: 'nao', titulo: 'Não' }]);
  assert.deepEqual(c, {
    messaging_product: 'whatsapp', recipient_type: 'individual', to: '5511999990001', type: 'interactive',
    interactive: { type: 'button', body: { text: 'Quer?' }, action: { buttons: [
      { type: 'reply', reply: { id: 'sim', title: 'Sim' } },
      { type: 'reply', reply: { id: 'nao', title: 'Não' } },
    ] } },
  });
});

test('corpoDigitando: marca como lida com indicador de digitação', () => {
  assert.deepEqual(w.corpoDigitando('wamid.X'), {
    messaging_product: 'whatsapp', status: 'read', message_id: 'wamid.X', typing_indicator: { type: 'text' },
  });
});

test('nome do perfil do contato vai na mensagem (limpo e curto)', () => {
  const [m] = w.normalizar(fx('texto-anuncio'));
  assert.equal(m.nome_perfil, 'Sheena Nelson');
  const corpo = { entry: [{ changes: [{ value: {
    contacts: [{ wa_id: '5511999990000', profile: { name: '  Ana\n\tPaula  ' + 'x'.repeat(100) } }],
    messages: [{ id: 'wamid.A', from: '5511999990000', type: 'text', text: { body: 'oi' } }],
  } }] }] };
  const [a] = w.normalizar(corpo);
  assert.equal(a.nome_perfil.startsWith('Ana Paula x'), true);
  assert.equal(a.nome_perfil.length, 80);
  const semContato = w.normalizar({ entry: [{ changes: [{ value: { messages: [{ id: 'wamid.B', from: '1', type: 'text', text: { body: 'oi' } }] } }] }] });
  assert.equal(semContato[0].nome_perfil, undefined);
});

test('status leva o estado e o motivo da falha', () => {
  const [s] = w.normalizar(fx('status-entregue'));
  assert.equal(s.status, 'sent');
  assert.equal(s.erro, undefined);
  const [f] = w.normalizar({ entry: [{ changes: [{ value: { statuses: [{
    id: 'wamid.F', status: 'failed', recipient_id: '5511999990000',
    errors: [{ code: 131026, title: 'Message undeliverable', message: 'Message undeliverable' }],
  }] } }] }] });
  assert.deepEqual([f.tipo, f.status, f.erro], ['status', 'failed', '131026 Message undeliverable']);
});
