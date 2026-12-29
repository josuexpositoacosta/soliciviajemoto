-- Entregar un domicilio (8C2): recogerlo, entregarlo con y sin código, lo que queda por aclarar, el archivo y el borrado de los datos de quien
-- recibe. Reglas: docs/17-ola-8.md, «2 · Domicilio».
--
-- El código solo viaja al teléfono de quien manda; el de quien lleva no recibe ni el código ni nada con lo que sacarlo. Por eso, sin internet
-- no puede saber si acertó: guarda lo que le dijeron y lo manda después con los segundos que han pasado (p_hace_s). Entonces ya no se puede
-- volver a pedir: si no coincide, queda entregado «por aclarar».
--
-- Aquí ninguna función mira si «domicilio» está encendida: apagarla no corta los que ya están en marcha.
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
-- Lo que se guarda
-- ---------------------------------------------------------------------------------------------

alter table public.domicilios
  add column codigo         text check (codigo ~ '^[0-9]{4}$'),
  add column codigos_mal    text[],
  add column recogido_en    timestamptz,
  add column sin_codigo     boolean,
  add column entrega        text check (entrega in ('entregado', 'por_aclarar')),
  add column motivo         text check (motivo in ('no_lo_tiene', 'otra_persona', 'no_contesta', 'codigo',
                                                   'no_es_lo_que_decia', 'prohibido', 'no_puedo')),
  add column entregado_en   timestamptz,
  add column devuelto_en    timestamptz,
  add column aclarado_en    timestamptz,
  add column aclarado_por   text,
  add column aclarado_nota  text check (char_length(aclarado_nota) <= 300),
  add check ((entrega is null) = (entregado_en is null)),
  add check (aclarado_en is null or entrega = 'por_aclarar');
comment on column public.domicilios.codigo is 'Solo para quien lo pide, con el conductor ya elegido. Se borra con los datos de quien recibe.';
comment on column public.domicilios.codigos_mal is 'Los distintos que no coincidieron, hasta 3: repetir el mismo tras un corte no gasta otro intento.';
comment on column public.domicilios.recogido_en is 'Cuándo lo recogió, aunque se supiera después. Desde ahí no se cancela.';
comment on column public.domicilios.sin_codigo is 'Lo que valía «dom_sin_codigo» al recogerlo. Vacío = sin recoger: vale el ajuste de ahora.';
comment on column public.domicilios.motivo is 'Por qué se entregó sin código, o por qué lo dejó el conductor. «codigo»: se mandó después y no coincidía.';
comment on column public.domicilios.entregado_en is 'Cuándo lo entregó. solicitudes.cerrada_en es cuándo se supo.';
comment on column public.domicilios.devuelto_en is 'Cuándo apuntó el conductor que dio lo cobrado. Solo lo ve él.';
comment on column public.domicilios.aclarado_por is 'El correo del administrador que lo dio por aclarado.';

create index domicilios_por_aclarar_idx on public.domicilios (entregado_en desc, solicitud_id desc) where entrega = 'por_aclarar';
create index domicilios_con_datos_idx on public.domicilios (solicitud_id) where recibe_nombre is not null;

-- gen_random_uuid() y no random(): no se puede adivinar el siguiente a partir de los anteriores.
select pg_temp.cambiar('privado.leer_domicilio(uuid, jsonb)', '  d.solicitud_id := p_id;',
  $n$  d.solicitud_id := p_id;
  d.codigo := lpad((('x' || left(gen_random_uuid()::text, 8))::bit(32)::bigint % 10000)::text, 4, '0');$n$);

-- DO1 dice cuántos días se guardan los datos de quien recibe: si cambia el plazo, cambia el texto.
select pg_temp.cambiar('public.domicilio_listas(text)', $v$'tamanos', ajustes -> 'dom_tamanos',$v$,
  $n$'tamanos', ajustes -> 'dom_tamanos', 'dias_datos', ajustes -> 'dom_dias_datos',$n$);

-- ---------------------------------------------------------------------------------------------
-- Lo que ve cada uno
-- ---------------------------------------------------------------------------------------------

