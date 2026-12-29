-- Domicilios (8C1): pedirlo, verlo, ofertar y aceptar. Reglas: docs/17-ola-8.md, «2 · Domicilio». Entregar, el código, el archivo y el borrado de
-- los datos de quien recibe van en la 8C2.
--
-- Un domicilio es una solicitud más: mismas ofertas, caducidad, licencia, topes y bloqueos (20261222180000). «domicilios» guarda solo lo que
-- un viaje no tiene.
--
-- Las apps instaladas no lo entienden: a quien abrió por última vez con una de ellas no le sale en ninguna lista ni le llega un aviso. Cuenta
-- la versión y no si está encendida, porque apagarla no corta los que ya están en marcha.
--
-- Sigue sin desde_version, y por tanto no se puede encender: hasta la 8C2 no hay cómo entregarlo.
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

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

alter table public.solicitudes add column es_domicilio boolean not null default false;
comment on column public.solicitudes.es_domicilio is 'No viaja el cliente: se lleva algo. Sus datos, en domicilios. Qué es, en «nota».';
create index solicitudes_domicilio_idx on public.solicitudes (estado) where es_domicilio and estado in ('abierta', 'asignada');

alter table public.perfiles add column acepta_domicilios boolean not null default true;
comment on column public.perfiles.acepta_domicilios is 'El conductor quiere ver domicilios. Se cambia con acepto_domicilios().';

create table public.domicilios (
  solicitud_id    uuid primary key references public.solicitudes (id) on delete cascade,
  tipo            text not null,
  icono           text not null,
  tamano          text not null,
  cerca           text check (char_length(cerca) between 1 and 60),
  recibe_nombre   text check (char_length(recibe_nombre) between 1 and 60),
  recibe_telefono text check (recibe_telefono ~ '^\+?[0-9 ]{6,20}$'),
  cobro           integer check (cobro > 0),
  paga            text not null check (paga in ('manda', 'recibe'))
);
comment on table public.domicilios is 'Lo que un domicilio tiene de más que un viaje, una fila por solicitud. Nadie la lee directamente.';
comment on column public.domicilios.tipo is 'El nombre que tenía al pedirlo, como icono y tamano: cambiar los ajustes no lo toca.';
comment on column public.domicilios.cerca is 'La calle o el sitio de la entrega, sin el número: lo que se enseña antes de aceptar.';
comment on column public.domicilios.recibe_nombre is 'Con su teléfono: solo para quien lo pide y para el conductor aceptado. Vacíos cuando se borran.';
comment on column public.domicilios.cobro is 'CUP que el conductor cobra al entregar y lleva a quien manda. Vacío = nada.';
comment on column public.domicilios.paga is 'Quién paga el envío: quien lo manda o quien lo recibe.';
alter table public.domicilios enable row level security;
revoke all on public.domicilios from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Quién los entiende y quién los lleva
-- ---------------------------------------------------------------------------------------------

