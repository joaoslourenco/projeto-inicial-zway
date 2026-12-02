// Formulários em painel (sheet) usados por mais de uma tela.

import * as api from '../services/api.js';
import { $, esc, abrirSheet, fecharSheet, paraInputData } from './ui.js';

// Painel genérico: monta o formulário, trata erro e botão ocupado. `aoEnviar(FormData)` pode lançar erro.
export function abrirFormulario(titulo, camposHtml, textoBotao, aoEnviar) {
  const painel = abrirSheet(titulo, `
    <form class="sheet-corpo" novalidate>
      ${camposHtml}
      <p class="campo-erro" role="alert" hidden></p>
      <button class="button primary" type="submit" style="width:100%">${esc(textoBotao)}</button>
    </form>`);
  const form = $('form', painel), erro = $('.campo-erro', painel), botao = $('button[type=submit]', painel);
  form.addEventListener('submit', async e => {
    e.preventDefault();
    botao.disabled = true; erro.hidden = true;
    try { await aoEnviar(new FormData(form)); fecharSheet(); }
    catch (falha) { erro.textContent = falha.message; erro.hidden = false; botao.disabled = false; }
  });
  return painel;
}

// Gestor: nova publicação no Campo do Conhecimento.
export function abrirFormPublicacao(ctx, aoSalvar) {
  abrirFormulario('NOVA PUBLICAÇÃO', `
    <label class="campo"><span>Tipo</span><select name="tipo"><option value="video">Corte de vídeo</option><option value="artigo">Artigo</option><option value="noticia">Notícia</option></select></label>
    <label class="campo"><span>Título</span><input name="titulo" maxlength="120" required></label>
    <label class="campo"><span>Resumo</span><textarea name="resumo" maxlength="500" required></textarea></label>
    <label class="campo"><span>Link (opcional)</span><input name="url" type="url" placeholder="https://"><small>Só endereços http ou https.</small></label>`,
  'Publicar', async f => {
    await api.publicarPost({ tipo: f.get('tipo'), titulo: f.get('titulo'), resumo: f.get('resumo'), url: f.get('url') });
    ctx.toast('Publicado no Campo do Conhecimento.');
    await aoSalvar?.();
  });
}

const TIPOS_EVENTO_OPCOES = [['debate', 'Debate'], ['livros', 'Livros'], ['empreendedorismo', 'Empreendedorismo'], ['palestra', 'Palestra'], ['brainstorming', 'Brainstorming'], ['bemestar', 'Bem-estar'], ['esporte', 'Esporte']];

// Gestor: criar ou editar evento (com pontos e limite de vagas). `ev` vazio = novo.
export async function abrirFormEvento(ctx, ev, aoSalvar) {
  const [regras, livros] = await Promise.all([api.getRegrasPontos(), api.getLivros()]);
  const padrao = regras.find(r => r.tipo === 'presenca')?.pontos ?? 20;
  const amanha = new Date(); amanha.setDate(amanha.getDate() + 1); amanha.setHours(19, 0, 0, 0);
  const fim = new Date(amanha); fim.setHours(21, 0, 0, 0);
  const v = ev ?? { titulo: '', descricao: '', tipo: 'debate', inicio: amanha.toISOString(), fim: fim.toISOString(), local: '', pontos: padrao, vagas: null, livro_id: null };
  abrirFormulario(ev ? 'EDITAR EVENTO' : 'NOVO EVENTO', `
    <label class="campo"><span>Título</span><input name="titulo" maxlength="100" value="${esc(v.titulo)}" required></label>
    <label class="campo"><span>Tipo</span><select name="tipo">${TIPOS_EVENTO_OPCOES.map(([k, r]) => `<option value="${k}"${v.tipo === k ? ' selected' : ''}>${r}</option>`).join('')}</select></label>
    <div class="campos-2">
      <label class="campo"><span>Início</span><input name="inicio" type="datetime-local" value="${paraInputData(v.inicio)}" required></label>
      <label class="campo"><span>Fim</span><input name="fim" type="datetime-local" value="${paraInputData(v.fim)}" required></label>
    </div>
    <label class="campo"><span>Local</span><input name="local" maxlength="120" value="${esc(v.local)}"></label>
    <label class="campo"><span>Descrição</span><textarea name="descricao" maxlength="600">${esc(v.descricao)}</textarea></label>
    <div class="campos-2">
      <label class="campo"><span>Pontos de presença</span><input name="pontos" type="number" min="0" max="1000" step="1" value="${esc(v.pontos)}" required><small>Valor sugerido: ${padrao}.</small></label>
      <label class="campo"><span>Limite de vagas</span><input name="vagas" type="number" min="1" step="1" value="${v.vagas ?? ''}" placeholder="Sem limite"><small>Vazio = sem limite. Com limite, entra lista de espera.</small></label>
    </div>
    <label class="campo"><span>Livro relacionado (opcional)</span><select name="livro_id"><option value="">Nenhum</option>${livros.map(l => `<option value="${esc(l.id)}"${v.livro_id === l.id ? ' selected' : ''}>${esc(l.titulo)}</option>`).join('')}</select></label>`,
  ev ? 'Salvar evento' : 'Criar evento', async f => {
    await api.salvarEvento({ id: ev?.id, titulo: f.get('titulo'), tipo: f.get('tipo'), inicio: f.get('inicio'), fim: f.get('fim'), local: f.get('local'), descricao: f.get('descricao'), pontos: f.get('pontos'), vagas: f.get('vagas'), livro_id: f.get('livro_id') });
    ctx.toast(ev ? 'Evento atualizado.' : 'Evento criado.');
    await aoSalvar?.();
  });
}
