-- Los premios por invitar (8D2): días de plan al llegar a la meta y descuento en lo que debe con la segunda.
--
-- Los días van por la misma cuenta que los pagos y las averías (privado.plazos), y se deshacen igual. El descuento entra en tarifa_de(): de ahí
-- lo toman lo que se enseña, lo que se debe y lo que se confirma. Sin invitados nada cambia, y nada de aquí enciende la función ni el cobro.
set local lock_timeout = '5s';

create or replace function pg_temp.cambiar(f regprocedure, viejo text, nuevo text) returns void language plpgsql as $$
declare
  cuerpo text := pg_get_functiondef(f);
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception '% no es la esperada', f;
  end if;
  execute replace(cuerpo, viejo, nuevo);
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

create table privado.premios (
  id           uuid primary key default gen_random_uuid(),
  usuario_id   uuid not null references public.perfiles (id) on delete cascade,
  numero       integer not null,
  dias         integer not null check (dias > 0),
  invitados    integer not null,
  ganado_en    timestamptz not null default now(),
  sumado_en    timestamptz,
  deshecho_en  timestamptz,
  deshecho_por text,
  motivo       text check (char_length(motivo) between 1 and 300),
  unique (usuario_id, numero),
  check (num_nonnulls(deshecho_en, motivo) in (0, 2))
);
comment on table privado.premios is 'Los días que ganó cada uno por invitar. Se apuntan al llegar a la meta y los suma a su plazo repartir_premios().';
comment on column privado.premios.dias is 'Lo que valía «ref_premio_dias» al ganarlos: cambiarlo después no los toca.';
comment on column privado.premios.sumado_en is 'Cuándo se sumaron a su plazo. Vacío: en espera.';
create index premios_en_espera on privado.premios (usuario_id, numero) where sumado_en is null and deshecho_en is null;
alter table privado.premios enable row level security;
revoke all on privado.premios from public, anon, authenticated;

-- Se comprueba al acabar: al borrar una cuenta se van sus premios y se vacían sus invitados, en el orden que toque.
alter table public.referidos add column premio_id uuid references privado.premios (id) on delete set null deferrable initially deferred;
comment on column public.referidos.premio_id is 'El premio que se ganó con él: para el siguiente ya no suma. Anularlo después no quita el premio.';
create index referidos_premio on public.referidos (premio_id) where premio_id is not null;
create index referidos_sin_premio on public.referidos (invita_id) where estado = 'cuenta' and premio_id is null;

alter table privado.plazos
  add column premio_id uuid references privado.premios (id) on delete cascade,
  add column al_guardado boolean not null default false,
  drop constraint plazos_hecho_check;
alter table privado.plazos
  add constraint plazos_hecho_check check (hecho in ('pago', 'ajustes', 'averia', 'premio', 'otro')),
  add constraint plazos_premio_check check ((hecho = 'premio') = (premio_id is not null) and (hecho = 'premio' or not al_guardado));
create unique index plazos_premio on privado.plazos (premio_id) where premio_id is not null;
comment on column privado.plazos.premio_id is 'Los días que ganó con ese premio.';
comment on column privado.plazos.al_guardado is 'Se ganaron siendo gratis: van también a lo guardado, para que empiecen al acabar la prueba.';
comment on table privado.plazos is
  'Lo que movió el plazo de quien ha pagado o tiene días por avería o por invitar, por orden: con esto se deshacen. Se olvida a los 5 años.';

alter table public.pagos_esperados add column descuento integer, add column importe_entero numeric(10, 2);
comment on column public.pagos_esperados.descuento is 'El % que ya lleva rebajado «importe». Vacío = ninguno. Se copia con lo demás y no cambia después.';
comment on column public.pagos_esperados.importe_entero is 'Con descuento, lo que valía sin él.';

-- ---------------------------------------------------------------------------------------------
-- Ganar los días
-- ---------------------------------------------------------------------------------------------

