-- Pruebas del repaso del cobro (S-F28): qué cuenta como uso, quién trabaja tras un rechazo, el teléfono en pausa, la hora de la posición y
-- lo que se lee de la licencia. Datos inventados. Cada parte empieza de cero.
\set ON_ERROR_STOP off
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000520' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0520-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;

-- a1 a a6 conductores que vencieron hace 10 días · c1 y c2 clientes · ad administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0520-' || s || '@prueba.test', case when s = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'c1', 'c2', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Repaso ' || s, case when s ~ '^a\d$' then 'conductor' else 'cliente' end::public.rol_usuario, 'Repasolandia',
       case when s ~ '^a\d$' then '+53 5 952 000' || right(s, 1) end, s ~ '^a\d$'
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'c1', 'c2', 'ad']) s;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select p.id, 'moto', 'Suzuki', 'P9520' || right(p.nombre, 2), 'Roja' from public.perfiles p where p.ciudad = 'Repasolandia' and p.rol = 'conductor';
insert into public.licencias (usuario_id, desde, conductor_desde, hasta)
select p.id, now() - interval '200 days', now() - interval '50 days', now() - interval '10 days' from public.perfiles p where p.ciudad = 'Repasolandia';
update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id in (select id from public.perfiles where ciudad = 'Repasolandia');
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('52000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
update public.funciones set valores = '{}' where clave = 'pago';
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30, dias_aviso = '{7,3,1}',
  pago_automatico = false, version_minima = null, comprobar_numero_sms = false where unica;

create function pg_temp.causa(quien text) returns text language sql as $$ select coalesce(causa, 'trabaja') from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.vence(quien text) returns interval language sql as $$ select hasta - now() from public.licencias where usuario_id = pg_temp.id(quien) $$;
create function pg_temp.deuda(quien text) returns uuid language sql as $$
  select id from public.pagos_esperados where usuario_id = pg_temp.id(quien) and estado = 'abierto' $$;
create function pg_temp.viaje(quien text, cliente text, dias integer, el_estado text, quien_cancela text default null, llego boolean default false, envio boolean default false)
returns uuid language sql as $$
  insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, es_domicilio, recogida_en, llegada_en, cerrada_en, conductor_id, cancelada_por)
  select gen_random_uuid(), pg_temp.id(cliente), 'SRID=4326;POINT(-79.95 22.4)', 'Repasolandia', el_estado::public.estado_solicitud, envio, x.en,
         case when llego then x.en end, case when el_estado <> 'asignada' then x.en end, pg_temp.id(quien), quien_cancela::public.parte_viaje
  from (select now() - make_interval(days => dias) as en) x
  returning id;
$$;
-- Llega el SMS de quien cobra, con el teléfono de ese conductor.
create function pg_temp.llega(n integer, quien text, cuanto numeric default 500) returns text language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', md5('sms52' || n)::uuid, 'numero', 'FALSO52' || lpad(n::text, 6, '0'),
    'importe', cuanto, 'moneda', 'CUP', 'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', '5952000' || right(quien, 1))));
  perform pg_temp.soy(quien);
  return r #>> '{0,estado}';
end $$;
create function pg_temp.rechaza_pago(n integer) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_rechazar_pago(g.id, g.cambiada_en, 'No es lo que debe') from public.pagos g where g.id = md5('sms52' || n)::uuid;
end $$;
create function pg_temp.rechaza_aviso(quien text) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_decidir_aviso(x.n, x.cambiada_en, 'rechazar', 'No aparece')
  from (select * from privado.esperas_pago where usuario_id = pg_temp.id(quien) order by n desc limit 1) x;
  perform pg_temp.soy(quien);
end $$;
grant execute on all functions in schema pg_temp to authenticated;
savepoint limpio;

-- 1. Un viaje o domicilio cancelado por el conductor cuenta como uso, y el que cancela el cliente después de que llegó. No son viajes hechos.
do $$
declare u jsonb;
begin
  update public.ajustes set minimo_nuevo = 3, minimo_mes = 3 where unica;
  update public.licencias set hasta = now() - interval '1 day' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
  perform pg_temp.viaje('a1', 'c1', 5, 'cancelada', 'conductor'), pg_temp.viaje('a1', 'c1', 6, 'cancelada', 'conductor', envio => true),
    pg_temp.viaje('a1', 'c2', 7, 'cancelada', 'cliente', llego => true);
  -- La llamada del día de ese viaje es para el viaje.
  insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia)
  values (gen_random_uuid(), pg_temp.id('c1'), pg_temp.id('a1'), 'llamada', now() - interval '5 days', ((now() - interval '5 days') at time zone 'America/Havana')::date);
  -- a2: dos que canceló el cliente antes de que llegara, y dos hechos.
  perform pg_temp.viaje('a2', 'c1', d, 'cancelada', 'cliente'), pg_temp.viaje('a2', 'c2', d, 'completada') from generate_series(5, 6) d;

  perform pg_temp.soy('a1');
  u := public.mi_uso();
  assert u ->> 'cuenta' = '3' and (select sum((d ->> 'viajes')::integer) = 3 and sum((d ->> 'llamadas')::integer) = 0 from jsonb_array_elements(u -> 'dias') d), u::text;
  assert not exists (select 1 from public.mi_dia()), 'no es un viaje hecho';
  assert (select (x.viajes, x.llamadas) = (0, 0) from public.uso_de(pg_temp.id('a1'), 'conductor', now() - interval '30 days', now()) x), 'control no lo enseña como viaje';
  perform pg_temp.soy('a2');
  assert public.mi_uso() ->> 'cuenta' = '2', public.mi_uso()::text;
  perform public.prorrogar_sin_minimo();
  assert pg_temp.vence('a1') = '-1 day' and pg_temp.vence('a2') = '29 days', concat(pg_temp.vence('a1'), ' · ', pg_temp.vence('a2'));
