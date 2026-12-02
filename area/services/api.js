// Camada de serviço da área de participantes.
//
// As telas acessam dados SOMENTE por estas funções, e todas devolvem Promises.
// Nesta fase a implementação usa os dados simulados (data/mock.js) guardados no localStorage.
// Para ligar o backend real (provavelmente Supabase), troque o corpo das funções mantendo
// nome, parâmetros e formato de retorno: as telas não precisam mudar.
//
// Convenção: a pessoa logada é implícita (como seria com o token de sessão no backend).
// As checagens de papel (exigirGestor) e as validações existem aqui só para deixar claro onde a
// regra mora: no backend real, quem garante isso é o servidor (RLS + constraints), nunca a tela.

import { criarDadosIniciais, VERSAO_DADOS } from '../data/mock.js';

const CHAVE_DADOS = 'zway_demo_dados';
const CHAVE_SESSAO = 'zway_demo_sessao';
const LATENCIA_MS = globalThis.ZWAY_DEMO_LATENCIA ?? 60; // simula a rede
const DIA = 86400000;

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
const agoraIso = () => new Date().toISOString();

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

// ---------- validações ----------
function texto(valor, { max, rotulo, obrigatorio = false }) {
  const t = String(valor ?? '').trim();
  if (obrigatorio && !t) throw new Error(`Preencha: ${rotulo}.`);
  if (t.length > max) throw new Error(`${rotulo}: no máximo ${max} caracteres.`);
  return t;
}
// Só aceita http(s): evita links "javascript:" e semelhantes vindos de campos de texto.
function urlSegura(valor, rotulo) {
  const t = String(valor ?? '').trim();
  if (!t) return null;
  let u;
  try { u = new URL(/^[a-z][a-z0-9+.-]*:/i.test(t) ? t : `https://${t}`); } catch { throw new Error(`${rotulo}: endereço inválido.`); }
  if (!['http:', 'https:'].includes(u.protocol)) throw new Error(`${rotulo}: use um endereço que comece com http ou https.`);
  return u.href;
}
function inteiro(valor, { rotulo, min = 0, max = 100000, vazioNulo = false }) {
  if (vazioNulo && (valor === null || valor === undefined || valor === '')) return null;
  const v = Number(valor);
  if (!Number.isInteger(v) || v < min || v > max) throw new Error(`${rotulo}: informe um número inteiro entre ${min} e ${max}.`);
  return v;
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

// ============================================================================
// PONTOS, TEMPORADAS, NÍVEIS E CONQUISTAS (cálculos compartilhados)
// ============================================================================

const somar = lista => lista.reduce((s, l) => s + l.pontos, 0);
const ehGestor = m => m?.papel === 'gestor';

function temporadaAtual(d) {
  const agora = Date.now();
  const ordenadas = [...d.temporadas].sort((a, b) => a.inicio.localeCompare(b.inicio));
  return ordenadas.find(t => new Date(t.inicio) <= agora && agora <= new Date(t.fim)) ?? ordenadas.filter(t => new Date(t.fim) < agora).at(-1) ?? ordenadas[0];
}
const naTemporada = (t, iso) => iso >= t.inicio && iso <= t.fim;

// Lançamentos positivos de um tipo que NÃO foram estornados.
function liquidos(d, membroId, tipo) {
  const estornados = new Set(d.lancamentos.filter(l => l.estorno_de).map(l => l.estorno_de));
  return d.lancamentos.filter(l => l.membro_id === membroId && l.tipo === tipo && l.pontos > 0 && !estornados.has(l.id));
}

function pontosTotais(d, membroId) {
  return somar(d.lancamentos.filter(l => l.membro_id === membroId));
}
function pontosTemporada(d, membroId, t) {
  return somar(d.lancamentos.filter(l => l.membro_id === membroId && naTemporada(t, l.ocorrido_em ?? l.criado_em)));
}

// Nível pelos pontos totais (nunca negativo). Pontos não são gastos: o nível só sobe com a pontuação.
function calcularNivel(d, total) {
  const niveis = [...d.niveis].sort((a, b) => a.minimo - b.minimo);
  const pontos = Math.max(0, total);
  let indice = 0;
  niveis.forEach((n, i) => { if (pontos >= n.minimo) indice = i; });
  const atual = niveis[indice];
  const proximo = niveis[indice + 1] ?? null;
  const progresso = proximo ? Math.min(1, (pontos - atual.minimo) / (proximo.minimo - atual.minimo)) : 1;
  return { atual, proximo, progresso, faltam: proximo ? proximo.minimo - pontos : 0, indice };
}

function checkinsDe(d, membroId) {
  return d.presencas
    .filter(p => p.membro_id === membroId && p.checkin_em)
    .map(p => ({ presenca: p, evento: d.eventos.find(e => e.id === p.evento_id) }))
    .filter(x => x.evento)
    .sort((a, b) => a.presenca.checkin_em.localeCompare(b.presenca.checkin_em));
}

// Conquistas calculadas a partir dos dados (presenças, lançamentos, comentários). Nada é marcado à mão.
function calcularConquistas(d, membroId) {
  const checkins = checkinsDe(d, membroId);
  const resultado = {};
  const pronto = (atual, meta, quando) => ({ atual: Math.min(atual, meta), meta, conquistada: atual >= meta, quando: atual >= meta ? quando ?? null : null });

  resultado.primeiro_passo = pronto(checkins.length, 1, checkins[0]?.presenca.checkin_em);

  const amigos = liquidos(d, membroId, 'amigo').sort((a, b) => a.criado_em.localeCompare(b.criado_em));
  resultado.ponte = pronto(amigos.length, 3, amigos[2]?.criado_em);

  const livrosConcluidos = liquidos(d, membroId, 'livro_do_mes').sort((a, b) => a.criado_em.localeCompare(b.criado_em));
  resultado.leitor = pronto(livrosConcluidos.length, 1, livrosConcluidos[0]?.criado_em);

  const debates = liquidos(d, membroId, 'debate').sort((a, b) => a.criado_em.localeCompare(b.criado_em));
  resultado.voz = pronto(debates.length, 1, debates[0]?.criado_em);

  // Constante: eventos em 3 meses consecutivos (o maior trecho seguido de meses com presença).
  const meses = new Map(); // índice do mês -> primeiro check-in
  for (const c of checkins) {
    const dt = new Date(c.presenca.checkin_em);
    const indice = dt.getFullYear() * 12 + dt.getMonth();
    if (!meses.has(indice)) meses.set(indice, c.presenca.checkin_em);
  }
  const ordenados = [...meses.keys()].sort((a, b) => a - b);
  let melhor = 0, corrente = 0, quandoConstante = null;
  ordenados.forEach((m, i) => {
    corrente = i > 0 && m === ordenados[i - 1] + 1 ? corrente + 1 : 1;
    if (corrente > melhor) melhor = corrente;
    if (corrente === 3 && !quandoConstante) quandoConstante = meses.get(m);
  });
  resultado.constante = pronto(melhor, 3, quandoConstante);

  const esporte = checkins.filter(c => c.evento.tipo === 'esporte');
  resultado.em_campo = pronto(esporte.length, 5, esporte[4]?.presenca.checkin_em);

  const comentadas = new Map(); // publicação -> primeiro comentário
  for (const c of d.comentarios.filter(x => x.membro_id === membroId).sort((a, b) => a.criado_em.localeCompare(b.criado_em))) {
    if (!comentadas.has(c.publicacao_id)) comentadas.set(c.publicacao_id, c.criado_em);
  }
  resultado.curioso = pronto(comentadas.size, 10, [...comentadas.values()][9]);

  const primeira = [...d.temporadas].sort((a, b) => a.inicio.localeCompare(b.inicio))[0];
  const naPrimeira = primeira ? checkins.filter(c => naTemporada(primeira, c.presenca.checkin_em)) : [];
  resultado.fundador_temporada = pronto(naPrimeira.length, 1, naPrimeira[0]?.presenca.checkin_em);

  return d.conquistas.map(c => ({ ...c, ...resultado[c.id] }));
}

// Cria um lançamento no histórico. Único ponto de escrita de pontos.
function lancar(d, campos) {
  const criado_em = agoraIso();
  const lanc = { id: novoId('lc'), evento_id: null, presenca_id: null, estorno_de: null, referencia: null, amigo_id: null, criado_por: null, criado_em, ocorrido_em: criado_em, ...campos };
  d.lancamentos.push(lanc);
  return lanc;
}

// Estorno: o lançamento original permanece e um lançamento NEGATIVO é registrado.
// O estorno herda o ocorrido_em do original para descontar na temporada correta.
function estornar(d, original, gestor, motivo) {
  const lanc = lancar(d, {
    membro_id: original.membro_id, pontos: -original.pontos, tipo: 'estorno', origem: original.origem,
    evento_id: original.evento_id, presenca_id: original.presenca_id, estorno_de: original.id,
    descricao: 'Estorno: ' + original.descricao + (motivo ? ` (${motivo})` : ''),
    criado_por: gestor.id, ocorrido_em: original.ocorrido_em ?? original.criado_em
  });
  return lanc;
}
const jaEstornado = (d, id) => d.lancamentos.some(l => l.estorno_de === id);

const inicioDaSemana = () => {
  const dt = new Date();
  dt.setHours(0, 0, 0, 0);
  dt.setDate(dt.getDate() - ((dt.getDay() + 6) % 7)); // segunda-feira
  return dt.toISOString();
};

// Lançamento automático (perfil, feedback, comentário). Respeita o teto semanal da regra.
function pontuarAutomatico(d, membroId, tipo, { referencia = null, descricao, evento_id = null }) {
  const regra = d.regras_pontos.find(r => r.tipo === tipo);
  if (!regra || regra.pontos <= 0) return 0;
  if (referencia && d.lancamentos.some(l => l.membro_id === membroId && l.tipo === tipo && l.referencia === referencia && l.pontos > 0 && !jaEstornado(d, l.id))
      && tipo !== 'comentario') return 0;
  let pontos = regra.pontos;
  if (regra.limite_semanal != null) {
    const semana = inicioDaSemana();
    const usados = somar(d.lancamentos.filter(l => l.membro_id === membroId && l.tipo === tipo && l.pontos > 0 && (l.ocorrido_em ?? l.criado_em) >= semana));
    pontos = Math.min(pontos, regra.limite_semanal - usados);
  }
  if (pontos <= 0) return 0;
  lancar(d, { membro_id: membroId, pontos, tipo, origem: 'automatico', referencia, descricao, evento_id });
  return pontos;
}

// ---------- membros ----------
export const getMembros = () => chamar(d => d.membros);
export const getMembro = id => chamar(d => {
  const m = d.membros.find(x => x.id === id);
  if (!m) throw new Error('Membro não encontrado.');
  return m;
});

// Diretório da comunidade: sem e-mail (dado privado), com nível e selos de cada pessoa.
export const getDiretorio = () => chamar(d => {
  membroLogado(d);
  return d.membros.map(m => {
    const { email, ...publico } = m;
    const total = pontosTotais(d, m.id);
    const selos = calcularConquistas(d, m.id).filter(c => c.conquistada);
    return { ...publico, nivel: calcularNivel(d, total).atual.nome, selos: selos.length };
  });
});

export const getPerfil = id => chamar(d => {
  const eu = membroLogado(d);
  const m = d.membros.find(x => x.id === id);
  if (!m) throw new Error('Membro não encontrado.');
  const { email, ...publico } = m;
  const total = pontosTotais(d, id);
  const nivel = calcularNivel(d, total);
  const livros = d.livros_membro.filter(l => l.membro_id === id && l.status === 'lido').map(l => d.livros.find(x => x.id === l.livro_id)?.titulo).filter(Boolean);
  return {
    membro: id === eu.id || ehGestor(eu) ? m : publico,
    nivel: nivel.atual,
    selos: calcularConquistas(d, id).filter(c => c.conquistada),
    eventos_frequentados: checkinsDe(d, id).length,
    livros_lidos: livros,
    pontos_total: ehGestor(m) ? null : total
  };
});

// Edição do próprio perfil. Quando o perfil fica completo pela primeira vez, ganha os pontos (automático).
export const atualizarPerfil = dados => chamar(d => {
  const eu = membroLogado(d);
  const estuda_ou_faz = texto(dados.estuda_ou_faz, { max: 80, rotulo: 'O que você estuda ou faz' });
  const construindo_agora = texto(dados.construindo_agora, { max: 200, rotulo: 'O que você está construindo agora' });
  const interesses = (Array.isArray(dados.interesses) ? dados.interesses : String(dados.interesses ?? '').split(','))
    .map(i => String(i).trim()).filter(Boolean);
  if (interesses.length > 8) throw new Error('Interesses: no máximo 8.');
  if (interesses.some(i => i.length > 30)) throw new Error('Cada interesse pode ter até 30 caracteres.');
  const link_social = urlSegura(dados.link_social, 'Link de Instagram ou LinkedIn');
  Object.assign(eu, { estuda_ou_faz, construindo_agora, interesses: [...new Set(interesses)], link_social });
  let pontos = 0;
  if (!ehGestor(eu) && estuda_ou_faz && construindo_agora && interesses.length && link_social) {
    pontos = pontuarAutomatico(d, eu.id, 'perfil_completo', { referencia: 'perfil', descricao: 'Perfil completo' });
  }
  salvar();
  return { membro: eu, pontos_ganhos: pontos };
});

export const atualizarConta = ({ nome, email }) => chamar(d => {
  const eu = membroLogado(d);
  const novoNome = texto(nome, { max: 60, rotulo: 'Nome', obrigatorio: true });
  const novoEmail = texto(email, { max: 120, rotulo: 'E-mail', obrigatorio: true }).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(novoEmail)) throw new Error('E-mail inválido.');
  if (d.membros.some(m => m.id !== eu.id && m.email.toLowerCase() === novoEmail)) throw new Error('Esse e-mail já está em uso.');
  Object.assign(eu, { nome: novoNome, email: novoEmail });
  salvar();
  return eu;
});

