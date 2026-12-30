-- Pruebas de los niveles (8H1): contar, subir, avisar, bajar, km de más, descuento, insignia y control. Datos inventados.
-- Usa distancias de verdad: simultaneas.sh no la pasa, solo lo de a la vez.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000590' || quien)::uuid $$;
create function pg_temp.ped(cual text) returns uuid language sql as $$ select ('59000000-0000-0000-0000-0000000000' || cual)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'nivel-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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

-- a1 y a2 trabajan · a3 con una app que no lo entiende · a4 nuevo · c1 a c3 clientes · ad administrador
create temp table gente (quien text primary key, conductor boolean) on commit drop;
insert into gente select s, s like 'a_' and s <> 'ad' from unnest(array['a1', 'a2', 'a3', 'a4', 'c1', 'c2', 'c3', 'ad']) s;
insert into auth.users (id, email) select pg_temp.id(quien), 'nivel-' || quien || '@prueba.test' from gente;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(quien), 'Nivel' || quien || ' Inventado', case when conductor then 'conductor' else 'cliente' end::public.rol_usuario, 'Nivelandia',
       '+53 5 959 00' || lpad(n::text, 2, '0'), conductor, extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), now()
from (select *, row_number() over (order by quien) as n from gente) g;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(quien), 'moto', 'Suzuki', 'P9590' || right(quien, 1), 'Roja' from gente where conductor;
insert into public.licencias (usuario_id, desde, conductor_desde, hasta)
select pg_temp.id(quien), now() - interval '200 days', case when conductor then now() - interval '200 days' end, now() + interval '20 days' from gente;
insert into public.dispositivos (usuario_id, instalacion_id, version_app)
select pg_temp.id(quien), 'nivel-telefono-' || quien, case when quien = 'a3' then '0.3.0' else '0.5.0' end from gente;
update public.perfiles set disponible = true where id in (select pg_temp.id(quien) from gente where conductor);
insert into public.fichas_publicas (id, conductor_id) values ('nivelficha59', pg_temp.id('a1'));
update privado.telefonos_desde set desde = now() - interval '200 days' where usuario_id in (select pg_temp.id(quien) from gente);
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('59000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30, dias_aviso_previo = 15,
  dias_aviso = '{7,3,1}', pago_automatico = false, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.funciones set encendida = false, valores = '{}', desde_version = '0.4.0' where clave = 'referidos';
delete from public.funciones_cambios where funcion = 'niveles';

-- Sin tope por cliente: aquí los viajes son casi todos con c1. El tope, en 62_niveles_tope.sql.
create function pg_temp.ajusta(cambios jsonb, si boolean default true) returns void language sql as $$
  update public.funciones set encendida = si, valores = '{"niv_tope_cliente": false}' || cambios, desde_version = '0.5.0' where clave = 'niveles';
$$;
create function pg_temp.n(quien text) returns privado.niveles language sql as $$ select n from privado.niveles n where n.usuario_id = pg_temp.id(quien) $$;
-- Con esos viajes y ese nivel desde hace unos días, sin avisos.
create function pg_temp.pon(quien text, los_viajes integer, el_nivel integer default 1, hace integer default 0) returns void language sql as $$
  delete from privado.novedades where usuario_id = pg_temp.id(quien);
  delete from privado.niveles where usuario_id = pg_temp.id(quien);
  insert into privado.niveles (usuario_id, viajes, ultimo_viaje, nivel, desde)
  values (pg_temp.id(quien), los_viajes, now() - make_interval(days => hace), el_nivel, case when el_nivel > 1 then now() - make_interval(days => hace) end);
$$;
create function pg_temp.pasan(quien text, dias integer) returns void language sql as $$
  update privado.niveles set ultimo_viaje = ultimo_viaje - make_interval(days => dias), desde = desde - make_interval(days => dias),
    avisado_en = avisado_en - make_interval(days => dias), baja_en = baja_en - make_interval(days => dias), bajado_en = bajado_en - make_interval(days => dias)
  where usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.novedades(quien text) returns text language sql as $$
  select string_agg(n.texto, ' | ' order by n.id) from privado.novedades n where n.usuario_id = pg_temp.id(quien) and n.app = 'viajes' and n.tipo = 'niveles';
$$;
create function pg_temp.en_marcha(conductor text, es_domicilio boolean default false) returns uuid language sql as $$
  insert into public.solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, es_domicilio, creada_en, recogida_en)
  values (gen_random_uuid(), pg_temp.id('c1'), pg_temp.id(conductor), extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), 'Nivelandia', 'asignada',
    es_domicilio, now() - interval '3 hours', now() - interval '3 hours') returning id;
