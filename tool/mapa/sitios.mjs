// Los sitios con icono del mapa: qué dibujo y color lleva cada uno y desde qué zoom sale. Lo usan iconos.mjs, estilo.mjs
// y referencias.mjs. El zoom es el de la app; MapLibre cuenta uno menos.

/** Color por familia, en el mapa claro y en el oscuro. También es el de su nombre: 4,5:1 sobre el suelo. */
export const COLORES = {
  salud: ['#b91c1c', '#f87171'],
  farmacia: ['#166534', '#4ade80'],
  orden: ['#1e40af', '#93c5fd'],
  transporte: ['#0b6b5f', '#2dd4bf'],
  combustible: ['#7a5a00', '#ffc933'],
  estudio: ['#5b21b6', '#c4b5fd'],
  dinero: ['#155e75', '#67e8f9'],
  dormir: ['#9d174d', '#f9a8d4'],
  comer: ['#9a3412', '#fdba74'],
  comprar: ['#1d5c8f', '#7dd3fc'],
  verde: ['#2f6b1f', '#8fce6f'],
  cultura: ['#6b4423', '#d6b38c'],
};

/**
 * Dibujos: nombre → [archivo de Maki, familia, ¿cuadrado?]. Los de referencia y urgencia van en un cuadrado más grande y el
 * resto en un círculo: se distinguen sin ver el color.
 */
export const DIBUJOS = {
  hospital: ['hospital', 'salud', true],
  policlinico: ['doctor', 'salud', true],
  policia: ['police', 'orden', true],
  terminal: ['bus', 'transporte', true],
  tren: ['rail', 'transporte', true],
  lancha: ['ferry', 'transporte', true],
  aeropuerto: ['airport', 'transporte', true],
  gasolinera: ['fuel', 'combustible', true],
  universidad: ['college', 'estudio', true],
  parque_central: ['park', 'verde', true],
  consultorio: ['doctor', 'salud', false],
  farmacia: ['pharmacy', 'farmacia', false],
  parada: ['bus', 'transporte', false],
  escuela: ['school', 'estudio', false],
  banco: ['bank', 'dinero', false],
  hotel: ['lodging', 'dormir', false],
  comida: ['restaurant', 'comer', false],
  comida_rapida: ['fast-food', 'comer', false],
  cafe: ['cafe', 'comer', false],
  bar: ['bar', 'comer', false],
  tienda: ['shop', 'comprar', false],
  mercado: ['grocery', 'comprar', false],
  parque: ['park', 'verde', false],
  playa: ['beach', 'verde', false],
  iglesia: ['place-of-worship', 'cultura', false],
  museo: ['museum', 'cultura', false],
  monumento: ['monument', 'cultura', false],
  teatro: ['theatre', 'cultura', false],
  biblioteca: ['library', 'cultura', false],
  estadio: ['stadium', 'verde', false],
  gobierno: ['town-hall', 'orden', false],
  correos: ['post', 'orden', false],
};

/**
 * Lo que sale del propio mapa: [dibujo, zoom de la app, tipos de OpenStreetMap]. En orden: si no caben, gana el primero.
 * Hospitales, policlínicos, terminales, policía, gasolineras y universidades no están: van en referencias.json.
 */
export const SITIOS = [
  ['parque', 16, ['park', 'garden']],
  ['playa', 14, ['beach']],
  ['farmacia', 16, ['pharmacy']],
  ['mercado', 16, ['marketplace']],
  ['estadio', 16, ['stadium']],
  ['iglesia', 16, ['place_of_worship']],
  ['museo', 16, ['museum']],
  ['teatro', 16, ['theatre', 'cinema']],
  ['hotel', 16, ['hotel', 'motel', 'resort']],
  ['gobierno', 16, ['townhall']],
  ['monumento', 17, ['monument', 'attraction', 'castle']],
  ['banco', 17, ['bank', 'bureau_de_change']],
  ['escuela', 17, ['school', 'college', 'kindergarten']],
  ['correos', 17, ['post_office']],
  ['biblioteca', 17, ['library']],
  ['consultorio', 17, ['clinic', 'doctors']],
  ['tienda', 17, ['supermarket', 'convenience', 'department_store', 'mall', 'bakery']],
  ['comida', 17, ['restaurant', 'food_court']],
  ['parada', 18, ['bus_stop']],
  ['banco', 18, ['atm']],
  ['cafe', 18, ['cafe', 'ice_cream']],
  ['comida_rapida', 18, ['fast_food']],
  ['bar', 18, ['bar', 'pub']],
  ['hotel', 18, ['hostel', 'guest_house']],
];

/** Desde qué zoom de la app sale cada importancia de referencias.json. */
export const ZOOM_REFERENCIAS = [13, 14, 15];

/** Hasta el inicio (zoom 16 de la app) un nombre más largo que esto no sale: solo el icono. */
export const NOMBRE_LARGO = 32;
