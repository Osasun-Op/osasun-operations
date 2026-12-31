-- T-0039 — Reposición extra a una tienda el mismo día (decisión del propietario, 30 y 31/12/2026). Funciona como el reparto,
-- pero se activa con su botón cuando hace falta, para una tienda de las del reparto. Puede haber varias el mismo día.
--   · La prepara guardar_reparto con tipo «extra»: dice el máximo que se puede llevar (cajas hechas + las que salen del
--     granel, sin lo comprometido) y no deja pedir más. La guarda servidor_guardar_reposicion_extra (nueva).
--   · Es un reparto de tipo «extra» con una tarea urgente del operario (clave «reposicion_extra:…»): hace las cajas que
--     faltan y prepara la bolsa. Al terminarla, lo metido sale del almacén y va de camino.
--   · En la tienda sale la tarea «Reposición extra», que se apunta como la reposición de siempre (apuntar_reposicion).
--   · bolsas_tienda.extra: la bolsa del reparto (o el envío) sigue siendo una por tienda y día; las extra, aparte.
-- Deshacer: volver a crear las funciones que cambian como están en las migraciones anteriores (bolsa_tienda_json, con dos
-- parámetros), borrar servidor_guardar_reposicion_extra y motor.preparar_reposiciones_extra y, si no hay ninguna reposición
-- extra, volver a poner repartos_tipo_check, repartos_uno_aceptado y bolsas_tienda_centro_id_fecha_key y quitar la columna.

alter table public.repartos drop constraint repartos_tipo_check;
alter table public.repartos add constraint repartos_tipo_check check (tipo in ('reparto', 'envio', 'extra'));
drop index public.repartos_uno_aceptado;
create unique index repartos_uno_aceptado on public.repartos (jornada_id, tipo) where estado = 'aceptado' and tipo <> 'extra';

alter table public.bolsas_tienda add column extra boolean not null default false;
alter table public.bolsas_tienda drop constraint bolsas_tienda_centro_id_fecha_key;
create unique index bolsas_tienda_centro_id_fecha_key on public.bolsas_tienda (centro_id, fecha) where not extra;
create unique index bolsas_tienda_extra_key on public.bolsas_tienda (reparto_id) where extra;

-- La tienda: por cada reposición extra que el almacén ha terminado (7 días como mucho), su tarea «Reposición extra». Si la
-- tienda ya ha cerrado, le sale el siguiente día que abre.
create function motor.preparar_reposiciones_extra(p_persona uuid, p_jornada uuid, p_ahora timestamptz)
returns void language plpgsql set search_path to '' as $$
declare
  j public.jornadas;
  v_plantilla uuid;
  v_tarea uuid;
  x record;
begin
  select * into j from public.jornadas where id = p_jornada;
  if j.id is null or p_ahora >= motor.limite_tienda_en(j.persona_id, j.fecha) then
    return;
  end if;
  for x in
    select r.id as reparto_id, t.terminada_en as salida
      from public.repartos r
      join public.tareas t on t.id = (r.resultado -> 'tareas' ->> 'bolsas')::uuid
     where r.tipo = 'extra' and r.pegado_en > p_ahora - interval '7 days'
       and t.estado = 'hecha' and t.terminada_en <= p_ahora
       and exists (select 1 from public.tarea_elementos e
                    where e.tarea_id = t.id and e.destino_id = j.centro_id and e.cantidad_hecha > 0)
       and not exists (select 1 from public.bolsas_tienda b where b.reparto_id = r.id and b.extra)
     order by t.terminada_en
  loop
    perform pg_advisory_xact_lock(hashtextextended('reposicion_extra:' || x.reparto_id, 0));
    if exists (select 1 from public.bolsas_tienda where reparto_id = x.reparto_id and extra) then
      continue;
    end if;
    v_plantilla := coalesce(v_plantilla, (select id from public.plantillas_tarea
                                           where centro_id = j.centro_id and codigo = 'reposicion' and activa));
    v_tarea := case when v_plantilla is not null
                    then motor.insertar_desde_plantilla(j.id, v_plantilla, 'reposicion_extra:' || x.reparto_id, 'reparto') end;
    if v_tarea is null then
      return;
    end if;
    update public.tareas
       set titulo = 'Reposición extra', disponible_desde = p_ahora,
           porque = 'Viene del almacén, aparte de la bolsa del reparto (preparada a las ' || motor.hora_texto(x.salida) || '). '
                    || 'Cuando llegue, colócala y comprueba que ha llegado todo lo de la lista.'
     where id = v_tarea;
    insert into public.bolsas_tienda (centro_id, fecha, reparto_id, tarea_id, salida_en, extra)
    values (j.centro_id, j.fecha, x.reparto_id, v_tarea, x.salida, true);
    perform motor.registrar('reposicion_extra_en_camino', p_persona, j.id, v_tarea,
                            jsonb_build_object('reparto', x.reparto_id, 'preparada', x.salida));
  end loop;
