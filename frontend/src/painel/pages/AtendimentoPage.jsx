import React, { useState } from "react";
import { Link, useParams } from "react-router-dom";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ChevronLeft } from "lucide-react";
import { supabase } from "../supabase";
import ConfirmAction from "../ConfirmAction";
import { usePrint, PrintAviso } from "../PrintLink";
import {
  STATUS_LABEL, ORIGEM_LABEL, OCORRENCIA_LABEL, OCORRENCIA_STATUS_LABEL, formatDuracao, paresInteresse, traduzirErro,
} from "../lib/atend";
import { rotuloEvento } from "../lib/atendEventos";
import { formatPhoneBR, formatShortDateTimeBR } from "../lib/format";
import { Panel, LoadError, Empty } from "./parts";

const focusRing = "focus:outline-none focus-visible:ring-2 focus-visible:ring-[#7DB4E8]";
const btnGhost = `inline-flex h-11 items-center justify-center rounded-lg border border-white/15 px-4 text-[14px] font-medium text-[#E8EEF5] transition-colors hover:border-[#7DB4E8] hover:text-white disabled:cursor-not-allowed disabled:opacity-50 md:h-9 ${focusRing}`;
const control = `h-11 w-full rounded-lg border border-white/10 bg-[#061224] px-3 text-[16px] text-[#E8EEF5] [color-scheme:dark] md:h-9 md:text-[13px] ${focusRing}`;
const item = "min-w-0 rounded-xl border border-white/[0.06] bg-[#0A1930]/60 p-4";
const muted = "text-[13px] text-[#B8BEC5]";

// UTMs (coluna jsonb): só valores simples e preenchidos, na ordem em que vieram.
const paresUtm = (utm) => (utm && typeof utm === "object" && !Array.isArray(utm)
  ? Object.entries(utm).filter(([, v]) => v !== null && v !== "" && typeof v !== "object").map(([k, v]) => [k, String(v)])
  : []);

// Every query of the page shares this prefix, so one invalidation reloads the whole screen.
const KEY = "atend_detalhe";
const POLL = { refetchInterval: 20_000, refetchIntervalInBackground: false };

const AT_COLUMNS = "id,status,origem,campanha,empreendimento,utm,prioritario,corretor_id,resumo_ia,interesse,ciclo,entrada_em,distribuicao_iniciada_em,aceito_em,comprovado_em,cliente_respondeu_em,concluido_em,corretor:atend_corretores!corretor_id(nome)";
const COMP_COLUMNS = "id,corretor_id,pedida_em,vence_em,recebida_em,storage_path,arquivo_apagado_em,descricao_ia,resultado_auto,decisao,decidido_em,corretor:atend_corretores(nome)";
const OCO_COLUMNS = "id,corretor_id,tipo,ocorrida_em,prazo_s,tempo_resposta_s,status,observacao,corretor:atend_corretores(nome)";

const ENCERRADOS = ["concluido", "encerrado_auto"];
const PODE_DEVOLVER = ["aceito", "comprovado", "cliente_respondeu", "prioritario"];
const CLIENTE_JA_FALANDO = ["comprovado", "cliente_respondeu"];
const OCORRENCIA_ABERTA = ["registrada", "pendente_revisao"];

const CONVITE_LABEL = { aceitou: "Aceitou", recusou: "Recusou", expirou: "Expirou" };
const AUTO_LABEL = { valido: "Válido", duvidoso: "Duvidoso", invalido: "Inválido" };
const AUTOR_LABEL = { lead: "Cliente", ia: "IA", corretor: "Corretor", sistema: "Sistema", gestor: "Gestor" };

const dt = (iso) => formatShortDateTimeBR(iso) || "—";
const nomeDe = (r) => (r && r.corretor && r.corretor.nome) || "—";

function segundosEntre(de, ate) {
  const a = Date.parse(de);
  const b = Date.parse(ate);
  return Number.isNaN(a) || Number.isNaN(b) ? null : (b - a) / 1000;
}

