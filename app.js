'use strict';
const config = window.ZWAY_CONFIG || {};
const $ = (selector, scope = document) => scope.querySelector(selector);
const $$ = (selector, scope = document) => [...scope.querySelectorAll(selector)];
$$('[data-year]').forEach(el => el.textContent = new Date().getFullYear());
const menuButton = $('.menu-toggle');
menuButton?.addEventListener('click', () => {
  const open = menuButton.getAttribute('aria-expanded') !== 'true';
  menuButton.setAttribute('aria-expanded', String(open));
  menuButton.setAttribute('aria-label', open ? 'Fechar menu' : 'Abrir menu');
  $('#navigation')?.classList.toggle('open', open);
});
$('#navigation')?.addEventListener('click', e => {
  if (e.target.closest('a,button')) {
    menuButton?.setAttribute('aria-expanded', 'false');
    menuButton?.setAttribute('aria-label', 'Abrir menu');
    $('#navigation').classList.remove('open');
  }
});

let previousFocus;
function closeDialog() {
  $('#modal-root').replaceChildren();
  document.body.classList.remove('modal-open');
  previousFocus?.focus();
}
function openDialog(content, extraClass = '') {
  previousFocus = document.activeElement;
  $('#modal-root').innerHTML = `<div class="dialog-backdrop"><section class="dialog dialog-open ${extraClass}" role="dialog" aria-modal="true" aria-labelledby="dialog-title"><button class="dialog-close" aria-label="Fechar janela">×</button>${content}</section></div>`;
  document.body.classList.add('modal-open');
  $('.dialog-close').addEventListener('click', closeDialog);
  $('.dialog-backdrop').addEventListener('click', e => { if (e.target.classList.contains('dialog-backdrop')) closeDialog(); });
  $('.dialog-close').focus();
}
document.addEventListener('keydown', e => {
  const dialog = $('.dialog');
  if (!dialog) return;
  if (e.key === 'Escape') { e.preventDefault(); closeDialog(); return; }
  if (e.key === 'Tab') {
    const focusable = $$('button:not(:disabled), a[href], input, select, [tabindex="0"]', dialog);
    const first = focusable[0], last = focusable.at(-1);
    if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last?.focus(); }
    else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first?.focus(); }
  }
});
function configuredLink(url) {
  if (!url) return false;
  try {
    const destination = new URL(url);
    if (destination.protocol !== 'https:') return false;
    window.location.assign(destination.href);
    return true;
  } catch { return false; }
}
const messages = {
  join: {label:'[ A COMUNIDADE ]', title:'O próximo capítulo<br>está começando.', copy:'Estamos preparando a entrada para a comunidade ZWAY. Em breve, você encontrará aqui o caminho para fazer parte.', extra:'Enquanto isso, conheça os princípios que vão guiar esse movimento.', link:'index.html#regulamento', button:'Conhecer o regulamento'},
  member: {label:'[ SOU PARTICIPANTE ]', title:'Seu ponto<br>de encontro.', copy:'O espaço dos participantes está em preparação. Em uma próxima fase, ele terá pontos e recompensas para incentivar a participação e o desenvolvimento de cada pessoa.', extra:'O portal, os critérios de pontuação e as recompensas ainda não estão disponíveis.', link:'index.html#essencia', button:'Explorar a ZWAY'},
  instagram: {label:'[ INSTAGRAM ]', title:'Nos vemos<br>por lá. Em breve.', copy:'O perfil oficial da ZWAY ainda está em criação. Assim que estiver pronto, este botão levará você direto para o nosso Instagram.', extra:'Nenhum perfil foi vinculado por enquanto.', link:null, button:'Entendido'},
  cart: {label:'[ SUA SACOLA ]', title:'O próximo drop<br>ainda vem aí.', copy:'Sua sacola está vazia. As peças da primeira coleção estão indisponíveis e serão liberadas no lançamento.', extra:'Por enquanto, explore os modelos e os detalhes da coleção.', link:'loja.html#catalogo', button:'Explorar a coleção'}
};
document.addEventListener('click', e => {
  const action = e.target.closest('[data-action]')?.dataset.action;
  if (!action) return;
  const target = {join:config.joinUrl,member:config.participantUrl,instagram:config.instagramUrl}[action];
  if (target && configuredLink(target)) return;
  // Sem URL externa configurada, "Sou participante" abre o protótipo da área de participantes.
  if (action === 'member') { window.location.assign('area/index.html'); return; }
  const message = messages[action];
  if (!message) return;
  openDialog(`<span class="dialog-mark" aria-hidden="true">✳</span><span class="mono">${message.label}</span><h2 id="dialog-title">${message.title}</h2><p>${message.copy}</p><p class="subtle">${message.extra}</p>${message.link ? `<a class="button primary" href="${message.link}">${message.button}</a>` : `<button class="button primary" data-close>${message.button}</button>`}`);
  $('[data-close]')?.addEventListener('click', closeDialog);
  $('.dialog a')?.addEventListener('click', closeDialog);
});

