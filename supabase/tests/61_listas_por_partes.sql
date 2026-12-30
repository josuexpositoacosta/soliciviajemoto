-- Pruebas de las listas por partes (8A0c): entre páginas nada se repite ni se salta, y las apps instaladas reciben lo mismo.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

create function pg_temp.id(n int) returns uuid language sql as $$ select ('00000000-0000-0000-0061-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n int) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(n), 'role', 'authenticated', 'email', 'partes-' || n || '@prueba.test')
    || case when n = 99 then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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

-- 1 a 45, conductores · 91 y 92, clientes · 99, administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(n), 'partes-' || n || '@prueba.test', case when n = 99 then '{"rol": "admin"}' else '{}' end::jsonb
from (select generate_series(1, 45) union all select unnest(array[91, 92, 99])) x(n);
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(n), 'Conductor ' || n, 'conductor', 'Parteslandia', '+53 5 961 ' || lpad(n::text, 4, '0'), true from generate_series(1, 45) n;
insert into public.perfiles (id, nombre, rol, ciudad) values
  (pg_temp.id(91), 'Clara', 'cliente', 'Parteslandia'), (pg_temp.id(92), 'Carlos', 'cliente', 'Parteslandia'),
  (pg_temp.id(99), 'Admin', 'cliente', 'Parteslandia');
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(n), 'moto', 'Suzuki', 'P961' || lpad(n::text, 3, '0'), 'Roja' from generate_series(1, 45) n;
insert into public.licencias (usuario_id, hasta) select pg_temp.id(n), now() + interval '30 days' from generate_series(1, 45) n
on conflict (usuario_id) do update set hasta = excluded.hasta;

-- De tres en tres con la misma hora: es donde una página se saltaría a alguno.
insert into public.conductores_guardados (id, cliente_id, conductor_id, guardado_en)
select pg_temp.id(1000 + n), pg_temp.id(91), pg_temp.id(n), now() - (n / 3) * interval '1 day' from generate_series(1, 45) n;
create function pg_temp.viaje(n int, hace interval) returns void language sql security definer as $$
  insert into public.solicitudes (id, cliente_id, origen, ciudad, punto_referencia, destino_texto, destino, estado, recogida_en, cerrada_en, conductor_id)
  values (pg_temp.id(2000 + n), pg_temp.id(91), 'SRID=4326;POINT(-79.95 22.4)', 'Parteslandia', 'Portal ' || n, 'Destino ' || n,
    'SRID=4326;POINT(-79.96 22.41)', 'completada', now() - hace, now() - hace, pg_temp.id(1));
$$;
select pg_temp.viaje(n, interval '1 hour' + (n / 3) * interval '1 day') from generate_series(1, 45) n;
create function pg_temp.ids(filas jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'id' order by i), '{}') from jsonb_array_elements(filas) with ordinality e(x, i);
$$;
create function pg_temp.quitar(n int) returns void language sql security definer as $$
  delete from public.conductores_guardados where id = pg_temp.id(1000 + n);
$$;
create function pg_temp.guardar(n int, conductor int) returns void language sql security definer as $$
  insert into public.conductores_guardados (id, cliente_id, conductor_id) values (pg_temp.id(1000 + n), pg_temp.id(91), pg_temp.id(conductor));
$$;
create function pg_temp.cuantas(funcion text) returns bigint language sql security definer as $$
  select count(*) from pg_proc p where p.proname = funcion and p.pronamespace = 'public'::regnamespace;
$$;

-- 45 cambios de cada historial.
insert into public.ajustes_cambios (clave, antes, despues, correo) select 'prueba_0061', to_jsonb(n), to_jsonb(n + 1), 'ad@prueba.test' from generate_series(1, 45) n;
insert into public.funciones_cambios (funcion, clave, antes, despues, correo, en)
select 'negocios', 'prueba_0061', to_jsonb(n), to_jsonb(n + 1), 'ad@prueba.test', now() from generate_series(1, 45) n;
insert into public.licencias_cambios (usuario_id, quien, correo, cambios)
select pg_temp.id(2), case when n % 2 = 0 then pg_temp.id(2) end, case when n % 3 = 0 then 'ad@prueba.test' end, jsonb_build_object('prueba', jsonb_build_array(n, n + 1))
from generate_series(1, 45) n;
insert into public.licencias_cambios (usuario_id, cambios) values (pg_temp.id(3), '{"de_otro": [1, 2]}');