-- Lo vacío no viaja. p_archivo: sin nada de quien recibe, para no dejarlo meses en los teléfonos.
create function privado.domicilio_de(p_solicitud uuid, p_usuario uuid, p_archivo boolean default false)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select case when p_archivo then privado.datos_domicilio(s.id, false) - 'cerca' else privado.datos_domicilio(s.id, true) end
    || jsonb_strip_nulls(jsonb_build_object(
         'recogido_en', date_trunc('second', d.recogido_en),
         'entrega', d.entrega,
         'entregado_en', date_trunc('second', d.entregado_en),
         'motivo', d.motivo,
         'devuelto_en', case when s.conductor_id = p_usuario then date_trunc('second', d.devuelto_en) end))
    || case when p_archivo or s.estado <> 'asignada' then '{}'
            when s.cliente_id = p_usuario then jsonb_strip_nulls(jsonb_build_object('codigo', d.codigo))
            else jsonb_strip_nulls(jsonb_build_object(
              'quedan', 3 - cardinality(d.codigos_mal),
              'sin_codigo', nullif(coalesce(d.sin_codigo, (privado.valores_funcion('domicilio') ->> 'dom_sin_codigo')::boolean), true))) end
  from public.solicitudes s join public.domicilios d on d.solicitud_id = s.id
  where s.id = p_solicitud;
$$;

create or replace function public.domicilio(s public.solicitudes)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select privado.domicilio_de(x.id, x.cliente_id) from public.solicitudes x
  where x.id = s.id and x.es_domicilio and x.cliente_id = (select auth.uid());
$$;
comment on function public.domicilio is
  'Lo que se lleva, quién recibe, cuánto se cobra y cómo va un domicilio propio; el código, solo mientras lo llevan. Vacío en un viaje.';

select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 'privado.datos_domicilio(s.id, true)', 'privado.domicilio_de(s.id, p_usuario)');
select pg_temp.cambiar('public.mis_viajes(timestamptz, uuid, timestamptz)', $v$'cancelada_por', s.cancelada_por$v$,
  $n$'cancelada_por', s.cancelada_por,
          'domicilio', case when s.es_domicilio then privado.domicilio_de(s.id, yo.id, true) end$n$);

-- Un viaje se sigue hasta que llega a recoger; un domicilio, hasta que se entrega.
select pg_temp.cambiar('public.conductor_se_ve(public.solicitudes)', 'and p_sol.llegada_en is null',
  'and (p_sol.llegada_en is null or p_sol.es_domicilio)');

-- El día en que se entregó, aunque se supiera al siguiente.
select pg_temp.cambiar('public.mi_dia()', $v$(s.cerrada_en at time zone 'America/Havana')::date as dia$v$,
  $n$(coalesce((select d.entregado_en from public.domicilios d where d.solicitud_id = s.id), s.cerrada_en) at time zone 'America/Havana')::date as dia$n$);

-- ---------------------------------------------------------------------------------------------
-- Quien lo lleva
-- ---------------------------------------------------------------------------------------------

-- Lo que hacen todas al empezar. Deja la solicitud bloqueada: lo que llegue a la vez espera.
create function privado.domicilio_que_llevo(p_id uuid)
returns public.solicitudes
language plpgsql
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select * into sol from public.solicitudes s where s.id = p_id and s.conductor_id = yo and s.es_domicilio for update;
  if sol.id is null then
    raise exception 'No existe ese domicilio' using errcode = 'PT404';
  end if;
  if sol.estado = 'cancelada' then
    raise exception 'Ese domicilio se canceló: llama a quien lo mandó' using errcode = 'PT409', detail = 'cancelado';
  end if;
  return sol;
end;
$$;

create function public.recogido(p_id uuid, p_hace_s integer default null)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  sol public.solicitudes := privado.domicilio_que_llevo(p_id);
  momento timestamptz;
begin
  select d.recogido_en into momento from public.domicilios d where d.solicitud_id = p_id;
  if momento is not null or sol.estado <> 'asignada' then
    return momento;
  end if;
  momento := greatest(now() - make_interval(secs => greatest(p_hace_s, 0)), sol.creada_en);
  -- Como «Ya llegué»: no se puede deshacer, y desde aquí quien manda ya no puede cancelar.
  if sol.recogida_en > momento + interval '2 hours' then
    raise exception 'Aún falta mucho para la recogida: dilo cuando lo tengas' using errcode = 'check_violation', detail = 'pronto';
  end if;
  update public.domicilios d
     set recogido_en = momento, sin_codigo = (privado.valores_funcion('domicilio') ->> 'dom_sin_codigo')::boolean
   where d.solicitud_id = p_id;
  perform public.avisar('cliente', sol.cliente_id, 'viaje', p_id);
  return momento;
