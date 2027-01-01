-- Las tres reglas que decidió Josué el 1-1-2027 (docs/18-pago-directo.md, L19): pagó a otra tarjeta, en dos partes o de más. Cada una con su ajuste.
--
-- Nada de lo que declara el teléfono confirma un pago ni da días: eso sigue siendo de quien cobra o de un administrador. Las apps ya instaladas
-- llaman igual; lo nuevo son claves de más, salvo el importe del plan: con una parte ya pagada es lo que falta, que es lo que tienen que copiar.
set local lock_timeout = '5s';

create or replace function pg_temp.cambiar(f regprocedure, viejo text, nuevo text) returns void language plpgsql as $$
declare
  cuerpo text := pg_get_functiondef(f);
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception '% no es la esperada: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, nuevo);
end;
$$;

update public.funciones f set grupos = array['Cuando alguien dice que pagó', 'Si el pago no cuadra'] || array_remove(f.grupos, 'Cuando alguien dice que pagó')
where f.clave = 'pago';
insert into privado.campos_funcion (funcion, orden, clave, tipo, inicial, grupo, opciones, titulo, que_cambia) values
  ('pago', 15, 'otra_tarjeta', 'elegir', '"pausa"', 'Si el pago no cuadra',
   '[{"valor": "pausa", "nombre": "En pausa hasta que lo mires"}, {"valor": "sigue", "nombre": "Sigue trabajando"}]',
   'Si pagó a una tarjeta que no es nuestra', 'Desde ese momento, también a los que esperan. A quien le quedan días no se le quitan.'),
  ('pago', 16, 'dos_partes', 'elegir', '"al_completar"', 'Si el pago no cuadra',
   '[{"valor": "al_completar", "nombre": "Los días, al completar el importe"}, {"valor": "decide_admin", "nombre": "Dices tú cuántos días"}]',
   'Si paga en dos partes', 'A los pagos que se confirmen desde ese momento. Lo que ya se le contó como parte sigue contando.'),
  ('pago', 17, 'lo_que_sobra', 'elegir', '"proponer"', 'Si el pago no cuadra',
   '[{"valor": "proponer", "nombre": "Proponerte días de más"}, {"valor": "nada", "nombre": "No proponer nada"}]',
   'Si paga de más', 'Desde ese momento. Los días los confirmas tú siempre.');

alter table public.pagos add column parte boolean not null default false, add constraint pagos_parte check (not parte or estado = 'confirmado' and dias is null);
comment on column public.pagos.parte is 'Llegó, pero no completa lo que debía: cuenta para esa cuota y no da días. Los da el que la completa.';
alter table privado.esperas_pago add column deja_seguir boolean not null default false;
comment on column privado.esperas_pago.deja_seguir is 'Pagó a otra tarjeta y un administrador dijo que siga trabajando mientras se aclara.';
alter table privado.esperas_cambios drop constraint esperas_cambios_hecho_check,
  add constraint esperas_cambios_hecho_check check (hecho in ('rechazado', 'reabierto', 'sigue'));

-- ---------------------------------------------------------------------------------------------
-- 1. A otra tarjeta
-- ---------------------------------------------------------------------------------------------

-- Por este aviso no trabaja. Se pregunta cada vez, con las tarjetas de ahora: ante la duda, no para a nadie.
create function privado.parado_por_tarjeta(x privado.esperas_pago)
returns boolean
language sql
stable
set search_path = ''
as $$
  select case when x.estado = 'a_mano' and x.pago_id is null and x.tarjeta_dicha is not null and not x.deja_seguir
      and privado.valores_funcion('pago') ->> 'otra_tarjeta' = 'pausa'
    then privado.otra_tarjeta(x, x.tarjeta_dicha, (coalesce(x.pagado_en, x.avisado_en) at time zone 'America/Havana')::date) is not null
      and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en)
    else false end;
$$;

-- Tiene uno así: otro aviso suyo, que es solo lo que él dice, no lo saca de la pausa.
create function privado.en_pausa_por_tarjeta(p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from privado.esperas_pago x where x.usuario_id = p_usuario and x.estado = 'a_mano' and privado.parado_por_tarjeta(x));
$$;

