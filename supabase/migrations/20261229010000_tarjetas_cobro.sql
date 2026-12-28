-- Varias tarjetas de cobro, cada una con su teléfono (8B6). Contrato: docs/17-ola-8.md, «1 · Pago».
--
-- La de hoy pasa a ser la primera, y es la que siguen viendo y cambiando las apps ya instaladas. Una fila es una tarjeta: cambiar de número
-- es poner otra y retirar la que había, que sigue valiendo unos días y, a quien se le enseñó, hasta que pague con ella.
-- Nada de aquí enciende el cobro. El número entero solo sale donde ya salía: mi_pago() y control_datos_cobro().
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
-- Tablas
-- ---------------------------------------------------------------------------------------------

-- Fuera de «public»: la API no la ve.
create table privado.tarjetas_cobro (
  -- Lo crea la app de control.
  id          uuid primary key,
  nombre      text not null default 'Principal' check (char_length(nombre) between 2 and 40 and nombre = btrim(nombre)),
  banco       text check (char_length(banco) between 2 and 40 and banco = btrim(banco)),
  numero      text check (numero ~ '^\d{16}$'),
  cifras      text,
  titular     text check (char_length(titular) between 3 and 60),
  telefono    text check (telefono ~ '^\d{8}$'),
  orden       integer not null default 1,
  retirada_en timestamptz,
  gracia_dias integer check (gracia_dias >= 0),
  creada_en   timestamptz not null default now(),
  check (numero is null or cifras is not distinct from right(numero, 4)),
  check ((retirada_en is null) = (gracia_dias is null)),
  check (retirada_en is null or cifras is not null)
);
comment on table privado.tarjetas_cobro is
  'A dónde se paga. En uso, por orden: se enseña la primera. Las retiradas pierden el número al acabar su gracia y se borran a los 5 años.';
comment on column privado.tarjetas_cobro.numero is
  'Vacío en una retirada con la gracia acabada, o si desde la app de control de antes se puso el teléfono y aún no la tarjeta.';
comment on column privado.tarjetas_cobro.cifras is 'Las 4 últimas: lo único que trae el SMS. Por eso no hay dos iguales, ni con una retirada.';
comment on column privado.tarjetas_cobro.telefono is 'El que recibe los SMS de esta tarjeta.';
comment on column privado.tarjetas_cobro.gracia_dias is 'Los que tenía al retirarla. Si el ajuste sube, se alarga; nunca se acorta.';
create unique index tarjetas_cobro_cifras on privado.tarjetas_cobro (cifras);

-- A quién se le enseñó cada una y cuándo por última vez.
create table privado.tarjetas_vistas (
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  tarjeta_id uuid not null references privado.tarjetas_cobro (id) on delete cascade,
  vista_en   timestamptz not null default now(),
  primary key (usuario_id, tarjeta_id)
);
comment on table privado.tarjetas_vistas is 'La tarjeta que mi_pago() le enseñó a cada conductor: le vale aunque se retire después.';
create index tarjetas_vistas_tarjeta on privado.tarjetas_vistas (tarjeta_id);

alter table privado.tarjetas_cobro enable row level security;
alter table privado.tarjetas_vistas enable row level security;
revoke all on privado.tarjetas_cobro, privado.tarjetas_vistas from public, anon, authenticated;

insert into privado.tarjetas_cobro (id, numero, cifras, titular, telefono)
select gen_random_uuid(), d.tarjeta, right(d.tarjeta, 4), d.titular, d.telefono
from privado.datos_cobro d where num_nonnulls(d.tarjeta, d.titular, d.telefono) > 0;

alter table privado.datos_cobro
  drop column tarjeta, drop column titular, drop column telefono,
  -- Una sola marca para toda la lista: quien decide tiene que haber visto cómo están todas.
  add column tarjetas_en timestamptz not null default clock_timestamp();
comment on column privado.datos_cobro.tarjetas_en is 'Cuándo cambió la lista de tarjetas. Hay que devolverla para cambiarla: si no coincide, otro la tocó.';

