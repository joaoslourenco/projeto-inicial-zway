// Cliente mínimo do Supabase (Auth + funções RPC) usando só fetch: o site não tem etapa de build.
// Usa a chave PÚBLICA (publishable) do config.js. Quem protege os dados são as regras do banco, não esta chave.
// A sessão (token) fica no localStorage deste navegador; saindo da conta, ela é apagada.

const cfg = globalThis.ZWAY_CONFIG ?? {};
const CHAVE = 'zway_auth';
const MSG_REDE = 'Não foi possível falar com o servidor. Confira sua conexão e tente de novo.';

const lerSessao = () => { try { return JSON.parse(globalThis.localStorage.getItem(CHAVE) || 'null'); } catch { return null; } };
const gravarSessao = s => { try { globalThis.localStorage.setItem(CHAVE, JSON.stringify(s)); } catch { /* segue sem guardar */ } };
const apagarSessao = () => { try { globalThis.localStorage.removeItem(CHAVE); } catch { /* idem */ } };

let sessao = lerSessao();

export const configurado = () => Boolean(cfg.supabaseUrl && cfg.supabaseKey);
export const ambiente = () => cfg.ambiente ?? 'producao';
export const temSessao = () => Boolean(sessao?.access_token);
export const usuarioAuth = () => sessao?.user ?? null;

function cabecalhos(comToken) {
  const h = { 'Content-Type': 'application/json', apikey: cfg.supabaseKey };
  if (comToken && sessao?.access_token) h.Authorization = `Bearer ${sessao.access_token}`;
  return h;
}

// Erros do servidor em português, sem revelar se um e-mail existe.
function mensagemDeErro(corpo, status) {
  const codigo = corpo?.error_code ?? corpo?.code ?? '';
  const texto = String(corpo?.msg ?? corpo?.message ?? corpo?.error_description ?? '');
  if (codigo === 'invalid_credentials' || /invalid login/i.test(texto)) return 'E-mail ou senha incorretos.';
  if (codigo === 'email_not_confirmed') return 'Confirme seu e-mail pelo link que enviamos antes de entrar.';
  if (codigo === 'weak_password') return 'Senha fraca. Use pelo menos 8 caracteres, misturando letras e números.';
  if (codigo === 'over_request_rate_limit' || codigo === 'over_email_send_rate_limit' || status === 429) return 'Muitas tentativas. Aguarde alguns minutos e tente de novo.';
  if (codigo === 'signup_disabled') return 'Os cadastros estão fechados no momento.';
  // erros das nossas regras (cadastro por convite, idade etc.) já vêm em português do banco
  if (texto && /[áéíóúãõçÁÉÍÓÚÃÕÇ]|convite|idade|nascimento|nome|e-mail|respons/i.test(texto)) return texto.replace(/^Database error saving new user:?\s*/i, '');
  if (/database error saving new user/i.test(texto)) return 'Não foi possível criar a conta. Confira o código de convite e a data de nascimento.';
  return 'Não foi possível concluir. Tente novamente.';
}

async function chamarHttp(caminho, { metodo = 'POST', corpo, token = false } = {}) {
  let r;
  try {
    r = await fetch(`${cfg.supabaseUrl}${caminho}`, { method: metodo, headers: cabecalhos(token), body: corpo === undefined ? undefined : JSON.stringify(corpo) });
  } catch { throw Object.assign(new Error(MSG_REDE), { rede: true }); }
  let json = null;
  try { json = await r.json(); } catch { /* sem corpo */ }
  return { ok: r.ok, status: r.status, json };
}

function guardar(resp) {
  if (!resp?.access_token) return false;
  sessao = { access_token: resp.access_token, refresh_token: resp.refresh_token, expires_at: Date.now() + (resp.expires_in ?? 3600) * 1000, user: resp.user ?? sessao?.user ?? null };
  gravarSessao(sessao);
  return true;
}

