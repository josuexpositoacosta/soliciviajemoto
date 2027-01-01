-- Pruebas de 20270101130000_viaje_seguro.sql (docs/08-tareas.md, N1). Cada caso empieza de cero y se deshace; al final se dicen todos los que
-- no cumplen. Nada sale de verdad: pg_net espera a confirmar. Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000760' || quien)::uuid $$;
create function pg_temp.cosa(cual text) returns uuid language sql as $$ select md5('0760' || cual)::uuid $$;
-- Como la app, con esa cuenta. base(): otra vez quien lo ve todo.
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('role', 'authenticated', true), set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
$$;
create function pg_temp.base() returns void language sql as $$ select set_config('role', 'none', true) $$;
create function pg_temp.falla(orden text, codigo text, detalle text default null, pista text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text; la_pista text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail, la_pista = pg_exception_hint, dijo = message_text;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle) and (pista is null or pista = la_pista),
    format('esperaba %s %s %s y hubo %s %s %s (%s)', codigo, detalle, pista, hubo, el_detalle, la_pista, dijo);
end $$;
create function pg_temp.pedir(cual text, quien text, hora timestamptz default null) returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.pedir_viaje(pg_temp.cosa(cual), 22.4, -79.95, 'Segurilandia', 'Portón verde, apto 3', 'Casa de la esquina, piso 2', 22.43, -79.95, hora, null,
    'Silbar dos veces');
end $$;
create function pg_temp.ofertar(cual text, quien text) returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.enviar_oferta(pg_temp.cosa('precio ' || cual || quien), pg_temp.cosa(cual), 300, 'CUP', 5);
end $$;
create function pg_temp.acordar(cual text, cliente text, conductor text, hora timestamptz default null) returns void language plpgsql as $$
begin
  perform pg_temp.pedir(cual, cliente, hora), pg_temp.ofertar(cual, conductor), pg_temp.soy(cliente);
  perform public.aceptar_oferta(pg_temp.cosa('precio ' || cual || conductor));
