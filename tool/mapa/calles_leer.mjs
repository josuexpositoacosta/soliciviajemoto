// Lee de un extracto de OpenStreetMap (.osm.pbf) las vías por las que se puede ir. Lo usa calles.mjs.
// Sin bibliotecas: el formato son bloques zlib con protobuf dentro (https://wiki.openstreetmap.org/wiki/PBF_Format).
// Se recorre dos veces, primero las vías y luego solo los puntos que usan: así no hay que tener todos los puntos en memoria.
import { closeSync, fstatSync, openSync, readSync } from 'node:fs';
import { inflateSync } from 'node:zlib';

/** Los campos de un mensaje protobuf: llama a cada(campo, valor o trozo). */
class Lector {
  constructor(b) {
    this.b = b;
    this.i = 0;
  }

  get queda() {
    return this.i < this.b.length;
  }

  /** Entero sin signo. Los identificadores pasan de 32 bits, así que se suma en coma flotante (exacta hasta 2^53). */
  n() {
    let v = 0;
    let peso = 1;
    for (;;) {
      const x = this.b[this.i++];
      v += (x & 127) * peso;
      if (x < 128) return v;
      peso *= 128;
    }
  }

  z() {
    const v = this.n();
    return v % 2 ? -(v + 1) / 2 : v / 2;
  }

  trozo() {
    const largo = this.n();
    return this.b.subarray(this.i, (this.i += largo));
  }
}

function* campos(b) {
  const l = new Lector(b);
  while (l.queda) {
    const clave = l.n();
    const tipo = clave & 7;
    if (tipo === 0) yield [clave >> 3, l.n()];
    else if (tipo === 2) yield [clave >> 3, l.trozo()];
    else if (tipo === 1) l.i += 8;
    else if (tipo === 5) l.i += 4;
    else throw new Error(`protobuf: tipo ${tipo}`);
  }
}

const uno = (b, campo) => {
  for (const [c, v] of campos(b)) if (c === campo) return v;
  return undefined;
};

/** Los bloques de datos, ya descomprimidos, de uno en uno. */
function* bloques(archivo) {
  const fd = openSync(archivo, 'r');
  const fin = fstatSync(fd).size;
  const lee = (desde, cuantos) => {
    const b = Buffer.allocUnsafe(cuantos);
    if (readSync(fd, b, 0, cuantos, desde) !== cuantos) throw new Error(`${archivo} está cortado`);
    return b;
  };
  try {
    for (let i = 0; i < fin;) {
      const largo = lee(i, 4).readUInt32BE();
      const cabecera = lee(i + 4, largo);
      const cuerpo = uno(cabecera, 3);
      if (uno(cabecera, 1).toString() === 'OSMData') {
        const blob = lee(i + 4 + largo, cuerpo);
        yield uno(blob, 1) ?? inflateSync(uno(blob, 3));
      }
      i += 4 + largo + cuerpo;
    }
  } finally {
    closeSync(fd);
  }
}

/** AAAAMMDD de los datos, según el propio archivo. */
export function fecha(archivo) {
  const fd = openSync(archivo, 'r');
  const largo = Buffer.alloc(4);
  readSync(fd, largo, 0, 4, 0);
  const cabecera = Buffer.alloc(largo.readUInt32BE());
  readSync(fd, cabecera, 0, cabecera.length, 4);
  const blob = Buffer.alloc(uno(cabecera, 3));
  readSync(fd, blob, 0, blob.length, 4 + cabecera.length);
  closeSync(fd);
  const segundos = uno(uno(blob, 1) ?? inflateSync(uno(blob, 3)), 32);
  return new Date(segundos * 1000).toISOString().slice(0, 10).replaceAll('-', '');
}

/** Por cada vía, llama a cada(etiquetas, puntos). Devuelve cuántos giros prohibidos hay. */
export function vias(archivo, cada) {
  let prohibidos = 0;
  for (const bloque of bloques(archivo)) {
    const textos = [];
    const grupos = [];
    for (const [c, v] of campos(bloque)) {
      if (c === 1) for (const [, t] of campos(v)) textos.push(t);
      else if (c === 2) grupos.push(v);
    }
    const texto = (i) => (typeof textos[i] === 'string' ? textos[i] : (textos[i] = textos[i].toString()));
    const leeEtiquetas = (claves, valores) => {
      const [k, v] = [new Lector(claves), new Lector(valores)];
      const e = {};
      while (k.queda) e[texto(k.n())] = texto(v.n());
      return e;
    };
    for (const grupo of grupos) {
      for (const [c, m] of campos(grupo)) {
        if (c !== 3 && c !== 4) break;
        let [claves, valores, refs] = [];
        for (const [k, v] of campos(m)) {
          if (k === 2) claves = v;
          else if (k === 3) valores = v;
          else if (k === 8) refs = v;
        }
        if (!claves) continue;
        const e = leeEtiquetas(claves, valores);
        if (c === 4) {
          if (e.type === 'restriction') prohibidos++;
          continue;
        }
        if (!e.highway || !refs) continue;
        const l = new Lector(refs);
        const puntos = [];
        for (let id = 0; l.queda;) puntos.push((id += l.z()));
        cada(e, puntos);
      }
    }
  }
  return { prohibidos };
}

