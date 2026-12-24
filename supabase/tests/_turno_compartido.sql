-- La incluyen, nada más empezar, las pruebas que no cambian nada de todos: van a la vez entre ellas, pero no con las de _turno.sql.
set local idle_in_transaction_session_timeout = '60s';
set local statement_timeout = '10min';
do $$ begin perform pg_advisory_xact_lock_shared(20261224); end $$;
set local statement_timeout to default;
