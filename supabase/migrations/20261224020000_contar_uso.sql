-- Contar el uso del conductor (G3): viajes acordados y llamadas. Reglas: docs/15-control-cobro-y-ayuda.md, «Contar el uso».
--
-- El teléfono del cliente apunta cada toque en «Llamar» o «SMS» y lo manda en grupo. Un cliente cuenta como mucho una vez al día por
-- conductor, entre viajes y llamadas. El conductor ve lo que se le cuenta, sin saber de quién es cada llamada.

create table public.contactos (
  -- Lo crea el teléfono: repetir el envío no duplica.
  id           uuid not null,
  cliente_id   uuid not null references public.perfiles (id) on delete cascade,
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  medio        text not null check (medio in ('llamada', 'sms')),
  en           timestamptz not null,
  dia          date not null,
  recibido_en  timestamptz not null default now(),
  primary key (cliente_id, id),
  unique (conductor_id, cliente_id, dia)
);

comment on table public.contactos is 'Toques en «Llamar» o «SMS» de un cliente a un conductor. No se sabe si contestó. Se borran a los 13 meses.';
comment on column public.contactos.dia is 'El día de Cuba.';
create index contactos_conductor_en on public.contactos (conductor_id, en);
create index contactos_en on public.contactos (en);

alter table public.contactos enable row level security;
revoke all on public.contactos from anon, authenticated;
grant select on public.contactos to authenticated;
create policy "admin ve los contactos" on public.contactos
  for select to authenticated using ((select public.es_admin()));

-- Cada elemento: {"id": uuid, "medio": "llamada" | "sms", "hace_s": segundos desde el toque} y de dónde salió el teléfono, uno de
-- "viaje" (la solicitud), "guardado" (mis_conductores) o "ficha". hace_s y no la hora: el reloj del teléfono puede ir mal.
-- Lo que no se entiende o ya no existe se salta sin fallar: si no, el teléfono reintentaría ese grupo para siempre.
create function public.registrar_contactos(p_contactos jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if jsonb_typeof(p_contactos) is distinct from 'array' then
    raise exception 'Faltan los contactos' using errcode = 'check_violation';
  end if;
  if jsonb_array_length(p_contactos) > 50 then
    raise exception 'Como mucho 50 contactos cada vez' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'cliente')
     or (select count(*) from public.contactos c where c.cliente_id = yo and c.recibido_en > now() - interval '1 day') >= 50 then
    return;
  end if;

  insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia)
  select x.id, yo, x.conductor, x.medio, x.en, (x.en at time zone 'America/Havana')::date
  from (
    select case when pg_input_is_valid(c ->> 'id', 'uuid') then (c ->> 'id')::uuid end as id,
           c ->> 'medio' as medio,
           case when c ->> 'hace_s' ~ '^-?[0-9]{1,9}$'
             then now() - make_interval(secs => greatest(0, (c ->> 'hace_s')::integer)) end as en,
           case
             when pg_input_is_valid(c ->> 'viaje', 'uuid') then (
               select s.conductor_id from public.solicitudes s where s.id = (c ->> 'viaje')::uuid and s.cliente_id = yo)
             when pg_input_is_valid(c ->> 'guardado', 'uuid') then (
               select g.conductor_id from public.conductores_guardados g
               where g.id = (c ->> 'guardado')::uuid and g.cliente_id = yo)
             else (select f.conductor_id from public.fichas_publicas f where f.id = c ->> 'ficha')
           end as conductor
    from jsonb_array_elements(p_contactos) c
  ) x
  where x.id is not null and x.conductor <> yo and x.medio in ('llamada', 'sms')
    -- Más de una semana sin conexión no se cuenta.
    and x.en > now() - interval '7 days'
  order by x.en
  on conflict do nothing;
end;
$$;

comment on function public.registrar_contactos is
  'El cliente manda, en grupo, sus toques en «Llamar» y «SMS». Repetir el envío no duplica; como mucho uno por conductor y día.';

-- ---------------------------------------------------------------------------------------------
-- Cuánto se le cuenta a un conductor
-- ---------------------------------------------------------------------------------------------

