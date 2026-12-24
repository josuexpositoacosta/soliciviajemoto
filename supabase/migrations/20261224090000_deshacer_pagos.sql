-- Deshacer un pago deja el plazo como si nunca se hubiera confirmado. Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Antes se restaban todos sus días aunque ya estuvieran gastados al aplazar el cobro o al alargarle un administrador. Ahora se apunta,
-- por orden, todo lo que mueve el plazo de quien ha pagado, y al deshacer uno se repasa lo que vino después.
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

-- Fuera de «public»: la API no la ve.
create table privado.plazos (
  -- El orden de verdad: todo va de uno en uno (turno_de_cobro) y dos cosas pueden llevar la misma hora.
  orden         bigint generated always as identity primary key,
  usuario_id    uuid not null references public.perfiles (id) on delete cascade,
  -- pago: se confirmó. ajustes: cambió la fecha de cobro, la prueba o el margen. otro: se alargó o lo movió el servidor.
  hecho         text not null check (hecho in ('pago', 'ajustes', 'otro')),
  pago_id       uuid unique references public.pagos (id) on delete cascade,
  en            timestamptz not null default now(),
  -- licencias.hasta antes y después.
  hasta_antes   timestamptz not null,
  hasta_despues timestamptz not null,
  -- Con pago, los que dio; con ajustes, todos los que llevaba pagados.
  dias          integer,
  -- Lo que tenía aparte de «hasta»: el final de la prueba de quien ya estaba, si la había, y lo guardado que se le suma.
  gratis        timestamptz,
  guardado      interval not null,
  margen        interval not null,
  -- Solo con ajustes. desde: si se le guardó lo que no había gastado, desde cuándo se cuenta.
  desde         timestamptz,
  gratis_nuevo  timestamptz,
  margen_nuevo  interval,
  -- Ya se le había dicho su fecha: no se le acorta.
  avisado       boolean not null default false,
  check ((hecho = 'pago') = (pago_id is not null)),
  check ((hecho = 'ajustes') = (margen_nuevo is not null)),
  check ((hecho = 'otro') = (dias is null))
);
comment on table privado.plazos is 'Lo que movió el plazo de quien ha pagado, por orden: con esto se deshace un pago. Se olvida a los 5 años.';
create index plazos_usuario on privado.plazos (usuario_id, orden);
alter table privado.plazos enable row level security;
revoke all on privado.plazos from public, anon, authenticated;

-- El trozo de plazo_licencia() que no es «hasta».
create function public.fin_prueba(l public.licencias, a public.ajustes)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when coalesce(l.conductor_desde, l.desde) < a.cobro_desde
              then a.cobro_desde + make_interval(days => case when l.sin_prueba then 0 else a.dias_prueba end) end;
$$;
revoke execute on function public.fin_prueba from public, anon, authenticated;

-- Al escribir esto no hay ninguno. Si los hubiera al aplicarla, se apuntan; con días ya guardados no se sabe el orden: hay que mirarlo.
do $$
begin
  if exists (select 1 from public.licencias l where l.guardado_en is not null) then
    raise exception 'Hay días guardados de antes: hay que apuntarlos a mano';
  end if;
end $$;
insert into privado.plazos (usuario_id, hecho, pago_id, en, hasta_antes, hasta_despues, dias, gratis, guardado, margen)
select g.usuario_id, 'pago', g.id, g.resuelto_en, g.hasta_antes, g.hasta_despues, g.dias, public.fin_prueba(l, a), '0', make_interval(days => a.dias_margen)
from public.pagos g join public.licencias l on l.usuario_id = g.usuario_id cross join public.ajustes a
where g.estado = 'confirmado' order by g.resuelto_en, g.hasta_despues;

-- Todo lo demás que cambie «hasta», lo haga quien lo haga. Quien no ha pagado no tiene nada que deshacer.
create function public.apuntar_plazo() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if current_setting('cobro.plazo', true) is distinct from 'si'
     and exists (select 1 from public.pagos g where g.usuario_id = new.usuario_id and g.estado = 'confirmado') then
    insert into privado.plazos (usuario_id, hecho, hasta_antes, hasta_despues, gratis, guardado, margen)
    select new.usuario_id, 'otro', old.hasta, new.hasta, public.fin_prueba(new, a), new.guardado, make_interval(days => a.dias_margen)
    from public.ajustes a;
  end if;
  return null;
end;
$$;
revoke execute on function public.apuntar_plazo from public, anon, authenticated;
create trigger licencias_apuntar_plazo after update of hasta on public.licencias
for each row when (old.hasta is distinct from new.hasta) execute function public.apuntar_plazo();

