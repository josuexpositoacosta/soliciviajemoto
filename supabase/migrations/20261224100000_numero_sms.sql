-- Comprobar que un número es del conductor: él manda desde su teléfono un SMS con un código al de quien cobra, y la app de control dice
-- al servidor desde qué número llegó (P7). Reglas y contrato: docs/15-control-cobro-y-ayuda.md, «Comprobar el número».
--
-- Con ajustes.comprobar_numero_sms apagado no cambia nada para nadie. El código no es un secreto: lo que se comprueba es que llegó desde
-- el número que esa cuenta dice tener. Por eso cada código vale para una cuenta y un número, y no hay nada que ganar adivinándolo.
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
-- Datos
-- ---------------------------------------------------------------------------------------------

-- La marca. Al cambiar de número se quita sola (abajo).
alter table privado.telefonos_desde add column comprobado_en timestamptz;

-- Qué cuenta lo comprobó por última vez. Queda aunque cambie de número o borre la cuenta: la prueba de ese número ya se dio.
alter table public.telefonos_usados
  add column comprobado_por uuid references public.perfiles (id) on delete set null,
  add column comprobado_en timestamptz;
create index telefonos_usados_comprobado_por on public.telefonos_usados (comprobado_por) where comprobado_por is not null;

alter table public.licencias add column comprobar_antes timestamptz;
comment on column public.licencias.comprobar_antes is
  'Entró con el cobro en marcha y aún no ha comprobado su número: hasta cuándo puede trabajar sin hacerlo. Vacío = no tiene que hacerlo.';

create table privado.codigos_numero (
  codigo     text primary key check (codigo ~ '^\d{8}$'),
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  telefono   text not null,
  creado_en  timestamptz not null default now(),
  caduca_en  timestamptz not null default now() + interval '7 days',
  estado     text not null default 'pendiente' check (estado in ('pendiente', 'otro_numero', 'comprobado', 'en_revision'))
);
comment on table privado.codigos_numero is 'Se borran a los 30 días.';
create index codigos_numero_usuario on privado.codigos_numero (usuario_id, creado_en desc);

-- Hasta cuándo ha leído sus mensajes el teléfono de quien cobra. Mientras no lea, nadie para por no haber comprobado su número.
create table privado.lectura_numeros (
  unica       boolean primary key default true check (unica),
  leido_hasta timestamptz
);
insert into privado.lectura_numeros default values;

alter table privado.codigos_numero enable row level security;
alter table privado.lectura_numeros enable row level security;
revoke all on privado.codigos_numero, privado.lectura_numeros from public, anon, authenticated;

alter table public.revisiones
  drop constraint revisiones_tipo_check,
  add constraint revisiones_tipo_check
    check (tipo in ('telefono_repetido', 'instalacion_repetida', 'chapa_repetida', 'telefono_sin_comprobar')),
  drop constraint revisiones_decision_check,
  -- «comprobado» la pone el servidor.
  add constraint revisiones_decision_check check (decision in ('dar_prueba', 'sin_prueba', 'visto', 'comprobado'));

select pg_temp.cambiar('public.apuntar_telefono_desde()', 'desde = now() where', 'desde = now(), comprobado_en = null where');

-- ---------------------------------------------------------------------------------------------
-- Piezas internas
-- ---------------------------------------------------------------------------------------------

-- Solo a quien entró con el cobro en marcha y sigue de prueba. A los que ya estaban, nunca. Sin «set search_path» para que se integre en
-- la consulta: se mira por cada conductor del mapa.
create function public.debe_comprobar(l public.licencias, a public.ajustes)
returns boolean
language sql
stable
as $$
  select coalesce(l.comprobar_antes is not null and a.comprobar_numero_sms and l.tipo = 'prueba'
                  and a.cobro_desde <= now() and l.conductor_desde >= a.cobro_desde, false);
$$;

