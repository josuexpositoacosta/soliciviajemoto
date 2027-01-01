-- Casos raros del pago (L24, docs/18-pago-directo.md): lo que no se puede saber solo lo mira una persona, y una fila con un dato raro no para a las demás.

set local lock_timeout = '5s';

-- Lo de antes y lo de ahora, de dos en dos, de una vez: a medias puede no ser código válido.
create or replace function pg_temp.cambiar(f regprocedure, variadic pares text[]) returns void language plpgsql as $$
declare cuerpo text := pg_get_functiondef(f);
begin
  for i in 1 .. cardinality(pares) by 2 loop
    if length(cuerpo) - length(replace(cuerpo, pares[i], '')) <> length(pares[i]) then raise exception '% no es la esperada: %', f, pares[i]; end if;
    cuerpo := replace(cuerpo, pares[i], pares[i + 1]);
  end loop;
  execute cuerpo;
end;
$$;

insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('pago', 18, 'avisos_falsos', 'numero', 0, 10, '2', 'Si el pago no cuadra', 'avisos', 'aviso',
   'Avisos rechazados antes de esperar en pausa', 'Desde ese momento, también a los que esperan. Cuentan los de 12 meses que rechazaste y cuyo dinero no llegó. Con 0, nunca.'),
  ('pago', 19, 'peticiones_minuto', 'numero', 30, 1000, '120', 'Cuando alguien dice que pagó', 'veces', 'vez',
   'Cuánto puede preguntar un teléfono por minuto', 'Desde ese momento. Si se pasa, su app lo intenta más tarde.');

-- 1 y 10. Razones que no salen de comparar: quedan hasta que decide una persona.
create function privado.razones_fijas(p_razones text[])
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array(select r from unnest(p_razones) r where r in ('reclamado', 'numero_repetido'));
$$;
revoke execute on function privado.razones_fijas(text[]) from public, anon, authenticated;
select pg_temp.cambiar('public.contrastar_pago(uuid)', '  if g.cuenta is null or not privado.tarjeta_vale(',
  E'  r := r || privado.razones_fijas(g.razones);\n  if g.cuenta is null or not privado.tarjeta_vale(');
select pg_temp.cambiar('public.contrastar_sin_parar(uuid)', $v$razones = '{fallo}'$v$, $n$razones = privado.razones_fijas(x.razones) || '{fallo}'$n$);

alter table public.pagos_cambios drop constraint pagos_cambios_hecho_check,
  add constraint pagos_cambios_hecho_check check (hecho in ('unido', 'confirmado', 'rechazado', 'deshecho', 'aceptado', 'juntado', 'reclamado'));

-- 17. De quién habla un aviso de control: se va con su cuenta.
alter table privado.novedades add column de uuid references public.perfiles (id) on delete cascade;
comment on column privado.novedades.de is 'La persona a la que nombra, si es otra. Al borrar su cuenta se borra el aviso.';
create index novedades_de on privado.novedades (de) where de is not null;
select pg_temp.cambiar('public.borrar_mi_cuenta()',
  $v$delete from privado.novedades n where n.tipo = 'pago_en_espera' and strpos(n.texto, 'pago de ' || left(mio.nombre, 35)) > 0;$v$,
  $n$-- Los de control que no dicen de quién hablan; los demás se van solos.
  delete from privado.novedades n where n.tipo = 'pago_en_espera' and n.de is null
    and (strpos(n.texto, 'pago de ' || left(mio.nombre, 35)) > 0 or starts_with(n.texto, left(mio.nombre, 35) || ' pagó a una tarjeta'));$n$);

-- 1. Rechazado sin saber de quién era, y ahora alguien da su número.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)',
  $v$    if g.estado in ('confirmado', 'rechazado') and g.usuario_id is distinct from yo then$v$,
  $n$    if g.estado = 'rechazado' and g.usuario_id is null and g.motivo is not null and 'deshecho' <> all (g.razones)
       and not exists (select 1 from public.avisos_pago v where v.usuario_id = yo and v.numero = num and v.en < g.resuelto_en) then
      update public.pagos y set estado = 'por_revisar', razones = '{reclamado}', resuelto_en = null, motivo = null, a_mano = false
      where y.id = g.id returning * into g;
      perform public.apuntar_pago(g.id, 'reclamado', null, true);
      insert into privado.novedades (usuario_id, app, tipo, de, texto)
      select u.id, 'control', 'pago_en_espera', yo, format('%s dio el número de un pago de %s %s que se había rechazado sin saber de quién era. Míralo en los pagos por revisar.',
        (select left(p.nombre, 35) from public.perfiles p where p.id = yo), trim_scale(g.importe), g.moneda)
      from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
    end if;
    if g.estado in ('confirmado', 'rechazado') and g.usuario_id is distinct from yo then$n$);

