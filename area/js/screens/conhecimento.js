// Campo do Conhecimento: feed de publicações (cortes de vídeo, artigos, notícias).
// Só gestores publicam; qualquer pessoa curte e comenta (membros ganham pontos por comentar, com teto semanal).

import * as api from '../../services/api.js';
import { $, esc, icone, dataCurta, dataHora, avatar } from '../ui.js';
import { TIPOS_PUBLICACAO, vazio } from '../componentes.js';
import { abrirFormPublicacao } from '../formularios.js';

export default async function conhecimento(raiz, ctx) {
  const gestor = ctx.sessao.papel === 'gestor';
  const regras = await api.getRegrasPontos();
  const regraComentario = regras.find(r => r.tipo === 'comentario');
  let posts = [];
  const abertos = new Set(); // publicações com comentários visíveis

  async function carregar() {
    posts = await api.getPublicacoes();
    await desenhar();
  }

  function cartao(p, comentarios) {
    const aberto = abertos.has(p.id);
    return `
      <article class="card post" data-post="${esc(p.id)}" aria-labelledby="pt-${esc(p.id)}">
        <div class="card-topo"><span class="mono card-label">${esc(TIPOS_PUBLICACAO[p.tipo].toUpperCase())}</span><span class="mono post-data">${esc(dataCurta(p.criado_em))} · ${esc(p.autor?.nome ?? '')}</span></div>
        <h2 class="post-titulo" id="pt-${esc(p.id)}">${esc(p.titulo)}</h2>
        <p class="card-texto">${esc(p.resumo)}</p>
        ${p.url ? `<a class="button outline small post-link" href="${esc(p.url)}" target="_blank" rel="noopener noreferrer">${p.tipo === 'video' ? 'Assistir' : 'Ler'} ↗</a>` : ''}
        <div class="post-acoes">
          <button class="acao${p.curti ? ' ativa' : ''}" data-curtir aria-pressed="${p.curti}" aria-label="${p.curti ? 'Descurtir' : 'Curtir'}: ${esc(p.titulo)}">${icone('curtir')}<span>${p.curtidas}</span></button>
          <button class="acao" data-comentarios aria-expanded="${aberto}" aria-controls="com-${esc(p.id)}" aria-label="Comentários: ${esc(p.titulo)}">${icone('comentar')}<span>${p.comentarios}</span></button>
          ${gestor ? `<button class="acao acao-excluir" data-excluir aria-label="Excluir publicação">Excluir</button>` : ''}
        </div>
        <div class="comentarios" id="com-${esc(p.id)}" ${aberto ? '' : 'hidden'}>${aberto ? blocoComentarios(p, comentarios ?? []) : ''}</div>
      </article>`;
  }

  function blocoComentarios(p, lista) {
    return `
      ${lista.length ? `<ul class="lista-limpa lista-comentarios">${lista.map(c => `
        <li>${avatar(c.membro)}<div><strong>${esc(c.membro?.nome ?? '')}</strong> <small class="mono">${esc(dataHora(c.criado_em))}</small><p>${esc(c.texto)}</p></div></li>`).join('')}</ul>` : vazio('Seja a primeira pessoa a comentar.')}
      <form class="form-comentario" data-form-comentario novalidate>
        <label class="campo"><span>Seu comentário</span><textarea name="texto" maxlength="500" rows="2" required></textarea>${!gestor && regraComentario ? `<small>Cada comentário vale ${regraComentario.pontos} pts, até ${regraComentario.limite_semanal} pts por semana.</small>` : ''}</label>
        <p class="campo-erro" role="alert" hidden></p>
        <button class="button primary small" type="submit">Comentar</button>
      </form>`;
  }

  async function desenhar() {
    const comentariosAbertos = {};
    await Promise.all([...abertos].filter(id => posts.some(p => p.id === id)).map(async id => { comentariosAbertos[id] = await api.getComentarios(id); }));
    $('#feed', raiz).innerHTML = posts.length
      ? posts.map(p => cartao(p, comentariosAbertos[p.id])).join('')
      : vazio('Nenhuma publicação ainda. Os gestores publicam cortes, artigos e notícias aqui.');
  }

  raiz.innerHTML = `
    <header class="pagina-topo pagina-topo-acao">
      <div><span class="mono pagina-label">[ CAMPO DO CONHECIMENTO ]</span>
      <h1>Aprender junto.</h1>
      <p class="pagina-intro">Cortes dos nossos encontros, artigos e notícias escolhidos pelos gestores. Curta e comente para trocar ideias.</p></div>
      ${gestor ? '<button class="button primary" id="nova-pub">Nova publicação</button>' : ''}
    </header>
    <div class="feed" id="feed" aria-live="polite"></div>`;

  raiz.addEventListener('click', async e => {
    const nova = e.target.closest('#nova-pub');
    if (nova) { abrirFormPublicacao(ctx, carregar); return; }
    const art = e.target.closest('[data-post]');
    if (!art) return;
    const id = art.dataset.post;
    try {
      if (e.target.closest('[data-curtir]')) {
        const r = await api.curtirPost(id);
        const p = posts.find(x => x.id === id);
        p.curti = r.curti; p.curtidas = r.curtidas;
        await desenhar();
        $(`[data-post="${CSS.escape(id)}"] [data-curtir]`, raiz)?.focus();
      } else if (e.target.closest('[data-comentarios]')) {
        if (abertos.has(id)) abertos.delete(id); else abertos.add(id);
        await desenhar();
        $(`[data-post="${CSS.escape(id)}"] [data-comentarios]`, raiz)?.focus();
      } else if (e.target.closest('[data-excluir]')) {
        if (!globalThis.confirm('Excluir esta publicação e os comentários dela?')) return;
        await api.excluirPost(id);
        ctx.toast('Publicação excluída.');
        await carregar();
      }
    } catch (erro) { ctx.toast(erro.message); }
  });

  raiz.addEventListener('submit', async e => {
    const form = e.target.closest('[data-form-comentario]');
    if (!form) return;
    e.preventDefault();
    const id = form.closest('[data-post]').dataset.post;
    const erro = $('.campo-erro', form);
    erro.hidden = true;
    try {
      const r = await api.comentarPost(id, new FormData(form).get('texto'));
      posts = await api.getPublicacoes();
      await desenhar();
      ctx.toast(r.pontos_ganhos ? `Comentário publicado. +${r.pontos_ganhos} pts` : 'Comentário publicado.');
      ctx.atualizarPontos();
      $(`[data-post="${CSS.escape(id)}"] textarea`, raiz)?.focus();
    } catch (falha) { erro.textContent = falha.message; erro.hidden = false; }
  });

  await carregar();
}
