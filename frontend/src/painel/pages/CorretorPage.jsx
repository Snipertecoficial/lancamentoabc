import React, { useState } from "react";
import { Link, useParams } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { ChevronLeft } from "lucide-react";
import { supabase } from "../supabase";
import { useEnv } from "../EnvContext";
import { periodRange } from "../lib/period";
import { OCORRENCIA_LABEL, OCORRENCIA_STATUS_LABEL } from "../lib/atend";
import { Panel, LoadError, Empty } from "./parts";
import PeriodPicker from "./PeriodPicker";
import { Card, Resumo, CONTAGENS, TEMPOS, numberFmt } from "./kpis";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };

// "Sem aceite" counts leads that have no broker, so filtered by one broker it is always 0: left out.
// Everything is counted by the CURRENT owner of the lead.
const CONTAGENS_CORRETOR = CONTAGENS.filter((c) => c.key !== "sem_aceite");
const TEMPOS_CORRETOR = TEMPOS.map((t) => (
  t.key === "velocidade_corretor_s" ? { ...t, hint: "Do envio do convite ao clique em aceitar, contando cada convite aceito." } : t
));
const CONVITES = [
  { key: "recebidos", label: "Recebidos", hint: "Convites enviados a este corretor no período." },
  { key: "aceitos", label: "Aceitos", hint: "Convites que ele aceitou." },
  { key: "recusados", label: "Recusados", hint: "Convites que ele recusou." },
  { key: "expirados", label: "Expirados", hint: "Convites que venceram sem resposta." },
];

function Convites({ perfil }) {
  if (perfil.isPending) return <p className="px-4 py-6 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  if (perfil.isError) return <LoadError what="os convites" onRetry={() => perfil.refetch()} />;
  const c = (perfil.data && perfil.data.convites) || {};
  if (!(Number(c.recebidos) > 0)) {
    return <p className="m-4 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 px-4 py-6 text-center text-[15px] text-[#B8BEC5] lg:m-5">Sem dados no período</p>;
  }
  return (
    <ul className="grid grid-cols-2 gap-3 p-4 lg:grid-cols-4 lg:p-5">
      {CONVITES.map((x) => <Card key={x.key} label={x.label} hint={x.hint}>{numberFmt.format(Number(c[x.key]) || 0)}</Card>)}
    </ul>
  );
}

function Ocorrencias({ perfil }) {
  if (perfil.isPending) return <p className="px-4 py-6 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  if (perfil.isError) return <LoadError what="as ocorrências" onRetry={() => perfil.refetch()} />;
  const rows = (perfil.data && perfil.data.ocorrencias) || [];
  if (rows.length === 0) return <p className="px-4 py-6 text-[14px] text-[#B8BEC5] lg:px-5">Sem dados no período</p>;
  return (
    <ul className="divide-y divide-white/[0.06]">
      {rows.map((o) => (
        <li key={`${o.tipo}:${o.status}`} className="flex items-baseline justify-between gap-3 px-4 py-3 lg:px-5">
          <span className="min-w-0 break-words text-[14px] text-[#F0F5FA]">
            {OCORRENCIA_LABEL[o.tipo] || o.tipo}
            <span className="text-[#B8BEC5]">{` · ${OCORRENCIA_STATUS_LABEL[o.status] || o.status}`}</span>
          </span>
          <span className="font-display text-[20px] font-semibold tabular-nums text-white">{numberFmt.format(Number(o.n) || 0)}</span>
        </li>
      ))}
    </ul>
  );
}

export default function CorretorPage() {
  const { id } = useParams();
  const { env } = useEnv();
  const [f, setF] = useState({ period: "30d", from: "", to: "" });
  const range = periodRange(f);

  const corretor = useQuery({
    queryKey: ["atend_corretor_perfil", id],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_corretores").select("id,nome").eq("id", id).maybeSingle();
      if (error) throw error;
      return data || null;
    },
    ...POLL,
  });

  const resumo = useQuery({
    queryKey: ["atend_resumo_corretor", id, env, range.fromIso, range.toIso],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_resumo", { p_env: env, p_de: range.fromIso, p_ate: range.toIso, p_corretor: id });
      if (error) throw error;
      return data || {};
    },
    ...POLL,
  });

  const perfil = useQuery({
    queryKey: ["atend_perfil_corretor", id, env, range.fromIso, range.toIso],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_perfil_corretor", { p_corretor: id, p_env: env, p_de: range.fromIso, p_ate: range.toIso });
      if (error) throw error;
      return data || {};
    },
    ...POLL,
  });

  const voltar = (
    <Link to="/painel/operacao/corretores" className={`inline-flex items-center gap-1.5 rounded text-[13px] font-medium text-[#7DB4E8] hover:text-white ${focusRing}`}>
      <ChevronLeft className="h-4 w-4" aria-hidden="true" />
      Corretores
    </Link>
  );

  if (corretor.isPending) return <div className="mx-auto w-full max-w-6xl">{voltar}<p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p></div>;
  if (corretor.isError) return <div className="mx-auto w-full max-w-6xl">{voltar}<LoadError what="o corretor" onRetry={() => corretor.refetch()} /></div>;
  if (!corretor.data) return <div className="mx-auto w-full max-w-6xl">{voltar}<Empty title="Corretor não encontrado.">Ele pode ter sido removido ou o endereço está incorreto.</Empty></div>;

  return (
    <div className="mx-auto w-full max-w-6xl space-y-5 pb-8">
      <div>
        {voltar}
        <h1 className="mt-2 break-words font-display text-[26px] font-semibold text-white">{corretor.data.nome}</h1>
      </div>
      <PeriodPicker value={f} onChange={setF} />
      <Panel label="Indicadores" title="Indicadores">
        <Resumo resumo={resumo} contagens={CONTAGENS_CORRETOR} tempos={TEMPOS_CORRETOR} />
        <p className="px-4 pb-4 text-[12px] text-[#8E8E8E] lg:px-5">Esta tela conta os atendimentos que hoje estão com este corretor.</p>
      </Panel>
      <Panel label="Convites" title="Convites">
        <Convites perfil={perfil} />
      </Panel>
      <Panel label="Ocorrências" title="Ocorrências">
        <Ocorrencias perfil={perfil} />
      </Panel>
    </div>
  );
}