function Pares({ pares }) {
  if (pares.length === 0) return null;
  return (
    <dl className="mt-3 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]">
      {pares.map(([k, v]) => (
        <React.Fragment key={k}>
          <dt className="text-[#B8BEC5]">{k}</dt>
          <dd className="min-w-0 break-words text-[#F0F5FA]">{v}</dd>
        </React.Fragment>
      ))}
    </dl>
  );
}

// A list section with its own loading, error and empty states: one failing query never takes the page down.
function Secao({ label, q, what, vazio, children }) {
  let body;
  if (q.isPending) body = <p className="px-4 py-6 text-[14px] text-[#B8BEC5] lg:px-5">Carregando…</p>;
  else if (q.isError) body = <LoadError what={what} onRetry={() => q.refetch()} />;
  else if (q.data.length === 0) body = <p className="px-4 py-6 text-[14px] text-[#B8BEC5] lg:px-5">{vazio}</p>;
  else body = <ul className="space-y-3 p-4 lg:px-5">{q.data.map(children)}</ul>;
  return <Panel label={label} title={label} className="mt-4">{body}</Panel>;
}

function Cabecalho({ at }) {
  const carimbos = [
    ["Entrada", at.entrada_em],
    ["Distribuição iniciada", at.distribuicao_iniciada_em],
    ["Aceito", at.aceito_em],
    ["Comprovado", at.comprovado_em],
    ["Cliente respondeu", at.cliente_respondeu_em],
    ["Concluído", at.concluido_em],
  ];
  const pares = paresInteresse(at.interesse);
  const utmPares = paresUtm(at.utm);
  return (
    <Panel label="Atendimento" title="Atendimento" aside={
      <span className="rounded-full bg-[#7DB4E8]/15 px-2.5 py-0.5 text-[12px] font-medium text-[#7DB4E8]">
        {STATUS_LABEL[at.status] || at.status}
      </span>
    }>
      <div className="px-4 pb-4 pt-2 lg:px-5">
        <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[14px]">
          <dt className="text-[#B8BEC5]">Origem</dt>
          <dd className="min-w-0 break-words text-[#F0F5FA]">{ORIGEM_LABEL[at.origem] || at.origem || "—"}</dd>
          <dt className="text-[#B8BEC5]">Campanha</dt>
          <dd className="min-w-0 break-words text-[#F0F5FA]">{at.campanha || "—"}</dd>
          <dt className="text-[#B8BEC5]">Empreendimento</dt>
          <dd className="min-w-0 break-words text-[#F0F5FA]">{at.empreendimento || "—"}</dd>
          {utmPares.map(([k, v]) => (
            <React.Fragment key={k}>
              <dt className="text-[#B8BEC5]">{k}</dt>
              <dd className="min-w-0 break-all text-[#F0F5FA]">{v}</dd>
            </React.Fragment>
          ))}
          <dt className="text-[#B8BEC5]">Corretor</dt>
          <dd className="min-w-0 break-words text-[#F0F5FA]">{nomeDe(at)}</dd>
          {at.prioritario && (
            <>
              <dt className="text-[#B8BEC5]">Prioridade</dt>
              <dd className="text-[#F0C674]">Prioritário</dd>
            </>
          )}
          {carimbos.map(([k, v]) => (
            <React.Fragment key={k}>
              <dt className="text-[#B8BEC5]">{k}</dt>
              <dd className="tabular-nums text-[#F0F5FA]">{dt(v)}</dd>
            </React.Fragment>
          ))}
        </dl>
        <h3 className="mt-4 font-display text-[16px] font-semibold text-white">Interesse e resumo da IA</h3>
        <p className="mt-1 whitespace-pre-line break-words text-[14px] leading-relaxed text-[#F0F5FA]">{at.resumo_ia || "Sem resumo da IA."}</p>
        <Pares pares={pares} />
      </div>
    </Panel>
  );
}

