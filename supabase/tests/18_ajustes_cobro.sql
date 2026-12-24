-- Pruebas de los ajustes y del inicio del cobro (G1). «Hoy» no se mueve: para simular que pasa el tiempo se mueven las fechas.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

-- c1 cliente · a1 conductor de antes · a2 entra con el cobro en marcha · ad administrador
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000e' || s)::uuid, 'ajustes-' || s || '@prueba.test'
from unnest(array['c1', 'a1', 'a2', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en) values
  ('00000000-0000-0000-0000-000000000ec1', 'Clara', 'cliente', 'Ajustelandia', null, false, null, null),
  ('00000000-0000-0000-0000-000000000ea1', 'Ana', 'conductor', 'Ajustelandia', '+53 5 918 0001', true, 'SRID=4326;POINT(-79.95 22.4)', now()),
  ('00000000-0000-0000-0000-000000000ea2', 'Abel', 'cliente', 'Ajustelandia', null, false, null, null),
  ('00000000-0000-0000-0000-000000000ead', 'Admin', 'cliente', null, null, false, null, null);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values
  ('00000000-0000-0000-0000-000000000ea1', 'moto', 'Suzuki', 'P918001', 'Roja');

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-000000000e' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'ajustes-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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
-- Cambia los ajustes como administrador y vuelve a quien estaba.
create function pg_temp.ajustar(cambios jsonb) returns jsonb language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_cambiar_ajustes(cambios);
  perform set_config('request.jwt.claims', antes, true);
  return r;
end $$;
create function pg_temp.lic(quien text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app('ajustes-telefono-' || quien) -> 'licencia';
end $$;
-- Como la base: que el cobro empezara hace tanto, y a1 entrara antes.
create function pg_temp.empezo(hace interval) returns void language plpgsql security definer as $$
begin
  update public.ajustes set cobro_desde = now() - hace where unica;
end $$;
create function pg_temp.fechas(quien text, entro interval, le_queda interval) returns void language plpgsql security definer as $$
begin
  update public.licencias set desde = now() - entro, conductor_desde = now() - entro, hasta = now() + le_queda
  where usuario_id = pg_temp.id(quien);
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
-- Aquí todos llegan al mínimo; contar el uso se prueba en 20.
update public.ajustes set minimo_nuevo = 0, minimo_mes = 0 where unica;

set local role authenticated;

-- 1. Gratis: nadie caduca, sin cuenta atrás, y no se dice nada de más.
do $$
declare siempre jsonb := '{"estado": "activa", "tipo": "prueba", "dias_restantes": 30, "este_telefono": true}';
begin
  assert pg_temp.lic('c1') = siempre and pg_temp.lic('a1') = siempre, pg_temp.lic('a1')::text;
  perform pg_temp.fechas('a1', '60 days', '-30 days');
  assert pg_temp.lic('a1') = siempre, 'una prueba acabada no caduca mientras sea gratis';
  update public.perfiles set disponible = true where id = auth.uid();
end $$;

-- 2. Solo el administrador; nadie se cambia lo suyo.
do $$
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.control_ajustes()', '42501');
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"dias_prueba": 365}')$q$, '42501');
  perform pg_temp.falla('update public.ajustes set dias_prueba = 365 where unica', '42501');
  perform pg_temp.falla('insert into public.ajustes_cambios (clave) values (''x'')', '42501');
  assert (select count(*) from public.ajustes) = 0 and (select count(*) from public.ajustes_cambios) = 0, 'ni los lee';
  update public.licencias set hasta = now() + interval '9 years', conductor_desde = null, sin_prueba = false, estado = 'activa'
  where usuario_id = auth.uid();
  assert not found, 'su licencia no la toca';
  perform pg_temp.falla($q$update public.perfiles set rol = 'cliente' where id = auth.uid()$q$, '42501');
  perform pg_temp.falla($q$select * from public.situacion_licencia(auth.uid())$q$, '42501');
  perform pg_temp.falla($q$select public.entrar_como_conductor(auth.uid())$q$, '42501');
  set local role anon;
  perform pg_temp.falla('select public.control_ajustes()', '42501');
  set local role authenticated;
end $$;

-- 3. Cambiar: solo lo que se dice, con quién y cuándo; lo que no vale no cambia nada.
do $$
declare r jsonb;
begin
  r := pg_temp.ajustar('{"dias_prueba": 20, "dias_aviso": [5, 2], "dias_margen": 5}');
  assert r ->> 'dias_prueba' = '20' and r -> 'dias_aviso' = '[5, 2]' and r -> 'cobro_desde' = 'null', r::text;
  assert jsonb_array_length(r -> 'cambios') = 2, 'dias_margen no cambió: ' || r;
  assert r #>> '{cambios,0,correo}' = 'ajustes-ad@prueba.test' and r #> '{cambios,0}' ? 'en', r::text;
  perform pg_temp.falla($q$select pg_temp.ajustar('{"inventado": 1}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"unica": false}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajustar('[]')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajustar(null)$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"dias_prueba": 0}')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"dias_aviso": []}')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"dias_prueba": null}')$q$, '23502');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"cobro_desde": "2020-01-01"}')$q$, '22023');
  perform pg_temp.ajustar('{"dias_prueba": 30, "dias_aviso": [7, 3, 1]}');
  -- Un día es la medianoche de Cuba.
  r := pg_temp.ajustar('{"cobro_desde": "2099-06-23"}');
  assert (r ->> 'cobro_desde')::timestamptz = '2099-06-23 00:00 America/Havana', r::text;
