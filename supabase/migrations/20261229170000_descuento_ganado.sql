-- 8D7: quien ya ganó el descuento por invitar lo conserva aunque se apague «Invitar» (decidido el 29-12-2026).
-- El % que le toca ahora; vacío = ninguno. No mira si la función está encendida: para quitárselo a todos, el ajuste a 0 %. Si hay más de
-- un descuento (niveles, 8H1), aquí se elige el mayor.
-- «Activo»: llegó al mínimo de su mes, contado hasta que vence o hasta hoy.
create or replace function privado.descuento_de(p_usuario uuid)
returns integer
language plpgsql
stable
set search_path = ''
as $$
declare
  v jsonb;
begin
  v := privado.valores_funcion('referidos');
  if (v ->> 'ref_descuento')::integer = 0
     or (select count(*) from public.referidos r where r.invita_id = p_usuario and r.estado = 'cuenta') < (v ->> 'ref_meta_2')::integer
     or not privado.puede_ganar(p_usuario) then
    return null;
  end if;
  return (
    select (v ->> 'ref_descuento')::integer
    from public.licencias l cross join public.ajustes a cross join lateral public.plazo_licencia(l, a) z
    where l.usuario_id = p_usuario
      and (public.llega_al_minimo(p_usuario, z.vence) or z.vence > now() and public.llega_al_minimo(p_usuario, now())));
end;
$$;
