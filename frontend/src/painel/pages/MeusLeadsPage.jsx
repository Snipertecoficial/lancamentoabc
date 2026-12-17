import React, { useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { MessageCircle } from "lucide-react";
import { supabase } from "../supabase";
import ConfirmAction from "../ConfirmAction";
import { Panel, LoadError, Empty } from "./parts";
import { STATUS_LABEL, OCORRENCIA_LABEL, OCORRENCIA_STATUS_LABEL, formatDuracao, paresInteresse } from "../lib/atend";
import { usePrint, PrintAviso } from "../PrintLink";
import { formatPhoneBR, formatShortDateTimeBR, waLink } from "../lib/format";
import ParaQueServe from "../ParaQueServe";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const HISTORICO = ["concluido", "encerrado_auto"];
const PODE_RESPONDER = ["aceito", "comprovado"];
const PODE_CONCLUIR = ["aceito", "comprovado", "cliente_respondeu"];

const TABS = [
  { id: "andamento", label: "Em andamento", vazio: "Nenhum lead em andamento.", filtro: (r) => !!r.aceito_em && !HISTORICO.includes(r.status) },
  { id: "pendencias", label: "Pendências", vazio: "Nenhuma pendência.", filtro: (r) => !HISTORICO.includes(r.status) && (r.print_pendente || r.print_em_revisao) },
  { id: "historico", label: "Histórico", vazio: "Nenhum lead no histórico.", filtro: (r) => HISTORICO.includes(r.status) },
  { id: "convites", label: "Convites recebidos", vazio: "Nenhum convite." },
  { id: "ocorrencias", label: "Minhas ocorrências", vazio: "Nenhuma ocorrência." },
];

const ORIGEM_LABEL = { whatsapp: "WhatsApp", form: "Formulário", meta: "Meta", google: "Google" };
// resultado do convite: null = ainda aguardando resposta; "expirou" = prazo vencido
const convRotulo = (c) => ({ aceitou: "Aceito", recusou: "Recusado", expirou: "Prazo vencido" }[c.resultado] || "Aguardando");

const OCORRENCIA_COLUMNS = "id,atendimento_id,corretor_id,tipo,ocorrida_em,prazo_s,tempo_resposta_s,status,observacao";

function aceitoHa(aceitoEm) {
  const t = Date.parse(aceitoEm);
  return Number.isNaN(t) ? "—" : formatDuracao((Date.now() - t) / 1000);
}

function LeadCard({ lead, onMarcar }) {
  const print = usePrint(lead.print_path);
  const wa = waLink(lead.cliente_telefone);
  const pares = paresInteresse(lead.interesse);

  const btn = `inline-flex h-11 items-center justify-center gap-2 rounded-lg px-4 text-[14px] font-medium transition-colors md:h-9 ${focusRing}`;
  return (
    <li className="min-w-0 rounded-xl border border-white/[0.06] bg-[#061224]/50 p-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <span className="rounded-full bg-[#7DB4E8]/15 px-2.5 py-0.5 text-[12px] font-medium text-[#7DB4E8]">
          {STATUS_LABEL[lead.status] || lead.status}
        </span>
        {lead.aceito_em && <span className="text-[13px] text-[#B8BEC5]">{`Aceito há ${aceitoHa(lead.aceito_em)}`}</span>}
      </div>
      <p className="mt-3 break-words font-display text-[18px] font-semibold text-white">{lead.cliente_nome || "Cliente"}</p>
      {lead.cliente_telefone && <p className="break-words text-[14px] text-[#B8BEC5]">{formatPhoneBR(lead.cliente_telefone)}</p>}
      {lead.resumo_ia && <p className="mt-3 whitespace-pre-line break-words text-[14px] leading-relaxed text-[#F0F5FA]">{lead.resumo_ia}</p>}
      {pares.length > 0 && (
        <dl className="mt-3 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]">
          {pares.map(([k, v]) => (
            <React.Fragment key={k}>
              <dt className="text-[#B8BEC5]">{k}</dt>
              <dd className="min-w-0 break-words text-[#F0F5FA]">{v}</dd>
            </React.Fragment>
          ))}
        </dl>
      )}
      {lead.print_pendente && (
        <p className="mt-3 rounded-lg bg-[#F0C674]/10 px-3 py-2 text-[14px] text-[#F0C674]">Mande o print do primeiro contato no WhatsApp da Espontone</p>
      )}
      {lead.print_em_revisao && (
        <p className="mt-3 rounded-lg bg-[#7DB4E8]/10 px-3 py-2 text-[14px] text-[#7DB4E8]">Seu print está em revisão pelo gestor</p>
      )}
      <div className="mt-4 flex flex-wrap items-start gap-2">
        {wa && (
          <a href={wa} target="_blank" rel="noopener noreferrer" className={`${btn} bg-[#7DB4E8] text-[#061224] hover:bg-[#9CC6EE]`}>
            <MessageCircle className="h-4 w-4" aria-hidden="true" />
            Abrir no WhatsApp
          </a>
        )}
        {lead.print_path && (
          <button type="button" onClick={print.abrir} disabled={print.abrindo} className={`${btn} border border-white/15 text-[#E8EEF5] hover:border-[#7DB4E8] hover:text-white disabled:opacity-50`}>
            Ver print
          </button>
        )}
        {PODE_RESPONDER.includes(lead.status) && (
          <ConfirmAction
            label="Cliente respondeu"
            confirmLabel="Confirmar"
            aviso="Confirma que o cliente respondeu?"
            onConfirm={() => onMarcar(lead.id, "cliente_respondeu")}
          />
        )}
        {PODE_CONCLUIR.includes(lead.status) && (
          <ConfirmAction
            label="Atendimento concluído"
            confirmLabel="Confirmar"
            aviso="Marcar este atendimento como concluído?"
            onConfirm={() => onMarcar(lead.id, "concluido")}
          />
        )}
      </div>
      <PrintAviso erro={print.erro} url={print.url} />
    </li>
  );
}

function Convites() {
  const q = useQuery({
    queryKey: ["atend_meus_convites"],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_meus_convites");
      if (error) throw error;
      return data || [];
    },
  });
  if (q.isPending) return <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  if (q.isError) return <LoadError what="seus convites" onRetry={() => q.refetch()} />;
  if (q.data.length === 0) return <Empty title="Nenhum convite.">Os convites que você receber aparecem aqui.</Empty>;
  return (
    <ul className="space-y-3 p-4">
      {q.data.map((c) => (
        <li key={c.convite_id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
          <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
            <p className="font-display text-[16px] font-semibold text-white">{convRotulo(c)}</p>
            <span className="text-[13px] text-[#B8BEC5]">{formatShortDateTimeBR(c.enviado_em) || "—"}</span>
          </div>
          <p className="mt-1 text-[13px] text-[#B8BEC5]">{`Origem: ${ORIGEM_LABEL[c.origem] || c.origem || "—"}`}</p>
        </li>
      ))}
    </ul>
  );
}

function Ocorrencias() {
  const q = useQuery({
    queryKey: ["atend_ocorrencias", "meus"],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_ocorrencias").select(OCORRENCIA_COLUMNS).order("ocorrida_em", { ascending: false });
      if (error) throw error;
      return data || [];
    },
  });
  if (q.isPending) return <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  if (q.isError) return <LoadError what="as ocorrências" onRetry={() => q.refetch()} />;
  if (q.data.length === 0) return <Empty title="Nenhuma ocorrência.">Quando o gestor registrar algo, aparece aqui.</Empty>;
  return (
    <ul className="space-y-3 p-4">
      {q.data.map((o) => (
        <li key={o.id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
          <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
            <p className="font-display text-[16px] font-semibold text-white">{OCORRENCIA_LABEL[o.tipo] || o.tipo}</p>
            <span className="text-[13px] text-[#7DB4E8]">{OCORRENCIA_STATUS_LABEL[o.status] || o.status}</span>
          </div>
          <p className="mt-1 text-[13px] text-[#B8BEC5]">{formatShortDateTimeBR(o.ocorrida_em) || "—"}</p>
          <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]">
            <dt className="text-[#B8BEC5]">Prazo</dt>
            <dd className="text-[#F0F5FA]">{formatDuracao(o.prazo_s)}</dd>
            <dt className="text-[#B8BEC5]">Tempo de resposta</dt>
            <dd className="text-[#F0F5FA]">{formatDuracao(o.tempo_resposta_s)}</dd>
          </dl>
          {o.observacao && <p className="mt-2 break-words text-[14px] text-[#F0F5FA]">{o.observacao}</p>}
        </li>
      ))}
    </ul>
  );
}

export default function MeusLeadsPage() {
  const qc = useQueryClient();
  const [tabId, setTabId] = useState("andamento");
  const tab = TABS.find((t) => t.id === tabId);

  const list = useQuery({
    queryKey: ["atend_meus_atendimentos"],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_meus_atendimentos");
      if (error) throw error;
      return data || [];
    },
  });

  // Throws on error so ConfirmAction shows the translated message and keeps the box open.
  const marcar = async (id, marco) => {
    // Recarrega também quando falha: se o lead saiu do corretor, o card some em vez de ficar com a ação morta.
    try {
      const { error } = await supabase.rpc("atend_marcar", { p_atendimento: id, p_marco: marco });
      if (error) throw error;
    } finally {
      await qc.invalidateQueries({ queryKey: ["atend_meus_atendimentos"] });
    }
  };

  let body;
  if (tab.id === "ocorrencias") body = <Ocorrencias />;
  else if (tab.id === "convites") body = <Convites />;
  else if (list.isPending) body = <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (list.isError) body = <LoadError what="seus leads" onRetry={() => list.refetch()} />;
  else {
    const rows = list.data.filter(tab.filtro);
    body = rows.length === 0
      ? <Empty title={tab.vazio}>Quando houver, aparece aqui.</Empty>
      : <ul className="space-y-3 p-4">{rows.map((r) => <LeadCard key={r.id} lead={r} onMarcar={marcar} />)}</ul>;
  }

  return (
    <div className="mx-auto w-full max-w-2xl">
      <h1 className="font-display text-[26px] font-semibold text-white">Meus leads</h1>
      <ParaQueServe tela="meusLeads" className="mt-1" />
      <div role="tablist" aria-label="Meus leads" className="mt-4 flex gap-1 overflow-x-auto pb-1">
        {TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            aria-selected={t.id === tabId}
            onClick={() => setTabId(t.id)}
            className={`h-11 shrink-0 rounded-lg px-4 text-[14px] font-medium transition-colors md:h-9 ${focusRing} ${t.id === tabId ? "bg-[#7DB4E8] text-[#061224]" : "border border-white/15 text-[#E8EEF5] hover:text-white"}`}
          >
            {t.label}
          </button>
        ))}
      </div>
      <Panel label={tab.label} title={tab.label} className="mt-4">
        <div role="tabpanel">{body}</div>
      </Panel>
    </div>
  );
}
