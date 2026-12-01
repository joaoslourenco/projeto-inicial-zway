// Marcador das telas que ainda não foram construídas nesta etapa do protótipo.

import { esc } from '../ui.js';

export default function embreve(raiz, ctx) {
  raiz.innerHTML = `
    <header class="pagina-topo"><span class="mono pagina-label">[ ${esc(ctx.rota.rotulo.toUpperCase())} ]</span><h1>${esc(ctx.rota.rotulo)}</h1></header>
    <div class="estado">
      <p>Esta tela chega nas próximas etapas do protótipo.</p>
      <a class="button outline small" href="#/inicio">Voltar ao início</a>
    </div>`;
}
