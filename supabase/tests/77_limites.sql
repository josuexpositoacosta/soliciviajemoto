-- Pruebas de 20270101140000_limites.sql (docs/08-tareas.md, N2). Cada caso empieza de cero y se deshace; al final se dicen todos los que no
-- cumplen. Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000770' || quien)::uuid $$;
create function pg_temp.cosa(cual text) returns uuid language sql as $$ select md5('0770' || cual)::uuid $$;
-- Como la app, con esa cuenta. base(): otra vez quien lo ve todo.
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('role', 'authenticated', true), set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}'::jsonb end)::text, true);
$$;
create function pg_temp.base() returns void language sql as $$ select set_config('role', 'none', true) $$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail, dijo = message_text;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle),
    format('esperaba %s %s y hubo %s %s (%s)', codigo, detalle, hubo, el_detalle, dijo);
end $$;
create function pg_temp.abre(quien text, telefono text, version text default '0.5.0') returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app(p_instalacion_id => 'limites-' || telefono, p_modelo => 'Redmi', p_version_app => version);
end $$;
create function pg_temp.mapa() returns integer language sql as $$
  select json_array_length(public.transportes_en_mapa('SRID=4326;POINT(-79.95 22.4)', 'Limitelandia', null, 10000));
$$;
create function pg_temp.ajusta(cual text, cambios jsonb) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_cambiar_funcion(cual, (select (x ->> 'cambiada_en')::timestamptz
    from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = cual), cambios);
end $$;
create function pg_temp.novedades(quien text, cual text) returns text language sql security definer as $$
  select coalesce(string_agg(n.texto, ' | ' order by n.id), '') from privado.novedades n where n.usuario_id = pg_temp.id(quien) and n.tipo = cual;
$$;
-- Lo que se ve de ese negocio, y lo que propone.
create function pg_temp.numeros(quien text) returns text language sql security definer as $$
  select concat_ws(' ', n.telefono, n.whatsapp, n.propuesta) from public.negocios n where n.id = pg_temp.cosa('negocio ' || quien);
$$;
create function pg_temp.decide(quien text, que text, motivo text default null) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_negocio_decidir(pg_temp.cosa('negocio ' || quien),
    (public.control_negocio(pg_temp.cosa('negocio ' || quien)) ->> 'cambiada_en')::timestamptz, que, motivo);
end $$;
create function pg_temp.avisos(canal text, quien text) returns text language sql security definer as $$
  select coalesce(string_agg(event || '=' || n, ' ' order by event), '') from (
    select m.event, count(*) as n from realtime.messages m where m.topic = canal || ':' || pg_temp.id(quien) group by m.event) x;
$$;
create function pg_temp.domicilio(aceptado boolean) returns void language plpgsql as $$
begin
  perform pg_temp.soy('c1');
  perform public.pedir_domicilio(p_id => pg_temp.cosa('caja'), p_lat => 22.4, p_lon => -79.95, p_ciudad => 'Limitelandia', p_referencia => 'El parque',
    p_destino => 'Calle Inventada 1', p_destino_lat => 22.41, p_destino_lon => -79.96, p_nota => 'Una caja',
    p_domicilio => '{"tipo": "Paquete", "tamano": "Una caja", "recibe": "Persona Inventada", "telefono": "50000770", "paga": "manda"}');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta(pg_temp.cosa('precio'), pg_temp.cosa('caja'), 300, 'CUP', 5);
  if aceptado then
    perform pg_temp.soy('c1');
    perform public.aceptar_oferta(pg_temp.cosa('precio'));
  end if;
end $$;
-- Con a1 o d1 no se puede: los demás tienen que salir igual.
create function pg_temp.no_puede() returns trigger language plpgsql as $$
begin
  if coalesce(to_jsonb(new) ->> 'usuario_id', to_jsonb(new) ->> 'dueno_id', to_jsonb(new) ->> 'invita_id') in (pg_temp.id('a1')::text, pg_temp.id('d1')::text) then
    raise exception 'Prueba: con esta persona no se puede';
  end if;
  return new;