// ============================================================================
// EVENTOS E PRESENÇAS
// ============================================================================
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
    checkins: todas.filter(p => p.checkin_em).length,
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

// Gestor: cria ou edita um evento (com pontos e limite de vagas opcional).
export const salvarEvento = dados => chamar(d => {
  const gestor = exigirGestor(d);
  const titulo = texto(dados.titulo, { max: 100, rotulo: 'Título', obrigatorio: true });
  const descricao = texto(dados.descricao, { max: 600, rotulo: 'Descrição' });
  const local = texto(dados.local, { max: 120, rotulo: 'Local' });
  const tipos = ['debate', 'livros', 'empreendedorismo', 'palestra', 'brainstorming', 'bemestar', 'esporte'];
  if (!tipos.includes(dados.tipo)) throw new Error('Escolha o tipo do evento.');
  const inicio = new Date(dados.inicio), fim = new Date(dados.fim);
  if (Number.isNaN(inicio.getTime()) || Number.isNaN(fim.getTime())) throw new Error('Informe a data e o horário de início e de fim.');
  if (fim <= inicio) throw new Error('O fim precisa ser depois do início.');
  const pontos = inteiro(dados.pontos, { rotulo: 'Pontos de presença', min: 0, max: 1000 });
  const vagas = inteiro(dados.vagas, { rotulo: 'Limite de vagas', min: 1, max: 10000, vazioNulo: true });
  const livro_id = dados.livro_id || null;
  if (livro_id && !d.livros.some(l => l.id === livro_id)) throw new Error('Livro não encontrado.');
  const campos = { titulo, descricao, tipo: dados.tipo, inicio: inicio.toISOString(), fim: fim.toISOString(), local, pontos, vagas, livro_id };
  let ev = dados.id ? d.eventos.find(e => e.id === dados.id) : null;
  if (dados.id && !ev) throw new Error('Evento não encontrado.');
  if (ev) Object.assign(ev, campos);
  else { ev = { id: novoId('ev'), ...campos, criado_por: gestor.id }; d.eventos.push(ev); }
  while (ev.vagas != null && promoverEspera(d, ev)) { /* aumentou o limite: promove a lista de espera */ }
  salvar();
  return descreverEvento(d, ev, gestor.id);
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
    d.presencas.push({ id: novoId('pr'), evento_id: eventoId, membro_id: eu.id, status: lotado ? 'espera' : 'confirmado', checkin_em: null, criado_em: agoraIso() });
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
  if (ev.vagas == null) return false;
  const confirmados = d.presencas.filter(p => p.evento_id === ev.id && p.status === 'confirmado').length;
  if (confirmados >= ev.vagas) return false;
  const proximo = d.presencas.filter(p => p.evento_id === ev.id && p.status === 'espera').sort(porCriacao)[0];
  if (!proximo) return false;
  proximo.status = 'confirmado';
  return true;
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
  if (alvo.papel !== 'membro') throw new Error('Check-in é feito para membros.');
  let p = d.presencas.find(x => x.evento_id === eventoId && x.membro_id === membroId && ativa(x));
  if (p?.checkin_em) throw new Error('Esse check-in já foi feito.');
  const agora = agoraIso();
  if (!p) {
    p = { id: novoId('pr'), evento_id: eventoId, membro_id: membroId, status: 'confirmado', checkin_em: null, criado_em: agora };
    d.presencas.push(p);
  }
  p.status = 'confirmado'; // quem estava na espera e compareceu passa a confirmado
  p.checkin_em = agora;
  lancar(d, { membro_id: membroId, pontos: ev.pontos, tipo: 'presenca', origem: 'evento', evento_id: eventoId, presenca_id: p.id, descricao: 'Presença: ' + ev.titulo, criado_por: gestor.id });
  salvar();
  return p;
});

