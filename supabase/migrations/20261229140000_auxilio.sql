-- Auxilio entre conductores (8E1): pedir, avisar a los de cerca, «Voy», cerrar, caducar y limpieza. Reglas: docs/17-ola-8.md, «4 · Auxilio».
--
-- Antes de «Voy» solo salen el punto redondeado y qué le pasa; después, el punto exacto y el teléfono, solo entre los dos y hasta terminar.
-- El aviso por el canal lleva solo el id: Realtime guarda los mensajes 3 días, y el punto y la nota se borran antes.
--
-- Apagarla solo impide pedir y apuntarse a ayudar: lo pedido se sigue avisando y termina. Sigue sin desde_version, y por tanto no se puede
-- encender: ninguna app lo entiende todavía.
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

alter table public.perfiles add column quiere_ayudar boolean not null default false;
comment on column public.perfiles.quiere_ayudar is 'El conductor quiere que le avisen si otro pide ayuda cerca. Se cambia con quiero_ayudar().';

create table public.auxilios (
  id           uuid primary key,
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  tipo         text not null,
  icono        text not null,
  nota         text check (char_length(nota) between 1 and 200),
  pago         boolean not null,
  punto        extensions.geography(point, 4326),
  estado       text not null default 'buscando' check (estado in ('buscando', 'en_camino', 'terminado', 'cancelado', 'caducado')),
  avisados     integer not null default 0,
  creado_en    timestamptz not null default now(),
  caduca_en    timestamptz not null,
  ayuda_id     uuid references public.perfiles (id) on delete set null,
  voy_en       timestamptz,
  llegada_en   timestamptz,
  cerrado_en   timestamptz,
  gracias      text check (char_length(gracias) between 1 and 60),
  check ((cerrado_en is null) = (estado in ('buscando', 'en_camino'))),
  check (cerrado_en is not null or punto is not null)
);
comment on table public.auxilios is
  'Ayudas que un conductor pide a otros. Punto, nota y gracias se borran a las 24 h de cerrarse; el resto, a los 90 días. Nadie la lee directamente.';
comment on column public.auxilios.tipo is 'El nombre que tenía al pedirlo, como icono: cambiar los ajustes no lo toca.';
comment on column public.auxilios.pago is 'Paga, a acordar entre los dos. Falso = gratis.';
comment on column public.auxilios.avisados is 'A cuántos se avisó al momento la última vez, hasta 20. Los demás de cerca se enteran al mandar su posición.';
comment on column public.auxilios.caduca_en is 'Buscando, los «aux_min» de cuando se pidió. Con alguien en camino, 4 h desde su «Voy»: si nadie lo cierra, deja de verse dónde está.';
comment on column public.auxilios.ayuda_id is 'Quien dijo «Voy». Vacío si aún nadie, si dijo que no puede o si borró su cuenta.';
alter table public.auxilios enable row level security;
revoke all on public.auxilios from public, anon, authenticated;

-- Uno en marcha por persona. Son pocos: con el primero, enviar_posicion() sabe al momento que no hay ninguno.
create unique index auxilios_en_marcha_idx on public.auxilios (conductor_id) where cerrado_en is null;
create unique index auxilios_ayuda_idx on public.auxilios (ayuda_id) where cerrado_en is null;
create index auxilios_por_dia_idx on public.auxilios (conductor_id, creado_en);
create index auxilios_recientes_idx on public.auxilios (creado_en desc, id desc);
create index auxilios_con_datos_idx on public.auxilios (cerrado_en) where punto is not null;

create table privado.auxilio_no (
  auxilio_id   uuid not null references public.auxilios (id) on delete cascade,
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  primary key (auxilio_id, conductor_id)
);
comment on table privado.auxilio_no is 'Quién dijo «Ahora no» o «No puedo ir»: ese no se le vuelve a avisar. Se borra con el punto.';
alter table privado.auxilio_no enable row level security;
revoke all on privado.auxilio_no from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Quién puede ayudar y a quién
-- ---------------------------------------------------------------------------------------------