-- Como privado.funcion_vale(), sin mirar si está encendida: para lo que ya está en marcha.
create function privado.entiende_funcion(p_usuario uuid, p_clave text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((
    select public.version_numero(d.version_app) >= public.version_numero(f.desde_version)
    from public.funciones f cross join public.dispositivos d
    where f.clave = p_clave and d.usuario_id = p_usuario
    order by d.ultimo_acceso desc, d.id
    limit 1), false);
$$;

create function privado.exigir_funcion(p_clave text)
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not privado.funcion_vale(auth.uid(), p_clave) then
    raise exception 'Esto ya no está disponible' using errcode = 'PT410', detail = p_clave;
  end if;
end;
$$;
comment on function privado.exigir_funcion is 'PT410 si está apagada o su app no la entiende. Para lo nuevo, no para lo que ya está en marcha.';

create function privado.lleva_domicilios(p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from public.perfiles p where p.id = p_usuario and p.acepta_domicilios)
     and privado.entiende_funcion(p_usuario, 'domicilio');
$$;

-- Para la política de solicitudes, que corre con los permisos de quien consulta.
create function public.veo_domicilios()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select privado.entiende_funcion((select auth.uid()), 'domicilio');
$$;
comment on function public.veo_domicilios is 'Si la app con la que abrí por última vez entiende los domicilios.';

-- p_todo: también de quién recibe. Solo para quien lo pide y para el conductor aceptado.
create function privado.datos_domicilio(p_solicitud uuid, p_todo boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object('tipo', d.tipo, 'icono', d.icono, 'tamano', d.tamano, 'cobro', d.cobro, 'paga', d.paga)
    || case when p_todo then jsonb_build_object('recibe', d.recibe_nombre, 'telefono', d.recibe_telefono)
            else jsonb_build_object('cerca', d.cerca) end)
  from public.domicilios d where d.solicitud_id = p_solicitud;
$$;

-- Una columna más de «solicitudes» para la app, como conductor_en: …?select=id,estado,domicilio. De la fila que le pasan solo usa el id.
create function public.domicilio(s public.solicitudes)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select privado.datos_domicilio(x.id, true) from public.solicitudes x
  where x.id = s.id and x.es_domicilio and x.cliente_id = (select auth.uid());
$$;
comment on function public.domicilio is 'Lo que se lleva, quién recibe y cuánto se cobra en un domicilio propio. Vacío en un viaje.';

-- ---------------------------------------------------------------------------------------------
-- Pedir
-- ---------------------------------------------------------------------------------------------

-- Los datos del pedido, comprobados. «detail» dice cuál está mal.
create function privado.leer_domicilio(p_id uuid, p_datos jsonb)
returns public.domicilios
language plpgsql
stable
set search_path = ''
as $$
declare
  d public.domicilios;
  ajustes jsonb := privado.valores_funcion('domicilio');
begin
  if jsonb_typeof(p_datos) is distinct from 'object' then
    raise exception 'Faltan los datos del domicilio' using errcode = 'check_violation';
  end if;
  d.solicitud_id := p_id;
  select t ->> 'nombre', t ->> 'icono' into d.tipo, d.icono
  from jsonb_array_elements(ajustes -> 'dom_tipos') t where t ->> 'nombre' = p_datos ->> 'tipo' and (t ->> 'activa')::boolean;
  if d.tipo is null then
    raise exception 'Elige qué se lleva: la lista cambió' using errcode = 'check_violation', detail = 'tipo';
  end if;
  d.tamano := p_datos ->> 'tamano';
  if (ajustes -> 'dom_tamanos' ? d.tamano) is not true then
    raise exception 'Elige cuánto ocupa: la lista cambió' using errcode = 'check_violation', detail = 'tamano';
  end if;
  d.recibe_nombre := btrim(p_datos ->> 'recibe');
  if (char_length(d.recibe_nombre) between 1 and 60) is not true then
    raise exception 'Falta el nombre de quien recibe, hasta 60 letras' using errcode = 'check_violation', detail = 'recibe';
  end if;
  d.recibe_telefono := btrim(p_datos ->> 'telefono');
  if (d.recibe_telefono ~ '^\+?[0-9 ]{6,20}$' and char_length(public.telefono_normal(d.recibe_telefono)) >= 6) is not true then
    raise exception 'El teléfono de quien recibe no es correcto' using errcode = 'check_violation', detail = 'telefono';
  end if;
  if coalesce(p_datos ->> 'cobro', '0') !~ '^[0-9]{1,7}$' then
    raise exception 'Lo que se cobra al entregar va en CUP, sin centavos' using errcode = 'check_violation', detail = 'cobro';
  end if;
  d.cobro := nullif((p_datos ->> 'cobro')::integer, 0);
  if d.cobro > (ajustes ->> 'dom_cobro_max')::integer then
    raise exception 'Lo máximo que se puede cobrar al entregar son % CUP', ajustes ->> 'dom_cobro_max'
      using errcode = 'check_violation', detail = 'cobro';
  end if;
  d.paga := p_datos ->> 'paga';
  if (d.paga in ('manda', 'recibe')) is not true then
    raise exception 'Falta quién paga el envío' using errcode = 'check_violation', detail = 'paga';
  end if;
  d.cerca := nullif(btrim(p_datos ->> 'cerca'), '');
  if char_length(d.cerca) > 60 then
    raise exception 'El sitio aproximado de la entrega, hasta 60 letras' using errcode = 'check_violation', detail = 'cerca';
  end if;
  return d;
end;
$$;

-- Cuántos lo pueden ver ahora mismo, con las condiciones de solicitudes_cercanas(). Hasta 20, como transportes_en_mapa().
create function privado.cuantos_lo_llevan(p_sol public.solicitudes)
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from (
    select 1
    from public.perfiles p join public.vehiculos v on v.conductor_id = p.id
    where p.rol = 'conductor'
      and p.disponible
      and p.ciudad = p_sol.ciudad
      and p.id <> p_sol.cliente_id
      and (p_sol.tipo is null or v.tipo = p_sol.tipo)
      and p.ubicacion_en >= now() - interval '30 minutes'
      and extensions.st_dwithin(p.ubicacion, p_sol.origen, 10500)
      and public.distancia_aproximada(p_sol.origen, p.ubicacion) <= 10000
      and privado.lleva_domicilios(p.id)
      and public.licencia_activa(p.id)
    limit 20) x;
$$;

-- Lo que hacía pedir_viaje(), con el domicilio por dentro: una sola forma de pedir. p_domicilio vacío = un viaje.
create function privado.crear_solicitud(
  p_id          uuid,
  p_lat         double precision,
  p_lon         double precision,
  p_ciudad      text,
  p_referencia  text,
  p_destino     text,
  p_destino_lat double precision,
  p_destino_lon double precision,
  p_hora        timestamptz,
  p_tipo        public.tipo_transporte,
  p_nota        text,
  p_ficha       text,
  p_domicilio   jsonb
)
returns table (id uuid, caduca_en timestamptz, conductores_cerca integer, preferente_hasta timestamptz)
language plpgsql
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
  domi public.domicilios;
  la_otra boolean;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_id is null then
    raise exception 'Falta el identificador del pedido' using errcode = 'check_violation';
  end if;

  select * into sol from public.solicitudes s where s.id = p_id;

  if sol.id is null then
    -- Solo lo nuevo: repetir uno que ya entró contesta igual aunque la acaben de apagar.
    if p_domicilio is not null then
      perform privado.exigir_funcion('domicilio');
    end if;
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

    if p_domicilio is not null then
      if p_destino_lat is null then
        raise exception 'Falta dónde se entrega' using errcode = 'check_violation', detail = 'destino';
      end if;
      domi := privado.leer_domicilio(p_id, p_domicilio);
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
      (id, cliente_id, origen, ciudad, punto_referencia, destino_texto, destino, hora_recogida, tipo, nota, es_domicilio)
    values
      (p_id, yo, punto, la_ciudad, referencia, destino, punto_destino,
       case when p_hora > now() then p_hora end, p_tipo, nota, p_domicilio is not null)
    on conflict do nothing
    returning * into sol;

    if sol.id is not null then
      if sol.es_domicilio then
        insert into public.domicilios select domi.*;
      end if;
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
          and (not sol.es_domicilio or privado.lleva_domicilios(p.id))
        returning conductor_id into preferido;
        if preferido is not null then
          -- Consulta cada 60 s: sin aviso, su minuto podría pasar sin verla.
          perform public.avisar('conductor', preferido, 'pedido', sol.id);
        end if;
      end if;
    else
      select * into sol from public.solicitudes s where s.id = p_id;
      if sol.id is null then
        select s.es_domicilio into la_otra from public.solicitudes s where s.cliente_id = yo and s.estado = 'abierta';
        -- La app antigua enseña el mensaje tal cual: no puede ver ni cancelar lo que le impide pedir.
        raise exception using errcode = 'PT409', message = case
          when la_otra and not privado.entiende_funcion(yo, 'domicilio')
            then 'Tienes un domicilio pedido y esta app no lo entiende: actualízala, o espera a que caduque'
          when la_otra then 'Ya tienes un domicilio pedido: cancélalo antes de pedir otra cosa'
          else 'Ya tienes un viaje pedido: cancélalo antes de pedir otro' end;
      end if;
    end if;
  end if;

  if sol.cliente_id <> yo or sol.es_domicilio <> (p_domicilio is not null) then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409';
  end if;

  return query
    select sol.id, sol.caduca_en,
           case when sol.es_domicilio then privado.cuantos_lo_llevan(sol)
                else (select count(*)::integer from public.transportes_en_mapa(sol.origen, sol.ciudad, sol.tipo)) end,
           (select pp.hasta from public.pedidos_preferidos pp where pp.solicitud_id = sol.id);
end;
$$;

create or replace function public.pedir_viaje(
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
language sql
security definer
set search_path = ''
as $$
  select * from privado.crear_solicitud(p_id, p_lat, p_lon, p_ciudad, p_referencia, p_destino, p_destino_lat, p_destino_lon,
    p_hora, p_tipo, p_nota, p_ficha, null);
$$;

create function public.pedir_domicilio(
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
  p_ficha       text default null,
  p_domicilio   jsonb default null
)
returns table (id uuid, caduca_en timestamptz, conductores_cerca integer, preferente_hasta timestamptz)
language sql
security definer
set search_path = ''
as $$
  -- Sin datos, '{}': que falle por lo que falta y no se quede en un viaje normal.
  select * from privado.crear_solicitud(p_id, p_lat, p_lon, p_ciudad, p_referencia, p_destino, p_destino_lat, p_destino_lon,
    p_hora, p_tipo, p_nota, p_ficha, coalesce(p_domicilio, '{}'));
$$;
comment on function public.pedir_domicilio is
  'Como pedir_viaje(), con lo que se lleva en p_domicilio: tipo, tamano, recibe, telefono, paga (manda o recibe) y, si hay, cobro (CUP) y cerca. El punto de entrega es obligatorio. Repetir con el mismo id devuelve el mismo.';

-- Las listas largas no viajan al abrir la app: se piden al abrir su pantalla.
create function public.domicilio_listas(p_tiene text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  ajustes jsonb := privado.valores_funcion('domicilio');
  listas jsonb;
  la_version text;
begin
  if auth.uid() is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  perform privado.exigir_funcion('domicilio');
  listas := jsonb_build_object(
    'tipos', (select jsonb_agg(t - 'orden' - 'activa' order by (t ->> 'orden')::integer, n)
              from jsonb_array_elements(ajustes -> 'dom_tipos') with ordinality x(t, n) where (t ->> 'activa')::boolean),
    'tamanos', ajustes -> 'dom_tamanos',
    'no_se_lleva', (select coalesce(jsonb_agg(t - 'orden' - 'activa' order by (t ->> 'orden')::integer, n), '[]')
                    from jsonb_array_elements(ajustes -> 'dom_no_se_lleva') with ordinality x(t, n) where (t ->> 'activa')::boolean));
  la_version := left(md5(listas::text), 8);
  return case when la_version is distinct from p_tiene then listas || jsonb_build_object('v', la_version) end;
end;
$$;
comment on function public.domicilio_listas is
  'Tipos, tamaños y lo que no se lleva, con su versión «v». Vacío si el teléfono ya tiene esa versión (p_tiene).';

-- ---------------------------------------------------------------------------------------------
-- El conductor: aceptar domicilios o no, verlos y ofertar
-- ---------------------------------------------------------------------------------------------

create function public.acepto_domicilios(p_acepta boolean)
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
  perform privado.exigir_funcion('domicilio');
  if p_acepta is null then
    raise exception 'Falta decir si los aceptas' using errcode = 'check_violation';
  end if;
  update public.perfiles p set acepta_domicilios = p_acepta where p.id = yo and p.rol = 'conductor';
  if not found then
    raise exception 'Esto es solo para conductores' using errcode = 'check_violation';
  end if;
end;
$$;
comment on function public.acepto_domicilios is
  'El conductor ve domicilios o no. No retira las ofertas que ya mandó ni toca los que lleva. Repetirla no cambia nada.';

drop function public.solicitudes_cercanas();

-- Vacía si no está disponible, sin licencia o sin posición de los últimos 30 min. De un domicilio no sale el texto del destino, que puede ser
-- la dirección de quien recibe: sale «cerca».
create function public.solicitudes_cercanas(p_tras uuid default null)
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
  ventaja_s     integer,
  domicilio     jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.punto_referencia, case when not s.es_domicilio then s.destino_texto end, s.hora_recogida, s.nota, d.m, s.caduca_en,
         o.id, o.estado, case when o.id is not null and o.precio is null and not public.entiende_sin_precio(yo.id) then 0 else o.precio end,
         case when o.id is not null and o.precio is null and not public.entiende_sin_precio(yo.id) then 'A ACORDAR' else o.moneda end,
         o.llega_min,
         -- Con 4 decimales caben los pasos de la cuadrícula y se mandan menos letras.
         round(extensions.st_y(a.recogida)::numeric, 4), round(extensions.st_x(a.recogida)::numeric, 4),
         round(extensions.st_y(a.destino)::numeric, 4), round(extensions.st_x(a.destino)::numeric, 4),
         pp.conductor_id is not null,
         -- Lo que queda, no la hora: el reloj del teléfono puede ir mal. Hacia abajo, para no prometer de más.
         case when pp.hasta is not null then greatest(0, floor(extract(epoch from pp.hasta - now())))::integer end,
         case when s.es_domicilio then privado.datos_domicilio(s.id, false) end
  from public.perfiles yo
  join public.vehiculos v on v.conductor_id = yo.id
  join public.solicitudes s
    on s.estado = 'abierta'
   and s.caduca_en > now()
   and s.ciudad = yo.ciudad
   and (s.tipo is null or s.tipo = v.tipo)
   and s.cliente_id <> yo.id
   and (not s.es_domicilio or (select privado.lleva_domicilios((select auth.uid()))))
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
    -- Lo que sigue a esa fila, esté como esté ahora.
    and (p_tras is null or (pp.conductor_id is null, d.m, s.creada_en, s.id) > (
      select q.conductor_id is null, public.distancia_aproximada(t.origen, yo.ubicacion), t.creada_en, t.id
      from public.solicitudes t
      left join public.pedidos_preferidos q on q.solicitud_id = t.id and q.conductor_id = yo.id
      where t.id = p_tras))
  order by pp.conductor_id is null, d.m, s.creada_en, s.id
  limit case when (select privado.entiende_funcion((select auth.uid()), 'domicilio')) then 20 else 30 end;
$$;
comment on function public.solicitudes_cercanas is
  'Solicitudes abiertas de la ciudad y el transporte del conductor, hasta 10 km, con recogida y destino redondeados a ~150 m y su última oferta; primero las que le eligieron a él (para_ti), con los segundos de ventaja que le quedan (ventaja_s). «domicilio», solo si lo es y él los lleva. De 20 en 20, las que siguen a p_tras; a las apps que no entienden domicilios, 30.';

select pg_temp.cambiar('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'and metros <= 10000',
  $n$and metros <= 10000
      and (not sol.es_domicilio or privado.lleva_domicilios(yo))$n$);

-- ---------------------------------------------------------------------------------------------
-- Ofertas, aceptación y viaje en curso
-- ---------------------------------------------------------------------------------------------

-- El conductor que volvió a una app antigua no podría ver lo que le aceptan.
select pg_temp.cambiar('public.ofertas_recibidas(uuid)', 'and public.licencia_activa(p.id)',
  $n$and public.licencia_activa(p.id)
    and (not s.es_domicilio or privado.entiende_funcion(p.id, 'domicilio'))$n$);
select pg_temp.cambiar('public.ofertas_recibidas(uuid)', 'limit 30',
  'limit (select case when x.es_domicilio then 20 else 30 end from public.solicitudes x where x.id = p_solicitud)');
select pg_temp.cambiar('public.aceptar_oferta(uuid)', 'and public.licencia_activa(conductor.id))',
  $n$and public.licencia_activa(conductor.id)
      and (not sol.es_domicilio or privado.entiende_funcion(conductor.id, 'domicilio')))$n$);

-- aceptar_oferta() y viaje_actual() lo devuelven a través de datos_de_viaje().
alter type public.viaje add attribute domicilio jsonb;
select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 's.nota, s.llegada_en',
  's.nota, s.llegada_en, case when s.es_domicilio then privado.datos_domicilio(s.id, true) end');
select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 'where p_usuario in (s.cliente_id, s.conductor_id)',
  $n$where p_usuario in (s.cliente_id, s.conductor_id)
    and (not s.es_domicilio or (select privado.entiende_funcion(p_usuario, 'domicilio')))$n$);

