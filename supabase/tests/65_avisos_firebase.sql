-- Pruebas de los avisos con la app cerrada (7.1): de quién es cada código, que nadie los lee ni pone los de otro, cuándo se manda, qué se manda
-- y que un fallo no estropea el pedido. Nada sale de verdad: pg_net espera a confirmar, y esto se deshace. Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000650' || quien)::uuid $$;
create function pg_temp.cosa(cual text) returns uuid language sql as $$ select md5('0650' || cual)::uuid $$;
create function pg_temp.codigo(cual text) returns text language sql as $$ select 'codigo-de-prueba-0650-' || cual $$;
-- Cada quien, con su sesión s1 si no se dice otra.
create function pg_temp.soy(quien text, sesion text default 's1') returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'session_id', pg_temp.cosa(quien || sesion)))::text, true);
$$;
create function pg_temp.falla(orden text, codigo text) returns void language plpgsql as $$
declare hubo text;
begin
  begin execute orden; exception when others then hubo := sqlstate; end;
  assert hubo is not distinct from codigo, format('esperaba %s y hubo %s en: %s', codigo, hubo, orden);
end $$;
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.puestos() returns text language sql security definer as $$
  select coalesce(string_agg(right(c.usuario_id::text, 2) || ':' || right(c.codigo, 2), ' ' order by c.codigo), '')
  from privado.codigos_aviso c where c.codigo like pg_temp.codigo('%');