-- En pausa no se ayuda. «Sin viaje» es sin uno de ahora, con el mismo margen que al aceptar: el de mañana no cuenta.
create function privado.puede_ayudar(p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
           select 1 from public.perfiles p
           where p.id = p_usuario and p.rol = 'conductor' and p.quiere_ayudar and p.disponible
             and p.ubicacion_en >= now() - interval '30 minutes')
     and not exists (
           select 1 from public.auxilios a
           where a.cerrado_en is null and a.caduca_en > now() and p_usuario in (a.conductor_id, a.ayuda_id))
     and not exists (
           select 1 from public.solicitudes s
           where s.conductor_id = p_usuario and s.estado = 'asignada'
             and s.recogida_en between now() - interval '12 hours' and now() + interval '45 minutes')
     and privado.entiende_funcion(p_usuario, 'auxilio')
     and public.licencia_activa(p_usuario);
$$;

create function privado.metros_auxilio()
returns integer
language sql
stable
set search_path = ''
as $$
  select (privado.valores_funcion('auxilio') ->> 'aux_km')::integer * 1000;
$$;

-- El más cercano de los que puede ver, o ese si se dice cuál. La distancia es la aproximada: con la exacta se podría sacar el punto.
create function privado.auxilio_cerca(p_usuario uuid, p_id uuid default null)
returns uuid
language sql
stable
set search_path = ''
as $$
  select a.id
  from public.auxilios a
  join public.perfiles p on p.id = p_usuario
  -- «offset 0»: que se mida una vez por auxilio, y no una para filtrar y otra para ordenar.
  cross join lateral (select public.distancia_aproximada(a.punto, p.ubicacion) as m offset 0) d
  where a.cerrado_en is null and a.estado = 'buscando' and a.caduca_en > now()
    and (p_id is null or a.id = p_id)
    and (select privado.puede_ayudar(p_usuario))
    and d.m <= (select privado.metros_auxilio())
    and not exists (select 1 from privado.auxilio_no n where n.auxilio_id = a.id and n.conductor_id = p_usuario)
  order by d.m, a.creado_en, a.id
  limit 1;
$$;

-- Al momento, a los 20 más cercanos: no hace falta despertar a una ciudad entera. A los demás les llega al mandar su posición.
create function privado.avisar_auxilio(p_id uuid)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  metros integer := privado.metros_auxilio();
  quien uuid;
  cuantos integer := 0;
begin
  for quien in
    select x.id from (
      select p.id
      from public.perfiles p join public.auxilios a on a.id = p_id
      where p.quiere_ayudar and p.disponible and p.id <> a.conductor_id
        and p.ubicacion_en >= now() - interval '30 minutes'
        -- Solo para usar el índice, con margen para los redondeos. Decide la aproximada.
        and extensions.st_dwithin(p.ubicacion, a.punto, metros + 500)
        and public.distancia_aproximada(a.punto, p.ubicacion) <= metros
        and not exists (select 1 from privado.auxilio_no n where n.auxilio_id = a.id and n.conductor_id = p.id)
      order by extensions.st_distance(p.ubicacion, a.punto)
      -- Para que lo caro se mire en ese orden y solo hasta llegar a 20.
      offset 0) x
    where privado.puede_ayudar(x.id)
    limit 20
  loop
    perform public.avisar('conductor', quien, 'auxilio', p_id);
    cuantos := cuantos + 1;
  end loop;
  update public.auxilios a set avisados = cuantos where a.id = p_id;
  return cuantos;
end;
$$;

-- La posición de quien va, a quien espera, como avisar_posicion(). Sin punto, solo borra la última. Si algo falla, lo demás sigue.
create function privado.posicion_auxilio(p_espera uuid, p_id uuid, p_lat double precision default null, p_lon double precision default null)
returns void
language plpgsql
set search_path = ''
as $$
begin
  delete from realtime.messages m where m.topic = 'conductor:' || p_espera::text and m.event = 'auxilio_posicion';
  if p_lat is not null then
    perform realtime.send(jsonb_build_object('auxilio', p_id, 'lat', round(p_lat::numeric, 5), 'lon', round(p_lon::numeric, 5)),
      'auxilio_posicion', 'conductor:' || p_espera::text, true);
  end if;
exception when others then
  raise warning 'No se pudo mandar la posición: %', sqlerrm;
end;
$$;

