-- Pruebas de las tarifas, lo que debe cada conductor y los datos de cobro (P1). «Hoy» no se mueve: se mueven las fechas.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000270' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0270-' || quien || '@prueba.test')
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
-- a1 vence en 3 días · a2 en 20 · a3 en pausa sin pagar · c1 cliente · ad administrador
insert into auth.users (id, email)
select pg_temp.id(s), 'prueba-0270-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'a3', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Tarifalandia', '+53 5 927 0001', true),
  (pg_temp.id('a2'), 'Abel', 'conductor', 'Tarifalandia', '+53 5 927 0002', true),
  (pg_temp.id('a3'), 'Aldo', 'conductor', 'Tarifalandia Sur', '+53 5 927 0003', true),
  (pg_temp.id('c1'), 'Clara', 'cliente', 'Tarifalandia', null, false),
  (pg_temp.id('ad'), 'Admin', 'cliente', 'Tarifalandia', null, false);
insert into public.licencias (usuario_id, desde, hasta) select id, now(), now() + interval '30 days' from public.perfiles where ciudad like 'Tarifalandia%';
-- Aquí todos llegan al mínimo; contar el uso se prueba en 20.
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0 where unica;
update public.tarifas set general = false where general;
update privado.datos_cobro set tarjeta = null, titular = null, telefono = null, whatsapp = null;
update public.licencias l set desde = now() - interval '50 days', conductor_desde = now() - interval '50 days', hasta = now() + v.queda
from (values ('a1', interval '3 days'), ('a2', interval '20 days'), ('a3', interval '-10 days')) v(s, queda) where l.usuario_id = pg_temp.id(v.s);

create function pg_temp.debe(quien text) returns text language sql security definer as $$
  select nombre || ' ' || trim_scale(importe) from public.pagos_esperados where usuario_id = pg_temp.id(quien) and estado = 'abierto';
$$;
create function pg_temp.tiene(quien text) returns text language sql security definer as $$
  select nombre from public.tarifa_de(pg_temp.id(quien));
$$;
create function pg_temp.preparar() returns void language sql security definer as $$ select public.preparar_pagos() $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Nadie más que un administrador; las tablas y las piezas de dentro, ni él.
do $$
declare orden text;
begin
  foreach orden in array array['public.control_tarifas()', 'public.control_guardar_tarifa(gen_random_uuid(), ''{}'')',
    'public.control_vista_previa_tarifa(null, array[auth.uid()])', 'public.control_asignar_tarifa(gen_random_uuid(), null, 1, array[auth.uid()])',
    'public.control_deshacer_asignacion(gen_random_uuid())', 'public.control_asignaciones()', 'public.control_datos_cobro()',
    'public.control_datos_cobro(''{"tarjeta": null}'')'] loop
    perform pg_temp.soy('a1');
    perform pg_temp.falla('select ' || orden, '42501');
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  perform pg_temp.soy('ad');
  foreach orden in array array['* from public.tarifas', '* from public.pagos_esperados', '* from public.asignaciones_tarifa',
    '* from public.asignaciones_tarifa_usuarios', '* from privado.datos_cobro', 'public.esperar_pago(auth.uid())', 'public.le_toca_pagar(auth.uid())',
    'public.preparar_pagos()', '* from public.tarifa_de(auth.uid())', 'public.falta_dato_cobro()', 'public.turno_de_cobro()', 'public.reponer_margen()',
    '* from public.personas_a_asignar(null, array[auth.uid()], null)', 'public.resumen_asignacion(auth.uid())'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
end $$;

-- 2. Datos de cobro: se limpian, se dice lo que falta y en el historial no queda ningún número entero.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  assert public.control_resumen() -> 'falta' = '["tarifa", "tarjeta", "telefono"]', public.control_resumen()::text;
  r := public.control_datos_cobro('{"tarjeta": "0000 1111-2222 3333", "titular": " Titular Inventado ", "telefono": "+53 5000 0000", "whatsapp": "50000001"}');
  assert r = '{"tarjeta": "0000111122223333", "titular": "Titular Inventado", "telefono": "50000000", "whatsapp": "5350000001"}', r::text;
  assert public.control_datos_cobro() = r and public.control_datos_cobro('{"titular": "Titular Inventado"}') = r;
  perform pg_temp.falla($q$select public.control_datos_cobro('{"tarjeta": "1234"}')$q$, '23514');
  perform pg_temp.falla($q$select public.control_datos_cobro('{"saldo": 5}')$q$, '22023');
  r := public.control_ajustes() -> 'cambios';
  assert (select count(*) from jsonb_array_elements(r) c where c ->> 'clave' like 'cobro\_%' and c ->> 'correo' like 'prueba-0270%') = 4, r::text;
  assert r::text like '%•••• 3333%' and r::text !~ '00001111|50000000|50000001', r::text;
  assert public.control_resumen() -> 'falta' = '["tarifa"]';
end $$;

-- 3. Crear y cambiar tarifas.
do $$
declare
  t1 constant text := '27000000-0000-0000-0000-000000000001';
  t2 constant text := '27000000-0000-0000-0000-000000000002';
  r jsonb;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.preparar();
  assert pg_temp.debe('a1') is null, 'sin tarifa no se apunta nada';
  r := public.control_guardar_tarifa(t1::uuid, '{"nombre": " Normal ", "importe": 500, "cada_dias": 30, "general": true}');
  assert (select count(*) from jsonb_array_elements(r) t where t ->> 'id' = t1 and t ->> 'nombre' = 'Normal' and t ->> 'moneda' = 'CUP'
          and (t ->> 'general')::boolean and t ->> 'para' = 'conductor' and t ->> 'mensaje' = 'Tu plan es «Normal»: 500 CUP cada 30 días.'
          and (t ->> 'personas')::int >= 3) = 1, r::text;
  assert not public.control_resumen() ? 'falta';
  assert public.control_guardar_tarifa(t1::uuid, '{"nombre": "Normal", "importe": 500.00, "cada_dias": 30, "general": true}') = r, 'repetir';
  assert (select count(*) from jsonb_array_elements(public.control_ajustes() -> 'cambios') c where c ->> 'clave' = 'tarifa') = 1, 'un solo cambio';
  perform public.control_guardar_tarifa(t2::uuid, '{"nombre": "Barata", "importe": 7.50, "cada_dias": 1}');
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L)', t1, '{"general": false}'), 'PT409');
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L)', t1, '{"archivada": true}'), '23514');
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L)', t2, '{"para": "cliente"}'), '22023');
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L)', t2, '{"moneda": "USD"}'), '23514');
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L)', t2, '{"importe": 0}'), '23514');
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L)', t2, '{"id": "x"}'), '22023');
  perform pg_temp.falla($q$select public.control_guardar_tarifa(gen_random_uuid(), '{"importe": 5}')$q$, '23502');
