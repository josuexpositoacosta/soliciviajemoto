-- Actividades, la base (8G1): las que ve el conductor cerca, las que propone, repetir cada semana, control y la limpieza.
-- Reglas: docs/17-ola-8.md, «6 · Actividades».
--
-- El día y las horas se guardan como los dice la gente en Cuba, y el momento se saca al leer: la que se repite sigue a las 9 aunque cambie el
-- horario. Las de cada semana no se copian: una fila las da todas.
-- Sigue sin desde_version, y por tanto no se puede encender. Las de control sí contestan apagada: se preparan antes.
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
-- Ajustes y plazos nuevos
-- ---------------------------------------------------------------------------------------------

insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, letras_min, letras_max, inicial, titulo, que_cambia, grupo) values
  ('actividades', 5, 'act_motivos', 'textos', 1, 10, 3, 80,
   '["La hora o el día no están bien.", "El sitio no es ese.", "Ya estaba puesta."]',
   'Motivos para no publicar', 'Las ya contestadas conservan el suyo.', 'Lo que proponen');

insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('limpieza', 23, 'lim_actividades_dias', 'numero', 1, 90, '1', 'Actividades', 'días', 'día', 'Actividades que ya pasaron o se quitaron',
   'Ya no las ve nadie. Las que se repiten no pasan nunca: se quitan a mano.'),
  ('limpieza', 24, 'lim_propuestas_dias', 'numero', 7, 365, '30', 'Actividades', 'días', 'día', 'Propuestas que no se publicaron',
   'Mientras, quien la propuso ve el motivo y puede corregirla.');
update public.funciones f set grupos = array_append(f.grupos, 'Actividades') where f.clave = 'limpieza';

-- ---------------------------------------------------------------------------------------------
-- La tabla
-- ---------------------------------------------------------------------------------------------

create table public.actividades (
  id            uuid primary key,
  estado        text not null check (estado in ('por_revisar', 'publicada', 'rechazada', 'quitada')),
  nombre        text not null check (char_length(nombre) between 2 and 60),
  tipo          text not null,
  icono         text not null,
  sitio         text not null check (char_length(sitio) between 2 and 80),
  punto         extensions.geography(point, 4326) not null,
  detalle       text check (char_length(detalle) between 3 and 200),
  dia           date not null,
  desde         time not null,
  hasta         time not null check (hasta <> desde),
  repite        boolean not null default false,
  saltos        date[] not null default '{}',
  proponente_id uuid references public.perfiles (id) on delete set null,
  motivo        text check (char_length(motivo) between 1 and 300),
  envios        timestamptz[] not null default '{}',
  huella        text,
  creada_en     timestamptz not null default now(),
  cambiada_en   timestamptz not null default clock_timestamp(),
  check ((estado = 'rechazada') = (motivo is not null))
);
comment on table public.actividades is 'Dónde habrá gente. Nadie la lee directamente. Las que ya pasaron y las quitadas se borran a los «lim_actividades_dias».';
comment on column public.actividades.tipo is 'El nombre que tenía al ponerla, como icono: cambiar los ajustes no lo toca.';
comment on column public.actividades.dia is 'El día de Cuba en que empieza; si se repite, el de la primera.';
comment on column public.actividades.desde is 'La hora de Cuba.';
comment on column public.actividades.hasta is 'La hora de Cuba. Si va antes que «desde», acaba al día siguiente.';
comment on column public.actividades.saltos is 'De una que se repite, los días que no hay.';
comment on column public.actividades.proponente_id is 'El conductor que la propuso. Solo lo ve control. Vacío: la puso un administrador, o ya no tiene cuenta.';
comment on column public.actividades.envios is 'Cuándo la mandó, una vez por cada intento: con esto se cuenta el tope de cada día.';
comment on column public.actividades.huella is 'De lo último que mandó. Si llega igual, es la misma petición repetida, aunque control la haya corregido.';
create index actividades_proponente_idx on public.actividades (proponente_id) where proponente_id is not null;
alter table public.actividades enable row level security;
revoke all on public.actividades from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Cuándo es
-- ---------------------------------------------------------------------------------------------