select pg_temp.cambiar('public.confirmar_pago(uuid, integer, boolean)',
  $v$perform set_config('cobro.automatico', case when p_automatico then 'si' else '' end, true);$v$,
  $n$perform set_config('cobro.automatico', case when p_automatico then 'si' else '' end, true);
  perform set_config('cobro.plazo', 'si', true);$n$);
select pg_temp.cambiar('public.confirmar_pago(uuid, integer, boolean)', $v$perform set_config('cobro.automatico', '', true);$v$,
  $n$perform set_config('cobro.automatico', '', true);
  perform set_config('cobro.plazo', '', true);
  insert into privado.plazos (usuario_id, hecho, pago_id, hasta_antes, hasta_despues, dias, gratis, guardado, margen)
  values (g.usuario_id, 'pago', p_id, l.hasta, fin, los_dias, public.fin_prueba(l, a), l.guardado, make_interval(days => a.dias_margen));$n$);

-- Igual que antes; desde cuándo se cuenta lo que queda, en un solo sitio.
create function public.guardar_desde(l public.licencias, viejos public.ajustes)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select greatest(now(), greatest(l.conductor_desde, viejos.cobro_desde)
    + make_interval(days => case when l.sin_prueba then 0 else viejos.dias_prueba end));
$$;
revoke execute on function public.guardar_desde from public, anon, authenticated;

create or replace function public.guardar_pagado(viejos public.ajustes)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.licencias l set guardado = x.queda, guardado_en = now()
  from (
    select o.id, least(make_interval(days => p.dias), greatest(interval '0', z.vence - public.guardar_desde(o, viejos))) as queda
    from (select g.usuario_id, sum(g.dias)::integer as dias from public.pagos g
          where g.estado = 'confirmado' and g.usuario_id is not null group by g.usuario_id) p
    join public.licencias o on o.usuario_id = p.usuario_id
    cross join lateral public.plazo_licencia(o, viejos) z
    where o.conductor_desde is not null
  ) x
  where l.id = x.id;
$$;

-- Cómo estaba cada uno antes de cambiar los ajustes. Lo que le quede en «hasta» se pone al acabar.
create function public.apuntar_ajustes(viejos public.ajustes, nuevos public.ajustes)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into privado.plazos (usuario_id, hecho, hasta_antes, hasta_despues, dias, gratis, guardado, margen, desde, gratis_nuevo, margen_nuevo, avisado)
  select o.usuario_id, 'ajustes', o.hasta, o.hasta, p.dias, public.fin_prueba(o, viejos), o.guardado, make_interval(days => viejos.dias_margen),
         case when viejos.cobro_desde is distinct from nuevos.cobro_desde and viejos.cobro_desde is not null then public.guardar_desde(o, viejos) end,
         public.fin_prueba(o, nuevos), make_interval(days => nuevos.dias_margen),
         coalesce(viejos.cobro_desde - make_interval(days => viejos.dias_aviso_previo) <= now(), false)
  from (select g.usuario_id, sum(g.dias)::integer as dias from public.pagos g
        where g.estado = 'confirmado' and g.usuario_id is not null group by g.usuario_id) p
  join public.licencias o on o.usuario_id = p.usuario_id
  where o.conductor_desde is not null
    and (viejos.cobro_desde, viejos.dias_prueba, viejos.dias_margen) is distinct from (nuevos.cobro_desde, nuevos.dias_prueba, nuevos.dias_margen);
$$;
revoke execute on function public.apuntar_ajustes from public, anon, authenticated;
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)',
  'if viejos.cobro_desde is distinct from nuevos.cobro_desde and viejos.cobro_desde is not null then',
  $n$perform public.apuntar_ajustes(viejos, nuevos);
  perform set_config('cobro.plazo', 'si', true);
  if viejos.cobro_desde is distinct from nuevos.cobro_desde and viejos.cobro_desde is not null then$n$);
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)', $v$    where l.id = x.id;
  end if;
$v$, $n$    where l.id = x.id;
  end if;
  perform set_config('cobro.plazo', '', true);
  -- El último de cada uno es el de ahora: nadie más escribe aquí mientras tanto.
  update privado.plazos p set hasta_despues = l.hasta
  from public.licencias l
  where l.usuario_id = p.usuario_id and p.hecho = 'ajustes' and p.en = now() and p.hasta_despues <> l.hasta
    and p.orden = (select max(o.orden) from privado.plazos o where o.usuario_id = p.usuario_id);
$n$);

