// Genera assets/mapa/calles.bin: las calles de Cuba para calcular el camino en el teléfono, sin internet.
//   node tool/mapa/calles.mjs cuba.osm.pbf [--zona OESTE,SUR,ESTE,NORTE] [--salida RUTA]
// El extracto se baja de https://download.geofabrik.de/central-america/cuba-latest.osm.pbf (64 MB, no va a git). No usa
// bibliotecas. Con el mismo extracto sale el mismo archivo. Tarda menos de un minuto y usa menos de 1 GB.
//
// Se quedan las vías por las que pasa un carro, una moto o un bicitaxi: sin aceras, escaleras, peatonales, ciclovías ni
// senderos (salvo los marcados para motos), y sin lo privado. Fuera también los trozos sin unir al resto o de los que no
// se puede volver. No se guardan los giros prohibidos.
//
// Formato. Coordenadas en 1/100000 de grado (1,1 m). Todo lo de 32 bits, el byte menor delante:
//   cabecera, 8 enteros: 'CAL1' · fecha AAAAMMDD · celdas · sur · oeste · lado de una celda · cruces · tramos
//   por celda, 4 enteros, ordenadas por clave: clave (fila·4096 + columna) · dónde empieza · cruces · tramos
//   por celda, sus bytes, con enteros LEB128 («n» sin signo, «z» con signo en zigzag):
//     por cruce: z lat, z lon, como diferencia con el anterior (el primero, con la esquina de la celda)
//     por tramo, ordenados por su cruce «a»:
//       un byte: clase (0-7) + 8 firme malo + 16 solo de a a b + 32 solo de b a a + 64 «b» en otra celda + 128 con curvas
//       n a − la del tramo anterior
//       z b − a; si está en otra celda: z número de su celda − el de esta, n cruce, z lat y z lon desde a
//       con curvas: n cuántos puntos, y cada uno z lat, z lon desde el anterior (el primero, desde a)
// Un tramo entre dos celdas va en las dos, visto desde cada una.
import { writeFileSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { fecha, puntos, vias } from './calles_leer.mjs';

const UNIDAD = 100000;
const LADO = 5000; // de celda: 0,05°, unos 5 km
const TOLERANCIA = 4; // metros que se aparta la línea dibujada
const TRAMO_MAX = 2000; // más largos se parten: el motor busca la calle más próxima mirando solo las celdas de alrededor
const RED_MIN = 20000; // metros: una red suelta más corta no lleva a ningún sitio

const opcion = (n) => (process.argv.includes(n) ? process.argv[process.argv.indexOf(n) + 1] : undefined);
const archivo = process.argv[2];
if (!archivo || archivo.startsWith('--')) {
  console.error('calles: falta el extracto. node tool/mapa/calles.mjs cuba.osm.pbf');
  process.exit(1);
}
const zona = opcion('--zona')?.split(',').map((v) => Number(v) * UNIDAD);

// El orden es el de `Via` en lib/features/rutas/calles.dart.
const CLASES = {
  motorway: 0, motorway_link: 0, trunk: 1, trunk_link: 1, primary: 2, primary_link: 2, secondary: 3, secondary_link: 3,
  tertiary: 4, tertiary_link: 4, unclassified: 5, residential: 5, road: 5, living_street: 6, service: 6, track: 7, path: 7,
};
const MALO = new Set(['unpaved', 'compacted', 'gravel', 'fine_gravel', 'pebblestone', 'ground', 'dirt', 'earth', 'sand', 'grass',
  'mud', 'cobblestone', 'sett', 'unhewn_cobblestone', 'rock', 'wood']);
const FIRME_MALO = new Set(['bad', 'very_bad', 'horrible', 'very_horrible', 'impassable']);
const NO = new Set(['no', 'private', 'agricultural', 'forestry', 'emergency', 'military']);
const SI = new Set(['yes', 'designated', 'permissive', 'destination']);

/** Clase, firme y sentido (0, 1 el del dibujo, 2 al revés) de una vía, o null si no vale. */
function comoEs(e) {
  const clase = CLASES[e.highway];
  if (clase === undefined || e.area === 'yes') return null;
  const permiso = e.motor_vehicle ?? e.vehicle ?? e.access;
  const moto = SI.has(e.motorcycle);
  if (e.highway === 'path' ? !moto && !SI.has(e.motor_vehicle) : NO.has(permiso) && !moto) return null;
  const malo = MALO.has(e.surface) || FIRME_MALO.has(e.smoothness) ? 1 : 0;
  const glorieta = e.junction === 'roundabout' || e.junction === 'circular';
  const sentido = ['yes', '1', 'true'].includes(e.oneway) ? 1
    : ['-1', 'reverse'].includes(e.oneway) ? 2
    : e.oneway === undefined && (glorieta || e.highway === 'motorway') ? 1 : 0;
  return { clase, malo, sentido };
}

// --- Leer ---

const crudas = []; // {clase, malo, sentido, ids}
const { prohibidos } = vias(archivo, (e, ids) => {
  const v = comoEs(e);
  if (v && ids.length > 1) crudas.push(Object.assign(v, { ids: Float64Array.from(ids) }));
});
const todos = new Float64Array(crudas.reduce((s, v) => s + v.ids.length, 0));
crudas.reduce((i, v) => (todos.set(v.ids, i), i + v.ids.length), 0);
todos.sort();
let distintos = 0;
for (const id of todos) if (!distintos || todos[distintos - 1] !== id) todos[distintos++] = id;
const ids = todos.slice(0, distintos);
const { lat, lon } = puntos(archivo, ids);
const falta = new Uint8Array(distintos);
for (let i = 0; i < distintos; i++) {
  // Un 1 que falta en el extracto, o fuera del recorte.
  if (Number.isNaN(lat[i])) falta[i] = 1;
  lat[i] = Math.round(lat[i] / 100);
  lon[i] = Math.round(lon[i] / 100);
  if (zona && (lon[i] < zona[0] || lat[i] < zona[1] || lon[i] > zona[2] || lat[i] > zona[3])) falta[i] = 1;
}
function indice(id) {
  let [a, b] = [0, distintos];
  while (a < b) {
    const m = (a + b) >> 1;
    if (ids[m] < id) a = m + 1;
    else b = m;
  }
  return a;
}

const M = 111195 / UNIDAD;
const cos = Float64Array.from({ length: 91 * 10 }, (_, i) => Math.cos((i * Math.PI) / 1800));
/** Metros entre dos puntos [lat, lon] en unidades. */
const metros = (p, q) => Math.hypot(p[0] - q[0], (p[1] - q[1]) * cos[Math.round((p[0] / UNIDAD) * 10)]) * M;
const largo = (l) => l.slice(1).reduce((s, q, i) => s + metros(l[i], q), 0);

// --- Tramos entre cruces ---

const usos = new Uint8Array(distintos);
let vistas = [];
for (const v of crudas) {
  let actual = [];
  const cierra = () => {
    if (actual.length > 1) vistas.push({ ...v, ids: undefined, l: actual });
    actual = [];
  };
  for (const id of v.ids) {
    const i = indice(id);
    if (falta[i]) cierra();
    else if (actual.at(-1) !== i) actual.push(i);
  }
  cierra();
}
crudas.length = 0;
const usa = (i) => (usos[i] = Math.min(255, usos[i] + 1));
for (const { l } of vistas) {
  l.forEach(usa);
  usa(l[0]);
  usa(l.at(-1));
}
let tramos = [];
for (const v of vistas) {
  let desde = 0;
  for (let j = 1; j < v.l.length; j++) {
    if (usos[v.l[j]] > 1) {
      tramos.push({ clase: v.clase, malo: v.malo, sentido: v.sentido, l: v.l.slice(desde, j + 1) });
      desde = j;
    }
  }
}
vistas = null;

// --- Solo donde se puede ir y volver ---

/** Componente fuertemente conexa de cada punto (Tarjan, sin recursión). */
function componentes() {
  const cuantos = new Int32Array(distintos + 1);
  const arcos = tramos.flatMap(({ l, sentido }) => {
    const [a, b] = [l[0], l.at(-1)];
    return sentido === 0 ? [a, b, b, a] : sentido === 1 ? [a, b] : [b, a];
  });
  for (let i = 0; i < arcos.length; i += 2) cuantos[arcos[i] + 1]++;
  for (let i = 0; i < distintos; i++) cuantos[i + 1] += cuantos[i];
  const lugar = cuantos.slice();
  const destino = new Int32Array(arcos.length / 2);
  for (let i = 0; i < arcos.length; i += 2) destino[lugar[arcos[i]]++] = arcos[i + 1];
  const orden = new Int32Array(distintos);
  const bajo = new Int32Array(distintos);
  const siguiente = cuantos.slice(0, distintos);
  const de = new Int32Array(distintos).fill(-1);
  const pila = [];
  let [n, c] = [0, 0];
  for (let raiz = 0; raiz < distintos; raiz++) {
    if (orden[raiz] || cuantos[raiz] === cuantos[raiz + 1]) continue;
    const camino = [raiz];
    orden[raiz] = bajo[raiz] = ++n;
    pila.push(raiz);
    while (camino.length) {
      const u = camino.at(-1);
      if (siguiente[u] < cuantos[u + 1]) {
        const v = destino[siguiente[u]++];
        if (!orden[v]) {
          orden[v] = bajo[v] = ++n;
          pila.push(v);
          camino.push(v);
        } else if (de[v] < 0) bajo[u] = Math.min(bajo[u], orden[v]);
        continue;
      }
      camino.pop();
      if (camino.length) bajo[camino.at(-1)] = Math.min(bajo[camino.at(-1)], bajo[u]);
      if (bajo[u] !== orden[u]) continue;
      for (let v = -1; v !== u;) de[(v = pila.pop())] = c;
      c++;
    }
  }
  return de;
}

const coordenadas = (l) => l.map((i) => [lat[i], lon[i]]);
const kmTodos = tramos.reduce((s, t) => s + largo(coordenadas(t.l)), 0);
const de = componentes();
const red = new Map();
for (const { l } of tramos) {
  const c = de[l[0]];
  if (c >= 0 && c === de[l.at(-1)]) red.set(c, (red.get(c) ?? 0) + largo(coordenadas(l)));
}
const sirve = (c) => (red.get(c) ?? 0) >= (zona ? RED_MIN / 4 : RED_MIN);
tramos = tramos.filter(({ l }) => de[l[0]] === de[l.at(-1)] && sirve(de[l[0]]));

// --- Unir los tramos que siguen sin que haya cruce, y simplificar ---

const tocan = new Map();
tramos.forEach((t, i) => [t.l[0], t.l.at(-1)].forEach((p) => {
  if (!tocan.has(p)) tocan.set(p, []);
  tocan.get(p).push(i);
}));
const vuelta = (t) => ({ ...t, sentido: [0, 2, 1][t.sentido], l: t.l.toReversed() });
for (const [p, dos] of tocan) {
  if (dos.length !== 2 || dos[0] === dos[1]) continue;
  let [t, u] = dos.map((i) => tramos[i]);
  if (t.l.at(-1) !== p) t = vuelta(t);
  if (u.l[0] !== p) u = vuelta(u);
  if (t.clase !== u.clase || t.malo !== u.malo || t.sentido !== u.sentido || t.l[0] === u.l.at(-1)) continue;
  tramos[dos[0]] = { ...t, l: [...t.l, ...u.l.slice(1)] };
  tramos[dos[1]] = null;
  const fin = tocan.get(u.l.at(-1));
  fin[fin.indexOf(dos[1])] = dos[0];
}
tramos = tramos.filter(Boolean);

/** Douglas-Peucker. */
function simplifica(l) {
  if (l.length < 3) return l;
  const [a, b] = [l[0], l.at(-1)];
  const c = cos[Math.round((a[0] / UNIDAD) * 10)];
  const [dx, dy] = [(b[1] - a[1]) * c, b[0] - a[0]];
  const cuadrado = dx * dx + dy * dy;
  let [peor, donde] = [0, 0];
  for (let i = 1; i < l.length - 1; i++) {
    const [x, y] = [(l[i][1] - a[1]) * c, l[i][0] - a[0]];
    const t = cuadrado ? Math.max(0, Math.min(1, (x * dx + y * dy) / cuadrado)) : 0;
    const d = Math.hypot(x - t * dx, y - t * dy) * M;
    if (d > peor) [peor, donde] = [d, i];
  }
  if (peor <= TOLERANCIA) return [a, b];
  return [...simplifica(l.slice(0, donde + 1)).slice(0, -1), ...simplifica(l.slice(donde))];
}

/** Con puntos cada TRAMO_MAX/4 como mucho: un pedraplén puede ser una sola recta de kilómetros. */
function densa(l) {
  const s = [l[0]];
  for (let i = 1; i < l.length; i++) {
    const n = Math.ceil(metros(l[i - 1], l[i]) / (TRAMO_MAX / 4));
    for (let k = 1; k < n; k++) s.push([0, 1].map((e) => Math.round(l[i - 1][e] + ((l[i][e] - l[i - 1][e]) * k) / n)));
    s.push(l[i]);
  }
  return s;
}

const cruces = []; // {p, celda, numero}
const deCruce = new Map();
const cruce = (i) => {
  if (!deCruce.has(i)) deCruce.set(i, cruces.push({ p: [lat[i], lon[i]] }) - 1);
  return deCruce.get(i);
};
const finales = []; // {clase, malo, sentido, a, b, l}
let [kmAntes, kmDespues] = [0, 0];
for (const t of tramos) {
  const l = densa(coordenadas(t.l));
  const total = largo(l);
  kmAntes += total;
  // Una vuelta que acaba donde empieza se parte: un tramo une dos cruces distintos.
  const partes = Math.max(t.l[0] === t.l.at(-1) ? 3 : 1, Math.ceil(total / (TRAMO_MAX / 1.5)));
  let [a, desde, va, corte] = [cruce(t.l[0]), 0, 0, 1];
  for (let j = 1; j < l.length; j++) {
    va += metros(l[j - 1], l[j]);
    const fin = j === l.length - 1;
    if (!fin && (partes === 1 || va < (total * corte) / partes)) continue;
    const b = fin ? cruce(t.l.at(-1)) : cruces.push({ p: l[j] }) - 1;
    if (a !== b) finales.push({ clase: t.clase, malo: t.malo, sentido: t.sentido, a, b, l: simplifica(l.slice(desde, j + 1)) });
    [a, desde] = [b, j];
    while (!fin && va >= (total * corte) / partes) corte++;
  }
}
tramos = null;
for (const t of finales) kmDespues += largo(t.l);

// --- Celdas ---

const minimo = (e) => cruces.reduce((m, c) => Math.min(m, c.p[e]), Infinity);
const [SUR, OESTE] = [0, 1].map((e) => Math.floor(minimo(e) / LADO) * LADO);
/** Orden de Hilbert: los vecinos quedan seguidos, y sus diferencias caben en un byte. */
function hilbert(x, y) {
  let d = 0;
  for (let s = 4096; s > 0; s >>= 1) {
    const rx = x & s ? 1 : 0;
    const ry = y & s ? 1 : 0;
    d += s * s * ((3 * rx) ^ ry);
    if (!ry) {
      if (rx) [x, y] = [8191 - x, 8191 - y];
      [x, y] = [y, x];
    }
  }
  return d;
}
const porCelda = new Map();
cruces.forEach((c, i) => {
  const [f, k] = [Math.floor((c.p[0] - SUR) / LADO), Math.floor((c.p[1] - OESTE) / LADO)];
  c.clave = f * 4096 + k;
  c.orden = hilbert(c.p[1] - OESTE - k * LADO, c.p[0] - SUR - f * LADO);
  if (!porCelda.has(c.clave)) porCelda.set(c.clave, { clave: c.clave, cruces: [], tramos: [] });
  porCelda.get(c.clave).cruces.push(i);
});
const celdas = [...porCelda.values()].sort((a, b) => a.clave - b.clave);
celdas.forEach((c, n) => {
  c.cruces.sort((i, j) => cruces[i].orden - cruces[j].orden || cruces[i].p[0] - cruces[j].p[0] || cruces[i].p[1] - cruces[j].p[1] || i - j);
  if (c.cruces.length > 65536) throw new Error('Demasiados cruces en una celda: baja LADO');
  c.cruces.forEach((i, k) => Object.assign(cruces[i], { celda: n, numero: k }));
});
if (celdas.length > 32767) throw new Error('Demasiadas celdas: sube LADO');
for (const t of finales) {
  const alReves = { ...t, a: t.b, b: t.a, sentido: [0, 2, 1][t.sentido], l: t.l.toReversed() };
  const [a, b] = [cruces[t.a], cruces[t.b]];
  if (a.celda !== b.celda) {
    celdas[a.celda].tramos.push(t);
    celdas[b.celda].tramos.push(alReves);
  } else celdas[a.celda].tramos.push(a.numero <= b.numero ? t : alReves);
}

// --- Escribir ---

let salida = [];
function n(v) {
  if (!Number.isInteger(v) || v < 0) throw new Error(`${v} no es un entero sin signo`);
  for (; v >= 128; v = Math.floor(v / 128)) salida.push((v % 128) | 128);
  salida.push(v);
}
const z = (v) => n(v < 0 ? -2 * v - 1 : 2 * v);
const paso = (desde, p) => {
  z(p[0] - desde[0]);
  z(p[1] - desde[1]);
  return p;
};
const trozos = [];
const tabla = [];
let inicio = 32 + 16 * celdas.length;
for (const [k, c] of celdas.entries()) {
  salida = [];
  let antes = [SUR + (c.clave >> 12) * LADO, OESTE + (c.clave & 4095) * LADO];
  for (const i of c.cruces) antes = paso(antes, cruces[i].p);
  c.tramos.sort((t, u) => cruces[t.a].numero - cruces[u.a].numero || cruces[t.b].celda - cruces[u.b].celda
    || cruces[t.b].numero - cruces[u.b].numero || t.clase - u.clase || largo(t.l) - largo(u.l));
  let a = 0;
  for (const t of c.tramos) {
    const [de, a1, b1] = [t.l[0], cruces[t.a], cruces[t.b]];
    const fuera = b1.celda !== k;
    salida.push(t.clase + 8 * t.malo + 16 * t.sentido + (fuera ? 64 : 0) + (t.l.length > 2 ? 128 : 0));
    n(a1.numero - a);
    a = a1.numero;
    if (fuera) {
      z(b1.celda - k);
      n(b1.numero);
      paso(de, b1.p);
    } else z(b1.numero - a);
    if (t.l.length > 2) {
      n(t.l.length - 2);
      t.l.slice(1, -1).reduce(paso, de);
    }
  }
  tabla.push(c.clave, inicio, c.cruces.length, c.tramos.length);
  trozos.push(Buffer.from(salida));
  inicio += salida.length;
}
const cabecera = Buffer.alloc(32 + 4 * tabla.length);
cabecera.write('CAL1');
[Number(fecha(archivo)), celdas.length, SUR, OESTE, LADO, cruces.length, finales.length, ...tabla]
  .forEach((v, i) => cabecera.writeInt32LE(v, 4 * (i + 1)));
const datos = Buffer.concat([cabecera, ...trozos]);
const destino = opcion('--salida') ?? new URL('../../assets/mapa/calles.bin', import.meta.url);
writeFileSync(destino, datos);

const km = (m) => Math.round(m / 1000);
console.log(`calles: ${cruces.length} cruces, ${finales.length} tramos, ${km(kmAntes)} km (${km(kmTodos - kmAntes)} km sueltos, fuera)`);
console.log(`redes separadas: ${[...red.entries()].filter(([c]) => sirve(c)).map(([, m]) => `${km(m)} km`).join(', ')}`);
console.log(`simplificar quita el ${((1 - kmDespues / kmAntes) * 100).toFixed(2)} % del largo · giros prohibidos sin guardar: ${prohibidos}`);
console.log(`${celdas.length} celdas, la mayor de ${Math.max(...celdas.map((c) => c.cruces.length))} cruces`);
console.log(`${datos.length} bytes, ${gzipSync(datos, { level: 9 }).length} con gzip · memoria ${process.resourceUsage().maxRSS >> 10} MB`);
