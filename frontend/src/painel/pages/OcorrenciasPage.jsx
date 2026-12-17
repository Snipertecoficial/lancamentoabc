import React, { useState } from "react";
import { Link } from "react-router-dom";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "../supabase";
import { useEnv } from "../EnvContext";
import ConfirmAction from "../ConfirmAction";
import { periodRange } from "../lib/period";
import { OCORRENCIA_LABEL, OCORRENCIA_STATUS_LABEL, formatDuracao, traduzirErro } from "../lib/atend";
import { formatShortDateTimeBR } from "../lib/format";
import { Panel, LoadError, Empty } from "./parts";
import PeriodPicker from "./PeriodPicker";
import { numberFmt } from "./kpis";
import ParaQueServe from "../ParaQueServe";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const control = `h-11 rounded-lg border border-white/10 bg-[#061224] px-3 text-[16px] text-[#E8EEF5] [color-scheme:dark] md:h-9 md:text-[13px] ${focusRing}`;
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };
const LIMITE = 100;
const COLUMNS = "id,atendimento_id,corretor_id,tipo,ocorrida_em,prazo_s,tempo_resposta_s,status,observacao,corretor:atend_corretores(nome),comprovacao_id,comprovacao:atend_comprovacoes(recebida_em),atend_atendimentos!inner(env)";
const ABERTAS = ["registrada", "pendente_revisao"];
const INITIAL = { period: "30d", from: "", to: "", tipo: "", status: "abertas", corretor: "" };

const dt = (iso) => formatShortDateTimeBR(iso) || "—";

function Linha({ o, onRevisar }) {
  return (
    <li data-ocorrencia={o.id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <p className="min-w-0 break-words font-display text-[16px] font-semibold text-white">{OCORRENCIA_LABEL[o.tipo] || o.tipo}</p>
        <span className="text-[13px] text-[#7DB4E8]">{OCORRENCIA_STATUS_LABEL[o.status] || o.status}</span>
      </div>
      <p className="mt-1 break-words text-[13px] text-[#B8BEC5]">{`${(o.corretor && o.corretor.nome) || "—"} · ${dt(o.ocorrida_em)}`}</p>
      <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]">
        <dt className="text-[#B8BEC5]">Prazo</dt>
        <dd className="text-[#F0F5FA]">{formatDuracao(o.prazo_s)}</dd>
        <dt className="text-[#B8BEC5]">Tempo de resposta</dt>
        <dd className="text-[#F0F5FA]">{formatDuracao(o.tempo_resposta_s)}</dd>
        <dt className="text-[#B8BEC5]">Print</dt>
        <dd className="text-[#F0F5FA]">{o.comprovacao?.recebida_em ? "Com print" : "Sem print"}</dd>
      </dl>
      {o.observacao && <p className="mt-2 break-words text-[14px] text-[#F0F5FA]">{o.observacao}</p>}
      <div className="mt-3 flex flex-wrap items-start gap-2">
        <Link to={`/painel/operacao/atendimentos/${o.atendimento_id}`} className={`inline-flex h-11 items-center rounded-lg px-1 text-[14px] font-medium text-[#7DB4E8] hover:text-white md:h-9 ${focusRing}`}>
          Ver atendimento
        </Link>
        {ABERTAS.includes(o.status) && (
          <>
            <ConfirmAction
              label="Confirmar"
              confirmLabel="Sim, confirmar"
              aviso="Confirmar esta ocorrência?"
              onConfirm={() => onRevisar(o.id, "confirmada", null)}
            />
            <ConfirmAction
              label="Descartar"
              confirmLabel="Sim, descartar"
              aviso="Descartar esta ocorrência?"
              pedeObs
              onConfirm={(obs) => onRevisar(o.id, "descartada", obs)}
            />
          </>
        )}
      </div>
    </li>
  );
}

