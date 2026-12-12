// lib/conversa.js: pergunta, montarMensagens, partir, respostaEnviada (Review Focus 4) e registrosDaResposta.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { pergunta, ehPergunta, montarMensagens, partir, respostaEnviada, registrosDaResposta } = require('../lib/conversa.js');

const ctx = (mensagens, extra = {}) => ({
  mensagens, interesse: {}, resumo_ia: null, status: 'em_conversa', pediu_humano: false,
  agora_local: '12/12/2026 14:30', em_horario: true, proxima_abertura: '13/12/2026 09:00', ...extra,
});
const PROMPT = '## Objetivo\nteste';
const trechos2 = [
  { trecho_id: 11, titulo: 'Lazer', conteudo: 'conteudo um', nota: 0.41, valido_ate: '2027-03-31' },
  { trecho_id: 12, titulo: 'Plantão', conteudo: 'conteudo dois', nota: 0.38, valido_ate: '2027-01-05' },
];

// ---- pergunta
test('pergunta: junta as mensagens do lead depois da última da IA', () => {
  const c = ctx([
    { autor: 'lead', tipo: 'texto', texto: 'antiga' },
    { autor: 'ia', tipo: 'texto', texto: 'resposta' },
    { autor: 'lead', tipo: 'texto', texto: 'tem piscina' },
    { autor: 'corretor', tipo: 'texto', texto: 'nao entra' },
    { autor: 'lead', tipo: 'texto', texto: 'e academia?' },
  ]);
  assert.equal(pergunta(c), 'tem piscina\ne academia?');
});

test('pergunta: sem IA no histórico usa todas do lead; vazia com figurinha/imagem sem texto', () => {
  assert.equal(pergunta(ctx([{ autor: 'lead', tipo: 'texto', texto: ' oi ' }])), 'oi');
  assert.equal(pergunta(ctx([{ autor: 'ia', tipo: 'texto', texto: 'x' }, { autor: 'lead', tipo: 'outro', texto: null }])), '');
  assert.equal(pergunta(ctx([])), '');
  assert.equal(pergunta(null), '');
});

test('pergunta: no máximo 1000 caracteres (fica o fim, o mais recente)', () => {
  const p = pergunta(ctx([{ autor: 'lead', texto: 'a'.repeat(900) }, { autor: 'lead', texto: 'b'.repeat(300) }]));
  assert.equal(p.length, 1000);
  assert.ok(p.endsWith('b'.repeat(300)));
});

test('ehPergunta: ? ou palavra interrogativa no início', () => {
  for (const t of ['tem piscina', 'Qual o endereço', 'como funciona a garagem', 'é perto do metrô?', 'Onde fica', 'quantos dormitórios'])
    assert.equal(ehPergunta(t), true, t);
  for (const t of ['obrigado', 'quero 3 dormitórios', 'ok, valeu', ''])
    assert.equal(ehPergunta(t), false, t);
});

// ---- montarMensagens
test('montarMensagens com 2 trechos: [1] e [2] com validade dd/mm/aaaa', () => {
  const m = montarMensagens(PROMPT, ctx([{ autor: 'lead', texto: 'oi' }]), trechos2);
  assert.equal(m[0].role, 'system');
  assert.ok(m[0].content.startsWith(PROMPT));
  assert.match(m[0].content, /Base \(use só isto para falar do empreendimento\)/);
  assert.match(m[0].content, /\[1\] Lazer — conteudo um \(válido até 31\/03\/2027\)/);
  assert.match(m[0].content, /\[2\] Plantão — conteudo dois \(válido até 05\/01\/2027\)/);
  assert.doesNotMatch(m[0].content, /nenhum trecho encontrado/);
});

test('montarMensagens sem trechos: "Base: nenhum trecho encontrado."', () => {
  const m = montarMensagens(PROMPT, ctx([{ autor: 'lead', texto: 'oi' }]), []);
  assert.match(m[0].content, /Base: nenhum trecho encontrado\./);
  assert.doesNotMatch(m[0].content, /\[1\]/);
});

test('montarMensagens: histórico lead→user, ia→assistant; corretor/gestor/sistema e vazias fora', () => {
  const m = montarMensagens(PROMPT, ctx([
    { autor: 'lead', texto: 'oi' },
    { autor: 'ia', texto: 'olá' },
    { autor: 'corretor', texto: 'sou o corretor' },
    { autor: 'gestor', texto: 'nota do gestor' },
    { autor: 'sistema', texto: 'aviso' },
    { autor: 'lead', tipo: 'imagem', texto: null },
    { autor: 'lead', texto: 'tem piscina?' },
  ]), []);
  assert.deepEqual(m.slice(1), [
    { role: 'user', content: 'oi' },
    { role: 'assistant', content: 'olá' },
    { role: 'user', content: 'tem piscina?' },
  ]);
  assert.ok(!JSON.stringify(m).includes('sou o corretor'));
});

