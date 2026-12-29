-- Pruebas de las funciones que se encienden y se ajustan desde control (8A1): permisos, límites, choque, historial y repetir.
-- Solo usa lo que hay en cualquier PostgreSQL: simultaneas.sh la pasa también en Actions.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000350' || s)::uuid, 'funciones-' || s || '@prueba.test' from unnest(array['a1', 'ad', 'ae']) s;

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', '00000000-0000-0000-0000-0000000350' || quien, 'role', 'authenticated',
    'email', 'funciones-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
-- detalle: qué campo está mal, o por qué no se puede.
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, dijo = pg_exception_detail;
  end;
  assert hubo is not distinct from codigo and (detalle is null or dijo = detalle),
    format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, dijo, orden);
end $$;
create function pg_temp.funcion(cual text) returns jsonb language sql as $$
  select f from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = cual;
$$;
-- Como la app de control: con la hora que acaba de ver. Devuelve la función como queda.
create function pg_temp.cambiar(cual text, cambios jsonb) returns jsonb language sql as $$
  select f from jsonb_array_elements(
    public.control_cambiar_funcion(cual, (pg_temp.funcion(cual) ->> 'cambiada_en')::timestamptz, cambios) -> 'funciones') f
  where f ->> 'clave' = cual;
$$;
-- Vale o no vale ese valor en ese campo.
create function pg_temp.vale(cual text, campo text, valor jsonb) returns void language plpgsql as $$
begin
  assert pg_temp.cambiar(cual, jsonb_build_object(campo, valor)) #> array['valores', campo] = valor, campo || ' = ' || valor;
end $$;
create function pg_temp.no_vale(cual text, campo text, valor jsonb) returns void language plpgsql as $$
begin
  perform pg_temp.falla(format('select pg_temp.cambiar(%L, %L)', cual, jsonb_build_object(campo, valor)), '22023', campo);
end $$;
create function pg_temp.fichas(cuantas integer, activas integer default 1000) returns jsonb language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('nombre', 'Ficha ' || n, 'icono', 'otros', 'orden', n, 'activa', n <= activas)), '[]')
  from generate_series(1, cuantas) n;
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Se parte de cero, esté como esté la base. domicilio ya la entiende una app; las demás, ninguna.
delete from public.funciones_cambios;
update public.funciones set encendida = not con_interruptor, valores = '{}', cambiada_en = '2026-12-01 10:00:00.123456+00',
  desde_version = case when clave = 'domicilio' then '0.3.0' end;

-- 1. Todos los valores iniciales cumplen sus propios límites, y son los que mandan.
do $$
declare mal text;
begin
  select string_agg(c.clave || ': ' || privado.fallo_de_campo(c, c.inicial), '; ') into mal
  from privado.campos_funcion c where privado.fallo_de_campo(c, c.inicial) is not null;
  assert mal is null, mal;
  assert privado.valores_funcion('niveles') @> '{"niv_km_plata": 2, "niv_km_oro": 5, "niv_descuento_plata": 0, "niv_descuento_oro": 5}';
  assert privado.valores_funcion('referidos') @> '{"ref_descuento": 10, "ref_meta": 10, "ref_meta_2": 50}';
  assert privado.valores_funcion('domicilio') ->> 'dom_cobro_max' = '5000';
  assert privado.valores_funcion('no_existe') = '{}';
end $$;

set local role authenticated;

