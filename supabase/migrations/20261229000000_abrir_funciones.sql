-- Las funciones encendidas y las novedades, dentro de abrir_app() (8A2). Reglas: docs/17-ola-8.md, «Funciones y sus ajustes».
--
-- La app nueva manda dos datos más y solo recibe lo que cambió. Quien no los manda, que son todas las apps ya instaladas, recibe lo de siempre.
set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------------------------
-- Las funciones
-- ---------------------------------------------------------------------------------------------

-- La versión sale del propio contenido: cambia sola si se toca un ajuste que viaja, se enciende o se apaga algo, o el teléfono pasa a
-- entender más. Los ajustes que no viajan no la mueven. '0' = nada encendido, y es lo que manda quien aún no tiene nada guardado.
create function public.funciones_al_telefono(p_version_app text, p_tiene text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with encendidas as (
    select coalesce(jsonb_object_agg(f.clave, (
             select coalesce(jsonb_object_agg(c.clave, coalesce(f.valores -> c.clave, c.inicial)), '{}')
             from privado.campos_funcion c where c.funcion = f.clave and c.al_telefono)), '{}') as todas
    from public.funciones f
    where f.encendida and public.version_numero(p_version_app) >= public.version_numero(f.desde_version)
  ),
  con_version as (
    select e.todas, case when e.todas = '{}' then '0' else left(md5(e.todas::text), 8) end as v from encendidas e
  )
  select c.todas || jsonb_build_object('v', c.v) from con_version c where c.v <> p_tiene;
$$;
comment on function public.funciones_al_telefono is
  'Las funciones encendidas que entiende esa app, con los ajustes que viajan y su versión «v». Vacío si el teléfono ya tiene esa versión. La que no sale está apagada.';

-- Como entiende_sin_precio(): cuenta el último teléfono con el que abrió; si no se sabe, no la entiende.
create function privado.funcion_vale(p_usuario uuid, p_clave text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((
    select f.encendida and public.version_numero(d.version_app) >= public.version_numero(f.desde_version)
    from public.funciones f cross join public.dispositivos d
    where f.clave = p_clave and d.usuario_id = p_usuario
    order by d.ultimo_acceso desc, d.id
    limit 1), false);
$$;
comment on function privado.funcion_vale is
  'Encendida y que su app la entienda. Con esto rechaza cada función lo nuevo; lo que ya está en marcha no lo mira.';

-- ---------------------------------------------------------------------------------------------
-- Las novedades
-- ---------------------------------------------------------------------------------------------

-- Quien quiera avisar escribe aquí: insert into privado.novedades (usuario_id, tipo, texto).
create table privado.novedades (
  id         bigint generated always as identity primary key,
  usuario_id uuid not null references auth.users (id) on delete cascade,
  tipo       text not null check (tipo ~ '^[a-z][a-z_]{1,29}$'),
  texto      text not null check (char_length(btrim(texto)) between 1 and 200),
  enviada    boolean not null default false,
  creada_en  timestamptz not null default now()
);
comment on table privado.novedades is
  'Textos ya escritos que salen al abrir la app. Se borran cuando el teléfono dice que los tiene, o a los 30 días.';
comment on column privado.novedades.tipo is 'De qué trata, casi siempre la clave de la función. La app que no lo conozca enseña el texto igual.';
comment on column privado.novedades.enviada is 'Salió en alguna respuesta, que pudo cortarse: solo esas se pueden dar por vistas.';
create index novedades_usuario on privado.novedades (usuario_id, id);
alter table privado.novedades enable row level security;
revoke all on privado.novedades from public, anon, authenticated;

-- p_vista: el id de la última que recibió ese teléfono, o 0. Lo que se cortó vuelve a salir. Mirar «enviada» y no solo el id importa: una
-- que se guardó más tarde puede llevar un id menor.
create function public.mis_novedades(p_vista bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  salen jsonb;
begin
  if yo is null or p_vista is null then
    return null;
  end if;
  delete from privado.novedades n where n.usuario_id = yo and n.enviada and n.id <= p_vista;
  with siguientes as materialized (
    select n.id, n.tipo, n.texto from privado.novedades n where n.usuario_id = yo order by n.id limit 3
  ),
  marcadas as (
    update privado.novedades n set enviada = true from siguientes s where n.id = s.id and not n.enviada
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'tipo', s.tipo, 'texto', s.texto) order by s.id) into salen from siguientes s;
  return salen;
end;
$$;
comment on function public.mis_novedades is
  'Borra las propias que el teléfono ya recibió (hasta p_vista) y da las 3 siguientes, de la más vieja a la más nueva. Vacío si no hay.';

revoke execute on function public.funciones_al_telefono, public.mis_novedades from public, anon;
grant execute on function public.funciones_al_telefono, public.mis_novedades to authenticated;
revoke execute on function privado.funcion_vale from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- abrir_app()
-- ---------------------------------------------------------------------------------------------

-- Se cambian unas líneas de la que hay, sin copiarla entera: le cambiaron el texto varias migraciones. Si no es la esperada, falla y no se
-- aplica nada. La de tres datos se quita: con las dos, la API no sabría a cuál llama una app instalada.
do $$
declare
  f constant regprocedure := 'public.abrir_app(text, text, text)';
  cuerpo text := pg_get_functiondef(f);
  cambio text[];
begin
  foreach cambio slice 1 in array array[
    ['p_version_app text DEFAULT NULL::text)',
     'p_version_app text DEFAULT NULL::text, p_funciones text DEFAULT NULL::text, p_novedad bigint DEFAULT NULL::bigint)'],
    [$v$'version', public.aviso_version(p_version_app)) || lo_suyo);$v$,
     $n$'version', public.aviso_version(p_version_app),
    -- Vacías si la app no las pide.
    'funciones', public.funciones_al_telefono(p_version_app, p_funciones), 'novedades', public.mis_novedades(p_novedad)) || lo_suyo);$n$]
  ] loop
    if length(cuerpo) - length(replace(cuerpo, cambio[1], '')) <> length(cambio[1]) then
      raise exception 'En % no está una sola vez: %', f, cambio[1];
    end if;
    cuerpo := replace(cuerpo, cambio[1], cambio[2]);
  end loop;
  drop function public.abrir_app(text, text, text);
  execute cuerpo;
end $$;
revoke execute on function public.abrir_app from public, anon;
grant execute on function public.abrir_app to authenticated;
comment on function public.abrir_app is
  'Al abrir la app: registra el arranque y devuelve perfil, licencia, si hay versión nueva y, si es cliente, su pedido en curso; si es conductor, su día, que no lleva viajes y las solicitudes cerca. Con p_funciones (la «v» que tiene, o 0), las funciones si cambiaron; con p_novedad (el último id que recibió, o 0), hasta 3 novedades. Lo vacío no sale.';

-- ---------------------------------------------------------------------------------------------
-- Limpieza: las que nadie recogió, en la tarea de los viajes (cada pasada, un lote)
-- ---------------------------------------------------------------------------------------------

do $$
declare
  f constant regprocedure := 'privado.olvidar_viajes(integer)';
  cuerpo text := pg_get_functiondef(f);
  viejo constant text := $v$  delete from privado.limpiezas l where l.en < now() - interval '30 days';$v$;
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception 'En % no está una sola vez: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, viejo || $n$
  delete from privado.novedades n where n.id in (
    select v.id from privado.novedades v where v.creada_en < now() - interval '30 days' limit p_tope for update skip locked);$n$);
end $$;
