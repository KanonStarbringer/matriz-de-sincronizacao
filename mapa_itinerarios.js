// Carta com o itinerário de cada meio, a partir de uma instância (.toml) e de uma solução ("s i j t t2 tipo").
// Símbolos MIL-STD-2525E desenhados pelo milsymbol 3 (SIDC numérico, versão 13): navios = superfície/amigo,
// bases = instalação terrestre "Sea Port/Naval Base". Áreas: linha fechada com limites APROXIMADOS (o modelo só usa o ponto).
// Uso: MAPA_DEPS=<pasta com node_modules> node mapa_itinerarios.js <instancia.toml> <solucao.txt> <saida sem extensão> "<título>"
// Dependências (instalar fora do cofre): npm i milsymbol d3-geo topojson-client world-atlas smol-toml @resvg/resvg-js
// Gera <saida>.svg, <saida>.png e <saida>.pdf (vetorial, via Edge headless). As setas vão pelo mar (pontos de passagem WP); o modelo usa a distância ortodrômica.
const fs = require("fs"), path = require("path");
const req = require("module").createRequire(path.join(process.env.MAPA_DEPS || ".", "x.js"));
const d3 = req("d3-geo"), topo = req("topojson-client"), ms = req("milsymbol"), TOML = req("smol-toml");
const { Resvg } = req("@resvg/resvg-js");
const [arqInst, arqSol, saida, titulo] = process.argv.slice(2);

// ---- instância: mesma ordem de locais de instancia.jl (bases, áreas, origens no mar)
const d = TOML.parse(fs.readFileSync(arqInst, "utf8"));
const locais = [...d.base.map(x => ({ ...x, tipo: "base" })), ...d.area.map(x => ({ ...x, tipo: "area" }))];
const meios = d.meio.map(m => ({
  nome: m.nome,
  origem: m.origem ? locais.findIndex(l => l.nome === m.origem)
    : locais.push({ nome: "Origem " + m.nome, lat: m.lat, lon: m.lon, tipo: "origem" }) - 1,
}));
const linhas = fs.readFileSync(arqSol, "utf8").split(/\r?\n/);
const W = (linhas[0].match(/objetivo=([\d.]+)/) || [])[1];
const transitos = linhas.filter(l => l.trim() && !l.startsWith("#")).map(l => l.trim().split(/\s+/))
  .filter(c => c[5] === "transito").map(c => ({ s: c[0] - 1, i: c[1] - 1, j: c[2] - 1 }));

// ---- classes: prefixo do nome → entidade 2525E (símbolo 30, mar), traço da seta, letra do código
const CLASSES = [["NaPaOc", "120502", "1.5 3", "O", "navio-patrulha oceânico"], ["NPa", "120501", "5 3", "P", "navio-patrulha"],
  ["Fragata", "120204", "", "F", "fragata"], ["Corveta", "120205", "10 4", "C", "corveta"]];
const CORES = ["#257de0", "#f47230", "#008a17", "#e24d8b", "#6a4ce2", "#191919"]; // ordem fixa por meio
meios.forEach((m, s) => {
  const c = CLASSES.find(k => m.nome.startsWith(k[0])) || ["", "120000", "", "M", "navio"];
  Object.assign(m, { sidc: "1303300000" + c[1] + "0000", traco: c[2], classe: c[4], cor: CORES[s % CORES.length],
    cod: c[3] + m.nome.split(" ").pop() });
});
const SIDC_BASE = "1303200000" + "121309" + "0000";

