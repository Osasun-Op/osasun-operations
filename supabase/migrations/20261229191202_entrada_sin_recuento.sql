-- T-0032 — Una entrada cuenta en el stock al momento, también si el producto no se ha contado nunca (propietario, 29/12/2026).
--
-- El stock del almacén era «lo último contado + lo movido después»: un producto nuevo, sin recuento, salía vacío aunque
-- tuviera entradas. Ahora, sin recuento, la línea parte de 0 en su primera entrada (o producción) y suma lo que pasa
-- desde ahí. Sin recuento y sin entradas sigue vacía. El recuento la sigue pidiendo y, cuando se cuenta, manda lo contado.
--   · stock_almacen_esperado devuelve también «desde»: el recuento o, sin él, justo antes de la primera entrada.
--   · almacen_ahora_de y calcular_pedido usan «desde» donde miraban la hora del recuento.
-- Lo demás, igual que estaba.
--
-- Deshacer: borrar stock_almacen_esperado y volver a crear las tres funciones como en sus migraciones anteriores
-- (20261222100012 y 20261222200012).

drop function motor.stock_almacen_esperado(timestamptz);
CREATE FUNCTION motor.stock_almacen_esperado(p_ahora timestamp with time zone)
 RETURNS TABLE(tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, contado numeric, contado_en timestamp with time zone, movimientos numeric, esperado numeric, movida boolean, desde timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with l as (
    select 'cajas'::text as tipo, x.producto_id, x.formato_id, null::uuid as materia_prima_id from motor.lineas_almacen_cajas() x
    union all
    select x.tipo, x.producto_id, null::uuid, x.materia_prima_id from motor.lineas_almacen_gramos() x),
  c as (select * from motor.stock_almacen_contado()),
  m as (select * from motor.movimientos_stock_almacen((select coalesce(min(c.contado_en), 'infinity') from c)))
  select l.tipo, l.producto_id, l.formato_id, l.materia_prima_id, c.cantidad, c.contado_en,
         case when d.desde is not null then coalesce(s.suma, 0) end,
         case when d.desde is not null then coalesce(c.cantidad, 0) + coalesce(s.suma, 0) end,
         c.contado_en is null or s.movida, d.desde
    from l
    left join c on c.tipo = l.tipo and c.producto_id is not distinct from l.producto_id
               and c.formato_id is not distinct from l.formato_id and c.materia_prima_id is not distinct from l.materia_prima_id
    -- T-0032: desde el último recuento o, sin ninguno, desde su primera entrada (incluida), partiendo de 0.
    cross join lateral (
      select coalesce(c.contado_en, (
               select min(m.en) - interval '1 microsecond' from m
                where m.motivo in ('entrada', 'produccion', 'produccion_a_mano') and m.cantidad > 0 and m.en <= p_ahora
                  and m.tipo = l.tipo and m.producto_id is not distinct from l.producto_id
                  and m.formato_id is not distinct from l.formato_id
                  and m.materia_prima_id is not distinct from l.materia_prima_id)) as desde) d
    left join lateral (
      select sum(m.cantidad) filter (where m.en <= p_ahora) as suma, count(*) > 0 as movida
        from m
       where m.en > d.desde and m.tipo = l.tipo and m.producto_id is not distinct from l.producto_id
         and m.formato_id is not distinct from l.formato_id and m.materia_prima_id is not distinct from l.materia_prima_id) s
      on d.desde is not null
$function$
;
revoke execute on function motor.stock_almacen_esperado(timestamptz) from public;

CREATE OR REPLACE FUNCTION motor.almacen_ahora_de(p_operario uuid, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  l public.lecturas_sheets;
  v_desde timestamptz;
  v_en_camino jsonb;
begin
  v_en_camino := coalesce((
    select jsonb_agg(jsonb_build_object('destino_id', c.destino_id, 'destino', ct.nombre, 'producto', c.producto,
                                        'formato', c.formato, 'cantidad', c.cantidad)
                     order by ct.nombre, c.producto, c.formato)
      from motor.en_camino_en(p_operario, p_ahora) c join public.centros_trabajo ct on ct.id = c.destino_id),
    '[]'::jsonb);
  if motor.stock_almacen_activo() then
    return jsonb_build_object(
      'origen', 'app',
      'recuento_en', (select max(r.cajas_en) from public.recuentos_almacen r where r.cajas_en <= p_ahora),
      'datos_leidos_en', p_ahora,
      'referencias', coalesce((
        select jsonb_agg(jsonb_build_object('producto', m.producto, 'formato', m.formato, 'hoja', m.contado,
                                            'producido', m.producido, 'salido', m.salido, 'ahora', m.esperado)
                         order by m.producto, m.formato)
          from (select pr.nombre as producto, fo.nombre as formato, coalesce(s.contado, 0)::int as contado, s.esperado::int as esperado,
                       coalesce(sum(x.cantidad) filter (where x.cantidad > 0), 0)::int as producido,
                       coalesce(-sum(x.cantidad) filter (where x.cantidad < 0), 0)::int as salido
                  from motor.stock_almacen_esperado(p_ahora) s
                  join public.catalogo_productos pr on pr.id = s.producto_id
                  join public.catalogo_formatos fo on fo.id = s.formato_id
                  join motor.movimientos_stock_almacen(
                         (select coalesce(min(c.contado_en), 'infinity') from motor.stock_almacen_contado() c)) x
                    on x.tipo = 'cajas' and x.producto_id = s.producto_id and x.formato_id = s.formato_id
                   and x.en > s.desde and x.en <= p_ahora
                 where s.tipo = 'cajas' and s.desde is not null
                 group by 1, 2, 3, 4) m
         where m.producido <> 0 or m.salido <> 0), '[]'::jsonb),
      'en_camino', v_en_camino);
  end if;

  select * into l from public.lecturas_sheets where correcto and leido_en <= p_ahora order by leido_en desc limit 1;
  v_desde := coalesce(motor.ultimo_recuento(p_operario, coalesce(l.leido_en, p_ahora)), l.leido_en, p_ahora);
  return jsonb_build_object(
    'origen', 'hoja',
    'recuento_en', motor.ultimo_recuento(p_operario, coalesce(l.leido_en, p_ahora)),
    'datos_leidos_en', l.leido_en,
    'referencias', coalesce((
      select jsonb_agg(jsonb_build_object('producto', m.producto, 'formato', m.formato, 'hoja', m.hoja,
                                          'producido', m.producido, 'salido', m.salido,
                                          'ahora', m.hoja + m.producido - m.salido)
                       order by m.producto, m.formato)
        from (select x.producto, x.formato,
                     coalesce((select motor.cajas_hoja(f ->> 'almacen')
                                 from jsonb_array_elements(l.datos -> 'productos') pr, jsonb_array_elements(pr -> 'formatos') f
                                where motor.clave_ref(pr ->> 'nombre', f ->> 'formato') = motor.clave_ref(x.producto, x.formato)
                                limit 1),
                              (select motor.cajas_hoja(pr ->> 'granel')
                                 from jsonb_array_elements(l.datos -> 'productos') pr
                                where jsonb_array_length(pr -> 'formatos') = 0
                                  and motor.clave_ref(pr ->> 'nombre', '') = motor.clave_ref(x.producto, x.formato)
                                limit 1), 0) as hoja,
                     coalesce(sum(x.cantidad) filter (where x.movimiento = 'producido'), 0)::int as producido,
                     coalesce(sum(x.cantidad) filter (where x.movimiento = 'salido'), 0)::int as salido
                from motor.movimientos_almacen(p_operario, v_desde, p_ahora) x
               group by 1, 2) m
       where m.producido <> 0 or m.salido <> 0), '[]'::jsonb),
    'en_camino', v_en_camino);
end;
$function$
;

CREATE OR REPLACE FUNCTION motor.calcular_pedido(p_tarea uuid, p_ahora timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  p public.pedidos_cliente;
  t public.tareas;
  j public.jornadas;
  l public.lecturas_sheets;
  v_app boolean := motor.stock_almacen_activo();
  v_desde timestamptz;
  m record;
  e public.tarea_elementos;
  v_alm jsonb := '{}';
  v_usado jsonb := '{}';
  v_k text;
  v_queda integer;
  v_coge integer;
begin
  select * into p from public.pedidos_cliente where tarea_id = p_tarea;
  select * into t from public.tareas where id = p_tarea;
  if p.id is null or t.id is null then
    return;
  end if;
  select * into j from public.jornadas where id = t.jornada_id;

  if v_app then
    with propio as (
      select x.producto_id, x.formato_id, x.en, x.cantidad
        from motor.movimientos_stock_almacen(
               (select coalesce(min(c.contado_en), 'infinity') from motor.stock_almacen_contado() c)) x
       where x.tipo = 'cajas' and x.en <= p_ahora
         and x.origen_id in (select te.id from public.tarea_elementos te where te.tarea_id = p_tarea))
    select coalesce(jsonb_object_agg(a.k, a.c), '{}') into v_alm from (
      select s.producto_id::text || '|' || s.formato_id::text as k,
             greatest(coalesce(s.esperado, 0)
                      - coalesce((select sum(x.cantidad) from propio x
                                   where x.producto_id = s.producto_id and x.formato_id = s.formato_id
                                     and x.en > s.desde), 0), 0)::int as c
        from motor.stock_almacen_esperado(p_ahora) s where s.tipo = 'cajas') a;
    v_desde := (select max(r.cajas_en) from public.recuentos_almacen r where r.cajas_en <= p_ahora);
  else
    select * into l from public.lecturas_sheets where correcto and leido_en <= p_ahora order by leido_en desc limit 1;
    if l.id is not null then
      select coalesce(jsonb_object_agg(k, c), '{}') into v_alm from (
        select motor.clave_ref(pr ->> 'nombre', f ->> 'formato') as k, motor.cajas_hoja(f ->> 'almacen') as c
          from jsonb_array_elements(l.datos -> 'productos') pr, jsonb_array_elements(pr -> 'formatos') f
        union all
        select motor.clave_ref(pr ->> 'nombre', ''), motor.cajas_hoja(pr ->> 'granel')
          from jsonb_array_elements(l.datos -> 'productos') pr
         where jsonb_array_length(pr -> 'formatos') = 0 and (pr ->> 'conTiendas')::boolean) a;
    end if;

    -- La hoja recoge el último recuento anterior a la lectura; desde ahí, lo producido y lo salido.
    v_desde := coalesce(motor.ultimo_recuento(j.persona_id, coalesce(l.leido_en, p_ahora)), l.leido_en, p_ahora);
    for m in select * from motor.movimientos_almacen(j.persona_id, v_desde, p_ahora) x where x.tarea_id <> p_tarea loop
      v_k := motor.clave_ref(m.producto, m.formato);
      v_alm := jsonb_set(v_alm, array[v_k], to_jsonb(coalesce((v_alm ->> v_k)::int, 0)
                                                     + case m.movimiento when 'producido' then m.cantidad else -m.cantidad end));
    end loop;
  end if;

  select coalesce(jsonb_object_agg(k, c), '{}') into v_usado from (
    select case when v_app then motor.clave_stock(x.producto, x.formato) else motor.clave_ref(x.producto, x.formato) end as k,
           sum(x.cantidad) as c
      from motor.pendiente_salir(j.id, p_ahora) x
     where x.pedido_id is null or (x.pedido_id <> p.id and x.registrado_en < p.registrado_en)
     group by 1) u;

  for e in select * from public.tarea_elementos
            where tarea_id = p_tarea and tipo = 'referencia_produccion'
            order by orden_sugerido, producto, formato loop
    v_k := case when v_app then motor.clave_stock(e.producto, e.formato) else motor.clave_ref(e.producto, e.formato) end;
    v_queda := greatest(coalesce((v_alm ->> v_k)::int, 0) - coalesce((v_usado ->> v_k)::int, 0), 0);
    v_coge := least(e.cantidad, v_queda);
    update public.tarea_elementos
       set motivo = motor.texto_coge_haz(v_coge, e.cantidad - v_coge),
           calculo = jsonb_build_object('coge', v_coge, 'haz', e.cantidad - v_coge, 'en_almacen', v_queda,
                                        'lectura_id', l.id, 'datos_leidos_en', case when v_app then p_ahora else l.leido_en end,
                                        'recuento_en', v_desde, 'calculado_en', p_ahora,
                                        'origen', case when v_app then 'app' else 'hoja' end)
     where id = e.id;
    v_usado := jsonb_set(v_usado, array[v_k], to_jsonb(coalesce((v_usado ->> v_k)::int, 0) + e.cantidad));
  end loop;
  perform motor.registrar('pedido_cliente_calculado', null, j.id, p_tarea,
                          jsonb_build_object('pedido', p.id, 'lectura', l.id, 'a_las', p_ahora,
                                             'origen', case when v_app then 'app' else 'hoja' end));
end;
$function$
;
