-- Pruebas de la hora de Cuba dentro de abrir_app(): lo que baja dice lo mismo que la base, hora a hora, y las apps instaladas no lo reciben.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- Como lo lee la app: el último cambio que ya pasó.
create function pg_temp.minutos(cambios jsonb, en timestamptz) returns integer language sql as $$
  select coalesce((
    select (cambios ->> (i + 1))::integer from generate_series(1, jsonb_array_length(cambios) - 2, 2) i
    where (cambios ->> i)::bigint <= extract(epoch from en) order by i desc limit 1), (cambios ->> 0)::integer);
$$;
grant execute on all functions in schema pg_temp to authenticated;

insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000057001', 'hora-c1@prueba.test');
insert into public.perfiles (id, nombre, rol, ciudad, telefono, ubicacion, ubicacion_en)
values ('00000000-0000-0000-0000-000000057001', 'Hora c1', 'cliente', 'Horalandia', '+53 5 570 0001',
        extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), now());
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000057001", "role": "authenticated"}', true) \g /dev/null

-- 1. Dice lo mismo que la base en cada hora de más de un año hacia atrás y hacia delante, también justo en el cambio.
do $$
declare
  c constant jsonb := public.hora_cuba_al_telefono();
  mal timestamptz;
begin
  assert jsonb_array_length(c) % 2 = 1 and jsonb_array_length(c) between 3 and 11, c::text;
  select t into mal from generate_series(date_trunc('hour', now()) - interval '9500 hours', now() + interval '9500 hours', interval '1 hour') t
  where t at time zone 'UTC' + make_interval(mins => pg_temp.minutos(c, t)) <> t at time zone 'America/Havana' limit 1;
  assert mal is null, format('%s en %s', c, mal);
end $$;

-- 2. No depende de la zona de la sesión.
do $$
declare c constant jsonb := public.hora_cuba_al_telefono();
begin
  set local timezone = 'Asia/Tokyo';
  assert public.hora_cuba_al_telefono() = c, 'Tokio';
  set local timezone = 'America/Havana';
  assert public.hora_cuba_al_telefono() = c, 'La Habana';
  set local timezone = 'UTC';
end $$;

-- 3. Solo a la app que manda p_funciones, y poco. Sin entrar, nadie.
set local role authenticated;
do $$
declare r jsonb;
begin
  assert not public.abrir_app('hora-tel-c1', 'Redmi', '0.2.0') ? 'hora_cuba', 'la app instalada, como siempre';
  r := public.abrir_app('hora-tel-c1', 'Redmi', '0.3.0', '0', 0);
  assert r -> 'hora_cuba' = public.hora_cuba_al_telefono() and r -> 'perfil' ->> 'nombre' = 'Hora c1', r::text;
  assert octet_length((r -> 'hora_cuba')::text) < 100, (r -> 'hora_cuba')::text;
  assert not has_function_privilege('anon', 'public.hora_cuba_al_telefono()', 'execute');
  perform set_config('prueba.hora', (r -> 'hora_cuba')::text, true);
end $$;
reset role;

select octet_length(current_setting('prueba.hora')) || ': ' || current_setting('prueba.hora') as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 57 la hora de Cuba'
