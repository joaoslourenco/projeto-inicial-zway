// Ponto de entrada da área de participantes: sessão, roteador por hash e estrutura (shell) das telas.
// Rotas por hash (#/calendario) porque o GitHub Pages não tem fallback para aplicações de página única.

import * as api from '../services/api.js';
import { MODO } from '../services/api.js';
import { $, $$, esc, avatar, icone, abrirSheet, fecharSheet, toast, carregandoHtml, erroHtml } from './ui.js';

// Cada rota aponta para um módulo em screens/. As telas ainda não construídas usam "embreve".
const ROTAS = {
  inicio:       { rotulo: 'Início',                 tela: 'inicio' },
  calendario:   { rotulo: 'Calendário',             tela: 'calendario' },
  cultura:      { rotulo: 'Cultura',                tela: 'cultura' },
  conhecimento: { rotulo: 'Campo do Conhecimento',  tela: 'conhecimento' },
  membros:      { rotulo: 'Membros',                tela: 'membros' },
  ranking:      { rotulo: 'Ranking',                tela: 'ranking' },
  pontos:       { rotulo: 'Pontos e Recompensas',   tela: 'pontos' },
  feedback:     { rotulo: 'Feedback',               tela: 'feedback' },
  config:       { rotulo: 'Configurações',          tela: 'config' },
  gestao:       { rotulo: 'Painel de gestão',       tela: 'gestao', gestor: true }
};

// Modo REAL: só o que já funciona com dados de verdade (cortes 1 e 2: acesso, eventos, check-in, pontos, ranking). Cultura, conhecimento, membros e feedback chegam depois.
const REAL = MODO === 'real';
if (REAL) {
  for (const nome of Object.keys(ROTAS)) if (!['inicio', 'calendario', 'ranking', 'pontos', 'config', 'gestao'].includes(nome)) delete ROTAS[nome];
  ROTAS.inicio.tela = 'inicio-real';
  ROTAS.pontos.tela = 'pontos-real';
  ROTAS.config.tela = 'config-real';
}
const SUFIXO = REAL ? '' : ' (demonstração)';

// Barra inferior (celular): 5 atalhos + "Mais". No computador, tudo aparece no menu lateral.
const NAV_PRINCIPAL = REAL
  ? [{ rota: 'inicio', rotulo: 'Início' }, { rota: 'calendario', rotulo: 'Calendário' }, { rota: 'ranking', rotulo: 'Ranking' }, { rota: 'pontos', rotulo: 'Pontos' }, { rota: 'config', rotulo: 'Configurações' }]
  : [
    { rota: 'inicio', rotulo: 'Início' }, { rota: 'calendario', rotulo: 'Calendário' },
    { rota: 'cultura', rotulo: 'Cultura' }, { rota: 'conhecimento', rotulo: 'Conhecimento' },
    { rota: 'membros', rotulo: 'Membros' }
  ];
const NAV_MAIS = REAL
  ? [{ rota: 'gestao', rotulo: 'Gestão', gestor: true }]
  : [
    { rota: 'ranking', rotulo: 'Ranking' }, { rota: 'pontos', rotulo: 'Pontos e Recompensas' },
    { rota: 'feedback', rotulo: 'Feedback' }, { rota: 'config', rotulo: 'Configurações' },
    { rota: 'gestao', rotulo: 'Gestão', gestor: true }
  ];

let sessao = null;
let shellMontado = false;

const ctx = {
  get sessao() { return sessao; },
  rotas: ROTAS,
  toast,
  atualizarPontos,
  recarregarSessao
};

// Depois de mudar os dados da conta (ou restaurar a demonstração): relê a sessão e refaz a tela.
async function recarregarSessao() {
  try { sessao = await api.getSessao(); } catch { sessao = null; }
  shellMontado = false;
  await rotear();
}

// ---------- sessão ----------
async function sair() {
  await api.sair();
  sessao = null;
  shellMontado = false;
  fecharSheet();
  if (location.hash === '#/login') rotear(); else location.hash = '#/login';
}