grant execute on all functions in schema pg_temp to authenticated, anon;
set local role authenticated;

-- Los viajes.
do $$
declare
  antes jsonb; pagina jsonb; ultimo jsonb; vistos text[] := '{}'; todos text[]; vueltas int := 0;
begin
  perform pg_temp.soy(91);
  assert pg_temp.cuantas('mis_viajes') = 1, 'con dos, la llamada de siempre sería ambigua';
  -- La app instalada: diez.
  antes := public.mis_viajes();
  assert jsonb_array_length(antes -> 'viajes') = 10 and (antes ->> 'mas')::boolean, antes::text;
  assert public.mis_viajes(p_cuantos => 10) = antes and public.mis_viajes(p_cuantos => null) = antes;

  todos := pg_temp.ids(public.mis_viajes(p_cuantos => 50) -> 'viajes');
  assert cardinality(todos) = 45, format('%s', todos);
  assert todos[1:10] = pg_temp.ids(antes -> 'viajes');
  loop
    vueltas := vueltas + 1;
    pagina := public.mis_viajes(p_antes => (ultimo ->> 'archivado')::timestamptz, p_antes_id => (ultimo ->> 'id')::uuid, p_cuantos => 20);
    vistos := vistos || pg_temp.ids(pagina -> 'viajes');
    exit when not (pagina ->> 'mas')::boolean;
    ultimo := pagina -> 'viajes' -> -1;
    -- Entre una página y otra termina uno.
    if vueltas = 1 then perform pg_temp.viaje(100, '1 minute'); end if;
  end loop;
  assert vueltas = 3 and vistos = todos, format('%s vueltas: %s', vueltas, vistos);
  -- Lo nuevo llega por su lado.
  pagina := public.mis_viajes(p_desde => (antes -> 'viajes' -> 0 ->> 'archivado')::timestamptz, p_cuantos => 20);
  assert pg_temp.ids(pagina -> 'viajes') = array[pg_temp.id(2100)::text] and not (pagina ->> 'mas')::boolean, pagina::text;

  assert jsonb_array_length(public.mis_viajes(p_cuantos => 0) -> 'viajes') = 1, 'uno como poco';
  perform pg_temp.soy(92);
  assert public.mis_viajes(p_cuantos => 20) = '{"mas": false, "viajes": []}', 'cada uno los suyos';
end $$;

-- Los conductores.
do $$
declare
  pagina jsonb; ultimo jsonb; vistos text[] := '{}'; todos text[]; vueltas int := 0;
begin
  perform pg_temp.soy(91);
  -- La app instalada: todos de una vez.
  select array_agg(m.id::text) into todos from public.mis_conductores() m;
  assert cardinality(todos) = 45;
  loop
    vueltas := vueltas + 1;
    pagina := public.mis_conductores_por_partes((ultimo ->> 'guardado_en')::timestamptz, (ultimo ->> 'id')::uuid);
    vistos := vistos || pg_temp.ids(pagina -> 'conductores');
    exit when not (pagina ->> 'mas')::boolean;
    ultimo := pagina -> 'conductores' -> -1;
    -- Entre una y otra quita justo al último que vio, que es quien marca por dónde va, y lo guarda otra vez.
    if vueltas = 1 then
      perform pg_temp.quitar(right(ultimo ->> 'id', 3)::int);
      perform pg_temp.guardar(100, right(ultimo ->> 'id', 3)::int);
    end if;
  end loop;
  assert vueltas = 3 and vistos = todos, format('%s vueltas: %s', vueltas, vistos);
  assert pg_temp.ids(public.mis_conductores_por_partes() -> 'conductores') = (select array_agg(m.id::text) from (select id from public.mis_conductores() limit 20) m);

  -- Lo mismo que da mis_conductores(), y nada más que la hora en que se guardó.
  pagina := public.mis_conductores_por_partes(p_cuantos => 50) -> 'conductores';
  assert (select jsonb_agg(x - 'guardado_en' order by i) from jsonb_array_elements(pagina) with ordinality e(x, i))
    = (select jsonb_agg(jsonb_strip_nulls(to_jsonb(m))) from public.mis_conductores() m), pagina::text;
  assert pagina -> 5 ->> 'telefono' like '+53 5 961%' and pagina::text !~ 'P961', 'con teléfono y sin chapa';
  assert jsonb_array_length(public.mis_conductores_por_partes(p_cuantos => 0) -> 'conductores') = 1;
  assert jsonb_array_length(public.mis_conductores_por_partes(p_cuantos => null) -> 'conductores') = 20;

  perform pg_temp.soy(92);
  assert public.mis_conductores_por_partes() = '{"mas": false, "conductores": []}', 'cada uno los suyos';
  perform pg_temp.falla('select public.control_cambios(''ajustes'')', '42501');
