-- Pruebas de contar llamadas y viajes, y de «primero gana, luego paga» (G3).
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000200' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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
insert into auth.users (id, email)
select pg_temp.id(s), 'prueba-0200-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'a1', 'a2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('c1'), 'Clara', 'cliente', 'Contolandia', null, false),
  (pg_temp.id('c2'), 'Carlos', 'cliente', 'Contolandia', null, false),
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Contolandia', '+53 5 920 0001', true),
  (pg_temp.id('a2'), 'Abel', 'conductor', 'Contolandia', '+53 5 920 0002', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values
  (pg_temp.id('a1'), 'moto', 'Suzuki', 'P920001', 'Roja'), (pg_temp.id('a2'), 'moto', 'MZ', 'P920002', 'Gris');
insert into public.licencias (usuario_id, desde, conductor_desde, hasta)
select id, now() - interval '100 days', now() - interval '100 days', now() - interval '70 days' from public.perfiles where ciudad = 'Contolandia';
insert into public.fichas_publicas (id, conductor_id) values ('contolandia1', pg_temp.id('a1'));
insert into public.conductores_guardados (id, cliente_id, conductor_id)
values ('20000000-0000-0000-0000-0000000000f1', pg_temp.id('c1'), pg_temp.id('a2'));
-- Un viaje de c1 con a1 hace dos días, y uno cancelado, que no cuenta.
insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, recogida_en, cerrada_en, conductor_id, cancelada_por) values
  ('20000000-0000-0000-0000-0000000000c1', pg_temp.id('c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Contolandia', 'completada',
   now() - interval '2 days', now() - interval '2 days', pg_temp.id('a1'), null),
  ('20000000-0000-0000-0000-0000000000c2', pg_temp.id('c2'), 'SRID=4326;POINT(-79.95 22.4)', 'Contolandia', 'cancelada',
   now() - interval '2 days', now() - interval '2 days', pg_temp.id('a1'), 'cliente');

create function pg_temp.toque(n integer, hace integer, de jsonb, medio text default 'llamada') returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('id', '20000000-0000-0000-0000-' || lpad(n::text, 12, '0'), 'medio', medio, 'hace_s', hace) || de);
$$;
create function pg_temp.contados() returns bigint language sql security definer as $$
  select count(*) from public.contactos where conductor_id in (pg_temp.id('a1'), pg_temp.id('a2'));
$$;
create function pg_temp.vence(quien text) returns interval language sql security definer as $$
  select z.vence - now() from public.licencias l cross join public.ajustes a cross join lateral public.plazo_licencia(l, a) z
  where l.usuario_id = pg_temp.id(quien);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. En grupo, de los tres sitios de donde sale un teléfono, y sin duplicar al repetir.
do $$
declare
  grupo jsonb;
  ficha jsonb := '{"ficha": "contolandia1"}';
begin
  perform pg_temp.soy('c1');
  grupo := pg_temp.toque(1, 60, ficha) || pg_temp.toque(2, 86400, '{"viaje": "20000000-0000-0000-0000-0000000000c1"}', 'sms')
    || pg_temp.toque(3, 60, '{"guardado": "20000000-0000-0000-0000-0000000000f1"}');
  perform public.registrar_contactos(grupo);
  assert pg_temp.contados() = 3, pg_temp.contados()::text;
  perform public.registrar_contactos(grupo);
  -- El mismo día otra vez, con otro id: ya cuenta.
  perform public.registrar_contactos(pg_temp.toque(4, 60, ficha));
  assert pg_temp.contados() = 3, 'uno por cliente, conductor y día';
end $$;

-- 2. Lo que no vale se salta sin fallar y lo demás se guarda.
do $$
declare ficha jsonb := '{"ficha": "contolandia1"}';
begin
  perform pg_temp.soy('c2');
  perform public.registrar_contactos(
    '[null, 5, "x", {}, {"id": "no"}]'::jsonb
    || pg_temp.toque(10, 0, '{"ficha": "noexisteeeee"}') || pg_temp.toque(11, 0, '{}')
    || pg_temp.toque(12, 0, '{"viaje": "20000000-0000-0000-0000-0000000000c1"}')
    || pg_temp.toque(13, 0, '{"guardado": "20000000-0000-0000-0000-0000000000f1"}')
    || pg_temp.toque(14, 0, ficha, 'paloma') || pg_temp.toque(15, 8 * 86400, ficha)
    || '[{"id": "20000000-0000-0000-0000-000000000016", "medio": "sms", "hace_s": "ayer", "ficha": "contolandia1"}]'::jsonb);
  assert pg_temp.contados() = 3, 'nada de otros ni de hace más de una semana';
  -- Con el reloj del teléfono adelantado sale negativo: cuenta como ahora.
  perform public.registrar_contactos('[{}]'::jsonb || pg_temp.toque(17, -50, ficha));
  assert pg_temp.contados() = 4;
  perform pg_temp.falla($q$select public.registrar_contactos('{}')$q$, '23514');
  perform pg_temp.falla($q$select public.registrar_contactos(null)$q$, '23514');
  perform pg_temp.falla($q$select public.registrar_contactos((select jsonb_agg('{}'::jsonb) from generate_series(1, 51)))$q$, '23514');
