# Rediseño v3: la experiencia, tarea por tarea

**Aprobado por el usuario el 23 de diciembre de 2026.** Dibujo: `app-v3.lienzo.json`; usa los colores, letras y componentes aprobados de
`app.lienzo.json`, que no cambia. `app-v3.flujo.json` dice a dónde lleva cada toque, para el prototipo.

En el lienzo, cada fila es una tarea: «Antes» es lo de hoy redibujado, «Ahora» cambia y «Hoy» ya existe y se conserva.

## Por dónde va (23 de diciembre de 2026)

- **Hecho:** los once puntos de la segunda vuelta, la organización tipo Google Maps y el cruce con el inventario: 117
  pantallas propuestas, revisadas en claro y oscuro, y también con la letra al 140 %.
- **Prototipo que se toca:** ya usa las 117 pantallas y `app-v3.flujo.json`, en claro y oscuro y con la letra normal y al
  140 %. Se tocaron todos los botones en automático (1.472 toques, ninguno roto). Vistos también los últimos retoques de
  `n-cargar`, `n-cerca`, `n-lugares`, `n-ofertar-enviada` y `n-oferta-tarde`.
- **Decidido:** inicio con el buscador arriba, ofertas de un toque y conductor con el mapa primero. Las diez pantallas de
  solicitudes ya siguen lo último; el prototipo todavía enseña las anteriores hasta que se regenere.
- **Pendiente:** probarlo en el móvil con una persona, y construirlo.

## Organización

La referencia de uso es Google Maps, solo en cómo se ordena la pantalla: ni su marca, ni sus iconos, ni sus colores.

- **Inicio:** buscador flotante con el avatar, y debajo Casa, Trabajo y filtros. Abajo, al alcance del pulgar, «Otra vez»
  y «Pedir viaje». El mapa y su hoja no cambian. Los filtros se abren en la hoja, como manda `docs/13`.
- **Tocar un conductor o un sitio:** su ficha en la hoja, con acciones redondas con nombre.
- **Viaje:** arriba, lo siguiente que pasa; abajo, minutos, metros y hora de llegada. No hay indicaciones giro a giro.
- **Solicitudes del conductor:** el mapa primero, con una solicitud en la hoja. Las flechas, «1 de 3» y los puntos del
  mapa pasan a otra. «Disponible» no se mueve de arriba. La lista está a un toque; el teléfono recuerda la última vista
  y, al cambiar, sigue la misma solicitud. Avisos y preguntas van en el mismo mapa. No hay consultas nuevas: el mapa y la
  lista usan lo que se trae una vez por minuto.
- **Origen y destino,** uno sobre otro. No hay botón de intercambiar: la recogida es donde estás, y tocarlo sin querer
  mandaría al conductor a otro sitio.

## Problema, regla y cambio

Las reglas son de la skill `ui-ux-pro-max`. Los toques salen de leer el código y el dibujo, no de probar con personas.

