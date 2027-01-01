# 18 · Pago más directo (plan aprobado por Josué, 31-12-2026)

Sale de un pago real de 5 CUP, de Metropolitano a BANDEC, y de cinco investigaciones. Desarrolla las filas 8K4 a 8K9 de
[08](08-tareas.md). **Aprobado el 31-12-2026.** Las pantallas nuevas se le enseñan a Josué antes de programarlas.

## Qué va a notar el conductor

| | Hoy | Después |
|---|---|---|
| Toques en nuestra app, copiando los tres datos | 10 | 6 (5 si no se pregunta «¿Es este tu pago?») |
| Veces que va a Transfermóvil | 3 | 1, si funciona copiar desde la notificación |
| Pasos | Los del Metropolitano para todos | Los de **su** banco, con sus nombres |
| Después de pagar | Explica lo que pasa por dentro | «Tu pago quedó registrado. Sigue trabajando. No pagues otra vez» |
| Si algo falla | Varias opciones a la vez | Una sola cosa que hacer |

La app sigue sin pedir PIN ni tarjeta y sin hacer la transferencia. Ninguna función se quita. Textos, pasos y plazos se cambian desde control.

## Si la persona se equivoca al rellenar

Pedido de Josué (31-12-2026): aunque los datos vayan copiados, cualquiera puede cambiar un número sin querer. La app no ve Transfermóvil:
lo sabe por el SMS de quien paga, que trae el importe y el final de la tarjeta.

| Qué cambió | Qué pasa con el dinero | Qué hace la app |
|---|---|---|
| El móvil a confirmar | Llega bien, pero el SMS va a otra persona y control no lo recibe | No depende de ese SMS: vale el del conductor, y quien cobra lo mira en sus últimas operaciones |
| La tarjeta | Llega a otra persona | Lo dice claro: «Ese pago fue a otra tarjeta, acabada en …». No lo da por pagado ni manda pagar otra vez sin más: ofrece ayuda |
| El importe, de menos | Llega incompleto | Dice cuánto llegó y cuánto falta. Control decide |
| El importe, de más | Llega | Se registra lo que llegó. Control decide qué hacer con lo que sobra |
| La moneda | Puede fallar o llegar en otra cuenta | Lo dice y pasa a control |
| No marcó «El destinatario recibe mi número» | Llega, sin saberse de quién | Se une por el número de transacción del SMS del conductor |

**Reglas decididas por Josué (1-1-2027).** Se pueden cambiar desde control, salvo el bloqueo:

- **Pagó a otra tarjeta:** queda en pausa hasta que se resuelva en control, si ya le tocaba pagar. Quien aún tiene días los conserva. Una tarjeta nuestra
  retirada hace 7 días o menos no es «otra tarjeta». Si la app no está segura de que fue a otra, no es motivo de pausa.
- **Pagó en dos partes:** los días se dan de una vez, al completarse el importe. Mientras tanto se le dice cuánto falta.
- **Pagó de más:** control propone los días que corresponden a lo que sobra y el administrador confirma o lo cambia.
- **Ya tuvo dos avisos «Ya pagué» rechazados cuyo dinero no llegó:** en el siguiente espera en pausa hasta que llegue el dinero o el administrador diga que siga. Quien aún tiene
  días los conserva. Cuántos, se cambia desde control; con 0 no se aplica. Cuentan los de 12 meses.
- **Bloqueo en control:** pide la huella, el PIN o el patrón del teléfono solo al cambiar la tarjeta, el teléfono o el nombre de quien cobra.

«¿Es este tu pago?» no sale si el importe y la tarjeta cuadran; si algo no cuadra, sale siempre (decidido por Josué, 31-12-2026).
Antes de abrir Transfermóvil, la app recuerda comprobar el final de la tarjeta y el importe antes de tocar «Aceptar».

## Sin tropiezos (L27, 1-1-2027)

- **Dos toques seguidos son uno.** Cada vez que cambia lo que hay en «Tu pago», los toques no cuentan durante 0,6 segundos (`SinToqueSeguido`).
  Lo mismo en las hojas de confirmar y en los botones del aviso. Las flechas de los pasos no esperan.