-- Lo que ve cada uno. Quien puede ayudar: sin nombre, sin teléfono y con el punto redondeado. Al cerrarse, ni puntos ni teléfonos.
create function privado.ficha_auxilio(p_id uuid, p_usuario uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', a.id, 'soy', r.soy, 'estado', case when a.cerrado_en is null and not r.vivo then 'caducado' else a.estado end,
    'tipo', a.tipo, 'icono', a.icono, 'pago', a.pago, 'nota', case when r.vivo then a.nota end,
    'creado_en', date_trunc('second', a.creado_en),
    'caduca_en', case when r.vivo then date_trunc('second', a.caduca_en) end,
    'llegada_en', date_trunc('second', a.llegada_en),
    'avisados', case when r.vivo and r.soy = 'pide' and a.estado = 'buscando' then a.avisados end,
    'm', case when r.soy = 'cerca' then public.distancia_aproximada(a.punto, yo.ubicacion) end,
    'lat', case when r.vivo then round(extensions.st_y(r.punto::extensions.geometry)::numeric, r.decimales) end,
    'lon', case when r.vivo then round(extensions.st_x(r.punto::extensions.geometry)::numeric, r.decimales) end,
    'gracias', a.gracias,
    'con', case when otro.id is not null then jsonb_build_object(
      'nombre', case when r.soy <> 'cerca' then otro.nombre end,
      'telefono', case when r.vivo and r.soy <> 'cerca' and otro.telefono_visible then otro.telefono end,
      'transporte', v.tipo, 'marca', v.marca, 'color', v.color,
      'chapa', case when r.vivo and r.soy = 'pide' then v.chapa end)
      || case when r.vivo and r.soy = 'pide' and a.llegada_en is null and otro.ubicacion_en >= now() - interval '30 minutes' then
        jsonb_build_object(
          'lat', round(extensions.st_y(otro.ubicacion::extensions.geometry)::numeric, 5),
          'lon', round(extensions.st_x(otro.ubicacion::extensions.geometry)::numeric, 5),
          'hace_s', greatest(0, floor(extract(epoch from now() - otro.ubicacion_en)))::integer)
        else '{}' end end))
  from public.auxilios a
  join public.perfiles yo on yo.id = p_usuario
  cross join lateral (
    select case p_usuario when a.conductor_id then 'pide' when a.ayuda_id then 'ayuda' else 'cerca' end as soy,
           a.cerrado_en is null and a.caduca_en > now() as vivo,
           case when p_usuario in (a.conductor_id, a.ayuda_id) then a.punto else public.punto_aproximado(a.punto) end as punto,
           case when p_usuario in (a.conductor_id, a.ayuda_id) then 5 else 4 end as decimales) r
  left join public.perfiles otro on otro.id = case when r.soy = 'pide' then a.ayuda_id else a.conductor_id end
  left join public.vehiculos v on v.conductor_id = otro.id
  where a.id = p_id;
$$;

-- Los que ya pasaron de su hora (todos o los de una persona). El que otro está cambiando, en la pasada siguiente.
create function privado.caducar_auxilios(p_usuario uuid default null)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  a public.auxilios;
  cuantos integer := 0;
begin
  for a in
    update public.auxilios x set estado = 'caducado', cerrado_en = x.caduca_en
    where x.id in (
      select y.id from public.auxilios y
      where y.cerrado_en is null and y.caduca_en <= now() and (p_usuario is null or p_usuario in (y.conductor_id, y.ayuda_id))
      for update skip locked)
    returning x.*
  loop
    if a.ayuda_id is not null then
      perform privado.posicion_auxilio(a.conductor_id, a.id);
    end if;
    cuantos := cuantos + 1;
  end loop;
  return cuantos;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Pedir
-- ---------------------------------------------------------------------------------------------

