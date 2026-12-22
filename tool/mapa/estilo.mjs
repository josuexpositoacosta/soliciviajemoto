// Genera los estilos del mapa (claro y oscuro) a partir de los de Protomaps (código BSD-3, diseño CC0) con los
// colores de lib/core/theme/tema.dart. El resultado va a git: solo hay que repetirlo si cambian los colores.
//   cd tool/mapa && npm ci --ignore-scripts && node estilo.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { DARK, LIGHT, layers } from '@protomaps/basemaps';

const raiz = new URL('../../', import.meta.url);
const tema = readFileSync(new URL('lib/core/theme/tema.dart', raiz), 'utf8');

/** Colores «#rrggbb» de una paleta de tema.dart. */
function paleta(nombre) {
  const bloque = tema.split(`static const Paleta ${nombre} = Paleta(`)[1].split(');\n')[0];
  return Object.fromEntries(
    [...bloque.matchAll(/(\w+): Color\(0x[0-9A-F]{2}([0-9A-F]{6})\)/g)].map(([, n, c]) => [n, `#${c.toLowerCase()}`]),
  );
}

/** Mezcla dos colores: t = 0 deja el primero. */
function mezcla(a, b, t) {
  const n = (c, i) => parseInt(c.slice(1 + 2 * i, 3 + 2 * i), 16);
  return `#${[0, 1, 2].map((i) => Math.round(n(a, i) * (1 - t) + n(b, i) * t).toString(16).padStart(2, '0')).join('')}`;
}

function sabor(p, base, oscuro) {
  const suelo = p.manzana;
  const zona = mezcla(suelo, p.mapa, 0.5);
  const borde = oscuro ? mezcla(suelo, '#000000', 0.4) : mezcla(p.mapa, p.tenue, 0.18);
  const autopista = mezcla(p.via, '#f5b700', oscuro ? 0.35 : 0.45);
  const principal = mezcla(p.via, '#f5b700', oscuro ? 0.14 : 0.18);
  const menor = p.via;
  const color = (nombre) => {
    // Los textos, antes que nada: «roads_label_minor» acaba como una calle y saldría del color de la calle.
    if (/halo$/.test(nombre)) return suelo;
    if (/label/.test(nombre)) return /city|roads/.test(nombre) ? p.texto : p.tenue;
    if (nombre.startsWith('tunnel_')) return nombre.endsWith('casing') ? borde : p.mapa;
    if (/casing/.test(nombre)) return borde;
    if (/highway$/.test(nombre)) return autopista;
    if (/(major|link)$/.test(nombre)) return principal;
    if (/(minor|minor_a|minor_b|minor_service|bridges_other|^other)$/.test(nombre)) return menor;
    if (/^(park|wood|scrub)_|^zoo$/.test(nombre)) return p.parque;
    return zona;
  };
  const f = Object.fromEntries(
    Object.keys(base).filter((k) => typeof base[k] === 'string').map((k) => [k, color(k)]),
  );
  return {
    ...f,
    // Sin esto Protomaps no crea la capa de sitios (hospitales, paradas…); sus colores se ponen más abajo.
    pois: base.pois,
    // El fondo se ve un instante antes que las teselas: del color de la tierra, no del mar, que viene dibujado aparte.
    background: suelo, earth: suelo, water: p.agua, buildings: p.mapa, railway: p.tenue, boundaries: p.tenue,
    ocean_label: mezcla(p.agua, p.texto, 0.75),
    regular: 'NotoSans-Regular', bold: 'NotoSans-Medium', italic: 'NotoSans-Italic',
  };
}

// Las letras se llaman sin espacios: Flutter guarda los nombres con espacios de otra forma dentro del APK.
/** Tamaño de letra: la app cambia ["*","LETRA",n] por n × el tamaño de letra del teléfono. */
const letra = (n) => ['*', 'LETRA', n];
const porZoom = (...pares) => ['interpolate', ['linear'], ['zoom'], ...pares.flatMap(([z, n]) => [z, letra(n)])];
const segunPoblacion = (rango, menor, mayor) => ['case', ['<', ['get', 'population_rank'], rango], letra(menor), letra(mayor)];

const TAMANOS = {
  address_label: letra(11),
  water_waterway_label: letra(12),
  roads_labels_minor: porZoom([14, 11], [16, 13], [18, 15]),
  roads_labels_major: porZoom([11, 11], [15, 13], [18, 16]),
  roads_shields: letra(9),
  water_label_ocean: letra(12),
  water_label_lakes: letra(12),
  earth_label_islands: letra(11),
  places_subplace: porZoom([11, 10], [14, 13], [18, 18]),
  places_region: porZoom([3, 11], [7, 14]),
  places_country: porZoom([2, 11], [8, 16]),
  places_locality: ['interpolate', ['linear'], ['zoom'],
    4, segunPoblacion(12, 10, 13), 8, segunPoblacion(10, 11, 16), 12, segunPoblacion(9, 13, 18), 15, segunPoblacion(8, 13, 20)],
  pois: porZoom([15, 11], [19, 14]),
};

