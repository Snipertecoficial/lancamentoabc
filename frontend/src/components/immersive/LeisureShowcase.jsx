import React, { useCallback, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { ArrowLeft, ArrowRight, Maximize2, X } from "lucide-react";
import { LEISURE_SHOWCASE } from "@/data/leisureShowcase";
import { useLeadCapture } from "@/components/LeadCaptureProvider";
import { scrollToLeadForm } from "@/lib/whatsapp";

const TOTAL = LEISURE_SHOWCASE.reduce((n, c) => n + c.items.length, 0);

// Bento tiles on tablet/desktop: the first space is the 2x2 hero, and just enough of the last ones
// go wide (2x1) to close every row of the 4-column grid, so no category leaves a hole.
function tileClass(i, n) {
  if (i === 0) return "md:col-span-2 md:row-span-2";
  const wide = (4 - ((n + 3) % 4)) % 4;
  return i >= n - wide ? "md:col-span-2" : "";
}

const Viewer = ({ category, index, onIndex, onClose, onVisit }) => {
  const items = category.items;
  const item = items[index];
  const closeRef = useRef(null);
  const touch = useRef(null);
  const go = useCallback((d) => onIndex((index + d + items.length) % items.length), [index, items.length, onIndex]);

  useEffect(() => {
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    closeRef.current && closeRef.current.focus();
    const onKey = (e) => {
      if (e.key === "Escape") onClose();
      if (e.key === "ArrowRight") go(1);
      if (e.key === "ArrowLeft") go(-1);
    };
    window.addEventListener("keydown", onKey);
    return () => { window.removeEventListener("keydown", onKey); document.body.style.overflow = prev; };
  }, [go, onClose]);

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label={`${item.name}, ${index + 1} de ${items.length}`}
      className="fixed inset-0 z-[120] flex flex-col bg-[#040c19]/95 backdrop-blur-md"
      onTouchStart={(e) => { touch.current = e.touches[0].clientX; }}
      onTouchEnd={(e) => {
        if (touch.current == null) return;
        const dx = e.changedTouches[0].clientX - touch.current;
        touch.current = null;
        if (Math.abs(dx) > 40) go(dx < 0 ? 1 : -1);
      }}
      data-testid="leisure-viewer"
    >
      <div className="flex items-center justify-between gap-4 px-4 pb-2 pt-[max(14px,env(safe-area-inset-top))] md:px-8">
        <p className="font-sans text-xs font-semibold uppercase tracking-[0.2em] text-[#7DB4E8]">
          {category.title} · <span className="tabular-nums">{index + 1} / {items.length}</span>
        </p>
        <button ref={closeRef} type="button" onClick={onClose} aria-label="Fechar"
          className="grid h-11 w-11 place-items-center rounded-full border border-white/15 text-[#F0F5FA] transition hover:bg-white/10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-white">
          <X size={20} />
        </button>
      </div>

      <div className="relative flex min-h-0 flex-1 items-center justify-center px-2 md:px-20">
        <img key={item.slug} src={item.full} alt={`${item.name}, imagem ilustrativa`}
          className="max-h-full max-w-full rounded-lg object-contain shadow-[0_40px_80px_-30px_rgba(0,0,0,.9)]" />
        <button type="button" onClick={() => go(-1)} aria-label="Espaço anterior"
          className="absolute left-3 top-1/2 hidden h-12 w-12 -translate-y-1/2 place-items-center rounded-full bg-white/10 text-white backdrop-blur transition hover:bg-white/20 md:grid">
          <ArrowLeft size={20} />
        </button>
        <button type="button" onClick={() => go(1)} aria-label="Próximo espaço"
          className="absolute right-3 top-1/2 hidden h-12 w-12 -translate-y-1/2 place-items-center rounded-full bg-white/10 text-white backdrop-blur transition hover:bg-white/20 md:grid">
          <ArrowRight size={20} />
        </button>
      </div>

      <div className="flex flex-col items-center gap-3 px-4 pb-[max(18px,env(safe-area-inset-bottom))] pt-4 text-center md:flex-row md:justify-between md:px-8 md:text-left">
        <div>
          <h3 className="font-display text-2xl text-[#F0F5FA] md:text-3xl">{item.name}</h3>
          <p className="font-sans text-sm text-[#F0F5FA]/60 md:hidden">Deslize para ver o próximo</p>
        </div>
        <button type="button" onClick={onVisit}
          className="rounded-full bg-[#25D366] px-6 py-3 font-sans text-[15px] font-semibold text-[#06240f] transition hover:-translate-y-0.5 active:translate-y-0">
          Quero conhecer pessoalmente
        </button>
      </div>
    </div>
  );
};