end $$;

-- 4. Debe quien ya le toca, con la tarifa de ese momento: cambiarla después no lo cambia.
do $$
declare t1 constant uuid := '27000000-0000-0000-0000-000000000001';
begin
  perform pg_temp.soy('ad');
  -- Sin esperar a la tarea programada: se apunta antes de cambiar.
  perform public.control_guardar_tarifa(t1, '{"importe": 600}');
  assert pg_temp.debe('a1') = 'Normal 500' and pg_temp.debe('a3') = 'Normal 500' and pg_temp.debe('a2') is null, pg_temp.debe('a1');
  assert pg_temp.tiene('a1') = 'Normal' and pg_temp.tiene('a2') = 'Normal';
end $$;

-- 5. Poner una tarifa a varios: vista previa, una sola vez, y deshacer.
do $$
declare
  t2 constant uuid := '27000000-0000-0000-0000-000000000002';
  orden constant uuid := '27000000-0000-0000-0000-0000000000f1';
  todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2'), pg_temp.id('a3'), pg_temp.id('c1'), pg_temp.id('a1')];
  v jsonb; r jsonb;
begin
  perform pg_temp.soy('ad');
  v := public.control_vista_previa_tarifa(t2, todos);
  assert (v ->> 'personas')::int = 3 and (v ->> 'no_conductores')::int = 1 and (v ->> 'deben_la_anterior')::int = 2, v::text;
  assert v ->> 'mensaje' = 'Tu plan es «Barata»: 7.5 CUP cada día.', v::text;
  -- a2, dentro de 20 días; a1, después de los 30 que ya debe.
  assert (v ->> 'desde')::timestamptz = date_trunc('second', now() + interval '20 days')
    and (v ->> 'hasta')::timestamptz = date_trunc('second', now() + interval '33 days'), v::text;
  assert pg_temp.tiene('a2') = 'Normal', 'la vista previa no cambia nada';
  assert (public.control_vista_previa_tarifa(t2, null, '{"ciudad": "tarifalandia s"}') ->> 'personas')::int = 1;
  perform pg_temp.falla(format('select public.control_vista_previa_tarifa(%L)', t2), '22023');
  perform pg_temp.falla(format('select public.control_vista_previa_tarifa(%L, null, %L)', t2, '{"rol": "cliente"}'), '22023');
  perform pg_temp.falla('select public.control_vista_previa_tarifa(gen_random_uuid(), array[auth.uid()])', 'PT404');

  perform pg_temp.falla(format('select public.control_asignar_tarifa(%L, %L, 2, %L)', orden, t2, todos), 'PT409');
  r := public.control_asignar_tarifa(orden, t2, 3, todos);
  assert (r ->> 'personas')::int = 3 and r ->> 'tarifa' = 'Barata' and r ->> 'correo' = 'prueba-0270-ad@prueba.test', r::text;
  assert public.control_asignar_tarifa(orden, t2, 3, todos) = r, 'repetir la orden no hace nada';
  assert pg_temp.tiene('a2') = 'Barata' and pg_temp.debe('a1') = 'Normal 500', 'lo que ya debe no cambia';
  assert (public.control_vista_previa_tarifa(t2, todos) ->> 'ya_la_tienen')::int = 3;
  r := public.control_ficha(pg_temp.id('a2'));
  assert r #>> '{licencia,tarifa}' = 'Barata' and r #> '{cambios,0,cambios}' = '{"tarifa": [null, "Barata"]}', r::text;
  assert jsonb_array_length(public.control_conductores(jsonb_build_object('tarifa', t2)) -> 'filas') = 3;
  assert jsonb_array_length(public.control_conductores('{"tarifa": "general", "ciudad": "tarifalandia"}') -> 'filas') = 0;
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L)', t2, '{"archivada": true}'), 'PT409');

  -- A a3 le cambian después: eso manda.
  perform public.control_asignar_tarifa(gen_random_uuid(), null, 1, null, '{"ciudad": "tarifalandia s"}');
  assert pg_temp.tiene('a3') = 'Normal';
  r := public.control_deshacer_asignacion(orden);
  assert (r ->> 'devueltas')::int = 2 and public.control_deshacer_asignacion(orden) = r, r::text;
  assert pg_temp.tiene('a1') = 'Normal' and pg_temp.tiene('a2') = 'Normal' and pg_temp.debe('a1') = 'Normal 500', pg_temp.debe('a1');
  assert jsonb_array_length(public.control_asignaciones()) >= 2;
  perform pg_temp.falla('select public.control_deshacer_asignacion(gen_random_uuid())', 'PT404');
  perform public.control_guardar_tarifa(t2, '{"archivada": true}');
  perform pg_temp.falla(format('select public.control_vista_previa_tarifa(%L, %L)', t2, todos), 'PT404');
