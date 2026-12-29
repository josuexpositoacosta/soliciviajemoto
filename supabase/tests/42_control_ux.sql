-- Pruebas de lo que pide el diseño de control (8J9): las cuentas repetidas una vez por pareja, la orden que quita el aviso de todas, y el grupo, la
-- unidad y el nombre de los ajustes. Los pagos en espera del resumen están en 39_repaso_cobro.sql. Chapas y números inventados.
-- No usa distancias: simultaneas.sh la pasa también en Actions, con lo de a la vez.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000420' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0420-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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

-- a1 a a6 conductores, por orden de alta · ad y ae administradores · b01 a b35 para las páginas
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0420-' || s || '@prueba.test', case when s in ('ad', 'ae') then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'ad', 'ae']) s;
insert into auth.users (id) select ('00000000-0000-0000-0000-000000421' || lpad(n::text, 3, '0'))::uuid from generate_series(1, 35) n;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, creado_en)
select pg_temp.id(s), 'Pareja ' || s, case when s ~ '^a\d$' then 'conductor' else 'cliente' end::public.rol_usuario, 'Parejalandia',
       case when s ~ '^a\d$' then '+53 5 942 000' || right(s, 1) end, s ~ '^a\d$', now() - interval '20 days' + make_interval(days => n::integer)
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'ad', 'ae']) with ordinality x(s, n);
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select ('00000000-0000-0000-0000-000000421' || lpad(n::text, 3, '0'))::uuid, 'Página ' || n, 'conductor', 'Parejalandia', '+53 5 943 0' || lpad(n::text, 3, '0'), true
from generate_series(1, 35) n;
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
select pg_temp.id(s), case when s in ('a1', 'a6') then 'control-ux-aparato' else 'control-ux-' || s end, 'Redmi', '0.3.0'
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6']) s;
insert into public.licencias (usuario_id, dispositivo_id, desde, conductor_desde, hasta)
select d.usuario_id, d.id, now() - interval '1 day', now() - interval '1 day', now() + interval '30 days'
from public.dispositivos d where d.instalacion_id like 'control-ux-%'
on conflict (usuario_id) do update set dispositivo_id = excluded.dispositivo_id, conductor_desde = excluded.conductor_desde;
select public.apuntar_telefono(p.id, p.telefono) from (select * from public.perfiles where nombre like 'Pareja a%' and rol = 'conductor' order by id) p;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P942-90' || right(s, 1), 'Roja' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6']) s;
-- Se parte de cero, esté como esté la base.
delete from public.revisiones;
update public.ajustes set cobro_desde = null, version_minima = null, comprobar_numero_sms = false where unica;

-- Como la app de viajes: el conductor cambia su propia chapa.
create function pg_temp.pone(quien text, la_chapa text) returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  update public.vehiculos set chapa = la_chapa where conductor_id = auth.uid();
  assert found, quien || ' no pudo guardar su chapa';
end $$;
-- Lo que ve control: los casos, en una línea cada uno.
create function pg_temp.casos() returns text language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return (select coalesce(string_agg(concat_ws(' ', f ->> 'chapa', (select string_agg(right(p ->> 'id', 2), '+' order by n)
            from jsonb_array_elements(f -> 'personas') with ordinality z(p, n))), ', ' order by o), 'nada')
          from jsonb_array_elements(public.control_cuentas_por_decidir() -> 'filas') with ordinality t(f, o));
