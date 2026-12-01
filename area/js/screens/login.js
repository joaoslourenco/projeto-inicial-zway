// Tela de login (simulado). Só existe na demonstração: lista contas de exemplo para facilitar o teste.
// No backend real, a autenticação não revela quem tem conta.

import * as api from '../../services/api.js';
import { $, esc } from '../ui.js';

const SENHA_DEMO = 'demo1234';
const PADRAO = { membro: 'm_marina', gestor: 'm_pedro' };

export default async function login(raiz, ctx) {
  let membros = [];
  try { membros = await api.getMembros(); } catch { /* segue com campos livres */ }
  let papel = 'membro';

  raiz.innerHTML = `
    <div class="login">
      <div class="login-glow" aria-hidden="true"></div>
      <div class="login-card">
        <a class="brand" href="../index.html" aria-label="ZWAY Group — voltar ao site"><img src="../assets/zway-logo.svg" alt="ZWAY"><span>GROUP</span></a>
        <span class="mono login-label">[ SOU PARTICIPANTE ]</span>
        <h1>Seu ponto<br>de encontro.</h1>
        <p class="login-texto">Entre para ver os eventos, acompanhar seus pontos e conhecer a comunidade.</p>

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
    </div>`;

  const conta = $('#login-conta', raiz), email = $('#login-email', raiz), senha = $('#login-senha', raiz), erro = $('#login-erro', raiz);

  function montarContas() {
    const lista = membros.filter(m => m.papel === papel);
    conta.innerHTML = lista.map(m => `<option value="${esc(m.id)}">${esc(m.nome)}</option>`).join('');
    conta.value = PADRAO[papel];
    sincronizarEmail();
  }
  function sincronizarEmail() { email.value = membros.find(m => m.id === conta.value)?.email ?? ''; }
  function mostrarErro(mensagem) { erro.textContent = mensagem; erro.hidden = !mensagem; }

  raiz.querySelectorAll('[data-papel]').forEach(botao => botao.addEventListener('click', () => {
    papel = botao.dataset.papel;
    raiz.querySelectorAll('[data-papel]').forEach(b => b.setAttribute('aria-pressed', String(b === botao)));
    mostrarErro('');
    montarContas();
  }));
  conta.addEventListener('change', () => { mostrarErro(''); sincronizarEmail(); });

  $('#form-login', raiz).addEventListener('submit', async e => {
    e.preventDefault();
    const enviar = $('#login-enviar', raiz);
    enviar.disabled = true;
    mostrarErro('');
    try {
      ctx.entrou(await api.entrar(email.value, senha.value));
    } catch (falha) {
      mostrarErro(falha.message);
      enviar.disabled = false;
    }
  });

  $('#login-restaurar', raiz).addEventListener('click', async () => {
    await api.restaurarDemonstracao();
    ctx.toast('Demonstração restaurada.');
  });

  montarContas();
}
