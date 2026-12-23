// Genera assets/mapa/lugares.bin: los nombres de Cuba para buscar y para saber en qué calle se está, sin internet.
//   cd tool/mapa && npm ci --ignore-scripts && node lugares.mjs            el mapa que guardó generar.sh
//   node lugares.mjs --desde RUTA [--fecha AAAAMMDD]                       otro archivo
// Hay que repetirlo al cambiar de mapa. Con el mismo mapa sale el mismo archivo. Tarda un minuto y usa unos 700 MB.
//
// Va comprimido con gzip, pero sin «.gz» en el nombre: Android descomprime y renombra los que lo llevan.
//
// Formato (dentro de gzip): 'LUG1', UNIDAD y el largo de cada columna (enteros de 32 bits, el menor delante) y las
// columnas seguidas. En ellas todo son enteros LEB128: «n» sin signo, «z» con signo en zigzag. Un punto es z lat + z lon en
// 1/UNIDAD de grado, como diferencia con otro.
//   textos   fecha · n tipos y sus nombres · n nombres (texto = n bytes y UTF-8) y los nombres, ordenados,
//            cada uno sin los bytes con los que empieza igual que el anterior
//   iguales  por nombre, n bytes iguales al principio · n bytes que siguen
//   zonas    n zonas · por zona: n nombre · z número de su ciudad − el suyo · n alcance en cientos de metros ·
//            n importancia · n lugares
//   nombres  por lugar, n nombre − el del lugar anterior de su zona (el primero, desde 0)
//   tipos    por lugar, n tipo + 16·importancia (0 a 31)
//   formas   por calle, n líneas · n vértice de su mitad, en la primera línea · por línea, n puntos
//   lat, lon por zona, su punto (desde la zona anterior) y los de sus lugares: el del sitio, desde la zona; los de la calle,
//            el primero desde la zona y cada uno de los demás, también al cambiar de línea, desde el anterior
//   municipios (la pone municipios_lugares.mjs, y entonces es 'LUG2') por lugar, z su número de municipio en
//            municipios.bin − el del lugar anterior (-1: ninguno)
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { gzipSync } from 'node:zlib';
import { leer } from './lugares_leer.mjs';
import { conMunicipios } from './municipios_lugares.mjs';
import { TIPOS, alcance, esCalle, tipoDeSitio } from './lugares_tipos.mjs';

const UNIDAD = 10000; // 11 m: lo que se aparta un punto, 5 m como mucho
const METROS = 111195; // un grado de latitud
const COS = Math.cos((21.5 * Math.PI) / 180);

const opcion = (n) => (process.argv.includes(n) ? process.argv[process.argv.indexOf(n) + 1] : undefined);
const guion = readFileSync(new URL('generar.sh', import.meta.url), 'utf8');
const fecha = opcion('--fecha') ?? /^FECHA=(\d+)/m.exec(guion)[1];
const archivo =
  opcion('--desde') ?? `${process.env.XDG_CACHE_HOME ?? `${homedir()}/.cache`}/soliciviajemoto/cuba-${fecha}.pmtiles`;
if (!existsSync(archivo)) {
  console.error(`lugares: no está ${archivo}. Ejecuta antes tool/mapa/generar.sh o usa --desde.`);
  process.exit(1);
}

