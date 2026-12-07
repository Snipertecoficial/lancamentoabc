import React from "react";
import { useLeadCapture } from "@/components/LeadCaptureProvider";
import { openWhatsAppDirect, scrollToLeadForm } from "@/lib/whatsapp";
import { EXP_MESSAGES } from "@/data/immersiveScenes";
import WhatsAppIcon from "@/components/WhatsAppIcon";

// Always-visible contact bar on the immersive page: a broker is one tap away in every scene.
const ExperienceCtaBar = () => {
  const { open } = useLeadCapture();
  return (
    <nav
      aria-label="Fale com um corretor"
      className="fixed inset-x-0 bottom-0 z-[90] border-t border-white/10 bg-[#061224]/95 md:bg-[#061224]/90 md:backdrop-blur-md"
      style={{
        paddingBottom: "calc(10px + env(safe-area-inset-bottom, 0px))",
        paddingLeft: "max(12px, env(safe-area-inset-left, 0px))",
        paddingRight: "max(12px, env(safe-area-inset-right, 0px))",
      }}
    >
      <div className="mx-auto flex max-w-3xl gap-2 pt-2.5">
        <button
          type="button"
          onClick={() => openWhatsAppDirect(EXP_MESSAGES.bar, "exp-bar")}
          className="flex flex-1 items-center justify-center gap-2 rounded-xl bg-[#25D366] px-3 py-3.5 font-sans text-[15px] font-semibold text-[#06240f] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
        >
          <WhatsAppIcon size={18} />
          <span className="whitespace-nowrap sm:hidden" aria-label="Receber condições no WhatsApp">WhatsApp</span>
          <span className="hidden whitespace-nowrap sm:inline">Receber condições no WhatsApp</span>
        </button>
        <button
          type="button"
          onClick={() => { if (!open({ source: "exp-bar" })) scrollToLeadForm(); }}
          className="flex-1 whitespace-nowrap rounded-xl border border-white/35 px-3 py-3.5 font-sans text-[15px] font-semibold text-[#F0F5FA] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
        >
          Receber tabela
        </button>
      </div>
    </nav>
  );
};

export default ExperienceCtaBar;
