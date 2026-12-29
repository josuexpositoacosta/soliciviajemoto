-- Pruebas de la entrega de un domicilio (8C2): recogerlo, entregarlo con y sin código, con y sin internet, por aclarar, el archivo y el borrado.
-- Datos inventados, todos en el mismo sitio: simultaneas.sh la pasa también en Actions, donde las distancias son imitadas.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000460' || quien)::uuid $$;
create function pg_temp.ped(cual text) returns uuid language sql as $$ select ('46000000-0000-0000-0000-0000000000' || cual)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', quien || '@prueba.test')
    || case when quien = 'd0' then '{"app_metadata": {"rol": "admin"}}' else '{}'::jsonb end)::text, true);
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
-- Lo que hace la base por su cuenta, en medio de una prueba.
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.fila(cual text) returns public.domicilios language sql security definer as $$
  select d from public.domicilios d where d.solicitud_id = pg_temp.ped(cual);
$$;
create function pg_temp.sol(cual text) returns public.solicitudes language sql security definer as $$
  select s from public.solicitudes s where s.id = pg_temp.ped(cual);
$$;
-- El código de ese domicilio, o uno que no es.
create function pg_temp.codigo(cual text, mas integer default 0) returns text language sql as $$
  select lpad((((pg_temp.fila(cual)).codigo::integer + mas) % 10000)::text, 4, '0');
$$;
create function pg_temp.avisos(canal text, quien text) returns integer language sql security definer as $$
  select count(*)::integer from realtime.messages m where m.topic = canal || ':' || pg_temp.id(quien) and m.event = 'viaje';
$$;
create function pg_temp.pide(cual text, mas jsonb default '{}') returns void language sql as $$
  select public.pedir_domicilio(p_id => pg_temp.ped(cual), p_lat => 22.4001, p_lon => -79.9501, p_ciudad => 'Entregalandia',
    p_destino => 'Calle Colón 118', p_destino_lat => 22.41234, p_destino_lon => -79.96123, p_nota => 'Para Marta, dos pares de zapatos',
    p_domicilio => '{"tipo": "Paquete", "tamano": "Una caja", "recibe": "Marta Inventada", "telefono": "+53 5 000 4600", "cobro": 1500, "paga": "manda",
      "cerca": "Calle Colón"}'::jsonb || mas);
$$;
-- Pedido por uno y aceptado a otro, que se queda con la palabra.
create function pg_temp.lleva(cual text, cliente text, conductor text, mas jsonb default '{}') returns void language plpgsql as $$
begin
  perform pg_temp.soy(cliente), pg_temp.pide(cual, mas);
  perform pg_temp.soy(conductor);
  perform public.enviar_oferta(('46000000-0000-0000-0000-00000000f0' || cual)::uuid, pg_temp.ped(cual), 200, 'CUP', 8);
  perform pg_temp.soy(cliente);
  perform public.aceptar_oferta(('46000000-0000-0000-0000-00000000f0' || cual)::uuid);
  perform pg_temp.soy(conductor);
end $$;
-- Lo que ve quien manda, leyendo su pedido de la tabla, y quien lleva.
create function pg_temp.lo_veo(cual text) returns jsonb language sql as $$
  select public.domicilio(s) from public.solicitudes s where s.id = pg_temp.ped(cual);
$$;
create function pg_temp.lo_llevo(cual text) returns jsonb language sql as $$
  select v.domicilio from public.viaje_actual() v where v.id = pg_temp.ped(cual);
$$;
create function pg_temp.entrega(cual text, codigo text, motivo text default null, hace integer default null) returns jsonb language sql as $$
  select public.entregar(pg_temp.ped(cual), codigo, motivo, hace);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id, email) select pg_temp.id(s), 'entrega-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'c3', 'a1', 'a2', 'd0']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), 'Entrega ' || s, case when s like 'a%' then 'conductor' else 'cliente' end::public.rol_usuario, 'Entregalandia', '+53 5 946 000' || n,
       s like 'a%', extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), now()
