-- Pruebas de conductores cerca (D1): ficha pública, mapa con fichas, búsqueda, conductor preferido y «Mis conductores».
-- Las que van a la vez están en simultaneas.sh.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql
\ir _mapa.sql

-- c1 y c2 clientes · a1…a5 conductores: a1 y a2 motos, a3 auto, a4 moto en otra ciudad, a más de 10 km, a5 moto que nunca activa la ficha
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000a' || s)::uuid, 'cerca-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'a1', 'a2', 'a3', 'a4', 'a5']) s;

insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-000000000ac1', 'Clara', 'cliente', 'Cercalandia', null, null, '+53 5 911 0001', false),
  ('00000000-0000-0000-0000-000000000ac2', 'Carlos', 'cliente', 'Cercalandia', null, null, null, false),
  ('00000000-0000-0000-0000-000000000aa1', 'Yunior Pérez Muñoz', 'conductor', 'Cercalandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 911 0011', true),
  ('00000000-0000-0000-0000-000000000aa2', 'Juana Díaz', 'conductor', 'Cercalandia',
   'SRID=4326;POINT(-79.96037 22.41012)', now(), '59110012', true),
  ('00000000-0000-0000-0000-000000000aa3', 'Ñico Saquito', 'conductor', 'Cercalandia',
   'SRID=4326;POINT(-79.96037 22.46012)', now(), '53 5 911 0013', true),
  ('00000000-0000-0000-0000-000000000aa4', 'Yunior Lejos', 'conductor', 'Otralandia',
   'SRID=4326;POINT(-79.95037 22.70012)', now(), '+53 5 911 0014', true),
  ('00000000-0000-0000-0000-000000000aa5', 'Yunior Oculto', 'conductor', 'Cercalandia',
   'SRID=4326;POINT(-79.95137 22.40012)', now(), '+53 5 911 0015', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-000000000aa1', 'moto', 'Suzuki', 'P911-001', 'Roja', 1),
  ('00000000-0000-0000-0000-000000000aa2', 'moto', 'Honda', 'P911002', 'Negra', 1),
  ('00000000-0000-0000-0000-000000000aa3', 'auto', 'Lada', 'P911003', 'Azul', 4),
  ('00000000-0000-0000-0000-000000000aa4', 'moto', 'Jawa', 'P911004', 'Verde', 1),
  ('00000000-0000-0000-0000-000000000aa5', 'moto', 'MZ', 'P911005', 'Gris', 1);
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles where id::text like '00000000-0000-0000-0000-000000000a%';
update public.perfiles set disponible = true where id::text like '00000000-0000-0000-0000-000000000aa_';

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-000000000a' || quien, 'role', 'authenticated')::text, true);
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
-- La ficha que tiene ahora un conductor, y los nombres que devuelve una búsqueda.
create function pg_temp.ficha(quien text) returns text language sql security definer as $$
  select id from public.fichas_publicas where conductor_id = ('00000000-0000-0000-0000-000000000a' || quien)::uuid;
$$;
create function pg_temp.busca(texto text) returns text language sql as $$
  select coalesce(string_agg(x ->> 'nombre', ', ' order by n), 'nadie')
  from jsonb_array_elements(public.buscar_conductor(texto)) with ordinality as e (x, n);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Nadie tiene ficha de fábrica. Se activa, repetir da la misma, y al apagarla y encenderla cambia.
do $$
declare una text; otra text;
begin
  perform pg_temp.soy('c1');
  assert not exists (select 1 from pg_temp.transportes_en_mapa(
    'SRID=4326;POINT(-79.96037 22.40012)'::extensions.geography, 'Cercalandia') where ficha is not null), 'fichas de fábrica';
  assert pg_temp.busca('Yunior') = 'nadie', 'sin activarla no debería salir';
  perform pg_temp.falla('select public.activar_ficha(true)', '23514');
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.activar_ficha(null)', '23514');
  una := public.activar_ficha(true);
  assert una ~ '^[A-Za-z0-9_-]{12}$', format('identificador raro: %s', una);
  assert public.activar_ficha(true) = una, 'repetir no debería cambiarla';
  assert (select id from public.fichas_publicas) = una, 'el conductor lee la suya';
  assert public.activar_ficha(false) is null and public.activar_ficha(false) is null, 'apagarla, y repetirlo';
  otra := public.activar_ficha(true, true, true);
  assert otra <> una, 'al volver a activarla debería ser otra';
  perform pg_temp.soy('a2');
  assert (select count(*) from public.fichas_publicas) = 0, 'no lee la de otro';
  perform pg_temp.soy('c1');
  assert (select count(*) from public.fichas_publicas) = 0, 'el cliente no lee la tabla';
  assert not exists (select 1 from public.fichas(array[una])), 'la vieja ya no vale';
  assert (select count(*) from public.fichas(array[otra])) = 1, 'la nueva sí';
end $$;
do $$
declare q text;
begin
  foreach q in array array['a2', 'a3', 'a4'] loop
    perform pg_temp.soy(q);
    perform public.activar_ficha(true, true, true);
  end loop;
end $$;

-- 2. El mapa: sin radio, como siempre; con él, todos hasta 10 km. La ficha, solo de quien la activó. Sin afinar nada.
do $$
declare r record; antes jsonb; ahora jsonb;
begin
  perform pg_temp.soy('c1');
  select jsonb_agg(to_jsonb(t) - 'ficha') into antes
  from pg_temp.transportes_en_mapa(p_ubicacion => 'SRID=4326;POINT(-79.96037 22.40012)'::extensions.geography, p_ciudad => 'Cercalandia') t;
  assert jsonb_array_length(antes) = 3, format('sin radio, los 3 a menos de 2 km: %s', antes);
  select jsonb_agg(to_jsonb(t) - 'ficha') into ahora
  from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.96037 22.40012)'::extensions.geography, 'Cercalandia', null, 2000) t;
  assert ahora = antes, 'mismas filas, valores y orden';
  assert (select count(*) from pg_temp.transportes_en_mapa(
    'SRID=4326;POINT(-79.96037 22.40012)'::extensions.geography, 'Cercalandia', null, 10000)) = 4, 'hasta 10 km, también el auto';
  assert (select count(*) from pg_temp.transportes_en_mapa(
    'SRID=4326;POINT(-79.96037 22.40012)'::extensions.geography, 'Cercalandia', 'auto', 10000)) = 1, 'por tipo';
  assert (select count(*) from pg_temp.transportes_en_mapa(
    'SRID=4326;POINT(-79.96037 22.36012)'::extensions.geography, 'Cercalandia', 'auto', 50000)) = 0, 'nunca más de 10 km';
  for r in select * from pg_temp.transportes_en_mapa(
    'SRID=4326;POINT(-79.96037 22.40012)'::extensions.geography, 'Cercalandia', null, 10000)
  loop
    assert round(r.lat::numeric, 3) = r.lat::numeric and round(r.lon::numeric, 3) = r.lon::numeric, format('punto sin redondear: %s', r);
    assert r.distancia_m::integer % 100 = 0, format('distancia sin redondear: %s', r);
    assert (r.ficha is null) = (abs(r.lon + 79.951) < 0.0001), format('ficha de quien no la activó, o falta: %s', r);
    assert r.ficha is null or r.ficha in (pg_temp.ficha('a1'), pg_temp.ficha('a2'), pg_temp.ficha('a3')), 'ficha ajena';
  end loop;
