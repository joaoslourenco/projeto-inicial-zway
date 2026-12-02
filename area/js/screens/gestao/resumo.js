// Gestão › Resumo: indicadores (presença por evento, taxa de retorno, novos membros no mês, média das notas)
// e o que a comunidade escreveu nos feedbacks.

import * as api from '../../../services/api.js';
import { esc, estrelas, dataCurta, dataHora, avatar, semanaCurta, hora } from '../../ui.js';
import { vazio } from '../../componentes.js';

export default async function resumo(raiz) {
  const [ind, feedbacks] = await Promise.all([api.getIndicadores(), api.getTodosFeedbacks()]);
  const maximo = Math.max(1, ...ind.presenca_por_evento.map(p => Math.max(p.confirmados, p.checkins)));
  const pend = ind.pendencias;

  const tile = (valor, rotulo, nota = '') => `<div class="card indicador"><b>${valor}</b><span>${esc(rotulo)}</span>${nota ? `<small>${esc(nota)}</small>` : ''}</div>`;

  raiz.innerHTML = `
    <div class="linhas">
      <div class="grade grade-4 indicadores">
        ${tile(ind.media_feedback.media ?? '–', 'Nota média dos eventos', `${ind.media_feedback.total} avaliações`)}
        ${tile(`${ind.taxa_retorno.percentual}%`, 'Taxa de retorno', `${ind.taxa_retorno.com_dois_ou_mais} de ${ind.taxa_retorno.com_algum_evento} membros foram a 2+ eventos`)}
        ${tile(ind.novos_membros.quantidade, 'Novos membros', `nos últimos ${ind.novos_membros.janela_dias} dias`)}
        ${tile(pend.indicacoes + pend.conclusoes_livro + pend.desafios, 'Pendências', `${pend.indicacoes} indicações · ${pend.conclusoes_livro} livros · ${pend.desafios} desafios`)}
      </div>

      <section class="card" aria-labelledby="t-presenca">
        <h2 class="card-titulo" id="t-presenca">Presença por evento</h2>
        <p class="card-texto">Quem confirmou e quem de fato compareceu (check-in) em cada evento que já começou.</p>
        <ul class="lista-limpa presenca-barras">
          ${ind.presenca_por_evento.map(p => `
            <li><div class="pb-titulo"><strong>${esc(p.evento.titulo)}</strong><small class="mono">${esc(semanaCurta(p.evento.inicio))} ${esc(dataCurta(p.evento.inicio))} · ${esc(hora(p.evento.inicio))}</small></div>
              <div class="pb-trilhas" role="img" aria-label="${p.confirmados} confirmados, ${p.checkins} compareceram">
                <span class="pb conf" style="width:${(p.confirmados / maximo) * 100}%"></span>
                <span class="pb chk" style="width:${(p.checkins / maximo) * 100}%"></span>
              </div>
              <small class="mono">${p.checkins} COMPARECERAM · ${p.confirmados} CONFIRMARAM</small></li>`).join('')}
        </ul>
        <p class="card-texto subtle"><span class="legenda conf"></span> confirmados <span class="legenda chk"></span> compareceram</p>
      </section>

      <div class="linha linha-1-1">
        <section class="card" aria-labelledby="t-fe">
          <h2 class="card-titulo" id="t-fe">Feedback dos eventos</h2>
          ${feedbacks.eventos.length ? `<ul class="lista-limpa lista-feedbacks">${feedbacks.eventos.map(f => `
            <li><div>${estrelas(f.nota)} <strong>${esc(f.evento?.titulo ?? '')}</strong></div>
              ${f.comentario ? `<p>“${esc(f.comentario)}”</p>` : ''}<small class="mono">${esc(f.membro?.nome ?? '')} · ${esc(dataHora(f.criado_em))}</small></li>`).join('')}</ul>` : vazio('Ainda não há avaliações.')}
        </section>
        <section class="card" aria-labelledby="t-fg">
          <h2 class="card-titulo" id="t-fg">Feedback geral da comunidade</h2>
          ${feedbacks.gerais.length ? `<ul class="lista-limpa lista-feedbacks">${feedbacks.gerais.map(f => `
            <li><div class="fg-autor">${avatar(f.membro)}<strong>${esc(f.membro?.nome ?? '')}</strong></div><p>${esc(f.texto)}</p><small class="mono">${esc(dataHora(f.criado_em))}</small></li>`).join('')}</ul>` : vazio('Nenhuma mensagem ainda.')}
        </section>
      </div>
    </div>`;
}
