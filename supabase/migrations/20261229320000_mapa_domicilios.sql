-- Quién lleva domicilios, en el mapa del cliente (8L1 f): «dom» en transportes_en_mapa().
--
-- Solo lo trae quien los lleva y solo con Domicilio encendida; si no, la respuesta es la de antes, letra por letra. Con una tabla no se puede:
-- la API manda todas las columnas, también las vacías. Por eso transportes_en_mapa() pasa a dar el JSON ya hecho, y la tabla de siempre
-- queda por dentro, en privado.transportes(), que añade de quién es cada fila.
-- Todo en un bloque: «db push» no abre una transacción para el archivo, y nadie puede encontrarse sin mapa entre borrarla y crearla.
do $$
declare
  cuerpo text := pg_get_functiondef('public.transportes_en_mapa(extensions.geography, text, public.tipo_transporte, integer)'::regprocedure);
  c record;
begin
  set local lock_timeout = '5s';
  for c in select * from (values
    ('FUNCTION public.transportes_en_mapa(', 'FUNCTION privado.transportes('),
    ('ficha text)', 'ficha text, conductor uuid)'),
    ('f.id as ficha', 'f.id as ficha, p.id as conductor'),
    (E'c.ficha\n', E'c.ficha, c.conductor\n')) x(viejo, nuevo)
  loop
    if length(cuerpo) - length(replace(cuerpo, c.viejo, '')) <> length(c.viejo) then
      raise exception 'transportes_en_mapa no es la esperada: %', c.viejo;
    end if;
    cuerpo := replace(cuerpo, c.viejo, c.nuevo);
  end loop;
  execute cuerpo;
  revoke execute on function privado.transportes from public, anon, authenticated;

  -- La única que la usaba por dentro: cuántos hay cerca al pedir un viaje.
  cuerpo := pg_get_functiondef('privado.crear_solicitud'::regproc);
  if length(cuerpo) - length(replace(cuerpo, 'public.transportes_en_mapa(', '')) <> length('public.transportes_en_mapa(') then
    raise exception 'crear_solicitud no es la esperada';
  end if;
  execute replace(cuerpo, 'public.transportes_en_mapa(', 'privado.transportes(');

  drop function public.transportes_en_mapa(extensions.geography, text, public.tipo_transporte, integer);
  create function public.transportes_en_mapa(
    p_ubicacion extensions.geography,
    p_ciudad    text,
    p_tipo      public.tipo_transporte default null,
    p_radio     integer default null
  )
  returns json
  language sql
  stable
  security definer
  set search_path = ''
  as $f$
    -- Entre fila y fila, lo mismo que ponía la API.
    select coalesce('[' || string_agg(case when x.dom then left(x.fila, -1) || ',"dom":true}' else x.fila end, E', \n ') || ']', '[]')::json
    from (
      select row_to_json((select r from (select t.lat, t.lon, t.distancia_m, t.tipo, t.hace_min, t.ficha) r))::text as fila,
             -- La misma regla que al repartirlos; lo demás (libre, con licencia, a 10 km) ya lo cumple quien sale aquí.
             (select privado.funcion_vale((select auth.uid()), 'domicilio')) and privado.lleva_domicilios(t.conductor) as dom
      from privado.transportes(p_ubicacion, p_ciudad, p_tipo, p_radio) t) x;
  $f$;
  revoke execute on function public.transportes_en_mapa from public, anon;
  grant execute on function public.transportes_en_mapa to authenticated;
end $$;

comment on function privado.transportes is
  'Lo que enseña transportes_en_mapa(), con de quién es cada fila: eso no sale nunca del servidor.';
comment on function public.transportes_en_mapa is
  'Transportes libres cerca: lat, lon, distancia_m, tipo, hace_min y ficha, que solo la llevan los que la activaron. Todo sale de la posición redondeada a ~100 m. «dom», solo en quien puede recibir un domicilio y si está encendido.';

-- La regla, tal cual, pero en plpgsql: así la base guarda cómo hacerla y no la prepara de nuevo en cada fila, que era casi todo lo que tardaba
-- «dom» (14 ms con 60 filas). Vale para todos los que la usan.
do $$
declare
  f regprocedure;
  regla text;
begin
  set local lock_timeout = '5s';
  foreach f in array array['public.version_numero(text)', 'privado.entiende_funcion(uuid, text)', 'privado.lleva_domicilios(uuid)']::regprocedure[] loop
    select p.prosrc into strict regla from pg_catalog.pg_proc p where p.oid = f and p.prosrc ~ '^\s*select [^;]*;\s*$';
    execute replace(replace(pg_get_functiondef(f), 'LANGUAGE sql', 'LANGUAGE plpgsql'), regla,
      E'\nbegin\n  return (' || rtrim(regla, E'; \n') || E');\nend;\n');
  end loop;
end $$;