const CON_ICONO = ['aerodrome', 'bus_stop', 'ferry_terminal', 'marina', 'beach', 'park', 'stadium', 'university',
  'school', 'library', 'post_office', 'restaurant', 'fast_food', 'cafe', 'bar', 'supermarket', 'convenience',
  'museum', 'theatre', 'attraction', 'zoo'];
const SALUD = ['hospital', 'clinic', 'doctors', 'pharmacy'];
const SIN_ICONO = [...SALUD, 'fuel', 'hotel', 'guest_house', 'hostel', 'bank', 'atm', 'marketplace', 'place_of_worship',
  'bakery', 'police', 'monument', 'memorial', 'college', 'kindergarten', 'townhall'];

function estilo(p, base, oscuro) {
  const nombre = ['coalesce', ['get', 'name:es'], ['get', 'name']];
  const capas = layers('cuba', sabor(p, base, oscuro), { lang: 'es' });
  for (const c of capas) {
    if (c.type !== 'symbol') continue;
    const l = c.layout;
    if (TAMANOS[c.id]) l['text-size'] = TAMANOS[c.id];
    if (l['text-field'] && !['address_label', 'roads_shields'].includes(c.id)) l['text-field'] = nombre;
    if (c.paint?.['text-halo-width']) c.paint['text-halo-width'] = 1.5;
    if (c.id === 'roads_shields') l['icon-size'] = letra(0.9);
    if (c.id === 'water_waterway_label') l['text-letter-spacing'] = 0.05;
    if (/^roads_labels/.test(c.id)) {
      // Los nombres de calle son lo que más se busca: salen en cuanto el mapa los trae y se repiten más a menudo.
      if (c.id === 'roads_labels_minor') c.minzoom = 14;
      else l['text-font'] = ['NotoSans-Medium'];
      l['symbol-spacing'] = 200;
      c.paint['text-halo-width'] = 2;
    }
    // De cerca, el nombre del barrio no aparta a los de las calles de alrededor.
    if (c.id === 'places_subplace') l['text-padding'] = ['interpolate', ['linear'], ['zoom'], 5, 2, 8, 4, 12, 18, 14, 12, 16, 4];
    if (c.id !== 'pois') continue;
    c.filter = ['all', ['in', ['get', 'kind'], ['literal', ['station', ...CON_ICONO, ...SIN_ICONO]]], ['>=', ['zoom'], ['get', 'min_zoom']]];
    // Lo que no tiene dibujo lleva un punto; si no, el nombre no se sabría a qué sitio pertenece.
    l['icon-image'] = ['match', ['get', 'kind'], 'station', 'train_station', CON_ICONO, ['get', 'kind'], 'townspot'];
    c.paint['text-color'] = ['match', ['get', 'kind'], SALUD, p.peligro, 'fuel', p.primarioTexto,
      ['bus_stop', 'station', 'aerodrome', 'ferry_terminal'], p.acento, p.tenue];
    c.paint['text-halo-color'] = p.manzana;
  }
  // Si no caben todos, manda la capa de más arriba: los sitios van debajo de los nombres de calle.
  const [sitios] = capas.splice(capas.findIndex((c) => c.id === 'pois'), 1);
  capas.splice(capas.findIndex((c) => c.id === 'roads_labels_minor'), 0, sitios);
  return {
    version: 8,
    name: oscuro ? 'Cuba oscuro' : 'Cuba claro',
    // La app cambia CUBA_PMTILES por el sitio donde está el archivo.
    sources: { cuba: { type: 'vector', url: 'pmtiles://CUBA_PMTILES', attribution: '© OpenStreetMap' } },
    glyphs: 'asset://assets/mapa/letras/{fontstack}/{range}.pbf',
    sprite: `asset://assets/mapa/iconos/${oscuro ? 'dark' : 'light'}`,
    layers: capas,
  };
}

for (const [archivo, nombre, base, oscuro] of [['claro', 'clara', LIGHT, false], ['oscuro', 'oscura', DARK, true]]) {
  const texto = JSON.stringify(estilo(paleta(nombre), base, oscuro));
  writeFileSync(new URL(`assets/mapa/${archivo}.json`, raiz), `${texto}\n`);
  console.log(archivo, texto.length);
}
