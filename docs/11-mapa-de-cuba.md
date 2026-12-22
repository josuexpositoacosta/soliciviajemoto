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
- **Candidatos para dibujarlo:** `maplibre` / `maplibre_gl`, o `vector_map_tiles` sobre el `flutter_map` actual (su versión
  compatible sigue en beta). Decide la prueba M1 en el Redmi.
- **Aligerarlo:** quitar árboles, farolas, bancos y pasos de peatones. Por medir.
- **Primera instalación y actualizaciones:** la primera vez el mapa se copia del APK al teléfono. Así las actualizaciones
  siguientes pueden ir **sin mapa** y pesar poco. Hasta entonces ocupa el doble (unos 275 MB). Se comprueba en M1.
- El mapa se renueva en versiones con mapa, por ejemplo cada 6 meses.
- **Fuera de Cuba** la app sigue con lista, distancia y GPS, sin mapa de fondo. Otros países serían otro archivo.
- El archivo no va a git (pesa demasiado): un guion lo genera al compilar, con la fecha y la suma de control fijadas.
- Letras e iconos del mapa también dentro de la app; si se piden por internet, el mapa sale sin nombres al no haber red.
- **Atribución obligatoria:** «© OpenStreetMap» visible sobre el mapa y enlace a la licencia. Revisar la licencia ODbL
  completa antes de publicar.

## Cómo se prueba

Modo avión en el Redmi: abrir, mover y acercar La Habana y Santiago; nombres visibles; claro y oscuro; memoria y fluidez;
instalar encima una versión sin mapa y ver que el mapa sigue; espacio insuficiente con mensaje claro.