// ---- áreas de patrulha: limites aproximados (lon, lat), afastados da costa; sem polígono → círculo de 40 nm
const POLIGONOS = {
  "Foz do Amazonas": [[-50.9, 4.6], [-50.2, 2.6], [-49.4, 1.9], [-48.3, 0.2], [-47.6, -0.35], [-45.85, 2.4], [-48.0, 5.5], [-49.6, 6.6]],
  "Pará-Maranhão": [[-47.6, -0.35], [-46.3, -0.6], [-45.0, -1.2], [-43.58, -1.8], [-42.25, 0.7], [-45.85, 2.4]],
  "Barreirinhas": [[-43.58, -1.8], [-42.6, -2.15], [-41.09, -2.5], [-39.65, 0.2], [-42.25, 0.7]],
  "Ceará": [[-41.09, -2.5], [-40.0, -2.6], [-39.0, -3.05], [-38.3, -3.45], [-37.02, -4.48], [-35.0, -2.1], [-39.65, 0.2]],
  "Potiguar": [[-37.02, -4.48], [-36.3, -4.75], [-34.96, -5.17], [-33.3, -3.6], [-35.0, -2.1]],
  "Bacia de Campos": [[-40.0, -20.4], [-40.4, -21.0], [-40.6, -21.9], [-41.6, -22.6], [-41.9, -23.1], [-40.2, -24.6], [-38.6, -22.6], [-38.3, -20.6]],
  "Bacia de Santos": [[-41.9, -23.1], [-43.2, -23.15], [-44.3, -23.35], [-45.0, -23.65], [-45.4, -24.1], [-46.3, -24.15], [-47.3, -24.95],
    [-48.15, -25.7], [-48.35, -26.4], [-48.2, -27.5], [-46.3, -28.6], [-43.0, -27.2], [-40.2, -24.6]],
};
const poligono = a => POLIGONOS[a.nome] || d3.geoCircle().center([a.lon, a.lat]).radius(40 / 60).precision(5)().coordinates[0];

// ---- projeção (Mercator) ajustada aos locais e às áreas
const pts = [...locais.map(l => [l.lon, l.lat]), ...d.area.flatMap(poligono)];
const lons = pts.map(p => p[0]), lats = pts.map(p => p[1]), m0 = d3.geoMercator().scale(1).translate([0, 0]);
const [x0, y1] = m0([Math.min(...lons) - 1.5, Math.min(...lats) - 1.5]), [x1, y0] = m0([Math.max(...lons) + 2.5, Math.max(...lats) + 1]);
// LARGURA (px, padrão 900): menor deixa texto e símbolos relativamente maiores, para figura de artigo.
const w = Number(process.env.LARGURA || 900), h = Math.round(w * (y1 - y0) / (x1 - x0)), LEG = 345;
const proj = d3.geoMercator().fitExtent([[0, 0], [w, h]], { type: "MultiPoint", coordinates: [m0.invert([x0, y0]), m0.invert([x1, y1])] })
  .clipExtent([[0, 0], [w, h]]);
const geo = d3.geoPath(proj), P = (lon, lat) => proj([lon, lat]);
const dep = p => path.join(path.dirname(req.resolve("world-atlas/package.json")), p);
const mundo = JSON.parse(fs.readFileSync(dep("countries-10m.json"), "utf8")), solo = JSON.parse(fs.readFileSync(dep("land-10m.json"), "utf8"));
const fronteiras = topo.mesh(mundo, mundo.objects.countries, (a, b) => a !== b);
// só a terra perto da carta: a Antártida (contém o polo) faria o recorte retangular da Mercator pintar a carta inteira
const fs0 = topo.feature(solo, solo.objects.land), perto = ([x, y]) => x > Math.min(...lons) - 12 && x < Math.max(...lons) + 12 && y > Math.min(...lats) - 12 && y < Math.max(...lats) + 12;
const terraGeo = { type: "MultiPolygon", coordinates: (fs0.features || [fs0]).flatMap(f => f.geometry.type === "Polygon" ? [f.geometry.coordinates] : f.geometry.coordinates)
  .filter(pol => pol[0].some(perto)) };

// ---- máscara de terra (rasterizada na escala da carta) para desviar as setas da costa
const mask = new Resvg(`<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><rect width="${w}" height="${h}" fill="#fff"/>` +
  `<path d="${geo(terraGeo)}" fill="#000"/></svg>`).render();
