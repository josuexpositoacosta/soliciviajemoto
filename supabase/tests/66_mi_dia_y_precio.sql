-- Pruebas de los viajes de «Mi día» (lo que falta por apuntar, primero) y de que los mensajes dicen «precio».
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

create function pg_temp.id(n int) returns uuid language sql as $$ select ('00000000-0000-0000-0066-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n int) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(n), 'role', 'authenticated', 'email', 'midia-' || n || '@prueba.test')::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, dice text default null) returns void language plpgsql as $$
declare hubo text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    hubo := sqlstate;
    dijo := sqlerrm;
  end;
  assert hubo is not distinct from codigo and (dice is null or dijo is not distinct from dice),
    format('esperaba %s «%s» y hubo %s «%s» en: %s', codigo, dice, hubo, dijo, orden);
end $$;

-- 1 y 3, conductores · 2, cliente
insert into auth.users (id, email) select pg_temp.id(n), 'midia-' || n || '@prueba.test' from generate_series(1, 3) n;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(n), 'Persona ' || n, case n when 2 then 'cliente' else 'conductor' end::public.rol_usuario, 'Midialandia', '+53 5 966 000' || n, n <> 2
from generate_series(1, 3) n;

-- El viaje n lo hizo «conductor» para «cliente» hace «hace». Sin precio, es a acordar.
create function pg_temp.viaje(n int, hace interval, precio numeric, conductor int default 1, cliente int default 2, estado text default 'completada')
returns void language sql security definer as $$
  insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, cancelada_por, recogida_en, cerrada_en, conductor_id)
  values (pg_temp.id(1000 + n), pg_temp.id(cliente), 'SRID=4326;POINT(-79.95 22.4)', 'Midialandia', estado::public.estado_solicitud,
    case when estado = 'cancelada' then 'cliente'::public.parte_viaje end, now() - hace, now() - hace, pg_temp.id(conductor));
  insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, estado)
  values (pg_temp.id(2000 + n), pg_temp.id(1000 + n), pg_temp.id(conductor), precio, case when precio is not null then 'CUP' end, 100, 'aceptada');
  update public.solicitudes set oferta_aceptada_id = pg_temp.id(2000 + n) where id = pg_temp.id(1000 + n);
$$;
create function pg_temp.numeros(pagina jsonb) returns int[] language sql as $$
  select coalesce(array_agg(right(x ->> 'id', 3)::int order by i), '{}') from jsonb_array_elements(pagina -> 'viajes') with ordinality e(x, i);
$$;

-- 1 a 12, con precio, de tres en tres a la misma hora. 21 a 25, por apuntar, y más viejos que casi todos.
select pg_temp.viaje(n, interval '1 hour' * (1 + n / 3), 100) from generate_series(1, 12) n;
select pg_temp.viaje(n, interval '4 days' + interval '1 hour' * (n / 2), null) from generate_series(21, 25) n;
-- Ya no se apuntan: pasó el plazo, y cancelado.
select pg_temp.viaje(31, interval '7 days 1 minute', null), pg_temp.viaje(32, interval '5 days', null, estado => 'cancelada');
-- Lo que pidió como cliente, lo más nuevo de todo.
select pg_temp.viaje(n, interval '1 minute' * n, 100, conductor => 3, cliente => 1) from generate_series(41, 55) n;

grant execute on all functions in schema pg_temp to authenticated, anon;
set local role authenticated;

do $$
declare
  pagina jsonb; ultimo jsonb; vistos int[] := '{}'; todos int[]; antes jsonb; x jsonb; vueltas int := 0;
  bien constant int[] := '{21,23,22,25,24,2,1,5,4,3,8,7,6,11,10,9,12,32,31}';
