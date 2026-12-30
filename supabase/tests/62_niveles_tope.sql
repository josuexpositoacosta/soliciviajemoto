-- Pruebas de lo que faltaba de los niveles (8H4) y del WhatsApp de ayuda en un negocio rechazado (8F13). Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000620' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'tope-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;

-- a1 trabaja · a2 invitó · a3 ni una cosa ni la otra · c1 y c2 clientes · ad administrador
create temp table gente (quien text primary key, conductor boolean) on commit drop;
insert into gente select s, s in ('a1', 'a2', 'a3') from unnest(array['a1', 'a2', 'a3', 'c1', 'c2', 'ad']) s;
insert into auth.users (id, email) select pg_temp.id(quien), 'tope-' || quien || '@prueba.test' from gente;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(quien), 'Tope' || quien || ' Inventado', case when conductor then 'conductor' else 'cliente' end::public.rol_usuario, 'Topelandia',
       '+53 5 962 00' || lpad(n::text, 2, '0'), conductor
from (select *, row_number() over (order by quien) as n from gente) g;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(quien), 'moto', 'Suzuki', 'P96200' || right(quien, 1), 'Roja' from gente where conductor;
insert into public.licencias (usuario_id, desde, conductor_desde, hasta)
select pg_temp.id(quien), now() - interval '200 days', case when conductor then now() - interval '200 days' end, now() + interval '20 days' from gente;
insert into public.dispositivos (usuario_id, instalacion_id, version_app) select pg_temp.id(quien), 'tope-telefono-' || quien, '0.5.0' from gente;
insert into public.fichas_publicas (id, conductor_id) values ('topeficha062', pg_temp.id('a1'));
update privado.telefonos_desde set desde = now() - interval '200 days' where usuario_id in (select pg_temp.id(quien) from gente);
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values
  ('62000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true), ('62000000-0000-0000-0000-000000000002', 'Otra', 400, 30, false);
\ir _tarjeta.sql
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30, dias_aviso_previo = 15,
  dias_aviso = '{7,3,1}', pago_automatico = false, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.funciones set encendida = false, valores = '{"ref_meta": 500, "ref_meta_2": 3}', desde_version = '0.4.0' where clave = 'referidos';
delete from public.funciones_cambios where funcion = 'niveles';

create function pg_temp.ajusta(cambios jsonb, si boolean default true) returns void language sql as $$
  update public.funciones set encendida = si, valores = cambios, desde_version = '0.5.0' where clave = 'niveles';
$$;
create function pg_temp.n(quien text) returns privado.niveles language sql as $$ select n from privado.niveles n where n.usuario_id = pg_temp.id(quien) $$;
create function pg_temp.viaja(cliente text, veces integer default 1) returns integer language plpgsql as $$
declare v uuid;
begin
  for i in 1..veces loop
    insert into public.solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, creada_en, recogida_en)
    values (gen_random_uuid(), pg_temp.id(cliente), pg_temp.id('a1'), extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326), 'Topelandia', 'asignada',
      now() - interval '3 hours', now() - interval '3 hours') returning id into v;
    perform pg_temp.soy(cliente);
    perform public.terminar_viaje(v);
    assert (select s.estado from public.solicitudes s where s.id = v) = 'completada', 'el viaje se hace igual';
  end loop;
  return (pg_temp.n('a1')).viajes;
end $$;

-- 1. Encendido y en 3 de inicio, también con Niveles apagada. Cada cliente lleva su cuenta y el mes siguiente empieza de cero.
do $$
begin
  perform pg_temp.ajusta('{}', false);
  assert privado.valores_funcion('niveles') @> '{"niv_tope_cliente": true, "niv_tope_viajes": 3}';
  assert pg_temp.viaja('c1', 3) = 3 and pg_temp.viaja('c1', 2) = 3, pg_temp.n('a1')::text;
  assert pg_temp.viaja('c2') = 4;
  -- Borrar los viajes no abre hueco.
  delete from public.solicitudes where conductor_id = pg_temp.id('a1');
  assert pg_temp.viaja('c1') = 4;
  perform pg_temp.ajusta('{}');
  assert pg_temp.viaja('c1') = 4;
  update privado.niveles_clientes set mes = (mes - interval '1 month')::date where conductor_id = pg_temp.id('a1');
  assert pg_temp.viaja('c1', 4) = 7, pg_temp.n('a1')::text;
  assert (select max(c.mes) from privado.niveles_clientes c where c.conductor_id = pg_temp.id('a1')) = date_trunc('month', now() at time zone 'America/Havana')::date;
end $$;

