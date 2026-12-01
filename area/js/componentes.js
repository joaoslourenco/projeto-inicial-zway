// Pedaços de interface usados por mais de uma tela.

import { dia, mesCurto } from './ui.js';

// Bloco de data (dia grande + mês) mostrado ao lado dos eventos.
export const blocoData = ev => `<div class="evento-data" aria-hidden="true"><b>${dia(ev.inicio)}</b><span class="mono">${mesCurto(ev.inicio)}</span></div>`;

// Situação da pessoa em relação ao evento, em uma etiqueta curta.
export function chipSituacao(ev) {
  const minha = ev.minha_presenca;
  if (ev.encerrado) {
    if (minha?.checkin) return '<span class="chip chip-ok">✓ Presença registrada</span>';
    if (minha?.situacao === 'confirmado') return '<span class="chip">Presença não registrada</span>';
    return '';
  }
  if (minha?.situacao === 'confirmado') return '<span class="chip chip-ok">✓ Presença confirmada</span>';
  if (minha?.situacao === 'espera') return `<span class="chip chip-espera">Lista de espera · posição ${minha.posicao_espera}</span>`;
  if (ev.lotado) return '<span class="chip chip-lotado">Lotado</span>';
  return '';
}
