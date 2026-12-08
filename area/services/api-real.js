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