-- Los días y el descuento son del plan de un conductor. Si un cliente se hace conductor, sus invitados le valen desde entonces.
create function privado.puede_ganar(p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from public.perfiles p join public.licencias l on l.usuario_id = p.id
                 where p.id = p_usuario and p.rol = 'conductor' and l.conductor_desde is not null);
$$;

-- Si ya llegó a la meta, le apunta el premio y devuelve los días; si no, vacío. Uno por persona cada vez: el segundo espera y ve lo que hizo el
-- primero. No toca la licencia: así terminar un viaje no espera el turno del cobro.
create function privado.ganar_premio(p_usuario uuid)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  v jsonb;
  cuantos integer;
  el_id uuid;
begin
  perform 1 from privado.codigos_invitar c where c.usuario_id = p_usuario for no key update;
  if not found or not privado.puede_ganar(p_usuario) then
    return null;
  end if;
  v := privado.valores_funcion('referidos');
  select count(*) into cuantos from public.referidos r where r.invita_id = p_usuario and r.estado = 'cuenta' and r.premio_id is null;
  if cuantos < (v ->> 'ref_meta')::integer
     or not (v ->> 'ref_repetir')::boolean and exists (select 1 from privado.premios p where p.usuario_id = p_usuario) then
    return null;
  end if;
  insert into privado.premios (usuario_id, numero, dias, invitados)
  values (p_usuario, 1 + (select count(*) from privado.premios p where p.usuario_id = p_usuario), (v ->> 'ref_premio_dias')::integer, cuantos)
  returning id into el_id;
  update public.referidos r set premio_id = el_id where r.invita_id = p_usuario and r.estado = 'cuenta' and r.premio_id is null;
  return (v ->> 'ref_premio_dias')::integer;
end;
$$;

create function privado.dias_ganados(p_dias integer)
returns text
language sql
immutable
set search_path = ''
as $$
  select 'Ganaste ' || p_dias || case when p_dias = 1 then ' día de tu plan.' else ' días de tu plan.' end;
$$;

