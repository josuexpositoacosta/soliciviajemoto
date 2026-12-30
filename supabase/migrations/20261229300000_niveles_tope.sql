-- Lo que faltaba antes de encender Niveles (8H4): cuántos viajes con el mismo cliente cuentan al mes, de dónde sale el descuento en control y
-- el nivel al buscar un conductor. Y el WhatsApp de ayuda para el dueño de un negocio rechazado (8F13).
--
-- Decidido por el usuario el 30-12-2026: 3 al mes, y se enciende, se apaga y se cambia en control. El viaje se hace y se cobra igual. El que no
-- suma sí es haber trabajado: para el aviso de bajar y devuelve el nivel. Lo ya contado se queda.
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
-- El tope por cliente
-- ---------------------------------------------------------------------------------------------

insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('niveles', 12, 'niv_tope_cliente', 'si_no', null, null, 'true', 'Cómo se sube', null, null, 'Poner tope a los viajes con el mismo cliente',
   'Desde ese momento. Lo ya contado se queda. El viaje se hace y se cobra igual.'),
  ('niveles', 13, 'niv_tope_viajes', 'numero', 1, 100, '3', 'Cómo se sube', 'viajes', 'viaje', 'Viajes con el mismo cliente que cuentan al mes',
   'Desde ese momento. Lo ya contado se queda. Cada mes empieza de cero.');

create table privado.niveles_clientes (
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  cliente_id   uuid not null references public.perfiles (id) on delete cascade,
  mes          date not null,
  viajes       integer not null check (viajes > 0),
  primary key (conductor_id, cliente_id, mes)
);
create index niveles_clientes_cliente_idx on privado.niveles_clientes (cliente_id);
comment on table privado.niveles_clientes is
  'Cuántos viajes con ese cliente le han contado para el nivel ese mes de Cuba. Aparte de los viajes, que se borran. Solo la escribe el servidor y se vacía cada mes.';
alter table privado.niveles_clientes enable row level security;
revoke all on privado.niveles_clientes from public, anon, authenticated;

-- 1 si suma para el nivel; 0 si con ese cliente ya llegó al tope del mes. Los que terminan a la vez esperan en su fila. Sin tope también se
-- apuntan: al ponerlo a mitad de mes, los de antes ya cuentan.
create function privado.suma_para_nivel(p_conductor uuid, p_cliente uuid)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  v jsonb := privado.valores_funcion('niveles');
begin
  insert into privado.niveles_clientes as c (conductor_id, cliente_id, mes, viajes)
  values (p_conductor, p_cliente, date_trunc('month', clock_timestamp() at time zone 'America/Havana')::date, 1)
  on conflict (conductor_id, cliente_id, mes) do update set viajes = c.viajes + 1
    where not (v ->> 'niv_tope_cliente')::boolean or c.viajes < (v ->> 'niv_tope_viajes')::integer;
  return found::integer;
end;
$$;
revoke execute on function privado.suma_para_nivel from public, anon, authenticated;

-- Los de este mes ya están contados: el tope empieza con ellos. En un solo bloque, porque «db push» no abre una transacción para todo el
-- archivo: nadie termina un viaje entre apuntar los de antes y empezar a contar así.
do $$
begin
  set local lock_timeout = '5s';
  lock table public.solicitudes in share row exclusive mode;
  insert into privado.niveles_clientes (conductor_id, cliente_id, mes, viajes)
  select s.conductor_id, s.cliente_id, date_trunc('month', now() at time zone 'America/Havana')::date, count(*) from public.solicitudes s
  where s.estado = 'completada' and s.conductor_id is not null
    and s.cerrada_en >= date_trunc('month', now() at time zone 'America/Havana') at time zone 'America/Havana'
  group by s.conductor_id, s.cliente_id;
  -- «ultimo_viaje» se pone siempre, sume o no.
  perform pg_temp.cambiar('privado.contar_para_nivel()', 'values (new.conductor_id, 1, clock_timestamp())',
    'values (new.conductor_id, privado.suma_para_nivel(new.conductor_id, new.cliente_id), clock_timestamp())');
  perform pg_temp.cambiar('privado.contar_para_nivel()', 'set viajes = n.viajes + 1,', 'set viajes = n.viajes + excluded.viajes,');
