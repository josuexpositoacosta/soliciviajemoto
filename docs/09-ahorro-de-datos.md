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
| Sin red | Nada. Con B2, además, el GPS se apaga; al volver la red se lee la posición actual y se envía una vez |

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

## En segundo plano (B1 y B2)

Pedido del usuario (22-12-2026): enviar la ubicación en segundo plano, con los permisos de Android, y solo si hay
datos; si no los hay, no hacer nada para no gastar batería.

**Lo que hay hoy:** `CompartirPosicion` (`lib/features/inicio/cercania.dart`) funciona con la app abierta. El manifiesto
solo declara internet y ubicación; no hay servicio ni detección de red.

**Cómo funciona**

| Estado | GPS | Envíos | Notificación fija |
|---|---|---|---|
| No disponible | Apagado | No | No hay |
| Disponible, con internet | Encendido | Según la tabla de arriba | «Estás disponible» |
| Disponible, sin internet | **Apagado** | No | «Sin conexión: los clientes pueden dejar de verte» |
| Vuelve internet | Una lectura nueva | Uno | «Estás disponible» |

- Android **avisa** a la app de los cambios de red: no se pregunta cada rato.
- Tener los datos activados no asegura que haya internet (sin saldo, sin cobertura). Si el envío falla, también se
  pausa y se reintenta a los 1, 2, 5 y 10 min, y luego cada 10 min.
- La notificación lleva un botón «Dejar de estar disponible».

**Permisos**

| Permiso | Se le pide al usuario | Para qué |
|---|---|---|
| Ubicación «mientras se usa la app» | Sí (ya se pide) | Basta en segundo plano si el servicio empieza con la app a la vista |
| Notificaciones (Android 13 o más) | Sí, al activar «Disponible» por primera vez | Ver el aviso fijo; si lo niega, el servicio funciona igual |
| `FOREGROUND_SERVICE` y `FOREGROUND_SERVICE_LOCATION` | No | Declarar el servicio |
| `ACCESS_NETWORK_STATE` | No | Saber si hay red |
| Ubicación «todo el tiempo» | **No se pide** | Solo haría falta para arrancar con la app cerrada |

Consecuencia: tras reiniciar el teléfono, el conductor tiene que abrir la app para volver a compartir su posición.

**Diseño técnico**

- El servicio debe seguir vivo con el GPS apagado. El de `geolocator_android` 5.3.1 no sirve: al cancelar la lectura
  se cierra (`StreamHandlerImpl.disposeListeners`), y Android no permite abrir uno de ubicación desde segundo plano.
- Candidato: `flutter_foreground_task`, con geolocator solo para leer. Se valida primero con una prueba corta en el
  Redmi; si no aguanta, servicio propio en Kotlin.
- **Se reutiliza:** la regla «¿toca enviar?» de A4 y `enviar_posicion` de A2. **Se modifica:** `CompartirPosicion` y
  `Gps`. **Nuevo y común:** `Conexion` (hay internet o no), que también usarán el inicio, los pedidos y las ofertas.
- La sesión de Supabase debe renovarse en un solo sitio: dos procesos renovándola a la vez podrían cerrarla.

**También cambian:** el inicio del conductor (P10: estado «sin conexión» y permiso que falta), la política de privacidad
y el texto que explica el permiso antes de pedirlo.

**Riesgo:** MIUI y otras marcas cierran servicios para ahorrar batería. Si se detecta un cierre, P10 lo explica y abre el
ajuste de batería. No hay garantía de que funcione igual en todas las marcas.

**Provisional:** tras 12 h seguidas disponible se pregunta «¿Sigues trabajando?»; sin respuesta en 15 min, se desactiva.

**Cómo se prueba (V3, en el Redmi):** 1 h con la pantalla apagada; modo avión 10 min y vuelta; datos activos sin
internet; notificaciones negadas; quitar la app de recientes; y gasto de batería y datos con y sin conexión.

## Mapa y pantallas

1. **Lista primero, mapa si se pide.** El inicio enseña «3 cerca · el más próximo a 400 m» en texto; el mapa se abre al
   tocar «Ver mapa». La app recuerda la elección.
2. El mapa va dentro del APK ([11](11-mapa-de-cuba.md)): abrirlo y moverlo no gasta datos.
3. Confirmar la ubicación funciona con GPS y texto; el mapa solo para corregir el punto.
4. Sin consultas repetidas: los transportes cercanos se piden al abrir, al volver a la app y al tocar «Actualizar».
5. Conexión en vivo (Realtime) solo con la pantalla de ofertas o de solicitudes delante. Con la app cerrada, aviso push.
   Si no conecta, se reintenta con espera creciente (5 s a 1 min). Mientras, las ofertas se consultan cada 20 s y, tras
   seis consultas sin novedad, cada 40 s.
6. Foto de perfil: iniciales por defecto; la foto se baja una vez y pequeña.

## Sin conexión

- Perfil, licencia, viajes y teléfonos de «Mis conductores» se guardan en el teléfono y se abren sin red.
- El pedido en curso también se guarda (sin los datos del conductor) hasta que se cierra o se sale de la cuenta. Sin red se
  enseña avisando de que puede haber cambiado.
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
