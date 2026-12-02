// Pedaços de interface usados por mais de uma tela.

import { esc, avatar, icone, dia, mesCurto, dataCurta } from './ui.js';

export const ordinal = n => `${n}º`;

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

// Linha do ranking. `eu` destaca a linha da própria pessoa.
export const linhaRanking = (r, euId) => `
  <li class="ranking-linha${r.membro.id === euId ? ' eu' : ''}">
    <span class="ranking-pos mono">${ordinal(r.posicao)}</span>
    ${avatar(r.membro)}
    <span class="ranking-nome"><a href="#/membros/${encodeURIComponent(r.membro.id)}">${esc(r.membro.nome)}</a>${r.membro.id === euId ? ' <small class="mono">VOCÊ</small>' : ''}<small class="ranking-nivel mono">${esc(r.nivel)}</small></span>
    <b class="ranking-pontos">${r.pontos}<small class="mono"> PTS</small></b>
  </li>`;

// Selo (conquista). Bloqueado aparece apagado, com a regra.
export const selo = c => `
  <li class="selo${c.conquistada ? '' : ' bloqueado'}">
    <span class="selo-icone">${icone(c.conquistada ? 'selo' : 'cadeado')}</span>
    <span class="selo-texto"><strong>${esc(c.nome)}</strong><small>${esc(c.regra)}</small>${!c.conquistada && c.meta > 1 ? `<small class="selo-prog mono">${c.atual}/${c.meta}</small>` : ''}${c.conquistada && c.quando ? `<small class="selo-prog mono">Conquistado em ${esc(dataCurta(c.quando))}</small>` : ''}</span>
  </li>`;

// Capa de livro desenhada em CSS (sem imagens): usa a cor do livro.
export const capaLivro = livro => `<div class="capa-livro" style="--capa:${esc(livro.cor)}" aria-hidden="true"><span>${esc(livro.titulo)}</span><small class="mono">${esc(livro.autor)}</small></div>`;

export const TIPOS_PUBLICACAO = { video: 'Corte de vídeo', artigo: 'Artigo', noticia: 'Notícia' };
export const TIPOS_INDICACAO = { livro: 'Livro', filme: 'Filme', documentario: 'Documentário' };

// Mensagem padrão de estado vazio.
export const vazio = texto => `<p class="vazio">${esc(texto)}</p>`;