select pg_temp.cambiar('privado.trabaja_esperando(uuid)', 'and not x.sin_horas', 'and not x.sin_horas and not privado.en_pausa_por_tarjeta(p_usuario)');
-- Un pago que sí llegó lo saca, si con él llega a lo que debe.
select pg_temp.cambiar('privado.trabaja_esperando(uuid)', 'not privado.deuda_rechazada(p_usuario, g.esperado_id)',
  'not (privado.deuda_rechazada(p_usuario, g.esperado_id) or privado.en_pausa_por_tarjeta(p_usuario))');

-- «ya», está en pausa; «al_vencer», le quedan días o trabaja por otro pago. Vacío: no es el caso.
create function privado.pausa_por_tarjeta(x privado.esperas_pago)
returns text
language sql
stable
set search_path = ''
as $$
  select case when privado.parado_por_tarjeta(x) then (
    select case when s.causa = 'pago_en_revision' then 'ya' else 'al_vencer' end from public.situacion_licencia(x.usuario_id) s where s.vence is not null) end;
$$;

-- Que siga trabajando: «seguir». Reabrir uno rechazado también es decir que siga, aunque se cumplan las horas.
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', $v$not in ('rechazar', 'reabrir')$v$, $n$not in ('rechazar', 'reabrir', 'seguir')$n$);
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', $v$limit 1) = 'reabierto') then$v$,
  $n$limit 1) = 'reabierto'
     or p_decision = 'seguir' and x.estado = 'a_mano' and x.deja_seguir) then$n$);
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', $v$if (p_decision = 'reabrir') <> (x.estado = 'rechazado') then$v$,
  $n$if (p_decision = 'reabrir') <> (x.estado = 'rechazado') or p_decision = 'seguir' and not privado.parado_por_tarjeta(x) then$n$);
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', $v$  if p_decision = 'rechazar' then
$v$, $n$  if p_decision = 'seguir' then
    update privado.esperas_pago y set deja_seguir = true where y.n = x.n returning * into x;
  elsif p_decision = 'rechazar' then
$n$);
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', 'motivo = null, vencida_en = null, sin_horas = false,',
  'motivo = null, vencida_en = null, sin_horas = false, deja_seguir = true,');
select pg_temp.cambiar('public.control_decidir_aviso(bigint, timestamptz, text, text)', $v$when 'rechazar' then 'rechazado' else$v$,
  $n$when 'rechazar' then 'rechazado' when 'seguir' then 'sigue' else$n$);
comment on function public.control_decidir_aviso is
  'Solo admin: rechaza un aviso de pago con un motivo, y con eso deja de trabajar quien no pagó; lo reabre; o, si pagó a otra tarjeta, deja que siga. Queda quién y cuándo.';

-- Corregir el número se guarda y se ve en control, pero que fue a otra tarjeta lo aclara control: el aviso sigue parado.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', 'corrige boolean;', $n$corrige boolean;
  parado boolean := false;$n$);
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)',
  $v$(x.estado = 'rechazado' or x.pago_id is null or x.pago_id = g.id);$v$, $n$(x.estado = 'rechazado' or x.pago_id is null or x.pago_id = g.id);
  if corrige and privado.parado_por_tarjeta(x) then
    parado := true;
    otra_tarjeta := coalesce(otra_tarjeta, x.tarjeta_dicha);
  end if;$n$);
-- Ni se pierde al decir en él el número de otro aviso suyo.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)',
  $v$x.estado in ('empezado', 'esperando', 'a_mano') and not x.sin_horas then$v$,
  $n$x.estado in ('empezado', 'esperando', 'a_mano') and not x.sin_horas and not privado.parado_por_tarjeta(x) then$n$);
-- Si un administrador dijo que siga, otro número es otro pago: no vale para él.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', 'motivo = null,
         estado = case', 'motivo = null, deja_seguir = y.deja_seguir and not corrige,
         estado = case');
