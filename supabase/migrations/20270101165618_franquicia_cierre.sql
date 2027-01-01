-- T-0046 · punto 10 (propietario, 01/01/2027): cada cierre de caja dice si es de una franquicia, para pintarlas en su color.
-- Solo se añade el campo. Deshacer: volver a motor.cierre_caja_json de 20270101161308_datos_panel.
create or replace function motor.cierre_caja_json(k public.cierres_caja) returns jsonb
language sql stable set search_path to '' as $$
  select jsonb_build_object(
           'fecha', k.fecha, 'tienda_id', k.centro_id, 'tienda', (select c.nombre from public.centros_trabajo c where c.id = k.centro_id),
           -- T-0046 · punto 10: la misma regla que separa propias y franquicias en los totales (el cierre de caja corto).
           'franquicia', motor.cierre_corto(k.centro_id),
           'z', k.z, 'ventas', k.ventas, 'efectivo', k.efectivo, 'glovo', k.glovo, 'por', k.nombre, 'guardado_en', k.guardado_en,
           -- T-0021 · Tarea 50: con las ventas en la tablet, la tarjeta de la app y si coincidía con la Z (y por qué no).
           'tarjeta', k.tarjeta, 'coincide', k.coincide, 'motivo', k.motivo,
           -- T-0046: lo vendido, comparado con un día normal, y si Administración ya la ha revisado.
           'vendido', k.vendido,
           'comparacion', motor.comparacion_json(k.vendido, motor.media_mismo_dia(k.centro_id, k.fecha), k.fecha),
           'revisada', case when k.revisada_en is not null then jsonb_build_object(
             'por', (select p.nombre from public.personas p where p.id = k.revisada_por), 'en', k.revisada_en) end);
$$;
