-- Juntar un SMS con el pago que ya se había apuntado a mano, y no decirle «rechazado» ni «en revisión» a quien no le toca.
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

-- ---------------------------------------------------------------------------------------------
-- Lo que se deshizo no cuenta para quien lo tenía hasta que un administrador diga de quién es
-- ---------------------------------------------------------------------------------------------

create or replace function public.pago_en_revision(p_usuario uuid)
returns boolean
language sql
stable
as $$
  select exists (select 1 from public.pagos g
                 where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones))
      or exists (select 1 from public.pagos_esperados e
                 where e.usuario_id = p_usuario and e.estado = 'abierto' and e.avisado_en > now() - interval '3 days');
$$;
select pg_temp.cambiar('public.esperar_pago(uuid)', $v$g.estado in ('por_confirmar', 'por_revisar'))$v$,
  $n$g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones))$n$);
select pg_temp.cambiar('public.pagos_sin_llegar()', $v$g.estado in ('por_confirmar', 'por_revisar'))$v$,
  $n$g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones))$n$);

-- ---------------------------------------------------------------------------------------------
-- El conductor que está al día no ve un rechazo
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.mi_pago(boolean)', 'order by g.resuelto_en desc, g.id limit 1;', $n$order by g.resuelto_en desc, g.id limit 1;
  -- Si le quedan días de un pago confirmado, un rechazo no le dice nada. Cuando le vuelva a tocar, solo los de entonces.
  if ultimo.estado = 'rechazado'
     and (not le_toca or ultimo.resuelto_en < s.vence - make_interval(days => (select max(x) from public.ajustes a, unnest(a.dias_aviso) x)))
     and exists (select 1 from public.pagos g where g.usuario_id = yo and g.estado = 'confirmado' and (g.hasta_despues > now()
       -- Lo que se le guardó al aplazar el cobro, si aún es lo que cuenta.
       or l.guardado > '0' and (s.vence is null or s.vence > now() and s.vence > l.hasta))) then
    ultimo := null;
  end if;$n$);

-- ---------------------------------------------------------------------------------------------
-- Control
-- ---------------------------------------------------------------------------------------------

-- primero: es, o sería al confirmarlo, el primer pago confirmado de esa persona.
-- juntar_con: los que se le apuntaron a mano sin número. Este SMS puede ser de uno de ellos.
select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$'nota', g.nota,$v$, $n$'primero', case when g.usuario_id is not null and g.estado <> 'rechazado' and not exists (
        select 1 from public.pagos o where o.usuario_id = g.usuario_id and o.id <> g.id and o.estado = 'confirmado'
          and (g.estado <> 'confirmado' or (o.resuelto_en, o.id) < (g.resuelto_en, g.id))) then true end,
    'juntar_con', case when g.medio = 'transferencia' and g.estado <> 'confirmado' then (
      select jsonb_agg(jsonb_build_object('id', o.id, 'cambiada_en', o.cambiada_en, 'medio', o.medio, 'importe', trim_scale(o.importe),
               'moneda', o.moneda, 'fecha', o.fecha, 'nota', o.nota) order by o.resuelto_en desc, o.id)
      from (select * from public.pagos y where y.usuario_id = g.usuario_id and y.estado = 'confirmado' and y.medio <> 'transferencia'
              and y.numero is null and y.sms is null order by y.resuelto_en desc, y.id limit 3) o) end,
    'nota', g.nota,$n$);

alter table public.pagos_cambios drop constraint pagos_cambios_hecho_check;
alter table public.pagos_cambios add constraint pagos_cambios_hecho_check
  check (hecho in ('unido', 'confirmado', 'rechazado', 'deshecho', 'aceptado', 'juntado'));

-- El mismo dinero, dos veces en la lista: queda el apuntado, con el número y lo que dice el mensaje. No da ni quita días.
create function public.control_juntar_pago(p_id uuid, p_cambiada_en timestamptz, p_con uuid, p_con_cambiada_en timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- Primero el que queda: si la orden sí llegó y se cortó la respuesta, da «cambió».
  queda public.pagos := public.pago_a_cambiar(p_con, p_con_cambiada_en);
  g public.pagos := public.pago_a_cambiar(p_id, p_cambiada_en);
begin
  if g.medio <> 'transferencia' or g.estado = 'confirmado' then
    raise exception 'Solo se junta una transferencia sin confirmar' using errcode = 'PT409';
  end if;
  if queda.medio = 'transferencia' or queda.estado <> 'confirmado' or queda.numero is not null or queda.sms is not null then
    raise exception 'Solo se junta con un pago apuntado a mano, confirmado y sin número' using errcode = 'PT409';
  end if;
  if g.usuario_id is distinct from queda.usuario_id then
    raise exception 'No son de la misma persona: di antes de quién es la transferencia' using errcode = 'PT409', detail = 'otra_persona';
  end if;
  -- Lo que se hizo con ella no se pierde.
  update public.pagos_cambios c set pago_id = p_con where c.pago_id = p_id;
  delete from public.pagos x where x.id = p_id;
  update public.pagos x
     set numero = g.numero, discrepancia = (g.importe, g.moneda) is distinct from (x.importe, x.moneda),
         sms = jsonb_strip_nulls(jsonb_build_object('importe', trim_scale(g.importe), 'moneda', g.moneda, 'fecha', g.fecha, 'cuenta', g.cuenta,
           'telefono', g.telefono))
   where x.id = p_con;
  -- Deja de estar «en revisión».
  update public.pagos_esperados e set avisado_en = null where e.usuario_id = queda.usuario_id and e.estado = 'abierto';
  perform public.apuntar_pago(p_con, 'juntado', g.numero);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_con);
end;
$$;
comment on function public.control_juntar_pago is
  'Solo admin: esta transferencia es el pago que ya se apuntó a mano. Queda uno, con el número y el mensaje.';
revoke execute on function public.control_juntar_pago from public, anon;
grant execute on function public.control_juntar_pago to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
