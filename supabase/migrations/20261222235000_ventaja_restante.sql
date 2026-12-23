-- Lo que le queda al conductor elegido para verla él solo (tarea D7): la app enseña la cuenta sin suponer nada.
-- Solo añade la columna ventaja_s; lo demás es igual que en 20261222230000. La app sin ella no enseña la cuenta.
drop function public.solicitudes_cercanas();

-- Vacía si no está disponible, sin licencia o sin posición de los últimos 30 min.
create function public.solicitudes_cercanas()
returns table (
  id            uuid,
  referencia    text,
  destino       text,
  hora_recogida timestamptz,
  nota          text,
  distancia_m   integer,
  caduca_en     timestamptz,
  oferta_id     uuid,
  oferta_estado public.estado_oferta,
  precio        numeric,
  moneda        text,
  llega_min     integer,
  lat           numeric,
  lon           numeric,
  destino_lat   numeric,
  destino_lon   numeric,
  para_ti       boolean,
  ventaja_s     integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.punto_referencia, s.destino_texto, s.hora_recogida, s.nota, d.m, s.caduca_en,
         o.id, o.estado, o.precio, o.moneda, o.llega_min,
         -- Con 4 decimales caben los pasos de la cuadrícula y se mandan menos letras.
         round(extensions.st_y(a.recogida)::numeric, 4), round(extensions.st_x(a.recogida)::numeric, 4),
         round(extensions.st_y(a.destino)::numeric, 4), round(extensions.st_x(a.destino)::numeric, 4),
         pp.conductor_id is not null,
         -- Lo que queda, no la hora: el reloj del teléfono puede ir mal. Hacia abajo, para no prometer de más.
         case when pp.hasta is not null then greatest(0, floor(extract(epoch from pp.hasta - now())))::integer end
  from public.perfiles yo
  join public.vehiculos v on v.conductor_id = yo.id
  join public.solicitudes s
    on s.estado = 'abierta'
   and s.caduca_en > now()
   and s.ciudad = yo.ciudad
   and (s.tipo is null or s.tipo = v.tipo)
   and s.cliente_id <> yo.id
   -- Solo para usar el índice. El margen cubre los redondeos (menos de 300 m): si decidiera el punto exacto, moverse por
   -- el borde lo descubriría. El límite de 10 km se mira con la distancia aproximada.
   and extensions.st_dwithin(s.origen, yo.ubicacion, 10500)
  cross join lateral (select public.distancia_aproximada(s.origen, yo.ubicacion) as m) d
  -- El destino también va redondeado: puede ser la casa del cliente.
  cross join lateral (
    select public.punto_aproximado(s.origen)::extensions.geometry as recogida,
           public.punto_aproximado(s.destino)::extensions.geometry as destino
  ) a
  left join lateral (
    select x.* from public.ofertas x
    where x.solicitud_id = s.id and x.conductor_id = yo.id and x.estado <> 'retirada'
    order by x.creada_en desc
    limit 1
  ) o on true
  left join public.pedidos_preferidos pp on pp.solicitud_id = s.id and pp.conductor_id = yo.id
  where yo.id = (select auth.uid())
    and yo.rol = 'conductor'
    and yo.disponible
    and yo.ubicacion_en >= now() - interval '30 minutes'
    and public.licencia_activa(yo.id)
    and d.m <= 10000
    -- El minuto de ventaja de otro conductor.
    and not exists (
      select 1 from public.pedidos_preferidos x
      where x.solicitud_id = s.id and x.conductor_id <> yo.id and x.hasta > now()
    )
  order by pp.conductor_id is null, d.m, s.creada_en
  limit 30;
$$;

comment on function public.solicitudes_cercanas is
  'Solicitudes abiertas de la ciudad y el transporte del conductor, hasta 10 km, con recogida y destino redondeados a ~150 m y su última oferta; primero las que le eligieron a él (para_ti), con los segundos de ventaja que le quedan (ventaja_s). Máximo 30.';

revoke execute on function public.solicitudes_cercanas from public, anon;
grant execute on function public.solicitudes_cercanas to authenticated;