const pix = mask.pixels, mw = mask.width; // .pixels copia o buffer a cada acesso: ler uma vez só
const terra = (x, y) => x >= 0 && y >= 0 && x < w && y < h && pix[(Math.floor(y) * mw + Math.floor(x)) * 4] < 128;
const livre = (p, q, ra, rb) => { // segmento p–q pelo mar, ignorando ra/rb px nas pontas (bases ficam na costa)
  const L = Math.hypot(q[0] - p[0], q[1] - p[1]), n = Math.ceil(L / 1.5);
  for (let k = 1; k < n; k++) {
    const f = k / n;
    if (f * L >= ra && (1 - f) * L >= rb && terra(p[0] + f * (q[0] - p[0]), p[1] + f * (q[1] - p[1]))) return false;
  }
  return true;
};
const WP = [ // pontos de passagem no mar (lon, lat): saídas de baías/estuários e contorno da costa
  [-48.52, -1.12], [-48.35, -0.72], [-48.0, -0.25], [-49.4, 1.9], [-50.2, 3.0], [-44.33, -2.15], [-43.5, -1.9], [-41.5, -2.45],
  [-40.0, -2.5], [-38.45, -3.5], [-37.0, -4.5], [-36.0, -4.75], [-35.0, -5.2], [-35.0, -5.75], [-34.6, -7.0], [-34.7, -8.3],
  [-35.3, -9.8], [-36.6, -11.2], [-38.58, -12.95], [-38.55, -13.15], [-38.2, -13.3], [-38.7, -14.8], [-38.8, -16.5], [-38.2, -18.0],
  [-39.4, -19.8], [-40.0, -20.6], [-40.6, -22.1], [-41.9, -23.2], [-43.15, -23.05], [-44.3, -23.4], [-46.2, -24.2]];
const nos = [...locais.map(l => ({ p: P(l.lon, l.lat), b: l.tipo === "base" })),
  ...WP.map(c => ({ p: P(...c), b: false })).filter(n => n.p[0] > 0 && n.p[1] > 0 && n.p[0] < w && n.p[1] < h && !terra(...n.p))];
let R = 7; // tolerância (px) junto às bases; cresce se a base (num estuário) ficar fechada na escala da carta
const vis = new Map(), ve = (a, b) => {
  const k = R + "|" + (a < b ? a + "," + b : b + "," + a);
  if (!vis.has(k)) vis.set(k, livre(nos[a].p, nos[b].p, nos[a].b ? R : 0, nos[b].b ? R : 0));
  return vis.get(k);
};
function rota(a, b) {
  for (R of [7, 14, 24, 40]) { const r = dijkstra(a, b); if (r) return r; }
  return [nos[a].p, nos[b].p]; // sem caminho pelo mar: linha reta
}
function dijkstra(a, b) { // no grafo de visibilidade, sem passar por outros locais
  const dist = nos.map(() => Infinity), ant = nos.map(() => -1), feito = nos.map(() => false);
  dist[a] = 0;
  for (;;) {
    let u = -1;
    nos.forEach((_, k) => { if (!feito[k] && dist[k] < Infinity && (u < 0 || dist[k] < dist[u])) u = k; });
    if (u < 0 || u === b) break;
    feito[u] = true;
    nos.forEach((n, v) => {
      if (feito[v] || v === u || (v < locais.length && v !== b)) return; // não passa por outros locais
      const c = dist[u] + Math.hypot(n.p[0] - nos[u].p[0], n.p[1] - nos[u].p[1]);
      if (c < dist[v] && ve(u, v)) { dist[v] = c; ant[v] = u; }
    });
  }
  if (dist[b] === Infinity) return null;
  const r = [];
  for (let v = b; v >= 0; v = ant[v]) r.unshift(nos[v].p);
  return r;
}

