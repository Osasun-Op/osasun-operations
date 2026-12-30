-- T-0033 — Una venta no se resta dos veces por el recuento de la tienda (decisión del propietario, 30/12/2026).
-- 1. Anular devuelve siempre al stock todo lo que restó la venta, también después del recuento. Antes, lo vendido
--    antes de contar no volvía y, al meter la venta otra vez, se restaba dos veces (Bilbao, 28 y 30/12).
-- 2. Una venta apuntada después del recuento cubre primero las cajas que faltaron de ese producto en el recuento de ese
--    día; solo resta lo que pase (Durango, 30/12). Cada caja que falta la cubre una sola venta. Si no faltó, resta normal.
--    La venta guarda su movimiento entero (el consumo no cambia) y lo cubierto va en otro, «cubierta», en positivo.
-- 3. Una venta anulada después del recuento y metida otra vez gasta primero las cajas que devolvió la anulación.
-- No cambia: la reposición apuntada después del recuento, las entregas de pendientes, las retiradas ni los atascados.
-- No toca datos guardados.
-- Deshacer: volver a crear las tres funciones como están en 20261214210012 (anular), 20261215100012 (guardar_venta) y
-- 20261222220012 (fijar_recuento_grupo), y quitar motor.cubrir_recuento.

alter table public.movimientos_stock_tienda drop constraint movimientos_stock_tienda_motivo_check;
alter table public.movimientos_stock_tienda add constraint movimientos_stock_tienda_motivo_check
  check (motivo in ('venta', 'regalo', 'entrega', 'anulacion', 'recuento', 'envio', 'reparto', 'traspaso', 'retirada',
                    'atascado', 'cubierta'));

create or replace function motor.cubrir_recuento(p_venta uuid, p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  v public.ventas;
  x record;
  c record;
  v_cubre integer;
begin
  select * into v from public.ventas where id = p_venta;
  -- Lo normal: ese día no hay recuento con cajas de menos.
  if not exists (select 1 from public.recuentos_tienda r join public.recuento_tienda_lineas l on l.recuento_id = r.id
                  where r.centro_id in (select motor.miembros_stock(motor.unidad_stock(v.centro_id)))
                    and r.fecha = v.fecha and l.diferencia < 0) then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('cubrir:' || motor.unidad_stock(v.centro_id) || ':' || v.fecha, 0));
  for x in
    select m.producto_id, m.formato_id, sum(-m.cantidad)::int as cajas, max(m.creado_en) as creado_en
      from public.movimientos_stock_tienda m
     where m.venta_id = p_venta and m.motivo in ('venta', 'regalo')
     group by 1, 2 order by 1, 2
  loop
    with corte as (  -- cuándo contó esa línea cada tienda del stock (Rentería y Donosti van juntas)
      select r.centro_id, l.id, l.fijada_en, l.diferencia
        from public.recuentos_tienda r join public.recuento_tienda_lineas l on l.recuento_id = r.id
       where r.centro_id in (select motor.miembros_stock(motor.unidad_stock(v.centro_id))) and r.fecha = v.fecha
         and l.producto_id = x.producto_id and l.formato_id = x.formato_id and l.fijada_en is not null),
    mov as (
      select m.*, k.fijada_en, s.estado
        from public.movimientos_stock_tienda m join corte k on k.centro_id = m.centro_id
        join public.ventas s on s.id = m.venta_id
       where m.producto_id = x.producto_id and m.formato_id = x.formato_id)
    select (select min(k.fijada_en) from corte k where k.centro_id = v.centro_id) as contada_en,
           (select k.id from corte k where k.diferencia < 0 order by k.id limit 1) as linea_id,
           greatest(-(select coalesce(sum(k.diferencia), 0) from corte k), 0)::int as faltan,
           -- Vendidas después de contar, sin las anuladas.
           (select coalesce(sum(-m.cantidad), 0) from mov m
             where m.motivo in ('venta', 'regalo') and m.estado <> 'anulada' and m.creado_en > m.fijada_en)::int as vendidas,
           (select coalesce(sum(m.cantidad), 0) from mov m where m.motivo = 'cubierta' and m.estado <> 'anulada')::int as cubiertas,
           -- Lo que devolvió una anulación hecha después de contar, de ventas de antes.
           (select coalesce(sum(-m.cantidad), 0) from mov m
             where m.motivo <> 'anulacion' and m.creado_en <= m.fijada_en
               and exists (select 1 from public.movimientos_stock_tienda a
                            where a.venta_id = m.venta_id and a.motivo = 'anulacion' and a.creado_en > m.fijada_en))::int as devueltas
      into c;
    if c.linea_id is null or c.contada_en is null or x.creado_en <= c.contada_en then
      continue;
    end if;
    v_cubre := least(x.cajas, least(c.faltan, greatest(c.vendidas - c.devueltas, 0)) - c.cubiertas);
    if v_cubre > 0 then
      insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                                   persona_tienda_id, nombre, creado_en, recuento_linea_id)
      values (v.centro_id, v.fecha, x.producto_id, x.formato_id, v_cubre, 'cubierta', v.id, v.persona_tienda_id, v.nombre,
              p_ahora, c.linea_id);
    end if;
  end loop;
