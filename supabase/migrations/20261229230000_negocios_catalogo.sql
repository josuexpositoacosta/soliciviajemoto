-- El catálogo de los negocios (8F9): producto o servicio, sección, unidad, «Hay», buscar dentro de uno, ocultar un artículo desde control,
-- denunciar uno solo, y las ofertas. Reglas: docs/17-ola-8.md, «Lo que vende y los servicios que ofrece».
--
-- Solo añade claves a lo que ya contestaba la 8F2. Lo de siempre no viaja: un producto, con precio fijo y que hay, no lo dice.
-- Sigue sin desde_version y no se enciende.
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
-- Ajustes y plazo nuevos
-- ---------------------------------------------------------------------------------------------

insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, inicial, titulo, que_cambia, grupo, unidad, unidad_una) values
  ('negocios', 16, 'neg_secciones', 'numero', 1, 30, '12', 'Secciones de cada negocio', 'No quita las puestas: impide añadir.',
   'Qué puede tener', 'secciones', 'sección'),
  ('negocios', 17, 'neg_secciones_desde', 'numero', 1, 100, '10', 'Artículos que hacen falta para enseñar las secciones',
   'Desde ese momento. El dueño las ve siempre.', 'Qué puede tener', 'artículos', 'artículo'),
  ('negocios', 18, 'neg_promo_dias', 'numero', 1, 90, '30', 'Días que puede durar una promoción', 'Las puestas acaban en su fecha.',
   'Cuánto tiempo se ve', 'días', 'día');
insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, letras_min, letras_max, inicial, titulo, que_cambia, grupo) values
  ('negocios', 19, 'neg_unidades', 'textos', 1, 20, 1, 30,
   '["cada uno", "la libra", "el litro", "el paquete", "la botella", "la lata", "la bolsa"]',
   'Un producto se vende por', 'Se lee detrás del precio. Los ya puestos conservan la suya.', 'Qué puede tener'),
  ('negocios', 20, 'neg_unidades_servicio', 'textos', 1, 20, 1, 30, '["cada vez", "cada uno", "la hora", "la hoja"]',
   'Un servicio se cobra por', 'Se lee detrás del precio. Los ya puestos conservan la suya.', 'Qué puede tener'),
  ('negocios', 21, 'neg_motivos_ocultar', 'textos', 1, 10, 3, 80,
   '["El precio no es de verdad.", "Eso no se puede vender aquí.", "No se entiende qué es."]',
   'Motivos para ocultar un artículo o quitar una oferta', 'Los ya ocultos conservan el suyo.', 'La revisión');
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('limpieza', 22, 'lim_ofertas_dias', 'numero', 7, 365, '30', 'Negocios', 'días', 'día', 'Promociones que ya acabaron',
   'Cuenta desde su último día. Ya no las ve nadie.');

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

alter table public.negocio_categorias add column servicios_primero boolean not null default false;
comment on column public.negocio_categorias.servicios_primero is 'En sus negocios salen antes los servicios que los productos.';
update public.negocio_categorias set servicios_primero = true where nombre in ('Mecánico', 'Ponchera');

alter table public.negocio_productos
  add column clase         text not null default 'producto' check (clase in ('producto', 'servicio')),
  add column seccion       text check (char_length(seccion) between 1 and 20),
  add column unidad        text check (char_length(unidad) between 1 and 30),
  add column tipo_precio   text not null default 'fijo' check (tipo_precio in ('fijo', 'desde', 'acordar')),
  add column hay           boolean not null default true,
  add column detalle       text check (char_length(detalle) between 1 and 120),
  add column oculto_motivo text check (char_length(oculto_motivo) between 1 and 300),
  add check (clase = 'servicio' or tipo_precio = 'fijo'),
  add check (clase = 'producto' or hay),
  add check (tipo_precio <> 'acordar' or precio is null);
comment on column public.negocio_productos.unidad is 'Como se lee detrás del precio: «la libra».';
comment on column public.negocio_productos.tipo_precio is '«desde»: el precio es el más bajo. «acordar»: no lleva. Un producto siempre es «fijo».';
comment on column public.negocio_productos.hay is 'Falso = agotado. Un servicio no se agota.';
comment on column public.negocio_productos.oculto_motivo is 'Lo ocultó un administrador: solo lo ve su dueño, con este motivo, y no lo puede quitar.';

