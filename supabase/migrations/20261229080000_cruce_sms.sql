-- El cruce del SMS de quien cobra con el número que da el conductor (8B17), y dos con la misma chapa a la vez (S-F23).
-- Contrato: docs/17-ola-8.md, «Si se interrumpe el pago».
--
-- Encontrarse por el número, en cualquier orden, ya lo hacían contrastar_pago() y casar_espera(). Aquí: se respeta «pago_a_mano», se dice de
-- quién puede ser un pago sin número ni teléfono, y mi_pago() manda los días que vale la tarjeta vista.
-- Las apps ya instaladas llaman igual y reciben lo mismo. Nada de aquí enciende el cobro ni toca licencias.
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
-- El ajuste «pago_a_mano»
-- ---------------------------------------------------------------------------------------------

-- Existía desde la lista de espera, sin que nadie lo mirara.
update privado.campos_funcion set que_cambia =
  'Desde ese momento. «No vale»: dices tú de quién es. «Vale solo»: se confirma sin ti si todo cuadra y tienes puesto el pago automático.'
where funcion = 'pago' and clave = 'pago_a_mano';

select pg_temp.cambiar('public.contrastar_pago(uuid)', 'llego date;', $n$llego date;
  modo text := privado.valores_funcion('pago') ->> 'pago_a_mano';
  -- Cuadra, pero se sabe de quién es por el número que dio, y eso pide el toque de un administrador.
  con_toque boolean := false;$n$);
-- «no»: el número no dice de quién es. Queda como si nadie lo hubiera dicho, y control ve quién lo dio en «tambien». Si contradice al
-- teléfono, o lo dan varios, sigue contando: lo mira una persona.
select pg_temp.cambiar('public.contrastar_pago(uuid)', $v$if cardinality(lo_dicen) = 1 and (del_telefono = '{}' or lo_dicen <@ del_telefono) then$v$,
  $n$if modo = 'no' and cardinality(lo_dicen) = 1 and (del_telefono = '{}' or lo_dicen <@ del_telefono) then
      lo_dicen := '{}';
    end if;
    if cardinality(lo_dicen) = 1 and (del_telefono = '{}' or lo_dicen <@ del_telefono) then$n$);
-- Da igual cómo diga el teléfono que leyó el número. Si el SMS de quien cobra trae el teléfono de siempre del conductor, no hace falta número.
select pg_temp.cambiar('public.contrastar_pago(uuid)', 'if quien <> all (del_telefono) and (', $n$con_toque := coalesce(modo <> 'solo' and quien = any (lo_dicen) and not (
      cardinality(del_telefono) = 1 and quien = any (del_telefono) and exists (
        select 1 from privado.telefonos_desde t
        where t.usuario_id = quien and t.telefono = g.telefono
          and (t.desde <= g.recibido_en - interval '30 days' or a.comprobar_numero_sms and t.comprobado_en is not null))), false);
    if quien <> all (del_telefono) and ($n$);
select pg_temp.cambiar('public.contrastar_pago(uuid)', $v$if r = '{}' and a.pago_automatico and not g.a_mano and$v$,
  $n$if r = '{}' and a.pago_automatico and not g.a_mano and not con_toque and$n$);

-- ---------------------------------------------------------------------------------------------
-- «Puede ser de…»
-- ---------------------------------------------------------------------------------------------

create index esperas_pago_sin_numero on privado.esperas_pago (importe, moneda, avisado_en desc, n desc)
where numero is null and pago_id is null and estado in ('esperando', 'a_mano');

-- Quienes dicen que pagaron ese importe por esas fechas, sin dar número, y aún se les busca. Solo lo propone: decide una persona.
-- Los 5 últimos en avisar; «mas» si hay otros. Vacío si no hay nadie.
create function privado.puede_ser_de(g public.pagos)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with quienes as materialized (
    select x.n, x.usuario_id, x.avisado_en, row_number() over (order by x.avisado_en desc, x.n desc) as fila
    from (
      select y.n, y.usuario_id, y.avisado_en from privado.esperas_pago y
      where y.importe = g.importe and y.moneda = g.moneda and y.numero is null and y.pago_id is null and y.estado in ('esperando', 'a_mano')
        -- El mismo margen que la fecha: hasta 10 días antes de avisar y uno después.
        and y.avisado_en >= (g.fecha - 1)::timestamp at time zone 'America/Havana'
        and y.avisado_en < (g.fecha + 11)::timestamp at time zone 'America/Havana'
        and not privado.deuda_pagada(y.usuario_id, y.deuda, y.avisado_en)
      order by y.avisado_en desc, y.n desc limit 6) x
  )
  select case when count(*) > 0 then jsonb_build_object('mas', count(*) > 5, 'filas',
      jsonb_agg(jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono, 'aviso', q.n,
        'avisado_en', date_trunc('second', q.avisado_en)) order by q.fila) filter (where q.fila <= 5)) end
  from quienes q join public.perfiles p on p.id = q.usuario_id;
$$;
revoke execute on function privado.puede_ser_de from public, anon, authenticated;

select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$'tambien', ($v$, $n$'puede_ser', case
      when g.usuario_id is null and g.estado = 'por_revisar' and 'sin_conductor' = any (g.razones) then privado.puede_ser_de(g) end,
    'tambien', ($n$);

-- ---------------------------------------------------------------------------------------------
-- Los días que vale la tarjeta vista
-- ---------------------------------------------------------------------------------------------

-- Solo a la app que manda un id y cuando se le enseña a dónde pagar: es para guardarla.
select pg_temp.cambiar('public.mi_pago(boolean, uuid)', $v$'buscar_h', v -> 'buscar_numero_h',$v$, $n$'buscar_h', v -> 'buscar_numero_h',
      'tarjeta_gracia_dias', case when la_tarjeta.id is not null then v -> 'tarjeta_gracia_dias' end,$n$);

-- ---------------------------------------------------------------------------------------------
-- La misma chapa a la vez (S-F23)
-- ---------------------------------------------------------------------------------------------

-- Dos que guardaban la misma en el mismo instante no se veían, y ninguno avisaba. Ahora el segundo espera a que el primero acabe y lo ve. Solo
-- esperan los de esa chapa. Buscar quién la lleva usa además el índice: antes recorría todos los transportes.
create or replace function public.avisar_chapa_repetida() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  la_chapa text := public.chapa_normal(new.chapa);
begin
  if la_chapa <> '' then
    -- En una orden aparte de la de buscar: así la búsqueda ya ve lo que guardó el otro.
    perform pg_advisory_xact_lock(hashtextextended('chapa:' || la_chapa, 0));
    if exists (select 1 from unnest(privado.con_la_chapa(la_chapa)) c where c <> new.conductor_id) then
      insert into public.revisiones (usuario_id, tipo, resumen)
      values (new.conductor_id, 'chapa_repetida', public.resumen(la_chapa)) on conflict do nothing;
    end if;
  end if;
  return null;
end;
$$;

drop function pg_temp.cambiar(regprocedure, text, text);