function Cliente({ id }) {
  const q = useQuery({
    queryKey: [KEY, id, "cliente"],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("atend_cliente", { p_atendimento: id });
      if (error) throw error;
      return (data && data[0]) || null;
    },
    ...POLL,
  });
  let body;
  if (q.isPending) body = <p className="text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (q.isError) body = <p className="text-[14px] text-[#F0A8A8]">{traduzirErro(q.error)}</p>;
  else if (!q.data) body = <p className="text-[14px] text-[#B8BEC5]">Sem dados do cliente.</p>;
  else {
    body = (
      <>
        <p className="break-words font-display text-[18px] font-semibold text-white">{q.data.nome || "Cliente"}</p>
        {q.data.telefone && <p className="break-words text-[14px] text-[#B8BEC5]">{formatPhoneBR(q.data.telefone)}</p>}
        {q.data.email && <p className="break-words text-[14px] text-[#B8BEC5]">{q.data.email}</p>}
      </>
    );
  }
  return <Panel label="Cliente" title="Cliente" className="mt-4"><div className="px-4 pb-4 pt-2 lg:px-5">{body}</div></Panel>;
}

function Comprovacao({ c, at, onDecidir }) {
  const print = usePrint(c.storage_path);
  const pares = paresInteresse(c.descricao_ia);
  let estado;
  if (c.decisao) estado = c.decisao === "aprovada" ? "Aprovada" : "Rejeitada";
  else if (c.decidido_em) estado = "Sem efeito";
  else if (c.recebida_em) estado = "Aguardando decisão";
  else estado = "Aguardando o print";
  const podeDecidir = !!c.recebida_em && !c.decisao && !c.decidido_em;
  // The rpc only sends the lead back to the roulette while it is still "aceito" with the same broker.
  const podeRedistribuir = at.status === "aceito" && at.corretor_id === c.corretor_id;
  return (
    <li className={item}>
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <p className="min-w-0 break-words font-display text-[16px] font-semibold text-white">{nomeDe(c)}</p>
        <span className="text-[13px] text-[#7DB4E8]">{estado}</span>
      </div>
      <p className={`mt-1 ${muted}`}>{`Recebida: ${dt(c.recebida_em)}`}</p>
      {c.resultado_auto && (
        <p className="mt-1 text-[14px] text-[#F0F5FA]">{`Resultado automático: ${AUTO_LABEL[c.resultado_auto] || c.resultado_auto}`}</p>
      )}
      <Pares pares={pares} />
      {c.storage_path && (
        <div className="mt-3">
          {c.arquivo_apagado_em ? (
            <p className="text-[14px] text-[#F0A8A8]">O print não está mais disponível.</p>
          ) : (
            <button type="button" onClick={print.abrir} disabled={print.abrindo} className={btnGhost}>Ver print</button>
          )}
          <PrintAviso erro={print.erro} url={print.url} />
        </div>
      )}
      {podeDecidir && (
        <div className="mt-3 flex flex-wrap items-start gap-2">
          <ConfirmAction
            label="Aprovar"
            confirmLabel="Sim, aprovar"
            aviso="Aprovar este print?"
            onConfirm={() => onDecidir(c.id, "aprovada", false)}
          />
          <ConfirmAction
            label="Rejeitar"
            confirmLabel="Sim, rejeitar"
            aviso="Rejeitar este print? Uma ocorrência será registrada para o corretor."
            pedeObs
            obsOpcional
            obsLabel="Observação para o corretor (opcional)"
            onConfirm={(obs) => onDecidir(c.id, "rejeitada", false, obs)}
          />
          {podeRedistribuir && (
            <ConfirmAction
              label="Rejeitar e redistribuir"
              confirmLabel="Sim, rejeitar e redistribuir"
              aviso="Rejeitar este print e passar o lead para outro corretor? Uma ocorrência será registrada para o corretor."
              pedeObs
              obsOpcional
              obsLabel="Observação para o corretor (opcional)"
              onConfirm={(obs) => onDecidir(c.id, "rejeitada", true, obs)}
            />
          )}
        </div>
      )}
    </li>
  );
}

