import React, { useId, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "../supabase";
import { traduzirErro } from "../lib/atend";
import { formatDateBR } from "../lib/format";
import { Panel, LoadError, Empty } from "./parts";
import ParaQueServe from "../ParaQueServe";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const btnPrimary = `inline-flex h-11 items-center justify-center rounded-lg bg-[#7DB4E8] px-4 text-[14px] font-medium text-[#061224] transition-colors hover:bg-[#9CC6EE] disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`;
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };
const LACUNAS = "atend_lacunas";
const DOCUMENTOS = "atend_conhecimento";
const COLUNAS_LACUNA = "id,pergunta,ocorrencias,estado,resposta,atualizado_em";
const COLUNAS_DOC = "id,titulo,fonte,responsavel,valido_ate,atualizado_em";
const MSG_RESPOSTA = "A resposta deve ter de 3 a 4000 caracteres.";

// Today in São Paulo as "YYYY-MM-DD", comparable with the `valido_ate` date column.
const hoje = () => new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date());
// "2026-12-31" -> "31/12/2026" (a plain date: going through Date would shift it by the time zone).
const dataBR = (d) => (/^\d{4}-\d{2}-\d{2}$/.test(d || "") ? d.split("-").reverse().join("/") : "—");
const vezes = (n) => `${n} ${n === 1 ? "vez" : "vezes"}`;

function Carregando() {
  return <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
}

