-- Pruebas de las consultas y los cambios de la app de control (S2).
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000230' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0230-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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
-- a1 trabaja · a2 poco · a3 pausado y con otro transporte · c1 y c2 clientes · ad y ae administradores
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0230-' || s || '@prueba.test', case when s in ('ad', 'ae') then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['c1', 'c2', 'a1', 'a2', 'a3', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, creado_en) values
  (pg_temp.id('c1'), 'Clara Ñico', 'cliente', 'Controlandia', '+53 5 923 0011', false, now() - interval '60 days'),
  (pg_temp.id('c2'), 'Carlos', 'cliente', 'Controlandia', null, false, now() - interval '60 days'),
  (pg_temp.id('a1'), 'Ana Núñez', 'conductor', 'Controlandia', '+53 5 923 0001', true, now() - interval '60 days'),
  (pg_temp.id('a2'), 'Abel 100%', 'conductor', 'Controlandia Sur', '+53 5 923 0002', true, now() - interval '60 days'),
  (pg_temp.id('a3'), 'Aldo', 'conductor', 'Controlandia', '+53 5 923 0003', true, now() - interval '60 days'),
  (pg_temp.id('ad'), 'Admin', 'cliente', 'Controlandia', null, false, now() - interval '60 days'),
  (pg_temp.id('ae'), 'Otra admin', 'cliente', 'Controlandia', null, false, now() - interval '60 days');
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values
  (pg_temp.id('a1'), 'moto', 'Suzuki', 'P923-001', 'Roja'), (pg_temp.id('a2'), 'moto', 'MZ', 'P923002', 'Gris'),
  (pg_temp.id('a3'), 'auto', 'Lada', 'P923003', 'Azul');
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app, ultimo_acceso)
select pg_temp.id(s), 'control-telefono-' || s, 'Redmi', v, now() - make_interval(days => d)
from (values ('a1', '0.4.0', 0), ('a2', '0.3.0', 10), ('a3', '0.4.0', 40), ('c1', '0.4.0', 1), ('ad', null, 0)) x(s, v, d);
insert into public.licencias (usuario_id, dispositivo_id, desde, conductor_desde, hasta)
select p.id, d.id, now() - interval '60 days', case when p.rol = 'conductor' then now() - interval '60 days' end, now() - interval '30 days'
from public.perfiles p left join public.dispositivos d on d.usuario_id = p.id where p.ciudad like 'Controlandia%' and p.nombre <> 'Carlos';
insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, creada_en, recogida_en, cerrada_en, conductor_id)
select gen_random_uuid(), pg_temp.id('c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Controlandia', 'completada',
       now() - make_interval(days => d), now() - make_interval(days => d), now() - make_interval(days => d), pg_temp.id('a1')
from unnest(array[1, 2, 40]) d;
insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia)
select gen_random_uuid(), pg_temp.id('c1'), pg_temp.id(s), 'llamada', now() - make_interval(days => d),
       ((now() - make_interval(days => d)) at time zone 'America/Havana')::date
from (values ('a1', 5), ('a1', 6), ('a2', 5)) x(s, d);
insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, creada_en)
select gen_random_uuid(), s.id, pg_temp.id('a1'), 100, 'CUP', 500, s.creada_en from public.solicitudes s where s.cliente_id = pg_temp.id('c1');

-- Quiénes salen, por sus dos últimas letras y en su orden. Solo los de aquí.
create function pg_temp.salen(filtros jsonb, orden text default 'nombre') returns text language sql as $$
  select coalesce(string_agg(right(f ->> 'id', 2), ',' order by n), '')
  from jsonb_array_elements(public.control_conductores('{"ciudad": "controlandia"}' || filtros, orden) -> 'filas') with ordinality x(f, n);
$$;
create function pg_temp.version(quien text) returns text language sql security definer as $$
  select to_jsonb(actualizado_en) #>> '{}' from public.licencias where usuario_id = pg_temp.id(quien);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Nadie más que un administrador, y las piezas de dentro ni él.