/** Metros en un plano: a este tamaño basta (el error en Cuba es menor del 1 %). */
const plano = ([lon, lat]) => [lon * METROS * COS, lat * METROS];
const metros = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
const clave = (t) => t.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
/** Sin dibujos ni comillas: van sueltas o sin cerrar a menudo. */
const limpio = (t) => t.replace(/[\p{Extended_Pictographic}\p{Cf}\p{Co}\uFE0F\t"“”«»]/gu, '').replace(/\s+/g, ' ').trim();
const compara = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

/** Encuentra lo que hay cerca sin mirarlo todo. */
class Rejilla {
  constructor(lado) {
    this.lado = lado;
    this.celdas = new Map();
  }

  poner(p, valor) {
    const k = `${Math.floor(p[0] / this.lado)},${Math.floor(p[1] / this.lado)}`;
    if (!this.celdas.has(k)) this.celdas.set(k, []);
    this.celdas.get(k).push([p, valor]);
  }

  *cerca(p, radio) {
    const c = (v) => Math.floor(v / this.lado);
    for (let x = c(p[0] - radio); x <= c(p[0] + radio); x++) {
      for (let y = c(p[1] - radio); y <= c(p[1] + radio); y++) {
        for (const e of this.celdas.get(`${x},${y}`) ?? []) if (metros(e[0], p) <= radio) yield e[1];
      }
    }
  }
}

/** Separa en grupos lo que no se toca: [vecinos](i) da los índices unidos a i. */
function grupos(cuantos, vecinos) {
  const visto = new Uint8Array(cuantos);
  const salida = [];
  for (let i = 0; i < cuantos; i++) {
    if (visto[i]) continue;
    const grupo = [];
    const cola = [i];
    visto[i] = 1;
    while (cola.length) {
      const k = cola.pop();
      grupo.push(k);
      for (const j of vecinos(k)) {
        if (visto[j]) continue;
        visto[j] = 1;
        cola.push(j);
      }
    }
    salida.push(grupo.sort((a, b) => a - b));
  }
  return salida;
}

// --- Leer y elegir ---

const crudo = await leer(archivo);
const lugares = []; // {nombre, tipo, rango, p}
const nucleos = []; // los que dan zona: además, {alcance, barrio}
const repetidos = new Map();
for (const [capa, kind, detalle, bruto, lon, lat, rango] of crudo.sitios) {
  const nombre = limpio(bruto);
  const tipo = capa === 'places' ? (kind === 'neighbourhood' ? 'barrio' : 'localidad') : tipoDeSitio(kind, nombre);
  if (!nombre || !tipo) continue;
  // El mismo sitio dibujado dos veces, o las paradas de cada lado de la calle.
  const k = `${tipo}|${clave(nombre) || nombre}`;
  if (!repetidos.has(k)) repetidos.set(k, new Rejilla(400));
  const p = plano([lon, lat]);
  if (!repetidos.get(k).cerca(p, 400).next().done) continue;
  repetidos.get(k).poner(p, true);
  const lugar = { nombre, tipo, rango: Math.min(rango, 31), p };
  const radio = capa === 'places' ? alcance(detalle, rango) : tipo === 'barrio' ? 600 : 0;
  if (radio) nucleos.push(Object.assign(lugar, { radio, barrio: tipo === 'barrio' }));
  lugares.push(lugar);
}

/** Los núcleos en listas de números: se recorren enteros unas 200 000 veces. */
const lista = (entre) => ({ entre, x: Float64Array.from(entre, (k) => k.p[0]), y: Float64Array.from(entre, (k) => k.p[1]),
  r: Float64Array.from(entre, (k) => 1 / k.radio) });
const barrios = lista(nucleos.filter((k) => k.barrio));
const ciudades = lista(nucleos.filter((k) => !k.barrio));

/** El núcleo que mejor explica dónde está el punto, y a cuántas veces su alcance queda. */
function nucleo([px, py], { entre, x, y, r }) {
  let mejor = -1;
  let menor = Infinity;
  for (let i = 0; i < r.length; i++) {
    const dx = (x[i] - px) * r[i];
    const dy = (y[i] - py) * r[i];
    const d = dx * dx + dy * dy;
    if (d < menor) {
      mejor = i;
      menor = d;
    }
  }
  return { k: entre[mejor], veces: Math.sqrt(menor) };
}
const ciudadDe = (p) => nucleo(p, ciudades).k;
/** Metros que se puede apartar una calle simplificada: en el campo no hay otra al lado con la que confundirla. */
const tolerancia = (p) => (nucleo(p, ciudades).veces > 1.2 && nucleo(p, barrios).veces > 1.2 ? 25 : 9);
const zonaDe = (p) => {
  const [barrio, ciudad] = [nucleo(p, barrios), nucleo(p, ciudades)];
  // Un caserío más pegado que el barrio manda.
  return barrio.veces < 1.5 && barrio.veces <= Math.max(1, ciudad.veces) ? barrio.k : ciudad.k;
};

// --- Calles ---

/** Une los trozos que se tocan (el mapa los corta en cada cuadro). */
function unir(lineas) {
  const puntas = new Rejilla(20);
  lineas.forEach((l, i) => [l[0], l.at(-1)].forEach((p) => puntas.poner(p, i)));
  const quedan = new Set(lineas.keys());
  const salida = [];
  for (const i of lineas.keys()) {
    if (!quedan.delete(i)) continue;
    let linea = lineas[i];
    for (let vuelta = 0; vuelta < 2; vuelta++) {
      for (;;) {
        const fin = linea.at(-1);
        const j = [...puntas.cerca(fin, 5)].find((x) => quedan.has(x));
        if (j === undefined) break;
        quedan.delete(j);
        const otra = metros(lineas[j][0], fin) <= 5 ? lineas[j] : lineas[j].toReversed();
        linea = linea.concat(otra.slice(1));
      }
      linea = linea.toReversed();
    }
    salida.push(linea);
  }
  return salida;
}

/** Distancia de [p] al segmento a-b. */
function alSegmento(p, a, b) {
  const [dx, dy] = [b[0] - a[0], b[1] - a[1]];
  const largo = dx * dx + dy * dy;
  const t = largo ? Math.max(0, Math.min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / largo)) : 0;
  return Math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy);
}

