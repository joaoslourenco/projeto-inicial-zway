// Configurações (dados reais): nome e perfil básico, sair, e excluir a própria conta (LGPD).
import * as api from '../../services/api-real.js';
import { $, esc, avatar } from '../ui.js';

export default async function config(raiz, ctx) {
  const eu = ctx.sessao;
  raiz.innerHTML = `
    <header class="pagina-topo"><span class="mono pagina-label">[ CONFIGURAÇÕES ]</span><h1>Sua conta.</h1></header>
    <div class="linhas">
      <section class="card" aria-labelledby="t-conta">
        <div class="perfil-topo">${avatar(eu, 'avatar-medio')}<div><h2 class="card-titulo" id="t-conta">Seu perfil</h2><span class="mono card-label">${eu.papel === 'gestor' ? 'GESTOR' : 'MEMBRO'}</span></div></div>
        <form id="f" novalidate>
          <label class="campo"><span>Nome</span><input name="nome" maxlength="60" value="${esc(eu.nome)}" autocomplete="name" required></label>
          <label class="campo"><span>E-mail (só leitura)</span><input value="${esc(eu.email)}" readonly></label>
          <label class="campo"><span>O que você estuda ou faz</span><input name="estuda_ou_faz" maxlength="80" value="${esc(eu.estuda_ou_faz)}"></label>
          <label class="campo"><span>O que está construindo agora</span><input name="construindo_agora" maxlength="200" value="${esc(eu.construindo_agora)}"></label>
          <label class="campo"><span>Interesses (separe por vírgula, até 8)</span><input name="interesses" value="${esc((eu.interesses ?? []).join(', '))}"></label>
          <label class="campo"><span>Link do Instagram ou LinkedIn</span><input name="link_social" type="url" maxlength="300" value="${esc(eu.link_social ?? '')}"></label>
          <p class="campo-erro" id="erro" role="alert" hidden></p>
          <button class="button primary" type="submit">Salvar</button>
        </form>
      </section>
      <section class="card" aria-labelledby="t-sessao"><h2 class="card-titulo" id="t-sessao">Sessão e privacidade</h2>
        <p class="card-texto">Você pode sair desta conta ou pedir a exclusão dos seus dados. A exclusão é definitiva.</p>
        <div class="perfil-acoes"><button class="button outline small" data-sair>Sair da conta</button><button class="button outline small" id="excluir">Excluir minha conta</button></div>
      </section>
    </div>`;
  $('#f', raiz).addEventListener('submit', async e => {
    e.preventDefault();
    const f = new FormData(e.target), erro = $('#erro', raiz); erro.hidden = true;
    const interesses = String(f.get('interesses') ?? '').split(',').map(x => x.trim()).filter(Boolean);
    const dados = { nome: f.get('nome'), estuda_ou_faz: f.get('estuda_ou_faz'), construindo_agora: f.get('construindo_agora'), interesses };
    const link = String(f.get('link_social') ?? '').trim();
    dados.link_social = link || null;
    try { await api.atualizarPerfil(dados); await ctx.recarregarSessao(); ctx.toast('Dados salvos.'); }
    catch (falha) { erro.textContent = falha.message; erro.hidden = false; }
  });
  $('#excluir', raiz).addEventListener('click', async () => {
    if (!globalThis.confirm('Excluir sua conta e seus dados? Isso não pode ser desfeito.')) return;
    try { await api.excluirMinhaConta(); location.hash = '#/login'; location.reload(); }
    catch (falha) { ctx.toast(falha.message); }
  });
}
