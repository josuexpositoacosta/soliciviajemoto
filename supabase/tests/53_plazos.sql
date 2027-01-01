-- Pruebas de cuánto se guarda cada cosa, de los días por avería que se avisan y de cobrar al entregar sin tope (S-F29). Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000530' || quien)::uuid $$;
create function pg_temp.n(n integer) returns uuid language sql as $$ select ('53000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0530-' || quien || '@prueba.test')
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
create function pg_temp.funcion(cual text) returns jsonb language sql as $$
  select f from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = cual $$;
create function pg_temp.pon(cual text, cambios jsonb) returns void language sql as $$
  select public.control_cambiar_funcion(cual, (pg_temp.funcion(cual) ->> 'cambiada_en')::timestamptz, cambios) $$;

update public.funciones set valores = '{}' where clave in ('limpieza', 'domicilio');
update public.ajustes set cobro_desde = null, version_minima = null, comprobar_numero_sms = false;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (pg_temp.n(1), 'Normal', 500, 30, true);
\ir _tarjeta.sql
delete from privado.novedades;
delete from privado.contactos_ayuda;
delete from public.funciones_cambios;
-- Lo que ya hubiera en la base.
create temp table habia as select privado.contar_limpieza() as v;

-- a1 al día · a2 debe · a3 lleva meses sin abrir la app · a4 igual, pero hoy la abrió · c1 cliente · ad administrador
create temp table gente (quien text primary key) on commit drop;
insert into gente select unnest(array['a1', 'a2', 'a3', 'a4', 'c1', 'ad']);
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(quien), 'prueba-0530-' || quien || '@prueba.test', case when quien = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb from gente;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(quien), 'Plazo ' || quien, case when quien like 'a_' and quien <> 'ad' then 'conductor' else 'cliente' end::public.rol_usuario, 'Plazolandia',
       '+53 5 953 000' || row_number() over (order by quien), quien like 'a_' and quien <> 'ad', 'SRID=4326;POINT(-79.95 22.4)', now() - interval '31 days'
from gente;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(quien), now(), now() + interval '30 days' from gente on conflict do nothing;
update public.licencias set conductor_desde = now() - interval '50 days', hasta = now() + interval '20 days'
where usuario_id in (select pg_temp.id(quien) from gente where quien like 'a_' and quien <> 'ad');
grant select on gente to authenticated, anon;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- 1. Los plazos aprobados, en control y con su forma de siempre. Todos tienen regla, y ninguna regla sobra.
do $$
declare f jsonb; mal text;
begin
  perform pg_temp.soy('ad');
  f := pg_temp.funcion('limpieza');
  assert f @> '{"con_interruptor": false, "encendida": true, "desde_version": null}', f::text;
  assert f -> 'valores' = '{"lim_viajes_meses": 12, "lim_eventos_dias": 90, "lim_posicion_dias": 30, "lim_telefonos_meses": 12, "lim_contactos_meses": 13,
    "lim_auxilios_dias": 90, "lim_referidos_meses": 12, "lim_pagos_anos": 5, "lim_esperas_meses": 12, "lim_avisos_dias": 90, "lim_licencias_meses": 12,
    "lim_bloque_meses": 12, "lim_ajustes_anos": 5, "lim_notas_meses": 12, "lim_novedades_dias": 30, "lim_codigos_dias": 30, "lim_ayuda_dias": 90,
    "lim_borradores_dias": 90, "lim_vencidos_meses": 12, "lim_denuncias_meses": 12, "lim_visitas_meses": 13, "lim_ofertas_dias": 30,
    "lim_actividades_dias": 1, "lim_propuestas_dias": 30, "lim_cuentas_dias": 90, "lim_rastro_dias": 90}', f ->> 'valores';
  assert (select array_agg(distinct x.clave order by x.clave) from privado.reglas_limpieza() x)
       = (select array_agg(c.clave order by c.clave) from privado.campos_funcion c where c.funcion = 'limpieza');
  select string_agg(c.clave, ', ') into mal from privado.campos_funcion c
  where c.funcion = 'limpieza' and (c.unidad is null or right(c.clave, length(split_part(c.clave, '_', 3))) <> translate(c.unidad, 'íñ', 'in'));
  assert mal is null, 'la unidad no es la de su nombre: ' || mal;
  assert privado.limite_limpieza('lim_pagos_anos') = now() - interval '5 years' and privado.limite_limpieza('lim_viajes_meses') = now() - interval '12 months'
     and privado.limite_limpieza('lim_eventos_dias', '{"lim_eventos_dias": 40}') = now() - interval '40 days';
