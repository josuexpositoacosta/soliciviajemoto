# 15 · App de control, cobro, versiones y ayuda

Decidido punto por punto con el usuario el 23-12-2026. Tareas y estado: [08](08-tareas.md), olas 4 a 6. Lo que aquí contradiga
a [05](05-app-admin.md) o [06](06-fases.md), manda este documento.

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
| `dias_margen` | 5 |
| `dias_aviso` | 7, 3 y 1 |
| `dias_aviso_previo`, a quienes ya la usaban | 15 |
| `version_minima`, `version_ultima`, `version_plazo`, `version_enlaces` (hasta 4, `https`) | vacíos = no se exige ni se avisa |
| `pago_automatico`, `comprobar_numero_sms` | apagados |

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
guarda en el teléfono y viaja con la siguiente petición, en grupo. Un mismo cliente cuenta como mucho una vez al día por conductor, para
que nadie infle los números. El conductor puede ver lo que se le cuenta. Se borra a los
13 meses.

## Precio del conductor: enseñarlo o no (decidido por el usuario, 23-12-2026: las dos cosas)

1. **En la oferta:** el conductor pone un precio o elige **«Precio a acordar»**. El cliente ve esas palabras y puede llamarle; las ofertas con
   precio salen primero. Antes de aceptar se le avisa de que el precio no está fijado. Al terminar, el conductor puede apuntar lo que cobró
   (opcional), para que «Mi día» sume bien; sin ese dato, el viaje cuenta pero no suma dinero.
2. **En su ficha pública:** tarifa orientativa, por viaje o por kilómetro, con su moneda, y un interruptor para enseñarla, como los del teléfono y
   la chapa. Lo oculto no sale del servidor. No obliga: el precio de cada viaje se sigue acordando en la oferta.
3. **Desde la app de control:** un interruptor para cada cosa (`precio_a_acordar`, `tarifa_en_ficha`), para todos o para un conductor
   concreto. Empiezan encendidos. Al apagar uno, lo ya enviado se queda como está, lo nuevo sigue la regla y la app no enseña la opción.

La versión ya instalada espera siempre un precio: no puede recibir ofertas sin él.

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
leer mensajes. El número es el mismo en los dos lados (visto en 2 transferencias). Entre un SMS y otro pueden pasar minutos: la app lo dice.
La app de control lee SMS, así que se instala directamente y no va a Google Play.

## Contrato con el servidor

Lo de G1–G4 es lo que hay en `supabase/migrations/20261224*`. Fechas en ISO 8601. Códigos de error: `42501` sin permiso · `22023` petición
que no vale · `23514`/`23502` valor fuera de rango · `PT404` no existe · `PT409` ya se decidió otra cosa.

### Al abrir: `abrir_app(…)`

Mismos parámetros. **Si no hay nada que decir, responde igual que antes, byte por byte.** Lo que añade:

```json
{"licencia": {"estado": "activa", "tipo": "prueba", "dias_restantes": 44, "este_telefono": true,
              "cobro_desde": "2027-06-23T04:00:00+00:00", "pagar_antes": "2027-07-23T04:00:00+00:00"},
 "version": {"minima": "0.3.0", "ultima": "0.4.0", "plazo": "2027-01-10T05:00:00+00:00", "enlaces": ["https://…", "https://…"]}}
```

| Campo de `licencia` | Cuándo sale |
|---|---|
| `causa` | Solo en pausa: `sin_pagar`, `numero_repetido`, `sin_uso`, `bloqueado` o `version`. `pago_en_revision` llega con P2 |
| `motivo` | Con `bloqueado` y `sin_uso`, lo que escribió el administrador; con `numero_repetido` y `version`, un texto fijo |
| `cobro_desde` | Al conductor, desde `dias_aviso_previo` antes de empezar el cobro hasta que empieza |
| `pagar_antes` | Al conductor: junto a `cobro_desde`; después, cuando le queda el mayor de `dias_aviso` o menos **y** llega al mínimo. En el margen (`dias_restantes` 0) es el día en que para |

