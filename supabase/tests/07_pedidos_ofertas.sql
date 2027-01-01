-- Pruebas de pedidos y ofertas (3.1, 3.2, 3.6, 4.1): flujo, reintentos, permisos, caducidad, choque y privacidad.
-- La aceptación simultánea con dos conexiones está en simultaneas.sh.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- c1, c2, c3 clientes · a1 y a2 motos · a3 bicitaxi · a4 moto sin ponerse disponible · ad admin
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000007' || s)::uuid, 'ped-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'c3', 'a1', 'a2', 'a3', 'a4', 'ad']) s;

insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000007c1', 'Clara', 'cliente', 'Pedilandia', null, null, '+53 5 700 0001', false),
  ('00000000-0000-0000-0000-0000000007c2', 'Carlos', 'cliente', 'Pedilandia', null, null, null, false),
  ('00000000-0000-0000-0000-0000000007c3', 'Carmen', 'cliente', 'Pedilandia', null, null, null, false),
  ('00000000-0000-0000-0000-0000000007a1', 'Ana', 'conductor', 'Pedilandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 700 0011', true),
  ('00000000-0000-0000-0000-0000000007a2', 'Abel', 'conductor', 'Pedilandia',
   'SRID=4326;POINT(-79.94551 22.40012)', now(), '+53 5 700 0012', true),
  ('00000000-0000-0000-0000-0000000007a3', 'Alma', 'conductor', 'Pedilandia',
   'SRID=4326;POINT(-79.95900 22.40000)', now(), '+53 5 700 0013', true),
  ('00000000-0000-0000-0000-0000000007a4', 'Alex', 'conductor', 'Pedilandia',
   'SRID=4326;POINT(-79.95900 22.40000)', now(), '+53 5 700 0014', true),
  ('00000000-0000-0000-0000-0000000007ad', 'Admin', 'cliente', null, null, null, null, false);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-0000000007a1', 'moto', 'Suzuki', 'P700001', 'Roja', 1),
  ('00000000-0000-0000-0000-0000000007a2', 'moto', 'Honda', 'P700002', 'Negra', 1),
  ('00000000-0000-0000-0000-0000000007a3', 'bicitaxi', 'Techo verde', null, 'Verde', 2),
  ('00000000-0000-0000-0000-0000000007a4', 'moto', 'Jawa', 'P700004', 'Azul', 1);
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles
where id::text like '00000000-0000-0000-0000-0000000007%' and nombre <> 'Admin';
update public.perfiles set disponible = true
where id::text like '00000000-0000-0000-0000-0000000007a_' and rol = 'conductor' and nombre <> 'Alex';

-- Ayudas de la prueba: entrar como otro usuario y comprobar que una orden falla con un código.
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-0000000007' || quien, 'role', 'authenticated')::text, true);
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
grant execute on function pg_temp.soy, pg_temp.falla to authenticated, anon;

set local role authenticated;

-- 1. Pedir: devuelve caducidad de 30 min y conductores cerca; repetir con el mismo id no duplica.
do $$
declare r record; r2 record;
begin
  perform pg_temp.soy('c1');
  select * into r from public.pedir_viaje('70000000-0000-0000-0000-0000000000c1', 22.40012, -79.96037, 'Pedilandia',
    ' Frente al parque ', 'Hospital', 22.41, -79.97, null, 'moto', 'Llevo una maleta');
  assert r.caduca_en = now() + interval '30 minutes', format('caducidad: %s', r.caduca_en);
  assert r.conductores_cerca = 2, format('motos disponibles cerca: %s', r.conductores_cerca);
  select * into r2 from public.pedir_viaje('70000000-0000-0000-0000-0000000000c1', 22.40012, -79.96037, 'Pedilandia');
  assert r2 = r, 'repetir debería devolver lo mismo';
  assert (select count(*) from public.solicitudes) = 1, 'repetir no debería duplicar';
  assert (select punto_referencia from public.solicitudes) = 'Frente al parque', 'referencia sin espacios sobrantes';
  -- Otra distinta con una abierta, no.
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia')$q$, 'PT409');
end $$;