end $$;
create temp table mal (caso text, dijo text);
create function pg_temp.caso(nombre text, cuerpo text) returns void language plpgsql as $$
declare dijo text;
begin
  begin
    execute format('do $hacer$ declare r jsonb; v record; t text; begin %s raise exception using errcode = ''OK000''; end $hacer$', cuerpo);
  exception when sqlstate 'OK000' then
    return;
  when others or assert_failure then
    dijo := sqlerrm;
  end;
  raise warning '✘ caso %: %', nombre, dijo;
  insert into mal values (nombre, dijo);
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- c1 y c2 clientes · a1 y a2 conductores · d1 y d2 con un negocio publicado · ad administrador · f1 entró con Google y aún no tiene perfil
create temp table gente (quien text primary key, n integer);
insert into gente select s, n from unnest(array['c1', 'c2', 'a1', 'a2', 'd1', 'd2', 'ad', 'f1']) with ordinality t(s, n);
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(quien), 'limites-' || quien || '@prueba.test', case when quien = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb from gente;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(quien), 'Limite ' || quien, case when quien in ('a1', 'a2') then 'conductor' else 'cliente' end::public.rol_usuario, 'Limitelandia', '+53 5 977 000' || n,
       quien in ('a1', 'a2'), 'SRID=4326;POINT(-79.95 22.4)', now() from gente where quien <> 'f1';
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P97700' || right(s, 1), 'Roja' from unnest(array['a1', 'a2']) s;
insert into public.dispositivos (usuario_id, instalacion_id, version_app, primer_acceso)
select pg_temp.id(quien), 'limites-' || quien, '0.5.0', now() - interval '9 days' from gente where quien <> 'f1';
insert into public.licencias (usuario_id, desde, conductor_desde, hasta)
select pg_temp.id(quien), now() - interval '90 days', case when quien like 'a_' and quien <> 'ad' then now() - interval '90 days' end, now() + interval '30 days'
from gente where quien <> 'f1' on conflict (usuario_id) do update set conductor_desde = excluded.conductor_desde, hasta = excluded.hasta;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.perfiles set disponible = true where ciudad = 'Limitelandia' and rol = 'conductor';
update public.funciones set encendida = clave in ('domicilio', 'negocios', 'niveles') or not con_interruptor, valores = '{}',
  desde_version = case when clave in ('domicilio', 'negocios', 'niveles') then '0.3.0' else desde_version end;
insert into public.negocios (id, dueno_id, estado, nombre, categoria_id, punto, direccion, ciudad, telefono, whatsapp, publicado_en, hasta)
select pg_temp.cosa('negocio ' || s), pg_temp.id(s), 'publicado', 'Taller ' || s, (select c.id from public.negocio_categorias c where c.nombre = 'Otros'),
       'SRID=4326;POINT(-79.95 22.4)', 'Calle Inventada 7', 'Limitelandia', '50000771', '5350000771', now(), now() + interval '60 days' from unnest(array['d1', 'd2']) s;