from unnest(array['c1', 'c2', 'c3', 'a1', 'a2']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) select pg_temp.id(s), 'moto', 'Suzuki', 'P94600' || right(s, 1), 'Roja' from unnest(array['a1', 'a2']) s;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
do $$ begin
  assert (select f.desde_version = '0.3.0' from public.funciones f where f.clave = 'domicilio'), 'ya se puede encender';
end $$;
update public.funciones set encendida = true, valores = '{}' where clave = 'domicilio';
set local role authenticated;
do $$
declare s text;
begin
  foreach s in array array['c1', 'c2', 'c3', 'a1', 'a2'] loop
    perform pg_temp.soy(s);
    perform public.abrir_app(p_instalacion_id => 'entrega-tel-' || s, p_modelo => 'Redmi', p_version_app => '0.3.0', p_funciones => '0', p_novedad => 0);
  end loop;
  perform pg_temp.base('update public.perfiles set disponible = true where ciudad = ''Entregalandia'' and rol = ''conductor''');
end $$;

-- 1. El código es de quien manda y solo con el conductor ya elegido. A quien lleva no le llega por ningún camino.
do $$
declare visto text; quien text;
begin
  perform pg_temp.soy('c1'), pg_temp.pide('01');
  assert pg_temp.codigo('01') ~ '^[0-9]{4}$' and not pg_temp.lo_veo('01') ? 'codigo', 'antes de elegir no hace falta';
  assert public.domicilio_listas() -> 'dias_datos' = '7';
  perform pg_temp.soy('a1');
  visto := (select json_agg(s)::text from public.solicitudes_cercanas() s);
  perform public.enviar_oferta(pg_temp.ped('f1'), pg_temp.ped('01'), 200, 'CUP', 8);
  perform pg_temp.soy('c1');
  assert (select v.domicilio ->> 'codigo' from public.aceptar_oferta(pg_temp.ped('f1')) v) = pg_temp.codigo('01');
  assert pg_temp.lo_veo('01') ->> 'codigo' = pg_temp.codigo('01');
  perform set_config('prueba.manda', octet_length(pg_temp.lo_veo('01')::text)::text, true);
  perform pg_temp.soy('a1');
  assert pg_temp.lo_llevo('01') ->> 'recibe' = 'Marta Inventada';
  visto := visto || pg_temp.lo_llevo('01') || public.mis_viajes()
    || public.abrir_app(p_instalacion_id => 'entrega-tel-a1', p_modelo => 'Redmi', p_version_app => '0.3.0', p_funciones => '0', p_novedad => 0);
  assert visto !~ '"codigo"' and pg_temp.lo_veo('01') is null, visto;
  perform pg_temp.falla('select codigo from public.domicilios', '42501');
  perform pg_temp.falla(format('select privado.domicilio_de(%L, %L)', pg_temp.ped('01'), pg_temp.id('c1')), '42501');
  -- Nadie más lo toca.
  foreach quien in array array['c1', 'a2'] loop
    perform pg_temp.soy(quien);
    perform pg_temp.falla(format('select public.recogido(%L)', pg_temp.ped('01')), 'PT404');
    perform pg_temp.falla($q$select pg_temp.entrega('01', pg_temp.codigo('01'))$q$, 'PT404');
    perform pg_temp.falla(format('select public.dinero_devuelto(%L)', pg_temp.ped('01')), 'PT404');
  end loop;
end $$;

