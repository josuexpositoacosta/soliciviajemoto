-- Pedidos y ofertas (tareas 3.1, 3.2, 3.6 y 4.1, más viaje_actual, terminar_viaje y cancelar_viaje).
-- Contrato: docs/03-datos.md, «Pedidos y ofertas (ola 2)».
--
-- Privacidad: hasta que el cliente acepta, nadie obtiene teléfono, chapa, id ni posición exacta del otro. Por eso las
-- tablas solo dejan leer lo propio, y lo del otro sale por funciones que devuelven columnas contadas.
--
-- Bloqueos: toda función que cambia una solicitud o sus ofertas bloquea PRIMERO la fila de la solicitud; solo
-- aceptar_oferta() bloquea además al conductor, y siempre DESPUÉS. Con ese orden fijo no hay asignación doble ni
-- bloqueos cruzados.
--
-- Errores para la app (código → HTTP): PT404 no existe o no es tuyo · PT409 el estado ya no lo permite ·
-- 23514 dato no válido o regla sin cumplir · 42501 falta entrar.

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

create type public.estado_solicitud as enum ('abierta', 'asignada', 'caducada', 'cancelada', 'completada');
create type public.estado_oferta as enum ('enviada', 'aceptada', 'rechazada', 'retirada');
create type public.parte_viaje as enum ('cliente', 'conductor');

create table public.solicitudes (
  id                 uuid primary key,
  cliente_id         uuid not null references public.perfiles (id) on delete cascade,
  origen             extensions.geography(point, 4326) not null,
  ciudad             text not null check (char_length(ciudad) between 1 and 120),
  punto_referencia   text check (char_length(punto_referencia) between 1 and 160),
  destino_texto      text check (char_length(destino_texto) between 1 and 160),
  destino            extensions.geography(point, 4326),
  hora_recogida      timestamptz,
  tipo               public.tipo_transporte,
  nota               text check (char_length(nota) between 1 and 200),
  estado             public.estado_solicitud not null default 'abierta',
  creada_en          timestamptz not null default now(),
  caduca_en          timestamptz not null default now() + interval '30 minutes',
  conductor_id       uuid references public.perfiles (id) on delete set null,
  oferta_aceptada_id uuid,
  recogida_en        timestamptz,
  cerrada_en         timestamptz,
  cancelada_por      public.parte_viaje,
  constraint solicitudes_cancelada_por_check check ((estado = 'cancelada') = (cancelada_por is not null))
);

comment on table public.solicitudes is 'Viajes pedidos. No se borran: se cierran. Solo se escriben con funciones.';
comment on column public.solicitudes.id is 'Lo crea el teléfono: repetir el envío no duplica el pedido.';
comment on column public.solicitudes.hora_recogida is 'Vacía = ahora.';
comment on column public.solicitudes.tipo is 'Vacío = cualquier transporte.';
comment on column public.solicitudes.recogida_en is
  'Al aceptar: hora_recogida o, si era «ahora», la de la aceptación. Con ella se comprueba el choque de 45 min.';

create table public.ofertas (
  id           uuid primary key,
  solicitud_id uuid not null references public.solicitudes (id) on delete cascade,
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  precio       numeric(10, 2) not null check (precio > 0 and precio <= 10000000),
  moneda       text not null check (moneda ~ '^[A-Z]{3}$'),
  llega_min    smallint check (llega_min between 0 and 240),
  distancia_m  integer not null check (distancia_m >= 0),
  estado       public.estado_oferta not null default 'enviada',
  creada_en    timestamptz not null default clock_timestamp()
);

comment on table public.ofertas is 'Ofertas de los conductores. Cambiar el precio es retirar una y crear otra.';
comment on column public.ofertas.distancia_m is 'Aproximada: entre posiciones redondeadas y a 100 m.';

alter table public.solicitudes
  add constraint solicitudes_oferta_aceptada_id_fkey
  foreign key (oferta_aceptada_id) references public.ofertas (id) on delete set null;

-- Una abierta por cliente y una enviada por conductor y solicitud.
create unique index solicitudes_una_abierta_idx on public.solicitudes (cliente_id) where estado = 'abierta';
create unique index ofertas_una_enviada_idx on public.ofertas (solicitud_id, conductor_id) where estado = 'enviada';