async function renovar() {
  if (!sessao?.refresh_token) return false;
  const r = await chamarHttp('/auth/v1/token?grant_type=refresh_token', { corpo: { refresh_token: sessao.refresh_token } });
  if (r.ok && guardar(r.json)) return true;
  sessao = null; apagarSessao();
  return false;
}

// ---------------------------------------------------------------- autenticação
export async function entrar(email, senha) {
  const r = await chamarHttp('/auth/v1/token?grant_type=password', { corpo: { email: String(email).trim().toLowerCase(), password: senha } });
  if (!r.ok || !guardar(r.json)) throw new Error(mensagemDeErro(r.json, r.status));
  return sessao.user;
}

// Cria a conta. Os dados do cadastro vão como "metadados": o banco valida convite, idade e responsável e cria o membro.
// Devolve { logado } (true se o projeto não exige confirmação de e-mail).
export async function cadastrar({ email, senha, dados }) {
  const r = await chamarHttp('/auth/v1/signup', { corpo: { email: String(email).trim().toLowerCase(), password: senha, data: dados } });
  if (!r.ok) throw new Error(mensagemDeErro(r.json, r.status));
  return { logado: guardar(r.json) };
}

export async function pedirRecuperacao(email, voltarPara) {
  // Sempre "deu certo", exista o e-mail ou não (não revela quem tem conta).
  const destino = voltarPara ? `?redirect_to=${encodeURIComponent(voltarPara)}` : '';
  await chamarHttp(`/auth/v1/recover${destino}`, { corpo: { email: String(email).trim().toLowerCase() } }).catch(() => null);
  return true;
}

export async function definirNovaSenha(senha) {
  const r = await chamarHttp('/auth/v1/user', { metodo: 'PUT', corpo: { password: senha }, token: true });
  if (!r.ok) throw new Error(mensagemDeErro(r.json, r.status));
  return true;
}

export async function sair() {
  if (sessao?.access_token) await chamarHttp('/auth/v1/logout', { token: true }).catch(() => null);
  sessao = null; apagarSessao();
}

// Link de recuperação/confirmação chega como #access_token=...&type=recovery. Guarda a sessão e limpa a URL
// (para não conflitar com as rotas #/ da área). Devolve o tipo do link ('recovery', 'signup'...) ou null.
export function consumirLinkDeAutenticacao() {
  const h = globalThis.location?.hash ?? '';
  if (!/access_token=/.test(h)) return null;
  const p = new URLSearchParams(h.replace(/^#/, ''));
  guardar({ access_token: p.get('access_token'), refresh_token: p.get('refresh_token'), expires_in: Number(p.get('expires_in') || 3600) });
  globalThis.history.replaceState(null, '', globalThis.location.pathname + globalThis.location.search);
  return p.get('type') || 'signup';
}

// ---------------------------------------------------------------- banco (funções e tabelas)
async function comToken(fazer) {
  if (!sessao?.access_token) throw Object.assign(new Error('Entre na sua conta para continuar.'), { semSessao: true });
  if (sessao.expires_at && Date.now() > sessao.expires_at - 30000) await renovar();
  let r = await fazer();
  if (r.status === 401 && await renovar()) r = await fazer();
  if (r.status === 401) { sessao = null; apagarSessao(); throw Object.assign(new Error('Sua sessão expirou. Entre de novo.'), { semSessao: true }); }
  return r;
}

export async function rpc(nome, corpo = {}) {
  const r = await comToken(() => chamarHttp(`/rest/v1/rpc/${nome}`, { corpo, token: true }));
  if (!r.ok) {
    const e = new Error(r.json?.message && r.json.code?.startsWith('ZW') ? r.json.message : (r.json?.message && /[áéíóúãõç]/i.test(r.json.message) ? r.json.message : 'Não foi possível concluir. Tente novamente.'));
    e.codigo = r.json?.code;
    throw e;
  }
  return r.json;
}

export async function selecionar(tabela, consulta) {
  const r = await comToken(() => chamarHttp(`/rest/v1/${tabela}?${consulta}`, { metodo: 'GET', token: true }));
  if (!r.ok) throw new Error('Não foi possível carregar os dados.');
  return r.json;
}