end $$;

-- 3. fichas(): lo justo, las que valgan y con tope.
do $$
declare r record;
begin
  perform pg_temp.soy('c1');
  select * into strict r from public.fichas(array[pg_temp.ficha('a1'), 'no-existe', null]);
  assert (r.nombre, r.tipo, r.marca, r.color, r.disponible) = ('Yunior Pérez', 'moto', 'Suzuki', 'Roja', true), format('%s', r);
  assert (select array_agg(k order by k) from jsonb_object_keys(to_jsonb(r)) k)
    = array['color', 'disponible', 'id', 'marca', 'nivel', 'nombre', 'tipo'] and r.nivel is null, format('columnas: %s', to_jsonb(r));
  assert (select count(*) from public.fichas(null)) = 0 and (select count(*) from public.fichas('{}')) = 0, 'sin ids, nada';
  assert (select count(*) from public.fichas(array_fill('x'::text, array[60]))) = 0, '60 caben';
  perform pg_temp.falla($q$select * from public.fichas(array_fill('x'::text, array[61]))$q$, '23514');
end $$;
reset role;
update public.perfiles set ubicacion_en = now() - interval '31 minutes' where id = '00000000-0000-0000-0000-000000000aa1';
update public.licencias set estado = 'desactivada'
where usuario_id = '00000000-0000-0000-0000-000000000aa2';
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  assert (select disponible from public.fichas(array[pg_temp.ficha('a1')])) is false, 'sin posición reciente no está disponible';
  assert (select count(*) from public.fichas(array[pg_temp.ficha('a2')])) = 0, 'sin licencia no hay ficha';
  assert pg_temp.busca('Juana') = 'nadie' and pg_temp.busca('P911002') = 'nadie', 'sin licencia no se encuentra';