create function privado.empieza_actividad(a public.actividades, p_dia date)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select (p_dia + a.desde) at time zone 'America/Havana';
$$;

create function privado.acaba_actividad(a public.actividades, p_dia date)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select (p_dia + (a.hasta < a.desde)::integer + a.hasta) at time zone 'America/Havana';
$$;

-- La última vez que acaba: la que se repite, nunca.
create function privado.fin_actividad(a public.actividades)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when a.repite then 'infinity' else privado.acaba_actividad(a, a.dia) end;
$$;

-- Los días en que la hay, entre esos dos.
create function privado.dias_actividad(a public.actividades, p_de date, p_a date)
returns setof date
language sql
stable
set search_path = ''
as $$
  select a.dia + 7 * n
  from generate_series(greatest(0, ceil((p_de - a.dia) / 7.0))::integer, case when a.repite then floor((p_a - a.dia) / 7.0)::integer else 0 end) n
  where a.dia + 7 * n <= p_a and a.dia + 7 * n <> all (a.saltos);
$$;

-- Las publicadas que no han acabado, cada vez que las hay. Con p_aqui, solo las de cerca.
-- shortcut: repasa todas las publicadas; con miles en marcha a la vez, un índice por «punto».
create function privado.actividades_entre(p_de date, p_a date, p_aqui extensions.geography default null, p_metros integer default null)
returns table (a public.actividades, dia date, empieza timestamptz, acaba timestamptz)
language sql
stable
set search_path = ''
as $$
  select x, d, privado.empieza_actividad(x, d), privado.acaba_actividad(x, d)
  from public.actividades x cross join lateral privado.dias_actividad(x, p_de, p_a) d
  where x.estado = 'publicada' and (p_aqui is null or extensions.st_dwithin(x.punto, p_aqui, p_metros)) and privado.acaba_actividad(x, d) > now();
$$;

-- ---------------------------------------------------------------------------------------------
-- Qué lleva
-- ---------------------------------------------------------------------------------------------

-- Con el día y las horas de Cuba, como se escriben y se mandan.
create function privado.datos_actividad(a public.actividades)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object('id', a.id, 'nombre', a.nombre, 'tipo', a.tipo, 'icono', a.icono, 'sitio', a.sitio,
    'lat', round(extensions.st_y(a.punto::extensions.geometry)::numeric, 5), 'lon', round(extensions.st_x(a.punto::extensions.geometry)::numeric, 5),
    'detalle', a.detalle, 'dia', a.dia, 'de', left(a.desde::text, 5), 'a', left(a.hasta::text, 5), 'repite', nullif(a.repite, false)));
$$;

-- Lo que ve quien la propuso.
create function privado.ver_propuesta(a public.actividades)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select privado.datos_actividad(a) || jsonb_strip_nulls(jsonb_build_object('motivo', a.motivo,
    'estado', case when a.estado = 'por_revisar' and privado.fin_actividad(a) <= now() then 'pasada' else a.estado end));
$$;

create function privado.actividad_de_control(a public.actividades)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select privado.datos_actividad(a) || jsonb_strip_nulls(jsonb_build_object('estado', a.estado, 'motivo', a.motivo, 'cambiada_en', a.cambiada_en,
    'enviada_en', date_trunc('second', a.envios[cardinality(a.envios)]),
    'propuso', (select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono) from public.perfiles p where p.id = a.proponente_id)));
$$;

-- Devuelve la fila como tiene que quedar, sin guardarla. Solo cambia lo que viene en p_datos.
create function privado.actividad_con(n public.actividades, p_datos jsonb, p_control boolean)
returns public.actividades
language plpgsql
stable
set search_path = ''
as $$
declare
  d public.actividades := n;
  hoy date := (now() at time zone 'America/Havana')::date;
  hora constant text := '^([01][0-9]|2[0-3]):[0-5][0-9]$';
  mal text;
  fallo text;
