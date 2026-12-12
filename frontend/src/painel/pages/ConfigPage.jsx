import React, { useId, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "../supabase";
import HorarioEditor from "../HorarioEditor";
import { erroHorario } from "../lib/horario";
import { traduzirErro } from "../lib/atend";
import { Panel, LoadError } from "./parts";
import ParaQueServe from "../ParaQueServe";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const control = `h-11 w-full rounded-lg border bg-[#061224] px-3 text-[16px] text-[#E8EEF5] md:h-9 md:text-[13px] ${focusRing}`;
const btnGhost = `inline-flex h-11 items-center justify-center rounded-lg border border-white/15 px-3 text-[14px] font-medium text-[#E8EEF5] transition-colors hover:border-[#7DB4E8] hover:text-white disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`;
const btnPrimary = `inline-flex h-11 items-center justify-center rounded-lg bg-[#7DB4E8] px-4 text-[14px] font-medium text-[#061224] transition-colors hover:bg-[#9CC6EE] disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`;
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };
const E164 = /^\+[1-9][0-9]{10,14}$/;
const MSG_WHATSAPP = "Informe o WhatsApp com + e código do país, só números. Ex.: +5511940383680.";
const MSG_SEM_JANELA = "O horário de operação precisa de pelo menos uma faixa.";

// The five numeric settings, with the limits atend_config_salvar enforces.
const CAMPOS = [
  { key: "prazo_aceite_s", label: "Prazo de aceite (segundos)", min: 10, max: 300, ajuda: "Tempo que o corretor chamado tem para aceitar o lead antes de ele passar para o próximo." },
  { key: "prazo_comprovacao_s", label: "Prazo de comprovação (segundos)", min: 30, max: 600, ajuda: "Tempo que o corretor tem, depois de aceitar, para mandar o print do primeiro contato." },
  { key: "max_ciclos", label: "Máximo de ciclos", min: 1, max: 10, ajuda: "Quantas rodadas a roleta faz antes de parar e apenas repetir o alerta aos gestores." },
  { key: "pausa_ciclo_s", label: "Pausa entre ciclos (segundos)", min: 60, max: 3600, ajuda: "Espera entre uma rodada sem aceite e a próxima. Durante a pausa o lead fica como prioritário e os gestores já foram avisados." },
  { key: "retorno_mesmo_corretor_dias", label: "Retorno ao mesmo corretor (dias)", min: 1, max: 90, ajuda: "Se o cliente voltar até esse número de dias depois da última atividade, fica com o corretor anterior (se ele estiver ativo), sem passar pela roleta." },
];

const limpaWhatsapp = (v) => v.replace(/[\s().-]/g, "");
const semFaixas = (h) => h !== null && Object.values(h).every((f) => !Array.isArray(f) || f.length === 0);
const igual = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const erroNumero = (c, v) => (/^\d{1,9}$/.test(v.trim()) && Number(v) >= c.min && Number(v) <= c.max ? "" : `Informe um número inteiro de ${c.min} a ${c.max}.`);

