import React, { useEffect } from "react";
import { LeadCaptureProvider } from "@/components/LeadCaptureProvider";
import ImmersiveJourney from "@/components/immersive/ImmersiveJourney";
import ExperienceCtaBar from "@/components/immersive/ExperienceCtaBar";
import TourVideoSection from "@/components/immersive/TourVideoSection";
import LeisureShowcase from "@/components/immersive/LeisureShowcase";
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
        <main>
          <ImmersiveJourney />
          <div className="relative z-[70] bg-[#0A1930] pb-24 shadow-[0_-30px_60px_rgba(10,25,48,0.9)]">
            <TourVideoSection />
            <LeisureShowcase />
            <LocationSection />
            <FinalForm />
            <FAQ />
            <Footer />
          </div>
        </main>
        <ExperienceCtaBar />
        <CookieConsent placement="top" />
      </div>
    </LeadCaptureProvider>
  );
};

export default ExperiencePage;