end $$;
create function pg_temp.caso(la_chapa text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return (select f from jsonb_array_elements(public.control_cuentas_por_decidir() -> 'filas') f where f ->> 'chapa' = la_chapa);
end $$;
create function pg_temp.quita(c jsonb, nota text default null, quien text default 'ad') returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.control_quitar_chapa_repetida((c ->> 'id')::uuid, c ->> 'huella', nota);
end $$;
-- Avisos sin decidir (lo que cuenta la app instalada) y casos (lo que cuenta la nueva).
create function pg_temp.cuentas() returns text language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_resumen();
  return concat_ws(' ', r ->> 'por_revisar', r ->> 'cuentas_por_decidir');
end $$;
create function pg_temp.cerradas() returns text language sql security definer as $$
  select coalesce(string_agg(concat_ws(' ', right(r.usuario_id::text, 2), r.decision, right(r.resuelta_por::text, 2), split_part(r.correo, '@', 1), r.nota), ', '
    order by r.usuario_id), 'nada') from public.revisiones r where r.resuelta_en is not null $$;
-- Todo lo de sus cuentas, menos los avisos.
create function pg_temp.como_estan() returns jsonb language sql security definer as $$
  select jsonb_build_array((select jsonb_agg(to_jsonb(p) order by p.id) from public.perfiles p where p.ciudad = 'Parejalandia'),
    (select jsonb_agg(to_jsonb(v) order by v.conductor_id) from public.vehiculos v), (select jsonb_agg(to_jsonb(l) order by l.id) from public.licencias l),
    (select count(*) from public.licencias_cambios)) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Solo un administrador; las piezas de dentro, nadie.
do $$
declare quien text; orden text;
begin
  foreach orden in array array['public.control_cuentas_por_decidir()', 'public.control_quitar_chapa_repetida(gen_random_uuid(), ''x'')'] loop
    perform pg_temp.soy('a1');
    perform pg_temp.falla('select ' || orden, '42501');
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  perform pg_temp.soy('ad');
  foreach orden in array array['* from privado.casos_por_decidir()', 'privado.con_la_chapa(''P942001'')'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
  perform pg_temp.falla('select public.control_quitar_chapa_repetida(gen_random_uuid(), ''x'')', 'PT404');
end $$;

-- 2. La misma chapa, escrita distinto: sale una vez con las dos personas, tengan aviso una o las dos, y una orden quita el de las dos.
do $$
declare c jsonb; antes jsonb;
begin
  assert pg_temp.casos() = 'nada' and pg_temp.cuentas() = '0 0', pg_temp.casos();
  perform pg_temp.pone('a1', 'P 942-001');
  perform pg_temp.pone('a2', 'p942001');
  assert pg_temp.casos() = 'P942001 a1+a2' and pg_temp.cuentas() = '1 1', pg_temp.casos();
  -- a1 vuelve a guardar la suya: ahora los avisos son dos, pero sigue siendo un caso.
  perform pg_temp.pone('a1', 'P 942-001');
  assert pg_temp.casos() = 'P942001 a1+a2' and pg_temp.cuentas() = '2 1', pg_temp.cuentas();
  assert (select count(*) from public.control_por_revisar() x where jsonb_array_length(x.otros) = 1) = 2, 'la app instalada sigue viendo los dos';
  c := pg_temp.caso('P942001');
  assert c ->> 'cuantas' = '2' and c -> 'tipos' = '["chapa_repetida"]' and c ->> 'huella' is not null and not c ? 'usuario_id', c::text;
  assert c #> '{personas,1}' @> '{"nombre": "Pareja a2", "estado": "prueba", "telefono": "+53 5 942 0002"}' and c #> '{personas,1}' ? 'creado_en', c::text;

  antes := pg_temp.como_estan();
  perform pg_temp.quita(c, '  Dos choferes ');
  assert pg_temp.casos() = 'nada' and pg_temp.cuentas() = '0 0', pg_temp.casos();
  assert pg_temp.cerradas() = 'a1 visto ad prueba-0420-ad Dos choferes, a2 visto ad prueba-0420-ad Dos choferes', pg_temp.cerradas();
  assert pg_temp.como_estan() = antes, 'sus cuentas no cambian';
  -- Repetida tras un corte, por el mismo o por otro: nada cambia, ni quién fue.
  perform pg_temp.quita(c, 'Dos choferes');
  perform pg_temp.quita(c, 'Otra cosa', 'ae');
  assert pg_temp.cerradas() = 'a1 visto ad prueba-0420-ad Dos choferes, a2 visto ad prueba-0420-ad Dos choferes', pg_temp.cerradas();
  -- Y no vuelve a salir porque guarden lo mismo.
  perform pg_temp.pone('a1', 'P942001'), pg_temp.pone('a2', 'P942-001');
  assert pg_temp.cuentas() = '0 0', pg_temp.cuentas();
  perform pg_temp.soy('ad');
  assert public.control_ficha(pg_temp.id('a2')) #> '{revisiones,0}' @> '{"decision": "visto", "nota": "Dos choferes", "por": "prueba-0420-ad@prueba.test"}',
    public.control_ficha(pg_temp.id('a2'))::text;
end $$;

-- 3. Con aviso solo la segunda, también queda decidido para la primera: antes volvía a salir en cuanto guardaba su transporte.
do $$
begin
  perform pg_temp.pone('a3', 'P942003'), pg_temp.pone('a4', 'P942003');
  assert pg_temp.cuentas() = '1 1';
  perform pg_temp.quita(pg_temp.caso('P942003'));
  perform pg_temp.pone('a3', 'P942003');
  assert pg_temp.cuentas() = '0 0', pg_temp.casos();
end $$;

-- 4. Llega una tercera a una chapa ya decidida: vuelve a salir, con las tres. La orden de quien solo vio a dos no vale para ella.
do $$
declare vieja jsonb; c jsonb;
begin
  perform pg_temp.pone('a3', 'P942004'), pg_temp.pone('a4', 'P942004');
  vieja := pg_temp.caso('P942004');
  perform pg_temp.pone('a5', 'P942004');
  c := pg_temp.caso('P942004');
  assert pg_temp.casos() = 'P942004 a3+a4+a5' and c ->> 'cuantas' = '3' and pg_temp.cuentas() = '2 1', pg_temp.casos();
  perform pg_temp.falla(format('select pg_temp.quita(%L)', vieja), 'PT409', 'cambio');
  assert pg_temp.cuentas() = '2 1', 'no se quitó ninguno';
  perform pg_temp.falla(format('select public.control_quitar_chapa_repetida(%L, null)', c ->> 'id'), 'PT409', 'cambio');
  perform pg_temp.quita(c);
  assert pg_temp.cuentas() = '0 0' and pg_temp.casos() = 'nada', pg_temp.casos();
  perform pg_temp.pone('a1', 'P942004');
  assert pg_temp.casos() = 'P942004 a1+a3+a4+a5', 'y una cuarta, igual: ' || pg_temp.casos();
  perform pg_temp.quita(pg_temp.caso('P942004'));
end $$;

-- 5. Una cambia de chapa mientras se mira.
do $$
declare c jsonb;
begin
  -- La que queda no tenía aviso: ya no hay nada que decidir y la orden no molesta. Lo que se decide es la chapa: la nueva no se da por buena.
  perform pg_temp.pone('a3', 'P942005'), pg_temp.pone('a4', 'P942005');
  c := pg_temp.caso('P942005');
  perform pg_temp.pone('a4', 'P942006');
  assert pg_temp.casos() = 'nada' and pg_temp.cuentas() = '1 0', pg_temp.cuentas();
  perform pg_temp.quita(c);
  assert pg_temp.cuentas() = '1 0', 'no se dio por bueno lo que ya no se veía';
  perform pg_temp.pone('a5', 'P942006');
  assert pg_temp.casos() = 'P942006 a4+a5', pg_temp.casos();
  -- Si vuelve a la de antes, vuelve a salir.
  perform pg_temp.pone('a4', 'P942005');
  assert pg_temp.casos() = 'P942005 a3+a4', pg_temp.casos();
  -- La que queda sí tenía aviso: se le dice al administrador que cambió.
  perform pg_temp.pone('a3', 'P942005');
  c := pg_temp.caso('P942005');
  perform pg_temp.pone('a4', 'P942904');
  perform pg_temp.falla(format('select pg_temp.quita(%L)', c), 'PT409', 'cambio');
  assert pg_temp.casos() = 'nada', pg_temp.casos();
end $$;
reset role;
delete from public.revisiones;
set local role authenticated;

-- 6. Teléfono y aparato repetidos: un solo caso, con la cuenta que se decide la primera. Se decide con la orden de siempre.
do $$
begin
  perform pg_temp.soy('a6');
  update public.perfiles set telefono = '+53 5 942 0001' where id = auth.uid();
end $$;
reset role;
insert into public.revisiones (usuario_id, tipo, resumen) values (pg_temp.id('a6'), 'instalacion_repetida', public.resumen('control-ux-aparato'));
set local role authenticated;
do $$
declare f jsonb;
begin
  assert pg_temp.casos() = 'a6+a1' and pg_temp.cuentas() = '2 1', pg_temp.casos() || ' ' || pg_temp.cuentas();
  f := public.control_cuentas_por_decidir() #> '{filas,0}';
  assert f -> 'tipos' = '["instalacion_repetida", "telefono_repetido"]' and f ->> 'usuario_id' = pg_temp.id('a6')::text and f ->> 'cuantas' = '2'
    and not f ?| array['chapa', 'huella'], f::text;
  perform pg_temp.falla(format('select public.control_quitar_chapa_repetida(%L, ''x'')', f ->> 'id'), '22023');
  perform public.control_resolver_revision((f ->> 'id')::uuid, 'sin_prueba');
  assert pg_temp.casos() = 'nada' and pg_temp.cuentas() = '0 0', pg_temp.casos();
  assert pg_temp.cerradas() = 'a6 sin_prueba ad prueba-0420-ad, a6 sin_prueba ad prueba-0420-ad', pg_temp.cerradas();
end $$;
reset role;

-- 7. De 30 en 30, sin saltarse nada aunque se decida algo entre una página y otra. De una chapa con muchos bajan 10 personas y cuántas son.
insert into public.revisiones (usuario_id, tipo, resumen, creada_en)
select p.id, 'telefono_sin_comprobar', public.resumen(p.telefono), now() - interval '1 hour' from public.perfiles p where p.nombre like 'Página %' and p.ciudad = 'Parejalandia';
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select p.id, 'moto', 'Suzuki', 'P942007', 'Roja' from public.perfiles p where p.nombre like 'Página 1%' and p.ciudad = 'Parejalandia';
set local role authenticated;
do $$
declare uno jsonb; dos jsonb; c jsonb;
begin
  perform pg_temp.soy('ad');
  uno := public.control_cuentas_por_decidir();
  assert jsonb_array_length(uno -> 'filas') = 30 and uno ? 'tras', uno::text;
  perform public.control_resolver_revision((uno #>> '{filas,3,id}')::uuid, 'dar_prueba');
  dos := public.control_cuentas_por_decidir(uno -> 'tras');
  assert jsonb_array_length(dos -> 'filas') = 6 and not dos ? 'tras', dos::text;
  assert (select count(distinct f ->> 'id') from jsonb_array_elements((uno -> 'filas') || (dos -> 'filas')) f) = 36, 'ni repetidas ni saltadas';
  assert public.control_cuentas_por_decidir('null') -> 'filas' <> '[]';
  perform pg_temp.falla('select public.control_cuentas_por_decidir(''{}'')', '22023');
  c := dos #> '{filas,5}';
  assert c ->> 'chapa' = 'P942007' and c ->> 'cuantas' = '11' and jsonb_array_length(c -> 'personas') = 10, c::text;
  perform pg_temp.quita(c);
  assert pg_temp.cuentas() = '34 34', pg_temp.cuentas();
end $$;

-- 8. Los nombres nuevos, con las claves de siempre; y cada ajuste con su grupo y, si es un número, su unidad.
do $$
declare r jsonb; mal text;
begin
  perform pg_temp.soy('ad');
  r := public.control_funciones() -> 'funciones';
  assert (select jsonb_object_agg(f ->> 'clave', f ->> 'nombre') from jsonb_array_elements(r) f)
    @> '{"referidos": "Invitar", "auxilio": "Ayuda entre conductores", "domicilio": "Domicilio", "pago": "Pago"}', r::text;
  select string_agg(c ->> 'clave', ', ') into mal
  from jsonb_array_elements(r) f cross join lateral jsonb_array_elements(f -> 'campos') c
  where not (f -> 'grupos') ? coalesce(c ->> 'grupo', '') or (c ->> 'tipo' = 'numero') <> (c ? 'unidad');
  assert mal is null, 'sin grupo o sin unidad: ' || mal;
  select string_agg(g, ', ') into mal
  from jsonb_array_elements(r) f cross join lateral jsonb_array_elements_text(f -> 'grupos') g
  where not exists (select 1 from jsonb_array_elements(f -> 'campos') c where c ->> 'grupo' = g);
  assert mal is null, 'grupos vacíos: ' || mal;
  assert jsonb_path_query_first(r, '$[*].campos[*] ? (@.clave == "horas_verificacion")')
    @> '{"grupo": "Cuando alguien dice que pagó", "unidad": "horas", "unidad_una": "hora"}';
  assert jsonb_path_query_first(r, '$[*] ? (@.clave == "referidos").grupos') = '["Qué se gana", "Cuándo cuenta un invitado", "Descuento"]';
end $$;

reset role;
rollback;
\echo '✔ 42_control_ux'
