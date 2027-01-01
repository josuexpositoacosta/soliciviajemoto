-- Avisa en el teléfono del conductor de lo que se decide con su pago (docs/18-pago-directo.md, L17): «pago», confirmado; «pago_mal», algo no cuadra.
--
-- Cuelga de lo que se apunta al decidir, una fila por decisión, y nunca sale más de un aviso: juntar dos pagos o repetir la orden no apunta otra, y deshacer y volver a
-- confirmar, sí. Por Google pasa el tipo y, si se confirmó, el día hasta el que llega el plan: ni importes, ni tarjetas, ni números.
set local lock_timeout = '5s';

insert into privado.campos_funcion (funcion, orden, clave, tipo, inicial, grupo, titulo, que_cambia) values
  ('avisos', 6, 'avi_pago', 'si_no', 'true', 'Al conductor', 'Su pago: confirmado, o algo no cuadra', 'Desde ese momento.');

-- Como estaba, con los dos tipos del pago.
create or replace function privado.avisar_telefono(p_parte public.parte_viaje, p_usuario uuid, p_evento text, p_cosa uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  ajustes jsonb;
  codigos text[];
  tipo text;
  url text;
  clave text;
  hasta text;
begin
  if not exists (select 1 from public.funciones f where f.clave = 'avisos' and f.encendida) then
    return;
  end if;
  select array_agg(c.codigo) into codigos from privado.codigos_aviso c where c.usuario_id = p_usuario;
  if codigos is null then
    return;
  end if;

  -- El mismo evento vale para varias cosas: lo que acaba de pasar lleva la hora de esta transacción.
  if p_parte = 'conductor' then
    tipo := case
      when p_evento = 'pedido' then 'pedido'
      when p_evento = 'viaje' and exists (
        select 1 from public.solicitudes s where s.id = p_cosa and s.conductor_id = p_usuario and s.estado = 'asignada') then 'viaje'
      when p_evento = 'auxilio' and exists (
        select 1 from public.auxilios a where a.id = p_cosa and a.estado = 'buscando' and a.conductor_id <> p_usuario) then 'ayuda'
      when p_evento in ('pago', 'pago_mal') then p_evento
    end;
  else
    tipo := case
      when p_evento = 'ofertas' and exists (
        select 1 from public.ofertas o where o.solicitud_id = p_cosa and o.estado = 'enviada' and o.creada_en >= now()) then 'precio'
      when p_evento = 'viaje' and exists (
        select 1 from public.solicitudes s where s.id = p_cosa and s.estado = 'asignada' and s.llegada_en = now()) then 'llego'
    end;
  end if;
  ajustes := privado.valores_funcion('avisos');
  if tipo is null or not (ajustes ->> ('avi_' || case when tipo in ('pedido', 'viaje') then 'elegido' when tipo = 'pago_mal' then 'pago'
                                            else tipo end))::boolean then
    return;
  end if;

  select s.decrypted_secret into url from vault.decrypted_secrets s where s.name = 'avisos_url';
  select s.decrypted_secret into clave from vault.decrypted_secrets s where s.name = 'avisos_clave';
  if url is null or clave is null then
    return;
  end if;
  if tipo = 'pago' then
    select to_char(g.hasta_despues at time zone 'America/Havana', 'YYYY-MM-DD') into hasta from public.pagos g where g.id = p_cosa;
  end if;
  perform net.http_post(
    url := url,
    body := jsonb_strip_nulls(jsonb_build_object('tipo', tipo, 'hasta', hasta, 'segundos', (ajustes ->> 'avi_minutos')::integer * 60,
      'codigos', codigos)),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-avisos-clave', clave),
    timeout_milliseconds := 15000);
exception when others then
  raise warning 'No se pudo mandar el aviso con la app cerrada: %', sqlerrm;
end;
$$;

-- Un «no» solo se avisa si le toca hacer algo, como en mi_pago(): callado si queda otro suyo por mirar o si otro pago confirmado lo tiene al día.
-- Si algo falla, se apunta en el registro y la decisión sigue.
create function privado.avisar_pago_decidido() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  quien uuid;
  cosa uuid;
  -- Cuándo llegó lo que se rechaza. Al deshacer, vacío: ese pago sí contaba.
  llego timestamptz;
begin
  if tg_table_name = 'esperas_cambios' then
    select x.usuario_id, x.id, coalesce(x.avisado_en, x.empezado_en) into quien, cosa, llego from privado.esperas_pago x where x.n = new.espera;
  else
    quien := new.de;
    cosa := new.pago_id;
    if new.hecho = 'confirmado' then
      perform privado.avisar_telefono('conductor', quien, 'pago', cosa);
      return null;
    end if;
    if new.hecho = 'rechazado' then
      -- Rechazar lo que ya se deshizo no es otro problema: se le dijo al deshacerlo.
      select g.recibido_en into llego from public.pagos g where g.id = cosa and 'deshecho' <> all (g.razones);
      if not found then
        return null;
      end if;
    end if;
  end if;

  if quien is null or new.hecho = 'rechazado' and public.pago_en_revision(quien) or exists (
    select 1
    from public.pagos g
    join public.licencias l on l.usuario_id = g.usuario_id
    cross join lateral public.situacion_licencia(quien) s
    where g.usuario_id = quien and g.estado = 'confirmado'
      -- Lo que se le guardó al aplazar el cobro también cuenta, como en mi_pago().
      and (g.hasta_despues > now() or l.guardado > '0' and (s.vence is null or s.vence > now() and s.vence > l.hasta))
      -- Cerca de vencer solo calla lo que llegó antes de confirmar el otro: es el mismo mes pagado dos veces.
      and (not public.le_toca_pagar(quien) or g.resuelto_en >= llego)) then
    return null;
  end if;
  perform privado.avisar_telefono('conductor', quien, 'pago_mal', cosa);
  return null;
exception when others then
  raise warning 'No se pudo avisar de lo que se decidió con un pago: %', sqlerrm;
  return null;
end;
$$;
revoke execute on function privado.avisar_pago_decidido from public, anon, authenticated;
create trigger pagos_cambios_avisar after insert on public.pagos_cambios
for each row when (new.hecho in ('confirmado', 'rechazado', 'deshecho')) execute function privado.avisar_pago_decidido();
create trigger esperas_cambios_avisar after insert on privado.esperas_cambios
for each row when (new.hecho = 'rechazado') execute function privado.avisar_pago_decidido();
