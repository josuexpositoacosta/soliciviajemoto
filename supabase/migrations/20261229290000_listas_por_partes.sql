-- Las listas que quedaban, por partes (8A0c). Siempre «lo que sigue a esta fila»: si entra o sale alguna, ninguna se repite ni se salta.
-- Las apps instaladas llaman igual y reciben lo mismo.
set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------------------------
-- El archivo de viajes
-- ---------------------------------------------------------------------------------------------

-- Cuántos caben en la página, 50 como mucho. Sin decirlo, 10: es lo que esperan las instaladas. Se parte de la que hay, y se borra la
-- anterior: con las dos, una llamada sin p_cuantos sería ambigua.
do $$
declare
  cuerpo text := pg_get_functiondef('public.mis_viajes(timestamptz, uuid, timestamptz)'::regprocedure);
  c record;
begin
  for c in select * from (values
    ('DEFAULT NULL::timestamp with time zone)', 'DEFAULT NULL::timestamp with time zone, p_cuantos integer DEFAULT 10)'),
    ('limit 11', 'limit least(greatest(coalesce(p_cuantos, 10), 1), 50) + 1'),
    ('limit 10', 'limit least(greatest(coalesce(p_cuantos, 10), 1), 50)'),
    ('count(*) > 10', 'count(*) > least(greatest(coalesce(p_cuantos, 10), 1), 50)')) x(viejo, nuevo)
  loop
    if length(cuerpo) - length(replace(cuerpo, c.viejo, '')) <> length(c.viejo) then
      raise exception 'mis_viajes no es la esperada';
    end if;
    cuerpo := replace(cuerpo, c.viejo, c.nuevo);
  end loop;
  drop function public.mis_viajes(timestamptz, uuid, timestamptz);
  execute cuerpo;
end $$;
comment on function public.mis_viajes is
  'Mis viajes pasados, p_cuantos por página (10 si no se dice, 50 como mucho) y el último primero. Sin teléfono ni chapa.';
revoke execute on function public.mis_viajes from public, anon;
grant execute on function public.mis_viajes to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Mis conductores
-- ---------------------------------------------------------------------------------------------

-- Lee de mis_conductores(): lo que cada uno oculta se decide en un solo sitio. Guardar ya tiene el mismo tope de 100, así que no falta nadie.
create function public.mis_conductores_por_partes(
  p_antes    timestamptz default null,
  p_antes_id uuid default null,
  p_cuantos  integer default 20
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with tope as (select least(greatest(coalesce(p_cuantos, 20), 1), 50) as n),
  pagina as (
    select m.*, g.guardado_en, row_number() over (order by g.guardado_en desc, g.id) as orden
    from public.mis_conductores() m
    join public.conductores_guardados g on g.id = m.id
    where p_antes is null or g.guardado_en < p_antes or g.guardado_en = p_antes and g.id > p_antes_id
  )
  select jsonb_build_object(
    'mas', count(p.id) > t.n,
    'conductores', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
        'id', p.id, 'guardado_en', p.guardado_en, 'nombre', p.nombre, 'telefono', p.telefono, 'tipo', p.tipo, 'marca', p.marca,
        'color', p.color, 'ficha', p.ficha, 'disponible', p.disponible)) order by p.orden) filter (where p.orden <= t.n), '[]'))
  from tope t left join pagina p on true
  group by t.n;
$$;
comment on function public.mis_conductores_por_partes is
  'Lo de mis_conductores(), de p_cuantos en p_cuantos (20 si no se dice, 50 como mucho). p_antes y p_antes_id: guardado_en e id de la última recibida.';
revoke execute on function public.mis_conductores_por_partes from public, anon;
grant execute on function public.mis_conductores_por_partes to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Control: los cambios de antes
-- ---------------------------------------------------------------------------------------------

-- control_ajustes(), control_funciones() y control_ficha() siguen dando los 20 últimos. Aquí están todos, iguales y con su id.
create function public.control_cambios(p_que text, p_persona uuid default null, p_antes bigint default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  if p_que is null or p_que not in ('ajustes', 'funciones', 'licencia') or (p_que = 'licencia') <> (p_persona is not null) then
    raise exception 'Ese historial no existe' using errcode = 'invalid_parameter_value';
  end if;
  return (
    select jsonb_build_object('mas', count(*) > 20,
             'filas', coalesce(jsonb_agg(x.fila order by x.id desc) filter (where x.orden <= 20), '[]'))
    from (
      select y.id, y.fila, row_number() over (order by y.id desc) as orden
      from (
        select c.id, to_jsonb(c) - 'quien' as fila from public.ajustes_cambios c where p_que = 'ajustes'
        union all
        select c.id, to_jsonb(c) - 'quien' from public.funciones_cambios c where p_que = 'funciones'
        union all
        select c.id, jsonb_build_object('id', c.id, 'en', date_trunc('second', c.en), 'cambios', c.cambios,
                 'por', case when c.quien = c.usuario_id then 'usuario' else coalesce(c.correo, 'servidor') end)
        from public.licencias_cambios c where p_que = 'licencia' and c.usuario_id = p_persona
      ) y
      where p_antes is null or y.id < p_antes
      order by y.id desc
      limit 21
    ) x);
end;
$$;
comment on function public.control_cambios is
  'Solo admin: quién cambió qué, de 20 en 20 y lo último primero: «ajustes», «funciones» o la «licencia» de p_persona. p_antes: el id de la última recibida.';
revoke execute on function public.control_cambios from public, anon;
grant execute on function public.control_cambios to authenticated;
