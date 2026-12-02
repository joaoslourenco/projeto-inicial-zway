// Gestão › Cultura: livro do mês, confirmar livros concluídos (gera os pontos), aprovar indicações
// de livros (gera os pontos) e gerenciar filmes e documentários.

import * as api from '../../../services/api.js';
import { $, esc, pontosTexto, dataCurta } from '../../ui.js';
import { abrirFormulario } from '../../formularios.js';
import { capaLivro, TIPOS_INDICACAO, vazio } from '../../componentes.js';

export default async function cultura(raiz, ctx) {
  async function desenhar() {
    const [livroDoMes, livros, conclusoes, indicacoes, regras] = await Promise.all([
      api.getLivroDoMes(), api.getLivros(), api.getConclusoesPendentes(), api.getIndicacoes(), api.getRegrasPontos()
    ]);
    const pLivro = regras.find(r => r.tipo === 'livro_do_mes')?.pontos ?? 0;
    const pIndicar = regras.find(r => r.tipo === 'indicar_livro')?.pontos ?? 0;
    const pendentes = indicacoes.filter(i => i.tipo === 'livro' && i.status === 'pendente');
    const midia = indicacoes.filter(i => i.tipo !== 'livro');

    const cartaoLivro = `
      <section class="card card-destaque" aria-labelledby="t-livro-g">
        <div class="card-topo"><h2 class="card-titulo" id="t-livro-g">Livro do mês</h2><button class="button primary small" id="definir-livro">Definir livro do mês</button></div>
        ${livroDoMes ? `<div class="livro-destaque">${capaLivro(livroDoMes)}<div class="livro-destaque-texto"><strong>${esc(livroDoMes.titulo)}</strong><p class="card-texto">${esc(livroDoMes.autor)}</p><p class="card-texto subtle">${livroDoMes.leitores} concluíram · ${livroDoMes.eventos.length} eventos ligados</p></div></div>` : vazio('Nenhum livro do mês definido.')}
      </section>`;

    const cartaoConclusoes = `
      <section class="card" aria-labelledby="t-concl">
        <h2 class="card-titulo" id="t-concl">Confirmar livros concluídos ${conclusoes.length ? `<span class="chip chip-espera">${conclusoes.length}</span>` : ''}</h2>
        <p class="card-texto">O membro marca o livro como lido e você confirma. Cada livro rende ${pontosTexto(pLivro)} uma única vez.</p>
        ${conclusoes.length ? `<ul class="lista-limpa lista-gestao">${conclusoes.map(c => `
          <li data-conclusao="${esc(c.id)}"><div class="lista-gestao-texto"><strong>${esc(c.membro.nome)}</strong><small>Concluiu “${esc(c.livro.titulo)}” em ${esc(dataCurta(c.atualizado_em))}</small></div>
          <div class="lista-gestao-acoes"><button class="button primary small" data-confirmar-livro>Confirmar (${pontosTexto(pLivro)})</button></div></li>`).join('')}</ul>` : vazio('Nenhuma conclusão aguardando.')}
      </section>`;

    const cartaoIndicacoes = `
      <section class="card" aria-labelledby="t-ind-g">
        <h2 class="card-titulo" id="t-ind-g">Aprovar indicações de livros ${pendentes.length ? `<span class="chip chip-espera">${pendentes.length}</span>` : ''}</h2>
        <p class="card-texto">Ao aprovar, o livro entra na biblioteca e quem indicou ganha ${pontosTexto(pIndicar)}.</p>
        ${pendentes.length ? `<ul class="lista-limpa lista-gestao">${pendentes.map(i => `
          <li data-indicacao="${esc(i.id)}"><div class="lista-gestao-texto"><strong>${esc(i.titulo)}</strong><small>${esc(i.autor)} · por ${esc(i.membro?.nome ?? '')}</small>${i.motivo ? `<small>“${esc(i.motivo)}”</small>` : ''}</div>
          <div class="lista-gestao-acoes"><button class="button primary small" data-aprovar>Aprovar</button><button class="button outline small" data-recusar>Recusar</button></div></li>`).join('')}</ul>` : vazio('Nenhuma indicação pendente.')}
      </section>`;

    const cartaoMidia = `
      <section class="card" aria-labelledby="t-midia-g">
        <div class="card-topo"><h2 class="card-titulo" id="t-midia-g">Filmes e documentários</h2><button class="button primary small" id="nova-midia">Adicionar</button></div>
        ${midia.length ? `<ul class="lista-limpa lista-gestao">${midia.map(i => `
          <li data-indicacao="${esc(i.id)}"><div class="lista-gestao-texto"><strong>${esc(i.titulo)}</strong><small class="mono">${esc(TIPOS_INDICACAO[i.tipo].toUpperCase())} · ${esc(i.autor)}</small></div>
          <div class="lista-gestao-acoes"><button class="button outline small" data-remover>Remover</button></div></li>`).join('')}</ul>` : vazio('Nenhuma indicação de filme ou documentário.')}
      </section>`;

    raiz.innerHTML = `
      <div class="linhas">
        <div class="linha linha-1-1">${cartaoLivro}${cartaoConclusoes}</div>
        <div class="linha linha-1-1">${cartaoIndicacoes}${cartaoMidia}</div>
      </div>`;
    raiz._livros = livros;
  }

  raiz.addEventListener('click', async e => {
    try {
      if (e.target.closest('#definir-livro')) { abrirFormLivro(ctx, raiz._livros, desenhar); return; }
      if (e.target.closest('#nova-midia')) { abrirFormMidia(ctx, desenhar); return; }
      const concl = e.target.closest('[data-conclusao]');
      if (concl && e.target.closest('[data-confirmar-livro]')) { await api.confirmarConclusaoLivro(concl.dataset.conclusao); ctx.toast('Conclusão confirmada. Pontos lançados.'); await desenhar(); return; }
      const ind = e.target.closest('[data-indicacao]');
      if (!ind) return;
      if (e.target.closest('[data-aprovar]')) { await api.decidirIndicacao(ind.dataset.indicacao, true); ctx.toast('Indicação aprovada. Pontos lançados e livro na biblioteca.'); }
      else if (e.target.closest('[data-recusar]')) { await api.decidirIndicacao(ind.dataset.indicacao, false); ctx.toast('Indicação recusada.'); }
      else if (e.target.closest('[data-remover]')) { if (!globalThis.confirm('Remover esta indicação?')) return; await api.removerIndicacao(ind.dataset.indicacao); ctx.toast('Removida.'); }
      else return;
      await desenhar();
    } catch (erro) { ctx.toast(erro.message); }
  });

  await desenhar();
}

