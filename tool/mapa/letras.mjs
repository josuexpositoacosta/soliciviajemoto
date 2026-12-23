// Pone en assets/mapa/letras/ una serie vacía por cada serie de letras que piden los nombres del mapa y no llevamos: dibujos
// («Hostal La Marina ⚓») y alguna letra cirílica colada. Sin el archivo, el motor web deja en blanco el cuadro entero y el
// nativo apunta un error; con él, solo falta esa letra.
//   cd tool/mapa && npm ci --ignore-scripts && node letras.mjs [--desde RUTA]
// Hay que repetirlo al cambiar de mapa. Tarda un par de minutos.
import { closeSync, existsSync, openSync, readFileSync, readSync, readdirSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { gunzipSync } from 'node:zlib';
import { VectorTile } from '@mapbox/vector-tile';
import Pbf from 'pbf';
import { PMTiles } from 'pmtiles';

const desde = process.argv.indexOf('--desde');
const fecha = /^FECHA=(\d+)/m.exec(readFileSync(new URL('generar.sh', import.meta.url), 'utf8'))[1];
const archivo = desde > 0 ? process.argv[desde + 1]
  : `${process.env.XDG_CACHE_HOME ?? `${homedir()}/.cache`}/soliciviajemoto/cuba-${fecha}.pmtiles`;
if (!existsSync(archivo)) {
  console.error(`letras: no está ${archivo}. Ejecuta antes tool/mapa/generar.sh o usa --desde.`);
  process.exit(1);
}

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

const series = new Set();
const { minLon, maxLon, minLat, maxLat, minZoom, maxZoom } = await mapa.getHeader();
for (let z = minZoom; z <= maxZoom; z++) {
  const x = (lon) => Math.floor(((lon + 180) / 360) * 2 ** z);
  const y = (lat) => Math.floor(((1 - Math.asinh(Math.tan((lat * Math.PI) / 180)) / Math.PI) / 2) * 2 ** z);
  for (let i = x(minLon); i <= x(maxLon); i++) {
    for (let j = y(maxLat); j <= y(minLat); j++) {
      const cuadro = await mapa.getZxy(z, i, j);
      if (!cuadro) continue;
      for (const capa of Object.values(new VectorTile(new Pbf(new Uint8Array(cuadro.data))).layers)) {
        for (let k = 0; k < capa.length; k++) {
          const p = capa.feature(k).properties;
          for (const texto of [p.name, p['name:es'], p.shield_text, p.addr_housenumber]) {
            // Por unidades de 16 bits, como las pide el motor web: un dibujo son dos.
            if (typeof texto === 'string') for (let n = 0; n < texto.length; n++) series.add(texto.charCodeAt(n) >> 8);
          }
        }
      }
    }
  }
}
closeSync(fd);

const letras = new URL('../../assets/mapa/letras/', import.meta.url);
let nuevas = 0;
for (const tipo of readdirSync(letras, { withFileTypes: true }).filter((d) => d.isDirectory())) {
  for (const s of series) {
    const rango = `${s * 256}-${s * 256 + 255}`;
    const destino = new URL(`${tipo.name}/${rango}.pbf`, letras);
    if (existsSync(destino)) continue;
    // glyphs { stacks { name, range } }, sin ninguna letra.
    const pbf = new Pbf();
    pbf.writeMessage(1, () => {
      pbf.writeStringField(1, tipo.name);
      pbf.writeStringField(2, rango);
    });
    writeFileSync(destino, pbf.finish());
    nuevas++;
  }
}
console.log(`letras: ${series.size} series en los nombres del mapa; ${nuevas} archivos vacíos nuevos`);