-- 2. Datos no válidos, id ajeno, conductor que pide y sin entrar.
do $$
begin
  perform pg_temp.soy('c2');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c1', 22.4, -79.96, 'Pedilandia')$q$, 'PT409');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 95, -79.96, 'Pedilandia')$q$, '23514');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', null, -79.96, 'Pedilandia')$q$, '23514');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, ' ')$q$, '23514');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia', repeat('x', 161))$q$, '23514');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia', p_destino_lat => 22)$q$, '23514');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia', p_hora => now() - interval '1 hour')$q$, '23514');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia', p_hora => now() + interval '8 days')$q$, '23514');
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia')$q$, '23514');
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia')$q$, '42501');
end $$;

-- 3. Solicitudes cercanas: el de moto la ve con la distancia a 100 m; el bicitaxi y el no disponible, no.
do $$
declare r record;
begin
  perform pg_temp.soy('a1');
  select * into strict r from public.solicitudes_cercanas();
  assert r.id = '70000000-0000-0000-0000-0000000000c1' and r.referencia = 'Pedilandia' and r.destino is null
    and r.nota is null and r.destino_lat is not null and r.oferta_id is null, format('fila inesperada: %s', r);
  assert r.distancia_m = 1100, format('distancia aproximada: %s', r.distancia_m);
  perform pg_temp.soy('a3');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'otro transporte no debería verla';
  perform pg_temp.soy('a4');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'sin estar disponible no debería ver ninguna';
  perform pg_temp.soy('c2');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'un cliente no ve solicitudes';
end $$;

-- 4. Ofertar: repetir no duplica; id ajeno, tipo distinto, no disponible y datos no válidos se rechazan.
do $$
declare r record;
begin
  perform pg_temp.soy('a1');
  select * into r from public.enviar_oferta('70000000-0000-0000-0000-0000000000f1', '70000000-0000-0000-0000-0000000000c1', 300, 'cup', 8);
  assert r.estado = 'enviada', 'debería quedar enviada';
  select * into r from public.enviar_oferta('70000000-0000-0000-0000-0000000000f1', '70000000-0000-0000-0000-0000000000c1', 300, 'CUP', 8);
  assert r.id = '70000000-0000-0000-0000-0000000000f1' and (select count(*) from public.ofertas) = 1, 'repetir no debería duplicar';
  -- Con el mismo id no se cambia el precio: el cliente podría aceptar uno que no vio.
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f1', '70000000-0000-0000-0000-0000000000c1', 900, 'CUP', 8)$q$, 'PT409');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 0, 'CUP')$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 0.001, 'CUP')$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 'NaN', 'CUP')$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 10000001, 'CUP')$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 300, 'pesos')$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 300, 'CUP', 241)$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000ff', 300, 'CUP')$q$, 'PT404');

  perform pg_temp.soy('a2');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f1', '70000000-0000-0000-0000-0000000000c1', 300, 'CUP', 8)$q$, 'PT409');
  perform pg_temp.falla($q$select public.retirar_oferta('70000000-0000-0000-0000-0000000000f1')$q$, 'PT404');
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000f2', '70000000-0000-0000-0000-0000000000c1', 250, 'CUP', 12);

  perform pg_temp.soy('a3');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 300, 'CUP')$q$, 'PT404');
  perform pg_temp.soy('a4');
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 300, 'CUP')$q$, '23514');
end $$;

-- 5. Cambiar el precio con un id nuevo retira la anterior; un reintento tardío de la vieja no la revive.
do $$
declare r record;
begin
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000f3', '70000000-0000-0000-0000-0000000000c1', 280, 'CUP', 8);
  select * into r from public.enviar_oferta('70000000-0000-0000-0000-0000000000f1', '70000000-0000-0000-0000-0000000000c1', 300, 'CUP', 8);
  assert r.estado = 'retirada', 'la vieja debería seguir retirada';
  select * into strict r from public.solicitudes_cercanas();
  assert r.oferta_id = '70000000-0000-0000-0000-0000000000f3' and r.precio = 280 and r.oferta_estado = 'enviada', 'debería ver su oferta vigente';
end $$;