-- 2. Recogido: su hora, un solo aviso, y desde ahí nadie cancela. Terminar como un viaje, nunca.
do $$
declare hora timestamptz; antes integer := pg_temp.avisos('cliente', 'c1');
begin
  perform pg_temp.base(format('update public.solicitudes set creada_en = now() - interval ''1 hour'' where id = %L', pg_temp.ped('01')));
  perform pg_temp.soy('a1');
  perform pg_temp.falla(format('select public.terminar_viaje(%L)', pg_temp.ped('01')), 'PT409', 'domicilio');
  hora := public.recogido(pg_temp.ped('01'), 600);
  assert hora = now() - interval '10 minutes' and public.recogido(pg_temp.ped('01')) = hora, hora::text;
  assert pg_temp.avisos('cliente', 'c1') = antes + 1;
  assert (pg_temp.lo_llevo('01') ->> 'recogido_en')::timestamptz = date_trunc('second', hora);
  perform pg_temp.falla(format('select public.cancelar_viaje(%L, ''no_puedo'')', pg_temp.ped('01')), 'PT409', 'recogido');
  perform pg_temp.soy('c1');
  assert pg_temp.lo_veo('01') ? 'recogido_en';
  perform pg_temp.falla(format('select public.cancelar_solicitud(%L)', pg_temp.ped('01')), 'PT409', 'recogido');
  perform pg_temp.falla(format('select public.terminar_viaje(%L)', pg_temp.ped('01')), 'PT409', 'domicilio');
  -- Se le sigue viendo hasta que lo entrega, también si dijo «Ya llegué» al recoger. En un viaje, no.
  perform pg_temp.base(format('update public.solicitudes set llegada_en = now() where id = %L', pg_temp.ped('01')));
  assert (select public.conductor_en(s) is not null from public.solicitudes s where s.id = pg_temp.ped('01'));
  perform pg_temp.base(format('update public.solicitudes set es_domicilio = false where id = %L', pg_temp.ped('01')));
  assert (select public.conductor_en(s) is null from public.solicitudes s where s.id = pg_temp.ped('01'));
  perform pg_temp.base(format('update public.solicitudes set es_domicilio = true where id = %L', pg_temp.ped('01')));
end $$;

-- 3. Con el código. Los que no son se cuentan una vez cada uno; el bueno entrega, y repetirlo contesta igual, sin otro aviso.
do $$
declare r jsonb; antes integer := pg_temp.avisos('cliente', 'c1');
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select pg_temp.entrega('01', '12a4')$q$, '23514', 'codigo');
  perform pg_temp.falla($q$select pg_temp.entrega('01', null)$q$, '23514', 'motivo');
  perform pg_temp.falla($q$select pg_temp.entrega('01', '1234', 'no_contesta')$q$, '23514', 'motivo');
  perform pg_temp.falla($q$select pg_temp.entrega('01', null, 'codigo')$q$, '23514', 'motivo');
  perform pg_temp.falla(format('select public.dinero_devuelto(%L)', pg_temp.ped('01')), 'PT409', 'sin_entregar');
  assert pg_temp.entrega('01', pg_temp.codigo('01', 1)) = '{"estado": "codigo_mal", "quedan": 2}';
  assert pg_temp.entrega('01', pg_temp.codigo('01', 1)) = '{"estado": "codigo_mal", "quedan": 2}', 'el mismo, tras un corte';
  assert pg_temp.entrega('01', pg_temp.codigo('01', 2)) = '{"estado": "codigo_mal", "quedan": 1}';
  assert pg_temp.lo_llevo('01') -> 'quedan' = '1' and (pg_temp.sol('01')).estado = 'asignada';
  r := pg_temp.entrega('01', pg_temp.codigo('01'));
  assert r = jsonb_build_object('estado', 'entregado', 'en', date_trunc('second', now())), r::text;
  assert pg_temp.entrega('01', pg_temp.codigo('01', 3), null, 60) = r and pg_temp.entrega('01', null, 'no_contesta') = r, 'repetida';
  assert pg_temp.avisos('cliente', 'c1') = antes + 1 and pg_temp.lo_llevo('01') is null;
  perform public.terminar_viaje(pg_temp.ped('01'));
  perform pg_temp.falla(format('select public.cancelar_viaje(%L, ''no_puedo'')', pg_temp.ped('01')), 'PT409');
  perform pg_temp.soy('c1');
  r := pg_temp.lo_veo('01');
  assert r ->> 'entrega' = 'entregado' and r ->> 'recibe' = 'Marta Inventada' and r ? 'entregado_en' and not r ?| array['codigo', 'motivo'], r::text;
