-- Deshacer un pago deja el plazo como si no se hubiera confirmado. «con» lo hace todo; «sin», lo mismo menos los pagos que luego se
-- deshacen: al final tienen que estar igual. Para más vueltas: psql -v vueltas=300 (y -v semilla=0.5 para otras; en la nube, no más de 60: ocupa los ajustes mientras dura).
\set ON_ERROR_STOP on
\if :{?vueltas} \else \set vueltas 25 \endif
\if :{?semilla} \else \set semilla 0.9 \endif
begin;
\ir _turno.sql
select set_config('prueba.vueltas', :'vueltas', true), setseed(:semilla) \g /dev/null

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000310' || case quien when 'con' then 'a1' when 'sin' then 'a2' else quien end)::uuid;
$$;
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0310-' || s || '@prueba.test' from unnest(array['con', 'sin', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Deshace ' || s, case when s = 'ad' then 'cliente' else 'conductor' end::public.rol_usuario, 'Deshacelandia',
       '+53 5 931 000' || n, true from unnest(array['con', 'sin', 'ad']) with ordinality x(s, n);
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(s), now(), now() + interval '30 days' from unnest(array['con', 'sin']) s;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('31000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';
select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id('ad'), 'role', 'authenticated', 'email', 'prueba-0310-ad@prueba.test',
  'app_metadata', '{"rol": "admin"}'::jsonb)::text, true) \g /dev/null

-- Los dos en pausa desde hace 10 días. nuevo: entró con el cobro en marcha. repetido: además, sin prueba.
create function pg_temp.limpio(nuevo boolean default false, repetido boolean default false) returns void language plpgsql as $$
begin
  delete from public.pagos where usuario_id in (pg_temp.id('con'), pg_temp.id('sin'));
  delete from public.pagos_esperados where usuario_id in (pg_temp.id('con'), pg_temp.id('sin'));
  update public.ajustes set cobro_desde = now() - case when nuevo then interval '80 days' else interval '40 days' end, minimo_nuevo = 0, minimo_mes = 0,
    dias_margen = 5, dias_prueba = 30, dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = false, version_minima = null;
  update public.licencias set desde = now() - interval '200 days', conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days',
    tipo = 'prueba', sin_prueba = repetido, guardado = '0', guardado_en = null, tarifa_id = null, mes_decidido = null
  where usuario_id in (pg_temp.id('con'), pg_temp.id('sin'));
end $$;
-- «Hoy» no se mueve: se atrasa todo lo demás.
create function pg_temp.pasan(dias integer) returns void language plpgsql as $$
declare d interval := make_interval(days => dias);
begin
  perform set_config('cobro.plazo', 'si', true);
  update public.ajustes set cobro_desde = cobro_desde - d;
  update public.licencias set desde = desde - d, conductor_desde = conductor_desde - d, hasta = hasta - d, guardado_en = guardado_en - d
  where usuario_id in (pg_temp.id('con'), pg_temp.id('sin'));
  update public.pagos set resuelto_en = resuelto_en - d, recibido_en = recibido_en - d, hasta_antes = hasta_antes - d, hasta_despues = hasta_despues - d
  where usuario_id in (pg_temp.id('con'), pg_temp.id('sin'));
  update privado.plazos set en = en - d, hasta_antes = hasta_antes - d, hasta_despues = hasta_despues - d, gratis = gratis - d,
    gratis_nuevo = gratis_nuevo - d, desde = desde - d
  where usuario_id in (pg_temp.id('con'), pg_temp.id('sin'));
  perform set_config('cobro.plazo', '', true);
end $$;
create function pg_temp.paga(quien text, dias integer default 30) returns uuid language sql as $$
  select (public.control_registrar_pago(gen_random_uuid(), pg_temp.id(quien), 'manual', 500, 'Captura', dias, null, true) ->> 'id')::uuid;
$$;
create function pg_temp.alarga(quien text, dias integer) returns void language sql as $$
  select public.control_alargar(l.usuario_id, l.actualizado_en, dias) from public.licencias l where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.deshace(p uuid) returns void language sql as $$
  select public.control_deshacer_pago(p, (select cambiada_en from public.pagos where id = p), 'No era');
$$;
create function pg_temp.cobro(desde text) returns void language sql as $$
  select public.control_cambiar_ajustes(jsonb_build_object('cobro_desde', desde));
$$;
create function pg_temp.queda(quien text) returns numeric language sql as $$
  select round(extract(epoch from z.vence - now()) / 86400, 3) from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;

-- 1. El primero ya se había gastado al quitar la fecha de cobro, y el segundo no: deshacer el primero no toca los días del segundo.
do $$
declare p1 uuid; p2 uuid;
begin
  perform pg_temp.limpio();
  p1 := pg_temp.paga('con');
  perform pg_temp.pasan(40);
  p2 := pg_temp.paga('con');
  perform pg_temp.cobro(null);
  perform pg_temp.pasan(20);
  perform pg_temp.cobro('ahora');
  assert pg_temp.queda('con') = 60, pg_temp.queda('con')::text;
  perform pg_temp.deshace(p1);
  assert pg_temp.queda('con') = 60, pg_temp.queda('con')::text;
  perform pg_temp.deshace(p2);
  assert pg_temp.queda('con') = 30, pg_temp.queda('con')::text;
  assert not exists (select 1 from privado.plazos where usuario_id = pg_temp.id('con') and hecho = 'pago');
end $$;

