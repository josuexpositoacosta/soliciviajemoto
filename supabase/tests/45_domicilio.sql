-- Pruebas de los domicilios (8C1): pedir, verlo y ofertar, aceptarlos o no, y las apps instaladas, que ni los ven ni se rompen. Datos inventados.
-- Todos están en el mismo sitio: simultaneas.sh la pasa también en Actions, donde las distancias son imitadas.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000450' || quien)::uuid $$;
create function pg_temp.ped(cual text) returns uuid language sql as $$ select ('45000000-0000-0000-0000-0000000000' || cual)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns text language plpgsql as $$
declare hubo text; el_detalle text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail, dijo = message_text;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle),
    format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, el_detalle, orden);
  return dijo;
end $$;
-- Lo que hace la base por su cuenta, en medio de una prueba.
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.cuenta(orden text) returns integer language plpgsql security definer as $$
declare n integer; begin execute orden into n; return n; end $$;
-- Abrir la app: la nueva, y las instaladas con los datos que manda cada una (la 0.2.0, también las funciones y las novedades).
create function pg_temp.abre(quien text, version text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  if version = '0.1.0' then
    return public.abrir_app(p_instalacion_id => 'domi-tel-' || quien, p_modelo => 'Redmi', p_version_app => version);
  end if;
  return public.abrir_app(p_instalacion_id => 'domi-tel-' || quien, p_modelo => 'Redmi', p_version_app => version, p_funciones => '0', p_novedad => 0);
end $$;
create function pg_temp.datos(mas jsonb default '{}') returns jsonb language sql as $$
  select '{"tipo": "Paquete", "tamano": "Una caja", "recibe": " Marta Inventada ", "telefono": "+53 5 000 4500", "cobro": 1500, "paga": "manda",
    "cerca": "Calle Colón"}'::jsonb || mas;
$$;
create function pg_temp.pide(cual text, mas jsonb default '{}') returns text language sql as $$
  select r::text from public.pedir_domicilio(p_id => pg_temp.ped(cual), p_lat => 22.4001, p_lon => -79.9501, p_ciudad => 'Domilandia',
    p_referencia => 'Frente al parque', p_destino => 'Calle Colón 118', p_destino_lat => 22.41234, p_destino_lon => -79.96123,
    p_nota => 'Dos pares de zapatos', p_domicilio => pg_temp.datos(mas)) r;
$$;
-- Como contesta la API, para medir y comparar letra por letra.
create function pg_temp.lista(tras uuid default null) returns json language sql as $$
  select coalesce(json_agg(s), '[]') from public.solicitudes_cercanas(tras) s;
$$;
-- La consulta de la app instalada a la tabla.
create function pg_temp.en_curso() returns integer language sql as $$
  select count(*)::integer from (select id, estado, caduca_en, punto_referencia, destino_texto, hora_recogida, tipo, nota, cancelada_por, llegada_en
    from public.solicitudes where cliente_id = auth.uid() and (estado = 'abierta' or estado = 'asignada' and recogida_en > now() - interval '12 hours')) x;
$$;
create function pg_temp.avisos(canal text, quien text) returns text language sql security definer as $$
  select coalesce(string_agg(event || '=' || n, ' ' order by event), 'ninguno') from (
    select m.event, count(*) as n from realtime.messages m where m.topic = canal || ':' || pg_temp.id(quien) group by m.event) x;
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- c1 a c3 clientes · a1 y a2 conductores con la app nueva · a3 con la instalada · a4 con la nueva, que no los quiere
insert into auth.users (id, email) select pg_temp.id(s), 'domi-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'c3', 'a1', 'a2', 'a3', 'a4']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), 'Domi ' || s, case when s like 'a%' then 'conductor' else 'cliente' end::public.rol_usuario, 'Domilandia', '+53 5 945 000' || n,
       s like 'a%', extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), now()