-- Se avisa a los administradores una vez, al saberlo.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', '  if g.id is not null then
    perform public.contrastar_sin_parar(g.id);', $n$  if otra_tarjeta is not null and (corrige or x.tarjeta_dicha is null) and g.id is null
     and not (parado and otra_tarjeta = x.tarjeta_dicha) and exists (
    select 1 from privado.esperas_pago y where y.n = x.n and privado.parado_por_tarjeta(y)) then
    insert into privado.novedades (usuario_id, app, tipo, texto)
    select u.id, 'control', 'pago_en_espera', format('%s pagó a una tarjeta que no es nuestra (•••• %s). Si no le quedan días, está en pausa hasta que lo mires en la lista de espera.',
      (select left(p.nombre, 35) from public.perfiles p where p.id = yo), otra_tarjeta)
    from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
  end if;

  if g.id is not null then
    perform public.contrastar_sin_parar(g.id);$n$);

-- De quien está parado no se dice «sigue trabajando»: de ese ya se avisó.
select pg_temp.cambiar('privado.avisar_esperas()', 'returning y.*', 'returning y.*, privado.en_pausa_por_tarjeta(y.usuario_id) as parado');
select pg_temp.cambiar('privado.avisar_esperas()', 'on p.id = c.usuario_id group by c.sin_leer', 'on p.id = c.usuario_id where not c.parado group by c.sin_leer');
-- Subir las horas no lo saca de las manos de quien lo mira.
select pg_temp.cambiar('privado.alargar_esperas()', 'case when y.pago_id is null and not exists',
  'case when y.pago_id is null and num_nonnulls(y.moneda_dicha, y.tarjeta_dicha) = 0 and not exists');

-- ---------------------------------------------------------------------------------------------
-- 2. En dos partes
-- ---------------------------------------------------------------------------------------------

create function privado.partes_pagadas(p_deuda uuid, p_menos uuid default null)
returns numeric
language sql
stable
set search_path = ''
as $$
  select coalesce(sum(g.importe), 0) from public.pagos g where g.esperado_id = p_deuda and g.parte and g.id is distinct from p_menos;
$$;

-- Lo que le toca pagar ahora de lo que debe.
create function privado.por_pagar(e public.pagos_esperados)
returns numeric
language sql
stable
set search_path = ''
as $$
  select coalesce(nullif(greatest(e.importe - privado.partes_pagadas(e.id), 0), 0), e.importe);
$$;

-- Cómo queda la cuota con este pago: «ya», lo que había; «falta» o «sobra»; y los días si llega, con los que corresponden a lo que sobra,
-- enteros y a su favor. En otra moneda no se suma: solo sale «ya».
create function privado.cuenta_cuota(g public.pagos, e public.pagos_esperados, out ya numeric, out falta numeric, out sobra numeric, out dias integer)
language sql
stable
set search_path = ''
as $$
  select c.ya, case when c.resto < 0 then -c.resto when c.resto >= 0 then 0 end, case when c.resto > 0 then c.resto when c.resto <= 0 then 0 end,
         case when c.resto >= 0 then least(e.dias + ceil(e.dias * c.resto / e.importe), 366)::integer end
  from (select p.ya, case when g.moneda = e.moneda then p.ya + g.importe - e.importe end as resto
        from (select privado.partes_pagadas(e.id, g.id) as ya) p) c;
$$;

create function privado.es_parte(g public.pagos, e public.pagos_esperados)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(c.falta > 0, false) and privado.valores_funcion('pago') ->> 'dos_partes' = 'al_completar' from privado.cuenta_cuota(g, e) c;
$$;

-- Con partes ya contadas, lo que vale es la suma.
select pg_temp.cambiar('privado.cuenta_pago(public.pagos, public.pagos_esperados, public.licencias, public.ajustes, integer)', '  if dias is null and visto.importe is not null', $n$  if dias is null and privado.partes_pagadas(e.id, g.id) > 0 then
    if (select c.falta = 0 and c.sobra = 0 from privado.cuenta_cuota(g, e) c) then
      dias := e.dias;
    else
      debia := e;
      return;
    end if;
  end if;
  if dias is null and visto.importe is not null$n$);

