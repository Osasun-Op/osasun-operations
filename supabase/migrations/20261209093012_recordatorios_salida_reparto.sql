-- T-0018 · Tarea 46 · Recordatorios en «Salida del reparto»: Nacex del viernes y atascados por recoger
-- (ESTADO_DEL_SISTEMA.md; decisión del propietario, 09/12/2026). Solo en pruebas: producción espera.
-- El 04/12, a las 10:45 salieron a la vez «Lleva en el reparto lo que va a Nacex…» (nacex_viernes, orden 49) y «Salida
-- del reparto» (salida_reparto, orden 50). El operario hizo la ruta con la de Nacex y empezó «Salida del reparto» a las
-- 12:15: las tiendas vieron la salida a esa hora. Y los atascados por recoger solo se veían en «Cerrar incidencias».
-- Durante la ruta el operario conduce: son recordatorios, no tareas. Salen en las paradas de «Salida del reparto»
-- (reparto_de_hoy.paradas, en tarea_activa y en estado_actual), a la vista todo el reparto, sin pulsar nada.
--   1. Nacex del viernes: la plantilla nacex_viernes se desactiva (no se borra) y, en motor.paradas_reparto, sale al
--      final «A la vuelta, pasa por Nacex a dejar el envío / el pedido de cliente / el envío y el pedido de cliente»
--      (con más de uno, «los pedidos de cliente»), con las mismas condiciones que tenía la plantilla: viernes, hay_envio
--      y sale_operario. Lo que haya ese día: el envío aceptado y los pedidos de cliente por Nacex no cancelados.
--   2. Atascados por recoger (por_recoger, con su incidencia de recogida abierta): salen si la tienda de recogida tiene
--      bolsa en el reparto de ese día (motor.tiendas_con_bolsa) y, si van a otra tienda del reparto, también esa. Al
--      almacén o a una tienda que recibe por envío, basta la de recogida. Texto: la descripción de su incidencia.
--      Desaparecen al cerrar la incidencia, como ahora.
--   3. Cada parada conserva sus claves y añade `tipo`: 'sin_granel', 'atascado' o 'nacex' (la de Nacex, sin origen ni
--      destino). Orden: sin granel y atascados juntos (tienda de recogida, de destino, producto, formato); Nacex, la última.
-- No cambia nada más: las funciones que nombran nacex_viernes se quedan como están.
--
-- Deshacer: volver a activar la plantilla nacex_viernes y volver a crear motor.paradas_reparto como está en
-- 20261029140000.

-- ---------------------------------------------------------------------------
-- 1. La plantilla nacex_viernes deja de generar la tarea (no se borra)
-- ---------------------------------------------------------------------------
update public.plantillas_tarea set activa = false where codigo = 'nacex_viernes';

-- Si quedara alguna pendiente, se cancela con su motivo y su registro.
do $$
declare
  t record;
begin
  for t in update public.tareas
              set estado = 'cancelada',
                  motivo_no_hecha = 'Ya no es una tarea: es un recordatorio en «Salida del reparto» (Tarea 46)'
            where clave = 'nacex_viernes' and estado in ('pendiente', 'en_curso', 'bloqueada')
           returning id, jornada_id
  loop
    perform motor.registrar('tarea_cancelada', null, t.jornada_id, t.id,
                            jsonb_build_object('motivo', 'Ya no es una tarea: es un recordatorio en «Salida del reparto» (Tarea 46)',
                                               'a_las', now()));
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Las paradas de «Salida del reparto», con los recordatorios
-- ---------------------------------------------------------------------------
create or replace function motor.paradas_reparto(p_jornada uuid)
returns jsonb language sql stable set search_path = '' as $$
  with con_bolsa as (select b.centro_id from motor.tiendas_con_bolsa(p_jornada) b),
  -- R1e: «Recoge N [producto formato] en [origen] y déjalas en [destino]».
  sin_granel as (
    select 'sin_granel' as tipo, 0 as grupo, o.id as origen_id, o.nombre as origen, d.id as destino_id, d.nombre as destino,
           x.producto, x.formato, x.cantidad,
           'Recoge ' || x.cantidad || ' ' || motor.texto_referencia(x.producto, x.formato)
             || ' en ' || o.nombre || ' y déjalas en ' || d.nombre as texto
      from motor.decisiones_sin_granel(p_jornada) x
      join public.centros_trabajo o on o.id = x.origen_id
      join public.centros_trabajo d on d.id = x.destino_id
     where x.accion = 'otra_tienda'),
  -- Atascados por recoger, con su incidencia de recogida abierta. Si van a otra tienda del reparto, también tiene que
  -- tener bolsa ese día; al almacén o a una tienda que recibe por envío, basta la de recogida.
  atascado as (
    select 'atascado', 0, o.id, o.nombre, case when v.a_tienda then d.id end, case when v.a_tienda then d.nombre end,
           a.producto, a.formato, a.cantidad, i.descripcion
      from public.atascados a
      join public.incidencias i on i.id = a.recogida_id and i.opcion = 'recogida_atascado' and i.estado = 'abierta'
      join public.centros_trabajo o on o.id = a.centro_id
      left join public.centros_trabajo d on d.id = a.pedido_por
      cross join lateral (
        select a.pedido_por is not null
               and (select dp.tipo from motor.destino_peticion(a.pedido_por) dp) is distinct from 'envio' as a_tienda) v
     where a.estado = 'por_recoger'
       and a.centro_id in (select centro_id from con_bolsa)
       and (not v.a_tienda or a.pedido_por in (select centro_id from con_bolsa))),
  -- Nacex del viernes (antes, la tarea nacex_viernes): viernes, hay envío y sale el operario.
  nacex as (
    select 'nacex', 1, null::uuid, null::text, null::uuid, null::text, null::text, null::text, null::integer,
           'A la vuelta, pasa por Nacex a dejar '
             || case when c.envio and c.pedidos > 0 then 'el envío y ' when c.envio then 'el envío' else '' end
             || case when c.pedidos = 1 then 'el pedido de cliente' when c.pedidos > 1 then 'los pedidos de cliente' else '' end
      from public.jornadas j
      cross join lateral (
        select exists (select 1 from public.repartos r
                        where r.jornada_id = j.id and r.tipo = 'envio' and r.estado = 'aceptado') as envio,
               (select count(*) from public.pedidos_cliente p left join public.tareas t on t.id = p.tarea_id
                 where p.jornada_id = j.id and p.entrega = 'nacex' and t.estado is distinct from 'cancelada') as pedidos) c
     where j.id = p_jornada and extract(isodow from j.fecha) = 5
       and motor.condicion_estado(j, 'hay_envio') and motor.condicion_estado(j, 'sale_operario')
       and (c.envio or c.pedidos > 0)),
  todas as (select * from sin_granel union all select * from atascado union all select * from nacex)
  select coalesce(jsonb_agg(jsonb_build_object(
           'tipo', tipo, 'origen_id', origen_id, 'origen', origen, 'destino_id', destino_id, 'destino', destino,
           'producto', producto, 'formato', formato, 'cantidad', cantidad, 'texto', texto)
           order by grupo, origen, destino, producto, formato), '[]'::jsonb)
    from todas
$$;

revoke execute on all functions in schema motor from public;
