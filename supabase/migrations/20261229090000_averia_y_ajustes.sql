-- Deshacer días por avería tarda siempre lo mismo (S-F25) y dos administradores que guardan a la vez no se pisan (S-F24).
--
-- Las apps de control ya instaladas siguen igual: lo que se comprueba es opcional. Nada de aquí enciende el cobro ni toca licencias al aplicarse.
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
-- Deshacer días por avería (S-F25)
-- ---------------------------------------------------------------------------------------------

-- Con las estadísticas de una tabla recién vaciada (páginas, pero 0 filas) todos los índices parecen costar lo mismo. Al buscar solo por
-- «orden», PostgreSQL cogía a veces plazos_usuario (usuario_id, orden) y lo recorría entero por cada conductor. Ahora se busca siempre por la
-- persona, y «orden + 0» no deja usar el índice de «orden» en su lugar: solo queda un camino, y es el corto.
select pg_temp.cambiar('privado.repasar_plazos(bigint, integer, public.tipo_licencia)', 'privado.repasar_plazos(p_orden bigint,',
  'privado.repasar_plazos(p_usuario uuid, p_orden bigint,');
drop function privado.repasar_plazos(bigint, integer, public.tipo_licencia);
select pg_temp.cambiar('privado.repasar_plazos(uuid, bigint, integer, public.tipo_licencia)', 'where x.orden = p_orden;',
  'where x.usuario_id = p_usuario and x.orden + 0 = p_orden;');
select pg_temp.cambiar('privado.repasar_plazos(uuid, bigint, integer, public.tipo_licencia)',
  'where x.usuario_id = quitado.usuario_id and x.orden > p_orden and g.tipo_antes is not null order by x.orden limit 1)',
  'where x.usuario_id = p_usuario and x.orden + 0 > p_orden and g.tipo_antes is not null order by x.orden + 0 limit 1)');
select pg_temp.cambiar('privado.repasar_plazos(uuid, bigint, integer, public.tipo_licencia)',
  'where x.usuario_id = quitado.usuario_id and x.orden > p_orden order by x.orden loop',
  'where x.usuario_id = p_usuario and x.orden + 0 > p_orden order by x.orden + 0 loop');
revoke execute on function privado.repasar_plazos from public, anon, authenticated;

select pg_temp.cambiar('public.quitar_dias(public.pagos)', 'privado.repasar_plazos(desde_orden,', 'privado.repasar_plazos(g.usuario_id, desde_orden,');
select pg_temp.cambiar('privado.plan_deshacer(uuid)', 'privado.repasar_plazos(x.orden)', 'privado.repasar_plazos(x.usuario_id, x.orden)');
select pg_temp.cambiar('public.control_deshacer_dias(uuid, text)',
  'select x.orden as quitado, y.* from privado.plazos x cross join lateral privado.repasar_plazos(x.orden) y',
  'select x.usuario_id, x.orden as quitado, y.* from privado.plazos x cross join lateral privado.repasar_plazos(x.usuario_id, x.orden) y');
select pg_temp.cambiar('public.control_deshacer_dias(uuid, text)', 'delete from privado.plazos x where x.orden = r.quitado;',
  'delete from privado.plazos x where x.usuario_id = r.usuario_id and x.orden + 0 = r.quitado;');
