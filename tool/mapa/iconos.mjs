// Genera los dibujos del mapa en assets/mapa/iconos/: claro y oscuro, a tamaño normal y doble.
//   cd tool/mapa && npm ci --ignore-scripts && node iconos.mjs
// Las figuras son de Maki (CC0). Los escudos de carretera, la flecha y los puntos se dibujan aquí. Siempre sale lo mismo.
import { readFileSync, writeFileSync } from 'node:fs';
import { Resvg } from '@resvg/resvg-js';
import { COLORES, DIBUJOS } from './sitios.mjs';

const ANCHO = 256;

/** Lo de dentro de un dibujo de Maki, que mide 15 × 15. */
function maki(archivo) {
  const svg = readFileSync(new URL(`node_modules/@mapbox/maki/icons/${archivo}.svg`, import.meta.url), 'utf8');
  return svg.replace(/^[\s\S]*?<svg[^>]*>/, '').replace(/<\/svg>\s*$/, '').replace(/ id="[^"]*"/g, '');
}

function piezas(oscuro) {
  const suelo = oscuro ? '#111418' : '#ffffff';
  const linea = oscuro ? '#a1a7b3' : '#5a6170';
  const salida = {};
  for (const [nombre, [archivo, familia, cuadrado]] of Object.entries(DIBUJOS)) {
    const color = COLORES[familia][oscuro ? 1 : 0];
    const lado = cuadrado ? 24 : 20;
    const figura = cuadrado ? 14 : 11.5;
    // El borde del color del suelo lo separa de lo que tenga debajo.
    const forma = cuadrado
      ? `<rect x="1" y="1" width="22" height="22" rx="6" fill="${color}" stroke="${suelo}" stroke-width="2"/>`
      : `<circle cx="10" cy="10" r="9" fill="${color}" stroke="${suelo}" stroke-width="1.5"/>`;
    const en = (lado - figura) / 2;
    salida[nombre] = [lado, lado,
      `${forma}<g transform="translate(${en} ${en}) scale(${figura / 15})" fill="${suelo}">${maki(archivo)}</g>`];
  }
  for (let n = 1; n <= 5; n++) {
    const ancho = 14 + 6 * n;
    salida[`escudo-${n}`] = [ancho, 18,
      `<rect x="1" y="1" width="${ancho - 2}" height="16" rx="8" fill="${oscuro ? '#000000' : '#ffffff'}" stroke="${linea}" stroke-width="1.5"/>`];
  }
  salida.flecha = [14, 14, `<path d="M7 1.5 L10.5 6 H8 V12.5 H6 V6 H3.5 Z" fill="${linea}"/>`];
  salida.punto = [10, 10, `<circle cx="5" cy="5" r="3.5" fill="${suelo}" stroke="${linea}" stroke-width="2"/>`];
  salida.capital = [14, 14, `<circle cx="7" cy="7" r="5.5" fill="${suelo}" stroke="${linea}" stroke-width="2"/><circle cx="7" cy="7" r="2" fill="${linea}"/>`];
  return salida;
}

for (const [tema, oscuro] of [['claro', false], ['oscuro', true]]) {
  let [x, y, alto] = [0, 0, 0];
  const sitio = {};
  let dentro = '';
  for (const [nombre, [w, h, svg]] of Object.entries(piezas(oscuro))) {
    if (x + w > ANCHO) [x, y, alto] = [0, y + alto + 1, 0];
    sitio[nombre] = { x, y, width: w, height: h };
    dentro += `<g transform="translate(${x} ${y})">${svg}</g>`;
    x += w + 1;
    alto = Math.max(alto, h);
  }
  const total = y + alto;
  const hoja = `<svg xmlns="http://www.w3.org/2000/svg" width="${ANCHO}" height="${total}" viewBox="0 0 ${ANCHO} ${total}">${dentro}</svg>`;
  for (const escala of [1, 2]) {
    const base = new URL(`../../assets/mapa/iconos/${tema}${escala === 2 ? '@2x' : ''}`, import.meta.url).pathname;
    const png = new Resvg(hoja, { fitTo: { mode: 'zoom', value: escala }, font: { loadSystemFonts: false } }).render().asPng();
    writeFileSync(`${base}.png`, png);
    writeFileSync(`${base}.json`, `${JSON.stringify(Object.fromEntries(Object.entries(sitio).map(([n, r]) =>
      [n, { ...Object.fromEntries(Object.entries(r).map(([k, v]) => [k, v * escala])), pixelRatio: escala }])))}\n`);
    console.log(tema, escala, png.length);
  }
}
