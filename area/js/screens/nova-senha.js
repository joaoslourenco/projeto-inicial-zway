// Definir nova senha (chega pelo link de recuperação enviado por e-mail).
import * as api from '../../services/api-real.js';
import { $ } from '../ui.js';

export default function novaSenha(raiz, ctx) {
  raiz.innerHTML = `
    <div class="login"><div class="login-lado" style="grid-column:1/-1"><div class="login-card">
      <span class="mono login-label">[ NOVA SENHA ]</span><h1>Criar nova<br>senha.</h1>
      <form id="f" novalidate>
        <label class="campo"><span>Nova senha (mínimo 8 caracteres)</span><input id="s1" type="password" minlength="8" maxlength="72" autocomplete="new-password" required></label>
        <label class="campo"><span>Repita a senha</span><input id="s2" type="password" minlength="8" maxlength="72" autocomplete="new-password" required></label>
        <p class="campo-erro" id="erro" role="alert" hidden></p>
        <button class="button primary" type="submit" id="enviar">Salvar senha</button>
      </form>
    </div></div></div>`;
  $('#f', raiz).addEventListener('submit', async e => {
    e.preventDefault();
    const erro = $('#erro', raiz), s1 = $('#s1', raiz).value, s2 = $('#s2', raiz).value;
    erro.hidden = true;
    if (s1.length < 8) { erro.textContent = 'A senha precisa ter pelo menos 8 caracteres.'; erro.hidden = false; return; }
    if (s1 !== s2) { erro.textContent = 'As senhas não são iguais.'; erro.hidden = false; return; }
    $('#enviar', raiz).disabled = true;
    try { await api.definirNovaSenha(s1); const s = await api.getSessao(); if (s) ctx.entrou(s); else location.hash = '#/login'; }
    catch (f) { erro.textContent = f.message; erro.hidden = false; $('#enviar', raiz).disabled = false; }
  });
}