// ---- curvas: Catmull-Rom pelos pontos da rota, arco lateral (0 nas pontas), pontas aparadas
function curva(q) {
  const Q = [q[0], ...q, q[q.length - 1]], out = [q[0]];
  for (let i = 1; i < Q.length - 2; i++) {
    const [a, b, c, e] = [Q[i - 1], Q[i], Q[i + 1], Q[i + 2]];
    const c1 = [b[0] + (c[0] - a[0]) / 6, b[1] + (c[1] - a[1]) / 6], c2 = [c[0] - (e[0] - b[0]) / 6, c[1] - (e[1] - b[1]) / 6];
    const n = Math.max(6, Math.ceil(Math.hypot(c[0] - b[0], c[1] - b[1]) / 3));
    for (let k = 1; k <= n; k++) {
      const t = k / n, u = 1 - t, f = (p0, p1, p2, p3) => u * u * u * p0 + 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t * p3;
      out.push([f(b[0], c1[0], c2[0], c[0]), f(b[1], c1[1], c2[1], c[1])]);
    }
  }
  return out;
}
const comprimentos = q => q.reduce((s, p, k) => (s.push(k ? s[k - 1] + Math.hypot(p[0] - q[k - 1][0], p[1] - q[k - 1][1]) : 0), s), []);
function arquear(q, delta) { // delta > 0: para a direita do sentido de navegação
  const s = comprimentos(q), L = s[s.length - 1];
  return q.map((p, k) => {
    const a = q[Math.max(0, k - 1)], b = q[Math.min(q.length - 1, k + 1)], dx = b[0] - a[0], dy = b[1] - a[1];
    const n = Math.hypot(dx, dy) || 1, o = delta * Math.sin(Math.PI * s[k] / L);
    return [p[0] - dy / n * o, p[1] + dx / n * o];
  });
}
const aparar = (q, ra, rb) => {
  const s = comprimentos(q), L = s[s.length - 1];
  return q.filter((_, k) => s[k] >= ra && s[k] <= L - rb);
};

// ---- setas: uma por (meio, origem, destino), em faixas separadas por par de locais
const conta = new Map();
for (const t of transitos) { const k = `${t.s},${t.i},${t.j}`; conta.set(k, (conta.get(k) || 0) + 1); }
const porPar = new Map();
for (const [k, n] of conta) {
  const [s, i, j] = k.split(",").map(Number), par = Math.min(i, j) + "," + Math.max(i, j);
  porPar.set(par, [...(porPar.get(par) || []), { s, i, j, n }]);
}
const raio = l => (l.tipo === "base" ? 14 : 5);
const caixas = []; // rótulos já postos: cada rótulo procura, ao longo da seta, o lugar com menos sobreposição
const lugar = (q, texto) => {
  const lw = 5.6 * texto.length + 4, sobre = ([x, y]) => caixas.filter(b => Math.abs(b[0] - x) < (b[2] + lw) / 2 && Math.abs(b[1] - y) < 11).length;
  const cands = [0.5, 0.4, 0.6, 0.3, 0.7, 0.22, 0.78].map(f => q[Math.floor(f * (q.length - 1))]);
  const p = cands.reduce((m, c) => (sobre(c) < sobre(m) ? c : m), cands[0]);
  caixas.push([p[0], p[1], lw]);
  return p;
};
let setas = "", rotulos = "";
const trilha = []; // pontos das setas, para pôr o nome das áreas longe delas
for (const lista of porPar.values()) {
  lista.sort((a, b) => a.i - b.i || a.s - b.s);
  lista.forEach((e, faixa) => {
    const base = curva(rota(e.i, e.j)), L = comprimentos(base).pop(), mag = Math.min(7 + 5 * faixa, 0.25 * L);
    const lados = [mag, -mag].map(dl => arquear(base, dl)), naTerra = q => q.filter(p => terra(...p)).length;
    const q = aparar(naTerra(lados[1]) < naTerra(lados[0]) ? lados[1] : lados[0], raio(locais[e.i]), raio(locais[e.j]) + 2);
    if (q.length < 2) return;
    trilha.push(...q.filter((_, k) => k % 3 === 0));
    const m = meios[e.s], larg = Math.min(1.4 + 0.45 * (e.n - 1), 3.6), txt = m.cod + (e.n > 1 ? "×" + e.n : ""), meio = lugar(q, txt);
    setas += `<path d="M${q.map(p => p.map(v => v.toFixed(1)).join(",")).join("L")}" fill="none" stroke="${m.cor}" stroke-width="${larg}"` +
      `${m.traco ? ` stroke-dasharray="${m.traco}"` : ""} stroke-linecap="round" marker-end="url(#ponta${e.s})"/>\n`;
    rotulos += `<text x="${meio[0].toFixed(1)}" y="${(meio[1] + 3).toFixed(1)}" class="rot">${txt}</text>\n`;
  });
}