$$;
-- Un viaje terminado por el camino de la app, por el lado que se diga.
create function pg_temp.viaja(conductor text, termina text default 'c1') returns uuid language plpgsql as $$
declare v uuid := pg_temp.en_marcha(conductor);
begin
  perform pg_temp.soy(termina);
  perform public.terminar_viaje(v);
  return v;
end $$;
create function pg_temp.invitan(quien text, cuantos integer) returns void language sql as $$
  insert into public.referidos (invita_id, clase, estado, viajes, viajes_meta, puesto_en, hasta, contado_en)
  select pg_temp.id(quien), 'conductor', 'cuenta', 5, 5, now() - interval '9 days', now() + interval '9 days', now() from generate_series(1, cuantos);
$$;
create function pg_temp.mio(quien text) returns jsonb language sql as $$
  select pg_temp.soy(quien);
  select public.mi_nivel();
$$;

-- 1. Apagada: se cuenta y nada más. PT410, abrir la app contesta lo mismo letra por letra con nivel y sin él, y no hay km, descuento ni insignia.
do $$
declare con text; sin text; q text;
begin
  perform pg_temp.ajusta('{"niv_plata_viajes": 1, "niv_oro_viajes": 2}', false);
  perform pg_temp.viaja('a1'), pg_temp.viaja('a1');
  assert (pg_temp.n('a1')).viajes = 2 and (pg_temp.n('a1')).nivel = 1 and pg_temp.novedades('a1') is null;
  assert privado.repasar_niveles() = 0;
  perform pg_temp.falla($q$select pg_temp.mio('a1')$q$, 'PT410', 'niveles');
  perform pg_temp.falla('select public.ensenar_en_ficha(p_nivel => false)', 'PT410', 'niveles');
  perform public.ensenar_en_ficha(p_tarifa => true), public.ensenar_en_ficha(true, true);
  -- A 11 km: solo se ve con nivel.
  insert into public.solicitudes (id, cliente_id, origen, ciudad)
  values (pg_temp.ped('c1'), pg_temp.id('c1'), extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.5), 4326), 'Nivelandia');
  perform pg_temp.soy('a1');
  perform public.abrir_app('nivel-telefono-a1', 'Redmi', '0.5.0');
  foreach q in array array[null, '0'] loop
    perform pg_temp.pon('a1', 2, 1);
    sin := public.abrir_app('nivel-telefono-a1', 'Redmi', '0.5.0', q, case when q is not null then 0 end)::text;
    perform pg_temp.pon('a1', 2, 3);
    con := public.abrir_app('nivel-telefono-a1', 'Redmi', '0.5.0', q, case when q is not null then 0 end)::text;
    assert con = sin and con !~ 'nivel"' and con ~ '"filas": \[\]', con || sin;
  end loop;
  assert privado.nivel_de(pg_temp.id('a1')) = 1 and privado.descuento_de(pg_temp.id('a1')) is null and privado.insignia_de(pg_temp.id('a1')) is null;
  assert (select f.nivel is null from public.fichas(array['nivelficha59']) f);
  perform pg_temp.soy('ad');
  assert not public.control_ficha(pg_temp.id('a1')) ? 'nivel';
  assert public.control_conductores('{"ciudad": "Nivelandia"}') #>> '{filas}' !~ '"nivel"';
  delete from public.solicitudes where id = pg_temp.ped('c1');
end $$;

