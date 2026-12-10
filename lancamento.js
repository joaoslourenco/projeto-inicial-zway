// Página de lançamento: contador de vagas, regras de idade e envio do pré-cadastro.
// Fala só com duas funções PÚBLICAS do banco (lp_status e pre_cadastrar). Visitantes nunca leem a lista de pré-cadastros.
(() => {
  const cfg = window.ZWAY_CONFIG || {};
  const $ = (s) => document.querySelector(s);
  const inicio = Date.now();
  const MSG_REDE = 'Não foi possível enviar agora. Confira sua conexão e tente novamente em instantes.';

  async function rpc(nome, corpo) {
    const r = await fetch(`${cfg.supabaseUrl}/rest/v1/rpc/${nome}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: cfg.supabaseKey },
      body: JSON.stringify(corpo || {})
    });
    let json = null;
    try { json = await r.json(); } catch { /* resposta sem corpo */ }
    if (!r.ok) {
      const e = new Error(json && json.message ? json.message : MSG_REDE);
      e.codigo = json && json.code;
      throw e;
    }
    return json;
  }

  // ---------------------------------------------------------------- indicação (?ref=CODIGO): guarda por 30 dias e preenche o campo
  const REF_CHAVE = 'zway_ref';
  const REF_DIAS = 30;
  function lerRef() {
    try {
      const novo = (new URLSearchParams(location.search).get('ref') || '').trim().toUpperCase();
      if (/^[A-Z0-9][A-Z0-9-]{2,28}[A-Z0-9]$/.test(novo)) {
        localStorage.setItem(REF_CHAVE, JSON.stringify({ c: novo, ate: Date.now() + REF_DIAS * 86400000 }));
        return novo;
      }
      const g = JSON.parse(localStorage.getItem(REF_CHAVE) || 'null');
      if (g && g.c && g.ate > Date.now()) return g.c;
      localStorage.removeItem(REF_CHAVE);
    } catch { /* navegador sem armazenamento: o campo manual continua funcionando */ }
    return '';
  }
  const refInicial = lerRef();
  if (refInicial && $('#ref-codigo')) $('#ref-codigo').value = refInicial;

  const dataBR = (iso) => new Date(iso).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' });

  function mostrarFechado(texto) {
    $('#lp-form').hidden = true;
    $('#lp-fechado').hidden = false;
    if (texto) $('#lp-fechado-texto').textContent = texto;
  }

  // ---------------------------------------------------------------- status (contador e fechamento automático)
  async function carregarStatus() {
    try {
      const s = await rpc('lp_status');
      $('#vagas-restantes').textContent = s.vagas_restantes;
      $('#vagas-total').textContent = s.vagas_total;
      $('#lp-contador').hidden = false;
      if (!s.aberto) {
        mostrarFechado(`O período de pré-cadastro terminou em ${dataBR(s.fecha_em)}. Acompanhe a ZWAY no Instagram para saber das próximas aberturas.`);
        $('#lp-prazo').textContent = `Inscrições encerradas em ${dataBR(s.fecha_em)}.`;
      } else {
        $('#lp-prazo').textContent = `Inscrições até ${dataBR(s.fecha_em)}. A cobrança começa em fevereiro.`;
        if (s.vagas_restantes === 0) {
          $('#lp-prazo').textContent += ' As vagas de promotor acabaram, mas você ainda pode entrar na lista do lançamento.';
        }
      }
    } catch { /* sem status: o formulário continua e o servidor valida tudo */ }
  }

  // ---------------------------------------------------------------- idade: mostra os campos do responsável para menores
  function idadeEm(iso) {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso || '');
    if (!m) return null;
    const hoje = new Date();
    let idade = hoje.getFullYear() - Number(m[1]);
    if (hoje.getMonth() + 1 < Number(m[2]) || (hoje.getMonth() + 1 === Number(m[2]) && hoje.getDate() < Number(m[3]))) idade--;
    return idade;
  }
  function atualizarResponsavel() {
    const idade = idadeEm($('#nascimento').value);
    $('#bloco-responsavel').hidden = !(idade !== null && idade >= 0 && idade < 18);
  }
  $('#nascimento').addEventListener('input', atualizarResponsavel);
  $('#nascimento').addEventListener('change', atualizarResponsavel);

  // ---------------------------------------------------------------- envio
  function erro(texto) {
    const box = $('#lp-erro');
    box.textContent = texto;
    box.hidden = !texto;
    if (texto) box.scrollIntoView({ block: 'center', behavior: 'smooth' });
  }

  $('#lp-form').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    erro('');
    const menor = !$('#bloco-responsavel').hidden;
    const dados = {
      nome: $('#nome').value.trim(),
      email: $('#email').value.trim(),
      whatsapp: $('#whatsapp').value.trim(),
      data_nascimento: $('#nascimento').value,
      plano_interesse: (document.querySelector('input[name="plano"]:checked') || {}).value || '',
      aceite_privacidade: $('#aceite-privacidade').checked,
      aceite_contato: $('#aceite-contato').checked,
      website: $('#website').value,
      ref_codigo: ($('#ref-codigo') ? $('#ref-codigo').value.trim() : ''),
      tempo_preenchimento_ms: Date.now() - inicio
    };
    if (menor) {
      dados.responsavel_email = $('#resp-email').value.trim();
      dados.responsavel_ciente = $('#resp-ciente').checked;
    }
    if (!dados.nome || !dados.email || !dados.whatsapp || !dados.data_nascimento) { erro('Preencha nome, e-mail, WhatsApp e data de nascimento.'); return; }
    if (!dados.aceite_privacidade) { erro('Para continuar, aceite a política de privacidade.'); return; }
    if (!dados.aceite_contato) { erro('Para continuar, autorize o contato por WhatsApp e e-mail.'); return; }

    const botao = $('#lp-enviar');
    botao.disabled = true;
    botao.textContent = 'Enviando…';
    try {
      const resposta = await fetch(`${cfg.supabaseUrl}/functions/v1/pre-cadastrar`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', apikey: cfg.supabaseKey },
        body: JSON.stringify({ p_dados: dados })
      });
      let resultado = null;
      try { resultado = await resposta.json(); } catch { /* resposta sem corpo */ }
      if (!resposta.ok) {
        const e = new Error(resultado && resultado.message ? resultado.message : MSG_REDE);
        e.codigo = resultado && (resultado.code || resultado.codigo);
        throw e;
      }
      const avisoEmail = $('#lp-email-aviso');
      if (avisoEmail) avisoEmail.hidden = resultado.emailSent !== false;
      $('#lp-form').hidden = true;
      $('#lp-ok').hidden = false;
      $('#lp-ok').scrollIntoView({ block: 'center', behavior: 'smooth' });
      carregarStatus();
    } catch (e) {
      erro(e.message || MSG_REDE);
      if (e.codigo === 'ZW409' && /encerradas/i.test(e.message || '')) mostrarFechado();
    } finally {
      botao.disabled = false;
      botao.textContent = 'Enviar pré-cadastro';
    }
  });

  const ano = $('#ano');
  if (ano) ano.textContent = new Date().getFullYear();
  carregarStatus();
})();