export default function OcorrenciasPage() {
  const { env } = useEnv();
  const qc = useQueryClient();
  const [f, setF] = useState(INITIAL);
  const [aviso, setAviso] = useState("");
  const range = periodRange(f);
  const setFilter = (key) => (e) => setF((p) => ({ ...p, [key]: e.target.value }));

  const corretores = useQuery({
    queryKey: ["atend_corretores_opcoes"],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_corretores").select("id,nome").order("nome", { ascending: true });
      if (error) throw error;
      return data || [];
    },
  });

  const list = useQuery({
    queryKey: ["atend_ocorrencias_lista", env, range.fromIso, range.toIso, f.tipo, f.status, f.corretor],
    queryFn: async () => {
      let q = supabase.from("atend_ocorrencias").select(COLUMNS, { count: "exact" })
        .eq("atend_atendimentos.env", env).gte("ocorrida_em", range.fromIso).lt("ocorrida_em", range.toIso);
      if (f.tipo) q = q.eq("tipo", f.tipo);
      if (f.status === "abertas") q = q.in("status", ABERTAS);
      else if (f.status) q = q.eq("status", f.status);
      if (f.corretor) q = q.eq("corretor_id", f.corretor);
      const { data, count, error } = await q
        .order("ocorrida_em", { ascending: false })
        .order("id", { ascending: true })
        .range(0, LIMITE - 1);
      if (error) throw error;
      return { rows: data || [], count: count || 0 };
    },
    ...POLL,
  });

  // Reloads the list after the action, also after a failure: the row may already be gone (another manager
  // acted first, or it left the status filter), so the message lives here and not only in ConfirmAction.
  const revisar = async (ocorrencia, status, obs) => {
    setAviso("");
    const { error } = await supabase.rpc("atend_revisar_ocorrencia", { p_ocorrencia: ocorrencia, p_status: status, p_obs: obs });
    await qc.invalidateQueries({ queryKey: ["atend_ocorrencias_lista"] });
    if (error) {
      setAviso(traduzirErro(error));
      throw error;
    }
  };

  const rows = (list.data && list.data.rows) || [];
  const total = (list.data && list.data.count) || 0;
  let body;
  if (list.isPending) body = <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (list.isError) body = <LoadError what="as ocorrências" onRetry={() => list.refetch()} />;
  else if (rows.length === 0) body = <Empty title="Sem dados no período">Nenhuma ocorrência com estes filtros.</Empty>;
  else {
    body = (
      <>
        <ul className="space-y-3 p-4 lg:px-5">{rows.map((o) => <Linha key={o.id} o={o} onRevisar={revisar} />)}</ul>
        {total > rows.length && (
          <p className="border-t border-white/[0.06] px-4 py-3 text-[13px] text-[#8E8E8E] lg:px-5">
            {`Mostrando ${numberFmt.format(rows.length)} de ${numberFmt.format(total)}. Refine os filtros para ver as demais.`}
          </p>
        )}
      </>
    );
  }

  return (
    <div className="mx-auto w-full max-w-4xl space-y-5">
      <h1 className="font-display text-[26px] font-semibold text-white">Ocorrências</h1>
      <ParaQueServe tela="ocorrencias" className="-mt-3" />
      <div className="flex flex-col gap-3 md:flex-row md:flex-wrap md:items-center">
        <PeriodPicker value={f} onChange={(v) => setF((p) => ({ ...p, period: v.period, from: v.from, to: v.to }))} />
        <select aria-label="Tipo" value={f.tipo} onChange={setFilter("tipo")} className={control}>
          <option value="">Todos os tipos</option>
          {Object.entries(OCORRENCIA_LABEL).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
        </select>
        <select aria-label="Status" value={f.status} onChange={setFilter("status")} className={control}>
          <option value="abertas">Abertas</option>
          <option value="">Todos os status</option>
          {Object.entries(OCORRENCIA_STATUS_LABEL).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
        </select>
        <select aria-label="Corretor" value={f.corretor} onChange={setFilter("corretor")} className={control}>
          <option value="">Todos os corretores</option>
          {(corretores.data || []).map((c) => <option key={c.id} value={c.id}>{c.nome}</option>)}
        </select>
      </div>
      {aviso && (
        <div role="alert" data-testid="aviso-acao" className="flex items-start justify-between gap-3 rounded-lg border border-[#F0A8A8]/30 bg-[#F0A8A8]/10 px-3 py-2 text-[14px] text-[#F0A8A8]">
          <p className="min-w-0 break-words">{aviso}</p>
          <button type="button" onClick={() => setAviso("")} className={`shrink-0 rounded px-2 py-1 text-[13px] font-medium text-[#E8EEF5] hover:text-white ${focusRing}`}>Fechar aviso</button>
        </div>
      )}
      <Panel label="Lista de ocorrências" title="Ocorrências">{body}</Panel>
    </div>
  );
}
