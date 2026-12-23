-- Una prueba por conductor y la lista «Por revisar» (G2). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Un número que ya usó otro conductor no recibe la prueba automática: queda «Por revisar» y lo decide un administrador. Mientras
-- no se cobra, puede trabajar igual que todos y solo queda apuntado. La chapa repetida nunca frena a nadie: solo avisa.

-- ---------------------------------------------------------------------------------------------
-- Números ya usados: un resumen con clave, nunca el número
-- ---------------------------------------------------------------------------------------------

-- Fuera de «public»: la API no la ve. La clave se crea aquí, al azar, y no sale de la base. Si se pierde, no se reconocen los ya
-- usados: no cambiarla.
create schema privado;
revoke all on schema privado from public, anon, authenticated;
create table privado.clave_resumen (
  unica boolean primary key default true check (unica),
  valor text not null default gen_random_uuid()::text || gen_random_uuid()::text
);
alter table privado.clave_resumen enable row level security;
revoke all on privado.clave_resumen from public, anon, authenticated;
insert into privado.clave_resumen default values;

create table public.telefonos_usados (
  resumen    bytea primary key,
  -- El primer conductor que lo usó. Vacío si su cuenta ya no existe: el número sigue contando como usado.
  usuario_id uuid references public.perfiles (id) on delete set null
);
comment on table public.telefonos_usados is 'Números con los que ya entró un conductor. Solo un resumen: de aquí no sale el número.';
create index telefonos_usados_usuario on public.telefonos_usados (usuario_id);

create table public.revisiones (
  id           uuid primary key default gen_random_uuid(),
  usuario_id   uuid not null references public.perfiles (id) on delete cascade,
  tipo         text not null check (tipo in ('telefono_repetido', 'instalacion_repetida', 'chapa_repetida')),
  -- De qué dato es: lo ya revisado no vuelve a salir.
  resumen      bytea not null,
  creada_en    timestamptz not null default now(),
  resuelta_en  timestamptz,
  resuelta_por uuid references auth.users (id) on delete set null,
  decision     text check (decision in ('dar_prueba', 'sin_prueba', 'visto')),
  nota         text check (char_length(nota) <= 300),
  unique (usuario_id, tipo, resumen),
  check ((resuelta_en is null) = (decision is null))
);
comment on table public.revisiones is '«Por revisar» de la app de control. Las crea el servidor y las cierra un administrador.';
create index revisiones_pendientes on public.revisiones (creada_en) where resuelta_en is null;

alter table public.telefonos_usados enable row level security;
alter table public.revisiones enable row level security;
revoke all on public.telefonos_usados, public.revisiones from anon, authenticated;
grant select on public.revisiones to authenticated;
create policy "admin ve lo que hay por revisar" on public.revisiones
  for select to authenticated using ((select public.es_admin()));

create function public.resumen(p_texto text)
returns bytea
language sql
stable
security definer
set search_path = ''
as $$
  select sha256(convert_to(c.valor || p_texto || c.valor, 'UTF8')) from privado.clave_resumen c;
$$;