create or replace function privado.dar_por_contado(p_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  ref public.referidos;
  v jsonb := privado.valores_funcion('referidos');
  gana integer;
  faltan integer;
  texto text := '';
begin
  update public.referidos r set estado = 'cuenta', contado_en = now(), cambiada_en = clock_timestamp() where r.id = p_id returning * into ref;
  gana := privado.ganar_premio(ref.invita_id);
  if not privado.funcion_vale(ref.invita_id, 'referidos') then
    return;
  end if;
  if gana is not null then
    texto := ' ' || privado.dias_ganados(gana);
  elsif privado.puede_ganar(ref.invita_id)
        and ((v ->> 'ref_repetir')::boolean or not exists (select 1 from privado.premios p where p.usuario_id = ref.invita_id)) then
    faltan := (v ->> 'ref_meta')::integer
      - (select count(*) from public.referidos r where r.invita_id = ref.invita_id and r.estado = 'cuenta' and r.premio_id is null);
    texto := case when faltan = 1 then ' Te falta 1.' when faltan > 1 then ' Te faltan ' || faltan || '.' else '' end;
  end if;
  if (v ->> 'ref_descuento')::integer > 0 and privado.puede_ganar(ref.invita_id)
     and (select count(*) from public.referidos r where r.invita_id = ref.invita_id and r.estado = 'cuenta') = (v ->> 'ref_meta_2')::integer then
    texto := texto || ' Ya tienes un ' || (v ->> 'ref_descuento') || ' % de descuento.';
  end if;
  insert into privado.novedades (usuario_id, app, tipo, texto)
  select ref.invita_id, 'viajes', 'referidos', coalesce(nullif(privado.primer_nombre(p.nombre), ''), 'Tu invitado') || ' ya cuenta.' || texto
  from public.perfiles p where p.id = ref.invitado_id;
end;
$$;

-- Un viaje puede contar para dos, de dos que invitan distintos: siempre en el mismo orden, para no bloquearse entre dos viajes.
select pg_temp.cambiar('privado.contar_para_referido()', 'order by r.id for update', 'order by r.invita_id, r.id for update');

-- ---------------------------------------------------------------------------------------------
-- Sumarlos al plazo
-- ---------------------------------------------------------------------------------------------

-- Quien ya pasa la meta sin que nadie nuevo empiece a contar: se bajó, se dejó repetir o se hizo conductor.
create function privado.por_premiar()
returns setof uuid
language sql
stable
set search_path = ''
as $$
  select r.invita_id
  from public.referidos r cross join (select privado.valores_funcion('referidos') as v offset 0) f
  where r.estado = 'cuenta' and r.premio_id is null and r.invita_id is not null
  group by r.invita_id, f.v
  having count(*) >= (f.v ->> 'ref_meta')::integer
     and ((f.v ->> 'ref_repetir')::boolean or not exists (select 1 from privado.premios p where p.usuario_id = r.invita_id))
     and privado.puede_ganar(r.invita_id);
$$;

-- El más antiguo en espera de cada uno, y cómo quedaría. Bloqueado, sin uso o con el número repetido, espera: se le suma cuando vuelva.
-- Cobrando, desde que vence o, si ya venció, desde hoy: como control_alargar(). Siendo gratis, sus días justos detrás de lo que ya tenga.
create function privado.plan_premios(p_tope integer)
returns table (id uuid, usuario_id uuid, dias integer, gratis boolean, antes timestamptz, despues timestamptz)
language sql
stable
set search_path = ''
as $$
  select x.id, x.usuario_id, x.dias, g.gratis, z.vence,
         case when g.gratis then z.vence else greatest(z.vence, now()) end + make_interval(days => x.dias)
  from (select distinct on (p.usuario_id) p.* from privado.premios p
        where p.sumado_en is null and p.deshecho_en is null order by p.usuario_id, p.numero) x
  join public.licencias l on l.usuario_id = x.usuario_id
  cross join public.ajustes a
  cross join lateral (select coalesce(a.cobro_desde > now(), true) as gratis) g
  cross join lateral public.plazo_licencia(l, a) z
  cross join lateral public.situacion_licencia(x.usuario_id) s
  where l.estado <> 'desactivada' and s.causa is distinct from 'numero_repetido' and privado.puede_ganar(x.usuario_id)
  order by x.usuario_id limit p_tope;
$$;

-- Cada 10 minutos. Devuelve a cuántos se les sumó. Uno por persona cada vez: si tiene dos, el otro va en la siguiente.
create function privado.repartir_premios(p_tope integer default 200)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '5s'
as $$
declare
  llegan uuid[] := array(select x from privado.por_premiar() x order by x limit p_tope);
  quien uuid;
  gana integer;
  ids uuid[];
  f record;
  hechos integer := 0;
begin
  -- Casi siempre no hay nada: ni se pide el turno. Buscar va antes de pedirlo, y ganar_premio() lo comprueba otra vez.
  if cardinality(llegan) = 0 and not exists (select 1 from privado.plan_premios(1)) then
    return 0;
  end if;
  perform public.turno_de_cobro();
  foreach quien in array llegan loop
    gana := privado.ganar_premio(quien);
    if gana is not null and privado.funcion_vale(quien, 'referidos') then
      insert into privado.novedades (usuario_id, app, tipo, texto) values (quien, 'viajes', 'referidos', privado.dias_ganados(gana));
    end if;
  end loop;

  -- Las cuentas antes que las licencias y en orden, como control_dar_dias().
  ids := array(select x.usuario_id from privado.plan_premios(p_tope) x);
  perform 1 from public.perfiles p where p.id = any (ids) order by p.id for key share;
  perform 1 from public.licencias l where l.usuario_id = any (ids) order by l.usuario_id for update;
  for f in select * from privado.plan_premios(p_tope) x where x.usuario_id = any (ids) loop
    insert into privado.plazos (usuario_id, hecho, premio_id, al_guardado, hasta_antes, hasta_despues, dias, gratis, guardado, margen)
    select f.usuario_id, 'premio', f.id, f.gratis, l.hasta, case when f.gratis then l.hasta + make_interval(days => f.dias) else f.despues end,
           f.dias, public.fin_prueba(l, a), l.guardado, make_interval(days => a.dias_margen)
    from public.licencias l cross join public.ajustes a where l.usuario_id = f.usuario_id;
    perform set_config('cobro.plazo', 'si', true), set_config('cobro.premio', format('+%s días por invitar', f.dias), true);
    -- Siendo gratis, a los dos sitios de los que sale el plazo, que vale el mayor: así son esos días justos, y una sola vez.
    update public.licencias l
       set hasta = case when f.gratis then l.hasta + make_interval(days => f.dias) else f.despues end,
           guardado = case when f.gratis then l.guardado + make_interval(days => f.dias) else l.guardado end,
           mes_decidido = case when l.mes_decidido = f.antes then f.despues else l.mes_decidido end
     where l.usuario_id = f.usuario_id;
    update privado.premios p set sumado_en = now() where p.id = f.id;
    hechos := hechos + 1;
  end loop;
  perform set_config('cobro.plazo', '', true), set_config('cobro.premio', '', true);
  return hechos;
end;
$$;
comment on function privado.repartir_premios is 'Suma a su plazo los días ganados por invitar que estén en espera. Va aparte para que terminar un viaje no espere a los pagos.';

select cron.schedule('repartir-premios', '6-56/10 * * * *', 'select privado.repartir_premios()');

-- En la ficha, por qué se movió la fecha.
select pg_temp.cambiar('public.apuntar_cambio_licencia()', $v$('averia', null, to_jsonb(nullif(current_setting('cobro.averia', true), '')))$v$,
  $n$('averia', null, to_jsonb(nullif(current_setting('cobro.averia', true), ''))),
    ('premio', null, to_jsonb(nullif(current_setting('cobro.premio', true), '')))$n$);

-- ---------------------------------------------------------------------------------------------
-- La cuenta de los días: los ganados son como los pagados
-- ---------------------------------------------------------------------------------------------

-- Al mover la fecha de cobro se guarda lo que no haya gastado, también de lo ganado.
select pg_temp.cambiar('public.guardar_pagado(public.ajustes)', $v$from (select g.usuario_id, sum(g.dias)::integer as dias from public.pagos g
          where g.estado = 'confirmado' and g.usuario_id is not null group by g.usuario_id) p$v$,
  $n$from (select q.usuario_id, sum(q.dias)::integer as dias
          from (select g.usuario_id, g.dias from public.pagos g where g.estado = 'confirmado' and g.usuario_id is not null
                union all
                select w.usuario_id, w.dias from privado.premios w where w.sumado_en is not null and w.deshecho_en is null) q group by q.usuario_id) p$n$);
select pg_temp.cambiar('public.apuntar_ajustes(public.ajustes, public.ajustes)',
  $v$select z.usuario_id, 0 from privado.plazos z where z.hecho = 'averia'$v$,
  $n$select z.usuario_id, 0 from privado.plazos z where z.hecho = 'averia'
              union all
              select w.usuario_id, w.dias from privado.premios w where w.sumado_en is not null and w.deshecho_en is null$n$);
select pg_temp.cambiar('public.apuntar_plazo()', $v$z.hecho = 'averia'$v$, $n$z.hecho in ('averia', 'premio')$n$);

-- El que se ganó siendo gratis va a «hasta» y a lo guardado: al quitarlo sale de los dos, y lo que se quite antes que él no lo cambia.
select pg_temp.cambiar('privado.repasar_filas(privado.plazos[], integer, public.tipo_licencia)', 'sobra := quitado.hasta_despues - quitado.hasta_antes;',
  $n$sobra := quitado.hasta_despues - quitado.hasta_antes;
  if quitado.al_guardado then
    guardado_sobra := make_interval(days => quitado.dias);
  end if;$n$);
select pg_temp.cambiar('privado.repasar_filas(privado.plazos[], integer, public.tipo_licencia)', $v$    else
      -- Los mismos días de más$v$, $n$    elsif not s.al_guardado then
      -- Los mismos días de más$n$);

-- Vale para una avería y para un premio.
create or replace function privado.repasar_averia(p_id uuid)
returns table (
  usuario_id uuid, quitado bigint,
  n_orden bigint, n_pago uuid, n_antes timestamptz, n_despues timestamptz, n_guardado interval, n_dias integer, n_tipo public.tipo_licencia,
  de_mas interval, guardado_de_mas interval
)
language sql
stable
set search_path = ''
as $$
  select z.usuario_id, (z.filas[1]).orden, r.*
  from (
    select y.usuario_id, array_agg(y.fila order by y.orden) as filas
    from (
      select x as fila, x.usuario_id, x.orden,
             bool_or(p_id in (x.averia_id, x.premio_id)) over (partition by x.usuario_id order by x.orden) as desde_ahi
      from privado.plazos x
      where x.orden >= coalesce((select min(q.orden) from privado.plazos q where q.averia_id = p_id),
                                (select q.orden from privado.plazos q where q.premio_id = p_id))) y
    where y.desde_ahi group by y.usuario_id) z
  cross join lateral privado.repasar_filas(z.filas, case when (z.filas[1]).hecho = 'premio' then (z.filas[1]).dias else 0 end) r;
$$;

-- ---------------------------------------------------------------------------------------------
-- El descuento
-- ---------------------------------------------------------------------------------------------

-- El % que le toca ahora; vacío = ninguno. Con la función apagada, ninguno en lo que se deba desde entonces. Si hay más de un descuento
-- (niveles, 8H1), aquí se elige el mayor.
-- «Activo»: llegó al mínimo de su mes, contado hasta que vence o hasta hoy.
create function privado.descuento_de(p_usuario uuid)
returns integer
language plpgsql
stable
set search_path = ''
as $$
declare
  v jsonb;
begin
  if not exists (select 1 from public.funciones f where f.clave = 'referidos' and f.encendida) then
    return null;
  end if;
  v := privado.valores_funcion('referidos');
  if (v ->> 'ref_descuento')::integer = 0
     or (select count(*) from public.referidos r where r.invita_id = p_usuario and r.estado = 'cuenta') < (v ->> 'ref_meta_2')::integer
     or not privado.puede_ganar(p_usuario) then
    return null;
  end if;
  return (
    select (v ->> 'ref_descuento')::integer
    from public.licencias l cross join public.ajustes a cross join lateral public.plazo_licencia(l, a) z
    where l.usuario_id = p_usuario
      and (public.llega_al_minimo(p_usuario, z.vence) or z.vence > now() and public.llega_al_minimo(p_usuario, now())));
end;
$$;

create function privado.ver_descuento(p_porciento integer, p_entero numeric)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case when p_porciento is not null then jsonb_build_object('por', 'invitados', 'porciento', p_porciento, 'antes', trim_scale(p_entero)) end;
$$;

-- Lo que pagaría esa persona, con su descuento ya hecho. En pesos enteros y a su favor: se puede pagar y el mensaje del banco trae lo mismo.
create or replace function public.tarifa_de(p_usuario uuid)
returns setof public.tarifas
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  t public.tarifas;
  pct integer;
begin
  select x.* into t from public.licencias l
  join public.tarifas x on case when l.tarifa_id is null then x.general and x.para = 'conductor' else x.id = l.tarifa_id end
  where l.usuario_id = p_usuario;
  if not found then
    return;
  end if;
  pct := privado.descuento_de(p_usuario);
  if pct is not null then
    t.importe := coalesce(nullif(floor(t.importe * (100 - pct) / 100), 0), t.importe);
  end if;
  return next t;
end;
$$;

-- Se copia con lo que debe, y desde ahí no cambia.
select pg_temp.cambiar('privado.esperado_ahora(uuid)', 'e.dias := t.cada_dias;', $n$e.dias := t.cada_dias;
    e.descuento := privado.descuento_de(p_usuario);
    e.importe_entero := (select x.importe from public.tarifas x where x.id = t.id and e.descuento is not null);$n$);
select pg_temp.cambiar('public.esperar_pago(uuid)', 'dias = n.dias, creado_en = n.creado_en',
  'dias = n.dias, creado_en = n.creado_en, descuento = n.descuento, importe_entero = n.importe_entero');
select pg_temp.cambiar('public.esperar_pago(uuid)', '(usuario_id, tarifa_id, nombre, importe, moneda, dias)',
  '(usuario_id, tarifa_id, nombre, importe, moneda, dias, descuento, importe_entero)');
select pg_temp.cambiar('public.esperar_pago(uuid)', 'n.moneda, n.dias)', 'n.moneda, n.dias, n.descuento, n.importe_entero)');

select pg_temp.cambiar('public.mi_pago(boolean, uuid)', $v$'moneda', e.moneda, 'dias', e.dias)$v$,
  $n$'moneda', e.moneda, 'dias', e.dias,
        'descuento', privado.ver_descuento(e.descuento, e.importe_entero))$n$);