// "+40 espaços": category tabs with counts, a bento mosaic on desktop, a swipe rail on phones, and a
// full-screen viewer that keeps the visit button one tap away.
const LeisureShowcase = () => {
  const [active, setActive] = useState(LEISURE_SHOWCASE[0].id);
  const [viewer, setViewer] = useState(null); // index in the active category
  const { open } = useLeadCapture();
  const category = LEISURE_SHOWCASE.find((c) => c.id === active);
  const visit = (source) => { setViewer(null); if (!open({ source })) scrollToLeadForm(); };

  return (
    <section id="lazer" className="relative overflow-hidden py-20 md:py-28" data-testid="leisure-showcase">
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 bg-[radial-gradient(60%_40%_at_85%_0%,rgba(91,149,206,.14),transparent_70%)]" />
      <div className="container-lp relative">
        <div className="mb-10 grid gap-6 md:mb-14 md:grid-cols-[1fr_auto] md:items-end">
          <div className="max-w-2xl">
            <p className="mb-4 font-sans text-xs font-semibold uppercase tracking-[0.24em] text-[#7DB4E8]">Lazer de resort</p>
            <h2 className="font-display text-[2.2rem] leading-[1.04] tracking-tight text-[#F0F5FA] md:text-[3.4rem]" style={{ textWrap: "balance" }}>
              Mais de 40 espaços. Um para cada momento da família.
            </h2>
          </div>
          <p className="font-sans text-sm text-[#F0F5FA]/60 md:max-w-[16rem] md:text-right">
            {TOTAL} deles aqui em imagens. Toque em um para ver em tela cheia.
          </p>
        </div>

        <div role="tablist" aria-label="Categorias de lazer"
          className="-mx-4 mb-8 flex gap-6 overflow-x-auto border-b border-white/10 px-4 [scrollbar-width:none] md:mx-0 md:gap-10 md:px-0">
          {LEISURE_SHOWCASE.map((c) => {
            const on = c.id === active;
            return (
              <button key={c.id} role="tab" type="button" aria-selected={on} onClick={() => setActive(c.id)}
                className={`relative shrink-0 pb-4 font-sans text-[15px] font-semibold transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-white ${on ? "text-[#F0F5FA]" : "text-[#F0F5FA]/45 hover:text-[#F0F5FA]/80"}`}
                data-testid={`leisure-tab-${c.id}`}>
                {c.title} <span className="ml-1 tabular-nums text-[#7DB4E8]">{String(c.items.length).padStart(2, "0")}</span>
                <span className={`absolute inset-x-0 -bottom-px h-0.5 origin-left bg-[#25D366] transition-transform duration-300 ${on ? "scale-x-100" : "scale-x-0"}`} />
              </button>
            );
          })}
        </div>

        <p className="mb-6 font-display text-xl italic text-[#F0F5FA]/80 md:text-2xl">{category.moment}</p>

        {/* Phones: swipe rail. Tablet/desktop: bento mosaic. */}
        <div key={category.id}
          className="-mx-4 flex snap-x snap-mandatory gap-3 overflow-x-auto px-4 pb-2 [scrollbar-width:none] md:mx-0 md:grid md:auto-rows-[190px] md:grid-cols-4 md:gap-4 md:overflow-visible md:px-0 lg:auto-rows-[220px]"
          style={{ gridAutoFlow: "dense" }} data-testid="leisure-grid">
          {category.items.map((it, i) => (
            <button key={it.slug} type="button" onClick={() => setViewer(i)}
              className={`group relative aspect-[4/5] w-[78vw] shrink-0 snap-start overflow-hidden rounded-2xl bg-[#12294A] text-left md:aspect-auto md:w-auto md:rounded-xl ${tileClass(i, category.items.length)} focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white`}
              aria-label={`Ver ${it.name} em tela cheia`}>
              <img src={it.src} alt="" loading="lazy" decoding="async" style={it.pos ? { objectPosition: it.pos } : undefined}
                className="absolute inset-0 h-full w-full object-cover transition-transform duration-[1200ms] ease-out group-hover:scale-[1.06]" />
              <span aria-hidden="true" className="absolute inset-0 bg-gradient-to-t from-[#061224]/90 via-[#061224]/10 to-transparent" />
              <span className="absolute inset-x-0 bottom-0 flex items-end justify-between gap-3 p-4 md:p-5">
                <span className={`font-display leading-tight text-[#F0F5FA] ${i === 0 ? "text-2xl md:text-3xl" : "text-xl"}`}>{it.name}</span>
                <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-white/15 text-white opacity-100 backdrop-blur transition md:opacity-0 md:group-hover:opacity-100">
                  <Maximize2 size={15} />
                </span>
              </span>
            </button>
          ))}
        </div>

        <div className="mt-12 flex flex-col items-start gap-4 border-t border-white/10 pt-8 md:flex-row md:items-center md:justify-between">
          <p className="max-w-md font-sans text-[#F0F5FA]/70">Nenhuma foto substitui a visita. Venha ver o lazer e o decorado de perto, com um corretor.</p>
          <button type="button" onClick={() => visit("exp-lazer")}
            className="rounded-full bg-[#25D366] px-7 py-3.5 font-sans text-[15px] font-semibold text-[#06240f] transition hover:-translate-y-0.5 active:translate-y-0 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            data-testid="leisure-cta">
            Quero conhecer o lazer pessoalmente
          </button>
        </div>
      </div>

      {/* Portaled to <body> so it sits above the fixed contact bar and the page's stacking contexts. */}
      {viewer !== null && createPortal(
        <Viewer category={category} index={viewer} onIndex={setViewer} onClose={() => setViewer(null)} onVisit={() => visit("exp-lazer-viewer")} />,
        document.body,
      )}
    </section>
  );
};

export default LeisureShowcase;