end $$;
rollback to limpio;

-- 2. Lo rechazado sigue rechazado mientras se deba, aunque entre tanto sea cliente. Su dinero vale siempre, y el mes siguiente empieza limpio.
do $$
declare deuda uuid;
begin
  perform pg_temp.soy('a1');
  perform public.avisar_pago();
  assert pg_temp.causa('a1') = 'trabaja', '«Ya pagué» deja trabajar';
  deuda := pg_temp.deuda('a1');
  perform pg_temp.rechaza_aviso('a1');
  assert pg_temp.causa('a1') = 'sin_pagar', pg_temp.causa('a1');
  update public.pagos_esperados set creado_en = now() - interval '10 days' where id = deuda;
  update public.perfiles set rol = 'cliente' where id = pg_temp.id('a1');
  perform public.preparar_pagos();
  update public.perfiles set rol = 'conductor' where id = pg_temp.id('a1');
  perform public.preparar_pagos();
  assert pg_temp.deuda('a1') = deuda, 'debe lo mismo';
  perform public.avisar_pago();
  assert pg_temp.causa('a1') = 'pago_en_revision', pg_temp.causa('a1');
  -- Llega tarde, pero llega.
  assert pg_temp.llega(1, 'a1') = 'por_confirmar' and pg_temp.causa('a1') = 'trabaja', pg_temp.causa('a1');
  perform pg_temp.soy('ad');
  perform public.control_confirmar_pago(g.id, g.usuario_id, g.cambiada_en) from public.pagos g where g.id = md5('sms521')::uuid;
  update public.licencias set hasta = now() - interval '10 days' where usuario_id = pg_temp.id('a1');
  perform pg_temp.soy('a1');
  assert pg_temp.causa('a1') = 'sin_pagar';
  perform public.avisar_pago();
  assert pg_temp.causa('a1') = 'trabaja', 'es otra deuda: ' || pg_temp.causa('a1');
end $$;
rollback to limpio;
-- Si se le alarga, esa deuda se olvida con su rechazo.
do $$
begin
  perform pg_temp.soy('a1');
  perform public.avisar_pago();
  perform pg_temp.rechaza_aviso('a1');
  update public.pagos_esperados set creado_en = now() - interval '10 days' where id = pg_temp.deuda('a1');
  update public.licencias set hasta = now() + interval '20 days' where usuario_id = pg_temp.id('a1');
  perform public.preparar_pagos();
  assert pg_temp.deuda('a1') is null, 'ya no la debe';
  update public.licencias set hasta = now() - interval '10 days' where usuario_id = pg_temp.id('a1');
  perform public.avisar_pago();
  assert pg_temp.causa('a1') = 'trabaja', pg_temp.causa('a1');
end $$;
rollback to limpio;

-- 3. Con un rechazo en esa deuda, un pago deja trabajar si llega a lo que debe. El primero, siempre, mientras nadie lo rechace.
do $$
begin
  assert pg_temp.llega(1, 'a3', 1) = 'por_revisar' and pg_temp.causa('a3') = 'trabaja', 'el primero: ' || pg_temp.causa('a3');
  perform pg_temp.rechaza_pago(1);
  assert pg_temp.causa('a3') = 'sin_pagar', pg_temp.causa('a3');
  assert pg_temp.llega(2, 'a3', 1) = 'por_revisar' and pg_temp.causa('a3') = 'pago_en_revision', pg_temp.causa('a3');
  perform pg_temp.llega(3, 'a3');
  assert pg_temp.causa('a3') = 'trabaja', 'el importe justo: ' || pg_temp.causa('a3');
end $$;
rollback to limpio;
-- Igual si había abierto la pantalla de pago.
do $$
begin
  perform pg_temp.soy('a4');
  perform public.mi_pago(false, md5('a')::uuid);
  assert pg_temp.llega(1, 'a4', 1) = 'por_revisar' and pg_temp.causa('a4') = 'trabaja', pg_temp.causa('a4');
  perform pg_temp.rechaza_pago(1);
  perform pg_temp.soy('a4');
  perform public.mi_pago(false, md5('b')::uuid);
  assert pg_temp.llega(2, 'a4', 1) = 'por_revisar' and pg_temp.causa('a4') = 'pago_en_revision', pg_temp.causa('a4');