-- ---------------------------------------------------------------------------------------------
-- 13. Lo que puede guardar una cuenta
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('13, letras del perfil', $$
  perform pg_temp.soy('c1');
  perform pg_temp.falla('update public.perfiles set ciudad = repeat(''x'', 200) where id = auth.uid()', '23514');
  perform pg_temp.falla('update public.perfiles set foto_url = repeat(''x'', 5000) where id = auth.uid()', '23514');
  perform pg_temp.soy('f1');
  perform pg_temp.falla('insert into public.perfiles (id, nombre, email) values (auth.uid(), ''Nueva'', repeat(''x'', 2000))', '23514');
$$);
select pg_temp.caso('13, los espacios también son letras', $$
  perform pg_temp.soy('f1');
  perform pg_temp.falla('insert into public.perfiles (id, nombre) values (auth.uid(), ''Nueva'' || repeat('' '', 200))', '23514');
  perform pg_temp.soy('a1');
  perform pg_temp.falla('update public.vehiculos set marca = marca || repeat('' '', 200) where conductor_id = auth.uid()', '23514');
  perform pg_temp.falla('update public.vehiculos set chapa = chapa || repeat('' '', 200) where conductor_id = auth.uid()', '23514');
  perform pg_temp.falla('update public.vehiculos set color = color || repeat('' '', 200) where conductor_id = auth.uid()', '23514');
$$);
select pg_temp.caso('13, tildes y emojis cuentan como una letra', $$
  perform pg_temp.soy('f1');
  insert into public.perfiles (id, nombre) values (auth.uid(), repeat('ñ', 40) || repeat('🛵', 40));
  update public.perfiles set ciudad = repeat('🛵', 80) where id = auth.uid();
$$);
select pg_temp.caso('13, lo de siempre sigue igual', $$
  perform pg_temp.soy('c1');
  update public.perfiles set ciudad = 'San Antonio de los Baños', ubicacion = 'SRID=4326;POINT(-79.95 22.4)', ubicacion_en = now() where id = auth.uid();
  perform pg_temp.soy('f1');
  for i in 1..2 loop
    insert into public.perfiles (id, nombre, email, foto_url) values (auth.uid(), 'Nueva', 'limites-f1@prueba.test', 'https://foto.test/' || repeat('x', 1000))
    on conflict (id) do nothing;
  end loop;
  assert (select count(*) from public.perfiles) = 1;
$$);
select pg_temp.caso('13, teléfonos nuevos en un día', $$
  perform pg_temp.soy('c1');
  for i in 1..10 loop perform pg_temp.abre('c1', 'nuevo-' || i); end loop;
  perform pg_temp.falla($q$select pg_temp.abre('c1', 'nuevo-11')$q$, 'PT429', 'tope_telefonos');
  -- Con los que ya tenía entra siempre, y a los demás no les toca.
  assert pg_temp.abre('c1', 'c1') ? 'perfil' and pg_temp.abre('c1', 'nuevo-3') ? 'perfil' and pg_temp.abre('c2', 'nuevo-1') ? 'perfil';
  perform pg_temp.base();
  update public.dispositivos set primer_acceso = now() - interval '25 hours' where usuario_id = pg_temp.id('c1');
  assert pg_temp.abre('c1', 'nuevo-11') ? 'perfil', 'al día siguiente';
$$);
select pg_temp.caso('13 y 14, los topes se cambian en control y no pueden cortar a todos', $$
  perform pg_temp.falla($q$select pg_temp.ajusta('topes', '{"top_telefonos_dia": 2}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajusta('topes', '{"top_mapa_hora": 119}')$q$, '22023');
  perform pg_temp.ajusta('topes', '{"top_telefonos_dia": 3, "top_mapa_hora": 120}');
  for i in 1..3 loop perform pg_temp.abre('c1', 'nuevo-' || i); end loop;
  perform pg_temp.falla($q$select pg_temp.abre('c1', 'nuevo-4')$q$, 'PT429', 'tope_telefonos');
  for i in 1..120 loop perform pg_temp.mapa(); end loop;
  perform pg_temp.falla('select pg_temp.mapa()', 'PT429', 'muchas_consultas');
$$);

-- ---------------------------------------------------------------------------------------------
-- 14. Las consultas del mapa
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('14, el mapa', $$
  perform pg_temp.soy('c1');
  for i in 1..300 loop perform pg_temp.mapa(); end loop;
  perform pg_temp.falla('select pg_temp.mapa()', 'PT429', 'muchas_consultas');
  perform pg_temp.soy('c2');
  assert pg_temp.mapa() = 2, 'a otra cuenta no le toca';
  perform pg_temp.base();
  update privado.consultas_mapa set hora = hora - interval '1 hour' where usuario_id = pg_temp.id('c1');
  perform pg_temp.soy('c1');
  assert pg_temp.mapa() = 2, 'a la hora siguiente';
  perform pg_temp.falla('select * from privado.consultas_mapa', '42501');
  perform pg_temp.falla('select privado.contar_consulta(auth.uid())', '42501');
  perform pg_temp.base();
  assert (select c.relpersistence = 'u' from pg_class c where c.oid = 'privado.consultas_mapa'::regclass), 'contar no escribe en el registro del disco';
$$);

-- ---------------------------------------------------------------------------------------------
-- 15. El teléfono de un negocio publicado
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('15, se ve al momento y control se entera una vez', $$
  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.cosa('negocio d1'), '{"descripcion": "Taller inventado"}');
  assert pg_temp.novedades('ad', 'negocios') = '', 'lo demás no avisa';
  perform public.guardar_negocio(pg_temp.cosa('negocio d1'), '{"telefono": "50000772"}');
  perform public.guardar_negocio(pg_temp.cosa('negocio d1'), '{"whatsapp": "50000772"}');
  assert pg_temp.numeros('d1') = '50000772 5350000772', pg_temp.numeros('d1');
  assert pg_temp.novedades('ad', 'negocios') = '«Taller d1» cambió su teléfono o su WhatsApp, y ya se ve. Míralo en su ficha.', pg_temp.novedades('ad', 'negocios');
  assert pg_temp.novedades('d1', 'negocios') = '';
  -- Dice de qué negocio es, y los avisos que no son de uno salen como siempre.
  perform pg_temp.base();
  insert into privado.novedades (usuario_id, app, tipo, texto) values (pg_temp.id('ad'), 'control', 'otro', 'Otro aviso');
  perform pg_temp.soy('ad');
  r := public.mis_novedades(0);
  assert r #>> '{0,negocio}' = pg_temp.cosa('negocio d1')::text and (r -> 1) - 'id' = '{"tipo": "otro", "texto": "Otro aviso"}', r::text;
$$);
select pg_temp.caso('15, con el ajuste espera a control', $$
  perform pg_temp.ajusta('negocios', '{"neg_contacto_revision": true}');
  perform pg_temp.soy('d1');
  r := public.guardar_negocio(pg_temp.cosa('negocio d1'), '{"telefono": "50000772", "whatsapp": "50000773", "descripcion": "Taller inventado"}');
  assert r @> '{"telefono": "50000772", "whatsapp": "5350000773", "descripcion": "Taller inventado", "cambios": "sin_enviar", "estado": "publicado"}', r::text;
  assert pg_temp.numeros('d1') like '50000771 5350000771 {%' and pg_temp.novedades('ad', 'negocios') = '', pg_temp.numeros('d1');
  r := public.enviar_negocio(pg_temp.cosa('negocio d1'));
  assert r ->> 'cambios' = 'por_revisar', r::text;
  perform pg_temp.soy('ad');
  r := public.control_negocio(pg_temp.cosa('negocio d1'));
  assert r -> 'antes' = '{"telefono": "50000771", "whatsapp": "5350000771"}' and r #>> '{datos,telefono}' = '50000772', r::text;
  perform pg_temp.decide('d1', 'publicar');
  assert pg_temp.numeros('d1') = '50000772 5350000773', pg_temp.numeros('d1');
  -- Rechazado, sigue el de antes. Y quitar el WhatsApp no espera a nadie.
  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.cosa('negocio d1'), '{"telefono": "50000779"}'), public.enviar_negocio(pg_temp.cosa('negocio d1'));
  perform pg_temp.decide('d1', 'rechazar', 'El teléfono no responde.');
  assert pg_temp.numeros('d1') like '50000772 %', pg_temp.numeros('d1');
  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.cosa('negocio d1'), '{"telefono": "50000772", "whatsapp": null}');
  assert pg_temp.numeros('d1') = '50000772', pg_temp.numeros('d1');
