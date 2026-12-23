-- En la ficha pública, el nombre va con un solo apellido (decidido el 23-12-2026). Lo que no se enseña tampoco sirve para
-- buscar. Quien ya viajó con el conductor lo sigue viendo entero en su viaje y en sus guardados.

-- «Josué Expósito Acosta» → «Josué Expósito»; «Juan Carlos Pérez García» → «Juan Carlos Pérez»; «Ana de la Cruz Mora» →
-- «Ana de la Cruz». Con tres partes hay que adivinar si la segunda es otro nombre: para eso está la lista. La misma regla está
-- en lib/features/conductores/nombre_publico.dart, para la vista previa; test/nombre_publico_test.dart comprueba que coinciden.
create function public.nombre_publico(p_nombre text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  segundos constant text[] := array[
      'carlos', 'luis', 'jose', 'maria', 'antonio', 'miguel', 'manuel', 'alberto', 'alejandro', 'andres',
      'angel', 'armando', 'daniel', 'david', 'eduardo', 'enrique', 'ernesto', 'felipe', 'fernando',
      'francisco', 'gabriel', 'guillermo', 'ignacio', 'javier', 'jesus', 'joaquin', 'jorge', 'juan', 'julio',
      'lazaro', 'leonardo', 'mario', 'michel', 'orlando', 'osvaldo', 'pablo', 'pedro', 'rafael', 'ramon',
      'raul', 'ricardo', 'roberto', 'rolando', 'ruben', 'santiago', 'sergio', 'victor', 'yoel', 'ana',
      'amelia', 'angeles', 'barbara', 'beatriz', 'caridad', 'carmen', 'cristina', 'elena', 'esther',
      'eugenia', 'ines', 'isabel', 'julia', 'laura', 'leticia', 'lucia', 'luisa', 'margarita', 'marta',
      'mercedes', 'milagros', 'patricia', 'regla', 'rosa', 'rosario', 'sofia', 'susana', 'teresa', 'victoria'
  ];
  partes text[] := '{}';
  suelta text := '';
  palabra text;
  cuantas integer;
begin
  -- «de», «la»… van con la palabra que sigue.
  foreach palabra in array regexp_split_to_array(trim(coalesce(p_nombre, '')), '\s+') loop
    suelta := trim(suelta || ' ' || palabra);
    if public.nombre_normal(palabra) not in ('de', 'del', 'la', 'las', 'los', 'y', 'san', 'santa') then
      partes := partes || suelta;
      suelta := '';
    end if;
  end loop;
  if suelta <> '' then
    partes := partes || suelta;
  end if;
  cuantas := case
    when cardinality(partes) <= 2 then 2
    when cardinality(partes) >= 4 then 3
    when public.nombre_normal(regexp_replace(partes[2], '^.*\s', '')) = any (segundos) then 3
    else 2
  end;
  return array_to_string(partes[1:cuantas], ' ');
end;
$$;

comment on function public.nombre_publico is 'El nombre con un solo apellido, para la ficha pública.';
revoke execute on function public.nombre_publico from public, anon, authenticated;

create or replace function public.fichas(p_ids text[])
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
    select f.id, public.nombre_publico(p.nombre), v.tipo, v.marca, v.color,
           p.disponible and coalesce(p.ubicacion_en >= now() - interval '30 minutes', false)
    from public.fichas_publicas f
    join public.perfiles p on p.id = f.conductor_id
    join public.vehiculos v on v.conductor_id = f.conductor_id
    where f.id = any (p_ids) and p.rol = 'conductor' and public.licencia_activa(p.id);
end;
$$;

create or replace function public.buscar_conductor(p_texto text)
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
    select a.id, p.id as conductor_id, public.nombre_publico(p.nombre) as nombre, v.tipo, v.marca, v.color,
           p.disponible and coalesce(p.ubicacion_en >= now() - interval '30 minutes', false) as disponible,
           case
             -- Enteros y exactos. No se dice cuál de los dos coincidió.
             when la_chapa is not null then
               -- Lo oculto no cuenta, coincida o no: la misma respuesta y el mismo trabajo que si no fuera suyo.
               (coalesce(public.chapa_normal(v.chapa) = la_chapa, false) and p.ficha_chapa
                or coalesce(public.telefono_normal(p.telefono) = el_telefono, false) and p.ficha_telefono and p.telefono_visible
               )::integer
             -- Palabra por palabra: así da igual el orden, y dos con una falta cada una siguen pareciéndose.
             when p.ciudad = mi_ciudad then
               (select avg(extensions.word_similarity(w, n.nombre))
                from unnest(palabras) w, (select public.nombre_normal(public.nombre_publico(p.nombre)) as nombre) n)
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