document.addEventListener('click', e => {
  if (e.target.closest('[data-sair]')) { e.preventDefault(); sair(); }
  if (e.target.closest('[data-abrir-mais]')) abrirMais();
  if (e.target.closest('.sheet a[href^="#/"]')) fecharSheet();
});

// ---------- estrutura (shell) ----------
const itensVisiveis = lista => lista.filter(i => !i.gestor || sessao.papel === 'gestor');
const link = (i, classe) => `<a class="${classe}" href="#/${i.rota}" data-rota="${i.rota}">${icone(i.rota)}<span>${esc(i.rotulo)}</span></a>`;

function montarShell() {
  const todos = [...NAV_PRINCIPAL, ...itensVisiveis(NAV_MAIS)];
  $('#app').innerHTML = `
    <a class="skip" href="#tela">Pular para o conteúdo</a>
    <aside class="sidebar" aria-label="Menu da área de participantes">
      <a class="brand" href="#/inicio" aria-label="ZWAY — início da área"><img src="../assets/zway-logo.svg" alt="ZWAY"><span>PARTICIPANTES</span></a>
      <nav class="sidebar-nav" aria-label="Seções">${todos.map(i => link(i, 'nav-item')).join('')}</nav>
      <div class="sidebar-rodape">
        <div class="usuario">${avatar(sessao)}<div><strong>${esc(sessao.nome)}</strong><span class="mono">${sessao.papel === 'gestor' ? 'GESTOR' : 'MEMBRO'}</span></div></div>
        <a class="nav-item" href="../index.html">${icone('voltar')}<span>Voltar ao site</span></a>
        <button class="nav-item" data-sair>${icone('sair')}<span>Sair</span></button>
      </div>
    </aside>
    <div class="app-corpo">
      <header class="app-header">
        <a class="brand brand-mobile" href="#/inicio" aria-label="ZWAY — início da área"><img src="../assets/zway-logo.svg" alt="ZWAY"></a>
        <a class="chip-pontos" id="chip-pontos" href="#/pontos" aria-label="Seus pontos"></a>
        <a class="header-avatar" href="#/config" aria-label="Configurações da conta">${avatar(sessao)}</a>
      </header>
      <main id="tela" class="app-main" tabindex="-1"></main>
    </div>
    <nav class="bottom-nav" aria-label="Navegação principal">
      ${NAV_PRINCIPAL.map(i => link(i, 'bottom-item')).join('')}
      <button class="bottom-item" data-abrir-mais aria-haspopup="dialog" data-rota-mais>${icone('mais')}<span>Mais</span></button>
    </nav>`;
  shellMontado = true;
  atualizarPontos();
}

function abrirMais() {
  const itens = itensVisiveis(NAV_MAIS).map(i => link(i, 'sheet-item')).join('');
  abrirSheet('MAIS', `<nav class="sheet-lista" aria-label="Mais seções">${itens}<a class="sheet-item" href="../index.html">${icone('voltar')}<span>Voltar ao site</span></a><button class="sheet-item" data-sair>${icone('sair')}<span>Sair</span></button></nav>`);
  const atual = rotaAtual().nome;
  $$('.sheet [data-rota]').forEach(a => { if (a.dataset.rota === atual) a.setAttribute('aria-current', 'page'); });
}

async function atualizarPontos() {
  const chip = $('#chip-pontos');
  if (!chip || !sessao) return;
  if (sessao.papel === 'gestor') { chip.innerHTML = '<span class="mono">GESTOR</span>'; chip.href = '#/gestao'; return; }
  try {
    const extrato = await api.getExtrato();
    const total = extrato.reduce((soma, l) => soma + l.pontos, 0);
    chip.innerHTML = `<b>${total}</b> <span class="mono">PTS</span>`;
    chip.setAttribute('aria-label', `Seus pontos: ${total}`);
  } catch { chip.innerHTML = ''; }
}

function marcarNavegacao(nome) {
  const ehMais = NAV_MAIS.some(i => i.rota === nome);
  $$('[data-rota]').forEach(a => {
    if (a.dataset.rota === nome) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  });
  $$('[data-rota-mais]').forEach(b => b.classList.toggle('ativo', ehMais));
}

