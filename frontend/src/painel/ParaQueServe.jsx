// Uma frase por tela dizendo para que ela serve, logo abaixo do título.
export const PARA_QUE_SERVE = {
  leads: "Lista todos os contatos que chegaram pelo formulário e pelo WhatsApp do site, com origem e campanha. Abra um lead para ver o caminho dele até o contato.",
  funil: "Mostra quantas visitas viraram clique e lead, e quais campanhas trouxeram cada um. Serve para ver de onde vêm os leads e em que etapa eles se perdem.",
  anuncios: "Junta o investimento, os cliques e as palavras-chave do Google Ads com os leads que chegaram. Serve para saber quanto custa cada lead e onde vale investir mais.",
  aoVivo: "Mostra quem está na página agora. Serve para acompanhar em tempo real o efeito de um anúncio ou de uma mudança no site.",
  operacao: "Resumo da distribuição de leads: quantos chegaram, foram aceitos e comprovados, e o que precisa da sua ação agora: leads prioritários, prints para revisar, ocorrências e perguntas sem resposta.",
  atendimentos: "Todos os leads que a IA atendeu e distribuiu, com o status de cada um. Abra um atendimento para ver o histórico completo, atribuir a um corretor ou devolver à roleta.",
  ocorrencias: "Registro das falhas dos corretores: convite não aceito, recusa, print não enviado ou inválido. Serve para revisar cada caso e confirmar ou descartar.",
  corretores: "Cadastro de quem recebe leads: nome, WhatsApp, ordem na roleta e horários. Só corretores ativos entram no rodízio.",
  conhecimento: "Documentos que a IA usa para responder os clientes e as perguntas que ela não soube responder. Responda uma pergunta aqui e a IA passa a saber.",
  config: "Regras da operação: horário em que a roleta funciona, prazos de aceite e de print, e os WhatsApp dos gestores que recebem os alertas.",
  meusLeads: "Seus leads recebidos pela roleta. Veja os dados do cliente, acompanhe se o seu print foi aceito e marque quando o cliente responder ou o atendimento terminar. O print continua sendo enviado pelo WhatsApp da Espontone.",
};

export default function ParaQueServe({ tela, className = "" }) {
  return (
    <p data-testid="para-que-serve" className={`max-w-prose text-[14px] leading-relaxed text-[#B8BEC5] ${className}`}>
      <span className="font-medium text-[#E8EEF5]">Para que serve: </span>
      {PARA_QUE_SERVE[tela]}
    </p>
  );
}
