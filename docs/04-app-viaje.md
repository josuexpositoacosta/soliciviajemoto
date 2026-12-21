# 04 · APK SoliciViajeMoto (Flutter)

Una sola APK; el modo (Cliente o Motorista) se elige al registrarse.

## Comunes

1. **Entrar con Google** — botón «Continuar con Google» que usa la cuenta del teléfono. Nombre y foto vienen de Google; se pueden editar.
2. **Tipo de usuario** — Cliente o Motorista. Si es Motorista: **teléfono** (Google no lo da), chapa, color y marca de la moto, y aceptar que su teléfono se muestre a los clientes con los que viaje.
3. **Licencia** — al primer arranque se activa la licencia de prueba **ligada a ese teléfono**. Si está desactivada o caducada, pantalla de aviso con la opción de **suscribirse** (ver [05-app-admin.md](05-app-admin.md)).
4. **Ubicación** — se toma del GPS, se muestra en el mapa con la ciudad detectada; «Confirmar» o «Modificar».

## Cliente

| Pantalla | Qué hace |
|---|---|
| Inicio | Mapa con su posición y los motoristas disponibles cerca (iconos, sin datos personales) |
| Pedir recogida | Punto de referencia, hora exacta, destino (tocando el mapa / GPS o escrito a mano) |
| Ofertas | Lista en vivo: precio, distancia y tiempo estimado; «Elegir» o «Rechazar todas» |
| Motorista asignado | Nombre, foto, teléfono, chapa, color, marca, hora y punto de recogida |
| Mis viajes / Mis motoristas | Archivo de solicitudes; lista de motoristas con los que ya viajó con botón **Llamar** |

## Motorista

| Pantalla | Qué hace |
|---|---|
| Inicio | Interruptor **Disponible / No disponible** (solo disponible comparte posición) |
| Solicitudes cercanas | Lista ordenada por distancia: referencia, hora, destino |
| Proponer precio | Escribe el precio y lo envía |
| Respuesta | Aceptada → datos de recogida del cliente; rechazada → vuelve a la lista |

## Requisitos técnicos

- Permisos de ubicación explicados antes de pedirlos; la ubicación de fondo solo para motoristas disponibles.
- Funcionar con mala conexión: reintentos y aviso claro si no hay red.
- Push (FCM) para nuevas solicitudes y nuevas ofertas.
- En cada arranque registra el dispositivo y un evento `inicio` (para la supervisión).
- Diseño responsivo (móvil y tablet), tema claro y oscuro.