create function privado.comprobado_por_otra(p_usuario uuid, p_telefono text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.telefonos_usados t
    where t.resumen = public.resumen(public.telefono_normal(p_telefono))
      and t.comprobado_en is not null and t.comprobado_por is distinct from p_usuario);
$$;

-- El número es suyo. Quien llama ya tiene el turno de cobro y el perfil bloqueado.
create function privado.dar_por_comprobado(p_usuario uuid, p_telefono text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  suyo bytea := public.resumen(p_telefono);
  repetido boolean;
begin
  -- Si antes lo comprobó otra cuenta, lo ha decidido un administrador: la marca pasa a esta.
  update privado.telefonos_desde t set comprobado_en = null
  where t.telefono = p_telefono and t.usuario_id <> p_usuario and t.comprobado_en is not null;
  update privado.telefonos_desde t set comprobado_en = now() where t.usuario_id = p_usuario and t.telefono = p_telefono;
  insert into public.telefonos_usados as t (resumen, usuario_id, comprobado_por, comprobado_en) values (suyo, p_usuario, p_usuario, now())
  on conflict (resumen) do update set comprobado_por = excluded.comprobado_por, comprobado_en = excluded.comprobado_en;
  update privado.codigos_numero c set estado = 'comprobado'
  where c.usuario_id = p_usuario and c.telefono = p_telefono and c.estado = 'en_revision';

  with cerradas as (
    update public.revisiones r set resuelta_en = now(), decision = 'comprobado'
    where r.usuario_id = p_usuario and r.resuelta_en is null
      and (r.tipo = 'telefono_sin_comprobar' or r.tipo = 'telefono_repetido' and r.resumen = suyo)
    returning r.tipo
  )
  select coalesce(bool_or(c.tipo = 'telefono_repetido'), false) into repetido from cerradas c;

  -- Lo hace el servidor, no quien mandó el lote.
  perform set_config('cobro.automatico', 'si', true);
  update public.licencias l set comprobar_antes = null where l.usuario_id = p_usuario and l.comprobar_antes is not null;
  -- Esperaba la revisión solo por el número: tiene su prueba, como si se la hubiera dado un administrador.
  update public.licencias l
     set sin_prueba = false, hasta = greatest(l.hasta, now() + make_interval(days => a.dias_prueba))
  from public.ajustes a
  where repetido and l.usuario_id = p_usuario and l.sin_prueba and l.tipo = 'prueba'
    and not exists (select 1 from public.revisiones r
                    where r.usuario_id = p_usuario and r.resuelta_en is null and r.tipo <> 'chapa_repetida');
  perform set_config('cobro.automatico', '', true);

  -- Sus pagos que solo se reconocían por un teléfono recién puesto.
  perform public.contrastar_sin_parar(g.id) from public.pagos g
  where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar') and not g.a_mano
    and g.razones && '{telefono_nuevo,telefono_de_otro}';
end;
$$;

-- Un mensaje con la forma del código. p_en: cuándo llegó al teléfono de quien cobra.
create function privado.recibir_numero(p_telefono text, p_codigo text, p_en timestamptz)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  c privado.codigos_numero;
  de_ahora text;
begin
  select * into c from privado.codigos_numero x where x.codigo = p_codigo;
  if not found then
    return 'no_coincide';
  end if;
  -- Que no cambie de número mientras tanto.
  select public.telefono_normal(p.telefono) into de_ahora from public.perfiles p
  where p.id = c.usuario_id and p.rol = 'conductor' for no key update;
  select * into c from privado.codigos_numero x where x.codigo = p_codigo for update;
  if not found then
    return 'no_coincide';
  end if;
  if c.telefono <> p_telefono then
    -- Se le dice a él, por si lo mandó desde su otra línea. Desde cuál llegó no se guarda.
    update privado.codigos_numero x set estado = 'otro_numero' where x.codigo = p_codigo and x.estado = 'pendiente';
    return 'otro_numero';
  end if;
  -- Ya se usó: repetir el mensaje no hace nada, tampoco si después cambió de número.
  if c.estado = 'comprobado' then
    return 'comprobado';
  elsif c.estado = 'en_revision' then
    return 'por_revisar';
  end if;
  if de_ahora is distinct from c.telefono or p_en > c.caduca_en then
    return 'caducado';
  end if;
  if privado.comprobado_por_otra(c.usuario_id, c.telefono) and not exists (
    select 1 from public.revisiones r
    where r.usuario_id = c.usuario_id and r.tipo = 'telefono_repetido' and r.resumen = public.resumen(c.telefono)
      and r.decision = 'dar_prueba') then
    insert into public.revisiones (usuario_id, tipo, resumen)
    values (c.usuario_id, 'telefono_repetido', public.resumen(c.telefono)) on conflict do nothing;
    update privado.codigos_numero x set estado = 'en_revision' where x.codigo = p_codigo;
    return 'por_revisar';
  end if;
  update privado.codigos_numero x set estado = 'comprobado' where x.codigo = p_codigo;
  perform privado.dar_por_comprobado(c.usuario_id, c.telefono);
  return 'comprobado';
end;
$$;

-- Apunta en «Por revisar» a quien se le acabó el plazo, quita lo que ya no toca y olvida los códigos viejos.
create function public.revisar_numeros()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from privado.codigos_numero c where c.creado_en < now() - interval '30 days';
  delete from public.revisiones r
  where r.tipo = 'telefono_sin_comprobar' and r.resuelta_en is null and not exists (
    select 1 from public.licencias l cross join public.ajustes a where l.usuario_id = r.usuario_id and public.debe_comprobar(l, a));
  insert into public.revisiones as r (usuario_id, tipo, resumen)
  select l.usuario_id, 'telefono_sin_comprobar', public.resumen(public.telefono_normal(p.telefono))
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id and p.rol = 'conductor' and p.telefono is not null
  cross join public.ajustes a
  where public.debe_comprobar(l, a) and l.comprobar_antes <= (select n.leido_hasta from privado.lectura_numeros n)
    and not exists (select 1 from public.revisiones o
                    where o.usuario_id = l.usuario_id and o.tipo = 'telefono_sin_comprobar' and o.resuelta_en is null)
  on conflict (usuario_id, tipo, resumen) do update set creada_en = now(), resuelta_en = null, resuelta_por = null, decision = null, nota = null
    where r.decision = 'comprobado';
end;
$$;
select cron.schedule('revisar-numeros', '9-59/10 * * * *', 'select public.revisar_numeros()');

revoke execute on function public.debe_comprobar, privado.comprobado_por_otra, privado.dar_por_comprobado, privado.recibir_numero,
  public.revisar_numeros from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- El conductor
-- ---------------------------------------------------------------------------------------------

create function public.mi_numero()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_telefono text;
  suyo bytea;
  antes timestamptz;
  c privado.codigos_numero;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if not (select a.comprobar_numero_sms from public.ajustes a) then
    return '{"estado": "apagado"}';
  end if;
  select public.telefono_normal(p.telefono) into el_telefono from public.perfiles p where p.id = yo and p.rol = 'conductor';
  if el_telefono is null then
    raise exception 'Solo hace falta comprobar el número de los conductores' using errcode = 'check_violation';
  end if;
  if exists (select 1 from privado.telefonos_desde t where t.usuario_id = yo and t.telefono = el_telefono and t.comprobado_en is not null) then
    return '{"estado": "comprobado"}';
  end if;
  select l.comprobar_antes into antes from public.licencias l cross join public.ajustes a
  where l.usuario_id = yo and public.debe_comprobar(l, a);

  if exists (select 1 from privado.codigos_numero x where x.usuario_id = yo and x.telefono = el_telefono and x.estado = 'en_revision') then
    suyo := public.resumen(el_telefono);
    return jsonb_strip_nulls(jsonb_build_object('antes', date_trunc('second', antes), 'estado', case when exists (
      select 1 from public.revisiones r
      where r.usuario_id = yo and r.tipo = 'telefono_repetido' and r.resumen = suyo and r.resuelta_en is null)
      then 'en_revision' else 'de_otra_cuenta' end));
  end if;
  select * into c from privado.codigos_numero x
  where x.usuario_id = yo and x.telefono = el_telefono and x.estado in ('pendiente', 'otro_numero') and x.caduca_en > now()
  order by x.creado_en desc limit 1;
  if c.codigo is null then
    return jsonb_strip_nulls(jsonb_build_object('estado', 'sin_comprobar', 'antes', date_trunc('second', antes)));
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'estado', case when c.estado = 'otro_numero' then 'otro_numero' else 'esperando' end,
    'texto', 'SVM ' || c.codigo,
    'enviar_a', (select d.telefono from privado.datos_cobro d),
    'caduca', date_trunc('second', c.caduca_en),
    'antes', date_trunc('second', antes),
    -- El teléfono de quien cobra no ha leído nada desde que se pidió: no es que su mensaje esté mal.
    'sin_leer', case when coalesce((select n.leido_hasta from privado.lectura_numeros n) < c.creado_en, true) then true end));