create table public.negocio_ofertas (
  negocio_id uuid not null references public.negocios (id) on delete cascade,
  id         uuid not null,
  texto      text not null check (char_length(texto) between 3 and 100),
  hasta      date not null,
  creado_en  timestamptz not null default clock_timestamp(),
  primary key (negocio_id, id)
);
comment on table public.negocio_ofertas is 'Las ofertas que pone el dueño. No son las de los viajes: aquellas son public.ofertas.';
comment on column public.negocio_ofertas.hasta is 'El último día de Cuba que se ve.';
alter table public.negocio_ofertas enable row level security;
revoke all on public.negocio_ofertas from public, anon, authenticated;

alter table public.negocio_denuncias
  add column articulo_id uuid,
  add column articulo text;
comment on column public.negocio_denuncias.articulo_id is 'Si es de un solo artículo. Puede que ya no exista.';
comment on column public.negocio_denuncias.articulo is 'Cómo se llamaba al denunciarlo.';
drop index public.negocio_denuncias_abierta_idx;
create unique index negocio_denuncias_abierta_idx on public.negocio_denuncias (negocio_id, usuario_id, articulo_id) nulls not distinct where resuelta_en is null;

select pg_temp.cambiar('privado.reglas_limpieza()', $v$'delete from privado.negocios_cambios x', 'x.en < $1');$v$,
  $n$'delete from privado.negocios_cambios x', 'x.en < $1'),
    (37, 'lim_ofertas_dias', true, 'public.negocio_ofertas', 'delete from public.negocio_ofertas x',
     $r$x.hasta < ($1 at time zone 'America/Havana')::date$r$);$n$);
select pg_temp.cambiar('privado.olvidar_lo_demas(integer)', $v$'lim_visitas_meses']$v$, $n$'lim_visitas_meses', 'lim_ofertas_dias']$n$);

-- ---------------------------------------------------------------------------------------------
-- Cómo se ve un artículo
-- ---------------------------------------------------------------------------------------------

create or replace function privado.ver_articulo(a public.negocio_productos, p_desde date, p_todo boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object('id', a.id, 'nombre', a.nombre,
    'precio', case when p_todo or a.precio_de >= p_desde then a.precio end, 'de', case when p_todo or a.precio_de >= p_desde then a.precio_de end,
    'viejo', case when p_todo and a.precio_de < p_desde then true end,
    'caducado', case when not p_todo and a.precio_de < p_desde then a.precio_de end,
    'clase', nullif(a.clase, 'producto'), 'tipo_precio', nullif(a.tipo_precio, 'fijo'), 'hay', nullif(a.hay, true),
    'unidad', a.unidad, 'seccion', a.seccion, 'detalle', a.detalle, 'oculto', case when p_todo then a.oculto_motivo end));
$$;

-- Para la ficha: cuántos se ven y los 3 primeros, antes lo que manda su categoría y lo que hay.
create or replace function privado.primeros_articulos(p_negocio uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object('cuantos', max(x.cuantos), 'servicios', nullif(max(x.servicios), 0),
    'filas', jsonb_agg(privado.ver_articulo(x.a, d.desde, false) - array['id', 'unidad', 'seccion', 'detalle', 'caducado'] order by x.fila)))
  from (select a, count(*) over () as cuantos, count(*) filter (where a.clase = 'servicio') over () as servicios,
               row_number() over (order by (a.clase = 'servicio') is distinct from c.servicios_primero, not a.hay, a.creado_en, a.id) as fila
        from public.negocio_productos a join public.negocios n on n.id = a.negocio_id left join public.negocio_categorias c on c.id = n.categoria_id
        where a.negocio_id = p_negocio and a.oculto_motivo is null order by fila limit 3) x
  cross join (select privado.precio_desde() as desde) d
  having count(*) > 0;
$$;

