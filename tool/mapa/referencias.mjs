// Genera assets/mapa/referencias.json: los sitios con los que la gente dice dónde está (hospital, terminal, parque central,
// policía…), para que se vean al abrir la app. El mapa los trae, pero la mayoría solo a zoom 16, y sin decir cuál importa más.
//   cd tool/mapa && npm ci --ignore-scripts && node referencias.mjs            el mapa que guardó generar.sh
//   node referencias.mjs --desde RUTA                                          otro archivo
// Hay que repetirlo al cambiar de mapa. Con el mismo mapa sale el mismo archivo. Tarda un minuto y usa unos 700 MB.
//
// GeoJSON de puntos con: icono (de sitios.mjs) · nivel (0 a 2: desde qué zoom, ZOOM_REFERENCIAS) · corto (lo que se escribe en
// el mapa) · name (el nombre entero, si es otro) · pueblo (el parque central de uno que no es ciudad).
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { leer } from './lugares_leer.mjs';

const LARGO = 36; // letras del nombre corto: dos o tres líneas
const METROS = 111195;
const COS = Math.cos((21.5 * Math.PI) / 180);

const desde = process.argv.indexOf('--desde');
const fecha = /^FECHA=(\d+)/m.exec(readFileSync(new URL('generar.sh', import.meta.url), 'utf8'))[1];
const archivo = desde > 0 ? process.argv[desde + 1]
  : `${process.env.XDG_CACHE_HOME ?? `${homedir()}/.cache`}/soliciviajemoto/cuba-${fecha}.pmtiles`;
if (!existsSync(archivo)) {
  console.error(`referencias: no está ${archivo}. Ejecuta antes tool/mapa/generar.sh o usa --desde.`);
  process.exit(1);
}

const plano = (t) => t.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
const metros = (a, b) => Math.hypot((a.lon - b.lon) * COS, a.lat - b.lat) * METROS;
const compara = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

/** [icono, nivel] de un sitio, o null si no sirve para orientarse. */
function queEs(kind, nombre) {
  const n = plano(nombre);
  switch (kind) {
    case 'hospital':
    case 'clinic':
    case 'doctors':
      // Muchos «hospitales» son en realidad una sala de otro.
      if (/policlinic/.test(n)) return ['policlinico', 1];
      if (kind !== 'hospital' || /^(sala|consulta|cuerpo de guardia|urgencias|servimed)\b/.test(n)) return null;
      return ['hospital', /hospital|cardiocentro|instituto|matern|pediatric/.test(n) ? 0 : 1];
    case 'bus_station':
      if (!/term?inal|estacion|omnibus|viazul/.test(n) || /base|parqueo|ueb/.test(n)) return null;
      return ['terminal', /term?inal|estacion/.test(n) ? 0 : 1];
    case 'station':
      if (/contenedor|antigu/.test(n)) return null;
      return ['tren', /estacion|terminal|ferrocarril/.test(n) ? 0 : 2];
    case 'ferry_terminal':
      return /terminal|lanch|emboque|muelle|ferry|embarque/.test(n) ? ['lancha', 1] : null;
    case 'terminal':
    case 'aerodrome':
      return /^aeropuerto|^terminal \d/.test(n) && !/militar/.test(n) ? ['aeropuerto', 0] : null;
    case 'police':
      // Sin puestos de control, oficinas de trámites ni nada militar.
      if (!/polici|pnr|^\S+ estacion|^estacion/.test(n)) return null;
      return /control|sector|criminal|tecnic|transit|especial|guarda|minint/.test(n) ? null : ['policia', 1];
    case 'fuel':
      return ['gasolinera', 2];
    case 'university':
      return ['universidad', /^universidad/.test(n) ? 1 : 2];
    case 'park':
    case 'pedestrian':
      return /^(parque central|plaza de la revolucion)\b/.test(n) ? ['parque_central', 0] : null;
    default:
      return null;
  }
}