/** Las coordenadas, en diezmillonésimas de grado, de los puntos [ids] (ordenados y sin repetir). NaN si no está. */
export function puntos(archivo, ids) {
  const lat = new Float64Array(ids.length).fill(NaN);
  const lon = new Float64Array(ids.length).fill(NaN);
  const busca = (id) => {
    let [a, b] = [0, ids.length];
    while (a < b) {
      const m = (a + b) >> 1;
      if (ids[m] < id) a = m + 1;
      else b = m;
    }
    return a;
  };
  for (const bloque of bloques(archivo)) {
    let [grano, lat0, lon0] = [100, 0, 0];
    const grupos = [];
    for (const [c, v] of campos(bloque)) {
      if (c === 2) grupos.push(v);
      else if (c === 17) grano = v;
      else if ((c === 19 || c === 20) && v !== 0) throw new Error('PBF con desplazamiento: no lo hace Geofabrik');
    }
    const pone = (k, la, lo) => {
      lat[k] = (lat0 + la * grano) / 100;
      lon[k] = (lon0 + lo * grano) / 100;
    };
    for (const grupo of grupos) {
      for (const [c, m] of campos(grupo)) {
        if (c === 1) throw new Error('PBF con puntos sueltos: no lo hace Geofabrik');
        if (c !== 2) break;
        const [i, la, lo] = [1, 8, 9].map((k) => new Lector(uno(m, k)));
        let [id, x, y] = [0, 0, 0];
        // Casi siempre van en orden: solo se busca al empezar.
        let k = -1;
        while (i.queda) {
          const antes = id;
          id += i.z();
          y += la.z();
          x += lo.z();
          if (k < 0 || id < antes) k = busca(id);
          while (ids[k] < id) k++;
          if (ids[k] === id) pone(k, y, x);
        }
      }
    }
  }
  return { lat, lon };
}

/** Las etiquetas de un bloque: de sus dos listas de números a {clave: valor}. */
function deBloque(bloque) {
  const textos = [];
  const grupos = [];
  for (const [c, v] of campos(bloque)) {
    if (c === 1) for (const [, t] of campos(v)) textos.push(t);
    else if (c === 2) grupos.push(v);
  }
  const texto = (i) => textos[i].toString();
  const etiquetas = (claves, valores) => {
    const [k, v] = [new Lector(claves), new Lector(valores)];
    const e = {};
    while (k.queda) e[texto(k.n())] = texto(v.n());
    return e;
  };
  return { grupos, etiquetas, texto };
}

/** Por cada relación, llama a cada(id, etiquetas, miembros), con miembros [{tipo: 0 punto, 1 vía, 2 relación, id, papel}]. */
export function relaciones(archivo, cada) {
  for (const bloque of bloques(archivo)) {
    const { grupos, etiquetas, texto } = deBloque(bloque);
    for (const grupo of grupos) {
      for (const [c, m] of campos(grupo)) {
        if (c !== 4) break;
        let [id, claves, valores, papeles, ids, tipos] = [0];
        for (const [k, v] of campos(m)) {
          if (k === 1) id = v;
          else if (k === 2) claves = v;
          else if (k === 3) valores = v;
          else if (k === 8) papeles = v;
          else if (k === 9) ids = v;
          else if (k === 10) tipos = v;
        }
        if (!claves || !ids) continue;
        const [p, i, t] = [new Lector(papeles), new Lector(ids), new Lector(tipos)];
        const miembros = [];
        for (let de = 0; i.queda;) miembros.push({ papel: texto(p.n()), id: (de += i.z()), tipo: t.n() });
        cada(id, etiquetas(claves, valores), miembros);
      }
    }
  }
}

/** Los puntos de las vías [ids] (un Set): Map de id a sus puntos. */
export function viasPorId(archivo, ids) {
  const salida = new Map();
  for (const bloque of bloques(archivo)) {
    const { grupos } = deBloque(bloque);
    for (const grupo of grupos) {
      for (const [c, m] of campos(grupo)) {
        if (c !== 3) break;
        const id = uno(m, 1);
        if (!ids.has(id)) continue;
        const l = new Lector(uno(m, 8));
        const puntos = [];
        for (let p = 0; l.queda;) puntos.push((p += l.z()));
        salida.set(id, puntos);
      }
    }
  }
  return salida;
}