-- 4. Se sabe de quién es solo por el teléfono, esa persona no está pagando y otra espera ese importe.
create function privado.espera_otro(g public.pagos, p_quien uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select not exists (select 1 from public.avisos_pago v where v.usuario_id = p_quien and v.numero = g.numero)
    and not exists (select 1 from privado.esperas_pago x where x.usuario_id = p_quien and (x.pago_id = g.id or x.pago_id is null
      and (x.estado in ('esperando', 'a_mano') or x.estado = 'empezado' and x.visto_en >= (g.fecha - 7)::timestamp at time zone 'America/Havana')))
    and exists (select 1 from jsonb_array_elements(privado.puede_ser_de(g) -> 'filas') f where f ->> 'id' <> p_quien::text);
$$;
revoke execute on function privado.espera_otro(public.pagos, uuid) from public, anon, authenticated;
select pg_temp.cambiar('public.contrastar_pago(uuid)', E'      quien := del_telefono[1];\n',
  $n$      quien := del_telefono[1];
      if privado.espera_otro(g, quien) then
        r := r || 'varios_conductores'::text;
      end if;
$n$);
-- Al llegar lo que pagó el otro, ya no hay duda.
select pg_temp.cambiar('public.control_recibir_sms(jsonb)', E'    perform public.contrastar_sin_parar(nuevo);\n  end loop;\n',
  E'    perform public.contrastar_sin_parar(nuevo);\n  end loop;\n'
  || $n$  perform public.contrastar_sin_parar(y.id) from public.pagos y
  where y.estado = 'por_revisar' and not y.a_mano and 'varios_conductores' = any (y.razones)
    and exists (select 1 from public.pagos z where z.id = any (nuevos) and z.importe = y.importe and z.moneda = y.moneda);
$n$);
-- Y si su dueño avisa después, también se aclara.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', E'    perform privado.casar_espera(g);\n  end if;\n  select * into x',
  $n$    perform privado.casar_espera(g);
    if g.estado = 'por_revisar' and not g.a_mano and 'varios_conductores' = any (g.razones) then
      perform public.contrastar_sin_parar(g.id);
    end if;
  end if;
  select * into x$n$);
-- Si es el otro quien avisa después, lo mismo que si hubiera avisado antes. Lo que espera el visto bueno vuelve a compararse.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)',
  E'  select * into x from privado.esperas_pago y where y.n = x.n;\n  return privado.respuesta_aviso(x, p_id);\nend;',
  $n$  select * into x from privado.esperas_pago y where y.n = x.n;
  if x.pago_id is null and x.estado in ('esperando', 'a_mano') and (x.numero is null or x.origen = 'lista') then
    perform public.contrastar_sin_parar(y.id) from public.pagos y
    where y.estado = 'por_confirmar' and not y.a_mano and y.usuario_id <> yo and y.importe = coalesce(x.importe_dicho, x.importe)
      and y.moneda = coalesce(x.moneda_dicha, x.moneda) and privado.espera_otro(y, y.usuario_id);
  end if;
  return privado.respuesta_aviso(x, p_id);
end;$n$);

-- 8. El precio que vio vale hasta que lo paga.
select pg_temp.cambiar('privado.dias_vistos(uuid, numeric, text, date)', E'  order by x.n desc limit 1;',
  E'    and x.estado <> ''confirmado'' and privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en) is not true\n  order by x.n desc limit 1;');

-- 10. Un mensaje con un número que ya está, pero de otro importe u otro día, es otro pago: se guarda aparte y lo mira una persona.
alter table public.pagos add column numero_repetido text check (numero_repetido ~ '^[A-Z0-9]{8,20}$');
comment on column public.pagos.numero_repetido is 'El número de su mensaje, si ya lo llevaba otro pago con otro importe o fecha. Entonces «numero» va vacío.';
create index pagos_numero_repetido on public.pagos (numero_repetido) where numero_repetido is not null;
do $$
declare cual name;
begin
  select c.conname into strict cual from pg_constraint c
  where c.conrelid = 'public.pagos'::regclass and c.contype = 'c' and pg_get_constraintdef(c.oid) ~ 'medio' and pg_get_constraintdef(c.oid) ~ 'numero IS NOT NULL';
  execute format('alter table public.pagos drop constraint %I', cual);