end $$;

-- 2. Ni un usuario ni sin sesión; y los límites, los mismos al mirar que al guardar.
set local role authenticated;
do $$
declare c jsonb; orden text;
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.control_vista_previa_limpieza()', '42501');
  foreach orden in array array['contar_limpieza()', 'olvidar_lo_viejo(''lim_viajes_meses'')', 'olvidar_lo_demas()', 'con_algo_abierto()'] loop
    perform pg_temp.falla('select privado.' || orden, '42501');
  end loop;
  set local role anon;
  perform pg_temp.falla('select public.control_vista_previa_limpieza()', '42501');
  set local role authenticated;
  perform pg_temp.soy('ad');
  for c in select x from jsonb_array_elements(pg_temp.funcion('limpieza') -> 'campos') x loop
    for orden in select format('%L', jsonb_build_object(c ->> 'clave', v)) from unnest(array[(c ->> 'minimo')::integer - 1, (c ->> 'maximo')::integer + 1]) v loop
      perform pg_temp.falla('select public.control_vista_previa_limpieza(' || orden || ')', '22023', c ->> 'clave');
      perform pg_temp.falla('select pg_temp.pon(''limpieza'', ' || orden || ')', '22023', c ->> 'clave');
    end loop;
    assert public.control_vista_previa_limpieza(jsonb_build_object(c ->> 'clave', c -> 'minimo')) ? (c ->> 'clave');
  end loop;
  perform pg_temp.falla('select public.control_vista_previa_limpieza(''{"dom_dias_datos": 5}'')', '22023');
  perform pg_temp.falla('select public.control_vista_previa_limpieza(''[]'')', '22023');
end $$;
reset role;

-- 3. De cada cosa, una justo pasada, una justo dentro y otra pasada de quien debe.
insert into public.pagos_esperados (usuario_id, tarifa_id, nombre, importe, moneda, dias) values (pg_temp.id('a2'), pg_temp.n(1), 'Normal', 500, 'CUP', 30);
create function pg_temp.pasado(clave text) returns timestamptz language sql as $$ select privado.limite_limpieza(clave) - interval '1 second' $$;
create function pg_temp.dentro(clave text) returns timestamptz language sql as $$ select privado.limite_limpieza(clave) + interval '1 second' $$;

insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, creada_en, caduca_en, recogida_en, cerrada_en, conductor_id)
select pg_temp.n(100 + x.n), pg_temp.id('c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Plazolandia', 'completada', x.en - interval '1 hour', x.en, x.en, x.en, pg_temp.id(x.quien)
from (values (1, 'a1', pg_temp.pasado('lim_viajes_meses')), (2, 'a1', pg_temp.dentro('lim_viajes_meses')), (3, 'a2', pg_temp.pasado('lim_viajes_meses')),
             (4, 'a1', pg_temp.pasado('lim_viajes_meses')), (5, 'a1', now() - interval '7 months')) x(n, quien, en);
-- El 4 es un domicilio que nadie ha aclarado.
insert into public.domicilios (solicitud_id, tipo, icono, tamano, paga, entrega, entregado_en)
values (pg_temp.n(104), 'Paquete', 'paquete', 'Una caja', 'manda', 'por_aclarar', now() - interval '12 months');
insert into public.eventos_uso (usuario_id, tipo, momento) values
  (pg_temp.id('a1'), 'inicio', pg_temp.pasado('lim_eventos_dias')), (pg_temp.id('a1'), 'inicio', pg_temp.dentro('lim_eventos_dias')),
  (pg_temp.id('a2'), 'inicio', pg_temp.pasado('lim_eventos_dias'));
insert into public.dispositivos (id, usuario_id, instalacion_id, ultimo_acceso) values
  (pg_temp.n(201), pg_temp.id('a3'), 'plazos-licencia', pg_temp.pasado('lim_telefonos_meses')), (pg_temp.n(202), pg_temp.id('a3'), 'plazos-viejo', pg_temp.pasado('lim_telefonos_meses')),
  (pg_temp.n(203), pg_temp.id('a3'), 'plazos-dentro', pg_temp.dentro('lim_telefonos_meses')), (pg_temp.n(204), pg_temp.id('a2'), 'plazos-debe', pg_temp.pasado('lim_telefonos_meses')),
  (pg_temp.n(205), pg_temp.id('a4'), 'plazos-hoy', now()), (pg_temp.n(206), pg_temp.id('a1'), 'plazos-uno', now()), (pg_temp.n(207), pg_temp.id('c1'), 'plazos-cliente', now()),
  (pg_temp.n(208), pg_temp.id('ad'), 'plazos-admin', now());
update public.licencias set dispositivo_id = pg_temp.n(201) where usuario_id = pg_temp.id('a3');
insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia)
select gen_random_uuid(), pg_temp.id('c1'), pg_temp.id(x.quien), 'llamada', x.en, x.en::date
from (values ('a1', pg_temp.pasado('lim_contactos_meses')), ('a3', pg_temp.dentro('lim_contactos_meses')), ('a2', pg_temp.pasado('lim_contactos_meses'))) x(quien, en);
insert into public.auxilios (id, conductor_id, tipo, icono, pago, estado, caduca_en, cerrado_en)
select pg_temp.n(300 + x.n), pg_temp.id(x.quien), 'Ponche', 'ponche', false, 'terminado', x.en, x.en
from (values (1, 'a1', pg_temp.pasado('lim_auxilios_dias')), (2, 'a1', pg_temp.dentro('lim_auxilios_dias')), (3, 'a2', pg_temp.pasado('lim_auxilios_dias'))) x(n, quien, en);
insert into public.referidos (invita_id, invitado_id, clase, estado, causa, viajes_meta, puesto_en, hasta, cambiada_en) values
  (pg_temp.id('a1'), pg_temp.id('a3'), 'conductor', 'no_cuenta', 'no_valido', 5, now() - interval '3 years', now() - interval '2 years', pg_temp.pasado('lim_referidos_meses')),
  (pg_temp.id('a1'), pg_temp.id('a4'), 'conductor', 'no_cuenta', 'no_valido', 5, now() - interval '3 years', now() - interval '2 years', pg_temp.dentro('lim_referidos_meses')),
  (pg_temp.id('a1'), pg_temp.id('a2'), 'conductor', 'no_cuenta', 'no_valido', 5, now() - interval '3 years', now() - interval '2 years', pg_temp.pasado('lim_referidos_meses'));
-- Pagos: el 1 se vacía; el 2 está dentro; el 3 es de quien debe; el 4 aún no ha acabado.
insert into public.pagos_esperados (id, usuario_id, tarifa_id, nombre, importe, moneda, dias, estado, creado_en)
select pg_temp.n(400 + n), pg_temp.id(case n when 3 then 'a2' else 'a1' end), pg_temp.n(1), 'Normal', 500, 'CUP', 30, 'pagado', pg_temp.pasado('lim_pagos_anos') from generate_series(1, 4) n;
insert into public.pagos (id, medio, estado, importe, moneda, numero, fecha, usuario_id, esperado_id, dias, recibido_en, resuelto_en, hasta_antes, hasta_despues)
select pg_temp.n(500 + n), 'transferencia', 'confirmado', 500, 'CUP', 'FALSO5300000' || n, now()::date, pg_temp.id(case n when 3 then 'a2' else 'a1' end), pg_temp.n(400 + n), 30,
       case n when 2 then pg_temp.dentro('lim_pagos_anos') else pg_temp.pasado('lim_pagos_anos') end, now() - interval '4 years', now() - interval '4 years',
       case n when 4 then now() + interval '1 day' else now() - interval '3 years' end
