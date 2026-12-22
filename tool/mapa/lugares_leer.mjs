// Saca del mapa (.pmtiles) todo lo que tiene nombre: sitios, localidades y tramos de calle. Lo usa lugares.mjs.
// Reparte Cuba en bandas de longitud, una por hilo, a zoom 15: casi todas las farmacias y paradas solo están ahí.
import { closeSync, openSync, readSync } from 'node:fs';
import { Worker, isMainThread, parentPort, workerData } from 'node:worker_threads';
import { gunzipSync } from 'node:zlib';
import { VectorTile } from '@mapbox/vector-tile';
import Pbf from 'pbf';
import { PMTiles } from 'pmtiles';

const ZOOM = 15;
const [OESTE, SUR, ESTE, NORTE] = [-85.0, 19.7, -74.0, 23.35];
const columna = (lon) => Math.floor(((lon + 180) / 360) * 2 ** ZOOM);
const fila = (lat) => Math.floor(((1 - Math.asinh(Math.tan((lat * Math.PI) / 180)) / Math.PI) / 2) * 2 ** ZOOM);

/** Punto de un cuadro en [longitud, latitud]. */
function grados(x, y, largo, p) {
  return [
    ((x + p.x / largo) / 2 ** ZOOM) * 360 - 180,
    (Math.atan(Math.sinh(Math.PI * (1 - (2 * (y + p.y / largo)) / 2 ** ZOOM))) * 180) / Math.PI,
  ];
}

/** Recorta un tramo al cuadro [0, largo]; null si queda fuera. Los bordes repetidos sobran: ya van en el vecino. */
function recorta(a, b, largo) {
  let [t0, t1] = [0, 1];
  const [dx, dy] = [b.x - a.x, b.y - a.y];
  for (const [p, q] of [[-dx, a.x], [dx, largo - a.x], [-dy, a.y], [dy, largo - a.y]]) {
    if (p === 0) {
      if (q < 0) return null;
    } else if (p < 0) t0 = Math.max(t0, q / p);
    else t1 = Math.min(t1, q / p);
  }
  if (t0 >= t1) return null;
  return [
    { x: a.x + t0 * dx, y: a.y + t0 * dy, entero: t0 === 0 },
    { x: a.x + t1 * dx, y: a.y + t1 * dy, entero: t1 === 1 },
  ];
}

/** Las líneas de una calle dentro de su cuadro. */
function lineas(geometria, x, y, largo) {
  const salida = [];
  for (const linea of geometria) {
    let actual = null;
    for (let i = 1; i < linea.length; i++) {
      const r = recorta(linea[i - 1], linea[i], largo);
      if (!r) {
        actual = null;
        continue;
      }
      if (!actual) salida.push((actual = [grados(x, y, largo, r[0])]));
      actual.push(grados(x, y, largo, r[1]));
      if (!r[1].entero) actual = null;
    }
  }
  return salida;
}

async function leerBanda({ archivo, desde, hasta }) {
  const fd = openSync(archivo, 'r');
  const mapa = new PMTiles(
    {
      getKey: () => archivo,
      getBytes: async (inicio, cuantos) => {
        const b = Buffer.alloc(cuantos);
        const n = readSync(fd, b, 0, cuantos, inicio);
        return { data: b.buffer.slice(b.byteOffset, b.byteOffset + n) };
      },
    },
    undefined,
    async (b, compresion) => {
      if (compresion <= 1) return b;
      const u = gunzipSync(Buffer.from(b));
      return u.buffer.slice(u.byteOffset, u.byteOffset + u.byteLength);
    },
  );
  const sitios = [];
  const calles = [];
  for (let x = desde; x < hasta; x++) {
    for (let y = fila(NORTE); y <= fila(SUR); y++) {
      const cuadro = await mapa.getZxy(ZOOM, x, y);
      if (!cuadro) continue;
      const capas = new VectorTile(new Pbf(new Uint8Array(cuadro.data))).layers;
      for (const capa of ['pois', 'places', 'roads']) {
        for (let i = 0; i < (capas[capa]?.length ?? 0); i++) {
          const f = capas[capa].feature(i);
          const p = f.properties;
          const nombre = (p['name:es'] || p.name || '').normalize('NFC').replace(/\s+/g, ' ').trim();
          if (!nombre) continue;
          const g = f.loadGeometry();
          if (f.type === 2) {
            const l = lineas(g, x, y, f.extent);
            if (l.length) calles.push([p.kind ?? '', p.kind_detail ?? '', nombre, l]);
          } else if (f.type === 1) {
            const punto = g[0][0];
            if (punto.x < 0 || punto.y < 0 || punto.x >= f.extent || punto.y >= f.extent) continue;
            const [lon, lat] = grados(x, y, f.extent, punto);
            sitios.push([capa, p.kind ?? '', p.kind_detail ?? '', nombre, lon, lat, p.population_rank ?? 0]);
          }
        }
      }
    }
  }
  closeSync(fd);
  return { sitios, calles };
}

/** Todo lo que tiene nombre. El orden no depende de cuántos hilos haya. */
export async function leer(archivo, hilos = 4) {
  const [x0, x1] = [columna(OESTE), columna(ESTE) + 1];
  const corte = (i) => Math.round(x0 + ((x1 - x0) * i) / hilos);
  const bandas = await Promise.all(
    Array.from({ length: hilos }, (_, i) => new Promise((bien, mal) => {
      const datos = { archivo, desde: corte(i), hasta: corte(i + 1) };
      new Worker(new URL(import.meta.url), { workerData: datos }).once('message', bien).once('error', mal);
    })),
  );
  return { sitios: bandas.flatMap((b) => b.sitios), calles: bandas.flatMap((b) => b.calles) };
}

if (!isMainThread) parentPort.postMessage(await leerBanda(workerData));
