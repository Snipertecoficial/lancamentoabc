import React, { useState } from "react";
import { Link } from "react-router-dom";
import { useQuery, keepPreviousData } from "@tanstack/react-query";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { supabase } from "../supabase";
import { useEnv } from "../EnvContext";
import { periodRange } from "../lib/period";
import { STATUS_LABEL } from "../lib/atend";
import { formatShortDateTimeBR } from "../lib/format";
import { Button } from "@/components/ui/button";
import { Panel, LoadError, Empty } from "./parts";
import PeriodPicker from "./PeriodPicker";
import ParaQueServe from "../ParaQueServe";

const PAGE_SIZE = 50;
const COLUMNS = "id,status,origem,entrada_em,aceito_em,comprovado_em,prioritario,empreendimento,campanha,corretor:atend_corretores!corretor_id(nome)";
const ORIGEM_LABEL = { whatsapp: "WhatsApp", form: "Formulário", meta: "Meta", google: "Google" };
const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const control = `h-11 rounded-lg border border-white/10 bg-[#061224] px-3 text-[16px] text-[#E8EEF5] [color-scheme:dark] md:h-9 md:text-[13px] ${focusRing}`;
const numberFmt = new Intl.NumberFormat("pt-BR");
const INITIAL = { period: "7d", from: "", to: "", status: "", corretor: "", origem: "", empreendimento: "", prioritarios: false, page: 0 };

const dt = (iso) => formatShortDateTimeBR(iso) || "—";
const detalhe = (id) => `/painel/operacao/atendimentos/${id}`;

const nomeCorretor = (r) => (r.corretor && r.corretor.nome) || "—";
const link = `rounded-sm ${focusRing}`;

function Cartao({ r }) {
  const corretor = nomeCorretor(r);
  return (
      <li className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
        <Link to={detalhe(r.id)} className={`block ${link}`}>
          <span className="block text-[13px] text-[#B8BEC5]">{dt(r.entrada_em)}</span>
          <span className="mt-1 block font-display text-[17px] font-semibold text-white">{STATUS_LABEL[r.status] || r.status}</span>
          <span className="mt-1 block break-words text-[13px] text-[#B8BEC5]">{`${ORIGEM_LABEL[r.origem] || r.origem} · ${corretor}`}</span>
          <span className="mt-1 block break-words text-[13px] text-[#B8BEC5]">{`Empreendimento: ${r.empreendimento || "—"} · Campanha: ${r.campanha || "—"}`}</span>
          <span className="mt-1 block text-[13px] text-[#B8BEC5]">{`Aceito: ${dt(r.aceito_em)} · Comprovado: ${dt(r.comprovado_em)}`}</span>
        </Link>
      </li>
  );
}

function Linha({ r }) {
  const corretor = nomeCorretor(r);
  return (
      <tr className="border-t border-white/[0.06] hover:bg-white/[0.03]">
        <td className="px-4 py-3 text-[13px] tabular-nums text-[#B8BEC5]">
          <Link to={detalhe(r.id)} className={`text-[#F0F5FA] hover:text-[#7DB4E8] ${link}`}>{dt(r.entrada_em)}</Link>
        </td>
        <td className="px-4 py-3 text-[13px] text-[#F0F5FA]">{STATUS_LABEL[r.status] || r.status}</td>
        <td className="px-4 py-3 text-[13px] text-[#B8BEC5]">{ORIGEM_LABEL[r.origem] || r.origem}</td>
        <td className="break-words px-4 py-3 text-[13px] text-[#B8BEC5]">{corretor}</td>
        <td className="break-words px-4 py-3 text-[13px] text-[#B8BEC5]">{r.empreendimento || "—"}</td>
        <td className="break-words px-4 py-3 text-[13px] text-[#B8BEC5]">{r.campanha || "—"}</td>
        <td className="px-4 py-3 text-[13px] tabular-nums text-[#B8BEC5]">{dt(r.aceito_em)}</td>
        <td className="px-4 py-3 text-[13px] tabular-nums text-[#B8BEC5]">{dt(r.comprovado_em)}</td>
      </tr>
  );
}

