-- Borrar la cuenta propia desde la app. Qué se va y qué se queda: docs/03-datos.md, «Borrar la cuenta».
--
-- Casi todo se va solo, por las claves foráneas, y de los pagos ya se ocupa soltar_pagos(). Aquí va lo que ninguna de las dos sabe: cuándo no
-- se puede, lo que nombra a la persona sin apuntar a su cuenta y la marca de la prueba.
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

create function public.borrar_mi_cuenta()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_correo text;
  administra boolean;
  mio public.perfiles;
  tel text;
  pila text;
  que text;
  cual uuid;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select nullif(lower(u.email), ''), u.raw_app_meta_data ->> 'rol' = 'admin' into el_correo, administra from auth.users u where u.id = yo;
  -- Ya se borró y la respuesta se perdió por el camino.
  if not found then
    return;
  end if;
  if administra then
    raise exception 'Eres administrador: otro administrador tiene que quitarte antes ese permiso' using errcode = 'PT409', detail = 'admin';
  end if;

  -- El turno, lo que pidió y después la persona, como quien cobra y como aceptar_oferta(): nadie le acepta un viaje a medio borrar.
  perform public.turno_de_cobro();
  perform 1 from public.solicitudes s where s.cliente_id = yo and s.estado in ('abierta', 'asignada') order by s.id for update;
  select * into mio from public.perfiles p where p.id = yo for update;
  perform 1 from public.auxilios a where a.cerrado_en is null and yo in (a.conductor_id, a.ayuda_id) for update;

  -- Uno de hace más de 12 h quedó olvidado, como en el resto de la app.
  select case when s.es_domicilio then 'domicilio' else 'viaje' end, case when s.conductor_id = yo then s.id end into que, cual
  from public.solicitudes s
  where yo in (s.cliente_id, s.conductor_id) and s.estado = 'asignada' and s.recogida_en > now() - interval '12 hours'
  order by s.recogida_en limit 1;
  if not found then
    -- Entregado, pero lleva encima el dinero de quien lo mandó.
    select 'dinero', s.id into que, cual
    from public.solicitudes s join public.domicilios d on d.solicitud_id = s.id
    where s.conductor_id = yo and s.estado = 'completada' and d.cobro is not null and d.devuelto_en is null
      and d.entregado_en > now() - interval '12 hours'
    order by d.entregado_en limit 1;
  end if;
  if que is null then
    select 'ayuda' into que from public.auxilios a
    where a.estado = 'en_camino' and a.cerrado_en is null and a.caduca_en > now() and yo in (a.conductor_id, a.ayuda_id) limit 1;
  end if;
  if que is not null then
    raise exception 'Termina antes lo que tienes en marcha' using errcode = 'PT409', detail = que, hint = coalesce(cual::text, '');
  end if;

  -- La marca de que ya tuvo su prueba: resúmenes con clave, de los que no sale ningún dato. La de su número ya está.
  insert into public.telefonos_usados (resumen)
  select x.resumen
  from public.licencias l
  left join public.dispositivos d on d.id = l.dispositivo_id
  cross join lateral unnest(array[public.resumen(d.instalacion_id), public.resumen(el_correo)]) x(resumen)
  where l.usuario_id = yo and l.conductor_desde is not null and x.resumen is not null
  on conflict do nothing;

  -- Lo que le nombra sin apuntar a su cuenta: un pago sin dueño con su número, si nadie más lo lleva, y avisos por leer de otros.
  tel := nullif(public.telefono_normal(mio.telefono), '');
  update public.pagos g set telefono = null, sms = g.sms - 'telefono'
  where g.usuario_id is null and tel in (g.telefono, g.sms ->> 'telefono')
    and not exists (select 1 from public.perfiles p where p.id <> yo and public.telefono_normal(p.telefono) = tel);
  pila := nullif(privado.primer_nombre(mio.nombre), '');
  update privado.novedades n set texto = 'Tu invitado' || substr(n.texto, char_length(pila) + 1)
  from public.referidos r
  where r.invitado_id = yo and n.usuario_id = r.invita_id and n.tipo = 'referidos' and starts_with(n.texto, pila || ' ');
  delete from privado.novedades n where n.tipo = 'pago_en_espera' and strpos(n.texto, 'pago de ' || left(mio.nombre, 35)) > 0;

  -- Quien espera su precio lo ve quitarse. Lo que él tenía pedido sin conductor desaparece con la cuenta.
  perform public.avisar('cliente', s.cliente_id, 'ofertas', s.id)
  from public.ofertas o join public.solicitudes s on s.id = o.solicitud_id
  where o.conductor_id = yo and o.estado = 'enviada' and s.estado = 'abierta';

  -- El registro de entradas de Auth lleva el correo y no cuelga de la cuenta. Si la base no deja tocarlo, la cuenta se borra igual.
  begin
    delete from auth.audit_log_entries e where e.payload ->> 'actor_id' = yo::text;
  exception when insufficient_privilege or undefined_table then
    raise warning 'No se pudo limpiar el registro de entradas: %', sqlerrm;
  end;

  -- Las dos a la vez: si cada clave foránea vacía la suya por su cuenta, la que mira el precio aceptado puede tropezar con que ya no está.
  update public.solicitudes set conductor_id = null, oferta_aceptada_id = null where conductor_id = yo;
  delete from auth.users u where u.id = yo;
end;
$$;
comment on function public.borrar_mi_cuenta is
  'Borra al momento la cuenta de quien llama, y solo esa. Repetirla no hace nada. PT409 si no se puede: detail = viaje, domicilio, dinero, ayuda o admin; hint = el viaje, si es quien lo lleva.';
revoke execute on function public.borrar_mi_cuenta from public, anon;
grant execute on function public.borrar_mi_cuenta to authenticated;

-- ---------------------------------------------------------------------------------------------
-- La prueba, una vez: también para quien vuelve
-- ---------------------------------------------------------------------------------------------

comment on table public.telefonos_usados is
  'Lo que ya tuvo su prueba: números con los que entró un conductor y las marcas de quien borró su cuenta. Solo resúmenes: de aquí no sale ningún dato.';
select pg_temp.cambiar('public.entrar_como_conductor(uuid)', 'instalacion text;', $n$instalacion text;
  correo bytea := (select public.resumen(lower(u.email)) from auth.users u where u.id = p_usuario);$n$);
select pg_temp.cambiar('public.entrar_como_conductor(uuid)', 'o.usuario_id <> p_usuario and o.conductor_desde is not null',
  $n$o.usuario_id <> p_usuario and o.conductor_desde is not null
  ) or exists (
    select 1 from public.telefonos_usados t where t.resumen in (public.resumen(instalacion), correo)$n$);
select pg_temp.cambiar('public.entrar_como_conductor(uuid)', $v$'instalacion_repetida', public.resumen(instalacion))$v$,
  $n$'instalacion_repetida', coalesce(public.resumen(instalacion), correo))$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
