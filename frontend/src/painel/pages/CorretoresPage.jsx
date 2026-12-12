import React, { useId, useState } from "react";
import { Link } from "react-router-dom";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowDown, ArrowUp } from "lucide-react";
import { supabase } from "../supabase";
import { usePainelUser } from "../RequirePapel";
import HorarioEditor from "../HorarioEditor";
import { erroHorario } from "../lib/horario";
import { STATUS_LABEL, traduzirErro } from "../lib/atend";
import { formatShortDateTimeBR } from "../lib/format";
import { Panel, LoadError, Empty } from "./parts";
import ContasAcesso from "./ContasAcesso";
import ParaQueServe from "../ParaQueServe";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const control = `h-11 w-full rounded-lg border bg-[#061224] px-3 text-[16px] text-[#E8EEF5] md:h-9 md:text-[13px] ${focusRing}`;
const btnGhost = `inline-flex h-11 items-center justify-center rounded-lg border border-white/15 px-3 text-[14px] font-medium text-[#E8EEF5] transition-colors hover:border-[#7DB4E8] hover:text-white disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`;
const btnPrimary = `inline-flex h-11 items-center justify-center rounded-lg bg-[#7DB4E8] px-4 text-[14px] font-medium text-[#061224] transition-colors hover:bg-[#9CC6EE] disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`;
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };
const LISTA = "atend_corretores_lista";
const COLUMNS = "id,nome,whatsapp_e164,ativo,plantao,ordem,disponibilidade";
const E164 = /^\+[1-9][0-9]{10,14}$/;
const MSG_WHATSAPP = "Informe o WhatsApp com + e código do país, só números. Ex.: +5511940383680.";
const MSG_NOME = "O nome deve ter de 2 a 80 caracteres.";

const detalhe = (id) => `/painel/operacao/atendimentos/${id}`;
const perfil = (id) => `/painel/operacao/corretores/${id}`;