test('montarMensagens: primeiro contato só sem mensagem da IA no histórico', () => {
  const sem = montarMensagens(PROMPT, ctx([{ autor: 'lead', texto: 'oi' }]), []);
  assert.ok(sem[0].content.includes('<primeiro_contato>sim</primeiro_contato>'));
  const com = montarMensagens(PROMPT, ctx([{ autor: 'lead', texto: 'oi' }, { autor: 'ia', texto: 'olá' }, { autor: 'lead', texto: 'e aí' }]), []);
  assert.ok(!com[0].content.includes('<primeiro_contato>sim</primeiro_contato>'));
});

test('montarMensagens: agora_local, em_horario, status e corretor vão no system', () => {
  const m = montarMensagens(PROMPT, ctx([{ autor: 'lead', texto: 'oi' }],
    { em_horario: false, status: 'aceito', corretor_primeiro_nome: 'Rui', lead_primeiro_nome: 'Ana' }), []);
  const s = m[0].content;
  assert.match(s, /agora_local: 12\/12\/2026 14:30/);
  assert.match(s, /em_horario: não/);
  assert.match(s, /proxima_abertura: 13\/12\/2026 09:00/);
  assert.match(s, /status: aceito/);
  assert.match(s, /corretor_primeiro_nome: Rui/);
  assert.match(s, /lead_primeiro_nome: Ana/);
  assert.match(s, /lacuna_registrada: não/);
});

test('montarMensagens: lacuna_registrada sim só quando o contexto diz que a lacuna foi registrada', () => {
  const m = montarMensagens(PROMPT, ctx([{ autor: 'lead', texto: 'aceita pet?' }], { lacuna_registrada: true }), []);
  assert.match(m[0].content, /lacuna_registrada: sim/);
});

// ---- partir
test('partir: 4 parágrafos viram 3 partes, nenhuma passa de 600', () => {
  const p = partir('Primeiro parágrafo curto.\n\nSegundo parágrafo.\n\nTerceiro aqui.\n\nQuarto e último.');
  assert.equal(p.length, 3);
  for (const x of p) assert.ok(x.length <= 600);
  assert.equal(p.join(' ').replace(/\s+/g, ' '), 'Primeiro parágrafo curto. Segundo parágrafo. Terceiro aqui. Quarto e último.');
});

test('partir: parágrafo longo é cortado por frase, até 3 partes de 600', () => {
  const frase = 'Esta é uma frase de teste com algumas palavras. ';
  const p = partir(frase.repeat(30).trim());
  assert.ok(p.length >= 2 && p.length <= 3);
  for (const x of p) assert.ok(x.length <= 600, String(x.length));
});

test('partir: 1 parágrafo fica 1 parte; vazio vira lista vazia', () => {
  assert.deepEqual(partir('Olá! Tudo bem?'), ['Olá! Tudo bem?']);
  assert.deepEqual(partir('  \n\n '), []);
});

// ---- respostaEnviada (Review Focus 4)
test('respostaEnviada: true só se toda parte tem messages[0].id', () => {
  assert.equal(respostaEnviada([{ messages: [{ id: 'wamid.1' }] }, { error: {} }]), false);
  assert.equal(respostaEnviada([{ messages: [{ id: 'wamid.1' }] }, { messages: [{ id: 'wamid.2' }] }]), true);
  assert.equal(respostaEnviada([]), false);
  assert.equal(respostaEnviada(null), false);
  assert.equal(respostaEnviada([{ messages: [{ id: '' }] }]), false);
  assert.equal(respostaEnviada([{ messages: [] }]), false);
});

// ---- registrosDaResposta
test('registrosDaResposta: uma linha por parte, wa_message_id real, token em todas, fontes só na última', () => {
  const r = registrosDaResposta({ atendimento_id: 'at-1', token: 7, partes: ['a', 'b'], wa_ids: ['wamid.a', 'wamid.b'], trechos: trechos2 });
  assert.deepEqual(r, [
    { atendimento_id: 'at-1', direcao: 'saida', autor: 'ia', tipo: 'texto', texto: 'a', wa_message_id: 'wamid.a', token: 7 },
    { atendimento_id: 'at-1', direcao: 'saida', autor: 'ia', tipo: 'texto', texto: 'b', wa_message_id: 'wamid.b', token: 7, fontes: [11, 12] },
  ]);
});

test('registrosDaResposta: sem trechos, fontes vazia; ids faltando não geram registro', () => {
  const r = registrosDaResposta({ atendimento_id: 'at-1', token: 1, partes: ['a'], wa_ids: ['wamid.a'], trechos: [] });
  assert.deepEqual(r[0].fontes, []);
  assert.deepEqual(registrosDaResposta({ atendimento_id: 'at-1', token: 1, partes: ['a', 'b'], wa_ids: ['wamid.a'], trechos: [] }), []);
});