-- 2. Cuenta una vez cada viaje, lo termine quien lo termine, y los domicilios. Sube al llegar, lo dice una vez y no se pierde al borrar los viajes.
do $$
declare v uuid; r jsonb;
begin
  perform pg_temp.ajusta('{}');
  perform pg_temp.pon('a1', 47);
  v := pg_temp.viaja('a1');
  perform pg_temp.soy('a1');
  perform public.terminar_viaje(v), public.terminar_viaje(v);
  perform pg_temp.viaja('a1', 'a1');
  assert (pg_temp.n('a1')).viajes = 49 and (pg_temp.n('a1')).nivel = 1 and pg_temp.novedades('a1') is null, pg_temp.n('a1')::text;
  v := pg_temp.en_marcha('a1');
  perform pg_temp.soy('a1');
  perform public.cancelar_viaje(v);
  assert (pg_temp.n('a1')).viajes = 49, 'cancelado no cuenta';
  r := public.mi_nivel();
  assert r @> '{"nivel": 1, "nombre": "Bronce", "viajes": 49, "invitados": 0, "nombres": ["Bronce", "Plata", "Oro"], "km_base": 10, "km": [0, 2, 5],
    "descuento": [0, 0, 5], "metas": {"viajes": [0, 50, 200], "invitados": [0, 10, 50]}, "ensena": true}'
    and not r ?| array['aviso', 'vuelve', 'por', 'desde'], r::text;
  -- El que hace 50 es un domicilio.
  v := pg_temp.en_marcha('a1', true);
  update public.solicitudes set estado = 'completada', cerrada_en = now() where id = v;
  assert (pg_temp.n('a1')).nivel = 2 and (pg_temp.n('a1')).por = 'viajes';
  assert pg_temp.novedades('a1') = '¡Ya eres Plata! 50 viajes terminados. Ves solicitudes 2 km más lejos.', pg_temp.novedades('a1');
  delete from public.solicitudes where conductor_id = pg_temp.id('a1');
  perform pg_temp.viaja('a1');
  perform privado.repasar_niveles();
  r := pg_temp.mio('a1');
  assert r @> '{"nivel": 2, "nombre": "Plata", "por": "viajes", "viajes": 51}' and pg_temp.novedades('a1') !~ '\|', r::text;
  perform set_config('prueba.mio', octet_length(r::text)::text, true);
  -- De una vez hasta el tercero, con lo que gana.
  perform pg_temp.pon('a1', 199);
  perform pg_temp.viaja('a1');
  assert (pg_temp.n('a1')).nivel = 3
    and pg_temp.novedades('a1') = '¡Ya eres Oro! 200 viajes terminados. Ves solicitudes 5 km más lejos. Pagas un 5 % menos en tu próximo plan.', pg_temp.novedades('a1');
end $$;

-- 3. O por invitados, en el repaso o al mirarlo. Anularlos o subir las metas no baja a nadie; bajarlas, sube. A la app que no lo entiende no se le toca.
do $$
begin
  perform pg_temp.pon('a1', 3), pg_temp.pon('a3', 900);
  perform pg_temp.invitan('a1', 9), pg_temp.invitan('a4', 50);
  perform privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 1 and (pg_temp.n('a4')).nivel = 3, 'a4 no tenía ni fila';
  assert pg_temp.novedades('a4') like '¡Ya eres Oro! 50 invitados que cuentan.%', pg_temp.novedades('a4');
  assert (pg_temp.n('a3')).nivel = 1 and pg_temp.novedades('a3') is null;
  perform pg_temp.falla($q$select pg_temp.mio('a3')$q$, 'PT410', 'niveles');
  perform pg_temp.invitan('a1', 1);
  assert pg_temp.mio('a1') @> '{"nivel": 2, "por": "invitados", "invitados": 10, "viajes": 3}', pg_temp.mio('a1')::text;
  update public.referidos set estado = 'no_cuenta', causa = 'anulado', motivo = 'Prueba' where invita_id in (pg_temp.id('a1'), pg_temp.id('a4'));
  perform pg_temp.ajusta('{"niv_plata_viajes": 5000, "niv_oro_viajes": 9000}');
  perform privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 2 and (pg_temp.n('a4')).nivel = 3;
  perform pg_temp.ajusta('{"niv_plata_viajes": 1, "niv_oro_viajes": 3}');
  perform privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 3 and (pg_temp.n('a1')).por = 'viajes';
  delete from public.referidos where invita_id in (pg_temp.id('a1'), pg_temp.id('a4'));