-- 6. Antes de aceptar: el cliente ve lo justo y nadie lee las tablas del otro.
do $$
declare r record; n integer;
begin
  perform pg_temp.soy('c1');
  select count(*) into n from public.ofertas_recibidas('70000000-0000-0000-0000-0000000000c1');
  assert n = 2, format('esperaba 2 ofertas y hay %s', n);
  select * into r from public.ofertas_recibidas('70000000-0000-0000-0000-0000000000c1') limit 1;
  assert r.nombre = 'Ana' and r.distancia_m = 1100 and r.marca = 'Suzuki' and r.precio = 280, format('primera: %s', r);
  assert to_jsonb(r)::text !~ '700 00|P70000|0000000007a', format('se escapa un dato privado: %s', to_jsonb(r));
  assert (select count(*) from public.ofertas) = 0, 'el cliente no debería leer la tabla ofertas (lleva conductor_id)';
  assert (select count(*) from public.viaje_actual()) = 0, 'sin aceptar no hay datos cruzados';

  perform pg_temp.soy('a1');
  select * into r from public.solicitudes_cercanas();
  assert to_jsonb(r)::text !~ '700 00|0000000007c|79\.96037|22\.40012|Clara', format('se escapa un dato privado: %s', to_jsonb(r));
  assert (select count(*) from public.solicitudes) = 0, 'el conductor no debería leer solicitudes';
  assert (select count(*) from public.ofertas) = 2, 'el conductor ve solo sus ofertas';
  assert (select count(*) from public.perfiles) = 1 and (select count(*) from public.vehiculos) = 1, 'solo lo propio';
  assert (select count(*) from public.viaje_actual()) = 0, 'sin aceptar no hay datos cruzados';
end $$;