create index solicitudes_origen_idx on public.solicitudes using gist (origen) where estado = 'abierta';
create index solicitudes_caduca_idx on public.solicitudes (caduca_en) where estado = 'abierta';
create index solicitudes_cliente_idx on public.solicitudes (cliente_id, creada_en desc);
create index solicitudes_conductor_idx on public.solicitudes (conductor_id, recogida_en);
create index solicitudes_oferta_aceptada_idx on public.solicitudes (oferta_aceptada_id);
create index ofertas_solicitud_idx on public.ofertas (solicitud_id, conductor_id);
create index ofertas_conductor_idx on public.ofertas (conductor_id, creada_en desc);

-- ---------------------------------------------------------------------------------------------
-- Seguridad: leer solo lo propio y no escribir nada
-- ---------------------------------------------------------------------------------------------

alter table public.solicitudes enable row level security;
alter table public.ofertas enable row level security;

revoke all on public.solicitudes, public.ofertas from anon, authenticated;
grant select on public.solicitudes, public.ofertas to authenticated;

-- El conductor NO lee solicitudes (llevan el punto exacto y el id del cliente): usa solicitudes_cercanas() y
-- viaje_actual().
create policy "el cliente ve sus solicitudes" on public.solicitudes
  for select to authenticated
  using (cliente_id = (select auth.uid()));

create policy "admin ve todas las solicitudes" on public.solicitudes
  for select to authenticated
  using ((select public.es_admin()));

-- El cliente NO lee ofertas (llevan el id del conductor): usa ofertas_recibidas().
create policy "el conductor ve sus ofertas" on public.ofertas
  for select to authenticated
  using (conductor_id = (select auth.uid()));

create policy "admin ve todas las ofertas" on public.ofertas
  for select to authenticated
  using ((select public.es_admin()));

-- ---------------------------------------------------------------------------------------------
-- Realtime: avisos mínimos, cada uno en su canal
-- ---------------------------------------------------------------------------------------------

-- Las tablas NO se publican en supabase_realtime: mandarían filas enteras. El servidor manda {"solicitud": "<id>"} (Realtime
-- añade un «id» del mensaje) por un canal privado, y la app pide entonces lo que haya cambiado:
--   canal «cliente:<id>»    evento «ofertas»  llegó, cambió o se retiró una oferta → ofertas_recibidas()
--                           evento «viaje»    el conductor canceló el viaje        → leer su solicitud
--   canal «conductor:<id>»  evento «viaje»    aceptaron su oferta, o el cliente canceló → viaje_actual()
-- A los conductores rechazados no se les avisa, para gastar menos datos: lo ven al refrescar.
--
-- La app se suscribe solo con la pantalla que lo necesita delante y se da de baja al salir:
--   final canal = supabase.channel('cliente:$miId', opts: const RealtimeChannelConfig(private: true));
--   canal.onBroadcast(event: 'ofertas', callback: (_) => recargarOfertas()).subscribe();
--   … supabase.removeChannel(canal);
-- Los avisos perdidos sin conexión no se repiten: al suscribirse o reconectar hay que volver a consultar.
-- Con private: true, Realtime comprueba estas políticas al entrar: nadie escucha el canal de otro. No hay política de
-- insert, así que la app no puede mandar avisos.
create policy "escuchar el propio canal de cliente" on realtime.messages
  for select to authenticated
  using (
    extension = 'broadcast'
    and (select realtime.topic()) = 'cliente:' || (select auth.uid())::text
  );

create policy "escuchar el propio canal de conductor" on realtime.messages
  for select to authenticated
  using (
    extension = 'broadcast'
    and (select realtime.topic()) = 'conductor:' || (select auth.uid())::text
  );

-- ---------------------------------------------------------------------------------------------
-- Funciones internas (sin permiso para la app)
-- ---------------------------------------------------------------------------------------------

-- Metros entre dos posiciones ya redondeadas a ~100 m, y a 100 m. Con la exacta se podría deducir el punto del otro
-- consultando desde varios sitios.
create function public.distancia_aproximada(p_a extensions.geography, p_b extensions.geography)
returns integer
language sql
immutable
set search_path = ''
as $$
  select (round(extensions.st_distance(
    extensions.st_snaptogrid(p_a::extensions.geometry, 0.001)::extensions.geography,
    extensions.st_snaptogrid(p_b::extensions.geometry, 0.001)::extensions.geography
  ) / 100) * 100)::integer;
$$;