end;
$$;
comment on function public.mi_numero is 'El conductor: si su número está comprobado y, si pidió el código, qué mandar y a dónde. Apagado: {"estado": "apagado"}.';

create function public.pedir_codigo_numero()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  estado jsonb;
  el_telefono text;
begin
  -- De uno en uno por persona, y que no cambie de número mientras tanto.
  select public.telefono_normal(p.telefono) into el_telefono from public.perfiles p where p.id = yo for no key update;
  estado := public.mi_numero();
  if estado ->> 'estado' <> 'sin_comprobar' then
    return estado;
  end if;
  if (select count(*) from privado.codigos_numero c where c.usuario_id = yo and c.creado_en > now() - interval '1 day') >= 5 then
    raise exception 'Has pedido muchos códigos: espera a mañana o escríbenos' using errcode = 'PT409';
  end if;
  loop
    insert into privado.codigos_numero (codigo, usuario_id, telefono)
    select lpad((('x' || left(replace(gen_random_uuid()::text, '-', ''), 12))::bit(48)::bigint % 100000000)::text, 8, '0'), yo, el_telefono
    on conflict do nothing;
    exit when found;
  end loop;
  return public.mi_numero();
end;
$$;
comment on function public.pedir_codigo_numero is
  'El conductor pide el código para comprobar su número. Con uno sin caducar devuelve el mismo. 5 nuevos al día.';