select pg_temp.cambiar('public.mi_pago(boolean, uuid)', $v$'moneda', t.moneda, 'dias', t.cada_dias)$v$,
  $n$'moneda', t.moneda, 'dias', t.cada_dias,
          'descuento', privado.ver_descuento(privado.descuento_de(yo), (select x.importe from public.tarifas x where x.id = t.id)))$n$);
select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$'moneda', e.moneda, 'dias', e.dias)$v$,
  $n$'moneda', e.moneda, 'dias', e.dias,
                   'descuento', privado.ver_descuento(e.descuento, e.importe_entero))$n$);

select pg_temp.cambiar('public.control_vista_previa_tarifa(uuid, uuid[], jsonb)', $v$'deben_la_anterior', $v$,
  $n$'con_descuento', nullif(count(*) filter (where x.que is null and privado.descuento_de(x.usuario_id) is not null), 0),
      'deben_la_anterior', $n$);
comment on function public.control_vista_previa_tarifa is
  'Solo admin: a cuántos se les cambiaría la tarifa, cuántos de ellos tienen descuento, entre qué fechas la pagarían por primera vez y qué mensaje verían.';

-- ---------------------------------------------------------------------------------------------
-- Verlos
-- ---------------------------------------------------------------------------------------------

-- en_espera: aún no se le ha sumado. guardado: se le sumó siendo gratis y empieza con el cobro. desde y hasta: entre qué días van.
create function privado.ver_premio(p privado.premios)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p.id, 'dias', p.dias, 'invitados', p.invitados, 'en', date_trunc('second', p.ganado_en),
    'estado', case when p.deshecho_en is not null then 'quitado' when p.sumado_en is null then 'en_espera'
                   when z.al_guardado and coalesce(a.cobro_desde > now(), true) then 'guardado' else 'sumado' end,
    'desde', case when not z.al_guardado then date_trunc('second', z.hasta_despues - make_interval(days => p.dias)) end,
    'hasta', case when not z.al_guardado then date_trunc('second', z.hasta_despues) end,
    'quitado', case when p.deshecho_en is not null then
      jsonb_build_object('en', date_trunc('second', p.deshecho_en), 'por', p.deshecho_por, 'motivo', p.motivo) end))
  from public.ajustes a left join privado.plazos z on z.premio_id = p.id;
