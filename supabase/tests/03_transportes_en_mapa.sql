-- Pruebas de transportes_en_mapa(): posición aproximada, sin ids y solo con sesión.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql
\ir _mapa.sql

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000003c1', 'cliente-mapa@prueba.test'),
  ('00000000-0000-0000-0000-0000000003a1', 'moto-mapa@prueba.test');

insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000003c1', 'Cliente', 'cliente', 'Pruebalandia',
   'SRID=4326;POINT(-79.964700 22.406700)', now(), null, false),
  ('00000000-0000-0000-0000-0000000003a1', 'Motocarro', 'conductor', 'Pruebalandia',
   'SRID=4326;POINT(-79.961234 22.408765)', now(), '+53 5 000 0000', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
values ('00000000-0000-0000-0000-0000000003a1', 'motocarro', 'Suzuki', 'P000001', 'Roja');
insert into public.licencias (usuario_id, hasta) values ('00000000-0000-0000-0000-0000000003a1', now() + interval '30 days');
update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000003a1';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000003c1", "role": "authenticated"}', true) \g /dev/null

-- 1. Devuelve el transporte con la posición redondeada a 3 decimales (~100 m) su distancia, tipo y antigüedad.
do $$
declare r record;
begin
  select * into r from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.964700 22.406700)'::extensions.geography, 'Pruebalandia');
  assert r.lat = 22.409 and r.lon = -79.961, format('posición no redondeada: %s, %s', r.lat, r.lon);
  assert r.distancia_m between 300 and 500, format('distancia inesperada: %s', r.distancia_m);
  assert r.tipo = 'motocarro' and r.hace_min = 0, format('tipo o antigüedad inesperados: %s', row_to_json(r));
  -- Nada que identifique al conductor: la ficha va vacía, porque no la activó.
  assert r.ficha is null, 'ficha de quien no la activó';
  assert (select array_agg(k order by k) from json_object_keys(
      public.transportes_en_mapa('SRID=4326;POINT(-79.964700 22.406700)'::extensions.geography, 'Pruebalandia') -> 0) k)
    = array['distancia_m', 'ficha', 'hace_min', 'lat', 'lon', 'tipo'], format('columnas inesperadas: %s', row_to_json(r));
  -- Por tipo: el suyo sale; otro, no.
  assert (select count(*) from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.964700 22.406700)'::extensions.geography,
          'Pruebalandia', 'motocarro')) = 1, 'filtrando por motocarro debería salir';
  assert not exists (select 1 from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.964700 22.406700)'::extensions.geography,
          'Pruebalandia', 'auto')), 'filtrando por auto no debería salir';
end $$;

-- 2. El propio conductor no se ve a sí mismo.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000003a1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  assert not exists (select 1 from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.961234 22.408765)'::extensions.geography, 'Pruebalandia')),
    'el conductor no debería verse en su propio mapa';
end $$;

-- 3. Sin sesión no se puede llamar.
reset role;
set local role anon;
do $$
begin
  begin
    perform public.transportes_en_mapa('SRID=4326;POINT(-79.9647 22.4067)'::extensions.geography, 'Pruebalandia');
    assert false, 'anon no debería poder ver transportes';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
rollback;