end $$;

-- 4. Bajar: avisa 15 días antes, una vez, y solo baja uno al cumplirse. Un viaje lo para. Para volver hace falta un viaje.
do $$
declare r jsonb;
begin
  perform pg_temp.ajusta('{}');
  perform pg_temp.pon('a1', 340, 3, 74);
  perform privado.repasar_niveles();
  assert pg_temp.novedades('a1') is null and not pg_temp.mio('a1') ? 'aviso';
  perform pg_temp.pasan('a1', 1);
  perform privado.repasar_niveles(), privado.repasar_niveles();
  assert pg_temp.novedades('a1') ~ '^Llevas 75 días sin viajes\. Haz uno antes del \d+ de [a-z]+ o bajas a Plata\.$', pg_temp.novedades('a1');
  r := pg_temp.mio('a1');
  assert r -> 'aviso' = jsonb_build_object('dias', 75, 'limite', 90, 'baja', ((now() + interval '15 days') at time zone 'America/Havana')::date) and r -> 'nivel' = '3', r::text;
  perform pg_temp.viaja('a1');
  assert (pg_temp.n('a1')).nivel = 3 and not pg_temp.mio('a1') ? 'aviso';
  -- Otra vez, sin viajes: a los 89 sigue, a los 90 baja uno.
  perform pg_temp.pon('a1', 340, 3, 75);
  perform privado.repasar_niveles(), pg_temp.pasan('a1', 14), privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 3;
  perform pg_temp.pasan('a1', 1), privado.repasar_niveles(), privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 2 and (pg_temp.n('a1')).por = 'inactivo'
    and pg_temp.novedades('a1') like '%| Bajaste a Plata: llevas 90 días sin viajes. Con un viaje vuelves a Oro.', pg_temp.novedades('a1');
  assert pg_temp.mio('a1') @> '{"nivel": 2, "vuelve": 3, "viajes": 340}' and not pg_temp.mio('a1') ? 'aviso', pg_temp.mio('a1')::text;
  -- El siguiente, con sus 90 días enteros y su aviso.
  perform pg_temp.pasan('a1', 74), privado.repasar_niveles();
  assert (pg_temp.n('a1')).avisado_en is null;
  perform pg_temp.pasan('a1', 1), privado.repasar_niveles(), pg_temp.pasan('a1', 15), privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 1 and pg_temp.mio('a1') @> '{"nivel": 1, "vuelve": 3}', pg_temp.mio('a1')::text;
  perform pg_temp.pasan('a1', 400), privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 1, 'de ahí no pasa';
  perform pg_temp.viaja('a1');
  assert (pg_temp.n('a1')).nivel = 3 and not pg_temp.mio('a1') ? 'vuelve', pg_temp.mio('a1')::text;
end $$;

-- 5. Nadie baja sin su aviso entero: aunque lleve un año, si se cambian los días o si se apagó por medio. Con 0, nunca. Quien no ha hecho ninguno, desde que subió.
do $$
begin
  perform pg_temp.pon('a1', 60, 2, 365);
  perform privado.repasar_niveles(), privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 2 and (pg_temp.n('a1')).baja_en = now() + interval '15 days';
  perform pg_temp.pasan('a1', 20);
  -- Se tocó después del aviso: se avisa otra vez.
  insert into public.funciones_cambios (funcion, clave, antes, despues, en) values ('niveles', 'niv_dias_inactivo', '90', '60', now() - interval '1 hour');
  perform pg_temp.ajusta('{"niv_dias_inactivo": 60}');
  assert not privado.ver_nivel(pg_temp.id('a1')) ? 'aviso', 'el viejo ya no vale';
  perform privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 2 and (pg_temp.n('a1')).baja_en = now() + interval '15 days' and pg_temp.novedades('a1') ~ '\| Llevas 385 días', pg_temp.novedades('a1');
  update public.funciones_cambios set clave = 'encendida', antes = 'false', despues = 'true' where funcion = 'niveles';
  perform pg_temp.pasan('a1', 16), privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 2, 'se encendió después del aviso';
  delete from public.funciones_cambios where funcion = 'niveles';
  -- Otros ajustes no lo mueven.
  insert into public.funciones_cambios (funcion, clave, antes, despues, en) values ('niveles', 'niv_km_oro', '5', '6', now());
  perform pg_temp.pasan('a1', 15), privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 1;
  delete from public.funciones_cambios where funcion = 'niveles';
  perform pg_temp.ajusta('{"niv_dias_inactivo": 0}');
  perform pg_temp.pon('a1', 60, 2, 900);
  perform privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 2 and pg_temp.novedades('a1') is null;
  perform pg_temp.ajusta('{"niv_dias_aviso": 5}');
  perform pg_temp.pon('a1', 0, 2, 84);
  update privado.niveles set ultimo_viaje = null where usuario_id = pg_temp.id('a1');
  perform privado.repasar_niveles();
  assert pg_temp.novedades('a1') is null;
  perform pg_temp.pasan('a1', 1), privado.repasar_niveles();
  assert (pg_temp.n('a1')).baja_en = now() + interval '5 days';
