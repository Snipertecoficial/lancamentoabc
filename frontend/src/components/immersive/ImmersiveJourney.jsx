import React, { useEffect, useRef, useState } from "react";
import { mountScrollWorld } from "@/lib/immersive/scrubEngine";
import { shouldStartLite } from "@/lib/immersive/liteMode";
import { IMMERSIVE_SCENES, IMMERSIVE_CONNECTORS, IMMERSIVE_CONNECTORS_MOBILE, IMMERSIVE_CAPTIONS, IMMERSIVE_NOTE, EXP_MESSAGES } from "@/data/immersiveScenes";
import { useLeadCapture } from "@/components/LeadCaptureProvider";
import { openWhatsAppDirect, scrollToLeadForm } from "@/lib/whatsapp";
import { track } from "@/lib/radar";

// The scroll-driven flight through the real renders. Each stop reports a section_view to the Radar
// (same shape as the page sections), and its buttons reuse the site's WhatsApp and lead modal.
const ImmersiveJourney = () => {
  const host = useRef(null);
  const [lite, setLite] = useState(() => shouldStartLite());
  const { open } = useLeadCapture();
  const handlers = useRef({});
  handlers.current.open = open;

  useEffect(() => {
    let current = null; // { id, since }
    const leave = (now) => {
      if (!current) return;
      const seconds = Math.round((now - current.since) / 1000);
      if (seconds >= 1) {
        try { track("section_view", { seconds }, { section: current.id }); } catch (e) { /* ignore */ }
      }
      current = null;
    };
    const onSection = (i) => {
      const now = Date.now();
      leave(now);
      current = { id: IMMERSIVE_SCENES[i].id, since: now };
    };
    const onCta = (i, which) => {
      const scene = IMMERSIVE_SCENES[i];
      const b = scene && scene.cta && scene.cta[which];
      if (!b) return;
      if (b.kind === "whatsapp") openWhatsAppDirect(EXP_MESSAGES[b.message], scene.id);
      else if (b.kind === "lead") { if (!handlers.current.open({ source: scene.id })) scrollToLeadForm(); }
      else if (b.kind === "scroll") {
        const target = document.getElementById(b.target);
        if (target) target.scrollIntoView({ behavior: "smooth", block: "start" });
      }
    };
    const world = mountScrollWorld(host.current, {
      sections: IMMERSIVE_SCENES,
      connectors: IMMERSIVE_CONNECTORS,
      connectorsMobile: IMMERSIVE_CONNECTORS_MOBILE,
      captions: IMMERSIVE_CAPTIONS,
      note: IMMERSIVE_NOTE,
      logo: { src: "/logo-ofc.png", alt: "Espontone Imóveis" },
      diveScroll: 0.85, // screens of scroll per stop / per flight: the whole journey is ~16 screens
      connScroll: 1.0,
      crossfade: 0.06,
      hint: "role para entrar",
      hintMobile: "Deslize para cima e explore",
      nextHint: "Continue descendo · tour em vídeo",
      lite,
      onSection,
      onCta,
      onSlow: () => setLite(true),
    });
    const onHide = () => { if (document.visibilityState === "hidden") leave(Date.now()); };
    document.addEventListener("visibilitychange", onHide);
    return () => {
      document.removeEventListener("visibilitychange", onHide);
      leave(Date.now());
      world.destroy();
    };
  }, [lite]);

  return <div ref={host} data-testid="immersive-journey" aria-label="Passeio pelo empreendimento" />;
};

export default ImmersiveJourney;
