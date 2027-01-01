-- T-0036 (propietario, 01/01/2027): en las franquicias no se controla el efectivo, así que no sale el aviso de la bolsa. La
-- misma regla que separa propias y franquicias en los totales (motor.cierre_corto). Lo demás, igual.
-- Deshacer: volver a motor.aviso_efectivo de 20270101175926_ventas_tras_cierre.
create or replace function motor.aviso_efectivo(v public.ventas) returns text
language sql stable set search_path to '' as $$
  select case when v.forma_pago <> 'efectivo' or v.total <= 0 or not (v.tras_cierre or v.anulada_tras_cierre)
                or motor.cierre_corto(v.centro_id) then null
              when v.estado = 'valida' and v.tras_cierre
                then 'Mete también estos ' || motor.euros(v.total) || ' en la bolsa del efectivo.'
              when v.estado = 'anulada' and v.anulada_tras_cierre
                then 'Saca estos ' || motor.euros(v.total) || ' de la bolsa del efectivo.' end;
$$;
