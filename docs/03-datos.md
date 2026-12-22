# 03 · Datos

## Tablas

| Tabla | Campos principales |
|---|---|
| `perfiles` | `id` (= usuario de Auth), `nombre`, `email`, `foto_url`, `telefono` (**obligatorio para motoristas**), `rol` (cliente · motorista · admin), `ciudad`, `ubicacion` (geography Point), `ubicacion_en`, `disponible` (motorista), `telefono_visible` (consentimiento del motorista), `registro_completo`, `registrado_en`, `creado_en` |
| `motos` | `motorista_id` (una moto por motorista), `chapa` (en mayúsculas), `color`, `marca` |
| `solicitudes` | `id`, `cliente_id`, `origen` (Point), `punto_referencia`, `hora_recogida`, `destino` (Point, opcional), `destino_texto`, `ciudad`, `estado` (abierta · asignada · caducada · cancelada · completada), `oferta_aceptada_id`, `motorista_id`, `creada_en`, `caduca_en` (= creada + 30 min), `archivada_en` |
| `ofertas` | `id`, `solicitud_id`, `motorista_id`, `precio`, `distancia_m`, `estado` (enviada · aceptada · rechazada · retirada), `creada_en` |
| `licencias` | `id`, `usuario_id` (**único**), `dispositivo_id` (**único**: una licencia = un teléfono), `tipo` (prueba · suscripción), `estado` (activa · desactivada · caducada), `desde`, `hasta`, `motivo_desactivacion`, `notas` |
| `suscripciones` | `id`, `licencia_id`, `plan`, `precio`, `moneda`, `desde`, `hasta`, `estado`, `referencia_pago` |
| `dispositivos` | `id`, `usuario_id`, `instalacion_id`, `modelo`, `version_app`, `token_push`, `primer_acceso`, `ultimo_acceso` |
| `eventos_uso` | `id`, `usuario_id`, `dispositivo_id`, `tipo` (inicio · solicitud · oferta · aceptación · llamada…), `ubicacion`, `momento` |

`licencias`, `suscripciones`, `dispositivos` y `eventos_uso` alimentan la APK Admin.

## Alta (registro completo)

- La app solo escribe en `perfiles` las columnas seguras (`nombre`, `foto_url`, `telefono`, `ciudad`, `ubicacion`,
  `ubicacion_en`, `disponible`). Tipo de usuario, consentimiento y moto se guardan con
  **`completar_registro(rol, telefono, telefono_visible, marca, chapa, color)`**, que lo valida todo junto y marca
  `registro_completo`. Se puede volver a llamar para corregir; deja al motorista no disponible.
- **Un motorista solo puede estar disponible** con teléfono visible para sus clientes y moto registrada (lo comprueba
  un disparador en el servidor, no solo la app).

## «Los más cercanos de la misma ciudad»

1. Al abrir la app se toma el GPS y se guarda en `perfiles.ubicacion`; con geocodificación inversa se rellena `ciudad`. El usuario puede **confirmar o corregir** la ubicación (diagrama: «Confirmar» / «Modificar ubicación»).
2. El motorista **disponible** actualiza su posición cada ~30–60 s o cada ~100 m recorridos.
3. Cuando el cliente crea una solicitud, una función del servidor busca motoristas:
   - misma `ciudad`, `disponible = true`, licencia activa;
   - ordenados por distancia (`ST_Distance`) dentro de un radio (`ST_DWithin`): **empieza en 2 km y se amplía** a 5 y 10 km si no hay suficientes;
   - con posición reciente (p. ej. de los últimos 5 min).
4. Solo esos motoristas reciben el aviso. En su lista ven las solicitudes **ordenadas por cercanía**.
5. El cliente ve las ofertas con el precio **y la distancia** del motorista.

Índices: GiST sobre `perfiles.ubicacion` y `solicitudes.origen`.

**Mapa del cliente (P05):** `motos_en_mapa(punto, ciudad)` usa la misma búsqueda pero devuelve solo la posición
redondeada a ~100 m y la distancia, sin id ni nombre. **Motorista disponible:** la app manda su posición al moverse
~50 m y, aunque esté parado, cada minuto (solo cuentan las de los últimos 5 min); al salir deja de estar disponible.
Con la app cerrada no se manda nada, así que a los 5 minutos deja de aparecer.

## Uso (para la app Admin)

