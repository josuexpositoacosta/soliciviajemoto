-- La foto de un negocio (8F5): una, opcional, de 60 KB como mucho. Reglas: docs/17-ola-8.md, «5 · Negocios».
--
-- Va en la base y no en Storage: allí borrar la fila deja el archivo suelto, y quitarlo pide una clave o una función desplegada. Aquí se va
-- con el negocio, con la cuenta y con la limpieza, sin nada más que hacer.
-- shortcut: mil fotos son unos 60 MB de los 500 de la base gratuita; con unos miles de negocios, pasarlas a Storage con su tarea de borrado.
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

insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, inicial, titulo, que_cambia, grupo, unidad, unidad_una) values
  ('negocios', 22, 'neg_fotos_dia', 'numero', 1, 50, '10', 'Fotos que puede mandar una persona al día', 'Desde ese momento.',
   'Qué puede tener', 'fotos', 'foto');

-- ---------------------------------------------------------------------------------------------
-- Dónde se guarda
-- ---------------------------------------------------------------------------------------------

alter table public.negocios add column foto uuid;
comment on column public.negocios.foto is 'La de privado.negocio_fotos que ve la gente. La que espera revisión está en «propuesta».';

create table privado.negocio_fotos (
  negocio_id uuid not null references public.negocios (id) on delete cascade,
  id         uuid not null,
  jpg        bytea not null check (octet_length(jpg) between 100 and 61440 and substring(jpg from 1 for 3) = '\xffd8ff'),
  primary key (negocio_id, id)
);
-- Un JPEG ya viene comprimido.
alter table privado.negocio_fotos alter column jpg set storage external;
comment on table privado.negocio_fotos is
  'Las fotos de los negocios: como mucho la que se ve y la que espera revisión. Las que ya no usa nadie las quita soltar_fotos().';

create table privado.negocio_fotos_dia (
  usuario_id uuid primary key references public.perfiles (id) on delete cascade,
  dia        date not null,
  cuantas    integer not null
);
comment on table privado.negocio_fotos_dia is 'Cuántas fotos mandó cada persona el último día que mandó alguna, para el tope «neg_fotos_dia».';

alter table privado.negocio_fotos enable row level security;
alter table privado.negocio_fotos_dia enable row level security;
revoke all on privado.negocio_fotos, privado.negocio_fotos_dia from public, anon, authenticated;

-- La sustituida, la quitada o la de una propuesta que se deshizo.
create function privado.soltar_fotos()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  delete from privado.negocio_fotos f
  where f.negocio_id = new.id and f.id is distinct from new.foto and f.id::text is distinct from new.propuesta ->> 'foto';
  return null;
end;
$$;
create trigger soltar_fotos after update on public.negocios
  for each row when (old.foto is distinct from new.foto or old.propuesta ->> 'foto' is distinct from new.propuesta ->> 'foto')
  execute function privado.soltar_fotos();

-- ---------------------------------------------------------------------------------------------
-- La foto, un dato más de la ficha: con el negocio publicado, ponerla o cambiarla espera a que se apruebe. Quitarla, no.
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('privado.negocio_con(public.negocios, jsonb)', $v$'descripcion') then 'string'$v$, $n$'descripcion', 'foto') then 'string'$n$);
select pg_temp.cambiar('privado.negocio_con(public.negocios, jsonb)', $v$'otras', 'horario', 'domicilios')$v$, $n$'otras', 'horario', 'domicilios', 'foto')$n$);
select pg_temp.cambiar('privado.negocio_con(public.negocios, jsonb)', $v$if p_datos ? 'domicilios' then$v$,
  $n$if p_datos ? 'foto' then
    d.foto := (select f.id from privado.negocio_fotos f where f.negocio_id = n.id and f.id::text = p_datos ->> 'foto');
    if d.foto is null and p_datos ->> 'foto' is not null then
      raise exception 'Esa foto ya no está' using errcode = 'invalid_parameter_value', detail = 'foto';
    end if;
  end if;
  if p_datos ? 'domicilios' then$n$);
select pg_temp.cambiar('privado.negocio_con(public.negocios, jsonb)', $v$jsonb_build_object('otras', to_jsonb(d.otras)) else '{}' end, '{}');$v$,
  $n$jsonb_build_object('otras', to_jsonb(d.otras)) else '{}' end
    || case when d.foto <> n.foto or d.foto is not null and n.foto is null then jsonb_build_object('foto', d.foto) else '{}' end, '{}');$n$);