// ---- símbolos 2525E (milsymbol)
const simbolo = (sidc, x, y, op) => {
  const s = new ms.Symbol(sidc, { outlineWidth: 3, outlineColor: "#ffffff", ...op }), a = s.getAnchor();
  return `<g transform="translate(${(x - a.x).toFixed(1)},${(y - a.y).toFixed(1)})">${s.asSVG()}</g>`;
};
let bases = "", navios = "", guias = "";
locais.forEach(l => { if (l.tipo === "base") bases += simbolo(SIDC_BASE, ...P(l.lon, l.lat), { size: 18, uniqueDesignation: l.nome.replace(/^Base /, "") }); });
const inicio = new Map();
meios.forEach((m, s) => inicio.set(m.origem, [...(inicio.get(m.origem) || []), s]));
for (const [o, lista] of inicio) {
  const p = P(locais[o].lon, locais[o].lat);
  const dir = [0, 45, -45, 90, -90, 135, -135, 180].map(g => g * Math.PI / 180).map(g => [Math.cos(g), Math.sin(g)])
    .find(([dx, dy]) => !terra(p[0] + 55 * dx, p[1] + 55 * dy) && p[0] + 90 * dx < w && p[0] + 55 * dx > 0) || [1, 0];
  const meia = 15 * lista.length + 12, c = [p[0] + 55 * dir[0], Math.min(Math.max(p[1] + 55 * dir[1], meia), h - meia)];
  guias += `<line x1="${p[0].toFixed(1)}" y1="${p[1].toFixed(1)}" x2="${c[0].toFixed(1)}" y2="${c[1].toFixed(1)}" class="guia"/>`;
  lista.forEach((s, k) => { navios += simbolo(meios[s].sidc, c[0], c[1] + 30 * (k - (lista.length - 1) / 2), { size: 20, uniqueDesignation: meios[s].cod }); });
}