select pg_temp.cambiar('public.control_deshacer_dias(uuid, text)', 'guardado = r.n_guardado where x.orden = r.n_orden;',
  'guardado = r.n_guardado
    where x.usuario_id = r.usuario_id and x.orden + 0 = r.n_orden;');

-- ---------------------------------------------------------------------------------------------
-- Dos administradores que guardan lo mismo a la vez (S-F24)
-- ---------------------------------------------------------------------------------------------

-- De cada ajuste, el número de su último cambio en el historial; 0 si no consta ninguno. Quien cambia ajustes va de uno en uno: siempre sube.
create function privado.marcas_ajustes()
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_object_agg(k, coalesce((select max(c.id) from public.ajustes_cambios c where c.clave = k), 0))
  from public.ajustes a, jsonb_object_keys(to_jsonb(a) - 'unica') k;
$$;
revoke execute on function privado.marcas_ajustes from public, anon, authenticated;

select pg_temp.cambiar('public.control_ajustes()', $v$|| jsonb_build_object('cambios', ($v$,
  $n$|| jsonb_build_object('marcas', privado.marcas_ajustes(), 'cambios', ($n$);

-- p_marcas: las de control_ajustes(), tal cual, al menos de lo que se cambia. Solo se miran las de los ajustes que de verdad cambian: tocar
-- otro a la vez no choca, y repetir la misma orden tampoco. Sin ella, como antes.
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)', 'control_cambiar_ajustes(p_cambios jsonb)',
  'control_cambiar_ajustes(p_cambios jsonb, p_marcas jsonb DEFAULT NULL::jsonb)');
drop function public.control_cambiar_ajustes(jsonb);
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb, jsonb)', 'nuevos := jsonb_populate_record(viejos, cambios);',
  $n$nuevos := jsonb_populate_record(viejos, cambios);
  if p_marcas is not null then
    select array_agg(k) into claves from jsonb_object_keys(cambios) k where to_jsonb(viejos) -> k is distinct from to_jsonb(nuevos) -> k;
    if jsonb_typeof(p_marcas) <> 'object' or not p_marcas ?& coalesce(claves, '{}') then
      raise exception 'Falta la marca de lo que cambia' using errcode = 'invalid_parameter_value', detail = 'marcas';
    end if;
    if exists (select 1 from unnest(claves) k where p_marcas -> k is distinct from privado.marcas_ajustes() -> k) then
      raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
    end if;
  end if;$n$);
comment on function public.control_cambiar_ajustes is
  'Solo admin: cambia los ajustes que se le digan, apunta quién y cuándo y devuelve todos. Con p_marcas, solo si nadie cambió esos mismos antes. Nunca acorta lo que alguien ya tenía.';
revoke execute on function public.control_cambiar_ajustes from public, anon;
grant execute on function public.control_cambiar_ajustes to authenticated;

-- Las tarifas, como los pagos: cada una con su hora.
alter table public.tarifas add column cambiada_en timestamptz not null default clock_timestamp();
create function public.tocar_tarifa() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.cambiada_en := case when tg_op = 'INSERT' then clock_timestamp() else greatest(clock_timestamp(), old.cambiada_en + interval '1 microsecond') end;
  return new;
end;
$$;
revoke execute on function public.tocar_tarifa from public, anon, authenticated;
create trigger tarifas_nueva before insert on public.tarifas for each row execute function public.tocar_tarifa();
create trigger tarifas_cambia before update on public.tarifas
for each row when (old.* is distinct from new.*) execute function public.tocar_tarifa();

select pg_temp.cambiar('public.control_tarifas()', $v$'para', t.para,$v$, $n$'para', t.para, 'cambiada_en', t.cambiada_en,$n$);

-- p_cambiada_en: la de esa tarifa en control_tarifas(), tal cual. p_general: cuál era la general al mirar; solo cuenta si esta pasa a serlo.
-- Sin ninguna de las dos, como antes.
select pg_temp.cambiar('public.control_guardar_tarifa(uuid, jsonb)', 'control_guardar_tarifa(p_id uuid, p_datos jsonb)',
  'control_guardar_tarifa(p_id uuid, p_datos jsonb, p_cambiada_en timestamp with time zone DEFAULT NULL::timestamp with time zone, p_general uuid DEFAULT NULL::uuid)');
drop function public.control_guardar_tarifa(uuid, jsonb);
select pg_temp.cambiar('public.control_guardar_tarifa(uuid, jsonb, timestamptz, uuid)', 'if vieja.general and not nueva.general then',
  $n$if p_cambiada_en is not null and vieja.cambiada_en is distinct from p_cambiada_en
     or num_nonnulls(p_cambiada_en, p_general) > 0 and nueva.general and not vieja.general
        and (select t.id from public.tarifas t where t.general and t.para = nueva.para) is distinct from p_general then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  if vieja.general and not nueva.general then$n$);
-- El historial, como estaba.
select pg_temp.cambiar('public.control_guardar_tarifa(uuid, jsonb, timestamptz, uuid)', $v$then to_jsonb(vieja) - 'id' - 'creada_en' end$v$,
  $n$then to_jsonb(vieja) - 'id' - 'creada_en' - 'cambiada_en' end$n$);
select pg_temp.cambiar('public.control_guardar_tarifa(uuid, jsonb, timestamptz, uuid)', $v$select to_jsonb(t) - 'id' - 'creada_en' from$v$,
  $n$select to_jsonb(t) - 'id' - 'creada_en' - 'cambiada_en' from$n$);
comment on function public.control_guardar_tarifa is
  'Solo admin: crea o cambia una tarifa; con p_cambiada_en, solo si nadie la cambió antes. Vale para los pagos siguientes: lo que alguien ya debe o pagó no cambia.';
revoke execute on function public.control_guardar_tarifa from public, anon;
grant execute on function public.control_guardar_tarifa to authenticated;

-- El WhatsApp de cobro: p_whatsapp es el que se veía, tal cual vino, y vacío ('') si no había. Va por valor porque esta respuesta no puede
-- cambiar para las apps instaladas. Sin él, como antes. La tarjeta, su titular y su teléfono ya se comprueban en control_guardar_tarjeta().
select pg_temp.cambiar('public.control_datos_cobro(jsonb)', 'control_datos_cobro(p_cambios jsonb DEFAULT NULL::jsonb)',
  'control_datos_cobro(p_cambios jsonb DEFAULT NULL::jsonb, p_whatsapp text DEFAULT NULL::text)');
drop function public.control_datos_cobro(jsonb);
select pg_temp.cambiar('public.control_datos_cobro(jsonb, text)', 'perform privado.poner_whatsapp(wa);',
  $n$if wa is distinct from viejos ->> 'whatsapp' and p_whatsapp <> coalesce(viejos ->> 'whatsapp', '') then
      raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
    end if;
    perform privado.poner_whatsapp(wa);$n$);
comment on function public.control_datos_cobro is
  'Solo admin: la tarjeta que se enseña, su titular, su teléfono y el WhatsApp; con p_cambios, los cambia, y con p_whatsapp, solo si ese WhatsApp sigue siendo el que se veía. Para varias tarjetas, control_tarjetas().';
revoke execute on function public.control_datos_cobro from public, anon;
grant execute on function public.control_datos_cobro to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