end $$;
comment on column privado.niveles.viajes is 'Los que cuentan para subir. Con el mismo cliente, hasta el tope del mes: privado.suma_para_nivel().';
comment on column privado.niveles.ultimo_viaje is 'El último terminado, sume o no: es lo que evita bajar.';

select cron.schedule('olvidar-niveles-clientes', '28 8 * * *',
  $$delete from privado.niveles_clientes where mes < date_trunc('month', now() at time zone 'America/Havana')::date$$);

select pg_temp.cambiar('public.mi_nivel()', $v$'ensena', (select p.ficha_nivel from public.perfiles p where p.id = yo));$v$,
  $n$'ensena', (select p.ficha_nivel from public.perfiles p where p.id = yo))
    || case when (v ->> 'niv_tope_cliente')::boolean then jsonb_build_object('tope_cliente', v -> 'niv_tope_viajes') else '{}' end;$n$);
comment on function public.mi_nivel is
  'El conductor ve su nivel (1 a 3), por qué, cuánto lleva y, por nivel, nombres, metas y ventajas; «aviso» si va a bajar, «vuelve» si recupera uno con un viaje y «tope_cliente», los viajes al mes que cuentan con el mismo cliente, si hay tope. Si ya le toca subir, sube.';

-- ---------------------------------------------------------------------------------------------
-- Control: de dónde sale el descuento
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.control_ficha(uuid)', $v$'descuento', privado.descuento_de(p.id),$v$,
  $n$'descuento', privado.descuento_de(p.id), 'descuento_por', (select d.por from privado.descuentos_de(p.id) d),$n$);

-- Cada persona cuenta una vez, en el que se le aplica: los dos suman «con_descuento».
select pg_temp.cambiar('public.control_vista_previa_tarifa(uuid, uuid[], jsonb)', 'from public.personas_a_asignar(p_tarifa, p_usuarios, p_filtros) x',
  'from public.personas_a_asignar(p_tarifa, p_usuarios, p_filtros) x
    left join lateral privado.descuentos_de(x.usuario_id) dto on x.que is null');
select pg_temp.cambiar('public.control_vista_previa_tarifa(uuid, uuid[], jsonb)',
  $v$'con_descuento', nullif(count(*) filter (where x.que is null and privado.descuento_de(x.usuario_id) is not null), 0),$v$,
  $n$'con_descuento', nullif(count(dto.por), 0),
      'con_descuento_nivel', nullif(count(*) filter (where dto.por = 'nivel'), 0),
      'con_descuento_invitados', nullif(count(*) filter (where dto.por = 'invitados'), 0),$n$);
comment on function public.control_vista_previa_tarifa is
  'Solo admin: a cuántos se les cambiaría la tarifa, cuántos de ellos tienen descuento (por su nivel o por invitar), entre qué fechas la pagarían por primera vez y qué mensaje verían.';

-- ---------------------------------------------------------------------------------------------
-- El nivel al buscar un conductor
-- ---------------------------------------------------------------------------------------------

-- Sin insignia no va la clave: la respuesta es la de siempre.
select pg_temp.cambiar('public.buscar_conductor(text)', $v$'disponible', m.disponible$v$,
  $n$'disponible', m.disponible) || coalesce((select jsonb_build_object('nivel', i.nivel) from privado.insignia_de(m.conductor_id) i(nivel) where i.nivel is not null), '{}'$n$);
comment on function public.buscar_conductor is
  'Fichas activas por nombre parecido (en la ciudad del que busca) o por teléfono o chapa enteros, si no los ocultan. «nivel», como en fichas(), solo si lo hay. Máximo 10; 30 búsquedas por hora.';

-- ---------------------------------------------------------------------------------------------
-- El WhatsApp de ayuda, al dueño de un negocio rechazado (8F13)
-- ---------------------------------------------------------------------------------------------

-- El mismo que se pone en control para los pagos: el primero encendido. Si no hay, no va.
select pg_temp.cambiar('privado.negocio_del_dueno(public.negocios)', $v$'motivo', n.motivo,$v$,
  $n$'motivo', n.motivo,
    'ayuda', case when e.estado = 'rechazado' then (select w.dato from privado.whatsapp_en_uso() w) end,$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