// Gestor: desfaz o check-in. O lançamento original permanece e um ESTORNO (pontos negativos)
// é registrado, para o histórico ficar completo.
export const desfazerCheckIn = (eventoId, membroId) => chamar(d => {
  const gestor = exigirGestor(d);
  const p = d.presencas.find(x => x.evento_id === eventoId && x.membro_id === membroId && ativa(x));
  if (!p?.checkin_em) throw new Error('Não há check-in para desfazer.');
  const original = [...d.lancamentos].reverse().find(l => l.presenca_id === p.id && l.tipo === 'presenca' && l.pontos > 0 && !jaEstornado(d, l.id));
  if (!original) throw new Error('Lançamento do check-in não encontrado.');
  p.checkin_em = null;
  estornar(d, original, gestor, '');
  salvar();
  return p;
});

// ============================================================================
// PONTOS: regras, lançamentos, extrato, ranking, níveis, temporada
// ============================================================================
export const getRegrasPontos = () => chamar(d => d.regras_pontos);

// Gestor: edita o valor (e o teto semanal, quando existe) de uma regra. Não altera lançamentos antigos.
export const salvarRegraPontos = ({ tipo, pontos, limite_semanal }) => chamar(d => {
  exigirGestor(d);
  const regra = d.regras_pontos.find(r => r.tipo === tipo);
  if (!regra) throw new Error('Regra não encontrada.');
  regra.pontos = inteiro(pontos, { rotulo: `Pontos de "${regra.rotulo}"`, min: 0, max: 1000 });
  if (regra.limite_semanal != null) regra.limite_semanal = inteiro(limite_semanal ?? regra.limite_semanal, { rotulo: 'Limite semanal', min: 1, max: 1000 });
  salvar();
  return d.regras_pontos;
});

export const getNiveis = () => chamar(d => [...d.niveis].sort((a, b) => a.minimo - b.minimo));