const principles = [
  {title:'Pense grande.<br>E faça por onde.',text:'Ambição é dar direção ao que você quer construir.'},
  {title:'Menos plateia.<br>Mais movimento.',text:'Participe, contribua e transforme intenção em ação.'},
  {title:'Prosperar é crescer.<br>E fazer crescer.',text:'Busque evolução com responsabilidade e compartilhe o caminho.'},
  {title:'Cuide do corpo.<br>Dê espaço à mente.',text:'Bem-estar também faz parte de crescer. Respeite o seu ritmo.'},
  {title:'Excelência se constrói<br>todos os dias.',text:'Na Ética a Nicômaco, Aristóteles relaciona a formação da virtude ao hábito. Na ZWAY, essa ideia inspira a busca pela excelência: praticar boas escolhas, aprender com os erros e evoluir com constância.'}
];
let currentRule = 0;
function selectRule(index, focus = false) {
  currentRule = (index + principles.length) % principles.length;
  const tabs = $$('[data-rule]');
  tabs.forEach((tab, i) => {
    tab.setAttribute('aria-selected', String(i === currentRule));
    tab.tabIndex = i === currentRule ? 0 : -1;
  });
  $('#rule-title').innerHTML = principles[currentRule].title;
  $('#rule-copy').textContent = principles[currentRule].text;
  $('#rule-count').textContent = `${currentRule + 1} / ${principles.length}`;
  $('#rule-panel').setAttribute('aria-labelledby', tabs[currentRule].id);
  $('.rule-symbol').style.transform = `rotate(${currentRule * 40}deg)`;
  if (focus) tabs[currentRule].focus();
}
$$('[data-rule]').forEach(button => {
  button.addEventListener('click', () => selectRule(Number(button.dataset.rule)));
  button.addEventListener('keydown', e => {
    if (!['ArrowRight','ArrowLeft','Home','End'].includes(e.key)) return;
    e.preventDefault();
    selectRule(e.key === 'Home' ? 0 : e.key === 'End' ? 4 : currentRule + (e.key === 'ArrowRight' ? 1 : -1), true);
  });
});
$$('[data-rule-step]').forEach(button => button.addEventListener('click', () => selectRule(currentRule + Number(button.dataset.ruleStep))));

