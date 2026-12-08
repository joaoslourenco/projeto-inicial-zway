// Gestão (dados reais) · Pré-cadastros: fila da pré-venda. Ativar gera o convite pessoal; descartar libera a posição.
import * as api from '../../../services/api-real.js';
import { $, $$, esc, dataCurta } from '../../ui.js';

export default async function preCadastros(raiz, ctx) {
  let lista = [];
  let filtro = 'novo';
  const carregar = async () => { lista = await api.listarPreCadastros(null); desenhar(); };
  const rotulo = { novo: 'Novos', convidado: 'Convidados', concluido: 'Concluídos', descartado: 'Descartados' };

  function desenhar() {
    const itens = lista.filter(p => p.status === filtro);
    raiz.innerHTML = `
      <div class="barra-filtros" role="group" aria-label="Filtrar">
        ${Object.entries(rotulo).map(([id, r]) => `<button class="button ${filtro === id ? 'primary' : 'outline'} small" data-filtro="${id}">${r} (${lista.filter(p => p.status === id).length})</button>`).join(' ')}
      </div>
      <div class="tabela-rolavel"><table class="tabela"><thead><tr><th>#</th><th>Pessoa</th><th>Plano</th><th>Promotor</th><th>Situação</th><th>Ações</th></tr></thead><tbody>
      ${itens.map(p => `<tr data-id="${esc(p.id)}">
        <td>${esc(p.ordem)}</td>
        <td><strong>${esc(p.nome)}</strong><br><span class="mono subtle">${esc(p.email ?? '')} · ${esc(p.whatsapp ?? '')}</span>${p.responsavel_email ? `<br><span class="mono subtle">resp.: ${esc(p.responsavel_email)}</span>` : ''}</td>
        <td>${esc(p.plano_interesse ?? '')}</td>
        <td>${p.elegivel_promotor ? `vaga ${esc(p.posicao_promotor)}` : '—'}</td>
        <td>${esc(rotulo[p.status] ?? p.status)}${p.convite_codigo ? `<br><span class="mono">${esc(p.convite_codigo)}</span><br><span class="mono subtle">expira ${esc(dataCurta(p.convite_expira_em))}</span>` : ''}${p.motivo_descarte ? `<br><span class="subtle">${esc(p.motivo_descarte)}</span>` : ''}<br><span class="mono subtle">${esc(dataCurta(p.criado_em))}</span></td>
        <td class="acoes-linha">${p.status === 'novo' ? `<button class="button primary small" data-acao="ativar">Ativar</button> <button class="button outline small" data-acao="descartar">Descartar</button>` : p.status === 'convidado' ? `<button class="button outline small" data-acao="descartar">Descartar</button>` : ''}</td></tr>`).join('') || '<tr><td colspan="6" class="subtle">Nada por aqui.</td></tr>'}
      </tbody></table></div>`;
    $$('[data-filtro]', raiz).forEach(b => b.addEventListener('click', () => { filtro = b.dataset.filtro; desenhar(); }));
    $$('[data-acao]', raiz).forEach(b => b.addEventListener('click', () => agir(b.closest('tr').dataset.id, b.dataset.acao)));
  }
  async function agir(id, acao) {
    const p = lista.find(l => l.id === id);
    try {
      if (acao === 'ativar') {
        const plano = globalThis.prompt(`Plano de ${p.nome} (basico ou completo):`, p.plano_interesse ?? 'completo');
        if (!plano) return;
        const r = await api.ativarPreCadastro({ id, plano: plano.trim().toLowerCase() });
        globalThis.prompt('Convite criado. Copie e envie para a pessoa (e-mail/WhatsApp):', r?.codigo ?? r?.convite_codigo ?? JSON.stringify(r));
      } else {
        const motivo = globalThis.prompt(`Motivo para descartar ${p.nome} (3 a 200 caracteres):`);
        if (!motivo) return;
        await api.descartarPreCadastro(id, motivo);
      }
      ctx.toast('Salvo.');
      await carregar();
    } catch (f) { ctx.toast(f.message); }
  }
  await carregar();
}