-- Quita de la licencia lo que dio este pago, como si no se hubiera confirmado. Repasa por orden lo que vino después, con él y sin él: cada
-- pago empieza donde habría empezado, y de lo guardado y lo alargado queda lo que habría quedado.
create or replace function public.quitar_dias(g public.pagos)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l public.licencias;
  s privado.plazos;
  -- Lo que hay de más por culpa de este pago, en «hasta» y en lo guardado.
  de_mas interval;
  guardado_de_mas interval := '0';
  de_mas_despues interval;
  guardado_de_mas_despues interval;
  vence timestamptz;
  vence_sin timestamptz;
  hasta_sin timestamptz;
  guardado_sin interval;
  -- Quien entró sin prueba y aún no había pagado no tiene margen.
  a_prueba boolean;
  margen_sin interval;
  margen_nuevo_sin interval;
  tipo_sin public.tipo_licencia := g.tipo_antes;
  desde_orden bigint;
begin
  select * into l from public.licencias x where x.usuario_id = g.usuario_id for update;
  if not found then
    return;
  end if;
  select x.orden, x.hasta_despues - x.hasta_antes into desde_orden, de_mas from privado.plazos x where x.pago_id = g.id;
  if not found then
    raise exception 'No consta cómo estaba el plazo antes de este pago' using errcode = 'PT409';
  end if;

  for s in select * from privado.plazos x where x.usuario_id = g.usuario_id and x.orden > desde_orden order by x.orden loop
    hasta_sin := s.hasta_antes - de_mas;
    guardado_sin := s.guardado - guardado_de_mas;
    vence := greatest(s.hasta_antes, s.gratis + s.guardado);
    vence_sin := greatest(hasta_sin, s.gratis + guardado_sin);
    a_prueba := l.sin_prueba and tipo_sin = 'prueba';
    margen_sin := case when a_prueba and s.gratis is null then interval '0' else s.margen end;
    de_mas_despues := de_mas;
    guardado_de_mas_despues := guardado_de_mas;
    if s.hecho = 'pago' then
      de_mas_despues := s.hasta_despues - make_interval(days => s.dias) - case when vence_sin + margen_sin > s.en then vence_sin else s.en end;
      update public.pagos x
         set hasta_antes = hasta_sin, hasta_despues = s.hasta_despues - de_mas_despues, tipo_antes = tipo_sin
       where x.id = s.pago_id;
      tipo_sin := 'suscripcion';
    elsif s.hecho = 'ajustes' then
      -- Lo mismo que guardar_pagado() y, después, lo que control_cambiar_ajustes() hace para no acortar.
      if s.desde is not null then
        guardado_sin := least(make_interval(days => s.dias - g.dias), greatest(interval '0', vence_sin - s.desde));
        guardado_de_mas_despues := least(make_interval(days => s.dias), greatest(interval '0', vence - s.desde)) - guardado_sin;
      end if;
      vence_sin := greatest(hasta_sin, s.gratis + guardado_sin);
      margen_nuevo_sin := case when a_prueba and s.gratis_nuevo is null then interval '0' else s.margen_nuevo end;
      if s.avisado and vence_sin + margen_sin > s.en
         and greatest(hasta_sin, s.gratis_nuevo + guardado_sin) + margen_nuevo_sin < vence_sin + margen_sin then
        hasta_sin := greatest(hasta_sin, vence_sin + margen_sin - case when a_prueba then interval '0' else s.margen_nuevo end);
      end if;
      de_mas_despues := s.hasta_despues - hasta_sin;
    else
      -- Los mismos días de más, desde que vencía o, si ya había vencido, desde ese momento.
      de_mas_despues := greatest(vence, s.en) - greatest(vence_sin, s.en);
    end if;
    update privado.plazos x
       set hasta_antes = s.hasta_antes - de_mas, hasta_despues = s.hasta_despues - de_mas_despues, guardado = s.guardado - guardado_de_mas,
           dias = case when s.hecho = 'ajustes' then s.dias - g.dias else s.dias end
     where x.orden = s.orden;
    de_mas := de_mas_despues;
    guardado_de_mas := guardado_de_mas_despues;
  end loop;

  delete from privado.plazos x where x.orden = desde_orden;
  perform set_config('cobro.plazo', 'si', true);
  update public.licencias x
     set hasta = greatest(x.desde + interval '1 second', x.hasta - de_mas), tipo = case
           when exists (select 1 from public.pagos o where o.usuario_id = x.usuario_id and o.id <> g.id and o.estado = 'confirmado')
             then x.tipo else g.tipo_antes end,
         guardado = greatest(interval '0', x.guardado - guardado_de_mas)
   where x.id = l.id;
  perform set_config('cobro.plazo', '', true);
end;
$$;

select pg_temp.cambiar('public.olvidar_pagos()', '-- A los 5 años queda el número',
  $n$delete from privado.plazos p where p.en < now() - interval '5 years';
  -- A los 5 años queda el número$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