-- Un aviso que falla no deshace la operación: se queda en un WARNING y la app lo verá al consultar.
create function public.avisar(p_parte public.parte_viaje, p_usuario uuid, p_evento text, p_solicitud uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
  perform realtime.send(
    jsonb_build_object('solicitud', p_solicitud), p_evento, p_parte::text || ':' || p_usuario::text, true);
exception when others then
  raise warning 'No se pudo mandar el aviso «%»: %', p_evento, sqlerrm;
end;
$$;

-- Marca las abiertas que ya pasaron de caduca_en (todas o las de un cliente). Las que otro está cambiando se saltan.
create function public.caducar_solicitudes(p_cliente uuid default null)
returns integer
language sql
security definer
set search_path = ''
as $$
  with vencidas as (
    select s.id from public.solicitudes s
    where s.estado = 'abierta' and s.caduca_en <= now() and (p_cliente is null or s.cliente_id = p_cliente)
    for update skip locked
  ),
  cerradas as (
    update public.solicitudes s set estado = 'caducada', cerrada_en = s.caduca_en
    from vencidas v where s.id = v.id
    returning s.id
  ),
  rechazadas as (
    update public.ofertas o set estado = 'rechazada'
    from cerradas c where o.solicitud_id = c.id and o.estado = 'enviada'
  )
  select count(*)::integer from cerradas;
$$;

-- Lo que ve cada parte de un viaje asignado. Sin ids de personas. La chapa y el transporte solo van al cliente.
create type public.viaje as (
  id            uuid,
  estado        public.estado_solicitud,
  soy_conductor boolean,
  nombre        text,
  telefono      text,
  tipo          public.tipo_transporte,
  marca         text,
  color         text,
  chapa         text,
  precio        numeric,
  moneda        text,
  llega_min     integer,
  recogida_en   timestamptz,
  lat           double precision,
  lon           double precision,
  referencia    text,
  destino       text,
  destino_lat   double precision,
  destino_lon   double precision,
  nota          text
);

create function public.datos_de_viaje(p_usuario uuid, p_solicitud uuid default null)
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
         s.nota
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

revoke execute on function
  public.distancia_aproximada, public.avisar, public.caducar_solicitudes, public.datos_de_viaje
from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Cliente: pedir
-- ---------------------------------------------------------------------------------------------

create function public.pedir_viaje(
  p_id          uuid,
  p_lat         double precision,
  p_lon         double precision,
  p_ciudad      text,
  p_referencia  text default null,
  p_destino     text default null,
  p_destino_lat double precision default null,
  p_destino_lon double precision default null,
  p_hora        timestamptz default null,
  p_tipo        public.tipo_transporte default null,
  p_nota        text default null
)
returns table (id uuid, caduca_en timestamptz, conductores_cerca integer)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
  punto extensions.geography;
  punto_destino extensions.geography;
  la_ciudad text := trim(p_ciudad);
  referencia text := nullif(trim(p_referencia), '');
  destino text := nullif(trim(p_destino), '');
  nota text := nullif(trim(p_nota), '');
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_id is null then
    raise exception 'Falta el identificador del pedido' using errcode = 'check_violation';
  end if;

  select * into sol from public.solicitudes s where s.id = p_id;

  if sol.id is null then
    if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'cliente') then
      raise exception 'Solo los clientes piden viajes' using errcode = 'check_violation';
    end if;
    if not public.licencia_activa(yo) then
      raise exception 'Tu licencia no está activa: no puedes pedir viajes' using errcode = 'check_violation';
    end if;
    -- «is not true» rechaza también los vacíos.
    if (p_lat between -90 and 90 and p_lon between -180 and 180) is not true then
      raise exception 'Posición de recogida fuera de rango' using errcode = 'check_violation';
    end if;
    if (p_destino_lat is null) <> (p_destino_lon is null)
       or not coalesce(p_destino_lat between -90 and 90 and p_destino_lon between -180 and 180, true) then
      raise exception 'Posición de destino fuera de rango' using errcode = 'check_violation';
    end if;
    if (char_length(la_ciudad) between 1 and 120) is not true then
      raise exception 'Falta la ciudad' using errcode = 'check_violation';
    end if;
    if char_length(referencia) > 160 or char_length(destino) > 160 or char_length(nota) > 200 then
      raise exception 'Texto demasiado largo: referencia y destino hasta 160 letras, nota hasta 200'
        using errcode = 'check_violation';
    end if;
    if p_hora < now() - interval '15 minutes' or p_hora > now() + interval '7 days' then
      raise exception 'La hora de recogida va desde ahora hasta 7 días' using errcode = 'check_violation';
    end if;

    perform public.caducar_solicitudes(yo);

    if (select count(*) from public.solicitudes s
        where s.cliente_id = yo and s.creada_en > now() - interval '1 hour') >= 10 then
      raise exception 'Has pedido muchos viajes seguidos: espera un rato' using errcode = 'PT409';
    end if;

    punto := extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography;
    if p_destino_lat is not null then
      punto_destino :=
        extensions.st_setsrid(extensions.st_makepoint(p_destino_lon, p_destino_lat), 4326)::extensions.geography;
    end if;

    -- Si a la vez llega el mismo envío u otro pedido del mismo cliente, espera a que acabe y no inserta.
    insert into public.solicitudes
      (id, cliente_id, origen, ciudad, punto_referencia, destino_texto, destino, hora_recogida, tipo, nota)
    values
      (p_id, yo, punto, la_ciudad, referencia, destino, punto_destino,
       case when p_hora > now() then p_hora end, p_tipo, nota)
    on conflict do nothing
    returning * into sol;

    if sol.id is not null then
      insert into public.eventos_uso (usuario_id, tipo, ubicacion) values (yo, 'solicitud', punto);
    else
      select * into sol from public.solicitudes s where s.id = p_id;
      if sol.id is null then
        raise exception 'Ya tienes un viaje pedido: cancélalo antes de pedir otro' using errcode = 'PT409';
      end if;
    end if;
  end if;

  if sol.cliente_id <> yo then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409';
  end if;

  return query
    select sol.id, sol.caduca_en,
           (select count(*)::integer from public.transportes_en_mapa(sol.origen, sol.ciudad, sol.tipo));