function LacunaAberta({ l, busy, onResponder }) {
  const uid = useId();
  const [texto, setTexto] = useState("");
  const [erro, setErro] = useState("");
  const submit = (e) => {
    e.preventDefault();
    const resposta = texto.trim();
    if (resposta.length < 3 || resposta.length > 4000) { setErro(MSG_RESPOSTA); return; }
    setErro("");
    onResponder(l.id, resposta);
  };
  return (
    <li data-lacuna={l.id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
      <p className="break-words text-[15px] font-medium text-[#F0F5FA]">{l.pergunta}</p>
      <p className="mt-1 text-[13px] text-[#B8BEC5]">{`Perguntada ${vezes(l.ocorrencias)}`}</p>
      <form onSubmit={submit} noValidate className="mt-3">
        <label htmlFor={`${uid}-r`} className="text-[13px] text-[#B8BEC5]">Resposta</label>
        <textarea
          id={`${uid}-r`} rows={3} value={texto} onChange={(e) => setTexto(e.target.value)} disabled={busy}
          aria-invalid={erro ? "true" : "false"} aria-describedby={erro ? `${uid}-erro` : undefined}
          className={`mt-1 w-full rounded-lg border bg-[#061224] px-3 py-2 text-[16px] text-[#E8EEF5] md:text-[14px] ${erro ? "border-[#F0A8A8]" : "border-white/10"} ${focusRing}`}
        />
        {erro && <p id={`${uid}-erro`} className="mt-1 text-[13px] text-[#F0A8A8]">{erro}</p>}
        <button type="submit" disabled={busy} className={`mt-2 ${btnPrimary}`}>{busy ? "Enviando…" : "Salvar resposta"}</button>
      </form>
    </li>
  );
}

export default function ConhecimentoPage() {
  const qc = useQueryClient();
  const [aviso, setAviso] = useState(null); // null | { ok: boolean, msg: string }, on the page so it outlives the refetch
  const [enviando, setEnviando] = useState(null);

  const lacunas = (estado, ordem) => async () => {
    let q = supabase.from(LACUNAS).select(COLUNAS_LACUNA).eq("estado", estado);
    q = ordem === "ocorrencias"
      ? q.order("ocorrencias", { ascending: false }).order("id", { ascending: true })
      : q.order("atualizado_em", { ascending: false });
    const { data, error } = await q;
    if (error) throw error;
    return data || [];
  };
  const abertas = useQuery({ queryKey: [LACUNAS, "abertas"], queryFn: lacunas("aberta", "ocorrencias"), ...POLL });
  const respondidas = useQuery({ queryKey: [LACUNAS, "respondidas"], queryFn: lacunas("resolvida", "recentes"), ...POLL });
  const docs = useQuery({
    queryKey: [DOCUMENTOS],
    queryFn: async () => {
      const { data, error } = await supabase.from(DOCUMENTOS).select(COLUNAS_DOC).order("titulo", { ascending: true });
      if (error) throw error;
      return data || [];
    },
    ...POLL,
  });

  const responder = async (id, resposta) => {
    setAviso(null);
    setEnviando(id);
    const { error } = await supabase.rpc("atend_lacuna_responder", { p_lacuna: id, p_resposta: resposta });
    // Reload also after a failure: the gap may have been answered or removed under this screen.
    await qc.invalidateQueries({ queryKey: [LACUNAS] });
    setAviso(error ? { ok: false, msg: traduzirErro(error) } : { ok: true, msg: "Resposta salva. A pergunta passou para Respondidas." });
    setEnviando(null);
  };

  const titulos = new Set((docs.data || []).map((d) => d.titulo));
  const limite = hoje();

  let blocoAbertas;
  // A failed background refetch keeps the data (isError with data): the lists, and answers being typed, stay.
  if (abertas.isPending) blocoAbertas = <Carregando />;
  else if (abertas.isError && !abertas.data) blocoAbertas = <LoadError what="as perguntas sem resposta" onRetry={() => abertas.refetch()} />;
  else if (abertas.data.length === 0) blocoAbertas = <Empty title="Nenhuma pergunta sem resposta.">Quando a IA não souber responder um cliente, a pergunta aparece aqui.</Empty>;
  else {
    blocoAbertas = (
      <ul className="space-y-3 p-4 lg:px-5">
        {abertas.data.map((l) => <LacunaAberta key={l.id} l={l} busy={enviando === l.id} onResponder={responder} />)}
      </ul>
    );
  }

  let blocoRespondidas;
  if (respondidas.isPending) blocoRespondidas = <Carregando />;
  else if (respondidas.isError && !respondidas.data) blocoRespondidas = <LoadError what="as perguntas respondidas" onRetry={() => respondidas.refetch()} />;
  else if (respondidas.data.length === 0) blocoRespondidas = <Empty title="Nenhuma pergunta respondida ainda.">As respostas que você salvar aparecem aqui.</Empty>;
  else {
    blocoRespondidas = (
      <ul className="space-y-3 p-4 lg:px-5">
        {respondidas.data.map((l) => (
          <li key={l.id} data-lacuna={l.id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
            <div className="flex flex-wrap items-start justify-between gap-x-3 gap-y-1">
              <p className="min-w-0 break-words text-[15px] font-medium text-[#F0F5FA]">{l.pergunta}</p>
              {docs.data && !titulos.has(`Lacuna ${l.id}`) && (
                <span className="rounded-full border border-[#F0C674]/40 px-2 py-0.5 text-[12px] text-[#F0C674]">Aguardando ingestão</span>
              )}
            </div>
            <p className="mt-2 whitespace-pre-wrap break-words text-[14px] text-[#B8BEC5]">{l.resposta}</p>
          </li>
        ))}
      </ul>
    );
  }

  let blocoDocs;
  if (docs.isPending) blocoDocs = <Carregando />;
  else if (docs.isError && !docs.data) blocoDocs = <LoadError what="os documentos da base" onRetry={() => docs.refetch()} />;
  else if (docs.data.length === 0) blocoDocs = <Empty title="Nenhum documento na base.">Os documentos que a IA usa para responder aparecem aqui.</Empty>;
  else {
    blocoDocs = (
      <ul className="space-y-3 p-4 lg:px-5">
        {docs.data.map((d) => {
          const vencido = !!d.valido_ate && d.valido_ate < limite;
          return (
            <li key={d.id} data-doc={d.id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
              <p className="break-words font-display text-[16px] font-semibold text-white">{d.titulo}</p>
              <p className="mt-1 break-words text-[13px] text-[#B8BEC5]">{`Fonte: ${d.fonte} · Responsável: ${d.responsavel}`}</p>
              <p className="mt-1 text-[13px] text-[#B8BEC5]">
                <span data-vencido={vencido ? "true" : "false"} className={vencido ? "font-medium text-[#F0A8A8]" : ""}>
                  {`Válido até ${dataBR(d.valido_ate)}`}{vencido ? " · Vencido" : ""}
                </span>
                {` · Atualizado em ${formatDateBR(d.atualizado_em) || "—"}`}
              </p>
            </li>
          );
        })}
      </ul>
    );
  }

  return (
    <div className="mx-auto w-full max-w-4xl space-y-5 pb-8">
      <h1 className="font-display text-[26px] font-semibold text-white">Conhecimento</h1>
      <ParaQueServe tela="conhecimento" className="-mt-3" />
      {aviso && (
        <div
          role={aviso.ok ? "status" : "alert"} data-testid="aviso-acao"
          className={`flex items-start justify-between gap-3 rounded-lg border px-3 py-2 text-[14px] ${aviso.ok ? "border-[#7DB4E8]/30 bg-[#7DB4E8]/10 text-[#7DB4E8]" : "border-[#F0A8A8]/30 bg-[#F0A8A8]/10 text-[#F0A8A8]"}`}
        >
          <p className="min-w-0 break-words">{aviso.msg}</p>
          <button type="button" onClick={() => setAviso(null)} className={`shrink-0 rounded px-2 py-1 text-[13px] font-medium text-[#E8EEF5] hover:text-white ${focusRing}`}>Fechar aviso</button>
        </div>
      )}
      <Panel label="Perguntas sem resposta" title="Perguntas sem resposta">{blocoAbertas}</Panel>
      <Panel label="Respondidas" title="Respondidas">{blocoRespondidas}</Panel>
      <Panel label="Documentos da base" title="Documentos da base">{blocoDocs}</Panel>
    </div>
  );
}
