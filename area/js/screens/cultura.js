// Cultura: projeto de incentivo à leitura. Livro do mês e seus eventos, meus livros (lendo, para ler, lidos),
// biblioteca da comunidade, indicação de livros (aprovada por gestor) e filmes/documentários.

import * as api from '../../services/api.js';
import { $, esc, hora, semanaCurta, dataCurta, pontosTexto } from '../ui.js';
import { capaLivro, blocoData, TIPOS_INDICACAO, vazio } from '../componentes.js';

const STATUS = [['quero_ler', 'Quero ler'], ['lendo', 'Lendo'], ['lido', 'Li']];
const ROTULO_STATUS = { quero_ler: 'Para ler', lendo: 'Lendo agora', lido: 'Lidos' };

const botoesStatus = livro => `
  <div class="segmento segmento-3" role="group" aria-label="Minha situação com ${esc(livro.titulo)}">
    ${STATUS.map(([valor, rotulo]) => `<button type="button" data-livro="${esc(livro.id)}" data-status="${valor}" aria-pressed="${livro.meu_status === valor}">${rotulo}</button>`).join('')}
  </div>
  ${livro.minha_conclusao === 'pendente' ? '<p class="card-texto subtle">Conclusão enviada. Aguardando a confirmação de um gestor, que libera os pontos.</p>' : ''}
  ${livro.minha_conclusao === 'confirmada' ? '<p class="chip chip-ok" style="align-self:flex-start">✓ Conclusão confirmada</p>' : ''}`;