end;
$$;

comment on function public.pedir_viaje is
  'Crea la solicitud (caduca a los 30 min). Repetir con el mismo id devuelve la misma.';

-- ---------------------------------------------------------------------------------------------
-- Conductor: ver solicitudes y ofertar
-- ---------------------------------------------------------------------------------------------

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
  llega_min     integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.punto_referencia, s.destino_texto, s.hora_recogida, s.nota, d.m, s.caduca_en,
         o.id, o.estado, o.precio, o.moneda, o.llega_min
  from public.perfiles yo
  join public.vehiculos v on v.conductor_id = yo.id
  join public.solicitudes s
    on s.estado = 'abierta'
   and s.caduca_en > now()
   and s.ciudad = yo.ciudad
   and (s.tipo is null or s.tipo = v.tipo)
   and s.cliente_id <> yo.id
   -- Solo para usar el índice, con margen: el límite de 10 km se mira con la distancia aproximada.
   and extensions.st_dwithin(s.origen, yo.ubicacion, 10200)
  cross join lateral (select public.distancia_aproximada(s.origen, yo.ubicacion) as m) d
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
  'Solicitudes abiertas de la ciudad y el transporte del conductor, hasta 10 km, con su última oferta. Máximo 30.';

-- Cambiar el precio va con un id nuevo: la anterior queda retirada. Así el cliente nunca acepta un precio que no vio.
create function public.enviar_oferta(
  p_id        uuid,
  p_solicitud uuid,
  p_precio    numeric,
  p_moneda    text,
  p_llega_min integer default null
)
returns table (id uuid, estado public.estado_oferta)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  yo uuid := auth.uid();
  perfil public.perfiles;
  transporte public.tipo_transporte;
  sol public.solicitudes;
  ofe public.ofertas;
  el_precio numeric := round(p_precio, 2);
  la_moneda text := upper(trim(p_moneda));
  metros integer;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_id is null then
    raise exception 'Falta el identificador de la oferta' using errcode = 'check_violation';
  end if;

  select * into sol from public.solicitudes s where s.id = p_solicitud for update;
  select * into ofe from public.ofertas o where o.id = p_id;

  if ofe.id is not null then
    if ofe.conductor_id <> yo or ofe.solicitud_id is distinct from p_solicitud then
      raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409';
    end if;
    if (ofe.precio, ofe.moneda, ofe.llega_min::integer) is distinct from (el_precio, la_moneda, p_llega_min) then
      raise exception 'Para cambiar la oferta hace falta un identificador nuevo' using errcode = 'PT409';
    end if;
    return query select ofe.id, ofe.estado;
    return;
  end if;

  if (el_precio > 0 and el_precio <= 10000000) is not true then
    raise exception 'El precio tiene que ser mayor que 0 y como mucho 10 000 000' using errcode = 'check_violation';
  end if;
  if (la_moneda ~ '^[A-Z]{3}$') is not true then
    raise exception 'La moneda son tres letras, por ejemplo CUP' using errcode = 'check_violation';
  end if;
  if p_llega_min not between 0 and 240 then
    raise exception 'Los minutos de llegada van de 0 a 240' using errcode = 'check_violation';
  end if;

  if not public.licencia_activa(yo) then
    raise exception 'Tu licencia no está activa: no puedes ofertar' using errcode = 'check_violation';
  end if;
  select * into perfil from public.perfiles p where p.id = yo;
  select v.tipo into transporte from public.vehiculos v where v.conductor_id = yo;
  if (perfil.rol = 'conductor' and perfil.disponible) is not true then
    raise exception 'Ponte disponible para ofertar' using errcode = 'check_violation';
  end if;
  if (perfil.ubicacion_en >= now() - interval '30 minutes') is not true then
    raise exception 'Hace falta tu ubicación reciente para ofertar' using errcode = 'check_violation';
  end if;

  -- Mismo mensaje si no existe, ya se cerró o no le corresponde: no se cuenta nada de solicitudes ajenas.
  metros := public.distancia_aproximada(sol.origen, perfil.ubicacion);
  if (sol.estado = 'abierta'
      and sol.caduca_en > now()
      and sol.cliente_id <> yo
      and sol.ciudad = perfil.ciudad
      and (sol.tipo is null or sol.tipo = transporte)
      and metros <= 10000) is not true then
    raise exception 'Esa solicitud ya no está disponible' using errcode = 'PT404';
  end if;

  if (select count(*) from public.ofertas o where o.solicitud_id = sol.id and o.conductor_id = yo) >= 10 then
    raise exception 'Ya has cambiado muchas veces tu oferta para este viaje' using errcode = 'PT409';
  end if;

  update public.ofertas o set estado = 'retirada'
  where o.solicitud_id = sol.id and o.conductor_id = yo and o.estado = 'enviada';

  insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, llega_min, distancia_m)
  values (p_id, sol.id, yo, el_precio, la_moneda, p_llega_min, metros)
  on conflict (id) do nothing
  returning * into ofe;
  if ofe.id is null then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409';
  end if;

  insert into public.eventos_uso (usuario_id, tipo, ubicacion) values (yo, 'oferta', perfil.ubicacion);
  perform public.avisar('cliente', sol.cliente_id, 'ofertas', sol.id);

  return query select ofe.id, ofe.estado;
