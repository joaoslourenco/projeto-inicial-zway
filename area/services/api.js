// Camada de serviço da área de participantes.
//
// As telas acessam dados SOMENTE por estas funções, e todas devolvem Promises.
// Nesta fase a implementação usa os dados simulados (data/mock.js) guardados no localStorage.
// Para ligar o backend real (provavelmente Supabase), troque o corpo das funções mantendo
// nome, parâmetros e formato de retorno: as telas não precisam mudar.
//
// Convenção: a pessoa logada é implícita (como seria com o token de sessão no backend).
// As checagens de papel (exigirGestor) existem só para deixar claro onde a regra mora:
// no backend real, quem garante isso é o servidor (RLS), nunca a tela.

import { criarDadosIniciais, VERSAO_DADOS } from '../data/mock.js';

const CHAVE_DADOS = 'zway_demo_dados';
const CHAVE_SESSAO = 'zway_demo_sessao';
const LATENCIA_MS = globalThis.ZWAY_DEMO_LATENCIA ?? 60; // simula a rede

// ---------- armazenamento (localStorage, com tolerância a falhas) ----------
let db = null;
const memoria = new Map(); // reserva quando o navegador bloqueia o localStorage (aba anônima etc.)
const lerStorage = chave => { try { const v = globalThis.localStorage?.getItem(chave); if (v != null) return v; } catch { /* usa a memória */ } return memoria.get(chave) ?? null; };
const gravarStorage = (chave, valor) => { memoria.set(chave, valor); try { globalThis.localStorage?.setItem(chave, valor); } catch { /* segue só em memória */ } };
const apagarStorage = chave => { memoria.delete(chave); try { globalThis.localStorage?.removeItem(chave); } catch { /* idem */ } };

function carregar() {
  if (db) return db;
  const bruto = lerStorage(CHAVE_DADOS);
  if (bruto) {
    try {
      const lido = JSON.parse(bruto);
      if (lido?.versao === VERSAO_DADOS) db = lido;
    } catch { /* dados corrompidos: recria abaixo */ }
  }
  if (!db) { db = criarDadosIniciais(); salvar(); }
  return db;
}
const salvar = () => gravarStorage(CHAVE_DADOS, JSON.stringify(db));
const novoId = prefixo => `${prefixo}_${Math.random().toString(36).slice(2, 9)}`;

// Envolve uma função síncrona em Promise, com cópia dos dados (como se viessem da rede).
function chamar(fn) {
  return new Promise((resolve, reject) => {
    setTimeout(() => {
      try {
        const resultado = fn(carregar());
        resolve(resultado === undefined ? undefined : structuredClone(resultado));
      } catch (erro) { reject(erro); }
    }, LATENCIA_MS);
  });
}

// ---------- sessão e permissões ----------
const sessaoId = () => lerStorage(CHAVE_SESSAO);
function membroLogado(d) {
  const m = d.membros.find(x => x.id === sessaoId());
  if (!m) throw new Error('Sessão expirada. Entre novamente.');
  return m;
}
function exigirGestor(d) {
  const m = membroLogado(d);
  if (m.papel !== 'gestor') throw new Error('Apenas gestores podem fazer isso.');
  return m;
}

export const getSessao = () => chamar(d => d.membros.find(m => m.id === sessaoId()) ?? null);

// Demonstração: a senha não é validada. No backend real, aqui entra a autenticação.
export const entrar = (email, senha) => chamar(d => {
  const alvo = String(email ?? '').trim().toLowerCase();
  if (!alvo) throw new Error('Informe o e-mail.');
  if (!String(senha ?? '')) throw new Error('Informe a senha.');
  const m = d.membros.find(x => x.email.toLowerCase() === alvo);
  if (!m) throw new Error('Esse e-mail não existe na demonstração. Use um dos exemplos da tela.');
  gravarStorage(CHAVE_SESSAO, m.id);
  return m;
});

export const sair = () => chamar(() => { apagarStorage(CHAVE_SESSAO); });

// Apaga as ações feitas na demonstração e volta aos dados de exemplo.
export const restaurarDemonstracao = () => chamar(() => {
  db = criarDadosIniciais();
  salvar();
  apagarStorage(CHAVE_SESSAO);
});

// ---------- membros ----------
export const getMembros = () => chamar(d => d.membros);
export const getMembro = id => chamar(d => {
  const m = d.membros.find(x => x.id === id);
  if (!m) throw new Error('Membro não encontrado.');
  return m;
});

// ---------- eventos e presenças ----------
const ativa = p => p.status !== 'cancelado';
const porCriacao = (a, b) => a.criado_em.localeCompare(b.criado_em);