-- 7. Un tercero no lee, no acepta, no cancela, no rechaza ni termina; nadie escribe en las tablas ni usa las internas.
do $$
begin
  perform pg_temp.soy('c3');
  assert (select count(*) from public.solicitudes) = 0 and (select count(*) from public.ofertas) = 0, 'un tercero no lee nada';
  assert (select count(*) from public.ofertas_recibidas('70000000-0000-0000-0000-0000000000c1')) = 0, 'ni por la función';
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f3')$q$, 'PT404');
  perform pg_temp.falla($q$select public.cancelar_solicitud('70000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
  perform pg_temp.falla($q$select public.rechazar_ofertas('70000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
  perform pg_temp.falla($q$select public.terminar_viaje('70000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
  perform pg_temp.falla($q$select public.cancelar_viaje('70000000-0000-0000-0000-0000000000c1')$q$, 'PT404');

  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$update public.solicitudes set estado = 'asignada'$q$, '42501');
  perform pg_temp.falla($q$delete from public.solicitudes$q$, '42501');
  perform pg_temp.falla($q$truncate public.solicitudes cascade$q$, '42501');
  perform pg_temp.falla($q$insert into public.ofertas select * from public.ofertas$q$, '42501');
  perform pg_temp.falla($q$select public.datos_de_viaje('00000000-0000-0000-0000-0000000007a1')$q$, '42501');
  perform pg_temp.falla($q$select public.caducar_solicitudes()$q$, '42501');
  perform pg_temp.falla($q$select public.avisar('cliente', '00000000-0000-0000-0000-0000000007c1', 'viaje', null)$q$, '42501');
  perform pg_temp.falla($q$select public.distancia_aproximada(null, null)$q$, '42501');
end $$;

set local role anon;
do $$
begin
  perform pg_temp.falla($q$select * from public.solicitudes$q$, '42501');
  perform pg_temp.falla($q$select * from public.ofertas$q$, '42501');
  perform pg_temp.falla($q$select public.viaje_actual()$q$, '42501');
  perform pg_temp.falla($q$select public.cancelar_viaje('70000000-0000-0000-0000-0000000000c1')$q$, '42501');
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f3')$q$, '42501');
end $$;
set local role authenticated;

-- 8. Licencia inactiva: ni pedir, ni ofertar, ni aceptar; y la oferta de un conductor sin licencia no sale.
reset role;
update public.licencias set estado = 'desactivada'
where usuario_id in ('00000000-0000-0000-0000-0000000007c1', '00000000-0000-0000-0000-0000000007c3', '00000000-0000-0000-0000-0000000007a2');
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c3');
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia')$q$, '23514');
  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f3')$q$, '23514');
  assert (select count(*) from public.ofertas_recibidas('70000000-0000-0000-0000-0000000000c1')) = 1, 'solo la del conductor con licencia';
  perform pg_temp.soy('a2');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'sin licencia no ve solicitudes';
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 300, 'CUP')$q$, '23514');
end $$;
reset role;
update public.licencias set estado = 'activa' where usuario_id in ('00000000-0000-0000-0000-0000000007c1', '00000000-0000-0000-0000-0000000007c3');
set local role authenticated;
do $$
begin
  -- Aceptar a un conductor que perdió la licencia después de ofertar.
  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f2')$q$, 'PT409');
end $$;
reset role;
update public.licencias set estado = 'activa' where usuario_id = '00000000-0000-0000-0000-0000000007a2';
set local role authenticated;

-- 9. Aceptar: datos cruzados, las demás rechazadas, repetir devuelve lo mismo y la segunda aceptación falla.
do $$
declare r record; r2 record;
begin
  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f1')$q$, 'PT409');
  select * into strict r from public.aceptar_oferta('70000000-0000-0000-0000-0000000000f3');
  assert r.nombre = 'Ana' and r.telefono = '+53 5 700 0011' and r.chapa = 'P700001' and r.precio = 280
    and not r.soy_conductor and r.recogida_en = now(), format('datos del conductor: %s', r);
  select * into strict r2 from public.aceptar_oferta('70000000-0000-0000-0000-0000000000f3');
  assert r2 = r, 'repetir debería devolver lo mismo';
  select * into strict r2 from public.viaje_actual();
  assert r2 = r, 'viaje_actual debería dar los mismos datos';
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f2')$q$, 'PT409');

  perform pg_temp.soy('a1');
  select * into strict r from public.viaje_actual();
  assert r.nombre = 'Clara' and r.telefono = '+53 5 700 0001' and r.soy_conductor and r.chapa is null
    and abs(r.lat - 22.40012) < 1e-9 and abs(r.lon + 79.96037) < 1e-9, format('datos del cliente: %s', r);
  perform pg_temp.falla($q$select public.retirar_oferta('70000000-0000-0000-0000-0000000000f3')$q$, 'PT409');
  perform pg_temp.soy('a2');
  assert (select estado from public.ofertas) = 'rechazada', 'la otra oferta debería quedar rechazada';
  assert (select count(*) from public.viaje_actual()) = 0, 'el conductor rechazado no ve nada';
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f9', '70000000-0000-0000-0000-0000000000c1', 200, 'CUP')$q$, 'PT404');
  perform pg_temp.soy('c3');
  assert (select count(*) from public.viaje_actual()) = 0, 'un tercero no ve el viaje';
end $$;

-- 10. Choque de 45 min: a1 recoge ahora; a los 44 min no puede y a los 45 sí. Retirar, rechazar y volver a ofertar.
do $$
declare r record;
begin
  perform pg_temp.soy('c2');
  perform public.pedir_viaje('70000000-0000-0000-0000-0000000000c2', 22.4, -79.96, 'Pedilandia', p_hora => now() + interval '44 minutes');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000f4', '70000000-0000-0000-0000-0000000000c2', 100, 'CUP');
  perform pg_temp.soy('c2');
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f4')$q$, 'PT409');
  assert (select estado from public.solicitudes) = 'abierta', 'tras el choque sigue abierta';

  perform public.rechazar_ofertas('70000000-0000-0000-0000-0000000000c2');
  assert (select count(*) from public.ofertas_recibidas('70000000-0000-0000-0000-0000000000c2')) = 0, 'rechazadas';
  assert (select estado from public.solicitudes) = 'abierta', 'al rechazar sigue abierta';
  perform pg_temp.soy('a1');
  assert (select oferta_estado from public.solicitudes_cercanas()) = 'rechazada', 'el conductor ve que se la rechazaron';
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000f5', '70000000-0000-0000-0000-0000000000c2', 90, 'CUP');
  perform public.retirar_oferta('70000000-0000-0000-0000-0000000000f5');
  perform public.retirar_oferta('70000000-0000-0000-0000-0000000000f5');
  perform pg_temp.soy('c2');
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f5')$q$, 'PT409');
  perform public.cancelar_solicitud('70000000-0000-0000-0000-0000000000c2');
  perform public.cancelar_solicitud('70000000-0000-0000-0000-0000000000c2');

  perform public.pedir_viaje('70000000-0000-0000-0000-0000000000c3', 22.4, -79.96, 'Pedilandia', p_hora => now() + interval '45 minutes');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000f6', '70000000-0000-0000-0000-0000000000c3', 100, 'CUP');
  perform pg_temp.soy('c2');
  perform public.aceptar_oferta('70000000-0000-0000-0000-0000000000f6');
  perform pg_temp.soy('a1');
  assert (select array_agg(right(id::text, 2)) from public.viaje_actual()) = array['c1', 'c3'], 'los dos, primero el que toca';
end $$;

-- 11. Terminar (cualquiera de los dos) y cancelar un viaje asignado.
do $$
begin
  perform pg_temp.soy('a1');
  perform public.terminar_viaje('70000000-0000-0000-0000-0000000000c1');
  perform public.terminar_viaje('70000000-0000-0000-0000-0000000000c1');
  perform pg_temp.soy('c1');
  assert (select estado = 'completada' and cerrada_en is not null from public.solicitudes), 'debería estar completada';
  assert (select count(*) from public.viaje_actual()) = 0, 'ya no es el viaje actual';
  perform pg_temp.falla($q$select public.cancelar_solicitud('70000000-0000-0000-0000-0000000000c1')$q$, 'PT409');
  perform pg_temp.soy('c2');
  perform public.cancelar_solicitud('70000000-0000-0000-0000-0000000000c3');
  assert (select cancelada_por from public.solicitudes where id = '70000000-0000-0000-0000-0000000000c3') = 'cliente', 'canceló el cliente';
  perform pg_temp.falla($q$select public.terminar_viaje('70000000-0000-0000-0000-0000000000c3')$q$, 'PT409');
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f6')$q$, 'PT409');
  perform pg_temp.soy('a1');
  assert (select count(*) from public.viaje_actual()) = 0, 'cancelado: el conductor ya no ve los datos';
  -- Sobre uno que ya canceló el cliente no hace nada; sobre uno terminado, error.
  perform public.cancelar_viaje('70000000-0000-0000-0000-0000000000c3');
  perform pg_temp.falla($q$select public.cancelar_viaje('70000000-0000-0000-0000-0000000000c1')$q$, 'PT409');
  perform pg_temp.soy('c2');
  assert (select cancelada_por from public.solicitudes where id = '70000000-0000-0000-0000-0000000000c3') = 'cliente', 'no debería cambiar quién canceló';
end $$;

-- 11b. Cancela el conductor asignado: solo él, una vez, sin reabrir el pedido; el cliente puede pedir otro.
do $$
begin
  perform pg_temp.soy('c2');
  perform public.pedir_viaje('70000000-0000-0000-0000-0000000000c6', 22.4, -79.96, 'Pedilandia');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000e1', '70000000-0000-0000-0000-0000000000c6', 100, 'CUP');
  perform pg_temp.falla($q$select public.cancelar_viaje('70000000-0000-0000-0000-0000000000c6')$q$, 'PT404');
  perform pg_temp.soy('a2');
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000e2', '70000000-0000-0000-0000-0000000000c6', 100, 'CUP');
  perform pg_temp.soy('c2');
  perform public.aceptar_oferta('70000000-0000-0000-0000-0000000000e1');
  -- Ni el cliente (usa cancelar_solicitud), ni el conductor rechazado, ni un tercero.
  perform pg_temp.falla($q$select public.cancelar_viaje('70000000-0000-0000-0000-0000000000c6')$q$, 'PT404');
  perform pg_temp.soy('a2');
  perform pg_temp.falla($q$select public.cancelar_viaje('70000000-0000-0000-0000-0000000000c6')$q$, 'PT404');
  perform pg_temp.soy('c3');
  perform pg_temp.falla($q$select public.cancelar_viaje('70000000-0000-0000-0000-0000000000c6')$q$, 'PT404');
  perform pg_temp.soy('a1');
  perform public.cancelar_viaje('70000000-0000-0000-0000-0000000000c6');
  perform public.cancelar_viaje('70000000-0000-0000-0000-0000000000c6');
  assert (select count(*) from public.viaje_actual()) = 0, 'el conductor ya no ve los datos';
  perform pg_temp.falla($q$select public.terminar_viaje('70000000-0000-0000-0000-0000000000c6')$q$, 'PT409');
  perform pg_temp.soy('c2');
  perform public.cancelar_solicitud('70000000-0000-0000-0000-0000000000c6');
  assert (select estado = 'cancelada' and cancelada_por = 'conductor' and cerrada_en is not null
          from public.solicitudes where id = '70000000-0000-0000-0000-0000000000c6'), 'canceló el conductor y no se reabre';
  assert (select count(*) from public.viaje_actual()) = 0, 'el cliente ya no ve los datos';
  perform public.pedir_viaje('70000000-0000-0000-0000-0000000000c7', 22.4, -79.96, 'Pedilandia');
  perform public.cancelar_solicitud('70000000-0000-0000-0000-0000000000c7');
end $$;

-- 12. Caducada al leer, antes de que la tarea la marque; y pedir otra cierra la vieja.
do $$
begin
  perform pg_temp.soy('c3');
  perform public.pedir_viaje('70000000-0000-0000-0000-0000000000c4', 22.4, -79.96, 'Pedilandia');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('70000000-0000-0000-0000-0000000000f7', '70000000-0000-0000-0000-0000000000c4', 100, 'CUP');
end $$;
reset role;
update public.solicitudes set caduca_en = now() where id = '70000000-0000-0000-0000-0000000000c4';
set local role authenticated;
do $$
begin
  perform pg_temp.soy('a1');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'una caducada no sale';
  perform pg_temp.falla($q$select public.enviar_oferta('70000000-0000-0000-0000-0000000000f8', '70000000-0000-0000-0000-0000000000c4', 90, 'CUP')$q$, 'PT404');
  perform pg_temp.soy('c3');
  assert (select estado from public.solicitudes) = 'abierta', 'la tarea aún no la ha marcado';
  assert (select count(*) from public.ofertas_recibidas('70000000-0000-0000-0000-0000000000c4')) = 0, 'sin ofertas al caducar';
  perform pg_temp.falla($q$select public.aceptar_oferta('70000000-0000-0000-0000-0000000000f7')$q$, 'PT409');
  perform public.pedir_viaje('70000000-0000-0000-0000-0000000000c5', 22.4, -79.96, 'Pedilandia');
  assert (select estado from public.solicitudes where id = '70000000-0000-0000-0000-0000000000c4') = 'caducada', 'al pedir otra se cierra';
end $$;

-- 13. La tarea programada: existe, y su función marca las caducadas y rechaza sus ofertas.
reset role;
do $$
begin
  assert (select count(*) from cron.job where jobname = 'caducar-solicitudes' and schedule = '*/5 * * * *' and active) = 1,
    'debería existir la tarea cada 5 min';
  assert (select estado from public.ofertas where id = '70000000-0000-0000-0000-0000000000f7') = 'rechazada', 'su oferta se cierra';
  update public.solicitudes set caduca_en = now() where id = '70000000-0000-0000-0000-0000000000c5';
  assert public.caducar_solicitudes('00000000-0000-0000-0000-0000000007c3') = 1, 'debería marcar una';
  assert (select estado = 'caducada' and cerrada_en = caduca_en from public.solicitudes where id = '70000000-0000-0000-0000-0000000000c5'), 'caducada';
end $$;

-- 14. Tope de pedidos por hora (c3 lleva 2).
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c3');
  for i in 10..17 loop
    perform public.pedir_viaje(('70000000-0000-0000-0000-0000000001' || i)::uuid, 22.4, -79.96, 'Pedilandia');
    perform public.cancelar_solicitud(('70000000-0000-0000-0000-0000000001' || i)::uuid);
  end loop;
  perform pg_temp.falla($q$select public.pedir_viaje('70000000-0000-0000-0000-0000000000c9', 22.4, -79.96, 'Pedilandia')$q$, 'PT409');
end $$;

-- 15. Realtime: las tablas no se publican y cada uno solo puede escuchar sus canales, sin poder enviar.
reset role;
do $$
begin
  assert not exists (select 1 from pg_publication_tables where schemaname = 'public' and tablename in ('solicitudes', 'ofertas')),
    'las tablas no deberían publicarse en Realtime';
  assert (select count(*) from pg_policies where schemaname = 'realtime' and tablename = 'messages' and cmd = 'SELECT') = 2
     and (select count(*) from pg_policies where schemaname = 'realtime' and tablename = 'messages' and cmd <> 'SELECT') = 0,
    'solo debería haber las políticas de escuchar';
end $$;

-- 16. El admin ve todo.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-0000-0000-0000000007ad", "role": "authenticated", "app_metadata": {"rol": "admin"}}', true) \g /dev/null
do $$
begin
  assert (select count(*) from public.solicitudes where id::text like '70000000-%') = 15, 'el admin ve todas las solicitudes';
  assert (select count(*) from public.ofertas where id::text like '70000000-%') = 9, 'el admin ve todas las ofertas';
end $$;

rollback;
\echo '✔ 07_pedidos_ofertas'