function ConfigForm({ inicial, onSalvo, onAviso }) {
  const uid = useId();
  // The baseline is the config as it was when the form opened: "only what changed" is relative to it, so a
  // change another manager makes to a field this form did not touch is never overwritten.
  const [base] = useState(() => ({
    numeros: Object.fromEntries(CAMPOS.map((c) => [c.key, inicial[c.key]])),
    horario: inicial.horario_operacao === undefined ? null : inicial.horario_operacao,
    gestores: Array.isArray(inicial.gestores_whatsapp) ? inicial.gestores_whatsapp : [],
  }));
  const [f, setF] = useState(() => ({
    numeros: Object.fromEntries(CAMPOS.map((c) => [c.key, base.numeros[c.key] === undefined || base.numeros[c.key] === null ? "" : String(base.numeros[c.key])])),
    horario: base.horario,
    gestores: base.gestores,
  }));
  const [tentou, setTentou] = useState(false);
  const [busy, setBusy] = useState(false);

  const gestores = f.gestores.map(limpaWhatsapp);
  const errosNumeros = Object.fromEntries(CAMPOS.map((c) => [c.key, erroNumero(c, f.numeros[c.key])]));
  const errosGestores = gestores.map((g) => (E164.test(g) ? "" : MSG_WHATSAPP));
  const erroHorarioMsg = f.horario === null ? "" : erroHorario(f.horario) ? "Corrija o horário de operação antes de salvar." : semFaixas(f.horario) ? MSG_SEM_JANELA : "";
  const invalido = CAMPOS.some((c) => errosNumeros[c.key]) || errosGestores.some(Boolean) || !!erroHorarioMsg;

  const mudancas = {};
  CAMPOS.forEach((c) => { if (!errosNumeros[c.key] && Number(f.numeros[c.key]) !== base.numeros[c.key]) mudancas[c.key] = Number(f.numeros[c.key]); });
  if (!igual(f.horario, base.horario)) mudancas.horario_operacao = f.horario;
  if (!igual(gestores, base.gestores)) mudancas.gestores_whatsapp = gestores;

  const submit = async (e) => {
    e.preventDefault();
    setTentou(true);
    if (invalido || busy) return;
    if (Object.keys(mudancas).length === 0) { onAviso({ ok: true, msg: "Nada foi alterado." }); return; }
    setBusy(true);
    onAviso(null);
    const { error } = await supabase.rpc("atend_config_salvar", { p: mudancas });
    if (error) {
      onAviso({ ok: false, msg: traduzirErro(error) });
      setBusy(false);
      return;
    }
    await onSalvo(mudancas);
    onAviso({ ok: true, msg: "Configuração salva." });
  };

  const setNumero = (key) => (e) => setF((p) => ({ ...p, numeros: { ...p.numeros, [key]: e.target.value } }));
  const setGestor = (i, v) => setF((p) => ({ ...p, gestores: p.gestores.map((g, j) => (j === i ? v : g)) }));

  return (
    <form onSubmit={submit} noValidate className="space-y-6 px-4 py-4 lg:px-5">
      <div className="space-y-4">
        {CAMPOS.map((c) => {
          const id = `${uid}-${c.key}`;
          const erro = tentou ? errosNumeros[c.key] : "";
          return (
            <div key={c.key}>
              <label htmlFor={id} className="text-[13px] text-[#B8BEC5]">{c.label}</label>
              <input
                id={id} type="number" inputMode="numeric" step={1} min={c.min} max={c.max}
                value={f.numeros[c.key]} onChange={setNumero(c.key)}
                aria-invalid={erro ? "true" : "false"} aria-describedby={erro ? `${id}-ajuda ${id}-erro` : `${id}-ajuda`}
                className={`mt-1 max-w-xs ${control} ${erro ? "border-[#F0A8A8]" : "border-white/10"}`}
              />
              <p id={`${id}-ajuda`} className="mt-1 text-[12px] text-[#8E8E8E]">{`${c.ajuda} (${c.min} a ${c.max})`}</p>
              {erro && <p id={`${id}-erro`} className="mt-1 text-[13px] text-[#F0A8A8]">{erro}</p>}
            </div>
          );
        })}
      </div>

      <div>
        <p className="text-[13px] text-[#B8BEC5]">Horário de operação</p>
        <p className="text-[12px] text-[#8E8E8E]">Quando a roleta distribui leads. Fora desse horário o lead espera a próxima abertura.</p>
        <div className="mt-2">
          <HorarioEditor
            value={f.horario}
            onChange={(v) => setF((p) => ({ ...p, horario: v }))}
            rotuloSempre="Sempre aberta (24 h)"
            avisoSemFaixas="Sem faixas, não é possível salvar: marque 24 h ou adicione uma faixa."
          />
        </div>
        {f.horario === null && <p className="mt-2 text-[13px] text-[#F0C674]">Sem horário definido: a roleta funciona 24 h</p>}
        {tentou && erroHorarioMsg && <p className="mt-2 text-[13px] text-[#F0A8A8]">{erroHorarioMsg}</p>}
      </div>

      <div>
        <p className="text-[13px] text-[#B8BEC5]">WhatsApp dos gestores</p>
        <p className="text-[12px] text-[#8E8E8E]">Recebem os alertas do vigia quando um lead fica sem corretor.</p>
        {f.gestores.length === 0 && <p className="mt-2 text-[13px] text-[#F0C674]">Nenhum gestor vai receber os alertas do vigia.</p>}
        <ul className="mt-2 space-y-2">
          {f.gestores.map((g, i) => {
            const erro = tentou ? errosGestores[i] : "";
            const id = `${uid}-g${i}`;
            return (
              <li key={i}>
                <div className="flex items-center gap-2">
                  <input
                    type="text" inputMode="tel" placeholder="+5511940383680" value={g} onChange={(e) => setGestor(i, e.target.value)}
                    aria-label={`WhatsApp do gestor ${i + 1}`} aria-invalid={erro ? "true" : "false"} aria-describedby={erro ? `${id}-erro` : undefined}
                    className={`${control} ${erro ? "border-[#F0A8A8]" : "border-white/10"}`}
                  />
                  <button type="button" aria-label={`Remover gestor ${i + 1}`} onClick={() => setF((p) => ({ ...p, gestores: p.gestores.filter((_, j) => j !== i) }))} className={`shrink-0 ${btnGhost}`}>Remover</button>
                </div>
                {erro && <p id={`${id}-erro`} className="mt-1 text-[13px] text-[#F0A8A8]">{erro}</p>}
              </li>
            );
          })}
        </ul>
        <button type="button" onClick={() => setF((p) => ({ ...p, gestores: [...p.gestores, ""] }))} className={`mt-2 ${btnGhost}`}>Adicionar gestor</button>
      </div>

      <button type="submit" disabled={busy} className={btnPrimary}>{busy ? "Enviando…" : "Salvar"}</button>
    </form>
  );
}