-- 2. Permisos: ni anónimo ni usuario; el administrador, solo con las dos funciones.
do $$
declare
  quien text;
  tabla text;
  cambiar constant text := $q$select public.control_cambiar_funcion('domicilio', '2026-12-01 10:00:00.123456+00', '{"encendida": true}')$q$;
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.control_funciones()', '42501');
  perform pg_temp.falla(cambiar, '42501');
  set local role anon;
  perform pg_temp.falla('select public.control_funciones()', '42501');
  perform pg_temp.falla(cambiar, '42501');
  perform pg_temp.falla('select * from public.funciones', '42501');
  set local role authenticated;
  foreach quien in array array['a1', 'ad'] loop
    perform pg_temp.soy(quien);
    foreach tabla in array array['public.funciones', 'public.funciones_cambios', 'privado.campos_funcion'] loop
      perform pg_temp.falla('select * from ' || tabla, '42501');
      perform pg_temp.falla('delete from ' || tabla, '42501');
    end loop;
    perform pg_temp.falla('update public.funciones set encendida = true', '42501');
    perform pg_temp.falla($q$insert into public.funciones_cambios (funcion, clave, antes, despues, en) values ('domicilio', 'x', '1', '2', now())$q$, '42501');
    perform pg_temp.falla($q$select privado.valores_funcion('domicilio')$q$, '42501');
  end loop;
end $$;

