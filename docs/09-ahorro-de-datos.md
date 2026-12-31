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
| Sin red | Nada. Al volver la red se envía una vez la posición de ese momento. El GPS solo se apaga si espera solicitudes con la app en segundo plano |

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

**Estado:** escrito el 22-12-2026; falta probarlo en el teléfono (pasos en [08](08-tareas.md#pendiente-de-probar-en-el-redmi)).

**Cómo funciona**

| Estado | GPS | Envíos | Notificación fija |
|---|---|---|---|
| No disponible | Apagado | No | No hay |
| Disponible, con internet | Una lectura por minuto (cada 30 s yendo a recoger) | Según la tabla de arriba | «Estás disponible» |
| El envío falla (datos sin internet), app en segundo plano | **Apagado** hasta el siguiente intento | 1, 2, 5, 10 y cada 10 min | «Sin conexión» |
| Disponible, sin internet, app en segundo plano | **Apagado** | No | «Sin conexión: los clientes pueden dejar de verte» |
| Sin internet, con la app a la vista | Igual que con internet: ve dónde está | No | «Sin conexión» |
| Sin internet, yendo a recoger o con el cliente a bordo (4 h como mucho), también en segundo plano | Igual que con internet: avanza por la ruta | No, esperan | «Sin conexión» |
| Vuelve internet | Una lectura nueva | Uno | «Estás disponible» |

- Android **avisa** a la app de los cambios de red: no se pregunta cada rato.
- Tener los datos activados no asegura que haya internet (sin saldo, sin cobertura). Si el envío falla, también se
  pausa y se reintenta a los 1, 2, 5 y 10 min, y luego cada 10 min.
  Si Android comprueba que ya se llega a internet, se intenta sin esperar.
- La notificación lleva un botón «Dejar de estar disponible». **Funciona sin red**: el teléfono para al momento y el
  servidor se entera cuando vuelva la conexión, aunque se cierre la app antes.
- Se para también al salir de la sesión y si la licencia deja de valer.
- «Yendo a recoger» son los 45 min antes y después de la hora de recogida: la app no sabe cuándo monta el cliente, y así
  el ritmo rápido se acaba solo.

**Permisos**

| Permiso | Se le pide al usuario | Para qué |
|---|---|---|
| Ubicación «mientras se usa la app» | Sí (ya se pide) | Basta en segundo plano si el servicio empieza con la app a la vista |
| Notificaciones (Android 13 o más) | Sí, al activar «Disponible» por primera vez | Ver el aviso fijo; si lo niega, el servicio funciona igual |
| `FOREGROUND_SERVICE` y `FOREGROUND_SERVICE_LOCATION` | No | Declarar el servicio |
| `ACCESS_NETWORK_STATE` | No | Saber si hay red |
| `WAKE_LOCK` | No | Que el teléfono no se duerma a mitad de un envío (1 min como mucho cada vez) |
| `RECEIVE_BOOT_COMPLETED` | No | Volver a poner «Avisarme antes» de una actividad al encender el teléfono |
| `USE_EXACT_ALARM` (Android 13 o más) y `SCHEDULE_EXACT_ALARM` (12 y 12L) | No | Que «Avisarme antes» suene a su hora. Google Play restringe `USE_EXACT_ALARM` a despertadores y calendarios; no afecta a GitHub ni a Apklis |
| Ubicación «todo el tiempo» | **No se pide** | Solo haría falta para arrancar con la app cerrada |

La notificación se explica antes de pedir su permiso, una sola vez.

Consecuencia: tras reiniciar el teléfono, el conductor tiene que abrir la app para volver a compartir su posición.

**Diseño técnico**

| Pieza | Qué hace |
|---|---|
| `Turno` (`lib/features/inicio/turno.dart`) | Decide cuándo leer, enviar, preguntar y parar. Dart puro, sobre `RitmoEnvio` |
| `CompartirPosicion` | Hace lo que dice `Turno`: GPS, envío, servicio y alarma |
| `ServicioTurno` (Dart y Kotlin) | Mantiene viva la app; avisa de la red, los botones y la hora. No decide nada |
| `MainActivity` | Conserva el motor de Flutter si se quita la app de recientes con el servicio en marcha |

- **Un solo Dart.** Todo corre en el isolate de la app: la sesión de Supabase se renueva en un único sitio. Dos la
  renovarían a la vez y la cerrarían. Por eso el motor sobrevive a la pantalla, en vez de abrir otro.
- **El servicio es propio (Kotlin)**, sin dependencias nuevas. El de `geolocator_android` 5.3.1 se cierra al cancelar la
  lectura, y Android no deja abrir uno de ubicación desde segundo plano. `flutter_foreground_task` 11.0.3 sí aguanta con
  el GPS apagado y admite el tipo `location`, pero (visto en su código):
  - siempre crea un segundo motor de Flutter, con su memoria y todos los plugins otra vez;
  - su bloqueo de CPU es todo o nada: no se puede soltar sin red, justo cuando no hay que gastar;
  - tras matar Android el proceso, lo relanza sin la app: quedaría «Estás disponible» sin nadie enviando;
  - añade el permiso de arrancar con el teléfono, que aquí no hace falta.
- **Android 14 y 15:** el tipo `location` no tiene límite de horas (sí `dataSync`). Solo se puede empezar con la app a la
  vista; si falla, se reintenta al volver a ella. Si Android mata el proceso, no se relanza.
- **Con el teléfono dormido** no corren los relojes de Dart: despiertan la lectura de cada minuto y una alarma inexacta
  (`setAndAllowWhileIdle`), que puede llegar unos minutos tarde.
- Al irse la pantalla, geolocator corta la lectura sin avisar: `CompartirPosicion` la vuelve a abrir.
- **La posición no se lee con geolocator** (22-12-2026), sino con `CanalGps.kt`, también de los servicios de Google.
  geolocator 5.3.1 comprueba antes los ajustes (`checkLocationSettings`): con el Wi-Fi apagado, Google tapa la app con
  «Precisión de la ubicación… Búsqueda de Wi-Fi» y, sin pantalla, la lectura falla como si la ubicación estuviera
  apagada. Ahora se lee con lo que haya (GPS y, si el usuario ya activó esa opción, antenas).
  - Se descartó `forceLocationManager`: en Android 11 solo usa el GPS, sin combinarlo con antenas. Queda para teléfonos
    sin servicios de Google.
  - Si en 20 s no hay lectura, vale la última conocida de hace 30 min como mucho; si no, se sigue buscando (abajo).
  - El permiso solo se pide por un toque del usuario, nunca al abrir ni al volver a la app.
  - geolocator sigue llevando los permisos y saber si la ubicación está apagada: eso no abre ningún cuadro.

**También cambian:** el inicio del conductor (P10: estado «sin conexión» y permiso que falta), la política de privacidad
y el texto que explica el permiso antes de pedirlo.

**Riesgo:** MIUI y otras marcas cierran servicios para ahorrar batería. Al volver a abrir la app se detecta, y P10 lo
explica y abre los ajustes de la app, donde está el de batería. No hay garantía de que funcione igual en todas las marcas.

**Provisional:** tras 12 h seguidas disponible se pregunta «¿Sigues trabajando?»; sin respuesta en 15 min, se desactiva.

**Cómo se prueba (V3, en el Redmi):** 1 h con la pantalla apagada; modo avión 10 min y vuelta; datos activos sin
internet; notificaciones negadas; quitar la app de recientes; y gasto de batería y datos con y sin conexión.

## GPS sin internet, sin Wi-Fi y sin Google

Requisito del usuario (23-12-2026): el GPS debe funcionar «sin datos ni wifi, ni nada».

- **«Ubicarme bajo techo»** (23-12-2026), siempre opcional: sale solo si se está buscando, no llegan satélites, hay internet,
  hay servicios de Google y la «Precisión de ubicación» está apagada. Abre el cuadro oficial de Google (`checkLocationSettings`)
  **solo al tocarlo**, nunca al abrir ni al volver; si dice que no, no se ofrece más en esa sesión. Usa internet y Google recibe
  las redes cercanas; la posición por redes trae más error y se trata como un GPS impreciso. Sin ella nada cambia.
- **Dos fuentes a la vez** (`_Fuentes`): Google y el GPS directo de Android (`LocationManager.GPS_PROVIDER`), que solo necesita
  los satélites. Vale la primera que llegue y se apagan las dos. Si Google falta, es viejo o no contesta en 2 s, queda el directo.
  Al seguir al conductor o a «Tú» manda Google; si se calla 30 s más de lo que toca, se enciende también el directo.
- **Primera vez sin ayuda de internet:** el teléfono baja del propio satélite dónde está cada uno. Son unos 30 s seguidos con
  buena señal, y minutos si se corta o hay techo. Por eso `BusquedaGps` no apaga a los 20 s:
  - la pantalla sigue con lo que tenga (punto confirmado, elegir en el mapa) y dice «Buscando tu ubicación…»;
  - hay **una sola escucha** para toda la app, y la posición se aplica sola al llegar, sin pisar lo elegido a mano;
  - a los 3 min solo cambia el consejo (aire libre o elegir en el mapa): se sigue buscando;
  - se apaga al llegar la posición, al salir de la app, al cerrar la sesión o con «Cancelar» (conductor). Al volver a la app, sigue.
- **Gasto (razonado, sin medir):** solo se busca con la app a la vista, cuando la pantalla ya gasta más que el GPS. Un receptor
  buscando suele gastar entre 30 y 100 mA: 10 min serían 5-17 mAh, menos del 0,5 % de una batería de 4000 mAh. Parar y volver a empezar cada
  20 s gastaría lo mismo y no acabaría nunca, porque se pierde lo bajado del satélite.
- **Al llegar sin red** el mapa se centra, y la calle, la distancia y el camino salen del teléfono. La posición se guarda en él: la
  próxima vez el mapa abre ahí. Nada espera a internet.
- **Sin posición:** el mapa abre en el punto que confirmó el usuario («Tu punto», no «Tú»), si no donde estuvo la última vez, si no en
  su ciudad y, si no, en Cuba. Se guarda por usuario y se borra al salir de la cuenta.

### Que se vea que busca, y no confundir «Tu punto» con el GPS (23-12-2026)

- **Botón de ubicarse** (`BotonUbicarse`): anillo de carga desde el primer segundo, haya red o no y con cualquier tarjeta
  abierta. Va en su propia capa: al girar no repinta el mapa. Tocarlo lee el GPS otra vez; no gasta datos.
- **Señal de los satélites** (`SenalGps`, canal `gps/senal`): `GnssStatus` y el aviso de Android de que se enciende o se apaga la
  ubicación. Solo se escucha mientras se busca, no enciende el GPS y no gasta datos. Con 1 min sin ver ninguno se dice que ahí no
  llega la señal. Apagar la ubicación a mitad ya no acaba la búsqueda: Android guarda la petición y sigue al encenderla.
- **Un punto confirmado vale 3 h** (`PuntoConfirmado.vale`) sin preguntar: es menos de lo que se tarda en llegar a otra provincia
  lejana, y en la misma mañana no se repite la pregunta. Después, el inicio pregunta «¿Sigues en…?» y el pedido no sale con esa
  recogida sin confirmarla. Contestar «Sí» no consulta nada.
- **La ciudad la dice el GPS** (`CiudadGps`), porque clientes y conductores se emparejan por ella. Sale del índice del teléfono, sin
  datos; solo donde no la sabe (el campo) se pregunta a Nominatim (alrededor de 1 KB), una vez cada 3 km y, si falla, no antes de
  10 min. El turno del conductor nunca pregunta, y con un cliente no la cambia. Cambiarla es una escritura del perfil y una consulta
  de cercanos, ya en la nueva. Sin red queda en el teléfono y se sube al volver (`EsperaRed`).
- **«Estoy aquí»** (al tocar el mapa) usa ese mismo punto confirmado y vale sin internet: la calle y la ciudad salen del teléfono.
  Con red cuesta una consulta de cercanos y, si cambia la ciudad, una escritura del perfil; «Deshacer» cuesta lo mismo. Solo sale
  sin GPS o con uno flojo, y nunca con un pedido abierto ni un viaje acordado. El conductor tiene el suyo:
- **«Decir dónde estoy», del conductor** (30-12-2026): desde el primer segundo de búsqueda, sin esperar los 20 s. El GPS sigue encendido y corrige
  el punto con la primera lectura buena, o con una mala que diga seguro que está lejos (la regla de `CorreccionUbicacion`).
  - Un corte de red no lo borra (una lectura del GPS sí caduca), y queda en el teléfono para cuando se reabra la app.
  - Se repite cada 10 min como cualquier posición: no gasta más. Al cliente le cuesta unos 12 bytes en cada mapa, oferta o posición en vivo de quien lo puso y, en los demás,
    solo el nombre de una columna vacía en las ofertas.
  - A las 3 h se le pregunta «¿Sigues aquí?», y también con 20 min con red y sin posición. Sin respuesta en 10 min deja de estar disponible. Con la app
    escondida sale en la notificación, con «Sigo aquí». En un viaje no se pregunta.
- **Aviso para mejorar la ubicación** (30-12-2026): una tira en el inicio si la «Precisión de ubicación» está apagada (y hay Google e internet) o, para
  el conductor, si lo está la ubicación entera; al cliente eso ya se lo dice el mapa. Se mira al abrir y al volver, sin gastar datos. Cerrada, no vuelve en
  7 días. No sale en un viaje, buscando la posición ni con novedades.
- **«Tu pedido» empieza en la posición del inicio** si tiene menos de 5 min, y la afina por detrás.
- **Datos de ayuda de los satélites: descartado.** Se miró pedirlos con `LocationManager.sendExtraCommand` (`force_psds_injection`,
  `force_time_injection`) cuando hay red, para que la primera posición sin ella llegue antes. La referencia de Android solo dice que
  «manda órdenes a un proveedor»: esas no están documentadas, y en el código de Android 14 dependen de que el chip las admita y no
  dicen si sirvieron. Además, Android ya baja esos datos solo cuando el chip los pide y hay red. No es seguro que ayude, y sería
  gasto sin poder comprobarlo.

## Mapa y pantallas

1. **El inicio se abre con el mapa** (22-12-2026; antes, primero el texto). Va dentro del APK y no gasta datos; sí memoria y
   algo de batería mientras se dibuja (sin medir en el Redmi). «Lista» deja solo las filas y la app lo recuerda:
   quien ya había cerrado el mapa lo sigue viendo cerrado. Mapa y lista salen de la misma consulta.
2. El mapa va dentro del APK ([11](11-mapa-de-cuba.md)): abrirlo y moverlo no gasta datos.
3. Confirmar la ubicación enseña el punto en el mapa del teléfono y se puede escribir la calle: ninguna de las dos cosas gasta
   datos. Solo saber la ciudad pide una consulta pequeña, y no se hace con el mapa alejado.
4. Sin consultas repetidas: los transportes cercanos se piden al abrir, al volver a la app, al tocar «Actualizar» y, si falló por la red, una
   vez cuando vuelve. Con el mapa a la vista, además, una por minuto, hasta 5 min sin tocar la pantalla. Con la lista, nunca. Filtrar por distancia o tipo no pide nada.
5. Conexión en vivo (Realtime) solo con la pantalla de ofertas o de solicitudes delante. Con la app cerrada, el push (7.1, por Firebase) está hecho y
   **apagado** hasta probarlo por la red cubana: mientras, «Te eligió a ti» solo llega con la app delante, porque en segundo plano el canal está
   cerrado.
   Si no conecta, se reintenta con espera creciente (5 s a 1 min). Mientras, las ofertas se consultan cada 20 s y, tras
   seis consultas sin novedad, cada 40 s.
6. Foto de perfil: iniciales por defecto; la foto se baja una vez y pequeña.

## Qué se gasta al abrir la app

Medido en el Redmi (22-12-2026): 33–34 KB como cliente. Casi todo es envoltorio, no datos:

| Parte | Bytes | Cómo se sabe |
|---|---|---|
| Abrir una conexión cifrada | 3,3 KB bajan y 1,6 KB suben | Medido con `openssl s_client` (TLS 1.3) |
| Cabeceras de cada respuesta | 0,9–1,0 KB, sin comprimir | Medido con `curl` |
| Cabeceras de cada petición con sesión | unos 2 KB: el token va entero cada vez. Sin él ni la clave son 0,2 KB | Estimado; los 0,2 KB, medidos en la PC |
| Datos | Pocos cientos de bytes; Supabase los comprime con gzip | Medido: 610 → 277 bytes |

Por eso se ahorra **quitando peticiones y conexiones**, no columnas:

- **`abrir_app`**: una llamada en vez de cuatro (arranque, perfil, licencia y pedido en curso). Si el servidor no la tiene, la app
  hace las cuatro de siempre. Lo reparte `Apertura` (`lib/core/red/apertura.dart`).
- **Una conexión mientras baste**: la segunda solo se abre si la primera lleva 1,5 s ocupada.
- **La conexión se guarda 90 s sin usarse**, más que el minuto entre dos consultas del mapa: con 60 s se abriría otra cada vez.
  Si la red falla o cambia se suelta: por una conexión de la red anterior se esperaría hasta 30 s sin respuesta.
- **La posición del cliente** solo se manda al abrir si se alejó 300 m o pasó un día: al pedir va siempre la de ese momento.
- **Las fichas** se piden cuando una pantalla las enseña, y solo las que faltan. Sus números, al abrir una: dos peticiones la primera
  vez y una si se repite en la hora; en memoria duran 10 min y nunca se guardan.

Con esto se espera bajar de 6 peticiones y 2 conexiones a 2 y 1: unos 15–20 KB. **Es una estimación**, sin medir en el Redmi. Si la
sesión caducó (dura una hora), renovarla añade otra petición.

Como **conductor disponible** se midieron 31,4–35,7 KB, con cinco peticiones: `abrir_app`, `viaje_actual`, `mi_dia`,
`solicitudes_cercanas` y `enviar_posicion`. Desde `20261223010000_abrir_conductor.sql` las tres del medio van dentro de `abrir_app`:

| Al abrir | Peticiones | Previsión (**sin medir**) |
|---|---|---|
| Lo normal | 2: `abrir_app` y `enviar_posicion` | 22–27 KB |
| Con un viaje, o con una oferta sin contestar | 3: también `viaje_actual` | 25–30 KB |
| Sin posición reciente, o a más de 1 km de la última | 3: también `solicitudes_cercanas`, tras mandar la posición | 25–30 KB |
| Las dos cosas | 4 | 28–33 KB: puede pasarse del tope |

`enviar_posicion` va aparte porque espera al GPS y no debe retrasar la apertura. No hay más peticiones repetidas: el canal en vivo
se abre una vez y la licencia y el perfil ya salían de `abrir_app`.

### Token más corto (O2, activo)

Activado el 30-12-2026 a las 20:13 en el panel, con permiso de Josué.

El token de sesión es la mayor parte de cada petición, y casi la mitad son datos de Google repetidos (nombre, foto y correo) que nadie
lee de ahí. Calculado con un token inventado de la misma forma, para un nombre y un correo corrientes:

| | Hoy | Con `token_corto` |
|---|---|---|
| Token | 1.400 bytes (1.307 con nombre y foto cortos, 1.600 con largos) | 603 (588–626) |
| Petición entera, sin el cuerpo | unos 1.870 | unos 1.070: un 43 % menos |
| Abrir como cliente, 2 peticiones | | 1,6 KB menos |
| Abrir como conductor, 2 peticiones y el canal en vivo | | 2,4 KB menos |

Es un cálculo, no una medida en el Redmi. El token de un administrador queda en unos 640 bytes.

- **Quién usaba lo que se quita:** nadie. El nombre y la foto salen del usuario que devuelve el servidor al entrar y al renovar, que se guarda
  aparte del token; la app Admin hace igual. La base solo mira quién es (`auth.uid()`) y `app_metadata.rol` (`es_admin()`), que se queda.
- **Función:** `token_corto`, en `20261223020000_token_corto.sql`. Aplicar la migración no cambia nada: hay que activar el gancho.
- **Activar:** en el panel de Supabase, Authentication > Hooks > Custom Access Token, tipo Postgres, esquema `public`, función
  `token_corto`. Está en el plan gratis. Las sesiones abiertas siguen y reciben el token corto al renovarse, en una hora como mucho.
- **Si la función falla o tarda más de 2 s**, nadie puede entrar ni renovar su sesión, tampoco en la app Admin. Quien ya estaba dentro no se
  sale: sigue hasta que caduca su token y después ve «Sin conexión» hasta que se arregle.
- **Volver atrás:** desactivar el gancho en el mismo sitio; vale para los tokens siguientes. La función se borra **después**, nunca antes.
- **Reglas:** no borrar ni renombrar la función con el gancho puesto. Si un permiso nuevo va en `app_metadata`, hay que añadirlo a la función.
  Al activarlo, ponerlo también en `supabase/config.toml` (`[auth.hook.custom_access_token]`): si no, subir ese archivo podría quitarlo.

Documentación oficial, consultada el 22-12-2026:
[Custom Access Token](https://supabase.com/docs/guides/auth/auth-hooks/custom-access-token-hook),
[ganchos, planes y límites](https://supabase.com/docs/guides/auth/auth-hooks) y
[campos del token](https://supabase.com/docs/guides/auth/jwt-fields).

**Otra mejora por decidir:** la clave pública de la app es de las antiguas (208 bytes) y también va en cada petición. Las nuevas
(`sb_publishable_…`) son de unos 46: unos 160 bytes menos por petición. Se crean en el panel; sin probar.

## Sin conexión

- Perfil, licencia, viajes y teléfonos de «Mis conductores» se guardan en el teléfono y se abren sin red.
- «Mis conductores» se consulta al abrir la pestaña «Conductores» (como mucho una vez por minuto) y al volver la red
  si falló por eso, nunca en bucle. Lo que el
  servidor ya no devuelve se borra del teléfono, con su número. Sin red no se dice si están disponibles.
- «Mi nivel» se consulta al abrir su pantalla y, al entrar en Perfil, solo si lo guardado tiene más de 6 h.
- La ficha pública del conductor se consulta al abrir su perfil. Apagarla vale al momento y sin red: queda apuntado en el teléfono y se
  manda solo, aunque se cierre la app. Si se pierde la respuesta al encenderla, también se manda apagar.
- Si se cancela o se descarta un pedido y no llega la respuesta, al volver la red se mira una vez qué hay abierto.
- El pedido en curso también se guarda (con sus dos puntos, para poder cambiarlo) hasta que se cierra o se sale de la cuenta. Con el viaje acordado lleva los datos del
  conductor (nombre, teléfono, chapa): sin red hay que poder reconocerlo y llamarlo. Lo mismo, al revés, con los viajes del
  conductor. Sin red se enseña avisando de que puede haber cambiado.
- «Mi día» se consulta al abrir, al terminar un viaje, al volver a la app en otro día y con «Actualizar»; nunca en bucle. Lo
  guardado de ayer no se enseña como si fuera de hoy.
- El mapa de solicitudes usa la misma lista que el inicio y su mismo ritmo (60 s): abrirlo no consulta.
- El viaje del cliente se actualiza por el canal en vivo; sin él, una consulta por minuto con la pantalla delante.
- Ver venir al conductor usa ese mismo canal: cada posición son unos 0,4 KB (359 bytes el mensaje, sin contar el transporte), frente a
  unos 3 KB por consulta. El conductor no manda nada más. Con el canal caído viene en la consulta de cada minuto, y sin red se ve
  lo último con su hora (hasta 2 h).
- La ruta por las calles la da la app de mapas del teléfono, si el conductor la abre; se avisa de que puede gastar datos.
- **Llamar y SMS funcionan sin internet**: son la salida cuando no hay datos.
- Pedir, ofertar y aceptar llevan un identificador creado en el teléfono: reintentar no crea duplicados.
- La licencia tiene 72 h de gracia sin red. El servidor sigue mandando.

## Presupuesto (objetivos; se miden en el teléfono al cerrar cada fase)

| Uso | Objetivo |
|---|---|
| Abrir la app con sesión iniciada, sin mapa | ≤ 30 KB |
| Un viaje entero del cliente, sin mapa | ≤ 100 KB |
| Conductor disponible 8 h | ≤ 1,5 MB |

Son metas, no medidas: con la ola 8 encendida se miden en la tarea 8I1, pendiente. Se comprueban con el contador de datos por aplicación de Android.

## Contar «Llamar» y «SMS»

Los toques se apuntan en el teléfono y van detrás de la primera respuesta del servidor que llega, cuando la red queda libre: por la
misma conexión, sin abrir otra. Sin toques pendientes, abrir la app es igual que antes.

Medido en las pruebas (GitHub Actions, 23-12-2026, sin cifrado, con un token de 1.400 bytes y la clave de 208), lo que **sube** de más:

| Toques pendientes | Petición `registrar_contactos` |
|---|---|
| 0 | Ninguna |
| 1 | unos 1,96 KB (1.849 de cabeceras + 115 de cuerpo) |
| 10 | unos 2,85 KB |
| 50 | unos 6,8 KB |

Baja la respuesta vacía: alrededor de 1 KB de cabeceras (sin medir aquí; lo de arriba, «Qué se gasta al abrir la app»).