| Problema | Regla | Cambio | Toques antes → ahora |
|---|---|---|---|
| «Pedir viaje aquí» abre un formulario sin destino | `progressive-disclosure` | «Pedir viaje» abre el buscador; cuándo, transporte y nota son opciones con su valor a la vista | 4 → 3 |
| Casa y repetir piden subir la hoja y deslizar | `content-priority` | A la vista en el inicio; «Otra vez» dice a dónde | 4 → 2 |
| Sin lugares ni viajes, los accesos no sirven | `empty-states` | «Añadir casa»; «Otra vez» no sale hasta que hay un viaje | |
| Si se sale del pedido, nada recuerda que está a medias | `form-autosave` | «Pedido sin enviar» en el inicio | |
| La espera no dice qué pasa | `submit-feedback` | Enviado, cuántos había cerca y tiempo que queda; a los minutos, llamar a un guardado o cambiar el pedido | |
| Las ofertas cuestan de comparar y la lista se mueve | `layout-shift-avoid` | Orden «Más barata» o «Llega antes»; la nueva espera a que la toques | |
| Rechazar y cancelar están junto a elegir; no hay «Volver» | `destructive-nav-separation` | «Volver» arriba; lo demás en los tres puntos, y dice «Rechazar estas 2 ofertas» | Rechazar: 1 → 2 |
| Tras tocar no se sabe si llegó | `loading-buttons`, `error-recovery` | Enviando, enviado y «Reintentar» en pedir, ofertar, elegir y «Ya llegué», sin perder lo escrito | |
| Cliente y conductor ven el viaje de forma distinta | `multi-step-progress` | Los mismos tres pasos en el mismo sitio | |
| El viaje del conductor acaba sin decir nada | `submit-feedback` | «Viaje terminado» con el precio; el cliente, además, guarda al conductor o vuelve a pedir | |
| La chapa y «Compartir» quedan bajo la hoja | `content-priority` | Siempre a la vista | Compartir: 2 → 1 |
| Quitar un guardado no se deshace | `undo-support` | Seis segundos de «Deshacer», sin enviar nada hasta entonces | Quitar: 2 → 2 |
| «No disponible» tenía dos controles para lo mismo | `visual-hierarchy` | Un solo botón grande abajo | |
| El precio de la oferta es lo último | `content-priority` | Lo primero; botones de 64 dp para el conductor | |
| Solicitudes: antes van saludo, avatar y «Mi día» | `content-priority` | Primero el mapa, con la solicitud entera en la hoja; la lista, a un toque; «Mi día», en su pestaña | «Mi día»: 2 → 1 |
| Al registrarse no se sabe cuánto falta | `multi-step-progress` | «Paso 2 de 3», y cada tipo de cuenta dice cuántos quedan | Tipo de cuenta: 2 → 1 |
| Android pide el permiso sin explicación | `error-recovery` | Se explica antes; «Escribir mi calle» sirve sin permiso | |
| Sin internet se rellena todo y falla al final | `error-placement` | Se avisa al entrar; los guardados, con «Llamar», en el inicio | Llamar: 2 → 1 |
| Ocultar mi teléfono está al fondo del perfil | `content-priority` | Lo primero, con «Ahora ven…» | 2 y bajar → 2 |
| Con letra grande se corta lo principal | `dynamic-type` | Todo dibujado también al 140 %: el botón principal queda a la vista | |

## Qué lleva hoy y dónde queda

Cruzado con el inventario del código (rama `feat/une-buscador`). Los nombres `n-…` son los ids del lienzo.

### Primera vez

| Pantalla | Qué lleva hoy | Qué pide el plan | Dónde está |
|---|---|---|---|
| Entrada | Google, «Entrando…», nota y errores | Clave definitiva (7.4), no se ve | `n-entrada`, `n-entrada-fallo`: otros errores cambian el texto. No hay enlace a la política de privacidad: falta el documento |
| Cargando | Logo; si falla, Reintentar y Salir | | `n-cargar`, con «Salir» y, nuevo, «Llamar a un conductor» |
| Tipo de cuenta | Dos opciones y «Continuar» | | `n-tipo`: tocar ya continúa |
| Transporte | Tipo, marca, chapa, teléfono, pasajeros, color, casilla del teléfono, vista previa, errores | Vista previa fiel (F25) | `n-transporte`, `n-transporte-2`, `n-transporte-error`. Los demás tipos, en «Más…» (1 toque). La casilla obligatoria se dice como nota; si el servidor pide el sí expreso, se queda |
| Ubicación | GPS y sus fallos, ciudad, corregir en el mapa, buscar | Límites de municipios sin red (M3) | `n-permiso`, `n-permiso-no`, `n-ubicacion-buscando`, `n-ubicacion`, `n-escribir-calle`. «Aquí no hay ciudad» y «falló el servidor» cambian el texto |

### Cliente

