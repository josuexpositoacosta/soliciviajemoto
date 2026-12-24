-- Pruebas de los periodos de la lista de control, los pedidos de los clientes y si hoy es gratis en la ficha.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000290' || quien)::uuid;
$$;
create function pg_temp.lista(filtros jsonb) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', right(f ->> 'id', 2), f ->> 'viajes', f ->> 'pedidos'), ', ' order by f ->> 'id'), '')
  from jsonb_array_elements(public.control_conductores('{"ciudad": "periodolandia"}' || filtros) -> 'filas') f;
$$;
-- a1 conductor · c1 cliente · ad administrador
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0290-' || s || '@prueba.test' from unnest(array['a1', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Periodolandia', '+53 5 929 0001', true),
  (pg_temp.id('c1'), 'Clara', 'cliente', 'Periodolandia', null, false),
  (pg_temp.id('ad'), 'Admin', 'cliente', null, null, false);
insert into public.licencias (usuario_id, hasta) select id, now() + interval '30 days' from public.perfiles where ciudad = 'Periodolandia';
-- En hora de Cuba: a las 0:00 de hoy, un segundo antes, y el día 1 a las 0:00. El tercero no se acordó.
create temp table horas as
select h.n, h.t at time zone 'America/Havana' as en, h.estado from (values
  (1, date_trunc('day', now() at time zone 'America/Havana'), 'completada'),
  (2, date_trunc('day', now() at time zone 'America/Havana') - interval '1 second', 'completada'),
  (3, date_trunc('day', now() at time zone 'America/Havana'), 'caducada'),
  (4, date_trunc('month', now() at time zone 'America/Havana'), 'completada'),
  (5, date_trunc('month', now() at time zone 'America/Havana') - interval '1 second', 'completada')) h(n, t, estado);
insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, creada_en, recogida_en, cerrada_en, conductor_id)
select gen_random_uuid(), pg_temp.id('c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Periodolandia', h.estado::public.estado_solicitud, h.en, h.en, h.en,
       case when h.estado = 'completada' then pg_temp.id('a1') end from horas h;

do $$
declare
  hoy timestamptz := (select en from horas where n = 1);
  mes timestamptz := (select en from horas where n = 4);
  v_hoy int := (select count(*) from horas where estado = 'completada' and en >= hoy);
  p_hoy int := (select count(*) from horas where en >= hoy);
  v_mes int := (select count(*) from horas where estado = 'completada' and en >= mes);
  p_mes int := (select count(*) from horas where en >= mes);
  hubo text;
  mal jsonb;
  f jsonb;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id('ad'), 'role', 'authenticated', 'app_metadata', '{"rol": "admin"}'::jsonb)::text, true);
  assert pg_temp.lista('{"periodo": "hoy", "rol": "todos"}') = format('a1 %s, c1 %s %s', v_hoy, v_hoy, p_hoy), pg_temp.lista('{"periodo": "hoy", "rol": "todos"}');
  assert pg_temp.lista('{"periodo": "mes", "rol": "todos"}') = format('a1 %s, c1 %s %s', v_mes, v_mes, p_mes), pg_temp.lista('{"periodo": "mes", "rol": "todos"}');
  assert pg_temp.lista('{"dias": 60, "rol": "todos"}') = 'a1 4, c1 4 5', 'los días de siempre';
  assert pg_temp.lista(jsonb_build_object('periodo', 'mes', 'rol', 'cliente', 'min_pedidos', p_mes)) like 'c1%'
    and pg_temp.lista(jsonb_build_object('periodo', 'mes', 'rol', 'cliente', 'min_pedidos', p_mes + 1)) = '';
  assert pg_temp.lista(jsonb_build_object('periodo', 'hoy', 'min_viajes', v_hoy + 1)) = '';
  foreach mal in array array['{"periodo": "ayer"}', '{"periodo": "hoy", "dias": 7}', '{"min_pedidos": "muchos"}']::jsonb[] loop
    hubo := null;
    begin
      perform public.control_conductores(mal);
    exception when others then hubo := sqlstate;
    end;
    assert hubo = '22023', mal::text;
  end loop;

  f := public.control_ficha(pg_temp.id('a1'));
  assert (f ->> 'gratis')::boolean and not f ? 'cobro_desde', f::text;
  update public.ajustes set cobro_desde = now() + interval '60 days' where unica;
  f := public.control_ficha(pg_temp.id('a1'));
  assert (f ->> 'gratis')::boolean and (f ->> 'cobro_desde')::timestamptz = now() + interval '60 days', f::text;
  update public.ajustes set cobro_desde = now() - interval '1 day' where unica;
  f := public.control_ficha(pg_temp.id('a1'));
  assert not f ? 'gratis' and f ? 'cobro_desde', f::text;
  assert not public.control_ficha(pg_temp.id('c1')) ?| array['gratis', 'cobro_desde'], 'el cliente no paga';
end $$;

rollback;
\echo '✔ 29_control_periodos'
