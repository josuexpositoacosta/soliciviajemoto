-- Teléfono y chapa en la ficha pública (tarea D12). Decisión del usuario del 22-12-2026: lo que sirve para buscar a un conductor se
-- ve en su ficha, y él puede ocultar cada cosa. Lo oculto ni sale ni sirve para buscarle.
--
-- No cambia lo que ve el cliente al aceptar una oferta ni «Mis conductores»: eso sigue con telefono_visible.
-- Los números no van en transportes_en_mapa(), fichas() ni buscar_conductor(): se piden al abrir una ficha (numeros_de_ficha).

-- ---------------------------------------------------------------------------------------------
-- Los dos permisos
-- ---------------------------------------------------------------------------------------------

-- En perfiles y no en fichas_publicas, que se borra al apagar la ficha: así se conservan al volver a encenderla.
alter table public.perfiles
  add column ficha_telefono boolean not null default true,
  add column ficha_chapa    boolean not null default true;
comment on column public.perfiles.ficha_telefono is
  'El teléfono sale en su ficha pública y sirve para buscarle. Se cambia con ensenar_en_ficha().';
comment on column public.perfiles.ficha_chapa is
  'La chapa sale en su ficha pública y sirve para buscarle. Se cambia con ensenar_en_ficha().';

-- Quien ya la tiene activa aceptó otra cosa: que los números no se veían. Ocultos hasta que él los encienda.
update public.perfiles p set ficha_telefono = false, ficha_chapa = false
from public.fichas_publicas f where f.conductor_id = p.id;

create function public.ensenar_en_ficha(p_telefono boolean default null, p_chapa boolean default null)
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
  update public.perfiles p
     set ficha_telefono = coalesce(p_telefono, p.ficha_telefono),
         ficha_chapa = coalesce(p_chapa, p.ficha_chapa)
   where p.id = yo;
end;
$$;

comment on function public.ensenar_en_ficha is
  'El conductor enseña u oculta en su ficha el teléfono y la chapa. Lo que va vacío no cambia. Vale también con la ficha apagada.';

-- Se activa con lo que se vio en la vista previa. La app anterior no manda los números y promete que no se ven: con ella se
-- activa con los dos ocultos.
drop function public.activar_ficha(boolean);

create function public.activar_ficha(
  p_activa   boolean,
  p_telefono boolean default null,
  p_chapa    boolean default null
)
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

  -- «for update»: si a la vez pasa a cliente, quitar_ficha() la borra después.
  perform 1 from public.perfiles p
  where p.id = yo and p.rol = 'conductor' and exists (select 1 from public.vehiculos v where v.conductor_id = yo)
  for update;
  if not found then
    raise exception 'La ficha es para conductores con su transporte registrado' using errcode = 'check_violation';
  end if;
  -- 9 bytes al azar de un UUID, sin los que llevan la versión: 12 letras que no hay que escapar en una dirección.
  insert into public.fichas_publicas (conductor_id, id)
  select yo, translate(encode(substring(u.b from 1 for 6) || substring(u.b from 14 for 3), 'base64'), '+/', '-_')
  from (select uuid_send(gen_random_uuid()) as b) u
  on conflict (conductor_id) do nothing
  returning id into la_ficha;
  if la_ficha is not null then
    update public.perfiles p
       set ficha_telefono = coalesce(p_telefono, false), ficha_chapa = coalesce(p_chapa, false)
     where p.id = yo;
    return la_ficha;
  end if;

  -- Ya estaba activa.
  perform public.ensenar_en_ficha(p_telefono, p_chapa);
  select f.id into la_ficha from public.fichas_publicas f where f.conductor_id = yo;
  return la_ficha;
end;
$$;

comment on function public.activar_ficha is
  'Activa (devuelve el identificador) o apaga (vacío) la ficha pública propia, enseñando o no teléfono y chapa. Sin decirlo, ocultos.';

-- ---------------------------------------------------------------------------------------------
-- Los números, de una ficha en una y con tope
-- ---------------------------------------------------------------------------------------------