from unnest(array['c1', 'c2', 'c3', 'a1', 'a2', 'a3', 'a4']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P94500' || right(s, 1), 'Roja' from unnest(array['a1', 'a2', 'a3', 'a4']) s;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.funciones set encendida = false, valores = '{}', desde_version = '0.3.0' where clave = 'domicilio';
set local role authenticated;
do $$ begin
  perform pg_temp.abre(s, case s when 'a3' then '0.2.0' else '0.3.0' end) from unnest(array['c1', 'c2', 'c3', 'a1', 'a2', 'a3', 'a4']) s;
  perform pg_temp.base(format('update public.perfiles set disponible = true where id = %L', pg_temp.id(s))) from unnest(array['a1', 'a2', 'a3', 'a4']) s;
end $$;

-- 1. Apagada: PT410 en todo lo nuevo, y un viaje se pide igual. Encendida, PT410 a la app que no la entiende. Nadie de fuera entra.
do $$
declare orden text;
begin
  foreach orden in array array['select pg_temp.pide(''01'')', 'select public.domicilio_listas()', 'select public.acepto_domicilios(false)'] loop
    perform pg_temp.soy(case when orden like '%acepto%' then 'a1' else 'c1' end);
    perform pg_temp.falla(orden, 'PT410', 'domicilio');
  end loop;
  perform pg_temp.soy('c1');
  perform public.pedir_viaje(pg_temp.ped('00'), 22.4, -79.95, 'Domilandia');
  perform public.cancelar_solicitud(pg_temp.ped('00'));
  assert pg_temp.cuenta('select count(*) from public.domicilios where solicitud_id::text like ''45000000%''') = 0;
  perform pg_temp.base('update public.funciones set encendida = true where clave = ''domicilio''');
  perform pg_temp.soy('a3');
  perform pg_temp.falla('select public.domicilio_listas()', 'PT410');
  perform pg_temp.falla('select public.acepto_domicilios(false)', 'PT410');
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select * from public.domicilios', '42501');
  perform pg_temp.falla('select privado.lleva_domicilios(auth.uid())', '42501');
  set local role anon;
  foreach orden in array array['pg_temp.pide(''01'')', 'public.domicilio_listas()', 'public.acepto_domicilios(true)', 'public.veo_domicilios()',
    'public.solicitudes_cercanas()'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
end $$;
set local role authenticated;

-- 2. Las listas salen de los ajustes, sin lo apagado y en su orden; si no cambiaron, vacías.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('c1');
  r := public.domicilio_listas();
  assert r #> '{tipos,0}' = '{"nombre": "Comida", "icono": "comida"}' and jsonb_array_length(r -> 'tipos') = 5, r::text;
  assert r -> 'tamanos' = '["Cabe en mochila", "Una caja", "No cabe en moto"]' and r #>> '{no_se_lleva,3,nombre}' = 'Animales vivos', r::text;
  assert public.domicilio_listas(r ->> 'v') is null, 'la misma no vuelve';
  perform set_config('prueba.listas', octet_length(r::text)::text, true);
  perform pg_temp.base($q$update public.funciones set valores = '{"dom_sin_tope": false, "dom_no_se_lleva": [], "dom_tipos": [
    {"nombre": "Paquete", "icono": "paquete", "orden": 2, "activa": true}, {"nombre": "Flores", "icono": "otros", "orden": 1, "activa": true},
    {"nombre": "Comida", "icono": "comida", "orden": 0, "activa": false}]}' where clave = 'domicilio'$q$);
  r := public.domicilio_listas(r ->> 'v');
  assert r -> 'tipos' = '[{"nombre": "Flores", "icono": "otros"}, {"nombre": "Paquete", "icono": "paquete"}]' and r -> 'no_se_lleva' = '[]', r::text;
end $$;

-- 3. Cada dato mal dice cuál es, y no queda nada a medias.
do $$
declare mal text[];
begin
  perform pg_temp.soy('c1');
  foreach mal slice 1 in array array[
    ['tipo', '{"tipo": "Comida"}'], ['tipo', '{"tipo": null}'], ['tamano', '{"tamano": "Un camión"}'], ['tamano', '{"tamano": null}'],
    ['recibe', '{"recibe": " "}'], ['recibe', '{"recibe": null}'], ['telefono', '{"telefono": "llámame"}'], ['telefono', '{"telefono": "1     2"}'],
    ['telefono', '{"telefono": null}'], ['cobro', '{"cobro": 5001}'], ['cobro', '{"cobro": -5}'], ['cobro', '{"cobro": 10.5}'],
    ['cobro', '{"cobro": "mucho"}'], ['paga', '{"paga": "otro"}'], ['paga', '{"paga": null}']] loop
    perform pg_temp.falla(format('select pg_temp.pide(''01'', %L)', mal[2]), '23514', mal[1]);
  end loop;
  perform pg_temp.falla(format('select pg_temp.pide(''01'', %L)', jsonb_build_object('recibe', repeat('a', 61))), '23514', 'recibe');
  perform pg_temp.falla(format('select pg_temp.pide(''01'', %L)', jsonb_build_object('cerca', repeat('a', 61))), '23514', 'cerca');
  perform pg_temp.falla(format('select public.pedir_domicilio(%L, 22.4, -79.95, ''Domilandia'', p_domicilio => pg_temp.datos())', pg_temp.ped('01')), '23514', 'destino');
  perform pg_temp.falla(format('select public.pedir_domicilio(%L, 22.4, -79.95, ''Domilandia'', null, null, 22.4, -79.95)', pg_temp.ped('01')), '23514');
  perform pg_temp.falla(format('select public.pedir_domicilio(%L, 22.4, -79.95, ''Domilandia'', null, null, 22.4, -79.95, p_domicilio => ''[]'')', pg_temp.ped('01')), '23514');
  perform pg_temp.base($q$update public.funciones set valores = valores || '{"dom_cobro_max": 0}' where clave = 'domicilio'$q$);
  perform pg_temp.falla($q$select pg_temp.pide('01', '{"cobro": 1}')$q$, '23514', 'cobro');
  perform pg_temp.base($q$update public.funciones set valores = '{}' where clave = 'domicilio'$q$);
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select pg_temp.pide(''01'')', '23514');
  assert pg_temp.cuenta('select count(*) from public.solicitudes where ciudad = ''Domilandia''') = 1, 'solo el viaje cancelado de antes';
end $$;

-- 4. El conductor elige. Pedir: cuenta a los que lo pueden ver (a1 y a2). Repetirlo no crea dos ni lo cambia, aunque se apague entre medias.
do $$
declare uno text;
begin
  perform pg_temp.soy('a4');
  perform public.acepto_domicilios(false), public.acepto_domicilios(false);
  perform pg_temp.falla('select public.acepto_domicilios(null)', '23514');
  assert pg_temp.abre('a4', '0.3.0') #> '{perfil,acepta_domicilios}' = 'false' and not pg_temp.abre('a1', '0.3.0') -> 'perfil' ? 'acepta_domicilios';
  perform pg_temp.soy('c2');
  perform pg_temp.falla('select public.acepto_domicilios(true)', '23514');

  perform pg_temp.soy('c1');
  uno := pg_temp.pide('01');
  assert (select r.conductores_cerca = 2 and r.caduca_en = now() + interval '30 minutes' and r.preferente_hasta is null
          from public.pedir_domicilio(pg_temp.ped('01'), 0, 0, 'x', p_domicilio => '{}') r), uno;
  perform pg_temp.base('update public.funciones set encendida = false where clave = ''domicilio''');
  assert pg_temp.pide('01', '{"cobro": 9}') = uno, 'repetido con la función ya apagada';
  assert pg_temp.cuenta('select count(*) from public.domicilios where solicitud_id::text like ''45000000%''') = 1 and pg_temp.cuenta(format('select cobro from public.domicilios where solicitud_id = %L', pg_temp.ped('01'))) = 1500;
  assert pg_temp.cuenta('select privado.en_marcha(''domicilio'')') = 1;
  -- Ni otro con ese id, ni un viaje con él, ni al revés.
  perform pg_temp.falla(format('select public.pedir_viaje(%L, 22.4, -79.95, ''Domilandia'')', pg_temp.ped('01')), 'PT409');
  perform pg_temp.falla('select pg_temp.pide(''00'')', 'PT409');
  perform pg_temp.soy('c2');
  perform pg_temp.falla('select pg_temp.pide(''01'')', 'PT409');
  perform pg_temp.falla('select pg_temp.pide(''02'')', 'PT410');
end $$;

-- 5. Antes de aceptar: con la función ya apagada se sigue viendo, porque estaba en marcha. Lo justo para decidir, sin nada de quien recibe.
-- Quien no los quiere y la app instalada, nada; y la instalada recibe lo mismo, letra por letra, que si no existiera.
do $$
declare f jsonb; antes text; un_viaje integer;
begin
  perform pg_temp.soy('a1');
  f := pg_temp.lista() -> 0;
  assert f -> 'domicilio' = '{"tipo": "Paquete", "icono": "paquete", "tamano": "Una caja", "cobro": 1500, "paga": "manda", "cerca": "Calle Colón"}', f::text;
  assert f -> 'nota' = 'null' and f ->> 'referencia' = 'Domilandia' and f -> 'destino' = 'null', f::text;
  assert (f -> 'destino_lat', f -> 'destino_lon') = (select to_jsonb(round(extensions.st_y(g)::numeric, 4)), to_jsonb(round(extensions.st_x(g)::numeric, 4))
    from (select extensions.st_snaptogrid(extensions.st_setsrid(extensions.st_makepoint(-79.96123, 22.41234), 4326), 0.0015) as g) x), f::text;
  assert f::text !~ 'Marta|000 4500|Colón 118|zapatos|Frente', f::text;
  assert pg_temp.abre('a1', '0.3.0') #> '{solicitudes,filas,0,domicilio}' = f -> 'domicilio', 'y al abrir';
  perform pg_temp.soy('a4');
  assert pg_temp.lista()::text = '[]';
  perform pg_temp.falla(format('select public.enviar_oferta(%L, %L, 100, ''CUP'')', pg_temp.ped('f9'), pg_temp.ped('01')), 'PT404');
  foreach antes in array array['0.1.0', '0.2.0'] loop
    assert pg_temp.abre('a3', antes) #> '{solicitudes,filas}' = '[]' and pg_temp.lista()::text = '[]', antes;
  end loop;
  perform pg_temp.falla(format('select public.enviar_oferta(%L, %L, 100, ''CUP'')', pg_temp.ped('f9'), pg_temp.ped('01')), 'PT404');
  -- Con un viaje normal en la lista. En Actions se compara además con las funciones de antes, que simultaneas.sh guarda.
  perform pg_temp.soy('c3');
  perform public.pedir_viaje(pg_temp.ped('03'), 22.4, -79.95, 'Domilandia', 'La esquina', 'Hospital', 22.41, -79.96, null, 'moto', 'Con maleta');
  perform pg_temp.soy('a3');
  f := pg_temp.lista();
  assert jsonb_array_length(f) = 1 and f #> '{0,destino}' = 'null' and f #> '{0,domicilio}' = 'null', f::text;
  if to_regprocedure('public.solicitudes_cercanas_de_antes()') is not null then
    execute 'select json_agg(s)::text from public.solicitudes_cercanas_de_antes() s where s.id = $1' into antes using pg_temp.ped('03');
    -- Las mismas claves y lo mismo dentro, menos lo que escribió el cliente (76_viaje_seguro.sql).
    assert antes <> '' and (f -> 0) - array['domicilio', 'referencia', 'destino', 'nota'] = (antes::jsonb -> 0) - array['referencia', 'destino', 'nota'], 'antes: ' || antes;
  end if;
  select octet_length(row_to_json(s)::text) into un_viaje from public.solicitudes_cercanas() s;
  perform pg_temp.soy('a1');
  perform set_config('prueba.lista', format('un viaje %s, un domicilio %s', un_viaje, octet_length(row_to_json(s)::text)), true)
  from public.solicitudes_cercanas() s where s.domicilio is not null;
end $$;

-- 6. Ofertar es lo de siempre. A la app instalada del cliente no le llega el aviso.
do $$
begin
  perform pg_temp.soy('a1');
  perform public.enviar_oferta(pg_temp.ped('f1'), pg_temp.ped('01'), 300, 'CUP', 8), public.enviar_oferta(pg_temp.ped('f1'), pg_temp.ped('01'), 300, 'CUP', 8);
  assert pg_temp.avisos('cliente', 'c1') = 'ofertas=1', pg_temp.avisos('cliente', 'c1');
  perform pg_temp.abre('c1', '0.2.0'), pg_temp.soy('a2');
  perform public.enviar_oferta(pg_temp.ped('f2'), pg_temp.ped('01'), 250, 'CUP', 9);
  assert pg_temp.avisos('cliente', 'c1') = 'ofertas=1', pg_temp.avisos('cliente', 'c1');
end $$;

-- 7. Quien lo pidió vuelve a una app instalada: no lo ve como un viaje, y al pedir otro se le dice por qué no puede. Al actualizar, ahí está.
do $$
declare version text; dijo text; f jsonb;
begin
  foreach version in array array['0.1.0', '0.2.0'] loop
    f := pg_temp.abre('c1', version);
    assert not f ? 'solicitud' and f #>> '{perfil,nombre}' = 'Domi c1', f::text;
    assert pg_temp.en_curso() = 0 and public.mis_viajes() -> 'viajes' = '[]', version;
    dijo := pg_temp.falla(format('select public.pedir_viaje(%L, 22.4, -79.95, ''Domilandia'')', pg_temp.ped('04')), 'PT409');
    assert dijo like '%actualízala%', dijo;
  end loop;
  f := pg_temp.abre('c1', '0.3.0') -> 'solicitud';
  assert pg_temp.en_curso() = 1 and f ->> 'nota' = 'Dos pares de zapatos', f::text;
  assert f -> 'domicilio' = '{"tipo": "Paquete", "icono": "paquete", "tamano": "Una caja", "cobro": 1500, "paga": "manda",
    "recibe": "Marta Inventada", "telefono": "+53 5 000 4500"}', f::text;
  assert (select public.domicilio(s) from public.solicitudes s where s.id = pg_temp.ped('01')) = f -> 'domicilio', 'también desde la tabla';
  dijo := pg_temp.falla(format('select public.pedir_viaje(%L, 22.4, -79.95, ''Domilandia'')', pg_temp.ped('04')), 'PT409');
  assert dijo like 'Ya tienes un domicilio%', dijo;
  assert not pg_temp.abre('c3', '0.3.0') -> 'solicitud' ? 'domicilio', 'un viaje no gasta nada de más';
