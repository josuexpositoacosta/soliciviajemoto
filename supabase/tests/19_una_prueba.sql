-- Pruebas de «una prueba por conductor» y de «Por revisar» (G2). Números inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000190' || quien)::uuid;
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
select pg_temp.id(s), 'prueba-0190-' || s || '@prueba.test' from unnest(array['c1', 'a1', 'a2', 'a3', 'a4', 'a5', 'ad']) s;
insert into public.perfiles (id, nombre, ciudad)
select pg_temp.id(s), 'Persona ' || s, 'Revisolandia' from unnest(array['c1', 'a1', 'a2', 'a3', 'a4', 'a5', 'ad']) s;

create function pg_temp.lic(quien text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app('revisar-telefono-' || quien) -> 'licencia';
end $$;
create function pg_temp.conductor(quien text, telefono text, chapa text) returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.completar_registro('conductor', telefono, true, 'Suzuki', chapa, 'Roja', 'moto', 1);
end $$;
create function pg_temp.pendientes(quien text) returns text language sql security definer as $$
  select coalesce(string_agg(tipo, ',' order by tipo), '') from public.revisiones
  where usuario_id = pg_temp.id(quien) and resuelta_en is null;
$$;
create function pg_temp.empezo(hace interval) returns void language sql security definer as $$
  update public.ajustes set cobro_desde = now() - hace where unica;
$$;
-- Que abriera la app hace un rato: aquí todo pasa en el mismo instante.
create function pg_temp.antes(quien text) returns void language plpgsql security definer as $$
begin
  update public.licencias set desde = now() - interval '1 minute' where usuario_id = pg_temp.id(quien);
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Mientras es gratis: el repetido trabaja igual, no se le dice nada y queda apuntado. Da igual cómo se escriba el número.
do $$
declare siempre jsonb := '{"estado": "activa", "tipo": "prueba", "dias_restantes": 30, "este_telefono": true}';
begin
  perform pg_temp.lic('a1'), pg_temp.lic('a2');
  perform pg_temp.conductor('a1', '+53 5 919 0001', 'P919-001');
  perform pg_temp.conductor('a2', '59190001', 'p919001');
  assert pg_temp.pendientes('a1') = '' and pg_temp.pendientes('a2') = 'chapa_repetida,telefono_repetido', pg_temp.pendientes('a2');
  assert pg_temp.lic('a1') = siempre and pg_temp.lic('a2') = siempre, pg_temp.lic('a2')::text;
  update public.perfiles set disponible = true where id = auth.uid();
  -- Guardar otra vez no apunta dos veces.
  perform pg_temp.conductor('a2', '0053 5919 0001', 'P919001');
  assert pg_temp.pendientes('a2') = 'chapa_repetida,telefono_repetido', 'una de cada';
end $$;

-- 2. Nadie ve ni toca esto, y el número no está escrito en ningún sitio de estas tablas.
do $$
begin
  assert (select count(*) from public.revisiones) = 0, 'el conductor no lo lee';
  perform pg_temp.falla('select * from public.telefonos_usados', '42501');
  perform pg_temp.falla('select * from privado.clave_resumen', '42501');
  perform pg_temp.falla('select public.resumen(''x'')', '42501');
  perform pg_temp.falla('delete from public.revisiones where true', '42501');
  perform pg_temp.falla('select * from public.control_por_revisar()', '42501');
  perform pg_temp.falla($q$select public.control_resolver_revision(gen_random_uuid(), 'dar_prueba')$q$, '42501');
end $$;
reset role;
do $$
begin
  assert not exists (select 1 from public.telefonos_usados t where t::text ~ '59190001')
    and not exists (select 1 from public.revisiones r where r::text ~ '59190001'), 'solo el resumen';
end $$;

-- 3. El número se recuerda aunque se borre la cuenta.
delete from auth.users where id = pg_temp.id('a1');
do $$ begin
  assert not exists (select 1 from public.licencias where usuario_id = pg_temp.id('a1')), 'se borró';
  assert (select count(*) from public.telefonos_usados t where t.usuario_id is null
          and t.resumen = public.resumen('59190001')) = 1, 'el resumen queda, sin dueño';
end $$;
-- a2 entró hace meses.
update public.licencias set desde = now() - interval '100 days', conductor_desde = now() - interval '100 days',
  hasta = now() - interval '99 days' where usuario_id = pg_temp.id('a2');
set local role authenticated;

-- 4. Empieza el cobro. El que estaba apuntado y nadie revisó no se corta de golpe: le quedan los días de margen.
do $$
declare l jsonb;
begin
  perform pg_temp.empezo('1 day');
  l := pg_temp.lic('a2');
  assert l ->> 'estado' = 'activa' and (l ->> 'pagar_antes')::timestamptz = now() + interval '4 days', l::text;
  perform pg_temp.empezo('6 days');
  l := pg_temp.lic('a2');
  assert l ->> 'causa' = 'numero_repetido' and l ->> 'estado' = 'desactivada' and l ->> 'motivo' is not null, l::text;
end $$;

-- 5. Con el cobro en marcha, un número ya usado entra sin prueba, también si su cuenta ya no existe. Uno nuevo, con sus 30 días.
do $$
begin
  perform pg_temp.lic('a3'), pg_temp.lic('a4');
  perform pg_temp.antes('a3'), pg_temp.antes('a4');
  perform pg_temp.conductor('a3', '+5359190001', 'P919003');
  assert pg_temp.lic('a3') ->> 'causa' = 'numero_repetido', pg_temp.lic('a3')::text;
  perform pg_temp.falla($q$update public.perfiles set disponible = true where id = auth.uid()$q$, '23514');
  -- De cliente sigue pudiendo pedir: a los clientes solo los bloquea un administrador.
  perform public.completar_registro('cliente');
  assert public.licencia_activa(auth.uid()), 'cliente';
  perform pg_temp.conductor('a3', '+5359190001', 'P919003');
  assert pg_temp.lic('a3') ->> 'causa' = 'numero_repetido', 'y al volver, igual';
  perform pg_temp.conductor('a4', '+53 5 919 0004', 'P919004');
  assert pg_temp.lic('a4') ->> 'dias_restantes' = '30' and pg_temp.pendientes('a4') = '', pg_temp.lic('a4')::text;
  -- Cambiar de número escribiendo directo en el perfil también se mira.
  update public.perfiles set telefono = '+53 59190001' where id = auth.uid();
  assert pg_temp.pendientes('a4') = 'telefono_repetido' and pg_temp.lic('a4') ->> 'causa' = 'numero_repetido', pg_temp.lic('a4')::text;
end $$;

-- 6. El mismo aparato que otro conductor. Un cliente en ese aparato no tiene nada que ver.
do $$
begin
  perform pg_temp.soy('c1');
  perform public.abrir_app('revisar-telefono-a4');
  assert public.licencia_activa(auth.uid()) and pg_temp.pendientes('c1') = '', 'cliente en el aparato de un conductor';
  perform pg_temp.soy('a5');
  perform public.abrir_app('revisar-telefono-a4');
  perform pg_temp.antes('a5');
  perform pg_temp.conductor('a5', '+53 5 919 0005', 'P919005');
  assert pg_temp.pendientes('a5') = 'instalacion_repetida', pg_temp.pendientes('a5');
  assert public.abrir_app('revisar-telefono-a4') #>> '{licencia,causa}' = 'numero_repetido';
end $$;

-- 7. «Por revisar»: la lista y las decisiones.
do $$
declare r record; n integer;
begin
  perform pg_temp.soy('ad');
  select * into strict r from public.control_por_revisar() x where x.usuario_id = pg_temp.id('a5');
  assert r.en_pausa and r.telefono = '+53 5 919 0005' and r.otros #>> '{0,nombre}' = 'Persona a4', to_jsonb(r)::text;
  select * into strict r from public.control_por_revisar() x where x.usuario_id = pg_temp.id('a3');
  assert r.otros = '[]', 'la cuenta de antes ya no existe: ' || to_jsonb(r);
  perform pg_temp.falla(format($q$select public.control_resolver_revision(%L, 'visto')$q$, r.id), '22023');
  perform pg_temp.falla(format($q$select public.control_resolver_revision(%L, null)$q$, r.id), '22023');
  perform pg_temp.falla($q$select public.control_resolver_revision(gen_random_uuid(), 'visto')$q$, 'PT404');
  perform public.control_resolver_revision(r.id, 'dar_prueba', 'Cambió de cuenta');
  perform public.control_resolver_revision(r.id, 'dar_prueba');
  perform pg_temp.falla(format($q$select public.control_resolver_revision(%L, 'sin_prueba')$q$, r.id), 'PT409');
  assert pg_temp.lic('a3') ->> 'dias_restantes' = '30' and not pg_temp.lic('a3') ? 'causa', pg_temp.lic('a3')::text;
  -- Lo decidido no vuelve a salir al guardar otra vez el registro.
  perform pg_temp.conductor('a3', '+53 5 919 0001', 'P919003');
  assert pg_temp.pendientes('a3') = '' and not pg_temp.lic('a3') ? 'causa', 'ya decidido';

  -- Sin prueba: ya no espera, le toca pagar.
  perform pg_temp.soy('ad');
  perform public.control_resolver_revision(x.id, 'sin_prueba') from public.control_por_revisar() x
  where x.usuario_id = pg_temp.id('a5');
  perform pg_temp.soy('a5');
  assert public.abrir_app('revisar-telefono-a4') #>> '{licencia,causa}' = 'sin_pagar', 'le toca pagar';
  -- La chapa se da por vista y no cambia nada.
  perform pg_temp.soy('ad');
  perform public.control_resolver_revision(x.id, 'visto') from public.control_por_revisar() x
  where x.usuario_id = pg_temp.id('a2') and x.tipo = 'chapa_repetida';
  assert pg_temp.pendientes('a2') = 'telefono_repetido', pg_temp.pendientes('a2');
  assert (select count(*) from public.control_por_revisar(0, 1)) = 1, 'por páginas';
end $$;

reset role;
rollback;
\echo '✔ 19_una_prueba'