end $$;

-- 6. Km de más: verlas y ofertar van juntos, también si le eligen a él. El nuevo ve y oferta hasta 10, como siempre.
create function pg_temp.ve(quien text) returns text language sql as $$
  select pg_temp.soy(quien);
  select coalesce(string_agg(right(s.id::text, 2), ' ' order by s.id), 'nada') from public.solicitudes_cercanas() s;
$$;
create function pg_temp.oferta(quien text, cual text) returns void language sql as $$
  select pg_temp.soy(quien);
  select from public.enviar_oferta(gen_random_uuid(), pg_temp.ped(cual), 100, 'CUP');
$$;
do $$
declare q text;
begin
  perform pg_temp.ajusta('{}');
  delete from public.solicitudes where cliente_id in (select pg_temp.id(quien) from gente);
  -- c3 a unos 5 km, c1 a 11 y c2 a 13.
  insert into public.solicitudes (id, cliente_id, origen, ciudad)
  select pg_temp.ped(c), pg_temp.id(c), extensions.st_setsrid(extensions.st_makepoint(-79.95, lat), 4326), 'Nivelandia'
  from (values ('c1', 22.5), ('c2', 22.52), ('c3', 22.445)) x(c, lat);
  perform pg_temp.pon('a1', 60, 2), pg_temp.pon('a2', 300, 3);
  delete from privado.niveles where usuario_id = pg_temp.id('a4');
  assert pg_temp.ve('a4') = 'c3' and pg_temp.ve('a1') = 'c1 c3' and pg_temp.ve('a2') = 'c1 c2 c3', concat_ws(' · ', pg_temp.ve('a4'), pg_temp.ve('a1'), pg_temp.ve('a2'));
  perform pg_temp.falla($q$select pg_temp.oferta('a4', 'c1')$q$, 'PT404');
  perform pg_temp.falla($q$select pg_temp.oferta('a1', 'c2')$q$, 'PT404');
  perform pg_temp.oferta('a4', 'c3'), pg_temp.oferta('a1', 'c1'), pg_temp.oferta('a2', 'c2');
  -- Aunque pongan menos al tercero, subir no quita.
  perform pg_temp.ajusta('{"niv_km_plata": 4, "niv_km_oro": 0}');
  assert pg_temp.ve('a2') = 'c1 c2 c3' and pg_temp.mio('a2') -> 'km' = '[0, 4, 4]';
  perform pg_temp.ajusta('{}', false);
  assert pg_temp.ve('a2') = 'c3';
  perform pg_temp.falla($q$select pg_temp.oferta('a2', 'c1')$q$, 'PT404');
  -- Le eligen a él, a 11 km.
  foreach q in array array['1', '2'] loop
    delete from public.solicitudes where cliente_id = pg_temp.id('c1');
    perform pg_temp.ajusta('{}'), pg_temp.pon('a1', 0, q::integer), pg_temp.soy('c1');
    perform public.pedir_viaje(pg_temp.ped('c1'), 22.5, -79.95, 'Nivelandia', p_ficha => 'nivelficha59');
    assert (select count(*) from public.pedidos_preferidos where solicitud_id = pg_temp.ped('c1')) = q::integer - 1, q;
  end loop;