| Pantalla | Qué lleva hoy | Qué pide el plan | Dónde está |
|---|---|---|---|
| Inicio, mapa | Tú, conductores con su hora, elegido, atenuados, centrar, atribución | Camino hasta el elegido (R3, R5) | `n-inicio`, `n-conductor`, `n-sinred`. Tocar «© OpenStreetMap» abre las licencias, como hoy |
| Inicio, píldora | Pausa, GPS, pista, resumen | | `n-inicio-pausa`, `n-gps`, `n-inicio-nadie`; «Buscando…» y «Toca el mapa para elegir un punto» usan la misma píldora |
| Inicio, hoja | Buscador, pedir, pedido en curso, aviso de licencia, accesos, resumen, buscar conductor | Avisos (7.1), lugares de la gente (C10) | Buscador y accesos, arriba. Pedido: `n-curso`. Licencia: `n-inicio-pausa`. Mis lugares y otros: `n-buscar`, a 1 toque más. Buscar conductor: pestaña Conductores, 2 toques |
| Ciudad | Chip que no se toca | | Perfil, 1 toque |
| Filtros | Distancia y tipos | Sitio para precio y valoración (`docs/13`), sin datos aún | `n-filtros`, 1 toque |
| Lista de cercanos | Saludo, filas, «Ver más», Mapa/Lista, Actualizar | | `n-cerca`: la hoja abierta es la lista y bajarla es el mapa. «Actualizar» queda en la píldora de pausa y arriba en la lista. El saludo se quita |
| Punto tocado | Nombre, metros, Ir, Recogerme, Guardar | Camino (R5), C10 | `n-inicio-punto`; con un pedido abierto, el botón es «Ir a tu pedido» |
| Ficha de conductor | Datos, chapa, teléfono, pedir, ver en la lista | Camino (R5) | `n-conductor`, `n-ficha-sin`. Los números se piden al tocar, de uno en uno; el dibujo enseña cómo queda después |
| Buscar lugar | Guardados, 11 tipos, resultados, usar lo escrito, mapa | C10 | `n-buscar`, `n-buscar-sitios`, `n-buscar-texto`, `n-buscar-nada` |
| Elegir punto | Pin, dirección, acercar, usar | | `n-punto`, ahora **con «Centrar»**. Si está lejos, la píldora dice «Acerca el mapa» y el botón se apaga |
| Mis lugares, guardar | Lista, cambiar, borrar, últimos destinos, añadir | | `n-lugares`, `n-lugar-menu`, `n-lugar-nuevo`. «Borrar los últimos destinos», al final |
| Pedir | Recogida, destino, referencia, cuándo, en qué, nota, errores, sin duplicar | Precio habitual (C9), largo por calles (R3) | `n-pedir`, `n-pedir-a`, `n-cuando`, `n-en-que`, `n-nota`, `n-pedir-enviando`, `n-pedir-fallo`, `n-pedir-sinred`. C9 irá bajo los kilómetros |
| Esperar | Conexión, 30 min, preferido, vacíos | Avisos (7.1), solo sitio | `n-espera`, `n-espera-preferente`, `n-espera-larga`, `n-espera-sinred` |
| Ofertas | Comparar, elegir, rechazar todas, cancelar | C9 | `n-ofertas`, `n-ofertas-antes`, `n-ofertas-mas`, `n-elegir-enviando`, `n-elegir-fallo`, `n-cancelar-pedido`. Con dos monedas no sale «Más barata» |
| Pedido cerrado | Caducó, cancelado, terminado, volver a pedir | | `n-caducado`, `n-viaje-cancelado`, `n-terminado` |
| Viaje | Minutos, posición, chapa, llamar, SMS, compartir, terminar, cancelar, app de mapas | Camino (R5), 7.1 | `n-viaje`, `n-llego`, `n-viaje-tarde`, `n-viaje-sinred`, `n-viaje-mas`, `n-viaje-cancelar`, `n-terminar`, `n-compartir`. Recogida, destino, terminar y cancelar: 2 toques. Sin teléfono, no salen Llamar ni SMS |
| Conductores (antes «Mis viajes») | Guardados, llamar, SMS, quitar, buscar | Archivo de viajes (4.3) | `n-guardados`, `n-guardados-menu`, `n-guardados-deshacer`, `n-guardados-vacio`. **Pendiente:** «Conductores \| Viajes», cuando exista 4.3 |
| Guardar conductor | Solo al terminar | | `n-terminado` y, si se pasó, `n-guardados-sugerido` |
| Buscar conductor | En el teléfono y en el servidor, teléfono y chapa, topes | | `n-buscar-conductor`, `n-encontrado`, `n-encontrado-numeros`, `n-encontrado-nada`. «Demasiadas búsquedas» y «añade un apellido» van en la nota |

### Conductor