-- 2. Se cambia y se apaga; lo ya contado se queda. Lo hecho sin tope cuenta para el mes al volver a ponerlo.
do $$
begin
  perform pg_temp.ajusta('{"niv_tope_viajes": 5}');
  assert pg_temp.viaja('c1', 4) = 9;
  perform pg_temp.ajusta('{"niv_tope_viajes": 1}');
  assert pg_temp.viaja('c1') = 9 and pg_temp.viaja('c2', 2) = 10;
  perform pg_temp.ajusta('{"niv_tope_cliente": false}');
  assert pg_temp.viaja('c1', 6) = 16;
  perform pg_temp.ajusta('{"niv_tope_viajes": 10}');
  assert pg_temp.viaja('c1') = 16;
end $$;

-- 3. El que no suma es haber trabajado: quita el aviso de bajar y devuelve el nivel perdido.
do $$
begin
  perform pg_temp.ajusta('{"niv_plata_viajes": 10}');
  update privado.niveles set viajes = 60, nivel = 2, por = 'viajes', desde = now() - interval '95 days', ultimo_viaje = now() - interval '95 days',
    avisado_en = now() - interval '16 days', baja_en = now() - interval '1 day' where usuario_id = pg_temp.id('a1');
  assert pg_temp.viaja('c1') = 60 and (pg_temp.n('a1')).avisado_en is null and (pg_temp.n('a1')).ultimo_viaje > now() - interval '1 day';
  perform privado.repasar_niveles();
  assert (pg_temp.n('a1')).nivel = 2, 'no baja';
  update privado.niveles set nivel = 1, por = 'inactivo', bajado_en = now() - interval '1 day', ultimo_viaje = now() - interval '95 days' where usuario_id = pg_temp.id('a1');
  assert pg_temp.viaja('c1') = 60 and (pg_temp.n('a1')).nivel = 2, pg_temp.n('a1')::text;
end $$;

-- 4. El conductor recibe el número solo si hay tope. Control lo cambia con sus límites.
do $$
declare cambiada timestamptz; orden text;
begin
  perform pg_temp.ajusta('{"niv_tope_viajes": 4}');
  perform pg_temp.soy('a1');
  assert public.mi_nivel() -> 'tope_cliente' = '4', public.mi_nivel()::text;
  perform pg_temp.ajusta('{"niv_tope_cliente": false}');
  assert not public.mi_nivel() ? 'tope_cliente' and public.mi_nivel() ? 'ensena';
  perform pg_temp.soy('ad');
  foreach orden in array array['{"niv_tope_viajes": 0}', '{"niv_tope_viajes": 101}', '{"niv_tope_cliente": 3}'] loop
    select f.cambiada_en into cambiada from public.funciones f where f.clave = 'niveles';
    begin
      perform public.control_cambiar_funcion('niveles', cambiada, orden::jsonb);
      raise exception using errcode = 'P0004', message = 'entró ' || orden;
    exception when invalid_parameter_value then null;
    end;
  end loop;
  perform public.control_cambiar_funcion('niveles', cambiada, '{"niv_tope_cliente": true, "niv_tope_viajes": 7}');
  assert privado.valores_funcion('niveles') @> '{"niv_tope_cliente": true, "niv_tope_viajes": 7}';
end $$;

-- 5. De dónde sale el descuento: en la ficha, y contado aparte en la vista previa.
do $$
declare r jsonb; todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2'), pg_temp.id('a3')]; otra uuid := '62000000-0000-0000-0000-000000000002';
begin
  perform pg_temp.ajusta('{}');
  update privado.niveles set nivel = 3, viajes = 300 where usuario_id = pg_temp.id('a1');
  insert into public.referidos (invita_id, clase, estado, viajes, viajes_meta, puesto_en, hasta, contado_en)
  select pg_temp.id('a2'), 'conductor', 'cuenta', 5, 5, now() - interval '9 days', now() + interval '9 days', now() from generate_series(1, 3);
  perform pg_temp.soy('ad');
  assert public.control_ficha(pg_temp.id('a1')) @> '{"descuento": 5, "descuento_por": "nivel"}', public.control_ficha(pg_temp.id('a1'))::text;
  assert public.control_ficha(pg_temp.id('a2')) @> '{"descuento": 10, "descuento_por": "invitados"}';
  assert not public.control_ficha(pg_temp.id('a3')) ?| array['descuento', 'descuento_por'];
  r := public.control_vista_previa_tarifa(otra, todos);
  assert r @> '{"personas": 3, "con_descuento": 2, "con_descuento_nivel": 1, "con_descuento_invitados": 1}', r::text;
  r := public.control_vista_previa_tarifa(otra, array[pg_temp.id('a3'), pg_temp.id('c1')]);
  assert r @> '{"personas": 1, "no_conductores": 1}' and not r ?| array['con_descuento', 'con_descuento_nivel', 'con_descuento_invitados'], r::text;
  -- Quien ya tiene esa tarifa no cuenta. Quien tiene los dos descuentos, una vez: en el que se le aplica.
  update public.licencias set tarifa_id = otra where usuario_id = pg_temp.id('a1');
  insert into privado.niveles (usuario_id, viajes, nivel, desde) values (pg_temp.id('a2'), 300, 3, now()) on conflict (usuario_id) do update set nivel = 3;
  r := public.control_vista_previa_tarifa(otra, todos);
  assert r @> '{"personas": 2, "ya_la_tienen": 1, "con_descuento": 1, "con_descuento_invitados": 1}' and not r ? 'con_descuento_nivel', r::text;