- En cada arranque, `registrar_inicio(instalacion_id, modelo, version_app)` da de alta o actualiza el teléfono en
  `dispositivos` (`instalacion_id` es un número aleatorio que la app guarda al instalarse; al reinstalar cambia) y
  apunta un evento `inicio` en `eventos_uso`.
- El usuario ve sus teléfonos; los eventos solo los ve el admin. Nadie escribe en esas tablas directamente.

## Reglas de negocio

- **Caducidad:** una solicitud abierta caduca a los **30 minutos** sin aceptar (tarea programada o comprobación al leer).
- **Aceptar:** al aceptar una oferta, el resto pasan solas a `rechazada` y la solicitud a `asignada` (en una sola transacción).
- **Datos cruzados:** solo entonces cada parte ve los datos de la otra (nombre, teléfono, chapa, color, marca; hora y punto de recogida).
- **Archivo:** las solicitudes **no se borran**; al terminar o caducar se archivan. El cliente conserva acceso a los datos y al **teléfono** de los motoristas con los que tuvo un viaje asignado, para llamarlos otro día.
- **Una licencia, un teléfono:** al entrar desde otro teléfono, la licencia no se traslada sola; el admin la cambia de dispositivo (o el usuario pide el cambio).

## Transporte y última ubicación (ola 1)

Contrato que siguen las dos apps:

- `rol_usuario`: `cliente` · `conductor`.
- `tipo_transporte`: `moto` · `motocarro` · `bicitaxi` · `auto` · `furgoneta` · `otro`.
- `vehiculos`: `conductor_id`, `tipo`, `marca`, `chapa` (opcional en bicitaxi y otro), `color`, `plazas`.
- `completar_registro(p_rol, p_telefono, p_telefono_visible, p_marca, p_chapa, p_color, p_tipo, p_plazas)`.
- `enviar_posicion(p_lat, p_lon)`: guarda la última posición y no devuelve nada.
- `transportes_en_mapa(p_ubicacion, p_ciudad, p_tipo)` → `lat`, `lon`, `distancia_m`, `tipo`, `hace_min`. Es la que
  llama la app. Distancia, radio y orden salen de la posición **ya redondeada** a ~100 m, y `distancia_m` va a 100 m:
  con la exacta se podría deducir dónde está un conductor consultando desde varios puntos.
- `conductores_cercanos(p_ubicacion, p_ciudad, p_tipo, p_minimo, p_limite)` → `conductor_id`, `distancia_m`, `hace_min`.
  **Interna**: la app no puede llamarla; solo la usan funciones `security definer` del servidor.
- `p_tipo` vacío = cualquiera. Orden: primero los de hasta 12 min, luego hasta 30 min; dentro de cada grupo, por distancia.

## Pedidos y ofertas (ola 2)

Contrato que siguen la base y la app. Todo se escribe con funciones; las tablas no admiten escritura directa.

- `solicitudes`: `id` (lo crea el teléfono), `cliente_id`, `origen`, `ciudad`, `punto_referencia`, `destino_texto`, `destino`
  (opcional), `hora_recogida` (vacía = ahora), `tipo` (vacío = cualquiera), `nota`, `estado`, `caduca_en`, `conductor_id`,
  `oferta_aceptada_id`, `recogida_en` (fijada al aceptar), `creada_en`, `cerrada_en`,
  `cancelada_por` (cliente · conductor). Un cliente tiene como mucho una abierta.
- `ofertas`: `id` (lo crea el teléfono), `solicitud_id`, `conductor_id`, `precio`, `moneda`, `llega_min`, `distancia_m`,
  `estado`, `creada_en`. Una enviada por conductor y solicitud.

| Función | Quién | Qué hace |
|---|---|---|
| `pedir_viaje(p_id, p_lat, p_lon, p_ciudad, p_referencia, p_destino, p_destino_lat, p_destino_lon, p_hora, p_tipo, p_nota)` | Cliente | Crea la solicitud. Devuelve `id`, `caduca_en`, `conductores_cerca` |
| `solicitudes_cercanas()` | Conductor | Abiertas de su ciudad y transporte, cerca de su última posición: referencia, destino, hora, nota, distancia, `caduca_en` y su oferta si la hizo |
| `enviar_oferta(p_id, p_solicitud, p_precio, p_moneda, p_llega_min)` | Conductor | Envía su oferta o, con un `id` nuevo, cambia la que tenía (la vieja queda retirada). Devuelve `id`, `estado` |
| `retirar_oferta(p_id)` | Conductor | La retira si no está aceptada |
| `ofertas_recibidas(p_solicitud)` | Cliente | Precio, moneda, `llega_min`, distancia, nombre, tipo, marca y color. Sin teléfono ni chapa |
| `aceptar_oferta(p_id)` | Cliente | En una transacción: asigna, y rechaza las demás. Devuelve el viaje, como `viaje_actual()` |
| `rechazar_ofertas(p_solicitud)` | Cliente | Rechaza las enviadas; la solicitud sigue abierta |
| `cancelar_solicitud(p_id)` | Cliente | Cancela si está abierta o asignada |
| `viaje_actual()` | Los dos | Los viajes asignados con los datos cruzados (teléfono, chapa, recogida exacta); el primero es el que toca |
| `terminar_viaje(p_id)` | Los dos | Pasa a completada |
| `cancelar_viaje(p_id)` | Conductor asignado | Cancela el viaje asignado. No reabre el pedido: el cliente pide otro |

