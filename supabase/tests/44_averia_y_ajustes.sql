-- Pruebas de dos administradores que guardan lo mismo (S-F24): ajustes, tarifas y el WhatsApp de cobro. Teléfonos inventados. simultaneas.sh la
-- pasa también en Actions, con lo de a la vez y con lo que tarda deshacer días por avería (S-F25); que deshaga bien lo miran la 31 y la 40.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000440' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0440-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle),
    format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, el_detalle, orden);
end $$;

-- ad y ae administradores · c1 cliente
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0440-' || s || '@prueba.test', case when s <> 'c1' then '{"rol": "admin"}' else '{}' end::jsonb from unnest(array['ad', 'ae', 'c1']) s;
update public.ajustes set cobro_desde = null, dias_prueba = 30, dias_margen = 5, minimo_mes = 5, version_minima = null, version_plazo = null;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('44000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true),
  ('44000000-0000-0000-0000-000000000002', 'Barata', 100, 30, false), ('44000000-0000-0000-0000-000000000003', 'Cara', 900, 30, false);
\ir _tarjeta.sql
delete from privado.contactos_ayuda;
create function pg_temp.t(n integer) returns uuid language sql as $$ select ('44000000-0000-0000-0000-00000000000' || n)::uuid $$;
-- Cómo se ve una tarifa en la lista.
create function pg_temp.ve(n integer) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.control_tarifas()) x where x ->> 'id' = pg_temp.t(n)::text $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set local role authenticated;

