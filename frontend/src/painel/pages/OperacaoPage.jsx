import React, { useState } from "react";
import { Link } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "../supabase";
import { useEnv } from "../EnvContext";
import { periodRange } from "../lib/period";
import { OCORRENCIA_LABEL, ORIGEM_LABEL, STATUS_LABEL } from "../lib/atend";
import { formatShortDateTimeBR } from "../lib/format";
import { Panel, LoadError } from "./parts";
import PeriodPicker from "./PeriodPicker";
import { Resumo, numberFmt } from "./kpis";
import ParaQueServe from "../ParaQueServe";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const control = `h-11 rounded-lg border border-white/10 bg-[#061224] px-3 text-[16px] text-[#E8EEF5] [color-scheme:dark] md:h-9 md:text-[13px] ${focusRing}`;
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };
const QUEUE_SIZE = 5;
const detalhe = (id) => `/painel/operacao/atendimentos/${id}`;

const PRINT_LABEL = { duvidoso: "Print duvidoso", invalido: "Print inválido" };

// One review queue: count plus up to QUEUE_SIZE items, each a link.
function Fila({ titulo, vazio, what, query, item }) {
  const rows = (query.data && query.data.rows) || [];
  const count = (query.data && query.data.count) || 0;
  let body;
  if (query.isPending) body = <p className="px-4 py-6 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (query.isError) body = <LoadError what={what} onRetry={() => query.refetch()} />;
  else if (rows.length === 0) body = <p className="px-4 py-6 text-[14px] text-[#B8BEC5]">{vazio}</p>;
  else {
    body = (
      <ul className="divide-y divide-white/[0.06]">
        {rows.map((r) => {
          const { to, primary, secondary } = item(r);
          return (
            <li key={r.id}>
              <Link to={to} className={`block min-w-0 px-4 py-3 hover:bg-white/[0.03] lg:px-5 ${focusRing}`}>
                <span className="block break-words text-[14px] font-medium text-[#F0F5FA]">{primary}</span>
                <span className="block break-words text-[13px] text-[#B8BEC5]">{secondary}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    );
  }
  const aside = query.isSuccess ? <span className="text-[14px] font-medium tabular-nums text-[#7DB4E8]">{numberFmt.format(count)}</span> : null;
  return <Panel label={titulo} title={titulo} aside={aside}>{body}</Panel>;
}

async function fila(builder) {
  const { data, count, error } = await builder;
  if (error) throw error;
  return { rows: data || [], count: count || 0 };
}

export default function OperacaoPage() {
  const { env } = useEnv();
  const [f, setF] = useState({ period: "hoje", from: "", to: "" });
  const [corretor, setCorretor] = useState("");
  const [origem, setOrigem] = useState("");
  const range = periodRange(f);

  const corretores = useQuery({
    queryKey: ["atend_corretores_opcoes"],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_corretores").select("id,nome").order("nome", { ascending: true });
      if (error) throw error;
      return data || [];
    },
  });

  const resumo = useQuery({
    queryKey: ["atend_resumo", env, range.fromIso, range.toIso, corretor, origem],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_resumo", { p_env: env, p_de: range.fromIso, p_ate: range.toIso, p_corretor: corretor || null, p_origem: origem || null });
      if (error) throw error;
      return data || {};
    },
    ...POLL,
  });

  const prioritarios = useQuery({
    queryKey: ["atend_fila_prioritarios", env],
    queryFn: () => fila(
      supabase.from("atend_atendimentos").select("id,status,origem,entrada_em", { count: "exact" })
        .eq("env", env).eq("status", "prioritario").order("entrada_em", { ascending: true }).limit(QUEUE_SIZE),
    ),
    ...POLL,
  });

  const prints = useQuery({
    queryKey: ["atend_fila_prints", env],
    queryFn: () => fila(
      supabase.from("atend_comprovacoes").select("id,atendimento_id,recebida_em,resultado_auto,atend_atendimentos!inner(env)", { count: "exact" })
        .eq("atend_atendimentos.env", env).not("recebida_em", "is", null).in("resultado_auto", ["duvidoso", "invalido"]).is("decisao", null).is("decidido_em", null)
        .order("recebida_em", { ascending: true }).limit(QUEUE_SIZE),
    ),
    ...POLL,
  });

  const ocorrencias = useQuery({
    queryKey: ["atend_fila_ocorrencias", env],
    queryFn: () => fila(
      supabase.from("atend_ocorrencias").select("id,atendimento_id,tipo,ocorrida_em,atend_atendimentos!inner(env)", { count: "exact" })
        .eq("atend_atendimentos.env", env).eq("status", "pendente_revisao")
        .order("ocorrida_em", { ascending: true }).limit(QUEUE_SIZE),
    ),
    ...POLL,
  });

  // Gaps have no environment: the queue is the same in Produção and Teste.
  const lacunas = useQuery({
    queryKey: ["atend_fila_lacunas"],
    queryFn: () => fila(
      supabase.from("atend_lacunas").select("id,pergunta,ocorrencias", { count: "exact" })
        .eq("estado", "aberta").order("ocorrencias", { ascending: false }).limit(QUEUE_SIZE),
    ),
    ...POLL,
  });

  return (
    <div className="mx-auto w-full max-w-6xl space-y-5">
      <h1 className="font-display text-[26px] font-semibold text-white">Visão geral</h1>
      <ParaQueServe tela="operacao" className="-mt-3" />
      <div className="flex flex-col gap-3 md:flex-row md:flex-wrap md:items-center">
        <PeriodPicker value={f} onChange={setF} />
        <select aria-label="Corretor" value={corretor} onChange={(e) => setCorretor(e.target.value)} className={control}>
          <option value="">Todos os corretores</option>
          {(corretores.data || []).map((c) => <option key={c.id} value={c.id}>{c.nome}</option>)}
        </select>
        <select aria-label="Origem" value={origem} onChange={(e) => setOrigem(e.target.value)} className={control}>
          <option value="">Todas as origens</option>
          {Object.entries(ORIGEM_LABEL).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
        </select>
      </div>
      <Panel label="Indicadores" title="Indicadores">
        <Resumo resumo={resumo} />
      </Panel>
      <div className="grid gap-5 lg:grid-cols-2">
        <Fila
          titulo="Prioritários" what="os prioritários" vazio="Nenhum atendimento prioritário." query={prioritarios}
          item={(r) => ({ to: detalhe(r.id), primary: STATUS_LABEL[r.status] || r.status, secondary: `Entrou em ${formatShortDateTimeBR(r.entrada_em) || "—"}` })}
        />
        <Fila
          titulo="Prints em revisão" what="os prints" vazio="Nenhum print esperando decisão." query={prints}
          item={(r) => ({ to: detalhe(r.atendimento_id), primary: PRINT_LABEL[r.resultado_auto] || "Print em revisão", secondary: `Recebido em ${formatShortDateTimeBR(r.recebida_em) || "—"}` })}
        />
        <Fila
          titulo="Ocorrências pendentes" what="as ocorrências" vazio="Nenhuma ocorrência pendente." query={ocorrencias}
          item={(r) => ({ to: detalhe(r.atendimento_id), primary: OCORRENCIA_LABEL[r.tipo] || r.tipo, secondary: `Em ${formatShortDateTimeBR(r.ocorrida_em) || "—"}` })}
        />
        <Fila
          titulo="Perguntas sem resposta" what="as perguntas" vazio="Nenhuma pergunta sem resposta." query={lacunas}
          item={(r) => ({ to: "/painel/operacao/conhecimento", primary: r.pergunta, secondary: `${numberFmt.format(r.ocorrencias || 0)} ${r.ocorrencias === 1 ? "vez" : "vezes"}` })}
        />
      </div>
    </div>
  );
}
