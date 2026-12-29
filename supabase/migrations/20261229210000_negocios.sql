-- Negocios, la base (8F1): categorías, la ficha, sus estados, la revisión desde control y «papeles vistos».
-- Reglas: docs/17-ola-8.md, «5 · Negocios». Buscar, productos, visitas, denuncias, renovar y la limpieza van en la 8F2.
--
-- Cambiar nombre, sitio o categoría de uno publicado no toca lo que se ve: queda en «propuesta» hasta que un administrador lo apruebe.
-- Sigue sin desde_version, y por tanto no se puede encender. Las de control sí contestan apagada: hay que dejar las categorías listas antes.
set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------------------------
-- Ajustes nuevos
-- ---------------------------------------------------------------------------------------------

insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, letras_min, letras_max, inicial, titulo, que_cambia, grupo, unidad, unidad_una) values
  ('negocios', 9, 'neg_otras', 'numero', 0, 5, null, null, '2', 'Categorías de más por negocio',
   'No quita las puestas: impide añadir.', 'Qué puede tener', 'categorías', 'categoría'),
  ('negocios', 10, 'neg_motivos', 'textos', 1, 10, 3, 80,
   '["No pudimos ver tus papeles.", "El teléfono no responde.", "El sitio en el mapa no es ese."]',
   'Motivos para rechazar', 'Los ya rechazados conservan el suyo.', 'La revisión', null, null);
update public.funciones f set grupos = array_append(f.grupos, 'La revisión') where f.clave = 'negocios';

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

create table public.negocio_categorias (
  id          smallint generated always as identity primary key,
  nombre      text not null check (char_length(nombre) between 2 and 20),
  icono       text not null check (icono ~ '^[a-z][a-z_]{1,29}$'),
  orden       integer not null,
  activa      boolean not null default true,
  es_otros    boolean not null default false,
  pide        text[] not null default '{}' check (pide <@ array['horario', 'precio', 'descripcion', 'domicilios', 'papeles']),
  cambiada_en timestamptz not null default clock_timestamp(),
  check (activa or not es_otros)
);
comment on table public.negocio_categorias is 'Las categorías de los negocios. Se cambian con control_categorias(). No se borran: se apagan.';
comment on column public.negocio_categorias.es_otros is 'A donde pasan los negocios de una que se apaga: no se apaga y siempre es la última.';
comment on column public.negocio_categorias.pide is 'Lo que hace falta además de nombre, sitio y teléfono. «papeles»: el administrador los mira antes de publicar.';
create unique index negocio_categorias_nombre_idx on public.negocio_categorias (public.nombre_normal(nombre));
create unique index negocio_categorias_otros_idx on public.negocio_categorias (es_otros) where es_otros;

insert into public.negocio_categorias (nombre, icono, orden, es_otros, pide) values
  ('Mecánico', 'mecanico', 1, false, '{}'),
  ('Ponchera', 'ponchera', 2, false, '{precio}'),
  ('Piezas', 'piezas', 3, false, '{precio}'),
  ('Combustible', 'combustible', 4, false, '{papeles}'),
  ('Comida', 'comida', 5, false, '{}'),
  ('Tienda', 'tienda', 6, false, '{}'),
  ('Otros', 'otros', 7, true, '{}');

create table public.negocios (
  id             uuid primary key,
  dueno_id       uuid references public.perfiles (id) on delete cascade,
  estado         text not null default 'borrador' check (estado in ('borrador', 'por_revisar', 'publicado', 'rechazado')),
  nombre         text check (char_length(nombre) between 2 and 60),
  categoria_id   smallint references public.negocio_categorias (id),
  otras          smallint[] not null default '{}',
  punto          extensions.geography(point, 4326),
  direccion      text check (char_length(direccion) between 3 and 120),
  ciudad         text check (char_length(ciudad) between 2 and 60),
  telefono       text check (telefono ~ '^[0-9]{8}$'),
  whatsapp       text check (whatsapp ~ '^[1-9][0-9]{9,14}$'),
  horario        jsonb,
  descripcion    text check (char_length(descripcion) between 3 and 300),
  domicilios     boolean,
  propuesta      jsonb check (jsonb_typeof(propuesta) = 'object' and propuesta <> '{}'),
  enviado_en     timestamptz,
  motivo         text check (char_length(motivo) between 1 and 300),
  publicado_en   timestamptz,
  hasta          timestamptz,
  cerrado        boolean not null default false,
  cerrado_hasta  date,
  parado_motivo  text check (char_length(parado_motivo) between 1 and 300),
  destacado      boolean not null default false,
  papeles_en     timestamptz,
  papeles_por    text,
  creado_en      timestamptz not null default now(),
  cambiada_en    timestamptz not null default clock_timestamp(),
  check (case estado when 'por_revisar' then enviado_en is not null when 'publicado' then true else enviado_en is null end),
  check (propuesta is null or estado = 'publicado'),
  check ((estado = 'publicado') = (publicado_en is not null)),
  check (cerrado or cerrado_hasta is null),
  check ((papeles_en is null) = (papeles_por is null))
);
comment on table public.negocios is
  'Los negocios y su ficha. Nadie la lee directamente. El estado que se ve, también pausado o vencido, es privado.estado_negocio().';
comment on column public.negocios.dueno_id is 'Vacío: lo puso un administrador y aún no se lo ha pasado a nadie.';
comment on column public.negocios.otras is 'Categorías de más, sin la principal.';
comment on column public.negocios.whatsapp is 'Con el código del país y sin «+».';
comment on column public.negocios.horario is '[{"dias": [1..7, el lunes es 1], "de": "08:00", "a": "18:00"}]. Si «a» va antes que «de», cierra al día siguiente.';
comment on column public.negocios.domicilios is 'Si los hace. Vacío = no lo ha dicho.';
comment on column public.negocios.propuesta is 'Uno publicado: lo que quiere cambiar y tiene que aprobarse, con los nombres de estas columnas. Mientras, se ve lo demás.';
comment on column public.negocios.enviado_en is 'Desde cuándo espera que lo miren, sea nuevo o un cambio. Vacío = no espera.';
comment on column public.negocios.motivo is 'Por qué se rechazó, él o su propuesta. Se quita al volver a mandarlo.';
comment on column public.negocios.hasta is 'Cuándo vence, con el «neg_dias» de cuando se publicó. Vacío = no vence.';
comment on column public.negocios.cerrado is 'Lo pausó su dueño, hasta cerrado_hasta (ese día ya abre) o sin fecha.';
comment on column public.negocios.parado_motivo is 'Lo pausó un administrador: el dueño no lo puede quitar.';
comment on column public.negocios.papeles_en is 'Cuándo vio sus papeles un administrador, si su categoría lo pide. Nunca se guarda una copia.';
comment on column public.negocios.papeles_por is 'El correo de quien los vio.';
create index negocios_dueno_idx on public.negocios (dueno_id);
create index negocios_esperan_idx on public.negocios (enviado_en, id) where enviado_en is not null;

