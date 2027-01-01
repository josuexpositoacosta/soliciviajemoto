# 03 · Datos

## Tablas

| Tabla | Campos principales |
|---|---|
| `perfiles` | `id` (= usuario de Auth), `nombre`, `email`, `foto_url`, `telefono` (**obligatorio para conductores**), `rol` (cliente · conductor · admin), `ciudad`, `ubicacion` (geography Point), `ubicacion_en`, `disponible` (conductor), `telefono_visible` (consentimiento del conductor), `registro_completo`, `registrado_en`, `creado_en` |
| `vehiculos` | `conductor_id` (uno por conductor), `tipo` (moto · motocarro · bicitaxi · auto · furgoneta · otro), `marca`, `chapa` (en mayúsculas; opcional en bicitaxi y otro), `color`, `plazas` |
| `solicitudes` | `id`, `cliente_id`, `origen` (Point), `punto_referencia`, `hora_recogida`, `destino` (Point, opcional), `destino_texto`, `ciudad`, `estado` (abierta · asignada · caducada · cancelada · completada), `oferta_aceptada_id`, `conductor_id`, `creada_en`, `caduca_en` (= creada + 30 min), `archivada_en` |
| `ofertas` | `id`, `solicitud_id`, `conductor_id`, `precio`, `distancia_m`, `estado` (enviada · aceptada · rechazada · retirada), `creada_en` |
| `licencias` | `id`, `usuario_id` (**único**), `dispositivo_id` (**único**: una licencia = un teléfono), `tipo` (prueba · suscripción), `estado` (activa · desactivada · caducada), `desde`, `hasta`, `conductor_desde`, `sin_prueba`, `causa`, `motivo_desactivacion`, `notas` |
| `dispositivos` | `id`, `usuario_id`, `instalacion_id`, `modelo`, `version_app`, `token_push` (sin usar: ver [avisos](#avisos-con-la-app-cerrada-71)), `primer_acceso`, `ultimo_acceso` |
| `ajustes`, `ajustes_cambios` | Una fila con lo que se cambia desde la app de control, y quién y cuándo lo cambió |
| `telefonos_usados`, `revisiones` | Resumen con clave de los números con los que ya entró un conductor, y lo que hay «Por revisar» |
| `contactos` | Toques en «Llamar» o «SMS»: `cliente_id`, `conductor_id`, `medio`, `en`, `dia`. Uno por cliente, conductor y día |
| `eventos_uso` | `id`, `usuario_id`, `dispositivo_id`, `tipo` (inicio · solicitud · oferta · aceptación · llamada…), `ubicacion`, `momento` |

`licencias`, `dispositivos` y `eventos_uso` alimentan la app de control. Las tablas del pago y de la ola 8 están en `supabase/migrations/`; sus reglas, en [17](17-ola-8.md).

## Alta (registro completo)

- La app solo escribe en `perfiles` las columnas seguras (`nombre`, `foto_url`, `telefono`, `ciudad`, `ubicacion`,
  `ubicacion_en`, `disponible`). Tipo de usuario, consentimiento y transporte se guardan con
  **`completar_registro(rol, telefono, telefono_visible, marca, chapa, color, tipo, plazas)`**, que lo valida todo junto y marca
  `registro_completo`. Se puede volver a llamar para corregir; deja al conductor no disponible.
- **Un conductor solo puede estar disponible** con teléfono visible para sus clientes y transporte registrado (lo comprueba
  un disparador en el servidor, no solo la app).

## Cómo se emparejan: los más cercanos

1. Al abrir la app se toma el GPS y se guarda en `perfiles.ubicacion`; con geocodificación inversa se rellena `ciudad`, que es solo un texto para enseñar, para buscar por nombre y para los filtros de control. El usuario puede **confirmar o corregir** la ubicación (diagrama: «Confirmar» / «Modificar ubicación»).
2. El conductor **disponible** actualiza su posición según [09-ahorro-de-datos.md](09-ahorro-de-datos.md).
3. Al crear el cliente una solicitud, la ven en su lista los conductores **disponibles** con ese transporte, con licencia activa y
   posición de los últimos 30 min, hasta el límite (`solicitudes_cercanas()`), ordenada por cercanía.
   **Decide la distancia, no el nombre de la ciudad:** a 500 m uno puede ser de «Velasco» y otro de «Gibara». Quien ve un pedido puede darle precio.
   **El límite** es uno para todas las reglas, `privado.metros_de_cerca()`: **10 km**, y se cambia en control de 5 a 50 (Funciones → «Hasta dónde llega un pedido», `cer_km`).
   `solicitudes_cercanas()`, `enviar_oferta()` y el conductor elegido le suman los km de su nivel; `transportes_en_mapa()` y los que se cuentan al pedir, no.
4. Con la app cerrada solo se avisa al conductor que el cliente eligió, y solo con los [avisos](#avisos-con-la-app-cerrada-71) encendidos.
5. El cliente ve las ofertas con el precio **y la distancia** del conductor.

Índices: GiST sobre `perfiles.ubicacion` y `solicitudes.origen`.

**Mapa del cliente (P05):** `transportes_en_mapa()` devuelve la posición redondeada a ~100 m, la distancia, el tipo y
hace cuántos minutos se vio, sin id de cuenta ni nombre. Contrato completo al final de este documento.

## Uso (para la app Admin)

- En cada arranque, `registrar_inicio(instalacion_id, modelo, version_app)` da de alta o actualiza el teléfono en
  `dispositivos` (`instalacion_id` es un resumen del identificador que Android da a esta app: al reinstalar es el
  mismo, y cambia al restaurar el teléfono de fábrica o al cambiar la firma del APK; decidido el 23-12-2026) y
  apunta un evento `inicio` en `eventos_uso`.
- El usuario ve sus teléfonos; los eventos solo los ve el admin. Nadie escribe en esas tablas directamente.

## Reglas de negocio

- **Caducidad:** una solicitud abierta caduca a los **30 minutos** sin aceptar (tarea programada o comprobación al leer).
- **Aceptar:** al aceptar una oferta, el resto pasan solas a `rechazada` y la solicitud a `asignada` (en una sola transacción).
- **Datos cruzados:** solo entonces cada parte ve los datos de la otra (nombre, teléfono, chapa, color, marca; hora y punto de recogida).
- **Archivo:** al terminar o caducar, las solicitudes se archivan **12 meses** y después [se borran](#limpieza-por-plazos-44). El cliente conserva acceso a los datos y al **teléfono** de los conductores con los que tuvo un viaje asignado, para llamarlos otro día.
- **Licencias, cobro y versión:** las reglas y sus funciones están en [15](15-control-cobro-y-ayuda.md#contrato-con-el-servidor).
- **Una licencia, un teléfono** (solo conductores)**:** al entrar desde otro teléfono, la licencia no se traslada sola; el admin la cambia de dispositivo (o el usuario pide el cambio).

## Transporte y última ubicación (ola 1)

Contrato que siguen las dos apps:

- `rol_usuario`: `cliente` · `conductor`.
- `tipo_transporte`: `moto` · `motocarro` · `bicitaxi` · `auto` · `furgoneta` · `otro`.
- `vehiculos`: `conductor_id`, `tipo`, `marca`, `chapa` (opcional en bicitaxi y otro), `color`, `plazas`.
- `completar_registro(p_rol, p_telefono, p_telefono_visible, p_marca, p_chapa, p_color, p_tipo, p_plazas)`.
- `enviar_posicion(p_lat, p_lon)`: guarda la última posición y no devuelve nada. Si va a recoger a alguien, se la manda a ese cliente
  (evento `posicion`).
- `enviar_posicion_a_mano(p_lat, p_lon)`: lo mismo con el punto que puso en el mapa. Ver [El punto puesto a mano](#el-punto-puesto-a-mano).
- `transportes_en_mapa(p_ubicacion, p_ciudad, p_tipo, p_radio)` → `lat`, `lon`, `distancia_m`, `tipo`, `hace_min`, `ficha` y, solo en quien puede recibir un domicilio y con la función encendida, `dom`; `mano`, solo en quien puso su punto. Es la que
  llama la app (`p_radio` y `ficha`: [ola 2c](#conductores-cerca-ola-2c)). Distancia, radio y orden salen de la posición **ya redondeada** a ~100 m, y `distancia_m` va a 100 m:
  con la exacta se podría deducir dónde está un conductor consultando desde varios puntos.
  `p_ciudad` se sigue mandando, pero ya no cuenta.
- `conductores_cercanos(p_ubicacion, p_ciudad, p_tipo, p_minimo, p_limite)` → `conductor_id`, `distancia_m`, `hace_min`.
  **Interna**: la app no puede llamarla; solo la usan funciones `security definer` del servidor.
- `p_tipo` vacío = cualquiera. Orden: primero los de hasta 12 min, luego hasta 30 min; dentro de cada grupo, por distancia.

### El punto puesto a mano

- Solo un conductor con sesión. Queda marcado en `perfiles.ubicacion_a_mano` y el cliente lo ve en la ficha (`mano`), en su precio (`a_mano`) y
  mientras viene a recogerle (`mano`, en `conductor_en` y en el aviso `posicion`), que solo viajan cuando es que sí.
  `enviar_posicion` no cambia para las apps instaladas: con un punto distinto quita la marca.
- **No puede estar muy lejos** de su última posición: 3 km y uno más por cada minuto que haya pasado. Si no, `23514` con `detail` `lejos`.
  Sin última posición se acepta.
- Los ajustes son la función sin interruptor `ubicacion`: `ubi_km`, `ubi_km_min`, `ubi_horas`, `ubi_sin_gps`, `ubi_espera` y `ubi_aviso`. Los
  cuatro últimos llegan al teléfono.

## Pedidos y ofertas (ola 2)

Contrato que siguen la base y la app. Todo se escribe con funciones; las tablas no admiten escritura directa.

- `solicitudes`: `id` (lo crea el teléfono), `cliente_id`, `origen`, `ciudad`, `punto_referencia`, `destino_texto`, `destino`
  (opcional), `hora_recogida` (vacía = ahora), `tipo` (vacío = cualquiera), `nota`, `estado`, `caduca_en`, `conductor_id`,
  `oferta_aceptada_id`, `recogida_en` (fijada al aceptar), `creada_en`, `cerrada_en`,
  `cancelada_por` (cliente · conductor), `llegada_en` (cuándo dijo el conductor que llegó). Un cliente tiene como mucho una abierta.
- `ofertas`: `id` (lo crea el teléfono), `solicitud_id`, `conductor_id`, `precio`, `moneda`, `llega_min`, `distancia_m`,
  `estado`, `creada_en`. Una enviada por conductor y solicitud.

| Función | Quién | Qué hace |
|---|---|---|
| `pedir_viaje(p_id, p_lat, p_lon, p_ciudad, p_referencia, p_destino, p_destino_lat, p_destino_lon, p_hora, p_tipo, p_nota, p_ficha)` | Cliente | Crea la solicitud. Devuelve `id`, `caduca_en`, `conductores_cerca`, `preferente_hasta` ([ola 2c](#conductores-cerca-ola-2c)) |
| `solicitudes_cercanas()` | Conductor | Abiertas para su transporte, cerca de su última posición: la ciudad (en `referencia`), hora, distancia, `caduca_en`, su oferta si la hizo, y la recogida y el destino **redondeados a ~150 m** |
| `enviar_oferta(p_id, p_solicitud, p_precio, p_moneda, p_llega_min)` | Conductor | Envía su oferta o, con un `id` nuevo, cambia la que tenía (la vieja queda retirada). Devuelve `id`, `estado` |
| `retirar_oferta(p_id)` | Conductor | La retira si no está aceptada |
| `ofertas_recibidas(p_solicitud)` | Cliente | Precio, moneda, `llega_min`, distancia, nombre, tipo, marca y color. Sin teléfono ni chapa |
| `aceptar_oferta(p_id)` | Cliente | En una transacción: asigna, y rechaza las demás. Devuelve el viaje, como `viaje_actual()` |
| `rechazar_ofertas(p_solicitud, p_ofertas)` | Cliente | Rechaza las enviadas de la lista `p_ofertas` (las que vio); sin lista, todas. La solicitud sigue abierta |
| `cancelar_solicitud(p_id)` | Cliente | Cancela si está abierta o asignada |
| `viaje_actual()` | Los dos | Los viajes asignados con los datos cruzados (teléfono, chapa, recogida exacta); el primero es el que toca. El teléfono del cliente, hasta 12 h después de la recogida |
| `ya_llegue(p_id)` | Conductor asignado | Dice que está en la recogida: guarda la hora, avisa al cliente y la devuelve. Repetirla no la cambia ni avisa otra vez. Con la recogida a más de 2 h da `23514` |
| `terminar_viaje(p_id)` | Los dos | Pasa a completada y avisa a la otra parte |
| `cancelar_viaje(p_id)` | Conductor asignado | Cancela el viaje asignado. No reabre el pedido: el cliente pide otro |
| `mi_dia()` | Conductor | Viajes terminados y lo acordado en ellos, hoy y esta semana: una fila por moneda. Vacía si no hay |

Reglas:
- **Reintentar no duplica:** repetir `pedir_viaje`, `enviar_oferta` o `aceptar_oferta` con el mismo `id` devuelve lo mismo.
  Un `id` de otra persona se rechaza sin decir de quién es.
- Antes de aceptar, distancias redondeadas a 100 m y ni teléfono, ni chapa, ni punto exacto, ni nada de lo que escribió el cliente ([viaje seguro](#viaje-seguro-n1)).
- **Recogida aproximada:** el servidor la pone en una cuadrícula fija de 0,0015° (~150 m). El mismo sitio da siempre el mismo
  punto, y la distancia, el límite y la de la oferta se miden hasta ese punto: repetir la consulta o moverse no deja
  afinar el exacto. El destino va igual, porque puede ser la casa del cliente.
- **«Hoy» y «esta semana»** (desde el lunes) son los de Cuba (`America/Havana`), sin mirar la hora del teléfono.
- Pedir, ofertar y aceptar exigen licencia activa. El conductor debe estar disponible para ofertar.
- Dos aceptaciones a la vez: gana una; la otra recibe un error claro.
- Un conductor no puede quedar asignado a dos viajes con menos de 45 min entre recogidas (valor provisional).
- Una solicitud pasada de `caduca_en` cuenta como caducada aunque la tarea programada aún no la haya marcado.
- El precio no se cambia con el mismo `id` (da error): así el cliente nunca acepta uno que no vio.
- `solicitudes_cercanas()` sale vacía si el conductor no está disponible, no tiene licencia activa o su posición tiene más
  de 30 min. Llega hasta [el límite](#cómo-se-emparejan-los-más-cercanos). Para ofertar valen las mismas condiciones.
- Topes: listas de 30; referencia y destino 160 letras, nota 200; precio hasta 10 000 000 y moneda de 3 letras; llegada
  0–240 min; hora de recogida hasta 7 días; 10 pedidos por hora y cliente; 10 ofertas por conductor y solicitud.
- Lectura directa: el cliente lee sus `solicitudes` y el conductor sus `ofertas`; nada del otro.

Columnas que devuelven:

| Función | Columnas |
|---|---|
| `solicitudes_cercanas` | `id`, `referencia`, `destino`, `hora_recogida`, `nota`, `distancia_m`, `caduca_en`, `oferta_id`, `oferta_estado`, `precio`, `moneda`, `llega_min`, `lat`, `lon`, `destino_lat`, `destino_lon` (estos dos, vacíos si no marcó el destino), `para_ti` (el cliente le eligió a él), `ventaja_s` (segundos que le quedan para verla él solo; vacío si no le eligieron) |
| `ofertas_recibidas` | `id`, `precio`, `moneda`, `llega_min`, `distancia_m`, `nombre`, `tipo`, `marca`, `color` |
| `viaje_actual`, `aceptar_oferta` | `id` (de la solicitud), `estado`, `soy_conductor`, `nombre`, `telefono`, `tipo`, `marca`, `color`, `chapa` (los cuatro últimos, solo al cliente), `precio`, `moneda`, `llega_min`, `recogida_en`, `lat`, `lon`, `referencia`, `destino`, `destino_lat`, `destino_lon`, `nota`, `llegada_en` |
| `mi_dia` | `moneda`, `viajes_hoy`, `ganado_hoy`, `viajes_semana`, `ganado_semana` |

Códigos de error: `PT404` no existe o no es tuyo · `PT409` el estado ya no lo permite · `23514` dato no válido o regla sin
cumplir (licencia, disponible) · `42501` falta entrar. El mensaje se puede enseñar tal cual.

**Avisos en vivo:** canales privados; cada uno solo escucha los suyos. Todos llevan `{"solicitud": "<id>"}`; `posicion` lleva además `lat`, `lon` y, si la puso a mano, `mano`.

| Canal | Evento | Cuándo | La app pide |
|---|---|---|---|
| `cliente:<id del usuario>` | `ofertas` | Un conductor envía, cambia o retira una oferta | `ofertas_recibidas()` |
| `cliente:<id del usuario>` | `viaje` | El conductor llega, termina o cancela el viaje | Su fila de `solicitudes` (`estado`, `cancelada_por`, `llegada_en`) |
| `cliente:<id del usuario>` | `posicion` | Su conductor viene y manda su posición | Nada: viene dentro |
| `conductor:<id del usuario>` | `pedido` | Un cliente le eligió: tiene 1 min de ventaja | `solicitudes_cercanas()` |
| `conductor:<id del usuario>` | `viaje` | Aceptan su oferta, o el cliente cancela o termina el viaje asignado | `viaje_actual()` (si ya no sale, se cerró) |

- A los conductores rechazados no se les avisa, para gastar menos datos: lo ven al refrescar.
- Al suscribirse o reconectar hay que consultar siempre, porque los avisos perdidos no se repiten. Solo con la pantalla
  que los necesita delante.
- Si un aviso falla, la operación queda guardada igual.

**Con la app cerrada (7.1), apagado hasta probarlo en Cuba:** ver [abajo](#avisos-con-la-app-cerrada-71).

**Ver venir al conductor (D9):** `solicitudes?select=…,conductor_en` → `{lat, lon, hace_s}` (segundos, no la hora: el reloj del teléfono
puede ir mal), con `mano` si la puso a mano, o vacío. Solo para el cliente de ese viaje, asignado, sin «Ya llegué», desde 45 min antes de la recogida hasta 12 h
después; nunca una posición de hace más de 30 min. Los 45 min son los de `Cadencia.margenRecogida`: antes, el conductor está con
otros clientes y no viene hacia este. `realtime.messages` guarda los avisos unos días: se borra el anterior de cada cliente, así que no
queda el recorrido.

## Avisos con la app cerrada (7.1)

Por Firebase, con la función `avisos` de control, **apagada de fábrica**. Falta saber si llegan por la red de ETECSA: si no, se quita.

`public.avisar()` → `privado.avisar_telefono()` → `pg_net` (después de confirmar; no hace esperar) → función `enviar-aviso` → Firebase → teléfono.
Si algo de eso falla, el pedido y el aviso en vivo siguen igual.

| Tipo | A quién | Cuándo | Ajuste | Al tocarlo |
|---|---|---|---|---|
| `pedido` | Conductor | Un cliente le eligió | `avi_elegido` | Inicio |
| `viaje` | Conductor | Aceptan su oferta | `avi_elegido` | Inicio, con su viaje |
| `cancelado` | Los dos | El otro canceló un viaje acordado | `avi_cancelado` | Inicio |
| `ayuda` | Conductor | Alguien pide ayuda cerca (los mismos 20 del aviso en vivo) | `avi_ayuda` | La ayuda |
| `pago` | Conductor | Se confirma su pago, por un administrador o solo | `avi_pago` | «Mis pagos» |
| `pago_parte` | Conductor | Su pago se cuenta como una parte: falta dinero y aún no hay días | `avi_pago` | «Mis pagos» |
| `pago_mal` | Conductor | Un administrador rechaza su pago o su aviso de pago, o deshace uno confirmado, y le toca hacer algo | `avi_pago` | «Mis pagos» |
| `precio` | Cliente | Oferta nueva, no al retirarla | `avi_precio` | Las ofertas |
| `llego` | Cliente | «Ya llegué» | `avi_llego` | Su viaje |

- `avi_minutos` (30): lo que espera un aviso a que vuelva internet. Del mismo tipo llega solo el último.
- Los del pago salen de `privado.avisar_pago_decidido()`, al apuntar cada decisión en `pagos_cambios` o `esperas_cambios`: uno por decisión. Juntar
  pagos o repetir la orden no manda otro. `pago_mal` no sale si otro pago confirmado lo tiene al día (un duplicado), ni al rechazar uno mientras
  queda otro suyo por mirar: la misma regla con la que `mi_pago` calla un rechazo. Una app que no conoce el tipo no enseña nada.
- **Por Google pasa solo el tipo** y, con `pago`, el día hasta el que llega el plan. El texto lo pone la app, sin nombres, teléfonos ni sitios. Con la app delante no sale.
- `privado.codigos_aviso`: uno por sesión, que es una cuenta en un teléfono. No lo lee nadie. Se escribe con `apuntar_codigo_aviso(p_codigo)` y se quita
  con `quitar_codigo_aviso()`; se va solo al cerrar la sesión, al borrar la cuenta y cuando Firebase dice que ya no vale (`olvidar_codigos_aviso`, solo
  para la función). Si ese teléfono entra con otra cuenta, pasa a la nueva.
- La app pide el código solo con la función encendida y las notificaciones permitidas, y lo manda una vez: si no cambia, no gasta datos. Al cliente se le
  pide el permiso al tener un pedido abierto.

**Ponerlo en marcha** (nada de esto va en el repositorio):

| Qué | Dónde |
|---|---|
| `google-services.json` con `com.josuexpositoacosta.soliciviajemoto` | En Actions, el secreto `GOOGLE_SERVICES_JSON` con el archivo entero; en la PC, `android/app/google-services.json`. Sin él se compila igual, sin avisos |
| `FIREBASE_CUENTA_SERVICIO`: el JSON de una cuenta de servicio que pueda enviar mensajes | Secretos de las Edge Functions |
| `AVISOS_CLAVE`: una clave larga al azar | Secretos de las Edge Functions, y la misma en Vault como `avisos_clave` |
| La dirección de la función, `https://<ref>.supabase.co/functions/v1/enviar-aviso` | Vault, como `avisos_url` |

Prueba de la función, antes de desplegarla: `deno test --no-lock --allow-env supabase/functions/enviar-aviso`.

**Quitarlo:** apagar la función basta para que nadie reciba nada. Para borrarlo del todo:

1. App: `lib/features/avisos/`, `AvisosFirebase.kt` y su prueba, y lo que los nombra en `app.dart`, `main.dart`, `funciones.dart`, `copia_local.dart`,
   `MainActivity.kt`, `AndroidManifest.xml`, `build.gradle.kts` y `pruebas.yml`.
2. Servidor: una migración que quite la línea de `avisar()`, las cinco funciones, los dos triggers del pago, la tabla `privado.codigos_aviso` y la función `avisos` con sus ajustes;
   `supabase/functions/enviar-aviso` y su apartado de `config.toml`; y los secretos.

## Viaje seguro (N1)

Migración `20270101130000_viaje_seguro.sql`. Las apps instaladas llaman igual y reciben lo mismo, salvo lo que se dice en «Antes de elegirle». Contrato para las pantallas (N3):

| Qué | Llamada | Qué devuelve | Qué hace la app |
|---|---|---|---|
| Canceló el otro | Firebase, tipo `cancelado`; en vivo, `viaje`, como siempre | Solo el tipo | Al tocarlo, el inicio. Una app que no conoce el tipo no enseña nada |
| ¿Siguen sus viajes? | `enviar_posicion(p_lat, p_lon, p_auxilio, p_viajes)`, con los ids que el teléfono cree llevar (10 como mucho) | `null` si siguen; si no, `{"cerrados": ["<id>"]}`. Con `auxilio`, si lo hay | Tratar cada id como un aviso `viaje`. Llamarla solo con un viaje en marcha: sin él, la de dos datos, que no gasta en respuesta |
| Todos los acordados del cliente | `abrir_app()` | `solicitud`, como siempre, y `acordados`: los demás, con las mismas claves, primero el de la hora más cercana. No sale si no hay más. Cada aviso `viaje` y `posicion` lleva el id del suyo | Una tarjeta por cada uno. Después de abrir, `viaje_actual()` los da todos |
| Tope de acordados | `pedir_viaje`, `pedir_domicilio` y `aceptar_oferta` | `PT409`, `detail` `tope_acordados` | El mensaje vale tal cual |
| Pasar a cliente | `completar_registro('cliente')` | `23514`, `detail` `viaje`, `domicilio` o `ayuda`, si tiene algo en marcha | El mensaje vale tal cual |
| ¿Sigue ahí el elegido? | `aceptar_oferta(p_id, p_sin_senal)`, primero con `false` | El viaje o, sin aceptar nada, `PT409` con `detail` `sin_senal` o `no_disponible` y en `hint` los minutos sin señal (vacío si no se sabe) | Decirlo y preguntar. Si quiere, otra vez con `true` |
| Antes de elegirle | `solicitudes_cercanas()` y las `solicitudes` de `abrir_app()` | `referencia` es la ciudad, `nota` va vacía y `destino` también. Con un destino solo escrito, sin punto, `destino` dice «Lo sabrás si te elige» | El barrio o el sitio conocido los saca el teléfono de los puntos redondeados con su mapa (`cercaDe`), sin gastar datos |

- **`solicitud`** es la que enseñan las apps instaladas: la que espera precios (caduca en 30 min) y, si no hay, la acordada para la hora más cercana a la de ahora, no la última que se pidió.
  Si la app lee la tabla en vez de `abrir_app()`, el orden lo pone ella.
- **Un destino solo escrito** no le dice al conductor a dónde va, y no puede calcular: la pantalla de pedir tiene que conseguir un punto, aunque sea el del pueblo.
- **Los datos del conductor** se copian al aceptarle en `privado.viajes_acordados` (nombre, teléfono, transporte, marca, chapa y color). Son los que ve el cliente en `viaje_actual`,
  `viaje_contacto` y `mis_viajes`, aunque el conductor los cambie; menos el teléfono, que es el de ahora (si cambió de número, el cliente tiene que poder llamarle) y solo si ya no enseña ninguno, el del acuerdo. Lo que hoy oculta en los viajes ya hechos sigue sin salir. Los hechos antes de esto no tienen copia y enseñan los de hoy.
- **Ajustes**, función `acuerdos`, sin interruptor: `acu_maximo` (3; de 1 a 10), viajes y domicilios juntos, sin contar los olvidados de hace más de 12 h ni los domicilios que el cliente ya no puede cancelar (recogidos) o que su app no le enseña, y `acu_sin_senal_min` (20; de 12 a 120).
  `acu_recordar_min` (30; de 5 a 720, o 0 para no avisar), de `20270101160000_recordatorio_viaje.sql`, viaja a los teléfonos en `funciones.acuerdos`: cuánto antes de la hora recuerdan el viaje, sin internet, al cliente y al conductor. Si no llega, 30.
- **Qué es lo de tipo «Otro»** (`20270101161000_que_se_lleva.sql`): `pedir_domicilio` admite `que` en `p_domicilio` (40 letras, sin teléfonos; `23514`, `detail` `que`) y sale en `domicilio` para todos, también antes de elegir.
  La nota y quien recibe siguen siendo solo para el elegido. Se borra con ellos. `domicilio_listas()` trae `"que": true`: sin eso la app no lo pregunta.

## Límites (N2)

Migración `20270101140000_limites.sql`; necesita antes la de L24, que trae `privado.apuntar_fallo`. Las apps instaladas llaman igual y reciben lo mismo.

| Qué | Dónde se nota | Qué pasa |
|---|---|---|
| Letras del perfil y del transporte | Guardar `nombre` (80), `ciudad` (80), `email` (320), `foto_url` (2048), `marca` (40), `chapa` (15) o `color` (20), espacios incluidos | `23514` si se pasa. Van fijas en la tabla |
| Teléfonos nuevos en 24 h por cuenta | `abrir_app()` y `registrar_inicio()` con un `p_instalacion_id` nuevo | `PT429`, `detail` `tope_telefonos`. Con los que ya usó entra siempre, también al reinstalar. La app entra igual, sin registrar ese teléfono, y no insiste hasta que se abra otra vez |
| Consultas del mapa por cuenta y hora | `transportes_en_mapa()` | `PT429`, `detail` `muchas_consultas`, hasta la hora siguiente. Con el mapa delante la app pregunta 60 veces por hora |
| El nombre | `perfiles.nombre` | Se pone al crear el perfil y ya no se cambia desde una app (`42501`) |
| Un domicilio acordado | `abrir_app`, `viaje_actual`, `mis_viajes`, `viaje_contacto`, la tabla y los avisos | Sale con cualquier versión de la app, hasta que se cierra. Pedir, ofertar y ser elegido siguen pidiendo una que los entienda. Con una que no, `terminar_viaje` (`PT409`) y `cancelar_viaje` (`23514`) le dicen al conductor que actualice |

- **El contacto de un negocio publicado** se ve al momento y cada administrador recibe una novedad de tipo `negocios` en control, una por negocio mientras no la lea.
  Llega por `mis_novedades(p_vista)` con una clave más, `negocio` (el id, para `control_negocio()`): `{id, tipo, texto, negocio}`. Las demás novedades no la llevan.
  Con `neg_contacto_revision` encendido, `telefono` y `whatsapp` siguen el camino del nombre: `guardar_negocio()` los deja en `cambios`, `enviar_negocio()` los manda y
  `control_negocio()` los trae en `antes`. Quitar el WhatsApp no espera. **Control:** en «Lo que cambia» tienen que salir también esas dos claves.
- **Ajustes.** Función `topes`, sin interruptor: `top_telefonos_dia` (10; de 3 a 100) y `top_mapa_hora` (300; de 120 a 5000). En `negocios`: `neg_contacto_revision` (apagado).
- **Las tareas** `repasar-niveles` y `repasar-negocios`: lo que falle con una persona se deshace solo para ella, se apunta en `privado.fallos_tareas` y sale en control
  como los del cobro (novedad `tarea_cobro`, una vez al día); las demás siguen.

## Los pasos para pagar en cada banco (L10)

`privado.pasos_banco`: una fila por banco (`BPA`, `BANDEC`, `METROPOLITANO`, `OTRO`) con los pasos de fábrica y, si un administrador los cambió,
los suyos. El formato de cada paso está en [18](18-pago-directo.md#formato-de-los-pasos-por-banco-lo-comparten-l10-l11-l12-y-l13).

| Función | Quién | Devuelve |
|---|---|---|
| `mi_pago(p_pagar, p_id, p_pasos)` | Conductor | Lo de siempre y, con `p_pasos` (la `v` que tiene el teléfono, o `0`), `pasos`: `{v, bancos: [{banco, nombre, pasos}]}`. Solo si cambiaron y solo cuando también sale `cobro`. Los cuatro bancos pesan 3,5 KB, una vez. Sin `p_pasos`, como antes |
| `control_pasos_banco()` | Administrador | `{bancos: [{banco, nombre, pasos, de_fabrica, cambiada_en}], cambios}`, con los 20 últimos cambios: `{clave, antes, despues, correo, en}` |
| `control_guardar_pasos_banco(p_banco, p_cambiada_en, p_pasos)` | Administrador | Lo mismo. `p_cambiada_en`: la de ese banco, tal cual. `p_pasos`: la lista entera, o `null` para volver a los de fábrica. Repetir la misma orden no hace nada |

- Letras como mucho: `titulo` 60, `detalle` 100, `rotulo` 60, `valor` 40, `marcar` 80. `rotulo` es obligatorio en `dato` y `elegir`, y `valor` en `elegir`.
  `marcar` lleva solo el nombre de la casilla, sin «Marca» ni comillas. El nombre del banco no se cambia desde control.
- No se guarda un paso con 6 cifras o más seguidas (aunque lleven espacios o guiones), ni con `*` o `#`. Cada dato va una sola vez.
- Errores: `22023` con el sitio en el detalle (`3.titulo` es el paso 3; `pasos`, la lista), `PT409` con `cambio` si otro lo cambió antes, `PT404` si
  el banco no existe y `42501` si no es administrador.
- El historial va en `ajustes_cambios` (`pasos_bpa`, `pasos_bandec`, `pasos_metropolitano`, `pasos_otro`), en palabras y solo con los pasos que cambian.

## Las reglas del pago (L19)

Migración `20270101100000_reglas_del_pago.sql`. Qué decide cada una y qué reciben las apps: [15](15-control-cobro-y-ayuda.md#las-reglas-del-pago-l19).

| Columna | Qué es |
|---|---|
| `pagos.parte` | Confirmado, pero no completa lo que debía: cuenta para esa cuota (`esperado_id`) y no da días. Para saber si una deuda está pagada, no vale |
| `privado.esperas_pago.deja_seguir` | Ese aviso lo paraba y un administrador dijo que siga. Si pagó a otra tarjeta, otro número de pago la borra |
| `privado.esperas_cambios.hecho` | Ahora también `sigue` |

- Lo que dice el conductor no lo saca de la pausa: corregir el número guarda el nuevo y deja la tarjeta, y mientras tenga un aviso así, otro aviso suyo
  tampoco le deja trabajar (`privado.en_pausa_por_tarjeta`). Sí un pago que llegó, si alcanza lo que debe.
- Si está parado se calcula cada vez (`privado.parado_por_tarjeta`) y no se guarda. Cuánto falta, también: es lo que debe menos la suma de sus partes (`privado.por_pagar`).
- Una cuota abierta con partes no se borra ni cambia de precio. Si se deshace el pago que dio los días y ya debe la siguiente, las partes pasan a esa, con el precio que tenían.
- Deshacer una parte con la que se completó la cuota da `PT409` (`cuota_completa`): antes se deshace el que dio los días. Deshacer ese, si la cuota siguiente ya tiene una
  parte, también (`cuota_siguiente`).

### Casos raros del pago (L24)

Migración `20270101120000_huecos_del_pago.sql`. Lo que reciben las apps: [15](15-control-cobro-y-ayuda.md#casos-raros-del-pago-l24).

| Dónde | Qué es |
|---|---|
| `pagos.numero_repetido` | El número de su mensaje, si ya lo llevaba otro pago con otro importe o fecha. Entonces `numero` va vacío. El mismo mensaje se reconoce por número, importe, moneda y fecha (`privado.pago_del_mensaje`) |
| `pagos_cambios.hecho` | Ahora también `reclamado` |
| `privado.novedades.de` | De quién habla un aviso, si nombra a otra persona. Al borrar su cuenta se borra |
| `privado.peticiones_cobro` | Cuántas veces pidió cada uno en su último minuto |
| `privado.avisos_falsos(…)` | Cuántos pagos distintos dijo haber hecho en los 12 meses antes de este aviso, se los rechazó una persona y no llegaron. Se calcula cada vez |

- `privado.parado(x)`: ese aviso no le deja trabajar, por la tarjeta (`parado_por_tarjeta`) o por los anteriores (`parado_por_avisos`).
- Las tareas programadas del cobro van persona a persona: si con una no se puede, queda en `privado.fallos_tareas`, siguen con las demás y
  los administradores lo ven en control una vez al día mientras siga igual (`tarea_cobro`).

## Archivo de viajes (4.3)

| Función | Quién | Devuelve |
|---|---|---|
| `mis_viajes(p_antes, p_antes_id, p_desde, p_cuantos)` | Los dos | `{viajes, mas}`: `p_cuantos` viajes propios (10 si no se dice, 50 como mucho) con conductor, de los últimos `lim_viajes_meses` (12 meses), el último primero. Sin teléfono ni chapa. `p_antes*`: la página siguiente; `p_desde`: solo lo nuevo |
| `mis_viajes_conductor(…, p_antes_falta)` | Conductor | «Mi día»: como `mis_viajes`, solo con los que hizo como conductor y primero los que le falta apuntar (`falta`). La página siguiente lleva también el `falta` del último. Uno apuntado entre dos páginas vuelve a salir en su fecha: la app se queda con ese |
| `viaje_contacto(p_id)` | Los dos | `telefono`, `tipo`, `marca`, `color`, `chapa`, `guardable`, `guardado`, al abrir un viaje terminado o sin cerrar. El cliente ve teléfono y chapa solo si el conductor los enseña hoy; el conductor no recibe el teléfono de un viaje terminado, ni de uno sin cerrar 12 h después de la recogida. Cancelado: nada |

La app guarda en el teléfono la lista (sin contactos) y después pide solo lo nuevo. Cada página pesa unos 3 KB.

## Limpieza por plazos (4.4)

Los plazos los fija [07](07-decisiones.md#tomadas-21-12-2026) y **se cambian desde control** (S-F29, `20261229200000`): son los ajustes de la función
`limpieza`, sin interruptor. Qué borra cada uno está en un solo sitio, `privado.reglas_limpieza()`: de ahí salen la cuenta de antes y el borrado.

| Ajuste | Empieza en | Límites | Qué se va | Tarea |
|---|---|---|---|---|
| `lim_viajes_meses` | 12 meses | 6–60 | `solicitudes` con sus `ofertas` y `pedidos_preferidos`, desde que se archivó; sin cerrar, desde 12 h después de la recogida. Es también lo que enseña `mis_viajes()` | `olvidar-viajes` |
| `lim_eventos_dias` | 90 días | 30–730 | `eventos_uso`; queda el total del mes en `privado.uso_mensual`, sin decir de quién | `olvidar-eventos` |
| `lim_posicion_dias` | 30 días | 7–365 | La posición en `perfiles` de quien no usa la app; se queda cuándo fue | `olvidar-contactos` |
| `lim_telefonos_meses` | 12 meses | 3–60 | `dispositivos` sin abrir la app. El de la licencia, nunca: «una sola prueba» | `olvidar-contactos` |
| `lim_contactos_meses` | 13 meses | 6–60 | `contactos` | `olvidar-contactos` |
| `lim_auxilios_dias` | 90 días | 30–730 | `auxilios` cerrados. El punto y la nota, siempre a las 24 h | `olvidar-auxilios` |
| `lim_referidos_meses` | 12 meses | 3–60 | `referidos` que no llegaron a contar | `olvidar-referidos` |
| `lim_pagos_anos` | 5 años | 2–10 | `pagos` (queda importe, fecha y número), `pagos_cambios`, `pagos_esperados` ya pagados, `privado.plazos` y tarjetas retiradas. Nunca lo pagado que aún no ha acabado | `olvidar-pagos` |
| `lim_esperas_meses` | 12 meses | 6–60 | `privado.esperas_pago` ya decididas | `olvidar-pagos` |
| `lim_avisos_dias` | 90 días | 60–365 | `avisos_pago`, números y teléfonos de avisos decididos, los que solo empezaron y el teléfono de un pago sin dueño | `olvidar-pagos` |
| `lim_licencias_meses` | 12 meses | 3–60 | `licencias_cambios` | `olvidar-contactos` |
| `lim_bloque_meses` | 12 meses | 3–60 | Bajas en bloque, tarifas y días por avería dados a varios. Lo hecho se queda, pero ya no se deshace | `olvidar-pagos` |
| `lim_ajustes_anos` | 5 años | 2–10 | `ajustes_cambios` y `funciones_cambios` | `olvidar-contactos` |
| `lim_notas_meses` | 12 meses | 3–60 | La nota de `revisiones`; la decisión se queda | `olvidar-contactos` |
| `lim_novedades_dias` | 30 días | 7–90 | `privado.novedades` que nadie abrió | `olvidar-contactos` |
| `lim_codigos_dias` | 30 días | 8–90 | `privado.codigos_numero` | `revisar-numeros` |
| `lim_rastro_dias` | 90 días | 30–365 | `privado.rastro_viajes`: [quién llevó a quién](#borrar-la-cuenta), de cuentas borradas | `olvidar-rastro`, aparte: no depende de las demás |
| `lim_ayuda_dias` | 90 días | 7–365 | `privado.contactos_ayuda` apagados | `olvidar-pagos` |

- **Lo de quien debe, espera respuesta de un pago o tiene algo por revisar no se borra** (`privado.con_algo_abierto()`), salvo su última posición, ni una solicitud `abierta`, un viaje en curso
  o un domicilio por aclarar. Sí se van sus códigos, novedades, números de pago, y las órdenes de días por avería, que ya no cambian su cuenta.
- El mínimo de cada uno es lo que necesita otra función: el mes que se cuenta, los 6 meses de la ficha, los 60 días para poner un código, un año de tarifa ya pagado.
- `control_vista_previa_limpieza(p_cambios)` dice cuántas filas se irían, sin borrar: con `{"lim_viajes_meses": 6}`, solo ese plazo como si ya valiera; sin nada, todos con lo de ahora.
- En lotes, de madrugada en Cuba, saltando la fila que alguien use: 500 cada 5 min, 24 pasadas (eventos, 5.000); pagos, 2.000 de cada cosa, 5 pasadas. Los auxilios, cada hora, y los códigos, cada 10 min.
- `privado.limpiezas` apunta las pasadas (cuándo, qué y cuántas filas), menos las de pagos y códigos, y se olvida a los 30 días.
- Fijos: `cron.job_run_details`, 7 días; `fichas_abiertas`, 1 hora. Los datos de quien recibe un domicilio son `dom_dias_datos`.

**Días por avería:** cada conductor lee al abrir la app «Te dimos 3 días: » y el motivo (`novedades`, tipo `averia`). Si se deshacen antes, no le llega.

**Cobrar al entregar:** `dom_sin_tope`, encendido, no pone máximo; apagado, vale `dom_cobro_max`. Sin tope, a los teléfonos les llega 9.999.999, lo más que se puede escribir.

## Datos personales: denuncias, visitas, actividades, fotos y avisos

Lo de Negocios, Actividades y avisos sale apagado. Los plazos son los de partida y [se cambian desde control](#limpieza-por-plazos-44); salen de
`supabase/migrations/`. Al borrar un negocio (o su cuenta) se van con él sus denuncias, visitas y fotos.

| Qué | Qué se guarda | Quién lo ve | Cuánto dura |
|---|---|---|---|
| Denuncias de negocios (`negocio_denuncias`) | Quién denunció, el negocio o el artículo, el motivo, la nota si la escribe y cuándo; quién la dio por vista | Solo control. Al dueño no se le dice | Ya vistas, 12 meses (`lim_denuncias_meses`); sin mirar, hasta que se miren |
| Visitas a negocios (`negocio_visitas`) | Por día, cuántas veces se abrió la ficha y cuántas se tocó «Llamar» o «WhatsApp», sin decir quién | El dueño y control ven la suma | 13 meses (`lim_visitas_meses`) |
| Para no contar dos veces (`privado.negocio_contados`) | Una marca (resumen con clave, sin nombre) por persona, negocio y día | Nadie | Unos 8 días |
| Actividades y propuestas (`actividades`) | Nombre, sitio con su punto, detalle y horario; quién la propuso, cuándo la mandó y el motivo si no se publicó | Quién la propuso solo lo ve control | Publicadas y sin revisar: 1 día después de acabar (las que se repiten, mientras sigan); quitadas: 1 día (`lim_actividades_dias`). Rechazadas: 30 días (`lim_propuestas_dias`). Al borrar la cuenta, queda sin autor |
| Fotos de negocios (`privado.negocio_fotos`) | Un JPEG de hasta 60 KB: la que se ve y, como mucho, la que espera revisión | La gente, la publicada; el dueño y control, también la otra | La sustituida o quitada, también por control, se borra al momento; si la quita control, queda el motivo hasta que el dueño pone otra (`foto_motivo`). Con el negocio: a medias o rechazado, 90 días (`lim_borradores_dias`); vencido sin renovar, 12 meses (`lim_vencidos_meses`). Una foto nueva sin mandar, 90 días |
| Fotos mandadas (`privado.negocio_fotos_dia`) | Cuántas mandó cada persona el último día que mandó, para el tope | Nadie | Hasta borrar la cuenta |
| Código de avisos de Firebase (`privado.codigos_aviso`) | A qué teléfono mandar los avisos de cada sesión. **Por Google pasa solo el tipo de aviso** y, si se confirma un pago, hasta qué día llega el plan | Nadie, ni su dueño ni control | Hasta cerrar la sesión, borrar la cuenta o que Firebase diga que ya no vale ([avisos](#avisos-con-la-app-cerrada-71)) |

La pantalla «Privacidad» (`privacidad_pantalla.dart`) cuenta esto en pocas palabras. Si cambia lo que se guarda, quién lo ve o un plazo de fábrica, cambia allí.

## Borrar la cuenta

`borrar_mi_cuenta()` borra al momento la cuenta de quien la llama, en una sola transacción. No recibe ningún id. Repetirla con la cuenta ya borrada no
falla: si la respuesta se pierde, se vuelve a tocar y ya está. La app no quita nada del teléfono hasta que contesta que sí.

**No deja** (`PT409`; `detail` dice qué y `hint`, cuál, si es quien lo lleva): `viaje` y `domicilio` en marcha, `dinero` de un domicilio entregado sin
devolver, `ayuda` aceptada, y `admin`. Los tres primeros, hasta 12 horas: después cuentan como olvidados. Un pedido sin conductor se cancela con el
borrado.

| Qué | Al borrar la cuenta |
|---|---|
| Cuenta de Google en Auth, sesiones y registro de entradas | Se borra |
| `perfiles`, `vehiculos`, `fichas_publicas`, guardados, contactos y búsquedas | Se borra |
| `solicitudes` que pidió, con sus ofertas y su domicilio | Se borran: también salen del archivo de quien le llevó |
| `ofertas` que hizo | Se borran |
| Viajes que llevó a otros, y ayudas a las que fue | Quedan a quien los pidió, sin conductor |
| Quién llevó a quién (`privado.rastro_viajes`): nombre y teléfono de los dos, chapa, fecha y cómo acabó, de los viajes que siguen en su archivo | Se guarda oculto 90 días (`lim_rastro_dias`) y se borra solo |
| `licencias` y sus cambios, `dispositivos`, uso, plazos, niveles, premios, revisiones, códigos y avisos por leer | Se borra |
| `negocios` con lo que venden, su foto, visitas y denuncias; las denuncias que hizo | Se borra |
| `pagos` y `pagos_cambios` | Quedan importe, fecha y número de la transferencia, sin persona, teléfono, notas ni motivo |
| Lo que debía y los pagos avisados (`pagos_esperados`, `esperas_pago`, `avisos_pago`) | Se borra. Si el dinero llega después, queda en «Por revisar», sin conductor |
| `referidos` | Queda la fila sin su nombre: a quien le invitó le sigue contando |
| `actividades` que propuso | Quedan, sin autor |
| `telefonos_usados` | Queda la marca de que ya tuvo su prueba: resúmenes con clave, sin ningún dato. Un cliente que nunca fue conductor no deja ninguna |
| Avisos por leer de otros que le nombran | «Tu invitado», o se quitan |
| Teléfono | Todo lo suyo, también el diario del pago. En otro teléfono con la sesión abierta, al abrir la app |

**El rastro de 90 días** es para responder si pasó algo serio en un viaje. Ninguna app lo enseña ni hay función que lo devuelva: solo se mira a mano, en la base.
Para la política de privacidad, tal cual:

> Al borrar tu cuenta se borran tus datos al momento. Solo guardamos durante 90 días, por seguridad, quién llevó a quién en tus viajes: nombre, teléfono, chapa, fecha y si el viaje se hizo
> o se canceló. Nadie lo ve en la app, solo lo consultamos si pasa algo serio, y después se borra solo.

Si cambia el plazo en control, cambia esa frase.

`supabase/tests/68_borrar_cuenta.sql` siembra una cuenta con una fila en cada tabla que apunta a ella y mira que no quede nada. **Una tabla nueva que
apunte a una cuenta hace fallar esa prueba** hasta que se siembre allí y se decida qué pasa con ella.

## Abrir la app

`abrir_app(p_instalacion_id, p_modelo, p_version_app)`, para los dos: registra el arranque (`registrar_inicio`) y devuelve un objeto con
`perfil`, `licencia` (como `verificar_licencia`) y, si es cliente, `solicitud` (su pedido en curso más urgente) y `acordados` ([los demás](#viaje-seguro-n1)). Lo vacío no sale. Si hay
algo que decir añade `version` y, en `licencia`, la causa de la pausa y los avisos de pago ([15](15-control-cobro-y-ayuda.md)). Al conductor le
añade en `perfil` `guardable` y `fichas_publicas.id`. Sin perfil todavía devuelve `{"perfil": null}` y no registra nada. Lee con las
políticas del usuario: no da acceso a nada que no tuviera. **Si se añade una columna al perfil o a la solicitud en la app, va también aquí.**

Al conductor le añade además tres claves, sacadas de las funciones de siempre, que siguen para todo lo que se pide después:

| Clave | Trae | Cuándo no sale |
|---|---|---|
| `dia` | Las filas de `mi_dia()`; `[]` si no hay | Nunca falta |
| `viajes` | `[]`: no lleva ninguno | Lleva un viaje o tiene una oferta esperando. Lo que se avise antes de conectarse el canal se pierde, así que se pide `viaje_actual()` ya conectado |
| `solicitudes` | `filas`, las de `solicitudes_cercanas()`, y `desde`: `[lat, lon]` con la que se buscaron | No está disponible. **`{}` = sin posición de los últimos 30 min: no se sabe si hay**, que no es lo mismo que `filas: []` |

La app vuelve a pedir las solicitudes cuando el servidor recibe la primera posición si está a más de 1 km de `desde`, o si no
había ninguna. Con la lista delante ya se trabaja con ese margen: la posición se manda cada 300 m y la lista cada 60 s, que en
moto son otros 700 m.

## Conductores cerca (ola 2c)

Reglas y decisiones: [13](13-conductores-cerca.md). Ninguna de estas funciones devuelve el id de una cuenta; teléfono y chapa,
solo `numeros_de_ficha` (y el teléfono, `mis_conductores`).

| Función | Quién | Qué hace |
|---|---|---|
| `ensenar_en_ficha(p_telefono, p_chapa)` | Conductor | Enseña u oculta cada número en su ficha; lo vacío no cambia. Se leen en `perfiles.ficha_telefono` y `ficha_chapa` |
| `numeros_de_ficha(p_id)` | Los dos | `{contada, telefono, chapa}` de UNA ficha, solo lo que enseñe. Con `contada: false` hay que llamar otra vez. 30 fichas por hora |
| `activar_ficha(p_activa, p_telefono, p_chapa)` | Conductor | Activa su ficha pública enseñando lo que se diga (sin decirlo, los dos ocultos) (devuelve el identificador) o la apaga (vacío). Para leer si la tiene: `fichas_publicas`, donde solo ve la suya; se puede pedir junto al perfil con `fichas_publicas(id)` |
| `transportes_en_mapa(…, p_radio)` | Los dos | Con `p_radio` (metros; si pasa del límite, hasta el límite), todos los que haya dentro, máximo 60, para filtrar en el teléfono. Sin él, como siempre: 2 → 5 → el límite y 20. `ficha`, vacía si no la activó |
| `fichas(p_ids)` | Los dos | `id`, `nombre`, `tipo`, `marca`, `color`, `disponible` de hasta 60 fichas. **La que no sale ya no vale: hay que borrarla del teléfono** |
| `buscar_conductor(p_texto)` | Los dos | Lista de hasta 10 con las mismas columnas que `fichas`. De 3 a 60 letras; 30 búsquedas por hora |
| `pedir_viaje(…, p_ficha)` | Cliente | Ese conductor la ve solo él hasta `preferente_hasta` (1 min). Vacío = sale para todos: no la eligió, o ese conductor no puede verla ahora |
| `guardar_conductor(p_solicitud)` | Cliente | Guarda en «Mis conductores» al del viaje **terminado** y devuelve el `id` de lo guardado. Máximo 100 |
| `quitar_conductor(p_id)` | Cliente | Lo quita |
| `mis_conductores()` | Cliente | `id`, `nombre`, `telefono`, `tipo`, `marca`, `color`, `ficha`, `disponible`. El último guardado, primero |
| `mis_conductores_por_partes(p_antes, p_antes_id, p_cuantos)` | Cliente | Lo mismo y `nivel` (como en `fichas`, solo si lo hay), de 20 en 20 (50 como mucho). `p_antes*`: `guardado_en` e `id` del último recibido |
| `control_cambios(p_que, p_persona, p_antes)` | Control | Quién cambió qué, de 20 en 20 y lo último primero: `ajustes`, `funciones` o la `licencia` de una persona |
| `permitir_guardarme(p_permitir)` | Conductor | Con `false` sale de todas las listas y nadie puede volver a guardarlo. Se lee en `perfiles.guardable` |

- **Ficha:** apagada de fábrica. El identificador son 12 letras al azar y **cambia al apagarla y encenderla**: lo que guardaron los
  teléfonos no sirve para seguir a quien se salió. También se apaga al pasar a cliente. Sin licencia activa no sale en ningún sitio.
- **`disponible`** es lo mismo que en el mapa: disponible y con posición de los últimos 30 min. En «Mis conductores» va vacío si no tiene
  ficha activa: solo lo enseña quien la activó.
- **Buscar:** sin cifras es un nombre, parecido y sin tildes, dentro de la ciudad del que busca. Con alguna cifra es un teléfono o una
  chapa, enteros y en cualquier ciudad; da igual cómo se escriban (espacios, guiones, minúsculas, `+53`, `0053`, `53` o nada). Por trozos
  no sale nada. No existe y «no activó la ficha» dan la misma respuesta, y el servidor hace el mismo trabajo en los dos casos.
- **Tope de búsquedas:** 30 en los últimos 60 min por usuario, con licencia activa. Solo se guarda cuándo buscó. Al pasarse, `PT409`.
- **Ventaja de 1 min:** se fija al crear el pedido; repetir el envío no la alarga ni cambia al elegido, aunque lleve otra ficha. Mientras
  dura, los demás no la ven ni pueden ofertar (`PT404`). El elegido recibe el aviso `pedido`, porque su lista se consulta cada 60 s.
  Lo que le queda se manda en segundos (`ventaja_s`), no como hora: el reloj del teléfono puede ir mal.
- **Teléfono y chapa en la ficha (D12):** encendidos de fábrica y se conservan al apagarla; quien ya la tenía activa al llegar el cambio los
  tiene ocultos, y la app anterior también activa con los dos ocultos, porque es lo que promete. Lo oculto no sale ni encuentra: la misma
  respuesta y el mismo trabajo que si no existiera. No cambia lo que se ve al aceptar ni «Mis conductores».
- **Dos llamadas para los números:** la primera solo apunta la ficha en el tope; la segunda, con eso ya guardado, los da. En una sola se
  podría deshacer la cuenta con un filtro que falle según el dato, y sacar los de todos. Durante una hora, la misma ficha no vuelve a
  contar. Cuenta aunque la ficha no exista. Qué fichas abrió cada uno se borra cada hora.
- **Teléfono en «Mis conductores»:** solo mientras `telefono_visible` y sin estar en pausa (decidido el 29-12-2026); la app dice que ahora no está disponible. El de un viaje sin acabar se sigue viendo. Lo guardado se borra con cualquiera de las dos cuentas.

Bytes por conductor (22-12-2026, medidos en local con PostgREST 13 y datos inventados; «comprimido», con gzip):

| Consulta | JSON | Comprimido |
|---|---|---|
| `transportes_en_mapa`, 60 filas | 107 (6,4 KB en total) | 24 (1,4 KB); de ellos, 13 son la ficha |
| `fichas`, 60 | 130 (7,8 KB) | 23 (1,4 KB), una vez por conductor |
| `buscar_conductor`, 2 | 137 | 92 |
