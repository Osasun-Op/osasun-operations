-- T-0047 · Rápido: el grupo de cada tienda (Donosti y Rentería, juntas) se calcula una vez por tienda y no en cada movimiento.
-- Los datos no cambian. Deshacer: volver a las dos funciones de 20270101185357_ventas_stock_tiendas.

create function pg_temp.cambia(p_funcion text, variadic p_pares text[]) returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_funcion::regproc);
  i integer;
begin
  for i in 1 .. array_length(p_pares, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p_pares[i], ''))) <> length(p_pares[i]) then
      raise exception 'cambia %: «%» no está una sola vez', p_funcion, p_pares[i];
    end if;
    v_def := replace(v_def, p_pares[i], p_pares[i + 1]);
  end loop;
  execute v_def;
end;
$f$;

create or replace function motor.stock_unidades() returns table (unidad uuid, producto_id uuid, formato_id uuid, cajas integer)
language sql stable set search_path to '' as $$
  with u as materialized (select c.id, motor.unidad_stock(c.id) as unidad from public.centros_trabajo c where c.tipo = 'tienda')
  select u.unidad, m.producto_id, m.formato_id, sum(m.cantidad)::integer
    from public.movimientos_stock_tienda m join u on u.id = m.centro_id
   group by 1, 2, 3;
$$;

select pg_temp.cambia('motor.ventas_stock_tiendas_json',
$a$  tiendas as (select$a$, $b$  tiendas as materialized (select$b$,
$a$  lineas as (
$a$, $b$  stock as materialized (select * from motor.stock_unidades()),
  lineas as (
$b$,
$a$left join motor.stock_unidades() s$a$, $b$left join stock s$b$);
