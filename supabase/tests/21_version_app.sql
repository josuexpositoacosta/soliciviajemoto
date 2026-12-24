-- Pruebas de la versión mínima y última (G4): se avisa solo si hace falta y nunca corta un viaje acordado.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000210' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')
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
insert into auth.users (id, email)
select pg_temp.id(s), 'prueba-0210-' || s || '@prueba.test' from unnest(array['c1', 'a1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en) values
  (pg_temp.id('c1'), 'Clara', 'cliente', 'Versiolandia', '+53 5 921 0003', false, null, null),
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Versiolandia', '+53 5 921 0001', true, 'SRID=4326;POINT(-79.95 22.4)', now());
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('a1'), 'moto', 'Suzuki', 'P921001', 'Roja');

create function pg_temp.abrir(quien text, version text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app('version-telefono-' || quien, 'Redmi', version);
end $$;
create function pg_temp.ajustar(cambios jsonb) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_cambiar_ajustes(cambios);
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- 1. Como números, no como texto.
do $$
begin
  assert public.version_numero('0.10.0') > public.version_numero('0.9.9'), '0.10 es más que 0.9';
  assert public.version_numero('1.2') = public.version_numero('1.2.0') and public.version_numero('v1.2.0+7') = public.version_numero('1.2.0');
  assert public.version_numero('10.0.0') > public.version_numero('9.0.0');
  assert public.version_numero('') is null and public.version_numero('prueba') is null and public.version_numero(null) is null
    and public.version_numero('1..2') is null and public.version_numero('99999999999') is null and public.version_numero('1.') is null;
end $$;

set local role authenticated;

-- 2. Sin nada que decir, no sale.
do $$
begin
  assert not pg_temp.abrir('c1', '0.1.0') ? 'version', 'de fábrica';
  perform pg_temp.ajustar('{"version_ultima": "0.1.0", "version_enlaces": ["https://ejemplo.test/a", "https://ejemplo.test/b"]}');
  assert not pg_temp.abrir('c1', '0.1.0') ? 'version', 'es la última';
  assert not pg_temp.abrir('c1', '0.2.0') ? 'version', 'más nueva';
  assert not pg_temp.abrir('c1', null) ? 'version' and not pg_temp.abrir('c1', 'rara') ? 'version', 'sin entenderla no se dice nada';
end $$;

-- 3. Lo que no vale.
do $$
begin
  perform pg_temp.falla($q$select pg_temp.ajustar('{"version_ultima": "la nueva"}')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"version_minima": "0.1.0"}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"version_minima": "0.2.0", "version_plazo": null}')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"version_minima": "0.1.0", "version_plazo": null, "version_enlaces": []}')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"version_enlaces": ["http://ejemplo.test/a"]}')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.ajustar('{"version_enlaces": null}')$q$, '23502');
end $$;

-- 4. Los tres niveles.
do $$
declare r jsonb;
begin
  perform pg_temp.ajustar('{"version_ultima": "0.10.0"}');
  r := pg_temp.abrir('c1', '0.9.0');
  assert r -> 'version' = '{"ultima": "0.10.0", "enlaces": ["https://ejemplo.test/a", "https://ejemplo.test/b"]}', r::text;
  perform pg_temp.ajustar(jsonb_build_object('version_minima', '0.9.1', 'version_plazo', now() + interval '3 days'));
  r := pg_temp.abrir('c1', '0.9.0');
  assert r #>> '{version,minima}' = '0.9.1' and (r #>> '{version,plazo}')::timestamptz = now() + interval '3 days', r::text;
  assert r #>> '{licencia,estado}' = 'activa', 'con plazo se sigue';
  r := pg_temp.abrir('c1', '0.9.1');
  assert not r -> 'version' ?| array['minima', 'plazo'] and r -> 'version' ? 'ultima', 'cumple la mínima: solo aviso';
end $$;

-- 5. Obligatoria ya: no se empieza nada, pero el viaje acordado se acaba.
do $$
declare r jsonb; hora timestamptz;
begin
  perform pg_temp.abrir('c1', '0.9.0'), pg_temp.abrir('a1', '0.9.0');
  update public.perfiles set disponible = true where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  perform public.pedir_viaje('21000000-0000-0000-0000-0000000000c1', 22.4, -79.95, 'Versiolandia');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('21000000-0000-0000-0000-0000000000f1', '21000000-0000-0000-0000-0000000000c1', 100, 'CUP', 5);
  perform pg_temp.soy('c1');
  perform public.aceptar_oferta('21000000-0000-0000-0000-0000000000f1');

  perform pg_temp.ajustar('{"version_minima": "0.9.1", "version_plazo": null}');
  r := pg_temp.abrir('c1', '0.9.0');
  assert r #>> '{version,minima}' = '0.9.1' and not r -> 'version' ? 'plazo', r::text;
  assert r #>> '{licencia,causa}' = 'version' and r #>> '{licencia,estado}' = 'desactivada' and r #>> '{licencia,motivo}' is not null, r::text;
  assert r #>> '{solicitud,estado}' = 'asignada', 'su viaje sigue saliendo';
  assert (select count(*) from public.viaje_actual()) = 1, 'el cliente lo ve';
  perform pg_temp.falla($q$select public.pedir_viaje('21000000-0000-0000-0000-0000000000c2', 22.4, -79.95, 'Versiolandia')$q$, '23514');
  r := pg_temp.abrir('a1', '0.9.0');
  assert r #>> '{licencia,causa}' = 'version' and r #> '{solicitudes,filas}' = '[]', r::text;
  perform public.enviar_posicion(22.4001, -79.9501);
  hora := public.ya_llegue('21000000-0000-0000-0000-0000000000c1');
  assert hora is not null, 'llega';
  perform public.terminar_viaje('21000000-0000-0000-0000-0000000000c1');
  assert (select count(*) from public.viaje_actual()) = 0, 'y termina';

  -- Al actualizar vuelve todo en esa misma llamada.
  r := pg_temp.abrir('a1', '0.10.0');
  assert not r ? 'version' and r #>> '{licencia,estado}' = 'activa' and not r -> 'licencia' ? 'causa', r::text;
  -- Sin versión conocida no se frena a nadie.
  assert pg_temp.abrir('c1', null) #>> '{licencia,estado}' = 'activa';
end $$;

reset role;
rollback;
\echo '✔ 21_version_app'
