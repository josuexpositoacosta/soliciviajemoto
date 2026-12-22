-- Día a día del conductor y viaje aceptado (tarea L2): recogida aproximada en el mapa, «Ya llegué», «Mi día» y rechazar
-- solo las ofertas vistas. Contrato: docs/03-datos.md, «Pedidos y ofertas (ola 2)».
--
-- Terminar y cancelar como cliente ya se podía: terminar_viaje() vale para los dos y cancelar_solicitud() cancela también
-- un viaje asignado. Aquí terminar_viaje() solo gana el aviso a la otra parte.
--
-- Bloqueos y códigos de error: como en 20261222180000_solicitudes_ofertas.sql.

-- ---------------------------------------------------------------------------------------------
-- Recogida aproximada
-- ---------------------------------------------------------------------------------------------

-- El punto en una cuadrícula fija de 0,0015° (unos 165 m de norte a sur y 155 m de este a oeste en Cuba). Sin azar: el
-- mismo sitio da siempre el mismo punto, así que repetir la consulta no acerca al exacto.
create function public.punto_aproximado(p_punto extensions.geography)
returns extensions.geography
language sql
immutable
set search_path = ''
as $$
  select extensions.st_snaptogrid(p_punto::extensions.geometry, 0.0015)::extensions.geography;
$$;

-- Hasta ahora redondeaba los dos puntos a ~100 m. Con la recogida a la vista en su cuadrícula, una distancia medida con
-- otra distinta dejaría cruzar las dos y afinar: se mide hasta el MISMO punto que se enseña. La usan
-- solicitudes_cercanas() y enviar_oferta(), que siguen así de acuerdo en la distancia y en el límite de 10 km.
create or replace function public.distancia_aproximada(p_a extensions.geography, p_b extensions.geography)
returns integer
language sql
immutable
set search_path = ''
as $$
  select (round(extensions.st_distance(
    public.punto_aproximado(p_a),
    extensions.st_snaptogrid(p_b::extensions.geometry, 0.001)::extensions.geography
  ) / 100) * 100)::integer;
$$;

comment on function public.distancia_aproximada is
  'Metros, a 100 m, entre la recogida aproximada (p_a) y la posición del conductor redondeada a ~100 m (p_b).';

-- Cambian las columnas que devuelve: hay que borrarla y crearla. La app anterior ignora las nuevas.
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
  destino_lon   numeric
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
         round(extensions.st_y(a.destino)::numeric, 4), round(extensions.st_x(a.destino)::numeric, 4)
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
  where yo.id = (select auth.uid())
    and yo.rol = 'conductor'
    and yo.disponible
    and yo.ubicacion_en >= now() - interval '30 minutes'
    and public.licencia_activa(yo.id)
    and d.m <= 10000
  order by d.m, s.creada_en
  limit 30;
$$;

comment on function public.solicitudes_cercanas is
  'Solicitudes abiertas de la ciudad y el transporte del conductor, hasta 10 km, con recogida y destino redondeados a ~150 m y su última oferta. Máximo 30.';

-- ---------------------------------------------------------------------------------------------
-- «Ya llegué»
-- ---------------------------------------------------------------------------------------------

alter table public.solicitudes add column llegada_en timestamptz;
comment on column public.solicitudes.llegada_en is 'Cuándo dijo el conductor que llegó a la recogida. No cambia.';

-- aceptar_oferta() y viaje_actual() devuelven este tipo a través de datos_de_viaje(): les llega solo.
alter type public.viaje add attribute llegada_en timestamptz;

create or replace function public.datos_de_viaje(p_usuario uuid, p_solicitud uuid default null)
returns setof public.viaje
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.estado, s.conductor_id = p_usuario, otro.nombre,
         case when s.cliente_id = otro.id or otro.telefono_visible then otro.telefono end,
         v.tipo, v.marca, v.color, v.chapa,
         o.precio, o.moneda, o.llega_min, s.recogida_en,
         extensions.st_y(s.origen::extensions.geometry), extensions.st_x(s.origen::extensions.geometry),
         s.punto_referencia, s.destino_texto,
         extensions.st_y(s.destino::extensions.geometry), extensions.st_x(s.destino::extensions.geometry),
         s.nota, s.llegada_en
  from public.solicitudes s
  join public.ofertas o on o.id = s.oferta_aceptada_id
  join public.perfiles otro
    on otro.id = case when s.conductor_id = p_usuario then s.cliente_id else s.conductor_id end
  left join public.vehiculos v on v.conductor_id = s.conductor_id and s.cliente_id = p_usuario
  where p_usuario in (s.cliente_id, s.conductor_id)
    and case when p_solicitud is null then s.estado = 'asignada'
             else s.id = p_solicitud and s.estado in ('asignada', 'completada') end
  -- Primero el que toca antes; los olvidados sin terminar (más de 12 h), al final.
  order by s.recogida_en < now() - interval '12 hours', s.recogida_en
  limit 10;
$$;