-- ---------------------------------------------------------------------------------------------
-- El ajuste, en una función sin interruptor. Los demás ajustes del pago van en la misma.
-- ---------------------------------------------------------------------------------------------

insert into public.funciones (clave, orden, nombre, que_hace, con_interruptor, encendida) values
  ('pago', 7, 'Pago', 'Cómo pagan su plan los conductores. Cuándo se empieza a cobrar se decide aparte.', false, true);
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, titulo, que_cambia) values
  ('pago', 8, 'tarjeta_gracia_dias', 'numero', 1, 60, '7', 'Días que sigue valiendo una tarjeta retirada',
   'Nunca acorta a una ya retirada.');

create function privado.alargar_gracia() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Que no se retire otra mientras tanto con los días de antes.
  perform public.turno_de_cobro();
  update privado.tarjetas_cobro t
     set gracia_dias = greatest(t.gracia_dias, (privado.valores_funcion('pago') ->> 'tarjeta_gracia_dias')::integer)
   where t.retirada_en is not null and privado.vale_hasta(t) >= (now() at time zone 'America/Havana')::date;
  return null;
end;
$$;
create trigger funciones_alargar_gracia after update of valores on public.funciones
for each row when (new.clave = 'pago' and old.valores is distinct from new.valores) execute function privado.alargar_gracia();

-- ---------------------------------------------------------------------------------------------
-- Piezas internas
-- ---------------------------------------------------------------------------------------------

-- El último día, en Cuba, en que un pago a una tarjeta retirada vale para cualquiera.
create function privado.vale_hasta(t privado.tarjetas_cobro)
returns date
language sql
stable
set search_path = ''
as $$
  select (t.retirada_en at time zone 'America/Havana')::date + t.gracia_dias;
$$;

-- La que se enseña: la primera en uso y completa. Si no hay ninguna completa, lo que haya puesto.
create function privado.tarjeta_en_uso()
returns setof privado.tarjetas_cobro
language sql
stable
set search_path = ''
as $$
  select t.* from privado.tarjetas_cobro t where t.retirada_en is null
  order by num_nulls(t.numero, t.telefono) > 0, t.orden, t.creada_en, t.id limit 1;
$$;

-- ¿Vale un pago a la tarjeta acabada en esas cifras? Las que están en uso, siempre. Una retirada, hasta que acaba su gracia; y a quien se le
-- enseñó, también después, hasta que haga otro pago con ella más tarde: para el siguiente tiene que volver a mirar.
create function privado.tarjeta_vale(p_cifras text, p_fecha date, p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from privado.tarjetas_cobro t
    where t.cifras = p_cifras and (t.retirada_en is null or p_fecha <= privado.vale_hasta(t) or exists (
      select 1 from privado.tarjetas_vistas v
      where v.tarjeta_id = t.id and v.usuario_id = p_usuario and not exists (
        select 1 from public.pagos g
        where g.usuario_id = p_usuario and g.estado = 'confirmado' and g.cuenta = p_cifras
          and g.fecha > (v.vista_en at time zone 'America/Havana')::date))));
$$;

-- Como se nombra en el historial y en los avisos: nunca el número entero.
create function privado.nombrar_tarjeta(t privado.tarjetas_cobro)
returns text
language sql
stable
set search_path = ''
as $$
  select '•••• ' || t.cifras || ' (' || concat_ws(', ', t.nombre, t.banco) || ')';
$$;

-- Apunta quién y cuándo, y avisa a los demás administradores. p_cambios: [{"clave", "antes", "despues"}], ya sin números enteros.
create function privado.apuntar_cobro(p_cambios jsonb)
returns void
language plpgsql
set search_path = ''
as $$
declare
  resumen text;
