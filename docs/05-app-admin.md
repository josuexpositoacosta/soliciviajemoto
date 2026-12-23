# 05 · APK Admin (Angular + Ionic)

> **Desde el 23-12-2026** la app de control se hace en Flutter y el cobro cambia: manda [15](15-control-cobro-y-ayuda.md). Esto queda como referencia.

Sirve para **gestionar las licencias** y **supervisar quién usa** SoliciViajeMoto.
Entra con Google; solo cuentas con rol `admin`.

## Ciclo de la licencia

```
Instala la app ──► PRUEBA (gratis 30 días, ligada a su teléfono)
                     │
          ┌──────────┴───────────┐
   no la usa                 sí la usa
          │                      │
   DESACTIVADA         se le ofrece SUSCRIPCIÓN
                                 │
                   paga ──► SUSCRITA (activa hasta la fecha)
                   no paga ─► DESACTIVADA o CADUCADA
```

- Licencia para **todos** los usuarios (clientes y motoristas).
- **Una licencia = un teléfono.** Cambiar de teléfono lo hace el admin.

## Pantallas

| Pantalla | Qué hace |
|---|---|
| Resumen | Usuarios activos hoy y en la semana, motoristas disponibles ahora, solicitudes y viajes, licencias de prueba, suscritas y por caducar |
| **Uso** | Ranking de uso por usuario (arranques, solicitudes, ofertas, viajes, último acceso). Dos listas clave: **«No la usan»** (sin actividad en X días) y **«Candidatos a suscripción»** (uso alto) |
| Usuarios | Buscar y filtrar (rol, ciudad, estado de licencia); ficha con datos, moto, teléfono, dispositivo y actividad |
| Licencias | Activar, **desactivar** (una o en bloque desde «No la usan»), reactivar, cambiar de teléfono, ver historial |
| Suscripciones | **Ofrecer suscripción** (aviso push / en la app), registrar el pago, fechas de inicio y fin, renovaciones pendientes |
| Mapa en vivo | Motoristas disponibles y solicitudes abiertas, por ciudad |
| Actividad | Registro de eventos (`eventos_uso`) con filtros por fecha, usuario y tipo |

## Pago por transferencia

1. El precio de la suscripción se define en una **moneda base**.
2. La app muestra al usuario el importe **convertido a su moneda** con el tipo de cambio del día (tabla `tasas_cambio`) y los datos de la cuenta a la que transferir.
3. El usuario hace la transferencia desde su banco y **sube el comprobante** (foto o PDF) en la app, con el importe y la moneda.
4. En Admin aparece en **Pagos pendientes**; el admin lo comprueba y lo **aprueba** (se activa o renueva la suscripción) o lo **rechaza** con motivo.
5. Se guarda el importe pagado, la moneda, el tipo de cambio aplicado y el equivalente en moneda base.

Tablas extra: `pagos` (usuario, suscripción, importe, moneda, tasa, importe_base, comprobante, estado pendiente · aprobado · rechazado, revisado_por) y `tasas_cambio` (moneda, tasa, fecha, origen).
Los comprobantes van a Supabase Storage, **privados** (solo el dueño y los admin).

## Cómo se aplica en la app de viajes

1. En cada arranque la app llama a `verificar_licencia()`: devuelve estado, tipo, caducidad y si **ese teléfono** es el de la licencia.
2. La respuesta se guarda firmada en el teléfono con un **periodo de gracia** sin conexión (p. ej. 72 h).
3. Aunque se manipule la APK, el servidor (RLS) **no deja** crear solicitudes ni ofertas sin licencia activa.
4. Si la licencia deja de valer **con un viaje ya acordado**, cliente y conductor pueden verlo, llamarse, terminarlo y cancelarlo, y nada
   más. El servidor no caduca los viajes acordados: la app deja de abrirlos 12 h después de la hora de recogida. Como se puede pedir con
   7 días de antelación, lo máximo son 7 días y medio, y solo con los viajes que ya tuviera.
5. Si el admin ofrece suscripción, al usuario le sale un aviso con el precio y cómo pagar.
6. Avisos antes de caducar (push y en pantalla).
