import React from "react";
import { formatDuracao } from "../lib/atend";
import { LoadError } from "./parts";

// KPI cards shared by the overview (Operação) and the broker profile.
export const numberFmt = new Intl.NumberFormat("pt-BR");

export const CONTAGENS = [
  { key: "recebidos", label: "Recebidos", hint: "Atendimentos que entraram no período." },
  { key: "distribuidos", label: "Distribuídos", hint: "Já foram oferecidos a corretores." },
  { key: "aceitos", label: "Aceitos", hint: "Um corretor aceitou o convite." },
  { key: "comprovados", label: "Comprovados", hint: "Primeiro contato comprovado por print." },
  { key: "sem_aceite", label: "Sem aceite", hint: "Leads distribuídos que nunca foram aceitos por um corretor." },
  { key: "sem_comprovacao", label: "Sem comprovação", hint: "Quem não confirmou o contato (inclui redistribuídos) ou cujo prazo do print venceu sem print." },
  { key: "redistribuidos", label: "Redistribuídos", hint: "Convidaram mais de um corretor ou voltaram à roleta." },
];

export const TEMPOS = [
  { key: "velocidade_corretor_s", label: "Velocidade do corretor", hint: "Do envio do convite ao clique em aceitar." },
  { key: "espera_lead_s", label: "Espera do lead", hint: "Do início da distribuição até o aceite." },
  { key: "primeiro_contato_s", label: "Primeiro contato comprovado", hint: "Do aceite ao print do primeiro contato." },
];

export function Card({ label, hint, children }) {
  return (
    <li className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
      <p className="text-[13px] text-[#B8BEC5]">{label}</p>
      <div className="mt-1 font-display text-[26px] font-semibold tabular-nums text-white">{children}</div>
      <p className="mt-1 text-[12px] leading-snug text-[#8E8E8E]">{hint}</p>
    </li>
  );
}

export function Resumo({ resumo, contagens = CONTAGENS, tempos = TEMPOS }) {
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
          {contagens.map((c) => (
            <Card key={c.key} label={c.label} hint={c.hint}>{numberFmt.format(Number(d[c.key]) || 0)}</Card>
          ))}
        </ul>
      )}
      <ul className="grid grid-cols-1 gap-3 md:grid-cols-3">
        {tempos.map((t) => {
          const v = d[t.key] || {};
          return (
            <Card key={t.key} label={t.label} hint={t.hint}>
              <span className="block text-[22px]">{formatDuracao(v.mediana)}</span>
              <span className="block text-[13px] font-normal text-[#B8BEC5]">{`Mediana: ${formatDuracao(v.mediana)} · média: ${formatDuracao(v.media)}`}</span>
            </Card>
          );
        })}
      </ul>
    </div>
  );
}
