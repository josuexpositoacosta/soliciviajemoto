-- El teléfono del cliente (N3): lo guarda él en su perfil y solo lo lee el conductor que elija.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
\ir _tarjeta.sql

-- c1 cliente · a1, a2 motos
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000077' || s)::uuid, 'tel-' || s || '@prueba.test'
from unnest(array['c1', 'a1', 'a2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000077c1', 'Clara', 'cliente', 'Telelandia', null, null, null, false),
  ('00000000-0000-0000-0000-0000000077a1', 'Ana', 'conductor', 'Telelandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 770 0011', true),
  ('00000000-0000-0000-0000-0000000077a2', 'Beto', 'conductor', 'Telelandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 770 0012', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-0000000077a1', 'moto', 'Suzuki', 'P770001', 'Roja', 1),
  ('00000000-0000-0000-0000-0000000077a2', 'moto', 'Suzuki', 'P770002', 'Azul', 1);
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles where id::text like '00000000-0000-0000-0000-0000000077%';
update public.perfiles set disponible = true where id::text like '00000000-0000-0000-0000-0000000077a%';

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-0000000077' || quien, 'role', 'authenticated')::text, true);
$$;
grant execute on function pg_temp.soy to authenticated;

set local role authenticated;
do $$
declare
  viaje uuid := '77000000-0000-0000-0000-0000000000c1';
  v record;
begin
  -- Lo guarda él, como la app.
  perform pg_temp.soy('c1');
  update public.perfiles set telefono = '51234567' where id = auth.uid();
  assert (select telefono from public.perfiles where id = auth.uid()) = '51234567';
  perform public.pedir_viaje(viaje, 22.40012, -79.96037, 'Telelandia', 'Frente al parque', 'Hospital', 22.41234, -79.97123);
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('77000000-0000-0000-0000-0000000000f1', viaje, 200, 'CUP', 5);
  perform pg_temp.soy('a2');
  perform public.enviar_oferta('77000000-0000-0000-0000-0000000000f2', viaje, 250, 'CUP', 5);

  -- Antes de elegir, ninguno.
  assert (select count(*) from public.perfiles where id = '00000000-0000-0000-0000-0000000077c1') = 0;
  assert (select jsonb_agg(to_jsonb(s))::text from public.solicitudes_cercanas() s) not like '%51234567%';

  perform pg_temp.soy('c1');
  perform public.aceptar_oferta('77000000-0000-0000-0000-0000000000f1');
  perform pg_temp.soy('a1');
  select * into strict v from public.viaje_actual();
  assert v.telefono = '51234567', format('el elegido ve: %s', v);

  -- El que no fue elegido, tampoco después.
  perform pg_temp.soy('a2');
  assert (select count(*) from public.perfiles where id = '00000000-0000-0000-0000-0000000077c1') = 0;
  assert (select count(*) from public.viaje_actual()) = 0;
  assert (select count(*) from public.viaje_contacto(viaje)) = 0;

  -- Y puede quitarlo.
  perform pg_temp.soy('c1');
  update public.perfiles set telefono = null where id = auth.uid();
  assert (select telefono from public.perfiles where id = auth.uid()) is null;
end $$;
rollback;
\echo '✔ 77_telefono_cliente'