end $$;

-- 4. «Ya le di el dinero»: solo para quien lleva, sin aviso, y se deshace.
do $$
declare hora timestamptz; antes integer := pg_temp.avisos('cliente', 'c1');
begin
  perform pg_temp.soy('a1');
  hora := public.dinero_devuelto(pg_temp.ped('01'));
  assert hora = now() and public.dinero_devuelto(pg_temp.ped('01'), true, 0) = hora;
  assert public.mis_viajes() #> '{viajes,0,domicilio}' ? 'devuelto_en';
  perform pg_temp.soy('c1');
  assert not pg_temp.lo_veo('01') ? 'devuelto_en' and not public.mis_viajes() #> '{viajes,0,domicilio}' ? 'devuelto_en';
  assert pg_temp.avisos('cliente', 'c1') = antes;
  perform pg_temp.soy('a1');
  assert public.dinero_devuelto(pg_temp.ped('01'), false) is null and (pg_temp.fila('01')).devuelto_en is null;
end $$;

-- 5. El archivo de los dos: qué se llevó y cómo acabó, sin nada de quien recibe. Un viaje no lleva nada de más.
do $$
declare quien text; v jsonb;
begin
  foreach quien in array array['c1', 'a1'] loop
    perform pg_temp.soy(quien);
    v := public.mis_viajes() #> '{viajes,0}';
    assert v -> 'domicilio' @> '{"tipo": "Paquete", "tamano": "Una caja", "cobro": 1500, "paga": "manda", "entrega": "entregado"}' and (v ->> 'precio')::numeric = 200, v::text;
    assert v::text !~ 'Marta|000 4600|codigo|cerca|quedan', v::text;
  end loop;
  perform set_config('prueba.archivo', octet_length((v -> 'domicilio')::text)::text, true);
  perform pg_temp.soy('c3');
  perform public.pedir_viaje(pg_temp.ped('02'), 22.4, -79.95, 'Entregalandia');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta(pg_temp.ped('f2'), pg_temp.ped('02'), 100, 'CUP');
  perform pg_temp.soy('c3');
  perform public.aceptar_oferta(pg_temp.ped('f2'));
  perform pg_temp.soy('a1');
  perform pg_temp.falla(format('select public.recogido(%L)', pg_temp.ped('02')), 'PT404');
  perform pg_temp.falla($q$select pg_temp.entrega('02', null, 'no_contesta')$q$, 'PT404');
  perform public.terminar_viaje(pg_temp.ped('02'));
  assert not public.mis_viajes() #> '{viajes,0}' ? 'domicilio' or not public.mis_viajes() #> '{viajes,1}' ? 'domicilio';
  perform pg_temp.base('update public.solicitudes set recogida_en = now() - interval ''1 minute'' where ciudad = ''Entregalandia''');
  -- «Mi día» suma los dos envíos y nunca los 1 500 de la mercancía; en su cuenta de uso, dos.
  assert (select (d.viajes_hoy, d.ganado_hoy) = (2, 300) from public.mi_dia() d), (select d::text from public.mi_dia() d);
  assert (public.mi_uso() ->> 'cuenta')::integer = 2, public.mi_uso()::text;
end $$;

-- 6. Tres que no son: ya no se prueba más, ni con el bueno. Se entrega sin código y queda por aclarar, aunque el ajuste esté apagado.
do $$
declare r jsonb;
begin
  perform pg_temp.base('update public.funciones set valores = ''{"dom_sin_codigo": false}'' where clave = ''domicilio''');
  perform pg_temp.lleva('03', 'c1', 'a1');
  assert pg_temp.lo_llevo('03') -> 'sin_codigo' = 'false';
  perform public.recogido(pg_temp.ped('03'));
  -- Encenderlo después no cambia el que ya se recogió.
  perform pg_temp.base('update public.funciones set valores = ''{}'' where clave = ''domicilio''');
  perform pg_temp.falla($q$select pg_temp.entrega('03', null, 'no_contesta')$q$, 'PT409', 'sin_codigo');
  perform pg_temp.entrega('03', pg_temp.codigo('03', n)) from generate_series(1, 3) n;
  assert pg_temp.entrega('03', pg_temp.codigo('03')) = '{"estado": "codigo_mal", "quedan": 0}';
  r := pg_temp.entrega('03', null, 'otra_persona');
  assert r ->> 'estado' = 'por_aclarar', r::text;
  perform pg_temp.soy('c1');
  assert pg_temp.lo_veo('03') @> '{"entrega": "por_aclarar", "motivo": "otra_persona"}', pg_temp.lo_veo('03')::text;