end $$;

-- Lo que se oculta también se oculta aquí.
reset role;
update public.perfiles set telefono_visible = false where id = pg_temp.id(5);
update public.licencias set desde = now() - interval '60 days', hasta = now() - interval '1 day' where usuario_id = pg_temp.id(6);
set local role authenticated;
do $$
begin
  perform pg_temp.soy(91);
  assert (select count(*) from jsonb_array_elements(public.mis_conductores_por_partes(p_cuantos => 50) -> 'conductores') x
          where x ->> 'nombre' in ('Conductor 5', 'Conductor 6') and not x ? 'telefono')
    = (select count(*) from public.mis_conductores() m where m.nombre in ('Conductor 5', 'Conductor 6') and m.telefono is null);
  assert (select not x ? 'telefono' from jsonb_array_elements(public.mis_conductores_por_partes(p_cuantos => 50) -> 'conductores') x where x ->> 'nombre' = 'Conductor 5');
end $$;

-- Los historiales de control.
do $$
declare
  que text; persona uuid; dentro jsonb; pagina jsonb; antes bigint; vistos text[]; propios int; vueltas int;
begin
  perform pg_temp.soy(99);
  foreach que in array array['ajustes', 'funciones', 'licencia'] loop
    persona := case when que = 'licencia' then pg_temp.id(2) end;
    dentro := case que when 'ajustes' then public.control_ajustes() when 'funciones' then public.control_funciones() else public.control_ficha(persona) end -> 'cambios';
    antes := null;
    vistos := '{}';
    propios := 0;
    vueltas := 0;
    loop
      vueltas := vueltas + 1;
      pagina := public.control_cambios(que, persona, antes);
      if vueltas = 1 then
        assert (select jsonb_agg(x - 'id' order by i) from jsonb_array_elements(pagina -> 'filas') with ordinality e(x, i)) = dentro, que || ': la primera, igual que dentro';
        assert jsonb_array_length(dentro) = 20 and not dentro -> 0 ? 'id', que || ': la app instalada recibe lo mismo';
      end if;
      vistos := vistos || pg_temp.ids(pagina -> 'filas');
      propios := propios + (select count(*) from jsonb_array_elements(pagina -> 'filas') x where x ->> 'clave' = 'prueba_0061' or x -> 'cambios' ? 'prueba');
      exit when not (pagina ->> 'mas')::boolean;
      antes := (pagina -> 'filas' -> -1 ->> 'id')::bigint;
    end loop;
    assert propios = 45, format('%s: %s', que, propios);
    assert cardinality(vistos) = (select count(distinct v) from unnest(vistos) v), que || ': repetidos';
    assert pagina::text !~ 'quien|de_otro', que || ': sin la cuenta ni lo de otro';
  end loop;
  perform pg_temp.falla('select public.control_cambios(''otra'')', '22023');
  perform pg_temp.falla('select public.control_cambios(null)', '22023');
  perform pg_temp.falla('select public.control_cambios(''licencia'')', '22023');
  perform pg_temp.falla('select public.control_cambios(''ajustes'', pg_temp.id(2))', '22023');
  set local role anon;
  perform pg_temp.falla('select public.mis_viajes()', '42501');
  perform pg_temp.falla('select public.mis_conductores_por_partes()', '42501');
  perform pg_temp.falla('select public.control_cambios(''ajustes'')', '42501');
end $$;

rollback;