begin
  perform pg_temp.soy(1);
  antes := public.mis_viajes(p_cuantos => 50);
  todos := pg_temp.numeros(public.mis_viajes_conductor(p_cuantos => 50));
  assert todos = bien, format('por apuntar, lo último, y sin lo que pidió: %s', todos);
  assert jsonb_array_length(antes -> 'viajes') = 34 and not antes::text like '%"falta"%', 'la de las instaladas, con todo y sin nada nuevo';

  -- Cada viaje lleva lo mismo que en mis_viajes(), y «falta» solo los cinco.
  pagina := public.mis_viajes_conductor(p_cuantos => 50);
  for x in select * from jsonb_array_elements(pagina -> 'viajes') loop
    assert antes -> 'viajes' @> jsonb_build_array(x - 'falta'), x::text;
    assert (x -> 'falta' is not distinct from 'true') = (right(x ->> 'id', 3)::int between 21 and 25), x::text;
  end loop;

  -- De tres en tres, sin tocar nada: ni repite ni salta.
  loop
    vueltas := vueltas + 1;
    pagina := public.mis_viajes_conductor(p_antes => (ultimo ->> 'archivado')::timestamptz, p_antes_id => (ultimo ->> 'id')::uuid,
      p_antes_falta => (ultimo ->> 'falta')::boolean, p_cuantos => 3);
    vistos := vistos || pg_temp.numeros(pagina);
    exit when not (pagina ->> 'mas')::boolean;
    ultimo := pagina -> 'viajes' -> -1;
  end loop;
  assert vueltas = 7 and vistos = todos, format('%s vueltas: %s', vueltas, vistos);

  -- Entre la primera y la segunda apunta el último que vio, que es la marca, y uno que aún no había visto.
  pagina := public.mis_viajes_conductor(p_cuantos => 3);
  assert pg_temp.numeros(pagina) = '{21,23,22}';
  vistos := '{21,23,22}';
  ultimo := pagina -> 'viajes' -> -1;
  perform public.apuntar_cobrado(pg_temp.id(1022), 250, 'CUP');
  perform public.apuntar_cobrado(pg_temp.id(1025), 300, 'CUP');
  loop
    pagina := public.mis_viajes_conductor((ultimo ->> 'archivado')::timestamptz, (ultimo ->> 'id')::uuid, null, 3, (ultimo ->> 'falta')::boolean);
    vistos := vistos || pg_temp.numeros(pagina);
    exit when not (pagina ->> 'mas')::boolean;
    ultimo := pagina -> 'viajes' -> -1;
  end loop;
  -- El 22 vuelve a salir, ya apuntado y en su fecha (la app se queda con el último); el 25 sale una vez; ninguno falta.
  assert vistos = '{21,23,22,24,2,1,5,4,3,8,7,6,11,10,9,12,22,25,32,31}', format('%s', vistos);

  -- Solo lo nuevo.
  perform pg_temp.viaje(60, '1 minute', null);
  pagina := public.mis_viajes_conductor(p_desde => now() - interval '30 minutes');
  assert pg_temp.numeros(pagina) = '{60}' and not (pagina ->> 'mas')::boolean, pagina::text;

  perform pg_temp.soy(2);
  assert public.mis_viajes_conductor() = '{"mas": false, "viajes": []}', 'el cliente no tiene ninguno';
end $$;

-- Los mensajes.
do $$
begin
  perform pg_temp.soy(1);
  perform pg_temp.falla($q$select public.enviar_oferta(null, pg_temp.id(1), 100, 'CUP')$q$, '23514', 'Falta el identificador del precio');
  perform pg_temp.falla($q$select public.retirar_oferta(pg_temp.id(9))$q$, 'PT404', 'No existe ese precio');
  perform pg_temp.falla($q$select public.retirar_oferta(pg_temp.id(2001))$q$, 'PT409', 'El cliente ya aceptó este precio');
  perform pg_temp.falla($q$select public.aceptar_oferta(pg_temp.id(9))$q$, 'PT404', 'No existe ese precio');
  set local role anon;
  perform pg_temp.falla('select public.mis_viajes_conductor()', '42501');
end $$;
reset role;
-- Ninguna función que no sea de los negocios dice «oferta» al fallar.
do $$
declare quedan text;
begin
  select string_agg(p.oid::regprocedure::text, ', ') into quedan from pg_proc p
  where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace) and p.proname !~ 'negocio'
    and p.prosrc ~* 'raise exception ''[^'']*ofert';
  assert quedan is null, quedan;
end $$;

rollback;