end $$;

-- 6. Lo que ya no se debe se olvida a los 7 días; lo que se debe, no. Y otra tarifa general para todos.
reset role;
update public.pagos_esperados set creado_en = now() - interval '8 days' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a3'));
update public.licencias set hasta = now() + interval '25 days' where usuario_id = pg_temp.id('a1');
set local role authenticated;
do $$
begin
  perform pg_temp.preparar();
  assert pg_temp.debe('a1') is null and pg_temp.debe('a3') = 'Normal 500', pg_temp.debe('a3');
  perform pg_temp.soy('ad');
  perform public.control_guardar_tarifa('27000000-0000-0000-0000-000000000003', '{"nombre": "Nueva", "importe": 800, "cada_dias": 30, "general": true}');
  assert pg_temp.tiene('a1') = 'Nueva' and pg_temp.debe('a3') = 'Normal 500';
end $$;

-- 7. Sin llegar al mínimo no debe nada; y si es gratis para todos, tampoco.
reset role;
update public.licencias set hasta = now() + interval '2 days' where usuario_id = pg_temp.id('a2');
update public.ajustes set minimo_nuevo = 5, minimo_mes = 5 where unica;
do $$ begin
  perform public.preparar_pagos();
  assert pg_temp.debe('a2') is null, 'primero gana, luego paga';
  update public.ajustes set minimo_nuevo = 0, minimo_mes = 0, cobro_desde = null where unica;
  perform public.preparar_pagos();
  assert pg_temp.debe('a2') is null and not public.le_toca_pagar(pg_temp.id('a2')), 'gratis';
  update public.ajustes set cobro_desde = now() - interval '60 days' where unica;
  perform public.preparar_pagos();
  assert pg_temp.debe('a2') = 'Nueva 800';
  assert (select count(*) from cron.job where jobname = 'preparar-pagos') = 1;
end $$;

-- 8. Deshacer también quita lo que nació con la tarifa equivocada.
insert into public.tarifas (id, nombre, importe, cada_dias) values ('27000000-0000-0000-0000-000000000004', 'Equivocada', 9, 30);
do $$
declare orden constant uuid := '27000000-0000-0000-0000-0000000000f2';
begin
  delete from public.pagos_esperados where usuario_id = pg_temp.id('a2');
  update public.licencias set hasta = now() + interval '20 days' where usuario_id = pg_temp.id('a2');
  perform pg_temp.soy('ad');
  perform public.control_asignar_tarifa(orden, '27000000-0000-0000-0000-000000000004', 1, array[pg_temp.id('a2')]);
  update public.asignaciones_tarifa set creada_en = now() - interval '1 day' where id = orden;
  update public.licencias set hasta = now() + interval '2 days' where usuario_id = pg_temp.id('a2');
  perform public.preparar_pagos();
  assert pg_temp.debe('a2') = 'Equivocada 9';
  perform public.control_deshacer_asignacion(orden);
  assert pg_temp.debe('a2') = 'Nueva 800', pg_temp.debe('a2');
end $$;

rollback;
\echo '✔ 27_tarifas'