// Gestor: ajusta os limites (e textos) dos níveis. O primeiro nível começa em 0 e a ordem é crescente.
export const salvarNiveis = lista => chamar(d => {
  exigirGestor(d);
  if (!Array.isArray(lista) || lista.length !== d.niveis.length) throw new Error('Lista de níveis inválida.');
  const novos = lista.map(n => {
    const atual = d.niveis.find(x => x.id === n.id);
    if (!atual) throw new Error('Nível não encontrado.');
    return { ...atual, nome: texto(n.nome, { max: 30, rotulo: 'Nome do nível', obrigatorio: true }), minimo: inteiro(n.minimo, { rotulo: `Pontos do nível ${atual.nome}`, min: 0, max: 100000 }), beneficio: texto(n.beneficio, { max: 200, rotulo: 'Benefício' }) };
  }).sort((a, b) => a.minimo - b.minimo);
  if (novos[0].minimo !== 0) throw new Error('O primeiro nível precisa começar em 0 pontos.');
  for (let i = 1; i < novos.length; i++) if (novos[i].minimo <= novos[i - 1].minimo) throw new Error('Os pontos de cada nível precisam ser maiores que os do nível anterior.');
  d.niveis = novos;
  salvar();
  return d.niveis;
});

export const getTemporada = () => chamar(d => {
  membroLogado(d);
  const t = temporadaAtual(d);
  const inicio = new Date(t.inicio).getTime(), fim = new Date(t.fim).getTime(), agora = Date.now();
  return {
    ...t,
    premios: d.premios_temporada,
    dias_restantes: Math.max(0, Math.ceil((fim - agora) / DIA)),
    dias_total: Math.round((fim - inicio) / DIA),
    progresso: Math.min(1, Math.max(0, (agora - inicio) / (fim - inicio))),
    encerrada: agora > fim
  };
});

// Lançamento manual por gestor (outras contribuições). Sem "pontos", usa o valor da regra do tipo.
// "Trazer um amigo" exige vincular o amigo, e só conta se ele já fez check-in.
export const lancarPontos = ({ membro_id, tipo, pontos, descricao, amigo_id }) => chamar(d => {
  const gestor = exigirGestor(d);
  const alvo = d.membros.find(m => m.id === membro_id);
  if (!alvo || alvo.papel !== 'membro') throw new Error('Escolha um membro.');
  if (tipo === 'presenca') throw new Error('Pontos de presença são gerados pelo check-in no evento.');
  if (tipo === 'desafio') throw new Error('Pontos de desafio são lançados ao confirmar o desafio.');
  const regra = d.regras_pontos.find(r => r.tipo === tipo);
  const valor = pontos == null || pontos === '' ? regra?.pontos : Number(pontos);
  if (!Number.isInteger(valor) || valor === 0 || Math.abs(valor) > 1000) throw new Error('Informe uma quantidade de pontos válida (inteiro diferente de zero).');
  let referencia = null, amigo = null;
  if (tipo === 'amigo') {
    amigo = d.membros.find(m => m.id === amigo_id);
    if (!amigo || amigo.papel !== 'membro') throw new Error('Escolha o amigo que foi trazido.');
    if (amigo.id === membro_id) throw new Error('O amigo precisa ser outra pessoa.');
    if (!checkinsDe(d, amigo.id).length) throw new Error(`${amigo.nome} ainda não fez check-in em nenhum evento. Os pontos só contam depois disso.`);
    referencia = `amigo:${amigo.id}`;
    if (d.lancamentos.some(l => l.tipo === 'amigo' && l.referencia === referencia && l.pontos > 0 && !jaEstornado(d, l.id))) throw new Error(`Os pontos por trazer ${amigo.nome} já foram lançados.`);
  }
  const lanc = lancar(d, {
    membro_id, pontos: valor, tipo: regra ? tipo : 'outro', origem: 'manual', referencia, amigo_id: amigo?.id ?? null,
    descricao: texto(descricao, { max: 140, rotulo: 'Descrição' }) || (amigo ? `Trouxe um amigo: ${amigo.nome}` : regra?.rotulo || 'Contribuição'),
    criado_por: gestor.id
  });
  salvar();
  return lanc;
});

// Gestor: estorna qualquer lançamento (gera um lançamento negativo; o original continua no histórico).
export const estornarLancamento = (lancamentoId, motivo) => chamar(d => {
  const gestor = exigirGestor(d);
  const original = d.lancamentos.find(l => l.id === lancamentoId);
  if (!original || original.pontos <= 0 || original.estorno_de) throw new Error('Esse lançamento não pode ser estornado.');
  if (jaEstornado(d, original.id)) throw new Error('Esse lançamento já foi estornado.');
  if (original.tipo === 'presenca') throw new Error('Para estornar uma presença, desfaça o check-in no evento.');
  const lanc = estornar(d, original, gestor, texto(motivo, { max: 80, rotulo: 'Motivo' }));
  salvar();
  return lanc;
});

// Histórico de lançamentos (mais recentes primeiro). O membro vê o próprio; o gestor vê qualquer um.
export const getExtrato = membroId => chamar(d => {
  const eu = membroLogado(d);
  const alvo = membroId ?? eu.id;
  if (alvo !== eu.id && !ehGestor(eu)) throw new Error('Você só pode ver o seu próprio extrato.');
  const estornados = new Set(d.lancamentos.filter(l => l.estorno_de).map(l => l.estorno_de));
  return d.lancamentos
    .filter(l => l.membro_id === alvo)
    .sort((a, b) => b.criado_em.localeCompare(a.criado_em))
    .map(l => ({ ...l, estornado: estornados.has(l.id) }));
});

// Ranking: 'temporada' (padrão) soma os lançamentos da temporada atual; 'geral' soma tudo.
// Gestores não entram (eles organizam, não competem). Empates dividem a mesma posição.
export const getRanking = (escopo = 'temporada') => chamar(d => {
  const t = temporadaAtual(d);
  const lista = d.membros
    .filter(m => m.papel === 'membro')
    .map(m => {
      const total = pontosTotais(d, m.id);
      return { membro: m, pontos: escopo === 'geral' ? total : pontosTemporada(d, m.id, t), nivel: calcularNivel(d, total).atual.nome };
    })
    .sort((a, b) => b.pontos - a.pontos || a.membro.nome.localeCompare(b.membro.nome, 'pt-BR'));
  let posicao = 0;
  return lista.map((item, i) => {
    if (i === 0 || item.pontos !== lista[i - 1].pontos) posicao = i + 1;
    return { ...item, posicao };
  });
});

