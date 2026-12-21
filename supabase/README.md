# Backend (Supabase)

Base de datos, seguridad y funciones del servidor, compartidas por las dos apps
(SoliciViajeMoto en Flutter y SoliciViajeMoto Admin en Angular + Ionic).
Diseño de los datos: [`docs/03-datos.md`](../docs/03-datos.md).

## Proyecto en la nube

| | |
|---|---|
| Organización | `soliciviajemoto` |
| Proyecto | `soliciviajemoto-dev` (ref `xidjnqwjzawclqqjkvtf`), región `us-east-2` |
| Panel | https://supabase.com/dashboard/project/xidjnqwjzawclqqjkvtf |
| Plan | Gratuito (máx. 2 proyectos activos por cuenta; se pausa tras 7 días sin uso) |

La URL y la clave **anónima** son públicas por diseño (van en las apps; la seguridad la dan las políticas RLS).
La contraseña de la base y la clave `service_role` **nunca** van al repositorio: la contraseña está en
`~/.config/soliciviajemoto/db-password` (solo en la PC del desarrollador).

## Carpetas

| Carpeta | Qué hay |
|---|---|
| `migrations/` | Cambios de la base de datos en orden (tablas, PostGIS, RLS, funciones). Una migración subida **no se edita**: un cambio nuevo es una migración nueva. |
| `tests/` | Pruebas SQL (`ejecutar.sh`). Cada archivo va en una transacción que se deshace: no deja datos. |
| `config.toml` | Configuración de la CLI (y de un Supabase local, si algún día se usa). |

## Puesta en marcha (una vez por PC)

```bash
supabase login                                                  # con la cuenta de Supabase
supabase link --project-ref xidjnqwjzawclqqjkvtf \
  --password "$(cat ~/.config/soliciviajemoto/db-password)"
```

## Aplicar migraciones y probar

```bash
supabase migration new nombre_en_minusculas          # crea migrations/AAAAMMDDHHMMSS_nombre.sql
supabase db push --db-url "postgresql://postgres.xidjnqwjzawclqqjkvtf:$(cat ~/.config/soliciviajemoto/db-password)@aws-0-us-east-2.pooler.supabase.com:6543/postgres"
supabase/tests/ejecutar.sh                           # pruebas SQL contra la nube
```

**Por qué `--db-url` con el puerto 6543:** desde esta red el puerto 5432 del pooler (el que usa
`supabase db push` por defecto) se queda colgado, y la conexión directa `db.<ref>.supabase.co` es solo IPv6,
que aquí no funciona. El 6543 (pooler en modo transacción) sí conecta. Cada migración se aplica dentro de una
transacción: si falla, no queda nada a medias.

## Reglas

- **RLS en todas las tablas.** Los datos de otros usuarios (teléfono, ubicación exacta) solo salen por funciones
  que devuelven lo permitido.
- **El rol admin** está en `app_metadata.rol` del usuario (lo pone el servidor); se comprueba con `public.es_admin()`.
- Funciones `security definer` siempre con `set search_path = ''` y nombres completos (`public.`, `extensions.`).
- Toda migración nueva lleva sus pruebas en `tests/` y se prueba contra la nube antes de fusionar.