-- 3. Lo que ve control: todo apagado, en su orden, con los campos para dibujar el formulario.
do $$
declare
  r jsonb;
  f jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_funciones();
  assert (select string_agg(x ->> 'clave', ' ' order by n) from jsonb_array_elements(r -> 'funciones') with ordinality t(x, n)
          where (x ->> 'con_interruptor')::boolean) like 'referidos domicilio auxilio negocios actividades niveles%', r::text;
  assert not jsonb_path_exists(r, '$.funciones[*] ? (@.con_interruptor == true && @.encendida == true)') and r -> 'cambios' = '[]', r::text;
  f := pg_temp.funcion('auxilio');
  assert f @> '{"nombre": "Ayuda entre conductores", "encendida": false, "desde_version": null, "conductores": null}', f::text;
  assert f #> '{valores,aux_km}' = '5' and f #>> '{valores,aux_emergencias,0,dato}' = '106', f::text;
  assert f #> '{campos,0}' @> '{"clave": "aux_km", "tipo": "numero", "minimo": 1, "maximo": 30, "inicial": 5, "al_telefono": true}', f::text;
  assert (f #> '{campos,0}') ?& array['titulo', 'que_cambia'] and not (f #> '{campos,0}') ? 'opciones', f::text;
  assert (select array_agg(x ->> 'clave') from jsonb_array_elements(f -> 'campos') x)
       = array['aux_km', 'aux_min', 'aux_dia', 'aux_tipos', 'aux_emergencias'], 'en su orden: ' || f::text;
end $$;

-- 4. Encender, apagar e historial: solo lo que cambia, con antes, después, quién y cuándo.
do $$
declare
  r jsonb;
  f jsonb;
begin
  perform pg_temp.falla($q$select pg_temp.cambiar('auxilio', '{"encendida": true}')$q$, 'PT409', 'aun_no');
  assert pg_temp.cambiar('auxilio', '{"encendida": false}') -> 'encendida' = 'false', 'apagar lo apagado no molesta';
  f := pg_temp.cambiar('domicilio', '{"encendida": true, "dom_dias_datos": 7, "dom_cobro_max": 8000}');
  assert f -> 'encendida' = 'true' and f #> '{valores,dom_cobro_max}' = '8000' and f #> '{valores,dom_dias_datos}' = '7', f::text;
  r := public.control_funciones() -> 'cambios';
  assert jsonb_array_length(r) = 2, 'dom_dias_datos no cambió: ' || r::text;
  assert r -> 0 @> '{"funcion": "domicilio", "clave": "encendida", "antes": false, "despues": true, "correo": "funciones-ad@prueba.test"}', r::text;
  assert r -> 1 @> '{"clave": "dom_cobro_max", "antes": 5000, "despues": 8000}' and r #> '{0,en}' = f -> 'cambiada_en', r::text;
  assert not (r -> 0) ?| array['quien', 'id'], r::text;
  assert pg_temp.funcion('auxilio') -> 'encendida' = 'false', 'las demás, igual';

  -- Volver al valor anterior: se manda el «antes».
  f := pg_temp.cambiar('domicilio', jsonb_build_object(r #>> '{1,clave}', r #> '{1,antes}'));
  assert f #> '{valores,dom_cobro_max}' = '5000' and f -> 'encendida' = 'true', f::text;
  assert public.control_funciones() #> '{cambios,0}' @> '{"antes": 8000, "despues": 5000}';
  perform pg_temp.cambiar('domicilio', '{"encendida": false}');
  -- Apagada también se ajusta.
  perform pg_temp.vale('auxilio', 'aux_dia', '4');
  -- Como mucho, los 20 últimos.
  for n in 1..25 loop
    perform pg_temp.cambiar('domicilio', jsonb_build_object('dom_dias_datos', 10 + n % 2));
  end loop;
  assert jsonb_array_length(public.control_funciones() -> 'cambios') = 20;
end $$;

-- 5. Dos administradores: el segundo no pisa. Repetir la misma orden contesta igual y no apunta otra vez.
do $$
declare
  vista text := pg_temp.funcion('referidos') ->> 'cambiada_en';
  orden constant text := 'select public.control_cambiar_funcion(''referidos'', %L, %L)';
  uno jsonb;
  dos jsonb;
begin
  perform pg_temp.soy('ae');
  uno := public.control_cambiar_funcion('referidos', vista::timestamptz, '{"ref_viajes": 9, "ref_plazo": 90}');
  dos := public.control_cambiar_funcion('referidos', vista::timestamptz, '{"ref_viajes": 9, "ref_plazo": 90}');
  assert uno = dos, 'repetir';
  assert uno #>> '{cambios,0,correo}' = 'funciones-ae@prueba.test';
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format(orden, vista, '{"ref_viajes": 6}'), 'PT409', 'cambio');
  perform pg_temp.falla(format(orden, vista, '{"ref_meta": 20}'), 'PT409', 'cambio');
  perform pg_temp.falla(format(orden, null, '{"ref_meta": 20}'), 'PT409', 'cambio');
  -- Una parte ya estaba y otra no: también choca, y no cambia nada.
  perform pg_temp.falla(format(orden, vista, '{"ref_viajes": 9, "ref_meta": 20}'), 'PT409', 'cambio');
  assert public.control_funciones() = uno, 'nada de eso cambió nada';
  -- Otra función tiene su propia hora.
  perform pg_temp.vale('negocios', 'neg_dias', '30');
  perform pg_temp.vale('referidos', 'ref_viajes', '6');
end $$;

-- 6. Lo que no se entiende no cambia nada, ni a medias.
do $$
declare
  antes jsonb := public.control_funciones();
begin
  perform pg_temp.falla($q$select pg_temp.cambiar('domicilio', '{"inventado": 1}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.cambiar('domicilio', '{"aux_km": 1}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.cambiar('domicilio', '[]')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.cambiar('domicilio', null)$q$, '22023');
  perform pg_temp.falla($q$select public.control_cambiar_funcion('inventada', now(), '{}')$q$, 'PT404');
  perform pg_temp.falla($q$select public.control_cambiar_funcion(null, now(), '{}')$q$, 'PT404');
  perform pg_temp.no_vale('domicilio', 'encendida', '"true"');
  perform pg_temp.no_vale('domicilio', 'encendida', 'null');
  perform pg_temp.falla($q$select pg_temp.cambiar('domicilio', '{"encendida": true, "dom_dias_datos": 31}')$q$, '22023', 'dom_dias_datos');
  assert public.control_funciones() = antes;
end $$;

-- 7. Límites de cada tipo, justo dentro y justo fuera.
do $$
declare
  v jsonb;
begin
  -- Número
  perform pg_temp.vale('auxilio', 'aux_km', '1');
  perform pg_temp.vale('auxilio', 'aux_km', '30');
  foreach v in array array['0', '31', '-5', '2.5', '5.0', '"5"', 'null', 'true', '[5]', '99999999999999999999']::jsonb[] loop
    perform pg_temp.no_vale('auxilio', 'aux_km', v);
  end loop;
  perform pg_temp.vale('domicilio', 'dom_cobro_max', '0');
  -- 0, o de 30 a 365
  perform pg_temp.vale('niveles', 'niv_dias_inactivo', '0');
  perform pg_temp.vale('niveles', 'niv_dias_inactivo', '30');
  perform pg_temp.no_vale('niveles', 'niv_dias_inactivo', '29');
  perform pg_temp.no_vale('niveles', 'niv_dias_inactivo', '366');
  -- Oro, más que Plata: se mire el que se mire
  perform pg_temp.no_vale('niveles', 'niv_oro_viajes', '50');
  perform pg_temp.vale('niveles', 'niv_oro_viajes', '51');
  perform pg_temp.falla($q$select pg_temp.cambiar('niveles', '{"niv_plata_viajes": 51}')$q$, '22023', 'niv_oro_viajes');
  assert pg_temp.cambiar('niveles', '{"niv_plata_viajes": 300, "niv_oro_viajes": 900}') #> '{valores,niv_oro_viajes}' = '900', 'los dos a la vez';

  -- Sí o no
  perform pg_temp.vale('negocios', 'neg_foto', 'false');
  foreach v in array array['1', '"false"', 'null']::jsonb[] loop
    perform pg_temp.no_vale('negocios', 'neg_foto', v);
  end loop;

  -- Lista de textos
  perform pg_temp.vale('niveles', 'niv_nombres', '["Uno", "Dos", "Tres"]');
  perform pg_temp.vale('niveles', 'niv_nombres', jsonb_build_array('ñá', repeat('é', 20), 'Tres'));
  foreach v in array array['["Uno", "Dos"]', '["Uno", "Dos", "Tres", "Más"]', '["U", "Dos", "Tres"]', '["Uno", "uno", "Tres"]',
    '["Uno ", "Dos", "Tres"]', '["Uno\nmás", "Dos", "Tres"]', '["Uno", 2, "Tres"]', '["Uno", null, "Tres"]', '"Uno"', '{}', 'null']::jsonb[] loop
    perform pg_temp.no_vale('niveles', 'niv_nombres', v);
  end loop;
  perform pg_temp.no_vale('niveles', 'niv_nombres', jsonb_build_array('Uno', repeat('a', 21), 'Tres'));

  -- Lista de fichas
  perform pg_temp.vale('auxilio', 'aux_tipos', pg_temp.fichas(12));
  perform pg_temp.vale('auxilio', 'aux_tipos', pg_temp.fichas(3, 1));
  perform pg_temp.no_vale('auxilio', 'aux_tipos', pg_temp.fichas(13));
  perform pg_temp.no_vale('auxilio', 'aux_tipos', pg_temp.fichas(0));
  perform pg_temp.no_vale('auxilio', 'aux_tipos', pg_temp.fichas(3, 0));
  perform pg_temp.no_vale('auxilio', 'aux_tipos', pg_temp.fichas(2) || pg_temp.fichas(1));
  perform pg_temp.no_vale('auxilio', 'aux_tipos', '["Ponche"]');
  -- Cada dato de la ficha: falta, sobra o está mal
  perform pg_temp.no_vale('auxilio', 'aux_tipos', jsonb_build_array(pg_temp.fichas(1) -> 0 #- '{icono}'));
  foreach v in array array['{"dato": "x"}', '{"nombre": "x"}', '{"nombre": null}', '{"icono": "Otros"}', '{"icono": "a/b"}', '{"icono": 1}',
    '{"orden": "1"}', '{"orden": -1}', '{"orden": 1.5}', '{"orden": 1000}', '{"activa": 1}', '{"activa": null}']::jsonb[] loop
    perform pg_temp.no_vale('auxilio', 'aux_tipos', jsonb_build_array((pg_temp.fichas(1) -> 0) || v));
  end loop;
  -- Con su dato de más: el número de emergencia
  perform pg_temp.vale('auxilio', 'aux_emergencias', jsonb_build_array((pg_temp.fichas(1) -> 0) || '{"dato": "106"}'));
  perform pg_temp.no_vale('auxilio', 'aux_emergencias', pg_temp.fichas(1));
  foreach v in array array['{"dato": "10 6"}', '{"dato": "*106#"}', '{"dato": 106}', '{"dato": ""}', '{"dato": "1066666666666666"}']::jsonb[] loop
    perform pg_temp.no_vale('auxilio', 'aux_emergencias', jsonb_build_array((pg_temp.fichas(1) -> 0) || v));
  end loop;
  perform pg_temp.vale('domicilio', 'dom_no_se_lleva', '[]');
end $$;

-- 8. El esquema sirve para una función sin interruptor, como será el pago, con textos y opciones.
reset role;
insert into public.funciones (clave, nombre, que_hace, orden, con_interruptor, encendida) values ('de_prueba', 'Prueba', 'Prueba', 99, false, true);
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, patron, opciones, inicial, titulo, que_cambia) values
  ('de_prueba', 1, 'codigo', 'texto', 2, 20, '[0-9*#]+', null, '"*1#"', 'Código', 'Nada'),
  ('de_prueba', 2, 'modo', 'elegir', null, null, null, '[{"valor": "a", "nombre": "A"}, {"valor": "b", "nombre": "B"}]', '"a"', 'Modo', 'Nada');
set local role authenticated;
do $$
declare
  v jsonb;
begin
  assert pg_temp.funcion('de_prueba') @> '{"encendida": true, "con_interruptor": false, "valores": {"codigo": "*1#", "modo": "a"}}';
  perform pg_temp.falla($q$select pg_temp.cambiar('de_prueba', '{"encendida": false}')$q$, '22023');
  perform pg_temp.vale('de_prueba', 'codigo', '"*44*5#"');
  assert pg_temp.funcion('de_prueba') -> 'encendida' = 'true', 'sigue encendida';
  foreach v in array array['"1"', '"123456789012345678901"', '"*1a#"', '"*1#\n"', '5', 'null']::jsonb[] loop
    perform pg_temp.no_vale('de_prueba', 'codigo', v);
  end loop;
  perform pg_temp.vale('de_prueba', 'modo', '"b"');
  foreach v in array array['"c"', '""', 'null', '["a"]']::jsonb[] loop
    perform pg_temp.no_vale('de_prueba', 'modo', v);
  end loop;
end $$;

-- 9. En marcha: vacío mientras el grupo no diga cómo se cuenta. Y cuántos conductores tienen una app que la entienda.
do $$
begin
  assert pg_temp.funcion('de_prueba') -> 'en_marcha' = 'null';
end $$;
reset role;
create function privado.en_marcha_de_prueba() returns integer language sql stable as $$ select 3 $$;
do $$
begin
  assert pg_temp.funcion('de_prueba') -> 'en_marcha' = '3';
end $$;
create temp table habia as select (public.control_funciones() ->> 'conductores')::integer as todos,
  (pg_temp.funcion('domicilio') ->> 'conductores')::integer as con_app;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
values ('00000000-0000-0000-0000-0000000350a1', 'Ana', 'conductor', 'Funcionlandia', '+53 5 350 0001', true);
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
values ('00000000-0000-0000-0000-0000000350a1', 'funciones-telefono', 'Redmi', '0.2.9');
insert into public.licencias (usuario_id, dispositivo_id, hasta)
select usuario_id, id, now() + interval '30 days' from public.dispositivos where instalacion_id = 'funciones-telefono';
do $$
declare h habia;
begin
  select * into h from habia;
  assert (public.control_funciones() ->> 'conductores')::integer = h.todos + 1;
  assert (pg_temp.funcion('domicilio') ->> 'conductores')::integer = h.con_app, 'la 0.2.9 no la entiende';
  update public.dispositivos set version_app = '0.10.0' where instalacion_id = 'funciones-telefono';
  assert (pg_temp.funcion('domicilio') ->> 'conductores')::integer = h.con_app + 1, 'la 0.10.0, sí';
end $$;

rollback;
\echo '✔ 35 funciones y sus ajustes'