export default function ConfigPage() {
  const qc = useQueryClient();
  const [aviso, setAviso] = useState(null); // on the page: it must outlive the form remount after a save
  const [versao, setVersao] = useState(0);
  const [snap, setSnap] = useState(null); // the config the form was built from (frozen until save or "Recarregar")

  const cfg = useQuery({
    queryKey: ["atend_config_ler"],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_config_ler");
      if (error) throw error;
      return data || {};
    },
    ...POLL,
  });

  if (cfg.data && snap === null) setSnap(cfg.data);

  // Rebuilds the form from the config now stored: new baseline, local edits dropped.
  const refazer = (data) => { setSnap(data); setVersao((v) => v + 1); };
  // After a save (the rpc returns void) the new baseline is the old one plus what was sent, applied at once and
  // written to the cache, so a failed refetch cannot bring the old values back. The refetch then confirms it,
  // or, if another session changed something meanwhile, raises the "mudou em outra sessão" notice.
  const aposSalvar = async (enviadas) => {
    const novo = { ...snap, ...enviadas };
    qc.setQueryData(["atend_config_ler"], novo);
    refazer(novo);
    await qc.invalidateQueries({ queryKey: ["atend_config_ler"] });
  };
  const mudouFora = !!cfg.data && !!snap && !igual(cfg.data, snap);

  // A failed background refetch keeps the data (isError with data): the form, and what was typed in it, stays.
  let body;
  if (cfg.isPending || (cfg.data && !snap)) body = <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (cfg.isError && !cfg.data) body = <LoadError what="a configuração" onRetry={() => cfg.refetch()} />;
  else body = <ConfigForm key={versao} inicial={snap} onSalvo={aposSalvar} onAviso={setAviso} />;

  return (
    <div className="mx-auto w-full max-w-4xl space-y-5 pb-8">
      <h1 className="font-display text-[26px] font-semibold text-white">Configuração</h1>
      <ParaQueServe tela="config" className="-mt-3" />
      {aviso && (
        <div
          role={aviso.ok ? "status" : "alert"} data-testid="aviso-acao"
          className={`flex items-start justify-between gap-3 rounded-lg border px-3 py-2 text-[14px] ${aviso.ok ? "border-[#7DB4E8]/30 bg-[#7DB4E8]/10 text-[#7DB4E8]" : "border-[#F0A8A8]/30 bg-[#F0A8A8]/10 text-[#F0A8A8]"}`}
        >
          <p className="min-w-0 break-words">{aviso.msg}</p>
          <button type="button" onClick={() => setAviso(null)} className={`shrink-0 rounded px-2 py-1 text-[13px] font-medium text-[#E8EEF5] hover:text-white ${focusRing}`}>Fechar aviso</button>
        </div>
      )}
      {mudouFora && (
        <div role="alert" data-testid="aviso-mudou" className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-[#F0C674]/30 bg-[#F0C674]/10 px-3 py-2 text-[14px] text-[#F0C674]">
          <p className="min-w-0 break-words">A configuração mudou em outra sessão.</p>
          <button type="button" onClick={() => { setAviso(null); refazer(cfg.data); }} className={btnGhost}>Recarregar</button>
        </div>
      )}
      <Panel label="Configuração da operação" title="Operação">{body}</Panel>
    </div>
  );
}
