-- Lo que encontró la app de control (S4): periodos en días de Cuba, pedidos de los clientes y si hoy es gratis.
-- Contrato: docs/15-control-cobro-y-ayuda.md. Nada de lo que ya había cambia de nombre ni de sitio.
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

-- 1. «periodo»: «hoy» o «mes», con los límites de control_resumen(): así la lista cuadra con sus cifras. Sin él, «dias», como antes.
--    «min_pedidos» y, en la fila de un cliente, «pedidos»: los que hizo en ese periodo, acordados o no.
do $$
declare
  f constant regprocedure := 'public.control_conductores(jsonb, text, integer)';
begin
  perform pg_temp.cambiar(f, 'contar_todos boolean;', $n$contar_todos boolean;
  min_pedidos integer;
  cuenta_desde timestamptz;
  cuenta_hasta timestamptz;$n$);
  perform pg_temp.cambiar(f, $v$'min_llamadas', 'tarifa']$v$, $n$'min_llamadas', 'tarifa', 'periodo', 'min_pedidos']$n$);
  perform pg_temp.cambiar(f, $v$or f ->> 'dias' !~ '^\d{1,4}$'$v$, $n$or f ->> 'periodo' not in ('hoy', 'mes') or f ?& array['periodo', 'dias'] or f ->> 'min_pedidos' !~ '^\d{1,6}$'
     or f ->> 'dias' !~ '^\d{1,4}$'$n$);
  perform pg_temp.cambiar(f, $v$min_llamadas := coalesce((f ->> 'min_llamadas')::integer, 0);$v$,
    $n$min_llamadas := coalesce((f ->> 'min_llamadas')::integer, 0);
  min_pedidos := coalesce((f ->> 'min_pedidos')::integer, 0);
  cuenta_desde := case f ->> 'periodo'
    when 'hoy' then hoy
    when 'mes' then date_trunc('month', now() at time zone 'America/Havana') at time zone 'America/Havana'
    else now() - make_interval(days => dias) end;
  -- Un viaje puede estar acordado para más tarde hoy.
  cuenta_hasta := case when f ? 'periodo'
    then (date_trunc('day', now() at time zone 'America/Havana') + interval '1 day') at time zone 'America/Havana' else now() end;$n$);
  perform pg_temp.cambiar(f, 'now() - make_interval(days => dias), now()) u on contar_todos', 'cuenta_desde, cuenta_hasta) u on contar_todos');
  perform pg_temp.cambiar(f, 'now() - make_interval(days => dias), now()) u on x.fila <= 20', 'cuenta_desde, cuenta_hasta) u on x.fila <= 20');
  perform pg_temp.cambiar(f, 'and (min_llamadas = 0 or u.llamadas >= min_llamadas)', $n$and (min_llamadas = 0 or u.llamadas >= min_llamadas)
        and (min_pedidos = 0 or min_pedidos <= (
          select count(*) from public.solicitudes s
          where s.cliente_id = x.id and s.creada_en >= cuenta_desde and s.creada_en <= cuenta_hasta))$n$);
  perform pg_temp.cambiar(f, $v$'viajes', u.viajes, 'llamadas', u.llamadas,$v$, $n$'viajes', u.viajes, 'llamadas', u.llamadas,
          'pedidos', case when x.rol = 'cliente' and x.fila <= 20 then (
            select count(*) from public.solicitudes s
            where s.cliente_id = x.id and s.creada_en >= cuenta_desde and s.creada_en <= cuenta_hasta) end,$n$);
end $$;

-- 2. Que hoy sea gratis no es que alguien la cambiara antes: PT412, y volver a abrir la ficha no lo arregla.
select pg_temp.cambiar('public.control_alargar(uuid, timestamptz, integer)', $v$no hay plazo que alargar' using errcode = 'PT409'$v$,
  $n$no hay plazo que alargar' using errcode = 'PT412'$n$);

-- 3. En la ficha de un conductor, si hoy es gratis y desde cuándo se cobra.
select pg_temp.cambiar('public.control_ficha(uuid)', $v$'yo', nullif(p.id = auth.uid(), false),$v$, $n$'yo', nullif(p.id = auth.uid(), false),
      'gratis', (select true from public.ajustes a where p.rol = 'conductor' and coalesce(a.cobro_desde > now(), true)),
      'cobro_desde', (select a.cobro_desde from public.ajustes a where p.rol = 'conductor'),$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