do $$
declare orden text; quien text;
begin
  foreach orden in array array['public.control_resumen()', 'public.control_conductores()', 'public.control_ficha(auth.uid())',
    'public.control_activar(auth.uid(), now())', 'public.control_pausar(auth.uid(), now(), ''Porque sí'')',
    'public.control_alargar(auth.uid(), now(), 365)', 'public.control_telefono(auth.uid(), now())'] loop
    foreach quien in array array['a1', 'c1'] loop
      perform pg_temp.soy(quien);
      perform pg_temp.falla('select ' || orden, '42501');
    end loop;
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  perform pg_temp.soy('ad');
  foreach orden in array array['public.ultimo_uso(auth.uid())', 'public.uso_de(auth.uid(), ''cliente'', now(), now())',
    'public.impedimento_de_baja(auth.uid(), ''sin7'')', 'public.licencia_para_control(auth.uid())',
    'public.licencia_a_cambiar(auth.uid(), now())', 'public.solo_admin()', 'count(*) from public.licencias_cambios'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
end $$;

-- 2. Pausar, activar y soltar, con la fecha que decía la ficha. Queda quién.
do $$
declare l jsonb; f jsonb; otro uuid;
begin
  perform pg_temp.soy('ad');
  l := public.control_pausar(pg_temp.id('a3'), pg_temp.version('a3')::timestamptz, ' Quejas ');
  assert l ->> 'estado' = 'pausa' and l ->> 'causa' = 'bloqueado' and l ->> 'motivo' = 'Quejas', l::text;
  assert l ->> 'cambiada_en' = pg_temp.version('a3'), 'sirve para el cambio siguiente';
  perform pg_temp.falla(format('select public.control_activar(%L, now() - interval ''1 day'')', pg_temp.id('a3')), 'PT409');
  perform pg_temp.falla(format('select public.control_activar(%L, null)', pg_temp.id('a3')), 'PT409');
  perform pg_temp.falla(format('select public.control_activar(%L, now())', pg_temp.id('c2')), 'PT404');
  perform pg_temp.falla(format('select public.control_pausar(%L, %L, ''no'')', pg_temp.id('a1'), pg_temp.version('a1')), '22023');
  perform pg_temp.falla(format('select public.control_pausar(%L, %L, ''Sin querer'')', pg_temp.id('ad'), pg_temp.version('ad')), '22023');
  perform pg_temp.falla($q$update public.licencias set estado = 'desactivada' where usuario_id = auth.uid()$q$, '22023');
  perform public.control_pausar(pg_temp.id('ae'), pg_temp.version('ae')::timestamptz, 'A otra sí se puede');

  l := public.control_telefono(pg_temp.id('a3'), pg_temp.version('a3')::timestamptz);
  assert not l ? 'telefono', l::text;
  select id into otro from public.dispositivos where usuario_id = pg_temp.id('a3');
  perform pg_temp.falla(format('select public.control_telefono(%L, %L, %L)', pg_temp.id('a1'), pg_temp.version('a1'), otro), 'PT404');
  l := public.control_telefono(pg_temp.id('a3'), pg_temp.version('a3')::timestamptz, otro);
  assert (l ->> 'telefono')::uuid = otro, l::text;

  f := public.control_ficha(pg_temp.id('a3'));
  assert jsonb_array_length(f -> 'cambios') = 3 and f #>> '{cambios,0,por}' = 'prueba-0230-ad@prueba.test', f::text;
  assert f #> '{cambios,2,cambios}' = '{"estado": ["activa", "desactivada"], "causa": [null, "bloqueado"], "motivo": [null, "Quejas"]}', f::text;
  assert f #> '{cambios,1,cambios}' = '{"telefono": ["Redmi", null]}', f::text;
  l := public.control_activar(pg_temp.id('a3'), pg_temp.version('a3')::timestamptz);
  assert l ->> 'estado' = 'prueba' and not l ?| array['causa', 'motivo', 'vence'], l::text;
  perform public.control_pausar(pg_temp.id('a3'), pg_temp.version('a3')::timestamptz, 'Quejas');
end $$;

-- 3. La lista: cada filtro, juntos, el orden y las páginas.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  assert pg_temp.salen('{}') = 'a2,a3,a1', pg_temp.salen('{}');
  assert pg_temp.salen('{"rol": "cliente"}') = 'ad,c2,c1,ae' and pg_temp.salen('{"rol": "todos"}') = 'a2,ad,a3,a1,c2,c1,ae';
  assert pg_temp.salen('{"texto": "nunez"}') = 'a1' and pg_temp.salen('{"texto": "5923 0002"}') = 'a2'
    and pg_temp.salen('{"texto": "p-923 001"}') = 'a1' and pg_temp.salen('{"texto": "0%"}') = 'a2' and pg_temp.salen('{"texto": "%"}') = 'a2';
  assert pg_temp.salen('{"ciudad": "Controlandia S"}') = 'a2' and pg_temp.salen('{"tipo": "auto"}') = 'a3'
    and pg_temp.salen('{"version": "0.3.0"}') = 'a2' and pg_temp.salen('{"version": "", "rol": "cliente"}') = 'ad,c2,ae';
  assert pg_temp.salen('{"estado": "pausa"}') = 'a3' and pg_temp.salen('{"estado": "prueba"}') = 'a2,a1'
    and pg_temp.salen('{"causa": "bloqueado"}') = 'a3' and pg_temp.salen('{"estado": "sin_licencia", "rol": "cliente"}') = 'c2';
  assert pg_temp.salen('{"min_viajes": 2}') = 'a1' and pg_temp.salen('{"min_viajes": 3}') = '' and pg_temp.salen('{"min_viajes": 3, "dias": 60}') = 'a1'
    and pg_temp.salen('{"min_llamadas": 1}') = 'a2,a1' and pg_temp.salen('{"min_llamadas": 2}') = '', 'las dos de c1 son una';
  assert pg_temp.salen('{"uso": "hoy"}') = 'a1' and pg_temp.salen('{"uso": "usan30"}') = 'a2,a1' and pg_temp.salen('{"uso": "sin30"}') = 'a3'
    and pg_temp.salen('{"uso": "nunca", "rol": "cliente"}') = 'c2,ae' and pg_temp.salen('{"uso": "sin7"}', 'ultimo_uso_asc') = 'a2,a3', 'el pausado, al final';
  assert pg_temp.salen('{"estado": "prueba", "tipo": "moto", "texto": null, "min_llamadas": 1, "uso": "sin7"}') = 'a2', 'juntos';
  assert pg_temp.salen('{}', 'uso') = 'a1,a2,a3' and pg_temp.salen('{}', 'uso_asc') = 'a3,a2,a1'
    and pg_temp.salen('{}', 'ultimo_uso') = 'a1,a2,a3' and pg_temp.salen('{}', 'ultimo_uso_asc') = 'a3,a2,a1';
  perform pg_temp.falla($q$select public.control_conductores('{"chapa": "x"}')$q$, '22023');
  perform pg_temp.falla($q$select public.control_conductores('{"estado": "x"}')$q$, '22023');
  perform pg_temp.falla($q$select public.control_conductores('{"min_viajes": -1}')$q$, '22023');
  perform pg_temp.falla($q$select public.control_conductores('{}', 'x')$q$, '22023');
  perform pg_temp.falla($q$select public.control_conductores('[]')$q$, '22023');
  r := public.control_conductores('{"texto": "nunez", "ciudad": "controlandia"}') #> '{filas,0}';
  assert r - array['id', 'ultimo_uso'] = '{"nombre": "Ana Núñez", "telefono": "+53 5 923 0001", "chapa": "P923-001", "tipo": "moto",
    "ciudad": "Controlandia", "estado": "prueba", "version": "0.4.0", "viajes": 2, "llamadas": 1}', r::text;
  assert public.control_conductores('{"uso": "nunca", "rol": "cliente", "texto": "carlos", "ciudad": "controlandia"}') #>> '{filas,0,impedimento}' = 'sin_licencia';
