-- Pruebas de las funciones y las novedades dentro de abrir_app() (8A2): las apps instaladas reciben lo de siempre, lo que no cambia no viaja
-- y una respuesta cortada no pierde nada. simultaneas.sh la pasa también en Actions.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000360' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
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
-- La app instalada: solo tres datos, por su nombre, como los manda la API.
create function pg_temp.vieja(quien text, version text) returns text language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app(p_instalacion_id => 'abrirf-' || quien, p_modelo => 'Redmi', p_version_app => version)::text;
end $$;
-- Sin la hora de Cuba, que sale siempre: la mira 57_hora_de_cuba.sql.
create function pg_temp.nueva(quien text, version text, tiene text, novedad bigint default 0) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app(p_instalacion_id => 'abrirf-' || quien, p_modelo => 'Redmi', p_version_app => version,
    p_funciones => tiene, p_novedad => novedad) - 'hora_cuba';
end $$;
create function pg_temp.textos(r jsonb) returns text language sql as $$
  select string_agg(n ->> 'texto', ',' order by o) from jsonb_array_elements(r -> 'novedades') with ordinality t(n, o);
$$;
create function pg_temp.ultima(r jsonb) returns bigint language sql as $$ select (r #>> '{novedades,-1,id}')::bigint $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id, email) select pg_temp.id(s), 'abrirf-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'a1', 'f0']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), s, case when s = 'a1' then 'conductor' else 'cliente' end::public.rol_usuario, 'Abrirlandia', '+53 5 360 000' || n, s = 'a1',
       extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), now()
from unnest(array['c1', 'c2', 'a1']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('a1'), 'moto', 'Suzuki', 'P936001', 'Roja');

-- Se parte de cero, esté como esté la base. Las entiende la 0.3.0; actividades, la 0.4.0; niveles y avisos, ninguna.
delete from public.funciones_cambios;
update public.funciones set encendida = false, valores = '{}',
  desde_version = case when clave = 'actividades' then '0.4.0' when clave in ('niveles', 'avisos') then null else '0.3.0' end where con_interruptor;
update public.funciones set desde_version = null where not con_interruptor;

-- La primera vez da la prueba; después, un pedido abierto y el conductor disponible, para que la respuesta lo lleve todo.
set local role authenticated;
do $$ begin perform pg_temp.vieja('c1', '0.2.0'), pg_temp.vieja('c2', '0.2.0'), pg_temp.vieja('a1', '0.2.0'); end $$;
reset role;
update public.perfiles set disponible = true where id = pg_temp.id('a1');
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  perform public.pedir_viaje('36000000-0000-0000-0000-0000000000c1', 22.4, -79.95, 'Abrirlandia');
end $$;

-- 1. Una sola abrir_app, con los mismos permisos de siempre.
do $$
begin
  assert (select count(*) from pg_catalog.pg_proc where proname = 'abrir_app' and pronamespace = 'public'::regnamespace) = 1, 'dos firmas';
  assert (select not prosecdef and pronargs = 5 and pronargdefaults = 4 from pg_catalog.pg_proc
          where oid = 'public.abrir_app(text, text, text, text, bigint)'::regprocedure);
  assert has_function_privilege('authenticated', 'public.abrir_app(text, text, text, text, bigint)', 'execute')
     and not has_function_privilege('anon', 'public.abrir_app(text, text, text, text, bigint)', 'execute')
     and not has_function_privilege('anon', 'public.mis_novedades(bigint, text)', 'execute')
     and not has_function_privilege('anon', 'public.funciones_al_telefono(text, text)', 'execute');
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select * from privado.novedades', '42501');
  perform pg_temp.falla(format('select privado.funcion_vale(%L, %L)', pg_temp.id('c1'), 'domicilio'), '42501');
end $$;

-- 2. Todo apagado: a quien no tiene nada no le llega nada.
do $$
declare quien text;
begin
  foreach quien in array array['c1', 'a1'] loop
    assert pg_temp.nueva(quien, '0.3.0', '0')::text = pg_temp.vieja(quien, '0.3.0'), quien || ': 0 bytes de más';
  end loop;
end $$;

