-- Cualquier transporte (A1) y última ubicación con antigüedad (A2).
-- Contrato: docs/03-datos.md, «Transporte y última ubicación». Tiempos: docs/09-ahorro-de-datos.md.
-- Los datos se conservan: se renombran el valor del enum, la tabla y sus columnas; nada se borra.

-- ---------------------------------------------------------------------------------------------
-- Funciones con los nombres antiguos (se crean de nuevo más abajo)
-- ---------------------------------------------------------------------------------------------

drop function public.motos_en_mapa(extensions.geography, text);
drop function public.motoristas_cercanos(extensions.geography, text, integer, integer);
drop function public.completar_registro(public.rol_usuario, text, boolean, text, text, text);

-- ---------------------------------------------------------------------------------------------
-- «motorista» → «conductor»
-- ---------------------------------------------------------------------------------------------

alter type public.rol_usuario rename value 'motorista' to 'conductor';

alter table public.perfiles rename constraint disponible_solo_motoristas to disponible_solo_conductores;
alter index public.perfiles_motoristas_disponibles_idx rename to perfiles_conductores_disponibles_idx;

comment on column public.perfiles.ubicacion is
  'Última posición GPS (lon/lat WGS84), sin recorrido. Conductores: se actualiza mientras están disponibles.';
comment on column public.perfiles.telefono_visible is
  'Consentimiento del conductor: su teléfono lo ven los clientes con viaje asignado.';

-- ---------------------------------------------------------------------------------------------
-- «motos» → «vehiculos», con tipo de transporte y plazas
-- ---------------------------------------------------------------------------------------------

create type public.tipo_transporte as enum ('moto', 'motocarro', 'bicitaxi', 'auto', 'furgoneta', 'otro');

alter table public.motos rename to vehiculos;
alter table public.vehiculos rename column motorista_id to conductor_id;
alter table public.vehiculos rename constraint motos_pkey to vehiculos_pkey;
alter table public.vehiculos rename constraint motos_motorista_id_fkey to vehiculos_conductor_id_fkey;
alter table public.vehiculos rename constraint motos_marca_check to vehiculos_marca_check;
alter table public.vehiculos rename constraint motos_chapa_check to vehiculos_chapa_check;
alter table public.vehiculos rename constraint motos_color_check to vehiculos_color_check;
alter trigger motos_actualizado_en on public.vehiculos rename to vehiculos_actualizado_en;

-- Lo que ya había eran motos. Después el tipo es siempre explícito.
alter table public.vehiculos
  add column tipo public.tipo_transporte not null default 'moto',
  -- Pasajeros que puede llevar (sin contar al conductor).
  add column plazas smallint not null default 1 constraint vehiculos_plazas_check check (plazas between 1 and 60);
alter table public.vehiculos alter column tipo drop default;

alter table public.vehiculos
  alter column chapa drop not null,
  add constraint vehiculos_chapa_obligatoria_check check (chapa is not null or tipo in ('bicitaxi', 'otro'));

comment on table public.vehiculos is
  'El transporte de cada conductor: lo que el cliente busca en la calle (tipo, marca, color y chapa).';
comment on column public.vehiculos.chapa is 'Obligatoria salvo en bicitaxi y otro.';

alter policy "ver la propia moto" on public.vehiculos rename to "ver el propio vehiculo";
alter policy "editar la propia moto" on public.vehiculos rename to "editar el propio vehiculo";
alter policy "admin ve todas las motos" on public.vehiculos rename to "admin ve todos los vehiculos";

grant update (tipo, plazas) on public.vehiculos to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Regla: disponible solo con teléfono visible, transporte y licencia activa
-- ---------------------------------------------------------------------------------------------

create or replace function public.comprobar_disponible() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.disponible and (tg_op = 'INSERT' or not old.disponible) then
    if new.telefono is null or not new.telefono_visible then
      raise exception 'Para estar disponible hace falta un teléfono visible para los clientes'
        using errcode = 'check_violation';
    end if;
    if not exists (select 1 from public.vehiculos v where v.conductor_id = new.id) then
      raise exception 'Para estar disponible hace falta registrar tu transporte'
        using errcode = 'check_violation';
    end if;
    if not public.licencia_activa(new.id) then
      raise exception 'Tu licencia no está activa: no puedes recibir viajes'
        using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- completar_registro(): el alta en una sola llamada (P02 · P03)
