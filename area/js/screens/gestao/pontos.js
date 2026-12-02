// Gestão › Pontos: lançamento manual (incluindo "trazer um amigo", vinculando o amigo), extrato e estorno,
// regras de pontuação, limites dos níveis, desafios do mês e publicações do Campo do Conhecimento.

import * as api from '../../../services/api.js';
import { $, $$, esc, avatar, pontosTexto, dataHora, abrirSheet } from '../../ui.js';
import { abrirFormulario, abrirFormPublicacao } from '../../formularios.js';
import { TIPOS_PUBLICACAO } from '../../componentes.js';

const mesAtual = () => { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`; };

export default async function pontos(raiz, ctx) {
  async function desenhar() {
    const [membros, regras, niveis, desafios, posts] = await Promise.all([
      api.getMembros(), api.getRegrasPontos(), api.getNiveis(), api.getDesafios(), api.getPublicacoes()
    ]);
    const soMembros = membros.filter(m => m.papel === 'membro');
    const tiposLancamento = regras.filter(r => !['presenca', 'desafio', 'livro_do_mes', 'indicar_livro'].includes(r.tipo) && !r.automatica);

    // ---------- lançamento manual ----------
    const cartaoLancar = `
      <section class="card" aria-labelledby="t-lancar">
        <h2 class="card-titulo" id="t-lancar">Lançar pontos</h2>
        <p class="card-texto">Para contribuições fora dos eventos. Presença vem do check-in, desafios e livros do mês são confirmados nas próprias seções, e indicações de livro são aprovadas na aba Cultura.</p>
        <form id="form-lancar" novalidate>
          <label class="campo"><span>Membro</span><select name="membro_id">${soMembros.map(m => `<option value="${esc(m.id)}">${esc(m.nome)}</option>`).join('')}</select></label>
          <label class="campo"><span>Tipo de contribuição</span><select name="tipo" id="lanc-tipo">
            ${tiposLancamento.map(r => `<option value="${esc(r.tipo)}" data-pontos="${r.pontos}">${esc(r.rotulo)} (${r.pontos} pts)</option>`).join('')}
            <option value="outro" data-pontos="">Outra contribuição (valor livre)</option></select></label>
          <label class="campo" id="lanc-amigo-campo"><span>Amigo que foi trazido</span><select name="amigo_id">${soMembros.map(m => `<option value="${esc(m.id)}">${esc(m.nome)}</option>`).join('')}</select>
            <small>Só conta se o amigo já fez check-in em algum evento. Cada amigo rende pontos uma vez.</small></label>
          <div class="campos-2">
            <label class="campo"><span>Pontos</span><input name="pontos" id="lanc-pontos" type="number" step="1" required><small>Use o valor sugerido ou ajuste. Negativo desconta.</small></label>
            <label class="campo"><span>Descrição (opcional)</span><input name="descricao" maxlength="140"></label>
          </div>
          <p class="campo-erro" id="erro-lancar" role="alert" hidden></p>
          <button class="button primary" type="submit">Lançar pontos</button>
        </form>
      </section>`;

    const cartaoExtrato = `
      <section class="card" aria-labelledby="t-extrato-g">
        <h2 class="card-titulo" id="t-extrato-g">Extrato e estorno</h2>
        <p class="card-texto">O histórico nunca é editado. Para corrigir, estorne: um lançamento negativo é registrado e o original continua visível.</p>
        <label class="campo"><span>Membro</span><select id="extrato-membro">${soMembros.map(m => `<option value="${esc(m.id)}">${esc(m.nome)}</option>`).join('')}</select></label>
        <div id="extrato-lista" aria-live="polite"></div>
      </section>`;

    // ---------- regras e níveis ----------
    const cartaoRegras = `
      <section class="card" aria-labelledby="t-regras-g">
        <h2 class="card-titulo" id="t-regras-g">Regras de pontuação</h2>
        <p class="card-texto">Alterar um valor vale só para lançamentos futuros. Os pontos já lançados não mudam.</p>
        <form id="form-regras" novalidate>
          <ul class="lista-limpa regras-edit">
            ${regras.map(r => `
              <li><label for="rg-${esc(r.tipo)}"><strong>${esc(r.rotulo)}</strong><small>${r.automatica ? 'Automática' : 'Manual'}${r.tipo === 'desafio' ? ' · valor definido em cada desafio' : ''}</small></label>
                <span class="regra-campos">
                  <input id="rg-${esc(r.tipo)}" name="pontos_${esc(r.tipo)}" type="number" min="0" max="1000" step="1" value="${r.pontos}" aria-label="Pontos: ${esc(r.rotulo)}" ${r.tipo === 'desafio' ? 'disabled' : ''}>
                  ${r.limite_semanal != null ? `<input name="limite_${esc(r.tipo)}" type="number" min="1" max="1000" step="1" value="${r.limite_semanal}" aria-label="Limite semanal: ${esc(r.rotulo)}" title="Limite por semana">` : ''}
                </span></li>`).join('')}
          </ul>
          <p class="campo-erro" id="erro-regras" role="alert" hidden></p>
          <button class="button primary" type="submit">Salvar regras</button>
        </form>
      </section>`;

    const cartaoNiveis = `
      <section class="card" aria-labelledby="t-niveis-g">
        <h2 class="card-titulo" id="t-niveis-g">Limites dos níveis</h2>
        <p class="card-texto">Pontos totais necessários para cada nível. Pontos nunca são gastos: o nível só sobe.</p>
        <form id="form-niveis" novalidate>
          <ul class="lista-limpa regras-edit">
            ${niveis.map((n, i) => `
              <li><label for="nv-${esc(n.id)}"><strong>${esc(n.nome)}</strong><small>${esc(n.beneficio)}</small></label>
                <span class="regra-campos"><input id="nv-${esc(n.id)}" name="minimo_${esc(n.id)}" type="number" min="0" step="1" value="${n.minimo}" ${i === 0 ? 'disabled' : ''} aria-label="Pontos para o nível ${esc(n.nome)}"></span></li>`).join('')}
          </ul>
          <p class="campo-erro" id="erro-niveis" role="alert" hidden></p>
          <button class="button primary" type="submit">Salvar níveis</button>
        </form>
      </section>`;

    // ---------- desafios ----------
    const rotuloMes = m => { const [a, mm] = m.split('-'); return `${['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'][Number(mm) - 1]}/${a}`; };
    const cartaoDesafios = `
      <section class="card" aria-labelledby="t-desafios-g">
        <div class="card-topo"><h2 class="card-titulo" id="t-desafios-g">Desafios do mês</h2><button class="button primary small" id="novo-desafio">Novo desafio</button></div>
        <p class="card-texto">Um desafio por mês, com critérios e pontos. Quando o membro cumpre tudo, você confirma e os pontos são lançados.</p>
        <ul class="lista-limpa lista-gestao">
          ${desafios.map(d => `
            <li data-desafio="${esc(d.id)}">
              <div class="lista-gestao-texto"><strong>${esc(d.titulo)}</strong>
                <small class="mono">${esc(rotuloMes(d.mes).toUpperCase())} · ${pontosTexto(d.pontos)} · ${d.status === 'ativo' ? 'ATIVO' : 'ENCERRADO'}</small>
                <small>${d.contagem.aguardando} aguardando · ${d.contagem.em_andamento} em andamento · ${d.contagem.confirmado} confirmados</small></div>
              <div class="lista-gestao-acoes">
                <button class="button outline small" data-participantes>Participantes${d.contagem.aguardando ? ` (${d.contagem.aguardando})` : ''}</button>
                <button class="button outline small" data-editar-desafio>Editar</button>
                ${d.status === 'ativo' ? '<button class="button outline small" data-encerrar>Encerrar</button>' : ''}
              </div>
            </li>`).join('')}
        </ul>
      </section>`;

    const cartaoPublicacoes = `
      <section class="card" aria-labelledby="t-pubs-g">
        <div class="card-topo"><h2 class="card-titulo" id="t-pubs-g">Campo do Conhecimento</h2><button class="button primary small" id="nova-pub">Nova publicação</button></div>
        <p class="card-texto">Só gestores publicam. Vídeos, artigos e notícias aparecem no feed dos membros.</p>
        <ul class="lista-limpa lista-gestao">
          ${posts.slice(0, 5).map(p => `<li><div class="lista-gestao-texto"><strong>${esc(p.titulo)}</strong><small class="mono">${esc(TIPOS_PUBLICACAO[p.tipo].toUpperCase())} · ${p.curtidas} CURTIDAS · ${p.comentarios} COMENTÁRIOS</small></div></li>`).join('')}
        </ul>
        <a class="text-link" href="#/conhecimento">Abrir o feed</a>
      </section>`;

    raiz.innerHTML = `
      <div class="linhas">
        <div class="linha linha-1-1">${cartaoLancar}${cartaoExtrato}</div>
        <div class="linha linha-1-1">${cartaoRegras}${cartaoNiveis}</div>
        <div class="linha linha-1-1">${cartaoDesafios}${cartaoPublicacoes}</div>
      </div>`;
    raiz._desafios = desafios;
    prepararLancamento();
    await carregarExtrato();
  }

  // Preenche os pontos sugeridos e mostra o campo de amigo só quando o tipo é "amigo".
  function prepararLancamento() {
    const tipo = $('#lanc-tipo', raiz), pontos = $('#lanc-pontos', raiz), amigo = $('#lanc-amigo-campo', raiz);
    const atualizar = () => { pontos.value = tipo.selectedOptions[0].dataset.pontos; amigo.hidden = tipo.value !== 'amigo'; };
    tipo.addEventListener('change', atualizar);
    atualizar();
  }

  async function carregarExtrato() {
    const id = $('#extrato-membro', raiz).value;
    const extrato = await api.getExtrato(id);
    $('#extrato-lista', raiz).innerHTML = extrato.length ? `
      <ul class="lista-limpa extrato extrato-lista">
        ${extrato.map(l => `
          <li class="${l.pontos < 0 ? 'estorno' : ''}${l.estornado ? ' estornado' : ''}" data-lanc="${esc(l.id)}">
            <span><strong>${esc(l.descricao)}</strong><small class="mono">${esc(dataHora(l.criado_em))}${l.estornado ? ' · ESTORNADO' : ''}${l.pontos < 0 ? ' · ESTORNO' : ''}</small></span>
            <span class="extrato-valor"><b class="${l.pontos < 0 ? 'negativo' : ''}">${pontosTexto(l.pontos)}</b>
              ${l.pontos > 0 && !l.estornado && l.tipo !== 'presenca' ? '<button class="button outline small" data-estornar>Estornar</button>' : ''}</span>
          </li>`).join('')}
      </ul>
      <p class="card-texto subtle">Presenças são desfeitas pelo check-in, na aba Eventos e presenças.</p>` : '<p class="vazio">Sem lançamentos para este membro.</p>';
  }

  // ---------- ações ----------
  raiz.addEventListener('change', e => { if (e.target.id === 'extrato-membro') carregarExtrato(); });

  raiz.addEventListener('submit', async e => {
    e.preventDefault();
    const f = new FormData(e.target);
    const mostrar = (id, msg) => { const el = $(id, raiz); el.textContent = msg; el.hidden = !msg; };
    try {
      if (e.target.id === 'form-lancar') {
        mostrar('#erro-lancar', '');
        const l = await api.lancarPontos({ membro_id: f.get('membro_id'), tipo: f.get('tipo'), pontos: f.get('pontos'), descricao: f.get('descricao'), amigo_id: f.get('tipo') === 'amigo' ? f.get('amigo_id') : null });
        ctx.toast(`${pontosTexto(l.pontos)} lançados.`);
        await desenhar();
      } else if (e.target.id === 'form-regras') {
        mostrar('#erro-regras', '');
        const regras = await api.getRegrasPontos();
        for (const r of regras) {
          if (r.tipo === 'desafio') continue;
          const p = f.get(`pontos_${r.tipo}`), lim = f.get(`limite_${r.tipo}`);
          if (Number(p) !== r.pontos || (lim != null && Number(lim) !== r.limite_semanal)) await api.salvarRegraPontos({ tipo: r.tipo, pontos: p, limite_semanal: lim });
        }
        ctx.toast('Regras salvas. Valem para os próximos lançamentos.');
        await desenhar();
      } else if (e.target.id === 'form-niveis') {
        mostrar('#erro-niveis', '');
        const niveis = await api.getNiveis();
        await api.salvarNiveis(niveis.map((n, i) => ({ ...n, minimo: i === 0 ? 0 : f.get(`minimo_${n.id}`) })));
        ctx.toast('Níveis salvos.');
        await desenhar();
      }
    } catch (falha) {
      const alvo = { 'form-lancar': '#erro-lancar', 'form-regras': '#erro-regras', 'form-niveis': '#erro-niveis' }[e.target.id];
      if (alvo) { const el = $(alvo, raiz); el.textContent = falha.message; el.hidden = false; } else ctx.toast(falha.message);
    }
  });

  raiz.addEventListener('click', async e => {
    try {
      if (e.target.closest('#nova-pub')) { abrirFormPublicacao(ctx, desenhar); return; }
      if (e.target.closest('#novo-desafio')) { abrirFormDesafio(ctx, null, desenhar); return; }
      const lanc = e.target.closest('[data-lanc]');
      if (lanc && e.target.closest('[data-estornar]')) {
        const motivo = globalThis.prompt('Motivo do estorno (opcional):', '');
        if (motivo === null) return;
        await api.estornarLancamento(lanc.dataset.lanc, motivo);
        ctx.toast('Estorno registrado. O lançamento original continua no histórico.');
        await carregarExtrato();
        return;
      }
      const li = e.target.closest('[data-desafio]');
      if (!li) return;
      const desafio = raiz._desafios.find(d => d.id === li.dataset.desafio);
      if (e.target.closest('[data-editar-desafio]')) abrirFormDesafio(ctx, desafio, desenhar);
      if (e.target.closest('[data-participantes]')) abrirParticipantes(desafio, ctx, desenhar);
      if (e.target.closest('[data-encerrar]')) {
        if (!globalThis.confirm('Encerrar este desafio? Os membros não poderão mais marcar critérios.')) return;
        await api.encerrarDesafio(desafio.id);
        ctx.toast('Desafio encerrado.');
        await desenhar();
      }
    } catch (erro) { ctx.toast(erro.message); }
  });

  await desenhar();
}

function abrirFormDesafio(ctx, d, aoSalvar) {
  abrirFormulario(d ? 'EDITAR DESAFIO' : 'NOVO DESAFIO', `
    <label class="campo"><span>Título</span><input name="titulo" maxlength="100" value="${esc(d?.titulo ?? '')}" required></label>
    <label class="campo"><span>Descrição</span><textarea name="descricao" maxlength="400">${esc(d?.descricao ?? '')}</textarea></label>
    <label class="campo"><span>Critérios (um por linha)</span><textarea name="criterios" rows="4" required>${esc((d?.criterios ?? []).join('\n'))}</textarea><small>Até 8 critérios. O membro marca cada um; você confirma no final.</small></label>
    <div class="campos-2">
      <label class="campo"><span>Pontos</span><input name="pontos" type="number" min="1" max="1000" step="1" value="${d?.pontos ?? 30}" required></label>
      <label class="campo"><span>Mês</span><input name="mes" type="month" value="${esc(d?.mes ?? mesAtual())}" required></label>
    </div>`, d ? 'Salvar desafio' : 'Criar desafio', async f => {
    await api.salvarDesafio({ id: d?.id, titulo: f.get('titulo'), descricao: f.get('descricao'), criterios: String(f.get('criterios')).split('\n'), pontos: f.get('pontos'), mes: f.get('mes') });
    ctx.toast(d ? 'Desafio atualizado.' : 'Desafio criado.');
    await aoSalvar?.();
  });
}

// Participantes de um desafio: quem está em andamento e quem aguarda confirmação.
async function abrirParticipantes(desafio, ctx, aoMudar) {
  const painel = abrirSheet(`PARTICIPANTES · ${desafio.titulo.toUpperCase().slice(0, 36)}`, '<div class="sheet-corpo" id="participantes"></div>');
  painel.classList.add('sheet-largo');
  const area = $('#participantes', painel);
  const ROTULO = { em_andamento: 'EM ANDAMENTO', aguardando: 'AGUARDANDO CONFIRMAÇÃO', confirmado: 'CONFIRMADO' };
  async function desenhar() {
    const lista = await api.getProgressoDesafio(desafio.id);
    area.innerHTML = lista.length ? `<ul class="lista-limpa lista-presencas">${lista.map(p => `
      <li class="presenca" data-membro="${esc(p.membro_id)}">${avatar(p.membro)}
        <span class="presenca-nome"><strong>${esc(p.membro.nome)}</strong><small class="mono">${ROTULO[p.status]} · ${p.criterios_feitos.length}/${desafio.criterios.length} CRITÉRIOS</small></span>
        ${p.status === 'aguardando' ? `<button class="button primary small" data-confirmar>Confirmar (${pontosTexto(desafio.pontos)})</button>` : ''}
      </li>`).join('')}</ul>` : '<p class="vazio">Ninguém começou este desafio ainda.</p>';
  }
  painel.addEventListener('click', async e => {
    const li = e.target.closest('[data-membro]');
    if (!li || !e.target.closest('[data-confirmar]')) return;
    try { await api.confirmarDesafio(desafio.id, li.dataset.membro); ctx.toast('Desafio confirmado. Pontos lançados.'); await desenhar(); await aoMudar?.(); }
    catch (erro) { ctx.toast(erro.message); }
  });
  await desenhar();
}
