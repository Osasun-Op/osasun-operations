-- T-0041 — El panel, sin «almacen_ahora» (decisión del propietario, 30/12/2026).
-- El panel no lo enseña desde el 29/10/2026 y era casi todo lo que tardaba `estado_actual`, que se pide en cada refresco.
-- Lo demás de la respuesta, igual. `motor.almacen_ahora_de` y `motor.api_almacen_ahora` se quedan: con ellas se
-- comprueban las cuentas del almacén (pruebas 19, 58 y 66) y se puede deshacer.
-- Deshacer: volver a crear la función como está en 20261028160000_almacen_ahora.
create or replace function public.estado_actual()
returns jsonb language sql set search_path = '' as $$
  select motor.api_estado_actual()
$$;
