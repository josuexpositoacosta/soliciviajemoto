-- La incluyen, nada más empezar, las pruebas que tocan los ajustes, las tarifas, los datos de cobro o ponen triggers: van de una en una,
-- y las demás esperan. El turno es de la transacción: si se corta, se suelta solo.
set local idle_in_transaction_session_timeout = '60s';
-- Esperar el turno no cuenta como tardar.
set local statement_timeout = '10min';
do $$ begin perform pg_advisory_xact_lock(20261224); end $$;
-- En el mismo orden que turno_de_cobro(): así tampoco chocan con las tareas programadas.
do $$ begin perform 1 from public.ajustes for update; end $$;
set local statement_timeout to default;
