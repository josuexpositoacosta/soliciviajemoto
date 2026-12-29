-- La hora de Cuba, dentro de abrir_app(). Muchos teléfonos no saben que Cuba sigue con el horario de verano y van una hora atrasados: la
-- app enseña y elige las horas con lo que diga esta base, que es con lo que ya cuenta los días.
--
-- Solo sale a quien manda p_funciones: a las apps que no la entienden no les cambia nada, y la que la manda sin entenderla la ignora.
set local lock_timeout = '5s';

-- La app se fía de esta base. La de pruebas de Actions aún no sabe lo de la prórroga; si a la de verdad le pasa lo mismo, mejor no seguir.
do $$
begin
  if timestamptz '2026-12-29 12:00+00' at time zone 'America/Havana' <> timestamp '2026-12-29 08:00' then
    raise warning 'Esta base no sabe que Cuba sigue con el horario de verano hasta el 7-11-2027: las apps irían una hora atrasadas';
  end if;
end $$;

create function public.hora_cuba_al_telefono()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  -- Primero día a día y, en el que cambia, hora a hora: cuesta menos de 1 ms. De 24 en 24 horas, para que no importe la zona de la sesión.
  with dias as (
    select d.t, m.minutos, lag(m.minutos) over (order by d.t) as antes
    from generate_series(date_trunc('day', now(), 'UTC') - interval '9600 hours', date_trunc('day', now(), 'UTC') + interval '9600 hours',
                         interval '24 hours') d(t),
      lateral (select (extract(epoch from (d.t at time zone 'America/Havana') - (d.t at time zone 'UTC')) / 60)::integer) m(minutos)
  ),
  cambios as (
    select (select min(h.t) from generate_series(x.t - interval '23 hours', x.t, interval '1 hour') h(t)
            where (extract(epoch from (h.t at time zone 'America/Havana') - (h.t at time zone 'UTC')) / 60)::integer = x.minutos) as en,
           x.minutos
    from dias x where x.minutos <> x.antes
  )
  select (select jsonb_build_array(x.minutos) from dias x order by x.t limit 1)
    || coalesce((select jsonb_agg(v.valor order by c.en, v.orden)
                 from cambios c, lateral (values (1, extract(epoch from c.en)::bigint), (2, c.minutos::bigint)) v(orden, valor)), '[]');
$$;
comment on function public.hora_cuba_al_telefono is
  'La hora de Cuba en 400 días hacia atrás y hacia delante: los minutos respecto a UTC y, detrás, cada cambio (cuándo, en segundos, y los minutos desde entonces). [-300, 1772946000, -240].';
revoke execute on function public.hora_cuba_al_telefono from public, anon;
grant execute on function public.hora_cuba_al_telefono to authenticated;

-- Se cambia una línea de la que hay, sin copiarla entera. Si no es la esperada, falla y no se aplica nada.
do $$
declare
  f constant regprocedure := 'public.abrir_app(text, text, text, text, bigint)';
  cuerpo text := pg_get_functiondef(f);
  viejo constant text := $v$'novedades', public.mis_novedades(p_novedad, 'viajes')$v$;
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception 'En % no está una sola vez: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, viejo || $n$,
    'hora_cuba', case when p_funciones is not null then public.hora_cuba_al_telefono() end$n$);
end $$;
