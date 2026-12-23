-- El cliente ve venir a SU conductor (tarea D9). El conductor no manda nada nuevo: es la posición de enviar_posicion().
--
-- Quién y cuándo (conductor_se_ve): solo el cliente de ese viaje, asignado y sin «Ya llegué», desde 45 min antes de la recogida
-- hasta 12 h después. Los 45 min son los de Cadencia.margenRecogida en la app: antes, el conductor está con su día y con otros
-- clientes, y dónde anda no es asunto de este; además, es desde entonces cuando manda la posición más a menudo.
--
-- Cómo llega: por el canal «cliente:<id>», que su pantalla ya tiene abierto, con el punto dentro (unos 0,3 KB). Preguntar cuesta
-- unos 3 KB en cabeceras. Al abrir, al reconectar o con el canal caído viene en la misma consulta del pedido (conductor_en).

-- Realtime guarda los mensajes 3 días: sin poder borrarlos quedaría el recorrido del conductor, y solo se guarda la última.
do $$
begin
  if not has_table_privilege('realtime.messages', 'delete')
     or not (select r.rolbypassrls or r.rolsuper from pg_catalog.pg_roles r where r.rolname = current_user) then
    raise exception 'El usuario % no puede borrar en realtime.messages: con esta migración se guardaría el recorrido', current_user;
  end if;
end $$;

create function public.conductor_se_ve(p_sol public.solicitudes)
returns boolean
language sql
stable
set search_path = ''
as $$
  select p_sol.estado = 'asignada'
     and p_sol.conductor_id is not null
     and p_sol.llegada_en is null
     and now() >= p_sol.recogida_en - interval '45 minutes'
     and now() < p_sol.recogida_en + interval '12 hours';
$$;

-- Una columna más de «solicitudes» para la app: …?select=id,estado,conductor_en. Como cualquiera puede llamarla con una fila
-- inventada, de lo que le pasan solo se usa el id.
create function public.conductor_en(s public.solicitudes)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
           'lat', round(extensions.st_y(p.ubicacion::extensions.geometry)::numeric, 5),
           'lon', round(extensions.st_x(p.ubicacion::extensions.geometry)::numeric, 5),
           -- Cuánto hace, no la hora: el reloj del teléfono puede ir mal.
           'hace_s', greatest(0, floor(extract(epoch from now() - p.ubicacion_en)))::integer)
  from public.solicitudes x
  join public.perfiles p on p.id = x.conductor_id
  where x.id = s.id
    and x.cliente_id = (select auth.uid())
    and public.conductor_se_ve(x)
    and p.ubicacion is not null
    -- Más vieja, como en el resto de la app, ya no cuenta. Tampoco se enseña dónde estuvo antes de este viaje.
    and p.ubicacion_en >= now() - interval '30 minutes';
$$;

comment on function public.conductor_en is
  'La última posición del conductor de un viaje propio en curso: lat, lon y hace_s (segundos). Vacía si no toca verla o es de hace más de 30 min.';

-- Si algo falla no se manda, y enviar_posicion() sigue: el cliente lo verá al consultar.
create function public.avisar_posicion(p_cliente uuid, p_solicitud uuid, p_lat double precision, p_lon double precision)
returns void
language plpgsql
set search_path = ''
as $$
begin
  -- Se queda como mucho la última. La anterior salió hace al menos 30 s: ya se entregó.
  delete from realtime.messages m where m.topic = 'cliente:' || p_cliente::text and m.event = 'posicion';
  perform realtime.send(
    jsonb_build_object('solicitud', p_solicitud, 'lat', round(p_lat::numeric, 5), 'lon', round(p_lon::numeric, 5)),
    'posicion', 'cliente:' || p_cliente::text, true);
exception when others then
  raise warning 'No se pudo mandar la posición: %', sqlerrm;
end;
$$;

create or replace function public.enviar_posicion(p_lat double precision, p_lon double precision)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  viaje record;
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

  -- Casi siempre ninguno.
  for viaje in
    select s.id, s.cliente_id from public.solicitudes s
    where s.conductor_id = yo
      and s.recogida_en between now() - interval '12 hours' and now() + interval '45 minutes'
      and public.conductor_se_ve(s)
  loop
    perform public.avisar_posicion(viaje.cliente_id, viaje.id, p_lat, p_lon);
  end loop;
end;
$$;

comment on function public.enviar_posicion is
  'Guarda la última posición propia con la hora del servidor y, yendo a recoger, se la manda al cliente de ese viaje. No devuelve nada.';

revoke execute on function public.conductor_se_ve, public.avisar_posicion from public, anon, authenticated;
revoke execute on function public.conductor_en from public, anon;
grant execute on function public.conductor_en to authenticated;