-- Una fila por cliente y día: su viaje, su llamada o las dos cosas cuentan una vez. Un viaje cancelado no cuenta.
create function public.uso_conductor(p_usuario uuid, p_desde timestamptz, p_hasta timestamptz)
returns table (cliente uuid, dia date, viaje boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select x.cliente, x.dia, bool_or(x.viaje)
  from (
    select c.cliente_id as cliente, c.dia, false as viaje
    from public.contactos c
    where c.conductor_id = p_usuario and c.en >= p_desde and c.en < p_hasta
    union all
    select s.cliente_id, (s.recogida_en at time zone 'America/Havana')::date, true
    from public.solicitudes s
    where s.conductor_id = p_usuario and s.estado in ('asignada', 'completada')
      and s.recogida_en >= p_desde and s.recogida_en < p_hasta
  ) x
  group by x.cliente, x.dia;
$$;

-- El que entró con el cobro en marcha y aún no ha pagado nunca tiene su propio mínimo.
create function public.minimo_conductor(l public.licencias, a public.ajustes)
returns integer
language sql
stable
set search_path = ''
as $$
  select case when l.tipo = 'prueba' and l.conductor_desde >= a.cobro_desde then a.minimo_nuevo else a.minimo_mes end;
$$;

-- El mes que se mira son los 30 días antes de vencer.
create or replace function public.llega_al_minimo(p_usuario uuid, p_vence timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select l.sin_prueba and l.tipo = 'prueba'
         or (select count(*) from public.uso_conductor(p_usuario, p_vence - interval '30 days', p_vence))
            >= public.minimo_conductor(l, a)
  from public.licencias l cross join public.ajustes a
  where l.usuario_id = p_usuario;
$$;

-- «Primero gana, luego paga»: a quien vence sin llegar al mínimo, otros 30 días gratis. Quien llegó y no paga se queda como está.
create function public.prorrogar_sin_minimo()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  fin timestamptz;
begin
  for r in
    select l.id, l.usuario_id, z.vence
    from public.licencias l
    join public.perfiles p on p.id = l.usuario_id and p.rol = 'conductor'
    cross join public.ajustes a
    cross join lateral public.plazo_licencia(l, a) z
    where a.cobro_desde <= now() and z.vence <= now() and l.conductor_desde is not null and l.estado <> 'desactivada'
    for update of l skip locked
  loop
    fin := r.vence;
    while fin <= now() and not public.llega_al_minimo(r.usuario_id, fin) loop
      fin := fin + interval '30 days';
    end loop;
    if fin > r.vence then
      update public.licencias l set hasta = fin where l.id = r.id;
    end if;
  end loop;
end;
$$;

select cron.schedule('prorrogar-sin-minimo', '*/10 * * * *', 'select public.prorrogar_sin_minimo()');
select cron.schedule('olvidar-contactos', '41 8 * * *',
  $$delete from public.contactos where en < now() - interval '13 months'$$);

-- Lo que ve el conductor. Sin decir quién llamó.
create function public.mi_uso()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  fin timestamptz;
  minimo integer;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'conductor') then
    raise exception 'La cuenta de uso es para conductores' using errcode = 'check_violation';
  end if;
  -- Cuando se cobra, los 30 días de su plazo; si no, los últimos 30.
  select s.vence, public.minimo_conductor(l, a) into fin, minimo
  from public.licencias l cross join public.ajustes a cross join lateral public.situacion_licencia(yo) s
  where l.usuario_id = yo and a.cobro_desde <= now();
  fin := coalesce(fin, now());
  return jsonb_strip_nulls(jsonb_build_object(
    'desde', fin - interval '30 days',
    'hasta', fin,
    'minimo', minimo,
    'cuenta', (select count(*) from public.uso_conductor(yo, fin - interval '30 days', fin)),
    'dias', (
      select coalesce(jsonb_agg(jsonb_build_object('dia', d.dia, 'viajes', d.viajes, 'llamadas', d.llamadas) order by d.dia desc), '[]')
      from (
        select u.dia, count(*) filter (where u.viaje) as viajes, count(*) filter (where not u.viaje) as llamadas
        from public.uso_conductor(yo, fin - interval '30 days', fin) u group by u.dia
      ) d)));
end;
$$;

comment on function public.mi_uso is
  'Lo que se le cuenta al conductor en su mes: total, mínimo para pagar (si ya se cobra) y cuántos viajes y llamadas cada día.';

revoke execute on function public.uso_conductor, public.minimo_conductor, public.prorrogar_sin_minimo from public, anon, authenticated;
revoke execute on function public.registrar_contactos, public.mi_uso from public, anon;
grant execute on function public.registrar_contactos, public.mi_uso to authenticated;
