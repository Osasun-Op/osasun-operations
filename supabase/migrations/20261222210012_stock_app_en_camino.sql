-- T-0024 · parte B (respuestas del propietario a las dudas del PR #64, 22/12/2026): con la app cuenta también lo
-- que va de camino a las tiendas. En la app, una tienda suma cajas solo al recontarlas: lo que se le manda no está en el
-- almacén ni en la tienda hasta su siguiente recuento de esa línea. «En camino» = las cajas de las bolsas y de los
-- envíos (caja_bolsa) a una tienda, terminadas después de su último recuento de esa línea (recuento_tienda_lineas,
-- fijada_en). Si la tienda no ha contado nunca esa línea en la app, solo lo de la ventana de siempre (el reparto hasta
-- las 23:30; el envío hasta las 11:59 del día siguiente, como motor.en_camino_en).
-- R3 como la hoja (propietario, 22/12/2026): el contador de cada línea del +35 % = cajas de todas partes (almacén +
-- tiendas + en camino) − una semana de ventas, como «CAJAS TOTALES HECHAS» (antes, solo las cajas del almacén).
-- Detrás de stock_almacen_activo, como el resto: solo lo usa servidor_stock_app.
--
-- Deshacer: volver a crear motor.datos_hoja_app desde 20261222200012_stock_app_servidor y borrar
-- motor.en_camino_tiendas.

create or replace function motor.en_camino_tiendas(p_ahora timestamptz)
returns table (centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
language sql stable set search_path = '' as $$
  select e.destino_id, x.producto_id, x.formato_id, sum(e.cantidad_hecha)::int
    from public.tareas t
    join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa' and e.cantidad_hecha > 0
    join public.centros_trabajo c on c.id = e.destino_id and c.tipo = 'tienda'
    cross join lateral motor.producto_hoja(e.producto, e.formato) x
    left join lateral (
      select max(l.fijada_en) as en
        from public.recuento_tienda_lineas l join public.recuentos_tienda r on r.id = l.recuento_id
       where r.centro_id = e.destino_id and l.producto_id = x.producto_id and l.formato_id = x.formato_id
         and l.fijada_en <= p_ahora) u on true
   where t.estado = 'hecha' and t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes')
     and t.terminada_en <= p_ahora and x.producto_id is not null and x.formato_id is not null
     and case when u.en is not null then t.terminada_en > u.en
              when t.clave = 'bolsas'
              then p_ahora <= motor.en_local(motor.fecha_local(t.terminada_en),
                                             motor.config_hora('en_camino_reparto_hasta', '23:30'))
                   and t.terminada_en > p_ahora - interval '1 day'
              else p_ahora <= motor.en_local(motor.fecha_local(t.terminada_en) + 1,
                                             motor.config_hora('en_camino_envio_hasta', '11:59'))
                   and t.terminada_en > p_ahora - interval '2 days' end
   group by 1, 2, 3
$$;

-- T-0024 · parte B: con lo que va de camino a las tiendas (por formato, en_camino; en el total de R4) y el contador
-- del +35 % como la hoja.
create or replace function motor.datos_hoja_app(p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  with s as (select * from motor.stock_almacen_esperado(p_ahora)),
  o as (select * from motor.salidas_tiendas_semana(p_ahora)),
  t as (select c.id, c.codigo from public.centros_trabajo c where c.tipo = 'tienda'),
  mt as (select m.centro_id, m.producto_id, m.formato_id, sum(m.cantidad)::int as cajas
           from public.movimientos_stock_tienda m group by 1, 2, 3),
  ec as (select * from motor.en_camino_tiendas(p_ahora)),
  f as (
    select x.producto_id, x.formato_id, fo.nombre, fo.orden, motor.gramos_texto(fo.nombre) as gramos,
           (select s.esperado from s where s.tipo = 'cajas' and s.producto_id = x.producto_id and s.formato_id = x.formato_id)
             as almacen,
           coalesce((select o.consumo from o where o.producto_id = x.producto_id and o.formato_id = x.formato_id), 0) as consumo,
           (select coalesce(jsonb_object_agg(t.codigo, coalesce(mt.cajas, 0)), '{}'::jsonb)
              from t left join mt on mt.centro_id = t.id and mt.producto_id = x.producto_id and mt.formato_id = x.formato_id)
             as tiendas,
           coalesce((select sum(mt.cajas) from mt join t on t.id = mt.centro_id
                      where mt.producto_id = x.producto_id and mt.formato_id = x.formato_id), 0) as en_tiendas,
           coalesce((select sum(ec.cajas) from ec where ec.producto_id = x.producto_id and ec.formato_id = x.formato_id), 0)
             as en_camino
      from motor.lineas_almacen_cajas() x join public.catalogo_formatos fo on fo.id = x.formato_id),
  p as (
    select pr.id, pr.nombre, pr.orden, pr.se_pesa_granel, c.nombre as categoria, c.orden as corden,
           case when pr.se_pesa_granel then (select s.esperado from s where s.tipo = 'granel' and s.producto_id = pr.id) end
             as granel
      from public.catalogo_productos pr join public.catalogo_categorias c on c.id = pr.categoria_id
     where exists (select 1 from f where f.producto_id = pr.id)
        or exists (select 1 from s where s.tipo = 'granel' and s.producto_id = pr.id)),
  pj as (
    select p.*,
           case when (p.se_pesa_granel and p.granel is null) or exists (select 1 from f where f.producto_id = p.id and f.almacen is null)
                then null
                else coalesce(p.granel, 0) + coalesce((select sum((f.almacen + f.en_tiendas + f.en_camino) * coalesce(f.gramos, 1))
                                                         from f where f.producto_id = p.id), 0) end as total,
           coalesce((select sum(f.consumo * coalesce(f.gramos, 1)) from f where f.producto_id = p.id), 0) as necesidad
      from p),
  ex as (
    select e ->> 'producto' as producto, coalesce(e ->> 'formato', '') as formato, e ->> 'motivo' as motivo, x.*
      from public.configuracion k
      cross join lateral jsonb_array_elements(case when jsonb_typeof(k.valor) = 'array' then k.valor else '[]' end) e
      cross join lateral motor.producto_hoja(e ->> 'producto', e ->> 'formato') x
     where k.clave = 'stock_excluidos' and k.centro_id is null)
  select jsonb_build_object(
    'a_las', p_ahora,
    'productos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'nombre', pj.nombre, 'categoria', pj.categoria, 'granel', pj.granel,
               'total', round(pj.total, 2), 'necesidad', round(pj.necesidad, 2),
               'formatos', coalesce((
                 select jsonb_agg(jsonb_build_object('formato', f.nombre, 'gramos', f.gramos, 'almacen', f.almacen,
                                                     'consumo', round(f.consumo, 2), 'tiendas', f.tiendas,
                                                     'en_camino', f.en_camino)
                                  order by f.orden, f.nombre)
                   from f where f.producto_id = pj.id), '[]'::jsonb))
             order by pj.corden, pj.categoria, pj.orden, pj.nombre)
        from pj), '[]'::jsonb),
    'materias_primas', coalesce((
      select jsonb_agg(jsonb_build_object(
               'nombre', m.nombre,
               'gramos', (select s.esperado from s where s.tipo = 'materia_prima' and s.materia_prima_id = m.id),
               'necesidad', round(coalesce((
                  select sum(c.gramos) / 4.0
                    from public.entrada_almacen_consumos c join public.entradas_almacen e on e.id = c.entrada_id
                   where c.materia_prima_id = m.id
                     and motor.fecha_local(e.registrada_en) between motor.fecha_local(p_ahora) - 28
                                                                and motor.fecha_local(p_ahora) - 1), 0), 2))
             order by m.orden, m.nombre)
        from public.materias_primas m where m.activa), '[]'::jsonb),
    -- R3 como la hoja (propietario, 22/12/2026): contador = cajas de todas partes (almacén + tiendas + en camino)
    -- − una semana de ventas; 0 = una semana cubierta. Sin recuento del almacén, sin contador.
    'conteo', coalesce((
      select jsonb_agg(c.x || jsonb_build_object('total', z.total, 'contador', z.total - (c.x ->> 'consumo')::numeric)
                       order by c.n)
        from jsonb_array_elements(motor.datos_stock_app(p_ahora) -> 'lineas') with ordinality c(x, n)
        cross join lateral (
          select case when c.x ->> 'cajas' is not null
                      then (c.x ->> 'cajas')::numeric + coalesce(sum(f.en_tiendas + f.en_camino), 0) end as total
            from f join public.catalogo_productos pr on pr.id = f.producto_id
           where f.formato_id = (c.x ->> 'formato_id')::uuid
             and case when (c.x ->> 'por_categoria')::boolean then pr.categoria_id = (c.x ->> 'categoria_id')::uuid
                      else f.producto_id = (c.x ->> 'producto_id')::uuid end) z), '[]'::jsonb),
    'excluidos', coalesce((
      select jsonb_agg(y.x order by y.x ->> 'producto', y.x ->> 'formato')
        from (
          -- El producto (R4 los excluye por producto) con su formato o, sin formato, «».
          select jsonb_build_object('producto', pr.nombre, 'formato', case when ex.formato = '' then '' else fo.nombre end,
                                    'motivo', ex.motivo) as x
            from ex
            join public.catalogo_productos pr on pr.id = ex.producto_id
                                               or (ex.producto_id is null and pr.categoria_id = ex.categoria_id)
            left join public.catalogo_formatos fo on fo.id = ex.formato_id
           where ex.formato = '' or ex.formato_id is not null
          union
          -- Sin formato: también cada formato del producto (el +35 % excluye por producto y formato).
          select jsonb_build_object('producto', pr.nombre, 'formato', fo.nombre, 'motivo', ex.motivo)
            from ex
            join public.catalogo_productos pr on pr.id = ex.producto_id
                                               or (ex.producto_id is null and pr.categoria_id = ex.categoria_id)
            join public.catalogo_formatos fo on fo.categoria_id = pr.categoria_id
           where ex.formato = '') y), '[]'::jsonb))
$$;

revoke execute on function motor.en_camino_tiendas(timestamptz) from public;
