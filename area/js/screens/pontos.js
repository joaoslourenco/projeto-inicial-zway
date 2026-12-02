// Pontos e Recompensas: nível e benefícios, como ganhar pontos, conquistas, desafio do mês,
// prêmios da temporada e extrato (com estornos). Pontos nunca são gastos: benefícios vêm do nível.

import * as api from '../../services/api.js';
import { $, esc, barra, pontosTexto, dataHora, dataCurta, icone } from '../ui.js';
import { selo, ordinal } from '../componentes.js';

export default async function pontos(raiz, ctx) {
  const eu = ctx.sessao;
  const gestor = eu.papel === 'gestor';
  const [resumo, regras, conquistas, temporada, extrato] = await Promise.all([
    api.getResumoPontos(), api.getRegrasPontos(), api.getConquistas(), api.getTemporada(), api.getExtrato()
  ]);
  let desafio = await api.getDesafioAtual();

  const cartaoNivel = `
    <section class="card card-destaque" aria-labelledby="t-nivel">
      <span class="mono card-label">${gestor ? 'NÍVEIS' : 'SEU NÍVEL'}</span>
      <h2 class="card-titulo" id="t-nivel">${gestor ? 'Níveis e benefícios' : esc(resumo.nivel.nome)}</h2>
      ${gestor ? '' : `<p class="card-texto"><strong>${resumo.total} pontos no total.</strong> ${resumo.proximo_nivel ? `Faltam ${resumo.faltam} para ${esc(resumo.proximo_nivel.nome)}.` : 'Você está no nível mais alto.'}</p>
        ${resumo.proximo_nivel ? barra(resumo.progresso, `Progresso para o nível ${resumo.proximo_nivel.nome}`) : ''}`}
      <ol class="niveis lista-limpa">
        ${resumo.niveis.map(n => `
          <li class="nivel${n.desbloqueado ? ' ok' : ''}${n.atual && !gestor ? ' atual' : ''}">
            <span class="nivel-marca">${icone(n.desbloqueado && !gestor ? 'selo' : 'cadeado')}</span>
            <span class="nivel-texto"><strong>${esc(n.nome)} <small class="mono">${n.minimo} PTS</small></strong><small>${esc(n.beneficio)}</small>
            ${n.atual && !gestor ? '<small class="mono nivel-aqui">VOCÊ ESTÁ AQUI</small>' : ''}</span>
          </li>`).join('')}
      </ol>
      <p class="card-texto subtle">Pontos nunca são gastos. Os benefícios são desbloqueados ao chegar em cada nível.</p>
    </section>`;

  const cartaoTemporada = `
    <section class="card" aria-labelledby="t-temp">
      <span class="mono card-label">TEMPORADA</span>
      <h2 class="card-titulo" id="t-temp">${esc(temporada.nome)}</h2>
      ${barra(temporada.progresso, 'Andamento da temporada')}
      <p class="card-texto">${temporada.encerrada ? 'Temporada encerrada.' : `Termina em <strong>${temporada.dias_restantes} ${temporada.dias_restantes === 1 ? 'dia' : 'dias'}</strong> (${esc(dataCurta(temporada.fim))}).`}
        ${gestor ? '' : `Você tem <strong>${resumo.temporada} pts</strong> na temporada${resumo.posicao_temporada ? ` e está em ${ordinal(resumo.posicao_temporada)} lugar` : ''}.`}</p>
      <span class="mono card-label">PRÊMIOS DA TEMPORADA</span>
      <ul class="lista-limpa premios">
        ${temporada.premios.map(p => `<li><strong>${esc(p.posicoes)}</strong><span>${esc(p.premio)}</span></li>`).join('')}
      </ul>
      <a class="text-link" href="#/ranking">Ver ranking</a>
    </section>`;

  const cartaoRegras = `
    <section class="card" aria-labelledby="t-regras">
      <h2 class="card-titulo" id="t-regras">Como ganhar pontos</h2>
      <ul class="lista-limpa regras">
        ${regras.map(r => `
          <li>
            <span class="regra-texto"><strong>${esc(r.rotulo)}</strong><small>${esc(r.como)}</small></span>
            <span class="chip chip-link">${r.tipo === 'desafio' ? 'Varia' : `+${r.pontos} pts`}${r.limite_semanal ? ` · até ${r.limite_semanal}/semana` : ''}</span>
          </li>`).join('')}
      </ul>
      <p class="card-texto subtle">Os valores podem mudar. Pontos já ganhos nunca são alterados.</p>
    </section>`;

  const blocoDesafio = () => {
    if (!desafio) return `<section class="card" id="cartao-desafio"><h2 class="card-titulo">Desafio do mês</h2><p class="vazio">Não há desafio ativo agora. O próximo é publicado no começo do mês.</p></section>`;
    const meu = desafio.meu_progresso;
    const feitos = new Set(meu?.criterios_feitos ?? []);
    const travado = meu?.status === 'confirmado' || gestor;
    return `
      <section class="card" id="cartao-desafio" aria-labelledby="t-desafio">
        <div class="card-topo"><h2 class="card-titulo" id="t-desafio">${esc(desafio.titulo)}</h2><span class="chip">${pontosTexto(desafio.pontos)}</span></div>
        <p class="card-texto">${esc(desafio.descricao)}</p>
        ${gestor ? '' : barra(feitos.size / desafio.criterios.length, 'Progresso no desafio')}
        <ul class="lista-limpa criterios">
          ${desafio.criterios.map((c, i) => `
            <li><label class="check"><input type="checkbox" data-criterio="${i}" ${feitos.has(i) ? 'checked' : ''} ${travado ? 'disabled' : ''}><span>${esc(c)}</span></label></li>`).join('')}
        </ul>
        <p class="card-texto subtle" id="desafio-status">${gestor ? 'Gestores confirmam os desafios no painel de gestão.'
          : meu?.status === 'confirmado' ? '✓ Desafio confirmado. Pontos lançados!'
          : meu?.status === 'aguardando' ? 'Você cumpriu tudo. Aguardando a confirmação de um gestor, que lança os pontos.'
          : `${feitos.size} de ${desafio.criterios.length} critérios. Marque conforme for cumprindo; um gestor confirma no final.`}</p>
      </section>`;
  };

  const cartaoConquistas = `
    <section class="card" aria-labelledby="t-selos">
      <div class="card-topo"><h2 class="card-titulo" id="t-selos">Conquistas</h2><span class="mono card-label">${conquistas.filter(c => c.conquistada).length}/${conquistas.length}</span></div>
      <p class="card-texto">Selos únicos exibidos no seu perfil. São calculados a partir da sua participação, ninguém marca à mão.</p>
      <ul class="lista-limpa selos">${[...conquistas].sort((a, b) => Number(b.conquistada) - Number(a.conquistada)).map(selo).join('')}</ul>
    </section>`;

  const cartaoExtrato = `
    <section class="card" aria-labelledby="t-extrato">
      <h2 class="card-titulo" id="t-extrato">Extrato de pontos</h2>
      ${extrato.length ? `
        <ul class="lista-limpa extrato extrato-lista">
          ${extrato.map(l => `
            <li class="${l.pontos < 0 ? 'estorno' : ''}${l.estornado ? ' estornado' : ''}">
              <span><strong>${esc(l.descricao)}</strong><small class="mono">${esc(dataHora(l.criado_em))}${l.estornado ? ' · ESTORNADO' : ''}${l.pontos < 0 ? ' · ESTORNO' : ''}</small></span>
              <b class="${l.pontos < 0 ? 'negativo' : ''}">${pontosTexto(l.pontos)}</b>
            </li>`).join('')}
        </ul>
        <p class="card-texto subtle">O histórico nunca é apagado: correções aparecem como estornos (pontos negativos).</p>`
        : '<p class="vazio">Você ainda não tem lançamentos. Vá a um evento e comece a pontuar.</p>'}
    </section>`;

  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ PONTOS E RECOMPENSAS ]</span>
      <h1>Participar vale a pena.</h1>
      <p class="pagina-intro">Cada contribuição vira pontos. Os pontos definem seu nível, e o nível libera benefícios. Nada é gasto: quanto mais você participa, mais você desbloqueia.</p>
    </header>
    <div class="linhas">
      <div class="linha linha-1-1">${cartaoNivel}${cartaoTemporada}</div>
      <div class="linha linha-1-1">${cartaoRegras}<div id="slot-desafio">${blocoDesafio()}</div></div>
      ${cartaoConquistas}
      ${cartaoExtrato}
    </div>`;

  // Marcar critérios do desafio (membro).
  raiz.addEventListener('change', async e => {
    const caixa = e.target.closest('[data-criterio]');
    if (!caixa || !desafio) return;
    caixa.disabled = true;
    try {
      desafio = await api.marcarCriterio(desafio.id, Number(caixa.dataset.criterio), caixa.checked);
      $('#slot-desafio', raiz).innerHTML = blocoDesafio();
      if (desafio.meu_progresso?.status === 'aguardando') ctx.toast('Tudo cumprido! Um gestor vai confirmar.');
      $(`[data-criterio="${caixa.dataset.criterio}"]`, raiz)?.focus();
    } catch (erro) {
      caixa.checked = !caixa.checked;
      caixa.disabled = false;
      ctx.toast(erro.message);
    }
  });
}
