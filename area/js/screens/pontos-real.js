// Pontos (dados reais): total, temporada, posição e extrato. Níveis, conquistas e desafios chegam depois.
import * as api from '../../services/api.js';
import { esc, dataHora, pontosTexto } from '../ui.js';

export default async function pontos(raiz) {
  const [resumo, temporada, extrato] = await Promise.all([api.getResumoPontos(), api.getTemporada().catch(() => null), api.getExtrato()]);
  raiz.innerHTML = `
    <header class="pagina-topo"><span class="mono pagina-label">[ PONTOS ]</span><h1>Seus pontos.</h1></header>
    <section class="card"><h2 class="card-titulo">Resumo</h2>
      <p class="card-texto"><strong>${esc(resumo.total)} pontos no total.</strong>${temporada && !temporada.sem_temporada ? ` ${esc(resumo.temporada)} pts na ${esc(temporada.nome)}${resumo.posicao_temporada ? `, ${esc(resumo.posicao_temporada)}º lugar entre ${esc(resumo.membros_no_ranking)}` : ''}. Faltam ${esc(temporada.dias_restantes)} dias.` : ''}</p>
      <p class="card-texto subtle">Pontos nunca são gastos. Níveis, conquistas e desafios do mês chegam nas próximas etapas.</p></section>
    <section class="card"><h2 class="card-titulo">Extrato de pontos</h2>
      ${extrato.length ? `<ul class="lista-limpa extrato">${extrato.map(l => `<li class="${l.pontos < 0 ? 'estorno' : ''}${l.estornado ? ' estornado' : ''}"><span><strong>${esc(l.descricao)}</strong><small class="mono">${esc(dataHora(l.criado_em))}${l.estornado ? ' · ESTORNADO' : ''}</small></span><b class="${l.pontos < 0 ? 'negativo' : ''}">${pontosTexto(l.pontos)}</b></li>`).join('')}</ul>
      <p class="card-texto subtle">O histórico nunca é apagado: correções aparecem como estornos (pontos negativos).</p>` : '<p class="vazio">Você ainda não tem pontos. Participe de um encontro!</p>'}</section>`;
}