function abrirFormLivro(ctx, livros, aoSalvar) {
  const painel = abrirFormulario('LIVRO DO MÊS', `
    <label class="campo"><span>Escolher da biblioteca</span><select name="livro_id" id="sel-livro"><option value="">Cadastrar um livro novo</option>${livros.map(l => `<option value="${esc(l.id)}"${l.livro_do_mes ? ' selected' : ''}>${esc(l.titulo)}</option>`).join('')}</select></label>
    <div id="livro-novo">
      <label class="campo"><span>Título</span><input name="titulo" maxlength="100"></label>
      <label class="campo"><span>Autor</span><input name="autor" maxlength="80"></label>
      <label class="campo"><span>Sinopse</span><textarea name="sinopse" maxlength="300"></textarea></label>
    </div>`, 'Definir livro do mês', async f => {
    await api.definirLivroDoMes({ livro_id: f.get('livro_id'), titulo: f.get('titulo'), autor: f.get('autor'), sinopse: f.get('sinopse') });
    ctx.toast('Livro do mês atualizado.');
    await aoSalvar?.();
  });
  const sel = $('#sel-livro', painel), novo = $('#livro-novo', painel);
  const alternar = () => { novo.hidden = Boolean(sel.value); };
  sel.addEventListener('change', alternar); alternar();
}

function abrirFormMidia(ctx, aoSalvar) {
  abrirFormulario('NOVO FILME OU DOCUMENTÁRIO', `
    <label class="campo"><span>Tipo</span><select name="tipo"><option value="filme">Filme</option><option value="documentario">Documentário</option></select></label>
    <label class="campo"><span>Título</span><input name="titulo" maxlength="100" required></label>
    <label class="campo"><span>Direção</span><input name="autor" maxlength="80"></label>
    <label class="campo"><span>Por que assistir</span><textarea name="motivo" maxlength="240"></textarea></label>`, 'Adicionar', async f => {
    await api.salvarIndicacaoMidia({ tipo: f.get('tipo'), titulo: f.get('titulo'), autor: f.get('autor'), motivo: f.get('motivo') });
    ctx.toast('Indicação adicionada.');
    await aoSalvar?.();
  });
}
