// Painel de gestão (só gestores). Quatro abas por rota: #/gestao/eventos, /pontos, /cultura e /resumo.
// Cada aba é um módulo separado em gestao/. As regras de permissão moram no services/api.js.

import { $, esc, carregandoHtml, erroHtml } from '../ui.js';
import { MODO } from '../../services/api.js';

// Modo real (corte 1): acessos, pré-cadastros e indicações. Cultura e resumo ficam para depois.
const ABAS = MODO === 'real' ? [
  { id: 'eventos', rotulo: 'Eventos e presenças' },
  { id: 'pontos', rotulo: 'Pontos', arquivo: 'pontos-real' },
  { id: 'acessos', rotulo: 'Acessos' },
  { id: 'pre-cadastros', rotulo: 'Pré-cadastros' },
  { id: 'indicacoes', rotulo: 'Indicações' }
] : [
  { id: 'eventos', rotulo: 'Eventos e presenças' },
  { id: 'pontos', rotulo: 'Pontos' },
  { id: 'cultura', rotulo: 'Cultura' },
  { id: 'resumo', rotulo: 'Resumo' }
];

export default async function gestao(raiz, ctx, params) {
  const aba = ABAS.find(a => a.id === params[0]) ?? ABAS[0];
  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ PAINEL DE GESTÃO ]</span>
      <h1>Cuidando da comunidade.</h1>
    </header>
    <nav class="abas" aria-label="Seções da gestão">
      ${ABAS.map(a => `<a href="#/gestao/${a.id}"${a.id === aba.id ? ' aria-current="page"' : ''}>${esc(a.rotulo)}</a>`).join('')}
    </nav>
    <div id="gestao-aba">${carregandoHtml()}</div>`;

  const destino = $('#gestao-aba', raiz);
  try {
    const modulo = await import(`./gestao/${aba.arquivo ?? aba.id}.js`);
    destino.replaceChildren();
    await modulo.default(destino, ctx);
  } catch (erro) {
    console.error(erro);
    destino.innerHTML = erroHtml('Não foi possível carregar esta seção.');
    $('[data-tentar-novamente]', destino)?.addEventListener('click', () => gestao(raiz, ctx, params));
  }
}
