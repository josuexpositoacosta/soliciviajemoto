-- Pruebas de F24: si la licencia deja de valer (al conductor le caduca, al cliente lo bloquean) con un viaje acordado, los dos pueden verlo y acabarlo; empezar algo nuevo, no.
-- La app se apoya en esto para dejar abierto ese viaje y nada más.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

-- c1 cliente · a1 moto
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000015' || s)::uuid, 'sinlic-' || s || '@prueba.test'
from unnest(array['c1', 'a1']) s;
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000015c1', 'Clara', 'cliente', 'Quincelandia', null, null, '+53 5 150 0001', false),
  ('00000000-0000-0000-0000-0000000015a1', 'Ana', 'conductor', 'Quincelandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 150 0011', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-0000000015a1', 'moto', 'Suzuki', 'P150001', 'Roja', 1);
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles where id::text like '00000000-0000-0000-0000-0000000015%';
update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000015a1';

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-0000000015' || quien, 'role', 'authenticated')::text, true);
$$;
create function pg_temp.falla(orden text, codigo text) returns void language plpgsql as $$
declare hubo text;
begin
  begin
    execute orden;
  exception when others then
    hubo := sqlstate;
  end;
  assert hubo is not distinct from codigo, format('esperaba %s y hubo %s en: %s', codigo, hubo, orden);
end $$;
-- Acuerda el viaje número n con las dos licencias en vigor y después las caduca. Con el rol de la prueba, no con el de la app.
create function pg_temp.acordar(n text) returns uuid language plpgsql as $$
declare
  viaje uuid := ('15000000-0000-0000-0000-0000000000c' || n)::uuid;
  oferta uuid := ('15000000-0000-0000-0000-0000000000f' || n)::uuid;
begin
  update public.ajustes set cobro_desde = now() - interval '90 days' where unica;
  update public.licencias set estado = 'activa', hasta = now() + interval '30 days' where usuario_id::text like '00000000-0000-0000-0000-0000000015%';
  perform pg_temp.soy('c1');
  perform public.pedir_viaje(viaje, 22.40012, -79.96037, 'Quincelandia', 'Frente al parque', 'Hospital', 22.41234, -79.97123);
  perform pg_temp.soy('a1');
  perform public.enviar_oferta(oferta, viaje, 200, 'CUP', 5);
  perform pg_temp.soy('c1');
  perform public.aceptar_oferta(oferta);
  update public.licencias set desde = now() - interval '41 days', conductor_desde = now() - interval '41 days',
    hasta = now() - interval '6 days' where usuario_id::text like '00000000-0000-0000-0000-0000000015%';
  update public.licencias set estado = 'desactivada' where usuario_id = '00000000-0000-0000-0000-0000000015c1';
  return viaje;
end $$;
grant execute on function pg_temp.soy, pg_temp.falla to authenticated, anon;

-- 1. Con las licencias caducadas: verlo con chapa y teléfonos, mandar la posición, llegar y terminar.
select pg_temp.acordar('1');
set local role authenticated;
do $$
declare v record; hora timestamptz;
begin
  perform pg_temp.soy('c1');
  assert not public.licencia_activa('00000000-0000-0000-0000-0000000015c1'), 'el cliente debería estar bloqueado';
  select * into strict v from public.viaje_actual();
  assert v.chapa = 'P150001' and v.telefono = '+53 5 150 0011', format('el cliente ve: %s', v);
  assert (public.abrir_app('quince-telefono-c') #>> '{solicitud,id}') = v.id::text, 'abrir_app debería traer su viaje';
  assert (public.abrir_app('quince-telefono-c') #>> '{licencia,estado}') = 'desactivada', 'y decir que está bloqueado';

  perform pg_temp.soy('a1');
  assert public.abrir_app('quince-telefono-a') #>> '{licencia,causa}' = 'sin_pagar', 'al conductor le caducó';
  select * into strict v from public.viaje_actual();
  assert v.telefono = '+53 5 150 0001', format('el conductor ve: %s', v);
  perform public.enviar_posicion(22.4001, -79.9601);
  hora := public.ya_llegue(v.id);
  assert hora is not null, 'debería poder decir que llegó';
  perform public.terminar_viaje(v.id);
  assert (select count(*) from public.viaje_actual()) = 0, 'y terminarlo';
end $$;

-- 2. Lo nuevo sigue sin poderse.
do $$
begin
  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.pedir_viaje('15000000-0000-0000-0000-0000000000c9', 22.40012, -79.96037,
    'Quincelandia', 'Frente al parque', 'Hospital', 22.41234, -79.97123)$q$, '23514');
  perform pg_temp.soy('a1');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'sin licencia no ve solicitudes';
end $$;
reset role;
update public.perfiles set disponible = false where id = '00000000-0000-0000-0000-0000000015a1';
select pg_temp.falla($$update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000015a1'$$, '23514');

-- 3. Los dos pueden también cancelar.
update public.licencias set hasta = now() + interval '30 days' where usuario_id = '00000000-0000-0000-0000-0000000015a1';
update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000015a1';
select pg_temp.acordar('2');
set local role authenticated;
select pg_temp.soy('a1');
select public.cancelar_viaje('15000000-0000-0000-0000-0000000000c2');
reset role;
select pg_temp.acordar('3');
set local role authenticated;
select pg_temp.soy('c1');
select public.cancelar_solicitud('15000000-0000-0000-0000-0000000000c3');
reset role;
do $$
begin
  assert (select array_agg(estado::text order by id) from public.solicitudes
          where id::text like '15000000-0000-0000-0000-0000000000c%') = array['completada', 'cancelada', 'cancelada'], 'estados';
end $$;

rollback;
\echo '✔ 15_viaje_sin_licencia'