$$;
-- Lo que se iba a mandar desde la última vez que se miró: tipo y códigos.
create temp table visto (id bigint);
create function pg_temp.sale() returns text language plpgsql security definer as $$
declare r text;
begin
  select coalesce(string_agg((q.b ->> 'tipo') || ':' || (select string_agg(right(x, 2), ',' order by x) from jsonb_array_elements_text(q.b -> 'codigos') x),
      ' ' order by q.id), '') into r
  from (select id, convert_from(body, 'UTF8')::jsonb as b from net.http_request_queue where url = 'https://prueba-0650.test/'
          and id not in (select v.id from visto v)) q;
  insert into visto select id from net.http_request_queue where url = 'https://prueba-0650.test/';
  return r;
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- c1 cliente · c2 otro cliente · a1, a2 y a3 conductores
insert into auth.users (id, email) select pg_temp.id(s), 'avisos-0650-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'a1', 'a2', 'a3']) s;
insert into auth.sessions (id, user_id) select pg_temp.cosa(q || s), pg_temp.id(q) from unnest(array['c1', 'c2', 'a1', 'a2', 'a3']) q, unnest(array['s1', 's2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en, quiere_ayudar)
select pg_temp.id(s), 'Aviso ' || s, case when s like 'a%' then 'conductor' else 'cliente' end::public.rol_usuario, 'Avisolandia', '+53 5 965 000' || n,
       s like 'a%', 'SRID=4326;POINT(-79.95 22.4)', now(), s like 'a%'
from unnest(array['c1', 'c2', 'a1', 'a2', 'a3']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P96500' || right(s, 1), 'Roja' from unnest(array['a1', 'a2', 'a3']) s;
insert into public.dispositivos (usuario_id, instalacion_id, version_app)
select pg_temp.id(s), 'avisos-0650-' || s, '0.3.0' from unnest(array['c1', 'c2', 'a1', 'a2', 'a3']) s;
insert into public.licencias (usuario_id, hasta) select pg_temp.id(s), now() + interval '30 days' from unnest(array['c1', 'c2', 'a1', 'a2', 'a3']) s
on conflict do nothing;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.perfiles set disponible = true where ciudad = 'Avisolandia' and rol = 'conductor';
update public.funciones set encendida = false, valores = '{}' where clave = 'avisos';
update public.funciones set encendida = true, valores = '{}', desde_version = '0.3.0' where clave = 'auxilio';
delete from vault.secrets where name in ('avisos_url', 'avisos_clave');

-- 1. Permisos: los códigos no los lee ni los toca nadie directamente, y olvidarlos es solo cosa de la función que manda.
do $$
declare quien text;
begin
  assert (select relrowsecurity from pg_class where oid = 'privado.codigos_aviso'::regclass);
  foreach quien in array array['anon', 'authenticated'] loop
    assert not has_table_privilege(quien, 'privado.codigos_aviso', 'select, insert, update, delete'), quien;
    assert not has_function_privilege(quien, 'public.olvidar_codigos_aviso(text[])', 'execute'), quien;
    assert not has_function_privilege(quien, 'privado.avisar_telefono(public.parte_viaje, uuid, text, uuid)', 'execute'), quien;
  end loop;
  assert not has_function_privilege('anon', 'public.apuntar_codigo_aviso(text)', 'execute');
  assert not has_function_privilege('anon', 'public.quitar_codigo_aviso()', 'execute');
  assert has_function_privilege('service_role', 'public.olvidar_codigos_aviso(text[])', 'execute');
end $$;

-- 2. Apagada no se apunta nada. Encendida, cada cual el suyo.
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select * from privado.codigos_aviso', '42501');
  perform pg_temp.falla(format('select public.apuntar_codigo_aviso(%L)', pg_temp.codigo('c1')), 'PT410');
  perform public.quitar_codigo_aviso();
  perform pg_temp.base('update public.funciones set encendida = true where clave = ''avisos''');
  perform public.apuntar_codigo_aviso(pg_temp.codigo('c1'));
  perform public.apuntar_codigo_aviso(pg_temp.codigo('c1'));
  perform pg_temp.soy('c1', 's2');
  perform public.apuntar_codigo_aviso(pg_temp.codigo('k2'));
  assert pg_temp.puestos() = 'c1:c1 c1:k2', 'una cuenta en dos teléfonos: ' || pg_temp.puestos();
  -- Lo que no parece un código, no entra. Ni quien no tiene sesión.
  perform pg_temp.falla($q$select public.apuntar_codigo_aviso('corto')$q$, '23514');
  perform pg_temp.falla($q$select public.apuntar_codigo_aviso(repeat('a', 30) || ' {"x": 1}')$q$, '23514');
  perform set_config('request.jwt.claims', '{"role": "authenticated"}', true);
  perform pg_temp.falla(format('select public.apuntar_codigo_aviso(%L)', pg_temp.codigo('zz')), '42501');
end $$;

-- 3. Nadie pone un código a nombre de otro ni le quita el suyo, tampoco diciendo su sesión. Al cambiar el código del teléfono, sustituye al de antes.
do $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id('c2'), 'role', 'authenticated',
    'session_id', pg_temp.cosa('c1s1'))::text, true);
  perform public.quitar_codigo_aviso();
  assert pg_temp.puestos() = 'c1:c1 c1:k2', pg_temp.puestos();
  perform pg_temp.soy('c2');
  perform public.apuntar_codigo_aviso(pg_temp.codigo('d1'));
  perform public.apuntar_codigo_aviso(pg_temp.codigo('d2'));
  assert pg_temp.puestos() = 'c1:c1 c2:d2 c1:k2', pg_temp.puestos();
  perform public.quitar_codigo_aviso();
  assert pg_temp.puestos() = 'c1:c1 c1:k2', 'solo el suyo: ' || pg_temp.puestos();
  -- El mismo teléfono con otra cuenta: los avisos de la anterior dejan de llegarle.
  perform public.apuntar_codigo_aviso(pg_temp.codigo('k2'));
  assert pg_temp.puestos() = 'c1:c1 c2:k2', pg_temp.puestos();
end $$;
reset role;

-- 4. Se va al salir de la cuenta, al borrarla y cuando Firebase dice que ya no vale.
delete from auth.sessions where id = pg_temp.cosa('c2s1');
do $$ begin assert pg_temp.puestos() = 'c1:c1', pg_temp.puestos(); end $$;
insert into auth.sessions (id, user_id) values (pg_temp.cosa('c2s1'), pg_temp.id('c2'));
insert into privado.codigos_aviso (sesion, usuario_id, codigo) values (pg_temp.cosa('c2s1'), pg_temp.id('c2'), pg_temp.codigo('d3'));
delete from auth.users where id = pg_temp.id('c2');
do $$ begin assert pg_temp.puestos() = 'c1:c1', pg_temp.puestos(); end $$;
insert into privado.codigos_aviso (sesion, usuario_id, codigo) values (pg_temp.cosa('c1s2'), pg_temp.id('c1'), pg_temp.codigo('k2'));
set local role service_role;
select public.olvidar_codigos_aviso(array[pg_temp.codigo('k2'), 'otro']) \g /dev/null
reset role;
do $$ begin assert pg_temp.puestos() = 'c1:c1', pg_temp.puestos(); end $$;

-- 5. Sin las claves en Vault no se manda nada, y el pedido sigue.
insert into privado.codigos_aviso (sesion, usuario_id, codigo)
select pg_temp.cosa(q || 's1'), pg_temp.id(q), pg_temp.codigo(q) from unnest(array['a1', 'a2']) q;
create function pg_temp.pedir(cual text) returns void language plpgsql as $$
begin
  perform pg_temp.soy('c1');
  perform public.pedir_viaje(pg_temp.cosa(cual), 22.4, -79.95, 'Avisolandia');
end $$;
create function pg_temp.ofertar(quien text, oferta text, pedido text, precio numeric) returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.enviar_oferta(pg_temp.cosa(oferta), pg_temp.cosa(pedido), precio, 'CUP');
end $$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;
do $$
begin
  perform pg_temp.pedir('p1');
  perform pg_temp.ofertar('a1', 'o1', 'p1', 100);
  assert pg_temp.sale() = '', 'sin claves';
end $$;
reset role;
select vault.create_secret('https://prueba-0650.test/', 'avisos_url'), vault.create_secret('clave-de-prueba', 'avisos_clave') \g /dev/null

-- 6. Cada aviso a quien le toca, y nada más: retirar un precio, repetir o cancelar no avisa.
set local role authenticated;
do $$
begin
  perform pg_temp.ofertar('a2', 'o2', 'p1', 120);
  assert pg_temp.sale() = 'precio:c1';
  perform public.enviar_oferta(pg_temp.cosa('o2'), pg_temp.cosa('p1'), 120, 'CUP');
  assert pg_temp.sale() = '', 'repetir la misma';
  -- En otra transacción: aquí la hora no avanza, así que se atrasan las que hay.
  perform pg_temp.base('update public.ofertas set creada_en = creada_en - interval ''1 minute''');
  perform public.retirar_oferta(pg_temp.cosa('o2'));
  assert pg_temp.sale() = '', 'retirar no es un precio nuevo';

  perform pg_temp.soy('c1');
  perform public.aceptar_oferta(pg_temp.cosa('o1'));
  assert pg_temp.sale() = 'viaje:a1', 'solo al elegido';
  perform pg_temp.soy('a1');
  perform public.ya_llegue(pg_temp.cosa('p1'));
  assert pg_temp.sale() = 'llego:c1';
  perform public.ya_llegue(pg_temp.cosa('p1'));
  assert pg_temp.sale() = '', 'repetirlo no avisa otra vez';
  perform pg_temp.base('update public.solicitudes set llegada_en = llegada_en - interval ''1 minute''');
  perform public.terminar_viaje(pg_temp.cosa('p1'));
  assert pg_temp.sale() = '', 'terminar no es llegar';

  -- La ayuda: a los de cerca, no a quien la pide. a3 también está cerca, pero no tiene código.
  perform public.pedir_auxilio(pg_temp.cosa('x1'), 'Ponche', 'Llámame al 50000000', false, 22.4, -79.95);
  assert pg_temp.sale() = 'ayuda:a2';
  perform pg_temp.soy('a3');
  perform public.voy(pg_temp.cosa('x1'));
  assert pg_temp.sale() = '', 'quien pide se entera por otro lado';
end $$;
reset role;

-- 7. Lo que sale: el tipo, cuánto espera y a qué teléfonos. Ni textos, ni nombres, ni teléfonos, ni de qué pedido es.
do $$
declare q record;
begin
  perform privado.avisar_telefono('conductor', pg_temp.id('a2'), 'pedido', pg_temp.cosa('p1'));
  select convert_from(body, 'UTF8')::jsonb as b, headers as h into strict q from net.http_request_queue
  where url = 'https://prueba-0650.test/' and id not in (select v.id from visto v);
  assert q.b = jsonb_build_object('tipo', 'pedido', 'segundos', 1800, 'codigos', array[pg_temp.codigo('a2')]), q.b::text;
  assert q.h ->> 'x-avisos-clave' = 'clave-de-prueba';
  assert pg_temp.sale() = 'pedido:a2';
end $$;

-- 8. Control decide cuáles salen. Apagada, ninguno.
update public.funciones set valores = '{"avi_elegido": false, "avi_minutos": 5}' where clave = 'avisos';
do $$
begin
  perform privado.avisar_telefono('conductor', pg_temp.id('a2'), 'pedido', pg_temp.cosa('p1'));
  assert pg_temp.sale() = '', 'ese está quitado';
  update public.funciones set valores = '{}', encendida = false where clave = 'avisos';
  perform privado.avisar_telefono('conductor', pg_temp.id('a2'), 'pedido', pg_temp.cosa('p1'));
  assert pg_temp.sale() = '', 'apagada';
end $$;
update public.funciones set encendida = true where clave = 'avisos';

-- 9. Si mandarlo falla, el precio llega igual y el aviso en vivo también.
alter table privado.codigos_aviso rename to codigos_aviso_rota;
set local role authenticated;
do $$
begin
  perform pg_temp.pedir('p2');
  perform pg_temp.ofertar('a2', 'o3', 'p2', 90);
  perform pg_temp.soy('c1');
  assert (select count(*) from public.ofertas_recibidas(pg_temp.cosa('p2'))) = 1;
end $$;
reset role;
do $$ begin
  assert exists (select 1 from realtime.messages m where m.topic = 'cliente:' || pg_temp.id('c1') and m.event = 'ofertas'
    and m.payload ->> 'solicitud' = pg_temp.cosa('p2')::text), 'el aviso en vivo sale';
end $$;
rollback;
\echo '✔ 65 avisos con la app cerrada'
