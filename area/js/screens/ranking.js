// Ranking: aba "Temporada" (padrão, soma dos lançamentos da temporada atual) e aba "Geral" (soma de tudo).

import * as api from '../../services/api.js';
import { $, $$, esc, barra, dataCurta } from '../ui.js';
import { linhaRanking } from '../componentes.js';

export default async function ranking(raiz, ctx) {
  const eu = ctx.sessao;
  const [temporada, dados] = await Promise.all([
    api.getTemporada(),
    Promise.all([api.getRanking('temporada'), api.getRanking('geral')])
  ]);
  const listas = { temporada: dados[0], geral: dados[1] };
  let aba = 'temporada';

  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ RANKING ]</span>
      <h1>Quem está em movimento.</h1>
      <p class="pagina-intro">O ranking soma os pontos de cada membro. Gestores organizam a comunidade e não competem.</p>
    </header>
    <div class="linha linha-2-1">
      <section class="card" aria-labelledby="t-lista">
        <div class="segmento segmento-largo" role="group" aria-label="Tipo de ranking">
          <button type="button" data-aba="temporada" aria-pressed="true">Temporada</button>
          <button type="button" data-aba="geral" aria-pressed="false">Geral</button>
        </div>
        <p class="card-texto" id="ranking-explica"></p>
        <h2 class="sr-only" id="t-lista">Classificação</h2>
        <ol class="ranking-lista" id="ranking-itens"></ol>
      </section>
      <aside class="card" aria-labelledby="t-temporada">
        <span class="mono card-label">TEMPORADA ATUAL</span>
        <h2 class="card-titulo" id="t-temporada">${esc(temporada.nome)}</h2>
        ${barra(temporada.progresso, 'Andamento da temporada')}
        <p class="card-texto">${esc(dataCurta(temporada.inicio))} a ${esc(dataCurta(temporada.fim))} · ${temporada.encerrada ? 'encerrada' : `restam <strong>${temporada.dias_restantes} ${temporada.dias_restantes === 1 ? 'dia' : 'dias'}`}</strong>.</p>
        <span class="mono card-label">PRÊMIOS</span>
        <ul class="lista-limpa premios">
          ${temporada.premios.map(p => `<li><strong>${esc(p.posicoes)}</strong><span>${esc(p.premio)}</span></li>`).join('')}
        </ul>
        <a class="text-link" href="#/pontos">Como ganhar pontos</a>
      </aside>
    </div>`;

  function desenhar() {
    $$('[data-aba]', raiz).forEach(b => b.setAttribute('aria-pressed', String(b.dataset.aba === aba)));
    $('#ranking-explica', raiz).textContent = aba === 'temporada' && temporada.sem_temporada
      ? 'A temporada ainda não começou. Novos encontros em breve: assim que a agenda for definida, os pontos começam a valer aqui.'
      : aba === 'temporada'
      ? `Pontos ganhos em ${temporada.nome}. Define o ranking e os prêmios da temporada.`
      : 'Soma de todos os pontos desde que a pessoa entrou. Define o nível de cada membro.';
    const lista = listas[aba];
    $('#ranking-itens', raiz).innerHTML = lista.length
      ? lista.map(r => linhaRanking(r, eu.id)).join('')
      : '<li class="vazio">Ainda não há pontos por aqui. Novos encontros em breve.</li>';
  }
  raiz.addEventListener('click', e => {
    const b = e.target.closest('[data-aba]');
    if (b) { aba = b.dataset.aba; desenhar(); }
  });
  desenhar();
}
