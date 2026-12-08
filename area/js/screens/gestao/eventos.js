// Gestão › Eventos e presenças: criar/editar eventos (pontos e limite de vagas), ver quem confirmou,
// marcar presença (check-in, que gera os pontos do evento) e desfazer (gera estorno).

import * as api from '../../../services/api.js';
import { MODO } from '../../../services/api.js';
import { $, esc, avatar, hora, dataCurta, semanaCurta, pontosTexto, abrirSheet, TIPOS_EVENTO } from '../../ui.js';
import { blocoData } from '../../componentes.js';
import { abrirFormEvento } from '../../formularios.js';

export default async function eventos(raiz, ctx) {
  async function desenhar() {
    const todos = await api.getEventos();
    const futuros = todos.filter(e => !e.encerrado);
    const passados = todos.filter(e => e.encerrado).reverse();
    const cartao = ev => `
      <article class="card" data-evento="${esc(ev.id)}">
        <div class="evento-gestao">
          ${blocoData(ev)}
          <div class="evento-corpo">
            <span class="mono evento-meta">${esc((TIPOS_EVENTO[ev.tipo] ?? ev.tipo).toUpperCase())} · ${semanaCurta(ev.inicio)} ${hora(ev.inicio)}–${hora(ev.fim)}</span>
            <h3 class="card-titulo">${esc(ev.titulo)}</h3>
            <div class="evento-tags">
              <span class="chip">${pontosTexto(ev.pontos)} de presença</span>
              <span class="chip">${ev.vagas == null ? 'Sem limite de vagas' : `${ev.confirmados}/${ev.vagas} vagas`}</span>
              <span class="chip">${ev.confirmados} confirmados</span>
              <span class="chip ${ev.checkins ? 'chip-ok' : ''}">${ev.checkins} check-ins</span>
              ${ev.na_espera ? `<span class="chip chip-espera">${ev.na_espera} na espera</span>` : ''}
            </div>
          </div>
        </div>
        <div class="evento-acoes">
          ${ev.cancelado ? '<span class="chip chip-espera">EVENTO CANCELADO</span>' : `<button class="button primary small" data-presencas>Presenças e check-in</button>
          <button class="button outline small" data-editar>Editar</button>
          ${MODO === 'real' ? '<button class="button outline small" data-cancelar-evento>Cancelar evento</button>' : ''}`}
        </div>
      </article>`;
    raiz.innerHTML = `
      <div class="barra-acoes"><p class="card-texto">Crie eventos, acompanhe as confirmações e registre quem compareceu. O check-in gera automaticamente os pontos definidos no evento.</p>
        <button class="button primary" id="novo-evento">Novo evento</button></div>
      <h2 class="secao-titulo">Próximos (${futuros.length})</h2>
      <div class="grade grade-2">${futuros.length ? futuros.map(cartao).join('') : '<p class="vazio">Nenhum evento futuro. Crie o próximo.</p>'}</div>
      <h2 class="secao-titulo">Passados (${passados.length})</h2>
      <div class="grade grade-2">${passados.map(cartao).join('')}</div>`;
    raiz._eventos = todos;
  }

  raiz.addEventListener('click', async e => {
    if (e.target.closest('#novo-evento')) { abrirFormEvento(ctx, null, desenhar); return; }
    const art = e.target.closest('[data-evento]');
    if (!art) return;
    const ev = raiz._eventos.find(x => x.id === art.dataset.evento);
    if (e.target.closest('[data-editar]')) abrirFormEvento(ctx, ev, desenhar);
    if (e.target.closest('[data-cancelar-evento]')) {
      if (!globalThis.confirm(`Cancelar "${ev.titulo}"?

Quem confirmou presença verá o evento como CANCELADO. Isso não apaga o evento nem tem volta pelo painel.`)) return;
      const motivo = globalThis.prompt('Motivo do cancelamento (opcional, fica na auditoria):', '');
      if (motivo === null) return;
      try { await api.cancelarEvento(ev.id, motivo.trim()); ctx.toast('Evento cancelado.'); await desenhar(); } catch (falha) { ctx.toast(falha.message); }
    }
    if (e.target.closest('[data-presencas]')) abrirPresencas(ev, ctx, desenhar);
  });

  await desenhar();
}

// Painel de presenças de um evento: confirmados, lista de espera, check-in e estorno.
async function abrirPresencas(ev, ctx, aoMudar) {
  const painel = abrirSheet(`PRESENÇAS · ${ev.titulo.toUpperCase().slice(0, 40)}`, '<div class="sheet-corpo" id="presencas"></div>');
  painel.classList.add('sheet-largo');
  const area = $('#presencas', painel);

  async function desenhar() {
    const [presencas, membros] = await Promise.all([api.getPresencas(ev.id), api.getMembros()]);
    const jaNaLista = new Set(presencas.map(p => p.membro_id));
    const disponiveis = membros.filter(m => m.papel === 'membro' && !jaNaLista.has(m.id));
    const linha = p => `
      <li class="presenca" data-membro="${esc(p.membro_id)}">
        ${avatar(p.membro)}
        <span class="presenca-nome"><strong>${esc(p.membro.nome)}</strong>
          <small class="mono">${p.checkin_em ? 'PRESENÇA REGISTRADA' : p.status === 'espera' ? 'LISTA DE ESPERA' : 'CONFIRMADO'}</small></span>
        ${p.checkin_em
          ? `<button class="button outline small" data-desfazer>Desfazer</button>`
          : `<button class="button primary small" data-checkin>Check-in (${pontosTexto(ev.pontos)})</button>`}
      </li>`;
    area.innerHTML = `
      <p class="card-texto subtle">Check-in gera ${pontosTexto(ev.pontos)} para o membro. Desfazer mantém o lançamento original e registra um estorno (${pontosTexto(-ev.pontos)}).</p>
      ${presencas.length ? `<ul class="lista-limpa lista-presencas">${presencas.map(linha).join('')}</ul>` : '<p class="vazio">Ninguém confirmou presença ainda.</p>'}
      ${disponiveis.length ? `
        <form class="presenca-extra" id="form-extra">
          <label class="campo"><span>Chegou sem confirmar? Registrar presença de</span>
            <select name="membro">${disponiveis.map(m => `<option value="${esc(m.id)}">${esc(m.nome)}</option>`).join('')}</select></label>
          <button class="button outline small" type="submit">Fazer check-in</button>
        </form>` : ''}`;
  }

  async function agir(fn, mensagem) {
    try { await fn(); await desenhar(); await aoMudar?.(); ctx.toast(mensagem); }
    catch (erro) { ctx.toast(erro.message); }
  }
  painel.addEventListener('click', e => {
    const li = e.target.closest('[data-membro]');
    if (!li) return;
    const id = li.dataset.membro;
    if (e.target.closest('[data-checkin]')) agir(() => api.fazerCheckIn(ev.id, id), 'Check-in feito. Pontos lançados.');
    if (e.target.closest('[data-desfazer]')) agir(() => api.desfazerCheckIn(ev.id, id), 'Check-in desfeito. Estorno registrado.');
  });
  painel.addEventListener('submit', e => {
    if (e.target.id !== 'form-extra') return;
    e.preventDefault();
    agir(() => api.fazerCheckIn(ev.id, new FormData(e.target).get('membro')), 'Check-in feito. Pontos lançados.');
  });
  await desenhar();
}