export default async function cultura(raiz, ctx) {
  const gestor = ctx.sessao.papel === 'gestor';

  async function carregarEDesenhar() {
    const [livroDoMes, livros, meus, indicacoes, regras] = await Promise.all([
      api.getLivroDoMes(), api.getLivros(), api.getMeusLivros(), api.getIndicacoes(), api.getRegrasPontos()
    ]);
    const pontosLivro = regras.find(r => r.tipo === 'livro_do_mes')?.pontos;
    const pontosIndicar = regras.find(r => r.tipo === 'indicar_livro')?.pontos;

    // ---------- livro do mês ----------
    const cartaoDoMes = `
      <section class="card card-destaque" aria-labelledby="t-mes">
        <span class="mono card-label">LIVRO DO MÊS</span>
        ${livroDoMes ? `
          <div class="livro-destaque">${capaLivro(livroDoMes)}
            <div class="livro-destaque-texto">
              <h2 class="card-titulo" id="t-mes">${esc(livroDoMes.titulo)}</h2>
              <p class="card-texto"><strong>${esc(livroDoMes.autor)}</strong></p>
              <p class="card-texto">${esc(livroDoMes.sinopse)}</p>
              <p class="card-texto subtle">${livroDoMes.leitores} ${livroDoMes.leitores === 1 ? 'pessoa concluiu' : 'pessoas concluíram'}. Concluir o livro do mês vale ${pontosTexto(pontosLivro)}.</p>
            </div>
          </div>
          ${gestor ? '' : botoesStatus(livroDoMes)}
          <div>
            <span class="mono card-label">EVENTOS LIGADOS AO LIVRO</span>
            ${livroDoMes.eventos.length ? `<ul class="lista-limpa">${livroDoMes.eventos.map(ev => `
              <li><a class="evento-mini" href="#/calendario/${encodeURIComponent(ev.id)}">${blocoData(ev)}
                <div class="evento-mini-corpo"><span class="mono">${semanaCurta(ev.inicio)} ${hora(ev.inicio)}${ev.encerrado ? ' · ENCERRADO' : ''}</span><strong>${esc(ev.titulo)}</strong></div></a></li>`).join('')}</ul>`
              : vazio('Ainda não há eventos ligados a este livro.')}
          </div>
          <a class="button primary" href="#/calendario">Abrir calendário</a>`
          : `<h2 class="card-titulo" id="t-mes">Ainda sem livro do mês</h2>${vazio('Os gestores vão anunciar o próximo livro em breve.')}`}
      </section>`;

    // ---------- meus livros ----------
    const grupos = Object.keys(ROTULO_STATUS).map(s => [s, meus.filter(l => l.status === s)]);
    const cartaoMeus = `
      <section class="card" aria-labelledby="t-meus">
        <h2 class="card-titulo" id="t-meus">${gestor ? 'Livros dos membros' : 'Meus livros'}</h2>
        ${gestor ? vazio('Gestores acompanham as leituras pelo painel de gestão.') : meus.length ? grupos.map(([s, itens]) => `
          <div><span class="mono card-label">${ROTULO_STATUS[s].toUpperCase()} (${itens.length})</span>
          ${itens.length ? `<ul class="lista-limpa lista-livros">${itens.map(l => `<li><strong>${esc(l.livro.titulo)}</strong><small>${esc(l.livro.autor)}${l.conclusao === 'pendente' ? ' · aguardando confirmação' : ''}${l.conclusao === 'confirmada' ? ' · ✓ confirmado' : ''}</small></li>`).join('')}</ul>` : '<p class="vazio">Nenhum.</p>'}</div>`).join('')
          : vazio('Marque livros como "Quero ler", "Lendo" ou "Li" na biblioteca abaixo.')}
      </section>`;

    // ---------- biblioteca ----------
    const cartaoBiblioteca = `
      <section aria-labelledby="t-bib">
        <h2 class="secao-titulo" id="t-bib">Biblioteca da comunidade</h2>
        <div class="grade grade-3">
          ${livros.map(l => `
            <article class="card livro-card">
              <div class="livro-card-topo">${capaLivro(l)}<div><strong>${esc(l.titulo)}</strong><span class="card-texto">${esc(l.autor)}</span>${l.livro_do_mes ? '<span class="chip chip-link">Livro do mês</span>' : ''}</div></div>
              <p class="card-texto">${esc(l.sinopse)}</p>
              ${gestor ? '' : botoesStatus(l)}
            </article>`).join('')}
        </div>
      </section>`;

    // ---------- indicações ----------
    const livrosIndicados = indicacoes.filter(i => i.tipo === 'livro');
    const minhas = livrosIndicados.filter(i => i.membro_id === ctx.sessao.id && i.status !== 'aprovada');
    const cartaoIndicar = gestor ? '' : `
      <section class="card" aria-labelledby="t-ind">
        <h2 class="card-titulo" id="t-ind">Indique um livro</h2>
        <p class="card-texto">Sugira um livro para a comunidade. Quando um gestor aprovar, ele entra na biblioteca e você ganha ${pontosTexto(pontosIndicar)}.</p>
        <form id="form-indicar" novalidate>
          <label class="campo"><span>Título</span><input name="titulo" maxlength="100" required></label>
          <label class="campo"><span>Autor</span><input name="autor" maxlength="80"></label>
          <label class="campo"><span>Por que indica?</span><textarea name="motivo" maxlength="240" placeholder="Conte em poucas palavras"></textarea></label>
          <p class="campo-erro" id="erro-indicar" role="alert" hidden></p>
          <button class="button primary" type="submit">Enviar indicação</button>
        </form>
        ${minhas.length ? `<div><span class="mono card-label">MINHAS INDICAÇÕES</span><ul class="lista-limpa lista-livros">${minhas.map(i => `<li><strong>${esc(i.titulo)}</strong><small>${i.status === 'pendente' ? 'Aguardando aprovação' : 'Não aprovada desta vez'}</small></li>`).join('')}</ul></div>` : ''}
      </section>`;

    const aprovadas = livrosIndicados.filter(i => i.status === 'aprovada');
    const cartaoAprovadas = `
      <section class="card" aria-labelledby="t-aprov">
        <h2 class="card-titulo" id="t-aprov">Livros indicados pela comunidade</h2>
        ${aprovadas.length ? `<ul class="lista-limpa lista-livros">${aprovadas.map(i => `<li><strong>${esc(i.titulo)}</strong><small>${esc(i.autor)} · indicado por ${esc(i.membro?.nome ?? '')}${i.motivo ? ` · “${esc(i.motivo)}”` : ''}</small></li>`).join('')}</ul>` : vazio('Nenhuma indicação aprovada ainda.')}
      </section>`;

    // ---------- filmes e documentários ----------
    const midia = indicacoes.filter(i => i.tipo !== 'livro' && i.status === 'aprovada');
    const cartaoMidia = `
      <section aria-labelledby="t-midia">
        <h2 class="secao-titulo" id="t-midia">Filmes e documentários</h2>
        ${midia.length ? `<div class="grade grade-3">${midia.map(i => `
          <article class="card">
            <span class="mono card-label">${esc(TIPOS_INDICACAO[i.tipo].toUpperCase())}</span>
            <h3 class="card-titulo">${esc(i.titulo)}</h3>
            <p class="card-texto subtle">${esc(i.autor)}</p>
            <p class="card-texto">${esc(i.motivo)}</p>
          </article>`).join('')}</div>` : vazio('Os gestores ainda não indicaram filmes ou documentários.')}
      </section>`;

    raiz.innerHTML = `
      <header class="pagina-topo">
        <span class="mono pagina-label">[ CULTURA ]</span>
        <h1>Ler muda quem você é.</h1>
        <p class="pagina-intro">Um livro por mês, lido junto. Acompanhe suas leituras, indique títulos e descubra filmes e documentários para conversar nos encontros.</p>
      </header>
      <div class="linhas">
        <div class="linha linha-2-1">${cartaoDoMes}${cartaoMeus}</div>
        ${cartaoBiblioteca}
        <div class="linha linha-1-1">${cartaoIndicar}${cartaoAprovadas}</div>
        ${cartaoMidia}
      </div>`;
  }

  raiz.addEventListener('click', async e => {
    const b = e.target.closest('[data-livro]');
    if (!b) return;
    const novo = b.getAttribute('aria-pressed') === 'true' ? null : b.dataset.status; // clicar de novo remove
    b.disabled = true;
    try {
      const livro = await api.marcarLivro(b.dataset.livro, novo);
      await carregarEDesenhar();
      ctx.toast(novo === null ? 'Removido da sua lista.' : livro.minha_conclusao === 'pendente' ? 'Conclusão enviada. Um gestor vai confirmar.' : 'Lista atualizada.');
    } catch (erro) { ctx.toast(erro.message); b.disabled = false; }
  });

  raiz.addEventListener('submit', async e => {
    if (e.target.id !== 'form-indicar') return;
    e.preventDefault();
    const f = new FormData(e.target), erro = $('#erro-indicar', raiz);
    erro.hidden = true;
    try {
      await api.indicarLivro({ titulo: f.get('titulo'), autor: f.get('autor'), motivo: f.get('motivo') });
      await carregarEDesenhar();
      ctx.toast('Indicação enviada. Um gestor vai avaliar.');
    } catch (falha) { erro.textContent = falha.message; erro.hidden = false; }
  });

  await carregarEDesenhar();
}
