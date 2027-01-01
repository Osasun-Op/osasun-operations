-- T-0047 — Ventas y stock de las tiendas: en el panel y al preparar el reparto y el envío (propietario, 01/01/2027).
-- 1. resumen_tienda() trae además el stock de ahora de la tienda y sus ventas de ese día. 2. ventas_stock_tiendas(), nueva y de
-- solo lectura, para el operario y Administración: lo que vende y lo que tiene cada tienda de cada producto, con el texto
-- montado. La app no propone cantidades. El cálculo del reparto y del envío, el +35 % y R4 no cambian.
-- Deshacer: quitar con cambia() lo añadido a motor.resumen_tienda_de y borrar las cuatro funciones nuevas.

-- De cada función que ya existe, solo lo que cambia. Cada «antes» tiene que estar una sola vez; si no, se para todo.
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

-- El stock de ahora de cada tienda, por producto y formato: la misma cuenta que motor.stock_tienda (Donosti y Rentería, la
-- suma de las dos, como GIPUZKOA), de todas a la vez.
create function motor.stock_unidades() returns table (unidad uuid, producto_id uuid, formato_id uuid, cajas integer)
language sql stable set search_path to '' as $$
  select u.unidad, m.producto_id, m.formato_id, sum(m.cantidad)::integer
    from public.movimientos_stock_tienda m
    join (select c.id, motor.unidad_stock(c.id) as unidad from public.centros_trabajo c where c.tipo = 'tienda') u on u.id = m.centro_id
   group by 1, 2, 3;
$$;

-- El stock de una tienda para el panel: todos los productos y formatos activos, también a 0, en el orden del catálogo.
create function motor.stock_tienda_json(p_centro uuid) returns jsonb
language sql stable set search_path to '' as $$
  select jsonb_build_object(
    'conjunto', u.id <> p_centro,
    'texto', case when u.id <> p_centro then 'Stock de ' || initcap(lower(u.codigo)) || ': '
                    || (select string_agg(c.nombre, ' y ' order by c.nombre) from public.centros_trabajo c
                         where c.id in (select motor.miembros_stock(u.id))) || ' juntas.' end,
    'cajas', motor.grupos_almacen_cajas((
      select jsonb_agg(jsonb_build_object('producto_id', l.producto_id, 'formato_id', l.formato_id, 'cajas', coalesce(s.cajas, 0)))
        from motor.lineas_almacen_cajas() l
        left join motor.stock_unidades() s on s.unidad = u.id and s.producto_id = l.producto_id and s.formato_id = l.formato_id)))
    from public.centros_trabajo u where u.id = motor.unidad_stock(p_centro);
$$;

