// Único lugar de configuração do site (endereços, destinos e conexão pública com o banco).
// Nada secreto fica aqui: a chave abaixo é a chave PÚBLICA (publishable) do Supabase, feita para ir ao navegador.
// Quem protege os dados são as regras do banco (RLS e funções), não o sigilo desta chave.
window.ZWAY_CONFIG = {
  siteUrl: 'https://zway.com.br',                       // endereço oficial do site (www.zway.com.br redireciona para ele)
  instagramUrl: 'https://www.instagram.com/zway.community/',
  joinUrl: 'lancamento.html',                           // "Fazer parte da comunidade" leva à página de lançamento
  participantUrl: null,
  participantAreaEnabled: false,                        // false = "Sou participante" mostra "em breve" (o protótipo NÃO vai ao ar)
  supabaseUrl: 'https://ldjobmqbfwctgnqarsjt.supabase.co',
  supabaseKey: 'sb_publishable_KMD8sfx_RLsWNFKOYr7Mvg_18UuR6IG'
};
