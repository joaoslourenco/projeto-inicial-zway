// Fachada da camada de dados da área de participantes.
// As telas importam SÓ este arquivo. Ele escolhe a implementação:
//   * demonstração (padrão): api-demo.js, dados fictícios no navegador;
//   * real: api-real.js, conversa com o Supabase (login de verdade, gestão de acessos e pré-cadastros).
// O modo real liga com  area/index.html?modo=real  (fica lembrado nesta aba). Sem isso, tudo segue como demonstração.
// Funções que ainda não existem no modo real (eventos, pontos, ranking etc. = corte 2) respondem "em breve",
// NUNCA com dados fictícios: misturar demo com dados reais enganaria quem usa.

const consulta = new URLSearchParams(globalThis.location?.search ?? '');
// Área aberta ao público (config.js: areaPublica = true): SEMPRE real. Nada de demonstração, nem por ?modo=demo nem por memória da aba.
const PUBLICA = globalThis.ZWAY_CONFIG?.areaPublica === true;
if (!PUBLICA && consulta.get('modo') === 'real') { try { globalThis.sessionStorage?.setItem('zway_modo', 'real'); } catch { /* sem armazenamento */ } }
if (!PUBLICA && consulta.get('modo') === 'demo') { try { globalThis.sessionStorage?.removeItem('zway_modo'); } catch { /* idem */ } }
let guardado = null;
try { guardado = globalThis.sessionStorage?.getItem('zway_modo'); } catch { /* idem */ }
export const MODO = PUBLICA || ((consulta.get('modo') === 'real' || guardado === 'real') && consulta.get('modo') !== 'demo') ? 'real' : 'demo';

// A demonstração só é carregada no modo demo (no site público os arquivos dela nem são enviados ao servidor).
const demo = MODO === 'demo' ? await import('./api-demo.js') : null;
const real = MODO === 'real' ? await import('./api-real.js') : null;

const embreve = nome => () => Promise.reject(new Error('Esta função chega na próxima etapa (corte 2) e ainda não está disponível com dados reais.'));
const pegar = nome => MODO === 'real' ? (real[nome] ?? embreve(nome)) : demo[nome];

export const getSessao = (...a) => pegar('getSessao')(...a);
export const entrar = (...a) => pegar('entrar')(...a);
export const sair = (...a) => pegar('sair')(...a);
export const restaurarDemonstracao = (...a) => pegar('restaurarDemonstracao')(...a);
export const getMembros = (...a) => pegar('getMembros')(...a);
export const getMembro = (...a) => pegar('getMembro')(...a);
export const getDiretorio = (...a) => pegar('getDiretorio')(...a);
export const getPerfil = (...a) => pegar('getPerfil')(...a);
export const atualizarPerfil = (...a) => pegar('atualizarPerfil')(...a);
export const atualizarConta = (...a) => pegar('atualizarConta')(...a);
export const getEventos = (...a) => pegar('getEventos')(...a);
export const getEvento = (...a) => pegar('getEvento')(...a);
export const salvarEvento = (...a) => pegar('salvarEvento')(...a);
export const confirmarPresenca = (...a) => pegar('confirmarPresenca')(...a);
export const cancelarPresenca = (...a) => pegar('cancelarPresenca')(...a);
export const getPresencas = (...a) => pegar('getPresencas')(...a);
export const fazerCheckIn = (...a) => pegar('fazerCheckIn')(...a);
export const desfazerCheckIn = (...a) => pegar('desfazerCheckIn')(...a);
export const getRegrasPontos = (...a) => pegar('getRegrasPontos')(...a);
export const salvarRegraPontos = (...a) => pegar('salvarRegraPontos')(...a);
export const getNiveis = (...a) => pegar('getNiveis')(...a);
export const salvarNiveis = (...a) => pegar('salvarNiveis')(...a);
export const getTemporada = (...a) => pegar('getTemporada')(...a);
export const lancarPontos = (...a) => pegar('lancarPontos')(...a);
export const estornarLancamento = (...a) => pegar('estornarLancamento')(...a);
export const getExtrato = (...a) => pegar('getExtrato')(...a);
export const getRanking = (...a) => pegar('getRanking')(...a);
export const getResumoPontos = (...a) => pegar('getResumoPontos')(...a);
export const getConquistas = (...a) => pegar('getConquistas')(...a);
export const getDesafios = (...a) => pegar('getDesafios')(...a);
export const getDesafioAtual = (...a) => pegar('getDesafioAtual')(...a);
export const marcarCriterio = (...a) => pegar('marcarCriterio')(...a);
export const getProgressoDesafio = (...a) => pegar('getProgressoDesafio')(...a);
export const salvarDesafio = (...a) => pegar('salvarDesafio')(...a);
export const encerrarDesafio = (...a) => pegar('encerrarDesafio')(...a);
export const confirmarDesafio = (...a) => pegar('confirmarDesafio')(...a);
export const getLivros = (...a) => pegar('getLivros')(...a);
export const getLivroDoMes = (...a) => pegar('getLivroDoMes')(...a);
export const getMeusLivros = (...a) => pegar('getMeusLivros')(...a);
export const marcarLivro = (...a) => pegar('marcarLivro')(...a);
export const getIndicacoes = (...a) => pegar('getIndicacoes')(...a);
export const indicarLivro = (...a) => pegar('indicarLivro')(...a);
export const decidirIndicacao = (...a) => pegar('decidirIndicacao')(...a);
export const salvarIndicacaoMidia = (...a) => pegar('salvarIndicacaoMidia')(...a);
export const removerIndicacao = (...a) => pegar('removerIndicacao')(...a);
export const definirLivroDoMes = (...a) => pegar('definirLivroDoMes')(...a);
export const getConclusoesPendentes = (...a) => pegar('getConclusoesPendentes')(...a);
export const confirmarConclusaoLivro = (...a) => pegar('confirmarConclusaoLivro')(...a);
export const getPublicacoes = (...a) => pegar('getPublicacoes')(...a);
export const getComentarios = (...a) => pegar('getComentarios')(...a);
export const curtirPost = (...a) => pegar('curtirPost')(...a);
export const comentarPost = (...a) => pegar('comentarPost')(...a);
export const publicarPost = (...a) => pegar('publicarPost')(...a);
export const excluirPost = (...a) => pegar('excluirPost')(...a);
export const getFeedbacksDosEventos = (...a) => pegar('getFeedbacksDosEventos')(...a);
export const enviarFeedback = (...a) => pegar('enviarFeedback')(...a);
export const getFeedbacksGerais = (...a) => pegar('getFeedbacksGerais')(...a);
export const enviarFeedbackGeral = (...a) => pegar('enviarFeedbackGeral')(...a);
export const getTodosFeedbacks = (...a) => pegar('getTodosFeedbacks')(...a);
export const getIndicadores = (...a) => pegar('getIndicadores')(...a);


// Só existem no modo real (painel de gestão com dados reais). Na demonstração respondem "não disponível".
const soReal = nome => (...a) => MODO === 'real' && real?.[nome] ? real[nome](...a) : Promise.reject(new Error('Disponível só com dados reais.'));
export const criarTemporada = soReal('criarTemporada');
export const cancelarEvento = soReal('cancelarEvento');
export const criarConvite = soReal('criarConvite');
