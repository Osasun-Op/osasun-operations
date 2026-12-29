-- T-0031 — Producción para el stock: solo las cajas que salen con el granel que hay (propietario, 29/12/2026; P-R3a).
--
-- El recorte se calcula en el servidor (lista_stock, _compartido/r3.ts). Aquí, lo que necesita de la base de datos:
--   1. motor.granel_reparto_pendiente: los gramos que necesitan las cajas de la producción del reparto de hoy que aún no
--      están hechas. servidor_stock_app los da en «granel_reparto»: el +35 % no cuenta con ellos.
--   2. servidor_guardar_stock: en p_faltas, además de «X» (0 de granel, como siempre), acepta
--      {"producto": "BZ1", "texto": "granel de BZ1 (unos 75 g)"}: el mismo aviso, con lo que falta. Sigue siendo un aviso
--      por producto y día; si aún no se ha empezado, se queda con lo último que falta.
-- Con stock_almacen_activo en false no cambia nada. Sin tablas ni datos nuevos.
--
-- Deshacer: volver a desplegar la lista_stock anterior; servidor_stock_app, de 20261222200012; servidor_guardar_stock, de
-- 20261026190300; y drop function motor.granel_reparto_pendiente(timestamptz).

create or replace function motor.granel_reparto_pendiente(p_ahora timestamptz)
returns table (producto text, gramos numeric)
language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
begin
  return query
  -- Una referencia resta su granel entera al terminarla (motor.movimientos_stock_almacen): hasta entonces, se aparta
  -- entera. Las que se han resuelto sin hacerlas (sin granel, R1e) están hechas y no apartan nada.
  select coalesce(pr.nombre, c.nombre), sum(e.cantidad * motor.gramos_texto(e.formato))
    from public.tareas t
    join public.jornadas j on j.id = t.jornada_id
    join public.tarea_elementos e on e.tarea_id = t.id
    cross join lateral motor.producto_hoja(e.producto, e.formato) x
    left join public.catalogo_productos pr on pr.id = x.producto_id
    left join public.catalogo_categorias c on c.id = x.categoria_id
   where j.fecha = motor.fecha_local(p_ahora) and t.clave = 'produccion_reparto' and t.estado not in ('hecha', 'cancelada')
     and e.tipo = 'referencia_produccion' and e.estado <> 'hecho' and e.cantidad > 0
     and motor.gramos_texto(e.formato) is not null and coalesce(pr.nombre, c.nombre) is not null
   group by 1;
end;
$$;
comment on function motor.granel_reparto_pendiente(timestamptz) is
  'T-0031: gramos de granel, por producto del catálogo, que necesita la producción del reparto de hoy aún sin hacer.';
revoke all on function motor.granel_reparto_pendiente(timestamptz) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.servidor_stock_app(p_ahora timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when motor.stock_almacen_activo()
              then jsonb_build_object('activo', true) || motor.datos_hoja_app(p_ahora)
                   || jsonb_build_object('granel_reparto', coalesce((
                        select jsonb_agg(jsonb_build_object('producto', g.producto, 'gramos', g.gramos) order by g.producto)
                          from motor.granel_reparto_pendiente(p_ahora) g), '[]'::jsonb))
              else jsonb_build_object('activo', false) end
$function$
;

CREATE OR REPLACE FUNCTION public.servidor_guardar_stock(p_persona uuid, p_jornada uuid, p_lote text, p_lectura uuid, p_lista jsonb, p_faltas jsonb, p_ahora timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tarea uuid;
  v_falta text;
  v_producto text;
  v_id uuid;
  v_min_caja integer := coalesce((select (valor #>> '{}')::int from public.configuracion
                                  where clave = 'duracion_min_por_caja' and centro_id is null), 1);
begin
  perform pg_advisory_xact_lock(hashtextextended('stock:' || p_jornada, 0));
  select id into v_tarea from public.tareas where jornada_id = p_jornada and clave = 'cola_stock';
  if v_tarea is null then
    return motor.error('SIN_TAREA', 'Hoy no hay tarea de stock.');
  end if;
  if exists (select 1 from public.tarea_elementos where tarea_id = v_tarea and lote = p_lote) then
    return jsonb_build_object('tarea', motor.tarea_json(v_tarea), 'ya_calculado', true);
  end if;

  -- Lo no hecho del turno anterior no se arrastra: se recalcula (§6.5).
  delete from public.tarea_elementos where tarea_id = v_tarea and lote <> p_lote and estado <> 'hecho';
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, categoria, cantidad, motivo,
                                      orden_sugerido, calculo)
  select v_tarea, 'referencia_produccion', p_lote, x ->> 'producto', coalesce(x ->> 'formato', ''), x ->> 'categoria',
         (x ->> 'cajas')::int, x ->> 'motivo', n::int, x || jsonb_build_object('lectura_id', p_lectura)
  from jsonb_array_elements(coalesce(p_lista, '[]')) with ordinality as l(x, n);

  -- «Sin granel no se produce»: la tarea «Avisa a Administración: falta X».
  -- T-0031: o «falta granel de X (unos N g)», si hay pero no llega: {producto, texto}. Un aviso por producto y día.
  for v_producto, v_falta in
    select case when jsonb_typeof(f) = 'object' then f ->> 'producto' else f #>> '{}' end,
           case when jsonb_typeof(f) = 'object' then f ->> 'texto' else f #>> '{}' end
      from jsonb_array_elements(coalesce(p_faltas, '[]')) f
  loop
    v_id := null;
    insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, disponible_desde, duracion_min, no_terminada, orden)
    values (p_jornada, 'avisa_falta:' || upper(regexp_replace(v_producto, '\s', '', 'g')), 'evento',
            'Avisa a Administración: falta ' || v_falta, true, p_ahora, 2, 'nada', 60)
    on conflict (jornada_id, clave) do nothing
    returning id into v_id;
    if v_id is not null then
      perform motor.registrar('tarea_creada', null, p_jornada, v_id, jsonb_build_object('por', 'sin granel', 'falta', v_falta));
    else
      update public.tareas set titulo = 'Avisa a Administración: falta ' || v_falta
       where jornada_id = p_jornada and clave = 'avisa_falta:' || upper(regexp_replace(v_producto, '\s', '', 'g'))
         and estado = 'pendiente' and titulo <> 'Avisa a Administración: falta ' || v_falta;
    end if;
  end loop;

  update public.tareas
     set duracion_min = nullif((select coalesce(sum((x ->> 'cajas')::int), 0) * v_min_caja
                                from jsonb_array_elements(coalesce(p_lista, '[]')) x), 0)
   where id = v_tarea;
  perform motor.ajustar_estado_lista(p_persona, v_tarea, 'Stock al día: no hace falta producir', p_ahora);
  perform motor.registrar('stock_calculado', p_persona, p_jornada, v_tarea,
                          jsonb_build_object('lote', p_lote, 'lectura', p_lectura, 'referencias', jsonb_array_length(coalesce(p_lista, '[]'))));
  return jsonb_build_object('tarea', motor.tarea_json(v_tarea), 'ya_calculado', false);
end;
$function$
;