end $$;
reset role;
update public.perfiles set ubicacion_en = now() where id = '00000000-0000-0000-0000-000000000aa1';
update public.licencias set estado = 'activa' where usuario_id = '00000000-0000-0000-0000-000000000aa2';
delete from public.busquedas_conductor;
set local role authenticated;

-- 4. Buscar por nombre: con faltas, sin tildes, en cualquier orden, solo en la ciudad y solo con ficha. El segundo apellido no se enseña ni sirve para buscar.
do $$
declare caso text[];
begin
  perform pg_temp.soy('c1');
  foreach caso slice 1 in array array[
    ['Yunior', 'Yunior Pérez'], ['yunier peres', 'Yunior Pérez'], ['MUNOZ', 'nadie'],
    ['perez yunior', 'Yunior Pérez'], ['Junior', 'Yunior Pérez'], ['nico', 'Ñico Saquito'],
    ['Juana', 'Juana Díaz'], ['Ana', 'nadie'], ['Oculto', 'nadie'], ['Lejos', 'nadie'], ['%%%', 'nadie']]
  loop
    assert pg_temp.busca(caso[1]) = caso[2], format('«%s»: %s', caso[1], pg_temp.busca(caso[1]));
  end loop;
  perform pg_temp.falla($q$select public.buscar_conductor('Yu')$q$, '23514');
  perform pg_temp.falla($q$select public.buscar_conductor(null)$q$, '23514');
  perform pg_temp.falla(format('select public.buscar_conductor(%L)', repeat('a', 61)), '23514');
  -- Un conductor no se encuentra a sí mismo.
  perform pg_temp.soy('a1');
  assert pg_temp.busca('P911001') = 'nadie', 'a sí mismo no';
end $$;

-- 5. Por teléfono o chapa: enteros y escritos de cualquier manera; por trozos, nada. También los de otra ciudad.
do $$
declare t text;
begin
  perform pg_temp.soy('c2');
  foreach t in array array['59110011', '5 911 0011', '+53 5911-0011', '0053 5 911 00 11', '5359110011', 'p911001', 'P 911-001'] loop
    assert pg_temp.busca(t) = 'Yunior Pérez', format('«%s»: %s', t, pg_temp.busca(t));
  end loop;
  foreach t in array array['5911001', '9110011', '911001', 'P91100', '110011', '591100110', '59110015', 'P911005', '59999999', 'Yunior 5'] loop
    assert pg_temp.busca(t) = 'nadie', format('«%s» no debería encontrar: %s', t, pg_temp.busca(t));
  end loop;
  assert pg_temp.busca('59110012') = 'Juana Díaz' and pg_temp.busca('+53 59110013') = 'Ñico Saquito', 'guardados sin + o sin 53';
  assert pg_temp.busca('P911004') = 'Yunior Lejos', 'el número vale en cualquier ciudad';
  -- Nunca salen el teléfono, la chapa ni la cuenta.
  assert (select array_agg(k order by k) from jsonb_object_keys(public.buscar_conductor('P911001') -> 0) k)
    = array['color', 'disponible', 'id', 'marca', 'nombre', 'tipo'], 'columnas de la búsqueda';
  -- No activó la ficha o no existe: la misma respuesta.
  assert public.buscar_conductor('59110015') = public.buscar_conductor('59999999'), 'no debería distinguirse';