// ---- áreas, grade, escala, legenda
let areas = "", nomes = "";
d.area.forEach(a => {
  const q = poligono(a).map(c => P(...c)), [px, py] = P(a.lon, a.lat);
  // nome no ponto da grade, dentro do polígono e da carta, mais longe das setas (desempate: perto do centroide)
  const dentro = (x, y) => q.reduce((s, p, k) => { const r = q[(k + 1) % q.length];
    return (p[1] > y) !== (r[1] > y) && x < p[0] + (y - p[1]) * (r[0] - p[0]) / (r[1] - p[1]) ? !s : s; }, false);
  const g = [q.reduce((s, p) => s + p[0], 0) / q.length, q.reduce((s, p) => s + p[1], 0) / q.length];
  const xs = q.map(p => p[0]), ys = q.map(p => p[1]);
  let c = g, melhor = -Infinity;
  for (let x = Math.max(Math.min(...xs), 70); x <= Math.min(Math.max(...xs), w - 70); x += 10)
    for (let y = Math.max(Math.min(...ys), 30); y <= Math.min(Math.max(...ys), h - 20); y += 10) {
      if (!dentro(x, y) || !dentro(x - 45, y) || !dentro(x + 45, y)) continue;
      const nota = Math.min(60, ...trilha.map(t => Math.hypot(t[0] - x, t[1] - y + 8))) - 0.05 * Math.hypot(x - g[0], y - g[1]);
      if (nota > melhor) { melhor = nota; c = [x, y]; }
    }
  areas += `<path d="M${q.map(p => p.map(v => v.toFixed(1)).join(",")).join("L")}Z" class="area"/>` +
    `<circle cx="${px.toFixed(1)}" cy="${py.toFixed(1)}" r="2.2" fill="#3d4a57"/>`;
  nomes += `<text x="${c[0].toFixed(1)}" y="${(c[1] - 14).toFixed(1)}" class="narea">${a.nome}</text>` +
    (a.prioridade !== 1 || a.cobertura !== 1 ? `<text x="${c[0].toFixed(1)}" y="${(c[1] - 3).toFixed(1)}" class="parea">prio ${a.prioridade} · cobertura ${a.cobertura}</text>` : "");
});
const grade = d3.geoGraticule().step([5, 5])();
let gl = "";
const [lo0, la1] = proj.invert([0, 0]), [lo1, la0] = proj.invert([w, h]);
for (let lon = Math.ceil(lo0 / 5) * 5; lon <= lo1; lon += 5) gl += `<text x="${P(lon, la0)[0].toFixed(1)}" y="${h - 4}" class="gl" text-anchor="middle">${Math.abs(lon)}°${lon < 0 ? "W" : lon > 0 ? "E" : ""}</text>`;
for (let lat = Math.ceil(la0 / 5) * 5; lat <= la1; lat += 5) gl += `<text x="4" y="${(P(lo0, lat)[1] - 3).toFixed(1)}" class="gl">${Math.abs(lat)}°${lat < 0 ? "S" : lat > 0 ? "N" : ""}</text>`;
const latm = (la0 + la1) / 2, pxnm = (P(lo0 + 1, latm)[0] - P(lo0, latm)[0]) / (60 * Math.cos(latm * Math.PI / 180));
const nmBarra = [100, 200, 300].find(n => n * pxnm > 90) || 300, xb = 20, yb = h - 26;
const escala = `<rect x="${xb - 6}" y="${yb - 16}" width="${nmBarra * pxnm + 60}" height="26" fill="#fff" opacity=".8"/>` +
  `<line x1="${xb}" y1="${yb}" x2="${xb + nmBarra * pxnm}" y2="${yb}" stroke="#333" stroke-width="2"/>` +
  `<text x="${xb + nmBarra * pxnm + 6}" y="${yb + 4}" class="gl">${nmBarra} nm (lat. ${Math.abs(latm).toFixed(0)}°)</text>` +
  `<path d="M${w - 30},18 l8,22 -8,-6 -8,6z" fill="#333"/><text x="${w - 30}" y="54" class="gl" text-anchor="middle">N</text>`;
let leg = `<text x="${w + 16}" y="28" class="tleg">Meios (posição inicial no mapa)</text>`, y = 44;
meios.forEach((m, s) => {
  leg += simbolo(m.sidc, w + 30, y + 10, { size: 15 }) +
    `<line x1="${w + 52}" y1="${y + 10}" x2="${w + 92}" y2="${y + 10}" stroke="${m.cor}" stroke-width="2.4"${m.traco ? ` stroke-dasharray="${m.traco}"` : ""}/>` +
    `<text x="${w + 100}" y="${y + 14}" class="leg"><tspan font-weight="bold">${m.cod}</tspan> — ${m.nome} (${m.classe})</text>`;
  y += 28;
});
y += 8;
leg += simbolo(SIDC_BASE, w + 30, y + 10, { size: 15 }) + `<text x="${w + 52}" y="${y + 14}" class="leg">Base (instalação: porto/base naval)</text>`;
y += 30;
leg += `<rect x="${w + 18}" y="${y}" width="26" height="16" class="area"/><text x="${w + 52}" y="${y + 12}" class="leg">Área de patrulha (limites aproximados)</text>`;
y += 30;
[
  "Setas: um trânsito do meio entre dois locais;", "×n = nº de vezes no horizonte; a largura cresce com n.",
  "Rotas desenhadas pelo mar; o modelo usa a", "distância ortodrômica (dias = teto da distância/SOA).",
  "Símbolos: MIL-STD-2525E (milsymbol 3, SIDC v13).", "Cores e traços por meio; tempos no Gantt.",
].forEach(t => { leg += `<text x="${w + 16}" y="${y}" class="nota">${t}</text>`; y += 14; });