end;
$$;
comment on function public.recogido is
  'El conductor ya tiene lo que lleva: guarda la hora y avisa a quien lo manda. p_hace_s: segundos desde que lo tocó, si se manda después. Repetirla devuelve la misma hora.';

-- p_hace_s vacío = con internet, delante de quien recibe. Con valor = ya se entregó y se manda después: siempre se cierra.
create function public.entregar(p_id uuid, p_codigo text default null, p_motivo text default null, p_hace_s integer default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  sol public.solicitudes := privado.domicilio_que_llevo(p_id);
  d public.domicilios;
  fallos integer;
begin
  select * into d from public.domicilios x where x.solicitud_id = p_id;
  if sol.estado = 'asignada' then
    fallos := coalesce(cardinality(d.codigos_mal), 0);
    if num_nonnulls(p_codigo, p_motivo) <> 1 then
      raise exception 'Falta el código, o por qué no lo hay' using errcode = 'check_violation', detail = 'motivo';
    elsif p_codigo !~ '^[0-9]{4}$' then
      raise exception 'El código son 4 cifras' using errcode = 'check_violation', detail = 'codigo';
    elsif p_motivo not in ('no_lo_tiene', 'otra_persona', 'no_contesta') then
      raise exception 'Elige por qué no hay código' using errcode = 'check_violation', detail = 'motivo';
    end if;

    if p_codigo = d.codigo and fallos < 3 then
      d.entrega := 'entregado';
    elsif p_codigo is not null and p_hace_s is null and d.codigo is not null then
      if fallos < 3 and p_codigo <> all (coalesce(d.codigos_mal, '{}')) then
        update public.domicilios x set codigos_mal = array_append(x.codigos_mal, p_codigo) where x.solicitud_id = p_id;
        fallos := fallos + 1;
      end if;
      -- No es un error: si lo fuera, se desharía el intento apuntado.
      return jsonb_build_object('estado', 'codigo_mal', 'quedan', 3 - fallos);
    else
      -- Gastados los intentos hay que poder terminar aunque el ajuste esté apagado.
      if p_motivo is not null and p_hace_s is null and fallos < 3
         and not coalesce(d.sin_codigo, (privado.valores_funcion('domicilio') ->> 'dom_sin_codigo')::boolean) then
        raise exception 'Hace falta el código: pídeselo a quien lo mandó' using errcode = 'PT409', detail = 'sin_codigo';
      end if;
      d.entrega := 'por_aclarar';
      d.motivo := coalesce(p_motivo, 'codigo');
    end if;

    d.entregado_en := greatest(now() - make_interval(secs => greatest(p_hace_s, 0)), d.recogido_en, sol.creada_en);
    update public.domicilios x set entrega = d.entrega, motivo = d.motivo, entregado_en = d.entregado_en where x.solicitud_id = p_id;
    -- Cuándo se supo, y no cuándo se entregó: el archivo del otro teléfono pide solo lo cerrado después de lo último que tiene.
    update public.solicitudes s set estado = 'completada', cerrada_en = now() where s.id = p_id;
    perform public.avisar('cliente', sol.cliente_id, 'viaje', p_id);
  end if;
  return jsonb_build_object('estado', d.entrega, 'en', date_trunc('second', d.entregado_en));
end;
$$;
comment on function public.entregar is
  'Cierra un domicilio con el código o con el motivo de no tenerlo. Devuelve {estado, en}, con «entregado» o «por_aclarar»; o {estado: "codigo_mal", quedan} y sigue en marcha. Repetirla devuelve lo que quedó.';

-- Ni se avisa a quien lo manda ni se le enseña.
create function public.dinero_devuelto(p_id uuid, p_devuelto boolean default true, p_hace_s integer default null)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  sol public.solicitudes := privado.domicilio_que_llevo(p_id);
  momento timestamptz;
begin
  if sol.estado <> 'completada' then
    raise exception 'Primero hay que entregarlo' using errcode = 'PT409', detail = 'sin_entregar';
  end if;
  update public.domicilios d
     set devuelto_en = case when p_devuelto is not false
           then coalesce(d.devuelto_en, greatest(now() - make_interval(secs => greatest(p_hace_s, 0)), d.entregado_en)) end
   where d.solicitud_id = p_id and d.cobro is not null
  returning d.devuelto_en into momento;
  if not found then
    raise exception 'En ese domicilio no había nada que cobrar' using errcode = 'check_violation', detail = 'cobro';
  end if;
  return momento;
end;
$$;
comment on function public.dinero_devuelto is
  'El conductor apunta, solo para él, que ya dio lo que cobró; con p_devuelto falso lo deshace. Repetirla devuelve la misma hora.';

-- ---------------------------------------------------------------------------------------------
-- Cancelar y terminar
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.cancelar_solicitud(uuid)', $v$  if el_estado in ('abierta', 'asignada') then$v$,
  $n$  if el_estado = 'asignada' and exists (select 1 from public.domicilios d where d.solicitud_id = p_id and d.recogido_en is not null) then
    raise exception 'Ya lo recogió: para cambiar algo, llama al conductor' using errcode = 'PT409', detail = 'recogido';
  end if;
  if el_estado in ('abierta', 'asignada') then$n$);

