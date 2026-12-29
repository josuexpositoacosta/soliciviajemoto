-- Repaso del cobro (S-F28). Las apps instaladas llaman igual y reciben la misma forma. Nada de aquí enciende el cobro.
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
-- Qué viajes cuentan como uso
-- ---------------------------------------------------------------------------------------------

-- Los acordados, los que canceló el conductor y los que canceló el cliente cuando ya había llegado.
create function privado.cuenta_como_uso(s public.solicitudes)
returns boolean
language sql
immutable
as $$
  select s.estado in ('asignada', 'completada') or s.cancelada_por = 'conductor' or s.cancelada_por = 'cliente' and s.llegada_en is not null;
$$;

-- Como en 20261224040000, y además los cancelados de arriba, con «viaje» vacío: cuentan para el mínimo, pero no son viajes hechos.
create or replace function public.uso_conductor(p_usuario uuid, p_desde timestamptz, p_hasta timestamptz)
returns table (cliente uuid, dia date, viaje boolean)
language sql
stable
as $$
  select s.cliente_id, (s.recogida_en at time zone 'America/Havana')::date, case when s.estado <> 'cancelada' then true end
  from public.solicitudes s
  where s.conductor_id = p_usuario and privado.cuenta_como_uso(s)
    and s.recogida_en >= p_desde and s.recogida_en < p_hasta
  union all
  select c.cliente_id, min(c.dia), false
  from public.contactos c
  where c.conductor_id = p_usuario and c.en >= p_desde and c.en < p_hasta
    and not exists (
      select 1 from public.solicitudes s
      where s.conductor_id = p_usuario and s.cliente_id = c.cliente_id and privado.cuenta_como_uso(s)
        and s.recogida_en between c.en - interval '1 day' and c.en + interval '1 day'
        and (s.recogida_en at time zone 'America/Havana')::date = c.dia)
  group by c.cliente_id;
$$;

-- El conductor ve todo lo que se le cuenta: los días suman lo mismo que el total.
select pg_temp.cambiar('public.mi_uso()', 'count(*) filter (where u.viaje) as viajes', 'count(*) filter (where u.viaje is not false) as viajes');

-- ---------------------------------------------------------------------------------------------
-- Quién sigue trabajando después de un rechazo
-- ---------------------------------------------------------------------------------------------

-- Un administrador rechazó un aviso o un pago de esa deuda.
create function privado.deuda_rechazada(p_usuario uuid, p_deuda uuid)
returns boolean
language sql
stable
as $$
  select exists (select 1 from privado.esperas_pago x where x.usuario_id = p_usuario and x.deuda = p_deuda and (x.estado = 'rechazado' or x.sin_horas))
      or exists (select 1 from public.pagos g where g.esperado_id = p_deuda and g.estado = 'rechazado');
$$;

-- Lo que tiene por decidir de esa deuda llega a lo que debe.
create function privado.llega_a_lo_que_debe(p_deuda uuid)
returns boolean
language sql
stable
as $$
  select exists (
    select 1 from public.pagos_esperados e
    where e.id = p_deuda and e.importe <= (
      select sum(g.importe) from public.pagos g
      where g.esperado_id = e.id and g.moneda = e.moneda and g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones)));
$$;

-- Como en 20261229020000. Con un rechazo en esa deuda, un pago de otro importe solo deja trabajar si con él llega a lo que debe. Quien no ha
-- avisado trabaja por su pago, no por la fila que se le unió.
create or replace function privado.trabaja_esperando(p_usuario uuid)
returns boolean
language sql
stable
as $$
  select exists (select 1 from public.pagos g
                 where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones)
                   and ('importe' <> all (g.razones) or not privado.deuda_rechazada(p_usuario, g.esperado_id) or privado.llega_a_lo_que_debe(g.esperado_id)))
      or exists (select 1 from privado.esperas_pago x
                 where x.usuario_id = p_usuario and x.estado in ('esperando', 'encontrado', 'a_mano') and not x.sin_horas
                   and (x.avisado_en is not null or x.pago_id is null)
                   and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en));
$$;

-- Una deuda con un rechazo no se olvida mientras su plazo siga vencido o a punto de vencer. Si se le alarga, sí.
select pg_temp.cambiar('public.preparar_pagos()', 'and not public.le_toca_pagar(e.usuario_id) and not public.pago_en_revision(e.usuario_id)',
  $n$and not public.le_toca_pagar(e.usuario_id) and not public.pago_en_revision(e.usuario_id)
    and not (privado.deuda_rechazada(e.usuario_id, e.id) and exists (
      select 1 from public.licencias l cross join public.ajustes a cross join lateral public.plazo_licencia(l, a) z
      where l.usuario_id = e.usuario_id and z.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()))$n$);

revoke execute on function privado.cuenta_como_uso, privado.deuda_rechazada, privado.llega_a_lo_que_debe from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- El teléfono de un conductor en pausa
-- ---------------------------------------------------------------------------------------------

-- Decidido el 29-12-2026: en pausa, por lo que sea, los clientes de antes no lo ven. Vuelve solo al acabar la pausa.
select pg_temp.cambiar('public.mis_conductores()', 'case when p.telefono_visible then p.telefono end',
  'case when p.telefono_visible and public.licencia_activa(p.id) then p.telefono end');
-- El de un viaje sin acabar se sigue viendo, y el de un domicilio con dinero cobrado que no consta que diera.
select pg_temp.cambiar('public.viaje_contacto(uuid)', $v$otro.telefono_visible and otro.rol = 'conductor' then otro.telefono end$v$,
  $n$otro.telefono_visible and otro.rol = 'conductor'
                and (s.estado = 'asignada' or public.licencia_activa(otro.id) or exists (
                  select 1 from public.domicilios d where d.solicitud_id = s.id and d.cobro is not null and d.devuelto_en is null)) then otro.telefono end$n$);
comment on function public.mis_conductores is
  'Los conductores guardados, el último primero. El teléfono, solo mientras el conductor lo tenga visible y no esté en pausa.';
comment on function public.viaje_contacto is
  'Contacto de la otra parte de un viaje propio terminado o sin cerrar. Lo que el conductor oculta no sale; en pausa, solo el de lo que no ha acabado.';

-- ---------------------------------------------------------------------------------------------
-- La hora de la posición
-- ---------------------------------------------------------------------------------------------

-- Solo la mueve el servidor, en enviar_posicion(), que la app llama al ponerse disponible y mientras lo está. Lo que la app escribe directamente
-- guarda el sitio y la ciudad. Sin quitar el permiso: las apps instaladas mandan esa columna.
create function public.hora_del_servidor() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.ubicacion_en := old.ubicacion_en;
  return new;
end;
$$;
revoke execute on function public.hora_del_servidor from public, anon, authenticated;
create trigger perfiles_hora_del_servidor before update of ubicacion_en on public.perfiles
for each row when (current_user = 'authenticated') execute function public.hora_del_servidor();
update public.perfiles set ubicacion_en = null where ubicacion_en > now();

-- ---------------------------------------------------------------------------------------------
-- Las notas de la licencia
-- ---------------------------------------------------------------------------------------------

-- Ninguna app ni función la usa. Si alguien la rellenó a mano, se para: no se borra nada sin mirarlo.
do $$
begin
  if exists (select 1 from public.licencias l where l.notas is not null) then
    raise exception 'Hay notas en licencias: guárdalas antes de quitar la columna';
  end if;
end $$;
alter table public.licencias drop column notas;

drop function pg_temp.cambiar(regprocedure, text, text);
