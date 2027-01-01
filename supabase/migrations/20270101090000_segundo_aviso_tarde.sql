-- Quien avisa otra vez de la misma deuda hereda sus horas, y pueden haberse cumplido antes de ese aviso. El rango de lo que hay que leer quedaba al
-- revés y daba error: no se abría la lista de espera de control ni corría avisar_esperas() para nadie. Ahora basta con leer hasta el propio aviso.
set lock_timeout = '5s';
create or replace function privado.falta_leer(x privado.esperas_pago)
returns text[] language sql stable set search_path = '' as $$
  select array(select t from unnest(x.telefonos) t
               where not exists (select 1 from privado.repasos_cobro r
                                 where r.telefono = t and r.leido @> tstzrange(privado.leer_desde(x), greatest(x.antes, privado.leer_desde(x)), '[]'))
               order by t);
$$;
