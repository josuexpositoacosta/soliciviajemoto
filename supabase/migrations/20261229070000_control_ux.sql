-- Lo que pide el diseño de la app de control (8J9): los pagos en espera por tiempo, las cuentas repetidas una vez por pareja, el grupo y la
-- unidad de cada ajuste y los nombres que ya ve el conductor.
--
-- Solo añade: control_por_revisar(), control_resolver_revision() y todo lo que ya devolvían las demás sigue igual para la app instalada.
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
-- Los pagos en espera, en el resumen
-- ---------------------------------------------------------------------------------------------

-- Los que dicen que pagaron y su dinero no ha llegado están en uno solo de estos tres:
--   espera_vencida: pasaron de su tiempo y los decide una persona. De ellos, en espera_sin_leer nadie leyó los SMS; el resto no aparece.
--   espera_por_leer: pasaron de su tiempo, pero todavía se espera que el teléfono que cobra lea. No hay nada que decidir.
--   espera_a_tiempo: aún no han pasado.
-- «desde» es cuándo avisó el más viejo: de todos, y de los que hay que decidir.
create or replace function public.resumen_pagos()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with esperas as (
    select x.avisado_en, x.antes, x.sin_leer, x.estado = 'a_mano' and x.vencida_en is not null as vencida
    from privado.esperas_pago x
    where x.estado in ('esperando', 'a_mano') and x.pago_id is null and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en)
  )
  select nullif(jsonb_strip_nulls(jsonb_build_object(
      'por_confirmar', nullif(count(*) filter (where g.estado = 'por_confirmar'), 0),
      'por_revisar', nullif(count(*) filter (where g.estado = 'por_revisar'), 0),
      'discrepancia', nullif((select count(*) from public.pagos d where d.discrepancia), 0),
      'avisado', nullif((select count(*) from public.pagos_sin_llegar()), 0))
    || (select jsonb_build_object(
          'espera_vencida', nullif(count(*) filter (where e.vencida), 0),
          'espera_sin_leer', nullif(count(*) filter (where e.vencida and e.sin_leer), 0),
          'espera_por_leer', nullif(count(*) filter (where not e.vencida and e.antes <= now()), 0),
          'espera_a_tiempo', nullif(count(*) filter (where not e.vencida and e.antes > now()), 0),
          'espera_desde', date_trunc('second', min(e.avisado_en)),
          'espera_vencida_desde', date_trunc('second', min(e.avisado_en) filter (where e.vencida)))
        from esperas e)), '{}')
  from public.pagos g where g.estado in ('por_confirmar', 'por_revisar');
$$;

-- ---------------------------------------------------------------------------------------------
-- Las cuentas por decidir, una vez por caso
-- ---------------------------------------------------------------------------------------------

-- Quién más lleva esa chapa, sin recorrer todos los transportes. Es lo que hace chapa_normal(), escrito aquí: un índice la llamaría con los
-- permisos de quien guarda su transporte, que no la puede usar, y no le dejaría.
create index vehiculos_chapa_normal on public.vehiculos (upper(regexp_replace(chapa, '[^A-Za-z0-9]', '', 'g')));

alter table public.revisiones add column correo text;
comment on column public.revisiones.correo is 'De quien lo decidió. Queda aunque su cuenta se borre. Vacío = lo cerró el servidor, o es de antes de apuntarse.';

-- La chapa de la que avisa, si esa persona la sigue llevando. Vacía si la cambió: ahí ya no hay nada repetido.
create function privado.chapa_de_revision(r public.revisiones)
returns text
language sql
stable
set search_path = ''
as $$
  select public.chapa_normal(v.chapa) from public.vehiculos v
  where r.tipo = 'chapa_repetida' and v.conductor_id = r.usuario_id and public.resumen(public.chapa_normal(v.chapa)) = r.resumen;
$$;

-- p_chapa: ya normalizada. La condición, igual que en el índice.
create function privado.con_la_chapa(p_chapa text)
returns uuid[]
language sql
stable
set search_path = ''
as $$
  select array_agg(v.conductor_id order by v.conductor_id)
  from public.vehiculos v where upper(regexp_replace(v.chapa, '[^A-Za-z0-9]', '', 'g')) = p_chapa;