end $$;
alter table public.pagos add constraint pagos_con_numero check (medio <> 'transferencia' or num_nonnulls(numero, numero_repetido) > 0);

create function privado.pago_del_mensaje(p_numero text, p_importe numeric, p_moneda text, p_fecha date)
returns uuid
language sql
stable
set search_path = ''
as $$
  select g.id from public.pagos g
  where (g.numero = p_numero or g.numero_repetido = p_numero)
    and (coalesce((g.sms ->> 'importe')::numeric, g.importe), coalesce(g.sms ->> 'moneda', g.moneda), coalesce((g.sms ->> 'fecha')::date, g.fecha))
      = (p_importe, p_moneda, p_fecha)
  order by g.numero is null, g.id limit 1;
$$;
revoke execute on function privado.pago_del_mensaje(text, numeric, text, date) from public, anon, authenticated;
select pg_temp.cambiar('public.control_recibir_sms(jsonb)', $v$'cuenta', s.cuenta, 'telefono', s.telefono)));
$v$, $n$'cuenta', s.cuenta, 'telefono', s.telefono)));
      if privado.pago_del_mensaje(s.numero, s.importe, s.moneda, s.fecha) is null then
        insert into public.pagos (id, medio, estado, razones, importe, moneda, numero_repetido, telefono, cuenta, fecha)
        values (s.id, 'transferencia', 'por_revisar', '{numero_repetido}', s.importe, s.moneda, s.numero, s.telefono, s.cuenta, s.fecha)
        on conflict do nothing returning id into nuevo;
        if found then
          nuevos := nuevos || nuevo;
        end if;
      end if;
$n$);
select pg_temp.cambiar('public.control_recibir_sms(jsonb)',
  $v$left join public.pagos g on g.numero = public.numero_transaccion(x.v ->> 'numero') and public.sms_vale(x.v)$v$,
  $n$left join public.pagos g on g.id = case when public.sms_vale(x.v) then privado.pago_del_mensaje(
      public.numero_transaccion(x.v ->> 'numero'), (x.v ->> 'importe')::numeric, coalesce(x.v ->> 'moneda', 'CUP'), (x.v ->> 'fecha')::date) end$n$);
select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$'moneda', g.moneda, 'numero', g.numero, 'telefono'$v$,
  $n$'moneda', g.moneda, 'numero', coalesce(g.numero, g.numero_repetido), 'telefono'$n$);
select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$where v.numero = g.numero and$v$, $n$where v.numero = coalesce(g.numero, g.numero_repetido) and$n$);
select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$'sin_conductor' = any (g.razones) then privado.puede_ser_de(g) end$v$,
  $n$'sin_conductor' = any (g.razones) then privado.puede_ser_de(g)
      when g.estado = 'por_revisar' and not g.a_mano and 'varios_conductores' = any (g.razones) and privado.espera_otro(g, g.usuario_id) then privado.puede_ser_de(g) end$n$);
select pg_temp.cambiar('public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)', 'set numero = g.numero, numero_antes = x.numero, ',
  'set numero = coalesce(g.numero, x.numero), numero_antes = case when g.numero is null then x.numero_antes else x.numero end, numero_repetido = g.numero_repetido, ');
select pg_temp.cambiar('public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)', $v$'juntado', g.numero ||$v$,
  $n$'juntado', coalesce(g.numero, g.numero_repetido) ||$n$);

-- 12. Cuántas veces por minuto pide cada uno lo que espera al turno de cobro.
create table privado.peticiones_cobro (
  usuario_id uuid primary key references auth.users (id) on delete cascade,
  minuto     timestamptz not null,
  cuantas    integer not null
);
comment on table privado.peticiones_cobro is 'Lo que pidió cada uno en su último minuto. El tope es «peticiones_minuto».';
alter table privado.peticiones_cobro enable row level security;
revoke all on privado.peticiones_cobro from public, anon, authenticated;
create function privado.contar_peticion(p_usuario uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare van integer;
begin
  insert into privado.peticiones_cobro as c (usuario_id, minuto, cuantas) values (p_usuario, date_trunc('minute', clock_timestamp()), 1)
  on conflict (usuario_id) do update
    set cuantas = case when c.minuto = excluded.minuto then c.cuantas + 1 else 1 end, minuto = excluded.minuto
  returning c.cuantas into van;
  if van > privado.ajuste_pago('peticiones_minuto') then
    raise exception 'Espera un minuto y vuelve a intentarlo' using errcode = 'PT429', detail = 'muchas_peticiones';
  end if;
end;
$$;
revoke execute on function privado.contar_peticion(uuid) from public, anon, authenticated;
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', E'  perform public.turno_de_cobro();\n',
  E'  perform privado.contar_peticion(yo);\n  perform public.turno_de_cobro();\n');