-- ---------------------------------------------------------------------------------------------
-- La app de control
-- ---------------------------------------------------------------------------------------------

-- Hasta 50: {"id", "telefono", "codigo", "hace_s"}. Con cualquier otro dato se rechaza el lote entero: del mensaje no sale nada más.
-- p_al_dia: con este lote va todo lo que había en el teléfono.
create function public.control_recibir_numeros(p_lote jsonb, p_al_dia boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  x jsonb;
  tel text;
  como text;
  filas jsonb := '[]';
begin
  perform public.solo_admin();
  if not (select a.comprobar_numero_sms from public.ajustes a) then
    return '{"estado": "apagado"}';
  end if;
  if jsonb_typeof(p_lote) is distinct from 'array' or jsonb_array_length(p_lote) > 50
     or exists (select 1 from jsonb_array_elements(p_lote) e where jsonb_typeof(e) <> 'object') then
    raise exception 'El lote es una lista de hasta 50 mensajes' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lote) e, jsonb_object_keys(e) k
             where k <> all (array['id', 'telefono', 'codigo', 'hace_s'])) then
    raise exception 'Sobra algún dato: solo id, telefono, codigo y hace_s' using errcode = 'invalid_parameter_value';
  end if;

  -- De uno en uno: dos cuentas con el mismo número no se comprueban a la vez. Si se apagó mientras esperaba, nada.
  perform public.turno_de_cobro();
  if not (select a.comprobar_numero_sms from public.ajustes a) then
    return '{"estado": "apagado"}';
  end if;
  for x in select e from jsonb_array_elements(p_lote) with ordinality y(e, n) order by n loop
    tel := public.telefono_normal(x ->> 'telefono');
    como := case when coalesce(tel ~ '^\d{8,15}$' and x ->> 'codigo' ~ '^\d{8}$' and x ->> 'hace_s' ~ '^\d{1,8}$', false)
      then privado.recibir_numero(tel, x ->> 'codigo', now() - make_interval(secs => (x ->> 'hace_s')::integer)) else 'no_vale' end;
    filas := filas || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('id', x -> 'id', 'estado', como,
      'conductor', case when como in ('comprobado', 'por_revisar') then (
        select p.nombre from privado.codigos_numero c join public.perfiles p on p.id = c.usuario_id where c.codigo = x ->> 'codigo') end)));
  end loop;
  if p_al_dia then
    update privado.lectura_numeros n set leido_hasta = now() where n.unica;
  end if;
  return jsonb_build_object('filas', filas);
