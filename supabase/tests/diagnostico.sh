# TEMPORAL (S-F25): por qué deshacer días por avería a veces tarda. La incluye simultaneas.sh en la parte 13; se quita antes de entregar.
tamanos() {
  sql -c "select '    ' || c.relname || ' páginas=' || c.relpages || ' filas=' || c.reltuples || ' de verdad=' || pg_relation_size(c.oid) / 8192
    from pg_class c where c.relname in ('plazos', 'plazos_pkey', 'plazos_usuario', 'plazos_averia', 'esperas_pago', 'averias_usuarios') order by 1"
}
usos() {
  sql -c "select string_agg(i.indexrelname || '=' || i.idx_scan || '/' || i.idx_tup_read, ' ' order by i.indexrelname) || ' seq=' || (select seq_scan || '/' || seq_tup_read from pg_stat_user_tables where relname = 'plazos')
    from pg_stat_user_indexes i where i.relname = 'plazos'"
}
planes() {
  sql <<SQL | sed 's/^/    /'
select min(orden) as o, (array_agg(usuario_id order by orden))[1] as u from privado.plazos where averia_id = '$averia' \gset
prepare q(uuid, bigint) as select * from privado.plazos x where x.usuario_id = \$1 and x.orden > \$2 order by x.orden;
\echo -- con los valores
set plan_cache_mode = force_custom_plan;
explain (analyze, buffers off, timing off) execute q(:'u', :o);
\echo -- genérico
set plan_cache_mode = force_generic_plan;
explain (analyze, buffers off, timing off) execute q(:'u', :o);
SQL
}
n_caso=0
caso() {
  local nombre=$1 antes=$2 despues=$3
  n_caso=$((n_caso + 1)); averia="d9000000-0000-0000-0000-0000000001$(printf %02d $n_caso)"
  echo "== $nombre"
  sql -c "delete from privado.plazos" -c "$antes"
  [ -z "${4:-}" ] || sql -c "$4"
  huella=$(control "select public.control_vista_previa_dias(3, null, '{}') ->> 'huella'" | primera)
  medir "dar" "public.control_dar_dias('$averia', '$huella', 3, 'Se cayó la red', null, '{}')"
  [ -z "$despues" ] || sql -c "$despues"
  tamanos; planes
  sql -c "select pg_stat_reset()" >/dev/null
  medir "vista previa" "public.control_vista_previa_deshacer_dias('$averia')"
  echo "    $(usos)"
  huella=$(control "select public.control_vista_previa_deshacer_dias('$averia') ->> 'huella'" | primera)
  sql -c "select pg_stat_reset()" >/dev/null
  medir "deshacer" "public.control_deshacer_dias('$averia', '$huella')"
  echo "    $(usos)"
}
sql -c "alter table privado.plazos set (autovacuum_enabled = false)"
for vuelta in 1 2; do
  caso "vacía, limpia y analizada (0 páginas)" "vacuum privado.plazos" "" "analyze privado.plazos"
  caso "vacía y analizada, sin limpiar (con páginas)" "analyze privado.plazos" ""
  caso "vacía, truncada y sin analizar" "truncate privado.plazos" ""
  caso "vacía, truncada y analizada" "truncate privado.plazos" "" "analyze privado.plazos"
  caso "vacía, truncada y analizada, limpia tras darlos" "truncate privado.plazos" "vacuum privado.plazos"  "analyze privado.plazos"
  caso "al día" "truncate privado.plazos" "analyze privado.plazos"
done
sql -c "alter table privado.plazos reset (autovacuum_enabled)"