function FormCorretor({ corretor, proximaOrdem, onDone, onCancel }) {
  const qc = useQueryClient();
  const uid = useId();
  const [f, setF] = useState(() => ({
    nome: corretor ? corretor.nome : "",
    whatsapp: corretor ? corretor.whatsapp_e164 : "",
    ativo: corretor ? corretor.ativo : true,
    plantao: corretor ? corretor.plantao : false,
    disponibilidade: corretor ? corretor.disponibilidade : null,
  }));
  const [tentou, setTentou] = useState(false);
  const [confirmando, setConfirmando] = useState(false);
  const [erro, setErro] = useState("");
  const [busy, setBusy] = useState(false);

  const nome = f.nome.trim();
  const whatsapp = f.whatsapp.replace(/[\s().-]/g, "");
  const erroNome = nome.length >= 2 && nome.length <= 80 ? "" : MSG_NOME;
  const erroWhatsapp = E164.test(whatsapp) ? "" : MSG_WHATSAPP;
  const erroDisp = erroHorario(f.disponibilidade);

  // Deactivating someone who still has open leads: the rpc allows it, the screen lists the leads and asks first.
  const desativando = !!corretor && corretor.ativo && !f.ativo;
  const abertos = useQuery({
    queryKey: ["atend_corretor_abertos", corretor && corretor.id],
    enabled: desativando,
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_corretor_abertos", { p_corretor: corretor.id });
      if (error) throw error;
      return data || [];
    },
    ...POLL,
  });
  const leads = desativando && abertos.isSuccess ? abertos.data : [];
  const bloqueado = desativando && !abertos.isSuccess;

  const set = (key) => (e) => { setF((p) => ({ ...p, [key]: e.target.type === "checkbox" ? e.target.checked : e.target.value })); setConfirmando(false); };

  const mudancas = {};
  if (corretor) {
    if (nome !== corretor.nome) mudancas.nome = nome;
    if (whatsapp !== corretor.whatsapp_e164) mudancas.whatsapp_e164 = whatsapp;
    if (f.ativo !== corretor.ativo) mudancas.ativo = f.ativo;
    if (f.plantao !== corretor.plantao) mudancas.plantao = f.plantao;
    if (JSON.stringify(f.disponibilidade) !== JSON.stringify(corretor.disponibilidade)) mudancas.disponibilidade = f.disponibilidade;
  }

  const gravar = async () => {
    setBusy(true);
    setErro("");
    // Editing sends only what this form changed, so a concurrent change to another field is not overwritten.
    const p = corretor
      ? { id: corretor.id, ...mudancas }
      : { nome, whatsapp_e164: whatsapp, ativo: f.ativo, plantao: f.plantao, disponibilidade: f.disponibilidade, ordem: proximaOrdem };
    const { error } = await supabase.rpc("atend_corretor_salvar", { p });
    if (error) {
      setErro(traduzirErro(error));
      setBusy(false);
      return;
    }
    await qc.invalidateQueries({ queryKey: [LISTA] });
    await qc.invalidateQueries({ queryKey: ["atend_corretor_abertos"] });
    onDone();
  };

  const submit = (e) => {
    e.preventDefault();
    setTentou(true);
    if (erroNome || erroWhatsapp || erroDisp || bloqueado || busy) return;
    if (corretor && Object.keys(mudancas).length === 0) { onDone(); return; }
    if (leads.length > 0 && !confirmando) { setConfirmando(true); return; }
    gravar();
  };

  const nomeBad = tentou && !!erroNome;
  const whatsappBad = tentou && !!erroWhatsapp;
  const check = `h-5 w-5 accent-[#7DB4E8] md:h-4 md:w-4 ${focusRing}`;
  return (
    <form onSubmit={submit} noValidate className="space-y-4 px-4 py-4 lg:px-5">
      <div>
        <label htmlFor={`${uid}-nome`} className="text-[13px] text-[#B8BEC5]">Nome</label>
        <input
          id={`${uid}-nome`} type="text" value={f.nome} onChange={set("nome")} maxLength={80}
          aria-invalid={nomeBad ? "true" : "false"} aria-describedby={nomeBad ? `${uid}-nome-erro` : undefined}
          className={`mt-1 ${control} ${nomeBad ? "border-[#F0A8A8]" : "border-white/10"}`}
        />
        {nomeBad && <p id={`${uid}-nome-erro`} className="mt-1 text-[13px] text-[#F0A8A8]">{erroNome}</p>}
      </div>
      <div>
        <label htmlFor={`${uid}-wa`} className="text-[13px] text-[#B8BEC5]">WhatsApp</label>
        <input
          id={`${uid}-wa`} type="text" inputMode="tel" placeholder="+5511940383680" value={f.whatsapp} onChange={set("whatsapp")}
          aria-invalid={whatsappBad ? "true" : "false"} aria-describedby={whatsappBad ? `${uid}-wa-erro` : undefined}
          className={`mt-1 ${control} ${whatsappBad ? "border-[#F0A8A8]" : "border-white/10"}`}
        />
        {whatsappBad && <p id={`${uid}-wa-erro`} className="mt-1 text-[13px] text-[#F0A8A8]">{erroWhatsapp}</p>}
      </div>
      <div className="flex flex-wrap gap-x-6 gap-y-1">
        <label className="flex min-h-11 items-center gap-2 text-[14px] text-[#E8EEF5] md:min-h-9">
          <input type="checkbox" checked={f.ativo} onChange={set("ativo")} className={check} />
          <span>Ativo</span>
        </label>
        <label className="flex min-h-11 items-center gap-2 text-[14px] text-[#E8EEF5] md:min-h-9">
          <input type="checkbox" checked={f.plantao} onChange={set("plantao")} className={check} />
          <span>Plantão</span>
        </label>
      </div>
      <p className="-mt-2 text-[12px] text-[#8E8E8E]">Só corretores ativos entram na roleta. Plantão é só uma marcação; os alertas vão para os WhatsApp de gestores da Configuração.</p>
      {desativando && abertos.isPending && <p className="text-[14px] text-[#B8BEC5]">Verificando leads em andamento…</p>}
      {desativando && abertos.isError && (
        <div role="alert" className="text-[14px] text-[#F0A8A8]">
          <p>Não foi possível verificar os leads em andamento.</p>
          <button type="button" onClick={() => abertos.refetch()} className={`mt-2 ${btnGhost}`}>Tentar de novo</button>
        </div>
      )}
      {leads.length > 0 && (
        <div className="rounded-lg border border-[#F0C674]/30 bg-[#F0C674]/10 p-3">
          <p className="text-[14px] text-[#F0C674]">Ele sai da roleta, mas continua vendo estes leads até concluir ou até você reatribuir.</p>
          <ul aria-label="Leads em andamento" className="mt-2 space-y-1">
            {leads.map((l) => (
              <li key={l.id}>
                <Link to={detalhe(l.id)} className={`rounded text-[14px] text-[#7DB4E8] hover:text-white ${focusRing}`}>
                  {`${STATUS_LABEL[l.status] || l.status} · aceito em ${formatShortDateTimeBR(l.aceito_em) || "—"}`}
                </Link>
              </li>
            ))}
          </ul>
        </div>
      )}
      <div>
        <p className="text-[13px] text-[#B8BEC5]">Disponibilidade</p>
        <div className="mt-1"><HorarioEditor value={f.disponibilidade} onChange={(v) => setF((p) => ({ ...p, disponibilidade: v }))} /></div>
      </div>
      {erro && <p role="alert" className="text-[14px] text-[#F0A8A8]">{erro}</p>}
      {confirmando && leads.length > 0 ? (
        <div className="rounded-lg border border-white/10 bg-[#061224] p-3">
          <p className="text-[14px] text-[#F0F5FA]">{`Desativar ${nome} mesmo com ${leads.length} ${leads.length === 1 ? "lead em andamento" : "leads em andamento"}?`}</p>
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" onClick={gravar} disabled={busy} className={btnPrimary}>{busy ? "Enviando…" : "Sim, desativar"}</button>
            <button type="button" onClick={() => setConfirmando(false)} disabled={busy} className={btnGhost}>Voltar</button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap gap-2">
          <button type="submit" disabled={busy || bloqueado} className={btnPrimary}>{busy ? "Enviando…" : "Salvar"}</button>
          <button type="button" onClick={onCancel} disabled={busy} className={btnGhost}>Cancelar</button>
        </div>
      )}
    </form>
  );
}