end;
$$;

comment on function public.enviar_oferta is
  'Envía una oferta; con un id nuevo sustituye a la anterior. Repetir con el mismo id y datos devuelve la misma.';

create function public.retirar_oferta(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  la_solicitud uuid;
  el_cliente uuid;
  el_estado public.estado_oferta;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;

  select o.solicitud_id into la_solicitud from public.ofertas o where o.id = p_id and o.conductor_id = yo;
  if la_solicitud is null then
    raise exception 'No existe esa oferta' using errcode = 'PT404';
  end if;

  select s.cliente_id into el_cliente from public.solicitudes s where s.id = la_solicitud for update;
  select o.estado into el_estado from public.ofertas o where o.id = p_id;

  if el_estado = 'aceptada' then
    raise exception 'El cliente ya aceptó esta oferta' using errcode = 'PT409';
  elsif el_estado = 'enviada' then
    update public.ofertas o set estado = 'retirada' where o.id = p_id;
    perform public.avisar('cliente', el_cliente, 'ofertas', la_solicitud);
  end if;
end;
$$;

comment on function public.retirar_oferta is 'Retira la oferta propia si no está aceptada. Repetirla no hace nada.';

-- ---------------------------------------------------------------------------------------------
-- Cliente: ver, aceptar y rechazar ofertas
-- ---------------------------------------------------------------------------------------------

-- Sin teléfono, chapa ni id del conductor. Vacía si la solicitud no es suya o ya no está abierta.
create function public.ofertas_recibidas(p_solicitud uuid)
returns table (
  id          uuid,
  precio      numeric,
  moneda      text,
  llega_min   integer,
  distancia_m integer,
  nombre      text,
  tipo        public.tipo_transporte,
  marca       text,
  color       text
)
language sql
stable
security definer
set search_path = ''
as $$
  select o.id, o.precio, o.moneda, o.llega_min, o.distancia_m, p.nombre, v.tipo, v.marca, v.color
  from public.solicitudes s
  join public.ofertas o on o.solicitud_id = s.id and o.estado = 'enviada'
  join public.perfiles p on p.id = o.conductor_id
  join public.vehiculos v on v.conductor_id = o.conductor_id
  where s.id = p_solicitud
    and s.cliente_id = (select auth.uid())
    and s.estado = 'abierta'
    and s.caduca_en > now()
    and p.rol = 'conductor'
    and public.licencia_activa(p.id)
  order by o.distancia_m, o.creada_en
  limit 30;
$$;

comment on function public.ofertas_recibidas is
  'Ofertas vigentes de una solicitud propia, por cercanía, sin teléfono ni chapa. Máximo 30.';

-- Devuelve el viaje con los datos cruzados, para ahorrar la llamada a viaje_actual().
create function public.aceptar_oferta(p_id uuid)
returns setof public.viaje
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
  ofe public.ofertas;
  conductor public.perfiles;
  recogida timestamptz;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;

  -- 1.º la solicitud. Con ella bloqueada, sus ofertas no cambian: se leen después para verlas al día.
  select s.* into sol
  from public.solicitudes s
  where s.cliente_id = yo and s.id = (select o.solicitud_id from public.ofertas o where o.id = p_id)
  for update;
  if sol.id is null then
    raise exception 'No existe esa oferta' using errcode = 'PT404';
  end if;
  select * into ofe from public.ofertas o where o.id = p_id;

  if sol.oferta_aceptada_id = p_id and sol.estado in ('asignada', 'completada') then
    return query select * from public.datos_de_viaje(yo, sol.id);
    return;
  end if;
  if sol.estado = 'asignada' then
    raise exception 'Ya aceptaste otra oferta para este viaje' using errcode = 'PT409';
  end if;
  if sol.estado <> 'abierta' or sol.caduca_en <= now() then
    raise exception 'La solicitud ya no está abierta: pide otra' using errcode = 'PT409';
  end if;
  if ofe.estado <> 'enviada' then
    raise exception 'Esa oferta ya no está disponible: elige otra' using errcode = 'PT409';
  end if;
  if not public.licencia_activa(yo) then
    raise exception 'Tu licencia no está activa: no puedes aceptar ofertas' using errcode = 'check_violation';
  end if;

  -- 2.º el conductor: dos clientes que lo aceptan a la vez pasan de uno en uno por la regla de los 45 min.
  select * into conductor from public.perfiles p where p.id = ofe.conductor_id for no key update;
  if (conductor.rol = 'conductor' and conductor.telefono_visible and public.licencia_activa(conductor.id))
     is not true then
    raise exception 'Ese conductor ya no puede hacer el viaje: elige otra oferta' using errcode = 'PT409';
  end if;

  recogida := greatest(coalesce(sol.hora_recogida, now()), now());
  if exists (
    select 1 from public.solicitudes s
    where s.conductor_id = conductor.id
      and s.estado = 'asignada'
      and s.recogida_en > recogida - interval '45 minutes'
      and s.recogida_en < recogida + interval '45 minutes'
  ) then
    raise exception 'Ese conductor ya tiene otro viaje a esa hora: elige otra oferta' using errcode = 'PT409';
  end if;

  update public.ofertas o
     set estado = case when o.id = p_id then 'aceptada' else 'rechazada' end::public.estado_oferta
   where o.solicitud_id = sol.id and o.estado = 'enviada';
  update public.solicitudes s
     set estado = 'asignada', conductor_id = conductor.id, oferta_aceptada_id = p_id, recogida_en = recogida
   where s.id = sol.id;
  insert into public.eventos_uso (usuario_id, tipo, ubicacion) values (yo, 'aceptacion', sol.origen);
  perform public.avisar('conductor', conductor.id, 'viaje', sol.id);

  return query select * from public.datos_de_viaje(yo, sol.id);
end;
$$;

comment on function public.aceptar_oferta is
  'Asigna el viaje, rechaza las demás ofertas y devuelve los datos del conductor. Repetirla devuelve lo mismo.';

create function public.rechazar_ofertas(p_solicitud uuid)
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
  update public.ofertas o set estado = 'rechazada' where o.solicitud_id = p_solicitud and o.estado = 'enviada';
end;
$$;

comment on function public.rechazar_ofertas is 'Rechaza las ofertas enviadas; la solicitud sigue abierta.';

create function public.cancelar_solicitud(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_estado public.estado_solicitud;
  el_conductor uuid;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select s.estado, s.conductor_id into el_estado, el_conductor
  from public.solicitudes s where s.id = p_id and s.cliente_id = yo for update;
  if el_estado is null then
    raise exception 'No existe esa solicitud' using errcode = 'PT404';
  end if;
  if el_estado = 'completada' then
    raise exception 'Ese viaje ya terminó' using errcode = 'PT409';
  end if;
  if el_estado in ('abierta', 'asignada') then
    update public.solicitudes s set estado = 'cancelada', cancelada_por = 'cliente', cerrada_en = now()
    where s.id = p_id;
    update public.ofertas o set estado = 'rechazada' where o.solicitud_id = p_id and o.estado = 'enviada';
    if el_estado = 'asignada' and el_conductor is not null then
      perform public.avisar('conductor', el_conductor, 'viaje', p_id);
    end if;
  end if;
end;
$$;

comment on function public.cancelar_solicitud is
  'Cancela una solicitud propia abierta o asignada. Si ya estaba cancelada o caducada no hace nada.';

-- ---------------------------------------------------------------------------------------------
-- Los dos: el viaje asignado
-- ---------------------------------------------------------------------------------------------

create function public.viaje_actual()
returns setof public.viaje
language sql
stable
security definer
set search_path = ''
as $$
  select * from public.datos_de_viaje((select auth.uid()));
$$;

comment on function public.viaje_actual is
  'Viajes asignados propios con los datos cruzados; el primero es el que toca. Vacío si no hay.';

create function public.terminar_viaje(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_estado public.estado_solicitud;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select s.estado into el_estado
  from public.solicitudes s where s.id = p_id and yo in (s.cliente_id, s.conductor_id) for update;
  if el_estado is null then
    raise exception 'No existe ese viaje' using errcode = 'PT404';
  end if;
  if el_estado = 'asignada' then
    update public.solicitudes s set estado = 'completada', cerrada_en = now() where s.id = p_id;
  elsif el_estado <> 'completada' then
    raise exception 'Ese viaje no está asignado' using errcode = 'PT409';
  end if;
end;
$$;

comment on function public.terminar_viaje is 'El cliente o el conductor dan el viaje por hecho. Repetirla no hace nada.';

-- No reabre el pedido: el cliente pide otro.
create function public.cancelar_viaje(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_estado public.estado_solicitud;
  el_cliente uuid;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select s.estado, s.cliente_id into el_estado, el_cliente
  from public.solicitudes s where s.id = p_id and s.conductor_id = yo for update;
  if el_estado is null then
    raise exception 'No existe ese viaje' using errcode = 'PT404';
  end if;
  if el_estado = 'asignada' then
    update public.solicitudes s set estado = 'cancelada', cancelada_por = 'conductor', cerrada_en = now()
    where s.id = p_id;
    perform public.avisar('cliente', el_cliente, 'viaje', p_id);
  elsif el_estado <> 'cancelada' then
    raise exception 'Ese viaje ya terminó' using errcode = 'PT409';
  end if;
end;
$$;

comment on function public.cancelar_viaje is
  'El conductor asignado cancela el viaje. Si ya estaba cancelado (por cualquiera de los dos) no hace nada.';

revoke execute on function
  public.pedir_viaje, public.solicitudes_cercanas, public.enviar_oferta, public.retirar_oferta,
  public.ofertas_recibidas, public.aceptar_oferta, public.rechazar_ofertas, public.cancelar_solicitud,
  public.viaje_actual, public.terminar_viaje, public.cancelar_viaje
from public, anon;
grant execute on function
  public.pedir_viaje, public.solicitudes_cercanas, public.enviar_oferta, public.retirar_oferta,
  public.ofertas_recibidas, public.aceptar_oferta, public.rechazar_ofertas, public.cancelar_solicitud,
  public.viaje_actual, public.terminar_viaje, public.cancelar_viaje
to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3.6 · Caducidad cada 5 minutos
-- ---------------------------------------------------------------------------------------------

-- Las funciones ya miran caduca_en al leer: la tarea solo deja el estado al día para el archivo y la app Admin.
create extension if not exists pg_cron;

select cron.schedule('caducar-solicitudes', '*/5 * * * *', 'select public.caducar_solicitudes()');
