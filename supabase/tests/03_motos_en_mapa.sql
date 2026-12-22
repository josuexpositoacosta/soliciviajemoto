-- Pruebas de motos_en_mapa(): posición aproximada, sin ids y solo con sesión.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000003c1', 'cliente-mapa@prueba.test'),
  ('00000000-0000-0000-0000-0000000003a1', 'moto-mapa@prueba.test');

insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000003c1', 'Cliente', 'cliente', 'Pruebalandia',
   'SRID=4326;POINT(-79.964700 22.406700)', now(), null, false),
  ('00000000-0000-0000-0000-0000000003a1', 'Moto', 'motorista', 'Pruebalandia',
   'SRID=4326;POINT(-79.961234 22.408765)', now(), '+53 5 000 0000', true);
insert into public.motos (motorista_id, marca, chapa, color)
values ('00000000-0000-0000-0000-0000000003a1', 'Suzuki', 'P000001', 'Roja');
insert into public.licencias (usuario_id, hasta) values ('00000000-0000-0000-0000-0000000003a1', now() + interval '30 days');
update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000003a1';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000003c1", "role": "authenticated"}', true) \g /dev/null

-- 1. Devuelve la moto con la posición redondeada a 3 decimales (~100 m) y su distancia.
do $$
declare r record;
begin
  select * into r from public.motos_en_mapa('SRID=4326;POINT(-79.964700 22.406700)'::extensions.geography, 'Pruebalandia');
  assert r.lat = 22.409 and r.lon = -79.961, format('posición no redondeada: %s, %s', r.lat, r.lon);
  assert r.distancia_m between 300 and 500, format('distancia inesperada: %s', r.distancia_m);
end $$;

-- 2. El propio motorista no se ve a sí mismo.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000003a1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  assert not exists (select 1 from public.motos_en_mapa('SRID=4326;POINT(-79.961234 22.408765)'::extensions.geography, 'Pruebalandia')),
    'el motorista no debería verse en su propio mapa';
end $$;

-- 3. Sin sesión no se puede llamar.
reset role;
set local role anon;
do $$
begin
  begin
    perform public.motos_en_mapa('SRID=4326;POINT(-79.9647 22.4067)'::extensions.geography, 'Pruebalandia');
    assert false, 'anon no debería poder ver motos';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
rollback;