Reglas:
- **Reintentar no duplica:** repetir `pedir_viaje`, `enviar_oferta` o `aceptar_oferta` con el mismo `id` devuelve lo mismo.
  Un `id` de otra persona se rechaza sin decir de quién es.
- Antes de aceptar, distancias redondeadas a 100 m y ni teléfono, ni chapa, ni punto exacto.
- Pedir, ofertar y aceptar exigen licencia activa. El conductor debe estar disponible para ofertar.
- Dos aceptaciones a la vez: gana una; la otra recibe un error claro.
- Un conductor no puede quedar asignado a dos viajes con menos de 45 min entre recogidas (valor provisional).
- Una solicitud pasada de `caduca_en` cuenta como caducada aunque la tarea programada aún no la haya marcado.
- El precio no se cambia con el mismo `id` (da error): así el cliente nunca acepta uno que no vio.
- `solicitudes_cercanas()` sale vacía si el conductor no está disponible, no tiene licencia activa o su posición tiene más
  de 30 min. Llega hasta 10 km. Para ofertar valen las mismas condiciones.
- Topes: listas de 30; referencia y destino 160 letras, nota 200; precio hasta 10 000 000 y moneda de 3 letras; llegada
  0–240 min; hora de recogida hasta 7 días; 10 pedidos por hora y cliente; 10 ofertas por conductor y solicitud.
- Lectura directa: el cliente lee sus `solicitudes` y el conductor sus `ofertas`; nada del otro.

Columnas que devuelven:

| Función | Columnas |
|---|---|
| `solicitudes_cercanas` | `id`, `referencia`, `destino`, `hora_recogida`, `nota`, `distancia_m`, `caduca_en`, `oferta_id`, `oferta_estado`, `precio`, `moneda`, `llega_min` |
| `ofertas_recibidas` | `id`, `precio`, `moneda`, `llega_min`, `distancia_m`, `nombre`, `tipo`, `marca`, `color` |
| `viaje_actual`, `aceptar_oferta` | `id` (de la solicitud), `estado`, `soy_conductor`, `nombre`, `telefono`, `tipo`, `marca`, `color`, `chapa` (los cuatro últimos, solo al cliente), `precio`, `moneda`, `llega_min`, `recogida_en`, `lat`, `lon`, `referencia`, `destino`, `destino_lat`, `destino_lon`, `nota` |

Códigos de error: `PT404` no existe o no es tuyo · `PT409` el estado ya no lo permite · `23514` dato no válido o regla sin
cumplir (licencia, disponible) · `42501` falta entrar. El mensaje se puede enseñar tal cual.

**Avisos en vivo:** canales privados; cada uno solo escucha los suyos. Todos llevan `{"solicitud": "<id>"}`.

| Canal | Evento | Cuándo | La app pide |
|---|---|---|---|
| `cliente:<id del usuario>` | `ofertas` | Un conductor envía, cambia o retira una oferta | `ofertas_recibidas()` |
| `cliente:<id del usuario>` | `viaje` | El conductor cancela el viaje | Su fila de `solicitudes` (`estado`, `cancelada_por`) |
| `conductor:<id del usuario>` | `viaje` | Aceptan su oferta, o el cliente cancela el viaje asignado | `viaje_actual()` (si ya no sale, se canceló) |

- A los conductores rechazados no se les avisa, para gastar menos datos: lo ven al refrescar.
- Al suscribirse o reconectar hay que consultar siempre, porque los avisos perdidos no se repiten. Solo con la pantalla
  que los necesita delante.
- Si un aviso falla, la operación queda guardada igual.