$$;

-- Los 20 últimos. Vacío si no tiene.
create function privado.premios_de(p_usuario uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_agg(privado.ver_premio(x) order by x.numero desc)
  from (select * from privado.premios p where p.usuario_id = p_usuario order by p.numero desc limit 20) x;
$$;

-- Para quien invita: qué se gana, cuánto le falta y qué ganó. «faltan» solo si aún puede ganarlo. Con sus invitados y sin «tiene», el
-- descuento vuelve en cuanto llegue al mínimo de su mes.
create function privado.mis_premios(p_usuario uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'gana', jsonb_build_object('meta', f.meta, 'dias', (f.v ->> 'ref_premio_dias')::integer, 'repetir', case when f.repetir then true end,
      'faltan', case when f.repetir or not exists (select 1 from privado.premios p where p.usuario_id = p_usuario)
                  then greatest(0, f.meta - c.sin_premio) end),
    'descuento', case when f.pct > 0 then jsonb_build_object('meta', f.meta_2, 'porciento', f.pct, 'faltan', nullif(greatest(0, f.meta_2 - c.cuentan), 0),
      'tiene', case when privado.descuento_de(p_usuario) is not null then true end) end,
    'premios', (select jsonb_agg(x - 'id' - 'invitados' - 'quitado' order by n) from jsonb_array_elements(privado.premios_de(p_usuario)) with ordinality y(x, n))))
  from (select w.v, (w.v ->> 'ref_meta')::integer as meta, (w.v ->> 'ref_meta_2')::integer as meta_2, (w.v ->> 'ref_descuento')::integer as pct,
               (w.v ->> 'ref_repetir')::boolean as repetir from (select privado.valores_funcion('referidos') as v offset 0) w) f
  cross join (select count(*) as cuentan, count(*) filter (where r.premio_id is null) as sin_premio
              from public.referidos r where r.invita_id = p_usuario and r.estado = 'cuenta') c
  where privado.puede_ganar(p_usuario);
