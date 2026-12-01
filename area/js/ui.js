// Helpers de interface compartilhados pelas telas.

export const $ = (seletor, escopo = document) => escopo.querySelector(seletor);
export const $$ = (seletor, escopo = document) => [...escopo.querySelectorAll(seletor)];

// Todo texto vindo de dados passa por aqui antes de entrar em innerHTML.
export const esc = valor => String(valor ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

export const primeiroNome = nome => String(nome ?? '').trim().split(/\s+/)[0] ?? '';

export function iniciais(nome) {
  const partes = String(nome ?? '').trim().split(/\s+/).filter(Boolean);
  if (!partes.length) return '?';
  return (partes[0][0] + (partes.length > 1 ? partes.at(-1)[0] : '')).toUpperCase();
}

// Avatar de iniciais (membros ainda não têm foto nesta fase).
export const avatar = (membro, classe = '') =>
  `<span class="avatar ${classe}" aria-hidden="true">${esc(iniciais(membro?.nome))}</span>`;

// ---------- datas (pt-BR) ----------
const fmt = (opcoes) => new Intl.DateTimeFormat('pt-BR', opcoes);
const fHora = fmt({ hour: '2-digit', minute: '2-digit' });
const fDia = fmt({ day: '2-digit' });
const fMesCurto = fmt({ month: 'short' });
const fSemana = fmt({ weekday: 'short' });
const fMesAno = fmt({ month: 'long', year: 'numeric' });
const fLonga = fmt({ weekday: 'long', day: 'numeric', month: 'long' });

export const hora = iso => fHora.format(new Date(iso));
export const dia = iso => fDia.format(new Date(iso));
export const mesCurto = iso => fMesCurto.format(new Date(iso)).replace('.', '').toUpperCase();
export const semanaCurta = iso => fSemana.format(new Date(iso)).replace('.', '').toUpperCase();
export const mesAno = iso => fMesAno.format(new Date(iso)).toUpperCase();
export const dataLonga = iso => fLonga.format(new Date(iso));

export const pontosTexto = n => `${n > 0 ? '+' : ''}${n} pts`;

export const TIPOS_EVENTO = {
  debate: 'Debate', livros: 'Livros', empreendedorismo: 'Empreendedorismo',
  palestra: 'Palestra', brainstorming: 'Brainstorming', bemestar: 'Bem-estar', corrida: 'Corrida e esportes'
};

// ---------- ícones (traços simples, herdam a cor do texto) ----------
const ICONES = {
  inicio: '<path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/>',
  calendario: '<rect x="3" y="5" width="18" height="16"/><path d="M3 10h18M8 3v4M16 3v4"/>',
  cultura: '<path d="M12 6c-2-1.5-5-2-8-2v14c3 0 6 .5 8 2 2-1.5 5-2 8-2V4c-3 0-6 .5-8 2z"/><path d="M12 6v14"/>',
  conhecimento: '<path d="M9 18h6M10 21h4"/><path d="M12 3a6 6 0 0 0-4 10c1 1 1 2 1 3h6c0-1 0-2 1-3a6 6 0 0 0-4-10z"/>',
  membros: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c0-4 3-6 6.5-6s6.5 2 6.5 6"/><circle cx="17" cy="9" r="2.5"/><path d="M17 14c3 0 4.5 2 4.5 5"/>',
  mais: '<circle cx="5" cy="12" r="1.4" fill="currentColor"/><circle cx="12" cy="12" r="1.4" fill="currentColor"/><circle cx="19" cy="12" r="1.4" fill="currentColor"/>',
  ranking: '<path d="M7 4h10v5a5 5 0 0 1-10 0z"/><path d="M7 6H4v2a3 3 0 0 0 3 3M17 6h3v2a3 3 0 0 1-3 3M12 14v4M8 21h8"/>',
  pontos: '<path d="M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z"/>',
  feedback: '<path d="M4 5h16v11H9l-5 4z"/>',
  config: '<circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2"/>',
  gestao: '<path d="M12 3l8 3v6c0 5-4 8-8 9-4-1-8-4-8-9V6z"/>',
  sair: '<path d="M9 4H4v16h5M16 8l4 4-4 4M20 12H9"/>',
  voltar: '<path d="M19 12H5M11 6l-6 6 6 6"/>'
};
export const icone = nome => `<svg class="icone" viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="square" aria-hidden="true">${ICONES[nome] ?? ''}</svg>`;

// ---------- estados ----------
export const carregandoHtml = (texto = 'Carregando') => `<p class="estado mono" role="status">${esc(texto)}…</p>`;
export const erroHtml = (mensagem) => `<div class="estado estado-erro" role="alert"><p>${esc(mensagem)}</p><button class="button outline small" data-tentar-novamente>Tentar novamente</button></div>`;

// ---------- avisos rápidos ----------
let timerToast;
export function toast(mensagem) {
  let el = $('#toast');
  if (!el) {
    el = document.createElement('div');
    el.id = 'toast';
    el.className = 'toast';
    el.setAttribute('role', 'status');
    el.setAttribute('aria-live', 'polite');
    document.body.append(el);
  }
  el.textContent = mensagem;
  el.classList.add('visivel');
  clearTimeout(timerToast);
  timerToast = setTimeout(() => el.classList.remove('visivel'), 3200);
}

// ---------- painel inferior (menu "Mais") ----------
let focoAnterior;
export function fecharSheet() {
  const raiz = $('#modal-root');
  if (!raiz?.firstChild) return;
  raiz.replaceChildren();
  document.body.classList.remove('modal-open');
  focoAnterior?.focus?.();
}
export function abrirSheet(titulo, conteudoHtml) {
  focoAnterior = document.activeElement;
  $('#modal-root').innerHTML = `<div class="sheet-fundo"><section class="sheet" role="dialog" aria-modal="true" aria-labelledby="sheet-titulo"><div class="sheet-topo"><h2 id="sheet-titulo" class="mono">${esc(titulo)}</h2><button class="sheet-fechar" aria-label="Fechar">×</button></div>${conteudoHtml}</section></div>`;
  document.body.classList.add('modal-open');
  const fundo = $('.sheet-fundo');
  fundo.addEventListener('click', e => { if (e.target === fundo || e.target.closest('.sheet-fechar') || e.target.closest('[data-fecha-sheet]')) fecharSheet(); });
  $('.sheet-fechar').focus();
  return $('.sheet');
}
document.addEventListener('keydown', e => {
  if (!$('.sheet')) return;
  if (e.key === 'Escape') { e.preventDefault(); fecharSheet(); return; }
  if (e.key === 'Tab') {
    const focaveis = $$('button, a[href]', $('.sheet'));
    const primeiro = focaveis[0], ultimo = focaveis.at(-1);
    if (e.shiftKey && document.activeElement === primeiro) { e.preventDefault(); ultimo.focus(); }
    else if (!e.shiftKey && document.activeElement === ultimo) { e.preventDefault(); primeiro.focus(); }
  }
});
