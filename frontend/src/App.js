import { useEffect, Suspense, lazy } from "react";
import "@/App.css";
import { BrowserRouter, Routes, Route, Navigate } from "react-router-dom";
import ErrorBoundary from "@/components/ErrorBoundary";
import { initRadar } from "@/lib/radar";
import { retryPendingLead } from "@/lib/radar/pendingLead";
import { LeadCaptureProvider } from "@/components/LeadCaptureProvider";

// Every page is its own lazy chunk: the main bundle carries only the router and the Radar.
const ThankYou = lazy(() => import("@/components/ThankYou"));
const PrivacyPage = lazy(() => import("@/components/PrivacyPage"));
const ExperiencePage = lazy(() => import("@/components/ExperiencePage"));
const ClassicHome = lazy(() => import("@/components/ClassicHome"));

// Admin panel: separate lazy chunks, so the LP bundle never carries supabase-js.
const LoginPage = lazy(() => import("@/painel/LoginPage"));
const PainelApp = lazy(() => import("@/painel/PainelApp"));

function App() {
  useEffect(() => {
    initRadar(); // idempotent (safe under StrictMode); no-op without REACT_APP_RADAR_URL or on /login, /painel
    retryPendingLead(); // a lead whose submit failed in this tab gets one silent retry (pendingLead.js)
  }, []);

  return (
    <div className="App">
      <BrowserRouter>
        <ErrorBoundary>
          <Suspense fallback={<div className="min-h-screen bg-[#0A1930]" />}>
            <Routes>
              {/* The immersive journey is the official landing; the previous landing stays at /classica.
                  Old /experiencia links land on the root. */}
              <Route path="/" element={<ExperiencePage />} />
              <Route path="/experiencia" element={<Navigate to="/" replace />} />
              <Route path="/classica" element={<ClassicHome />} />
              <Route path="/obrigado" element={<ThankYou />} />
              <Route path="/privacidade" element={<LeadCaptureProvider><PrivacyPage /></LeadCaptureProvider>} />
              <Route path="/login" element={<LoginPage />} />
              <Route path="/painel/*" element={<PainelApp />} />
            </Routes>
          </Suspense>
        </ErrorBoundary>
      </BrowserRouter>
    </div>
  );
}

export default App;
