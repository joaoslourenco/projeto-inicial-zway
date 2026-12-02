// Dados simulados da área de participantes (PROTÓTIPO, sem backend).
// Este é o ÚNICO módulo que contém dados de exemplo. As telas nunca o importam:
// elas falam só com services/api.js. Cada entidade abaixo vira uma tabela no backend real,
// e os campos *_id já usam o nome da futura chave estrangeira.
//
// As datas são geradas em relação ao dia em que os dados são criados, para que a demonstração
// sempre tenha eventos passados e futuros e uma temporada em andamento.
// Para recomeçar: "Restaurar demonstração" na tela de login.
//
// Regras que o backend real deve manter:
// - lancamentos é o histórico (só cresce): corrigir um erro = novo lançamento (estorno), nunca editar/apagar.
// - pontos totais = soma de todos os lançamentos (define o nível); pontos da temporada = soma dos
//   lançamentos com ocorrido_em dentro da temporada (define o ranking). O estorno herda o ocorrido_em
//   do lançamento original, para descontar na temporada certa.
// - conquistas NÃO são gravadas: são calculadas a partir de presenças, lançamentos e comentários.

export const VERSAO_DADOS = 2;

export function criarDadosIniciais() {
  const hoje = new Date();
  hoje.setHours(0, 0, 0, 0);
  // Data relativa a hoje: dias de diferença + hora do dia (ISO 8601).
  const dt = (dias, hora = 0, min = 0) => {
    const d = new Date(hoje);
    d.setDate(d.getDate() + dias);
    d.setHours(hora, min, 0, 0);
    return d.toISOString();
  };
  const mesDe = dias => { const d = new Date(hoje); d.setDate(d.getDate() + dias); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`; };

  let n = 0;
  const seq = () => String(++n).padStart(3, '0');

  // ---------- membros (os três gestores são os fundadores) ----------
  const base = { foto: null };
  const membros = [
    { ...base, id: 'm_pedro',   nome: 'Pedro',   email: 'pedro@zway.demo',   papel: 'gestor', estuda_ou_faz: 'Fundador da ZWAY', construindo_agora: 'A comunidade ZWAY e seus próximos encontros.', interesses: ['Comunidade', 'Empreendedorismo', 'Corrida'], link_social: null, criado_em: dt(-120) },
    { ...base, id: 'm_joao',    nome: 'João',    email: 'joao@zway.demo',    papel: 'gestor', estuda_ou_faz: 'Fundador da ZWAY', construindo_agora: 'Parcerias e conteúdos para a comunidade.', interesses: ['Debates', 'Livros', 'Negócios'], link_social: null, criado_em: dt(-120) },
    { ...base, id: 'm_cenoura', nome: 'Cenoura', email: 'cenoura@zway.demo', papel: 'gestor', estuda_ou_faz: 'Fundador da ZWAY', construindo_agora: 'Experiências e eventos que aproximam as pessoas.', interesses: ['Eventos', 'Esporte', 'Cultura'], link_social: null, criado_em: dt(-120) },
    { ...base, id: 'm_marina',  nome: 'Marina Alves',    email: 'marina@zway.demo',  papel: 'membro', estuda_ou_faz: 'Design na UFMG', construindo_agora: 'Um portfólio de design de produto.', interesses: ['Design', 'Livros', 'Corrida'], link_social: 'https://www.instagram.com/', criado_em: dt(-80) },
    { ...base, id: 'm_lucas',   nome: 'Lucas Ferreira',  email: 'lucas@zway.demo',   papel: 'membro', estuda_ou_faz: 'Engenharia de Computação', construindo_agora: 'Um app para organizar estudos em grupo.', interesses: ['Tecnologia', 'Startups', 'Debates'], link_social: 'https://www.linkedin.com/', criado_em: dt(-78) },
    { ...base, id: 'm_ana',     nome: 'Ana Beatriz',     email: 'ana@zway.demo',     papel: 'membro', estuda_ou_faz: 'Administração na PUC Minas', construindo_agora: 'Uma marca de cosméticos naturais.', interesses: ['Empreendedorismo', 'Marketing', 'Bem-estar'], link_social: 'https://www.instagram.com/', criado_em: dt(-70) },
    { ...base, id: 'm_gabriel', nome: 'Gabriel Souza',   email: 'gabriel@zway.demo', papel: 'membro', estuda_ou_faz: 'Direito', construindo_agora: 'Um clube de debates na faculdade.', interesses: ['Política', 'Filosofia', 'Futebol'], link_social: null, criado_em: dt(-65) },
    { ...base, id: 'm_rafaela', nome: 'Rafaela Costa',   email: 'rafaela@zway.demo', papel: 'membro', estuda_ou_faz: 'Psicologia', construindo_agora: 'Um grupo de estudos sobre hábitos e comportamento.', interesses: ['Psicologia', 'Leitura', 'Yoga'], link_social: 'https://www.linkedin.com/', criado_em: dt(-60) },
    { ...base, id: 'm_thiago',  nome: 'Thiago Martins',  email: 'thiago@zway.demo',  papel: 'membro', estuda_ou_faz: 'Analista financeiro', construindo_agora: 'Aprendendo a investir e ensinando amigos.', interesses: ['Finanças', 'Corrida', 'Livros'], link_social: null, criado_em: dt(-50) },
    { ...base, id: 'm_julia',   nome: 'Júlia Mendes',    email: 'julia@zway.demo',   papel: 'membro', estuda_ou_faz: 'Comunicação Social', construindo_agora: 'Um podcast sobre jovens e carreira.', interesses: ['Podcasts', 'Cinema', 'Networking'], link_social: 'https://www.instagram.com/', criado_em: dt(-32) },
    { ...base, id: 'm_bruno',   nome: 'Bruno Carvalho',  email: 'bruno@zway.demo',   papel: 'membro', estuda_ou_faz: 'Engenharia Civil', construindo_agora: '', interesses: ['Esporte', 'Música'], link_social: null, criado_em: dt(-6) },
    { ...base, id: 'm_camila',  nome: 'Camila Rocha',    email: 'camila@zway.demo',  papel: 'membro', estuda_ou_faz: '', construindo_agora: '', interesses: [], link_social: null, criado_em: dt(-2) }
  ];

  // ---------- temporadas (trimestrais) ----------
  // Na versão real a Temporada 1 vai de janeiro a março de 2027. Aqui ela é simulada em torno de hoje.
  const temporadas = [
    { id: 't1', nome: 'Temporada 1', inicio: dt(-40), fim: dt(50, 23, 59) }
  ];
  const premios_temporada = [
    { posicoes: '1º lugar', premio: 'Peça da coleção ZWAY + destaque no Instagram' },
    { posicoes: '2º e 3º lugar', premio: 'Desconto na coleção + destaque no Instagram' },
    { posicoes: 'Top 10', premio: 'Selo "Top 10 da temporada" no perfil' }
  ];

  // ---------- níveis (por pontos totais; os limites são editáveis no painel de gestão) ----------
  const niveis = [
    { id: 'n0', nome: 'Novo',          minimo: 0,   beneficio: 'Acesso à plataforma e aos eventos abertos.' },
    { id: 'n1', nome: 'Em movimento',  minimo: 50,  beneficio: 'Selo no perfil e voto no próximo livro do mês.' },
    { id: 'n2', nome: 'Ritmo',         minimo: 150, beneficio: 'Inscrição antecipada em eventos com vagas limitadas.' },
    { id: 'n3', nome: 'Constância',    minimo: 300, beneficio: 'Sugerir e votar em temas de debate, e desconto na coleção.' },
    { id: 'n4', nome: 'Referência',    minimo: 600, beneficio: 'Convite para o núcleo ativo e para encontros exclusivos com os fundadores.' }
  ];

  // ---------- regras de pontuação (editáveis no painel) ----------
  // automatica: o sistema lança sozinho. limite_semanal: teto de pontos por semana (null = sem teto).
  const regras_pontos = [
    { tipo: 'presenca',        rotulo: 'Presença em evento',        pontos: 20, automatica: false, limite_semanal: null, como: 'Check-in feito por um gestor no evento. Cada evento define os próprios pontos; este é o valor sugerido.' },
    { tipo: 'amigo',           rotulo: 'Trazer um amigo',           pontos: 30, automatica: false, limite_semanal: null, como: 'Só conta quando o amigo faz check-in em um evento. Lançado por um gestor.' },
    { tipo: 'debate',          rotulo: 'Conduzir um debate',        pontos: 50, automatica: false, limite_semanal: null, como: 'Lançado por um gestor para quem prepara e conduz o debate.' },
    { tipo: 'livro_do_mes',    rotulo: 'Concluir o livro do mês',   pontos: 40, automatica: false, limite_semanal: null, como: 'Você marca o livro como lido e um gestor confirma.' },
    { tipo: 'indicar_livro',   rotulo: 'Indicar um livro',          pontos: 10, automatica: false, limite_semanal: null, como: 'Só quando a indicação é aprovada por um gestor.' },
    { tipo: 'perfil_completo', rotulo: 'Completar o perfil',        pontos: 15, automatica: true,  limite_semanal: null, como: 'Automático, uma vez só: preencha o que você faz, o que está construindo, interesses e um link.' },
    { tipo: 'feedback_evento', rotulo: 'Dar feedback de um evento', pontos: 5,  automatica: true,  limite_semanal: null, como: 'Automático, uma vez por evento em que você fez check-in.' },
    { tipo: 'comentario',      rotulo: 'Comentar no Conhecimento',  pontos: 2,  automatica: true,  limite_semanal: 10,   como: 'Automático, até 10 pontos por semana.' },
    { tipo: 'desafio',         rotulo: 'Desafio do mês',            pontos: 0,  automatica: false, limite_semanal: null, como: 'O valor é definido em cada desafio. Um gestor confirma quando você completa.' }
  ];

  // ---------- conquistas (selos): só a descrição. O cálculo fica no services/api.js ----------
  const conquistas = [
    { id: 'primeiro_passo', nome: 'Primeiro passo', regra: 'Fazer o primeiro check-in em um evento.' },
    { id: 'ponte',          nome: 'Ponte',          regra: 'Trazer 3 amigos que fizeram check-in.' },
    { id: 'leitor',         nome: 'Leitor',         regra: 'Concluir um livro do mês.' },
    { id: 'voz',            nome: 'Voz',            regra: 'Conduzir um debate.' },
    { id: 'constante',      nome: 'Constante',      regra: 'Ir a eventos em 3 meses seguidos.' },
    { id: 'em_campo',       nome: 'Em campo',       regra: 'Ir a 5 eventos do tipo esporte.' },
    { id: 'curioso',        nome: 'Curioso',        regra: 'Comentar em 10 publicações do Campo do Conhecimento.' },
    { id: 'fundador_temporada', nome: 'Fundador da temporada', regra: 'Participar da primeira temporada.' }
  ];

  // ---------- livros ----------
  const livros = [
    { id: 'lv_etica',     titulo: 'Ética a Nicômaco',    autor: 'Aristóteles',    cor: '#0a4a54', sinopse: 'A virtude se desenvolve pela prática: são as escolhas de cada dia que formam quem nos tornamos.', livro_do_mes: true,  mes: mesDe(0) },
    { id: 'lv_habitos',   titulo: 'Hábitos Atômicos',    autor: 'James Clear',    cor: '#1d3a5f', sinopse: 'Pequenas mudanças, grandes resultados: como construir bons hábitos e abandonar os ruins.', livro_do_mes: false, mes: mesDe(-31) },
    { id: 'lv_mindset',   titulo: 'Mindset',             autor: 'Carol S. Dweck', cor: '#3b2f5c', sinopse: 'Como a forma de encarar o aprendizado muda o que conseguimos alcançar.', livro_do_mes: false, mes: null },
    { id: 'lv_babilonia', titulo: 'O Homem Mais Rico da Babilônia', autor: 'George S. Clason', cor: '#5a3b12', sinopse: 'Parábolas atemporais sobre dinheiro, disciplina e prosperidade.', livro_do_mes: false, mes: null }
  ];

  // ---------- eventos ----------
  const eventos = [
    { id: 'ev_pre1', titulo: 'Futebol society da comunidade', descricao: 'Jogo descontraído para abrir a temporada de encontros.', tipo: 'esporte', inicio: dt(-75, 18, 0), fim: dt(-75, 20, 0), local: 'Quadra em Belo Horizonte', pontos: 10, vagas: null, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_pre2', titulo: 'Debate: propósito e carreira', descricao: 'Como escolher um caminho sem ter todas as respostas.', tipo: 'debate', inicio: dt(-61, 19, 30), fim: dt(-61, 21, 30), local: 'Savassi, Belo Horizonte', pontos: 15, vagas: null, livro_id: null, criado_por: 'm_pedro' },
    { id: 'ev_pre3', titulo: 'Treino funcional ao ar livre', descricao: 'Treino em grupo, para todos os níveis.', tipo: 'esporte', inicio: dt(-52, 8, 0), fim: dt(-52, 9, 30), local: 'Parque das Mangabeiras', pontos: 10, vagas: null, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_ia',       titulo: 'Debate: IA e o futuro do trabalho', descricao: 'Como a inteligência artificial muda carreiras e oportunidades? Traga sua opinião e ouça outras perspectivas.', tipo: 'debate', inicio: dt(-21, 19, 30), fim: dt(-21, 21, 30), local: 'Savassi, Belo Horizonte', pontos: 15, vagas: null, livro_id: null, criado_por: 'm_pedro' },
    { id: 'ev_corrida1', titulo: 'Corrida na Lagoa da Pampulha',      descricao: 'Corrida leve em grupo, para todos os ritmos, com café depois.', tipo: 'esporte', inicio: dt(-14, 8, 0), fim: dt(-14, 10, 0), local: 'Lagoa da Pampulha', pontos: 10, vagas: null, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_habitos',  titulo: 'Roda de leitura: Hábitos Atômicos', descricao: 'Conversa sobre as ideias do livro e como aplicá-las no dia a dia.', tipo: 'livros', inicio: dt(-9, 19, 0), fim: dt(-9, 21, 0), local: 'Funcionários, Belo Horizonte', pontos: 20, vagas: null, livro_id: 'lv_habitos', criado_por: 'm_joao' },
    { id: 'ev_network',  titulo: 'Noite de empreendedorismo e conexões', descricao: 'Troca de experiências, contatos e conversas sobre negócios e projetos.', tipo: 'empreendedorismo', inicio: dt(-4, 19, 30), fim: dt(-4, 22, 0), local: 'Lourdes, Belo Horizonte', pontos: 15, vagas: null, livro_id: null, criado_por: 'm_pedro' },
    { id: 'ev_aristoteles', titulo: 'Debate: Aristóteles e os hábitos hoje', descricao: 'Primeiro encontro do livro do mês. Vamos discutir virtude, hábito e escolhas, a partir de Ética a Nicômaco.', tipo: 'livros', inicio: dt(2, 19, 30), fim: dt(2, 21, 30), local: 'Savassi, Belo Horizonte', pontos: 20, vagas: null, livro_id: 'lv_etica', criado_por: 'm_joao' },
    { id: 'ev_corrida2', titulo: 'Corrida no Parque Municipal',       descricao: 'Uma volta animada pelo parque, seguida de papo e hidratação coletiva.', tipo: 'esporte', inicio: dt(5, 7, 30), fim: dt(5, 9, 30), local: 'Parque Municipal', pontos: 10, vagas: 12, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_palestra', titulo: 'Palestra: construindo um negócio do zero', descricao: 'Uma conversa franca com um empreendedor local sobre os primeiros passos. Vagas limitadas, com lista de espera.', tipo: 'palestra', inicio: dt(9, 19, 0), fim: dt(9, 21, 0), local: 'Auditório em Belo Horizonte', pontos: 20, vagas: 4, livro_id: null, criado_por: 'm_pedro' },
    { id: 'ev_brain',    titulo: 'Brainstorming: ideias para a ZWAY em 2027', descricao: 'Traga ideias de encontros, parcerias e projetos para a comunidade.', tipo: 'brainstorming', inicio: dt(16, 10, 0), fim: dt(16, 12, 0), local: 'A confirmar', pontos: 15, vagas: null, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_fechamento', titulo: 'Fechamento do livro do mês',      descricao: 'Encontro final: o que aprendemos com Ética a Nicômaco e o que vamos levar para a prática.', tipo: 'livros', inicio: dt(23, 19, 30), fim: dt(23, 21, 30), local: 'Savassi, Belo Horizonte', pontos: 20, vagas: null, livro_id: 'lv_etica', criado_por: 'm_joao' }
  ];
  const eventoPorId = Object.fromEntries(eventos.map(e => [e.id, e]));

  // ---------- presenças e lançamentos ----------
  const presencas = [];
  const lancamentos = [];
  const lanc = campos => {
    const criado_em = campos.criado_em;
    lancamentos.push({ id: 'lc_' + seq(), evento_id: null, presenca_id: null, estorno_de: null, referencia: null, amigo_id: null, criado_por: 'm_pedro', ocorrido_em: criado_em, ...campos });
  };

  // Quem compareceu (check-in feito por gestor) aos eventos passados.
  const compareceram = {
    ev_pre1:     ['m_marina', 'm_lucas', 'm_thiago', 'm_gabriel'],
    ev_pre2:     ['m_marina', 'm_ana', 'm_lucas', 'm_rafaela'],
    ev_pre3:     ['m_marina', 'm_lucas', 'm_thiago'],
    ev_ia:       ['m_marina', 'm_lucas', 'm_ana', 'm_gabriel', 'm_thiago'],
    ev_corrida1: ['m_lucas', 'm_rafaela', 'm_julia'],
    ev_habitos:  ['m_marina', 'm_ana', 'm_rafaela', 'm_gabriel', 'm_julia'],
    ev_network:  ['m_marina', 'm_lucas', 'm_ana', 'm_thiago', 'm_rafaela', 'm_bruno']
  };
  const presencaDe = {}; // `${evento}|${membro}` -> id
  for (const [eventoId, ids] of Object.entries(compareceram)) {
    const ev = eventoPorId[eventoId];
    const inicio = new Date(ev.inicio).getTime();
    ids.forEach((membroId, i) => {
      const presencaId = 'pr_' + seq();
      presencaDe[`${eventoId}|${membroId}`] = presencaId;
      const checkin = new Date(inicio + 5 * 60000 + i * 60000).toISOString();
      presencas.push({ id: presencaId, evento_id: eventoId, membro_id: membroId, status: 'confirmado', checkin_em: checkin, criado_em: new Date(inicio - (3 + i) * 86400000).toISOString() });
      lanc({ membro_id: membroId, pontos: ev.pontos, tipo: 'presenca', origem: 'evento', evento_id: eventoId, presenca_id: presencaId, descricao: 'Presença: ' + ev.titulo, criado_em: checkin });
    });
  }

  // Inscrições para eventos futuros. A palestra tem 4 vagas: lotada, com 1 pessoa na espera.
  const agora = Date.now();
  const inscrever = (eventoId, membroId, status, minutosAtras) => presencas.push({ id: 'pr_' + seq(), evento_id: eventoId, membro_id: membroId, status, checkin_em: null, criado_em: new Date(agora - minutosAtras * 60000).toISOString() });
  inscrever('ev_aristoteles', 'm_marina', 'confirmado', 600);
  inscrever('ev_aristoteles', 'm_lucas', 'confirmado', 500);
  inscrever('ev_aristoteles', 'm_rafaela', 'confirmado', 400);
  inscrever('ev_corrida2', 'm_thiago', 'confirmado', 300);
  inscrever('ev_palestra', 'm_lucas', 'confirmado', 900);
  inscrever('ev_palestra', 'm_ana', 'confirmado', 800);
  inscrever('ev_palestra', 'm_gabriel', 'confirmado', 700);
  inscrever('ev_palestra', 'm_rafaela', 'confirmado', 600);
  inscrever('ev_palestra', 'm_thiago', 'espera', 500);

  // ---------- indicações e livros dos membros ----------
  const indicacoes = [
    { id: 'in_001', tipo: 'livro', titulo: 'O Homem Mais Rico da Babilônia', autor: 'George S. Clason', motivo: 'Ensina educação financeira de um jeito simples.', membro_id: 'm_gabriel', livro_id: 'lv_babilonia', status: 'aprovada', criado_em: dt(-12, 10), decidido_por: 'm_joao', decidido_em: dt(-11, 12) },
    { id: 'in_002', tipo: 'livro', titulo: 'Mindset', autor: 'Carol S. Dweck', motivo: 'Mudou como eu encaro os erros.', membro_id: 'm_julia', livro_id: 'lv_mindset', status: 'aprovada', criado_em: dt(-11, 9), decidido_por: 'm_joao', decidido_em: dt(-10, 12) },
    { id: 'in_003', tipo: 'livro', titulo: 'Pai Rico, Pai Pobre', autor: 'Robert Kiyosaki', motivo: 'Bom ponto de partida para falar de investimentos.', membro_id: 'm_thiago', livro_id: null, status: 'pendente', criado_em: dt(-1, 15), decidido_por: null, decidido_em: null },
    { id: 'in_004', tipo: 'filme', titulo: 'A Rede Social', autor: 'David Fincher', motivo: 'Como uma ideia vira empresa, e o custo disso.', membro_id: 'm_joao', livro_id: null, status: 'aprovada', criado_em: dt(-30), decidido_por: 'm_joao', decidido_em: dt(-30) },
    { id: 'in_005', tipo: 'filme', titulo: 'Whiplash', autor: 'Damien Chazelle', motivo: 'Disciplina, ambição e o preço da excelência.', membro_id: 'm_pedro', livro_id: null, status: 'aprovada', criado_em: dt(-28), decidido_por: 'm_pedro', decidido_em: dt(-28) },
    { id: 'in_006', tipo: 'documentario', titulo: 'Jiro Dreams of Sushi', autor: 'David Gelb', motivo: 'Maestria é repetir o básico com atenção, todos os dias.', membro_id: 'm_cenoura', livro_id: null, status: 'aprovada', criado_em: dt(-26), decidido_por: 'm_cenoura', decidido_em: dt(-26) },
    { id: 'in_007', tipo: 'documentario', titulo: 'O Dilema das Redes', autor: 'Jeff Orlowski', motivo: 'Para conversar sobre atenção, tecnologia e hábitos.', membro_id: 'm_joao', livro_id: null, status: 'aprovada', criado_em: dt(-22), decidido_por: 'm_joao', decidido_em: dt(-22) }
  ];
  lanc({ membro_id: 'm_gabriel', pontos: 10, tipo: 'indicar_livro', origem: 'manual', referencia: 'indicacao:in_001', descricao: 'Indicação aprovada: O Homem Mais Rico da Babilônia', criado_em: dt(-11, 12) });
  lanc({ membro_id: 'm_julia', pontos: 10, tipo: 'indicar_livro', origem: 'manual', referencia: 'indicacao:in_002', descricao: 'Indicação aprovada: Mindset', criado_em: dt(-10, 12) });

  const livros_membro = [
    { id: 'lm_001', membro_id: 'm_marina', livro_id: 'lv_habitos', status: 'lido', conclusao: null, atualizado_em: dt(-25) },
    { id: 'lm_002', membro_id: 'm_marina', livro_id: 'lv_etica', status: 'lendo', conclusao: null, atualizado_em: dt(-3) },
    { id: 'lm_003', membro_id: 'm_marina', livro_id: 'lv_mindset', status: 'quero_ler', conclusao: null, atualizado_em: dt(-6) },
    { id: 'lm_004', membro_id: 'm_rafaela', livro_id: 'lv_habitos', status: 'lido', conclusao: 'confirmada', atualizado_em: dt(-20) },
    { id: 'lm_005', membro_id: 'm_ana', livro_id: 'lv_habitos', status: 'lido', conclusao: 'pendente', atualizado_em: dt(-2) },
    { id: 'lm_006', membro_id: 'm_lucas', livro_id: 'lv_etica', status: 'quero_ler', conclusao: null, atualizado_em: dt(-1) }
  ];
  lanc({ membro_id: 'm_rafaela', pontos: 40, tipo: 'livro_do_mes', origem: 'manual', referencia: 'livro:lv_habitos', descricao: 'Concluiu o livro do mês: Hábitos Atômicos', criado_em: dt(-19, 11) });

  // ---------- lançamentos manuais de outras contribuições ----------
  lanc({ membro_id: 'm_marina', pontos: 30, tipo: 'amigo', origem: 'manual', amigo_id: 'm_bruno', referencia: 'amigo:m_bruno', descricao: 'Trouxe um amigo: Bruno Carvalho', criado_em: dt(-3, 12) });
  lanc({ membro_id: 'm_lucas', pontos: 50, tipo: 'debate', origem: 'manual', descricao: 'Conduziu o debate sobre IA', criado_em: dt(-20, 12) });
  lanc({ membro_id: 'm_ana', pontos: 30, tipo: 'amigo', origem: 'manual', amigo_id: 'm_julia', referencia: 'amigo:m_julia', descricao: 'Trouxe um amigo: Júlia Mendes', criado_em: dt(-13, 12) });

  // ---------- perfil completo (automático, uma vez) ----------
  for (const id of ['m_marina', 'm_lucas', 'm_ana', 'm_rafaela', 'm_julia']) {
    lanc({ membro_id: id, pontos: 15, tipo: 'perfil_completo', origem: 'automatico', referencia: 'perfil', descricao: 'Perfil completo', criado_por: null, criado_em: dt(-30, 9) });
  }

  // ---------- feedbacks por evento (após o check-in) ----------
  const feedbacks = [];
  const darFeedback = (eventoId, membroId, nota, comentario, diasDepoisDoEvento = 1) => {
    const criado = new Date(new Date(eventoPorId[eventoId].fim).getTime() + diasDepoisDoEvento * 86400000).toISOString();
    feedbacks.push({ id: 'fb_' + seq(), evento_id: eventoId, membro_id: membroId, nota, comentario, criado_em: criado });
    lanc({ membro_id: membroId, pontos: 5, tipo: 'feedback_evento', origem: 'automatico', evento_id: eventoId, referencia: `feedback:${eventoId}`, descricao: 'Feedback: ' + eventoPorId[eventoId].titulo, criado_por: null, criado_em: criado });
  };
  darFeedback('ev_ia', 'm_marina', 5, 'Debate muito bom, saí com várias ideias.');
  darFeedback('ev_ia', 'm_lucas', 4, '');
  darFeedback('ev_ia', 'm_ana', 5, 'Gostei da diversidade de opiniões.');
  darFeedback('ev_corrida1', 'm_lucas', 5, 'Ritmo ótimo e café no final.');
  darFeedback('ev_corrida1', 'm_rafaela', 4, '');
  darFeedback('ev_habitos', 'm_marina', 5, 'A conversa rendeu muito.');
  darFeedback('ev_habitos', 'm_ana', 4, 'Poderia ter um pouco mais de tempo.');
  darFeedback('ev_habitos', 'm_rafaela', 5, '');
  darFeedback('ev_network', 'm_thiago', 4, 'Boas conexões. Faltou um espaço para sentar.');
  const feedbacks_gerais = [
    { id: 'fg_001', membro_id: 'm_marina', texto: 'Adoro a energia da comunidade. Que tal um encontro só de design e criatividade?', criado_em: dt(-7) },
    { id: 'fg_002', membro_id: 'm_thiago', texto: 'Seria bom ter lembretes dos eventos no WhatsApp.', criado_em: dt(-3) }
  ];

  // ---------- Campo do Conhecimento ----------
  const publicacoes = [
    { id: 'pb_001', tipo: 'video',   titulo: 'Corte: o que fazer quando a motivação acaba', resumo: 'Trecho do último debate sobre disciplina, constância e como seguir mesmo sem vontade.', url: 'https://www.youtube.com/', autor_id: 'm_joao',    criado_em: dt(-1, 18) },
    { id: 'pb_002', tipo: 'artigo',  titulo: '5 ideias de Hábitos Atômicos para aplicar hoje', resumo: 'Um resumo prático do livro, com exemplos de como começar pequeno e manter o ritmo.', url: null, autor_id: 'm_pedro',   criado_em: dt(-4, 10) },
    { id: 'pb_003', tipo: 'noticia', titulo: 'Mercado de trabalho jovem: o que mudou em 2026', resumo: 'As áreas que mais contrataram e as habilidades que as empresas mais pedem hoje.', url: 'https://www.google.com/', autor_id: 'm_cenoura', criado_em: dt(-7, 9) },
    { id: 'pb_004', tipo: 'video',   titulo: 'Corte: como validar uma ideia de negócio em uma semana', resumo: 'Um passo a passo curto, apresentado na noite de empreendedorismo.', url: 'https://www.youtube.com/', autor_id: 'm_pedro', criado_em: dt(-10, 20) },
    { id: 'pb_005', tipo: 'artigo',  titulo: 'Por que ler Aristóteles ainda faz sentido', resumo: 'Virtude e hábito: uma introdução ao livro do mês, sem complicação.', url: null, autor_id: 'm_joao', criado_em: dt(-13, 11) },
    { id: 'pb_006', tipo: 'noticia', titulo: 'IA no dia a dia: ferramentas para estudar e trabalhar melhor', resumo: 'Um panorama do que já dá para usar sem ser especialista.', url: 'https://www.google.com/', autor_id: 'm_cenoura', criado_em: dt(-18, 14) }
  ];
  const curtidas = [];
  const curtir = (pub, ...ids) => ids.forEach(m => curtidas.push({ id: 'cu_' + seq(), publicacao_id: pub, membro_id: m, criado_em: dt(-1) }));
  curtir('pb_001', 'm_marina', 'm_lucas', 'm_ana', 'm_rafaela');
  curtir('pb_002', 'm_marina', 'm_gabriel');
  curtir('pb_003', 'm_lucas');
  curtir('pb_004', 'm_ana', 'm_thiago', 'm_julia');
  curtir('pb_006', 'm_lucas', 'm_marina');
  const comentarios = [];
  const comentar = (pub, membro, texto, dias) => {
    const criado_em = dt(dias, 20);
    comentarios.push({ id: 'co_' + seq(), publicacao_id: pub, membro_id: membro, texto, criado_em });
    lanc({ membro_id: membro, pontos: 2, tipo: 'comentario', origem: 'automatico', referencia: `comentario:${pub}`, descricao: 'Comentário no Campo do Conhecimento', criado_por: null, criado_em });
  };
  comentar('pb_001', 'm_marina', 'Esse corte me ajudou muito. Constância vence motivação.', -1);
  comentar('pb_001', 'm_lucas', 'Vou aplicar a ideia dos 2 minutos já amanhã.', -1);
  comentar('pb_004', 'm_ana', 'Validei minha ideia assim e funcionou. Recomendo.', -9);
  comentar('pb_006', 'm_lucas', 'Alguma ferramenta gratuita que vocês recomendam?', -17);
  comentar('pb_006', 'm_marina', 'Uso bastante para organizar meus estudos.', -17);
  comentar('pb_002', 'm_rafaela', 'Ótimo resumo! A parte de ambiente ajuda demais.', -3);

  // ---------- desafios do mês ----------
  const desafios = [
    { id: 'dc_anterior', titulo: 'Desafio: uma leitura por semana', descricao: 'Leia um capítulo por semana e compartilhe uma ideia com a comunidade.', criterios: ['Ler 4 capítulos no mês', 'Compartilhar uma ideia no Campo do Conhecimento'], pontos: 25, mes: mesDe(-31), status: 'encerrado', criado_por: 'm_joao' },
    { id: 'dc_atual', titulo: 'Desafio: três conexões novas', descricao: 'Neste mês, conheça pessoas novas da comunidade e transforme as conversas em conexões de verdade.', criterios: ['Conversar com 3 membros que você ainda não conhecia', 'Visitar o perfil e o link de cada um', 'Combinar um café ou chamada com pelo menos 1'], pontos: 30, mes: mesDe(0), status: 'ativo', criado_por: 'm_cenoura' }
  ];
  const progresso_desafios = [
    { id: 'pd_001', desafio_id: 'dc_atual', membro_id: 'm_marina', criterios_feitos: [0, 1], status: 'em_andamento' },
    { id: 'pd_002', desafio_id: 'dc_atual', membro_id: 'm_lucas', criterios_feitos: [0, 1, 2], status: 'aguardando' },
    { id: 'pd_003', desafio_id: 'dc_atual', membro_id: 'm_ana', criterios_feitos: [0], status: 'em_andamento' },
    { id: 'pd_004', desafio_id: 'dc_anterior', membro_id: 'm_rafaela', criterios_feitos: [0, 1], status: 'confirmado' }
  ];
  lanc({ membro_id: 'm_rafaela', pontos: 25, tipo: 'desafio', origem: 'manual', referencia: 'desafio:dc_anterior', descricao: 'Desafio concluído: Uma leitura por semana', criado_em: dt(-15, 12) });

  lancamentos.sort((a, b) => a.criado_em.localeCompare(b.criado_em));

  return {
    versao: VERSAO_DADOS,
    membros,
    temporadas,
    premios_temporada,
    niveis,
    conquistas,
    regras_pontos,
    eventos,
    presencas,
    lancamentos,
    livros,
    livros_membro,
    indicacoes,
    publicacoes,
    curtidas,
    comentarios,
    feedbacks,
    feedbacks_gerais,
    desafios,
    progresso_desafios
  };
}
