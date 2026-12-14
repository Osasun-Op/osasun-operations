-- T-0021 · Tarea 50 (respuesta del propietario del 14/12/2026 a la duda 2 del PR #59): el panel enseña también si el
-- cierre de caja coincidía con la Z. cierres_caja() (Administración, «Tiendas → Cierres de caja») trae además, en cada
-- cierre, tarjeta, coincide y motivo. Con las ventas en la tablet: los de la app y la respuesta de la tienda
-- (cuadrar_caja); en los cierres apuntados a mano (cerrar_caja), null. Solo se añaden claves: lo demás no cambia.
-- Deshacer: volver a crear motor.cierres_caja_de como estaba (20261103091220).

create or replace function motor.cierres_caja_de(p_desde date, p_hasta date, p_centro uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('cierres', coalesce(jsonb_agg(jsonb_build_object(
           'fecha', k.fecha, 'tienda_id', k.centro_id, 'tienda', c.nombre, 'z', k.z, 'ventas', k.ventas,
           'efectivo', k.efectivo, 'glovo', k.glovo, 'por', k.nombre, 'guardado_en', k.guardado_en,
           -- T-0021 · Tarea 50: con las ventas en la tablet, la tarjeta de la app y si coincidía con la Z (y por qué no).
           'tarjeta', k.tarjeta, 'coincide', k.coincide, 'motivo', k.motivo)
           order by k.fecha desc, c.nombre), '[]'::jsonb))
    from public.cierres_caja k join public.centros_trabajo c on c.id = k.centro_id
   where k.fecha between p_desde and p_hasta and (p_centro is null or k.centro_id = p_centro)
$$;