end $$;

-- 7. La insignia: en la ficha y en la oferta, con el nombre de ahora, si él quiere. El primero no lleva.
do $$
declare q text;
begin
  perform pg_temp.pon('a1', 60, 2), pg_temp.oferta('a1', 'c3'), pg_temp.soy('c3');
  assert (select f.nivel from public.fichas(array['nivelficha59']) f) = 'Plata';
  assert (select array_agg(o.nivel order by o.nivel) from public.ofertas_recibidas(pg_temp.ped('c3')) o) = array['Plata', null], 'a4 es nuevo';
  perform pg_temp.ajusta('{"niv_nombres": ["Uno", "Dos", "Tres"]}');
  assert (select f.nivel from public.fichas(array['nivelficha59']) f) = 'Dos';
  perform pg_temp.soy('a1');
  perform public.ensenar_en_ficha(p_nivel => false), public.ensenar_en_ficha(p_tarifa => true);
  assert public.mi_nivel() -> 'ensena' = 'false';
  perform pg_temp.soy('c3');
  assert (select f.nivel is null from public.fichas(array['nivelficha59']) f) and (select bool_and(o.nivel is null) from public.ofertas_recibidas(pg_temp.ped('c3')) o);
  perform pg_temp.soy('a1');
  perform public.ensenar_en_ficha(p_nivel => true);
end $$;

-- 8. El descuento: vale el mayor, no se suman, y el de invitar sigue en lo suyo.
create function pg_temp.trato(quien text) returns text language sql as $$
  select concat_ws(' ', d.porciento, d.por, (select trim_scale(t.importe) from public.tarifa_de(pg_temp.id(quien)) t))
  from (select 1) una left join privado.descuentos_de(pg_temp.id(quien)) d on true;
$$;
create function pg_temp.mira(quien text) returns jsonb language sql as $$
  select pg_temp.soy(quien);
  select public.mi_pago();
$$;
do $$
declare pct integer; r jsonb;
begin
  perform pg_temp.ajusta('{}');
  delete from public.solicitudes where cliente_id in (select pg_temp.id(quien) from gente);
  update public.funciones set valores = '{"ref_meta": 500, "ref_meta_2": 3}' where clave = 'referidos';
  perform pg_temp.pon('a2', 60, 2);
  assert pg_temp.trato('a2') = '500', 'Plata, 0 %: ' || pg_temp.trato('a2');
  perform pg_temp.pon('a2', 300, 3);
  assert pg_temp.trato('a2') = '5 nivel 475', pg_temp.trato('a2');
  assert not privado.mis_premios(pg_temp.id('a2')) -> 'descuento' ? 'tiene', 'el de invitar no lo tiene';
  perform pg_temp.invitan('a2', 3);
  assert pg_temp.trato('a2') = '10 invitados 450', 'ni 15 ni 5: ' || pg_temp.trato('a2');
  perform pg_temp.ajusta('{"niv_descuento_oro": 10}');
  assert pg_temp.trato('a2') = '10 invitados 450', 'iguales';
  perform pg_temp.ajusta('{"niv_descuento_oro": 20}');
  assert pg_temp.trato('a2') = '20 nivel 400', pg_temp.trato('a2');
  perform pg_temp.soy('ad');
  assert public.control_ficha(pg_temp.id('a2')) -> 'descuento' = '20'
    and public.control_referidos(jsonb_build_object('invita', pg_temp.id('a2'))) -> 'descuento' = '10', 'en Invitar, el de invitar';
  assert privado.mis_premios(pg_temp.id('a2')) -> 'descuento' @> '{"porciento": 10, "tiene": true}';
  perform pg_temp.ajusta('{"niv_descuento_oro": 20}', false);
  assert pg_temp.trato('a2') = '10 invitados 450', 'apagada, queda el de invitar';
  delete from public.referidos where invita_id = pg_temp.id('a2');
  assert pg_temp.trato('a2') = '500', pg_temp.trato('a2');
  -- Pesos enteros y a su favor; nunca menos que el segundo, ni para un cliente.
  foreach pct in array array[1, 7, 33, 50] loop
    perform pg_temp.ajusta(jsonb_build_object('niv_descuento_plata', pct, 'niv_descuento_oro', 0));
    assert pg_temp.trato('a2') = format('%s nivel %s', pct, 500 * (100 - pct) / 100), pg_temp.trato('a2');
  end loop;
  update public.tarifas set importe = 1 where id = '59000000-0000-0000-0000-000000000001';
  assert (select t.importe from public.tarifa_de(pg_temp.id('a2')) t) = 1, 'nunca gratis';
  update public.tarifas set importe = 500 where id = '59000000-0000-0000-0000-000000000001';
  update public.perfiles set disponible = false, rol = 'cliente' where id = pg_temp.id('a2');
  assert privado.descuento_de(pg_temp.id('a2')) is null;
  update public.perfiles set rol = 'conductor', telefono_visible = true where id = pg_temp.id('a2');