| Pantalla | Qué lleva hoy | Qué pide el plan | Dónde está |
|---|---|---|---|
| Solicitudes | Saludo, ciudad, Disponible, noticias, viaje en curso, Mi día, lista, mapa | Avisos (7.1), solo sitio | `n-cond`, `n-cond-no`, `n-cond-vacio`, `n-cond-nueva`, `n-cond-elegido`, `n-cond-viaje`, `n-cond-noticia`, `n-cond-sinred`. Saludo fuera; ciudad en Perfil, 1 toque. El aviso de licencia va en la hoja, dibujado en `n-cond-vacio`; con solicitudes, encima de ellas |
| Turno | Aviso fijo, ¿sigues trabajando?, batería | | `n-cond-aviso`, `n-cond-sigues`, `n-cond-bateria` |
| Solicitudes en el mapa | Marcadores, anterior y siguiente, ficha | Camino (R4) | `n-cond`: ahora es la pantalla principal. `n-cond-mapa` conserva su id, pero es la **lista** |
| Tu oferta | Precio, monedas, llegada, retirar, reintentar, ya no está | C9, R4 | `n-ofertar`, `n-ofertar-otra-moneda`, `n-ofertar-enviando`, `n-ofertar-fallo`, `n-ofertar-enviada`, `n-ofertar-retirar`, `n-oferta-tarde`. El mapa pequeño sigue al desplazar, sin dibujar |
| Viaje | Ya llegué, llamar, SMS, cómo llegar, terminar, cancelar | **Camino en la app** (R3, R4) | `n-viaje-conductor`, `n-llegue-confirmar`, `n-llegue-enviando`, `n-llegue-fallo`, `n-viaje-conductor-destino`, `n-viaje-conductor-mas`, `n-terminar-conductor`, `n-viaje-cancelar-conductor`, `n-terminado-conductor`. La app de mapas externa se conserva en «Más», 2 toques |
| Mi día (antes «Mis viajes») | Hoy, semana, por moneda | Archivo de viajes (4.3) | `n-midia`. La lista sale como **pendiente** |

### Los dos

| Pantalla | Qué lleva hoy | Qué pide el plan | Dónde está |
|---|---|---|---|
| Perfil | Nombre, correo, ciudad, lugares, transporte, cambiar de tipo, salir | Ayuda, nombre y foto editables: decididos sin tarea | `n-perfil`, `n-perfil-apagada`, `n-perfil-cliente`, `n-pasar-cliente`, `n-salir`. El correo sigue bajo el nombre, sin dibujar. Ayuda, nombre y foto no se dibujan hasta que tengan tarea |
| Cómo te ven | Ficha, teléfono, chapa, guardarme, vista previa | | `n-perfil`, `n-ficha`, `n-telefono-pendiente`. Encender sigue pasando por la vista previa |
| Licencia | Prueba, plan, otro teléfono, desactivada, comprobar | Pago (6.3) | `n-licencia`, `n-licencia-fin`. **Pago, solo sitio:** faltan precio, cuenta y contacto |

En horizontal, tema del teléfono, pantallas bajas y lector de pantalla: igual que hoy, no se dibujan.

## Movimiento y tacto

Nada de esto descarga ni consulta. Con las animaciones del teléfono apagadas, todo cambia de golpe y sin perder nada.

| Qué | Cuánto | Vibra |
|---|---|---|
| Hoja: subir y bajar | 220 ms (hoy); cerrar, 150 ms | No |
| Pestañas, filtros y selectores | 180 ms (hoy) | No |
| Botón que pasa a «Enviando…» | Sin moverse; el giro sale a partir de 300 ms | No |
| Oferta o solicitud nueva | Aparece 200 ms, sin mover la lista | Corta, si la pantalla está delante |
| «Te eligió» y «Ya llegó» | 200 ms | Larga (hoy, al llegar) |
| Error al enviar | Sin animación | Corta |
| Conductor en el mapa | 800 ms (hoy) | No |

Solo se mueven posición y opacidad, y se puede tocar mientras tanto.

## Lo que falta para poder construirlo

- **«En viaje»:** el servidor no distingue ir a por el cliente de llevarlo. Por eso hay tres pasos y no cuatro.
- **Guardados con la licencia terminada:** el texto promete que siguen ahí, pero la app no deja llegar. Es cambio de código.
- **Guardar después del viaje:** el servidor ya lo permite con cualquier viaje terminado; la app tiene que recordar el
  último. Los anteriores esperan a 4.3.