-- Quien dice los días manda, aunque falte dinero. Si no los dice, es una parte.
select pg_temp.cambiar('public.confirmar_pago(uuid, integer, boolean)', '  if (c.debia).importe is not null then', $n$  if (c.debia).importe is not null and privado.es_parte(g, e) then
    update public.pagos x set estado = 'confirmado', parte = true, resuelto_en = now(), esperado_id = e.id, dias = null, motivo = null where x.id = p_id;
    perform public.apuntar_pago(p_id, 'confirmado', format('Es una parte: faltan %s %s', trim_scale(privado.por_pagar(e)), e.moneda), p_automatico);
    -- Deja de salir en «dicen que pagaron», salvo que tenga otro aviso.
    update public.pagos_esperados y set avisado_en = null
    where y.id = e.id and not exists (
      select 1 from privado.esperas_pago z where z.usuario_id = g.usuario_id and z.deuda = e.id and z.estado in ('esperando', 'encontrado', 'a_mano'));
    -- Lo que otro administrador esté mirando de esta persona ya no es lo que ve.
    update public.pagos x
       set estado = 'por_revisar', razones = case when 'doble' = any (x.razones) then x.razones else x.razones || 'doble'::text end, cambiada_en = clock_timestamp()
    where x.usuario_id = g.usuario_id and x.id <> p_id and x.estado in ('por_confirmar', 'por_revisar');
    return;
  end if;
  if (c.debia).importe is not null then$n$);

-- Lo que debía es lo que le falta.
select pg_temp.cambiar('public.confirmar_pago(uuid, integer, boolean)', 'trim_scale((c.debia).importe)', 'trim_scale(privado.por_pagar(c.debia))');

-- Con partes, el que la completa también lo mira una persona: nunca se confirma solo.
select pg_temp.cambiar('public.contrastar_pago(uuid)', 'elsif (g.importe <> e.importe', 'elsif privado.partes_pagadas(e.id, g.id) > 0 or (g.importe <> e.importe');

-- Una parte no es haber pagado.
select pg_temp.cambiar('privado.deuda_pagada(uuid, uuid, timestamptz)', $v$g.esperado_id = p_deuda and g.estado = 'confirmado'$v$,
  $n$g.esperado_id = p_deuda and g.estado = 'confirmado' and not g.parte$n$);
select pg_temp.cambiar('privado.deuda_pagada(uuid, uuid, timestamptz)', $v$g.usuario_id = p_usuario and g.estado = 'confirmado'$v$,
  $n$g.usuario_id = p_usuario and g.estado = 'confirmado' and not g.parte$n$);
select pg_temp.cambiar('public.guardar_pagado(public.ajustes)', $v$g.estado = 'confirmado'$v$, $n$g.estado = 'confirmado' and not g.parte$n$);
select pg_temp.cambiar('public.apuntar_ajustes(public.ajustes, public.ajustes)', $v$g.estado = 'confirmado'$v$, $n$g.estado = 'confirmado' and not g.parte$n$);
select pg_temp.cambiar('public.quitar_dias(public.pagos)', $v$o.estado = 'confirmado'$v$, $n$o.estado = 'confirmado' and not o.parte$n$);
select pg_temp.cambiar('privado.llega_a_lo_que_debe(uuid)', $v$g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones)$v$,
  $n$(g.parte or g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones))$n$);