create function public.ya_llegue(p_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select * into sol from public.solicitudes s where s.id = p_id and s.conductor_id = yo for update;
  if sol.id is null then
    raise exception 'No existe ese viaje' using errcode = 'PT404';
  end if;
  -- Un reintento: ni cambia la hora ni avisa otra vez.
  if sol.llegada_en is not null and sol.estado in ('asignada', 'completada') then
    return sol.llegada_en;
  end if;
  if sol.estado <> 'asignada' then
    raise exception 'Ese viaje ya no está en curso' using errcode = 'PT409';
  end if;
  -- No se puede deshacer: que un toque sin querer no avise al cliente un día antes.
  if sol.recogida_en > now() + interval '2 hours' then
    raise exception 'Aún falta mucho para la recogida: avisa cuando estés allí' using errcode = 'check_violation';
  end if;

  update public.solicitudes s set llegada_en = now() where s.id = p_id;
  perform public.avisar('cliente', sol.cliente_id, 'viaje', p_id);
  return now();
end;
$$;

comment on function public.ya_llegue is
  'El conductor asignado dice que está en la recogida: guarda la hora y avisa al cliente. Repetirla devuelve la misma hora.';

-- ---------------------------------------------------------------------------------------------
-- Terminar: ahora se entera la otra parte
-- ---------------------------------------------------------------------------------------------

create or replace function public.terminar_viaje(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select * into sol
  from public.solicitudes s where s.id = p_id and yo in (s.cliente_id, s.conductor_id) for update;
  if sol.id is null then
    raise exception 'No existe ese viaje' using errcode = 'PT404';
  end if;
  if sol.estado = 'asignada' then
    update public.solicitudes s set estado = 'completada', cerrada_en = now() where s.id = p_id;
    if sol.conductor_id = yo then
      perform public.avisar('cliente', sol.cliente_id, 'viaje', p_id);
    elsif sol.conductor_id is not null then
      perform public.avisar('conductor', sol.conductor_id, 'viaje', p_id);
    end if;
  elsif sol.estado <> 'completada' then
    raise exception 'Ese viaje no está asignado' using errcode = 'PT409';
  end if;
end;
$$;

comment on function public.terminar_viaje is
  'El cliente o el conductor dan el viaje por hecho y se avisa al otro. Repetirla no hace nada.';

-- ---------------------------------------------------------------------------------------------
-- «Mi día»
-- ---------------------------------------------------------------------------------------------

-- El día y la semana (desde el lunes) son los de Cuba, esté como esté la hora del servidor o del teléfono. Se comparan
-- fechas y no horas: así también cuadran los días de cambio de hora, que en Cuba es a medianoche.
create function public.mi_dia()
returns table (
  moneda        text,
  viajes_hoy    integer,
  ganado_hoy    numeric,
  viajes_semana integer,
  ganado_semana numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  with hoy as (
    select (now() at time zone 'America/Havana')::date as dia
  ),
  hechos as (
    select o.moneda, o.precio, (s.cerrada_en at time zone 'America/Havana')::date as dia
    from public.solicitudes s
    join public.ofertas o on o.id = s.oferta_aceptada_id
    where s.conductor_id = (select auth.uid())
      and s.estado = 'completada'
      and s.cerrada_en > now() - interval '8 days'
  )
  select h.moneda,
         (count(*) filter (where h.dia = hoy.dia))::integer,
         coalesce(sum(h.precio) filter (where h.dia = hoy.dia), 0),
         count(*)::integer,
         sum(h.precio)
  from hechos h
  cross join hoy
  where h.dia >= date_trunc('week', hoy.dia::timestamp)::date
  group by h.moneda
  order by count(*) desc, h.moneda;
$$;

comment on function public.mi_dia is
  'Viajes terminados por el conductor y lo acordado en ellos, hoy y esta semana (hora de Cuba): una fila por moneda. Vacía si no hay.';

-- ---------------------------------------------------------------------------------------------
-- Rechazar solo las ofertas vistas
-- ---------------------------------------------------------------------------------------------

-- Se borra la anterior: con las dos, una llamada solo con p_solicitud sería ambigua. La app anterior la llama igual.
drop function public.rechazar_ofertas(uuid);

create function public.rechazar_ofertas(p_solicitud uuid, p_ofertas uuid[] default null)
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
  perform 1 from public.solicitudes s where s.id = p_solicitud and s.cliente_id = yo for update;
  if not found then
    raise exception 'No existe esa solicitud' using errcode = 'PT404';
  end if;
  update public.ofertas o set estado = 'rechazada'
  where o.solicitud_id = p_solicitud and o.estado = 'enviada' and (p_ofertas is null or o.id = any (p_ofertas));
end;
$$;

comment on function public.rechazar_ofertas is
  'Rechaza las ofertas enviadas de p_ofertas (vacío = todas); la solicitud sigue abierta. Las que no son suyas no cuentan.';

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se reemplazan con «or replace» conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function public.punto_aproximado from public, anon, authenticated;
revoke execute on function
  public.solicitudes_cercanas, public.ya_llegue, public.mi_dia, public.rechazar_ofertas
from public, anon;
grant execute on function
  public.solicitudes_cercanas, public.ya_llegue, public.mi_dia, public.rechazar_ofertas
to authenticated;
