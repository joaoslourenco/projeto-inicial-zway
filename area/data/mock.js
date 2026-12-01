// Dados simulados da área de participantes (PROTÓTIPO, sem backend).
// Este é o ÚNICO módulo que contém dados de exemplo. As telas nunca o importam:
// elas falam só com services/api.js. Cada entidade abaixo vira uma tabela no backend real,
// e os campos *_id já usam o nome da futura chave estrangeira.
//
// As datas são geradas em relação ao dia em que os dados são criados, para que a demonstração
// sempre tenha eventos passados e futuros. Para recomeçar: "Restaurar demonstração".

export const VERSAO_DADOS = 1;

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

  const membros = [
    { id: 'm_pedro',   nome: 'Pedro',   email: 'pedro@zway.demo',   papel: 'gestor', foto: null, estuda_ou_faz: 'Fundador da ZWAY', construindo_agora: 'A comunidade ZWAY e seus próximos encontros.', interesses: ['Comunidade', 'Empreendedorismo', 'Corrida'], link_social: null, criado_em: dt(-120) },
    { id: 'm_joao',    nome: 'João',    email: 'joao@zway.demo',    papel: 'gestor', foto: null, estuda_ou_faz: 'Fundador da ZWAY', construindo_agora: 'Parcerias e conteúdos para a comunidade.', interesses: ['Debates', 'Livros', 'Negócios'], link_social: null, criado_em: dt(-120) },
    { id: 'm_cenoura', nome: 'Cenoura', email: 'cenoura@zway.demo', papel: 'gestor', foto: null, estuda_ou_faz: 'Fundador da ZWAY', construindo_agora: 'Experiências e eventos que aproximam as pessoas.', interesses: ['Eventos', 'Esporte', 'Cultura'], link_social: null, criado_em: dt(-120) },
    { id: 'm_marina',  nome: 'Marina Alves',    email: 'marina@zway.demo',  papel: 'membro', foto: null, estuda_ou_faz: 'Design na UFMG', construindo_agora: 'Um portfólio de design de produto.', interesses: ['Design', 'Livros', 'Corrida'], link_social: 'https://www.instagram.com/', criado_em: dt(-60) },
    { id: 'm_lucas',   nome: 'Lucas Ferreira',  email: 'lucas@zway.demo',   papel: 'membro', foto: null, estuda_ou_faz: 'Engenharia de Computação', construindo_agora: 'Um app para organizar estudos em grupo.', interesses: ['Tecnologia', 'Startups', 'Debates'], link_social: 'https://www.linkedin.com/', criado_em: dt(-58) },
    { id: 'm_ana',     nome: 'Ana Beatriz',     email: 'ana@zway.demo',     papel: 'membro', foto: null, estuda_ou_faz: 'Administração na PUC Minas', construindo_agora: 'Uma marca de cosméticos naturais.', interesses: ['Empreendedorismo', 'Marketing', 'Bem-estar'], link_social: 'https://www.instagram.com/', criado_em: dt(-50) },
    { id: 'm_gabriel', nome: 'Gabriel Souza',   email: 'gabriel@zway.demo', papel: 'membro', foto: null, estuda_ou_faz: 'Direito', construindo_agora: 'Um clube de debates na faculdade.', interesses: ['Política', 'Filosofia', 'Futebol'], link_social: null, criado_em: dt(-45) },
    { id: 'm_rafaela', nome: 'Rafaela Costa',   email: 'rafaela@zway.demo', papel: 'membro', foto: null, estuda_ou_faz: 'Psicologia', construindo_agora: 'Um grupo de estudos sobre hábitos e comportamento.', interesses: ['Psicologia', 'Leitura', 'Yoga'], link_social: 'https://www.linkedin.com/', criado_em: dt(-40) },
    { id: 'm_thiago',  nome: 'Thiago Martins',  email: 'thiago@zway.demo',  papel: 'membro', foto: null, estuda_ou_faz: 'Analista financeiro', construindo_agora: 'Aprendendo a investir e ensinando amigos.', interesses: ['Finanças', 'Corrida', 'Livros'], link_social: null, criado_em: dt(-30) },
    { id: 'm_julia',   nome: 'Júlia Mendes',    email: 'julia@zway.demo',   papel: 'membro', foto: null, estuda_ou_faz: 'Comunicação Social', construindo_agora: 'Um podcast sobre jovens e carreira.', interesses: ['Podcasts', 'Cinema', 'Networking'], link_social: 'https://www.instagram.com/', criado_em: dt(-12) }
  ];

  // Valores sugeridos. Os critérios ainda não estão definidos: o gestor edita no painel.
  const regras_pontos = [
    { tipo: 'presenca',     rotulo: 'Presença em evento',        pontos: 10, descricao: 'Valor padrão ao criar um evento. Cada evento define os próprios pontos.' },
    { tipo: 'amigo',        rotulo: 'Trazer um amigo',           pontos: 10, descricao: 'Para cada amigo novo que comparece a um evento.' },
    { tipo: 'indicar_livro', rotulo: 'Indicar um livro',         pontos: 5,  descricao: 'Indicação de livro para a comunidade.' },
    { tipo: 'debate',       rotulo: 'Conduzir um debate',        pontos: 25, descricao: 'Para quem prepara e conduz um debate.' },
    { tipo: 'livro_do_mes', rotulo: 'Concluir o livro do mês',   pontos: 30, descricao: 'Para quem termina a leitura do livro do mês.' }
  ];

  const livros = [
    { id: 'lv_etica',   titulo: 'Ética a Nicômaco',       autor: 'Aristóteles',      cor: '#0a4a54', sinopse: 'A virtude se desenvolve pela prática: são as escolhas de cada dia que formam quem nos tornamos.', livro_do_mes: true,  mes: dt(0).slice(0, 7) },
    { id: 'lv_habitos', titulo: 'Hábitos Atômicos',       autor: 'James Clear',      cor: '#1d3a5f', sinopse: 'Pequenas mudanças, grandes resultados: como construir bons hábitos e abandonar os ruins.', livro_do_mes: false, mes: null },
    { id: 'lv_mindset', titulo: 'Mindset',                autor: 'Carol S. Dweck',   cor: '#3b2f5c', sinopse: 'Como a forma de encarar o aprendizado muda o que conseguimos alcançar.', livro_do_mes: false, mes: null },
    { id: 'lv_babilonia', titulo: 'O Homem Mais Rico da Babilônia', autor: 'George S. Clason', cor: '#5a3b12', sinopse: 'Parábolas atemporais sobre dinheiro, disciplina e prosperidade.', livro_do_mes: false, mes: null }
  ];

  const eventos = [
    { id: 'ev_ia',       titulo: 'Debate: IA e o futuro do trabalho', descricao: 'Como a inteligência artificial muda carreiras e oportunidades? Traga sua opinião e ouça outras perspectivas.', tipo: 'debate', inicio: dt(-21, 19, 30), fim: dt(-21, 21, 30), local: 'Savassi, Belo Horizonte', pontos: 15, vagas: null, livro_id: null, criado_por: 'm_pedro' },
    { id: 'ev_corrida1', titulo: 'Corrida na Lagoa da Pampulha',      descricao: 'Corrida leve em grupo, para todos os ritmos, com café depois.', tipo: 'corrida', inicio: dt(-14, 8, 0), fim: dt(-14, 10, 0), local: 'Lagoa da Pampulha', pontos: 10, vagas: null, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_habitos',  titulo: 'Roda de leitura: Hábitos Atômicos', descricao: 'Conversa sobre as ideias do livro e como aplicá-las no dia a dia.', tipo: 'livros', inicio: dt(-9, 19, 0), fim: dt(-9, 21, 0), local: 'Funcionários, Belo Horizonte', pontos: 20, vagas: null, livro_id: 'lv_habitos', criado_por: 'm_joao' },
    { id: 'ev_network',  titulo: 'Noite de empreendedorismo e conexões', descricao: 'Troca de experiências, contatos e conversas sobre negócios e projetos.', tipo: 'empreendedorismo', inicio: dt(-4, 19, 30), fim: dt(-4, 22, 0), local: 'Lourdes, Belo Horizonte', pontos: 15, vagas: null, livro_id: null, criado_por: 'm_pedro' },
    { id: 'ev_aristoteles', titulo: 'Debate: Aristóteles e os hábitos hoje', descricao: 'Primeiro encontro do livro do mês. Vamos discutir virtude, hábito e escolhas, a partir de Ética a Nicômaco.', tipo: 'livros', inicio: dt(2, 19, 30), fim: dt(2, 21, 30), local: 'Savassi, Belo Horizonte', pontos: 20, vagas: null, livro_id: 'lv_etica', criado_por: 'm_joao' },
    { id: 'ev_corrida2', titulo: 'Corrida no Parque Municipal',       descricao: 'Uma volta animada pelo parque, seguida de papo e hidratação coletiva.', tipo: 'corrida', inicio: dt(5, 7, 30), fim: dt(5, 9, 30), local: 'Parque Municipal', pontos: 10, vagas: 12, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_palestra', titulo: 'Palestra: construindo um negócio do zero', descricao: 'Uma conversa franca com um empreendedor local sobre os primeiros passos. Vagas limitadas, com lista de espera.', tipo: 'palestra', inicio: dt(9, 19, 0), fim: dt(9, 21, 0), local: 'Auditório em Belo Horizonte', pontos: 20, vagas: 4, livro_id: null, criado_por: 'm_pedro' },
    { id: 'ev_brain',    titulo: 'Brainstorming: ideias para a ZWAY em 2027', descricao: 'Traga ideias de encontros, parcerias e projetos para a comunidade.', tipo: 'brainstorming', inicio: dt(16, 10, 0), fim: dt(16, 12, 0), local: 'A confirmar', pontos: 15, vagas: null, livro_id: null, criado_por: 'm_cenoura' },
    { id: 'ev_fechamento', titulo: 'Fechamento do livro do mês',      descricao: 'Encontro final: o que aprendemos com Ética a Nicômaco e o que vamos levar para a prática.', tipo: 'livros', inicio: dt(23, 19, 30), fim: dt(23, 21, 30), local: 'Savassi, Belo Horizonte', pontos: 20, vagas: null, livro_id: 'lv_etica', criado_por: 'm_joao' }
  ];

  // Presenças. Quem compareceu aos eventos passados tem check-in (e portanto lançamento de pontos).
  const presencas = [];
  const lancamentos = [];
  let n = 0;
  const seq = () => String(++n).padStart(3, '0');
  const eventoPorId = Object.fromEntries(eventos.map(e => [e.id, e]));

  const compareceram = {
    ev_ia:       ['m_marina', 'm_lucas', 'm_ana', 'm_gabriel', 'm_thiago'],
    ev_corrida1: ['m_lucas', 'm_rafaela', 'm_julia'],
    ev_habitos:  ['m_marina', 'm_ana', 'm_rafaela', 'm_gabriel', 'm_julia'],
    ev_network:  ['m_marina', 'm_lucas', 'm_ana', 'm_thiago', 'm_rafaela']
  };
  for (const [eventoId, ids] of Object.entries(compareceram)) {
    const ev = eventoPorId[eventoId];
    const inicio = new Date(ev.inicio).getTime();
    ids.forEach((membroId, i) => {
      const presencaId = 'pr_' + seq();
      const checkin = new Date(inicio + 5 * 60000 + i * 60000).toISOString();
      presencas.push({ id: presencaId, evento_id: eventoId, membro_id: membroId, status: 'confirmado', checkin_em: checkin, criado_em: new Date(inicio - (3 + i) * 86400000).toISOString() });
      lancamentos.push({ id: 'lc_' + seq(), membro_id: membroId, pontos: ev.pontos, tipo: 'presenca', origem: 'evento', evento_id: eventoId, presenca_id: presencaId, estorno_de: null, descricao: 'Presença: ' + ev.titulo, criado_por: 'm_pedro', criado_em: checkin });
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

  // Contribuições fora de eventos (lançamentos manuais feitos pelos gestores).
  const manual = (membroId, tipo, descricao, dias) => {
    const regra = regras_pontos.find(r => r.tipo === tipo);
    lancamentos.push({ id: 'lc_' + seq(), membro_id: membroId, pontos: regra.pontos, tipo, origem: 'manual', evento_id: null, presenca_id: null, estorno_de: null, descricao, criado_por: 'm_pedro', criado_em: dt(dias, 12) });
  };
  manual('m_marina', 'amigo', 'Trouxe uma amiga ao encontro', -8);
  manual('m_lucas', 'debate', 'Conduziu o debate sobre IA', -20);
  manual('m_gabriel', 'indicar_livro', 'Indicou "O Homem Mais Rico da Babilônia"', -11);
  manual('m_julia', 'indicar_livro', 'Indicou "Mindset"', -10);

  lancamentos.sort((a, b) => a.criado_em.localeCompare(b.criado_em));

  return {
    versao: VERSAO_DADOS,
    membros,
    eventos,
    presencas,
    lancamentos,
    regras_pontos,
    livros
    // As demais entidades (livros_membro, indicacoes, publicacoes, curtidas, comentarios,
    // feedbacks, recompensas) entram junto com as suas telas.
  };
}