-- ---------------------------------------------------------------------------------------------

-- Cliente:   completar_registro('cliente')
-- Conductor: completar_registro('conductor', '+53 5 123 4567', true, 'Suzuki GN 125', 'P123456', 'Roja', 'moto', 1)
-- Se puede volver a llamar para cambiar de tipo o corregir los datos.
create function public.completar_registro(
  p_rol              public.rol_usuario,
  p_telefono         text default null,
  p_telefono_visible boolean default false,
  p_marca            text default null,
  p_chapa            text default null,
  p_color            text default null,
  p_tipo             public.tipo_transporte default null,
  p_plazas           integer default null
)
returns public.perfiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  chapa_limpia text := nullif(upper(trim(p_chapa)), '');
  perfil public.perfiles;
begin
  if yo is null then
    raise exception 'Hay que entrar antes de completar el registro' using errcode = 'insufficient_privilege';
  end if;

  if p_rol = 'conductor' then
    if p_telefono is null or trim(p_telefono) = '' then
      raise exception 'El teléfono es obligatorio para los conductores' using errcode = 'check_violation';
    end if;
    if p_telefono_visible is not true then
      raise exception 'El conductor tiene que aceptar que sus clientes vean su teléfono' using errcode = 'check_violation';
    end if;
    if p_tipo is null then
      raise exception 'Falta el tipo de transporte' using errcode = 'check_violation';
    end if;
    if p_marca is null or p_color is null then
      raise exception 'Faltan los datos del transporte (marca y color)' using errcode = 'check_violation';
    end if;
    if chapa_limpia is null and p_tipo not in ('bicitaxi', 'otro') then
      raise exception 'La chapa es obligatoria para este transporte' using errcode = 'check_violation';
    end if;
    if p_plazas not between 1 and 60 then
      raise exception 'Las plazas van de 1 a 60' using errcode = 'check_violation';
    end if;

    insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas)
    values (yo, p_tipo, trim(p_marca), chapa_limpia, trim(p_color), coalesce(p_plazas, 1))
    on conflict (conductor_id) do update
      set tipo = excluded.tipo, marca = excluded.marca, chapa = excluded.chapa,
          color = excluded.color, plazas = excluded.plazas;
  end if;

  update public.perfiles
     set rol = p_rol,
         telefono = case when p_rol = 'conductor' then trim(p_telefono) else coalesce(trim(p_telefono), telefono) end,
         telefono_visible = p_rol = 'conductor' and p_telefono_visible,
         -- Un cliente nunca está disponible (y un conductor empieza sin estarlo).
         disponible = false,
         registro_completo = true,
         registrado_en = coalesce(registrado_en, now())
   where id = yo
  returning * into perfil;

  if perfil.id is null then
    raise exception 'No hay perfil para este usuario: vuelve a entrar' using errcode = 'no_data_found';
  end if;

  return perfil;
end;
$$;

comment on function public.completar_registro is
  'Alta en una llamada: tipo de usuario y, si es conductor, teléfono visible y transporte. Valida en el servidor.';

revoke execute on function public.completar_registro from public, anon;
grant execute on function public.completar_registro to authenticated;

-- ---------------------------------------------------------------------------------------------
-- enviar_posicion(): solo la última, con la hora del servidor y sin respuesta (ahorro de datos)
-- ---------------------------------------------------------------------------------------------

create function public.enviar_posicion(p_lat double precision, p_lon double precision)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  -- «is not true» rechaza también los vacíos.
  if (p_lat between -90 and 90 and p_lon between -180 and 180) is not true then
    raise exception 'Posición fuera de rango' using errcode = 'check_violation';
  end if;

  update public.perfiles
     set ubicacion = extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography,
         ubicacion_en = now()
   where id = yo;
end;
$$;

comment on function public.enviar_posicion is
  'Guarda la última posición propia con la hora del servidor. No devuelve nada.';

