import { useEffect, Suspense, lazy } from "react";
import Header from "@/components/Header";
import HeroSection from "@/components/HeroSection";
import { LeadCaptureProvider } from "@/components/LeadCaptureProvider";

// The previous landing, kept at /classica. Its own lazy chunk, so the official landing (the immersive
// journey at /) no longer downloads and parses this page's header and hero on every visit.
const FAQ = lazy(() => import("@/components/FAQ"));
const FinalForm = lazy(() => import("@/components/FinalForm"));
const Slider3D = lazy(() => import("@/components/Slider3D"));
const Footer = lazy(() => import("@/components/Footer"));
const CookieConsent = lazy(() => import("@/components/CookieConsent"));
const ScrollProgress = lazy(() => import("@/components/ScrollProgress"));

const ClassicHome = () => {
  useEffect(() => {
    document.documentElement.style.scrollBehavior = "smooth";
  }, []);

  return (
    <LeadCaptureProvider>
      <div className="min-h-screen bg-[#0A1930] text-[#F0F5FA] overflow-x-hidden w-full max-w-[100vw] relative">
        <Suspense fallback={null}>
          <ScrollProgress />
        </Suspense>
        <Header />
        <main>
          {/* 1. Hero — title + iPhone with video */}
          <HeroSection />

          <Suspense fallback={<div className="h-32" />}>
            {/* 2. Lead form right after the hero (it used to sit ~5 phone screens down, after the FAQ) */}
            <FinalForm />
            {/* 3. FAQ */}
            <FAQ />
            {/* 12. 3D immersive gallery — LAST section */}
            <Slider3D />
          </Suspense>
        </main>

        <Suspense fallback={null}>
          <Footer />
          <CookieConsent />
        </Suspense>
      </div>
    </LeadCaptureProvider>
  );
};

export default ClassicHome;
