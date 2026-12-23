// Lee assets/mapa/municipios.bin (formato en municipios.mjs) y dice en qué municipio cae un punto. Lo mismo que
// lib/features/lugares/municipios.dart.
import { readFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';

/** Fuera de todos (un muelle, un cayo, la costa simplificada), el del límite más próximo a menos de esto. */
const CERCA = 5000;
const METROS = 111195;
const COS = Math.cos((21.5 * Math.PI) / 180);

export function leerMunicipios(ruta = new URL('../../assets/mapa/municipios.bin', import.meta.url)) {
  const b = gunzipSync(readFileSync(ruta));
  let i = 4;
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
  const texto = () => {
    const largo = n();
    return b.toString('utf8', i, (i += largo));
  };
  const provincias = Array.from({ length: n() }, () => ({ nombre: texto(), lat: z() / 1e4, lon: z() / 1e4 }));
  const municipios = Array.from({ length: n() }, () => ({ nombre: texto(), provincia: n(), lat: z() / 1e4, lon: z() / 1e4 }));
  const bordes = municipios.map(() => []);
  let [la, lo] = [0, 0];
  for (let k = n(); k > 0; k--) {
    const quienes = Array.from({ length: n() }, n);
    const l = Array.from({ length: n() }, () => [(la += z()) / 1e4, (lo += z()) / 1e4]);
    for (let p = 1; p < l.length; p++) for (const q of quienes) bordes[q].push([l[p - 1], l[p]]);
  }
  const cajas = bordes.map((l) => {
    const c = [Infinity, Infinity, -Infinity, -Infinity];
    for (const [a] of l) {
      c[0] = Math.min(c[0], a[0]);
      c[1] = Math.min(c[1], a[1]);
      c[2] = Math.max(c[2], a[0]);
      c[3] = Math.max(c[3], a[1]);
    }
    return c;
  });
  return { provincias, municipios, bordes, cajas };
}

/** Número del municipio del punto, o -1. */
export function municipioDe({ bordes, cajas }, y, x) {
  const margen = CERCA / METROS;
  for (let i = 0; i < bordes.length; i++) {
    const c = cajas[i];
    if (y < c[0] || y > c[2] || x < c[1] || x > c[3]) continue;
    let dentro = false;
    for (const [a, b] of bordes[i]) {
      if (a[0] > y !== b[0] > y && x < a[1] + ((y - a[0]) / (b[0] - a[0])) * (b[1] - a[1])) dentro = !dentro;
    }
    if (dentro) return i;
  }
  let [mejor, menor] = [-1, CERCA];
  for (let i = 0; i < bordes.length; i++) {
    const c = cajas[i];
    if (y < c[0] - margen || y > c[2] + margen || x < c[1] - margen * 1.1 || x > c[3] + margen * 1.1) continue;
    for (const [a, b] of bordes[i]) {
      const [ax, ay] = [(a[1] - x) * METROS * COS, (a[0] - y) * METROS];
      const [dx, dy] = [(b[1] - a[1]) * METROS * COS, (b[0] - a[0]) * METROS];
      const largo = dx * dx + dy * dy;
      const t = largo ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / largo)) : 0;
      const d = Math.hypot(ax + t * dx, ay + t * dy);
      if (d < menor) [mejor, menor] = [i, d];
    }
  }
  return mejor;
}