select pg_temp.cambiar('privado.negocio_con(public.negocios, jsonb)', 'd.otras := n.otras;', 'd.otras := n.otras;
  if d.foto is not null then
    d.foto := n.foto;
  end if;');
select pg_temp.cambiar('privado.poner_negocio(public.negocios, jsonb, boolean)', 'descripcion, domicilios, propuesta,', 'descripcion, domicilios, foto, propuesta,');
select pg_temp.cambiar('privado.poner_negocio(public.negocios, jsonb, boolean)', 'd.descripcion, d.domicilios,', 'd.descripcion, d.domicilios, d.foto,');
select pg_temp.cambiar('public.control_negocio_decidir(uuid, timestamptz, text, text, boolean)', 'direccion, ciudad, propuesta,', 'direccion, ciudad, foto, propuesta,');
select pg_temp.cambiar('public.control_negocio_decidir(uuid, timestamptz, text, text, boolean)', 'd.ciudad, d.propuesta,', 'd.ciudad, d.foto, d.propuesta,');

-- Control la ve siempre: también apagada tiene que saber qué aprueba. A los demás, apagada no les llega.
select pg_temp.cambiar('privado.datos_negocio(public.negocios)', $v$'domicilios', n.domicilios)$v$, $n$'domicilios', n.domicilios, 'foto', n.foto)$n$);

create function privado.con_fotos()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((privado.valores_funcion('negocios') ->> 'neg_foto')::boolean, false);
$$;
comment on function privado.con_fotos is '«neg_foto»: apagado no se enseñan ni se suben, pero siguen guardadas.';

select pg_temp.cambiar('public.negocio(uuid)', 'privado.datos_negocio(n)', $n$(privado.datos_negocio(n) - case when privado.con_fotos() then '' else 'foto' end)$n$);
select pg_temp.cambiar('privado.negocio_del_dueno(public.negocios)', 'privado.datos_negocio(e.fila)',
  $n$(privado.datos_negocio(e.fila) - case when privado.con_fotos() then '' else 'foto' end)$n$);
select pg_temp.cambiar('public.negocio_listas(text)', $v$'dias_precio', $v$, $n$'foto', privado.con_fotos(),
      'dias_precio', $n$);

-- ---------------------------------------------------------------------------------------------
-- Subirla y verla
-- ---------------------------------------------------------------------------------------------

-- Un JPEG de hasta 1024 de lado, como los manda la app. Las medidas se leen de su cabecera: uno de pocos bytes puede decir que mide decenas
-- de miles, y abrirlo dejaría sin memoria el teléfono de quien lo mira.
create function privado.foto_vale(p_jpg bytea)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  n integer := octet_length(p_jpg);
  i integer := 2;
  marca integer;
begin
  if (n between 100 and 61440 and substring(p_jpg from 1 for 2) = '\xffd8') is not true then
    return false;
  end if;
  while i + 9 <= n and get_byte(p_jpg, i) = 255 loop
    marca := get_byte(p_jpg, i + 1);
    if marca between 192 and 207 and marca not in (196, 200, 204) then
      return get_byte(p_jpg, i + 5) * 256 + get_byte(p_jpg, i + 6) between 1 and 1024
         and get_byte(p_jpg, i + 7) * 256 + get_byte(p_jpg, i + 8) between 1 and 1024;
    end if;
    i := i + case when marca = 255 then 1 else 2 + get_byte(p_jpg, i + 2) * 256 + get_byte(p_jpg, i + 3) end;
  end loop;
  return false;
end;
$$;

