// Genera los estilos del mapa (claro y oscuro) a partir de los de Protomaps (código BSD-3, diseño CC0) con los
// colores de lib/core/theme/tema.dart. El resultado va a git: solo hay que repetirlo si cambian los colores.
//   cd tool/mapa && npm ci --ignore-scripts && node estilo.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { DARK, LIGHT, layers } from '@protomaps/basemaps';
import { COLORES, DIBUJOS, NOMBRE_LARGO, SITIOS, ZOOM_REFERENCIAS } from './sitios.mjs';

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
  roads_labels_minor: porZoom([14, 11], [16, 12.5], [18, 14.5]),
  roads_labels_major: porZoom([11, 11], [15, 13], [18, 16]),
  roads_shields: letra(9),
  water_label_ocean: letra(12),
  water_label_lakes: letra(12),
  earth_label_islands: letra(11),
  places_subplace: porZoom([11, 10], [15, 11.5]),
  places_region: porZoom([3, 11], [7, 14]),
  places_country: porZoom([2, 11], [8, 16]),
  places_locality: ['interpolate', ['linear'], ['zoom'],
    4, segunPoblacion(12, 10, 13), 8, segunPoblacion(10, 11, 16), 12, segunPoblacion(9, 13, 18), 15, segunPoblacion(8, 13, 20)],
  pois: porZoom([15, 11], [18, 13]),
};

/** El zoom de la app en el de MapLibre. */
const z = (app) => app - 1;
/** Un valor que cambia con el zoom de la app, sin letra. */
const segunZoom = (...pares) => ['interpolate', ['linear'], ['zoom'], ...pares.flatMap(([a, n]) => [z(a), n])];
const NOMBRE = ['coalesce', ['get', 'name:es'], ['get', 'name']];

/** Color de cada dibujo, según una expresión que da su nombre. */
const colorDe = (dibujo, oscuro) => {
  const porFamilia = Object.entries(COLORES).map(([familia, c]) =>
    [Object.keys(DIBUJOS).filter((d) => DIBUJOS[d][1] === familia), c[oscuro ? 1 : 0]]);
  const [[, resto], ...otros] = porFamilia;
  return ['match', dibujo, ...otros.flat(), resto];
};

/** Icono con su nombre al lado: si el nombre no cabe, se queda el icono solo. */
const conIcono = {
  'icon-optional': false,
  'text-optional': true,
  'text-variable-anchor': ['left', 'right', 'top', 'bottom'],
  'text-justify': 'auto',
  'text-max-width': 8,
  'text-line-height': 1.1,
};

/** Los sitios que trae el mapa. Cada tipo, desde su zoom; los primeros de SITIOS mandan. */
function sitios(p, oscuro) {
  const kind = ['get', 'kind'];
  const dibujo = ['match', kind, ...SITIOS.flatMap(([d, , tipos]) => [tipos, d]), 'punto'];
  const zooms = [...new Set(SITIOS.map((s) => s[1]))].sort((a, b) => a - b);
  return {
    id: 'pois', type: 'symbol', source: 'cuba', 'source-layer': 'pois', minzoom: z(zooms[0]),
    filter: ['all', ['has', 'name'], ['step', ['zoom'], false, ...zooms.flatMap((cual) => [z(cual),
      ['in', kind, ['literal', SITIOS.filter((s) => s[1] <= cual).flatMap((s) => s[2])]]])]],
    layout: {
      ...conIcono,
      'symbol-sort-key': ['match', kind, ...SITIOS.flatMap(([, , tipos], i) => [tipos, i]), 99],
      'icon-image': dibujo,
      'icon-size': segunZoom([16, 0.85], [18, 1]),
      // De lejos, más aire entre ellos: así no llenan el mapa.
      'icon-padding': segunZoom([16, 14], [17, 8], [18, 3]),
      'text-font': ['NotoSans-Regular'],
      'text-field': ['step', ['zoom'], ['case', ['>', ['length', NOMBRE], NOMBRE_LARGO], '', NOMBRE], z(18), NOMBRE],
      'text-size': TAMANOS.pois,
      'text-radial-offset': 1.05,
      'text-padding': segunZoom([16, 6], [18, 3]),
    },
    paint: { 'text-color': colorDe(dibujo, oscuro), 'text-halo-color': p.manzana, 'text-halo-width': 1.5 },
  };
}

/** Hospital, terminal, parque central…: van en su propio archivo para verse desde más lejos que en el mapa. */
function referencias(p, oscuro) {
  const [z0, z1, z2] = ZOOM_REFERENCIAS.map(z);
  return {
    id: 'referencias', type: 'symbol', source: 'referencias', minzoom: z0,
    filter: ['<=', ['get', 'nivel'], ['step', ['zoom'], 0, z1, 1, z2, 2]],
    layout: {
      ...conIcono,
      'symbol-sort-key': ['+', ['*', 100, ['get', 'nivel']],
        ['match', ['get', 'icono'], 'hospital', 0, 'terminal', 1, 'parque_central', 2, 'aeropuerto', 3, 'tren', 4, 9]],
      'icon-image': ['get', 'icono'],
      'icon-size': segunZoom([13, 0.75], [16, 1]),
      'icon-padding': segunZoom([13, 10], [15, 6], [16, 4]),
      'text-font': ['NotoSans-Medium'],
      // El parque de un pueblo, de lejos sin nombre: taparía el policlínico y la gasolinera, que están a su lado.
      'text-field': ['step', ['zoom'], ['case', ['has', 'pueblo'], '', ['get', 'corto']], z2, ['get', 'corto']],
      'text-size': porZoom([12, 11], [15, 12], [18, 13]),
      'text-radial-offset': 1.15,
      'text-padding': segunZoom([13, 8], [16, 4]),
    },
    paint: { 'text-color': colorDe(['get', 'icono'], oscuro), 'text-halo-color': p.manzana, 'text-halo-width': 1.5 },
  };
}

