// Qué es cada cosa del mapa para quien viaja. Los tipos son los de `TipoLugar` (lib/features/lugares/tipo_lugar.dart).

/** El orden da el número de cada tipo dentro del archivo, que lleva también esta lista. */
export const TIPOS = [
  'calle', 'barrio', 'localidad', 'hospital', 'policlinico', 'farmacia', 'escuela', 'parada', 'gasolinera', 'hotel',
  'comida', 'tienda', 'parque', 'iglesia', 'otro',
];

const palabras = (texto) => texto.trim().split(/\s+/);

const POR_TIPO = {
  hospital: 'hospital',
  farmacia: 'pharmacy',
  escuela: 'school kindergarten university college prep_school music_school language_school childcare training',
  parada: 'bus_stop platform stop station halt bus_station terminal ferry_terminal tram_stop taxi railway_station Politerminal',
  gasolinera: 'fuel service_station',
  hotel: 'hotel motel hostel guest_house resort camp_site',
  comida: `restaurant fast_food cafe bar pub biergarten ice_cream food_court bakery pastry coffee seafood kitchen
    confectionery restaurant;fast_food restaurant;pub fast_food;bar`,
  tienda: `supermarket convenience marketplace variety_store department_store mall general kiosk clothes shoes mobile_phone
    electronics hardware butcher greengrocer beverages gift trade wholesale retail farm cosmetics computer books
    stationery furniture car_parts florist jewelry alcohol wine tobacco sports toys appliance houseware dairy paint
    second_hand outpost gas copyshop optician beauty hairdresser grocery deli food boutique electrical doityourself`,
  parque: 'park playground garden zoo theme_park recreation_ground village_green water_park',
  iglesia: 'place_of_worship monastery religious',
  barrio: 'residential',
};

/** No sirve para decir a dónde se va: naturaleza, límites, señales y mobiliario; tampoco casas particulares ni zonas militares. */
const FUERA = new Set(palabras(`
  administrative water coastline peak bay cape cliff valley wetland wood forest farmland farmyard animal_breeding
  orchard grassland scrub meadow sand reef strait reservoir basin salt_pond spring tree rock stone bare_rock shrub
  flowerbed fell mud hazard sinkhole geyser peninsula plateau landslide loma wreck aquaculture agrarian allotments
  animal_keeping nature_reserve protected_area natural_reserve cave_entrance quarry landfill fishing_bank
  greenhouse_horticulture battlefield railway yard motorway_junction information telephone atm toilets drinking_water
  bench traffic_signals crossing street_lamp waste_disposal recycling waste_transfer_station water_point watering_place
  shower post_box compressed_air gate level_crossing elevator milestone boundary_stone turning_circle bicycle_parking
  motorcycle_parking parking_space parking_position parking_entrance camp_pitch picnic_site bbq firepit shelter
  smoking_area vending_machine buffer_stop doors speed_camera hunting_stand hunting wildlife_hide bird_hide locomotive
  aircraft tank cannon anchor train saddle cup apron hangar helipad military naval_base timezone postal_code
  chalet apartment cabin alpine_hut wilderness_hut house Vivienda Viv Casa Chalet brothel erotic
  emergency_access_point animal swimming_pool tattoo photo video massage`));

const TIPO = new Map(Object.entries(POR_TIPO).flatMap(([tipo, k]) => palabras(k).map((x) => [x, tipo])));

/** Tipo de un sitio, o null si se queda fuera. */
export function tipoDeSitio(kind, nombre) {
  // Un número suelto solo dice algo en una calle; «110 kV» es una subestación.
  if (!/\p{L}{2}/u.test(nombre) || /\bkV\b/.test(nombre)) return null;
  if (kind === 'aerodrome') return /aeropuerto/i.test(nombre) ? 'parada' : null;
  // El césped solo cuenta si es una plaza o una rotonda.
  if (kind === 'grass') return /^(rotonda|redoma|plaza|plazoleta|parque)\b/i.test(nombre) ? 'otro' : null;
  if (FUERA.has(kind)) return null;
  // Cinco mil casas de alquiler con nombre de persona: solo las que se anuncian como negocio.
  if (kind === 'guest_house' && !/hostal|hotel|villa|hosped|posada|residencia|rent/i.test(nombre)) return null;
  if (kind === 'clinic' || kind === 'doctors') return /policl[ií]nico/i.test(nombre) ? 'policlinico' : 'otro';
  return TIPO.get(kind) ?? 'otro';
}

const CALLES_FUERA = new Set(palabras(`
  path steps pier sidewalk crossing corridor cycleway bridleway driveway parking_aisle emergency_access raceway spur
  bus_stop platform rest_area services speed_camera`));

/** ¿Se puede ir a esta calle? Fuera vías de tren, ferris, pistas de avión, senderos y enlaces de autopista. */
export const esCalle = (kind, detalle) =>
  !['rail', 'ferry', 'aeroway'].includes(kind) && !CALLES_FUERA.has(detalle) && !detalle.endsWith('_link');

/** Metros que abarca un núcleo: a igual distancia manda el más grande. */
export function alcance(detalle, rango) {
  switch (detalle) {
    case 'city': return rango >= 10 ? 6000 : 3500;
    case 'town': return 2000;
    case 'village': return 1000;
    case 'hamlet': return 600;
    case 'suburb': return 1000;
    case 'neighbourhood': return 600;
    default: return 0; // fincas y parajes: se pueden buscar, pero no dicen dónde está lo demás
  }
}