const H = Math.max(h, y + 10) + 40;
const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${w + LEG}" height="${H}" viewBox="0 -40 ${w + LEG} ${H}" font-family="Arial, Helvetica, sans-serif">
<style>.area{fill:#3d4a57;fill-opacity:.07;stroke:#3d4a57;stroke-width:1.3}.narea{font-size:11px;font-weight:bold;fill:#2b333b;text-anchor:middle;paint-order:stroke;stroke:#fff;stroke-width:3}
.parea{font-size:9.5px;fill:#2b333b;text-anchor:middle;paint-order:stroke;stroke:#fff;stroke-width:3}.rot{font-size:9px;font-weight:bold;fill:#222;text-anchor:middle;paint-order:stroke;stroke:#fff;stroke-width:2.6}
.gl{font-size:10px;fill:#555}.guia{stroke:#555;stroke-width:.8;stroke-dasharray:2 2}.tleg{font-size:13px;font-weight:bold;fill:#191919}.leg{font-size:11.5px;fill:#191919}.nota{font-size:10.5px;fill:#555}</style>
<defs>${meios.map((m, s) => `<marker id="ponta${s}" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M0,0L10,5L0,10z" fill="${m.cor}"/></marker>`).join("")}</defs>
<rect x="0" y="-40" width="${w + LEG}" height="${H}" fill="#fff"/>
${titulo ? `<text x="10" y="-14" font-size="16" font-weight="bold" fill="#191919">${titulo}${W ? ` — W = ${Number(W).toFixed(3)}` : ""}</text>` : ""}
<rect width="${w}" height="${h}" fill="#eef3f7"/>
<path d="${geo(grade)}" fill="none" stroke="#c9d3dc" stroke-width=".6"/>
${areas}
<path d="${geo(terraGeo)}" fill="#ece8df" stroke="#9a948a" stroke-width=".6"/>
<path d="${geo(fronteiras)}" fill="none" stroke="#9a948a" stroke-width=".5" stroke-dasharray="3 2"/>
<g>${setas}</g>${guias}${nomes}<g>${rotulos}</g>${bases}${navios}${gl}${escala}
<rect width="${w}" height="${h}" fill="none" stroke="#333"/>
${leg}
</svg>`;
fs.writeFileSync(saida + ".svg", svg);
// PDF vetorial (para o LaTeX): Edge headless imprime o SVG numa página do tamanho exato da carta.
// ponytail: caminho padrão do Edge no Windows; defina EDGE se estiver noutro lugar.
const html = path.resolve(saida + ".pdf.html");
fs.writeFileSync(html, `<!DOCTYPE html><meta charset="utf-8"><style>@page{size:${w + LEG}px ${H}px;margin:0}` +
  `html,body{margin:0}svg{display:block}</style>${svg}`);
require("child_process").execFileSync(process.env.EDGE || "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
  ["--headless", "--disable-gpu", "--no-pdf-header-footer", `--print-to-pdf=${path.resolve(saida + ".pdf")}`, "file:///" + html.replace(/\\/g, "/")],
  { stdio: "ignore" });
fs.unlinkSync(html);
fs.writeFileSync(saida + ".png", new Resvg(svg, { fitTo: { mode: "zoom", value: 2 }, font: { defaultFontFamily: "Arial" } }).render().asPng());
console.log(`${saida}: ${transitos.length} trânsitos, ${conta.size} setas, ${w + LEG}×${H}`);