- **Nada avisa de un pago sin preguntar.** «Ya pagué», en la app y en el aviso, lleva a «¿Ya pagaste?». En el aviso sale a la izquierda, no donde
  estaba «Siguiente». Solo el SMS que cuadra se manda solo.
- **«Ya entré» no se da por hecho.** Vale 5 minutos y solo con la pantalla abierta. Después, o al tocar «Empezar», se le pregunta
  «¿Sigues dentro de tu banco?».
- **«No pagué» sale siempre** junto a «Todavía no». Pide confirmar, cierra el pago, quita su recordatorio y no le enseña otra vez dónde pagar. Si
  mientras llega su SMS, manda el SMS.
- **Cada pago empieza en el paso 1.** El paso y el aviso son de un pago: los de otro ya contestado o cerrado no cuentan.
- **El aviso sigue** mientras el pago siga a medias, aunque abra nuestra app, hasta 2 horas sin tocarlo. Se quita al avisar, al cerrar, al cambiar de banco, de
  forma o de tarjeta. Desde Android 12 se ve sin desplegar una flecha
  que lleva al paso que sigue y copia su dato; en los de antes, el aviso dice cómo ver los botones.

## 1. Orden de trabajo: dos colas a la vez

- **Liviana (L):** investigar, diseñar y escribir código, cada fila en su rama y con su subagente. Van juntas las que no se esperan ni tocan lo mismo.
- **Pesada (P):** compilar, pruebas enteras y teléfonos. Por `turno-pesado`. Solo una usa cada teléfono y solo una cambia la base.
- Lo que necesita la misma compilación o la misma instalación se junta y se pasa **una vez**.
- Con datos móviles todo va en la PC y sin descargar; con internet normal, lo pesado vuelve a GitHub.
- Lo revisa un subagente distinto del que lo hizo. Nada pasa de 🧪 hasta verlo en un teléfono.
- **Cada cambio corrige también el PDF de su guía** (Josué, 31-12-2026). Una tarea no se cierra con la guía diciendo lo de antes.

Prioridad: P0 = el pago falla · P1 = hace falta para la entrega · P2 = mejora. Estados: ⬜ sin empezar · 🔄 en marcha · 🧪 falta verlo en un teléfono · ⏸️ espera a Josué · ✅ hecho.

### Cola liviana