$$);

-- ---------------------------------------------------------------------------------------------
-- 19. Un domicilio acordado, y la app vieja
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('19, el conductor abre la vieja', $$
  perform pg_temp.domicilio(true);
  r := pg_temp.abre('a1', 'a1', '0.2.0');
  -- Solo dice «viajes» si no lleva ninguno: sin esa clave, la app pregunta cuáles.
  assert not r ? 'viajes', 'al abrir: ' || (r ->> 'viajes');
  select * into v from public.viaje_actual();
  assert v.id = pg_temp.cosa('caja') and v.telefono is not null, 'viaje_actual';
  t := pg_temp.avisos('conductor', 'a1');
  perform pg_temp.soy('c1');
  perform public.cancelar_solicitud(pg_temp.cosa('caja'));
  assert pg_temp.avisos('conductor', 'a1') <> t, 'le avisa de que lo cancelaron';
$$);
select pg_temp.caso('19, con la vieja no puede cerrarlo, y le dice que actualice', $$
  perform pg_temp.domicilio(true), pg_temp.abre('a1', 'a1', '0.2.0');
  foreach t in array array['terminar_viaje', 'cancelar_viaje'] loop
    begin
      execute format('select public.%I(pg_temp.cosa(''caja''))', t);
      assert false, t || ' no falló';
    exception when sqlstate 'PT409' or check_violation then
      assert sqlerrm like '%ctualiza la app%', t || ': ' || sqlerrm;
    end;
  end loop;
  perform pg_temp.abre('a1', 'a1');
  perform pg_temp.falla($q$select public.terminar_viaje(pg_temp.cosa('caja'))$q$, 'PT409', 'domicilio');
  perform public.cancelar_viaje(pg_temp.cosa('caja'), 'no_puedo');
$$);
select pg_temp.caso('19, el cliente abre la vieja', $$
  perform pg_temp.domicilio(true);
  r := pg_temp.abre('c1', 'c1', '0.2.0');
  assert r #>> '{solicitud,id}' = pg_temp.cosa('caja')::text, 'al abrir: ' || coalesce(r ->> 'solicitud', 'nada');
  assert (select count(*) from public.solicitudes where estado = 'asignada') = 1, 'la tabla';
  perform pg_temp.soy('a1');
  perform public.enviar_posicion(22.401, -79.951);
  assert pg_temp.avisos('cliente', 'c1') like '%posicion=1%', 'por dónde viene: ' || pg_temp.avisos('cliente', 'c1');
  perform pg_temp.base();
  update public.solicitudes set recogida_en = now() - interval '13 hours' where id = pg_temp.cosa('caja');
  perform pg_temp.soy('c1');
  assert public.mis_viajes() #>> '{viajes,0,id}' = pg_temp.cosa('caja')::text, 'si nadie lo cerró, en el archivo';
$$);
select pg_temp.caso('19, lo que no está acordado, como siempre', $$
  perform pg_temp.domicilio(false), pg_temp.abre('c1', 'c1', '0.2.0');
  assert (select count(*) from public.solicitudes) = 0 and not pg_temp.abre('c1', 'c1', '0.2.0') ? 'solicitud';
  assert pg_temp.abre('a2', 'a2', '0.2.0') #> '{solicitudes,filas}' = '[]';
$$);

