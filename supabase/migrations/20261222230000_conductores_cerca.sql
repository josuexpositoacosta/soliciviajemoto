-- Conductores cerca, con y sin internet (tarea D1): ficha pública, búsqueda, conductor preferido y «Mis conductores».
-- Reglas y decisiones del usuario: docs/13-conductores-cerca.md. Contrato: docs/03-datos.md, «Conductores cerca (ola 2c)».
--
-- Privacidad: solo sale el nombre de quien activó su ficha. Teléfono y chapa no salen de ninguna de estas funciones, salvo
-- el teléfono en mis_conductores(), que exige un viaje terminado juntos. Las tablas nuevas llevan ids de cuentas ajenas: la
-- app no las lee (de fichas_publicas, cada conductor solo la suya).
--
-- Errores, como en 20261222180000_solicitudes_ofertas.sql: PT404 no existe o no es tuyo · PT409 el estado o un tope no lo
-- permite · 23514 dato no válido o regla sin cumplir · 42501 falta entrar.

-- Parecido entre nombres («yunier peres» → «Yunior Pérez»). Sin índice: se compara dentro de una ciudad.
create extension if not exists pg_trgm with schema extensions;

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

-- Tener fila es tener la ficha activa: apagada de fábrica, también para los que ya existen. Al apagarla se borra, y al volver
-- a activarla nace otro identificador: el que guardaron los teléfonos deja de servir y no enlaza con el nuevo.
create table public.fichas_publicas (
  conductor_id uuid primary key references public.perfiles (id) on delete cascade,
  id           text not null unique,
  activada_en  timestamptz not null default now()
);
comment on table public.fichas_publicas is
  'Conductores que aceptan enseñar nombre, tipo, marca y color, y que los encuentren por nombre, teléfono o chapa.';
comment on column public.fichas_publicas.id is
  '72 bits al azar en 12 letras: no se puede adivinar, no es el de la cuenta y viaja en cada consulta del mapa.';

create table public.pedidos_preferidos (
  solicitud_id uuid primary key references public.solicitudes (id) on delete cascade,
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  hasta        timestamptz not null
);
comment on table public.pedidos_preferidos is
  'El conductor que eligió el cliente y hasta cuándo ve solo él la solicitud. Aparte de solicitudes, que el cliente sí lee.';
create index pedidos_preferidos_conductor_idx on public.pedidos_preferidos (conductor_id);

create table public.conductores_guardados (
  id           uuid primary key default gen_random_uuid(),
  cliente_id   uuid not null references public.perfiles (id) on delete cascade,
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  guardado_en  timestamptz not null default now(),
  unique (cliente_id, conductor_id)
);
comment on table public.conductores_guardados is '«Mis conductores» de cada cliente. Se borra con cualquiera de las dos cuentas.';
create index conductores_guardados_conductor_idx on public.conductores_guardados (conductor_id);

create table public.busquedas_conductor (
  usuario_id uuid primary key references public.perfiles (id) on delete cascade,
  momentos   timestamptz[] not null
);
comment on table public.busquedas_conductor is
  'Cuándo buscó cada usuario en la última hora, para el tope. Qué buscó no se guarda.';

alter table public.perfiles add column guardable boolean not null default true;
comment on column public.perfiles.guardable is
  'false: el conductor no quiere estar en «Mis conductores» de nadie. Se cambia con permitir_guardarme().';

alter table public.fichas_publicas enable row level security;
alter table public.pedidos_preferidos enable row level security;
alter table public.conductores_guardados enable row level security;
alter table public.busquedas_conductor enable row level security;
revoke all on
  public.fichas_publicas, public.pedidos_preferidos, public.conductores_guardados, public.busquedas_conductor
from anon, authenticated;

grant select on public.fichas_publicas to authenticated;
create policy "el conductor ve su ficha" on public.fichas_publicas
  for select to authenticated
  using (conductor_id = (select auth.uid()));

-- ---------------------------------------------------------------------------------------------
-- Ficha pública
-- ---------------------------------------------------------------------------------------------