$$;

-- Un caso es lo que se cierra con una sola decisión: una chapa con todos los que la llevan ahora, o una cuenta con su teléfono o su aparato
-- repetido o sin comprobar. «id» es el aviso más viejo del caso. Una chapa que ya no lleva más de uno no es un caso.
create function privado.casos_por_decidir()
returns table (id uuid, creada_en timestamptz, tipos text[], usuario_id uuid, chapa text, gente uuid[])
language sql
stable
set search_path = ''
as $$
  with pendientes as materialized (
    select r.id, r.creada_en, r.tipo, r.usuario_id, privado.chapa_de_revision(r) as la_chapa
    from public.revisiones r where r.resuelta_en is null
  ),
  chapas as materialized (
    select x.*, privado.con_la_chapa(x.la_chapa) as gente
    from (select (array_agg(p.id order by p.creada_en, p.id))[1] as id, min(p.creada_en) as creada_en, p.la_chapa
          from pendientes p where p.la_chapa is not null group by p.la_chapa) x
  )
  select c.id, c.creada_en, array['chapa_repetida'], null::uuid, c.la_chapa, c.gente from chapas c where cardinality(c.gente) > 1
  union all
  select (array_agg(p.id order by p.creada_en, p.id))[1], min(p.creada_en), array_agg(p.tipo order by p.tipo), p.usuario_id, null, null
  from pendientes p where p.tipo <> 'chapa_repetida' group by p.usuario_id;
$$;

-- p_usuario: la cuenta que se decide, la primera. En una chapa no hay ninguna: salen todas, por orden de alta. Como mucho 10 personas; en
-- «cuantas» van todas.
create function privado.caso_para_control(p_id uuid, p_creada_en timestamptz, p_tipos text[], p_usuario uuid, p_chapa text, p_gente uuid[])
returns jsonb
language sql
stable
set search_path = ''
as $$
  with gente as materialized (
    select z.id from unnest(p_gente) z(id)
    union
    select p_usuario where p_usuario is not null
    union
    select o.id
    from public.revisiones r
    join public.telefonos_usados t on t.resumen = r.resumen
    cross join lateral unnest(array[t.usuario_id, t.comprobado_por]) o(id)
    where r.usuario_id = p_usuario and r.resuelta_en is null and r.tipo = 'telefono_repetido' and o.id is not null
    union
    select l.usuario_id
    from public.revisiones r
    join public.dispositivos d on d.usuario_id = r.usuario_id and public.resumen(d.instalacion_id) = r.resumen
    join public.dispositivos e on e.instalacion_id = d.instalacion_id
    join public.licencias l on l.dispositivo_id = e.id and l.conductor_desde is not null
    where r.usuario_id = p_usuario and r.resuelta_en is null and r.tipo = 'instalacion_repetida'
  ),
  primeras as materialized (
    select p.id, p.nombre, p.telefono, p.creado_en, p.rol, row_number() over (order by p.id is distinct from p_usuario, p.creado_en, p.id) as fila
    from gente g join public.perfiles p on p.id = g.id
    order by fila limit 10
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_id, 'tipos', to_jsonb(p_tipos), 'creada_en', date_trunc('second', p_creada_en), 'usuario_id', p_usuario, 'chapa', p_chapa,
    'huella', md5(p_gente::text),
    'cuantas', (select count(*) from gente),
    'personas', (
      select jsonb_agg(jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono, 'creado_en', date_trunc('second', p.creado_en),
               'estado', public.estado_visible(p.rol, l.tipo, s.causa)) order by p.fila)
      from primeras p
      left join public.licencias l on l.usuario_id = p.id
      left join lateral public.situacion_licencia(p.id) s on true)));
$$;