end $$;

-- 6. El tope: 30 en la última hora, y no queda qué se buscó.
reset role;
delete from public.busquedas_conductor;
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  for i in 1..30 loop
    perform public.buscar_conductor('P999999');
  end loop;
  perform pg_temp.falla($q$select public.buscar_conductor('P999999')$q$, 'PT409');
  perform pg_temp.soy('c2');
  perform public.buscar_conductor('P999999');
  perform pg_temp.falla($q$select * from public.busquedas_conductor$q$, '42501');
  perform pg_temp.falla($q$delete from public.busquedas_conductor$q$, '42501');
end $$;
reset role;
do $$
begin
  assert (select cardinality(momentos) from public.busquedas_conductor
          where usuario_id = '00000000-0000-0000-0000-000000000ac1') = 30, 'el fallido no cuenta';
  -- A la hora de la primera cabe una más, no treinta.
  update public.busquedas_conductor set momentos[1] = now() - interval '61 minutes'
  where usuario_id = '00000000-0000-0000-0000-000000000ac1';
end $$;
update public.licencias set estado = 'desactivada' where usuario_id = '00000000-0000-0000-0000-000000000ac2';
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  perform public.buscar_conductor('P999999');
  perform pg_temp.falla($q$select public.buscar_conductor('P999999')$q$, 'PT409');
  perform pg_temp.soy('c2');
  perform pg_temp.falla($q$select public.buscar_conductor('P999999')$q$, '23514');
end $$;
reset role;
update public.licencias set estado = 'activa' where usuario_id = '00000000-0000-0000-0000-000000000ac2';
set local role authenticated;

-- 7. Conductor preferido: 1 min solo para él, en la lista y al ofertar. Repetir no duplica, no alarga y no cambia al elegido.
do $$
declare r record;
begin
  perform pg_temp.soy('c1');
  select * into strict r from public.pedir_viaje('a0000000-0000-0000-0000-0000000000c1', 22.40012, -79.96037, 'Cercalandia',
    p_ficha => pg_temp.ficha('a1'));
  assert r.preferente_hasta = now() + interval '1 minute', format('ventaja: %s', r);
  assert (select count(*) from public.solicitudes) = 1, 'el cliente lee la suya';
  perform pg_temp.falla('select * from public.pedidos_preferidos', '42501');
  perform pg_temp.soy('a2');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'los demás aún no la ven';
  perform pg_temp.falla($q$select * from public.enviar_oferta('a0000000-0000-0000-0000-0000000000f2', 'a0000000-0000-0000-0000-0000000000c1', 90, 'CUP')$q$, 'PT404');
  perform pg_temp.soy('a1');
  assert (select para_ti and ventaja_s = 60 from public.solicitudes_cercanas()), 'el elegido la ve y sabe lo que le queda';
  perform public.enviar_oferta('a0000000-0000-0000-0000-0000000000f1', 'a0000000-0000-0000-0000-0000000000c1', 100, 'CUP');
