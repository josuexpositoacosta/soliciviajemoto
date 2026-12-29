-- Para control: quién está a punto de ganar el premio por invitar (8D8) y quién pidió ayuda y sigue solo (8E5).
-- Todo son claves nuevas en lo que control ya pide, y otro orden en las ayudas: las apps instaladas no notan nada más.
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
-- Cerca del premio
-- ---------------------------------------------------------------------------------------------

-- Lo que lleva cada uno para su siguiente premio. No sale quien no puede ganarlo, ni quien ya lo ganó si no se repite.
create function privado.hacia_el_premio(p_usuarios uuid[])
returns table (usuario_id uuid, lleva integer, meta integer, faltan integer)
language sql
stable
set search_path = ''
as $$
  select u.id, c.n, f.meta, greatest(0, f.meta - c.n)
  from (select (w.v ->> 'ref_meta')::integer as meta, (w.v ->> 'ref_repetir')::boolean as repetir
        from (select privado.valores_funcion('referidos') as v offset 0) w) f
  cross join unnest(p_usuarios) u(id)
  cross join lateral (select count(*)::integer as n from public.referidos r
                      where r.invita_id = u.id and r.estado = 'cuenta' and r.premio_id is null) c
  where (f.repetir or not exists (select 1 from privado.premios p where p.usuario_id = u.id))
    and privado.puede_ganar(u.id);
$$;
revoke execute on function privado.hacia_el_premio from public, anon, authenticated;

-- Quien invita ve la misma cuenta.
select pg_temp.cambiar('privado.mis_premios(uuid)', $v$case when f.repetir or not exists (select 1 from privado.premios p where p.usuario_id = p_usuario)
                  then greatest(0, f.meta - c.sin_premio) end)$v$, '(select h.faltan from privado.hacia_el_premio(array[p_usuario]) h))');
select pg_temp.cambiar('privado.mis_premios(uuid)', ', count(*) filter (where r.premio_id is null) as sin_premio', '');

-- Con 0 ya llegó: se le apunta solo en minutos.
select pg_temp.cambiar('public.control_referidos(jsonb, jsonb)', $v$'cuantos', (select count(*) from gente),$v$,
  $n$'cuantos', (select count(*) from gente),
        'cerca', case when p_tras is null then (
          select jsonb_agg(jsonb_build_object('id', x.usuario_id, 'nombre', x.nombre, 'lleva', x.lleva, 'meta', x.meta) order by x.faltan, x.usuario_id)
          from (select h.*, q.nombre
                from privado.hacia_el_premio(array(select distinct r.invita_id from public.referidos r
                                                   where r.estado = 'cuenta' and r.premio_id is null and r.invita_id is not null)) h
                join public.perfiles q on q.id = h.usuario_id
                where h.faltan between 1 and 2 order by h.faltan, h.usuario_id limit 20) x) end,$n$);
comment on function public.control_referidos is
  'Solo admin: quién ha invitado, cuántos le cuentan y cuántos premios tiene, y en la primera página «cerca»: a quiénes les faltan 1 o 2 para el premio; con {"invita": id}, sus premios, su descuento y sus invitados con su estado, cuántos hay de cada uno y lo que hace falta para decidir o anular.';

-- ---------------------------------------------------------------------------------------------
-- Quien pidió ayuda y sigue solo
-- ---------------------------------------------------------------------------------------------

-- Los de hoy y los que sigan abiertos de ayer, de 20 en 20: primero los que siguen solos, el que más lleva arriba; después, lo último primero.
-- Quiénes estaban solos se fija en la primera página y va en «tras»: si a uno le llega ayuda, o se queda solo otro, nadie sale dos veces ni se
-- salta. Un «tras» sin «solos» (nadie lo estaba, o es de antes de esta versión) sigue por lo último, como siempre.
-- shortcut: el «tras» lleva unos 40 bytes por cada uno que esté solo; si llegan a ser cientos a la vez, guardar desde cuándo lo está cada uno.
create or replace function public.control_auxilios(p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  desde timestamptz := date_trunc('day', now(), 'America/Havana');
  solos uuid[];
  van integer := 0; -- cuántos de ellos ya se dieron; vacío = todos, y se va por los demás
begin
  perform public.solo_admin();
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'creado_en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  if p_tras is null then
    solos := array(select a.id from public.auxilios a
                   where a.cerrado_en is null and a.estado = 'buscando' and a.caduca_en > now() order by a.creado_en, a.id);
  else
    solos := array(select s.id::uuid from jsonb_array_elements_text(p_tras -> 'solos') with ordinality s(id, n) order by s.n);
    van := array_position(solos, (p_tras ->> 'id')::uuid);
  end if;
  return (
    with pagina as materialized (
      select t.*, row_number() over (order by t.puesto, t.creado_en desc, t.id desc) as fila
      from (
        select a.*, s.n as puesto
        from unnest(solos) with ordinality s(id, n) join public.auxilios a on a.id = s.id
        where s.n > van
        union all
        (select a.*, null from public.auxilios a
         where (a.creado_en >= desde or a.cerrado_en is null) and a.id <> all (solos)
           and (van is not null or (a.creado_en, a.id) < ((p_tras ->> 'creado_en')::timestamptz, (p_tras ->> 'id')::uuid))
         order by a.creado_en desc, a.id desc limit 21)
      ) t
      order by t.puesto, t.creado_en desc, t.id desc limit 21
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
      'tras', case when count(*) > 20 then (
        select jsonb_build_object('creado_en', u.creado_en, 'id', u.id, 'solos', case when solos <> '{}' then to_jsonb(solos) end)
        from pagina u where u.fila = 20) end))
    from pagina z
    join public.perfiles p on p.id = z.conductor_id
    left join public.perfiles y on y.id = z.ayuda_id);
end;
$$;
comment on function public.control_auxilios is
  'Solo admin: las ayudas de hoy y las que siguen abiertas, primero las que nadie atiende, con quién la pidió, quién fue y cómo acabó. Sin el punto ni la nota.';

-- Para Inicio: el que más lleva de los que pidieron hace más de 10 minutos y siguen solos, y cuántos son. «id» es el de la ayuda.
select pg_temp.cambiar('public.control_resumen()', $v$'cobro_desde', a.cobro_desde,$v$,
  $n$'cobro_desde', a.cobro_desde,
      'ayuda_sola', (
        select jsonb_build_object('cuantos', count(*) over (), 'id', x.id, 'nombre', q.nombre, 'desde', date_trunc('second', x.creado_en))
        from public.auxilios x join public.perfiles q on q.id = x.conductor_id
        where x.cerrado_en is null and x.estado = 'buscando' and x.caduca_en > now() and x.creado_en < now() - interval '10 minutes'
          and exists (select 1 from public.funciones f where f.clave = 'auxilio' and f.encendida)
        order by x.creado_en, x.id limit 1),$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
