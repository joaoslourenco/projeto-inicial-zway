// Gestão (dados reais) · Pontos: lançar pontos para um membro e estornar lançamentos. Presença sai pelo check-in no evento.
import * as api from '../../../services/api.js';
import { $, $$, esc, dataHora, pontosTexto } from '../../ui.js';

const TIPOS = [['outro', 'Outra contribuição'], ['debate', 'Participou do debate'], ['amigo', 'Trouxe um amigo (só conta se o amigo já fez check-in)']];

export default async function pontosGestao(raiz, ctx) {
  const membros = (await api.getMembros()).filter(m => m.papel === 'membro');
  let alvo = membros[0]?.id ?? null;
  async function desenhar() {
    const extrato = alvo ? await api.getExtrato(alvo) : [];
    const temp = await api.getTemporada();
    raiz.innerHTML = `
      <section class="card"><h2 class="card-titulo">Temporada</h2>
        <p class="card-texto">${temp.sem_temporada ? '<strong>Nenhuma temporada ativa.</strong> O ranking só funciona com uma temporada.' : `<strong>${esc(temp.nome)}</strong> · ${esc(dataHora(temp.inicio))} a ${esc(dataHora(temp.fim))}`}</p>
        <form id="f-temp" class="form-grid">
          <label class="campo"><span>Nome</span><input name="nome" maxlength="60" required placeholder="Temporada 1"></label>
          <label class="campo"><span>Início</span><input name="inicio" type="datetime-local" required></label>
          <label class="campo"><span>Fim</span><input name="fim" type="datetime-local" required></label>
          <label class="campo"><span>Prêmios (opcional, um por linha: posições | prêmio)</span><textarea name="premios" rows="3" placeholder="1º lugar | Camiseta ZWAY&#10;2º e 3º | Ingresso para um evento"></textarea></label>
          <button class="button outline" type="submit">Criar temporada</button></form></section>
      <section class="card"><h2 class="card-titulo">Lançar pontos</h2>
        ${membros.length ? `<form id="f-lancar" class="form-grid">
          <label class="campo"><span>Membro</span><select name="membro_id">${membros.map(m => `<option value="${esc(m.id)}"${m.id === alvo ? ' selected' : ''}>${esc(m.nome)}</option>`).join('')}</select></label>
          <label class="campo"><span>Tipo</span><select name="tipo">${TIPOS.map(([k, r]) => `<option value="${k}">${esc(r)}</option>`).join('')}</select></label>
          <label class="campo"><span>Amigo (só para "Trouxe um amigo")</span><select name="amigo_id"><option value="">—</option>${membros.map(m => `<option value="${esc(m.id)}">${esc(m.nome)}</option>`).join('')}</select></label>
          <label class="campo"><span>Pontos</span><input name="pontos" type="number" step="1" min="-1000" max="1000" required></label>
          <label class="campo"><span>Descrição</span><input name="descricao" maxlength="140"></label>
          <button class="button primary" type="submit">Lançar</button></form>` : '<p class="vazio">Nenhum membro ativo ainda.</p>'}</section>
      <section class="card"><h2 class="card-titulo">Extrato do membro</h2>
        ${extrato.length ? `<ul class="lista-limpa extrato">${extrato.map(l => `<li data-id="${esc(l.id)}" class="${l.pontos < 0 ? 'estorno' : ''}${l.estornado ? ' estornado' : ''}"><span><strong>${esc(l.descricao)}</strong><small class="mono">${esc(dataHora(l.criado_em))}${l.estornado ? ' · ESTORNADO' : ''}</small></span><b>${pontosTexto(l.pontos)}</b>${l.pontos > 0 && !l.estornado && l.tipo !== 'presenca' ? '<button class="button outline small" data-estornar>Estornar</button>' : ''}</li>`).join('')}</ul>` : '<p class="vazio">Sem lançamentos.</p>'}</section>`;
    $('#f-temp', raiz)?.addEventListener('submit', async e => {
      e.preventDefault(); const f = new FormData(e.target);
      try { await api.criarTemporada({ nome: f.get('nome'), inicio: f.get('inicio'), fim: f.get('fim'), premios: lerPremios(f.get('premios')) }); ctx.toast('Temporada criada.'); await desenhar(); } catch (x) { ctx.toast(x.message); }
    });
    $('[name=membro_id]', raiz)?.addEventListener('change', e => { alvo = e.target.value; desenhar(); });
    $('#f-lancar', raiz)?.addEventListener('submit', async e => {
      e.preventDefault(); const f = new FormData(e.target);
      const d = { membro_id: f.get('membro_id'), tipo: f.get('tipo'), pontos: Number(f.get('pontos')) };
      if (f.get('descricao')) d.descricao = f.get('descricao');
      if (d.tipo === 'amigo') { if (!f.get('amigo_id')) { ctx.toast('Escolha o amigo que foi trazido.'); return; } d.amigo_id = f.get('amigo_id'); }
      try { await api.lancarPontos(d); ctx.toast('Pontos lançados.'); alvo = d.membro_id; await desenhar(); } catch (x) { ctx.toast(x.message); }
    });
    $$('[data-estornar]', raiz).forEach(b => b.addEventListener('click', async () => {
      const motivo = globalThis.prompt('Motivo do estorno (opcional):', '') ?? '';
      try { await api.estornarLancamento(b.closest('li').dataset.id, motivo); ctx.toast('Estornado.'); await desenhar(); } catch (x) { ctx.toast(x.message); }
    }));
  }
  await desenhar();
}

// "1º lugar | Camiseta" (uma por linha) -> [{ posicoes, premio }]
function lerPremios(texto) {
  return String(texto || '').split(String.fromCharCode(10)).map(l => l.trim()).filter(Boolean).map(l => {
    const [posicoes, ...resto] = l.split('|');
    return { posicoes: posicoes.trim(), premio: resto.join('|').trim() };
  });
}
