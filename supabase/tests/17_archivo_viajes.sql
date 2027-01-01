-- Pruebas del archivo de viajes (4.3): cada uno ve solo los suyos, por páginas, y el contacto respeta lo que se oculta.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- c1 y c2 clientes · a1 enseña todo · a2 oculta teléfono y chapa y no quiere que le guarden
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000d' || s)::uuid, 'archivo-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'a1', 'a2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, guardable, ficha_chapa) values
  ('00000000-0000-0000-0000-000000000dc1', 'Clara', 'cliente', 'Archivolandia', '+53 5 111 0001', false, true, true),
  ('00000000-0000-0000-0000-000000000dc2', 'Carlos', 'cliente', 'Archivolandia', null, false, true, true),
  ('00000000-0000-0000-0000-000000000da1', 'Ana Ruiz', 'conductor', 'Archivolandia', '+53 5 111 0011', true, true, true),
  ('00000000-0000-0000-0000-000000000da2', 'Abel Mora', 'conductor', 'Archivolandia', '+53 5 111 0012', true, true, true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-000000000da1', 'moto', 'Suzuki', 'P111-001', 'Roja', 1),
  ('00000000-0000-0000-0000-000000000da2', 'moto', 'MZ', 'P111002', 'Gris', 1);
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles where ciudad = 'Archivolandia' and rol = 'conductor';
-- Con las reglas del alta no se puede ocultar el teléfono siendo conductor: se hace como la base, después.
set local session_replication_role = replica;
update public.perfiles set telefono_visible = false, ficha_chapa = false, guardable = false
where id = '00000000-0000-0000-0000-000000000da2';
set local session_replication_role = origin;

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-000000000d' || quien)::uuid;
$$;
create function pg_temp.viaje(n int, cliente text, conductor text, estado public.estado_solicitud, hace interval)
returns void language plpgsql as $$
declare
  s uuid := ('10000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
  o uuid := ('20000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
begin
  insert into public.solicitudes (id, cliente_id, origen, ciudad, punto_referencia, destino_texto, destino, estado,
      recogida_en, cerrada_en, cancelada_por, conductor_id)
  values (s, pg_temp.id(cliente), 'SRID=4326;POINT(-79.95 22.4)', 'Archivolandia', 'Portal ' || n, 'Destino ' || n,
      'SRID=4326;POINT(-79.96 22.41)', estado, now() - hace,
      case when estado in ('completada', 'cancelada', 'caducada') then now() - hace end,
      case when estado = 'cancelada' then 'cliente'::public.parte_viaje end,
      pg_temp.id(conductor));
  if conductor is not null then
    insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, estado)
    values (o, s, pg_temp.id(conductor), 100 + n, 'CUP', 100, 'aceptada');
    update public.solicitudes set oferta_aceptada_id = o where id = s;
  end if;
end $$;

-- De c1: 12 terminados con a1 (n = hace n días), uno cancelado, uno con a2, uno sin cerrar, uno de hace 13 meses,
-- uno caducado, uno cancelado sin conductor y uno en curso. De c2: uno.
select pg_temp.viaje(n, 'c1', 'a1', 'completada', make_interval(days => n)) from generate_series(1, 12) n;
select pg_temp.viaje(20, 'c1', 'a1', 'cancelada', '2 hours'), pg_temp.viaje(21, 'c1', 'a2', 'completada', '3 hours'),
       pg_temp.viaje(22, 'c1', 'a1', 'asignada', '13 hours'), pg_temp.viaje(23, 'c1', 'a1', 'completada', '13 months'),
       pg_temp.viaje(24, 'c1', null, 'caducada', '1 day'), pg_temp.viaje(25, 'c1', null, 'cancelada', '1 day'),
       pg_temp.viaje(26, 'c1', 'a1', 'asignada', '1 hour'), pg_temp.viaje(30, 'c2', 'a2', 'completada', '1 day');

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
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
create function pg_temp.sol(n int) returns uuid language sql as $$
  select ('10000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.destinos(pagina jsonb) returns text language sql as $$
  select coalesce(string_agg(replace(x ->> 'destino', 'Destino ', ''), ',' order by i), '')
  from jsonb_array_elements(pagina -> 'viajes') with ordinality as e (x, i);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

do $$
declare una jsonb; otra jsonb; ultimo jsonb;
begin
  perform pg_temp.soy('c1');
  una := public.mis_viajes();
  assert pg_temp.destinos(una) = '22,20,21,1,2,3,4,5,6,7', pg_temp.destinos(una);
  assert (una ->> 'mas')::boolean, 'hay más';
  ultimo := una -> 'viajes' -> 9;
  otra := public.mis_viajes((ultimo ->> 'archivado')::timestamptz, (ultimo ->> 'id')::uuid);
  assert pg_temp.destinos(otra) = '8,9,10,11,12' and not (otra ->> 'mas')::boolean, pg_temp.destinos(otra);
  -- Solo lo nuevo.
  otra := public.mis_viajes(p_desde => (una -> 'viajes' -> 0 ->> 'archivado')::timestamptz);
  assert otra = '{"mas": false, "viajes": []}', otra::text;
  otra := public.mis_viajes(p_desde => (una -> 'viajes' -> 3 ->> 'archivado')::timestamptz);
  assert pg_temp.destinos(otra) = '22,20,21', pg_temp.destinos(otra);
  -- Columnas contadas: ni teléfono ni chapa.
  assert (select array_agg(k order by k) from jsonb_object_keys(una -> 'viajes' -> 0) k) =
    array['archivado', 'desde', 'destino', 'estado', 'fecha', 'id', 'lat', 'lon', 'moneda', 'nombre',
      'precio'], (una -> 'viajes' -> 0)::text;
  assert una::text !~ '111 00|P111', 'sin teléfono ni chapa';

  assert (select (telefono, chapa, marca, guardable, guardado) = ('+53 5 111 0011', 'P111-001', 'Suzuki', true, false)
    from public.viaje_contacto(pg_temp.sol(1))), 'contacto de quien lo enseña';
  -- Oculta teléfono y chapa y no quiere que le guarden.
  assert (select telefono is null and chapa is null and marca = 'MZ' and not guardable
    from public.viaje_contacto(pg_temp.sol(21))), 'lo oculto no sale';
  assert not exists (select 1 from public.viaje_contacto(pg_temp.sol(20))), 'un cancelado no da contacto';
  assert not exists (select 1 from public.viaje_contacto(pg_temp.sol(23))), 'ni uno de hace 13 meses';
  assert not exists (select 1 from public.viaje_contacto(pg_temp.sol(26))), 'el que está en curso no es del archivo';
  assert not exists (select 1 from public.viaje_contacto(pg_temp.sol(30))), 'ni el de otro';

  -- El otro cliente solo ve el suyo.
  perform pg_temp.soy('c2');
  assert pg_temp.destinos(public.mis_viajes()) = '30', 'solo los suyos';
  assert not exists (select 1 from public.viaje_contacto(pg_temp.sol(1))), 'no es suyo';

  -- El conductor: los suyos, sin punto de destino ni teléfono del cliente.
  perform pg_temp.soy('a2');
  una := public.mis_viajes();
  assert pg_temp.destinos(una) = '21,30', pg_temp.destinos(una);
  assert (una -> 'viajes' -> 0 ->> 'conductor')::boolean and una -> 'viajes' -> 0 ->> 'nombre' = 'Clara', 'con quién';
  assert not (una -> 'viajes' -> 0) ? 'lat', 'sin punto de destino';
  assert (select telefono is null and chapa is null and not guardable from public.viaje_contacto(pg_temp.sol(21))),
    'el conductor no conserva el teléfono';
  perform pg_temp.soy('a1');
  assert (select telefono is null from public.viaje_contacto(pg_temp.sol(22))), 'sin cerrar, a las 13 h: el conductor ya no lo ve';

  perform pg_temp.falla('select * from public.viajes_de(''00000000-0000-0000-0000-000000000dc1'')', '42501');
  set local role anon;
  perform pg_temp.falla('select public.mis_viajes()', '42501');
  perform pg_temp.falla('select * from public.viaje_contacto(pg_temp.sol(1))', '42501');
end $$;

rollback;
