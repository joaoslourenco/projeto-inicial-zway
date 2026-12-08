// Único lugar de configuração do site (endereços, destinos e conexão pública com o banco).
// Nada secreto fica aqui: a chave abaixo é a chave PÚBLICA (publishable) do Supabase, feita para ir ao navegador.
// Quem protege os dados são as regras do banco (RLS e funções), não o sigilo desta chave.
// Ambientes do banco. Para trocar de projeto, mude SÓ a linha AMBIENTE abaixo (nenhum outro arquivo muda).
// As chaves daqui são as PÚBLICAS (publishable). A chave secreta (service_role/secret) NUNCA entra neste repositório.
const AMBIENTES = {
  producao: {
    supabaseUrl: 'https://ldjobmqbfwctgnqarsjt.supabase.co',
    supabaseKey: 'sb_publishable_KMD8sfx_RLsWNFKOYr7Mvg_18UuR6IG'
  },
  teste: {                       // projeto "zway-teste" (pode ser bagunçado e recriado)
    supabaseUrl: 'https://wgvtnrbacczdpbptdtai.supabase.co',
    supabaseKey: 'sb_publishable_dnOvDnFQYdjlkUnAZNcdAQ_dJIyGoXs'
  }
};
const AMBIENTE = 'producao';     // 'producao' ou 'teste'. O que vai para o ar (main) deve estar sempre em 'producao'.

window.ZWAY_CONFIG = {
  ambiente: AMBIENTE,
  siteUrl: 'https://zway.com.br',                       // endereço oficial do site (www.zway.com.br redireciona para ele)
  instagramUrl: 'https://www.instagram.com/zway.community/',
  joinUrl: 'lancamento.html',                           // "Fazer parte da comunidade" leva à página de lançamento
  participantUrl: 'area/index.html',
  areaPublica: true,                                    // true = área aberta ao público: sempre em modo real, sem demonstração
  participantAreaEnabled: true,                         // false = "Sou participante" mostra "em breve" (o protótipo NÃO vai ao ar)
  supabaseUrl: AMBIENTES[AMBIENTE].supabaseUrl,
  supabaseKey: AMBIENTES[AMBIENTE].supabaseKey
};
