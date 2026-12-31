-- T-0039 — Entrega extra a una tienda el mismo día (decisión del propietario, 30/12/2026). El mismo camino que el reparto:
-- se prepara en el almacén, va de camino y la tienda la recibe y la suma a su stock. Puede haber varias el mismo día.
--   · Es un reparto de tipo «extra», con su tarea de bolsas para el operario (clave «entrega_extra:…», urgente). Al terminarla,
--     las cajas metidas salen del almacén y van de camino hasta que la tienda las confirma (7 días como mucho).
--   · La tienda la recibe en «Envíos», con lo de siempre: confirmar_envio («Todo bien» o «Falta o sobra algo»).
--   · Nuevas: opciones_entrega_extra() y crear_entrega_extra(id_cliente, tienda_id, lineas), del operario y de Administración.
--   · bolsas_tienda.extra: la bolsa del reparto (o el envío) sigue siendo una por tienda y día; las extra, aparte.
-- Deshacer: volver a crear las funciones que cambian como están en las migraciones anteriores (en_camino_tiendas y
-- recibir_envio_stock, en 20261231091516_pedido_tienda_stock), borrar las cuatro nuevas y, si no hay ninguna entrega extra,
-- volver a poner repartos_tipo_check, repartos_uno_aceptado y bolsas_tienda_centro_id_fecha_key y quitar la columna extra.

alter table public.repartos drop constraint repartos_tipo_check;
alter table public.repartos add constraint repartos_tipo_check check (tipo in ('reparto', 'envio', 'extra'));
drop index public.repartos_uno_aceptado;
create unique index repartos_uno_aceptado on public.repartos (jornada_id, tipo) where estado = 'aceptado' and tipo <> 'extra';

alter table public.bolsas_tienda add column extra boolean not null default false;
alter table public.bolsas_tienda drop constraint bolsas_tienda_centro_id_fecha_key;
create unique index bolsas_tienda_centro_id_fecha_key on public.bolsas_tienda (centro_id, fecha) where not extra;
create unique index bolsas_tienda_extra_key on public.bolsas_tienda (reparto_id) where extra;