-- ---------------------------------------------------------------------------------------------
-- 22. El nombre viene de Google
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('22, no se cambia a mano', $$
  perform pg_temp.soy('c1');
  perform pg_temp.falla('update public.perfiles set nombre = ''Otro'' where id = auth.uid()', '42501');
  update public.perfiles set telefono = '+53 5 977 0099' where id = auth.uid();
  assert (select p.nombre || p.telefono from public.perfiles p) = 'Limite c1+53 5 977 0099';
$$);

-- ---------------------------------------------------------------------------------------------
-- 23. Una fila rara no para el repaso de los demás, y lo ve control
-- ---------------------------------------------------------------------------------------------
select pg_temp.caso('23, niveles', $$
  insert into privado.niveles (usuario_id, viajes, ultimo_viaje) select pg_temp.id(s), 60, now() from unnest(array['a1', 'a2']) s;
  create trigger prueba before update on privado.niveles for each row execute function pg_temp.no_puede();
  perform privado.repasar_niveles(100000);
  assert (select array_agg(n.nivel order by n.usuario_id) from privado.niveles n where n.usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = '{1,2}', 'a2 no subió';
  perform privado.repasar_niveles(100000);
  assert pg_temp.novedades('ad', 'tarea_cobro') like 'No se pudo revisar el nivel de Limite a1.%' and pg_temp.novedades('ad', 'tarea_cobro') not like '%|%',
    pg_temp.novedades('ad', 'tarea_cobro');
$$);
select pg_temp.caso('23, negocios que vencen', $$
  update public.negocios set hasta = now() + case dueno_id when pg_temp.id('d1') then interval '1 day' else interval '2 days' end
  where dueno_id in (pg_temp.id('d1'), pg_temp.id('d2'));
  create trigger prueba before update on public.negocios for each row execute function pg_temp.no_puede();
  perform privado.repasar_negocios(100000);
  assert pg_temp.novedades('d1', 'negocios') = '' and pg_temp.novedades('d2', 'negocios') like '«Taller d2» deja de verse%', pg_temp.novedades('d2', 'negocios');
  assert pg_temp.novedades('ad', 'tarea_cobro') like 'No se pudo avisar de que vence el negocio de Limite d1.%', pg_temp.novedades('ad', 'tarea_cobro');
$$);
select pg_temp.caso('23, días por invitar', $$
  insert into public.referidos (invita_id, invitado_id, clase, viajes_meta, hasta)
  values (pg_temp.id('a1'), pg_temp.id('d1'), 'negocio', 5, now() + interval '9 days'), (pg_temp.id('a2'), pg_temp.id('d2'), 'negocio', 5, now() + interval '9 days');
  create trigger prueba before update on public.referidos for each row execute function pg_temp.no_puede();
  perform privado.repasar_negocios(100000);
  assert (select array_agg(x.viajes order by x.invita_id) from public.referidos x where x.invita_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = '{0,1}';
  assert pg_temp.novedades('ad', 'tarea_cobro') like 'No se pudo sumar el día del negocio invitado de Limite a1.%', pg_temp.novedades('ad', 'tarea_cobro');
$$);

do $$ begin
  assert not exists (select 1 from mal), format('no cumplen: %s', (select string_agg(m.caso, ' · ') from mal m));
end $$;
rollback;
\echo '✔ 77_limites'
