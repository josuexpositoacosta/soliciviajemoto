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
- **Forma de trabajar**: Claude propone cada tarea de [08-tareas.md](08-tareas.md), el usuario la aprueba, y al terminarla se sube al repositorio.

## Abiertas

1. ¿Cuántos días sin usar la app para considerar que «no la usa»? (propuesta: 7 días sin abrirla).
2. Suscripción: precio, **moneda base**, periodo (mensual / anual) y la **cuenta que recibe** las transferencias.
3. Tipo de cambio: ¿automático desde un servicio de cotizaciones o lo fija el admin a mano?
4. Radio de búsqueda inicial y máximo (propuesta: 2 → 5 → 10 km).
5. ¿Moneda del precio del viaje? ¿Precio mínimo o sugerido?
6. ¿Además de la documentación en `docs/`, una sección de ayuda dentro de la app?