create or replace function motor.en_camino_tiendas(p_ahora timestamp with time zone)
 RETURNS TABLE(centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma; la bolsa del reparto a una tienda
  -- con ventas en la tablet, hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho (lo recibido pasa
  -- a su stock); a las demás, como hasta ahora. T-0040: también los pedidos de cliente que se dejan en la tienda.
  -- T-0039: la entrega extra, como el envío: hasta que la tienda la confirma.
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
     where t.estado = 'hecha' and (t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') or t.clave like 'entrega_extra:%')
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
               and coalesce(case when b.extra then b.centro_id end, motor.destino_envio(b.centro_id), b.centro_id) = d.destino_id) as en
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

create or replace function motor.movimientos_stock_almacen(p_desde timestamp with time zone)
 RETURNS TABLE(en timestamp with time zone, tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, cantidad numeric, motivo text, origen_id uuid)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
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
       and (((t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') or t.clave like 'entrega_extra:%') and e.tipo = 'caja_bolsa')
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

create or replace function motor.movimientos_almacen(p_operario uuid, p_desde timestamp with time zone, p_hasta timestamp with time zone)
 RETURNS TABLE(movimiento text, tarea_id uuid, clave text, producto text, formato text, cantidad integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  select 'producido', t.id, t.clave, e.producto, e.formato,
         case when e.lote = 'pedido' then least(e.cantidad_hecha, coalesce((e.calculo ->> 'haz')::int, e.cantidad_hecha))
              else e.cantidad_hecha end
    from public.tarea_elementos e
    join public.tareas t on t.id = e.tarea_id
    join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_operario and e.tipo = 'referencia_produccion' and e.estado = 'hecho'
     and e.terminado_en > p_desde and e.terminado_en <= p_hasta
  union all
  select 'salido', t.id, t.clave, e.producto, e.formato, e.cantidad_hecha
    from public.tareas t
    join public.jornadas j on j.id = t.jornada_id
    join public.tarea_elementos e on e.tarea_id = t.id
   where j.persona_id = p_operario and t.estado = 'hecha'
     and t.terminada_en > p_desde and t.terminada_en <= p_hasta
     and (((t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') or t.clave like 'entrega_extra:%') and e.tipo = 'caja_bolsa')
          or (t.clave like 'pedido_nacex%' and e.tipo = 'referencia_produccion'))
$$;

create or replace function motor.en_camino_en(p_operario uuid, p_ahora timestamp with time zone)
 RETURNS TABLE(destino_id uuid, producto text, formato text, cantidad integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  -- Las cajas de las bolsas y, R1e, lo que se coge de otra tienda: −N en la que da y
  -- +N en la que recibe, con la misma hora que el reparto.
  select s.destino_id, s.producto, s.formato, sum(s.cantidad)::int
    from (
      select e.destino_id, e.producto, e.formato, e.cantidad_hecha as cantidad, t.clave, t.terminada_en
        from public.tareas t
        join public.jornadas j on j.id = t.jornada_id
        join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa'
       where j.persona_id = p_operario and t.estado = 'hecha'
      union all
      select v.destino_id, x.producto, x.formato, v.cantidad, t.clave, t.terminada_en
        from public.tareas t
        join public.jornadas j on j.id = t.jornada_id
        cross join lateral motor.decisiones_sin_granel(t.jornada_id) x
        cross join lateral (values (x.destino_id, x.cantidad), (x.origen_id, -x.cantidad)) v(destino_id, cantidad)
       where j.persona_id = p_operario and t.estado = 'hecha' and t.clave = 'bolsas' and x.accion = 'otra_tienda') s
   where s.terminada_en <= p_ahora and s.terminada_en > p_ahora - interval '3 days'
     and (((s.clave = 'bolsas' or s.clave like 'entrega_extra:%')
           and p_ahora <= motor.en_local(motor.fecha_local(s.terminada_en),
                                         motor.config_hora('en_camino_reparto_hasta', '23:30')))
          or (s.clave in ('preparar_envio', 'preparar_envio_viernes')
              and p_ahora <= motor.en_local(motor.fecha_local(s.terminada_en) + 1,
                                            motor.config_hora('en_camino_envio_hasta', '11:59'))))
   group by 1, 2, 3
  having sum(s.cantidad) <> 0
$$;

create or replace function motor.pendiente_salir(p_jornada uuid, p_momento timestamp with time zone)
 RETURNS TABLE(origen text, pedido_id uuid, registrado_en timestamp with time zone, producto text, formato text, cantidad integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  with salio as (
    select coalesce(bool_or(t.clave = 'bolsas'), false) as bolsas,
           coalesce(bool_or(t.clave in ('preparar_envio', 'preparar_envio_viernes')), false) as envio
      from public.tareas t
     where t.jornada_id = p_jornada and t.estado = 'hecha' and coalesce(t.terminada_en, '-infinity') <= p_momento
       and t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes'))
  -- R1e: lo que se quita o se coge de otra tienda no sale del almacén.
  select r.tipo, null::uuid, r.pegado_en, x ->> 'producto', coalesce(x ->> 'formato', ''),
         (x ->> 'pedido')::int - case when r.tipo = 'reparto' then coalesce((
           select sum(d.cantidad) from motor.decisiones_sin_granel(p_jornada) d
            where d.producto = x ->> 'producto' and d.formato = coalesce(x ->> 'formato', '')
              and d.resuelto_en <= p_momento), 0)::int else 0 end
    from public.repartos r cross join salio s
    cross join lateral jsonb_array_elements(r.resultado -> 'produccion') with ordinality a(x, n)
   where r.jornada_id = p_jornada and r.estado = 'aceptado'
     and not case r.tipo when 'reparto' then s.bolsas else s.envio end
  union all
  -- T-0039: las entregas extra que aún no han salido.
  select 'extra', null::uuid, t.creada_en, e.producto, e.formato, e.cantidad
    from public.tareas t join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa'
   where t.jornada_id = p_jornada and t.clave like 'entrega_extra:%' and t.estado <> 'cancelada'
     and not (t.estado = 'hecha' and coalesce(t.terminada_en, '-infinity') <= p_momento)
  union all
  select 'pedido_' || p.entrega, p.id, p.registrado_en, l ->> 'producto', coalesce(l ->> 'formato', ''),
         (l ->> 'cantidad')::int
    from public.pedidos_cliente p
    left join public.tareas t on t.id = p.tarea_id
    left join public.repartos rp on rp.id = p.reparto_id
    cross join salio s
    cross join lateral jsonb_array_elements(p.lineas) l
   where p.jornada_id = p_jornada and t.estado is distinct from 'cancelada'
     -- Tarea 30c: el de una tienda que recibe por envío sale con el envío preparado.
     and case p.entrega when 'tienda' then not case when rp.tipo = 'envio' then s.envio else s.bolsas end
                        else not (t.estado = 'hecha' and coalesce(t.terminada_en, '-infinity') <= p_momento) end
$$;

create or replace function motor.comprometido_en(p_jornada uuid, p_momento timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  select jsonb_build_object(
    'reparto', coalesce((select jsonb_agg(jsonb_build_object('producto', x.producto, 'formato', x.formato, 'cantidad', x.cantidad))
                           from motor.pendiente_salir(p_jornada, p_momento) x where x.origen in ('reparto', 'extra')), '[]'::jsonb),
    'envio', coalesce((select jsonb_agg(jsonb_build_object('producto', x.producto, 'formato', x.formato, 'cantidad', x.cantidad))
                         from motor.pendiente_salir(p_jornada, p_momento) x where x.origen = 'envio'), '[]'::jsonb),
    'pedidos_tienda', coalesce((select jsonb_agg(jsonb_build_object('producto', x.producto, 'formato', x.formato,
                                                                    'cantidad', x.cantidad) order by x.registrado_en)
                                  from motor.pendiente_salir(p_jornada, p_momento) x where x.origen = 'pedido_tienda'), '[]'::jsonb),
    'pedidos_nacex', coalesce((select jsonb_agg(jsonb_build_object('producto', x.producto, 'formato', x.formato,
                                                                   'cantidad', x.cantidad) order by x.registrado_en)
                                 from motor.pendiente_salir(p_jornada, p_momento) x where x.origen = 'pedido_nacex'), '[]'::jsonb),
    'en_camino', coalesce((select jsonb_agg(jsonb_build_object('destino_id', c.destino_id, 'producto', c.producto,
                                                               'formato', c.formato, 'cantidad', c.cantidad)
                                            order by c.destino_id, c.producto, c.formato)
                             from public.jornadas j, motor.en_camino_en(j.persona_id, p_momento) c
                            where j.id = p_jornada), '[]'::jsonb))
$$;

create or replace function motor.es_del_reparto(p_clave text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $$
  select coalesce(split_part(p_clave, ':', 1) in ('produccion_reparto', 'bolsas', 'salida_reparto', 'pedido_tienda',
                                                  'preparar_envio', 'preparar_envio_viernes', 'pedido_cliente',
                                                  'pedido_nacex', 'pedido_nacex_viernes', 'nacex_viernes', 'nacex_salida', 'entrega_extra'),
                  false)
$$;

create or replace function motor.tarea_json(p_tarea uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $$
begin
  return (
  select jsonb_build_object(
    'id', t.id, 'clave', t.clave, 'titulo', t.titulo,
    -- Tarea 40: en la del efectivo, lo que ha apuntado cada tienda (con los datos del momento, como aviso_salida).
    'porque', case when t.clave = 'efectivo_reporte' then coalesce(motor.efectivo_tiendas_texto(t.jornada_id), t.porque)
                   else t.porque end,
    'estado', t.estado, 'origen', t.origen, 'obligatoria', t.obligatoria,
    'urgente', t.urgente, 'contenido', t.contenido,
    'hora_programada', t.hora_programada, 'hora_limite', t.hora_limite,
    'duracion_min', t.duracion_min, 'arrastrada_de', t.tarea_origen_id,
    'iniciada_en', t.iniciada_en, 'terminada_en', t.terminada_en,
    -- Compra por internet (Tarea 22): el enlace de la lista de compras.
    'enlace', (select c.enlace from public.incidencias i join public.compras c on c.id = i.compra_id
                where i.tarea_resolucion_id = t.id and c.forma = 'internet' limit 1),
    'elementos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'tipo', e.tipo, 'producto', e.producto, 'formato', e.formato,
               'texto', case when e.tipo in ('peticion', 'llamada') then e.producto end,
               'categoria', e.categoria, 'destino', c.nombre, 'destino_id', e.destino_id,
               'bolsa', case when e.tipo = 'referencia_produccion' then null
                             when e.lote like 'pedido:%' then 'Pedido de cliente · ' || pc.cliente
                                                              -- Tarea 30c: en el envío, para qué tienda es.
                                                              || case when pc.destino_id is distinct from e.destino_id
                                                                      then ' · ' || pcd.nombre else '' end
                             when e.lote = 'envio' then 'Envío'
                             when e.lote = 'extra' then 'Entrega extra'
                             else 'Bolsa de reposición' end,
               'cantidad', e.cantidad, 'cantidad_hecha', e.cantidad_hecha, 'motivo', e.motivo,
               'orden_sugerido', e.orden_sugerido, 'estado', e.estado)
             -- R1e: referencia sin granel, con quién la recibe, quién tiene y lo decidido.
             || case when e.tipo = 'referencia_produccion' and coalesce((e.calculo ->> 'sin_granel')::boolean, false)
                     then jsonb_build_object('sin_granel', true, 'para', coalesce(e.calculo -> 'para', '[]'::jsonb),
                                             'tiendas_con_stock', coalesce(e.calculo -> 'tiendas_con_stock', '[]'::jsonb),
                                             'resuelto', coalesce((e.calculo ->> 'resuelto')::boolean, false),
                                             'decisiones', motor.decisiones_json(e.calculo -> 'decisiones'))
                     else '{}'::jsonb end
             order by e.tipo = 'referencia_produccion' desc, c.nombre nulls first, e.lote like 'pedido:%',
                      e.tipo in ('peticion', 'llamada'), e.tipo = 'llamada', e.lote, e.orden_sugerido, e.producto, e.formato)
      from public.tarea_elementos e
      left join public.centros_trabajo c on c.id = e.destino_id
      left join public.pedidos_cliente pc on e.lote like 'pedido:%' and pc.id::text = substr(e.lote, 8)
      left join public.centros_trabajo pcd on pcd.id = pc.destino_id
      where e.tarea_id = t.id), '[]'::jsonb),
    -- Tarea 30c: en «Revisa si toca envío…», los pedidos de cliente que esperan envío.
    'aviso', case when t.clave = 'revisar_envio' then motor.aviso_pedidos_envio() end)
    -- T-0023 · parte A: con el recuento del almacén en la app, las líneas para contar (sin cifras).
    || case when t.contenido = 'recuento' and motor.stock_almacen_activo()
            then jsonb_build_object('recuento', motor.recuento_almacen_json(t.id)) else '{}'::jsonb end
  from public.tareas t where t.id = p_tarea);
end;
$$;

create or replace function motor.auditoria()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  -- Funciones de public que puede ejecutar anon a propósito (hoy, ninguna).
  anon_permitidas constant text[] := '{}';
  -- Claves globales de configuración que usan los cálculos.
  claves constant text[] := array['destinos_reparto', 'duracion_min_por_bolsa', 'duracion_min_por_caja',
    'en_camino_envio_hasta', 'en_camino_reparto_hasta', 'hora_generacion_jornada', 'problema_minutos_reaparicion',
    'sheets_documento_id', 'sheets_pestanas', 'stock_excluidos', 'stock_objetivo_pct'];
  hoy constant date := motor.fecha_local(now());
  v_migraciones jsonb := null;
  v_funciones_publicas jsonb;
  v_correcta jsonb;
  v_error jsonb;
  avisos text[] := '{}';
  r record;
begin
  if to_regclass('supabase_migrations.schema_migrations') is not null then
    execute 'select jsonb_build_object(''cuantas'', count(*), ''ultima'', max(version))
               from supabase_migrations.schema_migrations' into v_migraciones;
  end if;

  -- Estructura.
  for r in select c.oid::regclass::text as tabla from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity order by 1 loop
    avisos := avisos || format('La tabla %s no tiene RLS.', r.tabla);
  end loop;
  for r in select p.proname, string_agg(ro.rolname, ', ' order by ro.rolname) as roles
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             cross join (select oid, rolname from pg_roles where rolname in ('anon', 'authenticated')) ro
            where n.nspname = 'public' and p.proname like 'servidor\_%' and has_function_privilege(ro.oid, p.oid, 'EXECUTE')
            group by p.proname order by 1 loop
    avisos := avisos || format('La función del servidor public.%s la puede ejecutar %s (solo service_role).', r.proname, r.roles);
  end loop;
  for r in select distinct p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'EXECUTE')
              and p.proname not like 'servidor\_%' and p.proname <> all (anon_permitidas) order by 1 loop
    avisos := avisos || format('La función public.%s la puede ejecutar anon (sin sesión).', r.proname);
  end loop;

  -- Configuración.
  for r in select k from unnest(claves) k
            where not exists (select 1 from public.configuracion c where c.clave = k and c.centro_id is null) order by 1 loop
    avisos := avisos || format('Falta la clave de configuración %s.', r.k);
  end loop;

  -- Datos.
  for r in select j.persona_id, count(*) as n from public.tareas t join public.jornadas j on j.id = t.jornada_id
            where t.estado = 'en_curso' group by j.persona_id having count(*) > 1 order by 1 loop
    avisos := avisos || format('La persona %s tiene %s tareas en curso a la vez.', r.persona_id, r.n);
  end loop;
  for r in select j.fecha, x.tipo, count(*) as n from public.repartos x join public.jornadas j on j.id = x.jornada_id
            where x.estado = 'aceptado' and x.tipo <> 'extra' group by x.jornada_id, j.fecha, x.tipo having count(*) > 1 order by 1, 2 loop
    avisos := avisos || format('La jornada del %s tiene %s %s aceptados.', to_char(r.fecha, 'DD/MM/YYYY'), r.n,
                               case r.tipo when 'envio' then 'envíos' else 'repartos' end);
  end loop;
  for r in select count(*) as n from public.tarea_elementos e
            where not exists (select 1 from public.tareas t where t.id = e.tarea_id) having count(*) > 0 loop
    avisos := avisos || format('Hay %s elementos sin su tarea.', r.n);
  end loop;
  for r in select x.tipo from public.repartos x join public.jornadas j on j.id = x.jornada_id
            where x.estado = 'aceptado' and x.tipo <> 'extra' and j.fecha = hoy
              and (case x.tipo
                     when 'reparto' then (select count(distinct t.clave) from public.tareas t
                                           where t.jornada_id = x.jornada_id and t.estado <> 'cancelada'
                                             and t.clave in ('produccion_reparto', 'bolsas')) < 2
                     else not exists (select 1 from public.tareas t
                                       where t.jornada_id = x.jornada_id and t.estado <> 'cancelada'
                                         and t.clave in ('preparar_envio', 'preparar_envio_viernes')) end)
            order by 1 desc loop
    avisos := avisos || case r.tipo when 'reparto' then 'El reparto aceptado hoy no tiene su tarea de producción o de bolsas.'
                                   else 'El envío aceptado hoy no tiene su tarea de preparación.' end;
  end loop;
  select jsonb_build_object('leido_en', l.leido_en, 'motivo', l.motivo) into v_correcta
    from public.lecturas_sheets l where l.correcto order by l.leido_en desc limit 1;
  select jsonb_build_object('leido_en', l.leido_en, 'motivo', l.motivo, 'error', l.error) into v_error
    from public.lecturas_sheets l where not l.correcto order by l.leido_en desc limit 1;
  if v_error is not null and (v_correcta is null or (v_error ->> 'leido_en')::timestamptz > (v_correcta ->> 'leido_en')::timestamptz) then
    avisos := avisos || format('La última lectura de la hoja (%s) dio error: %s', v_error ->> 'leido_en', v_error ->> 'error');
  end if;

  select jsonb_build_object(
           'cuantas', (select jsonb_object_agg(e, (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                                                     where n.nspname = e)) from unnest(array['public', 'motor', 'prueba']) e),
           'public_anon', coalesce(jsonb_agg(distinct p.proname) filter (where has_function_privilege('anon', p.oid, 'EXECUTE')), '[]'),
           'public_authenticated', coalesce(jsonb_agg(distinct p.proname) filter (where has_function_privilege('authenticated', p.oid, 'EXECUTE')), '[]'),
           'public_security_definer', coalesce(jsonb_agg(distinct p.proname) filter (where p.prosecdef), '[]'))
    into v_funciones_publicas
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public';

  return jsonb_build_object(
    'generado_en', now(),
    'resumen', case cardinality(avisos) when 0 then 'Sin avisos' when 1 then '1 aviso' else cardinality(avisos) || ' avisos' end,
    'avisos', to_jsonb(avisos),
    'migraciones', v_migraciones,
    'huella', (select jsonb_object_agg(h.apartado, h.huella) from motor.huella_estructura() h),
    'tablas', (select jsonb_agg(jsonb_build_object('tabla', c.oid::regclass::text, 'rls', c.relrowsecurity,
                                                   'politicas', (select count(*) from pg_policy pl where pl.polrelid = c.oid))
                                order by n.nspname, c.relname)
                 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                where n.nspname in ('public', 'motor') and c.relkind = 'r'),
    'funciones', v_funciones_publicas,
    'triggers', (select coalesce(jsonb_agg(format('%s %s → %s.%s', tg.tgrelid::regclass, tg.tgname, n.nspname, p.proname)
                                           order by tg.tgrelid::regclass::text, tg.tgname), '[]')
                   from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid join pg_namespace n on n.oid = p.pronamespace
                  where not tg.tgisinternal and n.nspname in ('public', 'motor')),
    'cron', (select coalesce(jsonb_agg(jsonb_build_object('nombre', j.jobname, 'cuando', j.schedule, 'activa', (to_jsonb(j) ->> 'active')::boolean)
                                       order by j.jobname), '[]') from cron.job j),
    'configuracion', jsonb_build_object(
       'valores', (select jsonb_object_agg(c.clave, c.valor) from public.configuracion c
                    where c.clave = any (claves) and c.centro_id is null),
       'faltan', to_jsonb(array(select k from unnest(claves) k
                                 where not exists (select 1 from public.configuracion c where c.clave = k and c.centro_id is null)
                                 order by 1))),
    'datos', jsonb_build_object(
       'ultima_lectura_correcta', v_correcta,
       'ultima_lectura_con_error', v_error,
       'correos_fallidos_7_dias', (select count(*) from motor.correos c
                                    where c.estado = 'fallido' and c.creado_en > now() - interval '7 days'),
       'jornada_hoy', exists (select 1 from public.jornadas j where j.fecha = hoy)));
end;
$$;

create or replace function motor.bolsa_tienda_json(p_centro uuid, p_fecha date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  select jsonb_build_object(
    'reparto_id', b.reparto_id, 'fecha', b.fecha, 'salida', motor.hora_texto(b.salida_en),
    'recibida_a_las', motor.hora_texto(b.recibida_en), 'recibida_por', b.recibida_por,
    'efectivo', jsonb_build_object('esperado', b.efectivo_esperado, 'de_fecha', b.efectivo_de,
                                   'entregado', b.efectivo_entregado, 'motivo', b.efectivo_motivo,
                                   -- Tarea 34: los días de los cierres que lleva (esperado = su suma).
                                   'dias', coalesce(to_jsonb(b.efectivo_dias), '[]'::jsonb)),
    'reposicion', case when b.reposicion is not null then
      jsonb_build_object('resultado', b.reposicion, 'a_las', motor.hora_texto(b.reposicion_en), 'por', b.reposicion_por,
                         'faltan', coalesce(b.faltan, '[]'::jsonb),
                         -- Tarea 39: lo que ha llegado de más.
                         'sobran', coalesce(b.sobran, '[]'::jsonb),
                         'incidencia_id', b.incidencia_id) end)
    || motor.bolsa_contenido(b.reparto_id, b.centro_id)
  from public.bolsas_tienda b where b.centro_id = p_centro and b.fecha = p_fecha and not b.extra
$$;

create or replace function motor.preparar_bolsa_tienda(p_persona uuid, p_jornada uuid, p_ahora timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  j public.jornadas;
  v_plantilla uuid;
  v_alm uuid;
  v_rep uuid;
  v_salida timestamptz;
  v_tarea uuid;
  v_x numeric;
  v_xf date;
  v_dias date[];
begin
  if p_jornada is null then
    return;
  end if;
  select * into j from public.jornadas where id = p_jornada;
  if exists (select 1 from public.bolsas_tienda where centro_id = j.centro_id and fecha = j.fecha and not extra) then
    return;
  end if;
  select id into v_plantilla from public.plantillas_tarea where centro_id = j.centro_id and codigo = 'recibe_bolsa' and activa;
  v_alm := motor.jornada_almacen(j.fecha);
  select id into v_rep from public.repartos where jornada_id = v_alm and tipo = 'reparto' and estado = 'aceptado';
  if v_plantilla is null or v_rep is null then
    return;
  end if;
  v_salida := motor.salida_reparto_en(v_alm, p_ahora);
  if v_salida is null or not exists (select 1 from motor.paradas_bolsas(v_rep) where centro_id = j.centro_id) then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('bolsa_tienda:' || j.centro_id || ':' || j.fecha, 0));
  if exists (select 1 from public.bolsas_tienda where centro_id = j.centro_id and fecha = j.fecha and not extra) then
    return;
  end if;
  -- Tarea 34: el efectivo de los cierres que aún no han ido en ninguna bolsa entregada (el lunes, viernes y sábado).
  select a.efectivo, a.dias into v_x, v_dias from motor.efectivo_pendiente(j.centro_id, j.fecha) a;
  v_xf := v_dias[array_upper(v_dias, 1)];
  v_tarea := motor.insertar_desde_plantilla(j.id, v_plantilla, 'recibe_bolsa', 'reparto');
  if v_tarea is null then
    return;
  end if;
  update public.tareas
     set disponible_desde = v_salida,
         porque = 'El reparto ha salido a las ' || motor.hora_texto(v_salida) || '. ' || porque
   where id = v_tarea;
  update public.tarea_elementos e
     set calculo = e.calculo || case when e.orden_sugerido = 1 then '{"especial": "bolsa_recibida"}'::jsonb
                                     else jsonb_build_object('especial', 'efectivo', 'esperado', v_x, 'de_fecha', v_xf,
                                                             'dias', coalesce(to_jsonb(v_dias), '[]'::jsonb)) end,
         producto = case when e.orden_sugerido = 1 then e.producto
                         when v_x is null then 'Bolsa de ayer entregada: di cuánto efectivo'
                         else motor.texto_efectivo(v_x, v_dias) end
   where e.tarea_id = v_tarea and e.tipo = 'punto';
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, tarea_id, salida_en, efectivo_esperado, efectivo_de,
                                    efectivo_dias)
  values (j.centro_id, j.fecha, v_rep, v_tarea, v_salida, v_x, v_xf, v_dias);
  perform motor.registrar('bolsa_en_camino', p_persona, j.id, v_tarea,
                          jsonb_build_object('reparto', v_rep, 'salida', v_salida, 'efectivo_esperado', v_x,
                                             'efectivo_dias', v_dias));
end;
$$;

create or replace function motor.apuntar_reposicion_de(p_persona uuid, p_tarea uuid, p_faltan jsonb, p_nota text, p_ahora timestamp with time zone, p_llegado jsonb DEFAULT NULL::jsonb, p_de_mas jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  v_error jsonb := motor.tarea_tienda_marcable(p_persona, p_tarea, 'reposicion', p_ahora);
  t public.tareas;
  j public.jornadas;
  b public.bolsas_tienda;
  tt public.turnos_tienda;
  v_contenido jsonb;
  v_dif jsonb;
  v_faltan jsonb;
  v_sobran jsonb;
  v_hay boolean;
  v_nota text := nullif(btrim(regexp_replace(coalesce(p_nota, ''), '\s+', ' ', 'g')), '');
  v_incidencia uuid;
begin
  if v_error is not null then
    return v_error;
  end if;
  select * into t from public.tareas where id = p_tarea;
  select * into j from public.jornadas where id = t.jornada_id;
  select * into b from public.bolsas_tienda where centro_id = j.centro_id and fecha = j.fecha and not extra;
  tt := motor.en_turno_tienda(j.id);
  v_contenido := motor.bolsa_contenido(b.reparto_id, b.centro_id);
  -- Lo que falta o sobra, con la lista (Tarea 30b: la misma comprobación que en «Envíos»; Tarea 39: también lo de más).
  v_dif := motor.faltan_de_lista(v_contenido, p_faltan, p_llegado, p_de_mas);
  if v_dif ? 'error' then
    return v_dif;
  end if;
  v_faltan := v_dif -> 'faltan';
  v_sobran := v_dif -> 'sobran';
  v_hay := jsonb_array_length(v_faltan) + jsonb_array_length(v_sobran) > 0;
  if v_nota is not null and length(v_nota) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'La nota, en una línea (200 letras como máximo).');
  end if;

  if not v_hay then
    perform motor.cerrar_tarea_tienda(p_persona, t.id, 'hecha', 'Reposición metida, todo bien', null, 'tarea_terminada', p_ahora);
  else
    insert into public.incidencias (jornada_id, persona_id, tarea_id, descripcion, iniciada_en, id_cliente, opcion, quien,
                                    estado, creada_por)
    values (j.id, p_persona, t.id,
            'Bolsa del reparto del ' || to_char(j.fecha, 'DD/MM') || '. ' || motor.diferencias_texto(v_faltan, v_sobran)
              || coalesce('. ' || v_nota, '') || coalesce(' (' || tt.nombre || ')', ''),
            p_ahora, md5('falta_reposicion:' || b.id)::uuid, 'falta_reposicion', 'administracion', 'abierta', p_persona)
    on conflict (id_cliente) do nothing
    returning id into v_incidencia;
    perform motor.cerrar_tarea_tienda(p_persona, t.id, 'hecha', 'Falta o sobra algo', null, 'tarea_terminada', p_ahora);
    perform motor.registrar('falta_reposicion', p_persona, j.id, t.id,
                            jsonb_build_object('incidencia', v_incidencia, 'faltan', v_faltan, 'sobran', v_sobran,
                                               'nota', v_nota, 'a_las', p_ahora));
  end if;
  update public.bolsas_tienda
     set reposicion = case when v_hay then 'falta' else 'bien' end,
         reposicion_en = p_ahora, reposicion_por = tt.nombre, faltan = v_faltan, sobran = v_sobran,
         incidencia_id = v_incidencia
   where id = b.id;
  -- T-0026: lo recibido entra en el stock de la tienda (con ventas en la tablet).
  perform motor.recibir_envio_stock(b.id, p_ahora, tt.persona_tienda_id, tt.nombre);
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

create or replace function motor.preparar_envios_tienda(p_persona uuid, p_ahora timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  pe public.personas;
  v_destino uuid;
  v_hoy date := motor.fecha_local(p_ahora);
  x record;
begin
  select * into pe from public.personas where id = p_persona;
  -- T-0039: las entregas extra a esta tienda, en cuanto el almacén termina de prepararlas (el mismo día).
  for x in
    select r.id as reparto_id, j.fecha, t.terminada_en as preparado
      from public.repartos r
      join public.jornadas j on j.id = r.jornada_id
      join public.tareas t on t.id = (r.resultado -> 'tareas' ->> 'bolsas')::uuid
     where r.tipo = 'extra' and r.estado = 'aceptado' and j.fecha between v_hoy - 7 and v_hoy
       and t.estado = 'hecha' and t.terminada_en <= p_ahora
       and exists (select 1 from public.tarea_elementos e
                    where e.tarea_id = t.id and e.destino_id = pe.centro_id and e.cantidad_hecha > 0)
       and not exists (select 1 from public.bolsas_tienda b where b.reparto_id = r.id and b.extra)
     order by t.terminada_en
  loop
    insert into public.bolsas_tienda (centro_id, fecha, reparto_id, tarea_id, salida_en, extra)
    values (pe.centro_id, x.fecha, x.reparto_id, null, x.preparado, true)
    on conflict (reparto_id) where extra do nothing;
    if found then
      perform motor.registrar('entrega_extra_en_camino', p_persona, null, null,
                              jsonb_build_object('reparto', x.reparto_id, 'fecha', x.fecha, 'preparado', x.preparado));
    end if;
  end loop;

  v_destino := motor.destino_envio(pe.centro_id);
  if v_destino is null then
    return;
  end if;
  for x in
    select r.id as reparto_id, j.fecha,
           motor.envio_preparado_en((r.resultado -> 'tareas' ->> 'bolsas')::uuid, p_ahora) as preparado
      from public.repartos r join public.jornadas j on j.id = r.jornada_id
     where r.tipo = 'envio' and r.estado = 'aceptado' and j.fecha >= v_hoy - 7 and j.fecha < v_hoy
       and exists (select 1 from public.tarea_elementos e
                    where e.tarea_id = (r.resultado -> 'tareas' ->> 'bolsas')::uuid and e.destino_id = v_destino
                      and e.tipo in ('caja_bolsa', 'peticion'))
       and not exists (select 1 from public.bolsas_tienda b where b.centro_id = pe.centro_id and b.fecha = j.fecha and not b.extra)
     order by j.fecha
  loop
    continue when x.preparado is null;
    perform pg_advisory_xact_lock(hashtextextended('bolsa_tienda:' || pe.centro_id || ':' || x.fecha, 0));
    -- salida_en guarda, en los envíos, la hora en que quedó preparado.
    insert into public.bolsas_tienda (centro_id, fecha, reparto_id, tarea_id, salida_en)
    values (pe.centro_id, x.fecha, x.reparto_id, null, x.preparado)
    on conflict (centro_id, fecha) where not extra do nothing;
    if found then
      perform motor.registrar('envio_en_camino', p_persona, null, null,
                              jsonb_build_object('reparto', x.reparto_id, 'fecha', x.fecha, 'preparado', x.preparado));
    end if;
  end loop;
end;
$$;

create or replace function motor.envios_tienda_json(p_centro uuid, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $$
begin
  return (
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'id', b.id, 'reparto_id', b.reparto_id, 'fecha', b.fecha, 'preparado', motor.hora_texto(b.salida_en),
             'destino', d.nombre,
             -- T-0039: «envio» o «extra» (una entrega extra: puede haber varias el mismo día).
             'tipo', r.tipo)
           || motor.bolsa_contenido(b.reparto_id, d.id)
           order by b.fecha, b.salida_en), '[]'::jsonb)
    from public.bolsas_tienda b
    join public.repartos r on r.id = b.reparto_id and r.tipo in ('envio', 'extra')
    join public.centros_trabajo d on d.id = case when b.extra then b.centro_id else motor.destino_envio(b.centro_id) end
   where b.centro_id = p_centro and b.reposicion is null);
end;
$$;

create or replace function motor.envios_sin_confirmar(p_centro uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  select count(*)::int from public.bolsas_tienda b join public.repartos r on r.id = b.reparto_id
   where b.centro_id = p_centro and r.tipo in ('envio', 'extra') and b.reposicion is null
$$;

create or replace function motor.confirmar_envio_de(p_persona uuid, p_envio uuid, p_faltan jsonb, p_nota text, p_ahora timestamp with time zone, p_llegado jsonb DEFAULT NULL::jsonb, p_de_mas jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  pe public.personas;
  b public.bolsas_tienda;
  v_jornada uuid;
  tt public.turnos_tienda;
  v_dif jsonb;
  v_faltan jsonb;
  v_sobran jsonb;
  v_hay boolean;
  v_nota text := nullif(btrim(regexp_replace(coalesce(p_nota, ''), '\s+', ' ', 'g')), '');
  v_incidencia uuid;
begin
  select * into pe from public.personas where id = p_persona;
  select bt.* into b from public.bolsas_tienda bt join public.repartos r on r.id = bt.reparto_id and r.tipo in ('envio', 'extra')
   where bt.id = p_envio and bt.centro_id = pe.centro_id for update of bt;
  if b.id is null then
    return motor.error('NO_ENCONTRADO', 'Ese envío no existe.');
  end if;
  if b.reposicion is not null then
    return motor.error('ESTADO_NO_VALIDO', 'Ese envío ya está confirmado.', jsonb_build_object('resultado', b.reposicion));
  end if;
  v_jornada := motor.generar_jornada(p_persona, motor.fecha_local(p_ahora));
  if v_jornada is null then
    return motor.error('SIN_JORNADA', 'Hoy la tienda no abre.');
  end if;
  tt := motor.en_turno_tienda(v_jornada);
  if tt.id is null then
    return motor.error('SIN_PERSONA', 'Elige primero quién está en la tienda.');
  end if;
  v_dif := motor.faltan_de_lista(motor.bolsa_contenido(b.reparto_id, case when b.extra then b.centro_id
                                                                              else motor.destino_envio(b.centro_id) end), p_faltan,
                                 p_llegado, p_de_mas);
  if v_dif ? 'error' then
    return v_dif;
  end if;
  v_faltan := v_dif -> 'faltan';
  v_sobran := v_dif -> 'sobran';
  v_hay := jsonb_array_length(v_faltan) + jsonb_array_length(v_sobran) > 0;
  if v_nota is not null and length(v_nota) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'La nota, en una línea (200 letras como máximo).');
  end if;

  if v_hay then
    insert into public.incidencias (jornada_id, persona_id, descripcion, iniciada_en, id_cliente, opcion, quien, estado, creada_por)
    values (v_jornada, p_persona,
            case when b.extra then 'Entrega extra del ' else 'Envío del ' end || to_char(b.fecha, 'DD/MM') || '. ' || motor.diferencias_texto(v_faltan, v_sobran)
              || coalesce('. ' || v_nota, '') || ' (' || tt.nombre || ')',
            p_ahora, md5('falta_envio:' || b.id)::uuid, 'falta_envio', 'administracion', 'abierta', p_persona)
    on conflict (id_cliente) do nothing
    returning id into v_incidencia;
  end if;
  update public.bolsas_tienda
     set reposicion = case when v_hay then 'falta' else 'bien' end,
         reposicion_en = p_ahora, reposicion_por = tt.nombre, faltan = v_faltan, sobran = v_sobran,
         incidencia_id = v_incidencia
   where id = b.id;
  -- T-0026: lo recibido entra en el stock de la tienda (en Gipuzkoa, el de Rentería y Donosti).
  perform motor.recibir_envio_stock(b.id, p_ahora, tt.persona_tienda_id, tt.nombre);
  perform motor.registrar('envio_confirmado', p_persona, v_jornada, null,
                          jsonb_build_object('envio', b.id, 'reparto', b.reparto_id, 'faltan', v_faltan, 'sobran', v_sobran,
                                             'nota', v_nota, 'incidencia', v_incidencia, 'por', tt.nombre, 'a_las', p_ahora));
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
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
  v_destino := coalesce(case when b.extra then b.centro_id end, motor.destino_envio(b.centro_id), b.centro_id);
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

-- Lo que se puede elegir: las tiendas y las cajas del catálogo, con las que hay en el almacén según la app.
create function motor.opciones_entrega_extra_de(p_ahora timestamptz)
returns jsonb language sql stable set search_path to '' as $$
  with s as materialized (select x.producto_id, x.formato_id, x.esperado from motor.stock_almacen_esperado(p_ahora) x
                           where x.tipo = 'cajas' and motor.stock_almacen_activo())
  select jsonb_build_object(
    'tiendas', coalesce((select jsonb_agg(jsonb_build_object('tienda_id', c.id, 'tienda', c.nombre) order by c.nombre)
                           from public.centros_trabajo c where c.tipo = 'tienda' and c.activo), '[]'::jsonb),
    'productos', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', p.id, 'formato_id', f.id, 'texto', p.nombre || ' ' || f.nombre,
                                          'categoria', c.nombre, 'en_almacen', s.esperado::int)
                       order by c.orden, c.nombre, p.orden, p.nombre, f.orden)
        from motor.lineas_almacen_cajas() x
        join public.catalogo_productos p on p.id = x.producto_id
        join public.catalogo_formatos f on f.id = x.formato_id
        join public.catalogo_categorias c on c.id = p.categoria_id
        left join s on s.producto_id = x.producto_id and s.formato_id = x.formato_id), '[]'::jsonb))
$$;

create function motor.crear_entrega_extra_de(p_persona uuid, p_id_cliente uuid, p_tienda uuid, p_lineas jsonb, p_ahora timestamptz)
returns jsonb language plpgsql set search_path to '' as $$
declare
  v_rol text := (select rol from public.personas where id = p_persona);
  v_operario uuid := case when v_rol = 'operario' then p_persona else motor.operario_por_defecto() end;
  v_tienda text;
  v_jornada uuid;
  v_reparto uuid;
  v_tarea uuid;
  v_ya boolean := false;
  v_lineas jsonb := '[]';
  v_prod uuid;
  v_fmt uuid;
  v_cant integer;
  v_texto text;
  x jsonb;
begin
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el id_cliente de la entrega.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('entrega_extra:' || p_id_cliente, 0));
  -- Repetir con el mismo id_cliente no la duplica.
  select r.id, (r.resultado -> 'tareas' ->> 'bolsas')::uuid into v_reparto, v_tarea
    from public.repartos r where r.id_cliente = p_id_cliente and r.tipo = 'extra';
  if v_reparto is not null then
    v_ya := true;
  else
    select nombre into v_tienda from public.centros_trabajo where id = p_tienda and tipo = 'tienda' and activo;
    if v_tienda is null then
      return motor.error('DATOS_NO_VALIDOS', 'Elige una tienda.');
    end if;
    if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' or jsonb_array_length(p_lineas) = 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Elige al menos un producto.');
    end if;
    for x in select * from jsonb_array_elements(p_lineas) loop
      v_prod := case when jsonb_typeof(x) = 'object' then motor.catalogo_uuid(x -> 'producto_id') end;
      v_fmt := case when jsonb_typeof(x) = 'object' then motor.catalogo_uuid(x -> 'formato_id') end;
      select p.nombre || ' ' || f.nombre into v_texto
        from motor.lineas_almacen_cajas() l join public.catalogo_productos p on p.id = l.producto_id
        join public.catalogo_formatos f on f.id = l.formato_id
       where l.producto_id = v_prod and l.formato_id = v_fmt;
      if v_texto is null then
        return motor.error('DATOS_NO_VALIDOS', 'Elige los productos de la lista.');
      end if;
      if jsonb_typeof(x -> 'cantidad') is distinct from 'number' or (x ->> 'cantidad')::numeric not between 1 and 99
         or (x ->> 'cantidad')::numeric <> trunc((x ->> 'cantidad')::numeric) then
        return motor.error('DATOS_NO_VALIDOS', 'Cuántas cajas de ' || v_texto || ': de 1 a 99.',
                           jsonb_build_object('producto_id', v_prod, 'formato_id', v_fmt));
      end if;
      v_cant := (x ->> 'cantidad')::numeric::int;
      if exists (select 1 from jsonb_array_elements(v_lineas) l
                  where l ->> 'producto_id' = v_prod::text and l ->> 'formato_id' = v_fmt::text) then
        return motor.error('DATOS_NO_VALIDOS', 'Cada producto, una sola vez: ' || v_texto || '.',
                           jsonb_build_object('producto_id', v_prod, 'formato_id', v_fmt));
      end if;
      v_lineas := v_lineas || jsonb_build_object('producto_id', v_prod, 'formato_id', v_fmt, 'cantidad', v_cant);
    end loop;

    v_jornada := case when v_operario is not null then motor.generar_jornada(v_operario, motor.fecha_local(p_ahora)) end;
    if v_jornada is null then
      return motor.error('SIN_JORNADA', 'Hoy el almacén no trabaja: no se puede preparar una entrega extra.');
    end if;
    if (motor.turno_abierto(v_jornada)).id is null and motor.turno_a_empezar(v_jornada, p_ahora) is null then
      return motor.error('TURNOS_CERRADOS', 'El almacén ya ha terminado por hoy: no se puede preparar una entrega extra.');
    end if;

    -- Urgente: le sale en cuanto termina lo que está haciendo. Si no se hace hoy, consta como no hecha (no pasa a mañana).
    insert into public.tareas (jornada_id, clave, origen, titulo, porque, contenido, obligatoria, urgente, disponible_desde,
                               no_terminada, orden, creada_por, id_cliente)
    values (v_jornada, 'entrega_extra:' || p_id_cliente, case when v_rol = 'operario' then 'evento' else 'administracion' end,
            'Prepara la entrega extra para ' || v_tienda,
            'Va hoy, fuera de la bolsa del reparto. Marca lo que metes: al terminar, va de camino a la tienda.',
            'bolsas', true, true, p_ahora, 'nada', 40, p_persona, p_id_cliente)
    returning id into v_tarea;
    insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, categoria, destino_id, cantidad, orden_sugerido)
    select v_tarea, 'caja_bolsa', 'extra', p.nombre, f.nombre, c.nombre, p_tienda, (l ->> 'cantidad')::int,
           row_number() over (order by c.orden, c.nombre, p.orden, p.nombre, f.orden)
      from jsonb_array_elements(v_lineas) l
      join public.catalogo_productos p on p.id = (l ->> 'producto_id')::uuid
      join public.catalogo_formatos f on f.id = (l ->> 'formato_id')::uuid
      join public.catalogo_categorias c on c.id = p.categoria_id;
    insert into public.repartos (jornada_id, tipo, texto_original, huella, estado, resultado, pegado_por, pegado_en, id_cliente)
    values (v_jornada, 'extra', 'Entrega extra', 'entrega_extra:' || p_id_cliente, 'aceptado',
            jsonb_build_object('tareas', jsonb_build_object('bolsas', v_tarea), 'produccion', '[]'::jsonb), p_persona, p_ahora, p_id_cliente)
    returning id into v_reparto;
    perform motor.registrar('entrega_extra_creada', p_persona, v_jornada, v_tarea,
                            jsonb_build_object('reparto', v_reparto, 'tienda', p_tienda, 'lineas', v_lineas, 'a_las', p_ahora));
  end if;

  return jsonb_build_object(
    'ya_creada', v_ya, 'tarea_id', v_tarea, 'tarea', motor.tarea_json(v_tarea),
    -- Lo que, según la app, no hay en el almacén (no impide crearla: el operario marca lo que mete de verdad).
    'avisos', case when v_ya or not motor.stock_almacen_activo() then '[]'::jsonb else coalesce((
      select jsonb_agg('De ' || p.nombre || ' ' || f.nombre || ' hay ' || greatest(coalesce(s.esperado, 0), 0)::int
                       || ' en el almacén según la app y pides ' || (l ->> 'cantidad') || '.' order by p.nombre, f.orden)
        from jsonb_array_elements(v_lineas) l
        join public.catalogo_productos p on p.id = (l ->> 'producto_id')::uuid
        join public.catalogo_formatos f on f.id = (l ->> 'formato_id')::uuid
        left join motor.stock_almacen_esperado(p_ahora) s on s.tipo = 'cajas' and s.producto_id = p.id and s.formato_id = f.id
       where coalesce(s.esperado, 0) < (l ->> 'cantidad')::int), '[]'::jsonb) end)
    -- El operario sigue con lo que le toca ahora, como al terminar una tarea.
    || case when v_rol = 'operario' then jsonb_build_object('tarea_activa', motor.tarea_activa_de(p_persona, p_ahora)) else '{}'::jsonb end;
end;
$$;

create function motor.api_opciones_entrega_extra() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare v_error jsonb := motor.persona_actual();
begin
  if v_error is not null then return v_error; end if;
  return motor.opciones_entrega_extra_de(now());
end; $$;
create function motor.api_crear_entrega_extra(p_id_cliente uuid, p_tienda uuid, p_lineas jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_error jsonb := motor.persona_actual();
begin
  if v_error is not null then return v_error; end if;
  return motor.crear_entrega_extra_de(auth.uid(), p_id_cliente, p_tienda, p_lineas, now());
end; $$;
create function public.opciones_entrega_extra() returns jsonb
language sql stable set search_path to '' as $$ select motor.api_opciones_entrega_extra() $$;
create function public.crear_entrega_extra(id_cliente uuid, tienda_id uuid, lineas jsonb) returns jsonb
language sql set search_path to '' as $$ select motor.api_crear_entrega_extra(id_cliente, tienda_id, lineas) $$;

revoke all on function motor.opciones_entrega_extra_de(timestamptz), motor.crear_entrega_extra_de(uuid, uuid, uuid, jsonb, timestamptz),
  motor.api_opciones_entrega_extra(), motor.api_crear_entrega_extra(uuid, uuid, jsonb),
  public.opciones_entrega_extra(), public.crear_entrega_extra(uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function motor.api_opciones_entrega_extra(), motor.api_crear_entrega_extra(uuid, uuid, jsonb),
  public.opciones_entrega_extra(), public.crear_entrega_extra(uuid, uuid, jsonb) to authenticated;
