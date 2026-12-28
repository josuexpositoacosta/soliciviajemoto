-- La incluyen, después de _turno.sql, las pruebas que cobran: una sola tarjeta de cobro, inventada, esté como esté la base.
delete from privado.tarjetas_cobro;
insert into privado.tarjetas_cobro (id, numero, cifras, telefono) values (gen_random_uuid(), '0000111122223333', '3333', '50000000');