-- 2. Gastado en parte: 20 de 30 días. Con otro pago tras volver a empezar, deshacer el primero quita los 10 que le quedaban.
do $$
declare p1 uuid;
begin
  perform pg_temp.limpio();
  p1 := pg_temp.paga('con');
  perform pg_temp.pasan(20);
  perform pg_temp.cobro(null);
  perform pg_temp.pasan(15);
  perform pg_temp.cobro('ahora');
  perform pg_temp.pasan(1);
  perform pg_temp.paga('con');
  assert pg_temp.queda('con') = 69, pg_temp.queda('con')::text;
  perform pg_temp.deshace(p1);
  assert pg_temp.queda('con') = 59, pg_temp.queda('con')::text;
end $$;

-- 3. Gastado y, ya en pausa, el administrador le alargó: esos días no eran del pago.
do $$
declare p1 uuid;
begin
  perform pg_temp.limpio();
  p1 := pg_temp.paga('con');
  perform pg_temp.pasan(50);
  perform pg_temp.alarga('con', 10);
  perform pg_temp.deshace(p1);
  assert pg_temp.queda('con') = 10, pg_temp.queda('con')::text;
end $$;

-- 4. Al azar: pagar, dejar pasar días, alargar, cambiar la prueba y el margen, y quitar, aplazar y volver a poner la fecha. Se deshacen uno o dos pagos, y después sigue todo.
do $$
declare
  vueltas constant integer := current_setting('prueba.vueltas')::integer;
  que text; n integer; malos uuid[]; p uuid; pasos text; con public.licencias; sin public.licencias; deshechos integer := 0; guardados integer := 0;
begin
  for v in 1..vueltas loop
    perform pg_temp.limpio(random() < 0.5, random() < 0.2);
    malos := '{}';
    pasos := '';
    for paso in 1..14 loop
      que := (array['pagan', 'pagan', 'paga', 'paga', 'pasan', 'pasan', 'pasan', 'pasan', 'alarga', 'quita', 'aplaza', 'empieza', 'empieza', 'prueba', 'margen'])[1 + floor(random() * 15)::int];
      n := 1 + floor(random() * 45)::int;
      if que = 'pasan' then
        perform pg_temp.pasan(n);
      elsif que = 'quita' then
        perform pg_temp.cobro(null);
      elsif que = 'aplaza' then
        perform pg_temp.cobro((now() + make_interval(days => n))::text);
      elsif que = 'empieza' then
        perform pg_temp.cobro('ahora');
      elsif que = 'prueba' then
        perform public.control_cambiar_ajustes(jsonb_build_object('dias_prueba', n));
      elsif que = 'margen' then
        perform public.control_cambiar_ajustes(jsonb_build_object('dias_margen', 1 + n % 9));
      elsif (select cobro_desde is null from public.ajustes) then
        continue;
      elsif que = 'alarga' then
        perform pg_temp.alarga('con', n);
        perform pg_temp.alarga('sin', n);
      elsif que = 'pagan' then
        perform pg_temp.paga('con', n);
        perform pg_temp.paga('sin', n);
      elsif cardinality(malos) < 2 and paso < 11 then
        malos := malos || pg_temp.paga('con', n);
      else
        continue;
      end if;
      pasos := pasos || format(' %s %s', que, n);
      -- A veces se deshacen a mitad y después sigue todo.
      if cardinality(malos) > 0 and (random() < 0.1 or paso = 14) then
        exit when paso = 14;
        foreach p in array malos loop perform pg_temp.deshace(p); end loop;
        deshechos := deshechos + cardinality(malos);
        malos := '{}';
        pasos := pasos || ' DESHACE';
      end if;
    end loop;
    -- En cualquier orden.
    for p in select x from unnest(malos) x order by random() loop perform pg_temp.deshace(p); deshechos := deshechos + 1; end loop;
    select * into con from public.licencias where usuario_id = pg_temp.id('con');
    select * into sin from public.licencias where usuario_id = pg_temp.id('sin');
    guardados := guardados + (con.guardado > '0')::int;
    assert pg_temp.queda('con') = pg_temp.queda('sin') and con.guardado = sin.guardado and con.tipo = sin.tipo,
      format('vuelta %s: quedan %s y %s, guardado %s y %s, %s y %s tras%s', v, pg_temp.queda('con'), pg_temp.queda('sin'), con.guardado, sin.guardado, con.tipo, sin.tipo, pasos);
  end loop;
  assert deshechos > vueltas / 3, 'casi no se deshizo nada: ' || deshechos;
  raise notice '% vueltas, % pagos deshechos, % con días guardados', vueltas, deshechos, guardados;
end $$;

-- 5. Nadie lee por dónde pasó el plazo de otros, y quien no ha pagado no ocupa nada.
do $$
begin
  perform pg_temp.limpio();
  delete from privado.plazos where usuario_id = pg_temp.id('con');
  perform pg_temp.alarga('con', 10);
  assert not exists (select 1 from privado.plazos where usuario_id = pg_temp.id('con'));
  assert not has_table_privilege('authenticated', 'privado.plazos', 'select') and not has_table_privilege('anon', 'privado.plazos', 'select')
    and not has_function_privilege('authenticated', 'public.quitar_dias(public.pagos)', 'execute')
    and not has_function_privilege('authenticated', 'public.guardar_pagado(public.ajustes)', 'execute')
    and not has_function_privilege('authenticated', 'public.fin_prueba(public.licencias, public.ajustes)', 'execute');
end $$;

rollback;
\echo '✔ 31_deshacer_pagos'
