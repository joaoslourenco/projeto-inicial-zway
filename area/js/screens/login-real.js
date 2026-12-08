// Entrada de verdade: entrar, criar conta com código de convite e recuperar senha.
// Nunca revela se um e-mail tem conta (recuperação responde igual para qualquer e-mail).

import * as api from '../../services/api-real.js';
import { $, esc } from '../ui.js';
import { iniciarFluxo } from '../fluxo.js';

const RECUPERACAO = () => `${location.origin}${location.pathname}`;

export default async function login(raiz, ctx) {
  let modo = 'entrar';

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
        <div class="login-card" id="login-card"></div>
      </div>
    </div>`;
  const canvas = $('.login-canvas', raiz);
  if (canvas && window.matchMedia('(min-width: 900px)').matches) iniciarFluxo(canvas, $('.login-marca', raiz));
  const card = $('#login-card', raiz);

  const topo = (rotulo, titulo, texto) => `
    <a class="brand login-brand-mobile" href="../index.html" aria-label="ZWAY Group — voltar ao site"><img src="../assets/zway-logo.svg" alt="ZWAY"><span>GROUP</span></a>
    <span class="mono login-label">[ ${rotulo} ]</span><h1>${titulo}</h1><p class="login-texto">${texto}</p>`;
  const rodape = `<div class="login-links"><a href="../index.html">← Voltar ao site</a></div>`;

  function desenhar() {
    if (modo === 'entrar') {
      card.innerHTML = `${topo('SOU PARTICIPANTE', 'Seu ponto<br>de encontro.', 'Entre para acompanhar seu acesso e a comunidade.')}
        <form id="f" novalidate>
          <label class="campo"><span>E-mail</span><input id="email" type="email" autocomplete="username" maxlength="254" required></label>
          <label class="campo"><span>Senha</span><input id="senha" type="password" autocomplete="current-password" maxlength="72" required></label>
          <p class="campo-erro" id="erro" role="alert" hidden></p>
          <button class="button primary" type="submit" id="enviar">Entrar</button>
        </form>
        <div class="login-links"><button type="button" data-modo="recuperar">Esqueci minha senha</button><button type="button" data-modo="criar">Tenho um convite</button></div>${rodape}`;
      $('#f', card).addEventListener('submit', async e => {
        e.preventDefault();
        const b = $('#enviar', card); b.disabled = true; erro('');
        try { ctx.entrou(await api.entrar($('#email', card).value, $('#senha', card).value)); }
        catch (f) { erro(f.message); b.disabled = false; }
      });
    } else if (modo === 'recuperar') {
      card.innerHTML = `${topo('SENHA', 'Recuperar<br>acesso.', 'Informe seu e-mail. Se ele estiver cadastrado, enviaremos um link para criar uma nova senha.')}
        <form id="f" novalidate>
          <label class="campo"><span>E-mail</span><input id="email" type="email" autocomplete="username" maxlength="254" required></label>
          <p class="campo-erro" id="erro" role="alert" hidden></p>
          <p class="login-nota" id="ok" role="status" hidden>Pronto! Se este e-mail estiver cadastrado, o link chega em alguns minutos. Confira também o spam.</p>
          <button class="button primary" type="submit" id="enviar">Enviar link</button>
        </form>
        <div class="login-links"><button type="button" data-modo="entrar">← Voltar para entrar</button></div>`;
      $('#f', card).addEventListener('submit', async e => {
        e.preventDefault();
        const em = $('#email', card).value.trim();
        if (!em) { erro('Informe o e-mail.'); return; }
        $('#enviar', card).disabled = true;
        await api.pedirRecuperacao(em, RECUPERACAO());
        $('#ok', card).hidden = false; $('#erro', card).hidden = true;
      });
    } else {
      card.innerHTML = `${topo('CONVITE', 'Criar<br>minha conta.', 'Use o código de convite que a equipe enviou. A conta fica aguardando a ativação pela equipe.')}
        <form id="f" novalidate>
          <label class="campo"><span>Nome completo</span><input id="nome" maxlength="60" autocomplete="name" required></label>
          <label class="campo"><span>E-mail</span><input id="email" type="email" maxlength="254" autocomplete="email" required></label>
          <label class="campo"><span>Senha (mínimo 8 caracteres)</span><input id="senha" type="password" minlength="8" maxlength="72" autocomplete="new-password" required></label>
          <label class="campo"><span>Data de nascimento</span><input id="nasc" type="date" autocomplete="bday" required></label>
          <div id="bloco-resp" hidden>
            <label class="campo"><span>E-mail do responsável (menores de 18)</span><input id="resp" type="email" maxlength="254"></label>
            <label class="check"><input type="checkbox" id="resp-ciente"><span>Meu responsável está ciente da minha participação.</span></label>
          </div>
          <label class="campo"><span>Código do convite</span><input id="convite" maxlength="40" autocapitalize="characters" autocomplete="off" required></label>
          <label class="campo"><span>Código de quem te indicou (opcional)</span><input id="indic" maxlength="30" autocapitalize="characters" autocomplete="off"></label>
          <label class="check"><input type="checkbox" id="aceite"><span>Li e aceito a <a href="../privacidade.html" target="_blank" rel="noopener">política de privacidade</a>.</span></label>
          <p class="campo-erro" id="erro" role="alert" hidden></p>
          <p class="login-nota" id="ok" role="status" hidden></p>
          <button class="button primary" type="submit" id="enviar">Criar conta</button>
        </form>
        <div class="login-links"><button type="button" data-modo="entrar">← Já tenho conta</button></div>`;
      const nasc = $('#nasc', card);
      nasc.addEventListener('change', () => {
        const d = new Date(nasc.value); const hoje = new Date();
        let idade = hoje.getFullYear() - d.getFullYear(); if (hoje < new Date(hoje.getFullYear(), d.getMonth(), d.getDate())) idade--;
        $('#bloco-resp', card).hidden = !(nasc.value && idade < 18);
      });
      $('#f', card).addEventListener('submit', async e => {
        e.preventDefault();
        const v = id => $(id, card).value.trim();
        if (!$('#aceite', card).checked) { erro('Para continuar, aceite a política de privacidade.'); return; }
        if (v('#senha').length < 8) { erro('A senha precisa ter pelo menos 8 caracteres.'); return; }
        const dados = { nome: v('#nome'), codigo_convite: v('#convite').toUpperCase(), data_nascimento: $('#nasc', card).value };
        if (v('#indic')) dados.codigo_indicacao = v('#indic').toUpperCase();
        if (!$('#bloco-resp', card).hidden) { dados.responsavel_email = v('#resp'); dados.responsavel_ciente = $('#resp-ciente', card).checked; }
        const b = $('#enviar', card); b.disabled = true; erro('');
        try {
          const r = await api.cadastrar({ email: v('#email'), senha: $('#senha', card).value, dados });
          if (r.logado) { const s = await api.getSessao().catch(() => null); if (s) { ctx.entrou(s); return; } }
          $('#ok', card).textContent = 'Conta criada! Confirme seu e-mail pelo link que enviamos e depois entre. A equipe ativa o seu acesso em seguida.';
          $('#ok', card).hidden = false;
        } catch (f) { erro(f.message); b.disabled = false; }
      });
    }
    card.querySelectorAll('[data-modo]').forEach(b => b.addEventListener('click', () => { modo = b.dataset.modo; desenhar(); }));
  }
  function erro(msg) { const el = $('#erro', card); if (el) { el.textContent = msg; el.hidden = !msg; } }
  desenhar();
}
