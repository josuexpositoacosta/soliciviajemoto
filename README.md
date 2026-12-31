# SoliciViajeMoto

App de transporte por encargo: el cliente pide un viaje y los conductores **más cercanos** (por GPS), aunque sean
de otra ciudad, le ofrecen precio; el cliente elige. Los viajes quedan archivados para volver a
llamar a ese conductor otro día.

- **App:** Flutter (Android) — modos Cliente y Conductor.
- **Backend:** Supabase (Postgres + PostGIS, Auth con Google, Realtime) — en `supabase/`.
- **Administración** (licencias y supervisión): repositorio aparte, `soliciviajemoto-admin` (Angular + Ionic).

## Documentación

Toda la base de conocimiento está en [`docs/`](docs/README.md): visión, arquitectura, datos,
pantallas, licencias, fases, decisiones y [tareas](docs/08-tareas.md).

## Estado

En preparación — fase 0 (cimientos). Ver [docs/08-tareas.md](docs/08-tareas.md).

## Ramas

- `main`: versiones estables etiquetadas.
- `develop`: integración.
- `feat/…`, `fix/…`, `docs/…`, `chore/…`: una tarea cada una, salen de `develop` y vuelven a ella.