$$;

select pg_temp.cambiar('public.mis_referidos(jsonb)', $v$then date_trunc('second', privado.codigo_hasta(yo)) end);$v$,
  $n$then date_trunc('second', privado.codigo_hasta(yo)) end) || coalesce(privado.mis_premios(yo), '{}');$n$);
comment on function public.mis_referidos is
  'El código propio, cuántos cuentan, quién me invitó, hasta cuándo puedo poner un código, qué se gana y qué gané, y mis invitados, de 20 en 20: primer nombre, estado (apuntado, por_revisar, cuenta o no_cuenta, con su causa) y cuántos viajes le faltan si ya hizo alguno.';

select pg_temp.cambiar('public.control_referidos(jsonb, jsonb)', $v$'cuentan', z.cuentan, 'todos', z.todos)$v$,
  $n$'cuentan', z.cuentan, 'todos', z.todos,
          'premios', (select nullif(count(*), 0) from privado.premios w where w.usuario_id = z.id and w.deshecho_en is null))$n$);
select pg_temp.cambiar('public.control_referidos(jsonb, jsonb)', $v$'cuantos', (select jsonb_build_object('todos',$v$,
  $n$'premios', privado.premios_de(quien), 'descuento', privado.descuento_de(quien),
      'cuantos', (select jsonb_build_object('todos',$n$);
comment on function public.control_referidos is
  'Solo admin: quién ha invitado, cuántos le cuentan y cuántos premios tiene; con {"invita": id}, sus premios, su descuento y sus invitados con su estado, cuántos hay de cada uno y lo que hace falta para decidir o anular.';

select pg_temp.cambiar('public.control_ficha(uuid)', $v$'licencia', public.licencia_para_control(p.id),$v$,
  $n$'licencia', public.licencia_para_control(p.id),
      'premios', privado.premios_de(p.id), 'descuento', privado.descuento_de(p.id),$n$);

-- ---------------------------------------------------------------------------------------------
-- Quitarlos
-- ---------------------------------------------------------------------------------------------

create function public.control_vista_previa_deshacer_premio(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  p privado.premios;
  filas privado.vuelta_averia[];
begin
  perform public.solo_admin();
  select * into p from privado.premios x where x.id = p_id;
  if not found then
    raise exception 'Ese premio ya no consta' using errcode = 'PT404';
  end if;
  filas := array(select x from privado.plan_deshacer(p_id) x);
  return privado.ver_premio(p) || jsonb_strip_nulls(jsonb_build_object(
    'huella', privado.huella_deshacer(filas),
    'vence', date_trunc('second', (filas[1]).antes), 'quedaria', date_trunc('second', (filas[1]).despues), 'para', date_trunc('second', (filas[1]).para),
    'se_pausa', case when (filas[1]).se_pausa then true end));
end;
$$;
comment on function public.control_vista_previa_deshacer_premio is
  'Solo admin: cómo quedaría su plazo sin los días de ese premio. No cambia nada. Para quitarlos hace falta su huella.';

-- Los invitados con los que se ganó siguen gastados: no se vuelve a dar solo.
create function public.control_deshacer_premio(p_id uuid, p_huella text, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
set lock_timeout = '5s'
as $$
declare
  p privado.premios;
  el_motivo text := btrim(p_motivo);
  filas privado.vuelta_averia[];
  r record;
begin
  perform public.solo_admin();
  if (char_length(el_motivo) between 1 and 300) is not true then
    raise exception 'Falta el motivo, hasta 300 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  perform public.turno_de_cobro();
  select * into p from privado.premios x where x.id = p_id;
  if not found then
    raise exception 'Ese premio ya no consta' using errcode = 'PT404';
  end if;
  if p.deshecho_en is not null then
    return privado.ver_premio(p);
  end if;
  perform 1 from public.perfiles x where x.id = p.usuario_id for key share;
  perform 1 from public.licencias l where l.usuario_id = p.usuario_id for update;
  filas := array(select x from privado.plan_deshacer(p_id) x);
  if p.sumado_en is not null and cardinality(filas) = 0 then
    raise exception 'Es de hace mucho: ya no consta cómo estaba su plazo' using errcode = 'PT409', detail = 'antiguo';
  end if;
  if privado.huella_deshacer(filas) is distinct from p_huella then
    raise exception 'Cambió algo desde que lo miraste: vuelve a mirarlo' using errcode = 'PT409', detail = 'cambio';
  end if;

  -- Como control_deshacer_dias(): lo que vino después, como si no se le hubieran dado.
  for r in select y.* from privado.repasar_averia(p_id) y loop
    if r.n_orden = r.quitado then
      delete from privado.plazos x where x.orden = r.quitado;
      continue;
    end if;
    if r.n_pago is not null then
      update public.pagos g set hasta_antes = r.n_antes, hasta_despues = r.n_despues
      where g.id = r.n_pago and (g.hasta_antes, g.hasta_despues) is distinct from (r.n_antes, r.n_despues);
    end if;
    update privado.plazos x set hasta_antes = r.n_antes, hasta_despues = r.n_despues, guardado = r.n_guardado, dias = r.n_dias where x.orden = r.n_orden;
  end loop;
  perform set_config('cobro.plazo', 'si', true), set_config('cobro.premio', format('Se quitaron %s días por invitar: %s', p.dias, el_motivo), true);
  update public.licencias l
     set hasta = f.hasta, guardado = f.guardado, mes_decidido = case when l.mes_decidido = f.antes then f.despues else l.mes_decidido end
  from unnest(filas) f where l.usuario_id = f.usuario_id;
  perform set_config('cobro.plazo', '', true), set_config('cobro.premio', '', true);
  update privado.premios x set deshecho_en = now(), deshecho_por = auth.jwt() ->> 'email', motivo = el_motivo where x.id = p_id returning * into p;
  return privado.ver_premio(p);
end;
$$;
comment on function public.control_deshacer_premio is
  'Solo admin: quita solo los días de ese premio, como se vio en su vista previa y con un motivo. Los pagos y lo demás se quedan. Repetirla no hace nada.';

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian por trozos conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.puede_ganar, privado.ganar_premio, privado.dias_ganados, privado.por_premiar, privado.plan_premios,
  privado.repartir_premios, privado.descuento_de, privado.ver_descuento, privado.ver_premio, privado.premios_de, privado.mis_premios
  from public, anon, authenticated;
revoke execute on function public.control_vista_previa_deshacer_premio, public.control_deshacer_premio from public, anon;
grant execute on function public.control_vista_previa_deshacer_premio, public.control_deshacer_premio to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