end $$;

-- 9. Lo que ya se debe no cambia: ni al subir, ni al bajar, ni al apagarla. Lo siguiente, sí. Mirar, deber y lo que ve control dicen lo mismo.
do $$
declare r jsonb; e public.pagos_esperados;
begin
  perform pg_temp.ajusta('{}');
  perform set_config('cobro.plazo', 'si', true);
  update public.licencias set hasta = now() - interval '2 days' where usuario_id = pg_temp.id('a2');
  perform set_config('cobro.plazo', '', true);
  perform pg_temp.pon('a2', 199);
  assert pg_temp.mira('a2') #> '{plan,importe}' = '500';
  perform pg_temp.viaja('a2');
  r := pg_temp.mira('a2');
  assert privado.nivel_de(pg_temp.id('a2')) = 3 and r #> '{plan,importe}' = '500' and not r -> 'plan' ? 'descuento'
    and r ->> 'despues' = 'Tu plan es «Normal»: 475 CUP cada 30 días.', r::text;
  -- Paga los 500 justos: valen sus 30 días.
  perform pg_temp.soy('ad');
  perform public.control_registrar_pago(gen_random_uuid(), pg_temp.id('a2'), 'manual', 500, 'Captura');
  r := pg_temp.mira('a2');
  assert r -> 'plan' = '{"nombre": "Normal", "importe": 475, "moneda": "CUP", "dias": 30, "descuento": {"por": "nivel", "porciento": 5, "antes": 500}}', r::text;
  -- Le toca otra vez, ya rebajado, y a mitad pierde el nivel.
  perform set_config('cobro.plazo', 'si', true);
  update public.licencias set hasta = now() + interval '3 days' where usuario_id = pg_temp.id('a2');
  perform set_config('cobro.plazo', '', true);
  e := public.esperar_pago(pg_temp.id('a2'));
  assert (e.importe, e.descuento, e.importe_entero, e.descuento_por) = (475, 5, 500, 'nivel'), e::text;
  update privado.niveles set nivel = 1 where usuario_id = pg_temp.id('a2');
  assert pg_temp.mira('a2') -> 'plan' = r -> 'plan' and public.esperar_pago(pg_temp.id('a2')) = e;
  perform pg_temp.ajusta('{"niv_descuento_oro": 50}', false);
  assert pg_temp.mira('a2') -> 'plan' = r -> 'plan' and public.esperar_pago(pg_temp.id('a2')) = e;
  perform pg_temp.soy('ad');
  perform public.control_registrar_pago(gen_random_uuid(), pg_temp.id('a2'), 'manual', 475, 'Captura', p_otro_mas => true);
  assert pg_temp.mira('a2') -> 'plan' = '{"nombre": "Normal", "importe": 500, "moneda": "CUP", "dias": 30}', pg_temp.mira('a2')::text;
  -- Lo que se debía de antes de los niveles es por invitar.
  assert privado.ver_descuento(10, 500, null) = '{"por": "invitados", "porciento": 10, "antes": 500}' and privado.ver_descuento(null, null, null) is null;
end $$;