create table privado.negocios_cambios (
  id           bigint generated always as identity primary key,
  negocio_id   uuid references public.negocios (id) on delete cascade,
  categoria_id smallint references public.negocio_categorias (id),
  que          text not null,
  antes        jsonb,
  despues      jsonb,
  motivo       text,
  por          text,
  en           timestamptz not null default clock_timestamp(),
  check (num_nonnulls(negocio_id, categoria_id) = 1)
);
comment on table privado.negocios_cambios is 'Lo que hizo cada administrador con un negocio o una categoría, y cuándo. Se borra con el negocio.';
create index negocios_cambios_negocio_idx on privado.negocios_cambios (negocio_id, id desc);

alter table public.negocio_categorias enable row level security;
alter table public.negocios enable row level security;
alter table privado.negocios_cambios enable row level security;
revoke all on public.negocio_categorias, public.negocios, privado.negocios_cambios from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Cómo está y qué lleva
-- ---------------------------------------------------------------------------------------------

create function privado.estado_negocio(n public.negocios)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when n.estado <> 'publicado' then n.estado
    when n.parado_motivo is not null then 'pausado'
    when n.hasta <= now() then 'vencido'
    when n.cerrado and coalesce(n.cerrado_hasta > (now() at time zone 'America/Havana')::date, true) then 'pausado'
    else 'publicado'
  end;
$$;
comment on function privado.estado_negocio is 'borrador, por_revisar, publicado, rechazado, pausado o vencido. Solo «publicado» lo ve la gente.';

-- Como quedaría con lo que ha propuesto. Sin propuesta, él mismo.
create function privado.negocio_propuesto(n public.negocios)
returns public.negocios
language sql
stable
set search_path = ''
as $$
  select jsonb_populate_record(n, coalesce(n.propuesta, '{}'));
$$;

-- Lo que pide su categoría y las de más.
create function privado.pide_negocio(n public.negocios)
returns text[]
language sql
stable
set search_path = ''
as $$
  select coalesce(array_agg(distinct p), '{}')
  from public.negocio_categorias c cross join unnest(c.pide) p
  where c.id = n.categoria_id or c.id = any (n.otras);
$$;

-- Lo que le falta para poder mandarlo. «precio» se mira desde que haya productos (8F2): se añade aquí.
create function privado.falta_en_negocio(n public.negocios)
returns text[]
language sql
stable
set search_path = ''
as $$
  select array_remove(array[
    case when n.nombre is null then 'nombre' end,
    case when n.categoria_id is null then 'categoria' end,
    case when n.punto is null or n.direccion is null then 'sitio' end,
    case when n.telefono is null then 'telefono' end,
    case when 'horario' = any (p.pide) and n.horario is null then 'horario' end,
    case when 'descripcion' = any (p.pide) and n.descripcion is null then 'descripcion' end,
    case when 'domicilios' = any (p.pide) and n.domicilios is null then 'domicilios' end], null)
  from (select privado.pide_negocio(n) as pide) p;
$$;

-- Lo que ve la gente: nada del dueño, de la revisión ni de los papeles.
create function privado.datos_negocio(n public.negocios)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'nombre', n.nombre, 'categoria', n.categoria_id, 'otras', nullif(to_jsonb(n.otras), '[]'),
    'lat', round(extensions.st_y(n.punto::extensions.geometry)::numeric, 5),
    'lon', round(extensions.st_x(n.punto::extensions.geometry)::numeric, 5),
    'direccion', n.direccion, 'ciudad', n.ciudad, 'telefono', n.telefono, 'whatsapp', n.whatsapp,
    'horario', n.horario, 'descripcion', n.descripcion, 'domicilios', n.domicilios));
$$;

-- Lo que ve su dueño: los datos con lo que ha propuesto, y en «cambios», cómo va eso.
create function privado.negocio_del_dueno(n public.negocios)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select privado.datos_negocio(e.fila) || jsonb_strip_nulls(jsonb_build_object(
    'id', n.id, 'estado', e.estado, 'motivo', n.motivo,
    'falta', nullif(to_jsonb(privado.falta_en_negocio(e.fila)), '[]'),
    'cambios', case when n.propuesta is null then null when n.enviado_en is not null then 'por_revisar'
                    when n.motivo is not null then 'rechazados' else 'sin_enviar' end,
    'enviado_en', date_trunc('second', n.enviado_en),
    'hasta', date_trunc('second', n.hasta),
    'pausa', case when e.estado = 'pausado' then
      case when n.parado_motivo is not null then jsonb_build_object('motivo', n.parado_motivo)
           else jsonb_build_object('hasta', n.cerrado_hasta) end end))
  from (select privado.negocio_propuesto(n) as fila, privado.estado_negocio(n) as estado) e;
$$;

create function privado.avisar_dueno(n public.negocios, p_texto text)
returns void
language sql
set search_path = ''
as $$
  insert into privado.novedades (usuario_id, app, tipo, texto)
  select n.dueno_id, 'viajes', 'negocios', p_texto where privado.funcion_vale(n.dueno_id, 'negocios');
$$;

-- ---------------------------------------------------------------------------------------------
-- Cambiar los datos: lo mismo para el dueño y para control
-- ---------------------------------------------------------------------------------------------

