import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { mensagensResposta, prazoComprovacao, informacoesColetadas } = require('../lib/entrega.js');

const entrega = (extra = {}) => ({
  nome: 'Ana Souza', telefone_e164: '+5511987650000', link_wa: 'https://wa.me/5511987650000',
  resumo: 'Procura apartamento para morar com a família.', interesse: { objetivo: 'moradia', dormitorios: 2 },
  origem: 'form', campanha: 'lancamento-dez', empreendimento: null, contato_anterior: false, prazo_comprovacao_s: 60,
  ...extra,
});

test('aceite: duas mensagens, dados completos e depois o pedido de print do escopo', () => {
  const [dados, print] = mensagensResposta({ resultado: 'aceito', entrega: entrega() });
  assert.match(dados, /^Lead aceito\./);
  for (const trecho of ['Nome: Ana Souza', 'Telefone: +5511987650000', 'Link: https://wa.me/5511987650000',
    'Origem: formulário do site', 'Campanha: lancamento-dez', 'Informações coletadas: Moradia, 2 dormitórios',
    'Resumo da conversa: Procura apartamento para morar com a família.']) {
    assert.ok(dados.includes(trecho), trecho);
  }
  assert.ok(!dados.includes('Empreendimento:'), 'empreendimento nulo não aparece');
  assert.ok(!dados.includes('Atenção'), 'sem contato anterior, sem aviso');
  assert.equal(print, 'Ótimo! Agora entre em contato com o cliente.\nAssim que iniciar a conversa, envie aqui um print do WhatsApp'
    + ' que comprove o primeiro contato.\n\nPrazo: 1 minuto (60 segundos).');
});

test('aceite repetido (ja_respondido) devolve a mesma entrega', () => {
  assert.equal(mensagensResposta({ resultado: 'ja_respondido', entrega: entrega() }).length, 2);
});

test('campos ausentes: nome não informado, sem conversa, empreendimento e aviso de contato anterior', () => {
  const [dados] = mensagensResposta({ resultado: 'aceito', entrega: entrega({
    nome: null, resumo: null, interesse: null, campanha: null, empreendimento: 'Residencial Teste', contato_anterior: true, origem: 'whatsapp',
  }) });
  assert.ok(dados.includes('Nome: não informado'));
  assert.ok(dados.includes('Empreendimento: Residencial Teste'));
  assert.ok(dados.includes('Origem: WhatsApp'));
  assert.ok(!dados.includes('Campanha:'));
  assert.ok(dados.includes('Informações coletadas: ainda não informadas'));
  assert.ok(dados.includes('Resumo da conversa: o cliente ainda não conversou com a assistente'));
  assert.ok(dados.includes('Atenção: este cliente pode já ter sido contatado por outro corretor. Confira antes de abordar.'));
});

test('informações coletadas: todas as chaves do extrator, valores estranhos fora', () => {
  assert.equal(informacoesColetadas({ objetivo: 'investimento', dormitorios: 3, vagas: 1, regiao: 'ABC',
    prazo_compra: 'em 6 meses', forma_pagamento_mencionada: true }),
  'Investimento, 3 dormitórios, 1 vaga, região: ABC, prazo de compra: em 6 meses, mencionou forma de pagamento');
  assert.equal(informacoesColetadas({ vagas: 2, forma_pagamento_mencionada: false, x: { y: 1 } }), '2 vagas');
  assert.equal(informacoesColetadas([]), 'ainda não informadas');
});

test('prazo do print em linguagem do escopo', () => {
  assert.equal(prazoComprovacao(60), '1 minuto (60 segundos)');
  assert.equal(prazoComprovacao(120), '2 minutos (120 segundos)');
  assert.equal(prazoComprovacao(90), '90 segundos');
  assert.equal(prazoComprovacao(null), '1 minuto (60 segundos)', 'sem prazo: padrão de 60 s');
});

test('recusa, prazo vencido e nao_e_seu', () => {
  assert.deepEqual(mensagensResposta({ resultado: 'recusado' }), ['Tudo certo, o lead seguiu para o próximo corretor.']);
  assert.deepEqual(mensagensResposta({ resultado: 'expirou' }), ['O prazo para aceitar passou e o lead seguiu para o próximo corretor.']);
  assert.deepEqual(mensagensResposta({ resultado: 'nao_e_seu' }), []);
  assert.deepEqual(mensagensResposta(null), []);
  assert.deepEqual(mensagensResposta({ resultado: 'aceito' }), [], 'aceite sem entrega não responde');
});
