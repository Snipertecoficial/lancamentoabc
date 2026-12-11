import React from "react";
import { Segmented } from "./LeadsPage";
import { PERIODS, periodRange, todaySP } from "../lib/period";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const dateInput = `h-11 min-w-0 rounded-lg border border-white/10 bg-[#061224] px-3 text-[16px] text-[#E8EEF5] [color-scheme:dark] md:h-9 md:text-[13px] ${focusRing}`;

// Period selector shared by the manager screens. `value` is { period, from, to }.
export default function PeriodPicker({ value, onChange }) {
  const choose = (period) => {
    if (period === value.period) return;
    if (period !== "custom") { onChange({ ...value, period }); return; }
    const r = periodRange(value);
    onChange({ period, from: value.from || r.fromDay, to: value.to || r.toDay });
  };
  return (
    <div className="flex flex-col gap-2 md:flex-row md:flex-wrap md:items-center">
      <div className="max-w-full overflow-x-auto">
        <Segmented label="Período" options={PERIODS} value={value.period} onChange={choose} />
      </div>
      {value.period === "custom" && (
        <div className="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-2 md:flex">
          <input type="date" aria-label="De" value={value.from} max={value.to || todaySP()} onChange={(e) => onChange({ ...value, from: e.target.value })} className={dateInput} />
          <span aria-hidden="true" className="text-[14px] text-[#8E8E8E] md:text-[13px]">até</span>
          <input type="date" aria-label="Até" value={value.to} min={value.from || undefined} max={todaySP()} onChange={(e) => onChange({ ...value, to: e.target.value })} className={dateInput} />
        </div>
      )}
    </div>
  );
}
