-- Cada novedad dice para qué app es, y cada app recibe y borra solo las suyas (S-F20).
--
-- La cola era una por cuenta. Con una cuenta que es administradora y también cliente o conductora, la primera app que preguntaba se llevaba el
-- aviso de la otra y, al darlo por recibido, lo borraba. Las apps ya instaladas no dicen cuál son, pero preguntan por sitios distintos: la de
-- viajes solo dentro de abrir_app(p_novedad), la de control solo con mis_novedades(p_vista). Con eso basta; ninguna de las dos cambia.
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
-- La cola
-- ---------------------------------------------------------------------------------------------

-- Lo que ya espera se reparte por su tipo; no se borra nada. «enviada» se queda como está: si se la llevó la otra app, su id es mayor que el
-- último que recibió la suya, así que le vuelve a salir.
alter table privado.novedades add column app text not null default 'viajes' check (app in ('viajes', 'control'));
update privado.novedades set app = 'control' where tipo in ('tarjeta_cobro', 'pago_en_espera', 'sms_sin_leer', 'contacto_ayuda');
-- Sin valor por defecto: quien avise tiene que decir a qué app, o no se guarda.
alter table privado.novedades alter column app drop default;
comment on table privado.novedades is
  'Textos ya escritos que salen al abrir la app a la que van. Se borran cuando esa app dice que los tiene, o a los 30 días. Para avisar: insert into privado.novedades (usuario_id, app, tipo, texto).';
comment on column privado.novedades.app is 'A cuál va: «viajes» (clientes y conductores) o «control» (administradores). La otra ni la recibe ni la borra.';

-- ---------------------------------------------------------------------------------------------
-- Leerla
-- ---------------------------------------------------------------------------------------------

-- Una sola función: con dos, la API no sabría a cuál llama la app de control instalada, que solo manda p_vista.
drop function public.mis_novedades(bigint);
create function public.mis_novedades(p_vista bigint, p_app text default 'control')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  salen jsonb;
begin
  if yo is null or p_vista is null then
    return null;
  end if;
  delete from privado.novedades n where n.usuario_id = yo and n.app = p_app and n.enviada and n.id <= p_vista;
  with siguientes as materialized (
    select n.id, n.tipo, n.texto from privado.novedades n where n.usuario_id = yo and n.app = p_app order by n.id limit 3
  ),
  marcadas as (
    update privado.novedades n set enviada = true from siguientes s where n.id = s.id and not n.enviada
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'tipo', s.tipo, 'texto', s.texto) order by s.id) into salen from siguientes s;
  return salen;
end;
$$;
comment on function public.mis_novedades is
  'De las propias para esa app: borra las que el teléfono ya recibió (hasta p_vista) y da las 3 siguientes, de la más vieja a la más nueva. Vacío si no hay. Sin p_app es la de control, que la llama así; la de viajes entra por abrir_app().';
revoke execute on function public.mis_novedades from public, anon;
grant execute on function public.mis_novedades to authenticated;

select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', 'public.mis_novedades(p_novedad)', $n$public.mis_novedades(p_novedad, 'viajes')$n$);

-- ---------------------------------------------------------------------------------------------
-- Los que avisan: hoy todos escriben a los administradores
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('privado.apuntar_cobro(jsonb)', $v$(usuario_id, tipo, texto)
  select u.id, 'tarjeta_cobro',$v$, $n$(usuario_id, app, tipo, texto)
  select u.id, 'control', 'tarjeta_cobro',$n$);
select pg_temp.cambiar('privado.apuntar_contacto(text, text)', $v$(usuario_id, tipo, texto)
  select u.id, 'contacto_ayuda',$v$, $n$(usuario_id, app, tipo, texto)
  select u.id, 'control', 'contacto_ayuda',$n$);
select pg_temp.cambiar('privado.avisar_esperas()', $v$(usuario_id, tipo, texto)
    select u.id, 'pago_en_espera',$v$, $n$(usuario_id, app, tipo, texto)
    select u.id, 'control', 'pago_en_espera',$n$);
select pg_temp.cambiar('privado.avisar_esperas()', $v$(usuario_id, tipo, texto)
    select u.id, 'sms_sin_leer',$v$, $n$(usuario_id, app, tipo, texto)
    select u.id, 'control', 'sms_sin_leer',$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
