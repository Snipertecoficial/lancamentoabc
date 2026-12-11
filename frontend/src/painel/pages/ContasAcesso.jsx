import React, { useId, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "../supabase";
import ConfirmAction from "../ConfirmAction";
import { traduzirErro } from "../lib/atend";
import { Panel, LoadError } from "./parts";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const control = `h-11 w-full rounded-lg border bg-[#061224] px-3 text-[16px] text-[#E8EEF5] [color-scheme:dark] md:h-9 md:text-[13px] ${focusRing}`;
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };
const KEY = "atend_contas_painel";
const PAPEL_LABEL = { gestor: "Gestor", corretor: "Corretor" };
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// "Contas de acesso": admin only. The account is created beforehand in Supabase (Authentication); here it is
// only linked to the panel. E-mails stay in component state and in the rpc body: never in a URL, key or log.
export default function ContasAcesso({ corretores }) {
  const qc = useQueryClient();
  const uid = useId();
  const [aviso, setAviso] = useState("");
  const [form, setForm] = useState({ email: "", papel: "gestor", corretor: "" });
  const [tentou, setTentou] = useState(false);
  const [erro, setErro] = useState("");
  const [ok, setOk] = useState("");
  const [busy, setBusy] = useState(false);

  const contas = useQuery({
    queryKey: [KEY],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_contas_painel");
      if (error) throw error;
      return data || [];
    },
    ...POLL,
  });

  const email = form.email.trim();
  const erroEmail = EMAIL.test(email) ? "" : "Informe um e-mail válido.";
  const erroCorretor = form.papel === "corretor" && !form.corretor ? "Escolha o corretor desta conta." : "";
  const set = (key) => (e) => setForm((p) => ({ ...p, [key]: e.target.value }));

  const vincular = async (e) => {
    e.preventDefault();
    setTentou(true);
    setErro("");
    setOk("");
    if (erroEmail || erroCorretor) return;
    setBusy(true);
    const { error } = await supabase.rpc("atend_vincular_conta", {
      p_email: email, p_papel: form.papel, p_corretor: form.papel === "corretor" ? form.corretor : null,
    });
    if (error) {
      setErro(traduzirErro(error));
      setBusy(false);
      return;
    }
    setForm({ email: "", papel: "gestor", corretor: "" });
    setTentou(false);
    setOk("Conta ligada ao painel.");
    setBusy(false);
    await qc.invalidateQueries({ queryKey: [KEY] });
  };

  // The reload runs also after a failure: the row may already be gone (another admin acted first),
  // so the message lives here and not only in ConfirmAction.
  const desligar = async (userId) => {
    setAviso("");
    setOk("");
    const { error } = await supabase.rpc("atend_desvincular_conta", { p_user: userId });
    await qc.invalidateQueries({ queryKey: [KEY] });
    if (error) {
      setAviso(traduzirErro(error));
      throw error;
    }
  };

  let lista;
  if (contas.isPending) lista = <p className="px-4 py-6 text-[14px] text-[#B8BEC5] lg:px-5">Carregando…</p>;
  else if (contas.isError) lista = <LoadError what="as contas" onRetry={() => contas.refetch()} />;
  else if (contas.data.length === 0) lista = <p className="px-4 py-6 text-[14px] text-[#B8BEC5] lg:px-5">Nenhuma conta de gestor ou corretor ligada.</p>;
  else {
    lista = (
      <ul className="space-y-3 p-4 lg:px-5">
        {contas.data.map((c) => (
          <li key={c.user_id} data-conta={c.user_id} className="min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4">
            <p className="break-words text-[15px] font-medium text-white">{c.email}</p>
            <p className="mt-1 break-words text-[13px] text-[#B8BEC5]">
              {PAPEL_LABEL[c.papel] || c.papel}{c.corretor_nome ? ` · ${c.corretor_nome}` : ""}
            </p>
            <div className="mt-3">
              <ConfirmAction
                label="Desligar"
                confirmLabel="Sim, desligar"
                aviso={`Desligar o acesso de ${c.email}? Esta pessoa deixa de entrar no painel.`}
                onConfirm={() => desligar(c.user_id)}
              />
            </div>
          </li>
        ))}
      </ul>
    );
  }

  const campoErro = (id, msg) => (tentou && msg ? <p id={id} className="mt-1 text-[13px] text-[#F0A8A8]">{msg}</p> : null);
  const emailBad = tentou && !!erroEmail;
  const corretorBad = tentou && !!erroCorretor;
  return (
    <Panel label="Contas de acesso" title="Contas de acesso" className="mt-5">
      <div className="px-4 pb-2 pt-1 lg:px-5">
        <p className="text-[13px] leading-relaxed text-[#B8BEC5]">
          A conta é criada antes no Supabase (Authentication → Add user). Aqui você só liga essa conta ao painel, como gestor ou como corretor.
        </p>
      </div>
      {aviso && (
        <div role="alert" data-testid="aviso-contas" className="mx-4 mb-2 flex items-start justify-between gap-3 rounded-lg border border-[#F0A8A8]/30 bg-[#F0A8A8]/10 px-3 py-2 text-[14px] text-[#F0A8A8] lg:mx-5">
          <p className="min-w-0 break-words">{aviso}</p>
          <button type="button" onClick={() => setAviso("")} className={`shrink-0 rounded px-2 py-1 text-[13px] font-medium text-[#E8EEF5] hover:text-white ${focusRing}`}>Fechar aviso</button>
        </div>
      )}
      {lista}
      <form onSubmit={vincular} noValidate className="space-y-3 border-t border-white/[0.06] px-4 py-4 lg:px-5">
        <h3 className="font-display text-[16px] font-semibold text-white">Ligar uma conta</h3>
        <div>
          <label htmlFor={`${uid}-email`} className="text-[13px] text-[#B8BEC5]">E-mail da conta</label>
          <input
            id={`${uid}-email`} type="email" autoComplete="off" value={form.email} onChange={set("email")}
            aria-invalid={emailBad ? "true" : "false"} aria-describedby={emailBad ? `${uid}-email-erro` : undefined}
            className={`mt-1 ${control} ${emailBad ? "border-[#F0A8A8]" : "border-white/10"}`}
          />
          {campoErro(`${uid}-email-erro`, erroEmail)}
        </div>
        <div>
          <label htmlFor={`${uid}-papel`} className="text-[13px] text-[#B8BEC5]">Papel</label>
          <select id={`${uid}-papel`} value={form.papel} onChange={set("papel")} className={`mt-1 ${control} border-white/10`}>
            <option value="gestor">Gestor</option>
            <option value="corretor">Corretor</option>
          </select>
        </div>
        {form.papel === "corretor" && (
          <div>
            <label htmlFor={`${uid}-corretor`} className="text-[13px] text-[#B8BEC5]">Corretor da conta</label>
            <select
              id={`${uid}-corretor`} value={form.corretor} onChange={set("corretor")}
              aria-invalid={corretorBad ? "true" : "false"} aria-describedby={corretorBad ? `${uid}-corretor-erro` : undefined}
              className={`mt-1 ${control} ${corretorBad ? "border-[#F0A8A8]" : "border-white/10"}`}
            >
              <option value="">Escolha um corretor</option>
              {corretores.map((c) => <option key={c.id} value={c.id}>{c.ativo ? c.nome : `${c.nome} (inativo)`}</option>)}
            </select>
            {campoErro(`${uid}-corretor-erro`, erroCorretor)}
          </div>
        )}
        {erro && <p role="alert" className="text-[14px] text-[#F0A8A8]">{erro}</p>}
        {ok && <p role="status" className="text-[14px] text-[#7DB4E8]">{ok}</p>}
        <button
          type="submit"
          disabled={busy}
          className={`h-11 rounded-lg bg-[#7DB4E8] px-4 text-[14px] font-medium text-[#061224] transition-colors hover:bg-[#9CC6EE] disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`}
        >
          {busy ? "Enviando…" : "Vincular"}
        </button>
      </form>
    </Panel>
  );
}
