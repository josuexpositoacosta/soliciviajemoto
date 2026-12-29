-- Negocios, la segunda parte de la base (8F2): buscar cerca, lo que vende con la fecha de su precio, visitas y llamadas, denuncias, renovar,
-- borrar, la limpieza, y que un negocio cuente como invitado. Reglas: docs/17-ola-8.md, «5 · Negocios» y «3 · Referidos».
--
-- El catálogo entero (clase, sección, unidad, «Hay») es la 8F9: añade columnas y claves a lo de aquí. Sigue sin desde_version y no se enciende.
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

insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, inicial, mayor_que, titulo, que_cambia, grupo, unidad, unidad_una) values
  ('negocios', 11, 'neg_km', 'numero', 1, 50, '5', null, 'A cuántos km se busca', 'Desde la búsqueda siguiente.', 'Al buscar', 'km', null),
  ('negocios', 12, 'neg_km_lejos', 'numero', 2, 200, '20', 'neg_km', 'Km con «Buscar más lejos»', 'Desde la búsqueda siguiente.', 'Al buscar', 'km', null),
  ('negocios', 13, 'neg_aviso_dias', 'numero', 1, 30, '7', null, 'Días antes de vencer con que se avisa',
   'Desde ese día el dueño puede renovar.', 'Cuánto tiempo se ve', 'días', 'día'),
  ('negocios', 14, 'neg_denuncias_dia', 'numero', 1, 50, '5', null, 'Denuncias que puede mandar una persona al día', 'Desde ese momento.',
   'Las denuncias', 'denuncias', 'denuncia');
insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, letras_min, letras_max, dato, inicial, titulo, que_cambia, grupo) values
  ('negocios', 15, 'neg_denuncias', 'fichas', 1, 10, 2, 40, 'Explicación',
   '[{"nombre": "El precio no es ese", "dato": "Cobran otra cosa", "icono": "dinero", "orden": 1, "activa": true},
     {"nombre": "Ya no existe o se mudó", "dato": "No está donde dice", "icono": "sitio", "orden": 2, "activa": true},
     {"nombre": "El teléfono no sirve", "dato": "No contesta o es de otro", "icono": "telefono", "orden": 3, "activa": true},
     {"nombre": "Vende algo prohibido", "dato": "O engaña a la gente", "icono": "prohibido", "orden": 4, "activa": true}]',
   'Motivos para denunciar', 'Las ya mandadas guardan el suyo.', 'Las denuncias');
update public.funciones f set grupos = f.grupos || array['Al buscar', 'Las denuncias'] where f.clave = 'negocios';

insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('limpieza', 18, 'lim_borradores_dias', 'numero', 30, 365, '90', 'Negocios', 'días', 'día', 'Negocios a medias o rechazados',
   'Cuenta desde el último cambio. Los que esperan que los mires no se borran.'),
  ('limpieza', 19, 'lim_vencidos_meses', 'numero', 3, 60, '12', 'Negocios', 'meses', 'mes', 'Negocios vencidos sin renovar',
   'Se van con todo lo suyo. Hasta entonces se pueden renovar.'),
  ('limpieza', 20, 'lim_denuncias_meses', 'numero', 3, 60, '12', 'Negocios', 'meses', 'mes', 'Denuncias ya vistas',
   'Las que nadie ha mirado no se borran.'),
  ('limpieza', 21, 'lim_visitas_meses', 'numero', 2, 60, '13', 'Negocios', 'meses', 'mes', 'Visitas y llamadas de cada negocio',
   'Son totales por día, sin decir de quién.');
update public.funciones f set grupos = array_append(f.grupos, 'Negocios') where f.clave = 'limpieza';

select pg_temp.cambiar('privado.reglas_limpieza()', $v$(31, 'lim_ayuda_dias', true, 'privado.contactos_ayuda', 'delete from privado.contactos_ayuda x', 'x.apagado_en < $1');$v$,
  $n$(31, 'lim_ayuda_dias', true, 'privado.contactos_ayuda', 'delete from privado.contactos_ayuda x', 'x.apagado_en < $1'),

    -- Lo que cuelga de un negocio se va con él.
    (32, 'lim_borradores_dias', true, 'public.negocios', 'delete from public.negocios x', $r$x.estado in ('borrador', 'rechazado') and x.cambiada_en < $1$r$),
    (33, 'lim_vencidos_meses', true, 'public.negocios', 'delete from public.negocios x', $r$x.estado = 'publicado' and x.hasta < $1$r$),
    (34, 'lim_denuncias_meses', true, 'public.negocio_denuncias', 'delete from public.negocio_denuncias x', 'x.resuelta_en < $1'),
    (35, 'lim_visitas_meses', true, 'public.negocio_visitas', 'delete from public.negocio_visitas x',
     $r$x.dia < ($1 at time zone 'America/Havana')::date$r$),
    (36, 'lim_ajustes_anos', true, 'privado.negocios_cambios', 'delete from privado.negocios_cambios x', 'x.en < $1');$n$);
select pg_temp.cambiar('privado.olvidar_lo_demas(integer)', $v$'lim_notas_meses', 'lim_novedades_dias']$v$,
  $n$'lim_notas_meses', 'lim_novedades_dias', 'lim_borradores_dias', 'lim_vencidos_meses', 'lim_denuncias_meses', 'lim_visitas_meses']$n$);

-- ---------------------------------------------------------------------------------------------
-- Lo que se busca, tal como suena
-- ---------------------------------------------------------------------------------------------