end;
$$;
comment on function public.control_recibir_numeros is
  'Solo admin: desde qué número llegó cada código. Repetir el envío no cambia nada. Apagado: {"estado": "apagado"}.';

revoke execute on function public.mi_numero, public.pedir_codigo_numero, public.control_recibir_numeros from public, anon;
grant execute on function public.mi_numero, public.pedir_codigo_numero, public.control_recibir_numeros to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Encender y apagar
-- ---------------------------------------------------------------------------------------------

-- Los mensajes llegan al teléfono de los datos de cobro: es el mismo que recibe los de los pagos y donde está la app de control.
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)', 'select array_agg(k) into claves from jsonb_object_keys(cambios) k',
  $n$if nuevos.comprobar_numero_sms and not viejos.comprobar_numero_sms then
    if (select d.telefono from privado.datos_cobro d) is null then
      raise exception 'Antes de comprobar números falta poner el teléfono que recibirá los SMS, en los datos de cobro'
        using errcode = 'PT409', detail = 'falta_dato_cobro';
    end if;
    -- Lo que leyó la otra vez no cuenta: nadie para hasta que vuelva a leer.
    update privado.lectura_numeros n set leido_hasta = null where n.unica;
  elsif viejos.comprobar_numero_sms and not nuevos.comprobar_numero_sms then
    -- A quien estaba en ello se le quita el plazo: si se vuelve a encender, no se queda parado de golpe.
    update public.licencias l set comprobar_antes = null where l.comprobar_antes is not null;
    perform public.revisar_numeros();
  end if;

  select array_agg(k) into claves from jsonb_object_keys(cambios) k$n$);