end;
$$;

-- El servidor: guarda la reposición extra ya calculada (guardar_reparto con tipo «extra»). Siempre es una nueva: no sustituye
-- a otra. Repetir con el mismo id_cliente no la duplica.
create function public.servidor_guardar_reposicion_extra(
  p_persona uuid, p_jornada uuid, p_texto text, p_huella text, p_fecha_texto date, p_lectura uuid, p_lineas jsonb,
  p_produccion jsonb, p_bolsas jsonb, p_id_cliente uuid, p_ahora timestamptz default now())
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
  v_id uuid;
  v_tarea uuid;
  v_tienda text := (select nombre from public.centros_trabajo where id = (p_bolsas -> 0 ->> 'destino_id')::uuid);
  v_operario uuid := (select persona_id from public.jornadas where id = p_jornada);
  v_es_suya boolean := p_persona = v_operario;
  v_min_caja integer := coalesce((select (valor #>> '{}')::int from public.configuracion
                                  where clave = 'duracion_min_por_caja' and centro_id is null), 1);
  v_min_bolsa integer := coalesce((select (valor #>> '{}')::int from public.configuracion
                                   where clave = 'duracion_min_por_bolsa' and centro_id is null), 3);
  v_haz integer := (select coalesce(sum((x ->> 'faltan')::int), 0)::int from jsonb_array_elements(coalesce(p_produccion, '[]')) x);
  v_cajas integer;
  v_resultado jsonb;
begin
  if p_id_cliente is null or v_tienda is null or jsonb_array_length(p_bolsas) <> 1 then
    return motor.error('DATOS_NO_VALIDOS', 'Una reposición extra va a una sola tienda.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('reposicion_extra:' || p_id_cliente, 0));
  select r.id, r.resultado into v_id, v_resultado from public.repartos r where r.id_cliente = p_id_cliente;
  if v_id is not null then
    return v_resultado || jsonb_build_object('ya_guardado', true,
      'tarea_activa', case when v_es_suya then motor.tarea_activa_de(p_persona, p_ahora) end);
  end if;
  if (motor.turno_abierto(p_jornada)).id is null and motor.turno_a_empezar(p_jornada, p_ahora) is null then
    return motor.error('TURNOS_CERRADOS', 'El almacén ya ha terminado por hoy: no se puede preparar una reposición extra.');
  end if;

  insert into public.repartos (jornada_id, tipo, texto_original, huella, fecha_en_texto, estado, lectura_id, pegado_por, pegado_en,
                               id_cliente)
  values (p_jornada, 'extra', p_texto, p_huella, p_fecha_texto, 'aceptado', p_lectura, p_persona, p_ahora, p_id_cliente)
  returning id into v_id;
  insert into public.reparto_lineas (reparto_id, num_linea, texto, clase, destino_id, cantidad, producto, formato)
  select v_id, (l ->> 'num')::int, l ->> 'texto', l ->> 'clase', (l ->> 'destino_id')::uuid, (l ->> 'cantidad')::int,
         l ->> 'producto', l ->> 'formato'
    from jsonb_array_elements(coalesce(p_lineas, '[]')) l;

  -- Una sola tarea, como el envío: primero las cajas que faltan y luego la bolsa. Urgente: le sale en cuanto termina lo que
  -- está haciendo. Si no se hace hoy, consta como no hecha (no pasa a mañana).
  insert into public.tareas (jornada_id, clave, origen, titulo, porque, contenido, obligatoria, urgente, disponible_desde,
                             no_terminada, orden, creada_por, id_cliente, reparto_id, duracion_min)
  values (p_jornada, 'reposicion_extra:' || p_id_cliente, case when v_es_suya then 'evento' else 'administracion' end,
          'Prepara la reposición extra para ' || v_tienda,
          'Va hoy, aparte de la bolsa del reparto. Marca lo que metes: al terminar, va de camino a la tienda.',
          'bolsas', true, true, p_ahora, 'nada', 40, p_persona, p_id_cliente, v_id, v_haz * v_min_caja + v_min_bolsa)
  returning id into v_tarea;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad, motivo, orden_sugerido, calculo)
  select v_tarea, 'referencia_produccion', 'extra', x ->> 'producto', coalesce(x ->> 'formato', ''), (x ->> 'faltan')::int,
         x ->> 'aviso', coalesce((x ->> 'orden')::int, 0), x || jsonb_build_object('lectura_id', p_lectura)
    from jsonb_array_elements(coalesce(p_produccion, '[]')) x where (x ->> 'faltan')::int > 0;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, destino_id, cantidad, orden_sugerido)
  select v_tarea, 'caja_bolsa', 'extra', i ->> 'producto', coalesce(i ->> 'formato', ''), (b ->> 'destino_id')::uuid,
         (i ->> 'cantidad')::int, coalesce((i ->> 'orden')::int, 0)
    from jsonb_array_elements(p_bolsas) b, jsonb_array_elements(b -> 'items') i;
  select sum((i ->> 'cantidad')::int) into v_cajas from jsonb_array_elements(p_bolsas -> 0 -> 'items') i;

  v_resultado := jsonb_build_object(
    'reparto_id', v_id, 'estado', 'aceptado', 'tipo', 'extra', 'sale', null, 'sustituye_a', null,
    'produccion', coalesce(p_produccion, '[]'),
    'bolsas', jsonb_build_array(jsonb_build_object('destino_id', p_bolsas -> 0 ->> 'destino_id', 'destino', v_tienda,
                                                   'cajas', v_cajas, 'cambia', false)),
    'tareas', jsonb_build_object('produccion', v_tarea, 'bolsas', v_tarea),
    'datos_leidos_en', (select leido_en from public.lecturas_sheets where id = p_lectura),
    'texto_whatsapp', p_texto);
  update public.repartos set resultado = v_resultado where id = v_id;
  perform motor.registrar('reposicion_extra_creada', p_persona, p_jornada, v_tarea,
                          jsonb_build_object('reparto', v_id, 'tienda', p_bolsas -> 0 ->> 'destino_id', 'cajas', v_cajas,
                                             'por_hacer', v_haz, 'a_las', p_ahora));
  return v_resultado || jsonb_build_object('tarea_activa',
                                           case when v_es_suya then motor.tarea_activa_de(p_persona, p_ahora) end);
end;
$$;
revoke all on function motor.preparar_reposiciones_extra(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.servidor_guardar_reposicion_extra(uuid, uuid, text, text, date, uuid, jsonb, jsonb, jsonb, uuid, timestamptz)
  from public, anon, authenticated;
grant execute on function public.servidor_guardar_reposicion_extra(uuid, uuid, text, text, date, uuid, jsonb, jsonb, jsonb, uuid, timestamptz)
  to service_role;

create or replace function motor.en_camino_tiendas(p_ahora timestamp with time zone)
 RETURNS TABLE(centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma; la bolsa del reparto a una tienda
  -- con ventas en la tablet, hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho (lo recibido pasa
  -- a su stock); a las demás, como hasta ahora. T-0040: también los pedidos de cliente que se dejan en la tienda.
  -- T-0039: la reposición extra, como la bolsa del reparto.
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
     where t.estado = 'hecha' and (t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') or t.clave like 'reposicion_extra:%')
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
   where case when el.clave in ('preparar_envio', 'preparar_envio_viernes')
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
       and (((t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') or t.clave like 'reposicion_extra:%') and e.tipo = 'caja_bolsa')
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
     and (((t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') or t.clave like 'reposicion_extra:%') and e.tipo = 'caja_bolsa')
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
     and (((s.clave = 'bolsas' or s.clave like 'reposicion_extra:%')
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
   where r.jornada_id = p_jornada and r.estado = 'aceptado' and r.tipo <> 'extra'
     and not case r.tipo when 'reparto' then s.bolsas else s.envio end
  union all
  -- T-0039: las reposiciones extra que aún no han salido.
  select 'extra', null::uuid, t.creada_en, e.producto, e.formato, e.cantidad
    from public.tareas t join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa'
   where t.jornada_id = p_jornada and t.clave like 'reposicion_extra:%' and t.estado <> 'cancelada'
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
                                                  'pedido_nacex', 'pedido_nacex_viernes', 'nacex_viernes', 'nacex_salida', 'reposicion_extra'),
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
                             when e.lote = 'extra' then 'Reposición extra'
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

create or replace function motor.atender_peticiones_tienda(p_reparto uuid, p_lista jsonb, p_ahora timestamp with time zone)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  r public.repartos;
  v_n integer;
begin
  select * into r from public.repartos where id = p_reparto;
  update public.peticiones_tienda
     set estado = 'pendiente', reparto_id = null, atendida_en = null
   where estado = 'atendida'
     and reparto_id in (select x.id from public.repartos x where x.jornada_id = r.jornada_id and x.tipo = r.tipo
                                                                 and (r.tipo <> 'extra' or x.id = r.id));
  update public.peticiones_tienda p
     set estado = 'atendida', reparto_id = r.id, atendida_en = p_ahora
   where p.estado = 'pendiente'
     and exists (select 1 from motor.destino_peticion(p.centro_id) d, jsonb_array_elements(coalesce(p_lista, '[]')) x
                  where d.tipo = case when r.tipo = 'extra' then 'reparto' else r.tipo end and (x ->> 'destino_id')::uuid = d.destino_id
                    and upper(x ->> 'texto') = upper(p.texto));
  get diagnostics v_n = row_count;
  if v_n > 0 then
    perform motor.registrar('peticiones_tienda_atendidas', null, r.jornada_id, null,
                            jsonb_build_object('reparto', r.id, 'atendidas', v_n));
  end if;
  return v_n;
end;
$$;

drop function motor.bolsa_tienda_json(uuid, date);
create function motor.bolsa_tienda_json(p_centro uuid, p_fecha date, p_tarea_extra uuid default null)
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
  from public.bolsas_tienda b where b.centro_id = p_centro
     -- T-0039: la bolsa del reparto de ese día o, con su tarea, la de una reposición extra.
     and case when p_tarea_extra is null then b.fecha = p_fecha and not b.extra else b.extra and b.tarea_id = p_tarea_extra end
$$;
revoke all on function motor.bolsa_tienda_json(uuid, date, uuid) from public, anon, authenticated;

create or replace function motor.tarea_tienda_json(p_tarea uuid, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $$
begin
  return (
  select jsonb_build_object(
    'id', t.id, 'clave', t.clave, 'titulo', t.titulo, 'porque', t.porque, 'tipo', t.contenido,
    'hora', motor.hora_texto(t.disponible_desde), 'desde', t.disponible_desde,
    'estado', t.estado,
    -- Tarea 40: se puede marcar hasta una hora después de cerrar (limite_tienda_en); pasado eso, no.
    'se_puede_marcar', case when t.contenido = 'explicar' then motor.explicar_abierta(t.id, p_ahora)  -- Tarea 47
                            else t.estado = 'pendiente' and t.disponible_desde <= p_ahora
                                 and p_ahora < coalesce(li.limite, 'infinity'::timestamptz) end,
    -- Pasado el margen del cierre, lo que no se ha hecho queda como no hecho (no pasa al día siguiente).
    -- Tarea 33: con la ayuda que usan también las marcas del panel y los cierres de caja (Tarea 40: con el margen).
    -- Tarea 47: «Explica…» no cuenta nunca como no hecha.
    'no_hecha', t.estado = 'pendiente' and t.contenido <> 'explicar' and p_ahora >= li.limite,
    'motivo', t.motivo_no_hecha,
    'terminada_en', t.terminada_en, 'hora_fin', motor.hora_texto(t.terminada_en),
    'hecha_por', case when t.estado in ('hecha', 'cancelada') then (
      select r.datos ->> 'hecha_por' from public.registro_eventos r
       where r.tarea_id = t.id and r.tipo in ('tarea_terminada', 'video_no_pudo') order by r.id desc limit 1) end,
    'puntos', coalesce((
      select jsonb_agg(jsonb_build_object('id', e.id,
                                          -- T-0021 · Tarea 50: con ventas en la tablet, el cierre de caja se cuadra con la Z.
                                          'texto', case when k.cuadra
                                                        then 'Cierre de caja: ¿coincide con la Z?' else e.producto end,
                                          'hecho', e.estado = 'hecho',
                                          'hecho_por', e.calculo ->> 'hecho_por', 'a_las', motor.hora_texto(e.terminado_en),
                                          -- Tarea 28: los puntos que piden algo más que un toque.
                                          'pide', case when k.cuadra then 'cuadrar_caja'
                                                  else case k.especial when 'efectivo' then 'efectivo'
                                                                               when 'cierre_caja' then 'cierre_caja'
                                                                               -- Tarea 30b: Z y nº de ventas.
                                                                               when 'cierre_caja_corto' then 'cierre_caja_corto' end end,
                                          'efectivo_esperado', case when k.especial = 'efectivo'
                                                                    then (e.calculo ->> 'esperado')::numeric end,
                                          'datos', e.calculo -> 'datos')
                       -- T-0021 · Tarea 50: los totales de la app y si espera al recuento.
                       || case when k.cuadra
                               then jsonb_build_object('caja', motor.caja_app_json(j.centro_id, j.fecha, t.id)) else '{}'::jsonb end
                       order by e.orden_sugerido, e.producto)
        from public.tarea_elementos e
        cross join lateral (select motor.punto_especial(e) as especial offset 0) pe
        cross join lateral (
          select pe.especial, case when pe.especial in ('cierre_caja', 'cierre_caja_corto')
                                   then motor.cuadra_con_app(j.centro_id, e) else false end as cuadra offset 0) k
       where e.tarea_id = t.id and e.tipo = 'punto'), '[]'::jsonb),
    'video', (select jsonb_build_object('enlace', v.enlace, 'aprendido', v.aprendido, 'no_pudo', v.no_pudo)
                from public.videos_tienda v where v.tarea_id = t.id),
    -- Tarea 28: lo que trae la bolsa («Recibe la bolsa» y «Coloca y apunta la reposición»).
    'bolsa', case when t.clave in ('recibe_bolsa', 'reposicion') then motor.bolsa_tienda_json(j.centro_id, j.fecha)
                  -- T-0039: «Reposición extra», con lo suyo.
                  when t.clave like 'reposicion_extra:%' then motor.bolsa_tienda_json(j.centro_id, j.fecha, t.id) end,
    -- Tarea 28: lo que se ha pedido en «Revisa las muestras».
    'muestras', case when t.contenido = 'muestras' then coalesce((
      select jsonb_agg(jsonb_build_object('producto', p.producto, 'formato', p.formato, 'cantidad', p.cantidad,
                                          'estado', p.estado) order by p.creada_en, p.id)
        from public.peticiones_tienda p where p.tarea_id = t.id), '[]'::jsonb) end,
    -- Tarea 31: lo que se ha apuntado en «Revisa los productos atascados», con su estado.
    'atascados', case when t.contenido = 'atascados' then coalesce((
      select jsonb_agg(motor.atascado_json(a.id, 'tiene', p_ahora) order by a.creada_en, a.producto)
        from public.atascados a where a.tarea_id = t.id), '[]'::jsonb) end)
    -- T-0019 · Tarea 47: «Explica…», con para quién es y una línea por caso (el más antiguo primero).
    || case when t.contenido = 'explicar' then jsonb_build_object(
         'para', (select jsonb_build_object('persona_tienda_id', pt.id, 'nombre', pt.nombre)
                    from public.personas_tienda pt where pt.id = split_part(t.clave, ':', 2)::uuid),
         'lineas', coalesce((
           select jsonb_agg(jsonb_build_object('caso_id', c.id, 'texto', motor.texto_caso(c), 'respuesta', c.respuesta)
                            order by c.fecha, c.turno, c.tipo <> 'retraso', c.creado_en, c.tarea_titulo)
             from public.casos_tienda c where c.tarea_explica_id = t.id), '[]'::jsonb))
       else '{}'::jsonb end
    -- T-0021 · Tarea 50: «Recuento de cajas», en qué punto está (sin cifras).
    || case when t.contenido = 'recuento_cajas' then jsonb_build_object('recuento', motor.recuento_estado_json(t.id))
       else '{}'::jsonb end
  from public.tareas t join public.jornadas j on j.id = t.jornada_id
  cross join lateral (select motor.limite_tienda_en(j.persona_id, j.fecha) as limite offset 0) li
  where t.id = p_tarea);
end;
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
  select * into b from public.bolsas_tienda where centro_id = j.centro_id
     -- T-0039: «Reposición extra», la de su tarea.
     and case when t.clave like 'reposicion_extra:%' then extra and tarea_id = t.id else fecha = j.fecha and not extra end;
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
            case when b.extra then 'Reposición extra del ' else 'Bolsa del reparto del ' end || to_char(j.fecha, 'DD/MM') || '. ' || motor.diferencias_texto(v_faltan, v_sobran)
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

create or replace function motor.tienda_hoy_de(p_persona uuid, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  v_hoy date := motor.fecha_local(p_ahora);
  v_dia integer := extract(isodow from v_hoy);
  pe public.personas;
  c public.centros_trabajo;
  v_jornada uuid;
  v_turno text;
  tt public.turnos_tienda;
  v_atascados jsonb;
begin
  select * into pe from public.personas where id = p_persona;
  select * into c from public.centros_trabajo where id = pe.centro_id;
  v_jornada := motor.generar_jornada(p_persona, v_hoy);
  -- Tarea 28: si ha salido el reparto y trae bolsa para esta tienda, «Recibe la bolsa».
  perform motor.preparar_bolsa_tienda(p_persona, v_jornada, p_ahora);
  -- T-0039: las reposiciones extra que el almacén ya ha preparado.
  perform motor.preparar_reposiciones_extra(p_persona, v_jornada, p_ahora);
  -- Tarea 30b: las tiendas que reciben por envío, los envíos que les han salido.
  perform motor.preparar_envios_tienda(p_persona, p_ahora);
  -- Tarea 31: lo ofrecido el martes que nadie ha pedido pasa a Administración.
  perform motor.vencer_atascados(p_ahora);
  v_atascados := motor.atascados_tienda_json(c.id, p_ahora);
  v_turno := motor.turno_tienda_ahora(p_persona, p_ahora);
  tt := motor.en_turno_tienda(v_jornada);
  return jsonb_build_object(
    'tienda', jsonb_build_object('id', c.id, 'codigo', c.codigo, 'nombre', c.nombre),
    'fecha', v_hoy,
    'ahora', motor.hora_texto(p_ahora),
    'abierta_hoy', v_jornada is not null,
    'cerrado', motor.dia_cerrado(c.id, v_hoy),
    -- Tarea 32: el horario, los avisos y las tareas, con las mismas ayudas que el panel de Administración.
    'horario', motor.horario_tienda_json(p_persona, v_hoy),
    'turno', v_turno,
    'en_turno', case when tt.id is not null then
      jsonb_build_object('persona_id', tt.persona_tienda_id, 'nombre', tt.nombre, 'turno', tt.turno,
                         'desde', motor.hora_texto(tt.empezado_en)) end,
    'personas', coalesce((
      select jsonb_agg(x.o order by x.sugerida desc, x.nombre)
        from (select pt.nombre,
                     (pt.cuando = 'siempre' or (pt.cuando = 'entre_semana' and v_dia <= 5) or (pt.cuando = 'sabados' and v_dia = 6))
                     and (pt.turno is null or v_turno is null or pt.turno = v_turno) as sugerida,
                     jsonb_build_object('id', pt.id, 'nombre', pt.nombre, 'cuando', pt.cuando, 'turno', pt.turno,
                       'sugerida', (pt.cuando = 'siempre' or (pt.cuando = 'entre_semana' and v_dia <= 5) or (pt.cuando = 'sabados' and v_dia = 6))
                                   and (pt.turno is null or v_turno is null or pt.turno = v_turno)) as o
                from public.personas_tienda pt where pt.centro_id = c.id and pt.activo) x), '[]'::jsonb),
    'avisos', motor.avisos_tienda_json(p_persona, p_ahora),
    'tareas', motor.tareas_tienda_json(v_jornada, p_ahora),
    -- Tarea 28: por dónde va el reparto, las peticiones (muestras y material) y si puede pedir material.
    'reparto', motor.seguimiento_reparto_json(c.id, v_hoy, p_ahora),
    'peticiones', motor.peticiones_tienda_json(c.id, p_ahora),
    'pedir_material', coalesce((select (k.valor #>> '{}')::boolean from public.configuracion k
                                 where k.clave = 'pedir_material' and k.centro_id = c.id), false),
    -- Tarea 30: las incidencias de la tienda (abiertas y cerradas hoy) y qué opciones tiene.
    'incidencias', (select coalesce(jsonb_agg(i.x order by i.n), '[]'::jsonb)
                      from jsonb_array_elements(motor.incidencias_tienda_json(p_persona, p_ahora)) with ordinality i(x, n)
                     -- T-0043: este aviso es solo para Administración.
                     where i.x ->> 'opcion' is distinct from 'recogida_sin_stock'),
    'opciones_incidencia', motor.opciones_incidencia_json(c.id),
    -- Tarea 30b: «Envíos» (tiendas que reciben por envío) y cuántos quedan sin confirmar.
    'envios', motor.envios_tienda_json(c.id, p_ahora),
    'envios_sin_confirmar', motor.envios_sin_confirmar(c.id),
    -- Tarea 30c: los pedidos de cliente para recoger en la tienda, con su estado.
    'pedidos', motor.pedidos_de_tienda_json(c.id, p_ahora),
    -- Tarea 31: lo atascado de la tienda, las ofertas de las demás («Las quiero»), lo que ha pedido y sus promociones
    -- abiertas («Ya no queda»).
    'atascados', v_atascados -> 'atascados',
    'ofertas_atascados', v_atascados -> 'ofertas_atascados',
    'atascados_pedidos', v_atascados -> 'atascados_pedidos',
    'promociones', v_atascados -> 'promociones',
    -- T-0021 · Tarea 49: si la tienda vende en la tablet («Nueva venta», «Mis ventas» y «Pendientes de entregar»).
    'ventas_activas', motor.ventas_activas(c.id));
end;
$$;