-- Lo que tiene una parte pagada guarda su precio y no se olvida.
select pg_temp.cambiar('privado.esperado_ahora(uuid)', 'if found and not (e.creado_en', 'if found and not (privado.partes_pagadas(e.id) = 0 and e.creado_en');
select pg_temp.cambiar('public.preparar_pagos()', $v$where e.estado = 'abierto' and coalesce($v$, $n$where e.estado = 'abierto' and privado.partes_pagadas(e.id) = 0 and coalesce($n$);
select pg_temp.cambiar('public.control_deshacer_asignacion(uuid)', 'and e.avisado_en is null', 'and e.avisado_en is null and privado.partes_pagadas(e.id) = 0');

select pg_temp.cambiar('public.control_deshacer_pago(uuid, timestamptz, text)', '  perform public.quitar_dias(g);', $n$  if g.parte and exists (select 1 from public.pagos x where x.esperado_id = g.esperado_id and x.estado = 'confirmado' and not x.parte) then
    raise exception 'Con esta parte se completó lo que debía: deshaz antes el pago que dio los días' using errcode = 'PT409', detail = 'cuota_completa';
  end if;
  if not g.parte then
    perform public.quitar_dias(g);
    -- Si ya debe la siguiente, las partes de esta cuentan para ella, con el precio que tenían.
    if privado.partes_pagadas(g.esperado_id) > 0 then
      -- Dos cuotas a medias no caben en una.
      if exists (select 1 from public.pagos_esperados o
                 where o.usuario_id = g.usuario_id and o.estado = 'abierto' and o.id <> g.esperado_id and privado.partes_pagadas(o.id) > 0) then
        raise exception 'Ya hay una parte contada para la cuota siguiente: deshaz antes esa parte' using errcode = 'PT409', detail = 'cuota_siguiente';
      end if;
      update public.pagos_esperados o
         set tarifa_id = v.tarifa_id, nombre = v.nombre, importe = v.importe, moneda = v.moneda, dias = v.dias, descuento = v.descuento,
             importe_entero = v.importe_entero, descuento_por = v.descuento_por
        from public.pagos_esperados v
       where v.id = g.esperado_id and o.usuario_id = g.usuario_id and o.estado = 'abierto' and o.id <> v.id;
      if found then
        update public.pagos x set esperado_id = (select o.id from public.pagos_esperados o where o.usuario_id = g.usuario_id and o.estado = 'abierto')
        where x.esperado_id = g.esperado_id and x.parte;
      end if;
    end if;
  end if;$n$);
select pg_temp.cambiar('public.control_deshacer_pago(uuid, timestamptz, text)', $v$razones = '{deshecho}', a_mano = true,$v$, $n$razones = '{deshecho}', a_mano = true, parte = false,$n$);

-- «Pago confirmado» haría creer que ya tiene sus días, y «Hay un problema», que algo salió mal. Una app que no conoce el tipo no enseña nada.
select pg_temp.cambiar('privado.avisar_telefono(public.parte_viaje, uuid, text, uuid)', $v$p_evento in ('pago', 'pago_mal')$v$,
  $n$p_evento in ('pago', 'pago_mal', 'pago_parte')$n$);
select pg_temp.cambiar('privado.avisar_telefono(public.parte_viaje, uuid, text, uuid)', $v$when tipo = 'pago_mal' then$v$,
  $n$when tipo in ('pago_mal', 'pago_parte') then$n$);
select pg_temp.cambiar('privado.avisar_pago_decidido()', $v$perform privado.avisar_telefono('conductor', quien, 'pago', cosa);$v$,
  $n$perform privado.avisar_telefono('conductor', quien, case when exists (select 1 from public.pagos g where g.id = cosa and g.parte) then 'pago_parte' else 'pago' end, cosa);$n$);

-- ---------------------------------------------------------------------------------------------
-- Lo que ve el conductor
-- ---------------------------------------------------------------------------------------------

-- Lo que falta después de esa parte. Vacío si no es una parte, o si ya se completó.
create function privado.falta_tras(p_pago uuid)
returns numeric
language sql
stable
set search_path = ''
as $$
  select trim_scale(privado.por_pagar(e)) from public.pagos g join public.pagos_esperados e on e.id = g.esperado_id
  where g.id = p_pago and g.parte and e.estado = 'abierto';
$$;

-- Por qué está en pausa y qué hacer, si no es lo de siempre.
create function privado.motivo_de_pausa(p_usuario uuid, p_causa text)
returns text
language sql
stable
set search_path = ''
as $$
  select case p_causa
    when 'pago_en_revision' then (
      select format('Ese pago fue a la tarjeta acabada en %s, que no es la nuestra. Le puede pasar a cualquiera: escríbenos y lo resolvemos contigo. '
        'Si además pagaste a la nuestra, pon el número de ese pago: en cuanto nos llegue, vuelves a trabajar', x.tarjeta_dicha)
      from privado.esperas_pago x where x.usuario_id = p_usuario and x.estado = 'a_mano' and privado.parado_por_tarjeta(x) order by x.n desc limit 1)
    when 'sin_pagar' then (
      select format('Ya tenemos %s de %s %s: te faltan %s para activar tu plan', trim_scale(privado.partes_pagadas(e.id)), trim_scale(e.importe), e.moneda,
        trim_scale(privado.por_pagar(e)))
      from public.pagos_esperados e where e.usuario_id = p_usuario and e.estado = 'abierto' and privado.partes_pagadas(e.id) > 0) end;
$$;

select pg_temp.cambiar('public.verificar_licencia(text)', $v$'Hay una versión nueva obligatoria: actualiza la aplicación' end,$v$,
  $n$'Hay una versión nueva obligatoria: actualiza la aplicación'
         else privado.motivo_de_pausa(l.usuario_id, s.causa) end,$n$);
select pg_temp.cambiar('privado.espera_de_licencia(uuid)', $v$then date_trunc('second', x.antes) end))$v$, $n$then date_trunc('second', x.antes) end,
        'pausa', privado.pausa_por_tarjeta(x), 'tarjeta', case when privado.parado_por_tarjeta(x) then x.tarjeta_dicha end))$n$);
