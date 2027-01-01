-- Topes por cuenta, lo acordado a la vista con cualquier versión y repasos que no se paran por una fila (docs/08-tareas.md, N2).
--
-- Las apps instaladas llaman igual y reciben lo mismo. Contrato: docs/03-datos.md, «Límites».
set local lock_timeout = '5s';

-- Lo de antes y lo de ahora, de dos en dos, de una vez: a medias puede no ser código válido.
create or replace function pg_temp.cambiar(f regprocedure, variadic pares text[]) returns void language plpgsql as $$
declare cuerpo text := pg_get_functiondef(f);
begin
  for i in 1 .. cardinality(pares) by 2 loop
    if length(cuerpo) - length(replace(cuerpo, pares[i], '')) <> length(pares[i]) then raise exception '% no es la esperada: %', f, pares[i]; end if;
    cuerpo := replace(cuerpo, pares[i], pares[i + 1]);
  end loop;
  execute cuerpo;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Los ajustes
-- ---------------------------------------------------------------------------------------------

-- Sin interruptor y sin desde_version, como «acuerdos»: no viaja a ningún teléfono.
insert into public.funciones (clave, orden, nombre, que_hace, con_interruptor, encendida, grupos) values
  ('topes', 13, 'Topes por cuenta', 'Hasta dónde puede llegar una sola cuenta, para que no gaste lo de todos. Con un uso normal nadie los nota.', false, true,
   array['Por cada cuenta']);
-- Con el mapa delante la app pregunta 60 veces por hora: menos de 120 cortaría a quien además lo mueve.
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('topes', 1, 'top_telefonos_dia', 'numero', 3, 100, '10', 'Por cada cuenta', 'teléfonos', 'teléfono', 'Teléfonos nuevos al día',
   'Desde ese momento. Con los que ya usó entra siempre, también si borra la app y la instala otra vez.'),
  ('topes', 2, 'top_mapa_hora', 'numero', 120, 5000, '300', 'Por cada cuenta', 'veces', 'vez', 'Cuánto puede mirar en el mapa quién hay cerca, por hora',
   'Desde ese momento. Si se pasa, espera a la hora siguiente. Lo demás le sigue funcionando.');
insert into privado.campos_funcion (funcion, orden, clave, tipo, inicial, grupo, titulo, que_cambia) values
  ('negocios', 24, 'neg_contacto_revision', 'si_no', 'false', 'La revisión', 'Revisar antes el teléfono y el WhatsApp que cambie uno publicado',
   'A los cambios desde ese momento. Apagado, se ven al momento y te llega un aviso.');

-- ---------------------------------------------------------------------------------------------
-- 13. Lo que puede guardar una cuenta
-- ---------------------------------------------------------------------------------------------

-- Muy por encima de lo que mandan las apps. Si alguno ya se pasara, se recorta: con la fila mal no podría ni cambiar su posición.
update public.perfiles set ciudad = left(ciudad, 80), email = left(email, 320), foto_url = case when char_length(foto_url) <= 2048 then foto_url end
where char_length(ciudad) > 80 or char_length(email) > 320 or char_length(foto_url) > 2048;
alter table public.perfiles
  add constraint perfiles_ciudad_letras check (char_length(ciudad) <= 80),
  add constraint perfiles_email_letras check (char_length(email) <= 320),
  add constraint perfiles_foto_letras check (char_length(foto_url) <= 2048);
-- Lo que ya tenía tope lo mide sin los espacios de los lados. Aquí, todo lo que se guarda.
update public.perfiles set nombre = trim(nombre) where char_length(nombre) > 80;
alter table public.perfiles add constraint perfiles_nombre_letras check (char_length(nombre) <= 80);
update public.vehiculos set marca = trim(marca), chapa = trim(chapa), color = trim(color)
where char_length(marca) > 40 or char_length(chapa) > 15 or char_length(color) > 20;
alter table public.vehiculos
  add constraint vehiculos_letras check (char_length(marca) <= 40 and char_length(chapa) <= 15 and char_length(color) <= 20);

