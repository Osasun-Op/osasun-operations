-- T-0040 — El pedido de cliente para una tienda entra en su stock, como el reparto (decisión del propietario, 30/12/2026).
-- Antes salía del almacén y no entraba en ningún sitio («los pedidos de cliente no son stock», T-0026).
--   · motor.en_camino_tiendas: desde que sale del almacén, sus cajas van de camino a la tienda, como las de la bolsa.
--   · motor.recibir_envio_stock: al apuntar la reposición o confirmar el envío, suman a su stock con las demás. Si la tienda
--     marca que falta el pedido, no suma.
-- Al recogerlo el cliente, la tienda lo vende como siempre. No toca datos guardados: lo ya recibido no se vuelve a recibir.
-- Deshacer: volver a crear motor.en_camino_tiendas y motor.recibir_envio_stock como están en 20261231084626_apartadas_y_atascados.

create or replace function motor.en_camino_tiendas(p_ahora timestamp with time zone)
 RETURNS TABLE(centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma; la bolsa del reparto a una tienda
  -- con ventas en la tablet, hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho (lo recibido pasa
  -- a su stock); a las demás, como hasta ahora. T-0040: también los pedidos de cliente que se dejan en la tienda.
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
      from (select distinct el.tarea_id, el.destino_id from el) d),
  caja as (
  select el.unidad, ho.producto_id, ho.formato_id, el.cajas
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
  union all
  -- T-0043: los atascados recogidos para otra tienda del reparto, hasta que los recibe (7 días como mucho).
  select motor.unidad_stock(a.pedido_por), x.producto_id, x.formato_id, a.cantidad
    from public.atascados a cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and a.pedido_por is not null and a.peticion_id is null
     and a.terminado_en <= p_ahora and a.terminado_en > p_ahora - interval '7 days'
     and (a.recibido_en is null or a.recibido_en > p_ahora)
     and x.producto_id is not null and x.formato_id is not null
  union all
  -- … y los que van en un envío: están en el almacén hasta que sale; desde ahí, de camino hasta que la tienda lo confirma.
  select motor.unidad_stock(a.pedido_por), x.producto_id, x.formato_id, a.cantidad
    from public.atascados a
    join public.peticiones_tienda p on p.id = a.peticion_id
    join public.repartos rp on rp.id = p.reparto_id
    join public.tareas t on t.id = (rp.resultado -> 'tareas' ->> 'bolsas')::uuid
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and a.pedido_por is not null and t.estado = 'hecha'
     and t.terminada_en <= p_ahora and t.terminada_en > p_ahora - interval '7 days' and t.terminada_en > a.terminado_en
     and not exists (select 1 from public.bolsas_tienda b
                      where b.reparto_id = rp.id and b.reposicion_en <= p_ahora
                        and coalesce(motor.destino_envio(b.centro_id), b.centro_id)
                            = (select d.destino_id from motor.destino_peticion(a.pedido_por) d))
     and x.producto_id is not null and x.formato_id is not null)
  select caja.unidad, caja.producto_id, caja.formato_id, sum(caja.cajas)::int from caja group by 1, 2, 3
$$;