// Tudo da tela de pontos/início em uma chamada: totais, posição, nível, progresso e selos recentes.
export const getResumoPontos = membroId => chamar(d => {
  const eu = membroLogado(d);
  const alvo = membroId ?? eu.id;
  if (alvo !== eu.id && !ehGestor(eu)) throw new Error('Você só pode ver o seu próprio resumo.');
  const t = temporadaAtual(d);
  const total = pontosTotais(d, alvo);
  const ranking = d.membros.filter(m => m.papel === 'membro')
    .map(m => ({ id: m.id, pts: pontosTemporada(d, m.id, t) }))
    .sort((a, b) => b.pts - a.pts);
  const meusPts = pontosTemporada(d, alvo, t);
  const posicao = ranking.some(r => r.id === alvo) ? ranking.filter(r => r.pts > meusPts).length + 1 : null;
  const nivel = calcularNivel(d, total);
  const conquistas = calcularConquistas(d, alvo);
  const niveis = [...d.niveis].sort((a, b) => a.minimo - b.minimo).map((n, i) => ({ ...n, desbloqueado: i <= nivel.indice, atual: i === nivel.indice }));
  return {
    total, temporada: meusPts, posicao_temporada: posicao, membros_no_ranking: ranking.length,
    nivel: nivel.atual, proximo_nivel: nivel.proximo, progresso: nivel.progresso, faltam: nivel.faltam,
    proximo_beneficio: nivel.proximo?.beneficio ?? null,
    niveis,
    selos_recentes: conquistas.filter(c => c.conquistada).sort((a, b) => (b.quando ?? '').localeCompare(a.quando ?? '')).slice(0, 3),
    selos_conquistados: conquistas.filter(c => c.conquistada).length,
    selos_total: conquistas.length
  };
});

export const getConquistas = membroId => chamar(d => {
  const eu = membroLogado(d);
  const alvo = membroId ?? eu.id;
  return calcularConquistas(d, alvo);
});

// ============================================================================
// DESAFIOS DO MÊS
// ============================================================================
function descreverDesafio(d, desafio, meuId) {
  const todos = d.progresso_desafios.filter(p => p.desafio_id === desafio.id);
  const meu = todos.find(p => p.membro_id === meuId) ?? null;
  return {
    ...desafio,
    meu_progresso: meu && { criterios_feitos: meu.criterios_feitos, status: meu.status },
    contagem: { em_andamento: todos.filter(p => p.status === 'em_andamento').length, aguardando: todos.filter(p => p.status === 'aguardando').length, confirmado: todos.filter(p => p.status === 'confirmado').length }
  };
}

export const getDesafios = () => chamar(d => {
  const eu = membroLogado(d);
  return [...d.desafios].sort((a, b) => b.mes.localeCompare(a.mes)).map(x => descreverDesafio(d, x, eu.id));
});

export const getDesafioAtual = () => chamar(d => {
  const eu = membroLogado(d);
  const atual = [...d.desafios].filter(x => x.status === 'ativo').sort((a, b) => b.mes.localeCompare(a.mes))[0];
  return atual ? descreverDesafio(d, atual, eu.id) : null;
});

// Membro: marca ou desmarca um critério. Ao cumprir todos, fica aguardando a confirmação do gestor.
export const marcarCriterio = (desafioId, indice, feito) => chamar(d => {
  const eu = membroLogado(d);
  const desafio = d.desafios.find(x => x.id === desafioId);
  if (!desafio) throw new Error('Desafio não encontrado.');
  if (desafio.status !== 'ativo') throw new Error('Este desafio já foi encerrado.');
  if (!Number.isInteger(indice) || indice < 0 || indice >= desafio.criterios.length) throw new Error('Critério inválido.');
  let p = d.progresso_desafios.find(x => x.desafio_id === desafioId && x.membro_id === eu.id);
  if (!p) { p = { id: novoId('pd'), desafio_id: desafioId, membro_id: eu.id, criterios_feitos: [], status: 'em_andamento' }; d.progresso_desafios.push(p); }
  if (p.status === 'confirmado') throw new Error('Seu desafio já foi confirmado.');
  const set = new Set(p.criterios_feitos);
  if (feito) set.add(indice); else set.delete(indice);
  p.criterios_feitos = [...set].sort((a, b) => a - b);
  p.status = p.criterios_feitos.length === desafio.criterios.length ? 'aguardando' : 'em_andamento';
  salvar();
  return descreverDesafio(d, desafio, eu.id);
});

// Gestor: quem participa de um desafio e em que ponto está.
export const getProgressoDesafio = desafioId => chamar(d => {
  exigirGestor(d);
  return d.progresso_desafios.filter(p => p.desafio_id === desafioId)
    .map(p => ({ ...p, membro: d.membros.find(m => m.id === p.membro_id) }));
});

// Gestor: cria ou edita um desafio. Um desafio por mês.
export const salvarDesafio = dados => chamar(d => {
  const gestor = exigirGestor(d);
  const titulo = texto(dados.titulo, { max: 100, rotulo: 'Título', obrigatorio: true });
  const descricao = texto(dados.descricao, { max: 400, rotulo: 'Descrição' });
  const criterios = (Array.isArray(dados.criterios) ? dados.criterios : String(dados.criterios ?? '').split('\n')).map(c => String(c).trim()).filter(Boolean);
  if (!criterios.length) throw new Error('Informe pelo menos um critério.');
  if (criterios.length > 8 || criterios.some(c => c.length > 140)) throw new Error('Use até 8 critérios de até 140 caracteres.');
  const pontos = inteiro(dados.pontos, { rotulo: 'Pontos do desafio', min: 1, max: 1000 });
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(dados.mes ?? '')) throw new Error('Escolha o mês do desafio.');
  if (d.desafios.some(x => x.mes === dados.mes && x.id !== dados.id)) throw new Error('Já existe um desafio para esse mês (é um desafio por mês).');
  let alvo = dados.id ? d.desafios.find(x => x.id === dados.id) : null;
  if (dados.id && !alvo) throw new Error('Desafio não encontrado.');
  if (alvo) {
    if (alvo.criterios.length !== criterios.length && d.progresso_desafios.some(p => p.desafio_id === alvo.id)) throw new Error('Há participantes neste desafio: não é possível mudar a quantidade de critérios.');
    Object.assign(alvo, { titulo, descricao, criterios, pontos, mes: dados.mes });
  } else {
    alvo = { id: novoId('dc'), titulo, descricao, criterios, pontos, mes: dados.mes, status: 'ativo', criado_por: gestor.id };
    d.desafios.push(alvo);
  }
  salvar();
  return descreverDesafio(d, alvo, gestor.id);
});