end $$;

-- 8. Las ofertas y aceptar. No se acepta a quien ya no podría ver lo que lleva. Con el viaje aceptado, y solo entonces, todo lo de quien recibe.
do $$
declare v record; f jsonb; quien text;
begin
  perform pg_temp.abre('a2', '0.2.0'), pg_temp.soy('c1');
  assert (select array_agg(o.id) from public.ofertas_recibidas(pg_temp.ped('01')) o) = array[pg_temp.ped('f1')];
  perform pg_temp.falla(format('select public.aceptar_oferta(%L)', pg_temp.ped('f2')), 'PT409');
  select * into v from public.aceptar_oferta(pg_temp.ped('f1'));
  assert v.nombre = 'Domi a1' and v.domicilio ->> 'recibe' = 'Marta Inventada', v::text;
  assert pg_temp.avisos('conductor', 'a1') = 'viaje=1', pg_temp.avisos('conductor', 'a1');
  perform pg_temp.soy('a1');
  select * into strict v from public.viaje_actual();
  assert v.destino = 'Calle Colón 118' and v.destino_lat = 22.41234 and v.nombre = 'Domi c1' and v.telefono = '+53 5 945 0001', v::text;
  assert v.domicilio = '{"tipo": "Paquete", "icono": "paquete", "tamano": "Una caja", "cobro": 1500, "paga": "manda",
    "recibe": "Marta Inventada", "telefono": "+53 5 000 4500"}', v::text;
  perform set_config('prueba.viaje', octet_length(row_to_json(v)::text)::text, true);
  -- Quien ofertó y no salió elegido, y los demás, nada.
  foreach quien in array array['a2', 'a4', 'c2'] loop
    perform pg_temp.abre(quien, '0.3.0');
    assert not exists (select 1 from public.viaje_actual()) and pg_temp.lista()::text !~ 'Marta|Colón', quien;
    assert public.domicilio(jsonb_populate_record(null::public.solicitudes, jsonb_build_object('id', pg_temp.ped('01'), 'cliente_id', pg_temp.id(quien),
      'es_domicilio', true))) is null, 'con una fila inventada tampoco';
  end loop;
  -- El conductor vuelve a la app instalada: lo acordado sigue ahí y le avisa (77_limites.sql), y lo demás le sigue funcionando.
  f := pg_temp.abre('a1', '0.2.0');
  assert f #>> '{viajes,0,id}' = pg_temp.ped('01')::text and jsonb_array_length(f #> '{solicitudes,filas}') = 1, f::text;
  assert exists (select 1 from public.viaje_actual());
  perform public.enviar_posicion(22.4, -79.95);
  perform pg_temp.soy('c1');
  perform public.cancelar_solicitud(pg_temp.ped('01'));
  assert pg_temp.avisos('conductor', 'a1') = 'viaje=2' and pg_temp.avisos('cliente', 'c1') like '%posicion=1%', pg_temp.avisos('cliente', 'c1');
  -- Cancelado: el conductor ya no recibe los datos, tampoco al actualizar, y no sale en su archivo de la app instalada.
  assert public.mis_viajes() #>> '{viajes,0,id}' = pg_temp.ped('01')::text;
  perform pg_temp.soy('a1');
  assert public.mis_viajes() -> 'viajes' = '[]' and not exists (select 1 from public.viaje_contacto(pg_temp.ped('01')));
  perform pg_temp.abre('a1', '0.3.0');
  assert not exists (select 1 from public.viaje_actual());
  assert pg_temp.cuenta('select privado.en_marcha(''domicilio'')') = 0;