select pg_temp.cambiar(f, E'    perform public.turno_de_cobro();\n', E'    perform privado.contar_peticion(yo);\n    perform public.turno_de_cobro();\n')
from (select p.oid::regprocedure as f from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'mi_pago') z;
-- Antes del turno, como al pagar: así las dos cosas a la vez se esperan en el mismo orden.
select pg_temp.cambiar('public.borrar_mi_cuenta()', E'  perform public.turno_de_cobro();\n', E'  perform privado.contar_peticion(yo);\n  perform public.turno_de_cobro();\n');

-- 7. Tras varios avisos rechazados cuyo dinero no llegó, el siguiente espera en pausa. Como con otra tarjeta: lo levanta el dinero o «seguir».
-- De cuántos pagos distintos dijo en los 12 meses antes de p_desde que los hizo, se los rechazó una persona y no aparecieron.
create function privado.avisos_falsos(p_usuario uuid, p_deuda uuid, p_desde timestamptz)
returns integer
language sql
stable
set search_path = ''
as $$
  select count(distinct coalesce(y.deuda, y.id))::integer from privado.esperas_pago y
  where y.usuario_id = p_usuario and y.estado = 'rechazado' and y.pago_id is null and y.deuda is distinct from p_deuda
    and exists (select 1 from privado.esperas_cambios c where c.espera = y.n and c.hecho = 'rechazado' and c.en <= p_desde and c.en > p_desde - interval '12 months'
      -- Si ya la había pagado, también en efectivo, rechazar el aviso que sobraba no dice que mintiera.
      and not exists (select 1 from public.pagos g where g.esperado_id = y.deuda and g.estado = 'confirmado' and not g.parte and g.resuelto_en < c.en))
    -- Lo que llegó de ese pago, aunque nadie lo uniera al aviso. La transferencia que hizo después de avisar es otro dinero. De lo apuntado
    -- a mano no se sabe cuándo lo dio: ante la duda, no cuenta contra él.
    and not exists (select 1 from public.pagos g where g.usuario_id = p_usuario and g.esperado_id = y.deuda and g.estado <> 'rechazado'
      and (g.medio <> 'transferencia' or g.fecha <= (y.avisado_en at time zone 'America/Havana')::date + 1));
$$;
revoke execute on function privado.avisos_falsos(uuid, uuid, timestamptz) from public, anon, authenticated;

create function privado.parado_por_avisos(x privado.esperas_pago)
returns boolean
language sql
stable
set search_path = ''
as $$
  -- Casi nadie tiene uno rechazado: eso se mira antes que lo demás.
  select case when x.estado not in ('esperando', 'a_mano') or x.deja_seguir or x.sin_horas then false
    when not exists (select 1 from privado.esperas_pago y where y.usuario_id = x.usuario_id and y.estado = 'rechazado' and y.pago_id is null) then false
    when privado.ajuste_pago('avisos_falsos') > 0 then privado.avisos_falsos(x.usuario_id, x.deuda, x.avisado_en) >= privado.ajuste_pago('avisos_falsos')
      and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en)
      -- Lo que llegó no alcanza.
      and (x.pago_id is null or exists (select 1 from public.pagos g where g.id = x.pago_id and 'importe' = any (g.razones) and not privado.llega_a_lo_que_debe(g.esperado_id)))
      and not exists (select 1 from privado.esperas_pago y where y.usuario_id = x.usuario_id and y.deuda = x.deuda and y.n <> x.n and y.deja_seguir)
    else false end;
$$;
revoke execute on function privado.parado_por_avisos(privado.esperas_pago) from public, anon, authenticated;
-- Quien ya esperaba al llegar esta regla no se para.
update privado.esperas_pago x set deja_seguir = true where x.estado in ('esperando', 'a_mano') and privado.parado_por_avisos(x) and not privado.parado_por_tarjeta(x);

