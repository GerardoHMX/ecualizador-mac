/* Ecualizador para Mac · página de presentación (sin dependencias) */
(() => {
  'use strict';

  const PAGE_URL = 'https://gerardohmx.github.io/ecualizador-mac/';
  const SHARE_TEXT = 'Ecualizador para Mac: 10 bandas, EQ automático por género, surround, audio espacial 3D y LUFS. Gratis.';
  const REPO_API = 'https://api.github.com/repos/GerardoHMX/ecualizador-mac/releases/latest';
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

  // ---------------------------------------------------------------------------
  // Datos de la app (mismas ganancias que los presets de Ecualizador 1.2)
  // ---------------------------------------------------------------------------
  const FREQS = [31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
  const BAND_COLORS = ['#FF8A4C', '#F5C542', '#9BE15D', '#3DD6B5', '#4FB3FF', '#8C8CFF', '#D77BFF', '#FF6FA8', '#FFB86B', '#6EE7F0'];
  const PRESETS = [
    ['flat', 'Plano', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]],
    ['warm', 'Calidez + claridad', [3, 3.5, 2, -2, -0.5, 0, 2, 1, -0.5, 3]],
    ['dialog', 'Diálogos', [-2, -2, -1, 0, 0, 1, 4, 2, 0, 0]],
    ['rock', 'Rock', [4, 4, 2, -1.5, -1.5, -1, 1.5, 2.5, 2, 3]],
    ['pop', 'Pop', [2, 2.5, 1.5, -1, 0, 1, 2.5, 3, 1.5, 2.5]],
    ['edm', 'Electrónica', [6, 6, 3, -2, -2, -1, 0, 1, 2.5, 4]],
    ['hiphop', 'Hip-hop / Trap', [7, 6.5, 3, -1, -1.5, -1, 1, 2, 0.5, 2]],
    ['reggaeton', 'Reggaetón / Urbano', [5, 5, 2.5, -2, -1.5, -0.5, 2, 2.5, 2, 3]],
    ['regional', 'Regional mexicano', [3, 3, 1.5, -1, 0, 1, 2.5, 3, 1.5, 2]],
    ['salsa', 'Salsa / Tropical', [3, 3, 1.5, -1, 0, 1, 1.5, 2.5, 2.5, 2]],
    ['rnb', 'R&B / Soul', [4, 4, 2, 1, -0.5, -1, 1, 2, -0.5, 1.5]],
    ['jazz', 'Jazz', [2, 2.5, 2, 1.5, 0.5, -1, 0, 1, 2, 2.5]],
    ['classical', 'Clásica', [2, 1.5, 0.5, 0, 0, 0, -0.5, -1, 0.5, 2]],
    ['metal', 'Metal', [4, 4, 2, -2, -3, -2.5, 1, 3, 2, 2]],
    ['acoustic', 'Acústico / Folk', [1, 1, 1, -1.5, 0, 1, 1.5, 2, 2, 2.5]],
    ['blues', 'Blues', [2, 2, 2, 2, 1.5, 1, 1, 1.5, -0.5, 0]],
    ['country', 'Country', [1, 1, 0.5, -1, 0, 1, 2.5, 3, 2.5, 2]],
    ['reggae', 'Reggae', [5, 5, 3, 1, -1, -2, -1, 0, 1, 1]],
    ['lofi', 'Lo-fi / Chill', [2, 2, 2, 1.5, 0.5, 0, -1, -2, -2.5, -3]],
  ];
  const presetById = Object.fromEntries(PRESETS.map(p => [p[0], p]));

  // Respuesta en magnitud de 10 filtros de campana (RBJ, Q 1.41), igual que la app.
  const FS = 48000, Q = 1.41;
  function peakCoefs(f0, g) {
    const A = Math.pow(10, g / 40), w0 = 2 * Math.PI * f0 / FS, c = Math.cos(w0), s = Math.sin(w0), al = s / (2 * Q);
    const a0 = 1 + al / A;
    return [(1 + al * A) / a0, (-2 * c) / a0, (1 - al * A) / a0, (-2 * c) / a0, (1 - al / A) / a0];
  }
  function magDB(k, f) {
    const w = 2 * Math.PI * f / FS, c1 = Math.cos(w), s1 = Math.sin(w), c2 = Math.cos(2 * w), s2 = Math.sin(2 * w);
    const nr = k[0] + k[1] * c1 + k[2] * c2, ni = -(k[1] * s1 + k[2] * s2);
    const dr = 1 + k[3] * c1 + k[4] * c2, di = -(k[3] * s1 + k[4] * s2);
    return 10 * Math.log10((nr * nr + ni * ni) / (dr * dr + di * di));
  }
  function curve(gains, n = 220) {
    const ks = gains.map((g, i) => peakCoefs(FREQS[i], g));
    const out = [];
    for (let i = 0; i < n; i++) {
      const f = 20 * Math.pow(1000, i / (n - 1));
      out.push([f, ks.reduce((s, k) => s + magDB(k, f), 0)]);
    }
    return out;
  }
  const gainAt = (gains, f) => gains.reduce((s, g, i) => s + magDB(peakCoefs(FREQS[i], g), f), 0);

  // ---------------------------------------------------------------------------
  // Utilidades de canvas
  // ---------------------------------------------------------------------------
  function setupCanvas(cv) {
    const ctx = cv.getContext('2d');
    const fit = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      const r = cv.getBoundingClientRect();
      cv.width = Math.max(1, Math.round(r.width * dpr));
      cv.height = Math.max(1, Math.round(r.height * dpr));
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      cv._w = r.width; cv._h = r.height;
    };
    fit();
    new ResizeObserver(fit).observe(cv);
    return ctx;
  }
  /** Ejecuta `draw` sólo mientras el elemento está en pantalla. */
  function animateWhileVisible(el, draw) {
    let visible = false, raf = 0;
    const loop = t => { draw(t); if (visible) raf = requestAnimationFrame(loop); };
    new IntersectionObserver(([e]) => {
      visible = e.isIntersecting;
      cancelAnimationFrame(raf);
      if (visible) raf = requestAnimationFrame(loop);
    }, { rootMargin: '100px' }).observe(el);
    if (reduceMotion) requestAnimationFrame(t => draw(t));
  }
  const xOf = (f, x0, w) => x0 + w * Math.log10(f / 20) / 3;

  // Ruido determinista para el espectro simulado
  function smoothNoise(seed) {
    let s = seed;
    return () => { s = (s * 16807) % 2147483647; return s / 2147483647; };
  }

  // ---------------------------------------------------------------------------
  // Hero: espectro animado + curva que cambia de preset
  // ---------------------------------------------------------------------------
  (function hero() {
    const cv = $('#heroEq'); if (!cv) return;
    const ctx = setupCanvas(cv);
    const order = ['warm', 'jazz', 'edm', 'regional', 'rock', 'classical', 'hiphop', 'acoustic'];
    let idx = 0, from = presetById.warm[2].slice(), to = from.slice(), cur = from.slice(), t0 = 0;
    const N = 96, bars = new Float32Array(N), rnd = smoothNoise(7);
    const phases = Array.from({ length: N }, () => rnd() * Math.PI * 2);

    animateWhileVisible(cv, t => {
      const W = cv._w, H = cv._h;
      if (!t0) t0 = t;
      if (!reduceMotion && t - t0 > 3200) { idx = (idx + 1) % order.length; from = cur.slice(); to = presetById[order[idx]][2].slice(); t0 = t; }
      const k = clamp((t - t0) / 900, 0, 1), e = k < .5 ? 4 * k * k * k : 1 - Math.pow(-2 * k + 2, 3) / 2;
      cur = from.map((g, i) => g + (to[i] - g) * e);
      ctx.clearRect(0, 0, W, H);
      const pad = 8, w = W - pad * 2, mid = H * 0.5, R = 15;
      const yOf = db => mid - (db / R) * (H * 0.42);

      // Barras del espectro
      const bw = w / N;
      for (let i = 0; i < N; i++) {
        const f = 20 * Math.pow(1000, (i + 0.5) / N);
        const base = 0.62 - 0.32 * Math.log10(f / 20) / 3;
        const wob = reduceMotion ? 0.5 : 0.5 + 0.5 * Math.sin(t / 380 + phases[i]) * Math.sin(t / 970 + i * 0.3);
        const target = clamp(base * 0.75 + 0.16 * wob + gainAt(cur, f) / 45, 0.04, 0.85);
        bars[i] += (target - bars[i]) * 0.15;
        const h = bars[i] * H * 0.62;
        const g = ctx.createLinearGradient(0, H - h, 0, H);
        g.addColorStop(0, 'rgba(79,168,255,.55)'); g.addColorStop(1, 'rgba(79,168,255,.02)');
        ctx.fillStyle = g;
        ctx.fillRect(pad + i * bw + 1, H - h, Math.max(1, bw - 2), h);
      }
      // Línea de 0 dB
      ctx.strokeStyle = 'rgba(255,255,255,.08)'; ctx.lineWidth = 1;
      ctx.beginPath(); ctx.moveTo(pad, mid); ctx.lineTo(W - pad, mid); ctx.stroke();
      // Curva
      const pts = curve(cur, 160);
      ctx.beginPath();
      pts.forEach(([f, db], i) => { const x = xOf(f, pad, w), y = yOf(db); i ? ctx.lineTo(x, y) : ctx.moveTo(x, y); });
      const fillG = ctx.createLinearGradient(0, 0, 0, H);
      fillG.addColorStop(0, 'rgba(255,181,71,.25)'); fillG.addColorStop(1, 'rgba(255,181,71,0)');
      ctx.save(); ctx.lineTo(W - pad, mid); ctx.lineTo(pad, mid); ctx.closePath(); ctx.fillStyle = fillG; ctx.fill(); ctx.restore();
      ctx.beginPath();
      pts.forEach(([f, db], i) => { const x = xOf(f, pad, w), y = yOf(db); i ? ctx.lineTo(x, y) : ctx.moveTo(x, y); });
      ctx.strokeStyle = '#FFB547'; ctx.lineWidth = 3; ctx.shadowColor = 'rgba(255,181,71,.6)'; ctx.shadowBlur = 14; ctx.stroke(); ctx.shadowBlur = 0;
      // Puntos de las bandas
      FREQS.forEach((f, i) => {
        const x = xOf(f, pad, w), y = yOf(gainAt(cur, f));
        ctx.beginPath(); ctx.arc(x, y, 7, 0, Math.PI * 2); ctx.fillStyle = BAND_COLORS[i]; ctx.fill();
        ctx.lineWidth = 2; ctx.strokeStyle = '#0C0E12'; ctx.stroke();
      });
    });
  })();

  // ---------------------------------------------------------------------------
  // Demo 1: presets + simulación del modo automático
  // ---------------------------------------------------------------------------
  (function presetDemo() {
    const cv = $('#presetEq'), chipsBox = $('#presetChips'); if (!cv) return;
    const ctx = setupCanvas(cv);
    const nameEl = $('#presetName'), statusEl = $('#autoStatus');
    let from = presetById.warm[2].slice(), to = from.slice(), t0 = 0, cur = from.slice();
    let autoOn = true;

    const select = (id, byUser) => {
      const p = presetById[id];
      from = cur.slice(); to = p[2].slice(); t0 = performance.now();
      nameEl.textContent = p[1];
      $$('.chip', chipsBox).forEach(c => c.setAttribute('aria-pressed', String(c.dataset.id === id)));
      if (byUser && autoOn) {
        autoOn = false;
        statusEl.textContent = 'Elegiste un preset: el modo automático se apaga, igual que en la app.';
      }
    };
    PRESETS.forEach(([id, name]) => {
      const b = document.createElement('button');
      b.type = 'button'; b.className = 'chip'; b.dataset.id = id; b.textContent = name;
      b.setAttribute('aria-pressed', String(id === 'warm'));
      b.addEventListener('click', () => select(id, true));
      chipsBox.appendChild(b);
    });

    // Simulación de detecciones mientras nadie toca los presets
    const script = [
      ['jazz', 'Detectado: Jazz · saxofón, contrabajo'],
      ['regional', 'Detectado: Regional mexicano · acordeón, trompeta'],
      ['edm', 'Detectado: Electrónica · sub-bajo, sintetizador, ~126 BPM'],
      ['dialog', 'Detectado: Habla / diálogos · voz hablada'],
      ['classical', 'Detectado: Clásica · orquesta, violín'],
      ['rock', 'Detectado: Rock · guitarra eléctrica, batería'],
    ];
    let step = 0;
    const tick = () => {
      if (!autoOn) return;
      const [id, text] = script[step % script.length];
      statusEl.textContent = 'Escuchando…';
      setTimeout(() => { if (!autoOn) return; statusEl.textContent = text; select(id, false); }, 900);
      step++;
    };
    const io = new IntersectionObserver(([e]) => {
      if (e.isIntersecting && !io.timer) { tick(); io.timer = setInterval(tick, 4200); }
      if (!e.isIntersecting && io.timer) { clearInterval(io.timer); io.timer = 0; }
    }, { threshold: 0.3 });
    io.observe(cv);

    animateWhileVisible(cv, t => {
      const W = cv._w, H = cv._h;
      const k = clamp((t - t0) / 700, 0, 1), e = 1 - Math.pow(1 - k, 3);
      cur = from.map((g, i) => g + (to[i] - g) * e);
      ctx.clearRect(0, 0, W, H);
      const x0 = 34, x1 = W - 12, w = x1 - x0, top = 14, bot = H - 26, R = 12;
      const yOf = db => top + (bot - top) * (1 - (db + R) / (2 * R));
      ctx.font = '11px ' + getComputedStyle(document.body).getPropertyValue('--mono');
      ctx.fillStyle = '#8E97A6'; ctx.textAlign = 'right';
      [-12, -6, 0, 6, 12].forEach(db => {
        const y = yOf(db);
        ctx.strokeStyle = db === 0 ? '#2C333D' : '#171B21'; ctx.lineWidth = 1;
        ctx.beginPath(); ctx.moveTo(x0, y); ctx.lineTo(x1, y); ctx.stroke();
        ctx.fillText((db > 0 ? '+' : '') + db, x0 - 6, y + 4);
      });
      ctx.textAlign = 'center';
      FREQS.forEach(f => {
        const x = xOf(f, x0, w);
        ctx.strokeStyle = '#171B21'; ctx.beginPath(); ctx.moveTo(x, top); ctx.lineTo(x, bot); ctx.stroke();
        ctx.fillText(f >= 1000 ? (f / 1000) + 'k' : f, x, H - 8);
      });
      const pts = curve(cur, 180);
      const path = () => { ctx.beginPath(); pts.forEach(([f, db], i) => { const x = xOf(f, x0, w), y = yOf(db); i ? ctx.lineTo(x, y) : ctx.moveTo(x, y); }); };
      path(); ctx.lineTo(x1, yOf(0)); ctx.lineTo(x0, yOf(0)); ctx.closePath();
      const g = ctx.createLinearGradient(0, top, 0, bot); g.addColorStop(0, 'rgba(255,181,71,.22)'); g.addColorStop(1, 'rgba(255,181,71,.02)');
      ctx.fillStyle = g; ctx.fill();
      path(); ctx.strokeStyle = '#FFB547'; ctx.lineWidth = 2.5; ctx.stroke();
      FREQS.forEach((f, i) => {
        const x = xOf(f, x0, w), y = yOf(gainAt(cur, f));
        ctx.beginPath(); ctx.arc(x, y, 6.5, 0, Math.PI * 2); ctx.fillStyle = BAND_COLORS[i]; ctx.fill();
        ctx.lineWidth = 2; ctx.strokeStyle = '#090B0E'; ctx.stroke();
      });
    });
  })();

  // ---------------------------------------------------------------------------
  // Demo 2: entornos acústicos (ondas que rebotan y se apagan según la sala)
  // ---------------------------------------------------------------------------
  // ---------------------------------------------------------------------------
  // Cómo leer la gráfica: ejes, zonas y bandas (SVG interactivo)
  // ---------------------------------------------------------------------------
  (function graphGuide() {
    const svg = $('#guideSvg'), plot = $('#guidePlot'), readout = $('#guideReadout');
    if (!svg) return;
    const NS = 'http://www.w3.org/2000/svg';
    const mk = (tag, attrs, parent, text) => {
      const n = document.createElementNS(NS, tag);
      Object.entries(attrs).forEach(([k, v]) => n.setAttribute(k, v));
      if (text != null) n.textContent = text;
      (parent || svg).appendChild(n);
      return n;
    };
    const X0 = 78, X1 = 870, Y0 = 28, Y1 = 292, RANGE = 12;
    const W = X1 - X0, H = Y1 - Y0;
    const x = f => X0 + W * Math.log10(f / 20) / 3;
    const y = db => Y0 + H * (1 - (clamp(db, -RANGE, RANGE) + RANGE) / (2 * RANGE));
    const fOfX = px => 20 * Math.pow(1000, clamp((px - X0) / W, 0, 1));
    const gains = presetById.rock[2];
    const fmtF = f => f >= 1000 ? `${(f / 1000).toFixed(f >= 10000 ? 0 : 1)} kHz` : `${Math.round(f)} Hz`;
    // Las mismas 7 zonas de la sección «Las 7 zonas del sonido»
    const ZONES = [
      [20, 60, 'Subgraves', '#5B7CFF'], [60, 250, 'Graves', '#4FA8FF'], [250, 500, 'Medios bajos', '#3DD6B5'],
      [500, 2000, 'Medios', '#6FD99A'], [2000, 4000, 'Presencia', '#F5C542'], [4000, 6000, 'Claridad', '#FF8A4C'],
      [6000, 20000, 'Aire', '#FF6F91'],
    ];
    const zoneOf = f => ZONES.find(z => f >= z[0] && f < z[1]) || ZONES[ZONES.length - 1];

    // Zonas de frecuencia
    const gz = mk('g', { class: 'g-zone' });
    ZONES.forEach(([a, b, label, c], i) => {
      mk('rect', { x: x(a), y: Y0, width: x(b) - x(a), height: H, fill: c, 'fill-opacity': i % 2 ? 0.07 : 0.11 }, gz);
      // Zonas angostas: nombre en dos renglones para que quepa
      // y las muy angostas, un renglón más abajo para no encimarse con la vecina
      const words = x(b) - x(a) < 80 ? label.split(' ') : [label];
      const narrow = x(b) - x(a) < 60 && words.length === 1;
      const t = mk('text', { x: (x(a) + x(b)) / 2, y: Y0 + (narrow ? 34 : 18), 'text-anchor': 'middle', 'font-size': 12, fill: c }, gz);
      words.forEach((w, k) => mk('tspan', { x: (x(a) + x(b)) / 2, dy: k ? 14 : 0 }, t, w));
    });

    // Áreas de refuerzo / atenuación (eje vertical)
    const ga = mk('g', { class: 'g-yarea' });
    mk('rect', { x: X0, y: Y0, width: W, height: y(0) - Y0, fill: '#6FD99A', 'fill-opacity': 0.08 }, ga);
    mk('rect', { x: X0, y: y(0), width: W, height: Y1 - y(0), fill: '#FF5F57', 'fill-opacity': 0.07 }, ga);
    mk('text', { x: X1 - 10, y: Y0 + 40, 'text-anchor': 'end', 'font-size': 14, fill: '#6FD99A', 'font-weight': 600 }, ga, '↑ Refuerza');
    mk('text', { x: X1 - 10, y: Y1 - 14, 'text-anchor': 'end', 'font-size': 14, fill: '#FF5F57', 'font-weight': 600 }, ga, '↓ Atenúa');
    mk('text', { x: X0 + 10, y: y(0) - 8, 'font-size': 12, fill: '#E7EAF0' }, ga, '0 dB = sonido original');

    // Rejilla y ejes
    const grid = mk('g', { stroke: '#1F242C', 'stroke-width': 1 });
    [50, 100, 200, 500, 1000, 2000, 5000, 10000].forEach(f => mk('line', { x1: x(f), x2: x(f), y1: Y0, y2: Y1 }, grid));
    for (let d = -RANGE; d <= RANGE; d += 6) mk('line', { x1: X0, x2: X1, y1: y(d), y2: y(d), stroke: d === 0 ? '#3A414D' : '#1F242C' }, grid);
    mk('rect', { x: X0, y: Y0, width: W, height: H, fill: 'none', stroke: '#2A303A' });
    const gx = mk('g', { class: 'g-xaxis' });
    [[20, '20'], [50, '50'], [100, '100'], [200, '200'], [500, '500'], [1000, '1k'], [2000, '2k'], [5000, '5k'], [10000, '10k'], [20000, '20k']]
      .forEach(([f, t], i, arr) => mk('text', { x: x(f), y: Y1 + 22, 'font-size': 12, 'text-anchor': i === 0 ? 'start' : (i === arr.length - 1 ? 'end' : 'middle') }, gx, t));
    mk('text', { class: 'g-xtitle', x: (X0 + X1) / 2, y: Y1 + 52, 'text-anchor': 'middle', 'font-size': 14 }, gx, 'Frecuencia (Hz)  ·  grave ← → agudo');
    const gy = mk('g', { class: 'g-yaxis' });
    for (let d = -RANGE; d <= RANGE; d += 6) mk('text', { x: X0 - 10, y: y(d) + 4, 'text-anchor': 'end', 'font-size': 12 }, gy, d > 0 ? `+${d}` : `${d}`);
    mk('text', { class: 'g-ytitle', x: 22, y: (Y0 + Y1) / 2, 'text-anchor': 'middle', 'font-size': 14, transform: `rotate(-90 22 ${(Y0 + Y1) / 2})` }, gy, 'Ganancia (dB)');

    // Campana de una banda y su ancho (Q), para la parte «Bandas»
    const gb = mk('g', { class: 'g-bell' });
    const bi = 1, bf = FREQS[bi], bg = gains[bi];
    const bk = peakCoefs(bf, bg);
    let d = `M ${x(20)} ${y(0)}`;
    for (let i = 0; i <= 160; i++) { const f = 20 * Math.pow(1000, i / 160); d += ` L ${x(f)} ${y(magDB(bk, f))}`; }
    mk('path', { d: d + ` L ${x(20000)} ${y(0)} Z`, fill: BAND_COLORS[bi], 'fill-opacity': 0.18, stroke: BAND_COLORS[bi], 'stroke-dasharray': '4 4' }, gb);
    const bw = 2 / Math.LN2 * Math.asinh(1 / (2 * Q));
    const fl = bf * Math.pow(2, -bw / 2), fh = bf * Math.pow(2, bw / 2), yb = y(bg / 2);
    mk('path', { d: `M ${x(fl)} ${yb - 6} V ${yb} H ${x(fh)} V ${yb - 6}`, fill: 'none', stroke: '#E7EAF0', 'stroke-width': 1.5 }, gb);
    mk('text', { x: (x(fl) + x(fh)) / 2, y: yb + 20, 'text-anchor': 'middle', 'font-size': 13, fill: '#E7EAF0' }, gb, `Ancho (Q ${Q})`);
    mk('text', { x: x(bf), y: y(bg) - 26, 'text-anchor': 'middle', 'font-size': 13, fill: '#E7EAF0' }, gb, `Banda ${bi + 1} · ${fmtF(bf)} · +${bg} dB`);

    // Curva total y bandas
    const pts = curve(gains, 260);
    const line = pts.map(([f, db], i) => `${i ? 'L' : 'M'} ${x(f).toFixed(1)} ${y(db).toFixed(1)}`).join(' ');
    mk('path', { d: `${line} L ${x(20000)} ${y(0)} L ${x(20)} ${y(0)} Z`, fill: '#FFB547', 'fill-opacity': 0.10 });
    mk('path', { d: line, fill: 'none', stroke: '#FFB547', 'stroke-width': 3, 'stroke-linejoin': 'round' });
    const gn = mk('g', {});
    FREQS.forEach((f, i) => {
      const n = mk('g', { class: 'g-node' }, gn);
      mk('circle', { cx: x(f), cy: y(gains[i]), r: 11, fill: BAND_COLORS[i], stroke: '#090B0E', 'stroke-width': 2 }, n);
      mk('text', { x: x(f), y: y(gains[i]) + 4, 'text-anchor': 'middle', 'font-size': 11, 'font-weight': 700, fill: '#0B0D10', style: 'font-family: var(--font)' }, n, i + 1);
    });

    // Lectura bajo el cursor
    const cursor = mk('g', { opacity: 0, 'pointer-events': 'none' });
    const cl = mk('line', { y1: Y0, y2: Y1, stroke: '#E7EAF0', 'stroke-opacity': 0.5, 'stroke-dasharray': '3 3' }, cursor);
    const cd = mk('circle', { r: 5, fill: '#FFB547', stroke: '#E7EAF0', 'stroke-width': 2 }, cursor);
    const idle = 'Pasa el cursor por la gráfica';
    const read = e => {
      const r = svg.getBoundingClientRect();
      const px = (e.clientX - r.left) * 900 / r.width;  // viewBox de 900 de ancho
      if (px < X0 || px > X1) return;
      const f = fOfX(px), g = gainAt(gains, f), z = zoneOf(f);
      cl.setAttribute('x1', px); cl.setAttribute('x2', px);
      cd.setAttribute('cx', px); cd.setAttribute('cy', y(g));
      cursor.setAttribute('opacity', 1);
      const verb = Math.abs(g) < 0.3 ? 'sin cambio' : (g > 0 ? 'se refuerza' : 'se atenúa');
      readout.innerHTML = `<b>${fmtF(f)}</b> · ${z[2].toLowerCase()} · <b>${g >= 0 ? '+' : ''}${g.toFixed(1)} dB</b> (${verb})`;
    };
    svg.addEventListener('pointermove', read);
    svg.addEventListener('pointerdown', read);
    svg.addEventListener('pointerleave', () => { cursor.setAttribute('opacity', 0); readout.textContent = idle; });

    // Partes: botones y tarjetas
    const setPart = part => {
      plot.dataset.part = part;
      $$('.guide-tab').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.part === part)));
      $$('.guide-card').forEach(c => c.classList.toggle('active', c.dataset.part === part));
    };
    $$('.guide-tab').forEach(b => b.addEventListener('click', () => setPart(b.dataset.part)));
    $$('.guide-card').forEach(c => {
      c.addEventListener('click', () => setPart(c.dataset.part));
      c.addEventListener('mouseenter', () => setPart(c.dataset.part));
    });
    setPart('x');
  })();

  // ---------------------------------------------------------------------------
  // Las 7 zonas del sonido: mini gráficas, barra que lleva a cada zona y «Escuchar»
  // ---------------------------------------------------------------------------
  (function zones() {
    const cards = $$('.zone-card');
    if (!cards.length) return;
    const NS = 'http://www.w3.org/2000/svg';
    const el = (tag, attrs, parent) => {
      const n = document.createElementNS(NS, tag);
      Object.entries(attrs).forEach(([k, v]) => n.setAttribute(k, v));
      parent.appendChild(n);
      return n;
    };

    // Mini gráfica: todo el espectro con la zona resaltada y una campana encima
    $$('.zone-mini').forEach(svg => {
      const lo = +svg.dataset.lo, hi = +svg.dataset.hi, c = getComputedStyle(svg.closest('.zone-card')).getPropertyValue('--c').trim();
      const X0 = 4, X1 = 256, B = 46, T = 8;
      const xf = f => X0 + (X1 - X0) * Math.log10(f / 20) / 3;
      el('rect', { x: X0, y: T, width: X1 - X0, height: B - T, rx: 6, fill: '#0F1216' }, svg);
      [100, 1000, 10000].forEach(f => el('line', { x1: xf(f), x2: xf(f), y1: T, y2: B, stroke: '#1F242C' }, svg));
      el('rect', { x: xf(lo), y: T, width: xf(hi) - xf(lo), height: B - T, fill: c, 'fill-opacity': 0.18 }, svg);
      const mid = Math.sqrt(lo * hi), sig = Math.max(Math.log10(hi / lo) / 2.2, 0.08);
      let d = `M ${X0} ${B}`;
      for (let i = 0; i <= 120; i++) {
        const f = 20 * Math.pow(1000, i / 120), g = Math.exp(-Math.pow(Math.log10(f / mid) / sig, 2) / 2);
        d += ` L ${xf(f).toFixed(1)} ${(B - g * (B - T - 6)).toFixed(1)}`;
      }
      el('path', { d: d + ` L ${X1} ${B} Z`, fill: c, 'fill-opacity': 0.35, stroke: c, 'stroke-width': 2 }, svg);
      [[20, '20'], [200, '200'], [2000, '2k'], [20000, '20k']].forEach(([f, t], i, a) => {
        const n = el('text', { x: xf(f), y: 60, 'font-size': 10, fill: '#8E97A6', 'text-anchor': i === 0 ? 'start' : (i === a.length - 1 ? 'end' : 'middle'), 'font-family': 'ui-monospace, Menlo, monospace' }, svg);
        n.textContent = t;
      });
    });

    // Barra superior: lleva a la tarjeta y la resalta
    $$('.zone-seg').forEach(seg => seg.addEventListener('click', () => {
      const card = $(`#zona-${seg.dataset.zone}`);
      $$('.zone-seg').forEach(s => s.classList.toggle('on', s === seg));
      card.scrollIntoView({ behavior: reduceMotion ? 'auto' : 'smooth', block: 'center' });
      card.classList.remove('flash'); void card.offsetWidth; card.classList.add('flash');
      setTimeout(() => card.classList.remove('flash'), 1800);
    }));

    // Escuchar: ruido rosa filtrado a la zona, unos segundos y con volumen moderado
    let ctx = null, current = null;
    const pinkNoise = ac => {
      const len = ac.sampleRate * 2, buf = ac.createBuffer(1, len, ac.sampleRate), d = buf.getChannelData(0);
      let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0;
      for (let i = 0; i < len; i++) {
        const w = Math.random() * 2 - 1;
        b0 = 0.99886 * b0 + w * 0.0555179; b1 = 0.99332 * b1 + w * 0.0750759; b2 = 0.969 * b2 + w * 0.153852;
        b3 = 0.8665 * b3 + w * 0.3104856; b4 = 0.55 * b4 + w * 0.5329522; b5 = -0.7616 * b5 - w * 0.016898;
        d[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.11; b6 = w * 0.115926;
      }
      return buf;
    };
    const stop = () => {
      if (!current) return;
      const { src, gain, btn, timer } = current;
      clearTimeout(timer);
      const t = ctx.currentTime;
      gain.gain.cancelScheduledValues(t); gain.gain.setValueAtTime(gain.gain.value, t); gain.gain.linearRampToValueAtTime(0, t + 0.12);
      src.stop(t + 0.15);
      btn.classList.remove('playing'); btn.innerHTML = '<span aria-hidden="true">▶</span> Escuchar';
      current = null;
    };
    $$('.zone-play').forEach(btn => btn.addEventListener('click', () => {
      const same = current && current.btn === btn;
      stop();
      if (same) return;
      ctx = ctx || new (window.AudioContext || window.webkitAudioContext)();
      if (ctx.state === 'suspended') ctx.resume();
      const lo = +btn.dataset.lo, hi = +btn.dataset.hi;
      const src = ctx.createBufferSource(); src.buffer = pinkNoise(ctx); src.loop = true;
      let node = src;
      // Dos pasa-altos y dos pasa-bajos en cascada: bordes de la zona bien definidos
      [['highpass', lo], ['highpass', lo], ['lowpass', hi], ['lowpass', hi]].forEach(([type, f]) => {
        const bq = ctx.createBiquadFilter(); bq.type = type; bq.frequency.value = Math.min(f, ctx.sampleRate * 0.45); bq.Q.value = 0.71;
        node.connect(bq); node = bq;
      });
      // El ruido rosa tiene la misma energía por octava: las zonas angostas se compensan para sonar parejas
      const octaves = Math.log2(hi / lo), level = 0.5 / Math.sqrt(Math.max(octaves, 0.5));
      const gain = ctx.createGain(); gain.gain.value = 0;
      node.connect(gain).connect(ctx.destination);
      const t = ctx.currentTime;
      gain.gain.linearRampToValueAtTime(level, t + 0.15);
      src.start();
      btn.classList.add('playing'); btn.innerHTML = '<span aria-hidden="true">■</span> Detener';
      current = { src, gain, btn, timer: setTimeout(stop, 4000) };
    }));
  })();

  (function roomDemo() {
    const cv = $('#roomCanvas'), chipsBox = $('#envChips'); if (!cv) return;
    const ctx = setupCanvas(cv);
    // tamaño relativo de la sala, tiempo de reverberación (s, medido en la app), pre-retardo (ms), con paredes
    const ENVS = [
      ['Sala de estar', 0.42, 0.34, 6, true], ['Estudio', 0.36, 0.17, 4, true], ['Club', 0.6, 0.87, 14, true],
      ['Sala de conciertos', 0.78, 2.6, 24, true], ['Cine', 0.72, 1.45, 18, true], ['Catedral', 0.96, 6.7, 40, true],
      ['Estadio', 1.0, 3.8, 70, false], ['Anfiteatro', 0.9, 1.15, 60, false],
    ];
    let env = ENVS[3];
    ENVS.forEach(e => {
      const b = document.createElement('button');
      b.type = 'button'; b.className = 'chip'; b.textContent = e[0];
      b.setAttribute('aria-pressed', String(e === env));
      b.addEventListener('click', () => {
        env = e; $('#envName').textContent = e[0]; waves.length = 0; last = 0;
        $$('.chip', chipsBox).forEach(c => c.setAttribute('aria-pressed', String(c === b)));
      });
      chipsBox.appendChild(b);
    });
    const waves = []; let last = 0;
    animateWhileVisible(cv, t => {
      const W = cv._w, H = cv._h, cx = W / 2, cy = H / 2;
      ctx.clearRect(0, 0, W, H);
      const [, size, rt, pre, walls] = env;
      const rw = (W * 0.42 + W * 0.5 * size) / 2, rh = (H * 0.42 + H * 0.46 * size) / 2;
      // Sala
      ctx.save();
      ctx.setLineDash(walls ? [] : [6, 6]);
      ctx.strokeStyle = walls ? 'rgba(79,168,255,.55)' : 'rgba(79,168,255,.3)'; ctx.lineWidth = 2;
      ctx.strokeRect(cx - rw, cy - rh, rw * 2, rh * 2);
      ctx.restore();
      // Pulsos
      if (!reduceMotion && t - last > 1500) { waves.push(t); last = t; }
      if (reduceMotion && !waves.length) waves.push(t - 400);
      const speed = 110 + 60 * size;  // px/s
      ctx.save();
      ctx.beginPath(); ctx.rect(cx - rw, cy - rh, rw * 2, rh * 2); ctx.clip();
      for (let i = waves.length - 1; i >= 0; i--) {
        const age = (t - waves[i]) / 1000;
        const life = Math.max(0.6, rt * 1.1);
        if (age > life) { waves.splice(i, 1); continue; }
        const decay = Math.pow(1 - age / life, 2);
        // Directo
        const r = age * speed;
        ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2);
        ctx.strokeStyle = `rgba(255,181,71,${0.85 * decay})`; ctx.lineWidth = 2.5; ctx.stroke();
        // Reflexiones: ecos virtuales en las paredes (sólo si hay paredes)
        if (walls) {
          const echoes = [[cx - 2 * rw, cy], [cx + 2 * rw, cy], [cx, cy - 2 * rh], [cx, cy + 2 * rh]];
          echoes.forEach(([ex, ey]) => {
            ctx.beginPath(); ctx.arc(ex, ey, r, 0, Math.PI * 2);
            ctx.strokeStyle = `rgba(79,168,255,${0.8 * decay})`; ctx.lineWidth = 2; ctx.stroke();
          });
        } else {
          const er = Math.max(0, age - pre / 1000 * 6) * speed;
          if (er > 0) { ctx.beginPath(); ctx.arc(cx, cy, er, 0, Math.PI * 2); ctx.strokeStyle = `rgba(79,168,255,${0.35 * decay})`; ctx.lineWidth = 1.5; ctx.stroke(); }
        }
      }
      ctx.restore();
      // Oyente
      ctx.beginPath(); ctx.arc(cx, cy, 9, 0, Math.PI * 2); ctx.fillStyle = '#C9D0DB'; ctx.fill();
      ctx.font = '12px ' + getComputedStyle(document.body).getPropertyValue('--mono');
      ctx.fillStyle = '#8E97A6'; ctx.textAlign = 'left';
      ctx.fillText(`Reverberación ≈ ${rt < 1 ? rt.toFixed(2) : rt.toFixed(1)} s · pre-retardo ${pre} ms`, 12, H - 12);
    });
  })();

  // ---------------------------------------------------------------------------
  // Demo 3: audio espacial (vista superior)
  // ---------------------------------------------------------------------------
  (function spatialDemo() {
    const svg = $('#spatialSvg'); if (!svg) return;
    const NS = 'http://www.w3.org/2000/svg';
    const az = $('#az'), el = $('#el'), dp = $('#dp');
    const cx = 160, cy = 120;
    const rings = $('#rings', svg), rays = $('#rays', svg), spk = $('#speakers', svg);
    [40, 70, 100].forEach(r => {
      const c = document.createElementNS(NS, 'circle');
      c.setAttribute('cx', cx); c.setAttribute('cy', cy); c.setAttribute('r', r);
      c.setAttribute('fill', 'none'); c.setAttribute('stroke', '#1F242C'); c.setAttribute('stroke-dasharray', '4 5');
      rings.appendChild(c);
    });
    const mk = (tag, attrs, parent) => { const n = document.createElementNS(NS, tag); Object.entries(attrs).forEach(([k, v]) => n.setAttribute(k, v)); parent.appendChild(n); return n; };
    const lines = [0, 1].map(() => mk('line', { stroke: 'rgba(111,217,154,.4)', 'stroke-width': 1.5 }, rays));
    const waves = [0, 1].map(() => mk('circle', { fill: 'none', stroke: '#6FD99A', 'stroke-width': 1.5 }, spk));
    const dots = [0, 1].map(() => mk('circle', { fill: '#6FD99A' }, spk));
    let state = {};
    const update = () => {
      const a = +az.value, e = +el.value, d = +dp.value / 100;
      $('#azOut').textContent = `±${a}°`;
      $('#elOut').textContent = (e > 0 ? '+' : '') + e + '°';
      $('#dpOut').textContent = `${Math.round(d * 100)} %`;
      const r = 42 + 60 * d, size = 7 + 4 * (e / 45);
      state = { a, e, d, r, size };
      [-1, 1].forEach((s, i) => {
        const rad = s * a * Math.PI / 180;
        const x = cx + r * Math.sin(rad), y = cy - r * Math.cos(rad) - e * 0.35;
        lines[i].setAttribute('x1', cx); lines[i].setAttribute('y1', cy); lines[i].setAttribute('x2', x); lines[i].setAttribute('y2', y);
        dots[i].setAttribute('cx', x); dots[i].setAttribute('cy', y); dots[i].setAttribute('r', size);
        waves[i].setAttribute('cx', x); waves[i].setAttribute('cy', y);
      });
    };
    [az, el, dp].forEach(i => i.addEventListener('input', update));
    update();
    animateWhileVisible(svg, t => {
      const p = reduceMotion ? 0.4 : (t % 1400) / 1400;
      waves.forEach(w => { w.setAttribute('r', state.size + p * 22); w.setAttribute('opacity', (1 - p) * 0.8); });
    });
  })();

  // ---------------------------------------------------------------------------
  // Scroll: navegación, parallax, inclinación de la captura y pasos
  // ---------------------------------------------------------------------------
  const nav = $('#nav');
  const layers = $$('[data-speed]').map(el => ({ el, speed: +el.dataset.speed, host: el.closest('section') || document.body }));
  const tilt = $('#tilt'), showcase = $('#app');
  const stepsBox = $('#steps'), steps = $$('.step');

  let ticking = false;
  function onScroll() {
    ticking = false;
    const y = window.scrollY, vh = window.innerHeight;
    nav.classList.toggle('scrolled', y > 10);
    if (reduceMotion) return;

    for (const l of layers) {
      const top = l.host.offsetTop;
      if (y + vh < top - 200 || y > top + l.host.offsetHeight + 200) continue;
      l.el.style.transform = `translate3d(0, ${((y - top) * l.speed).toFixed(1)}px, 0)`;
    }
    if (tilt && showcase) {
      const r = showcase.getBoundingClientRect();
      const p = clamp((vh * 0.95 - r.top) / (vh * 0.75), 0, 1);
      const e = 1 - Math.pow(1 - p, 2);
      tilt.style.setProperty('--rx', `${(24 * (1 - e)).toFixed(2)}deg`);
      tilt.style.setProperty('--sc', (0.9 + 0.1 * e).toFixed(3));
      tilt.style.setProperty('--shine', (0.6 * (1 - e)).toFixed(2));
    }
    if (stepsBox) {
      const r = stepsBox.getBoundingClientRect();
      stepsBox.style.setProperty('--progress', clamp((vh * 0.55 - r.top) / r.height, 0, 1).toFixed(3));
      steps.forEach(s => s.classList.toggle('active', s.getBoundingClientRect().top < vh * 0.6));
    }
  }
  window.addEventListener('scroll', () => { if (!ticking) { ticking = true; requestAnimationFrame(onScroll); } }, { passive: true });
  window.addEventListener('resize', onScroll);
  onScroll();
  if (reduceMotion) steps.forEach(s => s.classList.add('active'));

  // Aparición de elementos
  const revealIO = new IntersectionObserver(entries => {
    entries.forEach(e => { if (e.isIntersecting) { e.target.classList.add('in'); revealIO.unobserve(e.target); } });
  }, { threshold: 0.12, rootMargin: '0px 0px -40px 0px' });
  $$('.reveal').forEach(el => revealIO.observe(el));

  // Parallax con el puntero sobre la captura
  if (!reduceMotion && tilt && window.matchMedia('(pointer: fine)').matches) {
    tilt.addEventListener('pointermove', e => {
      const r = tilt.getBoundingClientRect();
      const px = (e.clientX - r.left) / r.width - 0.5, py = (e.clientY - r.top) / r.height - 0.5;
      tilt.style.translate = `${(px * 8).toFixed(1)}px ${(py * 8).toFixed(1)}px`;
    });
    tilt.addEventListener('pointerleave', () => { tilt.style.translate = ''; });
  }

  // ---------------------------------------------------------------------------
  // Compartir
  // ---------------------------------------------------------------------------
  const toast = $('#toast');
  let toastTimer = 0;
  const showToast = msg => {
    toast.textContent = msg; toast.classList.add('show');
    clearTimeout(toastTimer); toastTimer = setTimeout(() => toast.classList.remove('show'), 2200);
  };
  const url = encodeURIComponent(PAGE_URL), text = encodeURIComponent(SHARE_TEXT);
  const NETS = {
    whatsapp: `https://wa.me/?text=${text}%20${url}`,
    x: `https://twitter.com/intent/tweet?text=${text}&url=${url}`,
    facebook: `https://www.facebook.com/sharer/sharer.php?u=${url}`,
    linkedin: `https://www.linkedin.com/sharing/share-offsite/?url=${url}`,
    telegram: `https://t.me/share/url?url=${url}&text=${text}`,
    email: `mailto:?subject=${encodeURIComponent('Ecualizador para Mac')}&body=${text}%0A%0A${url}`,
  };
  $$('[data-net]').forEach(a => { a.href = NETS[a.dataset.net]; });

  async function copyLink() {
    try {
      await navigator.clipboard.writeText(PAGE_URL);
    } catch {
      const input = $('#shareUrl'); input.value = PAGE_URL; input.select(); document.execCommand('copy');
    }
    showToast('Enlace copiado');
  }
  $$('[data-copy]').forEach(b => b.addEventListener('click', copyLink));

  const sheet = $('#shareSheet');
  let lastFocus = null;
  const openSheet = () => {
    lastFocus = document.activeElement;
    $('#shareUrl').value = PAGE_URL;
    sheet.hidden = false;
    $('[data-close]', sheet).focus();
  };
  const closeSheet = () => { sheet.hidden = true; if (lastFocus) lastFocus.focus(); };
  $$('[data-share]').forEach(b => b.addEventListener('click', async () => {
    if (navigator.share) {
      try { await navigator.share({ title: 'Ecualizador para Mac', text: SHARE_TEXT, url: PAGE_URL }); return; }
      catch (err) { if (err && err.name === 'AbortError') return; }
    }
    openSheet();
  }));
  $('[data-close]', sheet).addEventListener('click', closeSheet);
  sheet.addEventListener('click', e => { if (e.target === sheet) closeSheet(); });
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && !sheet.hidden) closeSheet(); });

  // ---------------------------------------------------------------------------
  // Versión publicada (se lee del último release; si falla, queda el texto fijo)
  // ---------------------------------------------------------------------------
  fetch(REPO_API, { headers: { Accept: 'application/vnd.github+json' } })
    .then(r => (r.ok ? r.json() : Promise.reject()))
    .then(rel => {
      const dmg = (rel.assets || []).find(a => a.name.endsWith('.dmg'));
      const version = (rel.tag_name || '').replace(/^v/, '');
      const date = rel.published_at ? new Date(rel.published_at).toLocaleDateString('es-MX', { day: 'numeric', month: 'long', year: 'numeric' }) : '';
      const size = dmg ? `${(dmg.size / 1048576).toFixed(1)} MB` : '';
      const meta = $('[data-release-meta]');
      if (meta && version) meta.textContent = `Versión ${version}` + (size ? ` · .dmg de ${size}` : '') + (date ? ` · ${date}` : '');
      if (dmg) $$('[data-download]').forEach(a => { a.href = dmg.browser_download_url; });
    })
    .catch(() => {});
})();
