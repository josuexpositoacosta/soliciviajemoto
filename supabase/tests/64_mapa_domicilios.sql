-- Pruebas de «dom» en transportes_en_mapa() (8L1 f): solo quien puede recibir un domicilio, y si no, la respuesta de siempre. Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000640' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
$$;
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.falla(orden text) returns void language plpgsql as $$
begin
  execute orden;
  assert false, 'tenía que fallar: ' || orden;
exception when insufficient_privilege then null;
end $$;
create function pg_temp.mapa() returns text language sql as $$
  select public.transportes_en_mapa('SRID=4326;POINT(-79.95 22.4)', 'Mapadomilandia', null, 10000)::text;
$$;
-- Como la contestaba la API cuando era una tabla.
create function pg_temp.de_antes() returns text language sql security definer as $$
  select coalesce(json_agg(x), '[]')::text from (select lat, lon, distancia_m, tipo, hace_min, ficha
    from privado.transportes('SRID=4326;POINT(-79.95 22.4)', 'Mapadomilandia', null, 10000)) x;
$$;
-- Qué puestos de la lista lo traen. Van por distancia: a1 es el 1.
create function pg_temp.los_llevan() returns integer[] language sql as $$
  select coalesce(array_agg(n::integer order by n), '{}') from json_array_elements(pg_temp.mapa()::json) with ordinality x(t, n) where t ->> 'dom' = 'true';
$$;

-- c1 cliente con la app nueva · c2 con la instalada · a1 y a5 los llevan (a5, con ficha) · a2 no los quiere · a3, app instalada · a4 nunca abrió la app
insert into auth.users (id, email) select pg_temp.id(s), 'mapadomi-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'a1', 'a2', 'a3', 'a4', 'a5']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en, acepta_domicilios)
select pg_temp.id(s), 'Mapa ' || s, case when s like 'a%' then 'conductor' else 'cliente' end::public.rol_usuario, 'Mapadomilandia', '+53 5 964 000' || n,
       s like 'a%', extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4 + 0.005 * right(s, 1)::integer), 4326), now(), s <> 'a2'
from unnest(array['c1', 'c2', 'a1', 'a2', 'a3', 'a4', 'a5']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P96400' || right(s, 1), 'Roja' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5']) s;
insert into public.dispositivos (usuario_id, instalacion_id, version_app)
select pg_temp.id(s), 'mapadomi-' || s, case when s in ('c2', 'a3') then '0.2.0' else '0.3.0' end from unnest(array['c1', 'c2', 'a1', 'a2', 'a3', 'a5']) s;
insert into public.licencias (usuario_id, hasta) select pg_temp.id(s), now() + interval '30 days' from unnest(array['c1', 'c2', 'a1', 'a2', 'a3', 'a4', 'a5']) s
on conflict do nothing;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.perfiles set disponible = true where ciudad = 'Mapadomilandia' and rol = 'conductor';
update public.funciones set encendida = false, valores = '{}', desde_version = '0.3.0' where clave = 'domicilio';
set local role authenticated;
do $$ begin
  perform pg_temp.soy('a5');
  perform public.activar_ficha(true, true, true);
end $$;

-- 1. Apagada, letra por letra lo de antes. Encendida, solo a1 y a5, y sin «dom» vuelve a ser lo de antes. A la app que no la entiende, lo de antes.
do $$
declare antes text;
begin
  perform pg_temp.soy('c1');
  antes := pg_temp.de_antes();
  assert json_array_length(antes::json) = 5 and antes !~ 'dom', antes;
  assert pg_temp.mapa() = antes, pg_temp.mapa();
  perform pg_temp.base('update public.funciones set encendida = true where clave = ''domicilio''');
  assert pg_temp.los_llevan() = '{1,5}', pg_temp.mapa();
  assert replace(pg_temp.mapa(), ',"dom":true', '') = antes and length(pg_temp.mapa()) = length(antes) + 2 * 11, pg_temp.mapa();
  perform pg_temp.soy('c2');
  assert pg_temp.mapa() = antes, 'la app instalada recibe lo mismo';
end $$;

-- 2. De quien no tiene ficha, a1, solo se sabe que los lleva.
do $$
declare uno json;
begin
  perform pg_temp.soy('c1');
  uno := pg_temp.mapa()::json -> 0;
  assert uno ->> 'ficha' is null and uno ->> 'dom' = 'true', uno::text;
  assert (select array_agg(k order by k) from json_object_keys(uno) k) = array['distancia_m', 'dom', 'ficha', 'hace_min', 'lat', 'lon', 'tipo'], uno::text;
end $$;

-- 3. Los mismos a los que les llega al pedirlo. Cambiar de idea se ve al momento, y un viaje cuenta como siempre.
do $$
begin
  perform pg_temp.soy('c1');
  assert (select r.conductores_cerca from public.pedir_domicilio(p_id => gen_random_uuid(), p_lat => 22.4, p_lon => -79.95, p_ciudad => 'Mapadomilandia',
    p_referencia => 'El parque', p_destino => 'Calle 1', p_destino_lat => 22.41, p_destino_lon => -79.96, p_nota => 'Zapatos', p_domicilio => '{"tipo": "Paquete",
    "tamano": "Una caja", "recibe": "Marta", "telefono": "+53 5 000 6400", "paga": "manda", "cerca": "Calle 1"}') r) = 2, 'a1 y a5';
  perform pg_temp.soy('a1');
  perform public.acepto_domicilios(false);
  perform pg_temp.soy('c1');
  assert pg_temp.los_llevan() = '{5}', pg_temp.mapa();
  perform pg_temp.soy('c2');
  assert (select r.conductores_cerca from public.pedir_viaje(gen_random_uuid(), 22.4, -79.95, 'Mapadomilandia') r) = 3, 'un viaje, los tres a menos de 2 km, lleven o no';
end $$;

-- 4. Sin nadie, una lista vacía. La de dentro, que dice quién es cada uno, no la llama nadie; sin sesión, ninguna.
do $$
begin
  perform pg_temp.soy('c1');
  assert public.transportes_en_mapa('SRID=4326;POINT(-79.95 20.5)', 'Mapadomilandia')::text = '[]';
  perform pg_temp.falla($q$select * from privado.transportes('SRID=4326;POINT(-79.95 22.4)', 'Mapadomilandia')$q$);
  set local role anon;
  perform pg_temp.falla($q$select public.transportes_en_mapa('SRID=4326;POINT(-79.95 22.4)', 'Mapadomilandia')$q$);
end $$;

reset role;
rollback;