create function privado.parado(x privado.esperas_pago)
returns boolean
language sql
stable
set search_path = ''
as $$
  select privado.parado_por_tarjeta(x) or privado.parado_por_avisos(x);
$$;
revoke execute on function privado.parado(privado.esperas_pago) from public, anon, authenticated;

create or replace function privado.en_pausa_por_tarjeta(p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from privado.esperas_pago x where x.usuario_id = p_usuario and x.estado in ('esperando', 'a_mano') and privado.parado(x));
$$;
comment on function privado.en_pausa_por_tarjeta(uuid) is 'Un aviso suyo no le deja trabajar: pagó a otra tarjeta, o ya tuvo varios rechazados cuyo dinero no llegó.';
select pg_temp.cambiar('privado.pausa_por_tarjeta(privado.esperas_pago)', 'privado.parado_por_tarjeta(x)', 'privado.parado(x)');
comment on function privado.pausa_por_tarjeta(privado.esperas_pago) is 'ya: en pausa por este aviso. al_vencer: lo estará cuando se le acabe lo que tiene. Vacío: no le para.';
create function privado.pausa_por(x privado.esperas_pago)
returns text
language sql
stable
set search_path = ''
as $$
  select case when privado.pausa_por_tarjeta(x) is null then null when privado.parado_por_tarjeta(x) then 'tarjeta' else 'avisos' end;
$$;
revoke execute on function privado.pausa_por(privado.esperas_pago) from public, anon, authenticated;
select pg_temp.cambiar('privado.motivo_de_pausa(uuid, text)', $v$    when 'pago_en_revision' then ($v$, $n$    when 'pago_en_revision' then coalesce(($n$,
  'privado.parado_por_tarjeta(x) order by x.n desc limit 1)',
  $n$privado.parado_por_tarjeta(x) order by x.n desc limit 1),
      case when privado.en_pausa_por_tarjeta(p_usuario) then
        'Estamos buscando tu pago. En cuanto nos llegue, vuelves a trabajar. Si puedes, pon su número para encontrarlo antes; y si tienes dudas, escríbenos' end)$n$);
select pg_temp.cambiar('privado.espera_de_licencia(uuid)', $v$'pausa', privado.pausa_por_tarjeta(x),$v$, $n$'pausa', privado.pausa_por_tarjeta(x), 'pausa_por', privado.pausa_por(x),$n$);
select pg_temp.cambiar('privado.respuesta_aviso(privado.esperas_pago, uuid)', $v$'pausa', privado.pausa_por_tarjeta(x),$v$, $n$'pausa', privado.pausa_por_tarjeta(x), 'pausa_por', privado.pausa_por(x),$n$);
select pg_temp.cambiar('privado.aviso_para_conductor(privado.esperas_pago)', $v$'pausa', privado.pausa_por_tarjeta(x),$v$, $n$'pausa', privado.pausa_por_tarjeta(x), 'pausa_por', privado.pausa_por(x),$n$);
select pg_temp.cambiar('privado.espera_para_control(privado.esperas_pago)', $v$(select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono) from$v$,
  $n$(select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono, 'avisos_falsos',
      case when x.estado in ('esperando', 'a_mano') then nullif(privado.avisos_falsos(x.usuario_id, x.deuda, x.avisado_en), 0) end) from$n$);
select pg_temp.cambiar('privado.espera_para_control(privado.esperas_pago)', 'case when privado.parado_por_tarjeta(x) then true', 'case when privado.parado(x) then true');
select pg_temp.cambiar('public.control_lista_espera(integer, text, uuid)', 'privado.parado_por_tarjeta(x)', 'privado.parado(x)');
select pg_temp.cambiar('public.resumen_pagos()', 'or privado.parado_por_tarjeta(x) as vencida, privado.parado_por_tarjeta(x) as parado
    from privado.esperas_pago x', 'or z.parado or z.por_avisos as vencida, z.parado, z.por_avisos
    from privado.esperas_pago x cross join lateral (select privado.parado_por_tarjeta(x) as parado, privado.parado_por_avisos(x) as por_avisos offset 0) z',
  $v$          'espera_sin_leer',$v$,
  $n$          'espera_avisos_falsos', nullif(count(*) filter (where e.por_avisos and not e.parado), 0),
          'espera_sin_leer',$n$);

-- «Seguir» vale también para estos, y aunque haya llegado una parte.
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', $v$p_decision = 'seguir' and x.estado = 'a_mano' and x.deja_seguir$v$,
  $n$p_decision = 'seguir' and x.estado in ('esperando', 'a_mano') and x.deja_seguir$n$);
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', '  if x.pago_id is not null then',
  $n$  if x.pago_id is not null and not (p_decision = 'seguir' and privado.parado(x)) then$n$);
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', 'not privado.parado_por_tarjeta(x) then', 'not privado.parado(x) then');
comment on column privado.esperas_pago.deja_seguir is 'Estaba en pausa por este aviso y un administrador dijo que siga trabajando mientras se aclara.';

