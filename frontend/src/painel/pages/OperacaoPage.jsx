import React, { useState } from "react";
import { Link } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "../supabase";
import { useEnv } from "../EnvContext";
import { periodRange } from "../lib/period";
import { formatDuracao, OCORRENCIA_LABEL, STATUS_LABEL } from "../lib/atend";
import { formatShortDateTimeBR } from "../lib/format";
import { Panel, LoadError } from "./parts";
import PeriodPicker from "./PeriodPicker";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };
const QUEUE_SIZE = 5;
const numberFmt = new Intl.NumberFormat("pt-BR");
const detalhe = (id) => `/painel/operacao/atendimentos/${id}`;

const CONTAGENS = [
  { key: "recebidos", label: "Recebidos", hint: "Atendimentos que entraram no período." },
  { key: "distribuidos", label: "Distribuídos", hint: "Já foram oferecidos a corretores." },
  { key: "aceitos", label: "Aceitos", hint: "Um corretor aceitou o convite." },
  { key: "comprovados", label: "Comprovados", hint: "Primeiro contato comprovado por print." },
  { key: "sem_aceite", label: "Sem aceite", hint: "Distribuídos que ainda não têm corretor." },
  { key: "sem_comprovacao", label: "Sem comprovação", hint: "Aceitos cujo prazo do print venceu sem print." },
  { key: "redistribuidos", label: "Redistribuídos", hint: "Convidaram mais de um corretor ou voltaram à roleta." },
];

const TEMPOS = [
  { key: "velocidade_corretor_s", label: "Velocidade do corretor", hint: "Do envio do convite ao clique em aceitar." },
  { key: "espera_lead_s", label: "Espera do lead", hint: "Do início da distribuição até o aceite." },
  { key: "primeiro_contato_s", label: "Primeiro contato comprovado", hint: "Do aceite ao print do primeiro contato." },
];

const PRINT_LABEL = { duvidoso: "Print duvidoso", invalido: "Print inválido" };

function Card({ label, hint, children }) {
  return (
    <li className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
      <p className="text-[13px] text-[#B8BEC5]">{label}</p>
      <div className="mt-1 font-display text-[26px] font-semibold tabular-nums text-white">{children}</div>
      <p className="mt-1 text-[12px] leading-snug text-[#8E8E8E]">{hint}</p>
    </li>
  );
}

function Resumo({ resumo }) {
  const vazio = !(Number(resumo.data && resumo.data.recebidos) > 0);
  if (resumo.isPending) return <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  if (resumo.isError) return <LoadError what="os indicadores" onRetry={() => resumo.refetch()} />;
  const d = resumo.data || {};
  return (
    <div className="space-y-4 p-4 lg:p-5">
      {vazio ? (
        <p className="rounded-xl border border-white/[0.06] bg-[#0A1930]/60 px-4 py-6 text-center text-[15px] text-[#B8BEC5]">Sem dados no período</p>
      ) : (
        <ul className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          {CONTAGENS.map((c) => (
            <Card key={c.key} label={c.label} hint={c.hint}>{numberFmt.format(Number(d[c.key]) || 0)}</Card>
          ))}
        </ul>
      )}
      <ul className="grid grid-cols-1 gap-3 md:grid-cols-3">
        {TEMPOS.map((t) => {
          const v = d[t.key] || {};
          return (
            <Card key={t.key} label={t.label} hint={t.hint}>
              <span className="block text-[22px]">{formatDuracao(v.mediana)}</span>
              <span className="block text-[13px] font-normal text-[#B8BEC5]">{`mediana · média ${formatDuracao(v.media)}`}</span>
            </Card>
          );
        })}
      </ul>
    </div>
  );
}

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
  const range = periodRange(f);

  const resumo = useQuery({
    queryKey: ["atend_resumo", env, range.fromIso, range.toIso],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_resumo", { p_env: env, p_de: range.fromIso, p_ate: range.toIso });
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
        .eq("atend_atendimentos.env", env).not("recebida_em", "is", null).in("resultado_auto", ["duvidoso", "invalido"]).is("decisao", null)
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
      <PeriodPicker value={f} onChange={setF} />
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
