import React, { Suspense, lazy } from "react";
import { Routes, Route, Navigate } from "react-router-dom";
import { useNoIndex } from "./noindex";
import { usePanelTitle, useViewportFitCover } from "./head";
import { EnvProvider } from "./EnvContext";
import RequirePapel, { SoPapel, usePainelUser, inicioDoPapel } from "./RequirePapel";
import Layout from "./Layout";
import LeadsPage from "./pages/LeadsPage";
import LeadPage from "./pages/LeadPage";
import AoVivoPage from "./pages/AoVivoPage";
import AnunciosPage from "./pages/AnunciosPage";
import MeusLeadsPage from "./pages/MeusLeadsPage";
import OperacaoPage from "./pages/OperacaoPage";
import AtendimentosPage from "./pages/AtendimentosPage";
import AtendimentoPage from "./pages/AtendimentoPage";
import OcorrenciasPage from "./pages/OcorrenciasPage";
import CorretoresPage from "./pages/CorretoresPage";
import CorretorPage from "./pages/CorretorPage";
import { Empty } from "./pages/parts";

// The funnel brings Recharts: its own chunk, loaded only when the screen opens.
const FunilPage = lazy(() => import("./pages/FunilPage"));

const ADMIN = ["admin"];
const OPERACAO = ["admin", "gestor"];
const CORRETOR = ["corretor"];

// Placeholder until the screens of task 11 exist.
const EmConstrucao = () => <Empty title="Em construção">Esta tela ainda está sendo feita.</Empty>;

const guarded = (papeis, element) => <SoPapel papeis={papeis}>{element}</SoPapel>;

// Home of each role, so `*` and the index never leave a gestor or corretor on an admin screen.
function Inicio() {
  const { papel } = usePainelUser();
  return papel === "admin" ? <LeadsPage /> : <Navigate to={inicioDoPapel(papel)} replace />;
}

export default function PainelApp() {
  useNoIndex();
  usePanelTitle();
  useViewportFitCover();
  return (
    <EnvProvider>
      <RequirePapel>
        <Routes>
          <Route element={<Layout />}>
            <Route index element={<Inicio />} />
            <Route path="leads/:id" element={guarded(ADMIN, <LeadPage />)} />
            <Route path="funil" element={guarded(ADMIN, <Suspense fallback={<p className="text-[14px] text-[#8E8E8E]">Carregando o funil…</p>}><FunilPage /></Suspense>)} />
            <Route path="anuncios" element={guarded(ADMIN, <AnunciosPage />)} />
            <Route path="ao-vivo" element={guarded(ADMIN, <AoVivoPage />)} />
            <Route path="operacao" element={guarded(OPERACAO, <OperacaoPage />)} />
            <Route path="operacao/atendimentos" element={guarded(OPERACAO, <AtendimentosPage />)} />
            <Route path="operacao/atendimentos/:id" element={guarded(OPERACAO, <AtendimentoPage />)} />
            <Route path="operacao/ocorrencias" element={guarded(OPERACAO, <OcorrenciasPage />)} />
            <Route path="operacao/corretores" element={guarded(OPERACAO, <CorretoresPage />)} />
            <Route path="operacao/corretores/:id" element={guarded(OPERACAO, <CorretorPage />)} />
            <Route path="operacao/conhecimento" element={guarded(OPERACAO, <EmConstrucao />)} />
            <Route path="operacao/config" element={guarded(OPERACAO, <EmConstrucao />)} />
            <Route path="meus-leads" element={guarded(CORRETOR, <MeusLeadsPage />)} />
            <Route path="*" element={<Navigate to="/painel" replace />} />
          </Route>
        </Routes>
      </RequirePapel>
    </EnvProvider>
  );
}
