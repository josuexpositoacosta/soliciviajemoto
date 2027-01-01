# Pago más directo: plan para aprobar (31-12-2026)

Sale de un pago real de 5 CUP, de Metropolitano a BANDEC, y de cinco investigaciones. Desarrolla las filas 8K4 a 8K9 de
[08](08-tareas.md). **No se programa hasta que Josué lo apruebe**, y las pantallas se le enseñan antes de hacerlas.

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

«¿Es este tu pago?» no sale si el importe y la tarjeta cuadran; si algo no cuadra, sale siempre (decidido por Josué, 31-12-2026).
Antes de abrir Transfermóvil, la app recuerda comprobar el final de la tarjeta y el importe antes de tocar «Aceptar».

## 1. Ensayos antes de programar

| # | Qué se comprueba | Gasta | Necesita a Josué |
|---|---|---|---|
| E1 (con permiso de Josué) | Por qué Android no enseñó el SMS: tres SMS inventados del Redmi al Samsung | 3 o 4 SMS dobles | No, ya lo dio |
| E2 | Copiar monto y móvil desde una notificación, y que Transfermóvil no borre lo escrito | Nada | No |
| E3 | La casilla «El destinatario recibe mi número» en BPA y BANDEC | Nada | No |
| E4 | Qué pregunta `*444*45#` en cada banco, cancelando antes de confirmar | Nada | Autenticarse |
| E5 | Cuánto dura la sesión del banco | Nada | Autenticarse una vez |
| E6 | Marcar con un toque con dos SIM, y si Play Protect avisa por el permiso de llamar | Nada | No |

## 2. Tareas

Livianas (🪶) y pesadas (🏋️). Dentro de cada ola van **en paralelo**, cada una en su rama y con un subagente distinto para revisarla.

| Ola | Tarea | Qué | Peso | Espera a |
|---|---|---|---|---|
| 1 | P1 | Lista de BANDEC: cada operación con **su** número, y el saldo de varias cuentas no es una lista | 🪶 | — |
| 1 | P2 | Espera del SMS: renovarla al salir a pagar y no perderla al tocar «No permitir» en otro mensaje | 🪶 | E1 |
| 1 | P3 | Control: los formularios salen solos de «Sin conexión», sin perder lo escrito | 🪶 | — |
| 1 | P4 | Batería e «Inicio automático» con un botón, en las dos apps: Xiaomi y Samsung; las demás, a los ajustes de la app | 🏋️ | — |
| 1 | P5 | Pantallas nuevas del pago en el lienzo, para que Josué las apruebe | 🪶 | E2, E3 |
| 2 | P6 | Base y control: pasos por banco, editables | 🏋️ | P5 |
| 2 | P7 | Viajes: una sola pantalla de pago, «Todavía no» que no cierra nada y mensajes únicos | 🏋️ | P5, P1, P2 |
| 2 | P8 | Viajes: notificación con los datos para copiar | 🏋️ | E2, P5 |
| 2 | P9 | Base y control: sugerir de quién es un pago aunque el número no coincida, y juntar el apuntado a mano con su SMS | 🏋️ | — |
| 2 | P10 | Avisar al conductor cuando su pago se confirma; hoy lo supo al tocar «Mirar cómo va». Primero, mirar por qué no llegó | 🪶 | — |
| 2 | P14 | Pagos mal rellenados: revisar cada caso de la tabla de arriba en viajes, control y base, y cubrir el que falte | 🏋️ | P1 |
| 3 | P11 | «Buscar mi pago» por código: entrar antes en el banco y marcar con un toque, solo para consultar y apagado al principio | 🏋️ | E4, E6 |
| 3 | P12 | Pagar por código con un toque, opcional; el PIN va en la ventana de la operadora | 🏋️ | P11 y pago real 2 |
| 3 | P13 | Guías de las dos apps con los pasos nuevos y sus fotos | 🪶 | P6, P7 |

## 3. Pruebas en los teléfonos

Las hace un subagente distinto del que programó. Sin dinero: todo lo que se pueda. Con dinero, siempre la transferencia la hace Josué:

1. **Pago real 2, por la app:** sin la casilla del saldo, para ver «Permitir»; cerrando la app a mitad.
2. **Pago real 3, por código y sin internet:** que se registre y se mande solo al volver.
3. **Desde BANDEC**, con el Redmi pagando al Samsung. Desde BPA falta alguien con cuenta.

Al terminar se quitan los datos de prueba de la nube. Si no da tiempo antes del 3 de enero, se quita antes la fecha de inicio del cobro.

## 4. Comprobado

- Los 5 CUP llegaron, control cerrada leyó el SMS y el pago sumó 30 días.
- Pagando desde BANDEC, el SMS y la lista dan el mismo número. Cobrando desde otro banco, no: ahí se compara importe y fecha.
- La fecha de la lista puede ser la del día siguiente.
- La sesión pasó de 53 minutos en Metropolitano: la app no dirá un plazo hasta medirlo.
- No se puede abrir la transferencia ya rellena, ni con el texto del QR. No hay fuente que diga que el código admita tarjeta e importe.

## 5. Sin demostrar

Que el saldo sea la causa de que no saliera «Permitir» (E1), copiar desde la notificación (E2), las pantallas de otras marcas y los pasos en BPA.