end $$;
reset role;
insert into auth.users (id) select ('00000000-0000-0000-0001-0000002300' || lpad(n::text, 2, '0'))::uuid from generate_series(1, 45) n;
insert into public.perfiles (id, nombre, rol, ciudad)
select ('00000000-0000-0000-0001-0000002300' || lpad(n::text, 2, '0'))::uuid, 'Página ' || lpad(n::text, 2, '0'), 'conductor', 'Paginalandia'
from generate_series(1, 45) n;
set local role authenticated;
do $$
declare r jsonb; vistos text[] := '{}'; p integer;
begin
  perform pg_temp.soy('ad');
  for p in 0..2 loop
    r := public.control_conductores('{"ciudad": "paginalandia"}', 'nombre', p);
    assert (r ->> 'mas')::boolean = (p < 2), r::text;
    vistos := vistos || array(select f ->> 'id' from jsonb_array_elements(r -> 'filas') f);
  end loop;
  assert cardinality(vistos) = 45 and (select count(distinct v) from unnest(vistos) v) = 45, cardinality(vistos)::text;
  assert public.control_conductores('{"ciudad": "paginalandia"}', 'nombre', 3) = '{"mas": false, "filas": []}';
end $$;

-- 4. La ficha, del conductor y del cliente, y el resumen.
do $$
declare f jsonb;
begin
  perform pg_temp.soy('ad');
  f := public.control_ficha(pg_temp.id('a1'));
  assert f #>> '{licencia,estado}' = 'prueba' and f #>> '{telefonos,0,version}' = '0.4.0' and f #>> '{vehiculo,chapa}' = 'P923-001', f::text;
  assert (select sum((m ->> 'viajes')::int) = 3 and sum((m ->> 'ofertas')::int) = 3 and sum((m ->> 'llamadas')::int) = 2
          from jsonb_array_elements(f -> 'meses') m), f::text;
  assert (select sum((m ->> 'viajes')::int) = 3 from jsonb_array_elements(f -> 'semanas') m), f::text;
  f := public.control_ficha(pg_temp.id('c1'));
  assert f ->> 'rol' = 'cliente' and f #>> '{licencia,estado}' = 'gratis' and not f ? 'vehiculo'
    and (select sum((m ->> 'pedidos')::int) = 3 and sum((m ->> 'viajes')::int) = 3 from jsonb_array_elements(f -> 'meses') m), f::text;
  assert not public.control_ficha(pg_temp.id('c2')) ? 'licencia';
  perform pg_temp.falla('select public.control_ficha(gen_random_uuid())', 'PT404');
  f := public.control_resumen();
  assert (f ->> 'gratis')::boolean and (f #>> '{pausa,conductor,bloqueado}')::int >= 1 and (f #>> '{activos,conductor,semana}')::int >= 1
    and (f #>> '{activos,conductor,total}')::int >= 48 and f #> '{mes,viajes}' is not null and jsonb_array_length(f -> 'versiones') >= 2, f::text;
end $$;

-- 5. Alargar: desde el plazo de verdad, o desde hoy si ya pasó.
do $$
declare l jsonb;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_alargar(%L, %L, 10)', pg_temp.id('a1'), pg_temp.version('a1')), 'PT412');
  perform public.control_cambiar_ajustes('{"cobro_desde": "ahora"}');
  l := public.control_alargar(pg_temp.id('a1'), pg_temp.version('a1')::timestamptz, 10);
  assert (l ->> 'vence')::timestamptz = date_trunc('second', now() + interval '40 days'), l::text;
  assert (l ->> 'para')::timestamptz = date_trunc('second', now() + interval '45 days'), l::text;
  perform pg_temp.falla(format('select public.control_alargar(%L, %L, 0)', pg_temp.id('a1'), pg_temp.version('a1')), '22023');
  perform pg_temp.falla(format('select public.control_alargar(%L, %L, 10)', pg_temp.id('c1'), pg_temp.version('c1')), '22023');
end $$;
reset role;
update public.ajustes set cobro_desde = now() - interval '50 days' where unica;
update public.licencias set hasta = now() - interval '30 days' where usuario_id = pg_temp.id('a2');
set local role authenticated;
do $$
declare l jsonb;
begin
  perform pg_temp.soy('ad');
  assert pg_temp.salen('{"causa": "sin_pagar"}') = 'a2', pg_temp.salen('{"causa": "sin_pagar"}');
  assert not (public.control_resumen() ->> 'gratis')::boolean;
  l := public.control_alargar(pg_temp.id('a2'), pg_temp.version('a2')::timestamptz, 7);
  assert l ->> 'estado' = 'prueba' and (l ->> 'vence')::timestamptz = date_trunc('second', now() + interval '7 days'), l::text;
end $$;
reset role;

-- 6. Lo que cambia el servidor también queda, y borrar una cuenta con historial y teléfonos no falla.
do $$
declare f jsonb;
begin
  perform set_config('request.jwt.claims', '', true);
  update public.licencias set hasta = now() - interval '5 days' where usuario_id = pg_temp.id('a2');
  perform pg_temp.soy('ad');
  f := public.control_ficha(pg_temp.id('a2'));
  assert f #>> '{cambios,0,por}' = 'servidor', f::text;
  -- El cliente que cambia de teléfono no llena el historial.
  perform pg_temp.soy('c1');
  perform public.abrir_app('control-telefono-otro');
  assert (select count(*) from public.licencias_cambios where usuario_id = pg_temp.id('c1')) = 0;
  delete from auth.users where id in (pg_temp.id('a3'), pg_temp.id('c1'));
  assert not exists (select 1 from public.licencias_cambios where usuario_id = pg_temp.id('a3'));
end $$;

rollback;
\echo '✔ 23_control'