end $$;

-- 6. Al buscarlo sale su nivel con las reglas de la insignia. Si no, la respuesta es la de siempre, sin la clave.
do $$
declare con jsonb; sin jsonb;
begin
  perform pg_temp.ajusta('{}');
  perform pg_temp.soy('c1');
  con := public.buscar_conductor('P962001') -> 0;
  assert con ->> 'nivel' = 'Oro' and con ->> 'id' = 'topeficha062', con::text;
  perform pg_temp.ajusta('{}', false);
  sin := public.buscar_conductor('P962001') -> 0;
  assert sin = con - 'nivel', sin::text;
  perform pg_temp.ajusta('{}');
  update public.perfiles set ficha_nivel = false where id = pg_temp.id('a1');
  assert public.buscar_conductor('P962001') -> 0 = sin;
  update public.perfiles set ficha_nivel = true where id = pg_temp.id('a1');
  update privado.niveles set nivel = 1 where usuario_id = pg_temp.id('a1');
  assert public.buscar_conductor('P962001') -> 0 = sin;
end $$;

-- 7. El WhatsApp de ayuda va solo al dueño y solo con el negocio rechazado. Sin número, no va.
do $$
declare r jsonb; el_negocio constant uuid := '62000000-0000-0000-0000-0000000000e1';
begin
  update public.funciones set encendida = true, valores = '{}', desde_version = '0.4.0' where clave = 'negocios';
  delete from privado.contactos_ayuda;
  insert into privado.contactos_ayuda (id, canal, dato, orden) values
    (gen_random_uuid(), 'telegram', 'ayudainventada', 1), (gen_random_uuid(), 'whatsapp', '5350000062', 2);
  perform pg_temp.soy('c1');
  perform public.guardar_negocio(el_negocio, jsonb_build_object('nombre', 'Taller Tope', 'lat', 22.406, 'lon', -79.964, 'direccion', 'Calle Inventada 62',
    'categoria', (select c.id from public.negocio_categorias c where c.nombre = 'Mecánico'), 'ciudad', 'Topelandia', 'telefono', '50006201',
    'horario', '[{"dias": [1, 2, 3], "de": "08:00", "a": "18:00"}]'::jsonb));
  r := public.enviar_negocio(el_negocio);
  assert r ->> 'estado' = 'por_revisar' and not r ? 'ayuda', r::text;
  perform pg_temp.soy('ad');
  r := public.control_negocio_decidir(el_negocio, (public.control_negocio(el_negocio) ->> 'cambiada_en')::timestamptz, 'rechazar', 'El sitio no es ese.');
  perform pg_temp.soy('c1');
  r := public.mis_negocios() #> '{filas,0}';
  assert r @> '{"estado": "rechazado", "motivo": "El sitio no es ese.", "ayuda": "5350000062"}', r::text;
  update privado.contactos_ayuda set activo = false, apagado_en = now() where canal = 'whatsapp';
  assert not public.mis_negocios() #> '{filas,0}' ? 'ayuda';
  update privado.contactos_ayuda set activo = true, apagado_en = null where canal = 'whatsapp';
  assert not public.enviar_negocio(el_negocio) ? 'ayuda', 'ya no está rechazado';
end $$;

-- 8. Se guarda solo el mes en curso, nadie lo toca por fuera y al borrar una cuenta se va.
do $$
begin
  assert (select count(distinct c.mes) from privado.niveles_clientes c where c.conductor_id = pg_temp.id('a1')) = 2;
  execute (select j.command from cron.job j where j.jobname = 'olvidar-niveles-clientes');
  assert (select array_agg(distinct c.mes) from privado.niveles_clientes c where c.conductor_id = pg_temp.id('a1'))
    = array[date_trunc('month', now() at time zone 'America/Havana')::date];
  assert not has_table_privilege('authenticated', 'privado.niveles_clientes', 'select') and not has_table_privilege('anon', 'privado.niveles_clientes', 'select');
  assert (select c.relrowsecurity from pg_class c where c.oid = 'privado.niveles_clientes'::regclass);
  assert not has_function_privilege('authenticated', 'privado.suma_para_nivel(uuid, uuid)', 'execute');
  assert exists (select 1 from privado.niveles_clientes c where c.cliente_id = pg_temp.id('c2'));
  delete from auth.users where id = pg_temp.id('c2');
  assert not exists (select 1 from privado.niveles_clientes c where c.cliente_id = pg_temp.id('c2'));
end $$;

rollback;
\echo '✔ 62 tope de niveles'