| # | Tarea | Prioridad | Depende de | Toca | Estado |
|---|---|---|---|---|---|
| L1 | Lista de BANDEC: cada operación con **su** número; el saldo de varias cuentas no es una lista; el número de «Ref» no estorba cuando no coincide | P0 | — | viajes: lectura del SMS | 🧪 |
| L2 | Espera del SMS: renovarla al salir a pagar y no perderla al tocar «No permitir» en otro mensaje | P0 | L1 | viajes: espera del SMS | 🧪 |
| L3 | Control: los formularios salen solos de «Sin conexión» sin perder lo escrito. «Apuntar» no copia un número que vino de la lista | P1 | — | control: red y formularios | 🧪 |
| L4 | Base: sugerir de quién es un pago aunque el número no coincida, y juntar el apuntado a mano con su SMS | P0 | — | migraciones y sus pruebas | 🧪 aplicada |
| L5 | Por qué no le llegó al conductor el aviso de «Pago confirmado». **Ese aviso no existe:** confirmar no manda nada y los avisos de Firebase siguen apagados en la nube | P1 | — | base y avisos (solo leer) | ✅ |
| L6 | Batería e «Inicio automático» con un botón: Xiaomi y Samsung; las demás marcas, a los ajustes de la app. Viajes | P1 | — | viajes: inicio del conductor y un canal de Android | 🧪 |
| L7 | Lo mismo en control | P1 | L3, L6 | control: leer pagos | 🧪 |
| L8 | Pantallas nuevas del pago en el lienzo | P1 | — | lienzo | ✅ versión 3, aprobada por Josué |
| L9 | Pagos mal rellenados: revisar cada caso de la tabla de arriba y cubrir el que falte | P1 | L1, L4 | viajes, control y base | 🧪 aplicada |
| L10 | Base: pasos por banco, editables | P1 | L4, **visto bueno de L8** | migraciones | 🧪 aplicada |
| L11 | Control: formulario de los pasos por banco | P1 | L3, L10 | control: ajustes | 🧪 |
| L12 | Viajes: una sola pantalla de pago, «Todavía no» que no cierra nada y mensajes únicos | P0 | L1, L2, L10, **visto bueno de L8** | viajes: pantallas del pago | 🧪 unida |
| L13 | Viajes: aviso que guía paso a paso dentro de Transfermóvil (con plan B si no deja copiar), y **salir del banco solo** al quedar registrado un pago por código, con un aviso al terminar (Josué, 31-12-2026) | P1 | P2 para copiar; P3 para salir solo | viajes: canales de Android | 🧪 unida |
| L14 | «Buscar mi pago» por código: entrar antes en el banco y marcar con un toque, solo consultar y apagado al principio | P2 | P3, L12 | viajes y ajustes | ⬜ |
| L15 | Pagar por código con un toque, opcional; el PIN va en la ventana de la operadora | P2 | L14, P7 | viajes y ajustes | ⬜ |
| L16 | Guías PDF de las dos apps al día. Primero los textos de lo ya hecho (batería, espera del SMS, juntar pagos) y la lista de páginas y fotos que cambian; al final, el pago nuevo con sus fotos | P1 | textos: — · fotos: P5 y P6 | guías | 🔄 |
| L17 | Avisar en el teléfono del conductor de «Pago confirmado» (y si algo no cuadra): base, función de servidor y texto en Android. Publicar la función de servidor lo aprueba Josué | P1 | L4 | base, función de servidor y avisos de viajes | 🧪 en la nube, «avisos» encendido |
| L18 | Control: al juntar un pago apuntado con su SMS, enseñar los dos números, importes y fechas para no juntar dos pagos distintos | P1 | L3, L4 | control: pagos | 🧪 |
| L19 | Las tres reglas de arriba: pausa si fue a otra tarjeta, días al completar las dos partes y días propuestos por lo que sobra. Base y ajustes. Contrato en [15](15-control-cobro-y-ayuda.md#las-reglas-del-pago-l19) | P1 | L9, L10 | migraciones | 🧪 aplicada |
| L20 | Control: enseñar la moneda y la tarjeta a la que dice que pagó, lo que pagó de verdad y los días propuestos; cambiar las tres reglas | P1 | L11, L19 | control: pagos y ajustes | 🧪 unida |
| L21 | Pagó y el teléfono se apagó o se reinició antes de confirmar (Josué, 1-1-2027): al encender se recupera el recordatorio y se vuelve a esperar el SMS, sin tener que abrir la app | P0 | L12 | viajes: Android | 🧪 unida |
| L22 | Buscar qué más puede fallar en el pago, paso a paso y contra el código, no contra el plan (Josué, 1-1-2027). Lo encontrado entra aquí como filas nuevas | P0 | — | solo leer | ✅ |
| L23 | Lo mismo con el resto de la app: entrar, mapa, pedir, ofrecer, viaje, domicilio, ayuda, negocios, avisos y control | P1 | L22 | solo leer | ✅ sus arreglos, en [08](08-tareas.md) |
| L24 | Arreglar en la base lo encontrado en L22 | P0 | L22 | migraciones | 🔄 pasa todo, en revisión |
| L25 | Arreglar en control lo encontrado en L22 | P0 | L20, L22 | control: pagos y lectura | 🧪 unida |
| L26 | Arreglar en viajes lo encontrado en L22 | P0 | L12, L21, L22 | viajes: pago y sesión | 🧪 unida |
| L27 | Lo visto al tocar la app en el Samsung (1-1-2027): que dos toques seguidos no salten un paso, que nada avise de un pago sin preguntar, poder decir «No pagué» enseguida y que el aviso empiece de cero con cada pago | P0 | L26 | viajes: pago y aviso | 🧪 unida |

### Cola pesada

| # | Tarea | Prioridad | Depende de | Toca | Estado |
|---|---|---|---|---|---|
| P1 | Ensayo: por qué Android no enseñó el SMS del pago. Con 2 SMS inventados **no concluyó**: cada teléfono tiene al otro en sus contactos, y eso también puede impedir la pregunta. Se decide en el próximo pago real (P7), sin la casilla del saldo | P0 | P7 | los dos teléfonos | ⏸️ |
| P2 | Ensayo: copiar desde una notificación sin que Transfermóvil borre lo escrito | P2 | — | Samsung y una app de prueba | ⬜ |
| P3 | Ensayo: qué pregunta `*444*45#` en cada banco (cancelando), marcar con un toque con dos SIM y cuánto dura la sesión | P2 | **Josué se autentica** | los dos teléfonos | ⏸️ |
| P4 | Pruebas enteras de L1, L3, L4 y L6 juntas, y aplicar las migraciones | P0 | L1, L3, L4, L6 | PC y nube | ✅ |
| P5 | Compilar e instalar las dos apps con los arreglos, y probarlas tocando | P0 | P4, L2, L7, L17, L18 | PC y los dos teléfonos | ⬜ |
| P6 | Compilar, instalar y probar las pantallas nuevas | P0 | L9, L11, L12 | PC y los dos teléfonos | ⬜ |
| P7 | Pagos reales (sección siguiente) | P0 | P6, **Josué paga** | los dos teléfonos | ⏸️ |
| P8 | Quitar los datos de prueba de la nube, **antes del 3-1-2027**, y pasar las 71 pruebas de la base: con los datos puestos fallan 05, 18, 19, 23 y 29 | P0 | P7 o la fecha | nube | ⬜ |

### Formato de los pasos por banco (lo comparten L10, L11, L12 y L13)

Los pasos vienen con los datos del pago y la app lleva unos puestos de fábrica, por si no llegan. Por banco (`BPA`, `BANDEC`, `METROPOLITANO`,
`OTRO`): `{"banco": "METROPOLITANO", "nombre": "Metropolitano", "pasos": [ … ]}`. Cada paso:

| Campo | Qué es |
|---|---|
| `tipo` | `ir` (menús), `entrar` (autenticarse), `operacion`, `dato` (se copia), `elegir` (moneda o cuenta) o `revisar` (el último) |
| `titulo` | Lo que se hace: «Toca «Transferir Efectivo»» |
| `detalle` | Una ayuda corta, o nada |
| `campo` | Solo en `dato`: `tarjeta`, `monto` o `movil`. El valor **nunca** va en el paso |
| `rotulo` | Cómo se llama ese campo en ese banco: «Indique el monto a transferir» |
| `valor` | Solo en `elegir`: «CUP y la tuya» |
| `marcar` | Una casilla que hay que marcar en ese paso, o nada |

Entre 1 y 12 pasos. Un `tipo` desconocido se enseña como texto. Los códigos `*444*…` no se cambian desde control: van en la app.

## 2. Pruebas en los teléfonos

Las hace un subagente distinto del que programó. Sin dinero: todo lo que se pueda. Con dinero, siempre la transferencia la hace Josué:

1. **Pago real 2, por la app:** sin la casilla del saldo, para ver «Permitir»; cerrando la app a mitad.
2. **Pago real 3, por código y sin internet:** que se registre y se mande solo al volver.
3. **Desde BANDEC**, con el Redmi pagando al Samsung. Desde BPA falta alguien con cuenta.

Antes de cada pago, prueba de códigos o prueba sin internet, pedir a la sesión de Agentes que pare el reinicio automático de la red del Samsung: apaga los datos o pone el modo avión unos segundos, y entonces no entran SMS ni códigos (registro: `agentes-movil/red/datos-atascados.log`).

Al terminar se quitan los datos de prueba de la nube. Si no da tiempo antes del 3 de enero, se quita antes la fecha de inicio del cobro.

## 3. Comprobado

- Los 5 CUP llegaron, control cerrada leyó el SMS y el pago sumó 30 días.
- Pagando desde BANDEC, el SMS y la lista dan el mismo número. Cobrando desde otro banco, no: ahí se compara importe y fecha.
- La fecha de la lista puede ser la del día siguiente.
- La sesión pasó de 53 minutos en Metropolitano: la app no dirá un plazo hasta medirlo.
- En BPA y BANDEC, «El destinatario recibe mi número de móvil» también sale al escribir el móvil, y sale sin marcar.
- No se puede abrir la transferencia ya rellena, ni con el texto del QR. No hay fuente que diga que el código admita tarjeta e importe.

## 4. Sin demostrar

Que el saldo sea la causa de que no saliera «Permitir» (P7), copiar desde la notificación (P2), las pantallas de otras marcas y qué dice BPA al aceptar.