-- 3. La app instalada, byte por byte, con todo encendido, novedades esperando y versión nueva. En Actions se compara además con la función
-- que había antes, que simultaneas.sh guarda; en la nube ya no está.
reset role;
update public.funciones set encendida = true where con_interruptor;
insert into privado.novedades (usuario_id, app, tipo, texto) select pg_temp.id(s), 'viajes', 'referidos', 'uno' from unnest(array['c1', 'a1']) s;
update public.ajustes set version_enlaces = '["https://ejemplo.test/a"]', version_ultima = '0.9.0', version_minima = null, version_plazo = null;
set local role authenticated;
do $$
declare
  quien text;
  version text;
  dice text;
  antes text;
  hay_antes constant boolean := to_regprocedure('public.abrir_app_de_antes(text, text, text)') is not null;
begin
  foreach quien in array array['c1', 'c2', 'a1', 'f0'] loop
    foreach version in array array['0.1.0', '0.2.0', '0.3.0', '0.9.0', null] loop
      dice := pg_temp.vieja(quien, version);
      assert not dice::jsonb ?| array['funciones', 'novedades'], dice;
      assert dice::jsonb = pg_temp.nueva(quien, version, '0') - 'funciones' - 'novedades', 'la nueva solo añade';
      if hay_antes then
        execute 'select public.abrir_app_de_antes(p_instalacion_id => $1, p_modelo => $2, p_version_app => $3)::text'
          into antes using 'abrirf-' || quien, 'Redmi', version;
        assert dice = antes, format('%s %s: antes %s y ahora %s', quien, version, antes, dice);
      end if;
    end loop;
  end loop;
  -- Que lo comparado no estaba vacío.
  assert pg_temp.vieja('c1', '0.2.0')::jsonb ?& array['perfil', 'licencia', 'solicitud', 'version'], pg_temp.vieja('c1', '0.2.0');
  assert pg_temp.vieja('a1', '0.2.0')::jsonb ?& array['perfil', 'licencia', 'dia', 'viajes', 'solicitudes', 'version'], pg_temp.vieja('a1', '0.2.0');
  assert jsonb_array_length(pg_temp.vieja('a1', '0.2.0')::jsonb #> '{solicitudes,filas}') > 0;
  assert pg_temp.nueva('f0', '0.3.0', '0') = '{"perfil": null}', 'sin perfil, como siempre';
end $$;
reset role;
update public.ajustes set version_ultima = null, version_enlaces = '[]';
delete from privado.novedades;

-- 4. Las funciones: solo las que entiende, solo lo que viaja, y nada si no cambió.
set local role authenticated;
do $$
declare
  r jsonb := pg_temp.nueva('c1', '0.3.0', '0') -> 'funciones';
  mas jsonb;
begin
  assert r - 'v' = '{"referidos": {"ref_dias_codigo": 7, "ref_viajes": 5, "ref_plazo": 60, "ref_meta": 10, "ref_premio_dias": 30},
    "domicilio": {"dom_cobro_max": 9999999}, "auxilio": {"aux_km": 5, "aux_min": 60}, "negocios": {}}', r::text;
  assert r ->> 'v' ~ '^[0-9a-f]{8}$', r::text;
  assert not pg_temp.nueva('c1', '0.3.0', r ->> 'v') ? 'funciones', 'la misma no vuelve';
  assert pg_temp.nueva('a1', '0.3.9', '0') -> 'funciones' = r, 'igual para todos los que entienden lo mismo';
  -- Actualiza la app y entiende más: otra versión.
  mas := pg_temp.nueva('c1', '0.4.0', r ->> 'v') -> 'funciones';
  assert mas - 'v' = (r - 'v') || '{"actividades": {}}' and mas -> 'v' <> r -> 'v', mas::text;
  assert not mas ? 'niveles', 'ninguna app la entiende';
  -- Una que no entiende nada, o que no se sabe cuál es, se queda sin nada, y lo sabe.
  assert pg_temp.nueva('c1', '0.2.0', r ->> 'v') -> 'funciones' = '{"v": "0"}';
  assert pg_temp.nueva('c1', null, r ->> 'v') -> 'funciones' = '{"v": "0"}';
  assert not pg_temp.nueva('c1', '0.2.0', '0') ? 'funciones';
