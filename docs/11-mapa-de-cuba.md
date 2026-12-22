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
- **Nombres legibles:** letra y halo con contraste mínimo 4,5:1 en claro y oscuro (lo vigila `mapa_cuba_test`). Las calles
  menores llevan nombre un nivel antes de abrirse el mapa (zoom 15 de la app) y, si no caben todos, ganan a los sitios.
- **Atribución obligatoria:** «© OpenStreetMap» visible sobre el mapa; al tocarla se abren las licencias. Falta añadir ahí
  las de `assets/mapa/LICENCIAS.txt` y revisar la licencia ODbL completa antes de publicar.

### Con qué se dibuja (22-12-2026)

| Paquete | Resultado |
|---|---|
| `maplibre` 0.5.0 | **Provisional**, a falta de medirlo en el Redmi. Marcadores con widgets de Flutter; Android 7 o más. Publicado hoy, con motor nuevo: ese es su riesgo |
| `maplibre_gl` 0.28.1 | Plan B: se mide si el primero va mal. Motor más maduro, pero vista nativa aparte y marcadores que no son widgets |
| `vector_map_tiles` 9 beta | Solo como referencia. **Abandonado** por su autor; su lector de PMTiles choca con otros paquetes |
| `flutter_mapigrade` 1.0.5 | Sustituto del anterior, sobre `flutter_map`. Descartado hoy: no dibuja en Android anterior a 10 y pide Flutter 3.47.5 |

El motor se elige en un solo sitio (`motorMapaProvider`, `lib/core/mapa/motor_mapa.dart`).

**Si hay que pasar a `maplibre_gl`:** pide Java 21 y la PC tiene 17 (`invalid source release: 21`). Su código no usa nada
propio de 21, así que debería bastar con fijarlo a 17 en `android/build.gradle.kts`, **antes** del bloque de
`evaluationDependsOn`. Está escrito, pero **sin compilar todavía**:

```kotlin
subprojects {
    if (name == "maplibre_gl") {
        afterEvaluate {
            extensions.getByName("android").withGroovyBuilder {
                getProperty("compileOptions")!!.withGroovyBuilder {
                    setProperty("sourceCompatibility", JavaVersion.VERSION_17)
                    setProperty("targetCompatibility", JavaVersion.VERSION_17)
                }
            }
            tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
                compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
            }
        }
    }
}
```

### Generarlo

- `tool/mapa/generar.sh` pone el archivo, con fecha y suma fijadas. Sin él, el APK compila y la pantalla dice «Esta versión
  no trae el mapa».
- Repetir la extracción da exactamente la misma suma (comprobado también en otra máquina).
- **Protomaps borra cada mapa a la semana.** Después, el de esta fecha solo sale de la copia de
  `~/.cache/soliciviajemoto/`: hay que guardarla en sitio seguro o fijar otra fecha con `--nueva`.
- `tool/mapa/estilo.mjs` rehace los estilos si cambian los colores del tema (estilo de Protomaps: diseño CC0, código BSD-3).

## Qué medir en el Redmi

Todo pendiente: hasta ahora solo hay pruebas automáticas. Con el APK de publicación (*release*), Wi-Fi y datos apagados.

| # | Qué | Cómo | Vale si |
|---|---|---|---|
| 1 | Sin internet | Modo avión, app recién abierta; La Habana, Santiago y un pueblo | Se ven calles y nombres, sin huecos |
| 2 | Tiempo hasta ver el mapa | Grabar la pantalla y contar desde el toque; 3 veces en frío y 3 en caliente | Menos de 2 s en caliente |
| 3 | Fluidez al mover y acercar | `dumpsys SurfaceFlinger --latency` de la capa de la app, 10 s de gestos (`gfxinfo` no cuenta los cuadros de Flutter) | 9 de cada 10 cuadros en 33 ms o menos, sin parones de más de 0,2 s |
| 4 | Memoria | `dumpsys meminfo` antes del mapa, con él, tras 2 min de uso y al salir | No sigue creciendo y baja al salir |
| 5 | Copia en `noBackupFilesDir` | Tamaño de los datos de la app antes y después; mover el mapa mientras copia | Suben unos 137 MB y no se nota al usarlo |
| 6 | Actualizar sin mapa | Instalar encima el APK sin mapa, con la misma firma | El mapa sigue y es el mismo |
| 7 | Letras y acentos | Letra al 140 %; «Camagüey», «Peñas», «José Martí» | Se leen, sin cuadrados ni letras perdidas |
| 8 | Claro y oscuro | Cambiar el tema con el mapa abierto | Cambia sin cerrarse y los nombres contrastan |
| 9 | Pantallas de la app | Mapa cercano, elegir punto y viaje: marcadores, pin central, botones y «© OpenStreetMap» | Todo en su sitio y se puede tocar |

Los límites de la última columna son una propuesta. Si fallan el 1, el 3 o el 4, se compara con `maplibre_gl`. La copia
cortada y la falta de espacio quedan en las pruebas automáticas: llenar el teléfono a propósito no merece el riesgo.
