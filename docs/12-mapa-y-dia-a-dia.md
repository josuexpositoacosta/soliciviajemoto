# 12 · Mapa útil y día a día

Pedido del usuario (22-12-2026): que el mapa marque dónde estás, enseñe a los cercanos en el mapa o en una tarjeta, permita decir
«ir aquí» tocando, y encuentre lugares aunque se escriban mal. Aprobó las diez mejoras. Tareas: [08](08-tareas.md), ola 2b.

## Reglas

- **Sin internet siempre que se pueda.** Buscar, tocar el mapa, Mis lugares y saber la calle no gastan datos.
- **Privacidad como hasta ahora.** Antes de aceptar no hay nombres, teléfonos ni posiciones exactas: el cliente ve al conductor
  redondeado, y el conductor ve la recogida redondeada a unos 150 m. Mis lugares no sale del teléfono y se borra al salir.
- **El pedido llega a todos los cercanos**; tocar a un conductor solo enseña su tarjeta. Así responden antes y compiten en precio.
- **Distancia en línea recta, y se dice que lo es**, hasta que llegue la ruta por las calles ([14](14-rutas-y-optimizacion.md)).
- **Minutos de un conductor:** la misma cuenta en el resumen y en su tarjeta, desde la línea recta y según su transporte. Solo si por
  las calles tarda más del doble (una bahía en medio), su tarjeta enseña lo de las calles.
- Estilo: [diseno/README.md](diseno/README.md). Una acción principal, toques de 48 dp, letra al 140 % y al 200 %, claro y oscuro,
  vertical y horizontal, nada cortado con «…», el estado nunca solo por color.

## Medido (22-12-2026, en la PC, con el mapa de Cuba a zoom 15)

94 115 lugares: 39 436 calles, 45 609 sitios y 9 070 localidades y barrios, en un archivo de **0,999 MB**
(`assets/mapa/lugares.bin`; 1,6 MB en memoria antes de montarlo). A zoom 15 sí aparecen Parque Céspedes, Teatro Heredia (como
parada) y Coppelia, que a zoom 14 faltaban.

| Qué | PC (i3-1315U, compilado) | Objetivo en el Redmi |
|---|---|---|
| Descomprimir y montar | 0,3 a 0,45 s, una vez | < 1,5 s |
| Una búsqueda | 3 ms la mitad, 9 ms la peor de las 37 de referencia | < 100 ms |
| Calle más próxima | 0,2 ms | — |
| Memoria | unos 22 MB con el índice cargado; el proceso entero llega a 59 MB al montarlo | < 40 MB |

Salen las 37 búsquedas de `test/referencia_lugares.dart` (las 20 de antes y 17 más, desde Santiago y La Habana), cada una en su
puesto. **Sin medir en el Redmi.** Se repite con `fvm dart tool/lugares/medir.dart`.

## Reparto de la pantalla (C0)

Medido en el Redmi (letra al 140 %): la hoja fija tapaba el 60 % y, con la ciudad, la atribución y los botones encima, quedaba
libre una franja pequeña. El asa parecía que se arrastraba y no hacía nada.

- **El mapa ocupa toda la pantalla** y la hoja va encima, con tres alturas: **recogida** (al abrir), **media** y **completa**.
- **Recogida**: el asa, «¿A dónde vas?» y lo imprescindible. Con letra al 140 %, el mapa libre es al menos el 65 % del alto.
- **Arrastrar o tocar el asa** cambia la altura; mover o tocar el mapa la recoge. «Atrás» también, antes de salir.
- **Una sola tarjeta a la vez**: la del punto tocado o la del conductor sustituye al contenido de la hoja, no se añade.
- **Sobre el mapa, solo** ciudad, perfil, cercanos en una línea, centrar y la atribución en una línea (obligatoria, siempre visible).
- **«Tú» y lo elegido quedan en el hueco libre**, entre los controles de arriba y los de abajo, no detrás de la hoja; al cambiar de altura se recolocan los controles.
- En horizontal, la hoja va al lado y se puede esconder. Con lector de pantalla, el asa es un botón que dice su estado.
- Vive en `MapaConHoja`, así que vale para inicio, ubicación, elegir punto, solicitudes del conductor y viaje.

