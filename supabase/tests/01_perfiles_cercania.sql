-- Pruebas de la migración de perfiles: cercanía y RLS. Se ejecuta con supabase/tests/ejecutar.sh.
-- Todo va en una transacción que se deshace al final: no deja datos.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- Usuarios de prueba (Supabase Auth). Plaza Mayor de Madrid como centro.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000c001', 'cliente@prueba.test'),
  ('00000000-0000-0000-0000-00000000a001', 'cerca@prueba.test'),
  ('00000000-0000-0000-0000-00000000a002', 'medio@prueba.test'),
  ('00000000-0000-0000-0000-00000000a003', 'lejos@prueba.test'),
  ('00000000-0000-0000-0000-00000000a004', 'ocupado@prueba.test'),
  ('00000000-0000-0000-0000-00000000a005', 'otra-ciudad@prueba.test'),
  ('00000000-0000-0000-0000-00000000a006', 'gps-viejo@prueba.test');

insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, disponible) values
  ('00000000-0000-0000-0000-00000000c001', 'Cliente',     'cliente',   'Madrid',   'SRID=4326;POINT(-3.7074 40.4155)', now(), false),
  -- ~0,5 km
  ('00000000-0000-0000-0000-00000000a001', 'Cerca',       'conductor', 'Madrid',   'SRID=4326;POINT(-3.7015 40.4155)', now(), false),
  -- ~3,4 km
  ('00000000-0000-0000-0000-00000000a002', 'Medio',       'conductor', 'Madrid',   'SRID=4326;POINT(-3.6674 40.4155)', now(), false),
  -- ~8,5 km
  ('00000000-0000-0000-0000-00000000a003', 'Lejos',       'conductor', 'Madrid',   'SRID=4326;POINT(-3.6074 40.4155)', now(), false),
  -- cerca pero no disponible
  ('00000000-0000-0000-0000-00000000a004', 'Ocupado',     'conductor', 'Madrid',   'SRID=4326;POINT(-3.7070 40.4155)', now(), false),
  -- ~20 m, en otra ciudad: cuenta igual, decide la distancia
  ('00000000-0000-0000-0000-00000000a005', 'Otra ciudad', 'conductor', 'Getafe',   'SRID=4326;POINT(-3.7072 40.4155)', now(), false),
  -- cerca pero con la posición de hace 31 minutos: ya no sale
  ('00000000-0000-0000-0000-00000000a006', 'GPS viejo',   'conductor', 'Madrid',   'SRID=4326;POINT(-3.7073 40.4155)', now() - interval '31 minutes', false);

-- Para estar disponible hace falta teléfono visible y transporte (migración de registro): se dan y luego se activan.
update public.perfiles set telefono = '+34 600 000 000', telefono_visible = true where rol = 'conductor' and id::text like '00000000-0000-0000-0000-00000000a00_';
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select id, 'moto', 'Suzuki GN 125', 'M' || right(id::text, 4), 'Roja' from public.perfiles where rol = 'conductor' and id::text like '00000000-0000-0000-0000-00000000a00_';
-- Y licencia activa (migración de licencias).
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles where rol = 'conductor' and id::text like '00000000-0000-0000-0000-00000000a00_';
update public.perfiles set disponible = true
where id in ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000a002',
             '00000000-0000-0000-0000-00000000a003', '00000000-0000-0000-0000-00000000a005',
             '00000000-0000-0000-0000-00000000a006');

-- 1. Con mínimo 1: se queda en 2 km y solo encuentra a los dos cercanos, sean de la ciudad que sean.
do $$
declare ids uuid[];
begin
  select array_agg(conductor_id order by distancia_m) into ids
  from public.conductores_cercanos('SRID=4326;POINT(-3.7074 40.4155)'::extensions.geography, 'Madrid', null, 1);
  assert ids = array['00000000-0000-0000-0000-00000000a005', '00000000-0000-0000-0000-00000000a001']::uuid[],
    format('radio 2 km: esperaba «Otra ciudad» y «Cerca», salió %s', ids);
end $$;