-- Apunta el número y dice si ya era de otro conductor. Repetirla no duplica nada.
create function public.apuntar_telefono(p_usuario uuid, p_telefono text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  suyo bytea := public.resumen(public.telefono_normal(p_telefono));
begin
  insert into public.telefonos_usados (resumen, usuario_id) values (suyo, p_usuario) on conflict do nothing;
  if exists (select 1 from public.telefonos_usados t where t.resumen = suyo and t.usuario_id = p_usuario) then
    return false;
  end if;
  insert into public.revisiones (usuario_id, tipo, resumen) values (p_usuario, 'telefono_repetido', suyo) on conflict do nothing;
  return true;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- La prueba, una vez
-- ---------------------------------------------------------------------------------------------

create or replace function public.entrar_como_conductor(p_usuario uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  lic public.licencias;
  el_telefono text;
  instalacion text;
  repetido boolean;
begin
  select l.* into lic from public.licencias l
  where l.usuario_id = p_usuario and l.conductor_desde is null for update;
  if not found then
    return;
  end if;
  select p.telefono into el_telefono from public.perfiles p where p.id = p_usuario and p.rol = 'conductor';
  if el_telefono is null then
    return;
  end if;

  repetido := public.apuntar_telefono(p_usuario, el_telefono);
  -- El mismo aparato con la licencia de otro conductor. Con la de un cliente no pasa nada.
  select d.instalacion_id into instalacion from public.dispositivos d where d.id = lic.dispositivo_id;
  if exists (
    select 1 from public.licencias o join public.dispositivos d on d.id = o.dispositivo_id
    where d.instalacion_id = instalacion and o.usuario_id <> p_usuario and o.conductor_desde is not null
  ) then
    insert into public.revisiones (usuario_id, tipo, resumen)
    values (p_usuario, 'instalacion_repetida', public.resumen(instalacion)) on conflict do nothing;
    repetido := true;
  end if;
  -- Quien ya paga no necesita prueba.
  repetido := repetido and lic.tipo = 'prueba';

  update public.licencias l
     set conductor_desde = now(),
         sin_prueba = repetido,
         hasta = case when repetido then greatest(now(), l.desde + interval '1 second')
                      else greatest(l.hasta, now() + make_interval(days => a.dias_prueba)) end
  from public.ajustes a
  where l.id = lic.id;
end;
$$;

-- También al cambiar de número: queda apuntado. Si entró con el cobro ya en marcha y sigue de prueba, es como si hubiera entrado con
-- ese número. A los demás no se les toca nada.
create or replace function public.al_ser_conductor() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.entrar_como_conductor(new.id);
  if tg_op = 'UPDATE' and new.telefono is distinct from old.telefono and public.apuntar_telefono(new.id, new.telefono) then
    update public.licencias l
       set sin_prueba = true, hasta = greatest(now(), l.desde + interval '1 second')
    from public.ajustes a
    where l.usuario_id = new.id and l.tipo = 'prueba' and not l.sin_prueba
      and a.cobro_desde <= now() and l.conductor_desde >= a.cobro_desde
      -- Lo que ya decidió un administrador se queda.
      and not exists (
        select 1 from public.revisiones r
        where r.usuario_id = new.id and r.decision = 'dar_prueba'
          and r.resumen = public.resumen(public.telefono_normal(new.telefono)));
  end if;
  return null;
end;
$$;

create function public.avisar_chapa_repetida() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  la_chapa text := public.chapa_normal(new.chapa);
begin
  if la_chapa <> '' and exists (
    select 1 from public.vehiculos v where v.conductor_id <> new.conductor_id and public.chapa_normal(v.chapa) = la_chapa
  ) then
    insert into public.revisiones (usuario_id, tipo, resumen)
    values (new.conductor_id, 'chapa_repetida', public.resumen(la_chapa)) on conflict do nothing;
  end if;
  return null;
end;
$$;

create trigger vehiculos_chapa_repetida
after insert or update of chapa on public.vehiculos
for each row execute function public.avisar_chapa_repetida();

revoke execute on function public.resumen, public.apuntar_telefono, public.avisar_chapa_repetida from public, anon, authenticated;

-- Los que ya estaban, por orden de alta. No pierden nada: si alguno se repite, solo queda apuntado.
do $$
declare p record;
begin
  for p in
    select x.id, x.telefono from public.perfiles x
    where x.rol = 'conductor' and x.telefono is not null order by x.creado_en, x.id
  loop
    perform public.apuntar_telefono(p.id, p.telefono);
  end loop;
end $$;
insert into public.revisiones (usuario_id, tipo, resumen)
select x.conductor_id, 'chapa_repetida', public.resumen(x.chapa)
from (
  select v.conductor_id, public.chapa_normal(v.chapa) as chapa,
         row_number() over (partition by public.chapa_normal(v.chapa) order by p.creado_en, p.id) as orden
  from public.vehiculos v join public.perfiles p on p.id = v.conductor_id
  where public.chapa_normal(v.chapa) <> ''
) x
where x.orden > 1;

-- ---------------------------------------------------------------------------------------------
-- La causa «numero_repetido»
-- ---------------------------------------------------------------------------------------------

-- Como en 20261224000000; solo distingue a quien espera la revisión de quien tiene que pagar.
create or replace function public.situacion_licencia(p_usuario uuid)
returns table (causa text, vence timestamptz, pausa timestamptz)
language sql
stable
as $$
  select case
           when l.estado = 'desactivada' then l.causa
           when p.rol = 'conductor' and a.cobro_desde <= now() and z.pausa <= now() then
             case when l.sin_prueba and l.tipo = 'prueba' and exists (
               select 1 from public.revisiones r
               where r.usuario_id = l.usuario_id and r.resuelta_en is null and r.tipo <> 'chapa_repetida'
             ) then 'numero_repetido' else 'sin_pagar' end
         end,
         case when d.avisado then z.vence end,
         case when d.avisado then z.pausa end
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id
  cross join public.ajustes a
  cross join lateral public.plazo_licencia(l, a) z
  cross join lateral (
    select p.rol = 'conductor' and a.cobro_desde - make_interval(days => a.dias_aviso_previo) <= now() as avisado
  ) d
  where l.usuario_id = p_usuario;
$$;

-- Como en 20261224000000, con el motivo de «numero_repetido» para las apps ya instaladas.
create or replace function public.verificar_licencia(p_instalacion_id text)
returns table (
  estado         public.estado_licencia,
  tipo           public.tipo_licencia,
  hasta          timestamptz,
  dias_restantes integer,
  este_telefono  boolean,
  motivo         text,
  causa          text,
  pagar_antes    timestamptz,
  cobro_desde    timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    case when s.causa is null then 'activa' when s.causa = 'sin_pagar' then 'caducada' else 'desactivada' end::public.estado_licencia,
    l.tipo,
    s.vence,
    -- Sin plazo, 30 fijos: la primera versión de la app enseña este número y con 7 o menos avisa.
    case when s.vence is null then 30
         else greatest(0, ceil(extract(epoch from (s.vence - now())) / 86400))::integer end,
    -- Una licencia, un teléfono: solo para conductores.
    p.rol = 'cliente' or coalesce(d.instalacion_id = p_instalacion_id, false),
    case when l.estado = 'desactivada' then l.motivo_desactivacion
         when s.causa = 'numero_repetido' then 'Tu número o tu teléfono ya se usó con otra cuenta y lo estamos revisando' end,
    s.causa,
    -- Antes de empezar el cobro, a todos los que ya estaban; después, en los últimos días y en el margen, a quien le toque pagar.
    case
      when s.causa is not null then null
      when a.cobro_desde > now() then s.vence
      when s.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()
           and public.llega_al_minimo(l.usuario_id, s.vence)
        then case when s.vence > now() then s.vence else s.pausa end
    end,
    case when s.causa is null and s.vence is not null and a.cobro_desde > now() then a.cobro_desde end
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id
  cross join public.ajustes a
  cross join lateral public.situacion_licencia(l.usuario_id) s
  left join public.dispositivos d on d.id = l.dispositivo_id
  where l.usuario_id = (select auth.uid());
$$;

-- ---------------------------------------------------------------------------------------------
-- «Por revisar» en la app de control
-- ---------------------------------------------------------------------------------------------

create function public.control_por_revisar(p_desde integer default 0, p_limite integer default 31)
returns table (
  id         uuid,
  tipo       text,
  creada_en  timestamptz,
  usuario_id uuid,
  nombre     text,
  telefono   text,
  chapa      text,
  en_pausa   boolean,
  otros      jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  if not public.es_admin() then
    raise exception 'Solo para administradores' using errcode = 'insufficient_privilege';
  end if;
  return query
    select r.id, r.tipo, r.creada_en, p.id, p.nombre, p.telefono, v.chapa, not public.licencia_activa(p.id),
           -- Con quién coincide. Vacío: esa cuenta ya no existe o ya no tiene ese dato.
           (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'nombre', o.nombre, 'creado_en', o.creado_en)
                                      order by o.creado_en, o.id), '[]')
            from public.perfiles o
            where o.id <> p.id and case r.tipo
              when 'telefono_repetido' then exists (
                select 1 from public.telefonos_usados t where t.resumen = r.resumen and t.usuario_id = o.id)
              when 'chapa_repetida' then exists (
                select 1 from public.vehiculos x
                where x.conductor_id = o.id and public.resumen(public.chapa_normal(x.chapa)) = r.resumen)
              else exists (
                select 1 from public.licencias l join public.dispositivos d on d.id = l.dispositivo_id
                where l.usuario_id = o.id and l.conductor_desde is not null and public.resumen(d.instalacion_id) = r.resumen)
            end)
    from public.revisiones r
    join public.perfiles p on p.id = r.usuario_id
    left join public.vehiculos v on v.conductor_id = p.id
    where r.resuelta_en is null
    order by r.creada_en, r.id
    offset greatest(coalesce(p_desde, 0), 0)
    limit least(greatest(coalesce(p_limite, 31), 1), 101);
end;
$$;

comment on function public.control_por_revisar is 'Solo admin: lo pendiente, lo más antiguo primero, y con quién coincide.';

-- p_decision: «dar_prueba» o «sin_prueba» (número o aparato repetido; cierra las dos cosas a la vez) o «visto» (chapa).
create function public.control_resolver_revision(p_id uuid, p_decision text, p_nota text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  rev public.revisiones;
begin
  if not public.es_admin() then
    raise exception 'Solo para administradores' using errcode = 'insufficient_privilege';
  end if;
  select * into rev from public.revisiones r where r.id = p_id for update;
  if not found then
    raise exception 'Eso ya no está por revisar' using errcode = 'PT404';
  end if;
  if (case when rev.tipo = 'chapa_repetida' then p_decision = 'visto'
           else p_decision in ('dar_prueba', 'sin_prueba') end) is not true then
    raise exception 'Esa decisión no vale aquí' using errcode = 'invalid_parameter_value';
  end if;
  if rev.resuelta_en is not null then
    if rev.decision = p_decision then
      return;
    end if;
    raise exception 'Ya se decidió otra cosa: actualiza la lista' using errcode = 'PT409';
  end if;

  update public.revisiones r
     set resuelta_en = now(), resuelta_por = auth.uid(), decision = p_decision, nota = nullif(trim(p_nota), '')
   where r.resuelta_en is null
     and (r.id = rev.id or rev.tipo <> 'chapa_repetida' and r.usuario_id = rev.usuario_id and r.tipo <> 'chapa_repetida');

  if p_decision = 'dar_prueba' then
    update public.licencias l
       set sin_prueba = false, hasta = greatest(l.hasta, now() + make_interval(days => a.dias_prueba))
    from public.ajustes a
    where l.usuario_id = rev.usuario_id and l.sin_prueba;
  end if;
end;
$$;

comment on function public.control_resolver_revision is 'Solo admin: decide algo de «Por revisar». Repetirla no cambia nada.';

revoke execute on function public.control_por_revisar, public.control_resolver_revision from public, anon;
grant execute on function public.control_por_revisar, public.control_resolver_revision to authenticated;