create or replace function motor.recibir_envio_stock(p_bolsa uuid, p_ahora timestamp with time zone, p_persona_tienda uuid, p_nombre text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  b public.bolsas_tienda;
  v_tipo text;
  v_destino uuid;
  v_contenido jsonb;
begin
  select * into b from public.bolsas_tienda where id = p_bolsa;
  if b.id is null then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('recibir:' || b.id, 0));
  select r.tipo into v_tipo from public.repartos r where r.id = b.reparto_id;
  v_destino := coalesce(motor.destino_envio(b.centro_id), b.centro_id);
  v_contenido := motor.bolsa_contenido(b.reparto_id, v_destino);

  -- Lo recibido en la tienda.
  if motor.ventas_activas(b.centro_id)
     and not exists (select 1 from public.movimientos_stock_tienda m
                      where m.bolsa_tienda_id = b.id and m.motivo in ('envio', 'reparto')) then
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                                 persona_tienda_id, nombre, creado_en, bolsa_tienda_id)
    select b.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, sum(s.cantidad)::int,
           case when v_tipo = 'envio' then 'envio' else 'reparto' end, p_persona_tienda, p_nombre, p_ahora, b.id
      from (
        -- Lo enviado, y lo que falta o sobra de cada caja de la lista (por su clave).
        select c ->> 'producto' as producto, c ->> 'formato' as formato,
               (c ->> 'cantidad')::int
               - coalesce((select sum((f ->> 'cantidad')::int) from jsonb_array_elements(coalesce(b.faltan, '[]')) f
                            where f ->> 'clave' = c ->> 'clave'), 0)
               + coalesce((select sum((f ->> 'cantidad')::int) from jsonb_array_elements(coalesce(b.sobran, '[]')) f
                            where f ->> 'clave' = c ->> 'clave'), 0) as cantidad
          from jsonb_array_elements(v_contenido -> 'productos') c
        union all
        -- T-0040: los pedidos de cliente que se dejan en la tienda (salvo los que faltan, enteros).
        select l ->> 'producto', l ->> 'formato', (l ->> 'cantidad')::int
          from jsonb_array_elements(v_contenido -> 'pedidos') c
          cross join lateral jsonb_array_elements(c -> 'lineas') l
         where not exists (select 1 from jsonb_array_elements(coalesce(b.faltan, '[]')) f where f ->> 'clave' = c ->> 'clave')
        union all
        -- Lo que ha llegado y no estaba en la lista («de_mas:producto|formato»).
        select split_part(substr(f ->> 'clave', 8), '|', 1), split_part(substr(f ->> 'clave', 8), '|', 2), (f ->> 'cantidad')::int
          from jsonb_array_elements(coalesce(b.sobran, '[]')) f where f ->> 'clave' like 'de_mas:%') s
      cross join lateral motor.producto_hoja(s.producto, s.formato) x
     where x.producto_id is not null and x.formato_id is not null
     group by x.producto_id, x.formato_id
    having sum(s.cantidad) <> 0;
  end if;

  -- Lo que la bolsa trae de otra tienda (R1e): sale de esa tienda.
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en,
                                               bolsa_tienda_id)
  select (d ->> 'origen_id')::uuid, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, -sum((d ->> 'cantidad')::int)::int,
         'traspaso', p_ahora, b.id
    from jsonb_array_elements(v_contenido -> 'productos') c
    cross join lateral jsonb_array_elements(coalesce(c -> 'de', '[]')) d
    cross join lateral motor.producto_hoja(c ->> 'producto', c ->> 'formato') x
   where x.producto_id is not null and x.formato_id is not null and motor.ventas_activas((d ->> 'origen_id')::uuid)
     and not exists (select 1 from public.movimientos_stock_tienda m
                      where m.bolsa_tienda_id = b.id and m.motivo = 'traspaso')
   group by 1, 3, 4;

  -- Los atascados que había pedido una tienda por envío: entran en esa tienda (salvo si faltan).
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en,
                                               bolsa_tienda_id, atascado_id)
  select p.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, a.cantidad, 'atascado', p_ahora, b.id, a.id
    from public.peticiones_tienda p
    join public.atascados a on a.peticion_id = p.id
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where p.reparto_id = b.reparto_id and p.tipo = 'atascado'
     and (select d.destino_id from motor.destino_peticion(p.centro_id) d) = v_destino
     and x.producto_id is not null and x.formato_id is not null and motor.ventas_activas(p.centro_id)
     and not exists (select 1 from jsonb_array_elements(coalesce(b.faltan, '[]')) f
                      where upper(f ->> 'clave') = upper('peticion:' || p.texto))
     and not exists (select 1 from public.movimientos_stock_tienda m where m.atascado_id = a.id and m.cantidad > 0);
  update public.atascados a set recibido_en = p_ahora
    from public.peticiones_tienda p
   where p.reparto_id = b.reparto_id and p.tipo = 'atascado' and a.peticion_id = p.id and a.recibido_en is null
     and exists (select 1 from public.movimientos_stock_tienda m where m.atascado_id = a.id and m.bolsa_tienda_id = b.id);
end;
$$;
