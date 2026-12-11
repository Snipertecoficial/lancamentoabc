import React, { useState } from "react";
import { abrirPrint } from "./lib/print";

const PRINT_MSG = {
  indisponivel: "O print não está mais disponível.",
  falha: "Não foi possível abrir o print.",
};

// "Ver print" behaviour shared by the broker and manager screens: signed link in a new tab, with the link
// offered on screen when the browser blocks the pop-up. -> { abrir, abrindo, erro, url }
export function usePrint(path) {
  const [erro, setErro] = useState("");
  const [url, setUrl] = useState("");
  const [abrindo, setAbrindo] = useState(false);

  const abrir = async () => {
    if (abrindo) return;
    setAbrindo(true);
    setErro("");
    setUrl("");
    const r = await abrirPrint(path);
    setAbrindo(false);
    if (r.url) {
      // Blocked pop-ups (mobile Safari, in-app browsers) return null: offer the link instead.
      // "noopener" would make window.open return null even on success, so detach the opener by hand.
      const w = window.open(r.url, "_blank");
      if (w) w.opener = null;
      else { setErro(PRINT_MSG.falha); setUrl(r.url); }
    } else setErro(PRINT_MSG[r.erro] || PRINT_MSG.falha);
  };

  return { abrir, abrindo, erro, url };
}

export function PrintAviso({ erro, url }) {
  if (!erro) return null;
  return (
    <p role="status" className="mt-2 text-[14px] text-[#F0A8A8]">
      {erro}
      {url && <> <a href={url} target="_blank" rel="noopener noreferrer" className="font-medium text-[#7DB4E8] underline">Abrir print</a></>}
    </p>
  );
}
