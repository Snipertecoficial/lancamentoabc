import React, { useId, useState } from "react";
import { traduzirErro } from "./lib/atend";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const btnBase = `h-11 rounded-lg px-4 text-[14px] font-medium transition-colors disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`;

// Action button that asks for confirmation in place (never window.confirm). With `pedeObs` it also
// requires a note (or only offers it, with `obsOpcional`). A failed `onConfirm` shows the translated error and keeps the box open.
export default function ConfirmAction({ label, confirmLabel, aviso, pedeObs = false, obsOpcional = false, obsLabel = "Observação", onConfirm }) {
  const [open, setOpen] = useState(false);
  const [obs, setObs] = useState("");
  const [busy, setBusy] = useState(false);
  const [erro, setErro] = useState("");
  const obsId = useId();

  const close = () => { setOpen(false); setObs(""); setErro(""); };

  const confirm = async () => {
    if (busy) return;
    setBusy(true);
    setErro("");
    try {
      await onConfirm(pedeObs ? obs.trim() : undefined);
      setBusy(false);
      close();
    } catch (e) {
      setErro(traduzirErro(e));
      setBusy(false);
    }
  };

  if (!open) {
    return (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className={`${btnBase} border border-white/15 text-[#E8EEF5] hover:border-[#7DB4E8] hover:text-white`}
      >
        {label}
      </button>
    );
  }

  const semObs = pedeObs && !obsOpcional && !obs.trim();
  return (
    <div className="w-full rounded-lg border border-white/10 bg-[#061224] p-3">
      <p className="text-[14px] text-[#F0F5FA]">{aviso}</p>
      {pedeObs && (
        <div className="mt-3">
          <label htmlFor={obsId} className="text-[13px] text-[#B8BEC5]">{obsLabel}</label>
          <textarea
            id={obsId}
            value={obs}
            onChange={(e) => setObs(e.target.value)}
            rows={2}
            disabled={busy}
            className={`mt-1 w-full rounded-lg border border-white/[0.12] bg-[#0A1930] px-3 py-2 text-[15px] text-white focus:border-[#7DB4E8] ${focusRing}`}
          />
        </div>
      )}
      {erro && <p role="alert" className="mt-2 text-[14px] text-[#F0A8A8]">{erro}</p>}
      <div className="mt-3 flex flex-wrap items-center gap-2">
        <button
          type="button"
          onClick={confirm}
          disabled={busy || semObs}
          className={`${btnBase} bg-[#7DB4E8] text-[#061224] hover:bg-[#9CC6EE]`}
        >
          {busy ? "Enviando…" : confirmLabel}
        </button>
        <button
          type="button"
          onClick={close}
          disabled={busy}
          className={`${btnBase} border border-white/15 text-[#E8EEF5] hover:text-white`}
        >
          Cancelar
        </button>
      </div>
    </div>
  );
}