function descreverEvento(d, ev, meuId) {
  const todas = d.presencas.filter(p => p.evento_id === ev.id && ativa(p));
  const confirmados = todas.filter(p => p.status === 'confirmado');
  const espera = todas.filter(p => p.status === 'espera').sort(porCriacao);
  const minha = todas.find(p => p.membro_id === meuId) ?? null;
  const vagasRestantes = ev.vagas == null ? null : Math.max(0, ev.vagas - confirmados.length);
  return {
    ...ev,
    livro: ev.livro_id ? d.livros.find(l => l.id === ev.livro_id) ?? null : null,
    confirmados: confirmados.length,
    na_espera: espera.length,
    vagas_restantes: vagasRestantes,
    lotado: vagasRestantes === 0,
    encerrado: new Date(ev.fim).getTime() < Date.now(),
    minha_presenca: minha && {
      situacao: minha.status,                       // 'confirmado' | 'espera'
      posicao_espera: minha.status === 'espera' ? espera.indexOf(minha) + 1 : null,
      checkin: Boolean(minha.checkin_em)
    }
  };
}

export const getEventos = () => chamar(d => {
  const eu = membroLogado(d).id;
  return d.eventos.map(e => descreverEvento(d, e, eu)).sort((a, b) => a.inicio.localeCompare(b.inicio));
});

export const getEvento = id => chamar(d => {
  const ev = d.eventos.find(e => e.id === id);
  if (!ev) throw new Error('Evento não encontrado.');
  return descreverEvento(d, ev, membroLogado(d).id);
});

// Confirma presença (ou entra na lista de espera, se o evento tem limite e está lotado).
export const confirmarPresenca = eventoId => chamar(d => {
  const eu = membroLogado(d);
  const ev = d.eventos.find(e => e.id === eventoId);
  if (!ev) throw new Error('Evento não encontrado.');
  if (new Date(ev.fim).getTime() < Date.now()) throw new Error('Este evento já terminou.');
  const existente = d.presencas.find(p => p.evento_id === eventoId && p.membro_id === eu.id && ativa(p));
  if (!existente) {
    const confirmados = d.presencas.filter(p => p.evento_id === eventoId && p.status === 'confirmado').length;
    const lotado = ev.vagas != null && confirmados >= ev.vagas;
    d.presencas.push({ id: novoId('pr'), evento_id: eventoId, membro_id: eu.id, status: lotado ? 'espera' : 'confirmado', checkin_em: null, criado_em: new Date().toISOString() });
    salvar();
  }
  return descreverEvento(d, ev, eu.id);
});

// Cancela a presença ou sai da lista de espera. Se liberou vaga, o 1º da espera é promovido.
export const cancelarPresenca = eventoId => chamar(d => {
  const eu = membroLogado(d);
  const ev = d.eventos.find(e => e.id === eventoId);
  if (!ev) throw new Error('Evento não encontrado.');
  const p = d.presencas.find(x => x.evento_id === eventoId && x.membro_id === eu.id && ativa(x));
  if (p) {
    if (p.checkin_em) throw new Error('Sua presença já foi registrada e não pode ser cancelada.');
    const eraConfirmado = p.status === 'confirmado';
    p.status = 'cancelado';
    if (eraConfirmado) promoverEspera(d, ev);
    salvar();
  }
  return descreverEvento(d, ev, eu.id);
});

function promoverEspera(d, ev) {
  if (ev.vagas == null) return;
  const confirmados = d.presencas.filter(p => p.evento_id === ev.id && p.status === 'confirmado').length;
  if (confirmados >= ev.vagas) return;
  const proximo = d.presencas.filter(p => p.evento_id === ev.id && p.status === 'espera').sort(porCriacao)[0];
  if (proximo) proximo.status = 'confirmado';
}

// Gestor: lista quem confirmou (e quem está na espera) em um evento.
export const getPresencas = eventoId => chamar(d => {
  exigirGestor(d);
  return d.presencas
    .filter(p => p.evento_id === eventoId && ativa(p))
    .sort(porCriacao)
    .map(p => ({ ...p, membro: d.membros.find(m => m.id === p.membro_id) }));
});