export const encerrarDesafio = desafioId => chamar(d => {
  exigirGestor(d);
  const desafio = d.desafios.find(x => x.id === desafioId);
  if (!desafio) throw new Error('Desafio não encontrado.');
  desafio.status = 'encerrado';
  salvar();
});

// Gestor: confirma que o membro cumpriu os critérios e lança os pontos do desafio.
export const confirmarDesafio = (desafioId, membroId) => chamar(d => {
  const gestor = exigirGestor(d);
  const desafio = d.desafios.find(x => x.id === desafioId);
  const p = d.progresso_desafios.find(x => x.desafio_id === desafioId && x.membro_id === membroId);
  if (!desafio || !p) throw new Error('Participação não encontrada.');
  if (p.status === 'confirmado') throw new Error('Esse desafio já foi confirmado.');
  if (p.criterios_feitos.length !== desafio.criterios.length) throw new Error('O membro ainda não marcou todos os critérios.');
  p.status = 'confirmado';
  lancar(d, { membro_id: membroId, pontos: desafio.pontos, tipo: 'desafio', origem: 'manual', referencia: `desafio:${desafioId}`, descricao: 'Desafio concluído: ' + desafio.titulo.replace(/^Desafio:\s*/i, ''), criado_por: gestor.id });
  salvar();
});

// ============================================================================
// CULTURA: livros, livro do mês, indicações
// ============================================================================
const CORES_LIVRO = ['#0a4a54', '#1d3a5f', '#3b2f5c', '#5a3b12', '#124a3a', '#5b2a3b'];

function descreverLivro(d, livro, meuId) {
  const meu = d.livros_membro.find(l => l.livro_id === livro.id && l.membro_id === meuId) ?? null;
  return { ...livro, meu_status: meu?.status ?? null, minha_conclusao: meu?.conclusao ?? null, leitores: d.livros_membro.filter(l => l.livro_id === livro.id && l.status === 'lido').length };
}

export const getLivros = () => chamar(d => {
  const eu = membroLogado(d);
  return d.livros.map(l => descreverLivro(d, l, eu.id));
});

export const getLivroDoMes = () => chamar(d => {
  const eu = membroLogado(d);
  const livro = d.livros.find(l => l.livro_do_mes);
  if (!livro) return null;
  const eventos = d.eventos.filter(e => e.livro_id === livro.id).map(e => descreverEvento(d, e, eu.id)).sort((a, b) => a.inicio.localeCompare(b.inicio));
  return { ...descreverLivro(d, livro, eu.id), eventos };
});

// Meus livros: lendo, para ler e lidos.
export const getMeusLivros = () => chamar(d => {
  const eu = membroLogado(d);
  return d.livros_membro.filter(l => l.membro_id === eu.id).sort((a, b) => b.atualizado_em.localeCompare(a.atualizado_em))
    .map(l => ({ ...l, livro: d.livros.find(x => x.id === l.livro_id) }));
});

// Membro: marca um livro como "quero ler", "lendo" ou "lido" (ou remove da lista com null).
// Concluir um livro que foi/é "livro do mês" fica pendente até um gestor confirmar (e então gera os pontos).
export const marcarLivro = (livroId, status) => chamar(d => {
  const eu = membroLogado(d);
  const livro = d.livros.find(l => l.id === livroId);
  if (!livro) throw new Error('Livro não encontrado.');
  if (status !== null && !['quero_ler', 'lendo', 'lido'].includes(status)) throw new Error('Situação inválida.');
  let item = d.livros_membro.find(l => l.livro_id === livroId && l.membro_id === eu.id);
  if (item?.conclusao === 'confirmada' && status !== 'lido') throw new Error('A conclusão deste livro já foi confirmada por um gestor.');
  if (status === null) {
    if (item) d.livros_membro = d.livros_membro.filter(l => l !== item);
  } else {
    if (!item) { item = { id: novoId('lm'), membro_id: eu.id, livro_id: livroId, status, conclusao: null, atualizado_em: agoraIso() }; d.livros_membro.push(item); }
    item.status = status;
    item.atualizado_em = agoraIso();
    if (status === 'lido' && livro.mes && !item.conclusao) item.conclusao = 'pendente';
    if (status !== 'lido' && item.conclusao === 'pendente') item.conclusao = null;
  }
  salvar();
  return descreverLivro(d, livro, eu.id);
});

export const getIndicacoes = () => chamar(d => {
  const eu = membroLogado(d);
  const visiveis = d.indicacoes.filter(i => i.status === 'aprovada' || ehGestor(eu) || i.membro_id === eu.id);
  return visiveis.sort((a, b) => b.criado_em.localeCompare(a.criado_em)).map(i => ({ ...i, membro: d.membros.find(m => m.id === i.membro_id) }));
});

// Membro: indica um livro. Fica pendente até um gestor aprovar (só então ganha pontos).
export const indicarLivro = ({ titulo, autor, motivo }) => chamar(d => {
  const eu = membroLogado(d);
  const t = texto(titulo, { max: 100, rotulo: 'Título', obrigatorio: true });
  const indicacao = { id: novoId('in'), tipo: 'livro', titulo: t, autor: texto(autor, { max: 80, rotulo: 'Autor' }), motivo: texto(motivo, { max: 240, rotulo: 'Por que indica' }), membro_id: eu.id, livro_id: null, status: 'pendente', criado_em: agoraIso(), decidido_por: null, decidido_em: null };
  d.indicacoes.push(indicacao);
  salvar();
  return indicacao;
});

// Gestor: aprova ou recusa uma indicação de livro. Aprovada = entra na biblioteca e gera os pontos.
export const decidirIndicacao = (indicacaoId, aprovar) => chamar(d => {
  const gestor = exigirGestor(d);
  const ind = d.indicacoes.find(i => i.id === indicacaoId);
  if (!ind) throw new Error('Indicação não encontrada.');
  if (ind.status !== 'pendente') throw new Error('Essa indicação já foi decidida.');
  ind.status = aprovar ? 'aprovada' : 'recusada';
  ind.decidido_por = gestor.id;
  ind.decidido_em = agoraIso();
  if (aprovar && ind.tipo === 'livro') {
    const existente = d.livros.find(l => l.titulo.toLowerCase() === ind.titulo.toLowerCase());
    const livro = existente ?? { id: novoId('lv'), titulo: ind.titulo, autor: ind.autor, cor: CORES_LIVRO[d.livros.length % CORES_LIVRO.length], sinopse: ind.motivo, livro_do_mes: false, mes: null };
    if (!existente) d.livros.push(livro);
    ind.livro_id = livro.id;
    pontuarIndicacao(d, ind, gestor);
  }
  salvar();
  return ind;
});
function pontuarIndicacao(d, ind, gestor) {
  const regra = d.regras_pontos.find(r => r.tipo === 'indicar_livro');
  if (!regra || regra.pontos <= 0) return;
  lancar(d, { membro_id: ind.membro_id, pontos: regra.pontos, tipo: 'indicar_livro', origem: 'manual', referencia: `indicacao:${ind.id}`, descricao: `Indicação aprovada: ${ind.titulo}`, criado_por: gestor.id });
}