-- Lo que vende y lo que tiene cada tienda del reparto y del envío, por producto y formato (con la clave de catalogo()).
-- Vendido = ventas, regalos y entregas de pendientes, sin las anuladas: lo mismo que motor.salidas_tiendas_semana.
-- Reparto: la media del mismo día de la semana en las 4 semanas anteriores (el viernes, más la del sábado), sin contar los
-- días cerrados. Envío: lo de las 4 semanas anteriores ÷ 4.
create function motor.ventas_stock_tiendas_json(p_ahora timestamptz) returns jsonb
language sql stable set search_path to '' as $$
  with hoy as (select motor.fecha_local(p_ahora) as fecha),
  destinos as (
    select t.tipo, c.id, motor.unidad_stock(c.id) as unidad
      from public.configuracion k
      cross join (values ('reparto'), ('envio')) t(tipo)
      cross join lateral jsonb_array_elements_text(k.valor -> t.tipo) x(codigo)
      join public.centros_trabajo c on c.codigo = x.codigo
     where k.clave = 'destinos_reparto' and k.centro_id is null),
  tiendas as (select c.id, motor.unidad_stock(c.id) as unidad from public.centros_trabajo c where c.tipo = 'tienda'),
  vendido as materialized (
    select u.unidad, m.fecha, m.producto_id, m.formato_id, sum(-m.cantidad)::numeric as cajas
      from public.movimientos_stock_tienda m join tiendas u on u.id = m.centro_id cross join hoy h
      left join public.ventas v on v.id = m.venta_id
     where m.fecha between h.fecha - 28 and h.fecha - 1 and m.motivo in ('venta', 'regalo', 'entrega')
       and v.estado is distinct from 'anulada'
     group by 1, 2, 3, 4),
  -- Los días de la media: el de hoy en las 4 semanas anteriores y, si es viernes, también los sábados. Solo los que abrió.
  dias as (
    select u.unidad, s.sabado, h.fecha - 7 * n.n + s.sabado as fecha
      from (select distinct unidad from destinos where tipo = 'reparto') u cross join hoy h
      cross join generate_series(1, 4) n(n) cross join (values (0), (1)) s(sabado)
     where (s.sabado = 0 or extract(isodow from h.fecha) = 5)
       and exists (select 1 from tiendas c where c.unidad = u.unidad and not motor.dia_cerrado(c.id, h.fecha - 7 * n.n + s.sabado))),
  media as (
    select q.unidad, q.producto_id, q.formato_id, sum(q.media) as vende
      from (select x.unidad, x.sabado, v.producto_id, v.formato_id, sum(v.cajas) / x.abiertos as media
              from (select d.*, count(*) over (partition by d.unidad, d.sabado) as abiertos from dias d) x
              join vendido v on v.unidad = x.unidad and v.fecha = x.fecha
             group by x.unidad, x.sabado, x.abiertos, v.producto_id, v.formato_id) q
     group by 1, 2, 3),
  semana as (select v.unidad, v.producto_id, v.formato_id, sum(v.cajas) / 4.0 as vende from vendido v group by 1, 2, 3),
  lineas as (
    select d.tipo, d.id, p.nombre || '|' || f.nombre as clave,
           round(coalesce(case when d.tipo = 'reparto' then m.vende else w.vende end, 0), 1) as vende, coalesce(s.cajas, 0) as tiene
      from destinos d cross join motor.lineas_almacen_cajas() l
      join public.catalogo_productos p on p.id = l.producto_id
      join public.catalogo_formatos f on f.id = l.formato_id
      left join media m on m.unidad = d.unidad and m.producto_id = l.producto_id and m.formato_id = l.formato_id
      left join semana w on w.unidad = d.unidad and w.producto_id = l.producto_id and w.formato_id = l.formato_id
      left join motor.stock_unidades() s on s.unidad = d.unidad and s.producto_id = l.producto_id and s.formato_id = l.formato_id),
  por_tienda as (
    select l.tipo, l.id, jsonb_object_agg(l.clave, jsonb_build_object(
             'vende', trim_scale(l.vende), 'tiene', l.tiene,
             'texto', 'Vende ' || replace(trim_scale(l.vende)::text, '.', ',')
                      || case when l.tipo = 'envio' then ' a la semana' else '' end || ' · tiene ' || replace(l.tiene::text, '-', '−'))) as productos
      from lineas l group by l.tipo, l.id)
  select jsonb_build_object(
    'fecha', (select fecha from hoy),
    'reparto', coalesce((select jsonb_object_agg(t.id, t.productos) from por_tienda t where t.tipo = 'reparto'), '{}'::jsonb),
    'envio', coalesce((select jsonb_object_agg(t.id, t.productos) from por_tienda t where t.tipo = 'envio'), '{}'::jsonb));
$$;

create function motor.api_ventas_stock_tiendas() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare v_error jsonb := motor.persona_actual();  -- el operario o Administración; una tienda, no
begin
  if v_error is not null then return v_error; end if;
  return motor.ventas_stock_tiendas_json(now());
end;
$$;
create function public.ventas_stock_tiendas() returns jsonb
language sql stable set search_path to '' as $$ select motor.api_ventas_stock_tiendas() $$;

revoke all on function motor.stock_unidades(), motor.stock_tienda_json(uuid), motor.ventas_stock_tiendas_json(timestamptz),
  motor.api_ventas_stock_tiendas(), public.ventas_stock_tiendas() from public, anon, authenticated;
grant execute on function motor.api_ventas_stock_tiendas(), public.ventas_stock_tiendas() to authenticated;

select pg_temp.cambia('motor.resumen_tienda_de',
$a$    -- El cierre de caja de ese día o, si no lo hay, el último$a$,
$b$    -- T-0047: lo que tiene ahora la tienda y sus ventas de ese día, como en mis_ventas.
    'stock', motor.stock_tienda_json(c.id),
    'ventas', coalesce((select jsonb_agg(motor.venta_json(v.id) order by v.vendida_en desc, v.creada_en desc)
                          from public.ventas v where v.centro_id = c.id and v.fecha = v_fecha), '[]'::jsonb),
    'resumen_ventas', motor.resumen_ventas(c.id, v_fecha),
    -- El cierre de caja de ese día o, si no lo hay, el último$b$);
