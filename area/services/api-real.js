// Implementação REAL (Supabase) da camada de dados — corte 1: login, cadastro por convite, recuperação de senha,
// acesso (plano/ativo/inativo), perfil básico e gestão de acessos, pré-cadastros e códigos de indicação.
// O que não está aqui responde "em breve" na fachada (api.js). As regras de verdade moram no banco (RLS + funções).

import * as sb from './supabase.js';

const num = v => (v == null ? v : Number(v));

// ---------------------------------------------------------------- sessão
export async function getSessao() {
  if (!sb.temSessao()) return null;
  const u = sb.usuarioAuth();
  let id = u?.id;
  if (!id) {
    // sessão vinda de link de e-mail: o usuário ainda não foi lido
    const r = await sb.selecionar('membros', 'select=id&limit=1').catch(() => []);
    id = r[0]?.id;
  }
  if (!id) return null;
  const [linhas, acesso] = await Promise.all([
    sb.selecionar('membros', `id=eq.${encodeURIComponent(id)}&select=*`),
    sb.rpc('meu_acesso')
  ]);
  let m = linhas[0];
  // Conta sem acesso ativo: o banco não deixa ler a lista de membros (nem a própria linha). Mostramos só o essencial,
  // com o nome vindo do cadastro (metadados do login).
  if (!m && acesso && acesso.status !== 'ativo' && !acesso.gestor) {
    m = { id, nome: u?.user_metadata?.nome ?? 'participante', papel: 'membro', ativo: true, interesses: [], estuda_ou_faz: '', construindo_agora: '', link_social: null };
  }
  if (!m) return null;
  return { ...m, email: u?.email ?? '', acesso };
}

export const entrar = async (email, senha) => {
  if (!String(email ?? '').trim()) throw new Error('Informe o e-mail.');
  if (!String(senha ?? '')) throw new Error('Informe a senha.');
  await sb.entrar(email, senha);
  const s = await getSessao();
  if (!s) { await sb.sair(); throw new Error('Sua conta ainda não está pronta. Fale com a equipe.'); }
  return s;
};
export const sair = () => sb.sair();
export const cadastrar = args => sb.cadastrar(args);
export const pedirRecuperacao = (email, voltarPara) => sb.pedirRecuperacao(email, voltarPara);
export const definirNovaSenha = senha => sb.definirNovaSenha(senha);
export const consumirLinkDeAutenticacao = () => sb.consumirLinkDeAutenticacao();
export const ambiente = () => sb.ambiente();

// ---------------------------------------------------------------- o próprio membro
export const getMeuResumo = async () => {
  const [acesso, desconto, selos, link] = await Promise.all([
    sb.rpc('meu_acesso'), sb.rpc('meu_desconto').catch(() => null), sb.rpc('meus_selos').catch(() => null), sb.rpc('meu_link_indicacao').catch(() => null)
  ]);
  return { acesso, desconto, selos: selos?.selos ?? [], codigo_indicacao: link?.codigo ?? null };
};
export const getMembro = async id => {
  const l = await sb.selecionar('membros', `id=eq.${encodeURIComponent(id)}&select=*`);
  if (!l[0]) throw new Error('Membro não encontrado.');
  return l[0];
};
export const atualizarPerfil = async dados => ({ membro: await sb.rpc('atualizar_meu_perfil', { p_dados: dados }) });
export const excluirMinhaConta = async () => { await sb.rpc('excluir_minha_conta'); await sb.sair(); };

// ---------------------------------------------------------------- gestão (o banco confere se quem chama é gestor)
export const listarAcessos = () => sb.rpc('listar_acessos');
export const definirAcesso = (membro, dados) => sb.rpc('definir_acesso', { p_membro: membro, p_dados: dados });
export const listarPreCadastros = status => sb.rpc('listar_pre_cadastros', { p_status: status ?? null });
export const ativarPreCadastro = ({ id, plano, oferta = true, dias = 30 }) =>
  sb.rpc('ativar_pre_cadastro', { p_id: id, p_plano: plano, p_oferta_lancamento: oferta, p_validade_dias: num(dias) });
