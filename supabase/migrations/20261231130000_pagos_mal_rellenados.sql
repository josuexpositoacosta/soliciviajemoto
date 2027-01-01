-- Pagos mal rellenados (docs/18-pago-directo.md, L9). Si el SMS de quien paga no cuadra, su aviso lo dice: cuánto, en qué moneda y a qué tarjeta. A otra tarjeta
-- o en otra moneda no llegará solo el SMS de quien cobra: lo mira una persona sin esperar las horas. Nada de esto confirma ni rechaza un pago.
-- Las apps ya instaladas llaman igual y reciben lo mismo.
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

alter table privado.esperas_pago
  add column moneda_dicha text check (moneda_dicha ~ '^[A-Z]{3}$'),
  add column tarjeta_dicha text check (tarjeta_dicha ~ '^[0-9]{4}$');
comment on column privado.esperas_pago.importe_dicho is 'Lo que dice el teléfono que pagó, si no es lo que debía. Solo se enseña y sirve para proponer de quién es un pago.';
comment on column privado.esperas_pago.moneda_dicha is 'En qué moneda dice su SMS que pagó, si no es la que debía.';
comment on column privado.esperas_pago.tarjeta_dicha is 'Las 4 últimas de la tarjeta a la que dice su SMS que pagó, si no es nuestra.';

-- Las cifras, si de verdad son de otra tarjeta. Ante la duda, vacío: no lo son si es la que se le enseñó en ese pago, una en uso, una retirada
-- que aún valía el día en que pagó, o una que vio antes. Se pregunta cada vez: las tarjetas pueden cambiar después de avisar.
create function privado.otra_tarjeta(x privado.esperas_pago, p_cifras text, p_fecha date)
returns text
language sql
stable
set search_path = ''
as $$
  select case when not privado.tarjeta_vale(p_cifras, p_fecha, x.usuario_id)
    and not exists (select 1 from privado.tarjetas_cobro t where t.id = x.tarjeta_id and t.cifras = p_cifras) then p_cifras end;
$$;
revoke execute on function privado.otra_tarjeta from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Avisar con lo que dice el SMS
-- ---------------------------------------------------------------------------------------------

-- Con dos datos más la función es otra: se hace la nueva a partir de la que hay y se quita la de antes.
do $$
declare
  vieja constant regprocedure := 'public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer)';
  nueva text := replace(pg_get_functiondef(vieja), 'p_hace_s integer DEFAULT NULL::integer)',
    'p_hace_s integer DEFAULT NULL::integer, p_moneda text DEFAULT NULL::text, p_tarjeta_fin text DEFAULT NULL::text)');
begin
  if nueva = pg_get_functiondef(vieja) then
    raise exception '% no es la esperada', vieja;
  end if;
  execute nueva;
  drop function public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer);
end $$;
revoke execute on function public.avisar_pago from public, anon;
grant execute on function public.avisar_pago to authenticated;
comment on function public.avisar_pago is
  'El conductor dice que pagó, que no sabe o que no. Por sí solo no confirma nada. Repetirlo con el mismo id no duplica. 5 números al día. p_importe, p_moneda y p_tarjeta_fin: lo que dice su SMS, si no cuadra.';

select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', 'mas_horas integer := 0;', $n$mas_horas integer := 0;
  -- Lo que dice su SMS, sin su número no se sabe de qué pago es. Mal escrito no cuenta: el aviso vale igual.
  otra_moneda text := case when num is not null then substring(upper(p_moneda) from '^[A-Z]{3}$') end;
  -- La lista de operaciones no dice a qué tarjeta fue.
  otra_tarjeta text := case when num is not null and p_origen is distinct from 'lista' then substring(p_tarjeta_fin from '^[0-9]{4}$') end;$n$);
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', 'corrige := num is not null', $n$otra_moneda := nullif(otra_moneda, x.moneda);
  -- El día en que pagó, aunque lo mande más tarde por no tener internet.
  otra_tarjeta := privado.otra_tarjeta(x, otra_tarjeta, (coalesce(x.pagado_en,
    now() - make_interval(secs => least(greatest(p_hace_s, 0), 2592000))) at time zone 'America/Havana')::date);
  corrige := num is not null$n$);