// Gestor: adiciona uma indicação de filme ou documentário (já nasce aprovada, sem pontos).
export const salvarIndicacaoMidia = ({ tipo, titulo, autor, motivo }) => chamar(d => {
  const gestor = exigirGestor(d);
  if (!['filme', 'documentario'].includes(tipo)) throw new Error('Escolha filme ou documentário.');
  const ind = { id: novoId('in'), tipo, titulo: texto(titulo, { max: 100, rotulo: 'Título', obrigatorio: true }), autor: texto(autor, { max: 80, rotulo: 'Direção' }), motivo: texto(motivo, { max: 240, rotulo: 'Por que assistir' }), membro_id: gestor.id, livro_id: null, status: 'aprovada', criado_em: agoraIso(), decidido_por: gestor.id, decidido_em: agoraIso() };
  d.indicacoes.push(ind);
  salvar();
  return ind;
});

export const removerIndicacao = indicacaoId => chamar(d => {
  exigirGestor(d);
  const ind = d.indicacoes.find(i => i.id === indicacaoId);
  if (!ind) throw new Error('Indicação não encontrada.');
  if (ind.tipo === 'livro') throw new Error('Indicações de livro ficam no histórico e não podem ser removidas.');
  d.indicacoes = d.indicacoes.filter(i => i !== ind);
  salvar();
});

// Gestor: define o livro do mês (um livro da biblioteca, ou um livro novo).
export const definirLivroDoMes = ({ livro_id, titulo, autor, sinopse }) => chamar(d => {
  exigirGestor(d);
  let livro;
  if (livro_id) {
    livro = d.livros.find(l => l.id === livro_id);
    if (!livro) throw new Error('Livro não encontrado.');
  } else {
    livro = { id: novoId('lv'), titulo: texto(titulo, { max: 100, rotulo: 'Título', obrigatorio: true }), autor: texto(autor, { max: 80, rotulo: 'Autor' }), cor: CORES_LIVRO[d.livros.length % CORES_LIVRO.length], sinopse: texto(sinopse, { max: 300, rotulo: 'Sinopse' }), livro_do_mes: false, mes: null };
    d.livros.push(livro);
  }
  d.livros.forEach(l => { l.livro_do_mes = false; });
  const hoje = new Date();
  livro.livro_do_mes = true;
  livro.mes = `${hoje.getFullYear()}-${String(hoje.getMonth() + 1).padStart(2, '0')}`;
  salvar();
  return livro;
});

export const getConclusoesPendentes = () => chamar(d => {
  exigirGestor(d);
  return d.livros_membro.filter(l => l.conclusao === 'pendente')
    .map(l => ({ ...l, membro: d.membros.find(m => m.id === l.membro_id), livro: d.livros.find(x => x.id === l.livro_id) }));
});

// Gestor: confirma que o membro concluiu o livro do mês e lança os pontos (uma vez por livro).
export const confirmarConclusaoLivro = livroMembroId => chamar(d => {
  const gestor = exigirGestor(d);
  const item = d.livros_membro.find(l => l.id === livroMembroId);
  if (!item || item.conclusao !== 'pendente') throw new Error('Conclusão não encontrada ou já decidida.');
  const livro = d.livros.find(l => l.id === item.livro_id);
  const regra = d.regras_pontos.find(r => r.tipo === 'livro_do_mes');
  item.conclusao = 'confirmada';
  if (regra?.pontos > 0) lancar(d, { membro_id: item.membro_id, pontos: regra.pontos, tipo: 'livro_do_mes', origem: 'manual', referencia: `livro:${item.livro_id}`, descricao: `Concluiu o livro do mês: ${livro.titulo}`, criado_por: gestor.id });
  salvar();
});

// ============================================================================
// CAMPO DO CONHECIMENTO
// ============================================================================
function descreverPost(d, p, meuId) {
  return {
    ...p,
    autor: d.membros.find(m => m.id === p.autor_id),
    curtidas: d.curtidas.filter(c => c.publicacao_id === p.id).length,
    curti: d.curtidas.some(c => c.publicacao_id === p.id && c.membro_id === meuId),
    comentarios: d.comentarios.filter(c => c.publicacao_id === p.id).length
  };
}

export const getPublicacoes = () => chamar(d => {
  const eu = membroLogado(d);
  return [...d.publicacoes].sort((a, b) => b.criado_em.localeCompare(a.criado_em)).map(p => descreverPost(d, p, eu.id));
});

export const getComentarios = publicacaoId => chamar(d => {
  membroLogado(d);
  return d.comentarios.filter(c => c.publicacao_id === publicacaoId).sort(porCriacao).map(c => ({ ...c, membro: d.membros.find(m => m.id === c.membro_id) }));
});

// Curtir/descurtir (alterna). Qualquer membro ou gestor pode curtir.
export const curtirPost = publicacaoId => chamar(d => {
  const eu = membroLogado(d);
  if (!d.publicacoes.some(p => p.id === publicacaoId)) throw new Error('Publicação não encontrada.');
  const existente = d.curtidas.find(c => c.publicacao_id === publicacaoId && c.membro_id === eu.id);
  if (existente) d.curtidas = d.curtidas.filter(c => c !== existente);
  else d.curtidas.push({ id: novoId('cu'), publicacao_id: publicacaoId, membro_id: eu.id, criado_em: agoraIso() });
  salvar();
  return { curti: !existente, curtidas: d.curtidas.filter(c => c.publicacao_id === publicacaoId).length };
});

// Comentar. Membros ganham pontos (automático, com teto semanal); gestores não pontuam.
export const comentarPost = (publicacaoId, textoComentario) => chamar(d => {
  const eu = membroLogado(d);
  if (!d.publicacoes.some(p => p.id === publicacaoId)) throw new Error('Publicação não encontrada.');
  const t = texto(textoComentario, { max: 500, rotulo: 'Comentário', obrigatorio: true });
  const comentario = { id: novoId('co'), publicacao_id: publicacaoId, membro_id: eu.id, texto: t, criado_em: agoraIso() };
  d.comentarios.push(comentario);
  const pontos = ehGestor(eu) ? 0 : pontuarAutomatico(d, eu.id, 'comentario', { referencia: `comentario:${publicacaoId}`, descricao: 'Comentário no Campo do Conhecimento' });
  salvar();
  return { comentario: { ...comentario, membro: eu }, pontos_ganhos: pontos };
});

