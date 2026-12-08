// Conta sem acesso ativo: aguardando ativação pela equipe (ou desativada). Só um aviso e a saída.
import { esc } from '../ui.js';

export default function inativo(raiz, ctx) {
  const msg = ctx.sessao?.acesso?.mensagem || 'Seu acesso à ZWAY ainda não está ativo. A equipe vai ativá-lo e avisar você.';
  raiz.innerHTML = `
    <div class="login"><div class="login-lado" style="grid-column:1/-1"><div class="login-card">
      <span class="mono login-label">[ ACESSO EM ANÁLISE ]</span><h1>Quase lá,<br>${esc((ctx.sessao?.nome || '').split(' ')[0])}.</h1>
      <p class="login-texto">${esc(msg)}</p>
      <p class="login-nota">Seus dados estão guardados. Quando o acesso for ativado, é só entrar de novo.</p>
      <div class="login-links"><button type="button" data-sair>Sair</button><a href="../index.html">← Voltar ao site</a></div>
    </div></div></div>`;
}
