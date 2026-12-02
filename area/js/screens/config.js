// Configurações: dados da conta. Pagamentos aparecem apenas como seção "em breve".

import * as api from '../../services/api.js';
import { $, esc, avatar } from '../ui.js';

export default async function config(raiz, ctx) {
  const eu = await api.getSessao();
  const gestor = eu.papel === 'gestor';

  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ CONFIGURAÇÕES ]</span>
      <h1>Sua conta.</h1>
    </header>
    <div class="linhas">
      <div class="linha linha-2-1">
        <section class="card" aria-labelledby="t-conta">
          <div class="perfil-topo">${avatar(eu, 'avatar-medio')}<div><h2 class="card-titulo" id="t-conta">Dados da conta</h2><span class="mono card-label">${gestor ? 'GESTOR' : 'MEMBRO'}</span></div></div>
          <form id="form-conta" novalidate>
            <div class="campos-2">
              <label class="campo"><span>Nome</span><input name="nome" maxlength="60" value="${esc(eu.nome)}" autocomplete="name" required></label>
              <label class="campo"><span>E-mail</span><input name="email" type="email" maxlength="120" value="${esc(eu.email)}" autocomplete="email" required></label>
            </div>
            <p class="campo-erro" id="erro-conta" role="alert" hidden></p>
            <button class="button primary" type="submit">Salvar dados</button>
          </form>
          <p class="card-texto subtle">Para mudar o que aparece no seu perfil (o que você faz, interesses, links), ${gestor ? 'use' : 'abra'} <a class="text-link" href="#/membros/${encodeURIComponent(eu.id)}">seu perfil</a>.</p>
        </section>
        <section class="card" aria-labelledby="t-pag">
          <div class="card-topo"><h2 class="card-titulo" id="t-pag">Pagamentos</h2><span class="chip chip-link">EM BREVE</span></div>
          <p class="card-texto">Em breve você poderá gerenciar pagamentos e benefícios por aqui. Por enquanto, nada é cobrado pela plataforma.</p>
        </section>
      </div>
      <section class="card" aria-labelledby="t-sessao">
        <h2 class="card-titulo" id="t-sessao">Sessão e demonstração</h2>
        <p class="card-texto">Esta é uma versão de demonstração: tudo o que você faz fica salvo apenas neste navegador. Para recomeçar do zero, restaure os dados de exemplo (você será desconectado).</p>
        <div class="perfil-acoes">
          <button class="button outline small" data-sair>Sair da conta</button>
          <button class="button outline small" id="restaurar">Restaurar demonstração</button>
        </div>
      </section>
    </div>`;

  $('#form-conta', raiz).addEventListener('submit', async e => {
    e.preventDefault();
    const f = new FormData(e.target), erro = $('#erro-conta', raiz);
    erro.hidden = true;
    try {
      await api.atualizarConta({ nome: f.get('nome'), email: f.get('email') });
      await ctx.recarregarSessao();
      ctx.toast('Dados salvos.');
    } catch (falha) { erro.textContent = falha.message; erro.hidden = false; }
  });

  $('#restaurar', raiz).addEventListener('click', async () => {
    if (!globalThis.confirm('Apagar tudo o que foi feito na demonstração e voltar aos dados de exemplo?')) return;
    await api.restaurarDemonstracao();
    await ctx.recarregarSessao();
    ctx.toast('Demonstração restaurada.');
  });
}
