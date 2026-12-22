-- Motos libres en el mapa del cliente (P05, tarea 1.5).
-- Solo posiciones aproximadas (rejilla de ~100 m) y la distancia, sin id ni nombre: el cliente ve que hay motos
-- cerca, no quién es ni dónde está exactamente. Los datos del motorista se ven al aceptar un viaje (fase 4).
create function public.motos_en_mapa(
  p_ubicacion extensions.geography,
  p_ciudad    text
)
returns table (lat double precision, lon double precision, distancia_m double precision)
language sql
stable
security definer
set search_path = ''
as $$
  select extensions.st_y(s.g), extensions.st_x(s.g), c.distancia_m
  from public.motoristas_cercanos(p_ubicacion, p_ciudad) c
  join public.perfiles p on p.id = c.motorista_id
  cross join lateral (
    select extensions.st_snaptogrid(p.ubicacion::extensions.geometry, 0.001) as g
  ) s
  where p.id <> (select auth.uid())
  order by c.distancia_m;
$$;

comment on function public.motos_en_mapa is
  'Motos libres cerca, con la posición redondeada a ~100 m y sin identificar al motorista.';

revoke execute on function public.motos_en_mapa from public, anon;
grant execute on function public.motos_en_mapa to authenticated;