-- shortcut: varias aperturas en el mismo instante pueden pasarse por unas pocas; poner un turno por cuenta si llega a notarse.
select pg_temp.cambiar('public.registrar_inicio(text, text, text)', '  insert into public.dispositivos (', $n$  if not exists (select 1 from public.dispositivos d where d.usuario_id = yo and d.instalacion_id = p_instalacion_id)
     and (select count(*) from public.dispositivos d where d.usuario_id = yo and d.primer_acceso > now() - interval '1 day')
         >= (privado.valores_funcion('topes') ->> 'top_telefonos_dia')::integer then
    raise exception 'Hoy entraste desde muchos teléfonos. Usa uno de ellos o vuelve a intentarlo mañana' using errcode = 'PT429', detail = 'tope_telefonos';
  end if;

  insert into public.dispositivos ($n$);

-- ---------------------------------------------------------------------------------------------
-- 14. Las consultas del mapa
-- ---------------------------------------------------------------------------------------------

-- Aparte de privado.contar_peticion(), que cuenta por minuto lo del cobro. Sin registro en disco: escribir aquí casi no cuesta, y si la base se
-- cae solo se pierde la cuenta de esa hora.
create unlogged table privado.consultas_mapa (
  usuario_id uuid primary key references auth.users (id) on delete cascade,
  hora       timestamptz not null,
  cuantas    integer not null
) with (fillfactor = 50);
comment on table privado.consultas_mapa is 'Cuántas veces preguntó cada uno quién hay cerca en su última hora. El tope es «top_mapa_hora».';
alter table privado.consultas_mapa enable row level security;
revoke all on privado.consultas_mapa from public, anon, authenticated;
create function privado.contar_consulta(p_usuario uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare van integer;
begin
  insert into privado.consultas_mapa as c (usuario_id, hora, cuantas) values (p_usuario, date_trunc('hour', now()), 1)
  on conflict (usuario_id) do update
    set cuantas = case when c.hora = excluded.hora then c.cuantas + 1 else 1 end, hora = excluded.hora
  returning c.cuantas into van;
  if van > (privado.valores_funcion('topes') ->> 'top_mapa_hora')::integer then
    raise exception 'Miraste el mapa muchas veces seguidas. Espera un rato y vuelve a intentarlo' using errcode = 'PT429', detail = 'muchas_consultas';
  end if;
end;
$$;
revoke execute on function privado.contar_consulta(uuid) from public, anon, authenticated;
-- Deja de ser «stable»: la API abre esas en una transacción que no puede escribir.
select pg_temp.cambiar('public.transportes_en_mapa(extensions.geography, text, public.tipo_transporte, integer)', ' STABLE SECURITY DEFINER', ' SECURITY DEFINER',
  '  -- Entre fila y fila,', E'  select privado.contar_consulta((select auth.uid()));\n  -- Entre fila y fila,');

-- ---------------------------------------------------------------------------------------------
-- 15. El teléfono y el WhatsApp de un negocio publicado
-- ---------------------------------------------------------------------------------------------

-- Se ven al momento (Josué, 29-12-2026), salvo que se encienda «neg_contacto_revision». Quitar el WhatsApp no espera, como quitar la foto.
select pg_temp.cambiar('privado.negocio_con(public.negocios, jsonb)',
  E'\nbegin\n', E'\n  revisar boolean := (privado.valores_funcion(''negocios'') ->> ''neg_contacto_revision'')::boolean;\nbegin\n',
  '    || case when d.otras is distinct from n.otras', $n$    || case when revisar and d.telefono is distinct from n.telefono then jsonb_build_object('telefono', d.telefono) else '{}' end
    || case when revisar and d.whatsapp is not null and d.whatsapp is distinct from n.whatsapp then jsonb_build_object('whatsapp', d.whatsapp) else '{}' end
    || case when d.otras is distinct from n.otras$n$,
  '  d.otras := n.otras;', $n$  d.otras := n.otras;
  if revisar then
    d.telefono := n.telefono;
    d.whatsapp := case when d.whatsapp is not null then n.whatsapp end;
  end if;$n$);
select pg_temp.cambiar('public.control_negocio_decidir(uuid, timestamptz, text, text, boolean)',
  'direccion, ciudad, foto, propuesta,', 'direccion, ciudad, telefono, whatsapp, foto, propuesta,',
  'd.ciudad, d.foto, d.propuesta,', 'd.ciudad, d.telefono, d.whatsapp, d.foto, d.propuesta,');
comment on function public.guardar_negocio is
  'El dueño crea su negocio (borrador) o cambia lo que venga en p_datos. En uno publicado, nombre, sitio y categoría esperan a enviar_negocio() y a que se aprueben, y con «neg_contacto_revision» también el teléfono y el WhatsApp; lo demás se ve ya. Repetirla no cambia nada.';
-- De qué negocio es, para abrirlo desde el aviso. Solo viaja si lo hay: los demás salen igual que antes.
alter table privado.novedades add column negocio uuid references public.negocios (id) on delete cascade;
select pg_temp.cambiar('public.mis_novedades(bigint, text)', 'select n.id, n.tipo, n.texto from', 'select n.id, n.tipo, n.texto, n.negocio from',
  $v$jsonb_agg(jsonb_build_object('id', s.id, 'tipo', s.tipo, 'texto', s.texto) order$v$,
  $n$jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', s.id, 'tipo', s.tipo, 'texto', s.texto, 'negocio', s.negocio)) order$n$);
-- Uno por negocio mientras no lo lea: cambiarlo muchas veces no llena nada.
select pg_temp.cambiar('privado.poner_negocio(public.negocios, jsonb, boolean)', '   where x.id = n.id returning x.* into d;',
  $n$   where x.id = n.id returning x.* into d;
  if n.estado = 'publicado' and (d.telefono, d.whatsapp) is distinct from (n.telefono, n.whatsapp) and not public.es_admin() then
    insert into privado.novedades (usuario_id, app, tipo, de, negocio, texto)
    select u.id, 'control', 'negocios', d.dueno_id, d.id, a.texto
    from auth.users u cross join (select format('«%s» cambió su teléfono o su WhatsApp, y ya se ve. Míralo en su ficha.', d.nombre) as texto) a
    where u.raw_app_meta_data ->> 'rol' = 'admin'
      and not exists (select 1 from privado.novedades x where x.usuario_id = u.id and x.app = 'control' and x.negocio = d.id and x.texto = a.texto);
  end if;$n$);

-- ---------------------------------------------------------------------------------------------
-- 19. Un domicilio acordado se ve y avisa con cualquier versión de la app
-- ---------------------------------------------------------------------------------------------

-- Lo nuevo sigue sin llegar a quien no lo entiende: pedirlo, la lista de cerca, ofertar y ser elegido.
alter policy "el cliente ve sus solicitudes" on public.solicitudes
  using (cliente_id = (select auth.uid()) and (not es_domicilio or estado = 'asignada' or (select public.veo_domicilios())));
select pg_temp.cambiar(f, '(not s.es_domicilio or (select privado.entiende_funcion(p_usuario', $n$(not s.es_domicilio or s.estado = 'asignada' or (select privado.entiende_funcion(p_usuario$n$)
from unnest(array['public.datos_de_viaje(uuid, uuid)', 'public.viajes_de(uuid)']::regprocedure[]) f;
-- A los dos que lo acordaron, también que se canceló.
select pg_temp.cambiar('public.avisar(public.parte_viaje, uuid, text, uuid)', 'where s.id = p_solicitud and s.es_domicilio)',
  $n$where s.id = p_solicitud and s.es_domicilio
       and (s.conductor_id is null or p_usuario not in (s.cliente_id, s.conductor_id)))$n$);
select pg_temp.cambiar('public.enviar_posicion(double precision, double precision)',
  E'\n      and (not s.es_domicilio or privado.entiende_funcion(s.cliente_id, ''domicilio''))', '');

-- Una app de antes de los domicilios no tiene con qué cerrarlo.
select pg_temp.cambiar('public.terminar_viaje(uuid)', $v$    raise exception 'Un domicilio se cierra al entregarlo' using$v$,
  $n$    raise exception '%', case when sol.conductor_id = yo and not privado.entiende_funcion(yo, 'domicilio')
      then 'Es un domicilio: actualiza la app para entregarlo' else 'Un domicilio se cierra al entregarlo' end using$n$);
select pg_temp.cambiar('public.cancelar_viaje(uuid, text)', $v$        raise exception 'Elige por qué no lo llevas' using$v$,
  $n$        raise exception '%', case when privado.entiende_funcion(yo, 'domicilio')
          then 'Elige por qué no lo llevas' else 'Es un domicilio: actualiza la app para cancelarlo' end using$n$);

-- ---------------------------------------------------------------------------------------------
-- 22. El nombre viene de Google: ninguna app lo cambia
-- ---------------------------------------------------------------------------------------------

revoke update (nombre) on public.perfiles from authenticated, anon;

-- ---------------------------------------------------------------------------------------------
-- 23. Los repasos: si con uno no se puede, se apunta y se sigue
-- ---------------------------------------------------------------------------------------------

comment on table privado.fallos_tareas is 'Lo que una tarea programada no pudo hacer, y con quién. Mientras siga igual se avisa una vez al día.';
select pg_temp.cambiar('privado.repasar_niveles(integer)', E'    perform privado.revisar_nivel(quien);\n    hechos := hechos + 1;\n',
  $n$    begin
      perform privado.revisar_nivel(quien);
      hechos := hechos + 1;
    exception when others then
      perform privado.apuntar_fallo('revisar el nivel', quien, sqlerrm);
    end;
$n$);
select pg_temp.cambiar('privado.repasar_negocios(integer)', E'  loop\n    vence :=', E'  loop\n    begin\n    vence :=',
  E'    update public.negocios x set avisado = n.hasta where x.id = n.id;\n',
  $n$    update public.negocios x set avisado = n.hasta where x.id = n.id;
    exception when others then
      perform privado.apuntar_fallo('avisar de que vence el negocio', n.dueno_id, sqlerrm);
    end;
$n$,
  E'    update public.referidos r set contado_dia = hoy where r.id = ref.id;\n    perform privado.sumar_a_referido(ref);\n',
  $n$    begin
      update public.referidos r set contado_dia = hoy where r.id = ref.id;
      perform privado.sumar_a_referido(ref);
    exception when others then
      perform privado.apuntar_fallo('sumar el día del negocio invitado', ref.invita_id, sqlerrm);
    end;
$n$);

drop function pg_temp.cambiar(regprocedure, text[]);