end $$;

-- 3. Un conductor no suma, y nadie lee ni escribe la tabla.
do $$
begin
  perform pg_temp.soy('a2');
  perform public.registrar_contactos(pg_temp.toque(20, 0, '{"ficha": "contolandia1"}'));
  assert pg_temp.contados() = 4, 'solo clientes';
  assert (select count(*) from public.contactos) = 0, 'no se lee';
  perform pg_temp.falla($q$delete from public.contactos where true$q$, '42501');
  perform pg_temp.falla($q$select * from public.uso_conductor(auth.uid(), now(), now())$q$, '42501');
  perform pg_temp.falla($q$select public.prorrogar_sin_minimo()$q$, '42501');
  set local role anon;
  perform pg_temp.falla($q$select public.registrar_contactos('[]')$q$, '42501');
  perform pg_temp.falla($q$select public.mi_uso()$q$, '42501');
  set local role authenticated;
end $$;

reset role;
update public.contactos set en = en - interval '1 second' where en >= now();
set local role authenticated;

-- 4. El conductor ve su cuenta: el viaje, las dos llamadas de c1 (hoy y ayer) como una y la de c2: tres. Sin decir quién.
do $$
declare u jsonb;
begin
  perform pg_temp.soy('a1');
  u := public.mi_uso();
  assert u ->> 'cuenta' = '3' and not u ? 'minimo', u::text;
  assert (select sum((d ->> 'viajes')::int) = 1 and sum((d ->> 'llamadas')::int) = 2 from jsonb_array_elements(u -> 'dias') d), u::text;
  assert u::text !~ 'Clara|Carlos|00000000-', 'sin decir de quién';
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.mi_uso()', '23514');
end $$;

-- 5. Primero gana, luego paga. El cobro empezó hace 31 días: vencieron ayer. En ese mes a1 llega al mínimo y a2 no.
reset role;
update public.ajustes set cobro_desde = now() - interval '31 days', minimo_mes = 2, minimo_nuevo = 1 where unica;
do $$
begin
  assert pg_temp.vence('a1') = '-1 day' and pg_temp.vence('a2') = '-1 day';
  -- Lo de hoy es del mes siguiente: a1 cuenta el viaje y la llamada de ayer.
  update public.contactos set en = en - interval '1 minute' where conductor_id = pg_temp.id('a1');
  perform public.prorrogar_sin_minimo();
  assert pg_temp.vence('a1') = '-1 day', 'llegó al mínimo: le toca pagar: ' || pg_temp.vence('a1');
  assert pg_temp.vence('a2') = '29 days', 'no llegó: otro mes gratis: ' || pg_temp.vence('a2');
  perform public.prorrogar_sin_minimo();
  assert pg_temp.vence('a1') = '-1 day' and pg_temp.vence('a2') = '29 days', 'repetirla no cambia nada';
end $$;
set local role authenticated;
do $$
declare u jsonb;
begin
  perform pg_temp.soy('a1');
  u := public.mi_uso();
  assert u ->> 'minimo' = '2' and u ->> 'cuenta' = '2', u::text;
  assert (select pagar_antes = now() + interval '4 days' from public.verificar_licencia('x')), 'en el margen';
end $$;
reset role;
-- Vence dentro de 3 días y aún no llega al mínimo: no se le pide que pague.
update public.licencias set hasta = now() + interval '3 days' where usuario_id = pg_temp.id('a2');
do $$ begin
  assert pg_temp.vence('a2') = '3 days';
  perform pg_temp.soy('a2');
  assert (select pagar_antes is null from public.verificar_licencia('x')), 'nada que pagar aún';
end $$;
-- Meses parado: sale adelante de una vez. Sin prueba o bloqueado, no se alarga.
update public.licencias set conductor_desde = now() - interval '20 days', hasta = now() - interval '95 days' where usuario_id = pg_temp.id('a2');
update public.contactos set en = now() - interval '300 days' where conductor_id = pg_temp.id('a2');
update public.licencias set sin_prueba = true where usuario_id = pg_temp.id('a2');
do $$ begin
  perform public.prorrogar_sin_minimo();
  assert pg_temp.vence('a2') = '-95 days', 'sin prueba no se alarga';
  update public.licencias set sin_prueba = false, estado = 'desactivada' where usuario_id = pg_temp.id('a2');
  perform public.prorrogar_sin_minimo();
  assert pg_temp.vence('a2') = '-95 days', 'desactivado tampoco';
  update public.licencias set estado = 'activa' where usuario_id = pg_temp.id('a2');
  perform public.prorrogar_sin_minimo();
  assert pg_temp.vence('a2') = '25 days', pg_temp.vence('a2')::text;
  assert (select count(*) from cron.job where jobname in ('prorrogar-sin-minimo', 'olvidar-contactos')) = 2, 'tareas programadas';
end $$;

rollback;
\echo '✔ 20_contar_uso'
