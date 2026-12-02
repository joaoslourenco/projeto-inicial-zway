// Feedback: avaliação por evento (nota de 1 a 5 + comentário opcional, só depois do check-in; estado
// "pendente" ou "avaliado") e campo de feedback geral sobre a comunidade.

import * as api from '../../services/api.js';
import { $, esc, estrelas, dataCurta, hora, dataHora } from '../ui.js';
import { vazio } from '../componentes.js';

export default async function feedback(raiz, ctx) {
  if (ctx.sessao.papel === 'gestor') {
    raiz.innerHTML = `
      <header class="pagina-topo"><span class="mono pagina-label">[ FEEDBACK ]</span><h1>Feedback da comunidade.</h1></header>
      <section class="card"><p class="card-texto">Gestores acompanham as avaliações e os comentários dos membros no painel de gestão.</p><a class="button primary" href="#/gestao/resumo">Ver feedbacks no painel</a></section>`;
    return;
  }

  async function carregarEDesenhar() {
    const [eventos, gerais, regras] = await Promise.all([api.getFeedbacksDosEventos(), api.getFeedbacksGerais(), api.getRegrasPontos()]);
    const pontos = regras.find(r => r.tipo === 'feedback_evento')?.pontos ?? 0;
    const pendentes = eventos.filter(x => x.estado === 'pendente');

    const cartaoEvento = ({ evento, estado, feedback: fb }) => `
      <article class="card" data-evento="${esc(evento.id)}" aria-labelledby="fe-${esc(evento.id)}">
        <div class="card-topo"><h3 class="card-titulo" id="fe-${esc(evento.id)}">${esc(evento.titulo)}</h3>
          ${estado === 'avaliado' ? '<span class="chip chip-ok">✓ Avaliado</span>' : '<span class="chip chip-espera">Pendente</span>'}</div>
        <p class="card-texto subtle">${esc(dataCurta(evento.inicio))} · ${esc(hora(evento.inicio))}${evento.local ? ` · ${esc(evento.local)}` : ''}</p>
        ${estado === 'avaliado'
          ? `<p>${estrelas(fb.nota)}</p>${fb.comentario ? `<p class="card-texto">“${esc(fb.comentario)}”</p>` : '<p class="card-texto subtle">Sem comentário.</p>'}<p class="card-texto subtle">Enviado em ${esc(dataHora(fb.criado_em))}.</p>`
          : `<form class="form-feedback" data-form-feedback novalidate>
              <fieldset class="nota">
                <legend class="mono">SUA NOTA (1 A 5)</legend>
                <div class="nota-opcoes">${[1, 2, 3, 4, 5].map(n => `<label><input type="radio" name="nota" value="${n}" required><span aria-hidden="true">★</span><span class="sr-only">${n} de 5</span></label>`).join('')}</div>
              </fieldset>
              <label class="campo"><span>Comentário (opcional)</span><textarea name="comentario" maxlength="500" rows="2" placeholder="O que funcionou? O que podemos melhorar?"></textarea></label>
              <p class="campo-erro" role="alert" hidden></p>
              <button class="button primary small" type="submit">Enviar avaliação${pontos ? ` (+${pontos} pts)` : ''}</button>
            </form>`}
      </article>`;

    raiz.innerHTML = `
      <header class="pagina-topo">
        <span class="mono pagina-label">[ FEEDBACK ]</span>
        <h1>Sua voz melhora os encontros.</h1>
        <p class="pagina-intro">Depois do check-in em um evento, você pode avaliá-lo${pontos ? ` e ganha ${pontos} pontos` : ''}. Também pode mandar um feedback geral sobre a comunidade.</p>
      </header>
      <div class="linha linha-2-1">
        <section aria-labelledby="t-eventos">
          <h2 class="secao-titulo" id="t-eventos">Eventos ${pendentes.length ? `<span class="chip chip-espera">${pendentes.length} ${pendentes.length === 1 ? 'pendente' : 'pendentes'}</span>` : ''}</h2>
          ${eventos.length ? `<div class="grade">${eventos.map(cartaoEvento).join('')}</div>` : vazio('Quando você fizer check-in em um evento, ele aparece aqui para ser avaliado.')}
        </section>
        <section class="card card-geral" aria-labelledby="t-geral">
          <h2 class="card-titulo" id="t-geral">Feedback geral</h2>
          <p class="card-texto">Ideias, elogios ou críticas sobre a comunidade como um todo.</p>
          <form id="form-geral" novalidate>
            <label class="campo"><span>Sua mensagem</span><textarea name="texto" maxlength="1000" rows="4" required></textarea></label>
            <p class="campo-erro" id="erro-geral" role="alert" hidden></p>
            <button class="button primary" type="submit">Enviar feedback</button>
          </form>
          ${gerais.length ? `<div><span class="mono card-label">ENVIADOS POR VOCÊ</span><ul class="lista-limpa extrato">${gerais.map(g => `<li><span>${esc(g.texto)}<small class="mono" style="display:block;color:var(--muted);margin-top:4px">${esc(dataHora(g.criado_em))}</small></span></li>`).join('')}</ul></div>` : ''}
        </section>
      </div>`;
  }

  raiz.addEventListener('submit', async e => {
    const form = e.target.closest('[data-form-feedback]');
    if (form) {
      e.preventDefault();
      const f = new FormData(form), erro = $('.campo-erro', form);
      erro.hidden = true;
      if (!f.get('nota')) { erro.textContent = 'Escolha uma nota de 1 a 5.'; erro.hidden = false; return; }
      try {
        const r = await api.enviarFeedback({ evento_id: form.closest('[data-evento]').dataset.evento, nota: Number(f.get('nota')), comentario: f.get('comentario') });
        await carregarEDesenhar();
        ctx.toast(r.pontos_ganhos ? `Obrigado pelo feedback! +${r.pontos_ganhos} pts` : 'Obrigado pelo feedback!');
        ctx.atualizarPontos();
      } catch (falha) { erro.textContent = falha.message; erro.hidden = false; }
      return;
    }
    if (e.target.id === 'form-geral') {
      e.preventDefault();
      const erro = $('#erro-geral', raiz);
      erro.hidden = true;
      try {
        await api.enviarFeedbackGeral(new FormData(e.target).get('texto'));
        await carregarEDesenhar();
        ctx.toast('Feedback enviado. Obrigado!');
      } catch (falha) { erro.textContent = falha.message; erro.hidden = false; }
    }
  });

  await carregarEDesenhar();
}