from generate_series(1, 4) n;
insert into public.pagos_cambios (pago_id, hecho) select pg_temp.n(500 + n), 'confirmado' from generate_series(1, 4) n;
insert into privado.plazos (usuario_id, hecho, pago_id, en, hasta_antes, hasta_despues, dias, guardado, margen)
select g.usuario_id, 'pago', g.id, g.recibido_en, g.hasta_antes, g.hasta_despues, 30, '0', '5 days' from public.pagos g where g.id in (select pg_temp.n(500 + n) from generate_series(1, 4) n);
insert into public.avisos_pago (usuario_id, numero, en) values (pg_temp.id('a1'), 'FALSO53000091', pg_temp.pasado('lim_avisos_dias')), (pg_temp.id('a1'), 'FALSO53000092', pg_temp.dentro('lim_avisos_dias'));
insert into public.licencias_cambios (usuario_id, en, cambios) values (pg_temp.id('a1'), pg_temp.pasado('lim_licencias_meses'), '{"x": [1, 2]}'),
  (pg_temp.id('a1'), pg_temp.dentro('lim_licencias_meses'), '{"x": [1, 2]}'), (pg_temp.id('a2'), pg_temp.pasado('lim_licencias_meses'), '{"x": [1, 2]}');
insert into public.desactivaciones (id, motivo, criterio, creada_en) values (pg_temp.n(601), 'Prueba', 'sin30', pg_temp.pasado('lim_bloque_meses')),
  (pg_temp.n(602), 'Prueba', 'sin30', pg_temp.dentro('lim_bloque_meses')), (pg_temp.n(603), 'Prueba', 'sin30', pg_temp.pasado('lim_bloque_meses'));
insert into public.desactivaciones_usuarios (desactivacion_id, usuario_id, resultado) values (pg_temp.n(601), pg_temp.id('a1'), 'x'), (pg_temp.n(602), pg_temp.id('a1'), 'x'),
  (pg_temp.n(603), pg_temp.id('a1'), 'x'), (pg_temp.n(603), pg_temp.id('a2'), 'x');
insert into public.asignaciones_tarifa (id, tarifa_id, creada_en) values (pg_temp.n(611), pg_temp.n(1), pg_temp.pasado('lim_bloque_meses')), (pg_temp.n(612), pg_temp.n(1), pg_temp.dentro('lim_bloque_meses'));
insert into public.asignaciones_tarifa_usuarios (asignacion_id, usuario_id) values (pg_temp.n(611), pg_temp.id('a1')), (pg_temp.n(612), pg_temp.id('a1'));
insert into public.ajustes_cambios (clave, en) values ('plazos_vieja', pg_temp.pasado('lim_ajustes_anos')), ('plazos_dentro', pg_temp.dentro('lim_ajustes_anos'));
insert into public.funciones_cambios (funcion, clave, antes, despues, en) values ('limpieza', 'plazos_vieja', '1', '2', pg_temp.pasado('lim_ajustes_anos'));
insert into public.revisiones (usuario_id, tipo, resumen, resuelta_en, decision, nota) values
  (pg_temp.id('a1'), 'chapa_repetida', 'uno', pg_temp.pasado('lim_notas_meses'), 'visto', 'vieja'), (pg_temp.id('a1'), 'chapa_repetida', 'dos', pg_temp.dentro('lim_notas_meses'), 'visto', 'dentro');
insert into privado.novedades (usuario_id, app, tipo, texto, creada_en) values (pg_temp.id('c1'), 'viajes', 'prueba', 'vieja', pg_temp.pasado('lim_novedades_dias')),
  (pg_temp.id('c1'), 'viajes', 'prueba', 'dentro', pg_temp.dentro('lim_novedades_dias'));
insert into privado.codigos_numero (codigo, usuario_id, telefono, creado_en) values ('53000001', pg_temp.id('a1'), '5350000000', pg_temp.pasado('lim_codigos_dias')),
  ('53000002', pg_temp.id('a1'), '5350000000', pg_temp.dentro('lim_codigos_dias'));
insert into privado.contactos_ayuda (id, canal, dato, orden, activo, apagado_en) values (pg_temp.n(701), 'llamada', '+5350000531', 90, false, pg_temp.pasado('lim_ayuda_dias')),
  (pg_temp.n(702), 'llamada', '+5350000532', 91, false, pg_temp.dentro('lim_ayuda_dias')), (pg_temp.n(703), 'llamada', '+5350000533', 92, true, null);