const products = [
  {id:'propositos-preta',name:'Camiseta Propósitos',color:'Preta',swatch:'#111111',category:'camisetas',image:'camiseta-preta',description:'A essência da ZWAY em uma peça. Modelagem regular, logo na frente e a mensagem conectando propósitos nas costas.'},
  {id:'propositos-branca',name:'Camiseta Propósitos',color:'Branca',swatch:'#ffffff',category:'camisetas',image:'camiseta-branca',description:'A versão branca de um mesmo propósito. Logo azul e preto, modelagem regular e uma mensagem para levar com você.'},
  {id:'moletom-claude',name:'Moletom Claude',color:'Preto',swatch:'#111111',category:'moletons',image:'moletom-preto',description:'Moletom com capuz, bolso canguru e a frase “claude, give me more money.” nas costas. Um conceito da primeira coleção.'}
];
let category = 'all';
const normalize = value => value.toLocaleLowerCase('pt-BR').normalize('NFD').replace(/[\u0300-\u036f]/g,'');
function renderProducts() {
  const grid = $('#products');
  if (!grid) return;
  const query = normalize($('#product-search').value.trim());
  let visible = products.filter(p => (category === 'all' || category === p.category) && normalize(`${p.name} ${p.color} ${p.category}`).includes(query));
  const sort = $('#product-sort').value;
  if (sort !== 'featured') visible.sort((a,b) => `${a.name} ${a.color}`.localeCompare(`${b.name} ${b.color}`,'pt-BR') * (sort === 'za' ? -1 : 1));
  $('#product-count').textContent = `${visible.length} ${visible.length === 1 ? 'produto' : 'produtos'}`;
  grid.innerHTML = visible.length ? visible.map(p => `<article class="product-card"><button class="product-image" data-product="${p.id}" aria-label="Ver detalhes: ${p.name} ${p.color}"><img src="assets/${p.image}.webp" width="768" height="1024" loading="lazy" alt="${p.name} ${p.color}, frente"><img class="product-back" src="assets/${p.image}-costas.webp" width="768" height="1024" loading="lazy" alt="${p.name} ${p.color}, costas"><span class="unavailable">INDISPONÍVEL</span></button><div class="product-info"><div><h3>${p.name}</h3><p>${p.color} · Em breve</p></div><span class="swatch" style="background:${p.swatch}" aria-label="Cor ${p.color}"></span></div><button class="product-detail-link" data-product="${p.id}">Ver detalhes</button></article>`).join('') : '<div class="no-results"><p>Nenhum produto encontrado.</p><button id="reset-search">Limpar filtros</button></div>';
  $('#reset-search')?.addEventListener('click', () => {
    $('#product-search').value = '';
    category = 'all';
    updateCategoryButtons();
    renderProducts();
  });
}
function updateCategoryButtons() {
  $$('[data-category]').forEach(button => {
    const selected = button.dataset.category === category;
    button.classList.toggle('active', selected);
    button.setAttribute('aria-pressed', String(selected));
  });
}
$$('[data-category]').forEach(button => button.addEventListener('click', () => { category = button.dataset.category; updateCategoryButtons(); renderProducts(); }));
$('#product-search')?.addEventListener('input', renderProducts);
$('#product-sort')?.addEventListener('change', renderProducts);
document.addEventListener('click', e => {
  const id = e.target.closest('[data-product]')?.dataset.product;
  if (!id) return;
  const p = products.find(item => item.id === id);
  if (!p) return;
  openDialog(`<div class="product-gallery"><img id="gallery-image" src="assets/${p.image}.webp" alt="${p.name} ${p.color}, frente"><div class="gallery-tabs" aria-label="Visualização do produto"><button class="active" data-view="front" aria-pressed="true">Frente</button><button data-view="back" aria-pressed="false">Costas</button></div></div><div class="product-dialog-info"><span class="mono">ZWAY ESSENTIALS</span><h2 id="dialog-title">${p.name}</h2><span class="release-tag">Indisponível · Lançamento em breve</span><p>${p.description}</p><p>Cor: <strong>${p.color}</strong></p><fieldset class="sizes"><legend>Consultar tamanho</legend><div>${['P','M','G','GG'].map(size=>`<button type="button" data-size="${size}" aria-pressed="false">${size}</button>`).join('')}</div></fieldset><p class="size-note" id="size-note">Selecione um tamanho para consultar.</p><button class="button" disabled>Produto indisponível</button><p class="subtle">Imagem de apresentação. Composição, medidas e preço serão divulgados no lançamento. Ainda não é possível comprar ou reservar.</p></div>`, 'product-dialog');
  $$('[data-view]').forEach(button => button.addEventListener('click', () => {
    const back = button.dataset.view === 'back';
    $('#gallery-image').src = `assets/${p.image}${back ? '-costas' : ''}.webp`;
    $('#gallery-image').alt = `${p.name} ${p.color}, ${back ? 'costas' : 'frente'}`;
    $$('[data-view]').forEach(tab => { tab.classList.toggle('active',tab === button); tab.setAttribute('aria-pressed',String(tab === button)); });
  }));
  $$('[data-size]').forEach(button => button.addEventListener('click', () => {
    $$('[data-size]').forEach(tab => { tab.classList.toggle('active',tab === button); tab.setAttribute('aria-pressed',String(tab === button)); });
    $('#size-note').textContent = `Tamanho ${button.dataset.size}: indisponível no momento.`;
  }));
});
renderProducts();