-- 2. Con mínimo 4: amplía hasta 10 km y los devuelve del más cercano al más lejano.
do $$
declare ids uuid[];
begin
  select array_agg(conductor_id order by distancia_m) into ids
  from public.conductores_cercanos('SRID=4326;POINT(-3.7074 40.4155)'::extensions.geography, 'Madrid', null, 4);
  assert ids = array['00000000-0000-0000-0000-00000000a005', '00000000-0000-0000-0000-00000000a001',
                     '00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-00000000a003']::uuid[],
    format('radio ampliado: esperaba Otra ciudad, Cerca, Medio, Lejos; salió %s', ids);
end $$;

-- 3. Las distancias son metros reales (Cerca ≈ 500 m).
do $$
declare d double precision;
begin
  select distancia_m into d
  from public.conductores_cercanos('SRID=4326;POINT(-3.7074 40.4155)'::extensions.geography, 'Madrid', null, 1)
  where conductor_id = '00000000-0000-0000-0000-00000000a001';
  assert d between 450 and 550, format('distancia de «Cerca»: esperaba ~500 m, salió %s', d);
end $$;

-- 4. Sin ciudad devuelve lo mismo; sin posición, nada.
do $$
begin
  assert (select count(*) from public.conductores_cercanos('SRID=4326;POINT(-3.7074 40.4155)'::extensions.geography, null)) = 3,
    'sin ciudad, los tres a menos de 5 km';
  assert not exists (select 1 from public.conductores_cercanos(null, 'Madrid')), 'sin posición no debería devolver conductores';
end $$;

-- 5. Un cliente no puede marcarse como disponible.
do $$
begin
  begin
    update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-00000000c001';
    assert false, 'un cliente no debería poder estar disponible';
  exception when check_violation then
    null;
  end;
end $$;

-- 6. RLS: como usuario autenticado, el cliente solo ve su propio perfil.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-00000000c001", "role": "authenticated"}', true) \g /dev/null
do $$
declare n integer;
begin
  select count(*) into n from public.perfiles;
  assert n = 1, format('RLS: el cliente debería ver 1 perfil (el suyo), ve %s', n);
end $$;

-- 7. RLS: el cliente no puede editar el perfil de otro (la actualización no toca ninguna fila).
do $$
declare n integer;
begin
  update public.perfiles set nombre = 'pirata' where id = '00000000-0000-0000-0000-00000000a001';
  get diagnostics n = row_count;
  assert n = 0, 'RLS: el cliente no debería poder editar a otro usuario';
end $$;

-- 8. conductores_cercanos es interna: ni con sesión se puede llamar (da id y distancia exacta).
do $$
begin
  begin
    perform public.conductores_cercanos('SRID=4326;POINT(-3.7074 40.4155)'::extensions.geography, 'Madrid');
    raise exception 'un usuario no debería poder llamar a conductores_cercanos';
  exception when insufficient_privilege then null;
  end;
end $$;

-- 9. Un admin (app_metadata.rol = admin) ve todos los perfiles.
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-0000-0000-00000000a001", "role": "authenticated", "app_metadata": {"rol": "admin"}}', true) \g /dev/null
do $$
declare n integer;
begin
  -- Solo los de prueba: la base de desarrollo ya tiene usuarios reales.
  select count(*) into n from public.perfiles where id::text ~ '^00000000-0000-0000-0000-00000000[ac]00[1-6]$';
  assert n = 7, format('admin: debería ver los 7 perfiles de prueba, ve %s', n);
end $$;

-- 10. Anónimo (sin sesión) no ve nada ni puede buscar.
reset role;
set local role anon;
do $$
begin
  assert (select count(*) from public.perfiles) = 0, 'anónimo no debería ver perfiles';
end $$;
do $$
begin
  begin
    perform public.conductores_cercanos('SRID=4326;POINT(-3.7074 40.4155)'::extensions.geography, 'Madrid');
    assert false, 'anónimo no debería poder buscar conductores';
  exception when insufficient_privilege then
    null;
  end;
end $$;

reset role;
rollback;
\echo '✔ 01_perfiles_cercania: 10 pruebas superadas'