end $$;

-- 7. Sin internet: se manda después con lo que ha pasado y siempre se cierra. Vale la hora de entonces para el día, y la de ahora para el
-- archivo. Y con la función apagada, que no corta lo que está en marcha.
do $$
declare r jsonb; hoy integer;
begin
  perform pg_temp.lleva('04', 'c1', 'a1');
  perform pg_temp.base('update public.funciones set encendida = false where clave = ''domicilio''');
  perform pg_temp.base(format('update public.solicitudes set creada_en = now() - interval ''3 days'', recogida_en = now() - interval ''3 days'' where id = %L', pg_temp.ped('04')));
  select d.viajes_hoy into hoy from public.mi_dia() d;
  perform public.recogido(pg_temp.ped('04'), 90000);
  r := pg_temp.entrega('04', pg_temp.codigo('04'), null, 86400);
  assert r = jsonb_build_object('estado', 'entregado', 'en', date_trunc('second', now() - interval '1 day')), r::text;
  assert (pg_temp.sol('04')).cerrada_en = now() and (select d.viajes_hoy from public.mi_dia() d) = hoy, 'cuenta ayer';
  assert public.mis_viajes(p_desde => now() - interval '1 minute')::text like '%' || pg_temp.ped('04') || '%', 'el archivo no se lo salta';
  perform pg_temp.base('update public.funciones set encendida = true where clave = ''domicilio''');

  -- El que no era, ya no se puede volver a pedir. Ni antes de recogerlo ni en el futuro.
  perform pg_temp.lleva('05', 'c2', 'a1', '{"cobro": 0}');
  perform public.recogido(pg_temp.ped('05'), 0);
  assert pg_temp.entrega('05', pg_temp.codigo('05', 1), null, 999999999) ->> 'estado' = 'por_aclarar';
  assert (pg_temp.fila('05')).motivo = 'codigo' and (pg_temp.fila('05')).entregado_en = (pg_temp.fila('05')).recogido_en;
  perform pg_temp.falla(format('select public.dinero_devuelto(%L)', pg_temp.ped('05')), '23514', 'cobro');
  -- Sin haber dicho «recogido», con un reloj adelantado.
  perform pg_temp.lleva('06', 'c2', 'a1');
  assert (pg_temp.entrega('06', pg_temp.codigo('06'), null, -500) ->> 'en')::timestamptz = date_trunc('second', now());
  assert public.recogido(pg_temp.ped('06'), 600) is null, 'llega tarde y no cambia nada';
end $$;