begin
  if p_cambios = '[]' then
    return;
  end if;
  insert into public.ajustes_cambios (clave, antes, despues, quien, correo)
  select 'cobro_' || (c ->> 'clave'), to_jsonb(c ->> 'antes'), to_jsonb(c ->> 'despues'), auth.uid(), auth.jwt() ->> 'email'
  from jsonb_array_elements(p_cambios) with ordinality x(c, n) order by n;
  -- Los nombres están en el historial: aquí, lo justo para saber si se esperaba.
  select string_agg(format('%s: %s → %s', case c ->> 'clave' when 'tarjeta' then 'Tarjeta' when 'telefono' then 'Teléfono'
             when 'titular' then 'Titular' else 'WhatsApp' end,
           coalesce(regexp_replace(c ->> 'antes', ' \(.*\)', ''), 'nada'), coalesce(regexp_replace(c ->> 'despues', ' \(.*\)', ''), 'nada')),
         '. ' order by n) into resumen
  from jsonb_array_elements(p_cambios) with ordinality x(c, n);
  insert into privado.novedades (usuario_id, tipo, texto)
  select u.id, 'tarjeta_cobro', left(format('%s cambió dónde se cobra. %s', coalesce(left(auth.jwt() ->> 'email', 60), 'Un administrador'), resumen), 200)
  from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin' and u.id is distinct from auth.uid();
end;
$$;

-- Al acabar cualquier cambio: con el cobro o la comprobación de números puestos, sigue habiendo a dónde pagar y a dónde escribir.
create function privado.cerrar_cambio_tarjetas(p_faltaba jsonb, p_telefono_antes text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  a public.ajustes;
  falta jsonb := public.falta_dato_cobro();
begin
  select * into a from public.ajustes;
  if a.cobro_desde is not null and falta ?| array['tarjeta', 'telefono'] and not coalesce(p_faltaba ?| array['tarjeta', 'telefono'], false)
     or a.comprobar_numero_sms and p_telefono_antes is not null
        and not exists (select 1 from privado.tarjeta_en_uso() t where t.telefono is not null) then
    raise exception 'Es la única tarjeta en uso: pon otra antes de retirarla' using errcode = 'PT409', detail = 'ultima_tarjeta';
  end if;
  update privado.datos_cobro d set tarjetas_en = greatest(clock_timestamp(), d.tarjetas_en + interval '1 microsecond') where d.unica;
  if p_faltaba is not null and falta is null then
    perform public.reponer_margen();
  end if;
end;
$$;

create function privado.retirar_tarjeta(p_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
  -- Sin número nunca se enseñó: no hay nada que siga valiendo.
  delete from privado.tarjetas_cobro t where t.id = p_id and t.cifras is null;
  update privado.tarjetas_cobro t
     set retirada_en = now(), gracia_dias = (privado.valores_funcion('pago') ->> 'tarjeta_gracia_dias')::integer
   where t.id = p_id and t.retirada_en is null;
end;
$$;

revoke execute on function privado.alargar_gracia, privado.vale_hasta, privado.tarjeta_en_uso, privado.tarjeta_vale, privado.nombrar_tarjeta,
  privado.apuntar_cobro, privado.cerrar_cambio_tarjetas, privado.retirar_tarjeta from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Las que leían la única tarjeta
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.falta_dato_cobro()', 'from privado.datos_cobro d',
  'from (select t.numero as tarjeta, t.telefono from privado.datos_cobro c left join privado.tarjeta_en_uso() t on true) d');
select pg_temp.cambiar('public.mi_numero()', '(select d.telefono from privado.datos_cobro d)', '(select d.telefono from privado.tarjeta_en_uso() d)');
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)', '(select d.telefono from privado.datos_cobro d)',
  '(select d.telefono from privado.tarjeta_en_uso() d)');
select pg_temp.cambiar('public.contrastar_pago(uuid)', 'g.cuenta is distinct from (select right(d.tarjeta, 4) from privado.datos_cobro d)',
  'not privado.tarjeta_vale(g.cuenta, g.fecha, quien)');

-- Se apunta la que se enseña, en la misma petición de siempre.
select pg_temp.cambiar('public.mi_pago(boolean)', 'ultimo public.pagos;', $n$ultimo public.pagos;
  la_tarjeta privado.tarjetas_cobro;$n$);