function estilo(p, base, oscuro) {
  const capas = layers('cuba', sabor(p, base, oscuro), { lang: 'es' }).filter((c) => c.id !== 'pois');
  const capa = Object.fromEntries(capas.map((c) => [c.id, c]));
  for (const c of capas) {
    if (c.type !== 'symbol') continue;
    const l = c.layout;
    if (TAMANOS[c.id]) l['text-size'] = TAMANOS[c.id];
    if (l['text-field'] && !['address_label', 'roads_shields'].includes(c.id)) l['text-field'] = NOMBRE;
    if (c.paint?.['text-halo-width']) c.paint['text-halo-width'] = 1.5;
  }
  capa.water_waterway_label.layout['text-letter-spacing'] = 0.05;
  Object.assign(capa.roads_oneway, { minzoom: z(18) });
  Object.assign(capa.roads_oneway.layout, { 'icon-image': 'flecha', 'symbol-spacing': 160 });
  capa.address_label.minzoom = z(19);
  // Los números de carretera sirven en la carretera; dentro de la ciudad estorban.
  Object.assign(capa.roads_shields, { minzoom: z(8), maxzoom: z(16) });
  Object.assign(capa.roads_shields.layout, {
    'icon-image': ['concat', 'escudo-', ['to-string', ['length', ['get', 'shield_text']]]],
    'icon-size': letra(0.9), 'symbol-spacing': 500, 'icon-padding': 20,
  });

  // Los nombres de calle: primero las avenidas. Se repiten menos de lejos.
  for (const [id, desde, separa] of [['roads_labels_major', 13, [[13, 400], [16, 260]]], ['roads_labels_minor', 15, [[15, 380], [17, 240]]]]) {
    const c = capa[id];
    c.minzoom = z(desde);
    Object.assign(c.layout, { 'symbol-spacing': segunZoom(...separa), 'text-padding': segunZoom([13, 5], [17, 3]), 'text-max-angle': 30 });
    c.paint['text-halo-width'] = 2;
  }
  capa.roads_labels_major.layout['text-font'] = ['NotoSans-Medium'];

  // El barrio se va apagando cuando salen las calles; los repartos grandes, antes que los pequeños.
  const barrio = capa.places_subplace;
  Object.assign(barrio, { minzoom: z(12), maxzoom: z(17) });
  Object.assign(barrio.layout, {
    'text-field': ['case', ['==', ['slice', NOMBRE, 0, 16], 'Consejo Popular '], ['slice', NOMBRE, 16], NOMBRE],
    'text-padding': segunZoom([12, 18], [14, 8], [16, 6]),
    'symbol-sort-key': ['match', ['get', 'kind_detail'], 'suburb', 0, 1],
  });
  barrio.paint['text-opacity'] = segunZoom([16.4, 1], [16.9, 0]);

  // El nombre de la ciudad ya no dice nada cuando se está dentro: arriba lo pone la app. El de un caserío, sí.
  const poblados = capa.places_locality;
  poblados.layout['icon-image'] = ['step', ['zoom'], ['case', ['==', ['get', 'capital'], 'yes'], 'capital', 'punto'], 8, ''];
  const ciudad = structuredClone(poblados);
  const esCiudad = ['in', ['get', 'kind_detail'], ['literal', ['city', 'town']]];
  Object.assign(ciudad, { id: 'places_ciudad', maxzoom: z(13.9), filter: ['all', ['==', ['get', 'kind'], 'locality'], esCiudad] });
  Object.assign(poblados, { minzoom: z(9), maxzoom: z(17), filter: ['all', ['==', ['get', 'kind'], 'locality'], ['!', esCiudad]] });

  // Si no caben todos, manda la capa de más arriba. De abajo arriba:
  const orden = ['address_label', 'water_waterway_label', 'roads_oneway', 'water_label_ocean', 'earth_label_islands', 'water_label_lakes',
    'pois', 'roads_labels_minor', 'places_locality', 'roads_shields', 'places_subplace', 'roads_labels_major', 'referencias',
    'places_region', 'places_ciudad', 'places_country'];
  Object.assign(capa, { pois: sitios(p, oscuro), referencias: referencias(p, oscuro), places_ciudad: ciudad });
  const sinNombres = capas.filter((c) => c.type !== 'symbol');
  const faltan = capas.filter((c) => c.type === 'symbol' && !orden.includes(c.id));
  if (faltan.length) throw new Error(`Capas nuevas de Protomaps sin sitio: ${faltan.map((c) => c.id)}`);
  return {
    version: 8,
    name: oscuro ? 'Cuba oscuro' : 'Cuba claro',
    // La app cambia CUBA_PMTILES por el sitio donde está el archivo.
    sources: {
      cuba: { type: 'vector', url: 'pmtiles://CUBA_PMTILES', attribution: '© OpenStreetMap' },
      referencias: { type: 'geojson', data: 'asset://assets/mapa/referencias.json', maxzoom: 14 } },
    glyphs: 'asset://assets/mapa/letras/{fontstack}/{range}.pbf',
    sprite: `asset://assets/mapa/iconos/${oscuro ? 'oscuro' : 'claro'}`,
    layers: [...sinNombres, ...orden.map((id) => capa[id])],
  };
}

for (const [archivo, nombre, base, oscuro] of [['claro', 'clara', LIGHT, false], ['oscuro', 'oscura', DARK, true]]) {
  const texto = JSON.stringify(estilo(paleta(nombre), base, oscuro));
  writeFileSync(new URL(`assets/mapa/${archivo}.json`, raiz), `${texto}\n`);
  console.log(archivo, texto.length);
}