- Solo la primera vez hay otra línea: «Toca el mapa para elegir un punto». Se quita al tocarla o al tocar el mapa.

## Inicio del cliente (C1, C3, C4)

- **Tocar el mapa** pone un pin y lo centra en el hueco libre. Tarjeta: calle o lugar, metros en línea recta, «Ir aquí»,
  «Recogerme aquí» y «Guardar». La recogida elegida así no la cambia el GPS; en Pedir, «Recogerme donde estoy» vuelve a él.
- **Mapa o Lista** con la misma consulta de siempre. Tocar un marcador o una fila enseña tipo, distancia aproximada y cuándo se
  vio, y recuerda que el pedido lo ven todos.
- **Mis lugares**: Casa, Trabajo y otros (14 en total; Casa y Trabajo siempre caben) y los 5 últimos destinos pedidos. Al
  conductor le llega la dirección, nunca «Casa». Se borran al cerrar la sesión y no se pueden recuperar: no están en el servidor.
- **Pedir otra vez** repite destino y tipo de transporte; la recogida es donde esté ahora.
- Con un pedido abierto, todos los accesos llevan a ese pedido. Con un viaje ya acordado se puede pedir otro, como antes.

## Buscador (L1, C2)

- El índice lo genera `tool/mapa/lugares.mjs` desde el mismo archivo del mapa (30 s; dos veces seguidas da el mismo archivo).
  **Al cambiar de mapa hay que repetirlo**: `lugares_test.dart` lo recuerda. Qué entra y con qué tipo, en `lugares_tipos.mjs`.
- Fuera: naturaleza, límites, señales, casas particulares y zonas militares. De las 5 457 casas de alquiler, solo las que se
  anuncian como negocio (hostal, villa…).
- Las calles van enteras, simplificadas a 9 m (25 m en el campo): así se sabe en qué calle está un punto. Al buscarla se da el
  punto de su mitad.
- Texto → sin tildes ni signos → letras que suenan igual (b/v, s/c/z, ll/y, qu/k, g/j, h muda) → trigramas para encontrar las
  palabras parecidas → faltas de cada una. Las palabras corrientes («calle», «parque») pesan poco.
- Orden: parecido menos lejanía (0,1 a 10 km, 0,24 a 100 km; la mitad para una ciudad escrita entera). A igual parecido, antes la
  calle o el hospital que su parada. El mismo nombre a menos de 400 m sale una vez.
- **Primero lo tuyo** (L3, 23-12-2026). Grupos: «En tu municipio» (con lo de al lado a menos de 3 km; entonces el título dice
  «o muy cerca»), «En tu provincia», «En el resto de Cuba» y «Otros parecidos»; dentro, parecido y cercanía como antes. Los títulos
  salen si hay más de un grupo. Reglas:
  - Lo que se parece bastante menos que lo mejor (0,12) va a «Otros parecidos», aunque esté al lado.
  - Cada grupo con resultados buenos tiene al menos un hueco de los 8.
  - Una ciudad o cabecera escrita tal cual va la primera («trinidad»). Lo de otro sitio escrito («hospital bayamo») gana solo,
    porque lo de aquí se parece menos.
  - Manda dónde estás (GPS o tu punto); sin él, la última lectura o la ciudad del perfil, y no se dicen distancias. Sin nada, como antes.
  - Por tipo («farmacia»), solo la distancia.
- **Dónde está cada resultado**: «Hospital · a 1,2 km · Sueño, Santiago de Cuba · por Heredia», sin nombres repetidos. Con letra
  normal se acorta a una línea (primero la calle, luego el tipo y después el sitio por el final); con letra grande, o si dos se llaman
  igual, sale entero. El lector de pantalla lo oye siempre entero. La misma función lo dice en la tarjeta del mapa, «Tu pedido»,
  los recientes y Mis lugares; no cambia lo que se guarda ni lo que se envía.
- **Municipios y provincias**: se busca por ellos («parque Songo», «hospital Holguín»). Escritos solos salen como resultado propio,
  que abre el mapa en la cabecera para señalar el punto: no es un destino. Cómo se les llama además, en `otrosNombres`
  (`texto_lugares.dart`).
