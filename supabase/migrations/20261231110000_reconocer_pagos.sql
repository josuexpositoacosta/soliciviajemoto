-- El número que un conductor saca de la lista de su banco puede no ser el del SMS de quien cobra (docs/18-pago-directo.md, L4). Si ese número
-- no está entre los pagos, el aviso vale como si no lo trajera: se propone o se cierra, pero no dice de quién es un pago ni lo confirma.
-- Y lo apuntado a mano con un número así se puede juntar con su SMS. Las apps ya instaladas llaman igual y reciben lo mismo.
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

-- El número con el que se apuntó a mano un pago que después se juntó con su SMS. Ya se usó: no vale para apuntar otro, y quien lo dio habla de ese pago.
alter table public.pagos add column numero_antes text;
create index pagos_numero_antes on public.pagos (numero_antes) where numero_antes is not null;

-- ---------------------------------------------------------------------------------------------
-- Cerrar el aviso con el pago de su dueño
-- ---------------------------------------------------------------------------------------------

-- Un rechazo no se le pasa a un aviso que trae número: puede ser de otro pago suyo.
select pg_temp.cambiar('privado.casar_espera(public.pagos)',
  $v$or not deshecho and y.numero is null and y.pago_id is null and y.estado in ('empezado', 'esperando', 'a_mano')$v$,
  $n$or not deshecho and y.pago_id is null and y.estado in ('empezado', 'esperando', 'a_mano')
         and (y.numero is null or y.origen = 'lista' and g.estado <> 'rechazado'
              and not exists (select 1 from public.pagos z where z.numero = y.numero))$n$);
select pg_temp.cambiar('privado.casar_espera(public.pagos)', 'or y.pago_id is null and y.numero = g.numero',
  'or y.pago_id is null and y.numero in (g.numero, g.numero_antes)');
select pg_temp.cambiar('privado.casar_espera(public.pagos)', 'coalesce(y.numero = g.numero, false) desc,',
  'coalesce(y.numero = g.numero, false) desc, coalesce(y.numero = g.numero_antes, false) desc,');
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer)',
  'select * into g from public.pagos y where y.numero = num for update;',
  'select * into g from public.pagos y where y.numero = num or y.numero_antes = num order by coalesce(y.numero = num, false) desc, y.id limit 1 for update;');
-- Lo mismo si el pago llegó antes que el aviso.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer)',
  'where z.pago_id = y.id) and num is null', $n$where z.pago_id = y.id) and (num is null or p_origen = 'lista')$n$);

-- ---------------------------------------------------------------------------------------------
-- «Puede ser de…»
-- ---------------------------------------------------------------------------------------------

drop index privado.esperas_pago_sin_numero;
create index esperas_pago_sin_numero on privado.esperas_pago (importe, moneda, avisado_en desc, n desc)
where (numero is null or origen = 'lista') and pago_id is null and estado in ('esperando', 'a_mano');

-- Como antes, y con los que dieron un número de la lista que no está entre los pagos. Con número, uno puede tener varios avisos: sale una vez.
create or replace function privado.puede_ser_de(g public.pagos)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with avisos as materialized (
    select y.n, y.usuario_id, y.avisado_en from privado.esperas_pago y
    where y.importe = g.importe and y.moneda = g.moneda and (y.numero is null or y.origen = 'lista') and y.pago_id is null
      and y.estado in ('esperando', 'a_mano')
      and not exists (select 1 from public.pagos z where z.numero = y.numero)
      -- El mismo margen que la fecha: hasta 10 días antes de avisar y uno después.
      and y.avisado_en >= (g.fecha - 1)::timestamp at time zone 'America/Havana'
      and y.avisado_en < (g.fecha + 11)::timestamp at time zone 'America/Havana'
      and not privado.deuda_pagada(y.usuario_id, y.deuda, y.avisado_en)
    -- 6 personas, aunque cada una tenga todos los avisos que se le dejan.
    order by y.avisado_en desc, y.n desc limit 6 * privado.ajuste_pago('avisos_abiertos')
  ), quienes as (
    select x.*, row_number() over (order by x.avisado_en desc, x.n desc) as fila
    from (select distinct on (a.usuario_id) a.* from avisos a order by a.usuario_id, a.avisado_en desc, a.n desc) x
  )
  select case when count(*) > 0 then jsonb_build_object('mas', count(*) > 5, 'filas',
      jsonb_agg(jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono, 'aviso', q.n,
        'avisado_en', date_trunc('second', q.avisado_en)) order by q.fila) filter (where q.fila <= 5)) end
  from quienes q join public.perfiles p on p.id = q.usuario_id;
$$;

-- ---------------------------------------------------------------------------------------------
-- Juntar lo apuntado a mano con su SMS
-- ---------------------------------------------------------------------------------------------

-- Con número, solo se propone si son de los mismos días: el del mes pasado es otro pago.
select pg_temp.cambiar('public.pago_para_control(public.pagos)', 'and y.numero is null and y.sms is null',
  'and y.sms is null and (y.numero is null or abs(g.fecha - y.fecha) <= 10)');
select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$'fecha', o.fecha, 'nota', o.nota)$v$,
  $n$'fecha', o.fecha, 'numero', o.numero, 'nota', o.nota)$n$);

select pg_temp.cambiar('public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)',
  $v$or queda.numero is not null or queda.sms is not null then$v$, 'or queda.sms is not null then');
select pg_temp.cambiar('public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)', 'confirmado y sin número', 'confirmado y sin su mensaje');
select pg_temp.cambiar('public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)', 'set numero = g.numero,', 'set numero = g.numero, numero_antes = x.numero,');
select pg_temp.cambiar('public.control_registrar_pago(uuid, uuid, text, numeric, text, integer, text, boolean)',
  'where x.numero = num)', 'where x.numero = num or x.numero_antes = num)');
-- También se ve en los cambios.
select pg_temp.cambiar('public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)', $v$'juntado', g.numero)$v$,
  $n$'juntado', g.numero || coalesce(' (antes, ' || queda.numero || ')', ''))$n$);
comment on function public.control_juntar_pago is
  'Solo admin: esta transferencia es el pago que ya se apuntó a mano, con número o sin él. Queda uno, con el número y el mensaje de la transferencia.';

drop function pg_temp.cambiar(regprocedure, text, text);