-- 10. Control: el nivel y por qué en la ficha, y el filtro. Al apagarla, cuántos lo pierden. Los avisos se ajustan con sus límites.
do $$
declare r jsonb; cambiada timestamptz;
begin
  perform pg_temp.ajusta('{}');
  perform pg_temp.pon('a1', 60, 2), pg_temp.pon('a2', 300, 3), pg_temp.soy('ad');
  r := public.control_ficha(pg_temp.id('a1')) -> 'nivel';
  assert r @> '{"nivel": 2, "nombre": "Plata", "viajes": 60, "invitados": 0}' and r ? 'desde', r::text;
  assert not public.control_ficha(pg_temp.id('c1')) ? 'nivel';
  r := public.control_conductores('{"ciudad": "Nivelandia", "nivel": "3"}') -> 'filas';
  assert jsonb_array_length(r) = 1 and r -> 0 @> jsonb_build_object('id', pg_temp.id('a2'), 'nivel', 3), r::text;
  r := public.control_conductores('{"ciudad": "Nivelandia", "nivel": 1}') -> 'filas';
  assert jsonb_array_length(r) = 2 and r::text !~ '"nivel":', r::text;
  perform pg_temp.falla($q$select public.control_conductores('{"nivel": "4"}')$q$, '22023');
  assert privado.en_marcha('niveles') >= 2;
  select f.cambiada_en into cambiada from public.funciones f where f.clave = 'niveles';
  perform pg_temp.falla(format('select public.control_cambiar_funcion(''niveles'', %L, ''{"niv_dias_aviso": 21}'')', cambiada), '22023', 'niv_dias_aviso');
  assert public.control_cambiar_funcion('niveles', cambiada, '{"niv_dias_aviso": 20}')::text ~ '"niv_dias_aviso": 20';
end $$;

-- 10 bis. Si el nivel falla, el viaje termina y se cuenta igual; el nivel lo da el repaso.
alter table privado.novedades add constraint prueba_falla check (tipo <> 'niveles') not valid;
do $$
declare v uuid;
begin
  perform pg_temp.ajusta('{}');
  perform pg_temp.pon('a2', (privado.valores_funcion('niveles') ->> 'niv_plata_viajes')::integer - 1);
  v := pg_temp.viaja('a2');
  assert (select s.estado from public.solicitudes s where s.id = v) = 'completada';
  assert (pg_temp.n('a2')).viajes = (privado.valores_funcion('niveles') ->> 'niv_plata_viajes')::integer and (pg_temp.n('a2')).nivel = 1, pg_temp.n('a2')::text;
end $$;
alter table privado.novedades drop constraint prueba_falla;
do $$
begin
  perform privado.repasar_niveles();
  assert (pg_temp.n('a2')).nivel = 2, pg_temp.n('a2')::text;
end $$;

-- 11. Nadie lo toca por fuera, y al borrar la cuenta se va.
do $$
declare f text;
begin
  assert not has_table_privilege('authenticated', 'privado.niveles', 'select') and not has_table_privilege('anon', 'privado.niveles', 'select');
  assert (select c.relrowsecurity from pg_class c where c.oid = 'privado.niveles'::regclass);
  assert not has_column_privilege('authenticated', 'public.perfiles', 'ficha_nivel', 'update');
  foreach f in array array['privado.revisar_nivel(uuid)', 'privado.repasar_niveles(integer)', 'privado.nivel_de(uuid)', 'privado.ver_nivel(uuid)', 'privado.insignia_de(uuid)',
    'privado.ventaja_nivel(uuid, text)', 'privado.descuento_de(uuid)', 'privado.descuentos_de(uuid)', 'privado.descuento_invitados(uuid)', 'privado.contar_para_nivel()'] loop
    assert not has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'), f;
  end loop;
  foreach f in array array['public.mi_nivel()', 'public.ensenar_en_ficha(boolean, boolean, boolean, boolean)', 'public.fichas(text[])', 'public.ofertas_recibidas(uuid)'] loop
    assert has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'), f;
  end loop;
  perform pg_temp.falla($q$select pg_temp.mio('c1')$q$, '23514', 'rol');
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.falla('select public.mi_nivel()', '42501');
  delete from auth.users where id = pg_temp.id('a1');
  assert pg_temp.n('a1') is null;
  assert (select count(*) from cron.job where jobname = 'repasar-niveles') = 1;
end $$;

select '«Mi nivel» ' || current_setting('prueba.mio') as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 59 niveles'
