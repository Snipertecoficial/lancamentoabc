import React, { useEffect } from "react";
import { LeadCaptureProvider } from "@/components/LeadCaptureProvider";
import ImmersiveJourney from "@/components/immersive/ImmersiveJourney";
import ExperienceCtaBar from "@/components/immersive/ExperienceCtaBar";
import TourVideoSection from "@/components/immersive/TourVideoSection";
import LeisureGallery from "@/components/LeisureGallery";
import LocationSection from "@/components/LocationSection";
import FinalForm from "@/components/FinalForm";
import FAQ from "@/components/FAQ";
import Footer from "@/components/Footer";
import CookieConsent from "@/components/CookieConsent";

// /experiencia: the camera flight through the real renders, then the full landing content, which
// slides over the fixed stage (z above the engine's layers) once the flight ends.
const ExperiencePage = () => {
  useEffect(() => {
    const previous = document.title;
    document.title = "Lançamento na divisa Santo André / SBC | Espontone Imóveis";
    return () => { document.title = previous; };
  }, []);

  return (
    <LeadCaptureProvider floating={false}>
      <div className="min-h-screen w-full max-w-[100vw] overflow-x-hidden bg-[#0A1930] text-[#F0F5FA]">
        {/* Brand over the flight: logo only, on a soft top shade (no navigation to pull people out). */}
        <header className="pointer-events-none fixed inset-x-0 top-0 z-[80]" data-testid="exp-header">
          <div className="absolute inset-x-0 top-0 h-28 bg-gradient-to-b from-[#061224]/80 to-transparent" aria-hidden="true" />
          <div
            className="relative flex items-center"
            style={{ paddingTop: "max(14px, env(safe-area-inset-top, 0px))", paddingLeft: "max(16px, env(safe-area-inset-left, 0px))" }}
          >
            <span className="flex h-10 items-center rounded-xl bg-white px-2.5 shadow-[0_4px_15px_rgba(0,0,0,0.3)] md:h-12">
              <img src="/logo-ofc.png" alt="Espontone Imóveis" className="h-full w-auto object-contain py-1" />
            </span>
          </div>
        </header>
        <main>
          <ImmersiveJourney />
          <div className="relative z-[70] bg-[#0A1930] pb-24 shadow-[0_-30px_60px_rgba(10,25,48,0.9)]">
            <TourVideoSection />
            <LeisureGallery />
            <LocationSection />
            <FinalForm />
            <FAQ />
            <Footer />
          </div>
        </main>
        <ExperienceCtaBar />
        <CookieConsent />
      </div>
    </LeadCaptureProvider>
  );
};

export default ExperiencePage;
