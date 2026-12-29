-- Urgencia del 29/12/2026 — «Lo que va de camino a las tiendas», rápido.
--
-- «Modificar reparto» daba error del servidor: servidor_stock_app (lo que lee la función catalogo) tardaba unos 5 s y a
-- veces se cortaba por el límite de 8 s («canceling statement due to statement timeout»). De esos 5 s, 4,5 eran de
-- motor.en_camino_tiendas: buscaba el nombre de la hoja (motor.producto_hoja) por cada caja de cada bolsa del histórico,
-- también las de semanas atrás, y solo después descartaba las que ya no van de camino.
--
-- Ahora: primero se quedan las bolsas que pueden ir de camino, y cada nombre se busca una sola vez. Las reglas y el
-- resultado son los mismos (T-0026, 20261223100012). La prueba 62 compara las dos versiones.
--
-- Deshacer: volver a crear motor.en_camino_tiendas como en 20261223100012_stock_tiendas_entradas_salidas. No hay tablas
-- ni datos nuevos.

create or replace function motor.en_camino_tiendas(p_ahora timestamptz)
returns table (centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
language sql stable set search_path = '' as $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma; la bolsa del reparto a una tienda
  -- con ventas en la tablet, hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho (lo recibido pasa
  -- a su stock); a las demás, como hasta ahora; sin los pedidos de cliente.
  with de as materialized (
    select c.id, motor.unidad_stock(c.id) as unidad, coalesce(motor.ventas_activas(c.id), false) as ventas,
           exists (select 1 from public.recuentos_tienda r join public.recuento_tienda_lineas l on l.recuento_id = r.id
                    where r.centro_id = c.id and l.fijada_en <= p_ahora) as recontada
      from public.centros_trabajo c where c.tipo in ('tienda', 'destino')),
  -- Las bolsas que pueden ir de camino: las de los últimos 7 días y, en una tienda sin ventas en la tablet pero con
  -- recuento, también las de antes (cuentan desde su último recuento).
  el as materialized (
    select t.id as tarea_id, t.clave, t.terminada_en, e.destino_id, de.unidad, de.ventas, e.producto, e.formato,
           sum(e.cantidad_hecha) as cajas
      from public.tareas t
      join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa' and e.cantidad_hecha > 0
                                   and coalesce(e.lote, '') not like 'pedido:%'
      join de on de.id = e.destino_id
     where t.estado = 'hecha' and t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes')
       and t.terminada_en <= p_ahora
       and (t.terminada_en > p_ahora - interval '7 days'
            or (t.clave = 'bolsas' and not de.ventas and de.recontada))
     group by 1, 2, 3, 4, 5, 6, 7, 8),
  -- Cada nombre de la hoja, una sola vez.
  ho as materialized (
    select n.producto, n.formato, x.producto_id, x.formato_id
      from (select distinct el.producto, el.formato from el) n
      cross join lateral motor.producto_hoja(n.producto, n.formato) x
     where x.producto_id is not null and x.formato_id is not null),
  -- Cuándo la recibió la tienda (reposición apuntada o envío confirmado).
  rc as materialized (
    select d.tarea_id, d.destino_id,
           (select min(b.reposicion_en)
              from public.repartos rp join public.bolsas_tienda b on b.reparto_id = rp.id
             where (rp.resultado -> 'tareas' ->> 'bolsas')::uuid = d.tarea_id
               and coalesce(motor.destino_envio(b.centro_id), b.centro_id) = d.destino_id) as en
      from (select distinct el.tarea_id, el.destino_id from el) d)
  select el.unidad, ho.producto_id, ho.formato_id, sum(el.cajas)::int
    from el
    join ho on ho.producto = el.producto and ho.formato is not distinct from el.formato
    join rc on rc.tarea_id = el.tarea_id and rc.destino_id = el.destino_id
    left join lateral (
      select max(l.fijada_en) as en
        from public.recuento_tienda_lineas l join public.recuentos_tienda r on r.id = l.recuento_id
       where r.centro_id = el.destino_id and l.producto_id = ho.producto_id and l.formato_id = ho.formato_id
         and l.fijada_en <= p_ahora) u on true
   where case when el.clave <> 'bolsas'
              then (rc.en is null or rc.en > p_ahora) and el.terminada_en > p_ahora - interval '7 days'
              when el.ventas
              then (rc.en is null or rc.en > p_ahora) and (u.en is null or el.terminada_en > u.en)
                   and el.terminada_en > p_ahora - interval '7 days'
              when u.en is not null then el.terminada_en > u.en
              else p_ahora <= motor.en_local(motor.fecha_local(el.terminada_en),
                                             motor.config_hora('en_camino_reparto_hasta', '23:30'))
                   and el.terminada_en > p_ahora - interval '1 day' end
   group by 1, 2, 3
$$;
