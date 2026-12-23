// Genera assets/mapa/municipios.bin: los límites de los 168 municipios y sus provincias, para saber sin internet en cuál
// cae un punto.
//   node tool/mapa/municipios.mjs cuba.osm.pbf
// El extracto es el mismo de calles.mjs (https://download.geofabrik.de/central-america/cuba-latest.osm.pbf, no va a git).
// Sin bibliotecas. Con el mismo extracto sale el mismo archivo. Después hay que repetir lugares.mjs, que apunta en el índice
// el municipio de cada lugar.
//
// Formato (dentro de gzip): 'MUN1' y enteros LEB128 («n» sin signo, «z» con signo en zigzag). Un punto es z lat, z lon en
// 1/10000 de grado.
//   n provincias · por provincia: nombre (n bytes y UTF-8) y el punto de su capital
//   n municipios · por municipio: nombre, n provincia y el punto de su cabecera
//   n líneas     · por línea: n cuántos municipios la usan (1 o 2), cuáles, n puntos y cada uno como diferencia con el anterior
// Las líneas entre dos municipios van una sola vez: se simplifican igual para los dos y no quedan huecos.
import { writeFileSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { puntos, relaciones, viasPorId } from './calles_leer.mjs';
import { leerMunicipios, municipioDe } from './municipios_leer.mjs';

const UNIDAD = 10000;
const METROS = 111195;
const COS = Math.cos((21.5 * Math.PI) / 180);
/** Metros que se puede apartar la línea: entre dos municipios, poco; en la costa, que no separa nada, más. */
const ENTRE = 60;
const COSTA = 200;

const archivo = process.argv[2];
if (!archivo) {
  console.error('municipios: falta el extracto. node tool/mapa/municipios.mjs cuba.osm.pbf');
  process.exit(1);
}

const limites = [];
relaciones(archivo, (id, e, miembros) => {
  if (e.boundary === 'administrative' && (e.admin_level === '4' || e.admin_level === '6')) {
    limites.push({ id, nivel: e.admin_level, nombre: (e['name:es'] ?? e.name).normalize('NFC'), miembros });
  }
});
const deVias = (r) => r.miembros.filter((m) => m.tipo === 1 && (m.papel === 'outer' || m.papel === 'inner' || !m.papel));
const vias = viasPorId(archivo, new Set(limites.flatMap((r) => deVias(r).map((m) => m.id))));
const centro = (r) => r.miembros.find((m) => m.tipo === 0 && m.papel === 'admin_centre')?.id;
const ids = Float64Array.from(new Set([...[...vias.values()].flat(), ...limites.map(centro).filter(Boolean)])).sort();
const { lat, lon } = puntos(archivo, ids);
const numero = new Map([...ids].map((id, i) => [id, i]));
const punto = (id) => {
  const i = numero.get(id);
  if (Number.isNaN(lat[i])) throw new Error(`falta el punto ${id}`);
  return [lat[i] / 1e7, lon[i] / 1e7];
};
const plano = ([la, lo]) => [lo * METROS * COS, la * METROS];

function simplifica(l, tolerancia) {
  const p = l.map(plano);
  const queda = new Uint8Array(l.length);
  queda[0] = queda[l.length - 1] = 1;
  const trozos = [[0, l.length - 1]];
  while (trozos.length) {
    const [a, b] = trozos.pop();
    const [dx, dy] = [p[b][0] - p[a][0], p[b][1] - p[a][1]];
    const largo = dx * dx + dy * dy;
    let [peor, donde] = [0, -1];
    for (let i = a + 1; i < b; i++) {
      const t = largo ? Math.max(0, Math.min(1, ((p[i][0] - p[a][0]) * dx + (p[i][1] - p[a][1]) * dy) / largo)) : 0;
      const d = Math.hypot(p[i][0] - p[a][0] - t * dx, p[i][1] - p[a][1] - t * dy);
      if (d > peor) [peor, donde] = [d, i];
    }
    // Una línea cerrada no puede quedarse en un solo punto.
    if (donde >= 0 && (peor > tolerancia || !largo)) {
      queda[donde] = 1;
      trozos.push([a, donde], [donde, b]);
    }
  }
  return l.filter((_, i) => queda[i]);
}

// La Isla de la Juventud es provincia (nivel 4) y municipio a la vez: no tiene municipios debajo.
const provincias = limites.filter((r) => r.nivel === '4').sort((a, b) => a.id - b.id);
const isla = provincias.find((r) => r.nombre === 'Isla de la Juventud');
const municipios = [...limites.filter((r) => r.nivel === '6'), isla];

const usan = (lista) => {
  const de = new Map();
  lista.forEach((r, i) => {
    for (const m of deVias(r)) {
      if (!de.has(m.id)) de.set(m.id, []);
      de.get(m.id).push(i);
    }
  });
  return de;
};
const lineas = (lista) =>
  [...usan(lista)].sort((a, b) => a[0] - b[0]).map(([via, quienes]) => ({ quienes, l: vias.get(via).map(punto) }));

// Provincia de cada municipio: la que contiene un punto suyo de dentro.
const deProvincia = lineas(provincias);
const suyas = lineas(municipios);
const contiene = (lasLineas, i, [y, x]) => {
  let dentro = false;
  for (const { quienes, l } of lasLineas) {
    if (!quienes.includes(i)) continue;
    for (let k = 1; k < l.length; k++) {
      const [[ay, ax], [by, bx]] = [l[k - 1], l[k]];
      if (ay > y !== by > y && x < ax + ((y - ay) / (by - ay)) * (bx - ax)) dentro = !dentro;
    }
  }
  return dentro;
};
/** El centro del tramo de dentro más ancho a media altura. */
function interior(i) {
  const mios = suyas.filter((s) => s.quienes.includes(i)).flatMap((s) => s.l);
  const y = (Math.min(...mios.map((p) => p[0])) + Math.max(...mios.map((p) => p[0]))) / 2 + 1e-9;
  const cortes = [];
  for (const { quienes, l } of suyas) {
    if (!quienes.includes(i)) continue;
    for (let k = 1; k < l.length; k++) {
      const [[ay, ax], [by, bx]] = [l[k - 1], l[k]];
      if (ay > y !== by > y) cortes.push(ax + ((y - ay) / (by - ay)) * (bx - ax));
    }
  }
  cortes.sort((a, b) => a - b);
  let [ancho, x] = [-1, 0];
  for (let k = 0; k + 1 < cortes.length; k += 2) {
    if (cortes[k + 1] - cortes[k] > ancho) [ancho, x] = [cortes[k + 1] - cortes[k], (cortes[k] + cortes[k + 1]) / 2];
  }
  return [y, x];
}
const fichas = municipios.map((r, i) => {
  const dentro = interior(i);
  const provincia = provincias.findIndex((_, p) => contiene(deProvincia, p, dentro));
  if (provincia < 0) throw new Error(`${r.nombre}: sin provincia`);
  return { nombre: r.nombre, provincia, centro: centro(r) ? punto(centro(r)) : dentro };
});

const orden = fichas.map((_, i) => i).sort((a, b) =>
  fichas[a].provincia - fichas[b].provincia || (fichas[a].nombre < fichas[b].nombre ? -1 : 1));
const nuevo = new Map(orden.map((viejo, i) => [viejo, i]));

const bytes = [...Buffer.from('MUN1')];
function n(v) {
  if (!Number.isInteger(v) || v < 0) throw new Error(`${v} no es un entero sin signo`);
  for (; v >= 128; v = Math.floor(v / 128)) bytes.push((v % 128) | 128);
  bytes.push(v);
}
const z = (v) => n(v < 0 ? -2 * v - 1 : 2 * v);
const texto = (t) => {
  const b = Buffer.from(t);
  n(b.length);
  bytes.push(...b);
};
const unidades = ([la, lo]) => [Math.round(la * UNIDAD), Math.round(lo * UNIDAD)];
const pon = (p) => unidades(p).forEach(z);

n(provincias.length);
for (const r of provincias) {
  texto(r.nombre);
  pon(punto(centro(r)));
}
n(fichas.length);
for (const i of orden) {
  texto(fichas[i].nombre);
  n(fichas[i].provincia);
  pon(fichas[i].centro);
}
n(suyas.length);
let antes = [0, 0];
let total = 0;
for (const { quienes, l } of suyas) {
  n(quienes.length);
  quienes.map((q) => nuevo.get(q)).sort((a, b) => a - b).forEach(n);
  const corta = simplifica(l, quienes.length > 1 ? ENTRE : COSTA).map(unidades);
  n(corta.length);
  total += corta.length;
  for (const u of corta) {
    z(u[0] - antes[0]);
    z(u[1] - antes[1]);
    antes = u;
  }
}

const gz = gzipSync(Buffer.from(bytes), { level: 9 });
writeFileSync(new URL('../../assets/mapa/municipios.bin', import.meta.url), gz);
console.log(`municipios: ${fichas.length} en ${provincias.length} provincias, ${suyas.length} líneas, ${total} puntos`);
console.log(`${bytes.length} bytes, ${gz.length} comprimidos`);

// Comprobación: la cabecera de cada municipio cae en él.
const leidos = leerMunicipios();
const mal = leidos.municipios.filter((m, i) => municipioDe(leidos, m.lat, m.lon) !== i);
console.log(`cabeceras fuera de su municipio: ${mal.map((m) => m.nombre).join(', ') || 'ninguna'}`);
