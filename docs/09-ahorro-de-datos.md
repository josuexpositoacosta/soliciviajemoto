# 09 · Ahorro de datos y mala conexión

**Prioridad de la app** (22-12-2026): funcionar con la menor cantidad de datos posible y con cortes de red.
Regla para toda tarea nueva: si algo no lo está mirando nadie, no se descarga ni se envía.

## Última ubicación de los conductores

El servidor guarda **solo la última posición** de cada conductor, nunca el recorrido.

| Situación | La app del conductor envía |
|---|---|
| No disponible | Nada |
| Disponible y parado | Una vez cada 10 min («sigo aquí») |
| Disponible y en marcha | Al alejarse 300 m del último envío, y como mucho una vez por minuto |
| Con un viaje aceptado, yendo a recoger | Cada 150 m, como mucho cada 30 s |
| Sin red | Guarda solo la última; al volver la red envía esa y descarta las anteriores |

Lo que ve el cliente, según la edad de la posición:

| Edad | Trato |
|---|---|
| Hasta 12 min | Cerca ahora |
| De 12 a 30 min | Sale después de los recientes, con «visto hace N min» |
| Más de 30 min | No sale |

- 12 min y no 10: deja margen para que el aviso de «sigo aquí» llegue tarde.
- **Contrapartida:** quien cierra la app sin desactivarse puede salir hasta 30 min. Por eso la solicitud va a varios
  conductores a la vez: uno que no contesta no bloquea al cliente.
- La posición enseñada antes de aceptar sigue redondeada a ~100 m.

## Mapa y pantallas

1. **Lista primero, mapa si se pide.** El inicio enseña «3 cerca · el más próximo a 400 m» en texto; el mapa se abre al
   tocar «Ver mapa». La app recuerda la elección.
2. Imágenes del mapa de resolución normal, guardadas en el teléfono para no bajarlas dos veces.
3. Confirmar la ubicación funciona con GPS y texto; el mapa solo para corregir el punto.
4. Sin consultas repetidas: los transportes cercanos se piden al abrir, al volver a la app y al tocar «Actualizar».
5. Conexión en vivo (Realtime) solo con la pantalla de ofertas o de solicitudes delante. Con la app cerrada, aviso push.
6. Foto de perfil: iniciales por defecto; la foto se baja una vez y pequeña.

## Sin conexión

- Perfil, licencia, viajes y teléfonos de «Mis conductores» se guardan en el teléfono y se abren sin red.
- **Llamar y SMS funcionan sin internet**: son la salida cuando no hay datos.
- Pedir, ofertar y aceptar llevan un identificador creado en el teléfono: reintentar no crea duplicados.
- La licencia tiene 72 h de gracia sin red. El servidor sigue mandando.

## Presupuesto (objetivos; se miden en el teléfono al cerrar cada fase)

| Uso | Objetivo |
|---|---|
| Abrir la app con sesión iniciada, sin mapa | ≤ 30 KB |
| Un viaje entero del cliente, sin mapa | ≤ 100 KB |
| Conductor disponible 8 h | ≤ 1,5 MB |

Son metas, no medidas. Se comprueban con el contador de datos por aplicación de Android.