create function public.activar_ficha(p_activa boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  la_ficha text;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_activa is null then
    raise exception 'Falta decir si se activa' using errcode = 'check_violation';
  end if;
  if not p_activa then
    delete from public.fichas_publicas f where f.conductor_id = yo;
    return null;
  end if;

  -- «for share»: si a la vez pasa a cliente, quitar_ficha() la borra después.
  perform 1 from public.perfiles p
  where p.id = yo and p.rol = 'conductor' and exists (select 1 from public.vehiculos v where v.conductor_id = yo)
  for share;
  if not found then
    raise exception 'La ficha es para conductores con su transporte registrado' using errcode = 'check_violation';
  end if;
  -- 9 bytes al azar de un UUID, sin los que llevan la versión: 12 letras que no hay que escapar en una dirección.
  insert into public.fichas_publicas (conductor_id, id)
  select yo, translate(encode(substring(u.b from 1 for 6) || substring(u.b from 14 for 3), 'base64'), '+/', '-_')
  from (select uuid_send(gen_random_uuid()) as b) u
  on conflict (conductor_id) do nothing;
  select f.id into la_ficha from public.fichas_publicas f where f.conductor_id = yo;
  return la_ficha;
end;
$$;

comment on function public.activar_ficha is
  'Activa (devuelve el identificador) o apaga (vacío) la ficha pública propia. Repetirla no cambia nada.';

-- Quien deja de ser conductor pierde la ficha: si vuelve, está apagada como para todos.
create function public.quitar_ficha() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.fichas_publicas f where f.conductor_id = new.id;
  return null;
end;
$$;

create trigger perfiles_quitar_ficha
after update of rol on public.perfiles
for each row when (new.rol <> 'conductor')
execute function public.quitar_ficha();

-- «Disponible» es lo mismo que en el mapa: con posición de los últimos 30 min.
create function public.fichas(p_ids text[])
returns table (
  id         text,
  nombre     text,
  tipo       public.tipo_transporte,
  marca      text,
  color      text,
  disponible boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  if auth.uid() is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if cardinality(p_ids) > 60 then
    raise exception 'Como mucho 60 fichas cada vez' using errcode = 'check_violation';
  end if;
  return query
    select f.id, p.nombre, v.tipo, v.marca, v.color,
           p.disponible and coalesce(p.ubicacion_en >= now() - interval '30 minutes', false)
    from public.fichas_publicas f
    join public.perfiles p on p.id = f.conductor_id
    join public.vehiculos v on v.conductor_id = f.conductor_id
    where f.id = any (p_ids) and p.rol = 'conductor' and public.licencia_activa(p.id);
end;
$$;

comment on function public.fichas is
  'Las fichas activas de p_ids (máximo 60). La que no sale ya no vale: el teléfono debe borrarla.';

-- ---------------------------------------------------------------------------------------------
-- Transportes en el mapa: la ficha y, para filtrar en el teléfono, todo hasta 10 km
-- ---------------------------------------------------------------------------------------------

-- Cambian los parámetros y las columnas: hay que borrarla y crearla. Sin p_radio hace lo de siempre (2 → 5 → 10 km, 20 filas);
-- con él trae todos los que haya dentro (hasta 10 km), con un tope de 60 filas: 6,4 KB de JSON, 1,4 KB comprimidos.
-- Posición, distancia, radio y orden siguen saliendo de la posición redondeada a ~100 m.
drop function public.transportes_en_mapa(extensions.geography, text, public.tipo_transporte);

create function public.transportes_en_mapa(
  p_ubicacion extensions.geography,
  p_ciudad    text,
  p_tipo      public.tipo_transporte default null,
  p_radio     integer default null
)
returns table (
  lat         double precision,
  lon         double precision,
  distancia_m double precision,
  tipo        public.tipo_transporte,
  hace_min    integer,
  ficha       text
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
           p.ubicacion_en,
           f.id as ficha
    from public.perfiles p
    join public.vehiculos v on v.conductor_id = p.id
    left join public.fichas_publicas f on f.conductor_id = p.id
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
      when p_radio is not null then least(p_radio, 10000)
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
         greatest(0, floor(extract(epoch from (now() - c.ubicacion_en)) / 60))::integer,
         c.ficha
  from candidatos c, radio
  where c.d <= radio.m
  order by (c.ubicacion_en < now() - interval '12 minutes'), c.d, c.ubicacion_en desc
  limit case when p_radio is null then 20 else 60 end;
$$;

comment on function public.transportes_en_mapa is
  'Transportes libres cerca; «ficha» solo la llevan los que la activaron. Todo sale de la posición redondeada a ~100 m.';

-- ---------------------------------------------------------------------------------------------
-- Buscar un conductor
-- ---------------------------------------------------------------------------------------------

create function public.nombre_normal(p_texto text)
returns text
language sql
immutable
set search_path = ''
as $$
  -- Separa cada letra de su tilde y quita las tildes (la ñ queda en n).
  select lower(regexp_replace(normalize(p_texto, NFKD), '[\u0300-\u036f]', '', 'g'));
$$;

-- Solo cifras, sin el 53 de Cuba (con +, con 00 o sin nada). Sus números tienen 8: «53123456» se queda entero.
create function public.telefono_normal(p_texto text)
returns text
language sql
immutable
set search_path = ''
as $$
  select regexp_replace(regexp_replace(p_texto, '[^0-9]', '', 'g'), '^(00)?53([0-9]{8})$', '\2');
$$;

create function public.chapa_normal(p_texto text)
returns text
language sql
immutable
set search_path = ''
as $$
  select upper(regexp_replace(p_texto, '[^A-Za-z0-9]', '', 'g'));
$$;

-- Devuelve UN jsonb y no filas a propósito. PostgREST deshace la transacción, y con ella la cuenta del tope, si se le pide una
-- fila sola y la función da otro número: con filas, cada búsqueda sin resultado saldría gratis y aun así diría «no está».
-- Con un único valor siempre hay «una fila». La app recibe la misma lista. Queda un resquicio sin daño: quien ACIERTA puede
-- provocar un error que no cuenta y que enseña un dato de esa ficha, que es pública. Los fallos cuentan siempre.
create function public.buscar_conductor(p_texto text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  texto text := trim(p_texto);
  la_chapa text;
  el_telefono text;
  palabras text[];
  mi_ciudad text;
  encontrados jsonb;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if (char_length(texto) between 3 and 60) is not true then
    raise exception 'Escribe de 3 a 60 letras o números' using errcode = 'check_violation';
  end if;
  -- Una licencia es un teléfono: con otra cuenta en el mismo no se empieza otra vez.
  if not public.licencia_activa(yo) then
    raise exception 'Tu licencia no está activa: no puedes buscar' using errcode = 'check_violation';
  end if;

  -- 30 en los últimos 60 min, no por hora de reloj. Las simultáneas esperan aquí, de una en una.
  insert into public.busquedas_conductor as b (usuario_id, momentos) values (yo, array[now()])
  on conflict (usuario_id) do update
    set momentos = array(select m from unnest(b.momentos) m where m > now() - interval '1 hour') || now()
    where (select count(*) from unnest(b.momentos) m where m > now() - interval '1 hour') < 30;
  if not found then
    raise exception 'Has buscado muchas veces: espera un rato' using errcode = 'PT409';
  end if;

  select p.ciudad into mi_ciudad from public.perfiles p where p.id = yo;
  -- Con alguna cifra es un teléfono o una chapa; si no, un nombre.
  if texto ~ '[0-9]' then
    la_chapa := public.chapa_normal(texto);
    el_telefono := case when texto ~ '^[-+0-9 ().]+$' then public.telefono_normal(texto) end;
  else
    palabras := regexp_split_to_array(public.nombre_normal(texto), '\s+');
  end if;

  -- Se empieza siempre por las fichas activas: quien no la activó no se llega a mirar, así que tarda y responde igual que si
  -- no existiera. Por eso no hay índice de teléfonos ni de chapas.
  with activas as materialized (
    select f.id, f.conductor_id from public.fichas_publicas f
  ),
  parecidos as (
    select a.id, p.id as conductor_id, p.nombre, v.tipo, v.marca, v.color,
           p.disponible and coalesce(p.ubicacion_en >= now() - interval '30 minutes', false) as disponible,
           case
             -- Enteros y exactos. No se dice cuál de los dos coincidió.
             when la_chapa is not null then
               (public.chapa_normal(v.chapa) = la_chapa or public.telefono_normal(p.telefono) = el_telefono)::integer
             -- Palabra por palabra: así da igual el orden, y dos con una falta cada una siguen pareciéndose.
             when p.ciudad = mi_ciudad then
               (select avg(extensions.word_similarity(w, n.nombre))
                from unnest(palabras) w, (select public.nombre_normal(p.nombre) as nombre) n)
           end as parecido
    from activas a
    join public.perfiles p on p.id = a.conductor_id
    join public.vehiculos v on v.conductor_id = a.conductor_id
    where p.rol = 'conductor' and p.id <> yo
  ),
  mejores as (
    select * from parecidos x
    -- 0,55 deja pasar una letra cambiada en un nombre corto («yunier») y no «Juana» al buscar «Ana».
    where x.parecido >= 0.55 and public.licencia_activa(x.conductor_id)
    order by x.parecido desc, x.disponible desc, x.nombre, x.id
    limit 10
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'nombre', m.nombre, 'tipo', m.tipo, 'marca', m.marca, 'color', m.color, 'disponible', m.disponible
         ) order by m.parecido desc, m.disponible desc, m.nombre, m.id), '[]')
    into encontrados
  from mejores m;
  return encontrados;
end;
$$;

comment on function public.buscar_conductor is
  'Fichas activas por nombre parecido (en la ciudad del que busca) o por teléfono o chapa enteros. Máximo 10; 30 búsquedas por hora.';

-- ---------------------------------------------------------------------------------------------
-- Conductor preferido: 1 minuto de ventaja
-- ---------------------------------------------------------------------------------------------

-- La app anterior llama a pedir_viaje() sin p_ficha y no mira la columna nueva.
drop function public.pedir_viaje(
  uuid, double precision, double precision, text, text, text, double precision, double precision, timestamptz,
  public.tipo_transporte, text);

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
  p_nota        text default null,
  p_ficha       text default null
)
returns table (id uuid, caduca_en timestamptz, conductores_cerca integer, preferente_hasta timestamptz)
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
  preferido uuid;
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
      -- Solo al crearla: repetir el envío no cambia al elegido ni alarga su minuto. Tiene que poder verla ahora mismo, con
      -- las mismas condiciones que solicitudes_cercanas(); si no, no se guarda nada y sale para todos.
      if p_ficha is not null then
        insert into public.pedidos_preferidos (solicitud_id, conductor_id, hasta)
        select sol.id, p.id, now() + interval '1 minute'
        from public.fichas_publicas f
        join public.perfiles p on p.id = f.conductor_id
        join public.vehiculos v on v.conductor_id = p.id
        where f.id = p_ficha
          and p.id <> yo
          and p.rol = 'conductor'
          and p.disponible
          and p.ubicacion_en >= now() - interval '30 minutes'
          and p.ciudad = sol.ciudad
          and (sol.tipo is null or sol.tipo = v.tipo)
          and public.licencia_activa(p.id)
          and public.distancia_aproximada(sol.origen, p.ubicacion) <= 10000
        returning conductor_id into preferido;
        if preferido is not null then
          -- Consulta cada 60 s: sin aviso, su minuto podría pasar sin verla.
          perform public.avisar('conductor', preferido, 'pedido', sol.id);
        end if;
      end if;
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
           (select count(*)::integer from public.transportes_en_mapa(sol.origen, sol.ciudad, sol.tipo)),
           (select pp.hasta from public.pedidos_preferidos pp where pp.solicitud_id = sol.id);
end;
$$;

comment on function public.pedir_viaje is
  'Crea la solicitud (caduca a los 30 min). Con p_ficha, ese conductor la ve solo él hasta preferente_hasta; vacío = sale para todos. Repetir con el mismo id devuelve la misma.';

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
  para_ti       boolean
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
         pp.conductor_id is not null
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
  'Solicitudes abiertas de la ciudad y el transporte del conductor, hasta 10 km, con recogida y destino redondeados a ~150 m y su última oferta; primero las que le eligieron a él (para_ti). Máximo 30.';

create or replace function public.enviar_oferta(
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

  -- Mismo mensaje si no existe, ya se cerró, no le corresponde o aún la ve solo el elegido: no se cuenta nada de solicitudes ajenas.
  metros := public.distancia_aproximada(sol.origen, perfil.ubicacion);
  if (sol.estado = 'abierta'
      and sol.caduca_en > now()
      and sol.cliente_id <> yo
      and sol.ciudad = perfil.ciudad
      and (sol.tipo is null or sol.tipo = transporte)
      and metros <= 10000
      and not exists (
        select 1 from public.pedidos_preferidos x
        where x.solicitud_id = sol.id and x.conductor_id <> yo and x.hasta > now()
      )) is not true then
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

-- ---------------------------------------------------------------------------------------------
-- «Mis conductores»
-- ---------------------------------------------------------------------------------------------

-- El cliente no conoce el id de la cuenta del conductor: lo guarda desde un viaje suyo ya terminado.
create function public.guardar_conductor(p_solicitud uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
  guardado uuid;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select * into sol from public.solicitudes s where s.id = p_solicitud and s.cliente_id = yo;
  -- Sin conductor también si borró su cuenta.
  if sol.id is null or (sol.estado = 'completada' and sol.conductor_id is null) then
    raise exception 'No existe ese viaje' using errcode = 'PT404';
  end if;
  if sol.estado <> 'completada' then
    raise exception 'Podrás guardar al conductor cuando termine el viaje' using errcode = 'PT409';
  end if;

  -- «for share»: si a la vez dice que no le guarden, uno espera al otro y no queda guardado.
  perform 1 from public.perfiles p where p.id = sol.conductor_id and p.rol = 'conductor' and p.guardable for share;
  if not found then
    raise exception 'Ese conductor prefiere que no le guarden' using errcode = 'PT409';
  end if;

  select g.id into guardado
  from public.conductores_guardados g where g.cliente_id = yo and g.conductor_id = sol.conductor_id;
  if guardado is not null then
    return guardado;
  end if;
  if (select count(*) from public.conductores_guardados g where g.cliente_id = yo) >= 100 then
    raise exception 'Ya tienes 100 conductores guardados: quita alguno' using errcode = 'PT409';
  end if;
  insert into public.conductores_guardados (cliente_id, conductor_id) values (yo, sol.conductor_id)
  on conflict (cliente_id, conductor_id) do nothing;
  select g.id into guardado
  from public.conductores_guardados g where g.cliente_id = yo and g.conductor_id = sol.conductor_id;
  return guardado;
end;
$$;

comment on function public.guardar_conductor is
  'Guarda en «Mis conductores» al que hizo ese viaje terminado y devuelve el id para quitarlo. Repetirla devuelve el mismo.';

create function public.quitar_conductor(p_id uuid)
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
  delete from public.conductores_guardados g where g.id = p_id and g.cliente_id = yo;
end;
$$;

comment on function public.quitar_conductor is 'Quita a uno de «Mis conductores». Repetirla no hace nada.';

create function public.permitir_guardarme(p_permitir boolean)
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
  if p_permitir is null then
    raise exception 'Falta decir si se permite' using errcode = 'check_violation';
  end if;
  update public.perfiles p set guardable = p_permitir where p.id = yo;
  if not p_permitir then
    delete from public.conductores_guardados g where g.conductor_id = yo;
  end if;
end;
$$;

comment on function public.permitir_guardarme is
  'El conductor sale de «Mis conductores» de todos y nadie puede volver a guardarlo hasta que lo permita.';

-- Sin ficha activa no se dice si está disponible: eso solo lo enseña quien la activó.
create function public.mis_conductores()
returns table (
  id         uuid,
  nombre     text,
  telefono   text,
  tipo       public.tipo_transporte,
  marca      text,
  color      text,
  ficha      text,
  disponible boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select g.id, p.nombre, case when p.telefono_visible then p.telefono end, v.tipo, v.marca, v.color, f.id,
         case when f.id is not null
              then p.disponible and coalesce(p.ubicacion_en >= now() - interval '30 minutes', false) end
  from public.conductores_guardados g
  join public.perfiles p on p.id = g.conductor_id
  join public.vehiculos v on v.conductor_id = g.conductor_id
  left join public.fichas_publicas f on f.conductor_id = g.conductor_id and public.licencia_activa(g.conductor_id)
  where g.cliente_id = (select auth.uid()) and p.rol = 'conductor' and p.guardable
  order by g.guardado_en desc, g.id
  limit 100;
$$;

comment on function public.mis_conductores is
  'Los conductores guardados, el último primero. El teléfono, solo mientras el conductor lo tenga visible.';

-- ---------------------------------------------------------------------------------------------
-- Permisos (enviar_oferta() conserva los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function
  public.quitar_ficha, public.nombre_normal, public.telefono_normal, public.chapa_normal
from public, anon, authenticated;
revoke execute on function
  public.activar_ficha, public.fichas, public.transportes_en_mapa, public.buscar_conductor, public.pedir_viaje,
  public.solicitudes_cercanas, public.guardar_conductor, public.quitar_conductor, public.permitir_guardarme,
  public.mis_conductores
from public, anon;
grant execute on function
  public.activar_ficha, public.fichas, public.transportes_en_mapa, public.buscar_conductor, public.pedir_viaje,
  public.solicitudes_cercanas, public.guardar_conductor, public.quitar_conductor, public.permitir_guardarme,
  public.mis_conductores
to authenticated;
