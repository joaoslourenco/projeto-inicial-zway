// Efeito de "campo de luz" do hero da landing (mesma lógica de ../app.js), isolado em um módulo
// para a tela de login não precisar carregar o app.js inteiro. Respeita "reduzir movimento".

export function iniciarFluxo(canvas, area) {
  const ctx = canvas.getContext('2d');
  if (!ctx) return () => {};
  const reduzir = window.matchMedia('(prefers-reduced-motion: reduce)');
  let largura = 0, altura = 0, px = .5, py = .5, tempo = 0, ultimo = 0, visivel = true, pausado = reduzir.matches, ativo = true, raf = 0;

  function ajustar() {
    const caixa = canvas.getBoundingClientRect();
    largura = caixa.width; altura = caixa.height;
    if (!largura || !altura) return;
    const razao = Math.min(window.devicePixelRatio || 1, 1.5);
    canvas.width = Math.round(largura * razao); canvas.height = Math.round(altura * razao);
    ctx.setTransform(razao, 0, 0, razao, 0, 0);
    desenhar();
  }
  function desenhar() {
    ctx.clearRect(0, 0, largura, altura);
    const brilho = ctx.createRadialGradient(largura * .72, altura * .7, 0, largura * .65, altura * .62, largura * .8);
    brilho.addColorStop(0, '#006678'); brilho.addColorStop(.43, '#00313a'); brilho.addColorStop(1, '#020808');
    ctx.fillStyle = brilho; ctx.fillRect(0, 0, largura, altura);
    const total = largura < 760 ? 54 : 88;
    for (let n = 0; n < total; n++) {
      const p = n / total;
      ctx.beginPath();
      for (let s = 0; s <= 95; s++) {
        const x = (s / 95) * largura * 1.35 - largura * .12;
        const onda = Math.sin(s / 95 * 5.5 + p * 2.8 + tempo * .19) * altura * .18;
        const y = altura * .05 + p * altura * 1.1 + onda + Math.sin(s / 95 * 8 - tempo * .12) * altura * .075 + (py - .5) * p * 22;
        if (!s) ctx.moveTo(x + (px - .5) * 25, y); else ctx.lineTo(x + (px - .5) * 25, y);
      }
      ctx.strokeStyle = `rgba(0,${150 + Math.round(p * 70)},${180 + Math.round(p * 60)},${.06 + Math.sin(p * Math.PI) * .24})`;
      ctx.lineWidth = n % 7 === 0 ? 1.5 : .65;
      ctx.stroke();
    }
    const sombra = ctx.createLinearGradient(0, 0, largura, 0);
    sombra.addColorStop(0, '#010606bb'); sombra.addColorStop(.55, '#01060600'); sombra.addColorStop(1, '#01060622');
    ctx.fillStyle = sombra; ctx.fillRect(0, 0, largura, altura);
  }
  function quadro(agora) {
    if (!ativo) return;
    if (!canvas.isConnected) { parar(); return; } // a tela de login saiu da página
    if (!pausado && visivel && !document.hidden && agora - ultimo > 32) { tempo += .032; desenhar(); ultimo = agora; }
    raf = requestAnimationFrame(quadro);
  }
  const mover = e => { const c = canvas.getBoundingClientRect(); px = (e.clientX - c.left) / (c.width || 1); py = (e.clientY - c.top) / (c.height || 1); };
  const mudouPreferencia = () => { pausado = reduzir.matches; };
  const observador = 'IntersectionObserver' in window ? new IntersectionObserver(e => { visivel = e[0].isIntersecting; }) : null;

  area.addEventListener('pointermove', mover, { passive: true });
  reduzir.addEventListener('change', mudouPreferencia);
  window.addEventListener('resize', ajustar, { passive: true });
  observador?.observe(canvas);
  ajustar();
  raf = requestAnimationFrame(quadro);

  // Controle devolvido para o botão "pausar animação". Retorna a função de limpeza.
  function parar() { ativo = false; cancelAnimationFrame(raf); window.removeEventListener('resize', ajustar); reduzir.removeEventListener('change', mudouPreferencia); observador?.disconnect(); }
  const limpar = parar;
  limpar.alternar = () => { pausado = !pausado; return pausado; };
  limpar.pausado = () => pausado;
  return limpar;
}