-- De varios avisos, el que lo tiene en pausa.
select pg_temp.cambiar('privado.espera_de_licencia(uuid)', 'order by x.sin_horas, x.n desc',
  $n$order by privado.pausa_por_tarjeta(x) is not distinct from 'ya' desc, x.sin_horas, x.n desc$n$);
select pg_temp.cambiar('privado.respuesta_aviso(privado.esperas_pago, uuid)', $v$'de_mas', privado.aviso_de_mas(x),$v$,
  $n$'de_mas', privado.aviso_de_mas(x), 'pausa', privado.pausa_por_tarjeta(x), 'falta', privado.falta_tras(x.pago_id),$n$);
select pg_temp.cambiar('privado.aviso_para_conductor(privado.esperas_pago)', $v$'de_mas', privado.aviso_de_mas(x),$v$,
  $n$'de_mas', privado.aviso_de_mas(x), 'pausa', privado.pausa_por_tarjeta(x), 'falta', privado.falta_tras(x.pago_id),$n$);

select pg_temp.cambiar('public.mi_pago(boolean, uuid, text)', $v$'importe', trim_scale(e.importe), 'moneda', e.moneda, 'dias', e.dias,
        'descuento', privado.ver_descuento(e.descuento, e.importe_entero, e.descuento_por))$v$, $n$'importe', trim_scale(privado.por_pagar(e)), 'moneda', e.moneda, 'dias', e.dias,
        -- Lo rebajado era el total, no lo que falta.
        'descuento', case when privado.partes_pagadas(e.id) = 0 then privado.ver_descuento(e.descuento, e.importe_entero, e.descuento_por) end)$n$);
select pg_temp.cambiar('public.mi_pago(boolean, uuid, text)', $v$'vence', date_trunc('second', s.vence),$v$, $n$'partes', case when privado.partes_pagadas(e.id) > 0 then
      jsonb_build_object('total', trim_scale(e.importe), 'pagado', trim_scale(privado.partes_pagadas(e.id)), 'falta', trim_scale(privado.por_pagar(e)), 'moneda', e.moneda) end,
    'vence', date_trunc('second', s.vence),$n$);
select pg_temp.cambiar('public.mi_pago(boolean, uuid, text)', $v$'hasta', date_trunc('second', g.hasta_despues))$v$,
  $n$'hasta', date_trunc('second', g.hasta_despues), 'parte', nullif(g.parte, false))$n$);