revoke execute on function public.enviar_posicion from public, anon;
grant execute on function public.enviar_posicion to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Conductores más cercanos
-- ---------------------------------------------------------------------------------------------

-- Conductores disponibles de la misma ciudad y con licencia activa. p_tipo vacío = cualquier transporte.
-- Busca a 2 km y amplía a 5 y 10 km si encuentra menos de p_minimo.
-- Orden: primero los vistos hace 12 min o menos y luego hasta 30 min; en cada grupo, por distancia. Más de 30: no salen.
-- Devuelve solo id, distancia y antigüedad: nombre, teléfono y vehículo se ven con un viaje asignado (fase 4).
create function public.conductores_cercanos(
  p_ubicacion extensions.geography,
  p_ciudad    text,
  p_tipo      public.tipo_transporte default null,
  p_minimo    integer default 3,
  p_limite    integer default 20
)
returns table (conductor_id uuid, distancia_m double precision, hace_min integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  radio integer;
begin
  if p_ubicacion is null or p_ciudad is null then
    return;
  end if;

  foreach radio in array array[2000, 5000, 10000] loop
    if radio = 10000 or (
      select count(*)
      from public.perfiles p
      join public.vehiculos v on v.conductor_id = p.id
      where p.rol = 'conductor'
        and p.disponible
        and p.ciudad = p_ciudad
        and (p_tipo is null or v.tipo = p_tipo)
        and p.ubicacion_en >= now() - interval '30 minutes'
        and extensions.st_dwithin(p.ubicacion, p_ubicacion, radio)
        and public.licencia_activa(p.id)
    ) >= p_minimo then
      return query
        select p.id,
               extensions.st_distance(p.ubicacion, p_ubicacion),
               greatest(0, floor(extract(epoch from (now() - p.ubicacion_en)) / 60))::integer
        from public.perfiles p
        join public.vehiculos v on v.conductor_id = p.id
        where p.rol = 'conductor'
          and p.disponible
          and p.ciudad = p_ciudad
          and (p_tipo is null or v.tipo = p_tipo)
          and p.ubicacion_en >= now() - interval '30 minutes'
          and extensions.st_dwithin(p.ubicacion, p_ubicacion, radio)
          and public.licencia_activa(p.id)
        order by (p.ubicacion_en < now() - interval '12 minutes'), 2
        limit p_limite;
      return;
    end if;
  end loop;
end;
$$;

comment on function public.conductores_cercanos is
  'Conductores disponibles de la ciudad: hasta 12 min primero, luego hasta 30; por cercanía, radio 2 → 5 → 10 km.';

revoke execute on function public.conductores_cercanos from public, anon;
grant execute on function public.conductores_cercanos to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Transportes en el mapa del cliente (P05)
-- ---------------------------------------------------------------------------------------------

-- Posición aproximada (rejilla de ~100 m), distancia, tipo y antigüedad, sin id ni nombre: el cliente ve que hay
-- transportes cerca, no quién es ni dónde está exactamente. Mismo orden que conductores_cercanos().
create function public.transportes_en_mapa(
  p_ubicacion extensions.geography,
  p_ciudad    text,
  p_tipo      public.tipo_transporte default null
)
returns table (
  lat         double precision,
  lon         double precision,
  distancia_m double precision,
  tipo        public.tipo_transporte,
  hace_min    integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select extensions.st_y(s.g), extensions.st_x(s.g), c.distancia_m, v.tipo, c.hace_min
  from public.conductores_cercanos(p_ubicacion, p_ciudad, p_tipo)
       with ordinality as c (conductor_id, distancia_m, hace_min, orden)
  join public.perfiles p on p.id = c.conductor_id
  join public.vehiculos v on v.conductor_id = c.conductor_id
  cross join lateral (
    select extensions.st_snaptogrid(p.ubicacion::extensions.geometry, 0.001) as g
  ) s
  where p.id <> (select auth.uid())
  order by c.orden;
$$;

comment on function public.transportes_en_mapa is
  'Transportes libres cerca, con la posición redondeada a ~100 m, su tipo y antigüedad, sin identificar al conductor.';

revoke execute on function public.transportes_en_mapa from public, anon;
grant execute on function public.transportes_en_mapa to authenticated;