/** Lo justo para reconocerlo: sin títulos ni rutas de guagua, y sin cortar palabras ni poner puntos suspensivos. */
function acorta(nombre) {
  let n = nombre
    .replace(/\s*\([^)]*\)/g, '')
    .replace(/(^|\s)(Dra?|Cdte|Cmdte|Gral)\.?(?=\s)/gi, '')
    .replace(/(^|\s)(Comandante|Doctora?)(?=\s\p{Lu})/gu, '')
    // Las rutas que salen de una terminal: «A5-A6-A7…».
    .replace(/\s+[A-Z]?\d+(?:-[A-Z]*\d+[A-Z]*)+.*$/, '')
    .replace(/^(.{12,}?)(?:\s+-\s+|[,;]\s).*$/, '$1')
    .trim();
  if (n.length > LARGO) {
    n = n.replace(/\s(Cl[ií]nico|Quir[uú]rgico|Docente|Provincial|Municipal|Universitario|General|Internacional|Nacional(?:es)?|Intermunicipal(?:es)?)(?=[\s-])-?/gi, '');
  }
  const palabras = n.split(/\s+/);
  while (palabras.length > 2 && palabras.join(' ').length > LARGO) palabras.pop();
  // Un nombre entre comillas va entero o no va.
  const comillas = palabras.findLastIndex((p) => /^["«]/.test(p));
  if (comillas > 1 && !palabras.slice(comillas).some((p) => /["»][.,]?$/.test(p))) palabras.length = comillas;
  while (palabras.length > 1 && /^(de|del|la|las|los|el|y|e|en|a|-|san|santa|\p{L}\.)$/iu.test(palabras.at(-1))) palabras.pop();
  return palabras.join(' ').replace(/(\p{Ll}{4})\.$/u, '$1') || nombre;
}

const { sitios } = await leer(archivo, 2);
const todos = [];
const parques = [];
const pueblos = [];
for (const [capa, kind, detalle, bruto, lon, lat, rango] of sitios) {
  const nombre = bruto.trim();
  if (capa === 'places') {
    if (['city', 'town', 'village'].includes(detalle)) pueblos.push({ detalle, lon, lat, rango, nombre });
    continue;
  }
  if (capa !== 'pois' || !/\p{L}{2}/u.test(nombre)) continue;
  if (kind === 'park' && /^(parque|plaza)\b/i.test(nombre)) parques.push({ nombre, lon, lat });
  const e = queEs(kind, nombre);
  if (e) todos.push({ icono: e[0], nivel: e[1], nombre, lon, lat });
}

// El parque central de cada pueblo: OpenStreetMap pone ahí, o casi, el punto del pueblo. No dice cuál es, así que es el más próximo.
for (const p of pueblos) {
  const radio = p.detalle === 'city' ? 500 : 300;
  const [cerca] = parques.filter((q) => metros(p, q) <= radio)
    .sort((a, b) => metros(p, a) - metros(p, b) || compara(a.nombre, b.nombre));
  if (cerca) todos.push({ icono: 'parque_central', nivel: p.detalle === 'village' ? 1 : 0, pueblo: p.detalle !== 'city', ...cerca });
}

// El mismo sitio dibujado varias veces: cada andén de una estación, cada edificio de un hospital.
const CERCA = { terminal: 250, tren: 400, lancha: 150, hospital: 60, parque_central: 60 };
const orden = (a, b) => a.nivel - b.nivel || compara(a.icono, b.icono) || compara(a.nombre, b.nombre) || a.lat - b.lat || a.lon - b.lon;
const quedan = [];
for (const s of todos.sort(orden)) {
  const repetido = quedan.some((q) => q.icono === s.icono
    && metros(q, s) <= (q.nombre === s.nombre ? 400 : CERCA[s.icono] ?? 30));
  if (!repetido) quedan.push(s);
}

// Donde hay pocas, las que hay salen antes: en un pueblo, la gasolinera o la estación es lo que orienta.
// [nivel al que suben, cuántas bastan, metros del centro al borde de la pantalla a ese zoom]
for (const [nivel, bastan, borde] of [[0, 2, 3500], [1, 4, 1750]]) {
  for (const s of quedan) {
    if (s.nivel > nivel && quedan.filter((q) => q.nivel <= nivel && metros(q, s) <= borde).length < bastan) s.nivel = nivel;
  }
}
quedan.sort(orden);

const texto = JSON.stringify({
  type: 'FeatureCollection',
  features: quedan.map(({ icono, nivel, pueblo, nombre, lon, lat }) => {
    const corto = acorta(nombre);
    return {
      type: 'Feature',
      properties: { icono, nivel, corto, ...(pueblo ? { pueblo: 1 } : {}), ...(corto === nombre ? {} : { name: nombre }) },
      geometry: { type: 'Point', coordinates: [lon, lat].map((v) => Math.round(v * 1e5) / 1e5) },
    };
  }),
});
writeFileSync(new URL('../../assets/mapa/referencias.json', import.meta.url), `${texto}\n`);
const cuenta = {};
for (const q of quedan) (cuenta[q.icono] ??= [0, 0, 0])[q.nivel]++;
console.log(`${quedan.length} referencias, ${texto.length} letras`, cuenta);