end $$;
-- Lo que se iba a mandar por Firebase desde la última vez que se miró.
create temp table visto (id bigint);
create function pg_temp.sale() returns text language plpgsql security definer as $$
declare r text;
begin
  select coalesce(string_agg((convert_from(q.body, 'UTF8')::jsonb ->> 'tipo') || ':' || right(convert_from(q.body, 'UTF8')::jsonb #>> '{codigos,0}', 2), ' ' order by q.id), '') into r
  from net.http_request_queue q where q.url = 'https://prueba-0760.test/' and q.id not in (select v.id from visto v);
  insert into visto select q.id from net.http_request_queue q where q.url = 'https://prueba-0760.test/';
  return r;
end $$;
create temp table mal (caso text, dijo text);
create function pg_temp.caso(nombre text, cuerpo text) returns void language plpgsql as $$
declare dijo text;
begin
  begin
    execute format('do $hacer$ declare r jsonb; v record; begin %s raise exception using errcode = ''OK000''; end $hacer$', cuerpo);
  exception when sqlstate 'OK000' then
    return;
  when others or assert_failure then
    dijo := sqlerrm;
  end;
  raise warning '✘ caso %: %', nombre, dijo;
  insert into mal values (nombre, dijo);
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- c1 y c2 clientes · a1 y a2 conductores
insert into auth.users (id, email) select pg_temp.id(s), 'seguro-0760-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'a1', 'a2']) s;
insert into auth.sessions (id, user_id) select pg_temp.cosa('sesion ' || s), pg_temp.id(s) from unnest(array['c1', 'a1']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), 'Seguro ' || s, case when s like 'a%' then 'conductor' else 'cliente' end::public.rol_usuario, 'Segurilandia', '+53 5 976 000' || n,
       s like 'a%', 'SRID=4326;POINT(-79.95 22.4)', now()
from unnest(array['c1', 'c2', 'a1', 'a2']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P97600' || right(s, 1), 'Roja' from unnest(array['a1', 'a2']) s;
insert into public.dispositivos (usuario_id, instalacion_id, version_app)
select pg_temp.id(s), 'seguro-0760-' || s, '0.3.0' from unnest(array['c1', 'c2', 'a1', 'a2']) s;
insert into public.licencias (usuario_id, hasta) select pg_temp.id(s), now() + interval '30 days' from unnest(array['c1', 'c2', 'a1', 'a2']) s on conflict do nothing;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.perfiles set disponible = true where ciudad = 'Segurilandia' and rol = 'conductor';
update public.funciones set encendida = true, valores = '{}' where clave = 'avisos';
update public.funciones set valores = '{}' where clave in ('acuerdos', 'limpieza');
insert into privado.codigos_aviso (sesion, usuario_id, codigo) select pg_temp.cosa('sesion ' || s), pg_temp.id(s), 'codigo-de-prueba-0760-' || s from unnest(array['c1', 'a1']) s;
delete from vault.secrets where name in ('avisos_url', 'avisos_clave');
select vault.create_secret('https://prueba-0760.test/', 'avisos_url'), vault.create_secret('clave-de-prueba', 'avisos_clave') \g /dev/null

-- ---------------------------------------------------------------------------------------------
-- 1. Cancelan con la app del otro cerrada
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('1, cancela el cliente', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.sale();
  perform public.cancelar_solicitud(pg_temp.cosa('p'));
  assert pg_temp.sale() = 'cancelado:a1', 'el conductor no se entera';
  perform public.cancelar_solicitud(pg_temp.cosa('p'));
  assert pg_temp.sale() = '', 'repetirlo no avisa otra vez';
$$);
select pg_temp.caso('1, cancela el conductor', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.sale(), pg_temp.soy('a1');
  perform public.cancelar_viaje(pg_temp.cosa('p'));
  assert pg_temp.sale() = 'cancelado:c1', 'el cliente no se entera';
  perform public.cancelar_viaje(pg_temp.cosa('p'));
  assert pg_temp.sale() = '', 'repetirlo no avisa otra vez';
$$);
select pg_temp.caso('1, sin conductor o quitado en control, nada', $$
  perform pg_temp.pedir('p', 'c1'), pg_temp.ofertar('p', 'a1'), pg_temp.sale(), pg_temp.soy('c1');
  perform public.cancelar_solicitud(pg_temp.cosa('p'));
  assert pg_temp.sale() = '', 'aún no era de nadie';
  perform pg_temp.acordar('q', 'c1', 'a1'), pg_temp.base();
  update public.funciones set valores = '{"avi_cancelado": false}' where clave = 'avisos';
  perform pg_temp.sale(), pg_temp.soy('c1');
  perform public.cancelar_solicitud(pg_temp.cosa('q'));
  assert pg_temp.sale() = '', 'quitado';
$$);
select pg_temp.caso('1, la posición dice si su viaje sigue', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.soy('a1');
  assert public.enviar_posicion(22.4, -79.95, false, array[pg_temp.cosa('p')]) is null, 'sigue: no viaja nada';
  assert public.enviar_posicion(22.4, -79.95, false, null) is null and public.enviar_posicion(22.4, -79.95, false) is null;
  perform public.enviar_posicion(22.4, -79.95);
  perform pg_temp.soy('c1');
  perform public.cancelar_solicitud(pg_temp.cosa('p'));
  perform pg_temp.soy('a1');
  r := public.enviar_posicion(22.41, -79.95, null, array[pg_temp.cosa('p')]);
  assert r = jsonb_build_object('cerrados', jsonb_build_array(pg_temp.cosa('p'))), r::text;
  -- De otro, o inventado: lo mismo, sin decir si existe.
  perform pg_temp.acordar('q', 'c2', 'a2'), pg_temp.soy('a1');
  r := public.enviar_posicion(22.4, -79.95, false, array[pg_temp.cosa('q'), pg_temp.cosa('no existe')]);
  assert r = jsonb_build_object('cerrados', jsonb_build_array(pg_temp.cosa('q'), pg_temp.cosa('no existe'))), r::text;
  perform pg_temp.base();
  assert (select extensions.st_y(p.ubicacion::extensions.geometry) = 22.4 and p.ubicacion_en = now() from public.perfiles p where p.id = pg_temp.id('a1')), 'y la guarda';
  assert not has_function_privilege('anon', 'public.enviar_posicion(double precision, double precision, boolean, uuid[])', 'execute');
$$);

-- ---------------------------------------------------------------------------------------------
-- 2 y 11. Varios viajes acordados, todos a la vista y con tope
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('2, al abrir salen todos', $$
  perform pg_temp.acordar('pronto', 'c1', 'a1', now() + interval '2 hours');
  r := public.abrir_app('seguro-0760-c1', null, '0.3.0');
  assert r #>> '{solicitud,id}' = pg_temp.cosa('pronto')::text and not r ? 'acordados', 'con uno, lo de siempre: ' || r;
  perform pg_temp.acordar('mañana', 'c1', 'a1', now() + interval '1 day');
  r := public.abrir_app('seguro-0760-c1', null, '0.3.0');
  assert r::text like '%' || pg_temp.cosa('pronto') || '%', 'falta uno de los dos';
  assert r #>> '{solicitud,id}' = pg_temp.cosa('pronto')::text, 'la app instalada enseña el que toca antes';
  assert jsonb_array_length(r -> 'acordados') = 1 and r #>> '{acordados,0,id}' = pg_temp.cosa('mañana')::text, r::text;
  assert (select array_agg(k order by k) from jsonb_object_keys(r -> 'solicitud') k) = (select array_agg(k order by k) from jsonb_object_keys(r #> '{acordados,0}') k), 'con lo mismo dentro';
  assert (select array_agg(x.id) from public.viaje_actual() x) = array[pg_temp.cosa('pronto'), pg_temp.cosa('mañana')];
  -- Uno sin conductor caduca en media hora: va delante, como siempre.
  perform pg_temp.pedir('abierto', 'c1');
  r := public.abrir_app('seguro-0760-c1', null, '0.3.0');
  assert r #>> '{solicitud,id}' = pg_temp.cosa('abierto')::text and jsonb_array_length(r -> 'acordados') = 2, r::text;
  perform pg_temp.soy('c2');
  assert not public.abrir_app('seguro-0760-c2', null, '0.3.0') ?| array['solicitud', 'acordados'], 'los de otro, no';
$$);
select pg_temp.caso('2, uno de antes sin terminar no tapa el de ahora', $$
  perform pg_temp.acordar('viejo', 'c1', 'a1'), pg_temp.base();
  update public.solicitudes set recogida_en = now() - interval '3 hours' where id = pg_temp.cosa('viejo');
  perform pg_temp.acordar('nuevo', 'c1', 'a2');
  r := public.abrir_app('seguro-0760-c1', null, '0.3.0');
  assert r #>> '{solicitud,id}' = pg_temp.cosa('nuevo')::text and r #>> '{acordados,0,id}' = pg_temp.cosa('viejo')::text, r::text;
$$);
select pg_temp.caso('11, el tope', $$
  for n in 1..3 loop
    perform pg_temp.acordar('p' || n, 'c1', 'a1', now() + make_interval(hours => 2 * n));
  end loop;
  perform pg_temp.falla($q$select pg_temp.pedir('p4', 'c1')$q$, 'PT409', 'tope_acordados');
  -- Repetir lo que ya entró contesta igual.
  perform pg_temp.soy('c1');
  assert (select x.estado from public.aceptar_oferta(pg_temp.cosa('precio p3a1')) x) = 'asignada';
  perform public.terminar_viaje(pg_temp.cosa('p1'));
  perform pg_temp.pedir('p4', 'c1'), pg_temp.ofertar('p4', 'a2');
  -- Lo baja un administrador con ese pedido ya abierto: manda el momento de aceptar.
  perform pg_temp.base();
  update public.funciones set valores = '{"acu_maximo": 2}' where clave = 'acuerdos';
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.aceptar_oferta(%L)', pg_temp.cosa('precio p4a2')), 'PT409', 'tope_acordados');
  -- Uno olvidado no le deja sin pedir.
  perform pg_temp.base();
  update public.solicitudes set recogida_en = now() - interval '13 hours' where id = pg_temp.cosa('p2');
  perform pg_temp.soy('c1');
  assert (select x.estado from public.aceptar_oferta(pg_temp.cosa('precio p4a2')) x) = 'asignada';
$$);
select pg_temp.caso('11, lo que no puede terminar ni cancelar no cuenta', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.base();
  update public.funciones set valores = '{"acu_maximo": 1}' where clave = 'acuerdos';
  update public.funciones set desde_version = '0.3.0' where clave = 'domicilio';
  update public.solicitudes set es_domicilio = true where id = pg_temp.cosa('p');
  insert into public.domicilios (solicitud_id, tipo, icono, tamano, paga) values (pg_temp.cosa('p'), 'Paquete', 'paquete', 'Una caja', 'manda');
  perform pg_temp.falla($q$select pg_temp.pedir('q', 'c1')$q$, 'PT409', 'tope_acordados');
  perform pg_temp.base();
  update public.domicilios set recogido_en = now() where solicitud_id = pg_temp.cosa('p');
  perform privado.exigir_sitio(pg_temp.id('c1'));
  update public.domicilios set recogido_en = null where solicitud_id = pg_temp.cosa('p');
  update public.dispositivos set version_app = '0.1.0' where usuario_id = pg_temp.id('c1');
  perform pg_temp.pedir('q', 'c1');
$$);

-- ---------------------------------------------------------------------------------------------
-- 3. Pasar a cliente con algo en marcha
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('3, con un viaje o un domicilio', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.soy('a1');
  perform pg_temp.falla('select public.completar_registro(''cliente'')', '23514', 'viaje');
  perform public.completar_registro('conductor', '+53 5 976 0003', true, 'Suzuki', 'P976001', 'Roja', 'moto', 1);
  perform pg_temp.base();
  update public.solicitudes set es_domicilio = true where id = pg_temp.cosa('p');
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.completar_registro(''cliente'')', '23514', 'domicilio');
  perform pg_temp.base();
  update public.solicitudes set es_domicilio = false, recogida_en = now() - interval '13 hours' where id = pg_temp.cosa('p');
  perform pg_temp.soy('a1');
  assert (public.completar_registro('cliente')).rol = 'cliente', 'uno olvidado no le atrapa';
$$);
select pg_temp.caso('3, con una ayuda', $$
  insert into public.auxilios (id, conductor_id, tipo, icono, pago, punto, estado, caduca_en, ayuda_id, voy_en)
  values (pg_temp.cosa('x'), pg_temp.id('a1'), 'Goma', 'goma', false, 'SRID=4326;POINT(-79.95 22.4)', 'en_camino', now() + interval '1 hour', pg_temp.id('a2'), now());
  perform pg_temp.soy('a2'), pg_temp.falla('select public.completar_registro(''cliente'')', '23514', 'ayuda');
  perform pg_temp.soy('a1'), pg_temp.falla('select public.completar_registro(''cliente'')', '23514', 'ayuda');
  perform pg_temp.base();
  update public.auxilios set estado = 'terminado', cerrado_en = now() where id = pg_temp.cosa('x');
  perform pg_temp.soy('a1');
  assert (public.completar_registro('cliente')).rol = 'cliente';
$$);

-- ---------------------------------------------------------------------------------------------
-- 4. Quién llevó a quién, al borrar la cuenta
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('4, borra el conductor', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.base();
  update public.vehiculos set chapa = 'P976999' where conductor_id = pg_temp.id('a1');
  perform pg_temp.soy('a1');
  perform public.terminar_viaje(pg_temp.cosa('p')), public.borrar_mi_cuenta();
  perform pg_temp.base();
  select * into strict v from privado.rastro_viajes t where t.solicitud_id = pg_temp.cosa('p');
  assert (v.conductor_nombre, v.conductor_telefono, v.conductor_chapa, v.cliente_nombre, v.cliente_telefono, v.estado::text, v.fecha, v.borrada_en)
    = ('Seguro a1', '+53 5 976 0003', 'P976001', 'Seguro c1', '+53 5 976 0001', 'completada', now(), now()), v::text;
  assert not exists (select 1 from privado.viajes_acordados), 'la copia del viaje se va con la cuenta';
  perform pg_temp.soy('c1');
  assert public.mis_viajes()::text !~ 'Seguro|P976', 'ninguna app lo enseña';
  perform pg_temp.falla('select * from privado.rastro_viajes', '42501');
$$);
select pg_temp.caso('4, borra el cliente y después el conductor', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.soy('a1');
  perform public.cancelar_viaje(pg_temp.cosa('p'));
  perform pg_temp.pedir('q', 'c1'), pg_temp.soy('c1');
  perform public.borrar_mi_cuenta();
  perform pg_temp.soy('a1');
  perform public.borrar_mi_cuenta();
  perform pg_temp.base();
  select * into strict v from privado.rastro_viajes;
  assert (v.solicitud_id, v.conductor_nombre, v.cliente_nombre, v.estado::text) = (pg_temp.cosa('p'), 'Seguro a1', 'Seguro c1', 'cancelada'), v::text;
$$);
select pg_temp.caso('4, se borra solo y nadie lo lee', $$
  declare tarea text := (select j.command from cron.job j where j.jobname = 'olvidar-rastro' and j.active); begin
  assert (select pg_get_functiondef('privado.olvidar_lo_demas(integer)'::regprocedure)) !~ 'lim_rastro', 'en su propia tarea: no depende de las demás';
  insert into privado.rastro_viajes (solicitud_id, estado, fecha, borrada_en) values
    (pg_temp.cosa('pasado'), 'completada', now(), now() - interval '91 days'), (pg_temp.cosa('dentro'), 'completada', now(), now() - interval '89 days');
  execute tarea;
  assert (select array_agg(t.solicitud_id) from privado.rastro_viajes t) = array[pg_temp.cosa('dentro')], 'a los 90 días';
  update public.funciones set valores = '{"lim_rastro_dias": 30}' where clave = 'limpieza';
  execute tarea;
  assert not exists (select 1 from privado.rastro_viajes), 'el plazo se cambia desde control';
  assert not has_table_privilege('anon', 'privado.rastro_viajes', 'select') and not has_table_privilege('authenticated', 'privado.rastro_viajes', 'select')
    and (select c.relrowsecurity from pg_class c where c.oid = 'privado.rastro_viajes'::regclass);
  r := (select jsonb_agg(p.oid::regprocedure::text order by p.proname) from pg_proc p where p.prosrc ~ 'rastro_viajes');
  assert r = '["privado.dejar_rastro(uuid)", "privado.reglas_limpieza()"]', 'nadie más la nombra: ' || r;
  assert not has_function_privilege('authenticated', 'privado.dejar_rastro(uuid)', 'execute');
  end;
$$);

-- ---------------------------------------------------------------------------------------------
-- 5. El viaje enseña los datos con que se acordó
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('5, cambia sus datos a mitad', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.soy('a1');
  perform public.completar_registro('conductor', '+53 5 976 0099', true, 'Jawa', 'P976099', 'Azul', 'auto', 1);
  perform pg_temp.base();
  update public.perfiles set nombre = 'Otro nombre' where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  select * into strict v from public.viaje_actual();
  assert (v.nombre, v.tipo::text, v.marca, v.chapa, v.color) = ('Seguro a1', 'moto', 'Suzuki', 'P976001', 'Roja'), v::text;
  assert v.telefono = '+53 5 976 0099', 'el teléfono, el de ahora: ' || v::text;
  perform pg_temp.base();
  update public.perfiles set telefono_visible = false where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  assert (select x.telefono from public.viaje_actual() x) = '+53 5 976 0003', 'si no enseña ninguno, el del acuerdo';
  perform pg_temp.base();
  update public.perfiles set telefono_visible = true where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  perform public.terminar_viaje(pg_temp.cosa('p'));
  select * into strict v from public.viaje_contacto(pg_temp.cosa('p'));
  assert (v.telefono, v.tipo::text, v.marca, v.chapa, v.color) = ('+53 5 976 0099', 'moto', 'Suzuki', 'P976001', 'Roja'), v::text;
  assert public.mis_viajes() #>> '{viajes,0,nombre}' = 'Seguro a1', public.mis_viajes()::text;
  -- El conductor sigue viendo a su cliente.
  perform pg_temp.soy('a1');
  assert public.mis_viajes() #>> '{viajes,0,nombre}' = 'Seguro c1', public.mis_viajes()::text;
  perform pg_temp.base();
  update public.perfiles set ficha_chapa = false where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  assert (select x.chapa is null from public.viaje_contacto(pg_temp.cosa('p')) x), 'lo que oculta hoy, en los ya hechos, no sale';
$$);
select pg_temp.caso('5, uno de antes, sin copia', $$
  perform pg_temp.acordar('p', 'c1', 'a1'), pg_temp.base();
  delete from privado.viajes_acordados;
  perform pg_temp.soy('c1');
  select * into strict v from public.viaje_actual();
  assert (v.nombre, v.telefono, v.chapa) = ('Seguro a1', '+53 5 976 0003', 'P976001'), v::text;
  perform pg_temp.falla('select * from privado.viajes_acordados', '42501');
$$);

-- ---------------------------------------------------------------------------------------------
-- 7. Lo escrito a mano, solo al elegido
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('7, antes de aceptar', $$
  perform pg_temp.pedir('p', 'c1'), pg_temp.soy('a1');
  select * into strict v from public.solicitudes_cercanas();
  assert v::text !~ 'Portón|apto|esquina|piso|Silbar', 'sale lo escrito a mano';
  assert v.referencia = 'Segurilandia' and v.destino is null and v.nota is null, v::text;
  assert v.distancia_m is not null and num_nulls(v.lat, v.lon, v.destino_lat, v.destino_lon) = 0, 'con qué decidir el precio: ' || v::text;
  assert public.abrir_app('seguro-0760-a1', null, '0.3.0') ->> 'solicitudes' !~ 'Portón|apto|esquina|piso|Silbar', 'tampoco al abrir';
  perform pg_temp.ofertar('p', 'a1'), pg_temp.ofertar('p', 'a2'), pg_temp.soy('c1');
  perform public.aceptar_oferta(pg_temp.cosa('precio pa1'));
  perform pg_temp.soy('a1');
  select * into strict v from public.viaje_actual();
  assert (v.referencia, v.destino, v.nota) = ('Portón verde, apto 3', 'Casa de la esquina, piso 2', 'Silbar dos veces'), v::text;
  perform pg_temp.soy('a2');
  assert not exists (select 1 from public.viaje_actual()) and not exists (select 1 from public.solicitudes_cercanas());
  -- Un destino sin punto: que se sepa que lo hay.
  perform pg_temp.soy('c2');
  perform public.pedir_viaje(pg_temp.cosa('q'), 22.4, -79.95, 'Segurilandia', p_destino => 'Calle 1, número 2');
  perform pg_temp.soy('a2');
  select * into strict v from public.solicitudes_cercanas();
  assert v.destino = 'Lo sabrás si te elige' and v.destino_lat is null, v::text;
$$);

-- ---------------------------------------------------------------------------------------------
-- 9. El conductor elegido lleva rato sin señal
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('9, se dice antes y no se prohíbe', $$
  perform pg_temp.pedir('p', 'c1'), pg_temp.ofertar('p', 'a1'), pg_temp.base();
  update public.perfiles set ubicacion_en = now() - interval '25 minutes' where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.aceptar_oferta(%L, false)', pg_temp.cosa('precio pa1')), 'PT409', 'sin_senal', '25');
  assert (select s.estado = 'abierta' from public.solicitudes s where s.id = pg_temp.cosa('p')) and (select count(*) from public.ofertas_recibidas(pg_temp.cosa('p'))) = 1,
    'no cambia nada';
  perform pg_temp.soy('c2');
  perform pg_temp.falla(format('select public.aceptar_oferta(%L, false)', pg_temp.cosa('precio pa1')), 'PT404');
  perform pg_temp.soy('c1');
  assert (select x.estado from public.aceptar_oferta(pg_temp.cosa('precio pa1'), true) x) = 'asignada', 'si quiere, sí';
  assert (select x.estado from public.aceptar_oferta(pg_temp.cosa('precio pa1'), false) x) = 'asignada', 'repetirla contesta lo mismo';
$$);
select pg_temp.caso('9, minutos de control, no disponible y la app instalada', $$
  perform pg_temp.pedir('p', 'c1'), pg_temp.ofertar('p', 'a1'), pg_temp.base();
  update public.perfiles set ubicacion_en = now() - interval '25 minutes' where id = pg_temp.id('a1');
  update public.funciones set valores = '{"acu_sin_senal_min": 30}' where clave = 'acuerdos';
  update public.perfiles set disponible = false where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.aceptar_oferta(%L, false)', pg_temp.cosa('precio pa1')), 'PT409', 'no_disponible');
  perform pg_temp.base();
  update public.perfiles set disponible = true where id = pg_temp.id('a1');
  perform pg_temp.soy('c1');
  assert (select x.estado from public.aceptar_oferta(pg_temp.cosa('precio pa1'), false) x) = 'asignada', 'dentro de los minutos';
  perform pg_temp.pedir('q', 'c2'), pg_temp.ofertar('q', 'a2'), pg_temp.base();
  update public.perfiles set ubicacion_en = now() - interval '50 minutes' where id = pg_temp.id('a2');
  perform pg_temp.soy('c2');
  assert (select x.estado from public.aceptar_oferta(pg_temp.cosa('precio qa2')) x) = 'asignada', 'la app instalada, como siempre';
$$);

do $$ begin
  assert not exists (select 1 from mal), format('no cumplen: %s', (select string_agg(m.caso, ' · ') from mal m));
end $$;
rollback;
\echo '✔ 76_viaje_seguro'