-- Dar después su número no quita el «seguir»; que además fuera a otra tarjeta, sí.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)',
  'deja_seguir = y.deja_seguir and not corrige,', 'deja_seguir = y.deja_seguir and not (corrige and (otra_tarjeta is not null or y.tarjeta_dicha is not null)),');
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', $v$    insert into privado.novedades (usuario_id, app, tipo, texto)
    select u.id, 'control', 'pago_en_espera', format('%s pagó a una tarjeta$v$, $n$    insert into privado.novedades (usuario_id, app, tipo, de, texto)
    select u.id, 'control', 'pago_en_espera', yo, format('%s pagó a una tarjeta$n$);
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)',
  E'    from auth.users u where u.raw_app_meta_data ->> ''rol'' = ''admin'';\n  end if;\n\n  if g.id is not null then\n    perform public.contrastar_sin_parar(g.id);',
  $n$    from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
  elsif x.estado in ('empezado', 'rechazado') and g.id is null and exists (select 1 from privado.esperas_pago y where y.n = x.n and privado.parado_por_avisos(y)) then
    insert into privado.novedades (usuario_id, app, tipo, de, texto)
    select u.id, 'control', 'pago_en_espera', yo, format('%s dice que pagó, y ya tiene varios avisos rechazados. Si no le quedan días, está en pausa hasta que llegue el dinero o digas que siga.',
      (select left(p.nombre, 35) from public.perfiles p where p.id = yo))
    from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
  end if;

  if g.id is not null then
    perform public.contrastar_sin_parar(g.id);$n$);

