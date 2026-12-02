// Membros: lista da comunidade e perfil de cada pessoa (nível e selos). Cada um edita o próprio perfil.
// Rotas: #/membros (lista) e #/membros/<id> (perfil).

import * as api from '../../services/api.js';
import { $, $$, esc, avatar, abrirSheet, fecharSheet } from '../ui.js';
import { selo } from '../componentes.js';

const rotuloLink = url => {
  try { const h = new URL(url).hostname.replace(/^www\./, ''); return h.includes('instagram') ? 'Instagram' : h.includes('linkedin') ? 'LinkedIn' : h; } catch { return 'Link'; }
};
const interesses = lista => lista?.length ? `<ul class="lista-limpa chips">${lista.map(i => `<li class="chip">${esc(i)}</li>`).join('')}</ul>` : '';
const perfilCompleto = m => Boolean(m.estuda_ou_faz && m.construindo_agora && m.interesses?.length && m.link_social);

export default async function membros(raiz, ctx, params) {
  if (params[0]) return perfil(raiz, ctx, params[0]);
  return lista(raiz, ctx);
}

// ---------- lista ----------
async function lista(raiz, ctx) {
  const todos = await api.getDiretorio();
  raiz.innerHTML = `
    <header class="pagina-topo">
      <span class="mono pagina-label">[ MEMBROS ]</span>
      <h1>Conheça quem está construindo junto.</h1>
      <p class="pagina-intro">Veja o que cada pessoa estuda, faz e está construindo agora. Encontre interesses em comum e comece uma conversa.</p>
    </header>
    <label class="campo campo-busca"><span>Buscar por nome ou interesse</span><input id="busca" type="search" placeholder="Ex.: design, finanças, Marina" autocomplete="off"></label>
    <p class="mono contagem" id="contagem" role="status"></p>
    <div class="grade grade-3" id="grade-membros"></div>`;

  const grade = $('#grade-membros', raiz);
  const desenhar = () => {
    const termo = $('#busca', raiz).value.trim().toLowerCase();
    const filtrados = todos.filter(m => !termo || m.nome.toLowerCase().includes(termo) || (m.interesses ?? []).some(i => i.toLowerCase().includes(termo)) || (m.estuda_ou_faz ?? '').toLowerCase().includes(termo));
    $('#contagem', raiz).textContent = `${filtrados.length} ${filtrados.length === 1 ? 'pessoa' : 'pessoas'}`;
    grade.innerHTML = filtrados.length ? filtrados.map(m => `
      <a class="card cartao-membro" href="#/membros/${encodeURIComponent(m.id)}">
        <div class="cartao-membro-topo">${avatar(m, 'avatar-medio')}
          <div><strong>${esc(m.nome)}${m.id === ctx.sessao.id ? ' <small class="mono">VOCÊ</small>' : ''}</strong>
          <span class="mono">${m.papel === 'gestor' ? 'FUNDADOR · GESTOR' : esc(m.nivel.toUpperCase())}</span></div></div>
        ${m.estuda_ou_faz ? `<p class="card-texto">${esc(m.estuda_ou_faz)}</p>` : '<p class="card-texto subtle">Ainda não contou o que faz.</p>'}
        ${m.construindo_agora ? `<p class="construindo"><span class="mono">CONSTRUINDO AGORA</span>${esc(m.construindo_agora)}</p>` : ''}
        ${interesses(m.interesses?.slice(0, 3))}
      </a>`).join('') : '<p class="vazio">Ninguém encontrado com essa busca.</p>';
  };
  $('#busca', raiz).addEventListener('input', desenhar);
  desenhar();
}

