-- Pruebas de los premios por invitar (8D2): los días, el descuento y quitarlos. Datos inventados. simultaneas.sh la pasa también, con lo de a la
-- vez y comparando con las funciones de antes. Otras vueltas al azar: psql -v semilla=0.5
\set ON_ERROR_STOP on
\if :{?vueltas} \else \set vueltas 25 \endif
\if :{?semilla} \else \set semilla 0.3 \endif
begin;
\ir _turno.sql
select set_config('prueba.vueltas', :'vueltas', true), setseed(:semilla) \g /dev/null

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000500' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0500-' || quien || '@prueba.test')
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

-- a1 al día · a2 en pausa · a3 en el margen · a4 bloqueado · a5 con el número repetido · a6 sin invitados · b1 invitado · e1 y e2, al azar
-- c1 cliente · ad administrador
create temp table gente (quien text primary key, conductor boolean) on commit drop;
insert into gente select s, s !~ '^(c1|ad)$' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'b1', 'e1', 'e2', 'c1', 'ad']) s;
insert into auth.users (id, email) select pg_temp.id(quien), 'prueba-0500-' || quien || '@prueba.test' from gente;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(quien), 'Premio' || quien || ' Inventado', case when conductor then 'conductor' else 'cliente' end::public.rol_usuario, 'Premiolandia',
       '+53 5 950 00' || lpad(n::text, 2, '0'), conductor from (select *, row_number() over (order by quien) as n from gente) g;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(quien), now(), now() + interval '30 days' from gente;