-- 1. Nadie más que un administrador, y las piezas de dentro, ni él.
do $$
declare orden text;
begin
  foreach orden in array array['public.control_cambiar_ajustes(''{}'', ''{}'')', 'public.control_guardar_tarifa(gen_random_uuid(), ''{}'', now(), null)',
    'public.control_datos_cobro(''{}'', '''')'] loop
    perform pg_temp.soy('c1');
    perform pg_temp.falla('select ' || orden, '42501');
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  perform pg_temp.soy('ad');
  perform pg_temp.falla('select privado.marcas_ajustes()', '42501');
  perform pg_temp.falla('select * from privado.repasar_plazos(auth.uid(), 1)', '42501');
end $$;

-- 2. Ajustes: choca solo el que se toca. Repetir la orden tras un corte sale bien, y sin marcas todo va como antes.
do $$
declare vio jsonb; r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_ajustes();
  vio := r -> 'marcas';
  assert (select array_agg(k order by k) from jsonb_object_keys(vio) k) = (select array_agg(k order by k) from jsonb_object_keys(r - 'cambios' - 'marcas') k), vio::text;

  perform pg_temp.soy('ae');
  r := public.control_cambiar_ajustes('{"dias_prueba": 40}', vio);
  assert r -> 'dias_prueba' = '40' and r #> '{marcas,dias_prueba}' <> vio -> 'dias_prueba' and r #> '{marcas,dias_margen}' = vio -> 'dias_margen', r::text;
  assert public.control_cambiar_ajustes('{"dias_prueba": 40}', vio) = r, 'la misma orden otra vez';

  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_cambiar_ajustes(%L, %L)', '{"dias_prueba": 50}', vio), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_cambiar_ajustes(%L, %L)', '{"dias_prueba": 50, "dias_margen": 9}', vio), 'PT409', 'cambio');
  assert public.control_ajustes() @> '{"dias_prueba": 40, "dias_margen": 5}', 'o todo o nada';
  assert public.control_cambiar_ajustes('{"dias_margen": 9}', vio) @> '{"dias_prueba": 40, "dias_margen": 9}', 'otro ajuste no choca';
  -- Manda también uno que ya está como lo quiere: solo cuenta el que cambia.
  assert public.control_cambiar_ajustes('{"dias_prueba": 40, "minimo_mes": 7}', vio) @> '{"dias_prueba": 40, "minimo_mes": 7}';
  -- Lo cambió y otro lo volvió a dejar como estaba: su orden de antes ya no vale.
  perform public.control_cambiar_ajustes('{"dias_prueba": 30}');
  perform pg_temp.falla(format('select public.control_cambiar_ajustes(%L, %L)', '{"dias_prueba": 40}', vio), 'PT409', 'cambio');
  assert public.control_cambiar_ajustes('{"dias_prueba": 40}', public.control_ajustes() -> 'marcas') -> 'dias_prueba' = '40';
  assert public.control_cambiar_ajustes('{"dias_prueba": 45}') -> 'dias_prueba' = '45', 'la app de antes';

  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"dias_prueba": 60}', '{"dias_margen": 0}')$q$, '22023', 'marcas');
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"dias_prueba": 60}', '[]')$q$, '22023', 'marcas');
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"marcas": 1}')$q$, '22023');
end $$;

-- 3. Tarifas: cada una con su hora; y cuál es la general, que es de todas.
do $$
declare vio1 text; vio2 text; r jsonb;
begin
  perform pg_temp.soy('ad');
  vio1 := pg_temp.ve(1) ->> 'cambiada_en';
  vio2 := pg_temp.ve(2) ->> 'cambiada_en';
  r := public.control_guardar_tarifa(pg_temp.t(2), '{"importe": 150}', vio2::timestamptz);
  assert (pg_temp.ve(2) ->> 'importe')::numeric = 150 and pg_temp.ve(2) ->> 'cambiada_en' <> vio2 and pg_temp.ve(1) ->> 'cambiada_en' = vio1, r::text;
  assert public.control_guardar_tarifa(pg_temp.t(2), '{"importe": 150}', vio2::timestamptz) = r, 'la misma orden otra vez';
  assert not (public.control_ajustes() #> '{cambios,0,despues}') ? 'cambiada_en', 'el historial, como antes';

  perform pg_temp.soy('ae');
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L, %L)', pg_temp.t(2), '{"importe": 160}', vio2), 'PT409', 'cambio');
  perform public.control_guardar_tarifa(pg_temp.t(1), '{"importe": 550}', vio1::timestamptz);
  perform public.control_guardar_tarifa(pg_temp.t(2), '{"importe": 170}');
  assert (pg_temp.ve(2) ->> 'importe')::numeric = 170, 'la app de antes';

  -- Los dos veían la 1 de general: uno pone la 2 y el otro, la 3.
  perform public.control_guardar_tarifa(pg_temp.t(2), '{"general": true}', (pg_temp.ve(2) ->> 'cambiada_en')::timestamptz, pg_temp.t(1));
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L, %L, %L)', pg_temp.t(3), '{"general": true}', pg_temp.ve(3) ->> 'cambiada_en', pg_temp.t(1)),
    'PT409', 'cambio');
  -- También con una nueva, que aún no tiene hora.
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L, null, %L)', pg_temp.t(4),
    '{"nombre": "Nueva", "importe": 5, "cada_dias": 30, "general": true}', pg_temp.t(1)), 'PT409', 'cambio');
  perform public.control_guardar_tarifa(pg_temp.t(4), '{"nombre": "Nueva", "importe": 5, "cada_dias": 30, "general": true}', null, pg_temp.t(2));
  assert (pg_temp.ve(4) -> 'general')::boolean and not pg_temp.ve(2) ? 'general' and pg_temp.ve(4) ? 'cambiada_en';
  perform pg_temp.falla(format('select public.control_guardar_tarifa(%L, %L, now())', pg_temp.t(5), '{"nombre": "Otra", "importe": 5, "cada_dias": 30}'), 'PT409', 'cambio');
end $$;

-- 4. El WhatsApp de cobro: por el que se veía; vacío, si no había.
do $$
begin
  perform pg_temp.soy('ad');
  assert public.control_datos_cobro('{"whatsapp": "50000001"}', '') ->> 'whatsapp' = '5350000001';
  assert public.control_datos_cobro('{"whatsapp": "50000001"}', '') ->> 'whatsapp' = '5350000001', 'la misma orden otra vez';
  perform pg_temp.soy('ae');
  perform pg_temp.falla($q$select public.control_datos_cobro('{"whatsapp": "50000002"}', '')$q$, 'PT409', 'cambio');
  perform pg_temp.falla($q$select public.control_datos_cobro('{"whatsapp": ""}', '5350000009')$q$, 'PT409', 'cambio');
  assert public.control_datos_cobro('{"titular": "Otra Inventada"}', '') @> '{"titular": "Otra Inventada", "whatsapp": "5350000001"}', 'no toca el WhatsApp: no choca';
  assert public.control_datos_cobro('{"whatsapp": "50000002"}', '5350000001') ->> 'whatsapp' = '5350000002';
  assert public.control_datos_cobro('{"whatsapp": "50000003"}') ->> 'whatsapp' = '5350000003', 'la app de antes';
  assert not public.control_datos_cobro('{"whatsapp": ""}', '5350000003') ? 'whatsapp';
end $$;

rollback;