- **Límites**: `assets/mapa/municipios.bin` (78 KB, 168 municipios y 16 provincias contando la Isla de la Juventud), de
  OpenStreetMap con `tool/mapa/municipios.mjs`; el municipio de cada lugar va en el índice (6 KB más). Fuera de todos, el del límite
  más próximo a menos de 5 km. Al cambiar de límites: `municipios.mjs` y `municipios_lugares.mjs`.
- **Medido** (GitHub Actions, misma máquina, antes y después): búsqueda 1,9 → 2,9 ms la mitad y de 3-5 → 4,5 ms la peor; montar
  igual (≈150 ms); memoria del proceso 59 → 60 MB. **Sin medir en el Redmi.**
- Escribir un tipo («hospital», «gasolinera», «parada») da los más cercanos de ese tipo; «hospital bayamo», los de Bayamo.
- No depende de SQLite del sistema (Android 11 no trae trigramas): Dart puro, en otro hilo que se abre con la primera pregunta.
  Si el índice falla no lanza errores: no encuentra nada.
- Si no hay resultado: «Buscarlo en el mapa» y «Usar lo que escribí». Esto último devuelve un `LugarEscrito`, **sin punto**: quien
  llame a `BuscarLugarPantalla.abrir` lee `puntoConocido` (null en ese caso) y no `punto`, que lanza un error.

### La ciudad sigue siendo la de Nominatim (M3)

