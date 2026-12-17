// Fluxo 03 Print: validação do JSON da visão, sha256 dos bytes (sem require: roda no Code do n8n) e textos de resposta ao corretor.
const MAX_TEXTO = 80;
const CAMPOS_BOOL = ['e_print_whatsapp', 'ultima_msg_enviada_pelo_dono', 'legivel'];
const CAMPOS_TEXTO = ['nome_visivel', 'numero_visivel', 'hora_ultima_msg'];

const TEXTOS_RESPOSTA = {
  formato: 'Mande o print como imagem (JPG ou PNG), até 5 MB.',
  falha: 'Não consegui processar o print agora. Mande de novo em instantes.',
  valido: 'Print recebido e validado. Bom atendimento!',
  duvidoso: 'Print recebido. Ele vai para a revisão do gestor e o lead continua com você.',
  invalido: 'Não consegui ver a conversa com o cliente nesse print. Mande outro, mostrando o nome ou o número dele.',
  fora_do_prazo: 'O prazo do print já tinha passado e este print não foi registrado. Se você já falou com o cliente, avise o gestor.',
  sem_pendente: 'Não encontrei nenhum print pendente para você agora.',
};

// Booleano só se for true/false de verdade; texto só se for string (cortado em 80); o resto vira null.
function validarVisao(json) {
  const j = json && typeof json === 'object' && !Array.isArray(json) ? json : {};
  const r = {};
  for (const c of CAMPOS_BOOL) r[c] = typeof j[c] === 'boolean' ? j[c] : null;
  for (const c of CAMPOS_TEXTO) r[c] = typeof j[c] === 'string' ? j[c].slice(0, MAX_TEXTO) : null;
  return r;
}

const SHA_K = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

// sha256 em hex minúsculo de um Buffer/Uint8Array (implementação própria: o Code do n8n pode não liberar require('crypto')).
function sha256Hex(bytes) {
  const n = bytes.length;
  const total = (((n + 9 + 63) >> 6) << 6);
  const buf = new Uint8Array(total);
  buf.set(bytes);
  buf[n] = 0x80;
  const dv = new DataView(buf.buffer);
  dv.setUint32(total - 8, Math.floor(n / 0x20000000));
  dv.setUint32(total - 4, (n << 3) >>> 0);
  const h = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
  const w = new Uint32Array(64);
  for (let off = 0; off < total; off += 64) {
    for (let i = 0; i < 16; i++) w[i] = dv.getUint32(off + i * 4);
    for (let i = 16; i < 64; i++) {
      const a = w[i - 15], b = w[i - 2];
      const s0 = ((a >>> 7) | (a << 25)) ^ ((a >>> 18) | (a << 14)) ^ (a >>> 3);
      const s1 = ((b >>> 17) | (b << 15)) ^ ((b >>> 19) | (b << 13)) ^ (b >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) >>> 0;
    }
    let [a, b, c, d, e, f, g, hh] = h;
    for (let i = 0; i < 64; i++) {
      const S1 = ((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7));
      const ch = (e & f) ^ (~e & g);
      const t1 = (hh + S1 + ch + SHA_K[i] + w[i]) >>> 0;
      const S0 = ((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10));
      const maj = (a & b) ^ (a & c) ^ (b & c);
      const t2 = (S0 + maj) >>> 0;
      hh = g; g = f; f = e; e = (d + t1) >>> 0; d = c; c = b; b = a; a = (t1 + t2) >>> 0;
    }
    h[0] = (h[0] + a) >>> 0; h[1] = (h[1] + b) >>> 0; h[2] = (h[2] + c) >>> 0; h[3] = (h[3] + d) >>> 0;
    h[4] = (h[4] + e) >>> 0; h[5] = (h[5] + f) >>> 0; h[6] = (h[6] + g) >>> 0; h[7] = (h[7] + hh) >>> 0;
  }
  return h.map((x) => x.toString(16).padStart(8, '0')).join('');
}

function textoResposta(chave) {
  return TEXTOS_RESPOSTA[chave] ?? TEXTOS_RESPOSTA.falha;
}

// Entrada: o json que chega ao nó de texto. `motivo` (formato/falha) vem dos nós de conferência;
// o resto vem da coluna atend_registrar_comprovacao do banco (erro do banco ou formato inesperado -> falha).
function chaveResposta(j) {
  const x = j && typeof j === 'object' ? j : {};
  if (x.motivo === 'formato' || x.motivo === 'falha') return x.motivo;
  const r = x.atend_registrar_comprovacao;
  if (r && typeof r === 'object') {
    if (r.sem_comprovacao_aberta === true) return r.motivo === 'fora_do_prazo' ? 'fora_do_prazo' : 'sem_pendente';
    if (['valido', 'duvidoso', 'invalido'].includes(r.resultado_auto)) return r.resultado_auto;
  }
  return 'falha';
}

module.exports = { validarVisao, sha256Hex, textoResposta, chaveResposta };