const aLinea = (p, l) => l.slice(1).reduce((m, b, i) => Math.min(m, alSegmento(p, l[i], b)), Infinity);
const largoDe = (l) => l.slice(1).reduce((s, b, i) => s + metros(l[i], b), 0);

/** Douglas-Peucker. */
function simplifica(l, tolerancia) {
  if (l.length < 3) return l;
  let [peor, donde] = [0, 0];
  for (let i = 1; i < l.length - 1; i++) {
    const d = alSegmento(l[i], l[0], l.at(-1));
    if (d > peor) [peor, donde] = [d, i];
  }
  if (peor <= tolerancia) return [l[0], l.at(-1)];
  return [...simplifica(l.slice(0, donde + 1), tolerancia).slice(0, -1), ...simplifica(l.slice(donde), tolerancia)];
}

/** Puntos cada [paso] metros como mucho. */
function densa(l, paso) {
  const s = [l[0]];
  for (let i = 1; i < l.length; i++) {
    const n = Math.max(1, Math.ceil(metros(l[i - 1], l[i]) / paso));
    for (let k = 1; k <= n; k++) {
      s.push([l[i - 1][0] + ((l[i][0] - l[i - 1][0]) * k) / n, l[i - 1][1] + ((l[i][1] - l[i - 1][1]) * k) / n]);
    }
  }
  return s;
}

/** Fuera la otra mano de una avenida y los trozos que repiten lo que ya hay. */
function sinDobles(lineas) {
  const salida = [];
  for (const l of lineas.toSorted((a, b) => largoDe(b) - largoDe(a))) {
    if (!densa(l, 30).every((p) => salida.some((s) => aLinea(p, s) < 25))) salida.push(l);
  }
  return salida;
}

/** Pone la mitad de la calle como vértice de la primera línea: el punto de la calle más próximo a su centro. */
function conMitad(lineas) {
  const puntos = lineas.flatMap((l) => densa(l, 20));
  // A lo largo de la dirección en la que más se estira: así vale aunque esté partida en trozos.
  const media = [0, 1].map((k) => puntos.reduce((s, p) => s + p[k], 0) / puntos.length);
  let [xx, xy, yy] = [0, 0, 0];
  for (const p of puntos) {
    const [x, y] = [p[0] - media[0], p[1] - media[1]];
    xx += x * x;
    xy += x * y;
    yy += y * y;
  }
  const giro = Math.atan2(2 * xy, xx - yy) / 2;
  const avance = (p) => p[0] * Math.cos(giro) + p[1] * Math.sin(giro);
  const centro = puntos.toSorted((a, b) => avance(a) - avance(b))[puntos.length >> 1];
  let mejor = { d: Infinity };
  lineas.forEach((l, i) => {
    for (let k = 1; k < l.length; k++) {
      const d = alSegmento(centro, l[k - 1], l[k]);
      if (d < mejor.d) mejor = { d, i, k };
    }
  });
  const { i, k } = mejor;
  const l = lineas[i];
  const pegado = [k - 1, k].find((v) => metros(l[v], centro) < 20);
  const primera = pegado === undefined ? l.toSpliced(k, 0, centro) : l;
  return { lineas: [primera, ...lineas.toSpliced(i, 1)], mitad: pegado ?? k };
}

const porCalle = new Map();
for (const [kind, detalle, bruto, lineas] of crudo.calles) {
  const nombre = limpio(bruto);
  if (!nombre || !esCalle(kind, detalle)) continue;
  for (const l of lineas) {
    const linea = l.map(plano);
    const ciudad = ciudadDe(linea[linea.length >> 1]);
    const k = `${nombre}|${ciudad.nombre}|${ciudad.p}`;
    if (!porCalle.has(k)) porCalle.set(k, { nombre, trozos: [] });
    porCalle.get(k).trozos.push(linea);
  }
}
for (const { nombre, trozos } of porCalle.values()) {
  const rejilla = new Rejilla(300);
  trozos.forEach((l, i) => densa(l, 200).forEach((p) => rejilla.poner(p, i)));
  // Dos calles con el mismo nombre en la misma ciudad: las separan más de 600 m sin nada.
  const vecinos = (i) => new Set(densa(trozos[i], 200).flatMap((p) => [...rejilla.cerca(p, 600)]));
  for (const grupo of grupos(trozos.length, vecinos)) {
    let lineas = unir(grupo.map((i) => trozos[i])).map((l) => simplifica(l, tolerancia(l[l.length >> 1])));
    if (lineas.length > 1) lineas = sinDobles(lineas);
    const calle = conMitad(lineas);
    lugares.push({ nombre, tipo: 'calle', rango: 0, p: calle.lineas[0][calle.mitad], ...calle });
  }
}

// --- Escribir ---