// ---------- perfil ----------
async function perfil(raiz, ctx, id) {
  const dados = await api.getPerfil(id);
  const m = dados.membro;
  const meu = id === ctx.sessao.id;
  const gestorAlvo = m.papel === 'gestor';

  const aviso = meu && !gestorAlvo && !perfilCompleto(m)
    ? `<div class="aviso"><strong>Complete seu perfil e ganhe pontos.</strong> Preencha o que você faz, o que está construindo, seus interesses e um link. É automático e vale uma vez só.</div>` : '';

  raiz.innerHTML = `
    <a class="text-link voltar" href="#/membros">← Todos os membros</a>
    <div class="linha linha-2-1">
      <section class="card card-destaque perfil" aria-labelledby="t-perfil">
        <div class="perfil-topo">${avatar(m, 'avatar-grande')}
          <div>
            <span class="mono card-label">${gestorAlvo ? 'FUNDADOR · GESTOR' : `NÍVEL ${esc(dados.nivel.nome.toUpperCase())}`}</span>
            <h1 class="perfil-nome" id="t-perfil">${esc(m.nome)}</h1>
            <p class="card-texto">${esc(m.estuda_ou_faz || 'Ainda não contou o que estuda ou faz.')}</p>
          </div>
        </div>
        ${aviso}
        <div><span class="mono card-label">O QUE ESTOU CONSTRUINDO AGORA</span><p class="perfil-construindo">${esc(m.construindo_agora || 'Ainda não contou.')}</p></div>
        ${m.interesses?.length ? `<div><span class="mono card-label">INTERESSES</span>${interesses(m.interesses)}</div>` : ''}
        <div class="perfil-acoes">
          ${m.link_social ? `<a class="button outline small" href="${esc(m.link_social)}" target="_blank" rel="noopener noreferrer">${esc(rotuloLink(m.link_social))} ↗</a>` : ''}
          ${meu ? '<button class="button primary small" id="editar">Editar meu perfil</button>' : ''}
        </div>
      </section>
      <aside class="card" aria-labelledby="t-numeros">
        <h2 class="card-titulo" id="t-numeros">Na comunidade</h2>
        <ul class="lista-limpa numeros">
          <li><b>${dados.eventos_frequentados}</b><span>eventos frequentados</span></li>
          <li><b>${dados.selos.length}</b><span>selos conquistados</span></li>
          <li><b>${dados.livros_lidos.length}</b><span>livros lidos</span></li>
          ${dados.pontos_total != null ? `<li><b>${dados.pontos_total}</b><span>pontos no total</span></li>` : ''}
        </ul>
        ${dados.livros_lidos.length ? `<div><span class="mono card-label">LIVROS LIDOS</span><p class="card-texto">${dados.livros_lidos.map(esc).join(', ')}</p></div>` : ''}
      </aside>
    </div>
    ${gestorAlvo ? '' : `
    <section class="card" aria-labelledby="t-selos" style="margin-top:20px">
      <h2 class="card-titulo" id="t-selos">Selos de ${esc(m.nome.split(' ')[0])}</h2>
      ${dados.selos.length ? `<ul class="lista-limpa selos">${dados.selos.map(selo).join('')}</ul>` : '<p class="vazio">Ainda sem selos. Eles aparecem conforme a participação.</p>'}
    </section>`}`;

  $('#editar', raiz)?.addEventListener('click', () => abrirEdicao(m, ctx, () => perfil(raiz, ctx, id)));
}

function abrirEdicao(m, ctx, recarregar) {
  const painel = abrirSheet('EDITAR PERFIL', `
    <form class="sheet-corpo" id="form-perfil" novalidate>
      <label class="campo"><span>O que você estuda ou faz</span><input name="estuda_ou_faz" maxlength="80" value="${esc(m.estuda_ou_faz)}" placeholder="Ex.: Design na UFMG"></label>
      <label class="campo"><span>O que você está construindo agora</span><textarea name="construindo_agora" maxlength="200" placeholder="Um projeto, estudo, negócio ou hábito">${esc(m.construindo_agora)}</textarea></label>
      <label class="campo"><span>Interesses</span><input name="interesses" value="${esc((m.interesses ?? []).join(', '))}" placeholder="Separe por vírgula"><small>Até 8 interesses.</small></label>
      <label class="campo"><span>Link de Instagram ou LinkedIn</span><input name="link_social" type="url" value="${esc(m.link_social ?? '')}" placeholder="https://www.instagram.com/seuuser"></label>
      <p class="campo-erro" id="erro-perfil" role="alert" hidden></p>
      <button class="button primary" type="submit" style="width:100%">Salvar perfil</button>
    </form>`);
  const form = $('#form-perfil', painel);
  form.addEventListener('submit', async e => {
    e.preventDefault();
    const erro = $('#erro-perfil', painel);
    const botao = $('button[type=submit]', form);
    botao.disabled = true; erro.hidden = true;
    try {
      const f = new FormData(form);
      const r = await api.atualizarPerfil({ estuda_ou_faz: f.get('estuda_ou_faz'), construindo_agora: f.get('construindo_agora'), interesses: f.get('interesses'), link_social: f.get('link_social') });
      fecharSheet();
      ctx.toast(r.pontos_ganhos ? `Perfil salvo! +${r.pontos_ganhos} pontos por completá-lo.` : 'Perfil salvo.');
      ctx.atualizarPontos();
      await recarregar();
    } catch (falha) {
      erro.textContent = falha.message; erro.hidden = false; botao.disabled = false;
    }
  });
}