end $$;

-- 9. Pedírselo a un conductor concreto: a quien no los lleva no se le guarda el turno ni se le avisa, y sale para todos.
do $$
declare quien text; ficha text; hasta timestamptz;
begin
  perform pg_temp.base('update public.funciones set encendida = true where clave = ''domicilio''');
  foreach quien in array array['a3', 'a4', 'a2'] loop
    perform pg_temp.soy(quien);
    ficha := public.activar_ficha(true);
    perform pg_temp.soy('c2');
    select r.preferente_hasta into hasta from public.pedir_domicilio(pg_temp.ped('1' || right(quien, 1)), 22.4, -79.95, 'Domilandia', null, null, 22.4, -79.95,
      p_ficha => ficha, p_domicilio => pg_temp.datos() - 'cobro' - 'cerca') r;
    assert (hasta is not null) = (quien = 'a2') and pg_temp.avisos('conductor', quien) = case quien when 'a2' then 'pedido=1' else 'ninguno' end, quien;
    if quien = 'a2' then
      perform pg_temp.soy('a2');
      assert pg_temp.lista() -> 0 ->> 'para_ti' = 'true'
        and (pg_temp.lista() #> '{0,domicilio}')::jsonb = '{"tipo": "Paquete", "icono": "paquete", "tamano": "Una caja", "paga": "manda"}', pg_temp.lista()::text;
      perform pg_temp.soy('c2');
    end if;
    perform public.cancelar_solicitud(pg_temp.ped('1' || right(quien, 1)));
  end loop;
end $$;

-- 10. De 20 en 20, mezclados con viajes, sin repetir ni saltar aunque se cierre la fila por la que se iba. La app instalada, sus 30 y sin domicilios.
reset role;
insert into auth.users (id) select ('00000000-0000-0000-0000-000000451' || lpad(n::text, 3, '0'))::uuid from generate_series(1, 70) n;
insert into public.perfiles (id, nombre, rol, ciudad) select u.id, 'Página', 'cliente', 'Domilandia' from auth.users u where u.id::text like '00000000-0000-0000-0000-000000451%';
insert into public.solicitudes (id, cliente_id, origen, ciudad, es_domicilio, creada_en)
select p.id, p.id, extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), 'Domilandia', right(p.id::text, 1) in ('1', '2', '3'),
       now() - make_interval(secs => right(p.id::text, 1)::integer)