- **La cuenta atrás solo se enseña si viene `pagar_antes`.** `dias_restantes` vale 30 fijo mientras no hay plazo: es para la primera
  versión de la app, que siempre lo enseña.
- `estado` en pausa: `caducada` con `sin_pagar`; `desactivada` con las demás. La app nueva mira `causa`.
- `version` sin `minima`: aviso. Con `minima` y `plazo`: obligatoria ese día. Con `minima` y sin `plazo`: obligatoria ya, y además
  `causa: "version"`. Se comparan como números (0.10 > 0.9). `enlaces`, por orden: si falla uno, el siguiente.
- Una versión obligatoria impide pedir, ofertar, aceptar y salir en el mapa. No impide nada de un viaje acordado.
- `verificar_licencia(p_instalacion_id)` devuelve lo mismo que `licencia`, y además `hasta`.

### El plazo del conductor

- Con `cobro_desde` vacío o futuro, nadie caduca. El cliente, nunca: solo lo bloquea un administrador, y puede cambiar de teléfono.
- Vence: el nuevo, `dias_prueba` después de entrar como conductor; el que ya estaba, `dias_prueba` después de `cobro_desde`. Para
  `dias_margen` después. Se da una vez: pasar a cliente y volver no lo repite.
- **Mínimo:** se miran los 30 días antes de vencer. Sin llegar, el servidor le da solo otros 30 (cada 10 min). `minimo_nuevo` es para quien
  entró con el cobro en marcha y aún no ha pagado nunca; `minimo_mes`, para los demás. Un cliente cuenta una vez al día, entre viajes y llamadas.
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

`mi_uso()`, el conductor. `minimo` solo sale cuando ya se cobra. Una llamada del mismo cliente el día de su viaje no suma:

```json
{"desde": "2027-06-23T04:00:00+00:00", "hasta": "2027-07-23T04:00:00+00:00", "cuenta": 3, "minimo": 5,
 "dias": [{"dia": "2027-07-02", "viajes": 1, "llamadas": 2}]}
```

### Control, solo `admin`

| Función | Qué hace |
|---|---|
| `control_ajustes()` | Un objeto con todos los ajustes y `cambios`: los 20 últimos, `{clave, antes, despues, correo, en}` |
| `control_cambiar_ajustes(p_cambios)` | Solo las claves que cambian; devuelve lo mismo que la anterior. `cobro_desde`: `null`, `"ahora"`, `"2027-06-23"` (medianoche de Cuba) o fecha con hora, nunca pasada. `version_minima` va siempre con `version_plazo` (`null` = ya) y exige enlaces |
| `control_por_revisar(p_desde, p_limite)` | Lo pendiente: `id, tipo, creada_en, usuario_id, nombre, telefono, chapa, en_pausa, otros: [{id, nombre, creado_en}]`. `tipo`: `telefono_repetido`, `instalacion_repetida`, `chapa_repetida`. `otros` vacío: esa cuenta ya no existe |
| `control_resolver_revision(p_id, p_decision, p_nota)` | `dar_prueba` o `sin_prueba` (número y aparato); `visto` (chapa). Repetirla no cambia nada |

Activar, pausar, alargar y soltar el teléfono siguen siendo escribir en `licencias`. Al desactivar, `causa` es `bloqueado` si no se dice
`sin_uso`; al reactivar se borra sola. Por hacer: resumen, conductores y ficha (S2), tarifas y pagos (P1, P2).

## Ayuda y guías

- Una pieza común de Flutter: oscurece la pantalla, deja ver una parte y la explica con «Siguiente», «Atrás» y «Salir».
- Los pasos son **datos** (pantalla, parte que señala, título, texto), en un solo sitio por app. De ahí salen la ayuda y el PDF.
- Un paso cuya parte no está en pantalla se salta. No sale sola durante un viaje ni toca nada por el usuario. Funciona sin internet, con
  letra al 200 % y con lector de pantalla.
- Guías en PDF: cliente, conductor y control. Capturas reales con datos inventados, zona sombreada y pasos numerados. Se hacen al final.
