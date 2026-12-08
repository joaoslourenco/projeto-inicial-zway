// Gestão (dados reais) · Indicações: códigos, quem trouxe quem, pagantes. Embaixadores (cargo interno) ficam aqui também.
import * as api from '../../../services/api-real.js';
import { $, $$, esc } from '../../ui.js';

export default async function indicacoes(raiz, ctx) {
  let codigos = [], embs = [];
  const carregar = async () => { [codigos, embs] = await Promise.all([api.listarCodigosIndicacao(), api.listarEmbaixadores()]); desenhar(); };

  function desenhar() {
    raiz.innerHTML = `
      <section class="card"><div class="card-topo"><h2 class="card-titulo">Códigos de indicação</h2><button class="button primary small" id="novo">Novo código</button></div>
        <div class="tabela-rolavel"><table class="tabela"><thead><tr><th>Código</th><th>Dono</th><th>Pré-cad.</th><th>Cadastrados</th><th>Pagantes</th><th>Ativo</th></tr></thead><tbody>
        ${codigos.map(c => `<tr data-id="${esc(c.id)}"><td><span class="mono">${esc(c.codigo)}</span>${c.rotulo ? `<br><span class="subtle">${esc(c.rotulo)}</span>` : ''}</td>
          <td>${c.membro ? esc(c.membro.nome) : `<span class="subtle">sem conta${c.email ? ' · ' + esc(c.email) : ''}</span>`}</td>
          <td>${esc(c.pre_cadastros)}</td><td>${esc(c.cadastrados)}</td><td><strong>${esc(c.pagantes)}</strong></td>
          <td><button class="button outline small" data-ativo="${c.ativo ? '0' : '1'}">${c.ativo ? 'Desativar' : 'Reativar'}</button></td></tr>`).join('') || '<tr><td colspan="6" class="subtle">Nenhum código ainda.</td></tr>'}
        </tbody></table></div></section>
      <section class="card"><div class="card-topo"><h2 class="card-titulo">Embaixadores (interno)</h2><button class="button primary small" id="designar">Designar</button></div>
        <p class="card-texto subtle">Cargo interno: não aparece em nenhuma página pública. Designação e encerramento ficam na auditoria.</p>
        <div class="tabela-rolavel"><table class="tabela"><thead><tr><th>Membro</th><th>Estado</th><th>Último check-in</th><th>Selos</th><th></th></tr></thead><tbody>
        ${embs.map(e => `<tr data-membro="${esc(e.membro.id)}"><td><strong>${esc(e.membro.nome)}</strong><br><span class="mono subtle">${esc(e.email ?? '')}</span></td>
          <td>${esc(e.estado)}</td><td>${e.ultimo_checkin ? esc(e.ultimo_checkin.slice(0, 10)) : '—'}</td><td>${esc((e.selos ?? []).join(', '))}</td>
          <td><button class="button outline small" data-encerrar>Encerrar</button></td></tr>`).join('') || '<tr><td colspan="5" class="subtle">Nenhum embaixador.</td></tr>'}
        </tbody></table></div></section>`;
    $('#novo', raiz).addEventListener('click', async () => {
      const email = globalThis.prompt('E-mail de quem vai usar o código (deixe vazio se não souber):', '');
      if (email === null) return;
      const rotulo = globalThis.prompt('Rótulo (ex.: "Parceira Instagram"):', '') ?? '';
      try { const r = await api.criarCodigoIndicacao({ ...(email.trim() ? { email: email.trim() } : {}), ...(rotulo.trim() ? { rotulo: rotulo.trim() } : {}) }); ctx.toast(`Código criado: ${r.codigo}`); await carregar(); }
      catch (f) { ctx.toast(f.message); }
    });
    $$('[data-ativo]', raiz).forEach(b => b.addEventListener('click', async () => {
      try { await api.definirCodigoIndicacaoAtivo(b.closest('tr').dataset.id, b.dataset.ativo === '1'); await carregar(); } catch (f) { ctx.toast(f.message); }
    }));
    $('#designar', raiz).addEventListener('click', async () => {
      const email = globalThis.prompt('E-mail do membro a designar (precisa ter conta e acesso ativo):');
      if (!email) return;
      const todos = await api.listarAcessos().catch(() => []);
      const alvo = todos.find(x => (x.email ?? '').toLowerCase() === email.trim().toLowerCase());
      if (!alvo) { ctx.toast('Não achei esse e-mail entre os membros.'); return; }
      const id = alvo.membro.id;
      const motivo = globalThis.prompt('Motivo (opcional):', '') ?? '';
      try { await api.designarEmbaixador(id, motivo.trim() || null); ctx.toast('Embaixador designado.'); await carregar(); } catch (f) { ctx.toast(f.message); }
    });
    $$('[data-encerrar]', raiz).forEach(b => b.addEventListener('click', async () => {
      const motivo = globalThis.prompt('Motivo do encerramento (3 a 200 caracteres):');
      if (!motivo) return;
      try { await api.encerrarEmbaixador(b.closest('tr').dataset.membro, motivo); await carregar(); } catch (f) { ctx.toast(f.message); }
    }));
  }
  await carregar();
}