function Ocorrencia({ o, onRevisar }) {
  return (
    <li className={item}>
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <p className="min-w-0 break-words font-display text-[16px] font-semibold text-white">{OCORRENCIA_LABEL[o.tipo] || o.tipo}</p>
        <span className="text-[13px] text-[#7DB4E8]">{OCORRENCIA_STATUS_LABEL[o.status] || o.status}</span>
      </div>
      <p className={`mt-1 break-words ${muted}`}>{`${nomeDe(o)} · ${dt(o.ocorrida_em)}`}</p>
      <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]">
        <dt className="text-[#B8BEC5]">Prazo</dt>
        <dd className="text-[#F0F5FA]">{formatDuracao(o.prazo_s)}</dd>
        <dt className="text-[#B8BEC5]">Tempo de resposta</dt>
        <dd className="text-[#F0F5FA]">{formatDuracao(o.tempo_resposta_s)}</dd>
      </dl>
      {o.observacao && <p className="mt-2 break-words text-[14px] text-[#F0F5FA]">{o.observacao}</p>}
      {OCORRENCIA_ABERTA.includes(o.status) && (
        <div className="mt-3 flex flex-wrap items-start gap-2">
          <ConfirmAction
            label="Confirmar"
            confirmLabel="Sim, confirmar"
            aviso="Confirmar esta ocorrência?"
            onConfirm={() => onRevisar(o.id, "confirmada", null)}
          />
          <ConfirmAction
            label="Descartar"
            confirmLabel="Sim, descartar"
            aviso="Descartar esta ocorrência?"
            pedeObs
            onConfirm={(obs) => onRevisar(o.id, "descartada", obs)}
          />
        </div>
      )}
    </li>
  );
}

function Assumir({ ativos, onAssumir }) {
  const [sel, setSel] = useState("");
  const corretor = ativos.find((c) => c.id === sel);
  return (
    <div className="w-full">
      {ativos.length === 0 ? (
        <>
          <button type="button" disabled className={btnGhost}>Assumir/atribuir</button>
          <p className={`mt-2 ${muted}`}>Não há corretor ativo para receber este atendimento.</p>
        </>
      ) : (
        <>
          <label htmlFor="atend-assumir" className={muted}>Corretor</label>
          <select id="atend-assumir" value={sel} onChange={(e) => setSel(e.target.value)} className={`mt-1 ${control}`}>
            <option value="">Escolha um corretor</option>
            {ativos.map((c) => <option key={c.id} value={c.id}>{c.nome}</option>)}
          </select>
          <div className="mt-2">
            {corretor ? (
              <ConfirmAction
                key={corretor.id}
                label="Assumir/atribuir"
                confirmLabel="Sim, assumir"
                aviso={`Atribuir este atendimento a ${corretor.nome}? Convites e pedidos de print abertos perdem o efeito.`}
                onConfirm={() => onAssumir(corretor.id)}
              />
            ) : (
              <button type="button" disabled className={btnGhost}>Assumir/atribuir</button>
            )}
          </div>
        </>
      )}
    </div>
  );
}

function Acoes({ id, at, chamar }) {
  const q = useQuery({
    queryKey: [KEY, id, "corretores_ativos"],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_corretores").select("id,nome").eq("ativo", true).order("nome", { ascending: true });
      if (error) throw error;
      return data || [];
    },
    ...POLL,
  });
  const temDono = !!at.corretor_id;
  const devolver = temDono && PODE_DEVOLVER.includes(at.status);
  const avisoDevolver = `Devolver este atendimento à roleta? O corretor atual sai e o lead volta como prioritário.${
    CLIENTE_JA_FALANDO.includes(at.status) ? " O cliente pode já estar conversando com este corretor." : ""}`;

  let assumir;
  if (q.isPending) assumir = <p className="text-[14px] text-[#B8BEC5]">Carregando corretores…</p>;
  else if (q.isError) assumir = <LoadError what="os corretores" onRetry={() => q.refetch()} />;
  else assumir = <Assumir ativos={q.data.filter((c) => c.id !== at.corretor_id)} onAssumir={(corretor) => chamar("atend_assumir", { p_atendimento: id, p_corretor: corretor })} />;

  return (
    <Panel label="Ações do atendimento" title="Ações do atendimento" className="mt-4">
      <div className="space-y-3 px-4 pb-4 pt-2 lg:px-5">
        {assumir}
        <div className="flex flex-wrap items-start gap-2">
          {devolver && (
            <ConfirmAction
              label="Devolver à roleta"
              confirmLabel="Sim, devolver"
              aviso={avisoDevolver}
              pedeObs
              onConfirm={(obs) => chamar("atend_devolver_roleta", { p_atendimento: id, p_obs: obs })}
            />
          )}
          {temDono && (
            <ConfirmAction
              label="Registrar falha de atendimento"
              confirmLabel="Sim, registrar"
              aviso="Registrar falha de atendimento para o corretor atual? Isso cria uma ocorrência já confirmada."
              pedeObs
              onConfirm={(obs) => chamar("atend_registrar_falha", { p_atendimento: id, p_obs: obs })}
            />
          )}
        </div>
      </div>
    </Panel>
  );
}

