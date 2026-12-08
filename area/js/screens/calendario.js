// Calendário: todos os eventos, confirmação de presença, lista de espera e convite por WhatsApp.

import * as api from '../../services/api.js';
import { $, $$, esc, hora, semanaCurta, mesAno, dataLonga, pontosTexto, TIPOS_EVENTO } from '../ui.js';
import { blocoData, chipSituacao } from '../componentes.js';

const botao = (acao, texto, estilo) => `<button class="button ${estilo} small" data-acao="${acao}">${texto}</button>`;

// Convite: abre o WhatsApp com a mensagem pronta (a pessoa escolhe quem recebe).
function linkWhatsapp(ev) {
  const site = new URL('..', location.href).href;
  const texto = `Vou no evento "${ev.titulo}" da ZWAY, ${dataLonga(ev.inicio)} às ${hora(ev.inicio)}${ev.local ? ` (${ev.local})` : ''}. Vem comigo! ${site}`;
  return `https://wa.me/?text=${encodeURIComponent(texto)}`;
}

function vagasTexto(ev) {
  const partes = [];
  if (ev.vagas != null) {
    partes.push(ev.lotado
      ? `Vagas esgotadas${ev.na_espera ? ` · ${ev.na_espera} na espera` : ''}`
      : `${ev.vagas_restantes} de ${ev.vagas} vagas`);
  }
  partes.push(`${ev.confirmados} ${ev.confirmados === 1 ? 'confirmado' : 'confirmados'}`);
  return partes.join(' · ');
}

function cartaoEvento(ev, destaqueId) {
  const m = ev.minha_presenca;
  let acoes = '';
  if (!ev.encerrado && !ev.cancelado) {
    if (!m) acoes += ev.lotado ? botao('confirmar', 'Entrar na lista de espera', 'outline') : botao('confirmar', 'Irei comparecer', 'primary');
    else if (!m.checkin) acoes += botao('cancelar', m.situacao === 'espera' ? 'Sair da lista de espera' : 'Cancelar presença', 'outline');
    acoes += `<a class="button outline small" href="${linkWhatsapp(ev)}" target="_blank" rel="noopener noreferrer">Compartilhar no WhatsApp</a>`;
  }
  return `
    <article class="evento${ev.id === destaqueId ? ' destaque' : ''}" data-evento="${esc(ev.id)}">
      ${blocoData(ev)}
      <div class="evento-corpo">
        <span class="mono evento-meta">${esc((TIPOS_EVENTO[ev.tipo] ?? ev.tipo).toUpperCase())} · ${semanaCurta(ev.inicio)} ${hora(ev.inicio)}–${hora(ev.fim)}</span>
        <h3>${esc(ev.titulo)}</h3>
        ${ev.local ? `<p class="evento-local">${esc(ev.local)}</p>` : ''}
        <p class="evento-desc">${esc(ev.descricao)}</p>
        <div class="evento-tags">
          <span class="chip">${pontosTexto(ev.pontos)} de presença</span>
          ${ev.encerrado || ev.cancelado ? '' : `<span class="chip">${esc(vagasTexto(ev))}</span>`}
          ${ev.livro ? `<a class="chip chip-link" href="#/cultura">Livro: ${esc(ev.livro.titulo)}</a>` : ''}
          ${ev.cancelado ? '<span class="chip chip-espera">CANCELADO</span>' : chipSituacao(ev)}
        </div>
        ${acoes ? `<div class="evento-acoes">${acoes}</div>` : ''}
      </div>
    </article>`;
}

function agruparPorMes(lista) {
  const grupos = [];
  for (const ev of lista) {
    const rotulo = mesAno(ev.inicio);
    const ultimo = grupos.at(-1);
    if (ultimo?.rotulo === rotulo) ultimo.itens.push(ev); else grupos.push({ rotulo, itens: [ev] });
  }
  return grupos;
}

export default async function calendario(raiz, ctx, params) {
  let eventos = await api.getEventos();
  const alvoId = params[0];
  let aba = eventos.find(e => e.id === alvoId)?.encerrado ? 'passados' : 'proximos';

  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ CALENDÁRIO ]</span>
      <h1>Encontros da comunidade.</h1>
    </header>
    <div class="segmento segmento-largo" role="group" aria-label="Período">
      <button type="button" data-aba="proximos"></button>
      <button type="button" data-aba="passados"></button>
    </div>
    <div id="lista-eventos"></div>`;

  const lista = $('#lista-eventos', raiz);

  function desenhar() {
    const proximos = eventos.filter(e => !e.encerrado);
    const passados = eventos.filter(e => e.encerrado).reverse();
    $('[data-aba=proximos]', raiz).textContent = `Próximos (${proximos.length})`;
    $('[data-aba=passados]', raiz).textContent = `Passados (${passados.length})`;
    $$('[data-aba]', raiz).forEach(b => b.setAttribute('aria-pressed', String(b.dataset.aba === aba)));
    const atuais = aba === 'proximos' ? proximos : passados;
    lista.innerHTML = atuais.length
      ? agruparPorMes(atuais).map(g => `<section class="grupo-mes"><h2 class="mono grupo-titulo">${esc(g.rotulo)}</h2><div class="grupo-eventos">${g.itens.map(ev => cartaoEvento(ev, alvoId)).join('')}</div></section>`).join('')
      : `<div class="estado"><p>${aba === 'proximos' ? '<strong>Novos encontros em breve.</strong> Assim que a agenda for definida, ela aparece aqui.' : 'Ainda não há eventos passados.'}</p></div>`;
  }

  raiz.addEventListener('click', async e => {
    const abaBtn = e.target.closest('[data-aba]');
    if (abaBtn) { aba = abaBtn.dataset.aba; desenhar(); return; }

    const acaoBtn = e.target.closest('[data-acao]');
    if (!acaoBtn) return;
    const id = acaoBtn.closest('[data-evento]').dataset.evento;
    const acao = acaoBtn.dataset.acao;
    acaoBtn.disabled = true;
    try {
      const atualizado = acao === 'confirmar' ? await api.confirmarPresenca(id) : await api.cancelarPresenca(id);
      eventos = eventos.map(ev => ev.id === id ? atualizado : ev);
      desenhar();
      const situacao = atualizado.minha_presenca?.situacao;
      ctx.toast(acao === 'confirmar'
        ? (situacao === 'espera' ? `Você entrou na lista de espera (posição ${atualizado.minha_presenca.posicao_espera}).` : 'Presença confirmada. Até lá!')
        : 'Presença cancelada.');
      $(`[data-evento="${CSS.escape(id)}"] [data-acao]`, raiz)?.focus();
    } catch (erro) {
      ctx.toast(erro.message);
      acaoBtn.disabled = false;
    }
  });

  desenhar();

  // Vindo do Início com #/calendario/<id>: rola até o evento e o destaca.
  if (alvoId) {
    const cartao = $(`[data-evento="${CSS.escape(alvoId)}"]`, raiz);
    cartao?.scrollIntoView({ block: 'center' });
  }
}
