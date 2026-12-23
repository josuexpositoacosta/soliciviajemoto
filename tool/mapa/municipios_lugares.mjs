// Apunta en el índice de lugares el municipio de cada uno. Lo hace lugares.mjs al final; suelto, pone al día el índice que
// ya hay cuando solo cambian los límites (ligero, no necesita el mapa):
//   node tool/mapa/municipios_lugares.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { gunzipSync, gzipSync } from 'node:zlib';
import { leerMunicipios, municipioDe } from './municipios_leer.mjs';

const COLUMNAS = 8;

/** Los lugares de un índice ('LUG1', o 'LUG2' sin contar su última columna), en el mismo orden: [lat, lon] en grados. */
function puntosDe(datos, columnas) {
  const unidad = datos.readUInt32LE(4);
  const lectores = columnas.map((b) => {
    let i = 0;
    const n = () => {
      let v = 0;
      for (let peso = 1; ; peso *= 128) {
        const x = b[i++];
        v += (x & 127) * peso;
        if (x < 128) return v;
      }
    };
    const z = () => {
      const v = n();
      return v % 2 ? -(v + 1) / 2 : v / 2;
    };
    /** Avanza [largo] bytes y devuelve dónde estaba. */
    const salta = (largo) => (i += largo) - largo;
    return { n, z, salta, b };
  });
  const [textos, , zonas, nombres, tipos, formas, lat, lon] = lectores;
  // De los textos solo hacen falta los tipos, para saber cuál es la calle.
  textos.salta(textos.n()); // la fecha
  let calle = -1;
  for (let i = 0, cuantos = textos.n(); i < cuantos; i++) {
    const largo = textos.n();
    const desde = textos.salta(largo);
    if (textos.b.toString('utf8', desde, desde + largo) === 'calle') calle = i;
  }
  const lugares = Array.from({ length: zonas.n() }, () => {
    zonas.n();
    zonas.z();
    zonas.n();
    zonas.n();
    return zonas.n();
  });
  const puntos = [];
  let [zLa, zLo] = [0, 0];
  for (const cuantos of lugares) {
    zLa += lat.z();
    zLo += lon.z();
    for (let l = 0; l < cuantos; l++) {
      nombres.n();
      if (tipos.n() % 16 !== calle) {
        puntos.push([(zLa + lat.z()) / unidad, (zLo + lon.z()) / unidad]);
        continue;
      }
      let [la, lo] = [zLa, zLo];
      const lineas = formas.n();
      const mitad = formas.n();
      let k = 0;
      for (let i = 0; i < lineas; i++) {
        for (let p = formas.n(); p > 0; p--, k++) {
          la += lat.z();
          lo += lon.z();
          if (k === mitad) puntos.push([la / unidad, lo / unidad]);
        }
      }
    }
  }
  return puntos;
}

/** El índice sin comprimir, con la columna de municipios: 'LUG2'. */
export function conMunicipios(datos, limites = leerMunicipios()) {
  const cuantas = datos.toString('latin1', 0, 4) === 'LUG2' ? COLUMNAS + 1 : COLUMNAS;
  let desde = 4 + 4 * (cuantas + 1);
  const columnas = [];
  for (let c = 0; c < cuantas; c++) {
    const largo = datos.readUInt32LE(8 + 4 * c);
    if (c < COLUMNAS) columnas.push(datos.subarray(desde, desde + largo));
    desde += largo;
  }
  const municipios = [];
  let antes = 0;
  for (const [la, lo] of puntosDe(datos, columnas)) {
    const m = municipioDe(limites, la, lo);
    let v = m >= antes ? 2 * (m - antes) : 2 * (antes - m) - 1;
    antes = m;
    for (; v >= 128; v = Math.floor(v / 128)) municipios.push((v % 128) | 128);
    municipios.push(v);
  }
  columnas.push(Buffer.from(municipios));
  const cabecera = Buffer.alloc(4 + 4 * (COLUMNAS + 2));
  cabecera.write('LUG2');
  cabecera.writeUInt32LE(datos.readUInt32LE(4), 4);
  columnas.forEach((c, i) => cabecera.writeUInt32LE(c.length, 8 + 4 * i));
  return Buffer.concat([cabecera, ...columnas]);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const archivo = new URL('../../assets/mapa/lugares.bin', import.meta.url);
  const antes = readFileSync(archivo);
  const gz = gzipSync(conMunicipios(gunzipSync(antes)), { level: 9 });
  writeFileSync(archivo, gz);
  console.log(`lugares: de ${antes.length} a ${gz.length} bytes comprimidos`);
}
