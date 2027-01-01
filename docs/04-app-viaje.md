# 04 · APK SoliciViajeMoto (Flutter)

Una sola APK; el modo (Cliente o Conductor) se elige al registrarse.

## Comunes

1. **Entrar con Google** — botón «Continuar con Google» que usa la cuenta del teléfono. Nombre y foto vienen de Google; se pueden editar.
2. **Tipo de usuario** — Cliente o Conductor. Si es Conductor: **teléfono** (Google no lo da), chapa, color y marca de su transporte (moto, auto, bicitaxi…), y aceptar que su teléfono se muestre a los clientes con los que viaje.
3. **Licencia** — al primer arranque se activa la licencia de prueba **ligada a ese teléfono**. Si está desactivada o caducada, pantalla de aviso con la opción de **suscribirse** (ver [05-app-admin.md](05-app-admin.md)).
4. **Ubicación** — se toma del GPS, se muestra en el mapa con la ciudad detectada; «Confirmar» o «Modificar».

## Cliente

| Pantalla | Qué hace |
|---|---|
| Inicio | Mapa con su posición y los conductores disponibles cerca (iconos, sin datos personales). Una tarjeta por cada viaje acordado, el más urgente primero: verlo, llamar o cancelar |
| Pedir recogida | Punto de referencia, hora exacta, destino (un sitio del buscador o un punto del mapa; escrito a mano, también se señala en el mapa). La referencia y la nota solo las ve el conductor elegido |
| Ofertas | Lista en vivo: precio, distancia y tiempo estimado; «Elegir» o «Rechazar todas» |
| Conductor asignado | Nombre, foto, teléfono, chapa, color, marca, hora y punto de recogida |
| Buscar conductor | Por nombre, con faltas, o por teléfono o chapa enteros. Al escribir mira lo guardado en el teléfono; a la red solo con «Buscar» |
| Mis viajes / Mis conductores | Archivo de solicitudes; lista de conductores con los que ya viajó con botón **Llamar** |

## Conductor

| Pantalla | Qué hace |
|---|---|
| Inicio | Interruptor **Disponible / No disponible** (solo disponible comparte posición) |
| Solicitudes cercanas | Lista ordenada por distancia: barrio (o lo más conocido de cerca) de recogida y destino, que saca el teléfono de su mapa, y hora. Nada de lo que escribió el cliente. Si un cliente le eligió, esa va primero, con «Te eligió a ti» y los segundos que le quedan de ventaja |
| Proponer precio | Escribe el precio y lo envía |
| Perfil | **Ficha pública** (antes de activarla enseña cómo se verá) y «Que me guarden mis clientes» |
| Viaje con hora | Los dos teléfonos avisan 30 min antes, sin red. Si el cliente cancela, al conductor le suena aunque lleve la app escondida: lo dice la respuesta de su siguiente posición |
| Respuesta | Aceptada → datos de recogida del cliente; rechazada → vuelve a la lista |

## Requisitos técnicos

- Permisos de ubicación explicados antes de pedirlos; la ubicación de fondo solo para conductores disponibles.
- Funcionar con mala conexión: reintentos y aviso claro si no hay red.
- Push (FCM) para nuevas solicitudes y nuevas ofertas.
- En cada arranque registra el dispositivo y un evento `inicio` (para la supervisión).
- Diseño responsivo (móvil y tablet), tema claro y oscuro.