end $$;

-- 5. La versión cambia con lo que viaja y al apagar; con lo que no viaja, no.
do $$
declare
  v0 text := pg_temp.nueva('c1', '0.3.0', '0') #>> '{funciones,v}';
  r jsonb;
begin
  reset role;
  update public.funciones set valores = '{"dom_dias_datos": 9}' where clave = 'domicilio';
  assert not pg_temp.nueva('c1', '0.3.0', v0) ? 'funciones', 'no viaja';
  update public.funciones set valores = '{"dom_dias_datos": 9, "dom_cobro_max": 0, "dom_sin_tope": false}' where clave = 'domicilio';
  r := pg_temp.nueva('c1', '0.3.0', v0) -> 'funciones';
  assert r -> 'domicilio' = '{"dom_cobro_max": 0}' and r ->> 'v' <> v0, r::text;
  update public.funciones set encendida = false where clave = 'negocios';
  assert not pg_temp.nueva('c1', '0.3.0', r ->> 'v') -> 'funciones' ? 'negocios', 'apagada: no sale, y lo dice';
  update public.funciones set encendida = false where con_interruptor;
  assert pg_temp.nueva('c1', '0.3.0', r ->> 'v') -> 'funciones' = '{"v": "0"}', 'todo apagado';
  update public.funciones set encendida = true, valores = '{}' where con_interruptor;
  assert pg_temp.nueva('c1', '0.3.0', '0') #>> '{funciones,v}' = v0, 'como al principio';
end $$;

-- 6. funcion_vale: encendida y que la entienda el último teléfono con el que abrió.
reset role;
do $$
begin
  perform pg_temp.vieja('c1', '0.2.9');
  assert not privado.funcion_vale(pg_temp.id('c1'), 'domicilio'), 'su app no la entiende';
  perform pg_temp.vieja('c1', '0.3.0');
  assert privado.funcion_vale(pg_temp.id('c1'), 'domicilio');
  assert not privado.funcion_vale(pg_temp.id('c1'), 'actividades') and not privado.funcion_vale(pg_temp.id('c1'), 'niveles');
  assert not privado.funcion_vale(pg_temp.id('c1'), 'inventada') and not privado.funcion_vale(pg_temp.id('f0'), 'domicilio')
     and not privado.funcion_vale(null, 'domicilio');
  update public.funciones set encendida = false where clave = 'domicilio';
  assert not privado.funcion_vale(pg_temp.id('c1'), 'domicilio'), 'apagada';
  update public.funciones set encendida = true where clave = 'domicilio';
  insert into public.dispositivos (usuario_id, instalacion_id, version_app, ultimo_acceso)
  values (pg_temp.id('c1'), 'abrirf-nuevo', '0.2.0', now() + interval '1 minute');
  assert not privado.funcion_vale(pg_temp.id('c1'), 'domicilio'), 'manda el último teléfono';
  delete from public.dispositivos where instalacion_id = 'abrirf-nuevo';
  perform pg_temp.vieja('c1', 'rara');
  assert not privado.funcion_vale(pg_temp.id('c1'), 'domicilio'), 'sin saber su versión, no';
end $$;

-- 7. Novedades: de tres en tres, y se repiten hasta que el teléfono dice que las tiene.
insert into privado.novedades (usuario_id, app, tipo, texto) select pg_temp.id('c1'), 'viajes', 'referidos', n::text from generate_series(1, 5) n;
insert into privado.novedades (usuario_id, app, tipo, texto) values (pg_temp.id('c2'), 'viajes', 'niveles', 'de otro');
set local role authenticated;
do $$
declare
  r jsonb := pg_temp.nueva('c1', '0.3.0', '0');
  primera bigint;