end $$;
reset role;
-- Pasan 40 s. Reintentar, también con otra ficha, devuelve lo mismo.
update public.pedidos_preferidos set hasta = hasta - interval '40 seconds';
set local role authenticated;
do $$
declare r record;
begin
  perform pg_temp.soy('c1');
  select * into strict r from public.pedir_viaje('a0000000-0000-0000-0000-0000000000c1', 22.40012, -79.96037, 'Cercalandia',
    p_ficha => pg_temp.ficha('a2'));
  assert r.preferente_hasta = now() + interval '20 seconds', format('no debería alargarse: %s', r);
  select * into strict r from public.pedir_viaje('a0000000-0000-0000-0000-0000000000c1', 22.40012, -79.96037, 'Cercalandia');
  assert r.preferente_hasta = now() + interval '20 seconds', 'sin ficha en el reintento, lo mismo';
  assert (select count(*) from public.solicitudes) = 1, 'ni duplicarse';
  perform pg_temp.soy('a2');
  assert (select count(*) from public.solicitudes_cercanas()) = 0, 'sigue siendo solo para el primero';
  perform pg_temp.soy('a1');
  assert (select ventaja_s from public.solicitudes_cercanas()) = 20, 'la cuenta baja';
end $$;
reset role;
update public.pedidos_preferidos set hasta = now();
set local role authenticated;
do $$
begin
  perform pg_temp.soy('a2');
  assert (select para_ti is false and ventaja_s is null from public.solicitudes_cercanas()), 'pasado el minuto la ven todos, sin cuenta';
  perform public.enviar_oferta('a0000000-0000-0000-0000-0000000000f2', 'a0000000-0000-0000-0000-0000000000c1', 90, 'CUP');
  perform pg_temp.soy('a1');
  assert (select para_ti and ventaja_s = 0 from public.solicitudes_cercanas()), 'al elegido se le acabó la ventaja';
  perform pg_temp.soy('c1');
  assert (select count(*) from public.ofertas_recibidas('a0000000-0000-0000-0000-0000000000c1')) = 2, 'y ofertan los dos';
end $$;

-- 8. Si no puede verla ahora mismo, el pedido sale normal, para todos, y se dice (preferente_hasta vacío).
reset role;
create function pg_temp.sin_ventaja(caso text, ficha text, el_tipo public.tipo_transporte default null) returns void language plpgsql as $$
declare hasta timestamptz; n integer;
begin
  delete from public.solicitudes where cliente_id = '00000000-0000-0000-0000-000000000ac2';
  perform pg_temp.soy('c2');
  select preferente_hasta into strict hasta from public.pedir_viaje('a0000000-0000-0000-0000-0000000000c2',
    22.40012, -79.96037, 'Cercalandia', p_tipo => el_tipo, p_ficha => ficha);
  assert hasta is null, format('%s: no debería tener ventaja', caso);
  perform pg_temp.soy('a2');
  select count(*) into n from public.solicitudes_cercanas() where id = 'a0000000-0000-0000-0000-0000000000c2';
  assert n = 1, format('%s: debería salir para los demás', caso);
end $$;
do $$
declare a1 text := pg_temp.ficha('a1');
begin
  perform pg_temp.sin_ventaja('ficha que no existe', 'xxxxxxxxxxxx');
  perform pg_temp.sin_ventaja('otro tipo', pg_temp.ficha('a3'), 'moto');
  perform pg_temp.sin_ventaja('otra ciudad, lejos', pg_temp.ficha('a4'));
  update public.perfiles set disponible = false where id = '00000000-0000-0000-0000-000000000aa1';
  perform pg_temp.sin_ventaja('no disponible', a1);
  update public.perfiles set disponible = true, ubicacion_en = now() - interval '31 minutes' where id = '00000000-0000-0000-0000-000000000aa1';
  perform pg_temp.sin_ventaja('sin posición reciente', a1);
  update public.perfiles set ubicacion_en = now(), ubicacion = 'SRID=4326;POINT(-79.96037 22.50012)' where id = '00000000-0000-0000-0000-000000000aa1';
  perform pg_temp.sin_ventaja('a más de 10 km', a1);
  update public.perfiles set ubicacion = 'SRID=4326;POINT(-79.95037 22.40012)' where id = '00000000-0000-0000-0000-000000000aa1';
  update public.licencias set estado = 'desactivada' where usuario_id = '00000000-0000-0000-0000-000000000aa1';
  perform pg_temp.sin_ventaja('sin licencia', a1);
  update public.licencias set estado = 'activa' where usuario_id = '00000000-0000-0000-0000-000000000aa1';
  delete from public.fichas_publicas where id = a1;
  perform pg_temp.sin_ventaja('ficha apagada', a1);
  delete from public.solicitudes where cliente_id = '00000000-0000-0000-0000-000000000ac2';