end $$;
rollback to limpio;
-- En dos partes, de más, o tarde tras rechazar su aviso: vale.
do $$
begin
  perform pg_temp.llega(1, 'a5', 1), pg_temp.rechaza_pago(1);
  perform pg_temp.llega(2, 'a5', 250);
  assert pg_temp.causa('a5') = 'pago_en_revision', pg_temp.causa('a5');
  perform pg_temp.llega(3, 'a5', 250);
  assert pg_temp.causa('a5') = 'trabaja', 'las dos partes: ' || pg_temp.causa('a5');
  perform pg_temp.soy('a6');
  perform public.avisar_pago();
  perform pg_temp.rechaza_aviso('a6');
  assert pg_temp.causa('a6') = 'sin_pagar' and pg_temp.llega(4, 'a6', 510) = 'por_revisar' and pg_temp.causa('a6') = 'trabaja', pg_temp.causa('a6');
end $$;
rollback to limpio;

-- 4. En pausa, quien lo guardó no ve su teléfono; en un viaje o domicilio sin acabar, sí. Al pagar vuelve solo.
do $$
declare hecho uuid; en_marcha uuid; sin_dar uuid; caso text;
begin
  insert into public.conductores_guardados (cliente_id, conductor_id) values (pg_temp.id('c1'), pg_temp.id('a1'));
  hecho := pg_temp.viaje('a1', 'c1', 3, 'completada');
  en_marcha := pg_temp.viaje('a1', 'c1', 1, 'asignada');
  -- Lleva dinero que aún no consta que diera.
  sin_dar := pg_temp.viaje('a1', 'c1', 2, 'completada');
  insert into public.domicilios (solicitud_id, tipo, icono, tamano, cobro, paga) values (sin_dar, 'Paquete', 'caja', 'Una caja', 1500, 'manda');
  perform pg_temp.soy('c1');
  foreach caso in array array['sin_pagar', 'bloqueado'] loop
    if caso = 'bloqueado' then
      update public.licencias set hasta = now() + interval '30 days', estado = 'desactivada', causa = 'bloqueado', motivo_desactivacion = 'Quejas' where usuario_id = pg_temp.id('a1');
    end if;
    assert pg_temp.causa('a1') = caso, pg_temp.causa('a1');
    assert (select m.telefono is null and m.nombre = 'Repaso a1' from public.mis_conductores() m), caso || ': guardado';
    assert (select v.telefono is null and v.marca = 'Suzuki' from public.viaje_contacto(hecho) v), caso || ': viaje de antes';
    assert (select v.telefono is not null from public.viaje_contacto(en_marcha) v), caso || ': viaje sin acabar';
    assert (select v.telefono is not null from public.viaje_contacto(sin_dar) v), caso || ': dinero sin dar';
  end loop;
  update public.licencias set estado = 'activa', causa = null, motivo_desactivacion = null where usuario_id = pg_temp.id('a1');
  assert (select m.telefono is not null from public.mis_conductores() m) and (select v.telefono is not null from public.viaje_contacto(hecho) v), 'vuelve solo';
end $$;
rollback to limpio;

-- 5. La hora de la posición la pone el servidor. Lo que escribe la app guarda el sitio, sin cambiar la hora.
update public.perfiles set ubicacion_en = now() - interval '40 minutes', ubicacion = 'SRID=4326;POINT(-79.95 22.4)' where id = pg_temp.id('a1');
select pg_temp.soy('a1') \g /dev/null
set local role authenticated;
do $$
begin
  update public.perfiles set ubicacion = 'SRID=4326;POINT(-79.96 22.41)', ubicacion_en = now() + interval '1 day', ciudad = 'Otralandia' where id = auth.uid();
  assert (select ciudad = 'Otralandia' and ubicacion_en = now() - interval '40 minutes' from public.perfiles where id = auth.uid()), 'reloj adelantado';
  update public.perfiles set ubicacion_en = now() where id = auth.uid();
  assert (select ubicacion_en = now() - interval '40 minutes' from public.perfiles where id = auth.uid()), 'la de antes no pasa por nueva';
  perform public.enviar_posicion(22.4, -79.95);
  update public.perfiles set ubicacion = 'SRID=4326;POINT(-79.96 22.41)', ubicacion_en = now() - interval '2 hours' where id = auth.uid();
  assert (select ubicacion_en = now() from public.perfiles where id = auth.uid()), 'reloj atrasado';
end $$;
rollback to limpio;

-- 6. La licencia no lleva notas internas, y cada uno sigue leyendo la suya.
select pg_temp.soy('a1') \g /dev/null
set local role authenticated;
do $$
begin
  assert (select not to_jsonb(l) ? 'notas' from public.licencias l), 'sin notas';
end $$;

rollback;
\echo '✔ 52_repaso_cobro'
