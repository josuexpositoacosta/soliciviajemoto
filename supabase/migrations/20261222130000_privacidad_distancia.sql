-- Privacidad de la posición: con la distancia exacta se deduce dónde está un conductor consultando desde varios
-- puntos, aunque lat y lon salgan redondeadas.

-- 1. conductores_cercanos() es interna: da id y distancia exacta. Solo la usan funciones security definer.
revoke execute on function public.conductores_cercanos from public, anon, authenticated;

comment on function public.conductores_cercanos is
  'INTERNA (sin permiso para la app): id y distancia exacta. Hasta 12 min primero, luego hasta 30; radio 2 → 5 → 10 km.';

-- 2. transportes_en_mapa() lo decide todo con la posición ya redondeada a ~100 m: distancia, radio y orden. Si el
-- radio o el orden usaran la exacta, moviendo el punto de consulta se vería justo cuándo entra o sale alguien.
create or replace function public.transportes_en_mapa(
  p_ubicacion extensions.geography,
  p_ciudad    text,
  p_tipo      public.tipo_transporte default null
)
returns table (
  lat         double precision,
  lon         double precision,
  distancia_m double precision,
  tipo        public.tipo_transporte,
  hace_min    integer
)
language sql
stable
security definer
set search_path = ''
as $$
  with candidatos as (
    select s.g,
           extensions.st_distance(s.g::extensions.geography, p_ubicacion) as d,
           v.tipo,
           p.ubicacion_en
    from public.perfiles p
    join public.vehiculos v on v.conductor_id = p.id
    cross join lateral (
      select extensions.st_snaptogrid(p.ubicacion::extensions.geometry, 0.001) as g
    ) s
    where p.rol = 'conductor'
      and p.disponible
      and p.ciudad = p_ciudad
      and (p_tipo is null or v.tipo = p_tipo)
      and p.ubicacion_en >= now() - interval '30 minutes'
      -- Solo para usar el índice, con margen sobre los 10 km: el redondeo mueve el punto menos de 80 m.
      and extensions.st_dwithin(p.ubicacion, p_ubicacion, 10200)
      and p.id <> (select auth.uid())
      and public.licencia_activa(p.id)
  ),
  radio as (
    select case
      when count(*) filter (where d <= 2000) >= 3 then 2000
      when count(*) filter (where d <= 5000) >= 3 then 5000
      else 10000
    end as m
    from candidatos
  )
  select extensions.st_y(c.g),
         extensions.st_x(c.g),
         round(c.d / 100) * 100,
         c.tipo,
         greatest(0, floor(extract(epoch from (now() - c.ubicacion_en)) / 60))::integer
  from candidatos c, radio
  where c.d <= radio.m
  order by (c.ubicacion_en < now() - interval '12 minutes'), c.d, c.ubicacion_en desc
  limit 20;
$$;

comment on function public.transportes_en_mapa is
  'Transportes libres cerca, sin identificar al conductor. Posición, distancia (a 100 m), radio y orden salen de la posición redondeada a ~100 m.';