-- 8. Antes de recogerlo se cancela: el conductor, con motivo, que ve quien manda. Recogerlo después ya no se puede. Un viaje, como siempre.
do $$
begin
  perform pg_temp.lleva('07', 'c2', 'a1');
  perform pg_temp.falla(format('select public.cancelar_viaje(%L)', pg_temp.ped('07')), '23514', 'motivo');
  perform pg_temp.falla(format('select public.cancelar_viaje(%L, ''codigo'')', pg_temp.ped('07')), '23514', 'motivo');
  perform public.cancelar_viaje(pg_temp.ped('07'), 'no_es_lo_que_decia'), public.cancelar_viaje(pg_temp.ped('07'));
  perform pg_temp.falla(format('select public.recogido(%L)', pg_temp.ped('07')), 'PT409', 'cancelado');
  perform pg_temp.falla($q$select pg_temp.entrega('07', null, 'no_contesta')$q$, 'PT409', 'cancelado');
  perform pg_temp.soy('c2');
  assert pg_temp.lo_veo('07') ->> 'motivo' = 'no_es_lo_que_decia' and (pg_temp.sol('07')).cancelada_por = 'conductor';
  perform pg_temp.lleva('08', 'c2', 'a1');
  perform pg_temp.base(format('update public.solicitudes set recogida_en = now() + interval ''1 day'' where id = %L', pg_temp.ped('08')));
  perform pg_temp.falla(format('select public.recogido(%L)', pg_temp.ped('08')), '23514', 'pronto');
  perform pg_temp.soy('c2');
  perform public.cancelar_solicitud(pg_temp.ped('08'));
  perform public.pedir_viaje(pg_temp.ped('09'), 22.4, -79.95, 'Entregalandia');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta(pg_temp.ped('f9'), pg_temp.ped('09'), 100, 'CUP');
  perform pg_temp.soy('c2');
  perform public.aceptar_oferta(pg_temp.ped('f9'));
  perform pg_temp.soy('a1');
  perform public.cancelar_viaje(p_id => pg_temp.ped('09'));
  assert (pg_temp.sol('09')).estado = 'cancelada';
end $$;