select pg_temp.cambiar('public.terminar_viaje(uuid)', $v$  if sol.estado = 'asignada' then$v$,
  $n$  if sol.estado = 'asignada' and sol.es_domicilio then
    raise exception 'Un domicilio se cierra al entregarlo' using errcode = 'PT409', detail = 'domicilio';
  end if;
  if sol.estado = 'asignada' then$n$);

-- Con las dos, una llamada solo con p_id sería ambigua. La app instalada la llama igual.
drop function public.cancelar_viaje(uuid);

create function public.cancelar_viaje(p_id uuid, p_motivo text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  select * into sol from public.solicitudes s where s.id = p_id and s.conductor_id = yo for update;
  if sol.id is null then
    raise exception 'No existe ese viaje' using errcode = 'PT404';
  end if;
  if sol.estado = 'asignada' then
    if sol.es_domicilio then
      if exists (select 1 from public.domicilios d where d.solicitud_id = p_id and d.recogido_en is not null) then
        raise exception 'Ya lo recogiste: llama a quien lo mandó' using errcode = 'PT409', detail = 'recogido';
      end if;
      if (p_motivo in ('no_es_lo_que_decia', 'prohibido', 'no_puedo')) is not true then
        raise exception 'Elige por qué no lo llevas' using errcode = 'check_violation', detail = 'motivo';
      end if;
      update public.domicilios d set motivo = p_motivo where d.solicitud_id = p_id;
    end if;
    update public.solicitudes s set estado = 'cancelada', cancelada_por = 'conductor', cerrada_en = now()
    where s.id = p_id;
    perform public.avisar('cliente', sol.cliente_id, 'viaje', p_id);
  elsif sol.estado <> 'cancelada' then
    raise exception 'Ese viaje ya terminó' using errcode = 'PT409';
  end if;
end;
$$;
comment on function public.cancelar_viaje is
  'El conductor asignado cancela el viaje; un domicilio, solo antes de recogerlo y con p_motivo. Si ya estaba cancelado (por cualquiera de los dos) no hace nada.';

-- ---------------------------------------------------------------------------------------------
-- Control: lo que queda por aclarar
-- ---------------------------------------------------------------------------------------------

-- De 20 en 20, lo último primero. p_tras: el «tras» de la respuesta anterior, tal cual. De quien recibe no sale nada.
create function public.control_domicilios(p_estado text default 'por_aclarar', p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  if (p_estado in ('por_aclarar', 'aclarado')) is not true then
    raise exception 'Ese estado no existe' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'entregado_en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with pagina as materialized (
      select d.*, row_number() over (order by d.entregado_en desc, d.solicitud_id desc) as fila
      from public.domicilios d
      where d.entrega = 'por_aclarar' and (d.aclarado_en is not null) = (p_estado = 'aclarado')
        and (p_tras is null or (d.entregado_en, d.solicitud_id) < ((p_tras ->> 'entregado_en')::timestamptz, (p_tras ->> 'id')::uuid))
      order by d.entregado_en desc, d.solicitud_id desc limit 21
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'cuantos', (select count(*) from public.domicilios d where d.entrega = 'por_aclarar' and (d.aclarado_en is not null) = (p_estado = 'aclarado')),
      'filas', coalesce(jsonb_agg(jsonb_build_object(
          'id', z.solicitud_id, 'motivo', z.motivo, 'tipo', z.tipo, 'icono', z.icono, 'tamano', z.tamano, 'cobro', z.cobro, 'paga', z.paga,
          'precio', o.precio, 'moneda', o.moneda,
          'recogido_en', date_trunc('second', z.recogido_en), 'entregado_en', date_trunc('second', z.entregado_en),
          'cliente', jsonb_build_object('id', c.id, 'nombre', c.nombre, 'telefono', c.telefono),
          'conductor', case when t.id is not null then jsonb_build_object('id', t.id, 'nombre', t.nombre, 'telefono', t.telefono) end,
          'aclarado', case when z.aclarado_en is not null then
            jsonb_build_object('en', date_trunc('second', z.aclarado_en), 'por', z.aclarado_por, 'nota', z.aclarado_nota) end)
        order by z.fila) filter (where z.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('entregado_en', u.entregado_en, 'id', u.solicitud_id) from pagina u where u.fila = 20) end))
    from pagina z
    join public.solicitudes s on s.id = z.solicitud_id
    join public.perfiles c on c.id = s.cliente_id
    -- Vacíos si borró su cuenta.
    left join public.perfiles t on t.id = s.conductor_id
    left join public.ofertas o on o.id = s.oferta_aceptada_id);