begin
  if jsonb_typeof(p_datos) is distinct from 'object' then
    raise exception 'Faltan los datos de la actividad' using errcode = 'invalid_parameter_value';
  end if;
  select e.key into mal from jsonb_each(p_datos) e
  where jsonb_typeof(e.value) <> 'null' and jsonb_typeof(e.value) <> case
      when e.key in ('nombre', 'tipo', 'sitio', 'detalle', 'dia', 'de', 'a') then 'string'
      when e.key in ('lat', 'lon') then 'number'
      when e.key = 'repite' then 'boolean' else 'no_existe' end
    or e.key not in ('nombre', 'tipo', 'sitio', 'detalle', 'dia', 'de', 'a', 'lat', 'lon', 'repite')
    or e.key = 'repite' and not p_control
    or e.key = 'dia' and (e.value #>> '{}' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and pg_input_is_valid(e.value #>> '{}', 'date')) is false
    or e.key in ('de', 'a') and e.value #>> '{}' !~ hora
  limit 1;
  if mal is not null then
    raise exception 'Ese dato no se entiende: %', mal using errcode = 'invalid_parameter_value', detail = mal;
  end if;

  if p_datos ? 'nombre' then d.nombre := nullif(btrim(p_datos ->> 'nombre'), ''); end if;
  if p_datos ? 'sitio' then d.sitio := nullif(btrim(p_datos ->> 'sitio'), ''); end if;
  if p_datos ? 'detalle' then d.detalle := nullif(btrim(regexp_replace(p_datos ->> 'detalle', '[[:cntrl:]]+', ' ', 'g')), ''); end if;
  if p_datos ? 'dia' then d.dia := (p_datos ->> 'dia')::date; end if;
  if p_datos ? 'de' then d.desde := (p_datos ->> 'de')::time; end if;
  if p_datos ? 'a' then d.hasta := (p_datos ->> 'a')::time; end if;
  if p_datos ? 'repite' then d.repite := coalesce((p_datos ->> 'repite')::boolean, false); end if;
  if p_datos ?| array['lat', 'lon'] then
    d.punto := case when (p_datos ->> 'lat')::numeric between -90 and 90 and (p_datos ->> 'lon')::numeric between -180 and 180 then
      -- Con los decimales que se enseñan: mandar lo mismo que se recibió no es un cambio.
      extensions.st_setsrid(extensions.st_makepoint(round((p_datos ->> 'lon')::numeric, 5)::double precision,
        round((p_datos ->> 'lat')::numeric, 5)::double precision), 4326)::extensions.geography end;
  end if;
  -- El que ya tenía se queda, aunque control lo haya quitado de la lista.
  if p_datos ? 'tipo' and p_datos ->> 'tipo' is distinct from n.tipo then
    d.tipo := null;
    select t ->> 'nombre', t ->> 'icono' into d.tipo, d.icono
    from jsonb_array_elements(privado.valores_funcion('actividades') -> 'act_tipos') t where t ->> 'nombre' = p_datos ->> 'tipo' and (t ->> 'activa')::boolean;
    if d.tipo is null then
      raise exception 'Elige otro tipo: la lista cambió' using errcode = 'check_violation', detail = 'tipo';
    end if;
  end if;

  select x.clave, x.falta into mal, fallo
  from (values (1, 'nombre', 'el nombre', d.nombre is null), (2, 'tipo', 'el tipo', d.tipo is null), (3, 'sitio', 'el sitio', d.sitio is null),
               (4, 'punto', 'el punto en el mapa', d.punto is null), (5, 'dia', 'el día', d.dia is null), (6, 'de', 'la hora en que empieza', d.desde is null),
               (7, 'a', 'la hora en que acaba', d.hasta is null)) x(orden, clave, falta, vacio) where x.vacio order by x.orden limit 1;
  if mal is not null then
    raise exception 'Falta %', fallo using errcode = 'check_violation', detail = mal;
  end if;
  select x.clave, privado.fallo_de_texto(to_jsonb(x.valor), x.minimo, x.maximo, null) into mal, fallo
  from (values ('nombre', d.nombre, 2, 60), ('sitio', d.sitio, 2, 80), ('detalle', d.detalle, 3, 200)) x(clave, valor, minimo, maximo)
  where x.valor is not null and privado.fallo_de_texto(to_jsonb(x.valor), x.minimo, x.maximo, null) is not null limit 1;
  if mal is not null then
    raise exception '%', upper(left(fallo, 1)) || substr(fallo, 2) using errcode = 'check_violation', detail = mal;
  end if;
  if d.hasta = d.desde then
    raise exception 'Empieza y acaba a la misma hora' using errcode = 'check_violation', detail = 'a';
  end if;

  -- El día que se manda es el de la fila que se miraba: si es otra vez de la misma, no se pierden las de antes.
  if n.repite and d.repite and n.dia <= hoy and d.dia > n.dia and (d.dia - n.dia) % 7 = 0 then
    d.dia := n.dia;
  end if;
  if (d.dia, d.desde, d.hasta, d.repite) is distinct from (n.dia, n.desde, n.hasta, n.repite) then
    -- Contra un año mal escrito.
    if d.dia > hoy + 366 then
      raise exception 'Ese día está demasiado lejos' using errcode = 'check_violation', detail = 'dia';
    elsif privado.fin_actividad(d) <= now() then
      raise exception 'Esa hora ya pasó' using errcode = 'check_violation', detail = 'pasada';
    end if;
  end if;
  return d;
end;
$$;

-- Vacío si ese id es de una que propuso otro.
create function privado.poner_actividad(d public.actividades)
returns public.actividades
language plpgsql
set search_path = ''
as $$
declare
  sale public.actividades;
begin
  d.cambiada_en := clock_timestamp();
  insert into public.actividades as x select d.*
  on conflict (id) do update
     set (estado, nombre, tipo, icono, sitio, punto, detalle, dia, desde, hasta, repite, saltos, motivo, envios, huella, cambiada_en)
       = (excluded.estado, excluded.nombre, excluded.tipo, excluded.icono, excluded.sitio, excluded.punto, excluded.detalle, excluded.dia, excluded.desde,
          excluded.hasta, excluded.repite, excluded.saltos, excluded.motivo, excluded.envios, excluded.huella, excluded.cambiada_en)
   where x.proponente_id is not distinct from excluded.proponente_id
  returning x.* into sale;
  return sale;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- La app del conductor
-- ---------------------------------------------------------------------------------------------

create function privado.propuestas_de_hoy(p_usuario uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.actividades x cross join lateral unnest(x.envios) e
  where x.proponente_id = p_usuario and e >= date_trunc('day', now(), 'America/Havana');
$$;

-- Todo lo de AC1 en una petición. «v» sale de todo ello, también de las páginas siguientes: si el teléfono ya la tiene, no vuelve nada.
create function public.actividades(
  p_lat double precision default null, p_lon double precision default null, p_tiene text default null, p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
set jit = off
as $$
declare
  yo uuid := auth.uid();
  p public.perfiles;
  ajustes jsonb;
  tope integer;
  aqui extensions.geography;
  hoy date := (now() at time zone 'America/Havana')::date;
  salen jsonb;
  marca text;
begin
  perform privado.exigir_funcion('actividades');
  select * into p from public.perfiles x where x.id = yo;
  if p.rol is distinct from 'conductor' then
    raise exception 'Esto es solo para conductores' using errcode = 'check_violation', detail = 'rol';
  end if;
  -- Sin decir dónde está, vale su última posición.
  aqui := case when num_nulls(p_lat, p_lon) = 2 then p.ubicacion
               when p_lat between -90 and 90 and p_lon between -180 and 180
                 then extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography end;
  if aqui is null then
    raise exception 'Falta dónde estás' using errcode = 'check_violation', detail = 'sitio';
  end if;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and (pg_input_is_valid(p_tras ->> 'en', 'timestamptz') and pg_input_is_valid(p_tras ->> 'id', 'uuid')) is not true then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  ajustes := privado.valores_funcion('actividades');

  -- Desde ayer, por las que acaban de madrugada, y hasta dentro de seis días.
  with todas as materialized (
    select (x.a).id as id, x.empieza, row_number() over (order by x.empieza, (x.a).id) as fila,
           privado.datos_actividad(x.a) - array['dia', 'de', 'a', 'repite']
             || jsonb_build_object('empieza', date_trunc('second', x.empieza), 'acaba', date_trunc('second', x.acaba)) as dato
    from privado.actividades_entre(hoy - 1, hoy + 6, aqui, 1000 * (ajustes ->> 'act_km')::integer) x
    where p_tras is null or (x.empieza, (x.a).id) > ((p_tras ->> 'en')::timestamptz, (p_tras ->> 'id')::uuid)
  )
  select jsonb_strip_nulls(jsonb_build_object(
      'filas', coalesce(jsonb_agg(t.dato order by t.fila) filter (where t.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('en', u.empieza, 'id', u.id) from todas u where u.fila = 20) end)),
    string_agg(t.dato::text, '' order by t.fila)
    into salen, marca from todas t;
  if p_tras is not null then
    return salen;
  end if;

  tope := (ajustes ->> 'act_propuestas_dia')::integer;
  salen := salen || jsonb_strip_nulls(jsonb_build_object(
    'aviso_min', ajustes -> 'act_aviso_min',
    'quedan', case when tope > 0 then greatest(0, tope - privado.propuestas_de_hoy(yo)) end,
    'tipos', (select jsonb_agg(t - 'orden' - 'activa' order by (t ->> 'orden')::integer, n)
              from jsonb_array_elements(ajustes -> 'act_tipos') with ordinality x(t, n) where (t ->> 'activa')::boolean),
    -- shortcut: las 20 últimas, sin páginas; si alguien llega a tener más sin contestar, darles las suyas.
    'mias', (select jsonb_agg(privado.ver_propuesta(m.a) order by m.creada_en desc, m.id)
             from (select a, a.creada_en, a.id from public.actividades a where a.proponente_id = yo and a.estado in ('por_revisar', 'rechazada')
                   order by a.creada_en desc, a.id limit 20) m)));
  marca := left(md5(concat(marca, salen::text)), 8);
  return case when marca is distinct from p_tiene then salen || jsonb_build_object('v', marca) end;
end;
$$;
comment on function public.actividades is
  'El conductor: las de hoy y los seis días siguientes a «act_km», por hora de inicio y de 20 en 20; en la primera página, también los tipos, los minutos de «Avisarme antes», cuántas puede proponer hoy («quedan»; sin él, no se propone) y sus propuestas sin publicar. Vacío si el teléfono ya tiene esa versión «v».';

-- p_id lo crea el teléfono. Repetir lo mismo contesta cómo está, sin volver a mandarla. La que no se publicó se corrige con su mismo id.
create function public.proponer_actividad(p_id uuid, p_datos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_rol public.rol_usuario;
  tope integer := (privado.valores_funcion('actividades') ->> 'act_propuestas_dia')::integer;
  n public.actividades;
  d public.actividades;
begin
  perform privado.exigir_funcion('actividades');
  if p_id is null then
    raise exception 'Falta el identificador de la actividad' using errcode = 'check_violation', detail = 'id';
  end if;
  -- Lo que haga la misma persona a la vez, de uno en uno: así no se pasa del tope.
  select p.rol into el_rol from public.perfiles p where p.id = yo for no key update;
  if el_rol is distinct from 'conductor' then
    raise exception 'Esto es solo para conductores' using errcode = 'check_violation', detail = 'rol';
  end if;
  select * into n from public.actividades x where x.id = p_id for update;
  if n.id is not null and n.proponente_id is distinct from yo then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409', detail = 'id';
  end if;
  if n.huella = md5(p_datos::text) or n.estado in ('publicada', 'quitada') then
    return privado.ver_propuesta(n);
  end if;
  if exists (select 1 from public.situacion_licencia(yo) s where s.causa = 'bloqueado') then
    raise exception 'Tu cuenta está bloqueada: no puedes proponer actividades' using errcode = 'check_violation', detail = 'bloqueado';
  end if;

  if n.id is null then
    n.repite := false;
    n.saltos := '{}';
    n.envios := '{}';
  end if;
  d := privado.actividad_con(n, p_datos, false);
  -- Cambiar una que aún espera no es otra más que revisar.
  if n.estado is distinct from 'por_revisar' then
    if tope = 0 then
      raise exception 'Ahora no se pueden proponer actividades' using errcode = 'PT409', detail = 'no_se_propone';
    elsif privado.propuestas_de_hoy(yo) >= tope then
      raise exception using errcode = 'PT409', detail = 'al_dia',
        message = case when tope = 1 then 'Ya propusiste una actividad hoy' else 'Ya propusiste ' || tope || ' actividades hoy' end;
    end if;
    d.envios := n.envios || now();
  end if;
  d.id := p_id;
  d.estado := 'por_revisar';
  d.motivo := null;
  d.proponente_id := yo;
  d.huella := md5(p_datos::text);
  d.creada_en := coalesce(n.creada_en, now());
  d := privado.poner_actividad(d);
  if d.id is null then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409', detail = 'id';
  end if;
  return privado.ver_propuesta(d);
end;
$$;
comment on function public.proponer_actividad is
  'El conductor propone una, cambia la que aún espera o corrige la que no se publicó. Queda por revisar y nadie más la ve. Devuelve cómo está. Repetirla no cambia nada ni gasta otra del día.';

create function public.dejar_propuesta(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.actividades;
begin
  perform privado.exigir_funcion('actividades');
  select * into n from public.actividades x where x.id = p_id and x.proponente_id = auth.uid() for update;
  if n.estado = 'publicada' then
    raise exception 'Ya está publicada' using errcode = 'PT409', detail = 'estado';
  elsif n.estado in ('por_revisar', 'rechazada') then
    n.estado := 'quitada';
    n.motivo := null;
    perform privado.poner_actividad(n);
  end if;
end;
$$;
comment on function public.dejar_propuesta is 'El conductor retira su propuesta sin publicar: ya no le sale ni a él ni a control. Repetirla no cambia nada.';

-- ---------------------------------------------------------------------------------------------
-- Control
-- ---------------------------------------------------------------------------------------------

-- p_ver: «semana» (si no se dice), «hoy», «todas» (cada una, la próxima vez que la hay) o «propuestas». Por hora de inicio, de 20 en 20.
create function public.control_actividades(p_ver text default 'semana', p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
set jit = off
as $$
declare
  hoy date := (now() at time zone 'America/Havana')::date;
begin
  perform public.solo_admin();
  if (p_ver in ('hoy', 'semana', 'todas', 'propuestas')) is not true then
    raise exception 'Esa lista no existe' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and (pg_input_is_valid(p_tras ->> 'en', 'timestamptz') and pg_input_is_valid(p_tras ->> 'id', 'uuid')) is not true then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with todas as materialized (
      -- Más de un año, para que entre también la que empieza lejos.
      select 'publicada' as clase, (x.a).id as id, x.a, x.dia, x.empieza, row_number() over (partition by (x.a).id order by x.empieza) as vez
      from privado.actividades_entre(hoy - 1, hoy + 400) x
      union all
      select 'propuesta', a.id, a, a.dia, privado.empieza_actividad(a, a.dia), 1
      from public.actividades a where a.estado = 'por_revisar' and privado.fin_actividad(a) > now()
    ),
    pagina as materialized (
      select t.*, row_number() over (order by t.empieza, t.id) as fila from todas t
      where case p_ver when 'propuestas' then t.clase = 'propuesta' when 'todas' then t.clase = 'publicada' and t.vez = 1
              when 'hoy' then t.clase = 'publicada' and t.dia <= hoy else t.clase = 'publicada' and t.dia <= hoy + 6 end
        and (p_tras is null or (t.empieza, t.id) > ((p_tras ->> 'en')::timestamptz, (p_tras ->> 'id')::uuid))
      order by t.empieza, t.id limit 21
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'cuantas', case when p_tras is null then (
        select jsonb_build_object('propuestas', count(*) filter (where t.clase = 'propuesta'),
          'hoy', count(*) filter (where t.clase = 'publicada' and t.dia <= hoy), 'semana', count(*) filter (where t.clase = 'publicada' and t.dia <= hoy + 6),
          'todas', count(*) filter (where t.clase = 'publicada' and t.vez = 1)) from todas t) end,
      'primera', case when p_tras is null then (
        select jsonb_build_object('dia', t.dia, 'de', left((t.a).desde::text, 5)) from todas t where t.clase = 'propuesta' order by t.empieza, t.id limit 1) end,
      'filas', coalesce(jsonb_agg(privado.actividad_de_control(z.a) || jsonb_build_object('dia', z.dia) order by z.fila) filter (where z.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('en', u.empieza, 'id', u.id) from pagina u where u.fila = 20) end))
    from pagina z);
end;
$$;
comment on function public.control_actividades is
  'Solo admin: las publicadas de hoy, de la semana o todas, o las propuestas que esperan, por hora de inicio y de 20 en 20. En la primera página, cuántas hay de cada una y para cuándo es la primera propuesta.';

create function privado.actividad_a_cambiar(p_id uuid)
returns public.actividades
language plpgsql
set search_path = ''
as $$
declare
  n public.actividades;
begin
  perform public.solo_admin();
  select * into n from public.actividades x where x.id = p_id for update;
  return n;
end;
$$;

-- p_cambiada_en: la de la fila, tal cual; vacía en una nueva, que queda publicada. En una propuesta, corrige antes de decidir.
create function public.control_guardar_actividad(p_id uuid, p_cambiada_en timestamptz, p_datos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.actividades := privado.actividad_a_cambiar(p_id);
  d public.actividades;
begin
  if p_id is null then
    raise exception 'Falta el identificador de la actividad' using errcode = 'invalid_parameter_value';
  end if;
  if n.id is null then
    if p_cambiada_en is not null then
      raise exception 'Esa actividad ya no está' using errcode = 'PT404';
    end if;
    n.repite := false;
    n.saltos := '{}';
    n.envios := '{}';
    d := privado.actividad_con(n, p_datos, true);
    d.id := p_id;
    d.estado := 'publicada';
    d.creada_en := now();
  else
    if n.estado not in ('publicada', 'por_revisar') then
      raise exception 'Esa actividad ya no se puede cambiar' using errcode = 'PT409', detail = 'estado';
    end if;
    d := privado.actividad_con(n, p_datos, true);
    -- Ya está como se pide: se cortó la respuesta y se repite.
    if d::text = n::text then
      return privado.actividad_de_control(n);
    elsif n.cambiada_en is distinct from p_cambiada_en then
      raise exception 'Cambió mientras lo mirabas: ábrela otra vez' using errcode = 'PT409', detail = 'cambio';
    end if;
  end if;
  d := privado.poner_actividad(d);
  if d.id is null then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409', detail = 'id';
  end if;
  return privado.actividad_de_control(d);
end;
$$;
comment on function public.control_guardar_actividad is
  'Solo admin: pone una, ya publicada, o cambia lo que venga en p_datos de una publicada (si se repite, de todas) o de una propuesta, que sigue esperando. Repetirla no cambia nada.';

-- p_dia: al quitar una que se repite, solo la de ese día.
create function public.control_decidir_actividad(
  p_id uuid, p_cambiada_en timestamptz, p_decision text, p_motivo text default null, p_dia date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.actividades := privado.actividad_a_cambiar(p_id);
  d public.actividades := n;
  el_motivo text := nullif(btrim(p_motivo), '');
begin
  if (p_decision in ('publicar', 'rechazar', 'quitar')) is not true then
    raise exception 'Esa decisión no existe' using errcode = 'invalid_parameter_value';
  end if;
  if p_decision = 'rechazar' and (char_length(el_motivo) between 1 and 300) is not true then
    raise exception 'Falta el motivo, hasta 300 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  if n.id is null then
    raise exception 'Esa actividad ya no está' using errcode = 'PT404';
  end if;

  -- Ya está como se pide: se cortó la respuesta y se repite.
  if (case p_decision
       when 'publicar' then n.estado = 'publicada'
       when 'rechazar' then n.estado = 'rechazada' and n.motivo = el_motivo
       else n.estado = 'quitada' or coalesce(n.repite and p_dia = any (n.saltos), false) end) then
    return privado.actividad_de_control(n);
  end if;
  if n.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: ábrela otra vez' using errcode = 'PT409', detail = 'cambio';
  end if;
  if n.estado <> (case when p_decision = 'quitar' then 'publicada' else 'por_revisar' end) then
    raise exception 'Eso no se puede hacer con esta actividad ahora' using errcode = 'PT409', detail = 'estado';
  end if;

  if p_decision = 'publicar' then
    if privado.fin_actividad(n) <= now() then
      raise exception 'Esa actividad ya pasó' using errcode = 'PT409', detail = 'pasada';
    end if;
    d.estado := 'publicada';
  elsif p_decision = 'rechazar' then
    d.estado := 'rechazada';
    d.motivo := el_motivo;
  elsif n.repite and p_dia is not null then
    if not exists (select 1 from privado.dias_actividad(n, p_dia, p_dia)) then
      raise exception 'Ese día no la hay' using errcode = 'invalid_parameter_value', detail = 'dia';
    end if;
    -- Los que ya pasaron no hacen falta.
    d.saltos := array(select s from unnest(n.saltos || p_dia) s where s >= (now() at time zone 'America/Havana')::date - 7 or s = p_dia order by s);
  else
    d.estado := 'quitada';
  end if;
  d := privado.poner_actividad(d);

  if p_decision <> 'quitar' and privado.funcion_vale(d.proponente_id, 'actividades') then
    insert into privado.novedades (usuario_id, app, tipo, texto)
    values (d.proponente_id, 'viajes', 'actividades', format(case p_decision when 'publicar' then '«%s» ya está publicada. Ya la ven los demás.'
      else '«%s» no se publicó. Mira por qué en «Actividades».' end, d.nombre));
  end if;
  return privado.actividad_de_control(d);
end;
$$;
comment on function public.control_decidir_actividad is
  'Solo admin: publicar o rechazar (con motivo) una propuesta, y avisa a quien la mandó; o quitar una publicada, entera o, si se repite, solo la de p_dia. Repetirla no cambia nada.';

create function privado.en_marcha_actividades()
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.actividades a where a.estado in ('por_revisar', 'publicada') and privado.fin_actividad(a) > now();
$$;

-- Sin propuestas, la respuesta es la de siempre.
select pg_temp.cambiar('public.control_resumen()', $v$'cobro_desde', a.cobro_desde,$v$,
  $n$'cobro_desde', a.cobro_desde,
      'actividades', (select jsonb_build_object('por_revisar', count(*)) from public.actividades x
                      where x.estado = 'por_revisar' and privado.fin_actividad(x) > now() having count(*) > 0),$n$);

-- ---------------------------------------------------------------------------------------------
-- La limpieza de cada madrugada. Entra en medio: el final de la lista queda libre para quien añada detrás.
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('privado.reglas_limpieza()', $v$(32, 'lim_borradores_dias', true,$v$,
  $n$(38, 'lim_actividades_dias', true, 'public.actividades', 'delete from public.actividades x',
     $r$(x.estado = 'quitada' and x.cambiada_en < $1 or x.estado in ('por_revisar', 'publicada') and privado.fin_actividad(x) < $1)$r$),
    (39, 'lim_propuestas_dias', true, 'public.actividades', 'delete from public.actividades x', $r$x.estado = 'rechazada' and x.cambiada_en < $1$r$),
    (32, 'lim_borradores_dias', true,$n$);
select pg_temp.cambiar('privado.olvidar_lo_demas(integer)', $v$'lim_novedades_dias', $v$, $n$'lim_novedades_dias', 'lim_actividades_dias', 'lim_propuestas_dias', $n$);

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.empieza_actividad, privado.acaba_actividad, privado.fin_actividad, privado.dias_actividad, privado.actividades_entre,
  privado.datos_actividad, privado.ver_propuesta, privado.actividad_de_control, privado.actividad_con, privado.poner_actividad,
  privado.propuestas_de_hoy, privado.actividad_a_cambiar, privado.en_marcha_actividades from public, anon, authenticated;
revoke execute on function public.actividades, public.proponer_actividad, public.dejar_propuesta, public.control_actividades,
  public.control_guardar_actividad, public.control_decidir_actividad from public, anon;
grant execute on function public.actividades, public.proponer_actividad, public.dejar_propuesta, public.control_actividades,
  public.control_guardar_actividad, public.control_decidir_actividad to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