end $$;

-- 4. Antes de empezar: callado hasta 15 días antes; entonces, desde cuándo se cobra y hasta cuándo tiene.
do $$
declare l jsonb;
begin
  assert not pg_temp.lic('a1') ? 'cobro_desde', 'falta mucho';
  perform pg_temp.empezo('-16 days');
  assert pg_temp.lic('a1') ->> 'dias_restantes' = '30' and not pg_temp.lic('a1') ? 'pagar_antes', 'aún no';
  perform pg_temp.empezo('-14 days');
  l := pg_temp.lic('a1');
  assert (l ->> 'cobro_desde')::timestamptz = now() + interval '14 days'
    and (l ->> 'pagar_antes')::timestamptz = now() + interval '44 days' and l ->> 'estado' = 'activa', l::text;
  assert not pg_temp.lic('c1') ?| array['cobro_desde', 'pagar_antes', 'causa'], 'al cliente no se le dice nada';
end $$;

-- 5. Empezar ahora: el que estaba tiene 30 días aunque su prueba vieja acabara; tocarlo dos veces no regala otro mes.
do $$
declare r jsonb; desde text;
begin
  desde := pg_temp.ajustar('{"cobro_desde": "ahora"}') ->> 'cobro_desde';
  assert desde::timestamptz = now(), desde;
  -- Ya se le había dicho 14 + 30 días: adelantar el cobro no se los quita.
  assert pg_temp.lic('a1') = '{"estado": "activa", "tipo": "prueba", "dias_restantes": 44, "este_telefono": true}', pg_temp.lic('a1')::text;
  perform pg_temp.fechas('a1', '60 days', '-30 days');
  assert pg_temp.lic('a1') ->> 'dias_restantes' = '30', 'sin aviso previo, 30 desde hoy';
  perform pg_temp.empezo('10 days');
  r := pg_temp.ajustar('{"cobro_desde": "ahora"}');
  assert (r ->> 'cobro_desde')::timestamptz = now() - interval '10 days', r::text;
  perform pg_temp.falla($q$select pg_temp.ajustar(jsonb_build_object('cobro_desde', now() - interval '1 day'))$q$, '22023');
end $$;

-- 6. Los últimos días, el margen y la pausa. Se queda lo que dice la tabla «Reglas».
do $$
declare l jsonb;
begin
  perform pg_temp.empezo('24 days');
  l := pg_temp.lic('a1');
  assert l ->> 'dias_restantes' = '6' and (l ->> 'pagar_antes')::timestamptz = now() + interval '6 days', l::text;
  -- En el margen sigue trabajando, y pagar_antes es cuando para.
  perform pg_temp.empezo('32 days');
  l := pg_temp.lic('a1');
  assert l ->> 'estado' = 'activa' and l ->> 'dias_restantes' = '0'
    and (l ->> 'pagar_antes')::timestamptz = now() + interval '3 days', l::text;
  perform pg_temp.soy('c1');
  assert (select count(*) from public.transportes_en_mapa('SRID=4326;POINT(-79.95 22.4)', 'Ajustelandia')) = 1, 'sale en el mapa';
  perform pg_temp.empezo('36 days');
  l := pg_temp.lic('a1');
  assert l = '{"estado": "caducada", "tipo": "prueba", "dias_restantes": 0, "este_telefono": true, "causa": "sin_pagar"}', l::text;
  assert public.abrir_app('ajustes-telefono-a1') #> '{solicitudes,filas}' = '[]', 'no ve solicitudes';
  perform pg_temp.soy('c1');
  assert (select count(*) from public.transportes_en_mapa('SRID=4326;POINT(-79.95 22.4)', 'Ajustelandia')) = 0, 'ni sale en el mapa';
  assert pg_temp.lic('c1') = '{"estado": "activa", "tipo": "prueba", "dias_restantes": 30, "este_telefono": true}', 'el cliente sigue igual';
