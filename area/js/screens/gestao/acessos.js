// Gestão (dados reais) · Acessos: quem entra, qual plano, quem é pagante. Cada mudança fica na auditoria do banco.
import * as api from '../../../services/api-real.js';
import { $, $$, esc, dataCurta } from '../../ui.js';

const PLANO = { basico: 'Básico', completo: 'Completo' };

export default async function acessos(raiz, ctx) {
  let lista = [];
  let filtro = 'todos';
  const carregar = async () => { lista = await api.listarAcessos(); desenhar(); };

  function visiveis() {
    return lista.filter(x => filtro === 'todos' || (filtro === 'inativos' && x.status !== 'ativo') || (filtro === 'teste' && (x.teste_terminando || x.teste_vencido)) || (filtro === 'pagantes' && x.assinatura_status === 'ativa'));
  }
  function desenhar() {
    const itens = visiveis();
    raiz.innerHTML = `
      <div class="barra-filtros" role="group" aria-label="Filtrar">
        <button class="button primary small" id="novo-convite">Novo convite geral</button>
        ${[['todos', 'Todos'], ['inativos', 'Aguardando/inativos'], ['teste', 'Teste terminando'], ['pagantes', 'Pagantes']].map(([id, r]) => `<button class="button ${filtro === id ? 'primary' : 'outline'} small" data-filtro="${id}">${r}</button>`).join(' ')}
        <span class="mono subtle">${itens.length} de ${lista.length}</span>
      </div>
      <div class="tabela-rolavel"><table class="tabela"><thead><tr><th>Membro</th><th>Plano</th><th>Acesso</th><th>Assinatura</th><th>Selos</th><th>Ações</th></tr></thead><tbody>
      ${itens.map(x => `<tr data-id="${esc(x.membro.id)}">
        <td><strong>${esc(x.membro.nome)}</strong><br><span class="mono subtle">${esc(x.email ?? '')}</span></td>
        <td>${esc(PLANO[x.plano_efetivo] ?? '—')}${x.teste_completo_ate ? `<br><span class="mono subtle">teste até ${esc(dataCurta(x.teste_completo_ate))}${x.teste_vencido ? ' (vencido)' : ''}</span>` : ''}</td>
        <td>${x.status === 'ativo' ? 'ativo' : '<strong>inativo</strong>'}</td>
        <td>${esc(x.assinatura_status ?? 'nenhuma')}</td>
        <td>${(x.selos ?? []).map(s => `<span class="chip">${esc(s === 'promotor_geracao_1' ? 'Promotor G1' : s === 'embaixador' ? 'Embaixador' : s)}</span>`).join(' ')}</td>
        <td class="acoes-linha">
          <button class="button outline small" data-acao="${x.status === 'ativo' ? 'inativar' : 'ativar'}">${x.status === 'ativo' ? 'Inativar' : 'Ativar'}</button>
          <button class="button outline small" data-acao="plano">Plano</button>
          <button class="button outline small" data-acao="pagante">${x.assinatura_status === 'ativa' ? 'Tirar pagante' : 'Marcar pagante'}</button>
        </td></tr>`).join('') || '<tr><td colspan="6" class="subtle">Ninguém nesta lista.</td></tr>'}
      </tbody></table></div>`;
    $('#novo-convite', raiz).addEventListener('click', async () => {
      const usos = Number(globalThis.prompt('Quantas pessoas podem usar este convite (1 a 1000)? A conta de quem entrar por ele nasce INATIVA, até você ativar.', '1'));
      if (!usos) return;
      const desc = globalThis.prompt('Descrição (ex.: "Embaixadores, rodada 1"):', '') ?? '';
      try { const cod = await api.criarConvite(usos, desc.trim()); globalThis.prompt('Convite criado. Copie e envie:', cod); ctx.toast('Convite criado.'); } catch (f) { ctx.toast(f.message); }
    });
    $$('[data-filtro]', raiz).forEach(b => b.addEventListener('click', () => { filtro = b.dataset.filtro; desenhar(); }));
    $$('[data-acao]', raiz).forEach(b => b.addEventListener('click', () => agir(b.closest('tr').dataset.id, b.dataset.acao)));
  }
  async function agir(id, acao) {
    const x = lista.find(l => l.membro.id === id);
    try {
      if (acao === 'ativar') {
        const plano = globalThis.prompt('Plano ao ativar (basico ou completo):', x.plano ?? 'completo');
        if (!plano) return;
        await api.definirAcesso(id, { status: 'ativo', plano: plano.trim().toLowerCase(), motivo: 'Ativado pelo painel' });
      } else if (acao === 'inativar') {
        const motivo = globalThis.prompt(`Motivo para inativar ${x.membro.nome} (obrigatório):`);
        if (!motivo) return;
        await api.definirAcesso(id, { status: 'inativo', motivo });
      } else if (acao === 'plano') {
        const plano = globalThis.prompt('Novo plano (basico ou completo):', x.plano ?? 'completo');
        if (!plano) return;
        await api.definirAcesso(id, { plano: plano.trim().toLowerCase(), motivo: 'Plano alterado pelo painel' });
      } else if (acao === 'pagante') {
        await api.definirAcesso(id, { assinatura_status: x.assinatura_status === 'ativa' ? 'nenhuma' : 'ativa', motivo: 'Assinatura marcada pelo painel' });
      }
      ctx.toast('Salvo.');
      await carregar();
    } catch (f) { ctx.toast(f.message); }
  }
  await carregar();
}
