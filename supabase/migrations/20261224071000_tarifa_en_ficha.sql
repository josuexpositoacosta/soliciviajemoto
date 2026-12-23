-- Tarifa orientativa en la ficha pública (T1). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Sale en numeros_de_ficha(), al abrir una ficha, y no en la lista: allí iría en cada una de las hasta 60 y se quedaría 7 días en el
-- teléfono del cliente, aunque el conductor la cambiara o la ocultara.

-- En perfiles, como ficha_telefono y ficha_chapa: se conserva al apagar la ficha.
alter table public.perfiles
  add column tarifa        numeric(10, 2) check (tarifa > 0 and tarifa <= 10000000),
  add column tarifa_moneda text check (tarifa_moneda ~ '^[A-Z]{3}$'),
  add column tarifa_por    text check (tarifa_por in ('viaje', 'km')),
  add column ficha_tarifa  boolean not null default true,
  add constraint perfiles_tarifa_entera check (num_nulls(tarifa, tarifa_moneda, tarifa_por) in (0, 3));
comment on column public.perfiles.tarifa is 'Orientativa: no obliga. Vacía = no tiene. Se cambia con poner_tarifa().';
comment on column public.perfiles.ficha_tarifa is 'La tarifa sale en su ficha pública. Se cambia con ensenar_en_ficha().';

create function public.poner_tarifa(p_importe numeric, p_moneda text, p_por text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_importe numeric := round(p_importe, 2);
  la_moneda text := upper(trim(p_moneda));
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  -- Quitarla se puede siempre.
  if num_nulls(p_importe, p_moneda, p_por) < 3 then
    if (el_importe > 0 and el_importe <= 10000000) is not true then
      raise exception 'La tarifa tiene que ser mayor que 0 y como mucho 10 000 000' using errcode = 'check_violation';
    end if;
    if (la_moneda ~ '^[A-Z]{3}$') is not true then
      raise exception 'La moneda son tres letras, por ejemplo CUP' using errcode = 'check_violation';
    end if;
    if (p_por in ('viaje', 'km')) is not true then
      raise exception 'La tarifa es por viaje o por km' using errcode = 'check_violation';
    end if;
    if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'conductor') then
      raise exception 'La tarifa es para conductores' using errcode = 'check_violation';
    end if;
    if not public.permiso_conductor(yo, 'tarifa_en_ficha') then
      raise exception 'Ahora no se puede poner tarifa en la ficha' using errcode = 'check_violation';
    end if;
  end if;
  update public.perfiles p set tarifa = el_importe, tarifa_moneda = la_moneda, tarifa_por = p_por where p.id = yo;
end;
$$;
comment on function public.poner_tarifa is
  'El conductor pone su tarifa orientativa, por «viaje» o por «km»; todo vacío la quita. Enseñarla o no: ensenar_en_ficha().';

-- Se borra la anterior: con las dos, una llamada sin p_tarifa sería ambigua. La app anterior la llama igual.
drop function public.ensenar_en_ficha(boolean, boolean);

create function public.ensenar_en_ficha(
  p_telefono boolean default null,
  p_chapa    boolean default null,
  p_tarifa   boolean default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  update public.perfiles p
     set ficha_telefono = coalesce(p_telefono, p.ficha_telefono),
         ficha_chapa = coalesce(p_chapa, p.ficha_chapa),
         ficha_tarifa = coalesce(p_tarifa, p.ficha_tarifa)
   where p.id = yo;
end;
$$;
comment on function public.ensenar_en_ficha is
  'El conductor enseña u oculta en su ficha el teléfono, la chapa y la tarifa. Lo que va vacío no cambia. Vale también con la ficha apagada.';

-- Solo se añade la tarifa. Sobre la que hay, y no copiada de su archivo: 20261224040000 le cambió un texto.
do $$
declare
  cuerpo text := pg_get_functiondef('public.numeros_de_ficha(text)'::regprocedure);
  viejo constant text := $v$'chapa', case when p.ficha_chapa then v.chapa end))$v$;
begin
  if (length(cuerpo) - length(replace(cuerpo, viejo, ''))) <> length(viejo) then
    raise exception 'numeros_de_ficha() no es la esperada';
  end if;
  execute replace(cuerpo, viejo, $n$'chapa', case when p.ficha_chapa then v.chapa end,
             'tarifa', case when p.ficha_tarifa and p.tarifa is not null and public.permiso_conductor(p.id, 'tarifa_en_ficha')
                            then jsonb_build_object('importe', trim_scale(p.tarifa), 'moneda', p.tarifa_moneda, 'por', p.tarifa_por) end))$n$);
end $$;
comment on function public.numeros_de_ficha is
  'Teléfono, chapa y tarifa de una ficha, lo que su conductor enseñe. «contada: false» = apuntada, hay que llamar otra vez. 30 fichas por hora.';

revoke execute on function public.poner_tarifa, public.ensenar_en_ficha from public, anon;
grant execute on function public.poner_tarifa, public.ensenar_en_ficha to authenticated;