select pg_temp.cambiar('public.mi_pago(boolean)', 'return jsonb_strip_nulls(jsonb_build_object(', $n$if (le_toca and not revisando or p_pagar) and s.vence is not null
     and l.causa is distinct from 'bloqueado' and public.falta_dato_cobro() is null then
    select * into la_tarjeta from privado.tarjeta_en_uso();
    insert into privado.tarjetas_vistas (usuario_id, tarjeta_id) values (yo, la_tarjeta.id)
    on conflict (usuario_id, tarjeta_id) do update set vista_en = now();
  end if;

  return jsonb_strip_nulls(jsonb_build_object($n$);
select pg_temp.cambiar('public.mi_pago(boolean)',
  $v$(select nullif(jsonb_strip_nulls(jsonb_build_object('tarjeta', d.tarjeta, 'titular', d.titular, 'telefono', d.telefono)), '{}')
              from privado.datos_cobro d
              where (le_toca and not revisando or p_pagar) and s.vence is not null and l.causa is distinct from 'bloqueado'
                and public.falta_dato_cobro() is null)$v$,
  $n$case when la_tarjeta.id is not null
      then jsonb_build_object('tarjeta', la_tarjeta.numero, 'titular', la_tarjeta.titular, 'telefono', la_tarjeta.telefono) end$n$);

select pg_temp.cambiar('public.olvidar_pagos()', 'perform public.turno_de_cobro();', $n$perform public.turno_de_cobro();
  -- De una retirada, acabada la gracia, quedan nombre, banco y 4 cifras; a los 5 años, nada.
  update privado.tarjetas_cobro t set numero = null, titular = null, telefono = null
  where t.retirada_en is not null and num_nonnulls(t.numero, t.titular, t.telefono) > 0
    and privado.vale_hasta(t) < (now() at time zone 'America/Havana')::date;
  delete from privado.tarjetas_cobro t where t.retirada_en < now() - interval '5 years';$n$);

-- ---------------------------------------------------------------------------------------------
-- La app de control de antes: una sola tarjeta, la primera
-- ---------------------------------------------------------------------------------------------

-- Mismos datos, respuestas y errores. Lo que cambia por dentro: la tarjeta que se cambia no se pierde, se retira con su gracia.
create or replace function public.control_datos_cobro(p_cambios jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  d privado.datos_cobro;
  t privado.tarjetas_cobro;
  otra privado.tarjetas_cobro;
  viejos jsonb;
  nuevos jsonb;
  faltaba jsonb;
  num text;
  tit text;
  tel text;
  wa text;
  destino uuid;
begin
  perform public.solo_admin();
  if p_cambios is not null then
    if jsonb_typeof(p_cambios) <> 'object' or exists (
      select 1 from jsonb_object_keys(p_cambios) k where k <> all (array['tarjeta', 'titular', 'telefono', 'whatsapp'])) then
      raise exception 'Hay un dato desconocido' using errcode = 'invalid_parameter_value';
    end if;
    perform public.turno_de_cobro();
    faltaba := public.falta_dato_cobro();
    select * into d from privado.datos_cobro x where x.unica for update;
    select * into t from privado.tarjeta_en_uso();
    viejos := jsonb_build_object('tarjeta', t.numero, 'titular', t.titular, 'telefono', t.telefono, 'whatsapp', d.whatsapp);
    nuevos := viejos || p_cambios;
    num := nullif(regexp_replace(nuevos ->> 'tarjeta', '[ -]', '', 'g'), '');
    tit := nullif(btrim(nuevos ->> 'titular'), '');
    tel := nullif(public.telefono_normal(nuevos ->> 'telefono'), '');
    wa := nullif(regexp_replace(public.telefono_normal(nuevos ->> 'whatsapp'), '^(\d{8})$', '53\1'), '');
    if t.telefono is not null and tel is null and (select a.comprobar_numero_sms from public.ajustes a) then
      raise exception 'A ese teléfono llegan los SMS para comprobar números: se puede cambiar pero no quitar' using errcode = 'PT409';
    end if;
    if (t.numero is not null and num is null or t.telefono is not null and tel is null)
       and (select a.cobro_desde is not null from public.ajustes a) then
      raise exception 'Con fecha de cobro puesta, la tarjeta y el teléfono se pueden cambiar pero no quitar' using errcode = 'PT409';
    end if;
    update privado.datos_cobro x set whatsapp = wa where x.unica;

    if (num, tit, tel) is distinct from (t.numero, t.titular, t.telefono) then
      select * into otra from privado.tarjetas_cobro x where x.cifras = right(num, 4) and x.id is distinct from t.id;
      if otra.numero <> num then
        raise exception 'Ya hay una tarjeta con esas 4 últimas cifras, y el SMS no trae más: no se sabría a cuál pagaron'
          using errcode = 'PT409', detail = 'mismas_cifras';
      end if;
      if otra.id is not null then
        -- Vuelve una que ya estuvo, o pasa delante otra que ya estaba: esa conserva lo suyo.
        if otra.retirada_en is null then
          tit := case when p_cambios ? 'titular' then tit else otra.titular end;
          tel := case when p_cambios ? 'telefono' then tel else otra.telefono end;
        end if;
        destino := otra.id;
      elsif t.id is null or num is not null and t.cifras is not null and right(num, 4) <> t.cifras then
        destino := gen_random_uuid();
      elsif num is null and t.numero is not null then
        -- Se quita la tarjeta. Lo demás que hubiera puesto se queda, salvo que otra pase a ser la primera.
        destino := case when num_nonnulls(tit, tel) > 0 and not exists (
          select 1 from privado.tarjetas_cobro x where x.retirada_en is null and x.id <> t.id) then gen_random_uuid() end;
      else
        destino := t.id;
      end if;
      if destino is distinct from t.id and t.id is not null then
        perform privado.retirar_tarjeta(t.id);
      end if;
      if destino is not null then
        insert into privado.tarjetas_cobro as x (id, nombre, numero, cifras, titular, telefono, orden)
        values (destino, coalesce(t.nombre, 'Principal'), num, right(num, 4), tit, tel, coalesce(t.orden, 1))
        on conflict (id) do update set numero = excluded.numero, cifras = excluded.cifras, titular = excluded.titular,
          telefono = excluded.telefono, orden = excluded.orden, retirada_en = null, gracia_dias = null;
      end if;
      perform privado.cerrar_cambio_tarjetas(faltaba, t.telefono);
    end if;

    perform privado.apuntar_cobro((
      select coalesce(jsonb_agg(jsonb_build_object('clave', n.key, 'antes', privado.tapar(n.key, viejos ->> n.key), 'despues',
               to_jsonb((privado.tapar(n.key, n.value) #>> '{}')
                 || case when n.key = 'tarjeta' and right(t.numero, 4) = right(num, 4) then ', con el número corregido' else '' end)) order by n.orden), '[]')
      from (values (1, 'tarjeta', num), (2, 'telefono', tel), (3, 'titular', tit), (4, 'whatsapp', wa)) n(orden, key, value)
      where n.value is distinct from viejos ->> n.key));
  end if;
  return (select jsonb_strip_nulls(jsonb_build_object('tarjeta', x.numero, 'titular', x.titular, 'telefono', x.telefono, 'whatsapp', c.whatsapp))
          from privado.datos_cobro c left join privado.tarjeta_en_uso() x on true);
end;
$$;
comment on function public.control_datos_cobro is
  'Solo admin: la tarjeta que se enseña, su titular, su teléfono y el WhatsApp; con p_cambios, los cambia. La usa la app de control de antes: para varias, control_tarjetas().';

-- ---------------------------------------------------------------------------------------------
-- La app de control nueva
-- ---------------------------------------------------------------------------------------------

create function public.control_tarjetas()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  return (
    select jsonb_build_object(
      'cambiada_en', d.tarjetas_en,
      'gracia_dias', (privado.valores_funcion('pago') -> 'tarjeta_gracia_dias'),
      'tarjetas', (
        select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
            'id', t.id, 'nombre', t.nombre, 'banco', t.banco, 'cifras', t.cifras, 'titular', t.titular, 'telefono', t.telefono,
            'activa', t.retirada_en is null,
            'primera', case when t.id = (select e.id from privado.tarjeta_en_uso() e) and num_nulls(t.numero, t.telefono) = 0 then true end,
            -- Le falta el número o el teléfono: no se enseña a nadie.
            'incompleta', case when t.retirada_en is null and num_nulls(t.numero, t.telefono) > 0 then true end,
            'retirada_en', date_trunc('second', t.retirada_en), 'vale_hasta', privado.vale_hasta(t)))
          order by t.retirada_en is not null, t.retirada_en desc, t.orden, t.creada_en, t.id), '[]')
        from privado.tarjetas_cobro t),
      'cambios', (
        select coalesce(jsonb_agg(to_jsonb(c) - 'quien' - 'id' order by c.id desc), '[]')
        from (select * from public.ajustes_cambios x where x.clave in ('cobro_tarjeta', 'cobro_titular', 'cobro_telefono', 'cobro_whatsapp')
              order by x.id desc limit 20) c))
    from privado.datos_cobro d where d.unica);