select pg_temp.cambiar('privado.resumen_articulos(uuid)', $v$jsonb_build_object('cuantos', count(*),$v$,
  $n$jsonb_build_object('cuantos', count(*), 'servicios', nullif(count(*) filter (where a.clase = 'servicio'), 0),
    'ocultos', nullif(count(a.oculto_motivo), 0),$n$);

-- ---------------------------------------------------------------------------------------------
-- El catálogo entero
-- ---------------------------------------------------------------------------------------------

-- De 30 en 30: antes la clase que manda en su categoría y, dentro, en el orden en que los puso. Lo agotado no se mueve de su sitio.
-- p_todo: para su dueño y para control, con lo oculto y el precio caducado.
create function privado.catalogo(n public.negocios, p_todo boolean, p_tras jsonb, p_clase text, p_seccion text, p_texto text)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  desde date := privado.precio_desde();
  servicios_antes boolean := coalesce((select c.servicios_primero from public.negocio_categorias c where c.id = n.categoria_id), false);
  t text := nullif(privado.suena(left(p_texto, 60)), '');
  corta boolean := char_length(t) <= 4;
  secciones jsonb;
begin
  if p_clase not in ('producto', 'servicio') then
    raise exception 'Son productos o servicios' using errcode = 'invalid_parameter_value';
  end if;
  if btrim(p_texto) <> '' and coalesce(char_length(t), 0) < 2 then
    raise exception 'Escribe al menos dos letras' using errcode = 'check_violation', detail = 'texto';
  end if;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'r', p_tras ->> 'en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;

  if p_tras is null and p_seccion is null and t is null
     and (p_todo or (select count(*) from public.negocio_productos a where a.negocio_id = n.id and a.oculto_motivo is null)
                    >= (privado.valores_funcion('negocios') ->> 'neg_secciones_desde')::integer) then
    select jsonb_agg(s.seccion order by s.en, s.seccion) into secciones
    from (select a.seccion, min(a.creado_en) as en from public.negocio_productos a
          where a.negocio_id = n.id and a.seccion is not null and (p_todo or a.oculto_motivo is null) and (p_clase is null or a.clase = p_clase)
          group by a.seccion) s;
  end if;

  return (
    with pagina as materialized (
      select y.*, row_number() over (order by y.rango, y.creado_en, y.id) as fila
      from (
        select a, a.creado_en, a.id, ((a.clase = 'servicio') is distinct from servicios_antes)::integer as rango
        from public.negocio_productos a
        where a.negocio_id = n.id and (p_todo or a.oculto_motivo is null)
          and (p_clase is null or a.clase = p_clase) and (p_seccion is null or a.seccion = p_seccion)
          -- Lo mismo que en negocios_cerca(). Aquí no hace falta índice: son los de un solo negocio.
          and (t is null or extensions.word_similarity(t, a.busca) >= 0.6
                            and (not corta or extensions.strict_word_similarity(t, a.busca) >= 0.5))) y
      where p_tras is null or (y.rango, y.creado_en, y.id) > ((p_tras ->> 'r')::integer, (p_tras ->> 'en')::timestamptz, (p_tras ->> 'id')::uuid)
      order by y.rango, y.creado_en, y.id limit 31
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'secciones', secciones,
      'filas', coalesce(jsonb_agg(privado.ver_articulo(z.a, desde, p_todo) order by z.fila) filter (where z.fila <= 30), '[]'),
      'tras', case when count(*) > 30 then (select jsonb_build_object('r', u.rango, 'en', u.creado_en, 'id', u.id) from pagina u where u.fila = 30) end))
    from pagina z);
end;
$$;

-- Los nombres de antes siguen valiendo: los nuevos llevan valor por defecto.
drop function public.negocio_articulos(uuid, jsonb);
create function public.negocio_articulos(
  p_id uuid, p_tras jsonb default null, p_clase text default null, p_seccion text default null, p_texto text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  n public.negocios;
  es_mio boolean;
begin
  perform privado.exigir_funcion('negocios');
  select * into n from public.negocios x where x.id = p_id;
  es_mio := coalesce(n.dueno_id = auth.uid(), false);
  if n.id is null or not es_mio and privado.estado_negocio(n) <> 'publicado' then
    raise exception 'Ese negocio ya no está' using errcode = 'PT404';
  end if;
  return privado.catalogo(n, es_mio, p_tras, p_clase, p_seccion, p_texto);
end;
$$;
comment on function public.negocio_articulos is
  'Lo que vende un negocio publicado, de 30 en 30, entero o de una clase, una sección o lo que se escriba. La primera página trae sus secciones. El precio caducado y lo oculto no salen; a su dueño sí, marcados, y también antes de publicarlo.';

-- p_lote: solo lo que cambia, [{"id", "nombre", "precio", "clase", "tipo_precio", "hay", "unidad", "seccion", "detalle"}] o {"id", "borrar": true}.
-- Todo o nada: si uno está mal, su id va en «hint».
create or replace function public.guardar_articulos(p_id uuid, p_lote jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
  tope integer := (privado.valores_funcion('negocios') ->> 'neg_productos')::integer;
  tope_secciones integer := (privado.valores_funcion('negocios') ->> 'neg_secciones')::integer;
  habia integer;
  habia_secciones integer;
  a public.negocio_productos;
  e jsonb;
  fallo text;
  mal text;
begin
  if jsonb_typeof(p_lote) is distinct from 'array' or jsonb_array_length(p_lote) > 100 then
    raise exception 'Manda los artículos en una lista, 100 como mucho' using errcode = 'invalid_parameter_value';
  end if;
  select count(*), count(distinct x.seccion) into habia, habia_secciones from public.negocio_productos x where x.negocio_id = p_id;
  for e in select x from jsonb_array_elements(p_lote) x loop
    if (jsonb_typeof(e) = 'object' and pg_input_is_valid(e ->> 'id', 'uuid')
        and e - array['id', 'nombre', 'precio', 'borrar', 'clase', 'tipo_precio', 'hay', 'unidad', 'seccion', 'detalle'] = '{}'
        and (not e ? 'borrar' or jsonb_typeof(e -> 'borrar') = 'boolean') and (not e ? 'hay' or jsonb_typeof(e -> 'hay') = 'boolean')
        and (not e ? 'clase' or e -> 'clase' in ('"producto"', '"servicio"'))
        and (not e ? 'tipo_precio' or e -> 'tipo_precio' in ('"fijo"', '"desde"', '"acordar"'))) is not true then
      raise exception 'Ese artículo no se entiende' using errcode = 'invalid_parameter_value', hint = coalesce(e ->> 'id', '');
    end if;
    if (e ->> 'borrar')::boolean then
      if exists (select 1 from public.negocio_productos x where x.negocio_id = p_id and x.id = (e ->> 'id')::uuid and x.oculto_motivo is not null) then
        raise exception 'Este artículo está oculto y no se puede quitar. Corrígelo y escríbenos para que se vuelva a ver'
          using errcode = 'PT409', detail = 'oculto', hint = e ->> 'id';
      end if;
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

    a.clase := coalesce(e ->> 'clase', a.clase, 'producto');
    a.tipo_precio := coalesce(e ->> 'tipo_precio', a.tipo_precio, 'fijo');
    a.hay := coalesce((e ->> 'hay')::boolean, a.hay, true);
    if a.clase = 'producto' and e ->> 'tipo_precio' <> 'fijo' then
      raise exception 'Un producto lleva su precio' using errcode = 'check_violation', detail = 'tipo_precio', hint = e ->> 'id';
    elsif a.clase = 'servicio' and e -> 'hay' = 'false' then
      raise exception 'Un servicio no se agota' using errcode = 'check_violation', detail = 'hay', hint = e ->> 'id';
    end if;
    -- Al pasar de una clase a la otra, lo que esa no tiene se olvida.
    if a.clase = 'producto' then
      a.tipo_precio := 'fijo';
    else
      a.hay := true;
    end if;

    if e ? 'precio' then
      if e -> 'precio' <> 'null' and (jsonb_typeof(e -> 'precio') = 'number' and e ->> 'precio' ~ '^[1-9][0-9]{0,6}$') is not true then
        raise exception 'El precio va en CUP, sin centavos' using errcode = 'check_violation', detail = 'precio', hint = e ->> 'id';
      elsif a.tipo_precio = 'acordar' and e -> 'precio' <> 'null' then
        raise exception '«A acordar» va sin precio' using errcode = 'check_violation', detail = 'precio', hint = e ->> 'id';
      end if;
      a.precio := (e ->> 'precio')::integer;
      a.precio_de := case when a.precio is not null then (now() at time zone 'America/Havana')::date end;
    elsif a.tipo_precio = 'acordar' then
      a.precio := null;
      a.precio_de := null;
    end if;

    if e ? 'unidad' then a.unidad := nullif(btrim(e ->> 'unidad'), ''); end if;
    if e ? 'seccion' then a.seccion := nullif(btrim(e ->> 'seccion'), ''); end if;
    if e ? 'detalle' then a.detalle := nullif(btrim(e ->> 'detalle'), ''); end if;
    select x.clave, privado.fallo_de_texto(to_jsonb(x.valor), 1, x.maximo, null) into mal, fallo
    from (values ('unidad', a.unidad, 30), ('seccion', a.seccion, 20), ('detalle', a.detalle, 120)) x(clave, valor, maximo)
    where privado.fallo_de_texto(to_jsonb(x.valor), 1, x.maximo, null) is not null and x.valor is not null limit 1;
    if mal is not null then
      raise exception '%', upper(left(fallo, 1)) || substr(fallo, 2) using errcode = 'check_violation', detail = mal, hint = e ->> 'id';
    end if;
    -- «bebidas» y «Bebidas» son la misma: vale como la escribió antes.
    if e ? 'seccion' then
      a.seccion := coalesce((select x.seccion from public.negocio_productos x where x.negocio_id = p_id and x.id <> (e ->> 'id')::uuid
                               and public.nombre_normal(x.seccion) = public.nombre_normal(a.seccion) limit 1), a.seccion);
    end if;

    insert into public.negocio_productos as x (negocio_id, id, nombre, precio, precio_de, clase, tipo_precio, hay, unidad, seccion, detalle)
    values (p_id, (e ->> 'id')::uuid, a.nombre, a.precio, a.precio_de, a.clase, a.tipo_precio, a.hay, a.unidad, a.seccion, a.detalle)
    on conflict (negocio_id, id) do update
      set (nombre, precio, precio_de, clase, tipo_precio, hay, unidad, seccion, detalle)
        = (excluded.nombre, excluded.precio, excluded.precio_de, excluded.clase, excluded.tipo_precio, excluded.hay, excluded.unidad, excluded.seccion,
           excluded.detalle);
  end loop;
  if (select count(*) from public.negocio_productos x where x.negocio_id = p_id) > greatest(tope, habia) then
    raise exception 'Caben % entre productos y servicios', tope using errcode = 'PT409', detail = 'tope';
  end if;
  if (select count(distinct x.seccion) from public.negocio_productos x where x.negocio_id = p_id) > greatest(tope_secciones, habia_secciones) then
    raise exception 'Caben % secciones', tope_secciones using errcode = 'PT409', detail = 'secciones';
  end if;
  return privado.resumen_articulos(p_id);
end;
$$;
comment on function public.guardar_articulos is
  'El dueño pone, cambia o borra artículos de su negocio, solo los que manda y solo lo que cambia de cada uno. Poner un precio lo deja con la fecha de hoy. Se ve al momento, menos lo que ocultó control: eso se puede corregir, pero sigue oculto y no se borra. Devuelve el resumen: {cuantos, servicios, ocultos, precios, viejos, hasta}.';

-- ---------------------------------------------------------------------------------------------
-- Buscar cerca: quien lo tiene
-- ---------------------------------------------------------------------------------------------

-- Lo agotado y lo oculto no hacen salir a un negocio.
select pg_temp.cambiar('public.negocios_cerca(double precision, double precision, integer, text, boolean, jsonb)',
  'where a.busca operator(extensions.%>) t and', 'where a.hay and a.oculto_motivo is null and a.busca operator(extensions.%>) t and');
select pg_temp.cambiar('public.negocios_cerca(double precision, double precision, integer, text, boolean, jsonb)',
  'from public.negocio_productos a where a.negocio_id = z.id', 'from public.negocio_productos a where a.negocio_id = z.id and a.oculto_motivo is null');
select pg_temp.cambiar('public.negocios_cerca(double precision, double precision, integer, text, boolean, jsonb)',
  'coalesce(a.precio_de >= desde, false) desc,', 'a.hay desc, coalesce(a.precio_de >= desde, false) desc,');
select pg_temp.cambiar('public.negocios_cerca(double precision, double precision, integer, text, boolean, jsonb)',
  $v$privado.ver_articulo(p.a, desde, false) - 'id' end$v$,
  $n$privado.ver_articulo(p.a, desde, false) - array['id', 'unidad', 'seccion', 'detalle', 'caducado'] end$n$);

-- ---------------------------------------------------------------------------------------------
-- Las ofertas
-- ---------------------------------------------------------------------------------------------

-- Las que se ven hoy. Con p_id, para su dueño y para control.
create function privado.ofertas_negocio(p_negocio uuid, p_id boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', case when p_id then o.id end, 'texto', o.texto, 'hasta', o.hasta)) order by o.creado_en, o.id)
  from public.negocio_ofertas o where o.negocio_id = p_negocio and o.hasta >= (now() at time zone 'America/Havana')::date;
$$;

create function public.poner_oferta_negocio(p_id uuid, p_oferta uuid, p_texto text, p_hasta date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
  ajustes jsonb := privado.valores_funcion('negocios');
  hoy date := (now() at time zone 'America/Havana')::date;
  tope integer := (ajustes ->> 'neg_promos')::integer;
  dias integer := (ajustes ->> 'neg_promo_dias')::integer;
  el_texto text := btrim(p_texto);
  fallo text := privado.fallo_de_texto(to_jsonb(coalesce(el_texto, '')), 3, 100, null);
begin
  if p_oferta is null then
    raise exception 'Falta el identificador de la oferta' using errcode = 'invalid_parameter_value';
  end if;
  if fallo is not null then
    raise exception 'Qué ofreces: %', fallo using errcode = 'check_violation', detail = 'texto';
  end if;
  if (p_hasta between hoy and hoy + dias) is not true then
    raise exception 'Elige un día de hoy a dentro de % días', dias using errcode = 'check_violation', detail = 'hasta';
  end if;
  if (select count(*) from public.negocio_ofertas o where o.negocio_id = p_id and o.id <> p_oferta and o.hasta >= hoy) >= tope
     and not exists (select 1 from public.negocio_ofertas o where o.negocio_id = p_id and o.id = p_oferta and o.hasta >= hoy) then
    raise exception using errcode = 'PT409', detail = 'tope',
      message = case tope when 0 then 'Ahora no se pueden poner ofertas' when 1 then 'Ya tienes una oferta puesta' else 'Ya tienes ' || tope || ' ofertas puestas' end;
  end if;
  insert into public.negocio_ofertas as o (negocio_id, id, texto, hasta) values (p_id, p_oferta, el_texto, p_hasta)
  on conflict (negocio_id, id) do update set texto = excluded.texto, hasta = excluded.hasta;
  return privado.ofertas_negocio(p_id, true);
end;
$$;
comment on function public.poner_oferta_negocio is
  'El dueño pone una oferta con su último día, o cambia la de ese id. Se ve al momento y se quita sola. Devuelve las que tiene puestas. Repetirla no cambia nada.';

create function public.quitar_oferta_negocio(p_id uuid, p_oferta uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
begin
  delete from public.negocio_ofertas o where o.negocio_id = n.id and o.id = p_oferta;
  return privado.ofertas_negocio(n.id, true);
end;
$$;
comment on function public.quitar_oferta_negocio is 'El dueño quita una oferta antes de su fecha. Devuelve las que quedan puestas. Repetirla no falla.';

-- ---------------------------------------------------------------------------------------------
-- La ficha y las listas, con lo nuevo
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.negocio(uuid)', $v$'articulos', privado.primeros_articulos(n.id))$v$,
  $n$'articulos', privado.primeros_articulos(n.id), 'ofertas', privado.ofertas_negocio(n.id, false))$n$);
comment on function public.negocio is
  'La ficha de un negocio publicado, con lo aprobado, sus ofertas, cuántos artículos se ven y los 3 primeros. PT404 si no existe o no se ve.';
select pg_temp.cambiar('privado.negocio_del_dueno(public.negocios)', $v$'articulos', privado.resumen_articulos(n.id),$v$,
  $n$'articulos', privado.resumen_articulos(n.id), 'ofertas', privado.ofertas_negocio(n.id, true),$n$);

select pg_temp.cambiar('public.negocio_listas(text)', $v$'km', jsonb_build_array($v$,
  $n$'dias_precio', privado.valores_funcion('negocios') -> 'neg_dias_precio', 'lista', privado.valores_funcion('negocios') -> 'neg_lista_max',
      'unidades', jsonb_build_object('producto', privado.valores_funcion('negocios') -> 'neg_unidades',
                                     'servicio', privado.valores_funcion('negocios') -> 'neg_unidades_servicio'),
      'ofertas', jsonb_build_object('caben', privado.valores_funcion('negocios') -> 'neg_promos', 'dias', privado.valores_funcion('negocios') -> 'neg_promo_dias'),
      'km', jsonb_build_array($n$);
select pg_temp.cambiar('public.negocio_listas(text)', $v$'pide', nullif(to_jsonb(c.pide), '[]')$v$,
  $n$'pide', nullif(to_jsonb(c.pide), '[]'), 'servicios_primero', nullif(c.servicios_primero, false)$n$);
comment on function public.negocio_listas is
  'Las categorías encendidas en su orden, con lo que pide cada una y si van antes los servicios, y lo que la app necesita de los ajustes: cuántas categorías de más («otras»), los km, los motivos para denunciar, los días de un precio, cuántos caben en una lista, las unidades y las ofertas. «v» es su versión. Vacío si el teléfono ya la tiene.';

-- ---------------------------------------------------------------------------------------------
-- Denunciar un artículo
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.denunciar_negocio(uuid, uuid, text, text)', 'p_nota text DEFAULT NULL::text)',
  'p_nota text DEFAULT NULL::text, p_articulo uuid DEFAULT NULL::uuid)');
drop function public.denunciar_negocio(uuid, uuid, text, text);
select pg_temp.cambiar('public.denunciar_negocio(uuid, uuid, text, text, uuid)', 'el_motivo text := btrim(p_motivo);',
  'el_articulo text;
  el_motivo text := btrim(p_motivo);');
select pg_temp.cambiar('public.denunciar_negocio(uuid, uuid, text, text, uuid)', $v$detail = 'propio';
  end if;$v$, $n$detail = 'propio';
  end if;
  if p_articulo is not null then
    select a.nombre into el_articulo from public.negocio_productos a where a.negocio_id = p_negocio and a.id = p_articulo and a.oculto_motivo is null;
    if not found then
      raise exception 'Ese artículo ya no está' using errcode = 'PT404', detail = 'articulo';
    end if;
  end if;$n$);
select pg_temp.cambiar('public.denunciar_negocio(uuid, uuid, text, text, uuid)', 'd.usuario_id = yo and d.resuelta_en is null',
  'd.usuario_id = yo and d.articulo_id is not distinct from p_articulo and d.resuelta_en is null');
select pg_temp.cambiar('public.denunciar_negocio(uuid, uuid, text, text, uuid)',
  '(id, negocio_id, usuario_id, motivo, nota) values (p_id, p_negocio, yo, el_motivo, la_nota)',
  '(id, negocio_id, usuario_id, motivo, nota, articulo_id, articulo) values (p_id, p_negocio, yo, el_motivo, la_nota, p_articulo, el_articulo)');
comment on function public.denunciar_negocio is
  'Avisa a control de lo que está mal en un negocio o, con p_articulo, en uno de sus artículos. Si ya tenía una sin mirar de lo mismo, cambia esa. El dueño no se entera. Repetirla no cambia nada.';

-- ---------------------------------------------------------------------------------------------
-- Control: ver el catálogo y ocultar un artículo
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.control_negocio(uuid)', $v$'articulos', privado.primeros_articulos(n.id),$v$,
  $n$'articulos', privado.primeros_articulos(n.id), 'catalogo', privado.resumen_articulos(n.id), 'ofertas', privado.ofertas_negocio(n.id, true),$n$);
select pg_temp.cambiar('public.control_negocio(uuid)', $v$'nota', d.nota,$v$,
  $n$'nota', d.nota,
               'articulo', case when d.articulo_id is not null then jsonb_build_object('id', d.articulo_id, 'nombre', d.articulo) end,$n$);
comment on function public.control_negocio is
  'Solo admin: todo lo de un negocio para decidir. «datos» es como quedaría y «antes», si propone cambios, lo que se ve ahora de lo que cambia. Con sus ofertas, sus primeros artículos y el resumen de todos («catalogo», con los ocultos), las 20 denuncias más antiguas sin mirar, quién vio sus papeles y los 20 últimos cambios.';

create function public.control_articulos(p_id uuid, p_tras jsonb default null, p_clase text default null, p_seccion text default null, p_texto text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  n public.negocios;
begin
  perform public.solo_admin();
  select * into n from public.negocios x where x.id = p_id;
  if not found then
    raise exception 'Ese negocio ya no está' using errcode = 'PT404';
  end if;
  return privado.catalogo(n, true, p_tras, p_clase, p_seccion, p_texto);
end;
$$;
comment on function public.control_articulos is
  'Solo admin: lo que vende un negocio, en cualquier estado, como lo ve su dueño: con lo oculto y su motivo, y el precio caducado. Igual que negocio_articulos().';

create function public.control_ocultar_articulo(p_id uuid, p_articulo uuid, p_ocultar boolean, p_motivo text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.negocio_de_control(p_id);
  el_motivo text := case when p_ocultar then btrim(p_motivo) end;
  a public.negocio_productos;
begin
  if p_ocultar is null then
    raise exception 'Falta decir si se oculta o se enseña' using errcode = 'invalid_parameter_value';
  elsif p_ocultar and (char_length(el_motivo) between 1 and 300) is not true then
    raise exception 'Falta el motivo, hasta 300 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  select * into a from public.negocio_productos x where x.negocio_id = p_id and x.id = p_articulo;
  if not found then
    raise exception 'Ese artículo ya no está' using errcode = 'PT404', detail = 'articulo';
  end if;
  if a.oculto_motivo is distinct from el_motivo then
    update public.negocio_productos x set oculto_motivo = el_motivo where x.negocio_id = p_id and x.id = p_articulo returning x.* into a;
    insert into privado.negocios_cambios (negocio_id, que, despues, motivo, por)
    values (p_id, case when p_ocultar then 'ocultar' else 'ensenar' end, jsonb_build_object('articulo', a.nombre), el_motivo, auth.jwt() ->> 'email');
    perform privado.avisar_dueno(n, format(case when p_ocultar then 'La gente ya no ve «%s». Mira por qué en «Lo que vendo».' else 'Ya se ve otra vez «%s».' end,
      a.nombre));
  end if;
  return privado.ver_articulo(a, privado.precio_desde(), true);
end;
$$;
comment on function public.control_ocultar_articulo is
  'Solo admin: oculta un artículo con su motivo, sin tocar el resto del negocio, o lo vuelve a enseñar. Avisa al dueño. Devuelve el artículo. Repetirla no cambia nada.';

-- El motivo le llega al dueño en el aviso, que no pasa de 220 letras: por eso es más corto que el de un artículo.
create function public.control_quitar_oferta(p_id uuid, p_oferta uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.negocio_de_control(p_id);
  el_motivo text := btrim(p_motivo);
  el_texto text;
begin
  if (char_length(el_motivo) between 1 and 80) is not true then
    raise exception 'Falta el motivo, hasta 80 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  delete from public.negocio_ofertas o where o.negocio_id = p_id and o.id = p_oferta returning o.texto into el_texto;
  if found then
    insert into privado.negocios_cambios (negocio_id, que, despues, motivo, por)
    values (p_id, 'quitar_oferta', jsonb_build_object('oferta', el_texto), el_motivo, auth.jwt() ->> 'email');
    perform privado.avisar_dueno(n, format('Quitamos tu oferta «%s»: %s', el_texto, el_motivo));
  end if;
  return privado.ofertas_negocio(p_id, true);
end;
$$;
comment on function public.control_quitar_oferta is
  'Solo admin: quita una oferta con su motivo, sin tocar el resto del negocio. Avisa al dueño. Devuelve las que quedan puestas. Repetirla no cambia nada.';

-- La clase que sale antes, en las categorías.
select pg_temp.cambiar('public.control_categorias(jsonb, timestamptz)', $v$dato - array['id', 'nombre', 'icono', 'pide', 'activa'] <> '{}'$v$,
  $n$dato - array['id', 'nombre', 'icono', 'pide', 'activa', 'servicios_primero'] <> '{}'
         or dato ? 'servicios_primero' and jsonb_typeof(dato -> 'servicios_primero') <> 'boolean'$n$);
select pg_temp.cambiar('public.control_categorias(jsonb, timestamptz)', 'd.es_otros := false;', 'd.es_otros := false;
        d.servicios_primero := false;');
select pg_temp.cambiar('public.control_categorias(jsonb, timestamptz)', $v$d.activa := coalesce((dato ->> 'activa')::boolean, d.activa);$v$,
  $n$d.activa := coalesce((dato ->> 'activa')::boolean, d.activa);
      d.servicios_primero := coalesce((dato ->> 'servicios_primero')::boolean, d.servicios_primero);$n$);
select pg_temp.cambiar('public.control_categorias(jsonb, timestamptz)',
  '(v.nombre, v.icono, v.activa, v.pide) is distinct from (d.nombre, d.icono, d.activa, d.pide)',
  '(v.nombre, v.icono, v.activa, v.pide, v.servicios_primero) is distinct from (d.nombre, d.icono, d.activa, d.pide, d.servicios_primero)');
select pg_temp.cambiar('public.control_categorias(jsonb, timestamptz)', '(nombre, icono, pide, activa, orden)
          values (d.nombre, d.icono, d.pide, d.activa, (select', '(nombre, icono, pide, activa, servicios_primero, orden)
          values (d.nombre, d.icono, d.pide, d.activa, d.servicios_primero, (select');
select pg_temp.cambiar('public.control_categorias(jsonb, timestamptz)',
  '(nombre, icono, pide, activa, cambiada_en) = (d.nombre, d.icono, d.pide, d.activa, clock_timestamp())',
  '(nombre, icono, pide, activa, servicios_primero, cambiada_en) = (d.nombre, d.icono, d.pide, d.activa, d.servicios_primero, clock_timestamp())');
select pg_temp.cambiar('public.control_categorias(jsonb, timestamptz)', $v$'es_otros', nullif(c.es_otros, false),$v$,
  $n$'es_otros', nullif(c.es_otros, false), 'servicios_primero', nullif(c.servicios_primero, false),$n$);

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.catalogo, privado.ofertas_negocio from public, anon, authenticated;
revoke execute on function public.negocio_articulos, public.denunciar_negocio, public.poner_oferta_negocio, public.quitar_oferta_negocio,
  public.control_articulos, public.control_ocultar_articulo, public.control_quitar_oferta from public, anon;
grant execute on function public.negocio_articulos, public.denunciar_negocio, public.poner_oferta_negocio, public.quitar_oferta_negocio,
  public.control_articulos, public.control_ocultar_articulo, public.control_quitar_oferta to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
