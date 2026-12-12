// Fluxo 05 Base de conhecimento: conferência do formulário, corte do texto em trechos e montagem do que vai ao banco.
const LIMITE_TEXTO = 60000; // caracteres do texto colado: acima disso o documento tem de ser dividido (cabe numa chamada de embeddings)
const TRECHO_MAX = 2000; // alvo de cada trecho (≈500 tokens); com o teto de 2400 de folga
const UNIDADE_MAX = 900; // parágrafo maior que isso é quebrado: sobreposição (900) + 1 unidade (900) cabe sempre em TRECHO_MAX
const DIMENSAO = 1536;
const MSG_PRECO = 'A base não aceita preço nem telefone.';
const MSG_EMAIL = 'A base não aceita e-mail.';
const MSG_NOME = 'A base não aceita o nome do empreendimento que a IA não pode citar.';
const MSG_FALHA = 'Não consegui processar o documento agora. Tente de novo em instantes.';
// Mesma máscara do banco (atend_mascarar): 8+ dígitos com espaço, ponto, parêntese ou hífen entre eles, e e-mail.
const RE_TELEFONE = /\+?\(?[0-9]([\s.()-]*[0-9]){7,}/;
const RE_EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/;
// Preço sem "R$": milhar com ponto ou espaço (450.000, 380 000; medida como 1.200 m² não conta), milhão/mil/mi, entrada/parcela/sinal com número.
// Cópia nas libs guarda, trechos e interesse (um nó Code só recebe uma lib); os testes de cada uma cobrem os mesmos casos.
const RE_PRECO = [
  /R\$|\breais\b/i,
  /\b\d{1,3}(?:\.\d{3})+(?!\d)(?!\s*(?:m²|m2|metros))/i,
  /\b\d{1,3}(?: \d{3})+(?!\d)(?!\s*(?:m²|m2|metros))/i,
  /milh(?:ão|ao|ões|oes)(?![a-zà-ú])/i,
  /\d\s*(?:mil|k|mi)\b(?!\s*(?:m²|m2|metros|unidades|pessoas|habitantes))/i,
  /%\s*de\s+entrada|\bentrada(?:\s+(?:é\s+)?(?:de|a partir de|mínima de|minima de)|\s*:)\s*\d|\d\s*%\s*(?:de\s+)?(?:entrada|sinal|desconto|parcela)/i,
  /\bparcelas?(?:\s+(?:mensais\s+)?(?:de|a partir de)|\s*:)\s*\d|\b\d+\s*parcelas?\b|\bsinal(?:\s+de|\s*:)\s*\d/i,
];
const temPreco = (t) => RE_PRECO.some((re) => re.test(t));
const RE_NOME = /landscape/i;
const CAMPOS_TEXTO = ['titulo', 'fonte', 'responsavel', 'usar_quando', 'nao_usar_para', 'texto'];

function texto(v) {
  return typeof v === 'string' ? v.trim() : '';
}

// Quebra um parágrafo grande em pedaços de até UNIDADE_MAX, preferindo fim de frase e depois espaço.
function partir(p) {
  if (p.length <= UNIDADE_MAX) return [p];
  const pedacos = [];
  let resto = p;
  while (resto.length > UNIDADE_MAX) {
    const janela = resto.slice(0, UNIDADE_MAX);
    let corte = Math.max(janela.lastIndexOf('. '), janela.lastIndexOf('! '), janela.lastIndexOf('? '));
    corte = corte > UNIDADE_MAX / 3 ? corte + 1 : janela.lastIndexOf(' ');
    if (corte <= 0) corte = UNIDADE_MAX;
    pedacos.push(resto.slice(0, corte).trim());
    resto = resto.slice(corte).trim();
  }
  if (resto) pedacos.push(resto);
  return pedacos.filter(Boolean);
}

// Trechos de até ~2000 caracteres, quebrando em parágrafo, com 1 parágrafo de sobreposição entre vizinhos. tokens = ceil(chars/4).
function cortar(t) {
  if (typeof t !== 'string') return [];
  const unidades = t.replace(/\r\n?/g, '\n').split(/\n[ \t]*\n/).map((p) => p.trim()).filter(Boolean).flatMap(partir);
  const trechos = [];
  let i = 0;
  let sobra = null;
  while (i < unidades.length) {
    const atual = sobra === null ? [] : [sobra];
    let tamanho = atual.length ? atual[0].length : 0;
    const antes = i;
    while (i < unidades.length && (atual.length === 0 || tamanho + 2 + unidades[i].length <= TRECHO_MAX)) {
      tamanho += (atual.length ? 2 : 0) + unidades[i].length;
      atual.push(unidades[i]);
      i++;
    }
    if (i === antes) break; // impossível com UNIDADE_MAX, mas nunca trava
    const conteudo = atual.join('\n\n');
    trechos.push({ ordem: trechos.length, conteudo, tokens: Math.ceil(conteudo.length / 4) });
    sobra = atual[atual.length - 1];
  }
  return trechos;
}

function dataValida(s) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const d = new Date(`${s}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === s;
}

// campos: {titulo, fonte, responsavel, valido_ate, usar_quando, nao_usar_para, texto}; hoje: 'AAAA-MM-DD' (de São Paulo).
// Roda antes de qualquer chamada externa. Devolve {ok:true, doc, texto} ou {ok:false, mensagem}.
function conferir(campos, hoje) {
  const c = campos && typeof campos === 'object' ? campos : {};
  const v = {};
  for (const k of [...CAMPOS_TEXTO, 'valido_ate']) v[k] = texto(c[k]);
  for (const k of CAMPOS_TEXTO) {
    if (temPreco(v[k]) || RE_TELEFONE.test(v[k])) return { ok: false, mensagem: MSG_PRECO };
  }
  for (const k of CAMPOS_TEXTO) {
    if (RE_EMAIL.test(v[k])) return { ok: false, mensagem: MSG_EMAIL };
  }
  for (const k of CAMPOS_TEXTO) {
    if (RE_NOME.test(v[k])) return { ok: false, mensagem: MSG_NOME };
  }
  if (!v.titulo || !v.fonte || !v.responsavel || !v.valido_ate || !v.texto) {
    return { ok: false, mensagem: 'Preencha título, fonte, responsável, válido até e o texto.' };
  }
  if (!dataValida(v.valido_ate) || v.valido_ate < hoje) {
    return { ok: false, mensagem: 'Informe uma data de validade de hoje em diante (dia, mês e ano completos).' };
  }
  if (v.texto.length > LIMITE_TEXTO) {
    return { ok: false, mensagem: `O texto passou de 60.000 caracteres. Divida o documento em partes menores, com um título para cada parte, e envie uma de cada vez.` };
  }
  return {
    ok: true,
    doc: { titulo: v.titulo, fonte: v.fonte, responsavel: v.responsavel, valido_ate: v.valido_ate, usar_quando: v.usar_quando || null, nao_usar_para: v.nao_usar_para || null },
    texto: v.texto,
  };
}

function embeddingValido(e) {
  return Array.isArray(e) && e.length === DIMENSAO && e.every((x) => typeof x === 'number' && Number.isFinite(x));
}

// resposta: corpo da OpenAI (/v1/embeddings). Exige exatamente um embedding de 1536 números por trecho, na ordem; senão nada é salvo.
function montarSalvamento(doc, trechos, resposta) {
  const falha = { ok: false, mensagem: MSG_FALHA };
  const lista = resposta && typeof resposta === 'object' ? resposta.data : null;
  if (!Array.isArray(trechos) || trechos.length === 0 || !Array.isArray(lista) || lista.length !== trechos.length) return falha;
  if (!lista.every((x) => x && typeof x === 'object')) return falha;
  let ordenada = lista;
  if (lista.every((x) => Number.isInteger(x.index))) {
    ordenada = [...lista].sort((a, b) => a.index - b.index);
    if (!ordenada.every((x, i) => x.index === i)) return falha;
  }
  if (!ordenada.every((x) => embeddingValido(x.embedding))) return falha;
  return {
    ok: true,
    p_doc: doc,
    p_trechos: trechos.map((t, i) => ({ ordem: t.ordem, conteudo: t.conteudo, embedding: ordenada[i].embedding, tokens: t.tokens })),
  };
}

module.exports = { cortar, conferir, montarSalvamento, LIMITE_TEXTO };
