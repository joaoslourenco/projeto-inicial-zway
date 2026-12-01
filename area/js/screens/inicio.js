// Início: pontos do membro, resumo do ranking (posição e top 3) e próximos eventos.

import * as api from '../../services/api.js';
import { esc, avatar, primeiroNome, hora, semanaCurta, pontosTexto, TIPOS_EVENTO } from '../ui.js';
import { blocoData, chipSituacao } from '../componentes.js';

const ordinal = n => `${n}º`;

export default async function inicio(raiz, ctx) {
  const eu = ctx.sessao;
  const ehGestor = eu.papel === 'gestor';
  const [ranking, eventos, extrato] = await Promise.all([
    api.getRanking(),
    api.getEventos(),
    ehGestor ? Promise.resolve([]) : api.getExtrato()
  ]);

  const meuRanking = ranking.find(r => r.membro.id === eu.id);
  const total = extrato.reduce((soma, l) => soma + l.pontos, 0);
  const proximos = eventos.filter(e => !e.encerrado).slice(0, 3);
  const top3 = ranking.slice(0, 3);

  const linhaRanking = (r, destaque) => `
    <li class="ranking-linha${destaque ? ' eu' : ''}">
      <span class="ranking-pos mono">${ordinal(r.posicao)}</span>
      ${avatar(r.membro)}
      <span class="ranking-nome">${esc(r.membro.nome)}${destaque ? ' <small class="mono">VOCÊ</small>' : ''}</span>
      <b class="ranking-pontos">${r.pontos}<small class="mono"> PTS</small></b>
    </li>`;

  const cartaoPontos = ehGestor
    ? `<section class="card card-destaque" aria-labelledby="t-pontos">
         <span class="mono card-label" id="t-pontos">MODO GESTOR</span>
         <p class="card-texto">Gestores organizam a comunidade e não entram no ranking. O painel de gestão (eventos, check-in e pontos) chega nas próximas etapas.</p>
       </section>`
    : `<section class="card card-destaque" aria-labelledby="t-pontos">
         <span class="mono card-label" id="t-pontos">SEUS PONTOS</span>
         <p class="pontos-grande"><b>${total}</b> <span class="mono">PONTOS</span></p>
         <p class="card-texto">${meuRanking ? `Você está em <strong>${ordinal(meuRanking.posicao)} lugar</strong> entre ${ranking.length} membros.` : ''}</p>
         <a class="text-link" href="#/pontos">Como ganhar pontos</a>
       </section>`;

  // Top 3 + a própria linha, se a pessoa estiver fora do pódio.
  const foraDoTop = meuRanking && meuRanking.posicao > 3;
  const blocoRanking = `
    <section class="card" aria-labelledby="t-ranking">
      <div class="card-topo"><h2 class="card-titulo" id="t-ranking">Ranking</h2><a class="text-link" href="#/ranking">Ver completo</a></div>
      <ol class="ranking-lista">
        ${top3.map(r => linhaRanking(r, r.membro.id === eu.id)).join('')}
        ${foraDoTop ? `<li class="ranking-separador" aria-hidden="true">···</li>${linhaRanking(meuRanking, true)}` : ''}
      </ol>
    </section>`;

  const linhaEvento = ev => `
    <li><a class="evento-mini" href="#/calendario/${encodeURIComponent(ev.id)}">
      ${blocoData(ev)}
      <div class="evento-mini-corpo">
        <span class="mono">${esc((TIPOS_EVENTO[ev.tipo] ?? ev.tipo).toUpperCase())} · ${semanaCurta(ev.inicio)} ${hora(ev.inicio)}</span>
        <strong>${esc(ev.titulo)}</strong>
        <span class="evento-mini-tags"><span class="chip">${pontosTexto(ev.pontos)}</span>${chipSituacao(ev)}</span>
      </div>
    </a></li>`;

  const blocoEventos = `
    <section class="card" aria-labelledby="t-eventos">
      <div class="card-topo"><h2 class="card-titulo" id="t-eventos">Próximos eventos</h2></div>
      ${proximos.length
        ? `<ul class="lista-limpa">${proximos.map(linhaEvento).join('')}</ul>`
        : '<p class="card-texto">Nenhum evento marcado por enquanto.</p>'}
      <a class="button primary" href="#/calendario">Abrir calendário</a>
    </section>`;

  const ultimos = extrato.slice(0, 3);
  const blocoExtrato = ehGestor || !ultimos.length ? '' : `
    <section class="card" aria-labelledby="t-extrato">
      <div class="card-topo"><h2 class="card-titulo" id="t-extrato">Últimos pontos</h2></div>
      <ul class="lista-limpa extrato">
        ${ultimos.map(l => `<li><span>${esc(l.descricao)}</span><b class="${l.pontos < 0 ? 'negativo' : ''}">${pontosTexto(l.pontos)}</b></li>`).join('')}
      </ul>
    </section>`;

  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ INÍCIO ]</span>
      <h1>Olá, ${esc(primeiroNome(eu.nome))}.</h1>
    </header>
    <div class="grade-inicio">
      ${cartaoPontos}
      ${blocoEventos}
      ${blocoRanking}
      ${blocoExtrato}
    </div>`;
}
