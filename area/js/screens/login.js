// Tela de login (simulado). Só existe na demonstração: lista contas de exemplo para facilitar o teste.
// No backend real, a autenticação não revela quem tem conta.
// No computador a tela se divide em duas metades (marca + formulário); no celular, só o formulário.

import * as api from '../../services/api.js';
import { $, esc } from '../ui.js';
import { iniciarFluxo } from '../fluxo.js';

const SENHA_DEMO = 'demo1234';
const PADRAO = { membro: 'm_marina', gestor: 'm_pedro' };

export default async function login(raiz, ctx) {
  let membros = [];
  try { membros = await api.getMembros(); } catch { /* segue com campos livres */ }
  let papel = 'membro';

  raiz.innerHTML = `
    <div class="login">
      <aside class="login-marca" aria-hidden="true">
        <canvas class="login-canvas"></canvas>
        <div class="login-marca-sombra"></div>
        <div class="login-marca-conteudo">
          <a class="brand" href="../index.html" tabindex="-1"><img src="../assets/zway-logo.svg" alt=""><span>GROUP</span></a>
          <p class="login-frase">Uma comunidade de jovens em BH que querem <em>aprender, empreender e crescer</em> juntos</p>
          <span class="mono login-marca-rodape">[ BELO HORIZONTE · MG ]</span>
        </div>
      </aside>
      <div class="login-lado">
        <div class="login-glow" aria-hidden="true"></div>
        <div class="login-card">
          <a class="brand login-brand-mobile" href="../index.html" aria-label="ZWAY Group — voltar ao site"><img src="../assets/zway-logo.svg" alt="ZWAY"><span>GROUP</span></a>
          <span class="mono login-label">[ SOU PARTICIPANTE ]</span>
          <h1>Seu ponto<br>de encontro.</h1>
          <p class="login-texto">Entre para ver os eventos, acompanhar seus pontos e conhecer a comunidade.</p>

          <div class="login-atalhos" role="group" aria-label="Entrada rápida de demonstração">
            <button type="button" class="button primary" data-atalho="membro">Entrar como Membro</button>
            <button type="button" class="button outline" data-atalho="gestor">Entrar como Gestor</button>
          </div>
          <p class="login-ou mono"><span>ou escolha a conta</span></p>

          <form id="form-login" novalidate>
            <div class="segmento" role="group" aria-label="Entrar como">
              <button type="button" data-papel="membro" aria-pressed="true">Membro</button>
              <button type="button" data-papel="gestor" aria-pressed="false">Gestor</button>
            </div>
            <label class="campo"><span>Conta de demonstração</span><select id="login-conta"></select></label>
            <label class="campo"><span>E-mail</span><input id="login-email" type="email" autocomplete="username" required></label>
            <label class="campo"><span>Senha</span><input id="login-senha" type="password" autocomplete="current-password" required value="${SENHA_DEMO}"></label>
            <p class="campo-erro" id="login-erro" role="alert" hidden></p>
            <button class="button primary" type="submit" id="login-enviar">Entrar</button>
          </form>

          <p class="login-nota">Versão de demonstração: os dados são fictícios e qualquer senha serve. Nada é enviado para fora do seu navegador.</p>
          <div class="login-links"><a href="../index.html">← Voltar ao site</a><button type="button" id="login-restaurar">Restaurar demonstração</button></div>
        </div>
      </div>
    </div>`;

  const conta = $('#login-conta', raiz), email = $('#login-email', raiz), senha = $('#login-senha', raiz), erro = $('#login-erro', raiz);

  // Efeito visual da landing, só onde a metade da marca aparece.
  const canvas = $('.login-canvas', raiz);
  if (canvas && window.matchMedia('(min-width: 900px)').matches) iniciarFluxo(canvas, $('.login-marca', raiz));

  function montarContas() {
    const lista = membros.filter(m => m.papel === papel);
    conta.innerHTML = lista.map(m => `<option value="${esc(m.id)}">${esc(m.nome)}</option>`).join('');
    conta.value = PADRAO[papel];
    sincronizarEmail();
  }
  function sincronizarEmail() { email.value = membros.find(m => m.id === conta.value)?.email ?? ''; }
  function mostrarErro(mensagem) { erro.textContent = mensagem; erro.hidden = !mensagem; }
  function escolherPapel(novo) {
    papel = novo;
    raiz.querySelectorAll('[data-papel]').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.papel === papel)));
    mostrarErro('');
    montarContas();
  }

  raiz.querySelectorAll('[data-papel]').forEach(botao => botao.addEventListener('click', () => escolherPapel(botao.dataset.papel)));
  conta.addEventListener('change', () => { mostrarErro(''); sincronizarEmail(); });

  async function entrar() {
    const enviar = $('#login-enviar', raiz);
    enviar.disabled = true;
    mostrarErro('');
    try {
      ctx.entrou(await api.entrar(email.value, senha.value));
    } catch (falha) {
      mostrarErro(falha.message);
      enviar.disabled = false;
    }
  }
  $('#form-login', raiz).addEventListener('submit', e => { e.preventDefault(); entrar(); });
  raiz.querySelectorAll('[data-atalho]').forEach(botao => botao.addEventListener('click', () => {
    escolherPapel(botao.dataset.atalho);
    senha.value = SENHA_DEMO;
    entrar();
  }));

  $('#login-restaurar', raiz).addEventListener('click', async () => {
    await api.restaurarDemonstracao();
    ctx.toast('Demonstração restaurada.');
  });

  montarContas();
}