export const descartarPreCadastro = (id, motivo) => sb.rpc('descartar_pre_cadastro', { p_id: id, p_motivo: motivo });
export const listarCodigosIndicacao = () => sb.rpc('listar_codigos_indicacao');
export const criarCodigoIndicacao = dados => sb.rpc('criar_codigo_indicacao', { p_dados: dados });
export const definirCodigoIndicacaoAtivo = (id, ativo) => sb.rpc('definir_codigo_indicacao_ativo', { p_codigo: id, p_ativo: ativo });
export const listarEmbaixadores = () => sb.rpc('listar_embaixadores');
export const designarEmbaixador = (membro, motivo) => sb.rpc('designar_embaixador', { p_membro: membro, p_motivo: motivo ?? null });
export const encerrarEmbaixador = (membro, motivo) => sb.rpc('encerrar_embaixador', { p_membro: membro, p_motivo: motivo });

export const criarConvite = (usos, descricao) => sb.rpc('criar_convite', { p_limite_usos: usos, p_descricao: descricao ?? '' });

// ============================================================================
// CORTE 2: eventos, presenças, check-in, pontos e ranking (funções do banco 0202)
// ============================================================================
const ISO = v => { const d = new Date(v); if (Number.isNaN(d.getTime())) throw new Error('Informe a data e o horário de início e de fim.'); return d.toISOString(); };

export const getEventos = () => sb.rpc('get_eventos');
export const getEvento = id => sb.rpc('get_evento', { p_evento: id });
export const salvarEvento = d => {
  const corpo = { titulo: d.titulo, tipo: d.tipo, inicio: ISO(d.inicio), fim: ISO(d.fim), local: d.local ?? '', descricao: d.descricao ?? '',
    pontos: Number(d.pontos), vagas: d.vagas === '' || d.vagas == null ? null : Number(d.vagas) };
  if (d.id) corpo.id = d.id;
  return sb.rpc('salvar_evento', { p_dados: corpo });
};
export const cancelarEvento = (id, motivo) => sb.rpc('cancelar_evento', { p_evento: id, p_motivo: motivo ?? '' });
export const confirmarPresenca = id => sb.rpc('confirmar_presenca', { p_evento: id }).then(() => getEvento(id));
export const cancelarPresenca = id => sb.rpc('cancelar_presenca', { p_evento: id }).then(() => getEvento(id));
export const getPresencas = id => sb.rpc('get_presencas', { p_evento: id });
export const fazerCheckIn = (evento, membro) => sb.rpc('fazer_checkin', { p_evento: evento, p_membro: membro });
export const desfazerCheckIn = (evento, membro) => sb.rpc('desfazer_checkin', { p_evento: evento, p_membro: membro });

export const getMembros = () => sb.selecionar('membros', 'select=id,nome,papel,foto_path,ativo&ativo=eq.true&order=nome.asc');
export const getTemporada = async () => {
  const t = await sb.rpc('get_temporada');
  if (t) return t;
  const agora = new Date().toISOString();
  return { id: null, sem_temporada: true, nome: 'Nenhuma temporada ativa', inicio: agora, fim: agora, encerrada: false, dias_restantes: 0, dias_total: 0, progresso: 0, premios: [] };
};
export const criarTemporada = d => sb.rpc('criar_temporada', { p_dados: { nome: d.nome, inicio: ISO(d.inicio), fim: ISO(d.fim), premios: d.premios ?? [] } });
export const getExtrato = membro => sb.rpc('get_extrato', { p_membro: membro ?? null });
export const getRanking = (escopo = 'temporada') => sb.rpc('get_ranking', { p_escopo: escopo });
export const lancarPontos = d => sb.rpc('lancar_pontos', { p_dados: d });
export const estornarLancamento = (id, motivo) => sb.rpc('estornar_lancamento', { p_lancamento: id, p_motivo: motivo ?? '' });

// Regras e níveis de pontos ainda não existem no banco (fase 3): o modo real usa só o essencial.
export const getRegrasPontos = async () => [];
export const getNiveis = async () => [];
export const getLivros = async () => [];

// Resumo do próprio membro: total (soma do extrato), pontos e posição na temporada.
export async function getResumoPontos(membro) {
  const [extrato, ranking, sessao] = await Promise.all([getExtrato(membro), getRanking('temporada'), getSessao()]);
  const total = extrato.reduce((s, l) => s + l.pontos, 0);
  const alvo = membro ?? sessao?.id;
  const eu = ranking.find(r => r.membro.id === alvo);
  return { total, temporada: eu?.pontos ?? 0, posicao_temporada: eu?.posicao ?? null, membros_no_ranking: ranking.length };
}