create table public.fichas_abiertas (
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  ficha      text not null,
  momento    timestamptz not null default now(),
  primary key (usuario_id, ficha)
);
comment on table public.fichas_abiertas is
  'De qué fichas pidió los números cada usuario en la última hora, para el tope. Se borra cada hora.';
create index fichas_abiertas_momento_idx on public.fichas_abiertas (momento);
alter table public.fichas_abiertas enable row level security;
revoke all on public.fichas_abiertas from anon, authenticated;

-- Dos llamadas a propósito: la primera cuenta y no enseña nada; la segunda, ya guardada la cuenta, da los números. En una sola,
-- quien la llama con un filtro que falle según el dato deshace la transacción, y con ella la cuenta: podría sacar los números de
-- todos, cifra a cifra, sin gastar el tope. Durante una hora, volver a abrir la misma ficha no gasta otra ni hace dos llamadas.
--
-- Cuenta también si la ficha no existe o no enseña nada. Un jsonb y no filas, por lo mismo que buscar_conductor().
create function public.numeros_de_ficha(p_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  numeros jsonb;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if (p_id ~ '^[A-Za-z0-9_-]{12}$') is not true then
    raise exception 'Esa ficha no vale' using errcode = 'check_violation';
  end if;
  if not public.licencia_activa(yo) then
    raise exception 'Tu licencia no está activa: no puedes ver teléfonos ni chapas' using errcode = 'check_violation';
  end if;

  -- «< now()»: apuntada en otra llamada, ya terminada; en esta sería igual.
  if exists (
    select 1 from public.fichas_abiertas a
    where a.usuario_id = yo and a.ficha = p_id and a.momento > now() - interval '1 hour' and a.momento < now()
  ) then
    select jsonb_strip_nulls(jsonb_build_object(
             'telefono', case when p.ficha_telefono and p.telefono_visible then p.telefono end,
             'chapa', case when p.ficha_chapa then v.chapa end))
      into numeros
    from public.fichas_publicas f
    join public.perfiles p on p.id = f.conductor_id
    join public.vehiculos v on v.conductor_id = f.conductor_id
    where f.id = p_id and p.rol = 'conductor' and public.licencia_activa(p.id);
    return jsonb_build_object('contada', true) || coalesce(numeros, '{}');
  end if;

  -- Las simultáneas del mismo usuario, de una en una.
  perform pg_advisory_xact_lock(hashtextextended('fichas_abiertas:' || yo::text, 0));
  delete from public.fichas_abiertas a where a.usuario_id = yo and a.momento <= now() - interval '1 hour';
  if (select count(*) from public.fichas_abiertas a where a.usuario_id = yo and a.ficha <> p_id) >= 30 then
    raise exception 'Has abierto muchas fichas: espera un rato' using errcode = 'PT409';
  end if;
  insert into public.fichas_abiertas (usuario_id, ficha) values (yo, p_id)
  on conflict (usuario_id, ficha) do nothing;
  return jsonb_build_object('contada', false);
end;
$$;

comment on function public.numeros_de_ficha is
  'Teléfono y chapa de una ficha, los que su conductor enseñe. «contada: false» = apuntada, hay que llamar otra vez. 30 fichas por hora.';

select cron.schedule('olvidar-fichas-abiertas', '23 * * * *',
  $$delete from public.fichas_abiertas where momento <= now() - interval '1 hour'$$);

-- ---------------------------------------------------------------------------------------------
-- Buscar: lo oculto no encuentra a nadie
-- ---------------------------------------------------------------------------------------------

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
    select a.id, p.id as conductor_id, p.nombre, v.tipo, v.marca, v.color,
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

comment on table public.fichas_publicas is
  'Conductores que aceptan enseñar nombre, tipo, marca, color y, si no los ocultan, teléfono y chapa, y que los encuentren por ellos.';
comment on function public.buscar_conductor is
  'Fichas activas por nombre parecido (en la ciudad del que busca) o por teléfono o chapa enteros, si no los ocultan. Máximo 10; 30 búsquedas por hora.';

revoke execute on function public.activar_ficha, public.ensenar_en_ficha, public.numeros_de_ficha from public, anon;
grant execute on function public.activar_ficha, public.ensenar_en_ficha, public.numeros_de_ficha to authenticated;
