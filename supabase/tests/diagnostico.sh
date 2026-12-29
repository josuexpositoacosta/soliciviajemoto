# TEMPORAL (S-F25): planes de la consulta de antes y de la de ahora, y tiempos forzando los planes malos. Se quita antes de entregar.
sql -c "alter system set autovacuum = off" -c "select pg_reload_conf()" >/dev/null
ceros() { sql -c "update pg_class set reltuples = 0, relpages = greatest(relpages, 1) where relkind in ('r', 'i') and relnamespace in ('public'::regnamespace, 'privado'::regnamespace) ${1:-}"; }
explica() {
  sql <<SQL | sed 's/^/    /'
select orden as o, usuario_id as u from privado.plazos where averia_id = '$averia' order by orden offset 2500 limit 1 \gset
\echo -- antes: orden = X
explain (analyze, timing off) select * from privado.plazos x where x.orden = :o;
\echo -- ahora: una lectura
explain (analyze, timing off) select y.usuario_id, array_agg(y.fila order by y.orden) as filas
from (select x as fila, x.usuario_id, x.orden, bool_or(x.averia_id = '$averia') over (partition by x.usuario_id order by x.orden) as desde_ahi
      from privado.plazos x where x.orden >= (select min(q.orden) from privado.plazos q where q.averia_id = '$averia')) y
where y.desde_ahi group by y.usuario_id;
SQL
}
n_caso=0
caso() {
  local nombre=$1 opciones=$2 cambio=$3
  n_caso=$((n_caso + 1)); averia="d9000000-0000-0000-0000-0000000001$(printf %02d $n_caso)"
  echo "== $nombre"
  sql -c "delete from privado.plazos" -c "analyze"
  huella=$(control "select public.control_vista_previa_dias(3, null, '{}') ->> 'huella'" | primera)
  eval "$cambio"
  PGOPTIONS=$opciones medir "vista previa de dar" "public.control_vista_previa_dias(3, null, '{}')"
  PGOPTIONS=$opciones medir "dar" "public.control_dar_dias('$averia', '$huella', 3, 'Se cayó la red', null, '{}')"
  eval "$cambio"
  [ $n_caso -gt 3 ] || explica
  PGOPTIONS=$opciones medir "vista previa de deshacer" "public.control_vista_previa_deshacer_dias('$averia')"
  huella=$(control "select public.control_vista_previa_deshacer_dias('$averia') ->> 'huella'" | primera)
  PGOPTIONS=$opciones medir "deshacer" "public.control_deshacer_dias('$averia', '$huella')"
}
n_caso=3
todos() {
  caso "$1, al día" "" "sql -c analyze"
  caso "$1, vaciada" "" ":"
  caso "$1, todas con 0 filas" "" "ceros"
  caso "$1, planes genéricos, todas con 0 filas" "-c plan_cache_mode=force_generic_plan" "ceros"
}
en_pausa() { sql -c "alter table licencias disable trigger user" -c "update licencias set hasta = now() - interval '20 days' where desde < now() - interval '100 days'" -c "alter table licencias enable trigger user"; }
todos "al corriente"
medir "vista previa a uno" "public.control_vista_previa_dias(3, array['00000000-0000-0000-0001-000000000007'::uuid])"
en_pausa
todos "en pausa"
sql <<'SQL'
alter table privado.esperas_pago disable trigger user;
insert into privado.esperas_pago (usuario_id, id, estado, deuda, importe, moneda, dias, empezado_en, avisado_en, desde, antes, vencida_en)
select u, u, 'esperando', u, 500, 'CUP', 30, now(), now(), now(), now() + interval '24 hours', null
from (select ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid as u from generate_series(1, 5000) n) x;
SQL
todos "en pausa y en espera"
caso "en pausa y en espera, esperas con 0 filas" "" "ceros \"and relname ~ '^esperas'\""
sql -c "delete from privado.esperas_pago" -c "alter table privado.esperas_pago enable trigger user" -c "alter table licencias disable trigger user" \
  -c "update licencias set hasta = now() where desde < now() - interval '100 days'" -c "alter table licencias enable trigger user" -c "analyze"
sql -c "alter system reset autovacuum" -c "select pg_reload_conf()" >/dev/null
