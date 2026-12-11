import React, { useId } from "react";
import { DIAS, erroFaixa } from "./lib/horario";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const hora = `h-11 w-24 rounded-lg border bg-[#061224] px-3 text-center text-[16px] tabular-nums text-[#E8EEF5] md:h-9 md:text-[13px] ${focusRing}`;
const btnGhost = `inline-flex h-11 items-center justify-center rounded-lg border border-white/15 px-3 text-[14px] font-medium text-[#E8EEF5] transition-colors hover:border-[#7DB4E8] hover:text-white md:h-9 ${focusRing}`;
const NOVA_FAIXA = ["08:00", "18:00"];

// Weekly availability editor. `value` is the jsonb ({ seg: [["08:00","18:00"]], ... }) or null
// ("Sempre disponível"). Controlled: every change goes out through onChange as a new value.
// `rotuloSempre` and `avisoSemFaixas` let another screen (operation hours) word the null option and the empty warning.
export default function HorarioEditor({ value, onChange, rotuloSempre = "Sempre disponível", avisoSemFaixas = "Sem faixas, o corretor não recebe leads." }) {
  const uid = useId();
  const sempre = value === null || value === undefined;
  const dias = sempre ? {} : value;

  const setDia = (dia, faixas) => {
    const next = { ...dias };
    if (faixas.length === 0) delete next[dia];
    else next[dia] = faixas;
    onChange(next);
  };
  const setFaixa = (dia, i, pos, v) => setDia(dia, (dias[dia] || []).map((f, j) => (j === i ? (pos === 0 ? [v, f[1]] : [f[0], v]) : f)));

  return (
    <div>
      <label className="flex min-h-11 items-center gap-2 text-[14px] text-[#E8EEF5] md:min-h-9">
        <input
          type="checkbox"
          checked={sempre}
          onChange={(e) => onChange(e.target.checked ? null : {})}
          className={`h-5 w-5 accent-[#7DB4E8] md:h-4 md:w-4 ${focusRing}`}
        />
        <span>{rotuloSempre}</span>
      </label>
      {!sempre && (
        <div className="mt-2 space-y-3">
          {Object.keys(dias).length === 0 && <p className="text-[13px] text-[#F0C674]">{avisoSemFaixas}</p>}
          {DIAS.map(({ key, label }) => {
            const faixas = dias[key] || [];
            return (
              <div key={key} className="rounded-lg border border-white/[0.06] p-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="text-[14px] font-medium text-[#F0F5FA]">{label}</p>
                  <button
                    type="button"
                    aria-label={`Adicionar faixa em ${label}`}
                    onClick={() => setDia(key, [...faixas, [...NOVA_FAIXA]])}
                    className={btnGhost}
                  >
                    Adicionar faixa
                  </button>
                </div>
                {faixas.map((f, i) => {
                  const erro = erroFaixa(f[0], f[1]);
                  const erroId = `${uid}-${key}-${i}`;
                  const campo = (pos, nome) => (
                    <input
                      type="text"
                      inputMode="numeric"
                      placeholder="HH:MM"
                      maxLength={5}
                      aria-label={`${label} faixa ${i + 1} ${nome}`}
                      aria-invalid={erro ? "true" : "false"}
                      aria-describedby={erro ? erroId : undefined}
                      value={f[pos]}
                      onChange={(e) => setFaixa(key, i, pos, e.target.value)}
                      className={`${hora} ${erro ? "border-[#F0A8A8]" : "border-white/10"}`}
                    />
                  );
                  return (
                    <div key={i} className="mt-2">
                      <div className="flex flex-wrap items-center gap-2">
                        {campo(0, "início")}
                        <span aria-hidden="true" className="text-[13px] text-[#8E8E8E]">às</span>
                        {campo(1, "fim")}
                        <button type="button" aria-label={`Remover faixa ${i + 1} de ${label}`} onClick={() => setDia(key, faixas.filter((_, j) => j !== i))} className={btnGhost}>
                          Remover
                        </button>
                      </div>
                      {erro && <p id={erroId} className="mt-1 text-[13px] text-[#F0A8A8]">{erro}</p>}
                    </div>
                  );
                })}
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