-- p_foto lo crea el teléfono: repetir la subida no hace nada. p_jpg, en base64.
create function public.subir_foto_negocio(p_id uuid, p_foto uuid, p_jpg text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.mi_negocio(p_id);
  hoy date := (now() at time zone 'America/Havana')::date;
  tope integer := (privado.valores_funcion('negocios') ->> 'neg_fotos_dia')::integer;
  foto bytea;
  van integer;
begin
  if not privado.con_fotos() then
    raise exception 'Ahora no se pueden poner fotos' using errcode = 'PT409', detail = 'foto';
  end if;
  if p_foto is null or p_jpg is null then
    raise exception 'Falta la foto' using errcode = 'invalid_parameter_value', detail = 'foto';
  end if;
  if p_foto = (privado.negocio_propuesto(n)).foto then
    return privado.negocio_del_dueno(n);
  end if;
  -- Lo que ocupan 61440 bytes en base64: lo demás ni se descifra.
  if length(p_jpg) > 81920 then
    raise exception 'La foto pesa demasiado' using errcode = 'check_violation', detail = 'foto';
  end if;
  begin
    foto := decode(p_jpg, 'base64');
  exception when invalid_parameter_value then
    foto := null;
  end;
  if not privado.foto_vale(foto) then
    raise exception 'Esa foto no vale' using errcode = 'check_violation', detail = 'foto';
  end if;
  -- La app la manda sin ellos. Si vienen, puede llevar dentro dónde se tomó.
  if position('\x457869660000'::bytea in foto) > 0 then
    raise exception 'Esa foto lleva datos de dónde se tomó' using errcode = 'check_violation', detail = 'foto';
  end if;

  insert into privado.negocio_fotos_dia as x (usuario_id, dia, cuantas) values (auth.uid(), hoy, 1)
  on conflict (usuario_id) do update set dia = hoy, cuantas = case when x.dia = hoy then x.cuantas + 1 else 1 end
  returning x.cuantas into van;
  if van > tope then
    raise exception 'Ya cambiaste la foto muchas veces hoy: prueba mañana' using errcode = 'PT409', detail = 'muchas';
  end if;

  insert into privado.negocio_fotos (negocio_id, id, jpg) values (p_id, p_foto, foto) on conflict do nothing;
  -- Puede llegar cuando ya lo publicaron: entonces pide su revisión ella sola.
  return privado.negocio_del_dueno(privado.poner_negocio(n, jsonb_build_object('foto', p_foto), n.estado = 'publicado'));
end;
$$;
comment on function public.subir_foto_negocio is
  'El dueño pone o cambia la foto de su negocio: un JPEG de 60 KB como mucho, en base64 y sin datos de dónde se tomó. En uno publicado queda por revisar y mientras se ve la de antes. Devuelve la fila. Repetirla no cambia nada.';

create function public.foto_negocio(p_id uuid, p_foto uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  la_foto text;
begin
  perform privado.exigir_funcion('negocios');
  select translate(encode(f.jpg, 'base64'), E'\n', '') into la_foto
  from public.negocios n join privado.negocio_fotos f on f.negocio_id = n.id
  where n.id = p_id and f.id = p_foto and privado.con_fotos()
    and (n.dueno_id = auth.uid() or f.id = n.foto and privado.estado_negocio(n) = 'publicado');
  if la_foto is null then
    raise exception 'Esa foto ya no está' using errcode = 'PT404', detail = 'foto';
  end if;
  return la_foto;
end;
$$;
comment on function public.foto_negocio is
  'La foto de un negocio, en base64: la aprobada de uno publicado o, a su dueño, también la que espera. p_foto es la «foto» de la ficha. PT404 si no es para él.';

create function public.control_foto_negocio(p_id uuid, p_foto uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  la_foto text;
begin
  perform public.solo_admin();
  select translate(encode(f.jpg, 'base64'), E'\n', '') into la_foto from privado.negocio_fotos f where f.negocio_id = p_id and f.id = p_foto;
  if la_foto is null then
    raise exception 'Esa foto ya no está' using errcode = 'PT404', detail = 'foto';
  end if;
  return la_foto;
end;
$$;
comment on function public.control_foto_negocio is
  'Solo admin: una foto de un negocio, en base64, en cualquier estado y también con «neg_foto» apagado. p_foto es la «foto» de «datos» o de «antes» en control_negocio().';

-- ---------------------------------------------------------------------------------------------
-- La limpieza. Con un borrador, un rechazado o un vencido se va sola. Falta la de un cambio rechazado que su dueño dejó así.
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('privado.reglas_limpieza()', $v$(32, 'lim_borradores_dias', true,$v$,
  $n$(40, 'lim_borradores_dias', false, 'public.negocios',
     $r$update public.negocios x set propuesta = nullif(x.propuesta - 'foto', '{}'), motivo = case when x.propuesta - 'foto' <> '{}' then x.motivo end$r$,
     $r$x.propuesta ? 'foto' and x.enviado_en is null and x.cambiada_en < $1$r$),
    (32, 'lim_borradores_dias', true,$n$);

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.soltar_fotos, privado.con_fotos, privado.foto_vale from public, anon, authenticated;
revoke execute on function public.subir_foto_negocio, public.foto_negocio, public.control_foto_negocio from public, anon;
grant execute on function public.subir_foto_negocio, public.foto_negocio, public.control_foto_negocio to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
