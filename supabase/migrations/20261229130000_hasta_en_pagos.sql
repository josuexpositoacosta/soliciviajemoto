-- «hasta» en los pagos sin decidir (S-F26): el día hasta el que quedaría pagado si se confirma ahora. La cuenta es la de
-- confirmar_pago(), que pasa a usar las mismas funciones. Mirar no escribe nada.
set local lock_timeout = '5s';

-- Lo que debería ahora, tal como lo dejaría esperar_pago(), sin escribir. Sin «id»: aún no está apuntado. Todo vacío: sin tarifa.
create function privado.esperado_ahora(p_usuario uuid)
returns public.pagos_esperados
language plpgsql
stable
set search_path = ''
as $$
declare
  e public.pagos_esperados;
  t public.tarifas;
begin
  select * into e from public.pagos_esperados x where x.usuario_id = p_usuario and x.estado = 'abierto';
  if found and not (e.creado_en < now() - interval '30 days'
      and not exists (select 1 from public.pagos g where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar')
        and 'deshecho' <> all (g.razones))) then
    return e;
  end if;
  select * into t from public.tarifa_de(p_usuario);
  if found and (e.id is null or (e.nombre, e.importe, e.moneda, e.dias) is distinct from (t.nombre, t.importe, t.moneda, t.cada_dias)) then
    e.usuario_id := p_usuario;
    e.tarifa_id := t.id;
    e.nombre := t.nombre;
    e.importe := t.importe;
    e.moneda := t.moneda;
    e.dias := t.cada_dias;
    e.creado_en := now();
  end if;
  return e;
end;
$$;

create or replace function public.esperar_pago(p_usuario uuid)
returns public.pagos_esperados
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.pagos_esperados := privado.esperado_ahora(p_usuario);
  e public.pagos_esperados;
begin
  if n.id is not null then
    update public.pagos_esperados x
       set tarifa_id = n.tarifa_id, nombre = n.nombre, importe = n.importe, moneda = n.moneda, dias = n.dias, creado_en = n.creado_en
    where x.id = n.id and x.creado_en is distinct from n.creado_en
    returning x.* into e;
  elsif n.usuario_id is not null then
    insert into public.pagos_esperados (usuario_id, tarifa_id, nombre, importe, moneda, dias)
    values (p_usuario, n.tarifa_id, n.nombre, n.importe, n.moneda, n.dias)
    on conflict (usuario_id) where estado = 'abierto' do nothing
    returning * into e;
  end if;
  if e.id is null then
    select * into e from public.pagos_esperados x where x.usuario_id = p_usuario and x.estado = 'abierto';
  end if;
  return e;
end;
$$;

-- La cuenta de confirmar. e: lo que debe ahora. p_dias: los que diga el administrador. Sin «dias» no se puede confirmar así;
-- «debia»: lo que debía, cuando es porque pagó otra cosa.
create function privado.cuenta_pago(g public.pagos, e public.pagos_esperados, l public.licencias, a public.ajustes, p_dias integer,
  out dias integer, out fin timestamptz, out debia public.pagos_esperados)
language plpgsql
stable
set search_path = ''
as $$
declare
  visto public.pagos_esperados;
begin
  -- Vale lo que se comparó y se enseña, aunque la tarifa haya cambiado después.
  if g.esperado_id = e.id then
    visto := e;
  else
    select * into visto from public.pagos_esperados x where x.id = g.esperado_id;
    if not found then
      visto := e;
    end if;
  end if;
  dias := p_dias;
  if dias is null and visto.importe is not null and (g.importe, g.moneda) is distinct from (visto.importe, visto.moneda) then
    dias := privado.dias_vistos(g.usuario_id, g.importe, g.moneda, g.fecha);
    if dias is null then
      debia := visto;
      return;
    end if;
  end if;
  dias := coalesce(dias, visto.dias);
  if dias not between 1 and 366 then
    dias := null;
  end if;
  if dias is not null then
    select case when z.pausa > now() then z.vence else now() end + make_interval(days => dias) into fin
    from public.plazo_licencia(l, a) z;
  end if;
end;
$$;

-- confirmar_pago() cambia su cuenta (de elegir «visto» a calcular «fin») por la de arriba. Lo demás queda como estaba.
do $mig$
declare
  d text := pg_get_functiondef('public.confirmar_pago(uuid, integer, boolean)'::regprocedure);
  i integer := strpos(d, 'select * into visto');
  j integer := strpos(d, $v$perform set_config('cobro.automatico', case$v$);
begin
  if i = 0 or j <= i or strpos(d, 'los_dias integer;') = 0 then
    raise exception 'confirmar_pago no es la esperada';
  end if;
  execute replace(left(d, i - 1), 'los_dias integer;', 'los_dias integer;
  c record;') || $n$select * into c from privado.cuenta_pago(g, e, l, a, p_dias);
  if (c.debia).importe is not null then
    raise exception 'Pagó % % y debía % %: di cuántos días le das', trim_scale(g.importe), g.moneda, trim_scale((c.debia).importe), (c.debia).moneda
      using errcode = 'invalid_parameter_value', detail = 'faltan_dias';
  end if;
  if c.dias is null then
    raise exception 'Di cuántos días paga: de 1 a 366' using errcode = 'invalid_parameter_value', detail = 'faltan_dias';
  end if;
  los_dias := c.dias;
  fin := c.fin;

  $n$ || substr(d, j);
end $mig$;

-- Vacío si no se sabe: ya decidido, sin conductor, gratis para todos o hay que decir los días.
create function privado.hasta_si_confirma(g public.pagos)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select c.fin
  from public.licencias l
  cross join public.ajustes a
  cross join lateral privado.esperado_ahora(l.usuario_id) e
  cross join lateral privado.cuenta_pago(g, e, l, a, null) c
  where g.estado in ('por_confirmar', 'por_revisar') and l.usuario_id = g.usuario_id
    and l.conductor_desde is not null and a.cobro_desde is not null;
$$;

revoke execute on function privado.esperado_ahora, privado.cuenta_pago, privado.hasta_si_confirma from public, anon, authenticated;

do $mig$
declare
  d text := pg_get_functiondef('public.pago_para_control(public.pagos)'::regprocedure);
  viejo text := $v$'hasta', case when g.estado = 'confirmado' then date_trunc('second', g.hasta_despues) end,$v$;
begin
  if strpos(d, viejo) = 0 then
    raise exception 'pago_para_control no es la esperada';
  end if;
  execute replace(d, viejo, $n$'hasta', date_trunc('second', case when g.estado = 'confirmado' then g.hasta_despues
      else privado.hasta_si_confirma(g) end),$n$);
end $mig$;