-- Lo que se le enseñó es lo que falta: así se encuentra su pago aunque no dé el número.
select pg_temp.cambiar('public.mi_pago(boolean, uuid, text)', $v$  return jsonb_strip_nulls(jsonb_build_object(
    'gratis',$v$, $n$  if p_id is not null then
    update privado.esperas_pago y set importe_dicho = case when privado.partes_pagadas(e.id) > 0 then nullif(privado.por_pagar(e), y.importe) end
    where y.usuario_id = yo and y.estado = 'empezado' and y.deuda = e.id and (y.importe_dicho is not null or privado.partes_pagadas(e.id) > 0);
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'gratis',$n$);

-- ---------------------------------------------------------------------------------------------
-- Lo que ve control
-- ---------------------------------------------------------------------------------------------

-- Solo si no pagó justo lo que debía. «al_confirmar», sin decir los días: «dias» (los da), «parte» (no los da todavía) o «elegir» (hay que decirlos).
create function privado.cuota_para_control(g public.pagos)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select case
    when g.parte then (
      select jsonb_build_object('importe', trim_scale(e.importe), 'moneda', e.moneda, 'falta', privado.falta_tras(g.id))
      from public.pagos_esperados e where e.id = g.esperado_id)
    when g.estado in ('por_confirmar', 'por_revisar') then (
      select jsonb_build_object('importe', trim_scale(e.importe), 'moneda', e.moneda, 'ya', trim_scale(nullif(c.ya, 0)), 'falta', trim_scale(nullif(c.falta, 0)),
        'sobra', trim_scale(nullif(c.sobra, 0)),
        'dias', case when c.sobra = 0 or privado.valores_funcion('pago') ->> 'lo_que_sobra' = 'proponer' then c.dias end,
        'al_confirmar', case when k.fin is not null then 'dias' when privado.es_parte(g, e) then 'parte' else 'elegir' end)
      from public.licencias l
      cross join public.ajustes a
      cross join lateral privado.esperado_ahora(l.usuario_id) e
      cross join lateral privado.cuenta_cuota(g, e) c
      cross join lateral privado.cuenta_pago(g, e, l, a, null) k
      where l.usuario_id = g.usuario_id and l.conductor_desde is not null and a.cobro_desde is not null and e.importe is not null
        and (c.ya > 0 or k.fin is null)) end;
$$;
select pg_temp.cambiar('public.pago_para_control(public.pagos)', $v$'nota', g.nota,$v$,
  $n$'parte', nullif(g.parte, false), 'cuota', privado.cuota_para_control(g), 'nota', g.nota,$n$);

-- «dice_tarjeta» es lo que dijo el teléfono; «otra_tarjeta», si de verdad no es nuestra, con las de ahora. La app de antes lo destaca por «urgente».
select pg_temp.cambiar('privado.espera_para_control(privado.esperas_pago)', $v$'dice_tarjeta', x.tarjeta_dicha,$v$, $n$'dice_tarjeta', x.tarjeta_dicha,
    'otra_tarjeta', case when x.pago_id is null and x.estado = 'a_mano' then
      privado.otra_tarjeta(x, x.tarjeta_dicha, (coalesce(x.pagado_en, x.avisado_en) at time zone 'America/Havana')::date) end,
    'pausa', privado.pausa_por_tarjeta(x), 'deja_seguir', nullif(x.deja_seguir, false),$n$);
select pg_temp.cambiar('privado.espera_para_control(privado.esperas_pago)', $v$'urgente', case when x.vencida_en$v$,
  $n$'urgente', case when privado.parado_por_tarjeta(x) then true when x.vencida_en$n$);
select pg_temp.cambiar('public.control_lista_espera(integer, text, uuid)', 'over (order by case when', 'over (order by case when p_estado is null then privado.parado_por_tarjeta(x) end desc nulls last,
                   case when');
-- Hay que decidirlos ya: cuentan con los vencidos, no con los que van a tiempo. Cuántos son, aparte.
select pg_temp.cambiar('public.resumen_pagos()', $v$x.estado = 'a_mano' and x.vencida_en is not null as vencida$v$,
  $n$x.estado = 'a_mano' and x.vencida_en is not null or privado.parado_por_tarjeta(x) as vencida, privado.parado_por_tarjeta(x) as parado$n$);
select pg_temp.cambiar('public.resumen_pagos()', $v$'espera_sin_leer',$v$, $n$'espera_otra_tarjeta', nullif(count(*) filter (where e.parado), 0),
          'espera_sin_leer',$n$);

revoke execute on function privado.parado_por_tarjeta, privado.en_pausa_por_tarjeta, privado.pausa_por_tarjeta, privado.partes_pagadas, privado.por_pagar,
  privado.cuenta_cuota, privado.es_parte, privado.falta_tras, privado.motivo_de_pausa, privado.cuota_para_control from public, anon, authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
