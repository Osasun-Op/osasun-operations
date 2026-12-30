-- Urgencia 30/12/2026 — El stock del almacén, sin buscar el mismo nombre miles de veces.
--
-- De 11:01 a 11:09 el servidor de pruebas se quedó sin fuerza y se cortaron 106 consultas por el límite de 8 s. El
-- servidor era el más pequeño (el propietario lo ha subido a Small), y el panel gastaba unos 0,5 s de procesador en cada
-- refresco: estado_actual lleva «almacen_ahora», que recorre dos veces motor.movimientos_stock_almacen, y esta llamaba a
-- motor.producto_hoja una vez por cada línea producida o salida. Cuanto más antiguo es el último recuento de alguna
-- línea, más líneas: con 60 días tardaba 3,8 s.
--
-- Ahora cada nombre (producto y formato, tal como viene escrito) se busca una sola vez. Mismas filas, mismas reglas y
-- mismos permisos (create or replace). La prueba 67 la compara con la de antes. No hay tablas, índices ni datos nuevos.
--
-- Deshacer: volver a crear motor.movimientos_stock_almacen como estaba en 20261223100012_stock_tiendas_entradas_salidas.

create or replace function motor.movimientos_stock_almacen(p_desde timestamptz)
returns table (en timestamptz, tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, cantidad numeric,
               motivo text, origen_id uuid)
language sql stable set search_path = '' as $$
  -- Las líneas que cuentan, con el nombre como viene escrito.
  with producidas as materialized (
    select e.id, e.terminado_en as en, e.producto, e.formato,
           case when e.lote = 'pedido' then least(e.cantidad_hecha, coalesce((e.calculo ->> 'haz')::int, e.cantidad_hecha))
                else e.cantidad_hecha end as cajas
      from public.tarea_elementos e
     where e.tipo = 'referencia_produccion' and e.estado = 'hecho' and e.terminado_en > p_desde),
  salidas as materialized (
    select e.id, t.terminada_en as en, e.producto, e.formato, e.cantidad_hecha as cajas
      from public.tareas t
      join public.tarea_elementos e on e.tarea_id = t.id
     where t.estado = 'hecha' and t.terminada_en > p_desde and e.cantidad_hecha > 0
       and ((t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') and e.tipo = 'caja_bolsa')
            or (t.clave like 'pedido_nacex%' and e.tipo = 'referencia_produccion'))),
  -- Cada nombre se busca en el catálogo una sola vez (antes, una vez por línea).
  nombres as materialized (
    select n.producto, n.formato, x.producto_id, x.categoria_id, x.formato_id
      from (select p.producto, p.formato from producidas p union select s.producto, s.formato from salidas s) n
      cross join lateral motor.producto_hoja(n.producto, n.formato) x),
  prod as (
    select p.id, p.en, x.producto_id, x.categoria_id, x.formato_id, p.cajas
      from producidas p
      join nombres x on x.producto = p.producto and x.formato = p.formato),
  hecho as (
    select p.en, p.producto_id, p.formato_id, p.cajas, p.id, 'produccion'::text as motivo from prod p
     where p.producto_id is not null and p.formato_id is not null and p.cajas > 0
    union all
    select p.en, v.producto_id, p.formato_id, v.cajas, p.id, 'produccion'
      from prod p join public.produccion_variedades v on v.elemento_id = p.id
     where p.producto_id is null and p.formato_id is not null
    union all
    select e.registrada_en, e.producto_id, e.formato_id, e.cantidad::int, e.id, 'produccion_a_mano'
      from public.entradas_almacen e where e.tipo = 'produccion' and e.registrada_en > p_desde)
  select e.registrada_en, case when e.tipo = 'unidades' then 'cajas' else e.tipo end, e.producto_id, e.formato_id,
         e.materia_prima_id, e.cantidad, 'entrada', e.id
    from public.entradas_almacen e where e.registrada_en > p_desde and e.tipo <> 'produccion'
  union all
  select e.registrada_en, 'materia_prima', null, null, c.materia_prima_id, -c.gramos, 'fabricacion', e.id
    from public.entradas_almacen e join public.entrada_almacen_consumos c on c.entrada_id = e.id
   where e.registrada_en > p_desde
  union all
  select h.en, 'cajas', h.producto_id, h.formato_id, null, h.cajas, h.motivo, h.id from hecho h
  union all
  select h.en, 'granel', h.producto_id, null, null, -(h.cajas * motor.gramos_texto(f.nombre)), h.motivo, h.id
    from hecho h join public.catalogo_formatos f on f.id = h.formato_id
   where motor.gramos_texto(f.nombre) is not null
  union all
  select s.en, 'cajas', x.producto_id, x.formato_id, null, -s.cajas, 'salida', s.id
    from salidas s
    join nombres x on x.producto = s.producto and x.formato = s.formato
   where x.producto_id is not null and x.formato_id is not null
  union all
  -- T-0026: los atascados que el operario deja en el almacén (sin pedir, o pedidos por una tienda que recibe por envío).
  select a.terminado_en, 'cajas', x.producto_id, x.formato_id, null, a.cantidad, 'atascado', a.id
    from public.atascados a
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and a.terminado_en > p_desde and x.producto_id is not null and x.formato_id is not null
     and (a.pedido_por is null or (select d.tipo from motor.destino_peticion(a.pedido_por) d) = 'envio')
  union all
  -- … y los que salen en el envío a la tienda que los pidió (su petición va en ese envío).
  select t.terminada_en, 'cajas', x.producto_id, x.formato_id, null, -a.cantidad, 'salida', a.id
    from public.atascados a
    join public.peticiones_tienda p on p.id = a.peticion_id
    join public.repartos r on r.id = p.reparto_id
    join public.tareas t on t.id = (r.resultado -> 'tareas' ->> 'bolsas')::uuid
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and t.estado = 'hecha' and t.terminada_en > p_desde and t.terminada_en > a.terminado_en
     and x.producto_id is not null and x.formato_id is not null
$$;