end;
$$;
comment on function public.control_domicilios is
  'Solo admin: los domicilios entregados sin comprobar el código, por aclarar o ya aclarados, con el motivo y el contacto de quien manda y de quien lleva.';

create function public.control_aclarar_domicilio(p_id uuid, p_nota text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  update public.domicilios d
     set aclarado_en = now(), aclarado_por = auth.jwt() ->> 'email', aclarado_nota = nullif(btrim(p_nota), '')
   where d.solicitud_id = p_id and d.entrega = 'por_aclarar' and d.aclarado_en is null;
  if not found and not exists (select 1 from public.domicilios d where d.solicitud_id = p_id and d.aclarado_en is not null) then
    raise exception 'Ese domicilio no está por aclarar' using errcode = 'PT404';
  end if;
end;
$$;
comment on function public.control_aclarar_domicilio is
  'Solo admin: lo quita de «por aclarar», con una nota de hasta 300 letras. No cambia nada para los demás. Repetirla deja lo primero que se apuntó.';

-- ---------------------------------------------------------------------------------------------
-- Borrar los datos de quien recibe
-- ---------------------------------------------------------------------------------------------

alter table privado.limpiezas drop constraint limpiezas_que_check,
  add constraint limpiezas_que_check check (que in ('viajes', 'eventos', 'domicilios'));

-- Los días son el ajuste «dom_dias_datos», leído en cada pasada. Cuentan desde que se cerró, como sea; uno que nadie cerró, desde que entra en el
-- archivo. La nota va incluida: puede decir algo de quien recibe.
create function privado.olvidar_domicilios(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  limite timestamptz := now() - make_interval(days => (privado.valores_funcion('domicilio') ->> 'dom_dias_datos')::integer);
  borrados integer;
begin
  with viejos as materialized (
    select s.id from public.domicilios d join public.solicitudes s on s.id = d.solicitud_id
    where d.recibe_nombre is not null and coalesce(s.cerrada_en, s.recogida_en + interval '12 hours') < limite
    limit p_tope
    -- El que alguien esté tocando, en la siguiente.
    for update of s skip locked
  ),
  sin_nota as (
    update public.solicitudes s set nota = null from viejos v where s.id = v.id and s.nota is not null
  )
  update public.domicilios d set recibe_nombre = null, recibe_telefono = null, codigo = null, codigos_mal = null
  from viejos v where d.solicitud_id = v.id;
  get diagnostics borrados = row_count;
  insert into privado.limpiezas (que, filas) values ('domicilios', borrados);
  return borrados;
end;
$$;
comment on function privado.olvidar_domicilios is
  'Borra nombre y teléfono de quien recibe, la nota y el código a los «dom_dias_datos» días de cerrarse. Lo demás se va con su solicitud.';

select cron.schedule('olvidar-domicilios', '4-59/5 6-7 * * *', 'select privado.olvidar_domicilios()');

-- ---------------------------------------------------------------------------------------------
-- Ya se puede entregar: la primera app que lo entiende. Sigue apagada.
-- ---------------------------------------------------------------------------------------------

update public.funciones set desde_version = '0.3.0' where clave = 'domicilio';

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se reemplazan conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.domicilio_de, privado.domicilio_que_llevo, privado.olvidar_domicilios from public, anon, authenticated;
revoke execute on function public.recogido, public.entregar, public.dinero_devuelto, public.cancelar_viaje, public.control_domicilios,
  public.control_aclarar_domicilio from public, anon;
grant execute on function public.recogido, public.entregar, public.dinero_devuelto, public.cancelar_viaje, public.control_domicilios,
  public.control_aclarar_domicilio to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
