-- Los pasos para pagar en cada banco, que se cambian desde control (L10). Formato: docs/18-pago-directo.md, «Formato de los pasos por banco».
--
-- Viajan en mi_pago() solo si la app los pide (p_pasos) y cambiaron. Quien no lo manda, que son las apps ya instaladas, recibe lo de siempre.
-- Aquí nunca van la tarjeta, el importe ni el móvil: los pone la app con los datos del pago.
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
-- La tabla
-- ---------------------------------------------------------------------------------------------

create table privado.pasos_banco (
  banco       text primary key check (banco in ('BPA', 'BANDEC', 'METROPOLITANO', 'OTRO')),
  nombre      text not null,
  orden       integer not null,
  fabrica     jsonb not null,
  pasos       jsonb,
  cambiada_en timestamptz not null default clock_timestamp()
);
comment on table privado.pasos_banco is 'Los pasos para pagar en cada banco. Solo se cambian con control_guardar_pasos_banco().';
comment on column privado.pasos_banco.pasos is 'Lo que puso un administrador. Vacío = los de fábrica.';
alter table privado.pasos_banco enable row level security;
revoke all on privado.pasos_banco from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Qué se admite
-- ---------------------------------------------------------------------------------------------

-- Falla con 22023 y, en el detalle, dónde: «3.titulo» (el paso 3) o «pasos» (la lista).
create function privado.comprobar_pasos(p_pasos jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  p jsonb;
  n integer := 0;
  clase text;
  c record;
  fallo text;
  campos text[] := '{}';
begin
  if jsonb_typeof(p_pasos) is distinct from 'array' then
    raise exception 'Los pasos tienen que ser una lista' using errcode = 'invalid_parameter_value', detail = 'pasos';
  elsif jsonb_array_length(p_pasos) not between 1 and 12 then
    raise exception 'Tiene que haber entre 1 y 12 pasos' using errcode = 'invalid_parameter_value', detail = 'pasos';
  end if;
  for p in select x from jsonb_array_elements(p_pasos) with ordinality y(x, i) order by i loop
    n := n + 1;
    if jsonb_typeof(p) <> 'object' then
      raise exception 'El paso % no se entiende', n using errcode = 'invalid_parameter_value', detail = 'pasos';
    end if;
    clase := p ->> 'tipo';
    if clase is null or clase not in ('ir', 'entrar', 'operacion', 'dato', 'elegir', 'revisar') then
      raise exception 'Paso %: elige qué tipo de paso es', n using errcode = 'invalid_parameter_value', detail = n || '.tipo';
    elsif (clase = 'revisar') <> (n = jsonb_array_length(p_pasos)) then
      raise exception 'El último paso, y solo ese, es el de revisar' using errcode = 'invalid_parameter_value', detail = n || '.tipo';
    end if;
    select k into fallo from jsonb_object_keys(p) k
    where k <> all (array['tipo', 'titulo', 'detalle', 'rotulo', 'marcar'] || case clase when 'dato' then array['campo'] when 'elegir' then array['valor'] else '{}' end)
    order by k limit 1;
    if found then
      raise exception 'Paso %: «%» no va en este tipo de paso', n, fallo using errcode = 'invalid_parameter_value', detail = n || '.' || fallo;
    end if;
    if clase = 'dato' then
      if coalesce(p ->> 'campo', '') not in ('tarjeta', 'monto', 'movil') or p ->> 'campo' = any (campos) then
        raise exception 'Paso %: el dato es la tarjeta, el monto o el móvil, y cada uno va una sola vez', n
          using errcode = 'invalid_parameter_value', detail = n || '.campo';
      end if;
      campos := campos || (p ->> 'campo');
    end if;
    for c in select * from (values ('titulo', 60, true), ('detalle', 100, false), ('rotulo', 60, clase in ('dato', 'elegir')),
                                   ('valor', 40, clase = 'elegir'), ('marcar', 80, false)) v(clave, letras, hace_falta) loop
      continue when not p ? c.clave and not c.hace_falta;
      fallo := case
        when not p ? c.clave then 'falta'
        when privado.fallo_de_texto(p -> c.clave, 1, c.letras, null) is not null then privado.fallo_de_texto(p -> c.clave, 1, c.letras, null)
        when p ->> c.clave ~ '[*#]' then 'los códigos no se escriben aquí: van en la aplicación'
        -- También con espacios, puntos o guiones por medio.
        when p ->> c.clave ~ '\d(?:[^[:alnum:]]*\d){5}' then 'no escribas tarjetas ni teléfonos: la aplicación los pone sola' end;
      if fallo is not null then
        raise exception 'Paso %, %: %', n, case c.clave when 'titulo' then 'título' when 'rotulo' then 'rótulo' when 'marcar' then 'casilla' else c.clave end, fallo
          using errcode = 'invalid_parameter_value', detail = n || '.' || c.clave;
      end if;
    end loop;
  end loop;
  if not campos @> array['tarjeta', 'monto'] then
    raise exception 'Hacen falta el paso de la tarjeta y el del monto' using errcode = 'invalid_parameter_value', detail = 'pasos';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Los de fábrica: docs/diseno/pago-directo.lienzo.json, aprobado por Josué el 31-12-2026
-- ---------------------------------------------------------------------------------------------

insert into privado.pasos_banco (orden, banco, nombre, fabrica)
select b.orden, b.banco, b.nombre, jsonb_path_query_array(jsonb_build_array(
    jsonb_build_object('tipo', 'ir', 'titulo', 'Menú → Bancos → ' || b.en_menu, 'detalle', 'No es «Monedero MiTransfer»'),
    jsonb_build_object('tipo', 'entrar', 'titulo', 'Autentícate', 'detalle', 'Con la línea de tu banco'),
    jsonb_build_object('tipo', 'operacion', 'titulo', b.operacion, 'detalle', b.donde),
    jsonb_build_object('tipo', 'dato', 'campo', 'tarjeta', 'titulo', 'Pega la tarjeta', 'rotulo', 'Tarjeta'),
    jsonb_build_object('tipo', 'dato', 'campo', 'monto', 'titulo', 'Pega el monto', 'rotulo', b.monto),
    case when b.elegir is not null then
      jsonb_build_object('tipo', 'elegir', 'titulo', b.elegir, 'detalle', b.elegir_donde, 'rotulo', b.cuenta, 'valor', b.valor) end,
    jsonb_build_object('tipo', 'dato', 'campo', 'movil', 'titulo', 'Pega el móvil', 'rotulo', 'Móvil a confirmar',
      'marcar', 'El destinatario recibe mi número de móvil'),
    jsonb_build_object('tipo', 'revisar', 'titulo', 'Mira bien y acepta', 'rotulo', 'Mira esto y toca «Aceptar»')), '$[*] ? (@ != null)')
from (values
  (1, 'BPA', 'BPA', 'BPA', 'Toca «Transferencia»', 'Está en Operaciones', 'Monto',
   'Elige CUP y tu cuenta', 'Moneda y Tipo de cuenta a operar', 'Moneda y Tipo de cuenta a operar', 'CUP y la tuya'),
  (2, 'BANDEC', 'BANDEC', 'BANDEC', 'Toca «Transferencia»', 'Está en Operaciones', 'Indique el monto a transferir',
   'Elige tu cuenta', 'Toca «Tipo de cuenta a operar»', 'Tipo de cuenta a operar', 'la tuya'),
  (3, 'METROPOLITANO', 'Metropolitano', 'Metropolitano', 'Toca «Transferir Efectivo»', 'Está en Operaciones', 'Monto',
   'Elige CUP y tu cuenta', 'En Moneda y Tipo de cuenta', 'Moneda y Tipo de cuenta', 'CUP y la tuya'),
  (4, 'OTRO', 'Otro', 'tu banco', 'Busca «Transferir»', 'En las operaciones de tu banco', 'Monto', null, null, null, null)
) b(orden, banco, nombre, en_menu, operacion, donde, monto, elegir, elegir_donde, cuenta, valor);

do $$ begin perform privado.comprobar_pasos(b.fabrica) from privado.pasos_banco b; end $$;

-- ---------------------------------------------------------------------------------------------
-- La app de viajes
-- ---------------------------------------------------------------------------------------------

-- La versión sale del propio contenido, como en domicilio_listas().
create function privado.pasos_al_telefono(p_tiene text)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object('v', x.v, 'bancos', x.bancos)
  from (select y.bancos, left(md5(y.bancos::text), 8) as v
        from (select jsonb_agg(jsonb_build_object('banco', b.banco, 'nombre', b.nombre, 'pasos', coalesce(b.pasos, b.fabrica)) order by b.orden) as bancos
              from privado.pasos_banco b) y) x
  where x.v <> p_tiene;
$$;
comment on function privado.pasos_al_telefono is 'Los pasos de los cuatro bancos con su versión «v». Vacío si el teléfono ya tiene esa versión.';

-- La de dos datos se quita: con las dos, la API no sabría a cuál llama una app instalada.
select pg_temp.cambiar('public.mi_pago(boolean, uuid)', 'p_id uuid DEFAULT NULL::uuid)', 'p_id uuid DEFAULT NULL::uuid, p_pasos text DEFAULT NULL::text)');
drop function public.mi_pago(boolean, uuid);
select pg_temp.cambiar('public.mi_pago(boolean, uuid, text)', $v$'whatsapp', $v$, $n$'pasos', case when la_tarjeta.id is not null then privado.pasos_al_telefono(p_pasos) end,
    'whatsapp', $n$);
comment on function public.mi_pago is
  'El conductor, al abrir su pantalla de pago: qué debe, cómo pagarlo, cómo va lo que pagó y sus 6 últimos pagos. Con p_id, apunta que empezó a pagar. Con p_pasos (la «v» que tiene, o 0), los pasos de cada banco si cambiaron, cuando también salen los datos de cobro.';
revoke execute on function public.mi_pago from public, anon;
grant execute on function public.mi_pago to authenticated;

-- ---------------------------------------------------------------------------------------------
-- La app de control
-- ---------------------------------------------------------------------------------------------

create function public.control_pasos_banco()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  return jsonb_build_object(
    'bancos', (
      select jsonb_agg(jsonb_build_object('banco', b.banco, 'nombre', b.nombre, 'pasos', coalesce(b.pasos, b.fabrica),
               'de_fabrica', b.pasos is null, 'cambiada_en', b.cambiada_en) order by b.orden)
      from privado.pasos_banco b),
    'cambios', (
      select coalesce(jsonb_agg(to_jsonb(c) - 'quien' - 'id' order by c.id desc), '[]')
      from (select * from public.ajustes_cambios x where x.clave in ('pasos_bpa', 'pasos_bandec', 'pasos_metropolitano', 'pasos_otro')
            order by x.id desc limit 20) c));
end;
$$;
comment on function public.control_pasos_banco is 'Solo admin: los pasos para pagar en cada banco y sus 20 últimos cambios, con quién y cuándo.';

-- p_cambiada_en: la de ese banco en control_pasos_banco(), tal cual. p_pasos: la lista entera; null = volver a los de fábrica.
create function public.control_guardar_pasos_banco(p_banco text, p_cambiada_en timestamptz, p_pasos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  b privado.pasos_banco;
  viejos jsonb;
  nuevos jsonb;
begin
  perform public.solo_admin();
  -- De uno en uno: dos administradores a la vez no se pisan.
  select * into b from privado.pasos_banco x where x.banco = p_banco for update;
  if not found then
    raise exception 'Ese banco no existe' using errcode = 'PT404';
  end if;
  viejos := coalesce(b.pasos, b.fabrica);
  nuevos := coalesce(nullif(p_pasos, 'null'), b.fabrica);
  if jsonb_typeof(nuevos) = 'array' then
    -- Un campo vacío es lo mismo que no mandarlo.
    nuevos := jsonb_strip_nulls(nuevos);
  end if;
  -- Ya está como se pide: se cortó la respuesta y se repite, o no se cambió nada.
  if nuevos = viejos then
    return public.control_pasos_banco();
  end if;
  if b.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  perform privado.comprobar_pasos(nuevos);

  update privado.pasos_banco x
     set pasos = nullif(nuevos, x.fabrica), cambiada_en = greatest(clock_timestamp(), x.cambiada_en + interval '1 microsecond')
   where x.banco = p_banco;
  -- En el historial, en palabras y solo los pasos que cambian.
  insert into public.ajustes_cambios (clave, antes, despues, quien, correo)
  select 'pasos_' || lower(p_banco), to_jsonb(string_agg(d.i || '. ' || privado.nombrar_paso(d.antes), E'\n' order by d.i) filter (where d.antes is not null)),
         to_jsonb(string_agg(d.i || '. ' || privado.nombrar_paso(d.despues), E'\n' order by d.i) filter (where d.despues is not null)),
         auth.uid(), auth.jwt() ->> 'email'
  from (select i, v.x as antes, n.x as despues
        from jsonb_array_elements(viejos) with ordinality v(x, i) full join jsonb_array_elements(nuevos) with ordinality n(x, i) using (i)
        where v.x is distinct from n.x) d;
  return public.control_pasos_banco();
end;
$$;
comment on function public.control_guardar_pasos_banco is
  'Solo admin: cambia los pasos de un banco, o con p_pasos vacío vuelve a los de fábrica. Repetir la misma orden no hace nada. Apunta quién y cuándo y devuelve lo mismo que control_pasos_banco().';

create function privado.nombrar_paso(p jsonb)
returns text
language sql
immutable
set search_path = ''
as $$
  select concat_ws(' · ', p ->> 'titulo', p ->> 'detalle', p ->> 'rotulo', p ->> 'valor', 'casilla «' || (p ->> 'marcar') || '»', p ->> 'campo', p ->> 'tipo');
$$;

revoke execute on function privado.comprobar_pasos, privado.pasos_al_telefono, privado.nombrar_paso from public, anon, authenticated;
revoke execute on function public.control_pasos_banco, public.control_guardar_pasos_banco from public, anon;
grant execute on function public.control_pasos_banco, public.control_guardar_pasos_banco to authenticated;