export default function AtendimentosPage() {
  const { env } = useEnv();
  const [f, setF] = useState(INITIAL);

  // A new environment starts on page 1; reset during render so no request uses the old offset.
  const [pageEnv, setPageEnv] = useState(env);
  if (pageEnv !== env) {
    setPageEnv(env);
    if (f.page !== 0) setF((p) => ({ ...p, page: 0 }));
  }

  const range = periodRange(f);
  const setFilter = (key, value) => setF((p) => (p[key] === value ? p : { ...p, [key]: value, page: 0 }));
  const setPeriod = (v) => setF((p) => ({ ...p, period: v.period, from: v.from, to: v.to, page: 0 }));

  const corretores = useQuery({
    queryKey: ["atend_corretores_opcoes"],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_corretores").select("id,nome").order("nome", { ascending: true });
      if (error) throw error;
      return data || [];
    },
  });

  const list = useQuery({
    queryKey: ["atend_atendimentos_lista", env, range.fromIso, range.toIso, f.status, f.corretor, f.origem, f.empreendimento, f.prioritarios, f.page],
    queryFn: async () => {
      let q = supabase.from("atend_atendimentos").select(COLUMNS, { count: "exact" })
        .eq("env", env).gte("entrada_em", range.fromIso).lt("entrada_em", range.toIso);
      if (f.status) q = q.eq("status", f.status);
      if (f.corretor) q = q.eq("corretor_id", f.corretor);
      if (f.origem) q = q.eq("origem", f.origem);
      if (f.empreendimento.trim()) q = q.ilike("empreendimento", `%${f.empreendimento.trim()}%`);
      if (f.prioritarios) q = q.eq("prioritario", true);
      const from = f.page * PAGE_SIZE;
      const { data, count, error } = await q
        .order("entrada_em", { ascending: false })
        .order("id", { ascending: true })
        .range(from, from + PAGE_SIZE - 1);
      if (error) throw error;
      return { rows: data || [], count: count || 0 };
    },
    placeholderData: keepPreviousData,
  });

  const rows = (list.data && list.data.rows) || [];
  const total = (list.data && list.data.count) || 0;
  const first = total ? f.page * PAGE_SIZE + 1 : 0;
  const last = Math.min((f.page + 1) * PAGE_SIZE, total);

  let body;
  if (list.isPending) body = <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (list.isError) body = <LoadError what="os atendimentos" onRetry={() => list.refetch()} />;
  else if (rows.length === 0) body = <Empty title="Sem dados no período">Nenhum atendimento com estes filtros.</Empty>;
  else {
    body = (
      <>
        <ul className="space-y-3 p-4 md:hidden">{rows.map((r) => <Cartao key={r.id} r={r} />)}</ul>
        <div className="hidden overflow-x-auto md:block">
          <table className="w-full text-left">
            <thead>
              <tr className="text-[12px] uppercase tracking-wide text-[#8E8E8E]">
                {["Entrada", "Status", "Origem", "Corretor", "Empreendimento", "Campanha", "Aceito em", "Comprovado em"].map((h) => <th key={h} scope="col" className="px-4 py-2 font-medium">{h}</th>)}
              </tr>
            </thead>
            <tbody>{rows.map((r) => <Linha key={r.id} r={r} />)}</tbody>
          </table>
        </div>
      </>
    );
  }

  return (
    <div className="mx-auto w-full max-w-6xl space-y-5">
      <h1 className="font-display text-[26px] font-semibold text-white">Atendimentos</h1>
      <ParaQueServe tela="atendimentos" className="-mt-3" />
      <div className="flex flex-col gap-3 md:flex-row md:flex-wrap md:items-center">
        <PeriodPicker value={f} onChange={setPeriod} />
        <select aria-label="Status" value={f.status} onChange={(e) => setFilter("status", e.target.value)} className={control}>
          <option value="">Todos os status</option>
          {Object.entries(STATUS_LABEL).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
        </select>
        <select aria-label="Corretor" value={f.corretor} onChange={(e) => setFilter("corretor", e.target.value)} className={control}>
          <option value="">Todos os corretores</option>
          {(corretores.data || []).map((c) => <option key={c.id} value={c.id}>{c.nome}</option>)}
        </select>
        <select aria-label="Origem" value={f.origem} onChange={(e) => setFilter("origem", e.target.value)} className={control}>
          <option value="">Todas as origens</option>
          {Object.entries(ORIGEM_LABEL).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
        </select>
        <input
          type="search"
          aria-label="Empreendimento"
          placeholder="Empreendimento"
          value={f.empreendimento}
          onChange={(e) => setFilter("empreendimento", e.target.value)}
          className={`${control} placeholder:text-[#8E8E8E]`}
        />
        <label className="flex h-11 items-center gap-2 text-[14px] text-[#E8EEF5] md:h-9">
          <input type="checkbox" checked={f.prioritarios} onChange={(e) => setFilter("prioritarios", e.target.checked)} className={`h-5 w-5 accent-[#7DB4E8] md:h-4 md:w-4 ${focusRing}`} />
          Só prioritários
        </label>
      </div>
      <Panel label="Lista de atendimentos" title="Atendimentos">
        {body}
        {total > 0 && (
          <nav aria-label="Paginação" className="flex flex-col gap-3 border-t border-white/[0.06] px-4 py-3.5 md:flex-row md:items-center md:justify-between md:py-3 lg:px-5">
            <p className="text-center text-[13px] tabular-nums text-[#8E8E8E] md:text-left">{`${numberFmt.format(first)}–${numberFmt.format(last)} de ${numberFmt.format(total)}`}</p>
            <div className="grid grid-cols-2 gap-2.5 md:flex md:gap-2">
              {[
                ["Anterior", f.page - 1, f.page === 0, ChevronLeft],
                ["Próxima", f.page + 1, last >= total, ChevronRight],
              ].map(([label, page, disabled, Icon]) => (
                <Button
                  key={label}
                  type="button"
                  variant="outline"
                  disabled={disabled}
                  onClick={() => setF((p) => ({ ...p, page }))}
                  className={`h-11 rounded-lg border-white/15 bg-transparent px-3 text-[15px] text-[#E8EEF5] hover:bg-white/[0.04] hover:text-white md:h-8 md:text-[13px] ${label === "Próxima" ? "flex-row-reverse" : ""} ${focusRing}`}
                >
                  <Icon aria-hidden="true" className="md:hidden" />
                  {label}
                </Button>
              ))}
            </div>
          </nav>
        )}
      </Panel>
    </div>
  );
}
