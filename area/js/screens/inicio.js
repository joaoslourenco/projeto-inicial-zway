// Início: pontos, nível, próximos eventos, ranking da temporada, livro do mês, Conhecimento,
// novos membros e desafio do mês. Em grade no computador, uma coluna no celular.

import * as api from '../../services/api.js';
import { esc, avatar, primeiroNome, hora, semanaCurta, pontosTexto, barra, dataCurta, TIPOS_EVENTO } from '../ui.js';
import { blocoData, chipSituacao, linhaRanking, ordinal, selo, capaLivro, TIPOS_PUBLICACAO, vazio } from '../componentes.js';

export default async function inicio(raiz, ctx) {
  const eu = ctx.sessao;
  const gestor = eu.papel === 'gestor';
  const [resumo, ranking, temporada, eventos, livro, posts, diretorio, desafio, extrato, indicadores] = await Promise.all([
    api.getResumoPontos(), api.getRanking(), api.getTemporada(), api.getEventos(), api.getLivroDoMes(),
    api.getPublicacoes(), api.getDiretorio(), api.getDesafioAtual(),
    gestor ? Promise.resolve([]) : api.getExtrato(),
    gestor ? api.getIndicadores() : Promise.resolve(null)
  ]);

  const proximos = eventos.filter(e => !e.encerrado).slice(0, 3);
  const top3 = ranking.slice(0, 3);
  const meuRanking = ranking.find(r => r.membro.id === eu.id);
  const foraDoTop = meuRanking && meuRanking.posicao > 3;
  const novos = diretorio.filter(m => m.papel === 'membro').sort((a, b) => b.criado_em.localeCompare(a.criado_em)).slice(0, 3);
  const ultimaPublicacao = posts[0];

  // ---------- linha 1: pontos + nível ----------
  const cartaoPontos = gestor
    ? `<section class="card card-destaque" aria-labelledby="t-pontos">
         <span class="mono card-label" id="t-pontos">MODO GESTOR</span>
         <h2 class="card-titulo">O que precisa da sua atenção</h2>
         <ul class="lista-limpa pendencias">
           <li><b>${indicadores.pendencias.indicacoes}</b> indicações de livro para aprovar</li>
           <li><b>${indicadores.pendencias.conclusoes_livro}</b> conclusões de livro para confirmar</li>
           <li><b>${indicadores.pendencias.desafios}</b> desafios para confirmar</li>
         </ul>
         <a class="button primary" href="#/gestao">Abrir painel de gestão</a>
       </section>`
    : `<section class="card card-destaque" aria-labelledby="t-pontos">
         <span class="mono card-label" id="t-pontos">SEUS PONTOS</span>
         <p class="pontos-grande"><b>${resumo.total}</b> <span class="mono">PONTOS NO TOTAL</span></p>
         <p class="card-texto">Nesta temporada: <strong>${resumo.temporada} pts</strong>${resumo.posicao_temporada ? ` · você está em <strong>${ordinal(resumo.posicao_temporada)} lugar</strong> entre ${resumo.membros_no_ranking} membros` : ''}.</p>
         <p class="card-texto subtle">${esc(temporada.nome)} termina em ${temporada.dias_restantes} ${temporada.dias_restantes === 1 ? 'dia' : 'dias'}. Pontos nunca são gastos.</p>
         <a class="text-link" href="#/pontos">Como ganhar pontos</a>
       </section>`;

  const cartaoNivel = gestor
    ? `<section class="card" aria-labelledby="t-nivel">
         <h2 class="card-titulo" id="t-nivel">Resumo da comunidade</h2>
         <ul class="lista-limpa pendencias">
           <li><b>${indicadores.novos_membros.quantidade}</b> novos membros nos últimos 30 dias</li>
           <li><b>${indicadores.taxa_retorno.percentual}%</b> de taxa de retorno</li>
           <li><b>${indicadores.media_feedback.media ?? '–'}</b> nota média dos eventos</li>
         </ul>
         <a class="text-link" href="#/gestao/resumo">Ver indicadores</a>
       </section>`
    : `<section class="card" aria-labelledby="t-nivel">
         <div class="card-topo"><h2 class="card-titulo" id="t-nivel">Nível: ${esc(resumo.nivel.nome)}</h2><span class="mono card-label">${resumo.selos_conquistados}/${resumo.selos_total} SELOS</span></div>
         ${resumo.proximo_nivel
           ? `${barra(resumo.progresso, `Progresso para o nível ${resumo.proximo_nivel.nome}`)}
              <p class="card-texto">Faltam <strong>${resumo.faltam} pts</strong> para <strong>${esc(resumo.proximo_nivel.nome)}</strong>: ${esc(resumo.proximo_beneficio)}</p>`
           : '<p class="card-texto">Você chegou ao nível mais alto. Obrigado por construir a comunidade.</p>'}
         ${resumo.selos_recentes.length
           ? `<div><span class="mono card-label">ÚLTIMOS SELOS</span><ul class="lista-limpa selos selos-compacto">${resumo.selos_recentes.map(selo).join('')}</ul></div>`
           : '<p class="card-texto subtle">Seus selos aparecem aqui conforme você participa.</p>'}
       </section>`;

  // ---------- linha 2: eventos + ranking ----------
  const linhaEvento = ev => `
    <li><a class="evento-mini" href="#/calendario/${encodeURIComponent(ev.id)}">
      ${blocoData(ev)}
      <div class="evento-mini-corpo">
        <span class="mono">${esc((TIPOS_EVENTO[ev.tipo] ?? ev.tipo).toUpperCase())} · ${semanaCurta(ev.inicio)} ${hora(ev.inicio)}</span>
        <strong>${esc(ev.titulo)}</strong>
        <span class="evento-mini-tags"><span class="chip">${pontosTexto(ev.pontos)}</span>${chipSituacao(ev)}</span>
      </div>
    </a></li>`;

  const cartaoEventos = `
    <section class="card" aria-labelledby="t-eventos">
      <div class="card-topo"><h2 class="card-titulo" id="t-eventos">Próximos eventos</h2></div>
      ${proximos.length ? `<ul class="lista-limpa">${proximos.map(linhaEvento).join('')}</ul>` : vazio('Nenhum evento marcado por enquanto.')}
      <a class="button primary" href="#/calendario">Abrir calendário</a>
    </section>`;

  const cartaoRanking = `
    <section class="card" aria-labelledby="t-ranking">
      <div class="card-topo"><h2 class="card-titulo" id="t-ranking">Ranking da temporada</h2><a class="text-link" href="#/ranking">Ver completo</a></div>
      <ol class="ranking-lista">
        ${top3.map(r => linhaRanking(r, eu.id)).join('')}
        ${foraDoTop ? `<li class="ranking-separador" aria-hidden="true">···</li>${linhaRanking(meuRanking, eu.id)}` : ''}
      </ol>
    </section>`;

  // ---------- linha 3: livro do mês + Conhecimento + novos membros ----------
  const cartaoLivro = `
    <section class="card" aria-labelledby="t-livro">
      <div class="card-topo"><h2 class="card-titulo" id="t-livro">Livro do mês</h2><a class="text-link" href="#/cultura">Cultura</a></div>
      ${livro
        ? `<div class="livro-mini">${capaLivro(livro)}<div><strong>${esc(livro.titulo)}</strong><p class="card-texto">${esc(livro.autor)}</p><p class="card-texto subtle">${livro.leitores} ${livro.leitores === 1 ? 'pessoa concluiu' : 'pessoas concluíram'}</p></div></div>`
        : vazio('Ainda não há um livro do mês definido.')}
    </section>`;

  const cartaoPublicacao = `
    <section class="card" aria-labelledby="t-pub">
      <div class="card-topo"><h2 class="card-titulo" id="t-pub">Campo do Conhecimento</h2><a class="text-link" href="#/conhecimento">Ver tudo</a></div>
      ${ultimaPublicacao
        ? `<span class="mono card-label">${esc(TIPOS_PUBLICACAO[ultimaPublicacao.tipo].toUpperCase())} · ${esc(dataCurta(ultimaPublicacao.criado_em))}</span>
           <a class="card-link-titulo" href="#/conhecimento">${esc(ultimaPublicacao.titulo)}</a>
           <p class="card-texto">${esc(ultimaPublicacao.resumo)}</p>
           <p class="card-texto subtle">${ultimaPublicacao.curtidas} curtidas · ${ultimaPublicacao.comentarios} comentários</p>`
        : vazio('Nenhuma publicação ainda.')}
    </section>`;

  const cartaoNovos = `
    <section class="card" aria-labelledby="t-novos">
      <div class="card-topo"><h2 class="card-titulo" id="t-novos">Novos membros</h2><a class="text-link" href="#/membros">Todos</a></div>
      ${novos.length
        ? `<ul class="lista-limpa lista-pessoas">${novos.map(m => `<li><a href="#/membros/${encodeURIComponent(m.id)}">${avatar(m)}<span><strong>${esc(m.nome)}</strong><small>${esc(m.estuda_ou_faz || 'Acabou de chegar')}</small></span></a></li>`).join('')}</ul>`
        : vazio('Ninguém novo por enquanto.')}
    </section>`;

  // ---------- linha 4: desafio do mês + últimos pontos ----------
  let cartaoDesafio = '';
  if (desafio) {
    const total = desafio.criterios.length;
    const feitos = desafio.meu_progresso?.criterios_feitos.length ?? 0;
    const status = desafio.meu_progresso?.status;
    cartaoDesafio = `
      <section class="card" aria-labelledby="t-desafio">
        <div class="card-topo"><h2 class="card-titulo" id="t-desafio">${esc(desafio.titulo)}</h2><span class="chip">${pontosTexto(desafio.pontos)}</span></div>
        ${gestor
          ? `<p class="card-texto">${desafio.contagem.aguardando} aguardando confirmação · ${desafio.contagem.em_andamento} em andamento · ${desafio.contagem.confirmado} confirmados.</p><a class="text-link" href="#/gestao/pontos">Gerenciar desafios</a>`
          : `${barra(feitos / total, 'Progresso no desafio')}
             <p class="card-texto">${status === 'confirmado' ? '✓ Desafio confirmado. Pontos lançados!' : status === 'aguardando' ? 'Tudo feito. Aguardando a confirmação de um gestor.' : `${feitos} de ${total} critérios cumpridos.`}</p>
             <a class="text-link" href="#/pontos">Ver critérios</a>`}
      </section>`;
  }
  const ultimos = extrato.slice(0, 4);
  const cartaoExtrato = gestor || !ultimos.length ? '' : `
    <section class="card" aria-labelledby="t-extrato">
      <div class="card-topo"><h2 class="card-titulo" id="t-extrato">Últimos pontos</h2><a class="text-link" href="#/pontos">Extrato</a></div>
      <ul class="lista-limpa extrato">
        ${ultimos.map(l => `<li><span>${esc(l.descricao)}</span><b class="${l.pontos < 0 ? 'negativo' : ''}">${pontosTexto(l.pontos)}</b></li>`).join('')}
      </ul>
    </section>`;

  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ INÍCIO ]</span>
      <h1>Olá, ${esc(primeiroNome(eu.nome))}.</h1>
    </header>
    <div class="linhas">
      <div class="linha linha-1-1">${cartaoPontos}${cartaoNivel}</div>
      <div class="linha linha-2-1">${cartaoEventos}${cartaoRanking}</div>
      <div class="linha linha-3">${cartaoLivro}${cartaoPublicacao}${cartaoNovos}</div>
      ${cartaoDesafio || cartaoExtrato ? `<div class="linha linha-1-1">${cartaoDesafio}${cartaoExtrato}</div>` : ''}
    </div>`;
}
