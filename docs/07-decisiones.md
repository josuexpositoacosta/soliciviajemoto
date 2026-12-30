# 07 · Decisiones

## Tomadas (21-12-2026)

- **Dos APK en dos repositorios**: SoliciViajeMoto en **Flutter** (Cliente y Motorista) y Admin en **Angular + Ionic** (licencias y supervisión). Las dos responsivas.
- **Repositorios públicos** por ahora, en la cuenta `josuexpositoacosta`. Ojo: en esta PC la cuenta activa de `gh` es otra; cambiar con `gh auth switch --user josuexpositoacosta` antes de crear los repositorios o hacer push.
- **No es para un país concreto**: cliente y motorista en la misma ciudad, emparejados por cercanía GPS.
- **Registro con la cuenta de Google** del teléfono.
- **Backend Supabase** (Postgres + PostGIS, Auth, Realtime).
- **Licencia para todos los usuarios**, **una licencia = un teléfono**.
- **Modelo de negocio**: entrega gratuita con licencia de prueba → supervisar uso → desactivar a quien no la usa → ofrecer suscripción de pago a quien la usa.
- **Solicitudes archivadas**: el cliente puede ver a los motoristas con los que viajó y llamarlos otro día.
- **Caducidad de solicitud sin aceptar: 30 minutos.**
- **Base de conocimiento** en `docs/`.
- **Repositorios**: `soliciviajemoto` (Flutter, con `supabase/` y `docs/`) y `soliciviajemoto-admin` (Angular + Ionic).
- **Prueba gratuita: 30 días.**
- **Pago de la suscripción por transferencia** de cuenta a cuenta, con **conversión según la moneda** del usuario (ver [05-app-admin.md](05-app-admin.md#pago-por-transferencia)).
- **Conservación de datos** (propuesta de Claude, aceptada):
  - solicitudes y ofertas archivadas: **12 meses**;
  - «Mis motoristas» (contacto de motoristas con los que se viajó): **mientras existan las dos cuentas**; el cliente puede borrar uno y el motorista puede darse de baja;
  - eventos de uso detallados: **12 meses** (después solo totales por mes);
  - comprobantes de transferencia: **5 años** (por contabilidad).
- **Supabase en la nube**, como en kiosco: organización `soliciviajemoto`, proyecto `soliciviajemoto-dev` en `us-east-2`. Migraciones con `supabase db push` (por el puerto 6543 del pooler: el 5432 se cuelga desde esta red). Detalle en `supabase/README.md`.
- **Entrar con Google** (tarea 0.8): proyecto `soliciviajemoto` en Google Cloud, pantalla de consentimiento «Externa» **en pruebas** (solo entran los usuarios de prueba que se añadan en *Público*). Clientes OAuth:
  - `Supabase web` → ID `360970462750-37pdsikugdp0tbklop97fnbtrejl8f0e.apps.googleusercontent.com` (lo usan Supabase y las dos apps; su **secreto** está solo en Supabase y en Google, nunca en el repositorio);
  - `SoliciViajeMoto Android` (`com.josuexpositoacosta.soliciviajemoto`) y `SoliciViajeMoto Admin Android` (`com.josuexpositoacosta.soliciviajemoto.admin`), con la SHA-1 de **depuración** de la PC `B7:71:37:83:D0:7B:92:D8:BA:14:5D:5E:92:F1:C1:3E:5A:EB:38:8E`. Para publicar habrá que añadir la SHA-1 de la llave de firma definitiva.
- **Forma de trabajar**: hasta la fase 0, Claude proponía cada tarea de [08-tareas.md](08-tareas.md) y el usuario la aprobaba. Desde el 21-12-2026, Claude sigue el plan sin parar, sube cada tarea y la prueba en el teléfono.
- **Diseño** (21-12-2026): `docs/diseno/app.lienzo.json` v2 (ui-ux-pro-max): oscuro OLED con amarillo de marca, Space Grotesk en titulares y cifras, Inter en el texto, vidrio sobre el mapa. Es el diseño a usar.
- **Mapa**: el de Cuba que va dentro del APK (OpenStreetMap; ver [11](11-mapa-de-cuba.md)), sin internet; ciudad por geocodificación inversa con Nominatim y, sin red, con el índice de lugares en las ciudades comprobadas (con nombre de la app como User-Agent y como mucho una consulta por segundo).
  - En P04 (tarea 1.4) la atribución «© OpenStreetMap» se ve siempre sobre el mapa, y Nominatim se consulta con User-Agent propio (`SoliciViajeMoto/0.1`) y como mucho 1 petición por segundo (espera a que el mapa se quede quieto y deja 1,1 s entre consultas).
- **Prueba en el móvil al cerrar cada fase** (y cada tarea con pantalla): además de las pruebas automáticas, Claude usa la app en el teléfono de pruebas tocando la pantalla (adb), recorre cada función nueva, revisa las capturas y comprueba en Supabase lo que debe haber cambiado. El teléfono tiene la letra al 140 %, y las pruebas de widgets dibujan las pantallas al 140 % y al 200 % para que nada se desborde.

- **Pocos datos ante todo** (22-12-2026, pedido por el usuario): ver [09-ahorro-de-datos.md](09-ahorro-de-datos.md).
- **Cualquier transporte, no solo motos** (22-12-2026, pedido por el usuario). En la base y el código, «conductor» y
  `vehiculos`. Tipos: moto, motocarro, bicitaxi, auto, furgoneta y otro. La chapa es obligatoria salvo en bicitaxi y otro.
  El cliente elige un tipo o «cualquiera». El nombre SoliciViajeMoto no cambia mientras el usuario no lo pida.
- **Ubicación en segundo plano solo con internet** (22-12-2026, pedido por el usuario): sin conexión se apaga el GPS y no
  se envía nada. No se pide el permiso «todo el tiempo». El servicio de Android es propio, en Kotlin, y todo corre en el
  Dart de la app, para que la sesión se renueve en un solo sitio. Detalle en [09](09-ahorro-de-datos.md#en-segundo-plano-b1-y-b2).
- **Mapa de Cuba completo dentro del APK** (22-12-2026, decidido por el usuario): se usa sin internet y sustituye a las
  imágenes de CARTO. Medidas y diseño en [11-mapa-de-cuba.md](11-mapa-de-cuba.md).

- **Conductores cerca** (22-12-2026, decidido por el usuario): ficha pública solo si el conductor la activa; el pedido llega a todos y
  1 minuto antes al elegido; se busca por nombre, teléfono y chapa, y lo que sirve para buscarle se ve, salvo que lo oculte en su perfil. Ver [13](13-conductores-cerca.md).

- **App de control en Flutter, cobro, versiones y ayuda** (23-12-2026, decidido por el usuario punto por punto): sustituye a la
  de Angular y al comprobante subido a la app. Ver [15](15-control-cobro-y-ayuda.md).

- **Ola 8** (27-12-2026, pedido por el usuario y su socio): pago solo por Transfermóvil, sin pedir nunca PIN ni tarjeta, y confirmado con un solo SMS
  que la persona permite, aunque llegue tarde: al avisar entra en una lista de espera y sigue trabajando; domicilio, referidos, auxilio, negocios, actividades y niveles, todo ajustable desde control. En diseño. Ver [17](17-ola-8.md).

## Provisionales (tomadas por Claude para no parar; se cambian sin tocar código)

Valores propuestos que el admin puede cambiar en la tabla `ajustes` (fase 6) o que se cambian en una línea:

1. **No la usa** = 7 días sin abrir la app.
2. **Suscripción**: precio, moneda, periodo y cuenta en `ajustes`; de ejemplo 300 CUP al mes. **Falta la cuenta real** que recibe las transferencias.
3. **Tipo de cambio**: lo fija el admin a mano en `tasas_cambio` (sin depender de un servicio externo).
4. **Radio de búsqueda**: 2 → 5 → 10 km (ya está en `conductores_cercanos`).
5. **Moneda del viaje**: la moneda local de la ciudad, que elige el motorista al ofertar (por defecto la del país del teléfono); sin precio mínimo; se muestra un rango orientativo según la distancia.
6. **Ayuda**: preguntas frecuentes cortas dentro de la app (en Perfil), además de `docs/`.

## Plazos aprobados (4.4, propuestos el 23-12-2026 y aprobados por Josué el 29-12-2026)

**Aprobados tal cual y cambiables desde control (S-F29).** Los decididos y cómo se limpian: [03](03-datos.md#limpieza-por-plazos-44).

| Qué | Hoy | Propuesta | Por qué |
|---|---|---|---|
| Eventos de uso detallados | 12 meses (decidido) | Bajarlo a **90 días**, con el mismo total por mes | Es lo que más ocupa y lleva la posición. Solo se usa para saber el último uso, que ya guarda el teléfono |
| Teléfonos (`dispositivos`) que no son el de la licencia | Sin plazo | **12 meses** sin abrir la app | El de la licencia se queda: hace falta para «una sola prueba» |
| Historial de una licencia (`licencias_cambios`) | Sin plazo | **12 meses** | La ficha enseña los 20 últimos |
| Bajas en bloque y tarifas puestas a varios | Sin plazo | **12 meses** | Se enseñan las 10 últimas; pasado un año nadie las deshace |
| Cambios de ajustes (`ajustes_cambios`) | Sin plazo | **5 años** | Explican lo que se cobró; son pocos y sin datos de usuarios |
| Lo que debía y ya pagó (`pagos_esperados`) | Sin plazo | **5 años**, como los pagos | Es parte de la misma cuenta |
| Nota de lo ya revisado (`revisiones`) | Sin plazo | Borrar la nota a los **12 meses** | La decisión se queda, para que no vuelva a salir |
| Última posición de una persona (`perfiles`) | Mientras exista la cuenta | Borrarla tras **30 días** sin usar la app | A los 30 días apenas sirve y dice dónde estuvo |

## Decididas por Josué el 29-12-2026

- **Cobro para empezar:** 30 días de prueba, mínimo 5 viajes o llamadas al mes y 5 días de margen. El precio lo pone Josué en control (Ajustes → Cobro → Tarifa); hasta entonces no se cobra a nadie.
- **«Pedir domicilio»** tiene su propio botón en el inicio del cliente, debajo de «Pedir viaje», que siempre pide un viaje.
- **Perfil del conductor:** arriba, «Acepto domicilios», «Quiero ayudar a otros» e «Invitar»; después, «Lo que ven los clientes».
- **Aviso de ayuda con la app escondida:** no se acelera; se espera a Firebase.

## Decididas por Josué el 30-12-2026

- **Invitar, siendo cliente:** por ahora no gana nada. Puede pasar la app a otros, pero ninguna pantalla le promete premio.
- **Hora de Cuba:** la de la app es la buena. Este invierno Cuba no volvió a la hora normal; muchos teléfonos van una hora por detrás.
- **Avisos con la app cerrada (7.1):** publicada la parte del servidor, apagada, hasta ver que Firebase llega por la red cubana.
- **A quién le llega un pedido:** decide la distancia, no el nombre de la ciudad. De partida 10 km, y se puede subir desde control.
- **Borrar la cuenta:** botón al final de Perfil, dos confirmaciones y se borra al momento. Queda el dinero, sin nombre.
  - Decidido por Claude, se puede cambiar: tampoco se puede con el dinero de un domicilio encima, ni siendo administrador (otro le quita antes el permiso).
  - Con un pago sin confirmar se avisa de que esos días se pierden, y se deja borrar. Quien vuelve tiene una cuenta nueva y vacía.
- **Nombres en Perfil del conductor:** «Recibo» pasa a «Qué acepto» y «Ven de mí» a «Mi ficha».
- **Foto de un negocio quitada desde control:** al dueño se le dice el motivo.
- **WhatsApp y SMS:** se abren siempre con el mensaje ya escrito, según desde dónde se llega.
- **Privacidad:** contacto, el WhatsApp de ayuda; edad mínima, 18 años; se promete «No vendemos tus datos» y nada sobre publicidad.
- **El conductor también puede decir dónde está** en el mapa si el GPS no llega; el GPS sigue y corrige el punto. Al cliente se le dice hasta entonces.
- **«¿Sigues aquí?»:** cada 3 h con el punto a mano. Sin respuesta deja de estar disponible.
  - Decidido por Claude, se puede cambiar en control: 10 min para contestar, y la misma pregunta con 20 min sin posición.
- **Mejorar la ubicación:** aviso que se puede cerrar, para los dos. Decidido por Claude: cerrado, no vuelve en 7 días.
- **Borrar la cuenta en pausa:** el conductor también lo tiene en esa pantalla, porque no llega a Perfil.
- **Token corto (O2):** se prueba; si algo falla, se apaga.