export default function AtendimentoPage() {
  const { id } = useParams();
  const qc = useQueryClient();
  const [aviso, setAviso] = useState("");
  const lista = (parte, tabela, colunas, ordem, filtro = "atendimento_id") => ({
    queryKey: [KEY, id, parte],
    queryFn: async () => {
      const { data, error } = await supabase.from(tabela).select(colunas).eq(filtro, id).order(ordem, { ascending: true });
      if (error) throw error;
      return data || [];
    },
    ...POLL,
  });

  const atendimento = useQuery({
    queryKey: [KEY, id, "atendimento"],
    queryFn: async () => {
      const { data, error } = await supabase.from("atend_atendimentos").select(AT_COLUMNS).eq("id", id).maybeSingle();
      if (error) throw error;
      return data || null;
    },
    ...POLL,
  });
  const eventos = useQuery(lista("eventos", "atend_eventos", "id,tipo,ator,dados,criado_em", "criado_em"));
  const convites = useQuery(lista("convites", "atend_convites", "id,corretor_id,ciclo,enviado_em,respondido_em,resultado,corretor:atend_corretores(nome)", "enviado_em"));
  const comprovacoes = useQuery(lista("comprovacoes", "atend_comprovacoes", COMP_COLUMNS, "pedida_em"));
  const ocorrencias = useQuery(lista("ocorrencias", "atend_ocorrencias", OCO_COLUMNS, "ocorrida_em"));
  const mensagens = useQuery(lista("mensagens", "atend_mensagens", "id,direcao,autor,tipo,texto,criado_em", "criado_em"));

  // Runs an rpc, then reloads every query of the page, also after a failure: a "race" error
  // (another manager acted first) means the screen is stale. Throws so ConfirmAction shows the error.
  // The message also lives here, not only in ConfirmAction: the reload can remove the very button that failed.
  const chamar = async (name, args) => {
    setAviso("");
    const { data, error } = await supabase.rpc(name, args);
    await qc.invalidateQueries({ queryKey: [KEY, id] });
    if (error) {
      setAviso(traduzirErro(error));
      throw error;
    }
    return data;
  };
  const decidir = async (comprovacao, decisao, redistribuir, obs) => {
    const r = await chamar("atend_revisar_comprovacao", { p_comprovacao: comprovacao, p_decisao: decisao, p_redistribuir: redistribuir, p_obs: obs || null });
    // The rpc answers "already decided" as data, not as an error.
    if (r && r.ja_decidida) {
      const erro = Object.assign(new Error("atend_revisar_comprovacao: comprovacao ja decidida"), { code: "22023" });
      setAviso(traduzirErro(erro));
      throw erro;
    }
    if (redistribuir && r && r.redistribuido === false) {
      setAviso("O print foi rejeitado, mas o lead não foi redistribuído: o atendimento mudou.");
    }
  };
  const revisar = (ocorrencia, status, obs) => chamar("atend_revisar_ocorrencia", { p_ocorrencia: ocorrencia, p_status: status, p_obs: obs });

  const voltar = (
    <Link to="/painel/operacao/atendimentos" className={`inline-flex items-center gap-1.5 rounded text-[13px] font-medium text-[#7DB4E8] hover:text-white ${focusRing}`}>
      <ChevronLeft className="h-4 w-4" aria-hidden="true" />
      Atendimentos
    </Link>
  );

  let corpo;
  if (atendimento.isPending) corpo = <p className="px-4 py-8 text-[14px] text-[#B8BEC5]">Carregando…</p>;
  else if (atendimento.isError) corpo = <LoadError what="o atendimento" onRetry={() => atendimento.refetch()} />;
  else if (!atendimento.data) corpo = <Empty title="Atendimento não encontrado.">Ele pode ter sido removido ou o endereço está incorreto.</Empty>;
  else {
    const at = atendimento.data;
    corpo = (
      <>
        {aviso && (
          <div role="alert" data-testid="aviso-acao" className="mt-4 flex items-start justify-between gap-3 rounded-lg border border-[#F0A8A8]/30 bg-[#F0A8A8]/10 px-3 py-2 text-[14px] text-[#F0A8A8]">
            <p className="min-w-0 break-words">{aviso}</p>
            <button type="button" onClick={() => setAviso("")} className={`shrink-0 rounded px-2 py-1 text-[13px] font-medium text-[#E8EEF5] hover:text-white ${focusRing}`}>Fechar aviso</button>
          </div>
        )}
        <Cabecalho at={at} />
        <Cliente id={id} />
        <Secao label="Linha do tempo" q={eventos} what="a linha do tempo" vazio="Nenhum evento.">
          {(e) => (
            <li key={e.id} className="flex min-w-0 flex-wrap items-baseline gap-x-3 gap-y-0.5 text-[14px]">
              <span className="w-24 shrink-0 tabular-nums text-[13px] text-[#B8BEC5]">{dt(e.criado_em)}</span>
              <span className="min-w-0 break-words text-[#F0F5FA]">{rotuloEvento(e.tipo, e.dados, e.ator)}</span>
            </li>
          )}
        </Secao>
        <Secao label="Convites" q={convites} what="os convites" vazio="Nenhum convite.">
          {(v) => (
            <li key={v.id} className={item}>
              <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
                <p className="min-w-0 break-words font-display text-[16px] font-semibold text-white">{nomeDe(v)}</p>
                <span className="text-[13px] text-[#7DB4E8]">{CONVITE_LABEL[v.resultado] || "Aguardando resposta"}</span>
              </div>
              <p className={`mt-1 ${muted}`}>{`Ciclo ${v.ciclo} · Enviado ${dt(v.enviado_em)}`}</p>
              {(v.resultado === "aceitou" || v.resultado === "recusou") && v.respondido_em && (
                <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]">
                  <dt className="text-[#B8BEC5]">Tempo de resposta</dt>
                  <dd className="text-[#F0F5FA]">{formatDuracao(segundosEntre(v.enviado_em, v.respondido_em))}</dd>
                </dl>
              )}
            </li>
          )}
        </Secao>
        <Secao label="Comprovações" q={comprovacoes} what="as comprovações" vazio="Nenhuma comprovação.">
          {(c) => <Comprovacao key={c.id} c={c} at={at} onDecidir={decidir} />}
        </Secao>
        <Secao label="Ocorrências" q={ocorrencias} what="as ocorrências" vazio="Nenhuma ocorrência.">
          {(o) => <Ocorrencia key={o.id} o={o} onRevisar={revisar} />}
        </Secao>
        <Secao label="Conversa" q={mensagens} what="a conversa" vazio="Nenhuma mensagem.">
          {(m) => (
            <li key={m.id} className={`${item} ${m.direcao === "saida" ? "border-[#7DB4E8]/20" : ""}`}>
              <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
                <span className="text-[13px] font-medium text-[#7DB4E8]">{AUTOR_LABEL[m.autor] || m.autor}</span>
                <span className={`tabular-nums ${muted}`}>{dt(m.criado_em)}</span>
              </div>
              <p className="mt-1 whitespace-pre-line break-words text-[14px] text-[#F0F5FA]">{m.texto || `[${m.tipo}]`}</p>
            </li>
          )}
        </Secao>
        {!ENCERRADOS.includes(at.status) && <Acoes id={id} at={at} chamar={chamar} />}
      </>
    );
  }

  return (
    <div className="mx-auto w-full max-w-3xl pb-8">
      {voltar}
      <h1 className="mt-2 font-display text-[26px] font-semibold text-white">Detalhe do atendimento</h1>
      {corpo}
    </div>
  );
}