const unidades = (p) => [Math.round((p[1] / METROS) * UNIDAD), Math.round((p[0] / METROS / COS) * UNIDAD)];
const COLUMNAS = ['textos', 'iguales', 'zonas', 'nombres', 'tipos', 'formas', 'lat', 'lon'];
const columnas = Object.fromEntries(COLUMNAS.map((c) => [c, []]));
function n(columna, v) {
  if (!Number.isInteger(v) || v < 0) throw new Error(`${columna}: ${v} no es un entero sin signo`);
  for (; v >= 128; v = Math.floor(v / 128)) columnas[columna].push((v % 128) | 128);
  columnas[columna].push(v);
}
const z = (columna, v) => n(columna, v < 0 ? -2 * v - 1 : 2 * v);
const texto = (t) => {
  const b = Buffer.from(t);
  n('textos', b.length);
  columnas.textos.push(...b);
};
let antes = [0, 0];
const punto = (p, desde = antes) => {
  const u = unidades(p);
  z('lat', u[0] - desde[0]);
  z('lon', u[1] - desde[1]);
  antes = u;
};

const nombres = [...new Set(lugares.map((l) => l.nombre))].sort(compara);
const numero = new Map(nombres.map((t, i) => [t, i]));
const deZona = new Map(nucleos.map((k) => [k, []]));
for (const l of lugares) deZona.get(zonaDe(l.p)).push(l);
const usadas = new Set(nucleos.filter((k) => deZona.get(k).length));
for (const k of usadas) usadas.add((k.ciudad = k.barrio ? ciudadDe(k.p) : k));
// Por franjas de 0,1°: vecinos seguidos, y así el archivo comprime más.
const franja = (k) => Math.floor(k.p[1] / 11000);
const zonas = [...usadas].sort((a, b) => franja(a) - franja(b) || a.p[0] - b.p[0] || compara(a.nombre, b.nombre));
const numeroZona = new Map(zonas.map((k, i) => [k, i]));

texto(fecha);
n('textos', TIPOS.length);
TIPOS.forEach(texto);
n('textos', nombres.length);
let anterior = Buffer.alloc(0);
for (const nombre of nombres) {
  const b = Buffer.from(nombre);
  let iguales = 0;
  while (iguales < anterior.length && anterior[iguales] === b[iguales]) iguales++;
  n('iguales', iguales);
  n('iguales', b.length - iguales);
  columnas.textos.push(...b.subarray(iguales));
  anterior = b;
}
n('zonas', zonas.length);
let zonaAntes = [0, 0];
const cuenta = Object.fromEntries(TIPOS.map((t) => [t, 0]));
for (const k of zonas) {
  const suyos = deZona.get(k).sort((a, b) => numero.get(a.nombre) - numero.get(b.nombre) || a.p[0] - b.p[0] || a.p[1] - b.p[1]);
  n('zonas', numero.get(k.nombre));
  z('zonas', numeroZona.get(k.ciudad) - numeroZona.get(k));
  n('zonas', k.radio / 100);
  n('zonas', k.rango);
  n('zonas', suyos.length);
  punto(k.p, zonaAntes);
  zonaAntes = antes;
  let nombreAntes = 0;
  for (const l of suyos) {
    cuenta[l.tipo]++;
    n('nombres', numero.get(l.nombre) - nombreAntes);
    nombreAntes = numero.get(l.nombre);
    n('tipos', TIPOS.indexOf(l.tipo) + 16 * l.rango);
    antes = zonaAntes;
    if (l.tipo !== 'calle') {
      punto(l.p);
      continue;
    }
    n('formas', l.lineas.length);
    n('formas', l.mitad);
    for (const linea of l.lineas) {
      n('formas', linea.length);
      linea.forEach((p) => punto(p));
    }
  }
}

// Cada columna por separado: lo parecido junto comprime un 15 % más.
const partes = [Buffer.from('LUG1'), Buffer.alloc(4 * (COLUMNAS.length + 1))];
partes[1].writeUInt32LE(UNIDAD);
COLUMNAS.forEach((c, i) => partes[1].writeUInt32LE(columnas[c].length, 4 * (i + 1)));
// Y la columna del municipio de cada lugar, que sale de municipios.bin: el archivo acaba siendo 'LUG2'.
const datos = conMunicipios(Buffer.concat([...partes, ...COLUMNAS.map((c) => Buffer.from(columnas[c]))]));

const destino = new URL('../../assets/mapa/lugares.bin', import.meta.url);
const gz = gzipSync(datos, { level: 9 });
writeFileSync(destino, gz);
console.log(`lugares: ${lugares.length} en ${zonas.length} zonas, ${nombres.length} nombres distintos`);
console.log(Object.entries(cuenta).map(([t, c]) => `${t} ${c}`).join(' · '));
console.log(`calles: ${lugares.reduce((s, l) => s + (l.lineas?.length ?? 0), 0)} líneas`);
console.log(`${datos.length} bytes, ${gz.length} comprimidos`);