- **Pedido a medias:** hoy se conserva mientras la app está abierta; guardarlo al cerrarla es nuevo, solo en el teléfono.
- **Disponibles entre los guardados:** hay que comprobar que el servidor la da al abrir la pestaña, y que no se repite.
- **Camino por las calles:** R3–R5 están por hacer. Hasta entonces, los textos dicen «en línea recta».
- **Avisos con la app cerrada:** 7.1. En la espera, «Vuelve cuando quieras» pasaría a «Te avisamos».
- **Arreglos de otros:** acabar un viaje con la licencia caducada (F24) y la vista previa del transporte (F25).

## Tres decisiones, ya tomadas

1. **Inicio:** buscador y accesos arriba, «Otra vez» y «Pedir viaje» abajo.
2. **Elegir una oferta:** de un toque, con la lista quieta.
3. **Solicitudes del conductor:** el mapa primero, con la lista a un toque.

## Qué se reutiliza y qué cambia en Flutter

| Pieza | Qué se hace | Quién más la usa |
|---|---|---|
| `MapaConHoja`, `Hoja`, `ControlHoja` | Sin cambios | Inicio del cliente, viajes, ubicación, elegir punto |
| `BarraInferior`, `Destino` | Solo nombres e iconos de la pestaña central | Solo `inicio_pantalla` |
| `AccesosRapidos` | Casa y Trabajo bajo el buscador; «Otra vez» en la hoja | Solo `cliente_inicio` (hoja recogida y abierta) |
| `Borrador`, `pedirA`, `pedirCon`, `buscarYPedir` | Se reutilizan; `buscarYPedir` pasa a ser la entrada | Inicio, buscador, conductores |
| `Segmentado`, `ChipOpcion`, `FilaInterruptor`, `Etiqueta` | Sin cambios | Toda la app |
| `Nota` | Gana tonos: error, aviso y éxito | Pedir, ofertar, buscar: el neutro no cambia |
| `PersonaViaje`, `Chapa`, `Contacto` | Chapa siempre visible; «Compartir» junto a SMS | Viaje del cliente y del conductor |
| `TarjetaOferta` | Sin cambios; la lista guarda las nuevas hasta tocarlas | Ofertas |
| `TarjetaSolicitud`, `SolicitudesConductor` | `solicitudes_mapa` pasa a ser el inicio; la lista, su otra vista | Inicio del conductor |
| `MisConductores` | Estado, «Pedirle» y menú | Pestaña y buscador |
| `VisibilidadConductor`, `_HojaFicha` | Sube al principio, con resumen de lo que se ve | Perfil |
| `PasosViaje` (nueva) | Los tres pasos del viaje | Viaje del cliente y del conductor, inicio del conductor |
| `AccionRedonda` (nueva) | `BotonRedondo` con su nombre debajo | Ficha de conductor y los dos viajes |
| `HechoPedido` (nueva) | Línea «hecho, ahora, falta» | Espera y ofertas |
| `Avance` (nueva) | Lo siguiente del viaje; debajo, minutos y metros | Viaje del cliente y del conductor |

**Datos:** los guardados enseñan si están disponibles: se consulta al abrir la pestaña, sin repetir, y sin red sale lo
guardado. Con la ficha apagada dice «No disponible ahora», igual que quien no está. Lo demás no añade descargas.

## Orden de construcción

Las piezas de una misma tanda tocan archivos distintos y pueden ir a la vez.

1. **Ligeras:** (a) ofertar; (b) ofertas; (c) perfil y visibilidad; (d) tipo de cuenta y permiso de ubicación.
2. **Medias:** (e) inicio del cliente y pestañas; (f) «Tu pedido» en `pedir_pantalla`; (g) «Mis conductores» y
   buscar conductor. La (e) y la (f) acuerdan antes la entrada por `buscarYPedir`.
3. **Pesadas:** (h) inicio del conductor con lista y mapa; (i) inicio y pedido sin internet, después de (e) y (f);
   (j) viaje con chapa y `Avance`, junto con R3–R5.

Cada pieza lleva sus pruebas con letra al 140 %, en claro y oscuro.

## Repetir las capturas

Desde la raíz del repositorio, con `TEMA` claro u oscuro:

`lienzo render docs/diseno/app-v3.lienzo.json --todas --tema TEMA --sin-guias -o CARPETA`

Para la letra al 140 %, se copia el lienzo en `docs/diseno/`, se le añade en la raíz `variables` con cada `texto.*` de
`app.lienzo.json` por 1,4 (menos `texto.precio`) y se captura la copia. Al terminar se borra.