// Gestor: marca presença e gera o lançamento de pontos definido no evento.
// Aceita quem não confirmou antes (chegou direto no evento).
export const fazerCheckIn = (eventoId, membroId) => chamar(d => {
  const gestor = exigirGestor(d);
  const ev = d.eventos.find(e => e.id === eventoId);
  const alvo = d.membros.find(m => m.id === membroId);
  if (!ev || !alvo) throw new Error('Evento ou membro não encontrado.');
  let p = d.presencas.find(x => x.evento_id === eventoId && x.membro_id === membroId && ativa(x));
  if (p?.checkin_em) throw new Error('Esse check-in já foi feito.');
  const agora = new Date().toISOString();
  if (!p) {
    p = { id: novoId('pr'), evento_id: eventoId, membro_id: membroId, status: 'confirmado', checkin_em: null, criado_em: agora };
    d.presencas.push(p);
  }
  p.status = 'confirmado'; // quem estava na espera e compareceu passa a confirmado
  p.checkin_em = agora;
  d.lancamentos.push({ id: novoId('lc'), membro_id: membroId, pontos: ev.pontos, tipo: 'presenca', origem: 'evento', evento_id: eventoId, presenca_id: p.id, estorno_de: null, descricao: 'Presença: ' + ev.titulo, criado_por: gestor.id, criado_em: agora });
  salvar();
  return p;
});

// Gestor: desfaz o check-in. O lançamento original permanece e um ESTORNO (pontos negativos)
// é registrado, para o histórico ficar completo.
export const desfazerCheckIn = (eventoId, membroId) => chamar(d => {
  const gestor = exigirGestor(d);
  const p = d.presencas.find(x => x.evento_id === eventoId && x.membro_id === membroId && ativa(x));
  if (!p?.checkin_em) throw new Error('Não há check-in para desfazer.');
  const jaEstornados = new Set(d.lancamentos.filter(l => l.estorno_de).map(l => l.estorno_de));
  const original = [...d.lancamentos].reverse().find(l => l.presenca_id === p.id && l.pontos > 0 && !l.estorno_de && !jaEstornados.has(l.id));
  if (!original) throw new Error('Lançamento do check-in não encontrado.');
  p.checkin_em = null;
  d.lancamentos.push({ id: novoId('lc'), membro_id: membroId, pontos: -original.pontos, tipo: 'estorno', origem: 'evento', evento_id: eventoId, presenca_id: p.id, estorno_de: original.id, descricao: 'Estorno: ' + original.descricao, criado_por: gestor.id, criado_em: new Date().toISOString() });
  salvar();
  return p;
});

// ---------- pontos ----------
export const getRegrasPontos = () => chamar(d => d.regras_pontos);

// Gestor: lança pontos por outras contribuições. Sem "pontos", usa o valor da regra do tipo.
export const lancarPontos = ({ membro_id, tipo, pontos, descricao }) => chamar(d => {
  const gestor = exigirGestor(d);
  const alvo = d.membros.find(m => m.id === membro_id);
  if (!alvo) throw new Error('Membro não encontrado.');
  const regra = d.regras_pontos.find(r => r.tipo === tipo);
  const valor = pontos == null || pontos === '' ? regra?.pontos : Number(pontos);
  if (!Number.isInteger(valor) || valor === 0) throw new Error('Informe uma quantidade de pontos válida (inteiro diferente de zero).');
  const lanc = { id: novoId('lc'), membro_id, pontos: valor, tipo: regra ? tipo : 'outro', origem: 'manual', evento_id: null, presenca_id: null, estorno_de: null, descricao: String(descricao ?? '').trim() || regra?.rotulo || 'Contribuição', criado_por: gestor.id, criado_em: new Date().toISOString() };
  d.lancamentos.push(lanc);
  salvar();
  return lanc;
});

// Histórico de lançamentos (mais recentes primeiro). O membro vê o próprio; o gestor vê qualquer um.
export const getExtrato = membroId => chamar(d => {
  const eu = membroLogado(d);
  const alvo = membroId ?? eu.id;
  if (alvo !== eu.id && eu.papel !== 'gestor') throw new Error('Você só pode ver o seu próprio extrato.');
  return d.lancamentos.filter(l => l.membro_id === alvo).sort((a, b) => b.criado_em.localeCompare(a.criado_em));
});

// Ranking = soma dos lançamentos de cada membro. Gestores não entram (eles organizam, não competem).
// Empates dividem a mesma posição.
export const getRanking = () => chamar(d => {
  const totais = new Map();
  for (const l of d.lancamentos) totais.set(l.membro_id, (totais.get(l.membro_id) ?? 0) + l.pontos);
  const lista = d.membros
    .filter(m => m.papel === 'membro')
    .map(m => ({ membro: m, pontos: totais.get(m.id) ?? 0 }))
    .sort((a, b) => b.pontos - a.pontos || a.membro.nome.localeCompare(b.membro.nome, 'pt-BR'));
  let posicao = 0;
  return lista.map((item, i) => {
    if (i === 0 || item.pontos !== lista[i - 1].pontos) posicao = i + 1;
    return { ...item, posicao };
  });
});