begin
  assert pg_temp.textos(r) = '1,2,3', r::text;
  assert (r #> '{novedades,0}') - 'id' = '{"tipo": "referidos", "texto": "1"}', r::text;
  primera := pg_temp.ultima(r);
  assert pg_temp.textos(pg_temp.nueva('c1', '0.3.0', '0')) = '1,2,3', 'se cortó la respuesta: vuelven';
  assert not pg_temp.vieja('c1', '0.3.0')::jsonb ? 'novedades', 'sin pedirlas no salen ni se gastan';
  -- Un id que no se le ha mandado no se lleva las que esperan.
  r := pg_temp.nueva('c1', '0.3.0', '0', primera + 1000);
  assert pg_temp.textos(r) = '4,5', r::text;
  assert pg_temp.textos(pg_temp.nueva('c1', '0.3.0', '0', primera)) = '4,5', 'repetir el id de antes no las pierde';
  assert not pg_temp.nueva('c1', '0.3.0', '0', pg_temp.ultima(r)) ? 'novedades', 'vistas todas';
  assert pg_temp.textos(pg_temp.nueva('c2', '0.3.0', '0')) = 'de otro', 'las de otro siguen';
end $$;
reset role;
do $$
begin
  assert not exists (select 1 from privado.novedades where usuario_id = pg_temp.id('c1')), 'lo visto no se guarda';
  perform pg_temp.falla($q$insert into privado.novedades (usuario_id, app, tipo, texto) values (pg_temp.id('c1'), 'viajes', 'referidos', ' ')$q$, '23514');
  perform pg_temp.falla($q$insert into privado.novedades (usuario_id, app, tipo, texto) values (pg_temp.id('c1'), 'viajes', 'referidos', repeat('a', 221))$q$, '23514');
end $$;

-- 8. La limpieza se lleva las que nadie recogió, justo a los 30 días y por lotes.
insert into privado.novedades (usuario_id, app, tipo, texto, creada_en) values
  (pg_temp.id('c1'), 'viajes', 'referidos', 'justo', now() - interval '30 days'),
  (pg_temp.id('c1'), 'viajes', 'referidos', 'vieja', now() - interval '30 days 1 second'),
  (pg_temp.id('c1'), 'viajes', 'referidos', 'más vieja', now() - interval '60 days');
do $$
begin
  perform privado.olvidar_lo_viejo('lim_novedades_dias', 0);
  assert (select count(*) from privado.novedades where usuario_id = pg_temp.id('c1')) = 3;
  loop
    perform privado.olvidar_lo_viejo('lim_novedades_dias', 1);
    exit when not exists (select 1 from privado.novedades where creada_en < now() - interval '30 days');
  end loop;
  assert (select string_agg(texto, ',') from privado.novedades where usuario_id = pg_temp.id('c1')) = 'justo';
end $$;
delete from privado.novedades where usuario_id = pg_temp.id('c1');

-- 9. Lo que pesa, contra la misma llamada sin pedir nada.
update public.funciones set desde_version = '0.3.0' where con_interruptor;
do $$
declare
  sin constant integer := octet_length(pg_temp.vieja('c1', '0.3.0'));
  r jsonb := pg_temp.nueva('c1', '0.3.0', '0');
  todo constant integer := octet_length(r::text) - sin;
  v constant text := r #>> '{funciones,v}';
  una integer;
  tres integer;
begin
  assert octet_length(pg_temp.nueva('c1', '0.3.0', v)::text) = sin, 'sin cambios: 0';
  insert into privado.novedades (usuario_id, app, tipo, texto) values (pg_temp.id('c1'), 'viajes', 'referidos', 'Ana ya cuenta. Te faltan 3.');
  una := octet_length(pg_temp.nueva('c1', '0.3.0', v)::text) - sin;
  insert into privado.novedades (usuario_id, app, tipo, texto)
  select pg_temp.id('c1'), 'viajes', 'referidos', 'Ana ya cuenta. Te faltan 3.' from generate_series(1, 2);
  tres := octet_length(pg_temp.nueva('c1', '0.3.0', v)::text) - sin;
  assert todo between 200 and 320 and una < 120 and tres < 280, format('%s %s %s', todo, una, tres);
  perform set_config('prueba.bytes', format('todo encendido %s, sin cambios 0, una novedad %s, tres %s', todo, una, tres), true);
end $$;
select current_setting('prueba.bytes') as bytes \gset
\echo '  bytes de más al abrir:' :bytes

rollback;
\echo '✔ 36 funciones y novedades al abrir'