end $$;

-- 9. «Mis conductores»: solo de un viaje propio terminado; repetir no duplica; el teléfono, mientras lo permita.
set local role authenticated;
do $$
begin
  perform pg_temp.soy('a1');
  perform public.activar_ficha(true);
  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1')$q$, 'PT409');
  perform public.aceptar_oferta('a0000000-0000-0000-0000-0000000000f1');
  perform pg_temp.falla($q$select public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1')$q$, 'PT409');
  perform public.terminar_viaje('a0000000-0000-0000-0000-0000000000c1');
  perform pg_temp.soy('c2');
  perform pg_temp.falla($q$select public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
end $$;
do $$
declare guardado uuid; r record;
begin
  perform pg_temp.soy('c1');
  guardado := public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1');
  assert public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1') = guardado, 'repetir no debería duplicar';
  select * into strict r from public.mis_conductores();
  assert (r.id, r.nombre, r.telefono, r.tipo, r.marca, r.color, r.ficha, r.disponible)
    = (guardado, 'Yunior Pérez Muñoz', '+53 5 911 0011', 'moto', 'Suzuki', 'Roja', pg_temp.ficha('a1'), true), format('%s', r);
  assert to_jsonb(r)::text !~ '000000000aa1|P911', format('sale la cuenta o la chapa: %s', to_jsonb(r));
  perform pg_temp.falla('select * from public.conductores_guardados', '42501');
  perform pg_temp.soy('c2');
  assert (select count(*) from public.mis_conductores()) = 0, 'cada uno los suyos';
  perform public.quitar_conductor(guardado);
  -- Sin ficha activa sigue guardado, pero no se dice si está disponible.
  perform pg_temp.soy('a1');
  perform public.activar_ficha(false);
  perform pg_temp.soy('c1');
  select * into strict r from public.mis_conductores();
  assert r.ficha is null and r.disponible is null and r.telefono is not null, format('sin ficha: %s', r);
end $$;
reset role;
update public.perfiles set disponible = false, telefono_visible = false where id = '00000000-0000-0000-0000-000000000aa1';
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  assert (select telefono is null and nombre is not null from public.mis_conductores()), 'sin permiso no hay teléfono';
  perform public.quitar_conductor((select id from public.mis_conductores()));
  perform public.quitar_conductor(gen_random_uuid());
  assert (select count(*) from public.mis_conductores()) = 0, 'debería haberlo quitado';
  perform public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1');
  -- El conductor se quita de todos y no pueden volver a guardarlo; al permitirlo no reaparece solo.
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.permitir_guardarme(null)', '23514');
  perform public.permitir_guardarme(false);
  perform pg_temp.falla('update public.perfiles set guardable = true', '42501');
  perform pg_temp.soy('c1');
  assert (select count(*) from public.mis_conductores()) = 0, 'debería haberse quitado';
  perform pg_temp.falla($q$select public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1')$q$, 'PT409');
  perform pg_temp.soy('a1');
  perform public.permitir_guardarme(true);
  perform pg_temp.soy('c1');
  assert (select count(*) from public.mis_conductores()) = 0, 'no debería reaparecer solo';
  perform public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1');
end $$;

-- 10. Al pasar a cliente pierde la ficha y, si vuelve, está apagada. Al borrar la cuenta, desaparece de todo.
do $$
begin
  perform pg_temp.soy('a1');
  perform public.activar_ficha(true);
  perform public.completar_registro('conductor', '+53 5 911 0011', true, 'Suzuki', 'P911001', 'Roja', 'moto', 1);
  assert pg_temp.ficha('a1') is not null, 'corregir los datos no la apaga';
  perform public.completar_registro('cliente');
  assert pg_temp.ficha('a1') is null, 'de cliente no hay ficha';
  perform pg_temp.soy('c1');
  assert (select count(*) from public.mis_conductores()) = 0, 'ya no es conductor';
  perform pg_temp.soy('a1');
  perform public.completar_registro('conductor', '+53 5 911 0011', true, 'Suzuki', 'P911001', 'Roja', 'moto', 1);
  assert pg_temp.ficha('a1') is null, 'al volver está apagada';
  perform public.activar_ficha(true);
end $$;
reset role;
-- Solo aquí: con el viaje creado en esta misma transacción, PostgreSQL no deja borrar su oferta (con uno guardado antes, sí).
update public.solicitudes set oferta_aceptada_id = null where conductor_id = '00000000-0000-0000-0000-000000000aa1';
delete from auth.users where id = '00000000-0000-0000-0000-000000000aa1';
do $$
begin
  assert not exists (select 1 from public.conductores_guardados
                     where cliente_id = '00000000-0000-0000-0000-000000000ac1'), 'guardado de una cuenta borrada';
  assert pg_temp.ficha('a1') is null, 'ficha de una cuenta borrada';
end $$;
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.guardar_conductor('a0000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
end $$;

-- 11. El tope del mapa: 60 con radio, 20 sin él.
reset role;
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-00000000b' || lpad(n::text, 3, '0'))::uuid, 'tope-' || n || '@prueba.test' from generate_series(1, 70) n;
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible)
select id, 'Tope', 'conductor', 'Topelandia', 'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 922 0000', true
from auth.users where id::text like '00000000-0000-0000-0000-00000000b%';
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select id, 'moto', 'Suzuki', 'P922000', 'Roja' from public.perfiles where ciudad = 'Topelandia';
insert into public.licencias (usuario_id, hasta) select id, now() + interval '9 days' from public.perfiles where ciudad = 'Topelandia';
update public.perfiles set disponible = true where ciudad = 'Topelandia';
do $$
begin
  assert (select count(*) from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.96 22.4)'::extensions.geography, 'Topelandia')) = 20, 'sin radio, 20';
  assert (select count(*) from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.96 22.4)'::extensions.geography, 'Topelandia', null, 10000)) = 60, 'con radio, 60';
end $$;

-- 12. Sin sesión no se llama a nada, y las internas tampoco con ella.
set local role anon;
do $$
declare f text;
begin
  foreach f in array array['activar_ficha(true)', 'fichas(null)', $f$buscar_conductor('Yunior')$f$, 'mis_conductores()',
    'guardar_conductor(null)', 'quitar_conductor(null)', 'permitir_guardarme(true)', 'solicitudes_cercanas()',
    $f$transportes_en_mapa('SRID=4326;POINT(-79.96 22.4)'::extensions.geography, 'x')$f$,
    $f$pedir_viaje(gen_random_uuid(), 22, -79, 'x')$f$]
  loop
    perform pg_temp.falla('select public.' || f, '42501');
  end loop;
end $$;
reset role;
set local role authenticated;
do $$
declare f text;
begin
  perform pg_temp.soy('c1');
  foreach f in array array[$f$nombre_normal('x')$f$, $f$telefono_normal('x')$f$, $f$chapa_normal('x')$f$] loop
    perform pg_temp.falla('select public.' || f, '42501');
  end loop;
  perform pg_temp.falla($q$insert into public.fichas_publicas values (auth.uid(), 'abc')$q$, '42501');
end $$;

reset role;
rollback;
\echo '✔ 09_conductores_cerca'