-- Las reglas de lib/features/lugares/texto_lugares.dart: b/v, s/c/z/x, ll/y, qu/k, g/j, h muda y letras dobles. La «ch» queda como «c».
create function privado.suena(p_texto text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  t text := regexp_replace(public.nombre_normal(p_texto), '[^a-z0-9]+', ' ', 'g');
begin
  t := replace(replace(t, 'ch', 'C'), 'ph', 'f');
  t := regexp_replace(t, 'c(?=[ei])', 's', 'g');
  t := replace(replace(replace(t, 'qu', 'k'), 'q', 'k'), 'c', 'k');
  t := regexp_replace(regexp_replace(replace(t, 'h', ''), 'g(?=[ei])', 'j', 'g'), 'gu(?=[ei])', 'g', 'g');
  t := replace(regexp_replace(t, 'y\M', 'i', 'g'), 'll', 'y');
  t := regexp_replace(translate(t, 'vwzx', 'buss'), 'n(?=[bp])', 'm', 'g');
  return btrim(lower(regexp_replace(t, '([a-z])\1+', '\1', 'g')));
end;
$$;

alter table public.negocios
  add column avisado timestamptz,
  add column busca text generated always as (privado.suena(coalesce(nombre, '') || ' ' || coalesce(descripcion, ''))) stored;
comment on column public.negocios.avisado is 'El «hasta» del que ya se le avisó. Al renovar cambia «hasta», y se vuelve a avisar.';
comment on column public.negocios.busca is 'Nombre y descripción aprobados, tal como suenan.';
create index negocios_punto_idx on public.negocios using gist (punto) where estado = 'publicado';
-- fastupdate apagado: con los cambios sin ordenar, cada búsqueda los repasa todos. Se busca mucho más de lo que se cambia.
create index negocios_busca_idx on public.negocios using gin (busca extensions.gin_trgm_ops) with (fastupdate = off) where estado = 'publicado';

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

create table public.negocio_productos (
  negocio_id uuid not null references public.negocios (id) on delete cascade,
  -- Lo crea el teléfono. Con el negocio en la clave, el de otro no choca ni se nota.
  id         uuid not null,
  nombre     text not null check (char_length(nombre) between 2 and 60),
  precio     integer check (precio between 1 and 9999999),
  precio_de  date,
  busca      text generated always as (privado.suena(nombre)) stored,
  creado_en  timestamptz not null default clock_timestamp(),
  primary key (negocio_id, id),
  check ((precio is null) = (precio_de is null))
);
comment on table public.negocio_productos is 'Lo que vende y los servicios que ofrece cada negocio. La app no cobra: el precio lo dice el dueño.';
comment on column public.negocio_productos.precio is 'En CUP. Vacío: no lo ha dicho.';
comment on column public.negocio_productos.precio_de is 'El día de Cuba en que el dueño lo puso o dijo que sigue igual. A los «neg_dias_precio» deja de enseñarse.';
create index negocio_productos_busca_idx on public.negocio_productos using gin (busca extensions.gin_trgm_ops) with (fastupdate = off);

create table public.negocio_visitas (
  negocio_id uuid not null references public.negocios (id) on delete cascade,
  dia        date not null,
  visitas    integer not null default 0,
  llamadas   integer not null default 0,
  primary key (negocio_id, dia)
);
comment on table public.negocio_visitas is 'Cuánta gente abrió su ficha y cuánta tocó «Llamar» o «WhatsApp» cada día de Cuba, sin decir quién.';

create table privado.negocio_contados (
  negocio_id uuid not null references public.negocios (id) on delete cascade,
  dia        date not null,
  que        text not null check (que in ('visita', 'llamada')),
  marca      bytea not null,
  primary key (negocio_id, dia, que, marca)
);
comment on table privado.negocio_contados is 'Lo que ya se sumó en negocio_visitas, sin nombres. Se borra a la semana.';

create table public.negocio_denuncias (
  id           uuid primary key,
  negocio_id   uuid not null references public.negocios (id) on delete cascade,
  usuario_id   uuid not null references public.perfiles (id) on delete cascade,
  motivo       text not null check (char_length(motivo) between 2 and 40),
  nota         text check (char_length(nota) between 1 and 300),
  en           timestamptz not null default now(),
  resuelta_en  timestamptz,
  resuelta_por text,
  check ((resuelta_en is null) = (resuelta_por is null))
);
comment on table public.negocio_denuncias is 'Lo que la gente dice que está mal en un negocio. Solo lo ve control: al dueño no se le dice ni que la hay.';
create unique index negocio_denuncias_abierta_idx on public.negocio_denuncias (negocio_id, usuario_id) where resuelta_en is null;
create index negocio_denuncias_negocio_idx on public.negocio_denuncias (negocio_id);
create index negocio_denuncias_usuario_idx on public.negocio_denuncias (usuario_id, en);

alter table public.negocio_productos enable row level security;
alter table public.negocio_visitas enable row level security;
alter table privado.negocio_contados enable row level security;
alter table public.negocio_denuncias enable row level security;
revoke all on public.negocio_productos, public.negocio_visitas, privado.negocio_contados, public.negocio_denuncias from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Lo que vende
-- ---------------------------------------------------------------------------------------------

-- Los precios de antes de ese día ya no se enseñan.
create function privado.precio_desde()
returns date
language sql
stable
set search_path = ''
as $$
  select (now() at time zone 'America/Havana')::date - (privado.valores_funcion('negocios') ->> 'neg_dias_precio')::integer;
$$;

-- p_todo: para su dueño, que ve también el precio caducado, marcado.
create function privado.ver_articulo(a public.negocio_productos, p_desde date, p_todo boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object('id', a.id, 'nombre', a.nombre,
    'precio', case when p_todo or a.precio_de >= p_desde then a.precio end, 'de', case when p_todo or a.precio_de >= p_desde then a.precio_de end,
    'viejo', case when p_todo and a.precio_de < p_desde then true end));
$$;

-- Para la ficha: cuántos hay y los 3 primeros. Vacío si no ha puesto ninguno.
create function privado.primeros_articulos(p_negocio uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object('cuantos', max(x.cuantos), 'filas', jsonb_agg(privado.ver_articulo(x.a, d.desde, false) - 'id' order by x.creado_en, x.id))
  from (select a, a.creado_en, a.id, count(*) over () as cuantos from public.negocio_productos a
        where a.negocio_id = p_negocio order by a.creado_en, a.id limit 3) x
  cross join (select privado.precio_desde() as desde) d
  having count(*) > 0;
$$;

-- Para el dueño: cuántos tiene, cuántos precios, cuántos ya no se ven y hasta qué día se ve el que antes caduca. Vacío si ninguno.
create function privado.resumen_articulos(p_negocio uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object('cuantos', count(*), 'precios', count(a.precio), 'viejos', nullif(count(*) filter (where a.precio_de < d.desde), 0),
    'hasta', min(a.precio_de) filter (where a.precio_de >= d.desde) + ((now() at time zone 'America/Havana')::date - d.desde)))
  from public.negocio_productos a cross join (select privado.precio_desde() as desde) d
  where a.negocio_id = p_negocio group by d.desde;
$$;

-- «precio» ya se puede exigir. A uno que puso un administrador y aún no tiene dueño, no: nadie le ha dicho sus precios.
select pg_temp.cambiar('privado.falta_en_negocio(public.negocios)', $v$case when 'horario' = any (p.pide)$v$,
  $n$case when 'precio' = any (p.pide) and n.dueno_id is not null
              and not exists (select 1 from public.negocio_productos a where a.negocio_id = n.id and a.precio is not null) then 'precio' end,
    case when 'horario' = any (p.pide)$n$);

-- p_lote: solo lo que cambia, [{"id", "nombre", "precio"}] o {"id", "borrar": true}. Todo o nada: si uno está mal, su id va en «hint».
create function public.guardar_articulos(p_id uuid, p_lote jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
  tope integer := (privado.valores_funcion('negocios') ->> 'neg_productos')::integer;
  habia integer := (select count(*) from public.negocio_productos x where x.negocio_id = p_id);
  a public.negocio_productos;
  e jsonb;
  fallo text;
begin
  if jsonb_typeof(p_lote) is distinct from 'array' or jsonb_array_length(p_lote) > 100 then
    raise exception 'Manda los artículos en una lista, 100 como mucho' using errcode = 'invalid_parameter_value';
  end if;
  for e in select x from jsonb_array_elements(p_lote) x loop
    if (jsonb_typeof(e) = 'object' and pg_input_is_valid(e ->> 'id', 'uuid') and e - array['id', 'nombre', 'precio', 'borrar'] = '{}'
        and (not e ? 'borrar' or jsonb_typeof(e -> 'borrar') = 'boolean')) is not true then
      raise exception 'Ese artículo no se entiende' using errcode = 'invalid_parameter_value', hint = coalesce(e ->> 'id', '');
    end if;
    if (e ->> 'borrar')::boolean then
      delete from public.negocio_productos x where x.negocio_id = p_id and x.id = (e ->> 'id')::uuid;
      continue;
    end if;
    select * into a from public.negocio_productos x where x.negocio_id = p_id and x.id = (e ->> 'id')::uuid;
    if e ? 'nombre' or a.id is null then
      a.nombre := btrim(e ->> 'nombre');
      fallo := privado.fallo_de_texto(to_jsonb(coalesce(a.nombre, '')), 2, 60, null);
      if fallo is not null then
        raise exception 'Nombre: %', fallo using errcode = 'check_violation', detail = 'nombre', hint = e ->> 'id';
      end if;
    end if;
    if e ? 'precio' then
      if e -> 'precio' <> 'null' and (jsonb_typeof(e -> 'precio') = 'number' and e ->> 'precio' ~ '^[1-9][0-9]{0,6}$') is not true then
        raise exception 'El precio va en CUP, sin centavos' using errcode = 'check_violation', detail = 'precio', hint = e ->> 'id';
      end if;
      a.precio := (e ->> 'precio')::integer;
      a.precio_de := case when a.precio is not null then (now() at time zone 'America/Havana')::date end;
    end if;
    insert into public.negocio_productos as x (negocio_id, id, nombre, precio, precio_de) values (p_id, (e ->> 'id')::uuid, a.nombre, a.precio, a.precio_de)
    on conflict (negocio_id, id) do update set nombre = excluded.nombre, precio = excluded.precio, precio_de = excluded.precio_de;
  end loop;
  if (select count(*) from public.negocio_productos x where x.negocio_id = p_id) > greatest(tope, habia) then
    raise exception 'Caben % entre productos y servicios', tope using errcode = 'PT409', detail = 'tope';
  end if;
  return privado.resumen_articulos(p_id);
end;
$$;
comment on function public.guardar_articulos is
  'El dueño pone, cambia o borra artículos de su negocio, solo los que manda. Poner un precio lo deja con la fecha de hoy. Se ve al momento. Devuelve el resumen: {cuantos, precios, viejos, hasta}.';

create function public.confirmar_precios(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
  hoy date := (now() at time zone 'America/Havana')::date;
begin
  update public.negocio_productos a set precio_de = hoy where a.negocio_id = n.id and a.precio_de < hoy;
  return privado.resumen_articulos(n.id);
end;
$$;
comment on function public.confirmar_precios is '«Mis precios siguen igual»: todos los de ese negocio quedan con la fecha de hoy.';

-- De 30 en 30, en el orden en que los puso. p_tras: el de la respuesta anterior, tal cual.
create function public.negocio_articulos(p_id uuid, p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  n public.negocios;
  es_mio boolean;
  desde date := privado.precio_desde();
begin
  perform privado.exigir_funcion('negocios');
  select * into n from public.negocios x where x.id = p_id;
  es_mio := coalesce(n.dueno_id = auth.uid(), false);
  if n.id is null or not es_mio and privado.estado_negocio(n) <> 'publicado' then
    raise exception 'Ese negocio ya no está' using errcode = 'PT404';
  end if;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with pagina as materialized (
      select a, a.creado_en, a.id, row_number() over (order by a.creado_en, a.id) as fila from public.negocio_productos a
      where a.negocio_id = p_id and (p_tras is null or (a.creado_en, a.id) > ((p_tras ->> 'en')::timestamptz, (p_tras ->> 'id')::uuid))
      order by a.creado_en, a.id limit 31
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'filas', coalesce(jsonb_agg(privado.ver_articulo(z.a, desde, es_mio) order by z.fila) filter (where z.fila <= 30), '[]'),
      'tras', case when count(*) > 30 then (select jsonb_build_object('en', u.creado_en, 'id', u.id) from pagina u where u.fila = 30) end))
    from pagina z);
end;
$$;
comment on function public.negocio_articulos is
  'Lo que vende un negocio publicado, de 30 en 30. El precio caducado no sale; a su dueño sí, con «viejo», y también antes de publicarlo.';

-- ---------------------------------------------------------------------------------------------
-- Buscar cerca
-- ---------------------------------------------------------------------------------------------

-- El orden es la distancia exacta al punto de la búsqueda y el id, y p_tras dice por dónde iba: si uno aparece, se pausa o se borra entre dos
-- páginas, los demás ni se repiten ni se saltan.
create function public.negocios_cerca(
  p_lat double precision, p_lon double precision, p_categoria integer default null, p_texto text default null, p_lejos boolean default false,
  p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
set jit = off
-- La distancia de «tras» tiene que ir entera: la base la escribe redondeada, y se saltaba a los que están en el mismo sitio.
set extra_float_digits = 1
as $$
declare
  aqui extensions.geography;
  ajustes jsonb;
  metros double precision;
  desde date;
  t text := nullif(privado.suena(left(p_texto, 60)), '');
  corta boolean := char_length(t) <= 4; -- «pan» no es «pantalón»
  suyas smallint[] := '{}';
  flojo boolean := coalesce((p_tras ->> 'flojo')::boolean, false);
  salen jsonb;
  la_d double precision;
  el_id uuid;
begin
  perform privado.exigir_funcion('negocios');
  if (p_lat between -90 and 90 and p_lon between -180 and 180) is not true then
    raise exception 'Falta el sitio desde donde buscar' using errcode = 'check_violation', detail = 'sitio';
  end if;
  if btrim(p_texto) <> '' and coalesce(char_length(t), 0) < 2 then
    raise exception 'Escribe al menos dos letras' using errcode = 'check_violation', detail = 'texto';
  end if;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'd', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  la_d := (p_tras ->> 'd')::double precision;
  el_id := (p_tras ->> 'id')::uuid;
  aqui := extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography;
  ajustes := privado.valores_funcion('negocios');
  metros := 1000 * (ajustes ->> case when p_lejos then 'neg_km_lejos' else 'neg_km' end)::integer;
  desde := privado.precio_desde();
  loop
    perform set_config('pg_trgm.word_similarity_threshold', case when flojo then '0.4' else '0.6' end, true);
    if t is not null then
      suyas := array(select c.id from public.negocio_categorias c cross join privado.suena(c.nombre) s
                     where c.activa and s operator(extensions.%>) t and (not corta or extensions.strict_word_similarity(t, s) >= 0.5));
    end if;

    salen := (
      with hallados as materialized (
        select x.id from public.negocios x
        where x.estado = 'publicado' and x.busca operator(extensions.%>) t and (not corta or extensions.strict_word_similarity(t, x.busca) >= 0.5)
        union
        select a.negocio_id from public.negocio_productos a
        where a.busca operator(extensions.%>) t and (not corta or extensions.strict_word_similarity(t, a.busca) >= 0.5)
      ),
      cerca as materialized (
        select x as n, x.id, x.punto operator(extensions.<->) aqui as d
        from public.negocios x
        where x.estado = 'publicado' and extensions.st_dwithin(x.punto, aqui, metros)
          and (p_categoria is null or x.categoria_id = p_categoria or p_categoria = any (x.otras))
          and (t is null or x.categoria_id = any (suyas) or x.otras && suyas or x.id in (select h.id from hallados h))
          and (la_d is null or (x.punto operator(extensions.<->) aqui, x.id) > (la_d, el_id))
          and privado.estado_negocio(x) = 'publicado'
        order by x.punto operator(extensions.<->) aqui, x.id limit 21
      ),
      pagina as materialized (select c.*, row_number() over (order by c.d, c.id) as fila from cerca c)
      select jsonb_strip_nulls(jsonb_build_object(
        'filas', coalesce(jsonb_agg(jsonb_build_object(
            'id', z.id, 'nombre', (z.n).nombre, 'categoria', (z.n).categoria_id,
            'lat', round(extensions.st_y((z.n).punto::extensions.geometry)::numeric, 5), 'lon', round(extensions.st_x((z.n).punto::extensions.geometry)::numeric, 5),
            'horario', (z.n).horario, 'destacado', nullif((z.n).destacado, false),
            'articulo', case when p.id is not null then privado.ver_articulo(p.a, desde, false) - 'id' end)
          order by z.fila) filter (where z.fila <= 20), '[]'),
        'tras', case when count(*) > 20 then (select jsonb_build_object('d', u.d, 'id', u.id, 'flojo', nullif(flojo, false)) from pagina u where u.fila = 20) end))
      from pagina z
      -- El que más se parece a lo escrito; si no se busca ninguno, el primero con precio.
      left join lateral (
        select a, a.id from public.negocio_productos a where a.negocio_id = z.id
        order by case when a.busca operator(extensions.%>) t then extensions.word_similarity(t, a.busca) end desc nulls last,
                 coalesce(a.precio_de >= desde, false) desc, a.creado_en, a.id limit 1) p on z.fila <= 20);
    -- Si no sale nada con una palabra, otra vez con más faltas: «acite». Con varias no: «batería de moto» daría «goma de moto».
    exit when flojo or p_tras is not null or corta is not false or strpos(t, ' ') > 0 or salen -> 'filas' <> '[]';
    flojo := true;
  end loop;
  return salen;
end;
$$;
comment on function public.negocios_cerca is
  'Los negocios que se ven, del más cerca al más lejos y de 20 en 20, a «neg_km» o, con p_lejos, a «neg_km_lejos». p_texto busca en el nombre, la descripción, la categoría y lo que vende, aunque falten tildes o letras. p_tras: el de la respuesta anterior, con los mismos datos.';

-- ---------------------------------------------------------------------------------------------
-- La ficha y las listas, con lo nuevo
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.negocio(uuid)', $v$jsonb_build_object('id', n.id) || privado.datos_negocio(n);$v$,
  $n$jsonb_build_object('id', n.id) || privado.datos_negocio(n)
    || jsonb_strip_nulls(jsonb_build_object('articulos', privado.primeros_articulos(n.id)));$n$);
comment on function public.negocio is
  'La ficha de un negocio publicado, con lo aprobado, cuántos artículos tiene y los 3 primeros. PT404 si no existe o no se ve.';

select pg_temp.cambiar('public.negocio_listas(text)', $v$'otras', privado.valores_funcion('negocios') -> 'neg_otras',$v$,
  $n$'otras', privado.valores_funcion('negocios') -> 'neg_otras',
      'km', jsonb_build_array(privado.valores_funcion('negocios') -> 'neg_km', privado.valores_funcion('negocios') -> 'neg_km_lejos'),
      'denuncias', (select jsonb_agg(d - array['orden', 'activa'] order by (d ->> 'orden')::integer)
                    from jsonb_array_elements(privado.valores_funcion('negocios') -> 'neg_denuncias') d where (d ->> 'activa')::boolean),$n$);
comment on function public.negocio_listas is
  'Las categorías encendidas en su orden, con lo que pide cada una, cuántas de más se pueden poner («otras»), a cuántos km se busca y con «más lejos» («km»), los motivos para denunciar y su versión «v». Vacío si el teléfono ya la tiene.';

-- ---------------------------------------------------------------------------------------------
-- Visitas y llamadas
-- ---------------------------------------------------------------------------------------------

-- Cada elemento: {"negocio": uuid, "que": "visita" | "llamada", "hace_s": segundos desde el toque}. Lo que no se entiende o ya no existe se
-- salta sin fallar, como en registrar_contactos().
create function public.contar_negocios(p_lote jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
begin
  perform privado.exigir_funcion('negocios');
  if jsonb_typeof(p_lote) is distinct from 'array' or jsonb_array_length(p_lote) > 50 then
    raise exception 'Manda los toques en una lista, 50 como mucho' using errcode = 'invalid_parameter_value';
  end if;
  with toques as (
    select distinct n.id, x.que, (x.en at time zone 'America/Havana')::date as dia
    from (
      select case when pg_input_is_valid(c ->> 'negocio', 'uuid') then (c ->> 'negocio')::uuid end as negocio, c ->> 'que' as que,
             case when c ->> 'hace_s' ~ '^-?[0-9]{1,9}$' then now() - make_interval(secs => greatest(0, (c ->> 'hace_s')::integer)) end as en
      from jsonb_array_elements(p_lote) c) x
    join public.negocios n on n.id = x.negocio
    where n.estado = 'publicado' and n.dueno_id is distinct from yo and x.que in ('visita', 'llamada')
      and x.en > greatest(now() - interval '7 days', n.publicado_en - interval '1 minute')
  ),
  nuevos as (
    insert into privado.negocio_contados (negocio_id, dia, que, marca)
    select q.id, q.dia, q.que, public.resumen(yo::text || q.id::text) from toques q order by 1, 2, 3
    on conflict do nothing returning negocio_id, dia, que
  )
  insert into public.negocio_visitas as v (negocio_id, dia, visitas, llamadas)
  select w.negocio_id, w.dia, count(*) filter (where w.que = 'visita'), count(*) filter (where w.que = 'llamada')
  from nuevos w group by w.negocio_id, w.dia order by w.negocio_id, w.dia
  on conflict (negocio_id, dia) do update set visitas = v.visitas + excluded.visitas, llamadas = v.llamadas + excluded.llamadas;
end;
$$;
comment on function public.contar_negocios is
  'El teléfono manda, en grupo, las fichas que abrió y los toques en «Llamar» o «WhatsApp». Repetir el envío no cuenta de más. A los 7 días ya no se cuentan.';

-- ---------------------------------------------------------------------------------------------
-- Denunciar
-- ---------------------------------------------------------------------------------------------

-- p_id lo crea el teléfono. El motivo es texto y no se compara con la lista: la del teléfono puede ser la de ayer.
create function public.denunciar_negocio(p_id uuid, p_negocio uuid, p_motivo text, p_nota text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  n public.negocios;
  el_motivo text := btrim(p_motivo);
  la_nota text := nullif(btrim(regexp_replace(p_nota, '[[:cntrl:]]+', ' ', 'g')), '');
  tope integer := (privado.valores_funcion('negocios') ->> 'neg_denuncias_dia')::integer;
begin
  perform privado.exigir_funcion('negocios');
  if p_id is null then
    raise exception 'Falta el identificador' using errcode = 'invalid_parameter_value';
  end if;
  if privado.fallo_de_texto(to_jsonb(coalesce(el_motivo, '')), 2, 40, null) is not null then
    raise exception 'Elige qué está mal' using errcode = 'check_violation', detail = 'motivo';
  end if;
  if char_length(la_nota) > 300 then
    raise exception 'La nota lleva 300 letras como mucho' using errcode = 'check_violation', detail = 'nota';
  end if;
  -- De una en una por persona.
  perform 1 from public.perfiles p where p.id = yo for no key update;
  if exists (select 1 from public.negocio_denuncias d where d.id = p_id) then
    return;
  end if;
  select * into n from public.negocios x where x.id = p_negocio for key share;
  if n.id is null or n.estado <> 'publicado' then
    raise exception 'Ese negocio ya no está' using errcode = 'PT404';
  elsif n.dueno_id = yo then
    raise exception 'Ese negocio es tuyo: puedes cambiarlo o cerrarlo' using errcode = 'check_violation', detail = 'propio';
  end if;
  update public.negocio_denuncias d set motivo = el_motivo, nota = la_nota
  where d.negocio_id = p_negocio and d.usuario_id = yo and d.resuelta_en is null;
  if found then
    return;
  end if;
  if (select count(*) from public.negocio_denuncias d where d.usuario_id = yo and d.en > now() - interval '1 day') >= tope then
    raise exception 'Has mandado muchas denuncias hoy: vuelve a intentarlo mañana' using errcode = 'PT409', detail = 'muchas';
  end if;
  insert into public.negocio_denuncias (id, negocio_id, usuario_id, motivo, nota) values (p_id, p_negocio, yo, el_motivo, la_nota);
end;
$$;
comment on function public.denunciar_negocio is
  'Avisa a control de lo que está mal en un negocio. Si ya tenía una sin mirar, cambia esa. El dueño no se entera. Repetirla no cambia nada.';

-- ---------------------------------------------------------------------------------------------
-- Vencer, renovar y borrar
-- ---------------------------------------------------------------------------------------------

create function privado.se_puede_renovar(n public.negocios)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(n.estado = 'publicado'
    and n.hasta <= now() + make_interval(days => (privado.valores_funcion('negocios') ->> 'neg_aviso_dias')::integer), false);
$$;

-- Con «neg_dias» a 0 ya no vence.
create function privado.hasta_al_renovar(n public.negocios)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when x.dias > 0 then greatest(n.hasta, now() + make_interval(days => x.dias)) end
  from (select (privado.valores_funcion('negocios') ->> 'neg_dias')::integer as dias) x;
$$;

select pg_temp.cambiar('privado.negocio_del_dueno(public.negocios)', $v$'hasta', date_trunc('second', n.hasta),$v$,
  $n$'hasta', date_trunc('second', n.hasta), 'renovar', nullif(privado.se_puede_renovar(n), false),
    'articulos', privado.resumen_articulos(n.id),
    'semana', case when n.publicado_en is not null then (
      select jsonb_build_object('visitas', coalesce(sum(v.visitas), 0), 'llamadas', coalesce(sum(v.llamadas), 0)) from public.negocio_visitas v
      where v.negocio_id = n.id and v.dia > (now() at time zone 'America/Havana')::date - 7) end,$n$);

create function public.renovar_negocio(p_id uuid)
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
  if privado.se_puede_renovar(n) then
    update public.negocios x set hasta = privado.hasta_al_renovar(n), cambiada_en = clock_timestamp() where x.id = p_id returning x.* into n;
  end if;
  return privado.negocio_del_dueno(n);
end;
$$;
comment on function public.renovar_negocio is
  'El dueño dice que sigue abierto: se ve «neg_dias» más desde hoy, también si ya venció. Antes de los «neg_aviso_dias» no cambia nada, ni al repetirla.';

create function public.borrar_negocio(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform privado.exigir_funcion('negocios');
  perform privado.turno_categorias();
  delete from public.negocios x where x.id = p_id and x.dueno_id = auth.uid();
end;
$$;
comment on function public.borrar_negocio is
  'El dueño borra su negocio, en el estado que esté, con sus artículos, visitas, denuncias e historial. No se recupera. Repetirla no falla.';

-- ---------------------------------------------------------------------------------------------
-- Que cuente como invitado
-- ---------------------------------------------------------------------------------------------

alter table public.referidos
  drop constraint referidos_clase_check, add constraint referidos_clase_check check (clase in ('conductor', 'cliente', 'negocio')),
  drop constraint referidos_dudas_check, add constraint referidos_dudas_check check (dudas <@ array['telefono', 'aparato', 'chapa', 'viajes', 'negocio']),
  add column contado_dia date;
comment on column public.referidos.clase is
  'Qué era el invitado al apuntarse. «conductor» y «cliente» suman viajes; «negocio», los días que se ve: entonces «viajes» y «viajes_meta» son días.';
comment on column public.referidos.contado_dia is 'De un negocio: el último día de Cuba que sumó.';

-- Quien tiene un negocio puede poner un código aunque los clientes no cuenten.
select pg_temp.cambiar('privado.puede_invitar(uuid)', $v$or exists (select 1 from public.referidos r where r.invitado_id = p_usuario);$v$,
  $n$or exists (select 1 from public.referidos r where r.invitado_id = p_usuario)
      or exists (select 1 from public.negocios n where n.dueno_id = p_usuario);$n$);
-- Un cliente que pone un negocio es nuevo desde que lo empieza. Un conductor no: él ya cuenta por sus viajes.
select pg_temp.cambiar('privado.codigo_hasta(uuid)', '(select privado.alta_para_invitar(p_usuario) as en) a;',
  $n$(select greatest(privado.alta_para_invitar(p_usuario), (
      select min(n.creado_en) from public.negocios n join public.perfiles p on p.id = n.dueno_id
      where n.dueno_id = p_usuario and p.rol = 'cliente')) as en) a;$n$);
-- Su plazo es para publicarlo: los días publicado se cuentan aparte.
select pg_temp.cambiar('public.poner_codigo(text)',
  $v$values (invita, yo, el_rol::text, (ajustes ->> 'ref_viajes')::integer, now() + make_interval(days => (ajustes ->> 'ref_plazo')::integer));$v$,
  $n$select invita, yo, case when x.negocio then 'negocio' else el_rol::text end,
         (ajustes ->> case when x.negocio then 'ref_dias_negocio' else 'ref_viajes' end)::integer,
         now() + make_interval(days => (ajustes ->> 'ref_plazo')::integer + case when x.negocio then (ajustes ->> 'ref_dias_negocio')::integer else 0 end)
  from (select el_rol = 'cliente' and exists (select 1 from public.negocios n where n.dueno_id = yo) as negocio) x;$n$);

-- Los días van con otro nombre: una app que no lo sepa no dice «viajes».
select pg_temp.cambiar('privado.mi_invitacion(uuid)', 'select r.viajes, r.viajes_meta,', 'select r.clase, r.viajes, r.viajes_meta,');
select pg_temp.cambiar('privado.mi_invitacion(uuid)', $v$'viajes', x.viajes_meta,
    'faltan', case when x.estado = 'apuntado' then x.viajes_meta - x.viajes end,$v$,
  $n$case when x.clase = 'negocio' then 'dias' else 'viajes' end, x.viajes_meta,
    case when x.clase = 'negocio' then 'faltan_dias' else 'faltan' end, case when x.estado = 'apuntado' then x.viajes_meta - x.viajes end,$n$);
select pg_temp.cambiar('public.mis_referidos(jsonb)', $v$'faltan', case when z.estado = 'apuntado' and z.viajes > 0 then z.viajes_meta - z.viajes end$v$,
  $n$case when z.clase = 'negocio' then 'faltan_dias' else 'faltan' end, case when z.estado = 'apuntado' and z.viajes > 0 then z.viajes_meta - z.viajes end$n$);
select pg_temp.cambiar('public.mis_referidos(jsonb)', 'select r.id, r.puesto_en, r.viajes,', 'select r.id, r.puesto_en, r.clase, r.viajes,');
select pg_temp.cambiar('privado.caso_para_control(uuid, timestamptz, text[], uuid, text, uuid[])', $v$'invita', r.invita_id, 'dudas',$v$,
  $n$'invita', r.invita_id, 'clase', r.clase, 'dudas',$n$);

select pg_temp.cambiar('privado.dudas_referido(public.referidos)', $v$or p_ref.clase = 'cliente' and not exists ($v$,
  $n$or p_ref.clase in ('cliente', 'negocio') and not exists ($n$);
select pg_temp.cambiar('privado.dudas_referido(public.referidos)', $v$case when (select coalesce(bool_or(v.otro = p_ref.invita_id), false)$v$,
  $n$case when p_ref.clase = 'negocio' and exists (
           select 1 from public.negocios b
           where b.dueno_id = p_ref.invitado_id
             and (exists (select 1 from public.negocios o where o.id <> b.id and o.dueno_id is distinct from b.dueno_id and (o.telefono = b.telefono or o.whatsapp = b.whatsapp))
                  or b.telefono = (select public.telefono_normal(p.telefono) from public.perfiles p where p.id = p_ref.invita_id)))
         then 'negocio' end,
    case when p_ref.clase <> 'negocio' and (select coalesce(bool_or(v.otro = p_ref.invita_id), false)$n$);

-- Uno más. Al llegar a los suyos cuenta, o queda por revisar.
create function privado.sumar_a_referido(ref public.referidos)
returns void
language plpgsql
set search_path = ''
as $$
declare
  las_dudas text[];
begin
  update public.referidos r set viajes = r.viajes + 1 where r.id = ref.id;
  if ref.viajes + 1 >= ref.viajes_meta then
    las_dudas := privado.dudas_referido(ref);
    if las_dudas = '{}' then
      perform privado.dar_por_contado(ref.id);
    else
      update public.referidos r set estado = 'por_revisar', dudas = las_dudas, cambiada_en = clock_timestamp() where r.id = ref.id;
      insert into public.revisiones (usuario_id, tipo, resumen) values (ref.invitado_id, 'referido_dudoso', public.resumen(ref.id::text));
    end if;
  end if;
end;
$$;
select pg_temp.cambiar('privado.contar_para_referido()', $v$    update public.referidos r set viajes = r.viajes + 1 where r.id = ref.id;
    if ref.viajes + 1 >= ref.viajes_meta then
      las_dudas := privado.dudas_referido(ref);
      if las_dudas = '{}' then
        perform privado.dar_por_contado(ref.id);
      else
        update public.referidos r set estado = 'por_revisar', dudas = las_dudas, cambiada_en = clock_timestamp() where r.id = ref.id;
        insert into public.revisiones (usuario_id, tipo, resumen) values (ref.invitado_id, 'referido_dudoso', public.resumen(ref.id::text));
      end if;
    end if;
$v$, $n$    perform privado.sumar_a_referido(ref);
$n$);
select pg_temp.cambiar('privado.contar_para_referido()', '  las_dudas text[];
', '');

-- ---------------------------------------------------------------------------------------------
-- La tarea de cada hora: avisar de los que vencen y sumar los días de los invitados
-- ---------------------------------------------------------------------------------------------

create function privado.repasar_negocios(p_tope integer default 500)
returns void
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  hoy date := (now() at time zone 'America/Havana')::date;
  meses constant text[] := array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
  pronto timestamptz := now() + make_interval(days => (privado.valores_funcion('negocios') ->> 'neg_aviso_dias')::integer);
  vence date;
  n public.negocios;
  ref public.referidos;
begin
  delete from privado.negocio_contados c where c.dia < hoy - 8;
  -- Apagada no se ve ninguno: ni vence nada que haya que decir, ni suma días.
  if not (select f.encendida from public.funciones f where f.clave = 'negocios') then
    return;
  end if;
  for n in
    select * from public.negocios x
    where x.estado = 'publicado' and x.hasta <= pronto and x.avisado is distinct from x.hasta and privado.funcion_vale(x.dueno_id, 'negocios')
    order by x.hasta, x.id limit p_tope for update skip locked
  loop
    vence := (n.hasta at time zone 'America/Havana')::date;
    perform privado.avisar_dueno(n, case when n.hasta > now()
      then format('«%s» deja de verse el %s de %s. Si sigue abierto, renuévalo en «Mi negocio».', n.nombre, extract(day from vence), meses[extract(month from vence)::integer])
      else format('«%s» ya no se ve. Si sigue abierto, renuévalo en «Mi negocio».', n.nombre) end);
    update public.negocios x set avisado = n.hasta where x.id = n.id;
  end loop;

  -- El turno es el de los viajes que cuentan: en el mismo orden.
  for ref in
    select * from public.referidos r
    where r.clase = 'negocio' and r.estado = 'apuntado' and r.hasta >= now() and r.contado_dia is distinct from hoy
      and exists (select 1 from public.negocios x where x.dueno_id = r.invitado_id and privado.estado_negocio(x) = 'publicado')
    order by r.invita_id, r.id for update skip locked
  loop
    update public.referidos r set contado_dia = hoy where r.id = ref.id;
    perform privado.sumar_a_referido(ref);
  end loop;
end;
$$;
select cron.schedule('repasar-negocios', '48 * * * *', 'select privado.repasar_negocios()');

-- ---------------------------------------------------------------------------------------------
-- Control: denuncias, artículos y renovar
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.control_negocios(jsonb, jsonb)', $v$f ->> 'estado' in ('por_revisar', 'publicado', 'parado')$v$,
  $n$f ->> 'estado' in ('por_revisar', 'publicado', 'parado', 'denunciado')$n$);
select pg_temp.cambiar('public.control_negocios(jsonb, jsonb)', 'privado.estado_negocio(x) as estado from',
  $n$privado.estado_negocio(x) as estado,
             (select count(*) from public.negocio_denuncias d where d.negocio_id = x.id and d.resuelta_en is null) as denuncias from$n$);
select pg_temp.cambiar('public.control_negocios(jsonb, jsonb)', 'x.id, t.estado, p as e,', 'x.id, t.estado, t.denuncias, p as e,');
select pg_temp.cambiar('public.control_negocios(jsonb, jsonb)', $v$when 'publicado' then t.estado = 'publicado'$v$,
  $n$when 'publicado' then t.estado = 'publicado' when 'denunciado' then t.denuncias > 0$n$);
select pg_temp.cambiar('public.control_negocios(jsonb, jsonb)', $v$'parado', count(*) filter (where t.estado in ('rechazado', 'pausado', 'vencido')))$v$,
  $n$'parado', count(*) filter (where t.estado in ('rechazado', 'pausado', 'vencido')), 'denunciado', nullif(count(*) filter (where t.denuncias > 0), 0))$n$);
select pg_temp.cambiar('public.control_negocios(jsonb, jsonb)', $v$'hasta', date_trunc('second', (z.n).hasta),$v$,
  $n$'hasta', date_trunc('second', (z.n).hasta), 'denuncias', nullif(z.denuncias, 0),$n$);
comment on function public.control_negocios is
  'Solo admin: los negocios por revisar, publicados, parados (rechazados, pausados y vencidos) o con denuncias sin mirar, de 20 en 20, y cuántos hay de cada uno en la primera página.';

select pg_temp.cambiar('public.control_negocio(uuid)', $v$'cerrado', case when n.cerrado then$v$,
  $n$'articulos', privado.primeros_articulos(n.id), 'renovar', nullif(privado.se_puede_renovar(n), false),
    'denuncias', (
      select jsonb_build_object('cuantas', max(d.cuantas), 'filas', jsonb_agg(jsonb_build_object('id', d.id, 'motivo', d.motivo, 'nota', d.nota,
               'en', date_trunc('second', d.en), 'de', jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono)) order by d.en, d.id))
      from (select x.*, count(*) over () as cuantas from public.negocio_denuncias x
            where x.negocio_id = p_id and x.resuelta_en is null order by x.en, x.id limit 20) d
      join public.perfiles p on p.id = d.usuario_id having count(*) > 0),
    'cerrado', case when n.cerrado then$n$);
comment on function public.control_negocio is
  'Solo admin: todo lo de un negocio para decidir. «datos» es como quedaría y «antes», si propone cambios, lo que se ve ahora de lo que cambia. Con sus primeros artículos, las 20 denuncias más antiguas sin mirar, quién vio sus papeles y los 20 últimos cambios.';

create function public.control_cerrar_denuncias(p_id uuid, p_denuncias uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  vistas integer;
begin
  perform privado.negocio_de_control(p_id);
  update public.negocio_denuncias d set resuelta_en = now(), resuelta_por = coalesce(auth.jwt() ->> 'email', 'administrador')
  where d.negocio_id = p_id and d.id = any (p_denuncias) and d.resuelta_en is null;
  get diagnostics vistas = row_count;
  if vistas > 0 then
    insert into privado.negocios_cambios (negocio_id, que, despues, por) values (p_id, 'denuncias', jsonb_build_object('vistas', vistas), auth.jwt() ->> 'email');
  end if;
  return public.control_negocio(p_id);
end;
$$;
comment on function public.control_cerrar_denuncias is
  'Solo admin: da por miradas esas denuncias; una que llegó después sigue esperando. No toca el negocio: para quitarlo, «pausar». Repetirla no cambia nada.';

select pg_temp.cambiar('public.control_negocio_decidir(uuid, timestamptz, text, text, boolean)', $v$'reanudar', 'destacar', 'no_destacar')) is not true$v$,
  $n$'reanudar', 'destacar', 'no_destacar', 'renovar')) is not true$n$);
select pg_temp.cambiar('public.control_negocio_decidir(uuid, timestamptz, text, text, boolean)', $v$when 'destacar' then n.destacado$v$,
  $n$when 'destacar' then n.destacado
       when 'renovar' then n.estado = 'publicado' and not privado.se_puede_renovar(n)$n$);
select pg_temp.cambiar('public.control_negocio_decidir(uuid, timestamptz, text, text, boolean)', $v$  elsif p_decision = 'reanudar' then$v$,
  $n$  elsif p_decision = 'renovar' then
    d.hasta := privado.hasta_al_renovar(n);
    aviso := 'Renovamos «%s»: se ve más tiempo.';
  elsif p_decision = 'reanudar' then$n$);
comment on function public.control_negocio_decidir is
  'Solo admin: publicar (o aprobar los cambios), rechazar o pausar con motivo, reanudar, renovar, destacar y no_destacar. Si la categoría pide papeles, sin p_papeles no publica: PT409/papeles. Avisa al dueño. Repetirla no cambia nada.';

select pg_temp.cambiar('public.control_resumen()', $v$'cobro_desde', a.cobro_desde,$v$,
  $n$'cobro_desde', a.cobro_desde,
      'negocios', nullif(jsonb_strip_nulls(jsonb_build_object(
        'por_revisar', nullif((select count(*) from public.negocios x where x.enviado_en is not null), 0),
        'denunciados', nullif((select count(distinct d.negocio_id) from public.negocio_denuncias d where d.resuelta_en is null), 0))), '{}'),$n$);

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.suena, privado.precio_desde, privado.ver_articulo, privado.primeros_articulos, privado.resumen_articulos,
  privado.se_puede_renovar, privado.hasta_al_renovar, privado.sumar_a_referido, privado.repasar_negocios from public, anon, authenticated;
revoke execute on function public.guardar_articulos, public.confirmar_precios, public.negocio_articulos, public.negocios_cerca, public.contar_negocios,
  public.denunciar_negocio, public.renovar_negocio, public.borrar_negocio, public.control_cerrar_denuncias from public, anon;
grant execute on function public.guardar_articulos, public.confirmar_precios, public.negocio_articulos, public.negocios_cerca, public.contar_negocios,
  public.denunciar_negocio, public.renovar_negocio, public.borrar_negocio, public.control_cerrar_denuncias to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