-- Con otro número, lo que se sabía era del de antes.
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)',
  'importe_dicho = coalesce(y.importe_dicho, case when p_importe between 0.01 and 999999999 then nullif(round(p_importe, 2), y.importe) end),',
  $n$importe_dicho = case when corrige and p_importe between 0.01 and 999999999 then nullif(round(p_importe, 2), y.importe)
                         else coalesce(y.importe_dicho, case when p_importe between 0.01 and 999999999 then nullif(round(p_importe, 2), y.importe) end) end,
         moneda_dicha = case when corrige then otra_moneda when num = y.numero then coalesce(y.moneda_dicha, otra_moneda) else y.moneda_dicha end,
         tarjeta_dicha = case when corrige then otra_tarjeta when num = y.numero then coalesce(y.tarjeta_dicha, otra_tarjeta) else y.tarjeta_dicha end,$n$);
select pg_temp.cambiar('public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', $v$estado = case when x.estado in ('empezado', 'rechazado') or$v$,
  $n$estado = case when (otra_moneda is not null or otra_tarjeta is not null) and (x.pago_id is null and (corrige or num = x.numero and x.estado <> 'rechazado')
                         or corrige and x.estado = 'rechazado') then 'a_mano'
                       when x.estado in ('empezado', 'rechazado') or$n$);

-- ---------------------------------------------------------------------------------------------
-- Lo que ven el conductor y control
-- ---------------------------------------------------------------------------------------------

-- Lo que llegó de verdad, si no es lo que debía, o lo que dijo su SMS mientras no llega nada.
select pg_temp.cambiar('privado.aviso_para_conductor(privado.esperas_pago)', $v$'de_mas', privado.aviso_de_mas(x),$v$, $n$'de_mas', privado.aviso_de_mas(x),
    'no_cuadra', case
      when x.pago_id is null and x.estado in ('esperando', 'a_mano') and num_nonnulls(x.moneda_dicha, x.tarjeta_dicha) > 0
        then nullif(jsonb_strip_nulls(jsonb_build_object('importe', trim_scale(x.importe_dicho), 'moneda', x.moneda_dicha,
          'tarjeta', privado.otra_tarjeta(x, x.tarjeta_dicha, (coalesce(x.pagado_en, x.avisado_en) at time zone 'America/Havana')::date))), '{}')
      when x.estado in ('encontrado', 'a_mano') then (
        select jsonb_build_object('importe', trim_scale(g.importe), 'moneda', nullif(g.moneda, x.moneda))
        from public.pagos g where g.id = x.pago_id and 'importe' = any (g.razones)) end,$n$);
select pg_temp.cambiar('privado.espera_para_control(privado.esperas_pago)', $v$'dice_importe', trim_scale(x.importe_dicho),$v$,
  $n$'dice_importe', trim_scale(x.importe_dicho), 'dice_moneda', x.moneda_dicha, 'dice_tarjeta', x.tarjeta_dicha,$n$);

-- Las retiradas que aún le valen, solo sus 4 últimas: el teléfono no le dice que pagó a otra.
select pg_temp.cambiar('public.mi_pago(boolean, uuid)', $v$'deuda', e.id,$v$, $n$'deuda', e.id,
      'tarjetas_valen', case when la_tarjeta.id is not null then (
        select jsonb_agg(c.cifras order by c.cifras) from privado.tarjetas_cobro c
        where c.retirada_en is not null and privado.tarjeta_vale(c.cifras, (now() at time zone 'America/Havana')::date, yo)) end,$n$);

-- ---------------------------------------------------------------------------------------------
-- «Puede ser de…», por lo que dijo que pagó y no por lo que debía
-- ---------------------------------------------------------------------------------------------

drop index privado.esperas_pago_sin_numero;
create index esperas_pago_sin_numero on privado.esperas_pago (coalesce(importe_dicho, importe), coalesce(moneda_dicha, moneda), avisado_en desc, n desc)
where (numero is null or origen = 'lista') and pago_id is null and estado in ('esperando', 'a_mano');
select pg_temp.cambiar('privado.puede_ser_de(public.pagos)', 'where y.importe = g.importe and y.moneda = g.moneda and',
  'where coalesce(y.importe_dicho, y.importe) = g.importe and coalesce(y.moneda_dicha, y.moneda) = g.moneda and');

drop function pg_temp.cambiar(regprocedure, text, text);