from public.perfiles p where p.nombre = 'Página' and p.ciudad = 'Domilandia';
insert into public.domicilios (solicitud_id, tipo, icono, tamano, paga) select s.id, 'Otro', 'otros', 'Una caja', 'recibe' from public.solicitudes s
where s.es_domicilio and s.id::text like '00000000-0000-0000-0000-000000451%';
set local role authenticated;
do $$
declare vistas uuid[] := '{}'; pagina uuid[]; paginas integer := 0;
begin
  perform pg_temp.soy('a1');
  loop
    select array_agg((x ->> 'id')::uuid order by n) into pagina from json_array_elements(pg_temp.lista(vistas[cardinality(vistas)])) with ordinality t(x, n);
    exit when pagina is null;
    assert cardinality(pagina) <= 20;
    vistas := vistas || pagina;
    paginas := paginas + 1;
    if paginas = 1 then
      perform pg_temp.base(format('update public.solicitudes set estado = ''cancelada'', cancelada_por = ''cliente'' where id = %L', pagina[20]));
    end if;
  end loop;
  -- Las 70 y el viaje de c3.
  assert paginas = 4 and cardinality(vistas) = 71 and (select count(distinct v) from unnest(vistas) v) = 71, format('%s %s', paginas, cardinality(vistas));
  assert pg_temp.lista(gen_random_uuid())::text = '[]';
  perform pg_temp.soy('a3');
  assert (select count(*) = 30 and count(s.domicilio) = 0 from public.solicitudes_cercanas() s);
end $$;

-- 11. Cambiar los ajustes no toca lo pedido, y borrar el pedido se lleva los datos de quien recibe.
do $$
begin
  perform pg_temp.soy('c2');
  perform pg_temp.pide('20');
  perform pg_temp.base($q$update public.funciones set valores = '{"dom_cobro_max": 0, "dom_tamanos": ["Uno", "Dos"]}' where clave = 'domicilio'$q$);
  assert pg_temp.abre('c2', '0.3.0') #> '{solicitud,domicilio}' @> '{"tamano": "Una caja", "cobro": 1500}';
  perform pg_temp.base(format('delete from public.solicitudes where id = %L', pg_temp.ped('20')));
  assert pg_temp.cuenta(format('select count(*) from public.domicilios where solicitud_id = %L', pg_temp.ped('20'))) = 0;
end $$;
reset role;

select format('listas %s; cada fila: %s; viaje aceptado %s', current_setting('prueba.listas'), current_setting('prueba.lista'), current_setting('prueba.viaje')) as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 45 domicilios'