-- 9. Control: solo el administrador, con el motivo y el contacto de los dos, sin nada de quien recibe ni el código. De 20 en 20.
do $$
declare r jsonb; vistas text[] := '{}'; tras jsonb; paginas integer := 0; cuantos integer;
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.control_domicilios()', '42501');
  perform pg_temp.falla(format('select public.control_aclarar_domicilio(%L)', pg_temp.ped('03')), '42501');
  set local role anon;
  perform pg_temp.falla('select public.control_domicilios()', '42501');
  perform pg_temp.falla(format('select public.entregar(%L, ''1234'')', pg_temp.ped('03')), '42501');
  perform pg_temp.falla(format('select public.recogido(%L)', pg_temp.ped('03')), '42501');
  set local role authenticated;
  perform pg_temp.soy('d0');
  perform pg_temp.falla('select public.control_domicilios(''otro'')', '22023');
  perform pg_temp.falla('select public.control_domicilios(null)', '22023');
  perform pg_temp.falla('select public.control_domicilios(p_tras => ''{}'')', '22023');
  r := public.control_domicilios();
  cuantos := (r ->> 'cuantos')::integer;
  select x into r from jsonb_array_elements(r -> 'filas') x where x ->> 'id' = pg_temp.ped('03')::text;
  assert r @> '{"motivo": "otra_persona", "cobro": 1500, "precio": 200, "cliente": {"nombre": "Entrega c1", "telefono": "+53 5 946 0001"},
    "conductor": {"nombre": "Entrega a1", "telefono": "+53 5 946 0004"}}', r::text;
  assert r::text !~ 'Marta|000 4600|"codigo|Colón' and not r ? 'aclarado', r::text;
  perform set_config('prueba.control', octet_length(r::text)::text, true);

  perform public.control_aclarar_domicilio(pg_temp.ped('03'), ' Hablé con los dos '), public.control_aclarar_domicilio(pg_temp.ped('03'), 'Otra vez');
  perform pg_temp.falla(format('select public.control_aclarar_domicilio(%L)', pg_temp.ped('01')), 'PT404');
  assert (public.control_domicilios() ->> 'cuantos')::integer = cuantos - 1;
  select x into r from jsonb_array_elements(public.control_domicilios('aclarado') -> 'filas') x where x ->> 'id' = pg_temp.ped('03')::text;
  assert r -> 'aclarado' @> '{"por": "d0@prueba.test", "nota": "Hablé con los dos"}', r::text;
  perform pg_temp.soy('c1');
  assert pg_temp.lo_veo('03') ->> 'entrega' = 'por_aclarar', 'para los demás no cambia';

  perform pg_temp.base($q$
    insert into public.solicitudes (id, cliente_id, origen, ciudad, es_domicilio, estado, conductor_id, creada_en, recogida_en, cerrada_en)
    select ('46000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, pg_temp.id('c3'), extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326),
      'Entregalandia', true, 'completada', case when n > 1 then pg_temp.id('a2') end, now() - interval '1 day', now(), now() from generate_series(1, 45) n$q$);
  perform pg_temp.base($q$
    insert into public.domicilios (solicitud_id, tipo, icono, tamano, paga, entrega, motivo, entregado_en)
    select s.id, 'Otro', 'otros', 'Una caja', 'recibe', 'por_aclarar', 'no_contesta', now() - make_interval(secs => right(s.id::text, 1)::integer)
    from public.solicitudes s where s.id::text like '46000000-0000-0000-0001-%'$q$);
  perform pg_temp.soy('d0');
  loop
    r := public.control_domicilios(p_tras => tras);
    assert jsonb_array_length(r -> 'filas') <= 20;
    vistas := vistas || array(select x ->> 'id' from jsonb_array_elements(r -> 'filas') x);
    paginas := paginas + 1;
    tras := r -> 'tras';
    exit when tras is null;
  end loop;
  assert cardinality(vistas) = (r ->> 'cuantos')::integer and (select count(distinct v) from unnest(vistas) v) = cardinality(vistas)
    and paginas = ceil(cardinality(vistas) / 20.0), format('%s %s', paginas, cardinality(vistas));
end $$;

-- 10. El borrado: a los días del ajuste, también a los cancelados y a los que nadie cerró. Lo demás se queda. Un viaje no se toca.
do $$
begin
  perform pg_temp.lleva('10', 'c3', 'a2');
  perform pg_temp.base($q$update public.solicitudes set cerrada_en = now() - interval '6 days 23 hours', nota = 'La nota' where id::text like '46000000-0000-0000-0000-%' and estado <> 'asignada'$q$);
  perform pg_temp.base(format('update public.solicitudes set recogida_en = now() - interval ''7 days 11 hours'' where id = %L', pg_temp.ped('10')));
  perform pg_temp.base('do $x$ begin perform privado.olvidar_domicilios(100000); end $x$');
  assert (pg_temp.fila('01')).recibe_nombre is not null and (pg_temp.fila('10')).recibe_nombre is not null and (pg_temp.sol('01')).nota is not null, 'aún no';
  perform pg_temp.base('update public.funciones set valores = ''{"dom_dias_datos": 6}'' where clave = ''domicilio''');
  perform pg_temp.base('do $x$ begin perform privado.olvidar_domicilios(100000); end $x$');
  assert (select count(*) = 0 from unnest(array['01', '03', '04', '05', '06', '07', '08', '10']) c, lateral pg_temp.fila(c) d
          where num_nonnulls(d.recibe_nombre, d.recibe_telefono, d.codigo, d.codigos_mal) > 0 or (pg_temp.sol(c)).nota is not null), 'nada de quien recibe';
  assert (pg_temp.fila('01')).cobro = 1500 and (pg_temp.fila('03')).motivo = 'otra_persona' and (pg_temp.sol('02')).nota = 'La nota', 'lo demás se queda';
  perform pg_temp.soy('c1');
  assert not pg_temp.lo_veo('01') ?| array['recibe', 'telefono'] and pg_temp.lo_veo('01') ->> 'tipo' = 'Paquete';
  -- El que nadie cerró todavía se puede entregar: sin código con que comparar, por aclarar.
  perform pg_temp.soy('a2');
  assert pg_temp.lo_llevo('10') ->> 'tipo' = 'Paquete' and pg_temp.entrega('10', '1234') ->> 'estado' = 'por_aclarar';
end $$;
reset role;

select format('lo que ve quien manda %s; archivo, de más en cada domicilio %s; fila de control %s', current_setting('prueba.manda'),
  current_setting('prueba.archivo'), current_setting('prueba.control')) as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 46 entrega de un domicilio'