create function privado.vale_horario(p_horario jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  t jsonb;
  hora constant text := '^([01][0-9]|2[0-3]):[0-5][0-9]$';
begin
  if jsonb_typeof(p_horario) <> 'array' or jsonb_array_length(p_horario) not between 1 and 14 then
    return false;
  end if;
  for t in select x from jsonb_array_elements(p_horario) x loop
    if jsonb_typeof(t) <> 'object' or jsonb_typeof(t -> 'dias') is distinct from 'array' then
      return false;
    end if;
    if (t - array['dias', 'de', 'a'] = '{}' and jsonb_array_length(t -> 'dias') between 1 and 7 and t -> 'dias' <@ '[1, 2, 3, 4, 5, 6, 7]'
        and t ->> 'de' ~ hora and (t ->> 'a' ~ hora or t ->> 'a' = '24:00') and t ->> 'a' <> t ->> 'de') is not true then
      return false;
    end if;
  end loop;
  return true;
end;
$$;

-- Devuelve la fila como tiene que quedar, sin guardarla. Solo cambia lo que viene en p_datos; null lo vacía.
create function privado.negocio_con(n public.negocios, p_datos jsonb)
returns public.negocios
language plpgsql
stable
set search_path = ''
as $$
declare
  antes public.negocios := privado.negocio_propuesto(n);
  d public.negocios := antes;
  mal text;
  fallo text;
  tope integer := (privado.valores_funcion('negocios') ->> 'neg_otras')::integer;
begin
  if jsonb_typeof(p_datos) is distinct from 'object' then
    raise exception 'Faltan los datos del negocio' using errcode = 'invalid_parameter_value';
  end if;
  select e.key into mal from jsonb_each(p_datos) e
  where jsonb_typeof(e.value) not in ('null', case
    when e.key in ('nombre', 'direccion', 'ciudad', 'telefono', 'whatsapp', 'descripcion') then 'string'
    when e.key in ('lat', 'lon', 'categoria') then 'number'
    when e.key in ('otras', 'horario') then 'array'
    when e.key = 'domicilios' then 'boolean' else 'no_existe' end)
    or e.key = 'categoria' and e.value #>> '{}' !~ '^([0-9]{1,4}|null)$'
    or e.key not in ('nombre', 'direccion', 'ciudad', 'telefono', 'whatsapp', 'descripcion', 'lat', 'lon', 'categoria', 'otras', 'horario', 'domicilios')
  limit 1;
  if mal is not null then
    raise exception 'Ese dato no se entiende: %', mal using errcode = 'invalid_parameter_value', detail = mal;
  end if;

  if p_datos ? 'nombre' then d.nombre := nullif(btrim(p_datos ->> 'nombre'), ''); end if;
  if p_datos ? 'direccion' then d.direccion := nullif(btrim(p_datos ->> 'direccion'), ''); end if;
  if p_datos ? 'ciudad' then d.ciudad := nullif(btrim(p_datos ->> 'ciudad'), ''); end if;
  if p_datos ? 'descripcion' then d.descripcion := nullif(btrim(p_datos ->> 'descripcion'), ''); end if;
  if p_datos ? 'domicilios' then d.domicilios := (p_datos ->> 'domicilios')::boolean; end if;
  if p_datos ? 'horario' then d.horario := nullif(nullif(p_datos -> 'horario', 'null'), '[]'); end if;
  if p_datos ? 'telefono' then d.telefono := nullif(public.telefono_normal(p_datos ->> 'telefono'), ''); end if;
  if p_datos ? 'whatsapp' then
    d.whatsapp := nullif(regexp_replace(public.telefono_normal(p_datos ->> 'whatsapp'), '^([0-9]{8})$', '53\1'), '');
  end if;

  select x.clave, privado.fallo_de_texto(to_jsonb(x.valor), x.minimo, x.maximo, null) into mal, fallo
  from (values ('nombre', d.nombre, 2, 60), ('direccion', d.direccion, 3, 120), ('ciudad', d.ciudad, 2, 60),
               ('descripcion', d.descripcion, 3, 300)) x(clave, valor, minimo, maximo)
  where x.valor is not null and privado.fallo_de_texto(to_jsonb(x.valor), x.minimo, x.maximo, null) is not null limit 1;
  if mal is not null then
    raise exception '%', initcap(left(fallo, 1)) || substr(fallo, 2) using errcode = 'check_violation', detail = mal;
  end if;
  if d.telefono !~ '^[0-9]{8}$' then
    raise exception 'El teléfono lleva 8 cifras' using errcode = 'check_violation', detail = 'telefono';
  end if;
  if d.whatsapp !~ '^[1-9][0-9]{9,14}$' then
    raise exception 'Ese WhatsApp no vale: ponlo con el código del país' using errcode = 'check_violation', detail = 'whatsapp';
  end if;
  if not privado.vale_horario(d.horario) then
    raise exception 'Revisa el horario: hay un día o una hora mal' using errcode = 'check_violation', detail = 'horario';
  end if;

  if p_datos ?| array['lat', 'lon'] then
    if num_nonnulls(p_datos ->> 'lat', p_datos ->> 'lon') = 0 then
      d.punto := null;
    elsif ((p_datos ->> 'lat')::numeric between -90 and 90 and (p_datos ->> 'lon')::numeric between -180 and 180) is not true then
      raise exception 'Falta el sitio en el mapa' using errcode = 'check_violation', detail = 'sitio';
    else
      -- Con los decimales que se enseñan: mandar lo mismo que se recibió no es un cambio.
      d.punto := extensions.st_setsrid(extensions.st_makepoint(round((p_datos ->> 'lon')::numeric, 5)::double precision,
        round((p_datos ->> 'lat')::numeric, 5)::double precision), 4326)::extensions.geography;
    end if;
  end if;

  if p_datos ? 'categoria' then d.categoria_id := (p_datos ->> 'categoria')::smallint; end if;
  if p_datos ? 'otras' then
    if exists (select 1 from jsonb_array_elements(coalesce(nullif(p_datos -> 'otras', 'null'), '[]')) o where o #>> '{}' !~ '^[0-9]{1,4}$' or o = 'null') then
      raise exception 'Esas categorías no se entienden' using errcode = 'invalid_parameter_value', detail = 'otras';
    end if;
    d.otras := array(select distinct (o #>> '{}')::smallint from jsonb_array_elements(coalesce(nullif(p_datos -> 'otras', 'null'), '[]')) o order by 1);
  end if;
  d.otras := array_remove(d.otras, d.categoria_id);
  if cardinality(d.otras) > greatest(tope, cardinality(antes.otras)) then
    raise exception 'Solo caben % categorías más', tope using errcode = 'check_violation', detail = 'otras';
  end if;
  -- Las que ya tenía se quedan; una nueva tiene que estar encendida.
  if exists (
    select 1 from unnest(d.otras || d.categoria_id) k
    where k is not null and k <> all (array_remove(antes.otras || antes.categoria_id, null))
      and not exists (select 1 from public.negocio_categorias c where c.id = k and c.activa)) then
    raise exception 'Elige otra categoría: la lista cambió' using errcode = 'check_violation', detail = 'categoria';
  end if;

  -- Lo que ya se mandó o se ve no puede quedarse a medias. Lo que una categoría empezó a pedir después no bloquea.
  if n.estado in ('por_revisar', 'publicado') and not privado.falta_en_negocio(d) <@ privado.falta_en_negocio(antes) then
    raise exception 'Eso no se puede dejar vacío' using errcode = 'check_violation',
      detail = (select x from unnest(privado.falta_en_negocio(d)) x where x <> all (privado.falta_en_negocio(antes)) limit 1);
  end if;

  if n.estado <> 'publicado' then
    return d;
  end if;
  -- Publicado: teléfono, horario, descripción y domicilios, ya. Lo demás, solo si cambia y a revisión.
  d.propuesta := nullif(
       case when d.nombre is distinct from n.nombre then jsonb_build_object('nombre', d.nombre) else '{}' end
    || case when d.punto::text is distinct from n.punto::text then jsonb_build_object('punto', d.punto::text) else '{}' end
    || case when d.direccion is distinct from n.direccion then jsonb_build_object('direccion', d.direccion) else '{}' end
    || case when d.ciudad is distinct from n.ciudad then jsonb_build_object('ciudad', d.ciudad) else '{}' end
    || case when d.categoria_id is distinct from n.categoria_id then jsonb_build_object('categoria_id', d.categoria_id) else '{}' end
    || case when d.otras is distinct from n.otras then jsonb_build_object('otras', to_jsonb(d.otras)) else '{}' end, '{}');
  d.nombre := n.nombre;
  d.punto := n.punto;
  d.direccion := n.direccion;
  d.ciudad := n.ciudad;
  d.categoria_id := n.categoria_id;
  d.otras := n.otras;
  if d.propuesta is null then
    d.enviado_en := null;
    d.motivo := null;
  end if;
  return d;
end;
$$;

-- El turno: control_categorias() lo toma entero, y así ningún negocio se queda en una categoría que se apaga en ese momento.
create function privado.turno_categorias()
returns void
language sql
set search_path = ''
as $$
  select 1 from public.funciones f where f.clave = 'negocios' for share;
$$;

create function privado.poner_negocio(n public.negocios, p_datos jsonb, p_enviar boolean)
returns public.negocios
language plpgsql
set search_path = ''
as $$
declare
  d public.negocios := privado.negocio_con(n, p_datos);
  falta text[];
begin
  if p_enviar and d.enviado_en is null and (d.estado <> 'publicado' or d.propuesta is not null) then
    falta := privado.falta_en_negocio(privado.negocio_propuesto(d));
    if falta <> '{}' then
      raise exception 'Falta %', case falta[1] when 'categoria' then 'la categoría' when 'telefono' then 'el teléfono' when 'descripcion' then 'la descripción'
        when 'domicilios' then 'decir si hace domicilios' else 'el ' || falta[1] end using errcode = 'check_violation', detail = falta[1];
    end if;
    d.estado := case when d.estado = 'publicado' then 'publicado' else 'por_revisar' end;
    d.enviado_en := now();
    d.motivo := null;
  end if;
  if d::text = n::text then
    return n;
  end if;
  update public.negocios x
     set (estado, nombre, categoria_id, otras, punto, direccion, ciudad, telefono, whatsapp, horario, descripcion, domicilios, propuesta, enviado_en, motivo,
          cambiada_en)
       = (d.estado, d.nombre, d.categoria_id, d.otras, d.punto, d.direccion, d.ciudad, d.telefono, d.whatsapp, d.horario, d.descripcion, d.domicilios,
          d.propuesta, d.enviado_en, d.motivo, clock_timestamp())
   where x.id = n.id returning x.* into d;
  return d;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- La app: categorías, la ficha y «Mi negocio»
-- ---------------------------------------------------------------------------------------------

create function public.negocio_listas(p_tiene text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  listas jsonb;
  la_version text;
begin
  perform privado.exigir_funcion('negocios');
  select jsonb_build_object(
      'otras', privado.valores_funcion('negocios') -> 'neg_otras',
      'categorias', jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', c.id, 'nombre', c.nombre, 'icono', c.icono, 'pide', nullif(to_jsonb(c.pide), '[]')))
        order by c.es_otros, c.orden, c.id))
    into listas from public.negocio_categorias c where c.activa;
  la_version := left(md5(listas::text), 8);
  return case when la_version is distinct from p_tiene then listas || jsonb_build_object('v', la_version) end;
end;
$$;
comment on function public.negocio_listas is
  'Las categorías encendidas en su orden, con lo que pide cada una, cuántas de más se pueden poner («otras») y su versión «v». Vacío si el teléfono ya la tiene.';

create function public.negocio(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  n public.negocios;
begin
  perform privado.exigir_funcion('negocios');
  select * into n from public.negocios x where x.id = p_id;
  if n.id is null or privado.estado_negocio(n) <> 'publicado' then
    raise exception 'Ese negocio ya no está' using errcode = 'PT404';
  end if;
  return jsonb_build_object('id', n.id) || privado.datos_negocio(n);
end;
$$;
comment on function public.negocio is 'La ficha de un negocio publicado, con lo aprobado. PT404 si no existe o no se ve.';

create function public.mis_negocios()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform privado.exigir_funcion('negocios');
  -- Sin páginas: «neg_por_persona» no pasa de 10.
  return jsonb_build_object(
    'puede_otro', (select count(*) from public.negocios n where n.dueno_id = auth.uid())
                    < (privado.valores_funcion('negocios') ->> 'neg_por_persona')::integer,
    'filas', (select coalesce(jsonb_agg(privado.negocio_del_dueno(n) order by n.creado_en, n.id), '[]')
              from public.negocios n where n.dueno_id = auth.uid()));
end;
$$;
comment on function public.mis_negocios is 'Los negocios propios, con su estado, el motivo, lo que falta y cómo van los cambios, y si puede poner otro.';

-- El negocio propio, para cambiarlo. El de otro no se distingue del que no existe.
create function privado.mi_negocio(p_id uuid)
returns public.negocios
language plpgsql
set search_path = ''
as $$
declare
  n public.negocios;
begin
  perform privado.exigir_funcion('negocios');
  perform privado.turno_categorias();
  select * into n from public.negocios x where x.id = p_id and x.dueno_id = auth.uid() for update;
  if not found then
    raise exception 'Ese negocio no está entre los tuyos' using errcode = 'PT404';
  end if;
  return n;
end;
$$;

create function public.guardar_negocio(p_id uuid, p_datos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  tope integer;
begin
  perform privado.exigir_funcion('negocios');
  if p_id is null then
    raise exception 'Falta el identificador del negocio' using errcode = 'check_violation';
  end if;
  perform privado.turno_categorias();
  -- Lo que haga la misma persona a la vez, de uno en uno: así no se pasa del tope.
  perform 1 from public.perfiles p where p.id = yo for no key update;
  if not found then
    raise exception 'Termina antes tu registro' using errcode = 'check_violation', detail = 'registro';
  end if;
  if not exists (select 1 from public.negocios x where x.id = p_id) then
    tope := (privado.valores_funcion('negocios') ->> 'neg_por_persona')::integer;
    if (select count(*) from public.negocios x where x.dueno_id = yo) >= tope then
      raise exception using errcode = 'PT409', detail = 'tope',
        message = case when tope = 1 then 'Ya tienes un negocio puesto' else 'Ya tienes ' || tope || ' negocios puestos' end;
    end if;
    insert into public.negocios (id, dueno_id) values (p_id, yo) on conflict (id) do nothing;
  end if;
  if not exists (select 1 from public.negocios x where x.id = p_id and x.dueno_id = yo) then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409', detail = 'id';
  end if;
  return privado.negocio_del_dueno(privado.poner_negocio(privado.mi_negocio(p_id), p_datos, false));
end;
$$;
comment on function public.guardar_negocio is
  'El dueño crea su negocio (borrador) o cambia lo que venga en p_datos. En uno publicado, nombre, sitio y categoría esperan a enviar_negocio() y a que se aprueben; lo demás se ve ya. Repetirla no cambia nada.';

create function public.enviar_negocio(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  return privado.negocio_del_dueno(privado.poner_negocio(privado.mi_negocio(p_id), '{}', true));
end;
$$;
comment on function public.enviar_negocio is
  'El dueño manda a revisar su negocio, o los cambios de uno publicado. Si falta algo, 23514 y en el detalle qué. Repetirla no cambia nada.';

create function public.pausar_negocio(p_id uuid, p_hasta date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
begin
  if n.estado <> 'publicado' then
    raise exception 'Todavía no está publicado' using errcode = 'PT409', detail = 'estado';
  end if;
  if p_hasta <= (now() at time zone 'America/Havana')::date then
    raise exception 'Elige un día que no haya pasado' using errcode = 'check_violation', detail = 'hasta';
  end if;
  update public.negocios x set cerrado = true, cerrado_hasta = p_hasta, cambiada_en = clock_timestamp()
   where x.id = p_id and (not x.cerrado or x.cerrado_hasta is distinct from p_hasta) returning x.* into n;
  if not found then
    select * into n from public.negocios x where x.id = p_id;
  end if;
  return privado.negocio_del_dueno(n);
end;
$$;
comment on function public.pausar_negocio is 'El dueño lo cierra unos días: no sale hasta p_hasta, que ese día ya vuelve solo. Sin fecha, hasta abrir_negocio().';

create function public.abrir_negocio(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
begin
  if n.cerrado then
    update public.negocios x set cerrado = false, cerrado_hasta = null, cambiada_en = clock_timestamp() where x.id = p_id returning x.* into n;
  end if;
  return privado.negocio_del_dueno(n);
end;
$$;
comment on function public.abrir_negocio is 'Quita la pausa que puso el dueño. La de un administrador, no.';

-- ---------------------------------------------------------------------------------------------
-- Control: las categorías
-- ---------------------------------------------------------------------------------------------

-- Sin nada, las da. p_cambios: {"categoria": {id si ya existe, nombre, icono, pide, activa}} o {"orden": [ids]}. p_cambiada_en: la de esta
-- misma respuesta, tal cual.
create function public.control_categorias(p_cambios jsonb default null, p_cambiada_en timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  dato jsonb := p_cambios -> 'categoria';
  v public.negocio_categorias;
  d public.negocio_categorias;
  otros smallint;
  ids smallint[];
  fallo text;
  n public.negocios;
  nueva smallint;
begin
  perform public.solo_admin();
  if jsonb_typeof(p_cambios) = 'null' then
    p_cambios := null;
  end if;
  if p_cambios is not null then
    perform 1 from public.funciones f where f.clave = 'negocios' for update;
    if jsonb_typeof(dato) = 'object' and p_cambios - 'categoria' = '{}' then
      if dato - array['id', 'nombre', 'icono', 'pide', 'activa'] <> '{}'
         or dato ? 'id' and (jsonb_typeof(dato -> 'id') <> 'number' or dato ->> 'id' !~ '^[0-9]{1,4}$')
         or dato ? 'activa' and jsonb_typeof(dato -> 'activa') <> 'boolean'
         or dato ? 'pide' and (jsonb_typeof(dato -> 'pide') <> 'array' or not dato -> 'pide' <@ '["horario", "precio", "descripcion", "domicilios", "papeles"]') then
        raise exception 'Esa categoría no se entiende' using errcode = 'invalid_parameter_value';
      end if;
      if dato ? 'id' then
        select * into v from public.negocio_categorias c where c.id = (dato ->> 'id')::smallint;
        if not found then
          raise exception 'Esa categoría no existe' using errcode = 'PT404';
        end if;
        d := v;
      else
        -- La que ya se creó igual y se repite porque se cortó la respuesta.
        select * into v from public.negocio_categorias c where public.nombre_normal(c.nombre) = public.nombre_normal(btrim(dato ->> 'nombre'));
        d.pide := '{}';
        d.activa := true;
        d.es_otros := false;
      end if;
      d.nombre := coalesce(btrim(dato ->> 'nombre'), d.nombre);
      d.icono := coalesce(dato ->> 'icono', d.icono);
      d.activa := coalesce((dato ->> 'activa')::boolean, d.activa);
      if dato ? 'pide' then
        d.pide := array(select distinct p from jsonb_array_elements_text(dato -> 'pide') p order by p);
      end if;
      fallo := privado.fallo_de_texto(to_jsonb(coalesce(d.nombre, '')), 2, 20, null);
      if fallo is not null then
        raise exception 'Nombre: %', fallo using errcode = 'invalid_parameter_value', detail = 'nombre';
      end if;
      if (d.icono ~ '^[a-z][a-z_]{1,29}$') is not true then
        raise exception 'Falta el icono' using errcode = 'invalid_parameter_value', detail = 'icono';
      end if;
      if d.es_otros and not d.activa then
        raise exception 'Esta no se apaga: aquí pasan los negocios de las que se apagan' using errcode = 'PT409', detail = 'otros';
      end if;

      if (v.nombre, v.icono, v.activa, v.pide) is distinct from (d.nombre, d.icono, d.activa, d.pide) then
        if exists (select 1 from public.negocio_categorias c
                   where public.nombre_normal(c.nombre) = public.nombre_normal(d.nombre) and c.id is distinct from d.id) then
          raise exception 'Ya hay una con ese nombre' using errcode = 'invalid_parameter_value', detail = 'nombre';
        end if;
        if (select max(c.cambiada_en) from public.negocio_categorias c) is distinct from p_cambiada_en then
          raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
        end if;
        if d.activa and v.activa is not true and (select count(*) from public.negocio_categorias c where c.activa) >= 30 then
          raise exception 'Solo caben 30 encendidas: apaga otra antes' using errcode = 'PT409', detail = 'tope';
        end if;
        if d.id is null then
          insert into public.negocio_categorias (nombre, icono, pide, activa, orden)
          values (d.nombre, d.icono, d.pide, d.activa, (select max(c.orden) + 1 from public.negocio_categorias c)) returning * into d;
        else
          update public.negocio_categorias c set (nombre, icono, pide, activa, cambiada_en) = (d.nombre, d.icono, d.pide, d.activa, clock_timestamp())
          where c.id = d.id;
        end if;
        insert into privado.negocios_cambios (categoria_id, que, antes, despues, por)
        values (d.id, case when v.id is null then 'crear' else 'cambiar' end,
          case when v.id is not null then to_jsonb(v) - array['id', 'orden', 'es_otros', 'cambiada_en'] end,
          to_jsonb(d) - array['id', 'orden', 'es_otros', 'cambiada_en'], auth.jwt() ->> 'email');

        -- Al apagarla, sus negocios siguen con la primera de las otras que tengan o pasan a «Otros». Al encenderla no vuelven solos.
        if v.activa and not d.activa then
          select c.id into otros from public.negocio_categorias c where c.es_otros;
          for n in
            select * from public.negocios x
            where x.categoria_id = d.id or d.id = any (x.otras) or (x.propuesta ->> 'categoria_id')::smallint = d.id
               or x.propuesta -> 'otras' @> to_jsonb(d.id)
            order by x.id for update
          loop
            nueva := case when n.categoria_id = d.id then coalesce((array_remove(n.otras, d.id))[1], otros) else n.categoria_id end;
            if n.categoria_id = d.id then
              perform privado.avisar_dueno(n, format('La categoría «%s» ya no está: tu negocio pasa a «%s».', d.nombre,
                (select c.nombre from public.negocio_categorias c where c.id = nueva)));
            end if;
            -- Lo propuesto conserva lo demás: solo pierde esa categoría.
            if (n.propuesta ->> 'categoria_id')::smallint = d.id then
              n.propuesta := n.propuesta - 'categoria_id';
            end if;
            if n.propuesta ? 'otras' then
              n.propuesta := n.propuesta || jsonb_build_object('otras', (select coalesce(jsonb_agg(o), '[]') from jsonb_array_elements(n.propuesta -> 'otras') o
                where o <> to_jsonb(d.id) and o <> to_jsonb(coalesce((n.propuesta ->> 'categoria_id')::smallint, nueva))));
            end if;
            n.propuesta := nullif(n.propuesta, '{}');
            update public.negocios x
               set categoria_id = nueva, otras = array_remove(array_remove(n.otras, d.id), nueva), propuesta = n.propuesta,
                   enviado_en = case when n.estado = 'publicado' and n.propuesta is null then null else n.enviado_en end,
                   motivo = case when n.estado = 'publicado' and n.propuesta is null then null else n.motivo end, cambiada_en = clock_timestamp()
             where x.id = n.id;
          end loop;
        end if;
      end if;

    elsif jsonb_typeof(p_cambios -> 'orden') = 'array' and p_cambios - 'orden' = '{}' then
      if exists (select 1 from jsonb_array_elements(p_cambios -> 'orden') o where jsonb_typeof(o) <> 'number' or o #>> '{}' !~ '^[0-9]{1,4}$') then
        raise exception 'Ese orden no se entiende' using errcode = 'invalid_parameter_value';
      end if;
      ids := array(select (o #>> '{}')::smallint from jsonb_array_elements(p_cambios -> 'orden') with ordinality x(o, i) order by i);
      if ids is distinct from array(select c.id from public.negocio_categorias c where c.activa order by c.es_otros, c.orden, c.id) then
        if (select max(c.cambiada_en) from public.negocio_categorias c) is distinct from p_cambiada_en then
          raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
        end if;
        if array(select x from unnest(ids) x order by x) is distinct from array(select c.id from public.negocio_categorias c where c.activa order by c.id) then
          raise exception 'En el orden van todas las encendidas, una vez cada una' using errcode = 'invalid_parameter_value', detail = 'orden';
        end if;
        update public.negocio_categorias c set orden = array_position(ids, c.id), cambiada_en = clock_timestamp()
        where c.activa and c.orden is distinct from array_position(ids, c.id);
      end if;
    else
      raise exception 'Falta qué cambiar' using errcode = 'invalid_parameter_value';
    end if;
  end if;

  return (
    select jsonb_build_object(
      'cambiada_en', max(c.cambiada_en),
      'filas', jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', c.id, 'nombre', c.nombre, 'icono', c.icono, 'activa', c.activa, 'pide', to_jsonb(c.pide),
          'es_otros', nullif(c.es_otros, false), 'negocios', (
            select count(*) from public.negocios x where x.estado in ('por_revisar', 'publicado') and (x.categoria_id = c.id or c.id = any (x.otras)))))
        order by not c.activa, c.es_otros, c.orden, c.id))
    from public.negocio_categorias c);
end;
$$;
comment on function public.control_categorias is
  'Solo admin: las categorías, las encendidas primero, con cuántos negocios tiene cada una; con p_cambios, crea o cambia una, o las ordena. Apagar una pasa sus negocios a otra de las suyas o a «Otros» y avisa a sus dueños.';

-- ---------------------------------------------------------------------------------------------
-- Control: los negocios
-- ---------------------------------------------------------------------------------------------

-- p_filtros: {"estado": por_revisar (si no se dice), publicado o parado, "categoria": id, "texto": nombre, teléfono o municipio}.
-- De 20 en 20: por revisar, el que más lleva esperando primero; los demás, el último puesto primero. p_tras: el de la respuesta anterior.
create function public.control_negocios(p_filtros jsonb default '{}', p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  f jsonb := coalesce(nullif(p_filtros, 'null'), '{}');
  el_estado text;
  el_texto text;
  la_categoria smallint;
begin
  perform public.solo_admin();
  if jsonb_typeof(f) <> 'object' or f - array['estado', 'categoria', 'texto'] <> '{}'
     or f ? 'estado' and (f ->> 'estado' in ('por_revisar', 'publicado', 'parado')) is not true
     or f ? 'categoria' and (f ->> 'categoria' ~ '^[0-9]{1,4}$') is not true then
    raise exception 'Ese filtro no existe' using errcode = 'invalid_parameter_value';
  end if;
  el_estado := coalesce(f ->> 'estado', 'por_revisar');
  la_categoria := (f ->> 'categoria')::smallint;
  el_texto := nullif(public.nombre_normal(btrim(f ->> 'texto')), '');
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'clave', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with todos as materialized (
      select x.id, x.enviado_en is not null as espera, privado.estado_negocio(x) as estado from public.negocios x where x.estado <> 'borrador'
    ),
    pagina as materialized (
      select y.*, row_number() over (order by y.clave, y.id) as fila
      from (
        select x as n, x.id, t.estado, p as e,
               case when el_estado = 'por_revisar' then extract(epoch from x.enviado_en) else -extract(epoch from x.creado_en) end as clave
        from todos t join public.negocios x on x.id = t.id cross join lateral privado.negocio_propuesto(x) p
        where case el_estado when 'por_revisar' then t.espera when 'publicado' then t.estado = 'publicado'
                else t.estado in ('rechazado', 'pausado', 'vencido') end
          and (la_categoria is null or p.categoria_id = la_categoria or la_categoria = any (p.otras))
          and (el_texto is null or strpos(public.nombre_normal(concat_ws(' ', x.nombre, p.nombre, p.ciudad)), el_texto) > 0
               or el_texto ~ '^[0-9 +]*[0-9][0-9 +]*$' and strpos(p.telefono, public.telefono_normal(el_texto)) > 0)) y
      where p_tras is null or (y.clave, y.id) > ((p_tras ->> 'clave')::numeric, (p_tras ->> 'id')::uuid)
      order by y.clave, y.id limit 21
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'cuantos', case when p_tras is null then (
        select jsonb_build_object('por_revisar', count(*) filter (where t.espera), 'publicado', count(*) filter (where t.estado = 'publicado'),
          'parado', count(*) filter (where t.estado in ('rechazado', 'pausado', 'vencido'))) from todos t) end,
      'filas', coalesce(jsonb_agg(jsonb_build_object(
          'id', z.id, 'nombre', (z.e).nombre, 'categoria', c.nombre, 'icono', c.icono, 'ciudad', (z.e).ciudad, 'estado', z.estado,
          'enviado_en', date_trunc('second', (z.n).enviado_en), 'cambio', case when (z.n).propuesta is not null and (z.n).enviado_en is not null then true end,
          'papeles', case when (z.n).enviado_en is not null and 'papeles' = any (privado.pide_negocio(z.e)) then true end,
          'hasta', date_trunc('second', (z.n).hasta), 'destacado', nullif((z.n).destacado, false),
          'sin_dueno', case when (z.n).dueno_id is null then true end)
        order by z.fila) filter (where z.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('clave', u.clave, 'id', u.id) from pagina u where u.fila = 20) end))
    from pagina z left join public.negocio_categorias c on c.id = (z.e).categoria_id);
end;
$$;
comment on function public.control_negocios is
  'Solo admin: los negocios por revisar, publicados o parados (rechazados, pausados y vencidos), de 20 en 20, y cuántos hay de cada uno en la primera página.';

create function public.control_negocio(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  n public.negocios;
  e public.negocios;
  se_ve jsonb;
  quedaria jsonb;
begin
  perform public.solo_admin();
  select * into n from public.negocios x where x.id = p_id;
  if not found then
    raise exception 'Ese negocio ya no está' using errcode = 'PT404';
  end if;
  e := privado.negocio_propuesto(n);
  se_ve := privado.datos_negocio(n);
  quedaria := privado.datos_negocio(e);
  return jsonb_strip_nulls(jsonb_build_object(
    'id', n.id, 'cambiada_en', n.cambiada_en, 'estado', privado.estado_negocio(n), 'datos', quedaria,
    'pide_papeles', case when 'papeles' = any (privado.pide_negocio(e)) then true end,
    'papeles', case when n.papeles_en is not null then jsonb_build_object('en', date_trunc('second', n.papeles_en), 'por', n.papeles_por) end,
    'dueno', (select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono) from public.perfiles p where p.id = n.dueno_id),
    'enviado_en', date_trunc('second', n.enviado_en), 'publicado_en', date_trunc('second', n.publicado_en), 'hasta', date_trunc('second', n.hasta),
    'destacado', nullif(n.destacado, false), 'motivo', n.motivo, 'parado_motivo', n.parado_motivo,
    'cerrado', case when n.cerrado then jsonb_build_object('hasta', n.cerrado_hasta) end))
    || jsonb_build_object('historial', (
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('que', h.que, 'motivo', h.motivo, 'por', h.por, 'en', date_trunc('second', h.en),
               'antes', h.antes, 'despues', h.despues)) order by h.id desc), '[]')
      from (select * from privado.negocios_cambios c where c.negocio_id = p_id order by c.id desc limit 20) h))
    -- Un null aquí dentro es que ahora no lo tiene.
    || case when n.propuesta is null then '{}' else jsonb_build_object('antes', (
      select jsonb_object_agg(k, se_ve -> k) from jsonb_object_keys(se_ve || quedaria) k where se_ve -> k is distinct from quedaria -> k)) end;
end;
$$;
comment on function public.control_negocio is
  'Solo admin: todo lo de un negocio para decidir. «datos» es como quedaría y «antes», si propone cambios, lo que se ve ahora de lo que cambia. Con quién vio sus papeles y los 20 últimos cambios.';

create function privado.negocio_de_control(p_id uuid)
returns public.negocios
language plpgsql
set search_path = ''
as $$
declare
  n public.negocios;
begin
  perform public.solo_admin();
  perform privado.turno_categorias();
  select * into n from public.negocios x where x.id = p_id for update;
  if not found then
    raise exception 'Ese negocio ya no está' using errcode = 'PT404';
  end if;
  return n;
end;
$$;

-- p_cambiada_en: la de control_negocio(), tal cual. p_papeles: «He visto sus papeles».
create function public.control_negocio_decidir(
  p_id uuid, p_cambiada_en timestamptz, p_decision text, p_motivo text default null, p_papeles boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.negocio_de_control(p_id);
  e public.negocios := privado.negocio_propuesto(n);
  d public.negocios := n;
  el_motivo text := nullif(btrim(p_motivo), '');
  con_papeles boolean := false;
  dias integer;
  aviso text;
begin
  if (p_decision in ('publicar', 'rechazar', 'pausar', 'reanudar', 'destacar', 'no_destacar')) is not true then
    raise exception 'Esa decisión no existe' using errcode = 'invalid_parameter_value';
  end if;
  if p_decision in ('rechazar', 'pausar') and (char_length(el_motivo) between 1 and 300) is not true then
    raise exception 'Falta el motivo, hasta 300 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;

  -- Ya está como se pide: se cortó la respuesta y se repite.
  if (case p_decision
       when 'publicar' then n.estado = 'publicado' and n.enviado_en is null
       when 'rechazar' then n.enviado_en is null and n.motivo is not distinct from el_motivo
       when 'pausar' then n.parado_motivo is not distinct from el_motivo
       when 'reanudar' then n.parado_motivo is null
       when 'destacar' then n.destacado
       else not n.destacado end) then
    return public.control_negocio(p_id);
  end if;
  if n.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: ábrelo otra vez' using errcode = 'PT409', detail = 'cambio';
  end if;
  if (case when p_decision in ('publicar', 'rechazar') then n.enviado_en is null else n.estado <> 'publicado' end) then
    raise exception 'Eso no se puede hacer con este negocio ahora' using errcode = 'PT409', detail = 'estado';
  end if;

  if p_decision = 'publicar' then
    con_papeles := 'papeles' = any (privado.pide_negocio(e));
    if con_papeles and p_papeles is not true then
      raise exception 'Su categoría pide ver los papeles antes de publicarlo' using errcode = 'PT409', detail = 'papeles';
    end if;
    d := e;
    d.propuesta := null;
    d.enviado_en := null;
    d.motivo := null;
    if con_papeles then
      d.papeles_en := now();
      d.papeles_por := coalesce(auth.jwt() ->> 'email', 'administrador');
    end if;
    if n.estado = 'publicado' then
      aviso := 'Ya se ven los cambios de «%s».';
    else
      dias := (privado.valores_funcion('negocios') ->> 'neg_dias')::integer;
      d.estado := 'publicado';
      d.publicado_en := now();
      d.hasta := case when dias > 0 then now() + make_interval(days => dias) end;
      aviso := '«%s» ya está publicado.';
    end if;
  elsif p_decision = 'rechazar' then
    d.enviado_en := null;
    d.motivo := el_motivo;
    if n.estado = 'publicado' then
      aviso := 'No se aprobaron los cambios de «%s». Mira por qué en «Mi negocio».';
    else
      d.estado := 'rechazado';
      aviso := '«%s» todavía no se publica. Mira por qué en «Mi negocio».';
    end if;
  elsif p_decision = 'pausar' then
    d.parado_motivo := el_motivo;
    aviso := '«%s» está en pausa. Mira por qué en «Mi negocio».';
  elsif p_decision = 'reanudar' then
    d.parado_motivo := null;
    aviso := 'Quitamos la pausa de «%s».';
  else
    d.destacado := p_decision = 'destacar';
  end if;

  update public.negocios x
     set (estado, nombre, categoria_id, otras, punto, direccion, ciudad, propuesta, enviado_en, motivo, publicado_en, hasta, parado_motivo, destacado,
          papeles_en, papeles_por, cambiada_en)
       = (d.estado, d.nombre, d.categoria_id, d.otras, d.punto, d.direccion, d.ciudad, d.propuesta, d.enviado_en, d.motivo, d.publicado_en, d.hasta,
          d.parado_motivo, d.destacado, d.papeles_en, d.papeles_por, clock_timestamp())
   where x.id = p_id;
  insert into privado.negocios_cambios (negocio_id, que, antes, despues, motivo, por)
  values (p_id, p_decision, case when p_decision = 'publicar' and n.propuesta is not null then privado.datos_negocio(n) end,
    case when con_papeles then '{"papeles": true}'::jsonb end, case when p_decision in ('rechazar', 'pausar') then el_motivo end, auth.jwt() ->> 'email');
  if aviso is not null then
    perform privado.avisar_dueno(d, format(aviso, d.nombre));
  end if;
  return public.control_negocio(p_id);
end;
$$;
comment on function public.control_negocio_decidir is
  'Solo admin: publicar (o aprobar los cambios), rechazar o pausar con motivo, reanudar, destacar y no_destacar. Si la categoría pide papeles, sin p_papeles no publica: PT409/papeles. Avisa al dueño. Repetirla no cambia nada.';

-- Poner uno nuevo o cambiar uno que ya está. Queda por revisar, con las mismas reglas que si lo mandara el dueño: se publica con
-- control_negocio_decidir(). El borrador de alguien se cambia sin mandarlo.
create function public.control_guardar_negocio(p_id uuid, p_cambiada_en timestamptz, p_datos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios;
  d public.negocios;
  nuevo boolean;
begin
  perform public.solo_admin();
  if p_id is null then
    raise exception 'Falta el identificador del negocio' using errcode = 'invalid_parameter_value';
  end if;
  perform privado.turno_categorias();
  insert into public.negocios (id) values (p_id) on conflict (id) do nothing;
  nuevo := found;
  n := privado.negocio_de_control(p_id);
  d := privado.poner_negocio(n, p_datos, n.dueno_id is null or n.estado <> 'borrador');
  if d.cambiada_en is distinct from n.cambiada_en then
    if not nuevo and n.cambiada_en is distinct from p_cambiada_en then
      raise exception 'Cambió mientras lo mirabas: ábrelo otra vez' using errcode = 'PT409', detail = 'cambio';
    end if;
    insert into privado.negocios_cambios (negocio_id, que, antes, despues, por)
    values (p_id, case when nuevo then 'crear' else 'editar' end, case when not nuevo then privado.datos_negocio(privado.negocio_propuesto(n)) end,
      privado.datos_negocio(privado.negocio_propuesto(d)), auth.jwt() ->> 'email');
  end if;
  return public.control_negocio(p_id);
end;
$$;
comment on function public.control_guardar_negocio is
  'Solo admin: pone un negocio sin dueño o cambia lo que venga en p_datos, como guardar_negocio(), y lo deja por revisar. Repetirla no cambia nada.';

create function public.control_dar_negocio(p_id uuid, p_cambiada_en timestamptz, p_telefono text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  el_telefono text := public.telefono_normal(p_telefono);
  gente uuid[];
  n public.negocios;
begin
  perform public.solo_admin();
  gente := array(select p.id from public.perfiles p where el_telefono <> '' and public.telefono_normal(p.telefono) = el_telefono limit 2);
  if cardinality(gente) = 0 then
    raise exception 'No hay ninguna cuenta con ese teléfono' using errcode = 'PT404', detail = 'telefono';
  elsif cardinality(gente) > 1 then
    raise exception 'Hay varias cuentas con ese teléfono: resuélvelo antes' using errcode = 'PT409', detail = 'varias';
  end if;
  perform privado.turno_categorias();
  perform 1 from public.perfiles p where p.id = gente[1] for no key update;
  n := privado.negocio_de_control(p_id);
  if n.dueno_id is not distinct from gente[1] then
    return public.control_negocio(p_id);
  elsif n.dueno_id is not null then
    raise exception 'Ese negocio ya tiene dueño' using errcode = 'PT409', detail = 'dueno';
  elsif n.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: ábrelo otra vez' using errcode = 'PT409', detail = 'cambio';
  elsif (select count(*) from public.negocios x where x.dueno_id = gente[1]) >= (privado.valores_funcion('negocios') ->> 'neg_por_persona')::integer then
    raise exception 'Esa persona ya tiene los negocios que caben' using errcode = 'PT409', detail = 'tope';
  end if;
  update public.negocios x set dueno_id = gente[1], cambiada_en = clock_timestamp() where x.id = p_id returning x.* into n;
  insert into privado.negocios_cambios (negocio_id, que, por) values (p_id, 'dar', auth.jwt() ->> 'email');
  perform privado.avisar_dueno(n, format('«%s» ya es tuyo: míralo en «Mi negocio».', (privado.negocio_propuesto(n)).nombre));
  return public.control_negocio(p_id);
end;
$$;
comment on function public.control_dar_negocio is 'Solo admin: pasa un negocio sin dueño a la cuenta que tiene ese teléfono.';

-- ---------------------------------------------------------------------------------------------
-- Cuántos hay en marcha, al ir a apagarla
-- ---------------------------------------------------------------------------------------------

create function privado.en_marcha_negocios()
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.negocios n where n.enviado_en is not null or privado.estado_negocio(n) = 'publicado';
$$;

-- ---------------------------------------------------------------------------------------------
-- Permisos
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.estado_negocio, privado.negocio_propuesto, privado.pide_negocio, privado.falta_en_negocio, privado.datos_negocio,
  privado.negocio_del_dueno, privado.avisar_dueno, privado.vale_horario, privado.negocio_con, privado.turno_categorias, privado.poner_negocio,
  privado.mi_negocio, privado.negocio_de_control, privado.en_marcha_negocios from public, anon, authenticated;
revoke execute on function public.negocio_listas, public.negocio, public.mis_negocios, public.guardar_negocio, public.enviar_negocio, public.pausar_negocio,
  public.abrir_negocio, public.control_categorias, public.control_negocios, public.control_negocio, public.control_negocio_decidir,
  public.control_guardar_negocio, public.control_dar_negocio from public, anon;
grant execute on function public.negocio_listas, public.negocio, public.mis_negocios, public.guardar_negocio, public.enviar_negocio, public.pausar_negocio,
  public.abrir_negocio, public.control_categorias, public.control_negocios, public.control_negocio, public.control_negocio_decidir,
  public.control_guardar_negocio, public.control_dar_negocio to authenticated;
