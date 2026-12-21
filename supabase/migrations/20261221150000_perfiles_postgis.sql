-- Perfiles de usuario con ubicación GPS y búsqueda de los motoristas más cercanos.
-- Diseño: docs/03-datos.md (tabla «perfiles» y sección «Los más cercanos de la misma ciudad»).

-- PostGIS para distancias reales sobre la Tierra (tipo geography, en metros).
create extension if not exists postgis with schema extensions;

-- ---------------------------------------------------------------------------------------------
-- Tipos
-- ---------------------------------------------------------------------------------------------

-- El rol «admin» NO va aquí: lo da el servidor en app_metadata (ver es_admin()), que el usuario no puede cambiar.
create type public.rol_usuario as enum ('cliente', 'motorista');

-- ---------------------------------------------------------------------------------------------
-- Tabla perfiles: un perfil por usuario de Supabase Auth (entra con Google)
-- ---------------------------------------------------------------------------------------------

create table public.perfiles (
  id             uuid primary key references auth.users (id) on delete cascade,
  nombre         text not null check (char_length(trim(nombre)) between 1 and 80),
  email          text,
  foto_url       text,
  -- Obligatorio para motoristas (se exige al completar el registro, tarea 1.2): los clientes los llaman.
  telefono       text check (telefono is null or telefono ~ '^\+?[0-9 ]{6,20}$'),
  rol            public.rol_usuario not null default 'cliente',
  ciudad         text,
  ubicacion      extensions.geography(point, 4326),
  ubicacion_en   timestamptz,
  -- Solo motoristas: si está libre para recibir solicitudes (solo entonces comparte su posición).
  disponible     boolean not null default false,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  constraint disponible_solo_motoristas check (not disponible or rol = 'motorista')
);

comment on table public.perfiles is 'Un perfil por usuario: rol, ciudad y última ubicación GPS.';
comment on column public.perfiles.ubicacion is 'Última posición GPS (lon/lat WGS84). Motoristas: se actualiza mientras están disponibles.';

-- Búsquedas por cercanía (ST_DWithin / ordenar por distancia).
create index perfiles_ubicacion_idx on public.perfiles using gist (ubicacion);
-- Filtro de la búsqueda de motoristas: misma ciudad y disponibles.
create index perfiles_motoristas_disponibles_idx on public.perfiles (ciudad) where rol = 'motorista' and disponible;

-- actualizado_en automático
create function public.tocar_actualizado_en() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.actualizado_en := now();
  return new;
end;
$$;

create trigger perfiles_actualizado_en
before update on public.perfiles
for each row execute function public.tocar_actualizado_en();

-- ---------------------------------------------------------------------------------------------
-- Seguridad (RLS)
-- ---------------------------------------------------------------------------------------------

-- true si quien llama es administrador (rol puesto por el servidor en app_metadata, no editable por el usuario).
create function public.es_admin() returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((auth.jwt() -> 'app_metadata' ->> 'rol') = 'admin', false);
$$;

alter table public.perfiles enable row level security;

-- Cada usuario ve, crea y edita solo su perfil. Los datos de otros (teléfono, ubicación exacta) nunca se leen
-- directamente: se obtienen por funciones que solo devuelven lo permitido (motoristas_cercanos, y en la fase 4
-- los datos cruzados de un viaje asignado).
create policy "ver el propio perfil" on public.perfiles
  for select to authenticated
  using (id = (select auth.uid()));

create policy "crear el propio perfil" on public.perfiles
  for insert to authenticated
  with check (id = (select auth.uid()));

create policy "editar el propio perfil" on public.perfiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- La app Admin ve todos los perfiles.
create policy "admin ve todos los perfiles" on public.perfiles
  for select to authenticated
  using ((select public.es_admin()));

-- ---------------------------------------------------------------------------------------------
-- Motoristas más cercanos
-- ---------------------------------------------------------------------------------------------

-- Motoristas disponibles de la misma ciudad, del más cercano al más lejano.
-- Empieza buscando a 2 km y amplía a 5 y 10 km si encuentra menos de p_minimo.
-- Solo cuenta posiciones recientes (los últimos 5 minutos): un motorista con el GPS parado no se ofrece.
-- Devuelve solo id y distancia: nombre, teléfono y moto se ven cuando hay un viaje asignado (fase 4).
-- Pendiente fase 2: filtrar también por licencia activa.
create function public.motoristas_cercanos(
  p_ubicacion extensions.geography,
  p_ciudad    text,
  p_minimo    integer default 3,
  p_limite    integer default 20
)
returns table (motorista_id uuid, distancia_m double precision)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  radio integer;
begin
  if p_ubicacion is null or p_ciudad is null then
    return;
  end if;

  foreach radio in array array[2000, 5000, 10000] loop
    if (
      select count(*)
      from public.perfiles p
      where p.rol = 'motorista'
        and p.disponible
        and p.ciudad = p_ciudad
        and p.ubicacion_en > now() - interval '5 minutes'
        and extensions.st_dwithin(p.ubicacion, p_ubicacion, radio)
    ) >= p_minimo or radio = 10000 then
      return query
        select p.id, extensions.st_distance(p.ubicacion, p_ubicacion)
        from public.perfiles p
        where p.rol = 'motorista'
          and p.disponible
          and p.ciudad = p_ciudad
          and p.ubicacion_en > now() - interval '5 minutes'
          and extensions.st_dwithin(p.ubicacion, p_ubicacion, radio)
        order by p.ubicacion operator(extensions.<->) p_ubicacion
        limit p_limite;
      return;
    end if;
  end loop;
end;
$$;

comment on function public.motoristas_cercanos is
  'Motoristas disponibles de la ciudad, por cercanía: radio 2 → 5 → 10 km hasta reunir p_minimo.';

revoke execute on function public.motoristas_cercanos from public, anon;
grant execute on function public.motoristas_cercanos to authenticated;
