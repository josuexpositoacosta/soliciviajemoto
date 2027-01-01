-- Pruebas de dos cosas pequeñas del viaje: cuánto antes se recuerda, desde control, y qué es lo que se manda de tipo «Otro». Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000790' || quien)::uuid $$;
create function pg_temp.ped(cual text) returns uuid language sql as $$ select ('79000000-0000-0000-0000-0000000000' || cual)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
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
create function pg_temp.abre(quien text, version text default '0.3.0') returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app(p_instalacion_id => 'recuerda-tel-' || quien, p_modelo => 'Redmi', p_version_app => version, p_funciones => '0', p_novedad => 0);
end $$;
create function pg_temp.pide(cual text, mas jsonb) returns void language sql as $$
  select public.pedir_domicilio(p_id => pg_temp.ped(cual), p_lat => 22.4001, p_lon => -79.9501, p_ciudad => 'Recordilandia',
    p_destino => 'Calle Colón 118', p_destino_lat => 22.41234, p_destino_lon => -79.96123, p_nota => 'Pregunta por Ana',
    p_domicilio => '{"tipo": "Otro", "tamano": "Una caja", "recibe": "Marta Inventada", "telefono": "5 000 0790", "paga": "manda"}'::jsonb || mas);
$$;
grant execute on all functions in schema pg_temp to authenticated;

insert into auth.users (id, email) select pg_temp.id(s), 'recuerda-' || s || '@prueba.test' from unnest(array['c1', 'a1']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), 'Recuerda ' || s, case when s = 'a1' then 'conductor' else 'cliente' end::public.rol_usuario, 'Recordilandia', '+53 5 979 000' || n,
       s = 'a1', 'SRID=4326;POINT(-79.95 22.4)', now()
from unnest(array['c1', 'a1']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('a1'), 'moto', 'Suzuki', 'P979001', 'Roja');
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.funciones set valores = '{}' where clave in ('acuerdos', 'domicilio');
update public.funciones set encendida = true where clave = 'domicilio';

-- 1. El recordatorio: 30 de fábrica, llega a la app y solo él; 0 vale, fuera de los límites no.
do $$
declare campo jsonb;
begin
  assert pg_temp.abre('c1') #> '{funciones,acuerdos}' = '{"acu_recordar_min": 30}', (pg_temp.abre('c1') #> '{funciones,acuerdos}')::text;
  assert pg_temp.abre('c1', '0.2.0') #> '{funciones,acuerdos}' is null, 'la que no la entiende no la recibe';
  update public.funciones set valores = '{"acu_recordar_min": 0}' where clave = 'acuerdos';
  assert pg_temp.abre('a1') #>> '{funciones,acuerdos,acu_recordar_min}' = '0', 'también al conductor';
  update public.funciones set valores = '{}' where clave = 'acuerdos';
  select to_jsonb(c) into strict campo from privado.campos_funcion c where c.clave = 'acu_recordar_min';
  assert campo @> '{"funcion": "acuerdos", "tipo": "numero", "minimo": 5, "maximo": 720, "admite_cero": true, "unidad": "minutos", "unidad_una": "minuto"}', campo::text;
  assert (select campo ->> 'grupo' = any (grupos) from public.funciones where clave = 'acuerdos'), 'control no sabría dónde ponerlo';
end $$;

-- 2. Qué es: lo ve quien aún no fue elegido; la nota y quien recibe, no.
set local role authenticated;
select pg_temp.abre(s) is not null from unnest(array['c1', 'a1']) s \g /dev/null
reset role;
update public.perfiles set disponible = true where id = pg_temp.id('a1');
set local role authenticated;
do $$
declare r jsonb;
begin
  perform pg_temp.soy('c1');
  assert public.domicilio_listas() -> 'que' = 'true';
  perform pg_temp.falla(format('select pg_temp.pide(''01'', %L)', jsonb_build_object('que', repeat('a', 41))), '23514', 'que');
  perform pg_temp.falla($q$select pg_temp.pide('01', '{"que": "Llama al 5 000 0790"}')$q$, '23514', 'que');
  perform pg_temp.pide('01', '{"que": " Un ventilador "}');
  perform pg_temp.soy('a1');
  select to_jsonb(s) into strict r from public.solicitudes_cercanas() s where s.id = pg_temp.ped('01');
  assert r #>> '{domicilio,que}' = 'Un ventilador', r::text;
  assert r::text !~ 'Ana|Marta|0790', 'se ve de más: ' || r::text;
  -- La app instalada no lo manda, y pide igual.
  perform pg_temp.soy('c1');
  perform public.cancelar_solicitud(pg_temp.ped('01'));
  perform pg_temp.pide('02', '{}');
  perform pg_temp.soy('a1');
  select to_jsonb(s) into strict r from public.solicitudes_cercanas() s where s.id = pg_temp.ped('02');
  assert not (r -> 'domicilio') ? 'que', r::text;
end $$;
reset role;

-- 3. Se borra con los datos de quien recibe.
update public.solicitudes set cerrada_en = now() - interval '400 days' where id = pg_temp.ped('01');
do $$ begin
  perform privado.olvidar_domicilios(100000);
  assert (select d.que is null and d.recibe_nombre is null from public.domicilios d where d.solicitud_id = pg_temp.ped('01'));
end $$;
rollback;
\echo '✔ 79 recordar y qué es'