-- 4. Mirar no borra. Lo que se cuenta es lo justo, y con otro plazo, lo que se iría con ese.
create function pg_temp.mas(clave text, cambios jsonb default null) returns integer language sql as $$
  select (privado.contar_limpieza(cambios) ->> clave)::integer - (select (h.v ->> clave)::integer from habia h) $$;
do $$
declare antes text; esperado jsonb := '{"lim_viajes_meses": 1, "lim_eventos_dias": 1, "lim_posicion_dias": 2, "lim_telefonos_meses": 1, "lim_contactos_meses": 1,
  "lim_auxilios_dias": 1, "lim_referidos_meses": 1, "lim_pagos_anos": 2, "lim_esperas_meses": 0, "lim_avisos_dias": 1, "lim_licencias_meses": 1, "lim_bloque_meses": 3,
  "lim_ajustes_anos": 2, "lim_notas_meses": 1, "lim_novedades_dias": 1, "lim_codigos_dias": 1, "lim_ayuda_dias": 1}';
begin
  select string_agg(k || ': ' || pg_temp.mas(k), ', ') into antes from jsonb_object_keys(esperado) k where pg_temp.mas(k) <> (esperado ->> k)::integer;
  assert antes is null, antes;
  assert pg_temp.mas('lim_viajes_meses', '{"lim_viajes_meses": 6}') >= 3 and pg_temp.mas('lim_viajes_meses') = 1, 'con 6 meses se irían también el 2 y el 5';
  perform pg_temp.soy('ad');
  assert (select array_agg(k) from jsonb_object_keys(public.control_vista_previa_limpieza('{"lim_viajes_meses": 6}')) k) = '{lim_viajes_meses}', 'solo lo que se pregunta';
  assert public.control_vista_previa_limpieza() = privado.contar_limpieza();
end $$;