function Linha({ c, posicao, total, busy, onMover, onEditar }) {
  return (
    <li data-corretor={c.id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <Link to={perfil(c.id)} className={`min-w-0 break-words rounded font-display text-[17px] font-semibold text-white hover:text-[#7DB4E8] ${focusRing}`}>{c.nome}</Link>
        <span className="text-[13px] text-[#7DB4E8]">{c.ativo ? "Ativo" : "Inativo"}</span>
      </div>
      <p className="mt-1 break-words text-[13px] text-[#B8BEC5]">
        {`${c.whatsapp_e164} · Ordem ${posicao + 1}`}{c.plantao ? " · Plantão" : ""}
      </p>
      <div className="mt-3 flex flex-wrap items-center gap-2">
        <button type="button" aria-label={`Subir ${c.nome}`} disabled={busy || posicao === 0} onClick={() => onMover(posicao, -1)} className={btnGhost}>
          <ArrowUp className="h-4 w-4" aria-hidden="true" />
          <span className="ml-1">Subir</span>
        </button>
        <button type="button" aria-label={`Descer ${c.nome}`} disabled={busy || posicao === total - 1} onClick={() => onMover(posicao, 1)} className={btnGhost}>
          <ArrowDown className="h-4 w-4" aria-hidden="true" />
          <span className="ml-1">Descer</span>
        </button>
        <button type="button" aria-label={`Editar ${c.nome}`} onClick={() => onEditar(c)} className={btnGhost}>Editar</button>
      </div>
    </li>
  );
}

export default function CorretoresPage() {
  const { papel } = usePainelUser();
  const qc = useQueryClient();
  const [form, setForm] = useState(null); // null | { corretor: row | null }
  const [aviso, setAviso] = useState("");
  const [movendo, setMovendo] = useState(false);

  const lista = useQuery({
    queryKey: [LISTA],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_corretores").select(COLUMNS)
        .order("ordem", { ascending: true }).order("id", { ascending: true });
      if (error) throw error;
      return data || [];
    },
    ...POLL,
  });
  const rows = lista.data || [];

  // Always sends the COMPLETE list in the new order (the rpc numbers by position; a subset would repeat numbers).
  // The list reloads also after a failure: the rows may have changed under the screen.
  const mover = async (i, delta) => {
    const ids = rows.map((r) => r.id);
    [ids[i], ids[i + delta]] = [ids[i + delta], ids[i]];
    setAviso("");
    setMovendo(true);
    const { error } = await supabase.rpc("atend_corretores_reordenar", { p_ids: ids });
    await qc.invalidateQueries({ queryKey: [LISTA] });
    if (error) setAviso(traduzirErro(error));
    setMovendo(false);
  };

  let body;
  if (lista.isPending) body = <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (lista.isError) body = <LoadError what="os corretores" onRetry={() => lista.refetch()} />;
  else if (rows.length === 0) body = <Empty title="Nenhum corretor cadastrado.">Cadastre o primeiro corretor para ele entrar na roleta.</Empty>;
  else {
    body = (
      <ul className="space-y-3 p-4 lg:px-5">
        {rows.map((c, i) => <Linha key={c.id} c={c} posicao={i} total={rows.length} busy={movendo} onMover={mover} onEditar={(row) => setForm({ corretor: row })} />)}
      </ul>
    );
  }
  const proximaOrdem = rows.reduce((m, r) => Math.max(m, Number(r.ordem) || 0), 0) + 10;

  return (
    <div className="mx-auto w-full max-w-4xl space-y-5 pb-8">
      <h1 className="font-display text-[26px] font-semibold text-white">Corretores</h1>
      <ParaQueServe tela="corretores" className="-mt-3" />
      {aviso && (
        <div role="alert" data-testid="aviso-acao" className="flex items-start justify-between gap-3 rounded-lg border border-[#F0A8A8]/30 bg-[#F0A8A8]/10 px-3 py-2 text-[14px] text-[#F0A8A8]">
          <p className="min-w-0 break-words">{aviso}</p>
          <button type="button" onClick={() => setAviso("")} className={`shrink-0 rounded px-2 py-1 text-[13px] font-medium text-[#E8EEF5] hover:text-white ${focusRing}`}>Fechar aviso</button>
        </div>
      )}
      {form && (
        <Panel label="Cadastro de corretor" title={form.corretor ? "Editar corretor" : "Novo corretor"}>
          <FormCorretor
            key={form.corretor ? form.corretor.id : "novo"}
            corretor={form.corretor}
            proximaOrdem={proximaOrdem}
            onDone={() => setForm(null)}
            onCancel={() => setForm(null)}
          />
        </Panel>
      )}
      <Panel
        label="Lista de corretores"
        title="Corretores"
        aside={!form && lista.isSuccess && <button type="button" onClick={() => setForm({ corretor: null })} className={btnPrimary}>Novo corretor</button>}
      >
        {body}
      </Panel>
      {papel === "admin" && <ContasAcesso corretores={rows} />}
    </div>
  );
}