select pg_temp.cambiar('public.control_datos_cobro(jsonb)', 'if (viejos.tarjeta is not null and nuevos.tarjeta is null',
  $n$if viejos.telefono is not null and nuevos.telefono is null and (select a.comprobar_numero_sms from public.ajustes a) then
      raise exception 'A ese teléfono llegan los SMS para comprobar números: se puede cambiar pero no quitar' using errcode = 'PT409';
    end if;
    if (viejos.tarjeta is not null and nuevos.tarjeta is null$n$);

-- ---------------------------------------------------------------------------------------------
-- La prueba
-- ---------------------------------------------------------------------------------------------

-- Lo comprobado manda sobre quien lo escribió primero.
select pg_temp.cambiar('public.apuntar_telefono(uuid, text)', 't.usuario_id = p_usuario)',
  'case when t.comprobado_en is not null then t.comprobado_por else t.usuario_id end = p_usuario)');

-- Con la comprobación puesta y el cobro en marcha, el nuevo empieza a trabajar ya, con su prueba entera, y tiene unos días para comprobar
-- el número. También si otro lo escribió antes sin comprobarlo. El que ya comprobó otra cuenta, y el aparato repetido, siguen como estaban.
select pg_temp.cambiar('public.entrar_como_conductor(uuid)', 'repetido boolean;', $n$repetido boolean;
  comprobar timestamptz;$n$);
select pg_temp.cambiar('public.entrar_como_conductor(uuid)', 'repetido := public.apuntar_telefono(p_usuario, el_telefono);',
  $n$repetido := public.apuntar_telefono(p_usuario, el_telefono);
  select now() + make_interval(days => a.dias_margen) into comprobar from public.ajustes a
  where a.comprobar_numero_sms and a.cobro_desde <= now() and lic.tipo = 'prueba'
    and not privado.comprobado_por_otra(p_usuario, el_telefono);
  repetido := repetido and comprobar is null;$n$);
select pg_temp.cambiar('public.entrar_como_conductor(uuid)', 'sin_prueba = repetido,',
  $n$sin_prueba = repetido,
         comprobar_antes = case when not repetido then comprobar end,$n$);

-- Como en 20261224010000, y además, con la comprobación puesta, el número nuevo se comprueba. Cambiarlo otra vez no da más días.
create or replace function public.al_ser_conductor() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  repetido boolean;
begin
  perform public.entrar_como_conductor(new.id);
  if tg_op = 'UPDATE' and new.telefono is distinct from old.telefono then
    repetido := public.apuntar_telefono(new.id, new.telefono);
    if (select a.comprobar_numero_sms from public.ajustes a) and not privado.comprobado_por_otra(new.id, new.telefono) then
      update public.licencias l
         set comprobar_antes = now() + make_interval(days => a.dias_margen)
      from public.ajustes a
      where l.usuario_id = new.id and l.tipo = 'prueba' and not l.sin_prueba and l.comprobar_antes is null
        and a.cobro_desde <= now() and l.conductor_desde >= a.cobro_desde
        and public.telefono_normal(new.telefono) is distinct from public.telefono_normal(old.telefono)
        and not exists (
          select 1 from public.revisiones r
          where r.usuario_id = new.id and r.decision = 'dar_prueba'
            and r.resumen = public.resumen(public.telefono_normal(new.telefono)));
    elsif repetido then
      update public.licencias l
         set sin_prueba = true, hasta = greatest(now(), l.desde + interval '1 second'), comprobar_antes = null
      from public.ajustes a
      where l.usuario_id = new.id and l.tipo = 'prueba' and not l.sin_prueba
        and a.cobro_desde <= now() and l.conductor_desde >= a.cobro_desde
        -- Lo que ya decidió un administrador se queda.
        and not exists (
          select 1 from public.revisiones r
          where r.usuario_id = new.id and r.decision = 'dar_prueba'
            and r.resumen = public.resumen(public.telefono_normal(new.telefono)));
    end if;
  end if;
  return null;
end;
$$;

-- Se acabó el plazo y el teléfono de quien cobra ya ha leído sus mensajes después: en pausa hasta que lo compruebe o pague.
select pg_temp.cambiar('public.situacion_licencia(uuid)', $v$when p.rol = 'conductor' and a.cobro_desde <= now() and z.pausa <= now() then$v$,
  $n$when p.rol = 'conductor' and public.debe_comprobar(l, a)
                and l.comprobar_antes <= (select n.leido_hasta from privado.lectura_numeros n) then 'numero_sin_comprobar'
           when p.rol = 'conductor' and a.cobro_desde <= now() and z.pausa <= now() then$n$);
select pg_temp.cambiar('public.verificar_licencia(text)', $v$when s.causa = 'version' then$v$,
  $n$when s.causa = 'numero_sin_comprobar' then 'Falta comprobar que tu número es tuyo: manda el SMS con tu código o escríbenos'
         when s.causa = 'version' then$n$);

-- Al abrir, solo al conductor que no lo ha comprobado y solo con el ajuste encendido.
select pg_temp.cambiar('public.abrir_app(text, text, text)', $v$'permisos', public.mis_permisos());$v$,
  $n$'permisos', public.mis_permisos(),
      'numero', (select jsonb_build_object('estado', n -> 'estado', 'antes', n -> 'antes') from public.mi_numero() n
                 where n ->> 'estado' not in ('apagado', 'comprobado')));$n$);

