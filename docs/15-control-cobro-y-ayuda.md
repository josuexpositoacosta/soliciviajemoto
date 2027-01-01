# 15 · App de control, cobro, versiones y ayuda

Decidido punto por punto con el usuario el 23-12-2026. Tareas y estado: [08](08-tareas.md), olas 4 a 6. Lo que aquí contradiga
a [05](05-app-admin.md) o [06](06-fases.md), manda este documento.

**30-12-2026:** la ola 8 ya cambió parte de esto: está programada y aplicada en la nube, con sus funciones nuevas apagadas. Donde no coincida,
manda [17](17-ola-8.md#1--pago-pa1pa7-y-cp1cp5):

- «Ya pagué» entra en una lista de espera del servidor.
- La app de viajes pide a Android que le enseñe **un solo** SMS, el del pago, cada vez; sin permiso permanente.
- Hay varias tarjetas y varios contactos de ayuda, no uno de cada.
- La tarjeta que vio el conductor se guarda en su teléfono unos días, para pagar sin internet.

## Decisiones

| Punto | Decisión |
|---|---|
| App de control | En **Flutter**, repositorio privado `soliciviajemoto-supervision`. La de Angular se guarda sin borrar. Icono: el escudo |
| Prueba gratis | Una por conductor. Número de teléfono repetido: sin prueba automática, a «Por revisar». Chapa repetida: solo avisa. El servidor recuerda los teléfonos ya usados. Comprobar el número por SMS: se hace, pero **apagado** hasta que el usuario lo active |
| Quién paga | Solo los conductores. Clientes gratis, sin prueba ni caducidad. Cada tarifa dice a quién se aplica, para poder cambiarlo |
| Inicio del cobro | Fecha configurable o «Empezar ahora». Antes: gratis para todos, sin cuenta atrás. Desde ese día: quien entra nuevo tiene sus 30 días; los que ya estaban, 30 días desde la fecha, avisados 15 días antes |
| «Primero gana, luego paga» | Quien no llega al mínimo del mes sigue gratis otro mes. Hay un mínimo para el conductor nuevo y otro mensual para los demás |
| Pago | Transferencia normal por Transfermóvil. La app de control lee el SMS de quien cobra y **el servidor compara**. Al principio el usuario confirma con un toque; un interruptor lo hace automático. Captura por WhatsApp y efectivo, a mano. No hay clave que escribir: la licencia se activa con el pago |
| Versión | Mínima y última en la misma respuesta de `abrir_app`. Tres niveles: aviso, obligatoria con plazo y obligatoria ya. Descarga de GitHub y de Apklis, una si falla la otra (el usuario se registrará en Apklis más adelante) |
| Ayuda | Botón «?» en cada pantalla de las dos apps, como drive.js. Recorrido corto la primera vez, que se puede saltar; después, solo con «?». Al terminar, tres guías en PDF |

## Ajustes que se cambian desde la app de control

| Clave | Empieza en |
|---|---|
| `cobro_desde` (fecha o vacío = gratis para todos) | vacío |
| `dias_prueba` | 30 |
| `minimo_nuevo`, viajes o llamadas para empezar a pagar | 5 |
| `minimo_mes`, viajes o llamadas para cobrar el mes | 5 |
| `dias_margen`, al menos 1 | 5 |
| `dias_aviso` | 7, 3 y 1 |
| `dias_aviso_previo`, a quienes ya la usaban | 15 |
| `version_minima`, `version_ultima`, `version_plazo`, `version_enlaces` (hasta 4, `https`) | vacíos = no se exige ni se avisa |
| `pago_automatico`, `comprobar_numero_sms` | apagados. El primero no se puede encender todavía |
| `pago_automatico_max`, importe hasta el que se confirma solo | vacío = sin tope |
| `precio_a_acordar`, `tarifa_en_ficha` | encendidos |

Un cambio vale desde ese momento y **nunca acorta** lo que alguien ya tenía. Todo cambio deja quién y cuándo.

## Reglas

1. **Nunca se corta un viaje acordado**: ni por pago, ni por bloqueo, ni por versión.
2. En pausa, el conductor puede acabar su viaje, ver lo suyo, pagar y escribir. No puede ponerse disponible, ver solicitudes ni salir en
   el mapa. Al cliente no se le dice la causa.
3. Un mensaje y un botón por causa: `sin_pagar`, `pago_en_revision`, `sin_uso`, `numero_repetido`, `bloqueado` (con motivo) y
   `version`.
4. Sin internet, la app sigue con lo último que supo; el servidor lo exige al conectarse.
5. **Pocos datos**: nada de consultas nuevas al abrir. Versión, causa, días y avisos van dentro de `abrir_app`, y solo si hay algo que decir.
6. **El servidor decide.** Los teléfonos leen y envían. Lo que escriba el conductor nunca activa nada por sí solo: tiene que existir el
   SMS que recibió quien cobra.
7. Las funciones de control solo las usa el rol `admin`, comprobado en el servidor.

8. **Al actualizar se baja solo lo que cambió**, no la app entera (regla del usuario, 23-12-2026). Ver «Actualizar».

## Actualizar

1. La app baja un **parche** entre la versión instalada y la nueva, y con él arma en el teléfono la APK completa. Android instala siempre
   una APK completa: lo que se ahorra es la descarga.
2. Antes de instalar comprueba el resumen SHA-256 y que lleve la misma firma. Si no cuadra, no instala.
3. Se publican parches desde las últimas versiones. Si no hay para la instalada, o falla, baja la app **sin el mapa**, avisando antes de
   cuánto pesa. El mapa solo se vuelve a bajar si cambia, y aparte.
4. La descarga se reanuda donde se cortó, y la APK armada se puede pasar a otro teléfono.

Medido el 23-12-2026 entre dos versiones seguidas (8d012b8 → 6c8321a, icono y botón nuevos), archivo por archivo con zstd: **2,5 MB** de parche.
Hecho en G7 con un formato propio: **1,5 MB** entre esas dos, y 25 MB la app entera sin mapa. Cómo va y cómo se publica: [16](16-actualizar.md).

## Contar el uso

Cuentan los viajes acordados y las **llamadas**: cada toque en «Llamar» o «SMS» de un cliente a un conductor. No se sabe si contestó. Se
guarda en el teléfono y viaja con la siguiente petición, en grupo. Para el mínimo cuentan **todos los viajes acordados**, también los que
cancela el conductor y los que cancela el cliente cuando ya había llegado (29-12-2026), y de las llamadas de un
mismo cliente, **una por periodo de 30 días** y conductor, para que nadie infle los números. El conductor ve justo lo que se le cuenta. Se
borra a los 13 meses.

## Precio del conductor: enseñarlo o no (decidido por el usuario, 23-12-2026: las dos cosas)

1. **En la oferta:** el conductor pone un precio o elige **«Precio a acordar»**. El cliente ve esas palabras y puede llamarle; las ofertas con
   precio salen primero. Antes de aceptar se le avisa de que el precio no está fijado. Al terminar, el conductor puede apuntar lo que cobró
   (opcional), para que «Mi día» sume bien; sin ese dato, el viaje cuenta pero no suma dinero.
2. **En su ficha pública:** tarifa orientativa, por viaje o por kilómetro, con su moneda, y un interruptor para enseñarla, como los del teléfono y
   la chapa. Lo oculto no sale del servidor. No obliga: el precio de cada viaje se sigue acordando en la oferta.
3. **Desde la app de control:** un interruptor para cada cosa (`precio_a_acordar`, `tarifa_en_ficha`), para todos o para un conductor
   concreto. Empiezan encendidos. Al apagar uno, lo ya enviado se queda como está, lo nuevo sigue la regla y la app no enseña la opción.

La versión ya instalada espera siempre un precio: no puede recibir ofertas sin él.

### Contrato (T1: `20261224070000` y `20261224071000`)

**Oferta.** `enviar_oferta` con `p_precio` y `p_moneda` en `null`, los dos y siempre enviados, es «a acordar». Uno solo: `23514`. Donde haya una oferta o un
viaje así, `precio` y `moneda` llegan `null` (dentro de `abrir_app`, no llegan). `ofertas_recibidas` ya viene ordenada: con precio primero.

- `23514` con `details: "falta_precio"`: hay que poner un precio, porque no tiene permiso o porque la app del cliente no lo entiende. El `message` lo
  explica y no se ha enviado nada; su oferta anterior sigue.
- **Lo entiende la app desde la 0.2.0**, según el último teléfono con el que se abrió la cuenta. La app que traiga T2 tiene que salir con esa versión o
  más, y ninguna 0.2.0 sin T2. Si alguien vuelve a una anterior, como cliente no recibe esas ofertas; un viaje ya acordado, o la oferta propia, le
  sale con precio `0` y moneda `A ACORDAR`.

**Lo cobrado.** `apuntar_cobrado(p_id, p_importe, p_moneda)`, con el id del viaje; no devuelve nada. Solo su conductor, con el viaje terminado (lo cierre quien lo
cierre), sin precio en la oferta, una vez y en los 7 días siguientes. Repetirla igual no hace nada; lo demás, `PT409`.

- `mi_dia` y `dia` de `abrir_app`: los que no tienen importe van en una fila sin moneda, la última. Lo apuntado suma en el día en que acabó el viaje:
  `[{"moneda": "CUP", "viajes_hoy": 2, "ganado_hoy": 550.00, "viajes_semana": 2, "ganado_semana": 550.00}, {"viajes_hoy": 1, "ganado_hoy": 0, "viajes_semana": 1, "ganado_semana": 0}]`
- `mis_viajes`: `"a_acordar": true` si no se fijó precio. Con `precio` y `moneda` al lado, es lo que apuntó, y solo le sale al conductor. Un viaje del que ya
  se bajó la fila no se vuelve a bajar al apuntarlo: la app cambia su copia.

**Tarifa.** `poner_tarifa(p_importe, p_moneda, p_por)`, con `viaje` o `km`; los tres `null` la quitan. Se enseña o no con `ensenar_en_ficha(p_tarifa)`. El conductor lee lo
suyo de `perfiles`: `tarifa, tarifa_moneda, tarifa_por, ficha_tarifa`. El cliente la recibe en `numeros_de_ficha`, al pedir los números de una ficha, y no en la
lista: allí iría en cada una de las hasta 60 fichas y quedaría 7 días en el teléfono aunque cambiara u ocultara.

```json
{"contada": true, "chapa": "P926001", "tarifa": {"importe": 250, "moneda": "CUP", "por": "km"}}
```

**Permisos.** `abrir_app` del conductor lleva `"permisos": {"precio_a_acordar": false}` solo con lo que **no** puede; si puede todo, no sale. `mis_permisos()` da
lo mismo. Con `tarifa_en_ficha` apagado la tarifa no sale ni se puede poner, pero sí quitar; no se borra, y vuelve al encenderlo.

En control, los generales van en `control_ajustes` y `control_cambiar_ajustes`. Los de uno, en `control_permisos(p_id, p_cambiada_en, p_permisos)`: `true` permitir, `false`
prohibir, `null` como todos; lo que no se dice no cambia. Funciona como las otras que cambian una licencia: devuelve `licencia`, donde solo sale lo que
se aparta (`"precio_a_acordar": false`), y quién y cuándo quedan en `cambios` de la ficha. Un cliente, u otra clave: `22023`.

| Bytes sin comprimir | |
|---|---|
| Al abrir, con todo permitido | 0 |
| Al abrir, con uno prohibido / los dos | 41 / 67 |
| «Mi día», si hay viajes sin importe | 76 |
| Oferta sin precio, frente a una con precio | 3 menos |
| Archivo, por viaje a acordar | 19 |
| Tarifa, al pedir los números de una ficha | 58 |

## Pago: lo que compara el servidor

La app de control solo mira los mensajes de `PAGOxMOVIL` que dicen que **llegó** dinero, y manda teléfono de quien paga (si viene), importe,
número de transacción, fecha y últimos 4 dígitos de la cuenta. El texto, el saldo y los demás mensajes no salen del teléfono.

| Comprobación | Si falla |
|---|---|
| El número de transacción no se ha usado | Se rechaza |
| Llegó a la cuenta de cobro | Por revisar |
| El importe es el esperado | Por revisar |
| El teléfono es el del conductor, o él dio ese número de transacción | Por revisar |

Si el mensaje no trae teléfono o pagó otra persona, el conductor **pega su propio SMS** y la app saca el número: no se le pide permiso para
leer sus mensajes (desde la ola 8, Android puede enseñarle a la app ese único SMS si él lo permite). El número es el mismo en los dos lados (visto en 2 transferencias). Entre un SMS y otro pueden pasar minutos: la app lo dice.
La app de control lee SMS, así que se instala directamente y no va a Google Play.

## Contrato con el servidor

Es lo que hay en `supabase/migrations/20261224*` (G1–G4, G9, S2, S3, P1 y P2). Fechas en ISO 8601. Códigos de error: `42501` sin permiso · `22023` petición
que no vale · `23514`/`23502` valor fuera de rango · `PT404` no existe · `PT409` ya se decidió otra cosa: hay que volver a mirar · `PT412`
hoy es gratis para todos: no hay plazo ni pago que tocar.

### Al abrir: `abrir_app(…)`

Mismos parámetros. **Si no hay nada que decir, responde igual que antes, byte por byte.** Lo que añade:

```json
{"licencia": {"estado": "activa", "tipo": "prueba", "dias_restantes": 44, "este_telefono": true,
              "cobro_desde": "2027-06-23T04:00:00+00:00", "pagar_antes": "2027-07-23T04:00:00+00:00"},
 "version": {"minima": "0.3.0", "ultima": "0.4.0", "plazo": "2027-01-10T05:00:00+00:00", "enlaces": ["https://…", "https://…"]}}
```

| Campo de `licencia` | Cuándo sale |
|---|---|
| `causa` | Solo en pausa: `sin_pagar`, `numero_repetido`, `sin_uso`, `bloqueado`, `version`, `numero_sin_comprobar` (solo con `comprobar_numero_sms`) o `pago_en_revision` (dijo que pagó hace menos de 3 días, o su pago está sin decidir) |
| `motivo` | Con `bloqueado` y `sin_uso`, lo que escribió el administrador; con `numero_repetido` y `version`, un texto fijo |
| `cobro_desde` | Al conductor, desde `dias_aviso_previo` antes de empezar el cobro hasta que empieza |
| `pagar_antes` | Al conductor: junto a `cobro_desde`; después, cuando le queda el mayor de `dias_aviso` o menos **y** llega al mínimo. En el margen (`dias_restantes` 0) es el día en que para |

- **La cuenta atrás solo se enseña si viene `pagar_antes`.** `dias_restantes` vale 30 fijo mientras no hay plazo: es para la primera
  versión de la app, que siempre lo enseña.
- `estado` en pausa: `caducada` con `sin_pagar` y `pago_en_revision`; `desactivada` con las demás. La app nueva mira `causa`.
- `version` sin `minima`: aviso. Con `minima` y `plazo`: obligatoria ese día. Con `minima` y sin `plazo`: obligatoria ya, y además
  `causa: "version"`. Se comparan como números (0.10 > 0.9). `enlaces`, por orden: si falla uno, el siguiente.
- Para `causa: "version"` cuenta la versión del teléfono de la licencia, no la de otro en que se abra la cuenta. Si no se conoce, no frena.
- Una versión obligatoria impide pedir, ofertar, aceptar y salir en el mapa. No impide nada de un viaje acordado.
- `verificar_licencia(p_instalacion_id)` devuelve lo mismo que `licencia`, y además `hasta`.

### El plazo del conductor

- Con `cobro_desde` vacío o futuro, nadie caduca. El cliente, nunca: solo lo bloquea un administrador, y puede cambiar de teléfono.
- Vence: el nuevo, `dias_prueba` después de entrar como conductor; el que ya estaba, `dias_prueba` después de `cobro_desde`. Para
  `dias_margen` después. Se da una vez: pasar a cliente y volver no lo repite.
- **Mínimo:** se miran los 30 días antes de vencer. Sin llegar, el servidor le da solo otros 30 (cada 10 min). `minimo_nuevo` es para quien
  entró con el cobro en marcha y aún no ha pagado nunca; `minimo_mes`, para los demás. Se cuenta como dice «Contar el uso».
- El mes en que llegó al mínimo queda decidido (`licencias.mes_decidido`): borrar después contactos o cuentas no se lo regala.
- Si un cambio de ajustes acortara a alguien que ya tenía su fecha dicha, el servidor se la guarda.

### Número, aparato o chapa repetidos

- Mientras es gratis, el número repetido trabaja como todos y no se le dice nada: solo queda en «Por revisar».
- Con el cobro en marcha entra sin prueba: en pausa con `numero_repetido` hasta que se decida. Al que ya estaba apuntado y nadie revisó le
  queda el margen desde `cobro_desde`: **hay que vaciar «Por revisar» antes de empezar a cobrar.**
- Los números usados se guardan como resumen con clave, también al borrar la cuenta. El mismo aparato que otro conductor se trata igual.
- La chapa repetida solo sale en la lista.

### Uso

`registrar_contactos(p_contactos jsonb)`, el cliente, hasta 50 cada vez; no devuelve nada:

```json
[{"id": "uuid del toque", "medio": "llamada", "hace_s": 3600, "ficha": "abcdefghijkl"},
 {"id": "…", "medio": "sms", "hace_s": 20, "viaje": "id de la solicitud"},
 {"id": "…", "medio": "llamada", "hace_s": 5, "guardado": "id de mis_conductores"}]
```

- `hace_s` son los segundos desde el toque **al enviar**, no la hora: el reloj del teléfono puede ir mal. Uno solo de `ficha`, `viaje` o
  `guardado`: la app no conoce el id del conductor.
- Repetir el envío no duplica. Lo que no vale, o tiene más de 7 días, se salta sin error: con respuesta buena se borra todo lo enviado.

`mi_uso()`, el conductor. `minimo` solo sale cuando ya se cobra. Cuenta igual que el cobro: cada viaje,
y una llamada por cliente en todo el periodo, puesta en su primer día. La del día de su viaje no suma:

```json
{"desde": "2027-06-23T04:00:00+00:00", "hasta": "2027-07-23T04:00:00+00:00", "cuenta": 3, "minimo": 5,
 "dias": [{"dia": "2027-07-02", "viajes": 1, "llamadas": 2}]}
```

### Control, solo `admin`

| Función | Qué hace |
|---|---|
| `control_ajustes()` | Un objeto con todos los ajustes y `cambios`: los 20 últimos, `{clave, antes, despues, correo, en}` |
| `control_cambiar_ajustes(p_cambios)` | Solo las claves que cambian; devuelve lo mismo que la anterior. `cobro_desde`: `null`, `"ahora"`, `"2027-06-23"` (medianoche de Cuba), `"2027-06-23T08:00"` (hora de Cuba) o con zona (`Z`, `-04:00`); nunca pasada. Otra cosa: `22023`. `version_plazo` se lee igual. `version_minima` va siempre con `version_plazo` (`null` = ya) y exige enlaces |
| `control_por_revisar(p_desde, p_limite)` | Lo pendiente: `id, tipo, creada_en, usuario_id, nombre, telefono, chapa, en_pausa, otros: [{id, nombre, creado_en}]`. `tipo`: `telefono_repetido`, `instalacion_repetida`, `chapa_repetida`. `otros` vacío: esa cuenta ya no existe |
| `control_resolver_revision(p_id, p_decision, p_nota)` | `dar_prueba` o `sin_prueba` (número y aparato); `visto` (chapa). Repetirla no cambia nada |
| `control_resumen()` | Los números de la primera pantalla |
| `control_conductores(p_filtros, p_orden, p_pagina)` | La lista, de 20 en 20 |
| `control_ficha(p_id)` | Todo lo de una persona, conductor o cliente |
| `control_activar(p_id, p_cambiada_en)` | Quita la pausa que puso un administrador; no cambia su plazo |
| `control_pausar(p_id, p_cambiada_en, p_motivo)` | Motivo de 3 a 200 letras, que la persona ve. No corta un viaje acordado |
| `control_alargar(p_id, p_cambiada_en, p_dias)` | De 1 a 365 días desde que vence o, si ya venció, desde hoy. Sin fecha de cobro no hay plazo: `PT412` |
| `control_telefono(p_id, p_cambiada_en, p_telefono)` | Pasa la licencia a otro de sus teléfonos (`telefonos[].id`). Sin `p_telefono`, la suelta para el próximo con el que entre |

En todas, lo vacío no sale y `p_id` es el id de la persona. Los días, semanas (de lunes a domingo) y meses son los de Cuba.

**Resumen.** Solo si hay algo: `pagos` (`por_confirmar`, `por_revisar`, `discrepancia`, `avisado`) y `falta`, haya fecha o no: lo que hay que
poner antes de cobrar (`tarifa`, `tarjeta`, `telefono`). `activos`: `hoy`, `semana` (7 días) y `total`. `viajes` son los acordados. `versiones`: las 10 más usadas, según el teléfono de
la licencia; sin `version`, no se sabe. Con cobro puesto sale `cobro_desde`; `gratis` dice si hoy se cobra o no:

```json
{"gratis": true, "por_revisar": 1, "hoy": {"viajes": 1, "pedidos": 2}, "mes": {"viajes": 10, "pedidos": 17},
 "activos": {"cliente": {"hoy": 3, "total": 8, "semana": 6}, "conductor": {"hoy": 3, "total": 50, "semana": 3}},
 "pausa": {"conductor": {"bloqueado": 1, "sin_pagar": 4}}, "versiones": [{"version": "0.4.0", "personas": 3}, {"personas": 2}]}
```

**Lista.** Los filtros se pueden juntar; uno desconocido da `22023`:

| Filtro | Valores |
|---|---|
| `rol` | `conductor` (si no se dice), `cliente` o `todos` |
| `texto` | Parte del nombre, del teléfono o de la chapa; da igual cómo se escriban. Teléfono y chapa, desde 3 letras |
| `estado` | `prueba`, `pagando`, `pausa`, `gratis` (cliente) o `sin_licencia` |
| `causa` | `sin_pagar`, `pago_en_revision`, `numero_repetido`, `sin_uso`, `bloqueado` o `version` |
| `ciudad`, `tipo`, `version` | Por dónde empieza la ciudad; transporte; versión exacta (`""` = no se sabe) |
| `uso` | `hoy`, `usan7`, `usan30`, `sin7`, `sin30` o `nunca`. Los tres últimos, solo con 7 días o más de alta |
| `periodo` | `hoy` o `mes`, en días de Cuba y con la misma cuenta que el resumen. No se junta con `dias` |
| `dias` | Bloques de 24 h hasta ahora: 30 si no se dice, hasta 365 |
| `min_viajes`, `min_llamadas`, `min_pedidos` | Mínimos en ese periodo. `min_pedidos`, solo para clientes |
| `tarifa` | El id de una tarifa, o `general` para quien no tiene otra puesta |

`p_orden`: `ultimo_uso`, `ultimo_uso_asc`, `uso` (viajes y llamadas), `uso_asc` o `nombre`. `p_pagina` empieza en 0. En la fila, `cliente: true`
si lo es, y `creado_en` si nunca la ha usado. `impedimento` sale solo con `sin7`, `sin30` y `nunca`; `pedidos`, solo en los clientes:

```json
{"mas": false, "filas": [{"id": "…", "nombre": "Ana Núñez", "telefono": "+53 5 923 0001", "chapa": "P923-001", "tipo": "moto",
  "ciudad": "Sagua", "estado": "prueba", "version": "0.4.0", "ultimo_uso": "2026-12-23T22:42:43+00:00", "viajes": 2, "llamadas": 1}]}
```

**Ficha.** 8 semanas y 6 meses, solo los que tienen algo. Aquí `llamadas` son todas, una al día por cliente: puede ser más que lo que cuenta para el
mínimo. Al cliente le salen `pedidos` en vez de `ofertas`. `vence` y `para`, solo si hay fecha de cobro. Los 20 últimos `cambios` de su licencia van
como `[antes, después]`; `por` es un correo, `servidor` o `usuario`. `yo: true` si es quien mira. En un conductor, `gratis: true` si hoy no se
cobra y `cobro_desde` si hay fecha; en su licencia, `tarifa` si no es la general:

```json
{"id": "…", "rol": "conductor", "nombre": "Aldo", "telefono": "+53 5 923 0003", "ciudad": "Sagua", "creado_en": "…", "ultimo_uso": "…",
 "vehiculo": {"tipo": "auto", "chapa": "P923003", "color": "Azul", "marca": "Lada", "plazas": 1},
 "licencia": {"estado": "pausa", "causa": "bloqueado", "motivo": "Quejas", "telefono": "id del teléfono", "cambiada_en": "2026-12-23T22:42:43.041827+00:00"},
 "telefonos": [{"id": "…", "modelo": "Redmi", "version": "0.4.0", "ultimo_uso": "…"}],
 "semanas": [{"desde": "2026-12-21", "viajes": 2, "ofertas": 2}], "meses": [{"desde": "2026-12-01", "viajes": 2, "ofertas": 2, "llamadas": 2}],
 "revisiones": [{"id": "…", "tipo": "chapa_repetida", "creada_en": "…", "decision": "visto", "resuelta_en": "…"}],
 "cambios": [{"en": "…", "por": "admin@…", "cambios": {"estado": ["activa", "desactivada"], "motivo": [null, "Quejas"]}}]}
```

**Cambiar una licencia.** `p_cambiada_en` es `licencia.cambiada_en` tal como vino, sin tocarle las milésimas. Las cuatro devuelven `licencia`
ya cambiada, con la suya nueva. `PT409`: alguien la cambió antes, o la orden sí llegó y se cortó la respuesta; se vuelve a abrir la ficha. Así,
repetir no alarga dos veces. Nadie puede pausarse a sí mismo (`22023`). Lo que se escriba directamente en `licencias` también queda apuntado.

#### Quién no la usa

La lista es `control_conductores` con `{"rol": "todos", "uso": "sin7"}` y orden `ultimo_uso_asc`; los ya desactivados van al final. Después:

| Función | Qué hace |
|---|---|
| `control_vista_previa_baja(p_usuarios, p_criterio)` | De 1 a 100 ids; `sin7`, `sin30` o `nunca`. Por persona: `id, nombre, ultimo_uso, impedimento` (vacío = se puede). No cambia nada |
| `control_desactivar_en_bloque(p_id, p_usuarios, p_criterio, p_motivo)` | `p_id` lo crea la app y **se repite en cada reintento**: no desactiva dos veces. Por persona: `id, nombre, resultado` |
| `control_deshacer_baja(p_id)` | `resultado`: `reactivada`, `cambiada` (un administrador la tocó después y no se pisa) o `error` |
| `control_bajas()` | Las 10 últimas: `id, creada_en, correo, criterio, motivo, desactivadas, reactivadas` |

- `resultado` es `desactivada`, `error` (sigue como estaba; los demás no se paran) o un impedimento: `yo`, `admin`, `sin_licencia`,
  `ya_desactivada`, `con_viaje`, `suscripcion`, `reciente` (menos de 7 días), `usada`; en la vista previa, también `no_existe`.
- El uso se vuelve a mirar al confirmar: quien la haya abierto mientras tanto no cae. La persona ve `causa: "sin_uso"` y el motivo.

### Pagar, el conductor

`mi_pago(p_pagar)`, solo al abrir su pantalla de pago (290 bytes; 330 con un pago hecho):

```json
{"debe": true, "vence": "2026-12-26T23:19:20+00:00", "para": "2026-12-31T23:19:20+00:00",
 "plan": {"nombre": "Normal", "importe": 500, "moneda": "CUP", "dias": 30}, "whatsapp": "5350000001",
 "cobro": {"tarjeta": "0000111122223333", "titular": "Titular Inventado", "telefono": "50000000"},
 "historial": [{"en": "…", "importe": 500, "moneda": "CUP", "medio": "transferencia", "hasta": "…"}]}
```

- `cobro` solo sale si le toca pagar, o con `p_pagar: true`: cuando toca «Pagar» antes de tiempo. Desde la ola 8 se guarda unos días, con la fecha en que se vio.
- `estado`: `en_revision` (no tiene que pagar otra vez) o `rechazado`, con `motivo`. Si no sale, nada pendiente.
- `gratis: true`: no hay nada que pagar. `despues`: el texto de su plan siguiente, si lo que debe ahora es de otro. `historial`: 6 pagos.

`avisar_pago(p_numero)`: «Ya pagué», con el número de su SMS o sin él (25 bytes). No da días de plan (desde la ola 8, entra en la lista de espera). Devuelve `{"estado": "en_revision"}`,
`{"estado": "confirmado", "hasta": "…"}` o `{"estado": "rechazado", "motivo": "…"}`. `22023`: el número no está completo. `PT409`: más de 5
números en un día, o aún no hay tarifa. Repetir el mismo no cuenta. Da igual que llegue antes que el SMS de quien cobra o después.

**Si su SMS no cuadra** (L9 de [18](18-pago-directo.md)), `avisar_pago` lleva lo que pagó en `p_importe` y, solo si no es lo debido, `p_moneda` (3 letras) y `p_tarjeta_fin` (4 cifras). Con otra
moneda o una tarjeta que no es nuestra pasa a `a_mano` enseguida: nada se confirma ni se rechaza por eso. Lo que no cuadra sale en `avisos[].no_cuadra`: `{importe, moneda, tarjeta}`, cada uno solo si
hace falta; cuando llega el dinero, manda lo que llegó. En `control_lista_espera`: `dice_importe`, `dice_moneda` y `dice_tarjeta`. «Puede ser de…» busca por lo que dijo que pagó.
`mi_pago` con id trae `tarjetas_valen`: las 4 últimas de las retiradas que aún le valen. `dice_tarjeta` es lo que dijo el teléfono; si de verdad es otra lo dice `privado.otra_tarjeta()`, con las tarjetas de ahora.

### Reglas del pago

- **Lo que se debe se copia de la tarifa** cuando le toca pagar (los días de `dias_aviso`, si llegó al mínimo) o dice que pagó. Cambiar la
  tarifa vale para el siguiente. El precio se le guarda 30 días: después, sin una transferencia suya por decidir, debe el de ahora.
- **Por adelantado:** los días se suman a los que quedaban. En el margen, cuentan desde que venció; ya en pausa, desde que se confirma.
- **Doble:** el segundo queda por revisar. El administrador lo confirma, y suma otro periodo, o lo rechaza y lo devuelve.
- **De menos o de más:** por revisar, nunca se confirma solo. Qué pasa al confirmarlo lo dicen [las reglas del pago](#las-reglas-del-pago-l19).
- **Si se aplaza o se quita la fecha de cobro**, los días pagados sin gastar se guardan y se suman a la prueba cuando vuelva a empezar.
- **Deshacer un pago** deja el plazo como si nunca se hubiera confirmado: lo que ya se había gastado no se le resta a lo que pagó o se le alargó
  después. El servidor apunta por orden lo que mueve el plazo de quien ha pagado (`privado.plazos`, solo suyo, 5 años).
- **Lo deshecho no es de nadie** hasta que se una: a quien lo tenía no le sale «en revisión» y ve cómo pagar.
- **A quien está al día no se le enseña un rechazo:** si no debe nada y le quedan días de un pago confirmado, no sale.
- Pagar quita la pausa por no usar la app; un bloqueo, no.
- **Cuánto se guarda:** los pagos, 5 años; después queda solo el dinero, la fecha y el número, para que no se use otra vez. Los números que
  dice el conductor, 90 días. De una transferencia que no es de nadie, el teléfono se borra a los 90 días.
- **Al borrar una cuenta** se borra lo que debía, los números que dijo y, de sus pagos, el teléfono, las notas y de quién eran. Queda el dinero.

### Las reglas del pago (L19)

Decididas por Josué el 1-1-2027 (`20270101100000_reglas_del_pago.sql`). Son tres ajustes de la función `pago`: se leen con `control_funciones()` y se cambian
con `control_cambiar_funcion('pago', …)`, con la validación y el historial de los demás.

| Ajuste | Valores (el primero, de inicio) | Qué hace |
|---|---|---|
| `otra_tarjeta` | `pausa` · `sigue` | Quien pagó a una tarjeta que no es nuestra deja de trabajar por ese aviso. Si le quedan días o margen, los conserva |
| `dos_partes` | `al_completar` · `decide_admin` | Un pago que no llega se cuenta como parte, sin días; los da todos el que completa el importe. Con `decide_admin`, hay que decir los días |
| `lo_que_sobra` | `proponer` · `nada` | A control le sale cuántos días corresponden a lo que pagó, enteros y a favor del conductor: 600 de 500 por 30 días, 36. Se dan solo si los manda en `p_dias` |

**A otra tarjeta.** Con la de los [avisos rechazados](#casos-raros-del-pago-l24), la excepción a «Ya pagué» sigue trabajando. Se calcula cada vez con las tarjetas de ahora; si no está claro, no para. Se levanta al confirmarse un pago,
al llegar el pago bueno, si la tarjeta pasa a ser nuestra, o con `control_decidir_aviso(p_id, p_cambiada_en, 'seguir')` (también al reabrir un aviso rechazado). **Corregir el número
no la levanta:** control ve el nuevo en `numero` y `otra_tarjeta` sigue. Tampoco otro aviso suyo, que no trae `pausa`: si está parado lo dice `verificar_licencia`. Lo que ya está en
marcha, viaje, domicilio o ayuda, se termina.

**En dos partes.** Se suman los pagos confirmados de la misma cuota y en su moneda. Mientras un pago está por revisar, trabaja; contada la parte, si no le quedan días, está en pausa hasta que
avise del resto. La cuota guarda su precio aunque cambie la tarifa. Si el administrador manda `p_dias`, valen esos y la cuota queda cerrada, falte o sobre. Con partes, el pago que completa
también espera a un administrador. Al contarse una parte, al conductor le llega el aviso `pago_parte`.

Claves nuevas para **viajes** (las de antes no cambian):

| Dónde | Clave | Qué es |
|---|---|---|
| `mi_pago` | `partes` | `{"total": 500, "pagado": 300, "falta": 200, "moneda": "CUP"}`, solo si hay una parte pagada. `plan.importe` es entonces **lo que falta**, y no sale `plan.descuento` |
| `mi_pago`, `historial[]` | `parte` | `true`: llegó y no dio días; no trae `hasta` |
| `mi_pago` y `mis_avisos_pago`, cada aviso; `avisar_pago` con id | `pausa` | `ya` (está en pausa por esto) o `al_vencer` (lo estará al acabar sus días). La tarjeta está en `no_cuadra.tarjeta` |
| Los mismos | `falta` | Ese pago es una parte y falta esto. Con `estado: "confirmado"`, no decir que el plan está activo |
| `verificar_licencia` | `motivo` | Con causa `pago_en_revision` o `sin_pagar`, el texto ya escrito, si es por una de estas reglas |
| `verificar_licencia`, `espera` | `pausa`, `tarjeta` | Como arriba, con las 4 últimas de la tarjeta a la que pagó |

En pausa por otra tarjeta, `cobro` solo sale con `p_pagar: true`, como en cualquier pago en revisión.

Claves nuevas para **control**:

| Dónde | Clave | Qué es |
|---|---|---|
| `control_lista_espera` | `otra_tarjeta` | Las 4 últimas, si de verdad no es nuestra. Es la que se enseña; `dice_tarjeta` es lo que dijo el teléfono |
| | `pausa` | `ya` o `al_vencer`. Con ella, `urgente: true`, sale la primera y se puede mandar `seguir` |
| | `deja_seguir` | `true`: un administrador dijo que siga. En `cambios`, `hecho: "sigue"` |
| `resumen_pagos` | `espera_otra_tarjeta` | Cuántos. También cuentan en `espera_vencida` |
| Cada pago | `parte` | `true`: confirmado sin días |
| | `cuota` | Solo si no pagó justo lo que debía: `{importe, moneda, ya, falta, sobra, dias, al_confirmar}`. `ya`: las otras partes. `dias`: los que corresponden |
| | `cuota.al_confirmar` | Qué pasa **sin** `p_dias`: `dias` (da `dias`), `parte` (se cuenta y no da días) o `elegir` (`22023`, `faltan_dias`: se proponen `dias`, si vienen, y se mandan en `p_dias`) |

Errores nuevos, `PT409`: `cuota_completa`, al deshacer una parte antes que el pago que dio los días; `cuota_siguiente`, al deshacer ese pago si la cuota siguiente ya tiene una
parte; `estado`, al mandar `seguir` a quien no está parado por esto.

### Casos raros del pago (L24)

`20270101120000_huecos_del_pago.sql`. Lo que no se puede saber solo queda `por_revisar` y lo decide una persona.

**Avisos rechazados.** Decidido por Josué el 1-1-2027. Quien ya tuvo varios avisos «Ya pagué» rechazados por una persona, y cuyo dinero no llegó, en el siguiente espera en pausa hasta que
llega lo que debe o se manda `control_decidir_aviso(…, 'seguir')`. Cuentan los de los 12 meses antes del aviso, y los de una misma deuda, una vez. No cuenta si el dinero apareció, si se reabrió,
si al rechazarlo esa deuda ya estaba pagada, o si ese pago se apuntó a mano (efectivo o captura), antes o después de rechazarlo: no se sabe cuándo lo dio.
Si le quedan días, los conserva; quien ya esperaba al llegar la regla sigue trabajando.

| Ajuste de `pago` | Inicial | Límites |
|---|---|---|
| `avisos_falsos` | 2 | 0–10; con 0, nunca |
| `peticiones_minuto` | 120 | 30–1000, por persona |

Para **viajes**:

| Dónde | Clave | Qué es |
|---|---|---|
| Donde sale `pausa` (`mi_pago`, `mis_avisos_pago`, `avisar_pago` con id, `espera` de `verificar_licencia`) | `pausa_por` | `tarjeta` o `avisos`. Con `avisos` no hay tarjeta que enseñar: decir que lo estamos buscando y que al llegar vuelve a trabajar |
| `verificar_licencia` | `motivo` | El texto ya escrito, también con `avisos` |
| `avisar_pago`, `mi_pago` con id, `borrar_mi_cuenta` | error `PT429`, `muchas_peticiones` | Demasiadas veces en un minuto: no se pierde nada, se repite más tarde |

Para **control**:

| Dónde | Clave | Qué es |
|---|---|---|
| `control_lista_espera` | `pausa` sin `otra_tarjeta` | Es por los avisos rechazados. También `urgente`, la primera, y vale `seguir` aunque ya haya llegado una parte (`pago`) |
| | `conductor.avisos_falsos` | Cuántos lleva en 12 meses, sin contar este |
| `resumen_pagos` | `espera_avisos_falsos` | Cuántos, sin los que ya van en `espera_otra_tarjeta`. También cuentan en `espera_vencida` |
| Cada pago | `razones` | Nuevas: `reclamado` y `numero_repetido`. No se van hasta confirmarlo, unirlo o rechazarlo |
| | `numero` | Con `numero_repetido`, el de su mensaje: puede salir en dos pagos |
| | `puede_ser` | También con `varios_conductores`, si otro espera ese importe sin dar número y el dueño del teléfono ni avisó ni abrió el pago en los 7 días antes de pagar. Se aclara solo si el dueño avisa después o si llega el pago del otro |

Un pago rechazado sin dueño vuelve a `por_revisar` cuando alguien da su número, con esa persona propuesta y un aviso a los administradores. Si se rechaza otra vez, queda así.

### Tarifas y pagos, solo `admin`

Los `p_id` nuevos los crea la app y se repiten en cada reintento: la misma orden dos veces cuenta una.

| Función | Qué hace |
|---|---|
| `control_datos_cobro(p_cambios)` | `tarjeta` (16 cifras), `titular`, `telefono`, `whatsapp`. Con fecha de cobro, tarjeta y teléfono se cambian pero no se quitan (`PT409`). Sin `p_cambios`, solo los devuelve. En `control_ajustes().cambios` salen como `cobro_tarjeta`…, con las 4 últimas cifras |
| `control_tarifas()` | `id, nombre, importe, moneda, cada_dias, para, general, archivada, personas, mensaje` |
| `control_guardar_tarifa(p_id, p_datos)` | Crea o cambia; devuelve la lista. Al poner una `general` se quita la anterior. `PT409`: quitar la general sin poner otra, o archivar una que alguien tiene. En `cambios`, clave `tarifa` |
| `control_vista_previa_tarifa(p_tarifa, p_usuarios, p_filtros)` | Una lista o un filtro de `control_conductores`, hasta 1000. `p_tarifa` vacía: volver a la general |
| `control_asignar_tarifa(p_id, p_tarifa, p_cuantos, p_usuarios, p_filtros)` | `p_cuantos`: las `personas` de la vista previa; si ya no son las mismas, `PT409` |
| `control_asignaciones()`, `control_deshacer_asignacion(p_id)` | Las 10 últimas, `{id, creada_en, correo, tarifa, personas, devueltas}`, y deshacer: solo a quien sigue con ella |
| `control_recibir_sms(p_lote)` | Hasta 50 transferencias recibidas |
| `control_pagos(p_estado, p_pagina, p_usuario)` | `por_confirmar`, `por_revisar`, `confirmado`, `rechazado`, `discrepancia` o `avisado` (dice que pagó y no ha llegado nada), de 20 en 20. Con `p_usuario`, el estado puede ir vacío |
| `control_confirmar_pago(p_id, p_usuario, p_cambiada_en, p_dias)` | `p_usuario`: el conductor que se ve en pantalla; si ya es otro, `PT409`. `p_dias`, obligatorio si no pagó justo lo que debía |
| `control_rechazar_pago(p_id, p_cambiada_en, p_motivo)` | De 3 a 200 letras, que el conductor ve |
| `control_unir_pago(p_id, p_cambiada_en, p_usuario)` | Dice de quién es, también en uno rechazado. Falta confirmarlo, aunque esté el modo automático |
| `control_registrar_pago(p_id, p_usuario, p_medio, p_importe, p_nota, p_dias, p_numero, p_otro_mas)` | `efectivo` o `manual`, ya confirmado. `p_numero`, si la captura lo trae: su SMS no contará otra vez. Uno ya usado no vale, tampoco el que tenía un pago antes de juntarse |
| `control_deshacer_pago(p_id, p_cambiada_en, p_motivo)` | Quita los días que dio. La transferencia vuelve a `por_revisar`; lo apuntado a mano queda rechazado, salvo que su SMS haya llegado |
| `control_aceptar_pago(p_id, p_cambiada_en)` | Una `discrepancia` que está bien: deja de salir |
| `control_juntar_pago(p_id, p_cambiada_en, p_con, p_con_cambiada_en)` | La transferencia `p_id`, sin confirmar, es el pago `p_con` que ya se apuntó a mano, con número o sin él, y aún sin su mensaje. Queda uno, con el número de la transferencia, y no da más días |

Vista previa: `desde` y `hasta` son el primer y el último día en que alguien la pagará por primera vez. `mensaje` es lo que verán en su
pantalla de pago:

```json
{"personas": 2, "deben_la_anterior": 1, "ya_la_tienen": 3, "no_conductores": 1, "desde": "…", "hasta": "…",
 "mensaje": "Tu plan es «Normal»: 500 CUP cada 30 días."}
```

Los SMS: cualquier otro dato en el lote lo rechaza entero (`22023`), para que nunca salgan el texto ni el saldo. `telefono` y `cuenta`, si
vienen; `moneda`, CUP si no se dice. Lo que no se entiende vuelve como `no_vale`:

```json
[{"id": "uuid", "numero": "FALSO00000001", "importe": 500, "moneda": "CUP", "fecha": "2027-07-20", "cuenta": "3333", "telefono": "50000000"}]
[{"id": "uuid", "estado": "por_revisar", "razones": ["importe"], "conductor": "Ana"}]
```

Cada pago ocupa unos 550 bytes. `tambien`: otros que dicen que ese número es suyo:

```json
{"mas": false, "filas": [{"id": "…", "estado": "por_revisar", "cambiada_en": "2027-07-20T15:04:05.123456+00:00", "razones": ["importe"], "medio": "transferencia", "importe": 400, "moneda": "CUP",
  "numero": "FALSO00000002", "telefono": "50000000", "cuenta": "3333", "fecha": "2027-07-20", "recibido_en": "…",
  "conductor": {"id": "…", "nombre": "Ana", "telefono": "+53 …"}, "esperado": {"nombre": "Normal", "importe": 500, "moneda": "CUP", "dias": 30},
  "tambien": [{"id": "…", "nombre": "Abel"}], "cambios": [{"en": "…", "por": "admin@…", "hecho": "unido", "detalle": "Ana"}]}]}
```

`hecho`: `unido`, `confirmado`, `rechazado`, `deshecho`, `aceptado`, `juntado` o `reclamado` (dio su número alguien después de rechazarlo sin dueño); `por: "servidor"` si fue el modo automático. Confirmado lleva `dias` y `hasta`; a mano,
`nota`. `avisado` trae `avisado_en`, `conductor`, lo que debe y los `numeros` que ha dicho. Al encender el modo automático, lo que ya
estaba `por_confirmar` se confirma en unos 10 minutos.

| Razón | Qué enseñar |
|---|---|
| `sin_conductor` | No se sabe de quién es: únelo a mano |
| `varios_conductores` | Puede ser de más de uno |
| `telefono_de_otro` | Ese teléfono lo usó antes otro conductor |
| `muchos_numeros` | Ha dicho demasiados números |
| `importe`, `cuenta`, `fecha` | No es lo que debe, no llegó a la cuenta de cobro o es de otra fecha |
| `doble` | Ya tiene otro pago reciente o sin decidir |
| `bloqueado`, `gratis`, `sin_tarifa` | Está bloqueado, aún no se cobra o no hay tarifa |
| `deshecho` | Se confirmó y se deshizo: no se decide solo hasta que se una a mano. Con `varios_conductores`, otro dice que es suyo |
| `telefono_nuevo` | Solo se le reconoce por el teléfono, y lo lleva puesto menos de 30 días. Sigue `por_confirmar`, pero no se confirma solo |
| `reclamado` | Se rechazó sin saber de quién era y después alguien dio su número |
| `numero_repetido` | Su número ya lo llevaba otro pago, con otro importe o fecha |
| `fallo` | No se pudo comparar: míralo a mano |

#### Cambios tras la revisión

Lo que cambia para las pantallas ya empezadas:

1. **`p_cambiada_en`, obligatorio** en confirmar, rechazar, unir, deshacer y aceptar: es `cambiada_en` del pago tal como vino, sin tocarle las
   milésimas, como en las licencias. Si no coincide, `PT409` con `details: "cambio"`: se vuelve a pedir la lista. Un reintento tras un
   corte también da `PT409`, aunque la orden llegara. `control_registrar_pago` sigue como antes: repetir el mismo `p_id` no hace nada.
2. **`22023` con `details: "faltan_dias"`**, al confirmar o apuntar: no pagó justo lo que debía. Se piden los días y se repite con `p_dias`.
3. **`PT409` al apuntar a mano**, con `details`: `doble` (ya tiene otro pago reciente o sin decidir: se pregunta y, si es otro de verdad, se
   repite con `p_otro_mas: true`) o `numero_usado` (está en la lista: se confirma allí).
4. **`PT409` con `details: "falta_dato_cobro"`** al poner o cambiar `cobro_desde`: el `message` dice lo que falta. Los demás ajustes no se frenan.
   Quitar la fecha se puede siempre. Si con el cobro en marcha faltara un dato, nadie para por no pagar y, al ponerlo, vuelven a tener el margen.
5. **`PT409` con `details: "aun_no"`** al encender `pago_automatico`: «Disponible más adelante». No se abre hasta probarlo con una transferencia
   real. `pago_automatico_max` ya se puede poner: por encima de ese importe, un pago se queda `por_confirmar`.
6. **`razones` también sale en `por_confirmar`**, de momento solo con `telefono_nuevo`: hay que enseñarla antes de confirmar.
7. **`discrepancia`**: el SMS de un pago ya apuntado a mano dice otro importe, moneda o teléfono. El pago sigue confirmado. Se acepta con
   `control_aceptar_pago` o se deshace, y entonces queda como la transferencia que dice el SMS. En la respuesta de `control_recibir_sms`, `"discrepancia": true`.
8. Al confirmar uno, los demás del mismo conductor sin decidir quedan `por_revisar` con `doble`.
9. `falta` sale en el resumen aunque no haya fecha de cobro.

Confirmar con otros días, un error y un pago con discrepancia:

```json
{"p_id": "…", "p_usuario": "…", "p_cambiada_en": "2027-07-20T15:04:05.123456+00:00", "p_dias": 10}
{"code": "PT409", "details": "doble", "message": "Ya tiene otro pago reciente o sin decidir: puede ser el mismo"}
{"id": "…", "estado": "confirmado", "medio": "manual", "importe": 500, "cambiada_en": "…",
 "discrepancia": {"importe": 50, "moneda": "CUP", "fecha": "2027-07-20", "cuenta": "3333", "telefono": "50000000"}}
```

#### Juntar y primer pago (`20261224090000` y `20261224091000`)

Todo es nuevo: lo que ya había no cambia de nombre ni de sitio. En cada pago de `control_pagos` y de las funciones que devuelven uno:

- `primero: true`: es el primer pago confirmado de esa persona, o lo sería al confirmarlo. Si no sale, ya tenía otro, no se sabe de quién es o está
  rechazado.
- `juntar_con`, en una transferencia sin confirmar: hasta 3 pagos de esa persona apuntados a mano y sin su mensaje. Puede ser uno de ellos. Con `numero`
  si se apuntó con uno; esos, solo si son de los mismos 10 días.

```json
{"id": "a…", "estado": "por_revisar", "razones": ["doble"], "cambiada_en": "2027-07-21T10:00:00.123456+00:00", "medio": "transferencia", "numero": "FALSO00000003",
 "juntar_con": [{"id": "b…", "cambiada_en": "2027-07-20T15:04:05.123456+00:00", "medio": "manual", "importe": 500, "moneda": "CUP", "fecha": "2027-07-20", "nota": "Captura"}]}
```

`control_juntar_pago` recibe los dos `id` con su `cambiada_en`, y devuelve el que queda, con el número y los `cambios` de los dos:

```json
{"p_id": "a…", "p_cambiada_en": "2027-07-21T10:00:00.123456+00:00", "p_con": "b…", "p_con_cambiada_en": "2027-07-20T15:04:05.123456+00:00"}
{"id": "b…", "estado": "confirmado", "medio": "manual", "numero": "FALSO00000003", "importe": 500, "primero": true, "nota": "Captura", "dias": 30,
 "cambios": [{"en": "…", "por": "admin@…", "hecho": "confirmado"}, {"en": "…", "por": "admin@…", "hecho": "juntado", "detalle": "FALSO00000003"}]}
```

- La transferencia puede estar rechazada: así se arregla una que se rechazó por repetida. El `id` de la transferencia deja de existir.
- Si el importe o la moneda no son los apuntados, queda con `discrepancia`. Si después se deshace, vuelve como la transferencia que era.
- `PT409` con `details: "cambio"`: cambió uno de los dos, o la orden sí llegó y se cortó la respuesta; se vuelve a pedir la lista. Con
  `details: "otra_persona"`: antes hay que decir de quién es (`control_unir_pago`). Sin `details`: uno de los dos no se puede juntar.

## Comprobar el número por SMS (P7, `20261224100000`)

Hecho en el servidor y **apagado** (`comprobar_numero_sms`). Apagado no añade ni un byte, no cambia nada a nadie y sus funciones contestan `{"estado": "apagado"}`.

### Recorrido

1. El conductor toca «Comprobar mi número». La app pide un código y abre su aplicación de mensajes con el texto y el número ya puestos: solo toca
   «Enviar». La app no pide permiso para leer ni mandar mensajes.
2. El SMS llega al `telefono` de los datos de cobro. No hay otro dato que poner: es el teléfono que ya recibe los de `PAGOxMOVIL` y donde está la app de
   control.
3. La app de control reconoce el mensaje por su forma y manda al servidor desde qué número llegó y el código. El servidor compara.
4. El conductor lo ve al volver a abrir la app o esa pantalla. No se le manda nada.

**Qué lee la app de control.** Solo mensajes cuyo texto entero es `SVM` y 8 cifras (`^\s*SVM[ -]?(\d{8})\s*$`, sin mirar mayúsculas), y solo con el ajuste encendido. De los
demás no guarda ni manda nada. De estos salen cuatro datos: un id, el número que lo envió, el código y hace cuánto llegó.

**Coste.** Un SMS nacional corto, una sola vez por número: alrededor de 1 CUP según [Fonoma](https://help.fonoma.com/es/articles/11345635-mobile-services-and-rates-in-cuba) (por confirmar con ETECSA), o uno de su
paquete. La app lo dice antes. A quien cobra no le cuesta nada.

### Mientras tanto, el conductor trabaja

- El nuevo empieza **ya, con su prueba entera**, y tiene `dias_margen` (5) para mandar el SMS. Solo se pide con el cobro en marcha.
- **Si el teléfono de quien cobra está apagado o sin internet, nadie para.** El plazo solo cuenta cuando ese teléfono ha leído sus mensajes después de que
  venciera (`p_al_dia`). Si nunca lee, nunca para nadie.
- Si vence y no hay SMS: pausa con `causa: "numero_sin_comprobar"` y a «Por revisar» (`telefono_sin_comprobar`). Sale de ella al llegar el SMS, si
  paga o si un administrador le da la prueba. No corta un viaje acordado.
- **Código:** vale 7 días y se cuenta cuándo **llegó** al teléfono, no cuándo se leyó. Pedirlo otra vez da el mismo; nuevos, 5 al día.

### Reglas

- **Comprobado:** no pasa por «Por revisar» si no hay otro motivo (el aparato repetido lo es), también si otro escribió ese número antes sin comprobarlo. Lo que un
  administrador ya decidió se queda.
- **Lo comprobó antes otra cuenta**, aunque ya no exista: a «Por revisar». Con `dar_prueba`, la marca pasa a la nueva y la otra la pierde.
- **Cambiar de número** quita la marca y, a quien entró con el cobro en marcha, le da los mismos días para comprobar el nuevo. Cambiarlo más veces no da más.
- **Pagos:** el número comprobado deja de contar como `telefono_nuevo`, y como `telefono_de_otro` si el otro solo lo escribió.
- **Al encender**, a los que ya estaban no se les pide ni se les para: pueden hacerlo si quieren. Hace falta el `telefono` de cobro (`PT409`, `falta_dato_cobro`);
  después se puede cambiar, pero no quitar. **Al apagar** se quitan los plazos, y al volver a encender nadie para de golpe.

### Qué protege y qué no

- El código no es un secreto: cada uno vale para una cuenta y un número, y lo que cuenta es desde qué número llega. Uno adivinado, repetido o de otra cuenta no comprueba a quien
  lo manda. Desde otra línea, el conductor ve `otro_numero` y lo manda desde la buena.
- **El remitente de un SMS se puede falsificar.** Por eso esto no confirma pagos ni quita un bloqueo, y el número que ya comprobó otro lo decide una persona. Hay que tenerlo
  en cuenta antes de abrir `pago_automatico`.
- Quien tenga varias líneas de verdad puede comprobarlas todas: queda el aviso del aparato repetido.
- A un número usado antes de encender el ajuste, sin comprobar, le queda como mucho una prueba más.
- **Se guarda:** el código con su número, 30 días; la marca, mientras tenga ese número; y el resumen con clave de los ya comprobados, como los usados. Si llega desde otro número, ese
  número no se guarda.

### Contrato

**Conductor.** `abrir_app` lleva `numero` solo si está encendido y no lo ha comprobado. `antes` (hasta cuándo puede trabajar sin hacerlo) solo sale si le toca:

```json
{"numero": {"estado": "sin_comprobar", "antes": "2027-07-06T15:04:05+00:00"}}
```

`mi_numero()` y `pedir_codigo_numero()` devuelven lo mismo; la segunda, además, crea el código si hace falta (`PT409`: más de 5 en un día). Un cliente: `23514`.

```json
{"estado": "esperando", "texto": "SVM 12345678", "enviar_a": "50000000", "caduca": "2027-07-08T15:04:05+00:00", "antes": "2027-07-06T15:04:05+00:00", "sin_leer": true}
```

| `estado` | Qué enseñar |
|---|---|
| `apagado` | Nada: ni el botón |
| `sin_comprobar` | «Comprobar mi número» |
| `esperando` | El botón para mandar el SMS. Con `sin_leer`: «Aún no hemos leído los mensajes. No tienes que mandarlo otra vez» |
| `otro_numero` | Igual que `esperando`, y «Llegó desde otra línea: mándalo desde el número de tu cuenta» |
| `comprobado` | «Número comprobado» |
| `en_revision` | «Ese número lo comprobó antes otra cuenta. Lo estamos revisando» |
| `de_otra_cuenta` | Se revisó y no se le dio: escribir o cambiar de número |

**Control.** `control_recibir_numeros(p_lote, p_al_dia)`, hasta 50. Cualquier otro dato rechaza el lote (`22023`). Repetirlo no cambia nada:

```json
{"p_lote": [{"id": "uuid", "telefono": "+5350000000", "codigo": "12345678", "hace_s": 3600}], "p_al_dia": true}
{"filas": [{"id": "uuid", "estado": "comprobado", "conductor": "Ana"}]}
```

- `estado`: `comprobado`, `por_revisar`, `otro_numero`, `caducado` (o cambió de número), `no_coincide` y `no_vale`. Con cualquiera, se borra de la cola.
- `p_al_dia: true`, solo en el último lote de un repaso completo, y **aunque no haya mensajes** (`[]`). No antes de 10 minutos desde que se encendió el teléfono: los SMS
  retenidos tardan en entrar. Solo desde el teléfono que lleva la línea de cobro.
- `control_ficha` lleva `numero_comprobado: true`. En «Por revisar», `telefono_sin_comprobar` se decide con `dar_prueba` o `sin_prueba`, y `otros` va vacío. `comprobado`
  es una decisión que pone el servidor. El filtro `causa` admite `numero_sin_comprobar`.

**Antes de encenderlo:** las dos apps publicadas con su parte, y probarlo con un SMS real desde una línea de Cuba, para ver cómo llega escrito el remitente.

**Alternativas miradas.** Una llamada perdida no cuesta, pero exige leer el registro de llamadas, no lleva código y hace sonar el teléfono de quien cobra. Por WhatsApp habría que comprobarlo a
mano. El SMS de un pago ya trae el teléfono de quien paga, pero llega después de la prueba. Lo que añade el SMS es frenar pruebas con números inventados, y eso solo importa con el
cobro en marcha: hasta entonces no hay prisa por encenderlo.

## Ayuda y guías

- Una pieza común de Flutter: oscurece la pantalla, deja ver una parte y la explica con «Siguiente», «Atrás» y «Salir».
- Los pasos son **datos** (pantalla, parte que señala, título, texto), en un solo sitio por app. De ahí salen la ayuda y el PDF.
- Un paso cuya parte no está en pantalla se salta. No sale sola durante un viaje ni toca nada por el usuario. Funciona sin internet, con
  letra al 200 % y con lector de pantalla.
- Guías en PDF: cliente, conductor y control. Capturas reales con datos inventados, zona sombreada y pasos numerados. Se hacen al final.
