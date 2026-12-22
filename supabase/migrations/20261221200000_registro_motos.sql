-- Registro completo (tarea 1.2): tipo de usuario, teléfono y consentimiento, y la moto de cada motorista.
-- Diseño: docs/03-datos.md (perfiles, motos) y pantallas P02 · P03 de docs/diseno/app.lienzo.json.

-- ---------------------------------------------------------------------------------------------
-- Perfil: lo que faltaba para el alta
-- ---------------------------------------------------------------------------------------------

alter table public.perfiles
  -- El motorista acepta que los clientes con los que viaje vean su teléfono (P03).
  add column telefono_visible boolean not null default false,
  -- Lo pone completar_registro(): sin esto la app lleva al alta (P02 · P03).
  add column registro_completo boolean not null default false,
  add column registrado_en timestamptz;

comment on column public.perfiles.telefono_visible is 'Consentimiento del motorista: su teléfono lo ven los clientes con viaje asignado.';
comment on column public.perfiles.registro_completo is 'true tras completar_registro(); la app no deja pasar del alta sin esto.';

-- La app solo puede escribir las columnas «seguras» de su perfil. Rol, registro y consentimiento se cambian
-- con completar_registro(), que valida todo junto.
revoke insert, update on public.perfiles from authenticated, anon;
grant insert (id, nombre, email, foto_url) on public.perfiles to authenticated;
grant update (nombre, foto_url, telefono, ciudad, ubicacion, ubicacion_en, disponible) on public.perfiles to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Motos: una por motorista
-- ---------------------------------------------------------------------------------------------

create table public.motos (
  motorista_id   uuid primary key references public.perfiles (id) on delete cascade,
  marca          text not null check (char_length(trim(marca)) between 2 and 40),
  chapa          text not null check (char_length(trim(chapa)) between 3 and 15),
  color          text not null check (char_length(trim(color)) between 2 and 20),
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);

comment on table public.motos is 'La moto de cada motorista: lo que el cliente busca en la calle (marca, color y chapa).';

create trigger motos_actualizado_en
before update on public.motos
for each row execute function public.tocar_actualizado_en();

alter table public.motos enable row level security;

-- Cada motorista ve y cambia solo su moto (el cliente la verá por la función de datos cruzados, fase 4).
create policy "ver la propia moto" on public.motos
  for select to authenticated
  using (motorista_id = (select auth.uid()));

create policy "editar la propia moto" on public.motos
  for update to authenticated
  using (motorista_id = (select auth.uid()))
  with check (motorista_id = (select auth.uid()));

create policy "admin ve todas las motos" on public.motos
  for select to authenticated
  using ((select public.es_admin()));

-- Se crea con completar_registro(); después la app puede corregir marca, chapa y color.
revoke insert, update, delete on public.motos from authenticated, anon;
grant update (marca, chapa, color) on public.motos to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Regla: un motorista solo puede estar disponible con teléfono visible y moto
-- ---------------------------------------------------------------------------------------------

create function public.comprobar_disponible() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.disponible and (tg_op = 'INSERT' or not old.disponible) then
    if new.telefono is null or not new.telefono_visible then
      raise exception 'Para estar disponible hace falta un teléfono visible para los clientes'
        using errcode = 'check_violation';
    end if;
    if not exists (select 1 from public.motos m where m.motorista_id = new.id) then
      raise exception 'Para estar disponible hace falta registrar la moto'
        using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;

create trigger perfiles_comprobar_disponible
before insert or update of disponible on public.perfiles
for each row execute function public.comprobar_disponible();

-- ---------------------------------------------------------------------------------------------
-- completar_registro(): el alta en una sola llamada (P02 · P03)
-- ---------------------------------------------------------------------------------------------

-- Cliente:   completar_registro('cliente')
-- Motorista: completar_registro('motorista', '+53 5 123 4567', true, 'Suzuki GN 125', 'P123456', 'Roja')
-- Se puede volver a llamar para cambiar de tipo o corregir los datos.
create function public.completar_registro(
  p_rol              public.rol_usuario,
  p_telefono         text default null,
  p_telefono_visible boolean default false,
  p_marca            text default null,
  p_chapa            text default null,
  p_color            text default null
)
returns public.perfiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  perfil public.perfiles;
begin
  if yo is null then
    raise exception 'Hay que entrar antes de completar el registro' using errcode = 'insufficient_privilege';
  end if;

  if p_rol = 'motorista' then
    if p_telefono is null or trim(p_telefono) = '' then
      raise exception 'El teléfono es obligatorio para los motoristas' using errcode = 'check_violation';
    end if;
    if not p_telefono_visible then
      raise exception 'El motorista tiene que aceptar que sus clientes vean su teléfono' using errcode = 'check_violation';
    end if;
    if p_marca is null or p_chapa is null or p_color is null then
      raise exception 'Faltan los datos de la moto (marca, chapa y color)' using errcode = 'check_violation';
    end if;

    insert into public.motos (motorista_id, marca, chapa, color)
    values (yo, trim(p_marca), upper(trim(p_chapa)), trim(p_color))
    on conflict (motorista_id) do update
      set marca = excluded.marca, chapa = excluded.chapa, color = excluded.color;
  end if;

  update public.perfiles
     set rol = p_rol,
         telefono = case when p_rol = 'motorista' then trim(p_telefono) else coalesce(trim(p_telefono), telefono) end,
         telefono_visible = p_rol = 'motorista' and p_telefono_visible,
         -- Un cliente nunca está disponible (y un motorista empieza sin estarlo).
         disponible = false,
         registro_completo = true,
         registrado_en = coalesce(registrado_en, now())
   where id = yo
  returning * into perfil;

  if perfil.id is null then
    raise exception 'No hay perfil para este usuario: vuelve a entrar' using errcode = 'no_data_found';
  end if;

  return perfil;
end;
$$;

comment on function public.completar_registro is
  'Alta en una llamada: tipo de usuario y, si es motorista, teléfono visible y moto. Valida en el servidor.';

revoke execute on function public.completar_registro from public, anon;
grant execute on function public.completar_registro to authenticated;