// ---------- roteador ----------
function rotaAtual() {
  const [nome = '', ...params] = location.hash.replace(/^#\/?/, '').split('/').filter(Boolean);
  return { nome, params: params.map(decodeURIComponent) };
}

let versaoRota = 0;
async function rotear() {
  const minha = ++versaoRota;
  const { nome, params } = rotaAtual();

  if (REAL && nome === 'nova-senha') {
    shellMontado = false;
    const raizSenha = document.createElement('div');
    $('#app').replaceChildren(raizSenha);
    const { default: novaSenha } = await import('./screens/nova-senha.js');
    if (minha !== versaoRota) return;
    novaSenha(raizSenha, { ...ctx, entrou });
    document.title = 'Nova senha · ZWAY Participantes';
    return;
  }

  if (!sessao) {
    if (nome !== 'login') { location.replace('#/login'); return; }
    shellMontado = false;
    const raizLogin = document.createElement('div');
    $('#app').replaceChildren(raizLogin);
    const { default: login } = await import(REAL ? './screens/login-real.js' : './screens/login.js');
    if (minha !== versaoRota) return;
    login(raizLogin, { ...ctx, entrou });
    document.title = `Entrar · ZWAY Participantes${SUFIXO}`;
    return;
  }
  // Conta ainda não ativada (ou desativada) pela equipe: só uma tela de aviso (o banco também bloqueia o resto).
  if (REAL && sessao.papel !== 'gestor' && sessao.acesso?.status !== 'ativo') {
    shellMontado = false;
    const raizInativo = document.createElement('div');
    $('#app').replaceChildren(raizInativo);
    const { default: inativo } = await import('./screens/inativo.js');
    if (minha !== versaoRota) return;
    inativo(raizInativo, { ...ctx, sair });
    document.title = 'Acesso em análise · ZWAY Participantes';
    return;
  }
  if (nome === 'login' || !nome) { location.replace('#/inicio'); return; }

  const rota = ROTAS[nome];
  if (!rota || (rota.gestor && sessao.papel !== 'gestor')) { location.replace('#/inicio'); return; }

  if (!shellMontado) montarShell();
  marcarNavegacao(nome);
  fecharSheet();
  document.title = `${rota.rotulo} · ZWAY Participantes${SUFIXO}`;

  // Cada rota ganha um contêiner novo: se a pessoa navegar antes de a tela terminar de carregar,
  // a tela antiga escreve num elemento que já saiu da página.
  const conteudo = document.createElement('div');
  conteudo.className = 'tela-conteudo';
  conteudo.innerHTML = carregandoHtml();
  $('#tela').replaceChildren(conteudo);
  if (!params.length) window.scrollTo(0, 0);

  try {
    const { default: renderizar } = await import(`./screens/${rota.tela}.js`);
    if (minha !== versaoRota) return;
    conteudo.replaceChildren();
    await renderizar(conteudo, { ...ctx, rota: { nome, ...rota } }, params);
    if (minha === versaoRota && !params.length) $('#tela')?.focus({ preventScroll: true });
  } catch (erro) {
    console.error(erro);
    conteudo.innerHTML = erroHtml('Não foi possível carregar esta tela.');
    $('[data-tentar-novamente]', conteudo)?.addEventListener('click', rotear);
  }
}

function entrou(membro) {
  sessao = membro;
  shellMontado = false;
  if (location.hash === '#/inicio') rotear(); else location.hash = '#/inicio';
}

window.addEventListener('hashchange', rotear);

(async function iniciar() {
  if (REAL) {
    // faixa de aviso do topo e link de recuperação de senha vindo do e-mail
    const faixa = $('.demo-strip');
    if (faixa) { if (globalThis.ZWAY_CONFIG?.ambiente === 'teste') faixa.textContent = 'AMBIENTE DE TESTE · DADOS DE TESTE'; else faixa.remove(); }
    const tipo = (await import('../services/api-real.js')).consumirLinkDeAutenticacao();
    if (tipo === 'recovery') location.hash = '#/nova-senha';
  }
  try { sessao = await api.getSessao(); } catch { sessao = null; }
  await rotear();
})();