-- ---------------------------------------------------------------------------------------------
-- Las apps instaladas: ni lo ven ni se les avisa
-- ---------------------------------------------------------------------------------------------

-- La app lee su pedido en curso de la tabla, y abrir_app() también, con estos permisos.
alter policy "el cliente ve sus solicitudes" on public.solicitudes
  using (cliente_id = (select auth.uid()) and (not es_domicilio or (select public.veo_domicilios())));

-- El archivo: mis_viajes() y viaje_contacto().
select pg_temp.cambiar('public.viajes_de(uuid)', 'where p_usuario in (s.cliente_id, s.conductor_id)',
  $n$where p_usuario in (s.cliente_id, s.conductor_id)
    and (not s.es_domicilio or (select privado.entiende_funcion(p_usuario, 'domicilio')))$n$);

select pg_temp.cambiar('public.avisar(public.parte_viaje, uuid, text, uuid)', '  perform realtime.send(',
  $n$  if exists (select 1 from public.solicitudes s where s.id = p_solicitud and s.es_domicilio)
     and not privado.entiende_funcion(p_usuario, 'domicilio') then
    return;
  end if;
  perform realtime.send($n$);
select pg_temp.cambiar('public.enviar_posicion(double precision, double precision)', 'and public.conductor_se_ve(s)',
  $n$and public.conductor_se_ve(s)
      and (not s.es_domicilio or privado.entiende_funcion(s.cliente_id, 'domicilio'))$n$);

-- Vacíos, que es lo normal, no viajan. «acepta_domicilios» solo sale cuando es que no.
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', $v$'llegada_en', s.llegada_en)$v$,
  $n$'llegada_en', s.llegada_en,
             'domicilio', case when s.es_domicilio then public.domicilio(s) end)$n$);
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', $v$'guardable', p.guardable,$v$,
  $n$'guardable', p.guardable, 'acepta_domicilios', nullif(p.acepta_domicilios, true),$n$);

-- ---------------------------------------------------------------------------------------------
-- Control: cuántos hay en marcha, al ir a apagarla
-- ---------------------------------------------------------------------------------------------

-- Uno aceptado hace más de 12 h quedó olvidado, como en el resto de la app.
create function privado.en_marcha_domicilio()
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.solicitudes s
  where s.es_domicilio
    and (s.estado = 'abierta' and s.caduca_en > now() or s.estado = 'asignada' and s.recogida_en > now() - interval '12 hours');
$$;

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se reemplazan conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.entiende_funcion, privado.exigir_funcion, privado.lleva_domicilios, privado.datos_domicilio,
  privado.leer_domicilio, privado.cuantos_lo_llevan, privado.crear_solicitud, privado.en_marcha_domicilio from public, anon, authenticated;
revoke execute on function public.veo_domicilios, public.domicilio, public.pedir_domicilio, public.domicilio_listas, public.acepto_domicilios,
  public.solicitudes_cercanas from public, anon;
grant execute on function public.veo_domicilios, public.domicilio, public.pedir_domicilio, public.domicilio_listas, public.acepto_domicilios,
  public.solicitudes_cercanas to authenticated;