insert into public.dispositivos (usuario_id, instalacion_id, version_app) select pg_temp.id(quien), 'premios-telefono-' || quien, '0.3.0' from gente;
update privado.telefonos_desde set desde = now() - interval '50 days' where usuario_id in (select pg_temp.id(quien) from gente);
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('50000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true),
  ('50000000-0000-0000-0000-000000000002', 'Otra', 333.33, 30, false);
\ir _tarjeta.sql
select privado.codigo_de(pg_temp.id(quien)) from gente \g /dev/null

create function pg_temp.ajusta(cambios jsonb, si boolean default true) returns void language sql as $$
  update public.funciones set encendida = si, valores = cambios, desde_version = '0.3.0' where clave = 'referidos';
$$;
create function pg_temp.empezar() returns void language plpgsql as $$
begin
  perform set_config('cobro.plazo', 'si', true);
  delete from privado.esperas_pago p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from public.revisiones r using gente g where r.usuario_id = pg_temp.id(g.quien);
  delete from public.pagos p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from public.pagos_esperados p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from privado.plazos p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from public.referidos r using gente g where r.invita_id = pg_temp.id(g.quien);
  delete from privado.premios p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from privado.novedades p using gente g where p.usuario_id = pg_temp.id(g.quien);
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = false, version_minima = null, comprobar_numero_sms = false where unica;
  update public.licencias l set desde = now() - interval '200 days', conductor_desde = case when g.conductor then now() - interval '50 days' end,
    hasta = now() + case g.quien when 'a1' then interval '10 days' when 'a2' then interval '-10 days' when 'a3' then interval '-2 days'
                                 when 'a5' then interval '-1 day' else interval '20 days' end,
    tipo = 'prueba', sin_prueba = g.quien = 'a5', guardado = '0', guardado_en = null, mes_decidido = null, tarifa_id = null,
    estado = case when g.quien = 'a4' then 'desactivada' else 'activa' end::public.estado_licencia,
    causa = case when g.quien = 'a4' then 'bloqueado' end, motivo_desactivacion = case when g.quien = 'a4' then 'Prueba' end
  from gente g where l.usuario_id = pg_temp.id(g.quien);
  delete from public.licencias_cambios c using gente g where c.usuario_id = pg_temp.id(g.quien);
  insert into public.revisiones (usuario_id, tipo, resumen) values (pg_temp.id('a5'), 'telefono_repetido', 'inventado');
  perform set_config('cobro.plazo', '', true);
  perform pg_temp.ajusta('{}');
  perform pg_temp.soy('ad');
end $$;
create function pg_temp.queda(quien text) returns numeric language sql as $$
  select trim_scale(round(extract(epoch from z.vence - now()) / 86400, 3)) from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z
  where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.quedan() returns text language sql as $$
  select string_agg(quien || '=' || pg_temp.queda(quien), ' ' order by quien) from gente where quien ~ '^a[1-5]$';
$$;
-- N invitados más que empiezan a contar, por el único camino que hay. Sin cuenta: no dejan novedad.
create function pg_temp.trae(quien text, n integer, invitado text default null) returns void language plpgsql as $$
declare r uuid;
begin
  for i in 1..n loop
    insert into public.referidos (invita_id, invitado_id, clase, viajes_meta, puesto_en, hasta)
    values (pg_temp.id(quien), pg_temp.id(invitado), 'conductor', 5, now() - interval '1 day', now() + interval '59 days') returning id into r;
    perform privado.dar_por_contado(r);
  end loop;
end $$;
-- Los premios de alguien: «días estado», el primero antes.
create function pg_temp.premios(quien text) returns text language sql as $$
  select string_agg(x ->> 'dias' || ' ' || (x ->> 'estado'), ', ' order by n desc) from jsonb_array_elements(privado.premios_de(pg_temp.id(quien))) with ordinality y(x, n);
$$;
create function pg_temp.premio(quien text, el_numero integer default 1) returns uuid language sql as $$
  select id from privado.premios where usuario_id = pg_temp.id(quien) and numero = el_numero;
$$;
create function pg_temp.novedades(quien text) returns text language sql as $$
  select string_agg(n.texto, ' | ' order by n.id) from privado.novedades n where n.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.cobro(desde text) returns void language sql as $$ select public.control_cambiar_ajustes(jsonb_build_object('cobro_desde', desde)) $$;
create function pg_temp.paga(quien text, dias integer default 30) returns uuid language sql as $$
  select (public.control_registrar_pago(gen_random_uuid(), pg_temp.id(quien), 'manual', 500, 'Captura', dias, null, true) ->> 'id')::uuid;
$$;
create function pg_temp.deshace(p uuid) returns void language sql as $$
  select public.control_deshacer_pago(p, (select cambiada_en from public.pagos where id = p), 'No era');
$$;
-- Como la app: mira y, con lo que vio, quita.
create function pg_temp.quita(p uuid) returns jsonb language sql as $$
  select public.control_deshacer_premio(p, public.control_vista_previa_deshacer_premio(p) ->> 'huella', 'Prueba');
$$;
create function pg_temp.mira(quien text, pagar boolean default false) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  r := public.mi_pago(pagar);
  perform pg_temp.soy('ad');
  return r;
end $$;

-- 1. Sin invitados, todo contesta lo de antes, encendida o no. Las de antes solo están en simultaneas.sh.
do $$
declare quien text; como boolean; uno text; otro text; hay boolean := to_regprocedure('public.mi_pago_de_antes(boolean, uuid)') is not null;
begin
  foreach como in array array[false, true] loop
    perform pg_temp.empezar();
    perform pg_temp.ajusta('{}', como);
    assert privado.repartir_premios() = 0;
    foreach quien in array array['a1', 'a2', 'a3', 'a4', 'a6'] loop
      perform pg_temp.soy(quien);
      uno := public.mi_pago(quien = 'a1')::text;
      assert uno !~ 'descuento' and uno ~ '"importe": 500', uno;
      if hay then
        execute 'select public.mi_pago_de_antes($1)::text' into otro using quien = 'a1';
        assert uno = otro, uno || otro;
        execute 'select (to_jsonb(n) - ''descuento'' - ''importe_entero'')::text, (to_jsonb(a) - ''descuento'' - ''importe_entero'')::text
          from public.esperar_pago($1) n, public.esperar_pago_de_antes($1) a' into uno, otro using pg_temp.id(quien);
        assert uno = otro, uno || otro;
        execute 'select x::text, y::text from public.tarifa_de($1) x, public.tarifa_de_de_antes($1) y' into uno, otro using pg_temp.id(quien);
        assert uno = otro, uno || otro;
      end if;
    end loop;
    assert not exists (select 1 from public.pagos_esperados e where e.usuario_id in (select pg_temp.id(g.quien) from gente g) and num_nonnulls(e.descuento, e.importe_entero) > 0);
    perform pg_temp.soy('ad');
    assert not public.control_ficha(pg_temp.id('a1')) ?| array['premios', 'descuento'];
  end loop;
end $$;

-- 2. Al llegar a la meta gana, una vez. Se suma en la pasada siguiente, desde que vence, y repetir la pasada no lo suma otra vez.
do $$
declare r jsonb;
begin
  perform pg_temp.empezar();
  perform pg_temp.trae('a1', 8), pg_temp.trae('a1', 1, 'b1');
  assert pg_temp.premios('a1') is null and pg_temp.novedades('a1') = 'Premiob1 ya cuenta. Te falta 1.', pg_temp.novedades('a1');
  delete from public.referidos where invitado_id = pg_temp.id('b1');
  perform pg_temp.trae('a1', 1), pg_temp.trae('a1', 1, 'b1');
  assert pg_temp.premios('a1') = '30 en_espera' and pg_temp.queda('a1') = 10 and pg_temp.novedades('a1') like '%| Premiob1 ya cuenta. Ganaste 30 días de tu plan.', pg_temp.novedades('a1');
  perform pg_temp.soy('a1');
  r := public.mis_referidos();
  assert r -> 'gana' = '{"meta": 10, "dias": 30}' and r -> 'descuento' = '{"meta": 50, "porciento": 10, "faltan": 40}'
    and r #> '{premios,0}' = jsonb_build_object('dias', 30, 'en', date_trunc('second', now()), 'estado', 'en_espera'), r::text;
  -- Cambiar los días después no toca los ganados.
  perform pg_temp.ajusta('{"ref_premio_dias": 7}');
  assert privado.repartir_premios() = 1 and privado.repartir_premios() = 0 and pg_temp.queda('a1') = 40, pg_temp.queda('a1')::text;
  r := public.mis_referidos();
  assert r #> '{premios,0}' @> '{"estado": "sumado", "dias": 30}' and (r #>> '{premios,0,desde}')::timestamptz = date_trunc('second', now() + interval '10 days')
    and (r #>> '{premios,0,hasta}')::timestamptz = date_trunc('second', now() + interval '40 days') and not r -> 'premios' -> 0 ? 'id', r::text;
  perform set_config('prueba.mis', octet_length(r::text)::text, true);
  -- Diez más, sin repetir: nada.
  perform pg_temp.trae('a1', 10);
  assert privado.repartir_premios() = 0 and pg_temp.premios('a1') = '30 sumado', pg_temp.premios('a1');
  perform pg_temp.soy('ad');
  assert public.control_ficha(pg_temp.id('a1')) #> '{cambios,0,cambios}' @> '{"premio": [null, "+30 días por invitar"]}', public.control_ficha(pg_temp.id('a1')) ->> 'cambios';
  assert public.control_ficha(pg_temp.id('a1')) #> '{premios,0}' @> '{"dias": 30, "invitados": 10, "estado": "sumado"}';
  assert public.control_referidos() -> 'filas' @> jsonb_build_array(jsonb_build_object('id', pg_temp.id('a1'), 'premios', 1));
  r := public.control_referidos(jsonb_build_object('invita', pg_temp.id('a1')));
  assert jsonb_array_length(r -> 'premios') = 1 and not r ? 'descuento', r::text;
  perform set_config('prueba.premio', octet_length((r #> '{premios,0}')::text)::text, true);
end $$;

-- 3. La meta cambia a mitad: si baja, quien ya la pasó gana; si sube, no se quita. Repetir cuenta desde el último premio, y no se paga dos veces lo mismo.
do $$
begin
  perform pg_temp.empezar();
  perform pg_temp.trae('a1', 6), pg_temp.trae('a6', 4);
  perform pg_temp.ajusta('{"ref_meta": 5}');
  assert privado.repartir_premios() = 1 and pg_temp.queda('a1') = 40 and pg_temp.queda('a6') = 20 and pg_temp.novedades('a1') = 'Ganaste 30 días de tu plan.', pg_temp.novedades('a1');
  perform pg_temp.ajusta('{"ref_meta": 20, "ref_repetir": true}');
  assert privado.repartir_premios() = 0 and pg_temp.queda('a1') = 40;
  perform pg_temp.ajusta('{"ref_meta": 5, "ref_repetir": true, "ref_premio_dias": 1}');
  assert privado.repartir_premios() = 0, 'los 6 de antes ya están gastados';
  perform pg_temp.trae('a1', 4);
  assert privado.mis_premios(pg_temp.id('a1')) -> 'gana' = '{"meta": 5, "dias": 1, "repetir": true, "faltan": 1}', privado.mis_premios(pg_temp.id('a1'))::text;
  perform pg_temp.trae('a1', 1, 'b1');
  assert pg_temp.novedades('a1') like '%| Premiob1 ya cuenta. Ganaste 1 día de tu plan.' and privado.repartir_premios() = 1 and pg_temp.queda('a1') = 41, pg_temp.novedades('a1');
  -- Anular uno después no quita lo ganado, ni da otro.
  perform public.control_anular_referido(r.id, r.cambiada_en, 'Prueba') from public.referidos r where r.invitado_id = pg_temp.id('b1');
  assert privado.repartir_premios() = 0 and pg_temp.queda('a1') = 41 and pg_temp.premios('a1') = '30 sumado, 1 sumado', pg_temp.premios('a1');
  -- Apagarla no corta: quien llega, gana, y no se le avisa de algo que no ve.
  perform pg_temp.ajusta('{"ref_meta": 5}', false);
  perform pg_temp.trae('a6', 1);
  assert privado.repartir_premios() = 1 and pg_temp.queda('a6') = 50 and pg_temp.novedades('a6') is null;
end $$;

-- 4. Vencido o en pausa: desde hoy, y vuelve a trabajar. Bloqueado o con el número repetido: espera a volver. Un cliente no gana.
do $$
declare q text;
begin
  perform pg_temp.empezar();
  perform pg_temp.ajusta('{"ref_meta": 1}');
  update public.licencias set mes_decidido = hasta where usuario_id = pg_temp.id('a2');
  foreach q in array array['a1', 'a2', 'a3', 'a4', 'a5', 'c1'] loop perform pg_temp.trae(q, 1); end loop;
  assert privado.repartir_premios() = 3 and pg_temp.quedan() = 'a1=40 a2=30 a3=30 a4=20 a5=-1', pg_temp.quedan();
  assert (select s.causa from public.situacion_licencia(pg_temp.id('a2')) s) is null;
  assert (select l.mes_decidido = l.hasta from public.licencias l where l.usuario_id = pg_temp.id('a2')), 'a quien ya le tocaba pagar le sigue tocando';
  assert pg_temp.premios('a4') = '30 en_espera' and pg_temp.premios('a5') = '30 en_espera' and pg_temp.premios('c1') is null;
  perform pg_temp.soy('c1');
  assert privado.mis_premios(pg_temp.id('c1')) is null;
  update public.licencias set estado = 'activa', causa = null, motivo_desactivacion = null where usuario_id = pg_temp.id('a4');
  delete from public.revisiones where usuario_id = pg_temp.id('a5');
  assert privado.repartir_premios() = 2 and pg_temp.quedan() like '%a4=50 a5=30', pg_temp.quedan();
  -- El cliente se hace conductor: los que trajo le valen.
  update public.perfiles set rol = 'conductor', telefono_visible = true where id = pg_temp.id('c1');
  update public.licencias set conductor_desde = now() where usuario_id = pg_temp.id('c1');
  assert privado.repartir_premios() = 1;
  update public.perfiles set rol = 'cliente' where id = pg_temp.id('c1');
end $$;

-- 5. Siendo gratis se guarda. Al empezar el cobro son esos días justos detrás de los de prueba, una sola vez, tenga antes lo que tenga.
do $$
declare cuanto integer;
begin
  foreach cuanto in array array[-40, 20, 80] loop
    perform pg_temp.empezar();
    perform pg_temp.cobro(null);
    update public.licencias set hasta = now() + make_interval(days => cuanto) where usuario_id in (pg_temp.id('e1'), pg_temp.id('e2'));
    perform pg_temp.trae('e1', 10);
    assert privado.repartir_premios() = 1 and privado.repartir_premios() = 0 and pg_temp.premios('e1') = '30 guardado', pg_temp.premios('e1');
    assert not (privado.premios_de(pg_temp.id('e1')) -> 0) ? 'hasta', 'aún sin fecha';
    -- Con fecha, aplazado, empezado y otra vez sin fecha.
    perform pg_temp.cobro((now() + interval '20 days')::text);
    assert pg_temp.queda('e2') = greatest(50, cuanto) and pg_temp.queda('e1') = pg_temp.queda('e2') + 30, format('%s: %s %s', cuanto, pg_temp.queda('e1'), pg_temp.queda('e2'));
    perform pg_temp.cobro((now() + interval '40 days')::text);
    assert pg_temp.queda('e1') >= pg_temp.queda('e2') + 30 and pg_temp.premios('e1') = '30 guardado', format('%s: %s %s', cuanto, pg_temp.queda('e1'), pg_temp.queda('e2'));
    perform pg_temp.cobro('ahora');
    assert privado.repartir_premios() = 0 and pg_temp.premios('e1') = '30 sumado' and pg_temp.queda('e1') >= pg_temp.queda('e2') + 30,
      format('%s: %s %s', cuanto, pg_temp.queda('e1'), pg_temp.queda('e2'));
    perform pg_temp.cobro(null);
    assert (select l.guardado from public.licencias l where l.usuario_id = pg_temp.id('e1')) = interval '30 days', 'lo que no gastó';
    perform pg_temp.quita(pg_temp.premio('e1'));
    perform pg_temp.cobro('ahora');
    assert pg_temp.queda('e1') = pg_temp.queda('e2'), format('%s: %s %s', cuanto, pg_temp.queda('e1'), pg_temp.queda('e2'));
  end loop;
end $$;

-- 6. Quitarlo: solo esos días, con lo que vino después en su sitio. Hace falta haberlo mirado y un motivo; repetirlo no hace nada.
do $$
declare p uuid; g uuid; r jsonb; h text;
begin
  perform pg_temp.empezar();
  perform pg_temp.trae('a1', 10), pg_temp.trae('a2', 10);
  p := pg_temp.premio('a1');
  h := public.control_vista_previa_deshacer_premio(p) ->> 'huella';
  perform privado.repartir_premios();
  perform pg_temp.falla(format('select public.control_deshacer_premio(%L, %L, ''x'')', p, h), 'PT409', 'cambio');
  r := public.control_vista_previa_deshacer_premio(p);
  assert (r ->> 'vence')::timestamptz = date_trunc('second', now() + interval '40 days') and (r ->> 'quedaria')::timestamptz = date_trunc('second', now() + interval '10 days')
    and not r ? 'se_pausa' and pg_temp.queda('a1') = 40, r::text;
  assert public.control_vista_previa_deshacer_premio(pg_temp.premio('a2')) @> '{"se_pausa": true}';
  g := pg_temp.paga('a1');
  assert pg_temp.queda('a1') = 70;
  perform pg_temp.falla(format('select public.control_deshacer_premio(%L, %L, ''x'')', p, r ->> 'huella'), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_deshacer_premio(%L, %L, '' '')', p, r ->> 'huella'), '22023', 'motivo');
  perform pg_temp.falla('select public.control_deshacer_premio(gen_random_uuid(), null, ''x'')', 'PT404');
  perform pg_temp.falla('select public.control_vista_previa_deshacer_premio(gen_random_uuid())', 'PT404');
  r := pg_temp.quita(p);
  assert r @> '{"estado": "quitado", "dias": 30, "quitado": {"por": "prueba-0500-ad@prueba.test", "motivo": "Prueba"}}' and not r ? 'hasta', r::text;
  assert pg_temp.queda('a1') = 40 and (select date_trunc('second', x.hasta_despues) = date_trunc('second', now() + interval '40 days') from public.pagos x where x.id = g);
  assert public.control_deshacer_premio(p, 'otra', 'Otra vez') = r and pg_temp.queda('a1') = 40, 'repetida';
  assert (public.control_ficha(pg_temp.id('a1')) ->> 'cambios') ~ 'Se quitaron 30 días por invitar: Prueba';
  assert privado.repartir_premios() = 0, 'no se vuelve a dar solo';
  perform pg_temp.deshace(g);
  assert pg_temp.queda('a1') = 10;
  -- Y al revés: quitar el pago de antes deja el premio.
  perform pg_temp.empezar();
  g := pg_temp.paga('a1');
  perform pg_temp.trae('a1', 10);
  perform privado.repartir_premios();
  perform pg_temp.deshace(g);
  assert pg_temp.queda('a1') = 40, pg_temp.queda('a1')::text;
  -- El que aún esperaba: no se suma.
  perform pg_temp.trae('a6', 10);
  assert pg_temp.quita(pg_temp.premio('a6')) ->> 'estado' = 'quitado' and privado.repartir_premios() = 0 and pg_temp.queda('a6') = 20;
  -- De hace más de 5 años ya no consta cómo estaba.
  delete from privado.plazos where premio_id = pg_temp.premio('a1');
  perform pg_temp.falla(format('select pg_temp.quita(%L)', pg_temp.premio('a1')), 'PT409', 'antiguo');
end $$;

-- 7. Al azar: e1 lo hace todo; e2, lo mismo menos los premios y los pagos que luego se quitan, en cualquier orden. Quedan igual.
create function pg_temp.limpio(nuevo boolean, repetido boolean) returns void language plpgsql as $$
begin
  perform pg_temp.empezar();
  update public.ajustes set cobro_desde = now() - case when nuevo then interval '80 days' else interval '40 days' end;
  perform set_config('cobro.plazo', 'si', true);
  update public.licencias set hasta = now() - interval '10 days', sin_prueba = repetido where usuario_id in (pg_temp.id('e1'), pg_temp.id('e2'));
  perform set_config('cobro.plazo', '', true);
end $$;
-- «Hoy» no se mueve: se atrasa todo lo demás.
create function pg_temp.pasan(dias integer) returns void language plpgsql as $$
declare d interval := make_interval(days => dias); dos uuid[] := array[pg_temp.id('e1'), pg_temp.id('e2')];
begin
  perform set_config('cobro.plazo', 'si', true);
  update public.ajustes set cobro_desde = cobro_desde - d;
  update public.licencias set desde = desde - d, conductor_desde = conductor_desde - d, hasta = hasta - d, guardado_en = guardado_en - d where usuario_id = any (dos);
  update public.pagos set resuelto_en = resuelto_en - d, recibido_en = recibido_en - d, hasta_antes = hasta_antes - d, hasta_despues = hasta_despues - d where usuario_id = any (dos);
  update privado.plazos set en = en - d, hasta_antes = hasta_antes - d, hasta_despues = hasta_despues - d, gratis = gratis - d, gratis_nuevo = gratis_nuevo - d, desde = desde - d
  where usuario_id = any (dos);
  perform set_config('cobro.plazo', '', true);
end $$;
create function pg_temp.premia(quienes text[], dias integer) returns uuid language plpgsql as $$
declare p uuid; q text;
begin
  foreach q in array quienes loop
    insert into privado.premios (usuario_id, numero, dias, invitados)
    values (pg_temp.id(q), 1 + (select count(*) from privado.premios where usuario_id = pg_temp.id(q)), premia.dias, 10) returning id into p;
  end loop;
  assert privado.repartir_premios() = cardinality(quienes), 'se suman todos';
  return p;
end $$;
create function pg_temp.alarga(quien text, dias integer) returns void language sql as $$
  select public.control_alargar(l.usuario_id, l.actualizado_en, dias) from public.licencias l where l.usuario_id = pg_temp.id(quien);
$$;
do $$
declare
  vueltas constant integer := current_setting('prueba.vueltas')::integer;
  dos constant uuid[] := array[pg_temp.id('e1'), pg_temp.id('e2')];
  que text; n integer; malos text[]; m text; pasos text; con public.licencias; sin public.licencias; quitados integer := 0; guardados integer := 0;
begin
  for v in 1..vueltas loop
    perform pg_temp.limpio(random() < 0.5, random() < 0.2);
    malos := '{}'; pasos := '';
    for paso in 1..14 loop
      que := (array['premio', 'premio', 'premio', 'premios', 'averias', 'paga', 'pagan', 'pagan', 'pasan', 'pasan', 'pasan', 'pasan', 'alarga', 'quita', 'aplaza', 'empieza',
        'empieza', 'prueba', 'margen'])[1 + floor(random() * 19)::int];
      n := 1 + floor(random() * 30)::int;
      if que = 'pasan' then perform pg_temp.pasan(n);
      elsif que = 'quita' then perform pg_temp.cobro(null);
      elsif que = 'aplaza' then perform pg_temp.cobro((now() + make_interval(days => n))::text);
      elsif que = 'empieza' then perform pg_temp.cobro('ahora');
      elsif que = 'prueba' then perform public.control_cambiar_ajustes(jsonb_build_object('dias_prueba', n));
      elsif que = 'margen' then perform public.control_cambiar_ajustes(jsonb_build_object('dias_margen', 1 + n % 9));
      -- «premios» es para los dos y se queda; «premio», solo para e1 y se quitará.
      elsif que = 'premio' then malos := malos || ('r' || pg_temp.premia(array['e1'], n));
        guardados := guardados + (select (z.al_guardado)::int from privado.plazos z where z.premio_id = substr(malos[cardinality(malos)], 2)::uuid);
      elsif que = 'premios' then perform pg_temp.premia(array['e1', 'e2'], n);
      elsif (select cobro_desde is null from public.ajustes) then continue;
      elsif que = 'alarga' then perform pg_temp.alarga('e1', n); perform pg_temp.alarga('e2', n);
      elsif que = 'pagan' then perform pg_temp.paga('e1', n); perform pg_temp.paga('e2', n);
      elsif que = 'paga' then malos := malos || ('p' || pg_temp.paga('e1', n));
      elsif (select cobro_desde <= now() from public.ajustes) then
        perform public.control_dar_dias(gen_random_uuid(), public.control_vista_previa_dias(n, dos) ->> 'huella', n, 'Al azar', dos);
      else continue;
      end if;
      pasos := pasos || format(' %s %s', que, n);
      -- A veces se quita todo a mitad y después sigue.
      if paso = 14 or random() < 0.1 then
        for m in select x from unnest(malos) x order by random() loop
          if left(m, 1) = 'p' then perform pg_temp.deshace(substr(m, 2)::uuid); else perform pg_temp.quita(substr(m, 2)::uuid); quitados := quitados + 1; end if;
        end loop;
        malos := '{}'; pasos := pasos || ' QUITA';
      end if;
    end loop;
    for m in select x from unnest(malos) x order by random() loop
      if left(m, 1) = 'p' then perform pg_temp.deshace(substr(m, 2)::uuid); else perform pg_temp.quita(substr(m, 2)::uuid); quitados := quitados + 1; end if;
    end loop;
    select * into con from public.licencias where usuario_id = pg_temp.id('e1');
    select * into sin from public.licencias where usuario_id = pg_temp.id('e2');
    assert pg_temp.queda('e1') = pg_temp.queda('e2') and con.guardado = sin.guardado and con.tipo = sin.tipo,
      format('vuelta %s: quedan %s y %s, guardado %s y %s, %s y %s tras%s', v, pg_temp.queda('e1'), pg_temp.queda('e2'), con.guardado, sin.guardado, con.tipo, sin.tipo, pasos);
  end loop;
  assert quitados > vueltas / 2 and guardados > vueltas / 5, format('casi no se probó nada: %s %s', quitados, guardados);
  raise notice '% vueltas, % premios quitados, % de cuando era gratis', vueltas, quitados, guardados;
end $$;

-- 8. El descuento: lo que ya debe no cambia, y lo siguiente se copia rebajado. Mirar, deber, el mensaje del banco y confirmar dicen lo mismo.
create function pg_temp.sms(n integer, importe numeric) returns text language sql as $$
  select concat_ws(' ', x ->> 'estado', x -> 'razones') from jsonb_array_elements(public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', md5('premio' || n)::uuid,
    'numero', 'PREMIO' || lpad(n::text, 7, '0'), 'importe', importe, 'moneda', 'CUP', 'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333',
    'telefono', (select right(public.telefono_normal(p.telefono), 8) from public.perfiles p where p.id = pg_temp.id('a2')))))) x;
$$;
create function pg_temp.visto(n integer) returns jsonb language sql as $$
  select f from jsonb_array_elements(public.control_pagos(null, 0, pg_temp.id('a2')) -> 'filas') f where f ->> 'numero' = 'PREMIO' || lpad(n::text, 7, '0');
$$;
do $$
declare r jsonb; v jsonb;
begin
  perform pg_temp.empezar();
  perform pg_temp.ajusta('{"ref_meta": 500, "ref_meta_2": 3}');
  assert pg_temp.mira('a2') #> '{plan,importe}' = '500';
  perform pg_temp.trae('a2', 2);
  assert privado.descuento_de(pg_temp.id('a2')) is null;
  perform pg_temp.trae('a2', 1, 'b1');
  assert pg_temp.novedades('a2') = 'Premiob1 ya cuenta. Te faltan 497. Ya tienes un 10 % de descuento.', pg_temp.novedades('a2');
  assert privado.mis_premios(pg_temp.id('a2')) -> 'descuento' = '{"meta": 3, "porciento": 10, "tiene": true}', privado.mis_premios(pg_temp.id('a2'))::text;
  assert public.control_ficha(pg_temp.id('a2')) -> 'descuento' = '10' and public.control_referidos(jsonb_build_object('invita', pg_temp.id('a2'))) -> 'descuento' = '10';
  -- Ya debía 500: sigue igual, y se le dice lo que pagará después.
  r := pg_temp.mira('a2');
  assert r -> 'plan' = '{"nombre": "Normal", "importe": 500, "moneda": "CUP", "dias": 30}' and r ->> 'despues' = 'Tu plan es «Normal»: 450 CUP cada 30 días.', r::text;
  perform public.control_registrar_pago(gen_random_uuid(), pg_temp.id('a2'), 'manual', 500, 'Captura');
  assert pg_temp.queda('a2') = 30;
  -- Lo siguiente, mirado antes de que le toque y copiado cuando le toca.
  r := pg_temp.mira('a2');
  assert r -> 'plan' = '{"nombre": "Normal", "importe": 450, "moneda": "CUP", "dias": 30, "descuento": {"por": "invitados", "porciento": 10, "antes": 500}}', r::text;
  perform set_config('prueba.plan', octet_length((r #> '{plan,descuento}')::text)::text, true);
  update public.licencias set hasta = now() + interval '3 days' where usuario_id = pg_temp.id('a2');
  assert pg_temp.mira('a2') -> 'plan' = r -> 'plan';
  assert (select (e.importe, e.descuento, e.importe_entero) = (450, 10, 500) from public.pagos_esperados e
    where e.usuario_id = pg_temp.id('a2') and e.estado = 'abierto');
  -- Se copia: ni apagarla, ni anular invitados, ni otro % se lo cambian.
  perform pg_temp.ajusta('{"ref_meta_2": 3, "ref_descuento": 20}');
  assert pg_temp.mira('a2') -> 'plan' = r -> 'plan';
  perform pg_temp.ajusta('{"ref_meta_2": 3}', false);
  assert pg_temp.mira('a2') -> 'plan' = r -> 'plan' and privado.descuento_de(pg_temp.id('a2')) is null;
  -- Los 450 justos casan y se confirman hasta el día que se veía. Los 500 enteros, a mirar.
  assert pg_temp.sms(1, 500) ~ '^por_revisar .*importe', (pg_temp.visto(1))::text;
  perform public.control_rechazar_pago(md5('premio1')::uuid, (select cambiada_en from public.pagos where id = md5('premio1')::uuid), 'Prueba');
  assert pg_temp.sms(2, 450) !~ 'importe', (pg_temp.visto(2))::text;
  v := pg_temp.visto(2);
  assert v #> '{esperado,descuento}' = r #> '{plan,descuento}' and v #> '{esperado,importe}' = '450', v::text;
  perform public.control_confirmar_pago((v ->> 'id')::uuid, pg_temp.id('a2'), (v ->> 'cambiada_en')::timestamptz, null);
  assert pg_temp.queda('a2') = 33 and (pg_temp.visto(2)) ->> 'hasta' = v ->> 'hasta', (pg_temp.visto(2))::text;
  assert pg_temp.mira('a2') #> '{plan,importe}' = '500', 'apagada, lo siguiente va entero';
end $$;

-- 9. Cuándo hay descuento y cuánto: pesos enteros, a su favor. Hace falta llegar al mínimo del mes, y anulado un invitado ya no se llega.
do $$
declare precio numeric; pct integer;
begin
  perform pg_temp.empezar();
  perform pg_temp.trae('a1', 3);
  perform pg_temp.ajusta('{"ref_meta_2": 3}');
  assert public.control_vista_previa_tarifa('50000000-0000-0000-0000-000000000002', array[pg_temp.id('a1'), pg_temp.id('a6')]) @> '{"personas": 2, "con_descuento": 1}';
  assert not public.control_vista_previa_tarifa('50000000-0000-0000-0000-000000000002', array[pg_temp.id('a6')]) ? 'con_descuento';
  update public.licencias set tarifa_id = '50000000-0000-0000-0000-000000000002' where usuario_id = pg_temp.id('a1');
  assert (select t.importe from public.tarifa_de(pg_temp.id('a1')) t) = 299, '333.33 menos el 10 %';
  foreach pct in array array[1, 7, 33, 50] loop
    foreach precio in array array[1, 1.5, 99.99, 500, 1234.56] loop
      perform pg_temp.ajusta(jsonb_build_object('ref_meta_2', 3, 'ref_descuento', pct));
      update public.tarifas t set importe = precio where t.id = '50000000-0000-0000-0000-000000000002';
      assert (select t.importe > 0 and t.importe <= precio and (t.importe = trunc(t.importe) and t.importe <= precio * (100 - pct) / 100 or t.importe = precio)
              from public.tarifa_de(pg_temp.id('a1')) t), format('%s %s', precio, pct);
    end loop;
  end loop;
  perform pg_temp.ajusta('{"ref_meta_2": 3, "ref_descuento": 0}');
  assert privado.descuento_de(pg_temp.id('a1')) is null and not privado.mis_premios(pg_temp.id('a1')) ->> 'descuento' is not null;
  perform pg_temp.ajusta('{"ref_meta_2": 3}');
  update public.ajustes set minimo_mes = 1, minimo_nuevo = 1;
  assert privado.descuento_de(pg_temp.id('a1')) is null and privado.mis_premios(pg_temp.id('a1')) -> 'descuento' = '{"meta": 3, "porciento": 10}', 'sin llegar al mínimo';
  update public.licencias set mes_decidido = hasta where usuario_id = pg_temp.id('a1');
  assert privado.descuento_de(pg_temp.id('a1')) = 10, 'a quien ya le toca pagar su mes, sí';
  perform public.control_anular_referido(r.id, r.cambiada_en, 'Prueba') from (select * from public.referidos where invita_id = pg_temp.id('a1') limit 1) r;
  assert privado.descuento_de(pg_temp.id('a1')) is null;
end $$;

-- 10. Nadie lo toca por fuera, y al borrar una cuenta se va lo suyo.
do $$
declare f text;
begin
  assert not has_table_privilege('authenticated', 'privado.premios', 'select') and not has_table_privilege('anon', 'privado.premios', 'select');
  foreach f in array array['privado.ganar_premio(uuid)', 'privado.repartir_premios(integer)', 'privado.descuento_de(uuid)', 'privado.premios_de(uuid)',
    'privado.dar_por_contado(uuid)', 'public.tarifa_de(uuid)', 'public.esperar_pago(uuid)'] loop
    assert not has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'), f;
  end loop;
  perform pg_temp.empezar();
  perform pg_temp.trae('a1', 10);
  perform privado.repartir_premios();
  perform pg_temp.soy('a1');
  perform pg_temp.falla(format('select public.control_vista_previa_deshacer_premio(%L)', pg_temp.premio('a1')), '42501');
  perform pg_temp.falla(format('select public.control_deshacer_premio(%L, null, ''x'')', pg_temp.premio('a1')), '42501');
  delete from auth.users where id = pg_temp.id('a1');
  assert not exists (select 1 from privado.premios where usuario_id = pg_temp.id('a1')) and privado.repartir_premios() = 0;
  assert (select count(*) from cron.job where jobname = 'repartir-premios') = 1;
end $$;

select format('«Invitar» con un premio %s; un premio en control %s; el descuento en mi_pago %s', current_setting('prueba.mis'), current_setting('prueba.premio'),
  current_setting('prueba.plan')) as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 50 premios'