end $$;

-- 7. Quien se hace conductor con el cobro en marcha: 30 días desde ese día, una sola vez.
do $$
declare l jsonb;
begin
  assert pg_temp.lic('a2') ->> 'dias_restantes' = '30';
  perform public.completar_registro('conductor', '+53 5 918 0002', true, 'MZ', 'P918002', 'Gris', 'moto', 1);
  assert pg_temp.lic('a2') ->> 'dias_restantes' = '30', 'su prueba';
  perform pg_temp.fechas('a2', '10 days', '20 days');
  perform public.completar_registro('cliente');
  perform public.completar_registro('conductor', '+53 5 918 0002', true, 'MZ', 'P918002', 'Gris', 'moto', 1);
  assert (select hasta from public.licencias where usuario_id = pg_temp.id('a2')) = now() + interval '20 days', 'no se repite';
end $$;

-- 8. Un cambio nunca acorta lo ya dado. a1: el cobro empezó hace 10 días, tiene hasta dentro de 20. a2: 20 días.
do $$
declare antes_1 timestamptz; antes_2 timestamptz;
begin
  perform pg_temp.empezo('10 days');
  perform pg_temp.fechas('a2', '5 days', '20 days');
  perform pg_temp.ajustar('{"dias_prueba": 3, "dias_margen": 1}');
  assert pg_temp.lic('a1') ->> 'dias_restantes' = '24' and pg_temp.lic('a2') ->> 'dias_restantes' = '24', 'guarda hasta su último día, que ahora es el del margen';
  -- Volver a gratis y empezar otra vez tampoco.
  perform pg_temp.ajustar('{"cobro_desde": null}');
  assert pg_temp.lic('a1') ->> 'dias_restantes' = '30' and not pg_temp.lic('a1') ? 'pagar_antes', 'gratis otra vez';
  perform pg_temp.ajustar('{"cobro_desde": "ahora"}');
  assert pg_temp.lic('a1') ->> 'dias_restantes' = '24' and pg_temp.lic('a2') ->> 'dias_restantes' = '24', pg_temp.lic('a1')::text;
  -- Alargar sí vale desde ya.
  perform pg_temp.ajustar('{"dias_margen": 5}');
end $$;

-- 9. Bloquear: la causa la pone el servidor, y reactivar la quita. El motivo llega al usuario.
do $$
declare l jsonb;
begin
  perform pg_temp.soy('ad');
  update public.licencias set estado = 'desactivada', motivo_desactivacion = 'Quejas' where usuario_id = pg_temp.id('c1');
  update public.licencias set estado = 'desactivada', causa = 'sin_uso' where usuario_id = pg_temp.id('a1');
  l := pg_temp.lic('c1');
  assert l ->> 'causa' = 'bloqueado' and l ->> 'motivo' = 'Quejas' and l ->> 'estado' = 'desactivada', l::text;
  assert pg_temp.lic('a1') ->> 'causa' = 'sin_uso' and not pg_temp.lic('a1') ? 'pagar_antes', pg_temp.lic('a1')::text;
  perform pg_temp.soy('ad');
  update public.licencias set estado = 'activa' where usuario_id in (pg_temp.id('c1'), pg_temp.id('a1'));
  assert (select count(*) from public.licencias where causa is not null) = 0, 'al reactivar se quita';
  assert not pg_temp.lic('c1') ? 'causa' and not pg_temp.lic('c1') ? 'motivo', pg_temp.lic('c1')::text;
end $$;

-- 10. El teléfono: el cliente cambia solo; el conductor, no.
do $$
begin
  perform pg_temp.soy('c1');
  assert (public.abrir_app('ajustes-telefono-otro') #>> '{licencia,este_telefono}')::boolean, 'cliente con teléfono nuevo';
  perform pg_temp.soy('a1');
  assert not (public.abrir_app('ajustes-telefono-otro') #>> '{licencia,este_telefono}')::boolean, 'conductor en otro teléfono';
end $$;

reset role;
rollback;
\echo '✔ 18_ajustes_cobro'