end;
$$;
revoke all on function motor.cubrir_recuento(uuid, timestamptz) from public, anon, authenticated;

create or replace function motor.anular_venta_guardada(p_venta uuid, p_por text, p_motivo text, p_ahora timestamp with time zone, p_devolver_stock boolean, p_persona_tienda uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
begin
  update public.ventas set estado = 'anulada', anulada_en = p_ahora, anulada_por = p_por, motivo_anulacion = p_motivo
   where id = p_venta;
  update public.venta_lineas set entrega = 'anulada' where venta_id = p_venta and entrega = 'pendiente';
  -- T-0033: vuelve siempre todo lo que restó, también lo vendido antes del recuento de ese día.
  if p_devolver_stock then
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                                 venta_linea_id, persona_tienda_id, nombre, creado_en)
    select m.centro_id, motor.fecha_local(p_ahora), m.producto_id, m.formato_id, -m.cantidad, 'anulacion', m.venta_id,
           m.venta_linea_id, p_persona_tienda, p_por, p_ahora
      from public.movimientos_stock_tienda m
     where m.venta_id = p_venta and m.motivo <> 'anulacion'
     order by m.id;
  end if;
end;
$$;

create or replace function motor.guardar_venta(p_centro uuid, p_fecha date, p_vendida_en timestamp with time zone, p_jornada uuid, p_persona_tienda uuid, p_nombre text, p_calc jsonb, p_id_cliente uuid, p_corrige_a uuid, p_mover_stock boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  v_venta uuid;
  v_linea uuid;
  v_hija uuid;
  l jsonb;
  b jsonb;
  v_orden integer := 0;
  v_orden_hija integer;
begin
  insert into public.ventas (centro_id, fecha, vendida_en, jornada_id, persona_tienda_id, nombre, forma_pago, total, cliente,
                             id_cliente, corrige_a)
  values (p_centro, p_fecha, p_vendida_en, p_jornada, p_persona_tienda, p_nombre, p_calc ->> 'forma_pago',
          (p_calc ->> 'total')::numeric, p_calc ->> 'cliente', p_id_cliente, p_corrige_a)
  returning id into v_venta;
  for l in select value from jsonb_array_elements(p_calc -> 'lineas') loop
    v_orden := v_orden + 1;
    insert into public.venta_lineas (venta_id, orden, tipo, producto_id, formato_id, pack_id, cantidad, precio,
                                     precio_complemento, unidades_complemento, importe, texto, pendiente, entrega)
    values (v_venta, v_orden, l ->> 'tipo', (l ->> 'producto_id')::uuid, (l ->> 'formato_id')::uuid, (l ->> 'pack_id')::uuid,
            (l ->> 'cantidad')::int, (l ->> 'precio')::numeric, (l ->> 'precio_complemento')::numeric,
            (l ->> 'unidades_complemento')::int, (l ->> 'importe')::numeric, l ->> 'texto', (l ->> 'pendiente')::boolean,
            case when (l ->> 'pendiente')::boolean then 'pendiente' end)
    returning id into v_linea;
    if p_mover_stock and l ->> 'tipo' in ('caja', 'regalo') and not (l ->> 'pendiente')::boolean then
      insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                                   venta_linea_id, persona_tienda_id, nombre, creado_en)
      values (p_centro, p_fecha, (l ->> 'producto_id')::uuid, (l ->> 'formato_id')::uuid, -(l ->> 'cantidad')::int,
              case when l ->> 'tipo' = 'regalo' then 'regalo' else 'venta' end, v_venta, v_linea, p_persona_tienda, p_nombre,
              p_vendida_en);
    end if;
    v_orden_hija := 0;
    for b in select value from jsonb_array_elements(case when jsonb_typeof(l -> 'cajas') = 'array' then l -> 'cajas' else '[]'::jsonb end) loop
      v_orden_hija := v_orden_hija + 1;
      insert into public.venta_lineas (venta_id, padre_id, orden, tipo, producto_id, formato_id, cantidad, importe, texto,
                                       pendiente, entrega, producto_fijo)
      values (v_venta, v_linea, v_orden_hija, 'pack_caja', (b ->> 'producto_id')::uuid, (b ->> 'formato_id')::uuid, 1, 0,
              b ->> 'texto', (b ->> 'pendiente')::boolean, case when (b ->> 'pendiente')::boolean then 'pendiente' end,
              coalesce((b ->> 'fija')::boolean, false))  -- T-0022 · Tarea 51
      returning id into v_hija;
      if p_mover_stock and not (b ->> 'pendiente')::boolean then
        insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                                     venta_linea_id, persona_tienda_id, nombre, creado_en)
        values (p_centro, p_fecha, (b ->> 'producto_id')::uuid, (b ->> 'formato_id')::uuid, -1, 'venta', v_venta, v_hija,
                p_persona_tienda, p_nombre, p_vendida_en);
      end if;
    end loop;
  end loop;
  -- T-0033: lo que ese día faltó en el recuento lo cubre primero esta venta.
  if p_mover_stock then
    perform motor.cubrir_recuento(v_venta, p_vendida_en);
  end if;
  return v_venta;
