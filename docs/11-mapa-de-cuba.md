# 11 · Mapa de Cuba dentro del APK

Pedido del usuario (22-12-2026): el APK lleva dentro el mapa de Cuba completo. No se gasta internet en el mapa.

## Medido (datos de OpenStreetMap, Protomaps del 22-12-2026)

| Detalle | Tamaño | Qué falta |
|---|---|---|
| Hasta zoom 13 | 39 MB | Calles pequeñas |
| Hasta zoom 14 | 71 MB | Edificios sueltos, casi todas las paradas, farmacias y cajeros |
| **Hasta zoom 15 (elegido)** | **137 MB** | Nada de lo disponible; más cerca se amplía el dibujo |

Contenido en toda Cuba a zoom 14: 13 503 nombres de vía distintos, 4 906 localidades, 1 350 barrios, 955 escuelas,
211 hospitales, 271 policlínicos o clínicas, 154 gasolineras, 317 hoteles, 609 supermercados.
Son recuentos aproximados: un lugar sin nombre en el borde de dos cuadros puede contarse dos veces.

Muestra del centro de Santiago de Cuba (12 × 10 km) a zoom 15: 559 nombres de calle, 24 230 edificios, 868 números de casa,
169 paradas, 148 restaurantes, 232 casas de alojamiento, 24 farmacias, 24 cajeros.

**Límites:** lo hacen voluntarios. Hay calles sin nombre, pocos números de casa y sitios que faltan o han cerrado, sobre
todo fuera de las ciudades. No trae tráfico, fotos ni satélite. Tampoco rutas: calcularlas sería otra tarea.

## Diseño

- Un solo archivo vectorial (`cuba.pmtiles`): el mismo sirve para claro y oscuro, y se amplía sin verse borroso.
- **Quitar árboles, farolas, bancos, cruces y señales no compensa:** ahorra unos 0,4 MB de 137 (0,3 %; muestra de 1 de
  cada 7 cuadros). Se dejan en el archivo y el estilo no los dibuja.
- **El mapa se lee dentro del propio APK**, donde va sin comprimir: no hay que esperar a ninguna copia.
- **La copia al teléfono** se hace aparte y solo sirve para que una actualización **sin mapa** lo conserve. Mientras
  existan las dos, el mapa ocupa el doble (unos 275 MB). Se escribe con otro nombre, se comprueba la suma y solo entonces
  vale; si se corta o no cabe (se dejan 200 MB libres), el mapa del APK se sigue viendo. No entra en la copia de seguridad.
- El mapa se renueva en versiones con mapa, por ejemplo cada 6 meses.
- **Fuera de Cuba** la app sigue con lista, distancia y GPS; el mapa sale vacío y dice «El mapa solo cubre Cuba». Otros países serían otro archivo.
- Letras (Noto Sans) e iconos van en `assets/mapa/` (1,2 MB). El estilo no contiene ninguna dirección de internet.
- **Atribución obligatoria:** «© OpenStreetMap» visible sobre el mapa; al tocarla se abren las licencias. Falta añadir ahí
  las de `assets/mapa/LICENCIAS.txt` y revisar la licencia ODbL completa antes de publicar.

### Con qué se dibuja (22-12-2026)

| Paquete | Resultado |
|---|---|
| `maplibre` 0.5.0 | **Provisional**, a falta de medirlo en el Redmi. Marcadores con widgets de Flutter; Android 7 o más. Publicado hoy, con motor nuevo: ese es su riesgo |
| `maplibre_gl` 0.28.1 | Se mide también. Motor más maduro, pero vista nativa aparte y marcadores que no son widgets |
| `vector_map_tiles` 9 beta | Se mide como referencia. **Abandonado** por su autor; su lector de PMTiles choca con otros paquetes |
| `flutter_mapigrade` 1.0.5 | Sustituto del anterior, sobre `flutter_map`. Descartado hoy: no dibuja en Android anterior a 10 y pide Flutter 3.47.5 |

El motor se elige en un solo sitio (`motorMapaProvider`, `lib/core/mapa/motor_mapa.dart`).

### Generarlo

- `tool/mapa/generar.sh` pone el archivo, con fecha y suma fijadas. Sin él, el APK compila y la pantalla dice «Esta versión
  no trae el mapa».
- Repetir la extracción da exactamente la misma suma (comprobado también en otra máquina).
- **Protomaps borra cada mapa a la semana.** Después, el de esta fecha solo sale de la copia de
  `~/.cache/soliciviajemoto/`: hay que guardarla en sitio seguro o fijar otra fecha con `--nueva`.
- `tool/mapa/estilo.mjs` rehace los estilos si cambian los colores del tema (estilo de Protomaps: diseño CC0, código BSD-3).

## Cómo se prueba

Modo avión en el Redmi: abrir, mover y acercar La Habana y Santiago; nombres visibles; claro y oscuro; memoria y fluidez;
instalar encima una versión sin mapa y ver que el mapa sigue; espacio insuficiente con mensaje claro.

**Pendiente en el Redmi:** todo lo de este apartado. Hasta ahora solo hay pruebas automáticas (copia cortada, sin espacio,
suma mala, actualización sin mapa, tema y tamaño de letra).