end;
$$;
comment on function public.control_tarjetas is
  'Solo admin: las tarjetas de cobro, primero las que están en uso y por su orden, y los 20 últimos cambios. De cada número, las 4 últimas cifras.';

-- Crea una tarjeta, la cambia, la retira («activa»: false) o la vuelve a poner. p_cambiada_en: la de control_tarjetas(), tal cual.
-- p_datos: solo lo que cambia de nombre, banco, numero, titular, telefono y activa. p_en_lugar_de: la que se retira en el mismo momento,
-- y esta ocupa su sitio: así se cambia de número.
create function public.control_guardar_tarjeta(p_id uuid, p_cambiada_en timestamptz, p_datos jsonb, p_en_lugar_de uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  vieja privado.tarjetas_cobro;
  nueva privado.tarjetas_cobro;
  -- Con qué se compara en el historial: ella misma antes, o la que se retira.
  antes privado.tarjetas_cobro;
  quitada privado.tarjetas_cobro;
  otra privado.tarjetas_cobro;
  existia boolean;
  activa boolean;
  estaba_activa boolean;
  faltaba jsonb;
  telefono_antes text;
  cambios jsonb := '[]';
begin
  perform public.solo_admin();
  if p_id is null or p_id = p_en_lugar_de or jsonb_typeof(p_datos) is distinct from 'object' or exists (
    select 1 from jsonb_each(p_datos) e
    where e.key <> all (array['nombre', 'banco', 'numero', 'titular', 'telefono', 'activa'])
       or jsonb_typeof(e.value) <> all (case when e.key = 'activa' then array['boolean'] else array['string', 'null'] end)) then
    raise exception 'Esa tarjeta no se entiende' using errcode = 'invalid_parameter_value';
  end if;
  perform public.turno_de_cobro();
  select * into vieja from privado.tarjetas_cobro x where x.id = p_id;
  existia := found;
  estaba_activa := existia and vieja.retirada_en is null;
  nueva := jsonb_populate_record(vieja, (p_datos - 'activa') || jsonb_build_object('id', p_id));
  nueva.nombre := nullif(btrim(nueva.nombre), '');
  nueva.banco := nullif(btrim(nueva.banco), '');
  nueva.titular := nullif(btrim(nueva.titular), '');
  nueva.numero := nullif(regexp_replace(nueva.numero, '[ -]', '', 'g'), '');
  nueva.cifras := coalesce(right(nueva.numero, 4), vieja.cifras);
  nueva.telefono := nullif(public.telefono_normal(nueva.telefono), '');
  activa := coalesce((p_datos ->> 'activa')::boolean, estaba_activa or not existia);
  if p_en_lugar_de is not null then
    select * into quitada from privado.tarjetas_cobro x where x.id = p_en_lugar_de;
  end if;

  -- Ya está como se pide: se cortó la respuesta y se repite, o no se cambió nada.
  if existia and to_jsonb(nueva) = to_jsonb(vieja) and activa = estaba_activa and (p_en_lugar_de is null or quitada.id is null or quitada.retirada_en is not null) then
    return public.control_tarjetas();
  end if;
  if (select d.tarjetas_en from privado.datos_cobro d where d.unica) is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;

  if p_en_lugar_de is not null and (quitada.id is null or quitada.retirada_en is not null or not activa) then
    raise exception 'Solo se puede ocupar el sitio de una tarjeta en uso' using errcode = 'invalid_parameter_value', detail = 'en_lugar_de';
  end if;
  if not activa then
    if not estaba_activa then
      raise exception 'Una tarjeta retirada no se cambia: ponla antes en uso' using errcode = 'PT409', detail = 'retirada';
    end if;
    -- Al retirarla se queda como estaba: es la que vieron.
    nueva := vieja;
  else
    if nueva.numero is null or nueva.numero !~ '^\d{16}$' then
      raise exception 'El número de la tarjeta tiene 16 cifras' using errcode = 'invalid_parameter_value', detail = 'numero';
    elsif nueva.telefono is null or nueva.telefono !~ '^\d{8}$' then
      raise exception 'Falta el teléfono que recibe los SMS de esa tarjeta: 8 cifras' using errcode = 'invalid_parameter_value', detail = 'telefono';
    elsif nueva.nombre is null or char_length(nueva.nombre) not between 2 and 40 then
      raise exception 'El nombre lleva entre 2 y 40 letras' using errcode = 'invalid_parameter_value', detail = 'nombre';
    elsif char_length(nueva.banco) not between 2 and 40 then
      raise exception 'El banco lleva entre 2 y 40 letras' using errcode = 'invalid_parameter_value', detail = 'banco';
    elsif char_length(nueva.titular) not between 3 and 60 then
      raise exception 'El titular lleva entre 3 y 60 letras' using errcode = 'invalid_parameter_value', detail = 'titular';
    elsif regexp_replace(concat(nueva.nombre, ' ', nueva.banco, ' ', nueva.titular), '[ .-]', '', 'g') ~ '\d{8}' then
      -- Salen en el historial y en los avisos.
      raise exception 'El número va solo en su casilla: no lo escribas en el nombre, el banco ni el titular'
        using errcode = 'invalid_parameter_value', detail = 'nombre';
    end if;
    if vieja.cifras <> nueva.cifras then
      raise exception 'Una tarjeta no cambia de número: pon la nueva en su lugar' using errcode = 'PT409', detail = 'otro_numero';
    end if;
    select * into otra from privado.tarjetas_cobro x where x.cifras = nueva.cifras and x.id <> p_id;
    if found and otra.numero <> nueva.numero then
      raise exception 'Ya hay una tarjeta con esas 4 últimas cifras, y el SMS no trae más: no se sabría a cuál pagaron'
        using errcode = 'PT409', detail = 'mismas_cifras';
    elsif found then
      raise exception 'Esa tarjeta ya está en la lista%', case when otra.retirada_en is not null then ', retirada: ponla otra vez en uso' else '' end
        using errcode = 'PT409', detail = 'ya_esta';
    end if;
  end if;

  faltaba := public.falta_dato_cobro();
  telefono_antes := (select x.telefono from privado.tarjeta_en_uso() x);
  if not activa then
    perform privado.retirar_tarjeta(p_id);
    cambios := case when vieja.cifras is null then '[]' else jsonb_build_array(jsonb_build_object('clave', 'tarjeta',
      'antes', privado.nombrar_tarjeta(vieja), 'despues', privado.nombrar_tarjeta(vieja) || ', retirada')) end;
  else
    if p_en_lugar_de is not null then
      perform privado.retirar_tarjeta(p_en_lugar_de);
      nueva.orden := quitada.orden;
    elsif not estaba_activa then
      nueva.orden := coalesce((select max(x.orden) from privado.tarjetas_cobro x where x.retirada_en is null), 0) + 1;
    end if;
    insert into privado.tarjetas_cobro as x (id, nombre, banco, numero, cifras, titular, telefono, orden)
    values (p_id, nueva.nombre, nueva.banco, nueva.numero, nueva.cifras, nueva.titular, nueva.telefono, nueva.orden)
    on conflict (id) do update set nombre = excluded.nombre, banco = excluded.banco, numero = excluded.numero, cifras = excluded.cifras,
      titular = excluded.titular, telefono = excluded.telefono, orden = excluded.orden, retirada_en = null, gracia_dias = null;

    antes := case when p_en_lugar_de is not null then quitada else vieja end;
    select coalesce(jsonb_agg(jsonb_build_object('clave', c.clave, 'antes', c.antes, 'despues', c.despues) order by c.n), '[]') into cambios
    from (values
      (1, 'tarjeta',
       privado.nombrar_tarjeta(antes) || case when p_en_lugar_de is null and existia and not estaba_activa then ', retirada' else '' end,
       privado.nombrar_tarjeta(nueva) || case when estaba_activa and vieja.numero <> nueva.numero then ', con el número corregido' else '' end),
      -- Al volver a ponerla, los suyos pudieron borrarse: que se vea con cuáles vuelve.
      (2, 'telefono', '•••• ' || right(antes.telefono, 4) || ' (tarjeta ' || antes.cifras || ')',
       '•••• ' || right(nueva.telefono, 4) || ' (tarjeta ' || nueva.cifras || ')'),
      (3, 'titular', antes.titular, nueva.titular)) c(n, clave, antes, despues)
    where case c.clave when 'tarjeta' then c.antes is distinct from c.despues
                       when 'telefono' then antes.telefono is distinct from nueva.telefono
                       else antes.titular is distinct from nueva.titular end;
  end if;
  perform privado.cerrar_cambio_tarjetas(faltaba, telefono_antes);
  perform privado.apuntar_cobro(cambios);
  return public.control_tarjetas();
end;
$$;
comment on function public.control_guardar_tarjeta is
  'Solo admin: pone, cambia, retira o vuelve a poner una tarjeta de cobro; con p_en_lugar_de, sustituye a otra. Repetir la misma orden no hace nada. Apunta quién y avisa a los demás administradores.';

-- p_ids: todas las que están en uso, en el orden nuevo. La primera completa es la que se enseña.
create function public.control_ordenar_tarjetas(p_cambiada_en timestamptz, p_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  ahora uuid[];
  antes text;
begin
  perform public.solo_admin();
  perform public.turno_de_cobro();
  select array_agg(t.id order by t.orden, t.creada_en, t.id), string_agg('•••• ' || t.cifras, ', ' order by t.orden, t.creada_en, t.id)
    into ahora, antes
  from privado.tarjetas_cobro t where t.retirada_en is null;
  -- Ya están así: es la misma orden repetida.
  if ahora = p_ids then
    return public.control_tarjetas();
  end if;
  if (select d.tarjetas_en from privado.datos_cobro d where d.unica) is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  if (select array_agg(x order by x) from unnest(ahora) x) is distinct from (select array_agg(x order by x) from unnest(p_ids) x) then
    raise exception 'Hacen falta todas las tarjetas en uso, una vez cada una' using errcode = 'invalid_parameter_value';
  end if;
  update privado.tarjetas_cobro t set orden = array_position(p_ids, t.id) where t.retirada_en is null;
  perform privado.cerrar_cambio_tarjetas(public.falta_dato_cobro(), null);
  perform privado.apuntar_cobro(jsonb_build_array(jsonb_build_object('clave', 'tarjeta', 'antes', 'por orden, ' || antes, 'despues', (
    select 'por orden, ' || string_agg('•••• ' || t.cifras, ', ' order by t.orden) from privado.tarjetas_cobro t where t.retirada_en is null))));
  return public.control_tarjetas();
end;
$$;
comment on function public.control_ordenar_tarjetas is
  'Solo admin: cambia el orden de las tarjetas en uso; la primera es la que se enseña. Repetir la misma orden no hace nada.';

revoke execute on function public.control_tarjetas, public.control_guardar_tarjeta, public.control_ordenar_tarjetas from public, anon;
grant execute on function public.control_tarjetas, public.control_guardar_tarjeta, public.control_ordenar_tarjetas to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