end;
$$;

create or replace function motor.fijar_recuento_grupo(p_persona uuid, p_unidad uuid, p_fecha date, p_ahora timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
declare
  x record;
  v_lineas integer := 0;
  v_dif integer := 0;
begin
  perform pg_advisory_xact_lock(hashtextextended('recuento_grupo:' || p_unidad || ':' || p_fecha, 0));
  if exists (select 1 from motor.miembros_stock(p_unidad) m
              where motor.ventas_activas(m)
                and not exists (select 1 from public.recuentos_tienda k
                                 where k.centro_id = m and k.fecha = p_fecha and k.vuelta1_en is not null
                                   and k.estado <> 'recontar'))
     or exists (select 1 from public.recuentos_tienda k
                 where k.centro_id in (select motor.miembros_stock(p_unidad)) and k.fecha = p_fecha
                   and k.grupo_fijado_en is not null) then
    return;
  end if;
  for x in
    with r as (
      select k.id, k.centro_id, k.vuelta1_en, k.vuelta1_persona_tienda_id, k.vuelta1_nombre
        from public.recuentos_tienda k
       where k.centro_id in (select motor.miembros_stock(p_unidad)) and motor.ventas_activas(k.centro_id)
         and k.fecha = p_fecha and k.vuelta1_en is not null),
    pares as (select distinct l.producto_id, l.formato_id from public.recuento_tienda_lineas l join r on r.id = l.recuento_id),
    real as (
      select p.producto_id, p.formato_id,
             sum(coalesce((select l.contadas1 from public.recuento_tienda_lineas l
                            where l.recuento_id = r.id and l.producto_id = p.producto_id and l.formato_id = p.formato_id), 0)
                 + coalesce((select sum(m.cantidad) from public.movimientos_stock_tienda m
                              where m.centro_id = r.centro_id and m.producto_id = p.producto_id
                                and m.formato_id = p.formato_id and m.creado_en > r.vuelta1_en), 0))::int as cajas
        from pares p cross join r group by 1, 2),
    ultima as (
      select distinct on (l.producto_id, l.formato_id) l.id, l.producto_id, l.formato_id, r.centro_id,
             r.vuelta1_persona_tienda_id as persona_tienda_id, r.vuelta1_nombre as nombre
        from public.recuento_tienda_lineas l join r on r.id = l.recuento_id
       order by l.producto_id, l.formato_id, r.vuelta1_en desc, r.id)
    select u.*, re.cajas - motor.stock_tienda(u.centro_id, u.producto_id, u.formato_id) as diferencia
      from ultima u join real re on re.producto_id = u.producto_id and re.formato_id = u.formato_id
     order by u.producto_id, u.formato_id
  loop
    v_lineas := v_lineas + 1;
    update public.recuento_tienda_lineas set diferencia = x.diferencia where id = x.id;
    if x.diferencia <> 0 then
      v_dif := v_dif + 1;
      insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                                   persona_tienda_id, nombre, creado_en, recuento_linea_id)
      values (x.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, x.diferencia, 'recuento',
              x.persona_tienda_id, x.nombre, p_ahora, x.id);
    end if;
  end loop;
  update public.recuentos_tienda set grupo_fijado_en = p_ahora
   where centro_id in (select motor.miembros_stock(p_unidad)) and fecha = p_fecha and vuelta1_en is not null;
  -- T-0033: lo vendido en cada tienda después de contar y antes de fijar la suma cubre primero lo que falta.
  for x in
    select v.id from public.ventas v join public.recuentos_tienda k on k.centro_id = v.centro_id and k.fecha = v.fecha
     where v.centro_id in (select motor.miembros_stock(p_unidad)) and v.fecha = p_fecha and v.estado <> 'anulada'
       and k.vuelta1_en is not null and v.vendida_en > k.vuelta1_en
     order by v.vendida_en, v.id
  loop
    perform motor.cubrir_recuento(x.id, p_ahora);
  end loop;
  perform motor.registrar('recuento_grupo_fijado', p_persona, null, null,
    jsonb_build_object('grupo', p_unidad, 'fecha', p_fecha, 'lineas', v_lineas, 'con_diferencia', v_dif, 'a_las', p_ahora));
end;
$$;
