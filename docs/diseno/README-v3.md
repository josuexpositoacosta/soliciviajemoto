# Rediseño v3: la experiencia, tarea por tarea

**Propuesta sin aprobar.** Dibujo: `app-v3.lienzo.json`; usa los colores, letras y componentes aprobados de
`app.lienzo.json`, que no cambia. Cada fila del lienzo es una tarea, con «Antes» y «Ahora» donde hay cambio.
El mapa con su hoja se queda como está.

## Qué cambia, por orden de importancia

Los toques se cuentan desde el inicio, sin contar lo que se escribe. Salen de leer el código y del dibujo, no de una
prueba con personas.

| Tarea | Problema | Cambio | Toques antes → ahora |
|---|---|---|---|
| Pedir un viaje | «Pedir viaje aquí» abre el formulario sin destino, que es obligatorio. Hay tres maneras de ponerlo y «¿Cuándo?» queda escondido | El botón abre el buscador. «Tu pedido» cabe entero: cuándo, transporte y nota son opciones con su valor a la vista | 4 → 3 |
| Ofertar | El precio es lo último: con letra grande se puede enviar sin verlo | El precio va primero, con tres cifras a un toque. El paso de + y − depende de la moneda | Los mismos |
| Elegir oferta | No hay «Volver», parece que salir cancela, y la lista se mueve al llegar otra | «Volver» y «el pedido sigue abierto». La oferta nueva espera a que la toques | Los mismos |
| Repetir, ir a casa | Hay que subir la hoja y deslizar una fila | «Casa», «Trabajo» y «Otra vez» siempre a la vista | 4 → 2 |
| Ver solicitudes | Saludo, avatar y «Mi día» van delante | La lista va primero; «Mapa», a un toque; «Mi día» es una pestaña | «Mi día» desde su pestaña: 2 → 1 |
| Sin internet | Se rellena todo y falla al final. Llamar está en otra pestaña | Guardados con «Llamar» en el inicio. «Tu pedido» avisa al entrar | Llamar: 2 → 1 |
| Pedir a uno concreto | Se pasa por el formulario vacío. Desde los guardados no se puede | «Pedirle» en el mapa, en el buscador y en los guardados, directo al destino | 5 → 4 |
| Quitar un guardado | La papelera va pegada a SMS y no se deshace | Pasa a los tres puntos | Uno más, a propósito |
| Primera vez | Android pide el permiso sin explicación. Si se niega, solo queda un mapa de toda Cuba | Se explica antes. «Escribir mi calle» funciona sin permiso | Tipo de cuenta: 2 → 1 |
| Durante el viaje | La chapa y «Compartir» quedan bajo la hoja | La chapa y el color se ven siempre; el camino va por las calles | Compartir: 2 → 1 |
| Ocultar mi teléfono | Está al fondo del perfil y no dice qué se ve | Va lo primero, con «Ahora ven…» y «Ver mi ficha» | 2 y bajar → 2 |

**Ya estaba bien y no se toca:** entrada, buscador de lugares, elegir punto en el mapa, «Ya llegué» y «Terminar»,
licencia, «Mis lugares», contenido de «Mi día», diálogos de confirmación, «No aparece» y pedido cerrado.

No se quita ninguna función: ciudad y avatar pasan al Perfil, «Mis lugares» sigue en el buscador y en el Perfil, y la
app de mapas externa, en «Más opciones» del viaje.

## Sitio reservado

- **Camino por las calles** (R1–R5, `docs/14-rutas-y-optimizacion.md`, aprobado): componente `avance` y línea turquesa.
  Hasta que R3 esté, los textos siguen diciendo «en línea recta».
- **Archivo de viajes (4.3):** «Conductores | Viajes» para el cliente; debajo de «Mi día» para el conductor.
- **Avisos push (7.1):** en «Buscando ofertas», la frase pasa a «Te avisamos».

## Tres decisiones

1. **Pie del inicio:** A, accesos y «Pedir viaje» (recomendada); B, como hoy; C, iconos pequeños sobre el mapa.
2. **Elegir una oferta:** A, de un toque con la lista quieta (recomendada); B, preguntar antes.
3. **Solicitudes del conductor:** A, la lista primero (recomendada); B, el mapa primero.

## Qué se reutiliza y qué cambia en Flutter

| Pieza | Qué se hace | Quién más la usa |
|---|---|---|
| `MapaConHoja`, `Hoja`, `ControlHoja` | Sin cambios | Inicio del cliente, viajes, ubicación, elegir punto |
| `BarraInferior`, `Destino` | Solo nombres e iconos de la pestaña central | Solo `inicio_pantalla` |
| `AccesosRapidos` | Tres accesos fijos en lugar de la fila | Solo `cliente_inicio` (hoja recogida y abierta) |
| `Borrador`, `pedirA`, `pedirCon`, `buscarYPedir` | Se reutilizan; `buscarYPedir` pasa a ser la entrada | Inicio, buscador, conductores |
| `Segmentado`, `ChipOpcion`, `FilaInterruptor`, `Etiqueta` | Sin cambios | Toda la app |
| `Nota` | Gana tonos: error, aviso y éxito | Pedir, ofertar, buscar: el neutro no cambia |
| `PersonaViaje`, `Chapa`, `Contacto` | Chapa siempre visible; «Compartir» junto a SMS | Viaje del cliente y del conductor |
| `TarjetaOferta` | Sin cambios; la lista guarda las nuevas hasta tocarlas | Ofertas |
| `TarjetaSolicitud`, `SolicitudesConductor` | Lista o mapa en la misma pantalla | Inicio del conductor, `solicitudes_mapa` |
| `MisConductores` | Estado, «Pedirle» y menú | Pestaña y buscador |
| `VisibilidadConductor`, `_HojaFicha` | Sube al principio, con resumen de lo que se ve | Perfil |
| `Avance` (nueva) | Metros y minutos que faltan | Viaje del cliente y del conductor |

**Datos:** los guardados enseñan si están disponibles: se consulta al abrir la pestaña, sin repetir, y sin red sale lo
guardado. Con la ficha apagada dice «No disponible ahora», igual que quien no está. Lo demás no añade descargas.

## Orden de construcción

Las piezas de una misma tanda tocan archivos distintos y pueden ir a la vez.

1. **Ligeras:** (a) ofertar; (b) ofertas; (c) perfil y visibilidad; (d) tipo de cuenta y permiso de ubicación.
2. **Medias:** (e) pie del inicio del cliente y pestañas; (f) «Tu pedido» en `pedir_pantalla`; (g) «Mis conductores» y
   buscar conductor. La (e) y la (f) acuerdan antes la entrada por `buscarYPedir`.
3. **Pesadas:** (h) inicio del conductor con lista y mapa; (i) inicio y pedido sin internet, después de (e) y (f);
   (j) viaje con chapa y `Avance`, junto con R3–R5.

Cada pieza lleva sus pruebas con letra al 140 %, en claro y oscuro.
