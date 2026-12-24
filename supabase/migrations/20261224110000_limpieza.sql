-- Limpieza por plazos (4.4). Plazos: docs/07-decisiones.md, «Conservación de datos». Aquí solo lo que allí ya está decidido y nadie limpiaba:
-- pedidos con sus ofertas, 12 meses; eventos de uso, 12 meses, y después solo el total de cada mes.
--
-- Cada pasada borra un lote pequeño en su propia transacción y se repite cada 5 minutos, de madrugada. Si una falla o se corta, la siguiente
-- sigue donde quedó, esa noche o la próxima.
set local lock_timeout = '5s';

create table privado.limpiezas (
  en    timestamptz not null default now(),
  que   text not null check (que in ('viajes', 'eventos')),
  filas integer not null
);
comment on table privado.limpiezas is 'Cada pasada de la limpieza: cuándo y cuántas filas borró. Se olvida a los 30 días.';

create table privado.uso_mensual (
  -- El primer día del mes, en hora de Cuba.
  mes   date not null,
  tipo  public.tipo_evento not null,
  veces bigint not null,
  primary key (mes, tipo)
);
comment on table privado.uso_mensual is
  'Cuántos eventos de uso hubo cada mes, entre todos y sin decir de quién. Solo suma los ya borrados de eventos_uso.';

alter table privado.limpiezas enable row level security;
alter table privado.uso_mensual enable row level security;
revoke all on privado.limpiezas, privado.uso_mensual from public, anon, authenticated;

-- Los 12 meses cuentan desde que entró en el archivo, igual que en viajes_de(): nadie pierde un viaje que aún puede ver. Sus ofertas y el
-- conductor elegido se van con él. «Mis conductores», los contactos y los pagos no dependen del pedido y se quedan.
create function privado.olvidar_viajes(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  borradas integer;
begin
  with viejas as materialized (
    select s.id from public.solicitudes s
    where s.estado <> 'abierta'
      and coalesce(s.cerrada_en, s.recogida_en + interval '12 hours') < now() - interval '12 months'
    limit p_tope
    -- La que alguien esté tocando, en la siguiente.
    for update skip locked
  )
  delete from public.solicitudes s using viejas v where s.id = v.id;
  get diagnostics borradas = row_count;
  delete from privado.limpiezas l where l.en < now() - interval '30 days';
  insert into privado.limpiezas (que, filas) values ('viajes', borradas);
  return borradas;
end;
$$;

-- Se suma y se borra a la vez: ni se pierde ni se cuenta dos veces.
create function privado.olvidar_eventos(p_tope integer default 5000)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  borrados integer;
begin
  with viejos as materialized (
    select e.id from public.eventos_uso e
    where e.momento < now() - interval '12 months'
    order by e.momento
    limit p_tope
    for update skip locked
  ),
  fuera as (
    delete from public.eventos_uso e using viejos v where e.id = v.id
    returning e.tipo, e.momento
  ),
  sumados as (
    insert into privado.uso_mensual as u (mes, tipo, veces)
    select date_trunc('month', f.momento at time zone 'America/Havana')::date, f.tipo, count(*) from fuera f group by 1, 2
    on conflict (mes, tipo) do update set veces = u.veces + excluded.veces
  )
  select count(*) into borrados from fuera;
  insert into privado.limpiezas (que, filas) values ('eventos', borrados);
  return borrados;
end;
$$;

revoke execute on function privado.olvidar_viajes, privado.olvidar_eventos from public, anon, authenticated;

comment on table public.solicitudes is
  'Viajes pedidos. Al cerrarse se archivan, y se borran con sus ofertas a los 12 meses. Solo se escriben con funciones.';
comment on table public.eventos_uso is
  'Registro de uso: arranques, solicitudes, ofertas, aceptaciones y llamadas. Se borran a los 12 meses; queda privado.uso_mensual.';

-- 24 pasadas cada noche (hasta 12.000 pedidos y 120.000 eventos), entre la 1 y las 4 en Cuba, en invierno y en verano. Los minutos no
-- coinciden con los de las tareas del cobro.
select cron.schedule('olvidar-viajes', '1-56/5 6-7 * * *', 'select privado.olvidar_viajes()');
select cron.schedule('olvidar-eventos', '3-58/5 6-7 * * *', 'select privado.olvidar_eventos()');