-- De 30 en 30, lo más viejo primero. p_tras: el «tras» de la respuesta anterior, tal cual; así nada se salta si entre medias se decide algo.
create function public.control_cuentas_por_decidir(p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'creada_en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with pagina as materialized (
      select c.*, row_number() over (order by c.creada_en, c.id) as fila
      from privado.casos_por_decidir() c
      where p_tras is null or (c.creada_en, c.id) > ((p_tras ->> 'creada_en')::timestamptz, (p_tras ->> 'id')::uuid)
      order by c.creada_en, c.id limit 31
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'filas', coalesce(jsonb_agg(privado.caso_para_control(z.id, z.creada_en, z.tipos, z.usuario_id, z.chapa, z.gente) order by z.fila)
                          filter (where z.fila <= 30), '[]'),
      'tras', case when count(*) > 30 then (select jsonb_build_object('creada_en', u.creada_en, 'id', u.id) from pagina u where u.fila = 30) end))
    from pagina z);
end;
$$;
comment on function public.control_cuentas_por_decidir is
  'Solo admin: las cuentas repetidas o sin comprobar, una vez por caso y con todas las personas de cada uno. Cuántos hay: control_resumen().';

-- Da por buena una chapa que llevan varios: quita el aviso de todos a la vez y no toca nada más de sus cuentas. Vale para esa chapa y para
-- quienes la llevan ahora, tuvieran aviso o no; si mañana la pone otro, vuelve a salir.
-- p_id y p_huella: los del caso. Si mientras tanto alguien se puso o se quitó esa chapa no se hace nada (PT409): hay que verlo antes.
create function public.control_quitar_chapa_repetida(p_id uuid, p_huella text, p_nota text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  rev public.revisiones;
  la_chapa text;
  gente uuid[];
begin
  perform public.solo_admin();
  -- Como control_resolver_revision(): dos administradores a la vez, de uno en uno.
  perform public.turno_de_cobro();
  select * into rev from public.revisiones r where r.id = p_id;
  if not found then
    raise exception 'Eso ya no está por revisar' using errcode = 'PT404';
  end if;
  if rev.tipo <> 'chapa_repetida' then
    raise exception 'Esa decisión no vale aquí' using errcode = 'invalid_parameter_value';
  end if;

  select x.la_chapa into la_chapa
  from (select privado.chapa_de_revision(r) as la_chapa from public.revisiones r
        where r.tipo = 'chapa_repetida' and r.resumen = rev.resumen and r.resuelta_en is null) x
  where x.la_chapa is not null limit 1;
  -- Nadie que la lleve tiene el aviso puesto: es la misma orden repetida tras un corte, o ya lo quitó otro. Queda lo que se decidió entonces.
  if la_chapa is null then
    return;
  end if;
  gente := privado.con_la_chapa(la_chapa);
  if md5(gente::text) is distinct from p_huella then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;

  -- Que ninguna se borre a mitad.
  perform 1 from public.perfiles p where p.id = any (gente) order by p.id for key share;
  insert into public.revisiones as r (usuario_id, tipo, resumen, resuelta_en, resuelta_por, correo, decision, nota)
  select p.id, 'chapa_repetida', rev.resumen, now(), auth.uid(), auth.jwt() ->> 'email', 'visto', nullif(btrim(p_nota), '')
  from public.perfiles p where p.id = any (gente) order by p.id
  on conflict (usuario_id, tipo, resumen) do update
    set resuelta_en = excluded.resuelta_en, resuelta_por = excluded.resuelta_por, correo = excluded.correo, decision = excluded.decision,
        nota = excluded.nota
    where r.resuelta_en is null;
end;
$$;
comment on function public.control_quitar_chapa_repetida is
  'Solo admin: quita de «por decidir» una chapa repetida, para todos los que la llevan. Sus cuentas no cambian. Repetirla no cambia nada.';

revoke execute on function privado.chapa_de_revision, privado.con_la_chapa, privado.casos_por_decidir, privado.caso_para_control
  from public, anon, authenticated;
revoke execute on function public.control_cuentas_por_decidir, public.control_quitar_chapa_repetida from public, anon;
grant execute on function public.control_cuentas_por_decidir, public.control_quitar_chapa_repetida to authenticated;

-- «por_revisar» sigue contando avisos, para la app instalada; esto cuenta casos, como la lista nueva.
select pg_temp.cambiar('public.control_resumen()', $v$'por_revisar', ($v$, $n$'cuentas_por_decidir', (select count(*) from privado.casos_por_decidir()),
      'por_revisar', ($n$);

-- Quién lo decidió, también con la orden de siempre, y en la ficha.
select pg_temp.cambiar('public.control_resolver_revision(uuid, text, text)', 'resuelta_por = auth.uid(), decision = p_decision',
  $n$resuelta_por = auth.uid(), correo = auth.jwt() ->> 'email', decision = p_decision$n$);
select pg_temp.cambiar('public.control_ficha(uuid)', $v$'nota', r.nota)$v$,
  $n$'nota', r.nota, 'por', coalesce(r.correo, (select u.email from auth.users u where u.id = r.resuelta_por)))$n$);

-- ---------------------------------------------------------------------------------------------
-- El grupo y la unidad de cada ajuste
-- ---------------------------------------------------------------------------------------------

-- control_funciones() ya manda todas las columnas del campo que no estén vacías. Vacío el grupo, control lo pone en «Otros ajustes».
alter table public.funciones add column grupos text[] not null default '{}';
comment on column public.funciones.grupos is 'Los grupos de sus ajustes, en el orden en que se enseñan.';
alter table privado.campos_funcion
  add column grupo text check (char_length(grupo) between 2 and 40),
  add column unidad text check (unidad is null or tipo = 'numero' and char_length(unidad) between 1 and 20),
  add column unidad_una text check (unidad_una is null or unidad is not null and char_length(unidad_una) between 1 and 20);
comment on column privado.campos_funcion.grupo is 'Bajo qué título sale en control, tal como se lee. El orden de los títulos: funciones.grupos.';
comment on column privado.campos_funcion.unidad is 'numero: lo que va detrás del valor, en plural: «24 horas».';
comment on column privado.campos_funcion.unidad_una is 'Lo mismo cuando el valor es 1, si cambia: «1 hora».';

update public.funciones f set grupos = g.grupos
from (values
  ('referidos', array['Qué se gana', 'Cuándo cuenta un invitado', 'Descuento']),
  ('domicilio', array['Qué se lleva', 'La entrega']),
  ('auxilio', array['El aviso', 'Tipos y emergencias']),
  ('negocios', array['Cuánto tiempo se ve', 'Qué puede tener', 'El cobro']),
  ('actividades', array['Qué ve el conductor', 'Lo que proponen']),
  ('niveles', array['Los nombres', 'Cómo se sube', 'Qué se gana', 'Cuándo se baja']),
  ('pago', array['Cuando alguien dice que pagó', 'El SMS', 'Transfermóvil', 'Tarjetas'])
) g(clave, grupos)
where f.clave = g.clave;

update privado.campos_funcion c set grupo = g.grupo, unidad = g.unidad, unidad_una = g.una
from (values
  ('ref_meta', 'Qué se gana', 'personas', 'persona'),
  ('ref_premio_dias', 'Qué se gana', 'días gratis', 'día gratis'),
  ('ref_repetir', 'Qué se gana', null, null),
  ('ref_dias_codigo', 'Cuándo cuenta un invitado', 'días', 'día'),
  ('ref_viajes', 'Cuándo cuenta un invitado', 'viajes', 'viaje'),
  ('ref_plazo', 'Cuándo cuenta un invitado', 'días', 'día'),
  ('ref_clientes', 'Cuándo cuenta un invitado', null, null),
  ('ref_dias_negocio', 'Cuándo cuenta un invitado', 'días', 'día'),
  ('ref_meta_2', 'Descuento', 'personas', 'persona'),
  ('ref_descuento', 'Descuento', '%', null),

  ('dom_tipos', 'Qué se lleva', null, null),
  ('dom_tamanos', 'Qué se lleva', null, null),
  ('dom_no_se_lleva', 'Qué se lleva', null, null),
  ('dom_cobro_max', 'La entrega', 'CUP', null),
  ('dom_dias_datos', 'La entrega', 'días', 'día'),
  ('dom_sin_codigo', 'La entrega', null, null),

  ('aux_km', 'El aviso', 'km', null),
  ('aux_min', 'El aviso', 'minutos', 'minuto'),
  ('aux_dia', 'El aviso', 'ayudas', 'ayuda'),
  ('aux_tipos', 'Tipos y emergencias', null, null),
  ('aux_emergencias', 'Tipos y emergencias', null, null),

  ('neg_dias', 'Cuánto tiempo se ve', 'días', 'día'),
  ('neg_dias_precio', 'Cuánto tiempo se ve', 'días', 'día'),
  ('neg_promos', 'Qué puede tener', 'promociones', 'promoción'),
  ('neg_productos', 'Qué puede tener', 'productos', 'producto'),
  ('neg_lista_max', 'Qué puede tener', 'artículos', 'artículo'),
  ('neg_por_persona', 'Qué puede tener', 'negocios', 'negocio'),
  ('neg_foto', 'Qué puede tener', null, null),
  ('neg_cobro', 'El cobro', null, null),

  ('act_km', 'Qué ve el conductor', 'km', null),
  ('act_aviso_min', 'Qué ve el conductor', 'minutos', 'minuto'),
  ('act_tipos', 'Qué ve el conductor', null, null),
  ('act_propuestas_dia', 'Lo que proponen', 'propuestas', 'propuesta'),

  ('niv_nombres', 'Los nombres', null, null),
  ('niv_plata_viajes', 'Cómo se sube', 'viajes', 'viaje'),
  ('niv_plata_referidos', 'Cómo se sube', 'personas', 'persona'),
  ('niv_oro_viajes', 'Cómo se sube', 'viajes', 'viaje'),
  ('niv_oro_referidos', 'Cómo se sube', 'personas', 'persona'),
  ('niv_km_plata', 'Qué se gana', 'km', null),
  ('niv_km_oro', 'Qué se gana', 'km', null),
  ('niv_descuento_plata', 'Qué se gana', '%', null),
  ('niv_descuento_oro', 'Qué se gana', '%', null),
  ('niv_dias_inactivo', 'Cuándo se baja', 'días', 'día'),

  ('horas_verificacion', 'Cuando alguien dice que pagó', 'horas', 'hora'),
  ('aviso_verificacion_h', 'Cuando alguien dice que pagó', 'horas', 'hora'),
  ('buscar_numero_h', 'Cuando alguien dice que pagó', 'horas', 'hora'),
  ('avisos_abiertos', 'Cuando alguien dice que pagó', 'pagos', 'pago'),
  ('horas_consulta', 'Cuando alguien dice que pagó', 'horas', 'hora'),
  ('confirmacion_sms', 'El SMS', null, null),
  ('pago_a_mano', 'El SMS', null, null),
  ('repaso_aviso_h', 'El SMS', 'horas', 'hora'),
  ('codigo_entrar', 'Transfermóvil', null, null),
  ('codigo_transferir', 'Transfermóvil', null, null),
  ('codigo_salir', 'Transfermóvil', null, null),
  ('codigo_operaciones', 'Transfermóvil', null, null),
  ('pago_bancos', 'Transfermóvil', null, null),
  ('tarjeta_gracia_dias', 'Tarjetas', 'días', 'día')
) g(clave, grupo, unidad, una)
where c.clave = g.clave;

select pg_temp.cambiar('public.control_funciones()', $v$'valores', privado.valores_funcion(f.clave),$v$,
  $n$'valores', privado.valores_funcion(f.clave), 'grupos', to_jsonb(f.grupos),$n$);

-- ---------------------------------------------------------------------------------------------
-- Los nombres
-- ---------------------------------------------------------------------------------------------

-- Los que ya ve el conductor. Las claves «referidos» y «auxilio» no cambian: las usan las apps y el historial. Tampoco «cambiada_en», para que
-- quien esté cambiando un ajuste no reciba un choque.
update public.funciones set nombre = 'Invitar' where clave = 'referidos';
update public.funciones set nombre = 'Ayuda entre conductores' where clave = 'auxilio';

drop function pg_temp.cambiar(regprocedure, text, text);