-- 5. Las tareas de cada noche borran eso y nada más. Repetirlas no borra más.
do $$
declare quedan text;
begin
  assert privado.olvidar_viajes(100000) >= 1 and privado.olvidar_viajes(100000) = 0;
  assert (select array_agg(n order by n) from generate_series(1, 5) n where exists (select 1 from public.solicitudes s where s.id = pg_temp.n(100 + n))) = '{2,3,4,5}', 'viajes';
  perform privado.olvidar_eventos(1000000);
  perform privado.olvidar_auxilios(100000);
  perform privado.olvidar_referidos(100000);
  perform public.revisar_numeros();
  perform privado.olvidar_lo_demas(100000);
  perform public.olvidar_pagos();
  select string_agg(k || ': ' || v, ', ') into quedan from jsonb_each_text(privado.contar_limpieza()) x(k, v) where v <> '0' and pg_temp.mas(k) > 0;
  assert quedan is null, 'sin borrar: ' || quedan;
  assert privado.olvidar_lo_demas(100000) = 0;

  assert (select string_agg(right(e.usuario_id::text, 2), ',' order by e.usuario_id) from public.eventos_uso e
          where e.usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = 'a1,a2', 'eventos: el de dentro y el de quien debe';
  assert (select string_agg(right(p.id::text, 2), ',' order by p.id) from public.perfiles p join gente g on p.id = pg_temp.id(g.quien)
          where p.ubicacion is null) = 'a2,a3', 'la posición de quien no la abre, también si debe';
  assert (select ubicacion_en is not null from public.perfiles where id = pg_temp.id('a3')) and public.ultimo_uso(pg_temp.id('a3')) is not null, 'se sabe cuándo la usó';
  assert (select array_agg(right(d.id::text, 3) order by d.id) from public.dispositivos d where d.usuario_id in (pg_temp.id('a2'), pg_temp.id('a3'))) = '{201,203,204}', 'teléfonos';
  assert (select dispositivo_id from public.licencias where usuario_id = pg_temp.id('a3')) = pg_temp.n(201), 'el de su licencia: una sola prueba';
  assert (select count(*) from public.contactos where cliente_id = pg_temp.id('c1')) = 2 and (select count(*) from public.auxilios where id in (pg_temp.n(301), pg_temp.n(302), pg_temp.n(303))) = 2;
  assert (select array_agg(right(r.invitado_id::text, 2) order by r.invitado_id) from public.referidos r where r.invita_id = pg_temp.id('a1')) = '{a2,a4}', 'invitados';
  -- El dinero: del 1 quedan número e importe; los demás, enteros, y con lo que hace falta para deshacerlos.
  assert (select string_agg(right(g.id::text, 1) || case when g.usuario_id is null then ' vacío' else ' entero' end || (select count(*) from privado.plazos z where z.pago_id = g.id)
            || (select count(*) from public.pagos_cambios c where c.pago_id = g.id) || case when g.esperado_id is null then '' else ' +' end, ', ' order by g.id)
          from public.pagos g where g.numero like 'FALSO5300000_') = '1 vacío00, 2 entero11 +, 3 entero11 +, 4 entero11 +', 'pagos';
  assert exists (select 1 from public.pagos_esperados where usuario_id = pg_temp.id('a2') and estado = 'abierto'), 'lo que debe';
  assert (select string_agg(numero, ',') from public.avisos_pago where usuario_id = pg_temp.id('a1')) = 'FALSO53000092';
  assert (select count(*) from public.licencias_cambios where cambios = '{"x": [1, 2]}' and usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = 2;
  assert (select string_agg(right(d.id::text, 1) || (select count(*) from public.desactivaciones_usuarios u where u.desactivacion_id = d.id), ',' order by d.id)
          from public.desactivaciones d where d.id in (pg_temp.n(601), pg_temp.n(602), pg_temp.n(603))) = '21,31', 'la 603 sigue por quien debe';
  assert (select array_agg(right(d.id::text, 1)) from public.asignaciones_tarifa d where d.id in (pg_temp.n(611), pg_temp.n(612))) = '{2}';
  assert (select string_agg(clave, ',') from public.ajustes_cambios where clave like 'plazos%') = 'plazos_dentro' and not exists (select 1 from public.funciones_cambios where clave = 'plazos_vieja');
  assert (select string_agg(coalesce(nota, 'sin nota') || ' ' || decision, ', ' order by nota) from public.revisiones where usuario_id = pg_temp.id('a1')) = 'dentro visto, sin nota visto';
  assert (select string_agg(texto, ',') from privado.novedades where usuario_id = pg_temp.id('c1')) = 'dentro';
  assert (select string_agg(codigo, ',') from privado.codigos_numero where usuario_id = pg_temp.id('a1')) = '53000002';
  assert (select array_agg(right(id::text, 1) order by id) from privado.contactos_ayuda) = '{2,3}';
end $$;

-- 6. Al dejar de deber, se va lo suyo. Por tandas: nunca más que el tope.
delete from public.pagos_esperados where usuario_id = pg_temp.id('a2') and estado = 'abierto';
insert into public.licencias_cambios (usuario_id, en, cambios) values (pg_temp.id('a2'), pg_temp.pasado('lim_licencias_meses'), '{"x": [1, 2]}');
do $$ begin
  assert privado.olvidar_lo_viejo('lim_licencias_meses', 1) = 1 and exists (select 1 from public.licencias_cambios where usuario_id = pg_temp.id('a2') and cambios = '{"x": [1, 2]}'), 'de uno en uno';
  assert privado.olvidar_lo_viejo('lim_licencias_meses', 1) = 1 and privado.olvidar_lo_viejo('lim_licencias_meses', 1) = 0;
  perform privado.olvidar_viajes(100000);
  assert not exists (select 1 from public.solicitudes where id = pg_temp.n(103)) and exists (select 1 from public.solicitudes where id = pg_temp.n(104)), 'el que está por aclarar sigue';
end $$;

-- 7. Cambiarlo desde control vale desde la noche siguiente, para lo que se borra y para lo que cada uno ve.
do $$ begin
  assert (select count(*) from public.viajes_de(pg_temp.id('c1')) v where v.id in (pg_temp.n(102), pg_temp.n(105))) = 2;
  perform pg_temp.soy('ad');
  perform pg_temp.pon('limpieza', '{"lim_viajes_meses": 6}');
  assert public.control_funciones() #> '{cambios,0}' @> '{"funcion": "limpieza", "clave": "lim_viajes_meses", "antes": 12, "despues": 6, "correo": "prueba-0530-ad@prueba.test"}';
  assert not exists (select 1 from public.viajes_de(pg_temp.id('c1')) v where v.id = pg_temp.n(105)) and exists (select 1 from public.solicitudes where id = pg_temp.n(105));
  perform privado.olvidar_viajes(100000);
  assert not exists (select 1 from public.solicitudes where id in (pg_temp.n(102), pg_temp.n(105)));
  assert (select count(*) from cron.job where jobname in ('olvidar-contactos', 'olvidar-pagos')) = 2, 'sin tareas repetidas';
end $$;

-- 8. Días por avería: cada uno lo lee al abrir, una vez y con el motivo. Si se deshacen antes, no le llega.
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, version_minima = null, comprobar_numero_sms = false;
delete from privado.novedades;
create function pg_temp.lee(quien text, vista bigint default 0) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app(p_instalacion_id => 'plazos-abre-' || quien, p_version_app => '0.3.0', p_funciones => '0', p_novedad => vista) -> 'novedades';
end $$;
create function pg_temp.da(n integer, dias integer, motivo text) returns void language plpgsql as $$
declare quienes uuid[] := array[pg_temp.id('a1'), pg_temp.id('a3')]; h text;
begin
  perform pg_temp.soy('ad');
  h := public.control_vista_previa_dias(dias, quienes) ->> 'huella';
  perform public.control_dar_dias(pg_temp.n(n), h, dias, motivo, quienes), public.control_dar_dias(pg_temp.n(n), h, dias, motivo, quienes);
end $$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;
do $$
declare r jsonb;
begin
  perform pg_temp.da(801, 3, '  Se cayó la red en toda la ciudad ');
  r := pg_temp.lee('a1');
  assert jsonb_array_length(r) = 1 and r #>> '{0,texto}' = 'Te dimos 3 días: Se cayó la red en toda la ciudad' and r #>> '{0,tipo}' = 'averia', r::text;
  assert pg_temp.lee('a1', (r #>> '{0,id}')::bigint) is null, 'leído una vez';
  assert pg_temp.lee('a4') is null, 'a quien no se le dieron, nada';
  perform pg_temp.soy('ad');
  perform public.control_deshacer_dias(pg_temp.n(801), public.control_vista_previa_deshacer_dias(pg_temp.n(801)) ->> 'huella');
  assert pg_temp.lee('a3') is null, 'deshechos antes de abrir la app';
  perform pg_temp.da(802, 1, rpad('Motivo largo', 200, '.'));
  assert pg_temp.lee('a3') #>> '{0,texto}' = 'Te dimos 1 día: ' || rpad('Motivo largo', 200, '.');
  perform pg_temp.da(803, 30, rpad('Motivo largo', 200, '.'));
end $$;
reset role;

-- 9. Cobrar al entregar: sin tope al empezar, y se puede volver a poner.
create function pg_temp.cobra(cuanto text) returns integer language sql security definer as $$
  select cobro from privado.leer_domicilio(gen_random_uuid(), format('{"tipo": "Paquete", "tamano": "Una caja", "recibe": "Marta", "telefono": "50000000", "paga": "manda", "cobro": %s}', cuanto)::jsonb) $$;
update public.funciones set encendida = true, desde_version = '0.3.0' where clave = 'domicilio';
do $$ begin
  assert pg_temp.cobra('5001') = 5001 and pg_temp.cobra('9999999') = 9999999;
  assert public.funciones_al_telefono('0.3.0', '') -> 'domicilio' = '{"dom_cobro_max": 9999999}', 'la app instalada no para a nadie';
  perform pg_temp.soy('ad');
  perform pg_temp.pon('domicilio', '{"dom_sin_tope": false}');
  assert pg_temp.cobra('5000') = 5000 and public.funciones_al_telefono('0.3.0', '') -> 'domicilio' = '{"dom_cobro_max": 5000}', 'el que había';
  perform pg_temp.falla('select pg_temp.cobra(''5001'')', '23514', 'cobro');
  perform pg_temp.pon('domicilio', '{"dom_cobro_max": 0}');
  perform pg_temp.falla('select pg_temp.cobra(''1'')', '23514', 'cobro');
  perform pg_temp.pon('domicilio', '{"dom_sin_tope": true}');
  assert pg_temp.cobra('5001') = 5001;
end $$;

rollback;
\echo '✔ 53 plazos, avisos de avería y cobro sin tope'