Cliente y conductor se emparejan [por distancia](03-datos.md#cómo-se-emparejan-los-más-cercanos); el nombre exacto de la ciudad solo cuenta al buscar un conductor por su nombre. Preguntando a Nominatim por 66 puntos de Cuba, el índice da la
misma en 38 de los 40 urbanos y en 5 de los 26 repartidos por el campo: allí Nominatim dice el municipio y el índice, el
caserío. Y hay nombres distintos: Pinar del Río es «Ciudad de Pinar del Río» y Varadero, «Cárdenas».

Por eso `GeocodificadorCuba` pregunta primero a Nominatim y, **solo si no contesta**, usa el índice dentro de 146 ciudades y
pueblos grandes comprobados uno a uno. Fuera de ellos sigue diciendo que no hay conexión. Los límites de los municipios ya están
(L3); para quitar Nominatim falta decidir qué hacer con los nombres que ya están en la base y que el geocodificador use el municipio.

Contrato en `lib/features/lugares/lugar.dart`: lo usan el buscador, el toque en el mapa y Mis lugares.

## Mapa más limpio y con iconos (M4) — hecho, falta verlo en el teléfono, 23-12-2026

Rama `feat/mapa-limpio`. Falta verlo en el Redmi y el visto bueno del usuario. Imágenes y guiones en
`soliciviajemoto-archivos/mapa-limpio/` (su `LEEME.txt` dice cómo repetirlas). Zoom de la app; MapLibre cuenta uno menos.

**Medido** (pintado en la PC con maplibre-gl-js, letra 1,4; La Habana Vieja, Santa Clara y Camajuaní, de 13 a 16):

- Las letras **no se pisan** hoy: MapLibre quita las que no caben. El problema es otro: hasta el zoom 16 casi no hay sitios.
  El mapa los trae tarde: a zoom 13 solo 42 hospitales de 250 (a 15, 221); de 309 terminales, 73 a zoom 15.
- «Santa Clara» o «Camajuaní» ocupaban el centro, aunque la app ya lo pone arriba. Hospital, policía, farmacia, gasolinera,
  hotel e iglesia compartían el mismo punto gris.

**Hecho:**

| Desde | Qué sale |
|---|---|
| 13 | Ciudades y caseríos, avenidas, barrios, hospital, terminal, aeropuerto y parque central |
| 14 | Se va el nombre de la ciudad. Policlínico, policía, universidad, lanchas, playa |
| 15 | Calles menores, gasolinera, apeaderos, facultades |
| 16 | Parque, farmacia, mercado, iglesia, museo, teatro, hotel. A 16,4–16,9 se apagan los barrios |
| 17 y 18 | Escuela, banco, tienda, comida, consultorio; después paradas, cajero, café, hostal y sentido de la calle |
| 19 | Números de casa |

- `tool/mapa/referencias.mjs` saca del mismo mapa 2 152 referencias con importancia y nombre corto (`referencias.json`, 361 KB
  sin comprimir), sin rehacer el `.pmtiles`. El parque central es el más próximo al punto del pueblo. Fuera, puestos de control.
- `tool/mapa/iconos.mjs` dibuja los iconos (Maki, CC0): cuadrado los de referencia, círculo el resto. Tipos, colores y zoom,
  en `sitios.mjs`. El orden de capas de `estilo.mjs` decide quién gana cuando no caben.

**Los cuadros en blanco.** Nombres con dibujos o letras raras («Hostal La Marina ⚓») piden una serie de letras que no llevábamos.
Medido el 23-12 con los mismos cuadros:

- Motor web (la demo y las capturas de antes): un solo archivo que falte deja el cuadro **entero** vacío. Con el archivo, aunque
  no tenga ninguna letra dentro, el mismo cuadro pinta sus 29 grupos de cosas.
- Motor nativo, el de la app, ejecutado en la PC: el cuadro se ve bien y solo apunta un error. **En el teléfono no debía verse en
  blanco**; las imágenes «al abrir» del día 22 engañaban.
- Arreglado para los dos: `tool/mapa/letras.mjs` recorre todos los nombres del mapa y pone las 29 series que faltaban, vacías
  (2,8 KB). Hay que repetirlo al cambiar de mapa; `generar.sh --nueva` lo recuerda.

**En la app:**

- La letra del mapa crece la mitad que la del teléfono: 1,4 → 1,2; 2 → 1,5 (`prepararEstilo`).
- Tocar un icono o su nombre abre la tarjeta de siempre (`TarjetaPunto`), con el nombre entero del sitio y el punto justo donde está.
  Vale lo que haya a 20 px del dedo; si no hay nada, el punto tocado, como antes.
- Donde hay pocas referencias salen antes; el parque de un pueblo no lleva nombre hasta zoom 15, para no tapar las de al lado.

**Se comprueba solo:** `test/mapa_cuba_test.dart` (dibujo para cada tipo, nada puede pisarse, letras de las referencias) y
`test/mapa_rotulos_test.dart`, que pinta con el motor nativo Santa Clara, La Habana Vieja y Camajuaní de zoom 13 a 16, con letra
1 y 1,4: al menos 3 referencias (a 13, una o el nombre de la ciudad) y 40 rótulos como mucho. También falla si falta un archivo de letras
o iconos. Necesita el archivo del mapa y tarjeta gráfica: en el Codespace se salta y lo dice. `VER_ROTULOS=1` enseña los números.

**Medido** en el hueco libre, con letra 1,4 (referencias / rótulos en total):

| Zoom | Santa Clara | La Habana Vieja | Camajuaní |
|---|---|---|---|
| 13 | 4 / 12 | 6 / 12 | 0 / 9 (se ve el nombre del pueblo) |
| 14 | 12 / 22 | 8 / 15 | 3 / 10 (era 1) |
| 15 | 12 / 23 | 10 / 19 | 4 / 14 |
| 16 | 4 / 21 | 11 / 31 | 3 / 15 |

El máximo, con letra 1, fue 33. El APK crece unos 57 KB (los archivos del mapa, comprimidos).

**Sin comprobar:** en el Redmi, que cargue `asset://…/referencias.json`, el toque sobre un sitio, memoria y fluidez. Y lo que
queda debajo de «Tú» y los conductores: MapLibre no sabe que están ahí.

## Qué se reutiliza

| Pieza | Para |
|---|---|
| `MapaCuba` (`alTocar`, `marcadores`, `marcadoresTocables`) | C1, C3, C5 |
| `MapaConHoja`, `Hoja`, `Tarjeta`, `Boton`, `EnlaceAccion` | Todas las pantallas |
| `ElegirPuntoPantalla` | Corregir un punto, desde el buscador o la tarjeta |
| `borradorProvider` | «Ir aquí», «Recogerme aquí» y volver a pedir |
| `CopiaLocal` | Mis lugares |
| Canales `cliente:<id>` y `conductor:<id>` | «Ya llegué» |

## Añadir más después

Otro tipo de sitio: una entrada en `TipoLugar`. Otra acción al tocar el mapa: un botón de la misma tarjeta. Lugares de la gente
(C10): otra fuente para el mismo buscador, sin tocar las pantallas.