if ('IntersectionObserver' in window) {
  document.body.classList.add('motion-ready');
  const observer = new IntersectionObserver(entries => entries.forEach(entry => {
    if (entry.isIntersecting) { entry.target.classList.add('visible'); observer.unobserve(entry.target); }
  }), {threshold:.08});
  $$('.reveal').forEach(el=>observer.observe(el));
}

// A procedural light field: every strand reacts gently to the pointer.
const canvas = $('#flow');
if (canvas) {
  const ctx = canvas.getContext('2d');
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  let width=0,height=0,pointerX=.5,pointerY=.5,time=0,frame=0,visible=true,paused=reduceMotion.matches;
  const toggle = document.createElement('button');
  toggle.className='motion-toggle mono';
  toggle.setAttribute('aria-pressed',String(paused));
  toggle.textContent=paused?'Ativar animação':'Pausar animação';
  $('.hero').append(toggle);
  function resize() {
    const bounds=canvas.getBoundingClientRect();
    width=bounds.width;height=bounds.height;
    const ratio=Math.min(window.devicePixelRatio||1,1.5);
    canvas.width=Math.round(width*ratio);canvas.height=Math.round(height*ratio);
    ctx.setTransform(ratio,0,0,ratio,0,0);
    draw();
  }
  function draw() {
    ctx.clearRect(0,0,width,height);
    const glow=ctx.createRadialGradient(width*.72,height*.7,0,width*.65,height*.62,width*.8);
    glow.addColorStop(0,'#006678');glow.addColorStop(.43,'#00313a');glow.addColorStop(1,'#020808');
    ctx.fillStyle=glow;ctx.fillRect(0,0,width,height);
    const count=width<760?54:88;
    for(let n=0;n<count;n++) {
      const p=n/count;
      ctx.beginPath();
      for(let s=0;s<=95;s++) {
        const x=(s/95)*width*1.35-width*.12;
        const wave=Math.sin(s/95*5.5+p*2.8+time*.19)*height*.18;
        const y=height*.05+p*height*1.1+wave+Math.sin(s/95*8-time*.12)*height*.075+(pointerY-.5)*p*22;
        if(!s)ctx.moveTo(x+(pointerX-.5)*25,y);else ctx.lineTo(x+(pointerX-.5)*25,y);
      }
      ctx.strokeStyle=`rgba(0,${150+Math.round(p*70)},${180+Math.round(p*60)},${.06+Math.sin(p*Math.PI)*.24})`;
      ctx.lineWidth=n%7===0?1.5:.65;ctx.stroke();
    }
    const shade=ctx.createLinearGradient(0,0,width,0);shade.addColorStop(0,'#010606bb');shade.addColorStop(.55,'#01060600');shade.addColorStop(1,'#01060622');ctx.fillStyle=shade;ctx.fillRect(0,0,width,height);
  }
  function animate(now) {
    if (!paused && visible && !document.hidden && now-frame>32) {time+=.032;draw();frame=now;}
    requestAnimationFrame(animate);
  }
  toggle.addEventListener('click',()=>{
    paused=!paused;toggle.setAttribute('aria-pressed',String(paused));toggle.textContent=paused?'Ativar animação':'Pausar animação';document.body.classList.toggle('paused',paused);
  });
  reduceMotion.addEventListener('change',()=>{paused=reduceMotion.matches;toggle.setAttribute('aria-pressed',String(paused));toggle.textContent=paused?'Ativar animação':'Pausar animação';document.body.classList.toggle('paused',paused);});
  canvas.parentElement.addEventListener('pointermove',e=>{pointerX=e.clientX/width;pointerY=e.clientY/height;},{passive:true});
  if('IntersectionObserver'in window)new IntersectionObserver(entries=>{visible=entries[0].isIntersecting;}).observe(canvas);
  window.addEventListener('resize',resize,{passive:true});
  resize();requestAnimationFrame(animate);
}
