// Início (dados reais): situação do acesso, descontos, selos e o link pessoal de indicação (copiar / WhatsApp).
import * as api from '../../services/api-real.js';
import { $, esc, primeiroNome, dataCurta } from '../ui.js';

const PLANOS = { basico: 'Básico', completo: 'Completo' };
const SELOS = { promotor_geracao_1: 'Promotor Geração 1', embaixador: 'Embaixador' };

export default async function inicio(raiz, ctx) {
  const eu = ctx.sessao;
  const gestor = eu.papel === 'gestor';
  let resumo = { acesso: eu.acesso, desconto: null, selos: [], codigo_indicacao: null };
  try { resumo = await api.getMeuResumo(); } catch { /* mostra o que já temos */ }
  const a = resumo.acesso ?? {};
  const d = resumo.desconto;
  const base = (globalThis.ZWAY_CONFIG?.siteUrl || location.origin).replace(/\/$/, '');
  const link = resumo.codigo_indicacao ? `${base}/lancamento.html?ref=${encodeURIComponent(resumo.codigo_indicacao)}` : null;

  const linhaAcesso = gestor
    ? '<p class="card-texto">Você é gestor. Use o <a class="text-link" href="#/gestao">painel de gestão</a> para acessos, pré-cadastros e códigos de indicação.</p>'
    : `<ul class="lista-limpa">
         <li><strong>Plano:</strong> ${esc(PLANOS[a.plano_efetivo] ?? a.plano_efetivo ?? '—')}</li>
         ${a.teste_completo_ate ? `<li><strong>Teste do plano Completo até:</strong> ${esc(dataCurta(a.teste_completo_ate))}</li>` : ''}
         <li><strong>Assinatura:</strong> ${esc(a.assinatura_status === 'ativa' ? 'ativa' : a.assinatura_status === 'nenhuma' ? 'ainda não contratada' : (a.assinatura_status ?? '—'))}</li>
       </ul>`;
  const descontos = !d || gestor ? '' : `
    <section class="card" aria-labelledby="t-desc"><span class="mono card-label">BENEFÍCIOS</span><h2 class="card-titulo" id="t-desc">Seus descontos</h2>
      <ul class="lista-limpa">
        <li><strong>Mensalidade:</strong> ${d.mensalidade_pct}%</li><li><strong>Loja:</strong> ${d.loja_pct}%</li><li><strong>Eventos:</strong> ${d.eventos_pct}%</li>
      </ul>${d.embaixador_pausado ? '<p class="card-texto subtle">Seu benefício está pausado por falta de check-ins. Volta sozinho no próximo.</p>' : ''}</section>`;
  const selos = resumo.selos.length ? `<div class="chips">${resumo.selos.map(s => `<span class="chip">${esc(SELOS[s] ?? s)}</span>`).join(' ')}</div>` : '';
  const bloco = link ? `
    <section class="card" aria-labelledby="t-ind"><span class="mono card-label">INDICAÇÃO</span><h2 class="card-titulo" id="t-ind">Traga alguém para a ZWAY</h2>
      <p class="card-texto">Seu link pessoal. Quem se pré-cadastrar por ele fica registrado como indicado por você.</p>
      <input class="campo-link" id="link-ind" readonly value="${esc(link)}" aria-label="Seu link de indicação">
      <div class="perfil-acoes">
        <button class="button primary small" id="copiar">Copiar link</button>
        <a class="button outline small" id="zap" target="_blank" rel="noopener" href="https://wa.me/?text=${encodeURIComponent('Entra na ZWAY comigo: ' + link)}">Enviar no WhatsApp</a>
      </div></section>` : '';

  raiz.innerHTML = `
    <header class="pagina-topo"><span class="mono pagina-label">[ INÍCIO ]</span><h1>Olá, ${esc(primeiroNome(eu.nome))}.</h1></header>
    <div class="linhas">
      <section class="card card-destaque" aria-labelledby="t-acesso"><span class="mono card-label">SEU ACESSO</span><h2 class="card-titulo" id="t-acesso">${gestor ? 'Equipe ZWAY' : 'Tudo certo por aqui'}</h2>${linhaAcesso}${selos}</section>
      ${descontos}${bloco}
      <section class="card"><span class="mono card-label">EM BREVE</span><h2 class="card-titulo">Eventos, pontos e ranking</h2>
        <p class="card-texto">Calendário, check-in, pontos e ranking chegam nas próximas etapas. Seus dados e seu histórico estarão aqui.</p></section>
    </div>`;

  $('#copiar', raiz)?.addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(link); ctx.toast('Link copiado.'); }
    catch { $('#link-ind', raiz).select(); ctx.toast('Selecione e copie o link.'); }
  });
}