-- ---------------------------------------------------------------------------------------------
-- «Por revisar» y la ficha
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.control_por_revisar(integer, integer)', 't.resumen = r.resumen and t.usuario_id = o.id',
  't.resumen = r.resumen and o.id in (t.usuario_id, t.comprobado_por)');
select pg_temp.cambiar('public.control_resolver_revision(uuid, text, text)', 'select * into rev from public.revisiones r where r.id = p_id for update;',
  $n$perform public.turno_de_cobro();
  select * into rev from public.revisiones r where r.id = p_id for update;$n$);
select pg_temp.cambiar('public.control_resolver_revision(uuid, text, text)', $v$if p_decision = 'dar_prueba' then$v$,
  $n$-- Lo que decide un administrador vale más que el plazo para comprobar el número.
  if p_decision = 'sin_prueba' then
    update public.licencias l
       set sin_prueba = true, hasta = greatest(now(), l.desde + interval '1 second'), comprobar_antes = null
    from public.ajustes a
    where l.usuario_id = rev.usuario_id and public.debe_comprobar(l, a);
  elsif p_decision = 'dar_prueba' then
    update public.licencias l set comprobar_antes = null where l.usuario_id = rev.usuario_id and l.comprobar_antes is not null;
    -- Mandó el SMS desde un número que antes comprobó otra cuenta: ahora es suyo.
    perform privado.dar_por_comprobado(p.id, public.telefono_normal(p.telefono)) from public.perfiles p
    where p.id = rev.usuario_id and exists (
      select 1 from privado.codigos_numero c
      where c.usuario_id = p.id and c.telefono = public.telefono_normal(p.telefono) and c.estado = 'en_revision');
  end if;

  if p_decision = 'dar_prueba' then$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$f ->> 'causa' not in ('sin_pagar', $v$,
  $n$f ->> 'causa' not in ('sin_pagar', 'numero_sin_comprobar', $n$);
select pg_temp.cambiar('public.control_ficha(uuid)', $v$'telefono', p.telefono, 'ciudad', p.ciudad,$v$,
  $n$'telefono', p.telefono, 'ciudad', p.ciudad,
      'numero_comprobado', (select true from privado.telefonos_desde t cross join public.ajustes a
                            where t.usuario_id = p.id and t.comprobado_en is not null and a.comprobar_numero_sms and p.rol = 'conductor'),$n$);

-- ---------------------------------------------------------------------------------------------
-- Los pagos
-- ---------------------------------------------------------------------------------------------

-- Un número comprobado no es «nuevo» ni «de otro» que solo lo escribió.
select pg_temp.cambiar('public.contrastar_pago(uuid)', 't.resumen = public.resumen(g.telefono) and t.usuario_id <> quien',
  $n$t.resumen = public.resumen(g.telefono)
      and case when a.comprobar_numero_sms and t.comprobado_en is not null then t.comprobado_por else t.usuario_id end <> quien$n$);
select pg_temp.cambiar('public.contrastar_pago(uuid)', $v$and t.desde <= g.recibido_en - interval '30 days')$v$,
  $n$and (t.desde <= g.recibido_en - interval '30 days' or a.comprobar_numero_sms and t.comprobado_en is not null))$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