-- Las tareas programadas: si con uno no se puede, se apunta, lo ven los administradores y se sigue con los demás.
create table privado.fallos_tareas (
  tarea text not null,
  de    uuid references public.perfiles (id) on delete cascade,
  error text not null,
  en    timestamptz not null default now(),
  unique nulls not distinct (tarea, de)
);
comment on table privado.fallos_tareas is 'Lo que una tarea del cobro no pudo hacer, y con quién. Mientras siga igual se avisa una vez al día.';
alter table privado.fallos_tareas enable row level security;
revoke all on privado.fallos_tareas from public, anon, authenticated;
create function privado.apuntar_fallo(p_tarea text, p_de uuid, p_error text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  raise warning 'No se pudo % (%): %', p_tarea, p_de, p_error;
  insert into privado.fallos_tareas as f (tarea, de, error) values (p_tarea, p_de, p_error)
  on conflict (tarea, de) do update set error = excluded.error, en = now() where f.en < now() - interval '1 day';
  if found then
    insert into privado.novedades (usuario_id, app, tipo, de, texto)
    select u.id, 'control', 'tarea_cobro', p_de, format('No se pudo %s%s. Con lo demás siguió bien, y se vuelve a intentar solo. Si mañana sale otra vez, hay que mirarlo.',
      p_tarea, (select ' de ' || left(p.nombre, 35) from public.perfiles p where p.id = p_de))
    from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
  end if;
end;
$$;
revoke execute on function privado.apuntar_fallo(text, uuid, text) from public, anon, authenticated;

create or replace function public.preparar_pagos()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  f record;
begin
  perform public.turno_de_cobro();
  for f in
    select e.id, e.usuario_id from public.pagos_esperados e
    where e.estado = 'abierto' and coalesce(e.avisado_en, e.creado_en) < now() - interval '7 days'
  loop
    begin
      delete from public.pagos_esperados e
      where e.id = f.id and privado.partes_pagadas(e.id) = 0
        and not public.le_toca_pagar(e.usuario_id) and not public.pago_en_revision(e.usuario_id)
        and not (privado.deuda_rechazada(e.usuario_id, e.id) and exists (
          select 1 from public.licencias l cross join public.ajustes a cross join lateral public.plazo_licencia(l, a) z
          where l.usuario_id = e.usuario_id and z.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()));
    exception when others then
      perform privado.apuntar_fallo('repasar la deuda', f.usuario_id, sqlerrm);
    end;
  end loop;
  for f in
    select l.usuario_id
    from public.licencias l
    cross join public.ajustes a
    cross join lateral public.plazo_licencia(l, a) z
    where a.cobro_desde <= now() and l.conductor_desde is not null and l.estado <> 'desactivada'
      and z.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()
      and not exists (select 1 from public.pagos_esperados e where e.usuario_id = l.usuario_id and e.estado = 'abierto')
  loop
    begin
      if public.le_toca_pagar(f.usuario_id) then
        perform public.esperar_pago(f.usuario_id);
      end if;
    exception when others then
      perform privado.apuntar_fallo('preparar el pago', f.usuario_id, sqlerrm);
    end;
  end loop;
end;
$$;

select pg_temp.cambiar('public.prorrogar_sin_minimo()', E'  loop\n    fin := r.vence;', E'  loop\n    begin\n    fin := r.vence;',
  E'      where l.id = r.id;\n    end if;\n',
  E'      where l.id = r.id;\n    end if;\n    exception when others then\n      perform privado.apuntar_fallo(''alargar el plazo'', r.usuario_id, sqlerrm);\n    end;\n');

select pg_temp.cambiar('privado.repartir_premios(integer)', E'    gana := privado.ganar_premio(quien);', E'    begin\n    gana := privado.ganar_premio(quien);',
  E'privado.dias_ganados(gana));\n    end if;\n',
  E'privado.dias_ganados(gana));\n    end if;\n    exception when others then\n      perform privado.apuntar_fallo(''apuntar el premio'', quien, sqlerrm);\n    end;\n',
  E'    insert into privado.plazos (', E'    begin\n    insert into privado.plazos (',
  E'    hechos := hechos + 1;\n',
  E'    hechos := hechos + 1;\n    exception when others then\n      perform privado.apuntar_fallo(''sumar el premio'', f.usuario_id, sqlerrm);\n    end;\n');

select pg_temp.cambiar('public.olvidar_pagos()', E'    perform privado.olvidar_lo_viejo(k, 2000);\n',
  E'    begin\n      perform privado.olvidar_lo_viejo(k, 2000);\n    exception when others then\n      perform privado.apuntar_fallo(''limpiar lo viejo: '' || k, null, sqlerrm);\n    end;\n');

select pg_temp.cambiar('privado.avisar_esperas()', E'  s record;\n', E'  s record;\n  cumplidas bigint[] := ''{}'';\n',
  $v$    ),
    cumplidas as (
      update privado.esperas_pago y set estado = 'a_mano', vencida_en = now(), sin_leer = not m.leido
      from miradas m where y.n = m.n and (m.leido or m.sin_nadie)
      returning y.*, privado.en_pausa_por_tarjeta(y.usuario_id) as parado
    )
    select c.sin_leer, count(*) as cuantos,$v$, $n$    )
    select m.n, m.leido from miradas m where m.leido or m.sin_nadie order by m.n
  loop
    begin
      update privado.esperas_pago y set estado = 'a_mano', vencida_en = now(), sin_leer = not s.leido where y.n = s.n;
      cumplidas := cumplidas || s.n;
    exception when others then
      perform privado.apuntar_fallo('revisar el aviso de pago', (select y.usuario_id from privado.esperas_pago y where y.n = s.n), sqlerrm);
    end;
  end loop;
  for s in
    select c.sin_leer, count(*) as cuantos, case when count(*) = 1 then min(p.id::text)::uuid end as de,$n$,
  'from cumplidas c join public.perfiles p on p.id = c.usuario_id where not c.parado group by',
  E'from privado.esperas_pago c join public.perfiles p on p.id = c.usuario_id\n    where c.n = any (cumplidas) and not privado.en_pausa_por_tarjeta(c.usuario_id) group by',
  $v$    insert into privado.novedades (usuario_id, app, tipo, texto)
    select u.id, 'control', 'pago_en_espera', left($v$, $n$    insert into privado.novedades (usuario_id, app, tipo, de, texto)
    select u.id, 'control', 'pago_en_espera', s.de, left($n$);

drop function pg_temp.cambiar(regprocedure, text[]);