create function public.pedir_auxilio(
  p_id   uuid,
  p_tipo text,
  p_nota text,
  p_pago boolean,
  p_lat  double precision,
  p_lon  double precision
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_rol public.rol_usuario;
  a public.auxilios;
  ajustes jsonb := privado.valores_funcion('auxilio');
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_id is null then
    raise exception 'Falta el identificador del pedido' using errcode = 'check_violation';
  end if;
  -- Lo que haga la misma persona a la vez, aquí o en voy(), de uno en uno.
  select p.rol into el_rol from public.perfiles p where p.id = yo for no key update;

  select * into a from public.auxilios x where x.id = p_id;
  if a.id is null then
    -- Solo lo nuevo: repetir uno que ya entró contesta igual aunque la acaben de apagar.
    perform privado.exigir_funcion('auxilio');
    if el_rol is distinct from 'conductor' then
      raise exception 'Esto es solo para conductores' using errcode = 'check_violation', detail = 'rol';
    end if;
    -- En pausa por otra causa sí puede: se quedó tirado igual.
    if exists (select 1 from public.situacion_licencia(yo) s where s.causa = 'bloqueado') then
      raise exception 'Tu cuenta está bloqueada: no puedes pedir ayuda por la app' using errcode = 'check_violation', detail = 'bloqueado';
    end if;
    if (p_lat between -90 and 90 and p_lon between -180 and 180) is not true then
      raise exception 'Falta dónde estás' using errcode = 'check_violation', detail = 'punto';
    end if;
    if p_pago is null then
      raise exception 'Falta decir si pagas o no' using errcode = 'check_violation', detail = 'pago';
    end if;
    a.nota := nullif(btrim(p_nota), '');
    if char_length(a.nota) > 200 then
      raise exception 'El detalle, hasta 200 letras' using errcode = 'check_violation', detail = 'nota';
    end if;
    select t ->> 'nombre', t ->> 'icono' into a.tipo, a.icono
    from jsonb_array_elements(ajustes -> 'aux_tipos') t where t ->> 'nombre' = p_tipo and (t ->> 'activa')::boolean;
    if a.tipo is null then
      raise exception 'Elige qué te pasó: la lista cambió' using errcode = 'check_violation', detail = 'tipo';
    end if;

    perform privado.caducar_auxilios(yo);
    if exists (select 1 from public.auxilios x where x.ayuda_id = yo and x.cerrado_en is null) then
      raise exception 'Vas a ayudar a otro: avísale primero que no puedes ir' using errcode = 'PT409', detail = 'ayudando';
    end if;
    if exists (select 1 from public.auxilios x where x.conductor_id = yo and x.cerrado_en is null) then
      raise exception 'Ya tienes una ayuda pedida' using errcode = 'PT409', detail = 'en_marcha';
    end if;
    if (select count(*) from public.auxilios x
        where x.conductor_id = yo and x.creado_en >= date_trunc('day', now(), 'America/Havana')) >= (ajustes ->> 'aux_dia')::integer then
      raise exception 'Ya pediste ayuda % veces hoy', ajustes ->> 'aux_dia' using errcode = 'PT409', detail = 'al_dia';
    end if;

    insert into public.auxilios (id, conductor_id, tipo, icono, nota, pago, punto, caduca_en)
    values (p_id, yo, a.tipo, a.icono, a.nota, p_pago,
            extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography,
            now() + make_interval(mins => (ajustes ->> 'aux_min')::integer))
    on conflict (id) do nothing
    returning * into a;
    if a.id is not null then
      perform privado.avisar_auxilio(p_id);
    end if;
  end if;
  if a.conductor_id is distinct from yo then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409', detail = 'id';
  end if;
  return privado.ficha_auxilio(p_id, yo);
end;
$$;
comment on function public.pedir_auxilio is
  'Un conductor pide ayuda: tipo (de auxilio_listas()), nota, si paga y dónde está. Avisa a los de cerca y devuelve lo mismo que auxilio_actual(). Repetir con el mismo id devuelve el mismo.';

-- Las listas no viajan al abrir la app. El teléfono las guarda: los números de emergencia se ven sin internet.
create function public.auxilio_listas(p_tiene text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  ajustes jsonb := privado.valores_funcion('auxilio');
  listas jsonb;
  la_version text;
begin
  if auth.uid() is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  perform privado.exigir_funcion('auxilio');
  select jsonb_object_agg(l.nombre, (
           select jsonb_agg(t - 'orden' - 'activa' order by (t ->> 'orden')::integer, n)
           from jsonb_array_elements(ajustes -> l.clave) with ordinality x(t, n) where (t ->> 'activa')::boolean))
    into listas from (values ('tipos', 'aux_tipos'), ('emergencias', 'aux_emergencias')) l(nombre, clave);
  la_version := left(md5(listas::text), 8);
  return case when la_version is distinct from p_tiene then listas || jsonb_build_object('v', la_version) end;
end;
$$;
comment on function public.auxilio_listas is
  'Tipos de ayuda y números de emergencia, con su versión «v». Vacío si el teléfono ya tiene esa versión (p_tiene).';

-- ---------------------------------------------------------------------------------------------
-- Ayudar
-- ---------------------------------------------------------------------------------------------

create function public.quiero_ayudar(p_si boolean)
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
  if p_si is null then
    raise exception 'Falta decir si quieres ayudar' using errcode = 'check_violation';
  end if;
  -- Decir que no, siempre se puede.
  if p_si then
    perform privado.exigir_funcion('auxilio');
  end if;
  update public.perfiles p set quiere_ayudar = p_si where p.id = yo and p.rol = 'conductor';
  if not found then
    raise exception 'Esto es solo para conductores' using errcode = 'check_violation', detail = 'rol';
  end if;
end;
$$;
comment on function public.quiero_ayudar is 'El conductor recibe avisos de ayuda o no. No suelta la que ya lleva. Repetirla no cambia nada.';

create function public.auxilio_actual(p_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  cual uuid;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_id is null then
    select a.id into cual from public.auxilios a
    where a.cerrado_en is null and a.caduca_en > now() and yo in (a.conductor_id, a.ayuda_id) limit 1;
  else
    select a.id into cual from public.auxilios a where a.id = p_id and yo in (a.conductor_id, a.ayuda_id);
  end if;
  cual := coalesce(cual, privado.auxilio_cerca(yo, p_id));
  return case when cual is not null then privado.ficha_auxilio(cual, yo) end;
end;
$$;
comment on function public.auxilio_actual is
  'El auxilio en marcha que pedí o al que voy y, si no hay, el más cercano al que puedo ir; vacío si ninguno. «soy» dice cuál: pide, ayuda o cerca. Con p_id, ese: si es mío, también cerrado, para saber cómo acabó.';

-- p_llegue: «Ya llegué», de quien ya dijo «Voy». Repetirla devuelve lo mismo.
create function public.voy(p_id uuid, p_llegue boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  a public.auxilios;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  -- Primero la persona y después el auxilio, como en pedir_auxilio(): así dos llamadas no se esperan la una a la otra.
  perform 1 from public.perfiles p where p.id = yo for no key update;
  perform privado.caducar_auxilios(yo);
  select * into a from public.auxilios x where x.id = p_id for update;
  if a.id is null then
    raise exception 'No existe ese aviso' using errcode = 'PT404';
  end if;
  if a.ayuda_id = yo then
    if p_llegue and a.cerrado_en is null and a.llegada_en is null then
      update public.auxilios x set llegada_en = now() where x.id = p_id;
      perform privado.posicion_auxilio(a.conductor_id, p_id);
      perform public.avisar('conductor', a.conductor_id, 'auxilio', p_id);
    end if;
    return privado.ficha_auxilio(p_id, yo);
  end if;
  if a.cerrado_en is not null or a.caduca_en <= now() then
    raise exception 'Ya no hace falta: se cerró' using errcode = 'PT409', detail = 'cerrado';
  end if;
  if a.estado = 'en_camino' then
    raise exception 'Ya va otra persona' using errcode = 'PT409', detail = 'otro';
  end if;
  -- La distancia no se mira: cuando le avisaron estaba cerca.
  if a.conductor_id = yo or p_llegue or not privado.puede_ayudar(yo)
     or exists (select 1 from privado.auxilio_no n where n.auxilio_id = p_id and n.conductor_id = yo) then
    raise exception 'Para ir tienes que estar Disponible, querer ayudar y no llevar un viaje ni otra ayuda' using errcode = 'PT409', detail = 'no_puedes';
  end if;
  update public.auxilios x
     set estado = 'en_camino', ayuda_id = yo, voy_en = now(), caduca_en = now() + interval '4 hours'
   where x.id = p_id;
  perform public.avisar('conductor', a.conductor_id, 'auxilio', p_id);
  return privado.ficha_auxilio(p_id, yo);
end;
$$;
comment on function public.voy is
  '«Voy»: gana el primero; a los demás, PT409. Con p_llegue, «Ya llegué». Devuelve lo mismo que auxilio_actual(), ya con el punto exacto y el teléfono.';

-- Una sola para los dos botones: «conmigo no cuentes». Así no importa si su «Voy» llegó o se quedó por el camino.
create function public.dejar_auxilio(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  a public.auxilios;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select * into a from public.auxilios x where x.id = p_id for update;
  if a.id is null then
    raise exception 'No existe ese aviso' using errcode = 'PT404';
  end if;
  if a.conductor_id = yo then
    raise exception 'Esta ayuda la pediste tú: ciérrala' using errcode = 'PT409', detail = 'tuyo';
  end if;
  if a.cerrado_en is not null or a.caduca_en <= now() then
    return;
  end if;
  insert into privado.auxilio_no (auxilio_id, conductor_id) values (p_id, yo) on conflict do nothing;
  if a.ayuda_id = yo then
    -- Con el tiempo entero otra vez: el suyo se fue esperando.
    update public.auxilios x
       set estado = 'buscando', ayuda_id = null, voy_en = null, llegada_en = null,
           caduca_en = now() + make_interval(mins => (privado.valores_funcion('auxilio') ->> 'aux_min')::integer)
     where x.id = p_id;
    perform privado.posicion_auxilio(a.conductor_id, p_id);
    perform privado.avisar_auxilio(p_id);
    perform public.avisar('conductor', a.conductor_id, 'auxilio', p_id);
  end if;
end;
$$;
comment on function public.dejar_auxilio is
  '«Ahora no» y «No puedo ir»: ese no se le vuelve a avisar. Si era quien iba, vuelve a avisar a los demás. Repetirla no cambia nada.';

-- ---------------------------------------------------------------------------------------------
-- Cerrar
-- ---------------------------------------------------------------------------------------------

create function public.cerrar_auxilio(p_id uuid, p_gracias text default null, p_cancelar boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  a public.auxilios;
  las_gracias text := nullif(btrim(p_gracias), '');
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if char_length(las_gracias) > 60 then
    raise exception 'Las gracias, hasta 60 letras' using errcode = 'check_violation', detail = 'gracias';
  end if;
  select * into a from public.auxilios x where x.id = p_id and yo in (x.conductor_id, x.ayuda_id) for update;
  if a.id is null then
    raise exception 'No existe esa ayuda' using errcode = 'PT404';
  end if;
  if yo = a.ayuda_id and (p_cancelar or las_gracias is not null) then
    raise exception 'Eso lo hace quien pidió la ayuda' using errcode = 'check_violation', detail = 'rol';
  end if;
  if a.cerrado_en is null then
    update public.auxilios x
       set estado = case when a.estado = 'buscando' or p_cancelar then 'cancelado' else 'terminado' end, cerrado_en = now()
     where x.id = p_id
    returning * into a;
    if a.ayuda_id is not null then
      perform privado.posicion_auxilio(a.conductor_id, p_id);
      perform public.avisar('conductor', case when yo = a.conductor_id then a.ayuda_id else a.conductor_id end, 'auxilio', p_id);
    end if;
  end if;
  -- También después de cerrarse, mientras se guarda. Quedan las primeras.
  if las_gracias is not null and a.estado = 'terminado' and a.gracias is null and a.cerrado_en > now() - interval '24 hours' then
    update public.auxilios x set gracias = las_gracias where x.id = p_id;
    if a.ayuda_id is not null then
      perform public.avisar('conductor', a.ayuda_id, 'auxilio', p_id);
    end if;
  end if;
end;
$$;
comment on function public.cerrar_auxilio is
  'La terminan los dos; quien la pidió puede dar las gracias, también después, o decir con p_cancelar que no venga. Si aún no iba nadie, queda cancelada. Repetirla no cambia cómo acabó.';

-- ---------------------------------------------------------------------------------------------
-- enviar_posicion(): lo mismo de antes y, solo si lo hay, un auxilio
-- ---------------------------------------------------------------------------------------------

-- Lo justo para el aviso o para saber que el suyo sigue; el resto se pide con auxilio_actual(). Nada de aquí impide guardar la posición.
create function privado.auxilio_al_moverse(p_usuario uuid, p_lat double precision, p_lon double precision)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  a public.auxilios;
begin
  select * into a from public.auxilios x
  where x.cerrado_en is null and x.caduca_en > now() and p_usuario in (x.conductor_id, x.ayuda_id) limit 1;
  if a.id is not null then
    if a.ayuda_id = p_usuario and a.llegada_en is null then
      perform privado.posicion_auxilio(a.conductor_id, a.id, p_lat, p_lon);
    end if;
    return jsonb_build_object('id', a.id, 'estado', a.estado);
  end if;
  return (
    select jsonb_build_object('id', x.id, 'estado', x.estado, 'tipo', x.tipo, 'icono', x.icono, 'pago', x.pago,
                              'm', public.distancia_aproximada(x.punto, p.ubicacion))
    from public.auxilios x join public.perfiles p on p.id = p_usuario
    where x.id = privado.auxilio_cerca(p_usuario));
exception when others then
  raise warning 'No se pudo mirar el auxilio: %', sqlerrm;
  return null;
end;
$$;

-- Cambia lo que devuelve: hay que borrarla y crearla. El cuerpo es el de 20261223001000 con el cambio de 20261229100000.
drop function public.enviar_posicion(double precision, double precision);
create function public.enviar_posicion(p_lat double precision, p_lon double precision)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  viaje record;
  el_auxilio jsonb;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  -- «is not true» rechaza también los vacíos.
  if (p_lat between -90 and 90 and p_lon between -180 and 180) is not true then
    raise exception 'Posición fuera de rango' using errcode = 'check_violation';
  end if;

  update public.perfiles
     set ubicacion = extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography,
         ubicacion_en = now()
   where id = yo;

  -- Casi siempre ninguno.
  for viaje in
    select s.id, s.cliente_id from public.solicitudes s
    where s.conductor_id = yo
      and s.recogida_en between now() - interval '12 hours' and now() + interval '45 minutes'
      and public.conductor_se_ve(s)
      and (not s.es_domicilio or privado.entiende_funcion(s.cliente_id, 'domicilio'))
  loop
    perform public.avisar_posicion(viaje.cliente_id, viaje.id, p_lat, p_lon);
  end loop;

  -- Casi siempre no hay ninguno en todo el país, y no se mira nada más.
  if exists (select 1 from public.auxilios a where a.cerrado_en is null) then
    el_auxilio := privado.auxilio_al_moverse(yo, p_lat, p_lon);
  end if;
  if el_auxilio is null then
    -- 204, sin cuerpo, como cuando no devolvía nada.
    perform set_config('response.status', '204', true);
    return null;
  end if;
  return jsonb_build_object('auxilio', el_auxilio);
end;
$$;
comment on function public.enviar_posicion is
  'Guarda la última posición propia con la hora del servidor y, yendo a recoger o a ayudar, se la manda a quien espera. Devuelve {"auxilio": …} solo si pidió uno, va a uno o hay uno cerca al que puede ir; si no, nada.';

-- El interruptor de su perfil. Solo sale cuando es que sí.
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', $v$'guardable', p.guardable,$v$,
  $n$'guardable', p.guardable, 'quiere_ayudar', nullif(p.quiere_ayudar, false),$n$);

-- ---------------------------------------------------------------------------------------------
-- Control
-- ---------------------------------------------------------------------------------------------

create function privado.en_marcha_auxilio()
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.auxilios a where a.cerrado_en is null and a.caduca_en > now();
$$;

-- Los de hoy y los que sigan abiertos de ayer. De 20 en 20, lo último primero. p_tras: el «tras» de la respuesta anterior, tal cual.
create function public.control_auxilios(p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  desde timestamptz := date_trunc('day', now(), 'America/Havana');
begin
  perform public.solo_admin();
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'creado_en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with pagina as materialized (
      select a.*, row_number() over (order by a.creado_en desc, a.id desc) as fila
      from public.auxilios a
      where (a.creado_en >= desde or a.cerrado_en is null)
        and (p_tras is null or (a.creado_en, a.id) < ((p_tras ->> 'creado_en')::timestamptz, (p_tras ->> 'id')::uuid))
      order by a.creado_en desc, a.id desc limit 21
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'cuantos', (select count(*) from public.auxilios a where a.creado_en >= desde or a.cerrado_en is null),
      'filas', coalesce(jsonb_agg(jsonb_build_object(
          'id', z.id, 'tipo', z.tipo, 'icono', z.icono, 'pago', z.pago,
          'estado', case when z.cerrado_en is null and z.caduca_en <= now() then 'caducado' else z.estado end,
          'avisados', z.avisados, 'ciudad', p.ciudad,
          'creado_en', date_trunc('second', z.creado_en), 'voy_en', date_trunc('second', z.voy_en),
          'llegada_en', date_trunc('second', z.llegada_en), 'cerrado_en', date_trunc('second', z.cerrado_en),
          'pide', jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono),
          'ayuda', case when y.id is not null then jsonb_build_object('id', y.id, 'nombre', y.nombre, 'telefono', y.telefono) end)
        order by z.fila) filter (where z.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('creado_en', u.creado_en, 'id', u.id) from pagina u where u.fila = 20) end))
    from pagina z
    join public.perfiles p on p.id = z.conductor_id
    left join public.perfiles y on y.id = z.ayuda_id);
end;
$$;
comment on function public.control_auxilios is
  'Solo admin: las ayudas de hoy y las que siguen abiertas, con quién la pidió, quién fue y cómo acabó. Sin el punto ni la nota.';

-- ---------------------------------------------------------------------------------------------
-- Caducar y limpiar
-- ---------------------------------------------------------------------------------------------

-- Se le añade lo suyo a la lista que haya: otras migraciones también la amplían.
do $$
declare
  antes constant text := pg_get_constraintdef((
    select c.oid from pg_catalog.pg_constraint c where c.conrelid = 'privado.limpiezas'::regclass and c.conname = 'limpiezas_que_check'));
  despues constant text := replace(antes, $v$'viajes'::text$v$, $n$'viajes'::text, 'auxilios'::text$n$);
begin
  if despues is not distinct from antes then
    raise exception 'limpiezas_que_check no es la esperada: %', antes;
  end if;
  execute 'alter table privado.limpiezas drop constraint limpiezas_que_check, add constraint limpiezas_que_check ' || despues;
end $$;

create function privado.olvidar_auxilios(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  olvidados uuid[];
begin
  with viejos as materialized (
    select a.id from public.auxilios a
    where a.punto is not null and a.cerrado_en < now() - interval '24 hours'
    limit p_tope
    for update skip locked
  ),
  sin_datos as (
    update public.auxilios a set punto = null, nota = null, gracias = null from viejos v where a.id = v.id returning a.id
  )
  select coalesce(array_agg(s.id), '{}') into olvidados from sin_datos s;
  delete from privado.auxilio_no n where n.auxilio_id = any (olvidados);
  delete from public.auxilios a where a.id in (
    select v.id from public.auxilios v where v.cerrado_en < now() - interval '90 days' limit p_tope for update skip locked);
  insert into privado.limpiezas (que, filas) values ('auxilios', cardinality(olvidados));
  return cardinality(olvidados);
end;
$$;
comment on function privado.olvidar_auxilios is
  'A las 24 h de cerrarse borra el punto, la nota, las gracias y quién dijo que no; a los 90 días, la fila. Devuelve de cuántos borró el punto.';

select cron.schedule('caducar-auxilios', '2-57/5 * * * *', 'select privado.caducar_auxilios()');
-- Cada hora y no de madrugada: son 24 h.
select cron.schedule('olvidar-auxilios', '38 * * * *', 'select privado.olvidar_auxilios()');

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se reemplazan conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.puede_ayudar, privado.metros_auxilio, privado.auxilio_cerca, privado.avisar_auxilio, privado.posicion_auxilio,
  privado.ficha_auxilio, privado.caducar_auxilios, privado.auxilio_al_moverse, privado.en_marcha_auxilio, privado.olvidar_auxilios
  from public, anon, authenticated;
revoke execute on function public.pedir_auxilio, public.auxilio_listas, public.quiero_ayudar, public.auxilio_actual, public.voy,
  public.dejar_auxilio, public.cerrar_auxilio, public.enviar_posicion, public.control_auxilios from public, anon;
grant execute on function public.pedir_auxilio, public.auxilio_listas, public.quiero_ayudar, public.auxilio_actual, public.voy,
  public.dejar_auxilio, public.cerrar_auxilio, public.enviar_posicion, public.control_auxilios to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