// Gestor: publica (membros não publicam nesta fase).
export const publicarPost = ({ tipo, titulo, resumo, url }) => chamar(d => {
  const gestor = exigirGestor(d);
  if (!['video', 'artigo', 'noticia'].includes(tipo)) throw new Error('Escolha o tipo da publicação.');
  const post = { id: novoId('pb'), tipo, titulo: texto(titulo, { max: 120, rotulo: 'Título', obrigatorio: true }), resumo: texto(resumo, { max: 500, rotulo: 'Resumo', obrigatorio: true }), url: urlSegura(url, 'Link'), autor_id: gestor.id, criado_em: agoraIso() };
  d.publicacoes.push(post);
  salvar();
  return descreverPost(d, post, gestor.id);
});

export const excluirPost = publicacaoId => chamar(d => {
  exigirGestor(d);
  if (!d.publicacoes.some(p => p.id === publicacaoId)) throw new Error('Publicação não encontrada.');
  d.publicacoes = d.publicacoes.filter(p => p.id !== publicacaoId);
  d.curtidas = d.curtidas.filter(c => c.publicacao_id !== publicacaoId);
  d.comentarios = d.comentarios.filter(c => c.publicacao_id !== publicacaoId);
  salvar();
});

// ============================================================================
// FEEDBACK
// ============================================================================

// Eventos em que a pessoa fez check-in, com o estado do feedback: 'pendente' ou 'avaliado'.
export const getFeedbacksDosEventos = () => chamar(d => {
  const eu = membroLogado(d);
  return checkinsDe(d, eu.id).reverse().map(({ evento }) => {
    const feedback = d.feedbacks.find(f => f.evento_id === evento.id && f.membro_id === eu.id) ?? null;
    return { evento, estado: feedback ? 'avaliado' : 'pendente', feedback };
  });
});

// Só depois do check-in; uma avaliação por evento (1 a 5 + comentário opcional). Dá pontos (automático).
export const enviarFeedback = ({ evento_id, nota, comentario }) => chamar(d => {
  const eu = membroLogado(d);
  const ev = d.eventos.find(e => e.id === evento_id);
  if (!ev) throw new Error('Evento não encontrado.');
  if (!d.presencas.some(p => p.evento_id === evento_id && p.membro_id === eu.id && p.checkin_em)) throw new Error('O feedback fica disponível depois do seu check-in no evento.');
  if (d.feedbacks.some(f => f.evento_id === evento_id && f.membro_id === eu.id)) throw new Error('Você já avaliou este evento.');
  const n = inteiro(nota, { rotulo: 'Nota', min: 1, max: 5 });
  const feedback = { id: novoId('fb'), evento_id, membro_id: eu.id, nota: n, comentario: texto(comentario, { max: 500, rotulo: 'Comentário' }), criado_em: agoraIso() };
  d.feedbacks.push(feedback);
  const pontos = ehGestor(eu) ? 0 : pontuarAutomatico(d, eu.id, 'feedback_evento', { referencia: `feedback:${evento_id}`, descricao: 'Feedback: ' + ev.titulo, evento_id });
  salvar();
  return { feedback, pontos_ganhos: pontos };
});

export const getFeedbacksGerais = () => chamar(d => {
  const eu = membroLogado(d);
  return d.feedbacks_gerais.filter(f => f.membro_id === eu.id).sort((a, b) => b.criado_em.localeCompare(a.criado_em));
});

export const enviarFeedbackGeral = textoFeedback => chamar(d => {
  const eu = membroLogado(d);
  const f = { id: novoId('fg'), membro_id: eu.id, texto: texto(textoFeedback, { max: 1000, rotulo: 'Feedback', obrigatorio: true }), criado_em: agoraIso() };
  d.feedbacks_gerais.push(f);
  salvar();
  return f;
});

// Gestor: tudo o que a comunidade escreveu (por evento e geral).
export const getTodosFeedbacks = () => chamar(d => {
  exigirGestor(d);
  return {
    eventos: [...d.feedbacks].sort((a, b) => b.criado_em.localeCompare(a.criado_em)).map(f => ({ ...f, membro: d.membros.find(m => m.id === f.membro_id), evento: d.eventos.find(e => e.id === f.evento_id) })),
    gerais: [...d.feedbacks_gerais].sort((a, b) => b.criado_em.localeCompare(a.criado_em)).map(f => ({ ...f, membro: d.membros.find(m => m.id === f.membro_id) }))
  };
});

// ============================================================================
// PAINEL DE GESTÃO: indicadores
// ============================================================================
export const getIndicadores = () => chamar(d => {
  exigirGestor(d);
  const membros = d.membros.filter(m => m.papel === 'membro');
  const checkinsPorMembro = new Map(membros.map(m => [m.id, checkinsDe(d, m.id).length]));
  const comPresenca = [...checkinsPorMembro.values()].filter(n => n >= 1).length;
  const comDuas = [...checkinsPorMembro.values()].filter(n => n >= 2).length;
  const novos = membros.filter(m => Date.now() - new Date(m.criado_em).getTime() <= 30 * DIA);
  const notas = d.feedbacks.map(f => f.nota);
  return {
    presenca_por_evento: d.eventos.filter(e => new Date(e.inicio).getTime() <= Date.now())
      .sort((a, b) => b.inicio.localeCompare(a.inicio))
      .map(e => ({ evento: e, confirmados: d.presencas.filter(p => p.evento_id === e.id && ativa(p) && p.status === 'confirmado').length, checkins: d.presencas.filter(p => p.evento_id === e.id && p.checkin_em).length })),
    // Taxa de retorno: entre os membros que já foram a pelo menos 1 evento, quantos foram a 2 ou mais.
    taxa_retorno: { com_dois_ou_mais: comDuas, com_algum_evento: comPresenca, percentual: comPresenca ? Math.round((comDuas / comPresenca) * 100) : 0 },
    novos_membros: { quantidade: novos.length, janela_dias: 30, lista: novos },
    media_feedback: { media: notas.length ? Math.round((notas.reduce((s, n) => s + n, 0) / notas.length) * 10) / 10 : null, total: notas.length },
    pendencias: {
      indicacoes: d.indicacoes.filter(i => i.status === 'pendente').length,
      conclusoes_livro: d.livros_membro.filter(l => l.conclusao === 'pendente').length,
      desafios: d.progresso_desafios.filter(p => p.status === 'aguardando').length
    }
  };
});
