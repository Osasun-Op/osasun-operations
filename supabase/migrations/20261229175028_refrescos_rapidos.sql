-- T-0029 — Los refrescos de las pantallas, rápidos (29/12/2026).
--
-- Entre las 11:35 y las 11:51 se cortaron por el límite de 8 s («canceling statement due to statement timeout») 3
-- marcar_cajas, 2 tienda_hoy y 1 tarea_activa, sin ráfaga de llamadas. Dos motivos:
--   1. Para saber por qué tiendas pasa el reparto, motor.paradas_bolsas montaba el reparto entero (el texto del WhatsApp,
--      los nombres y las decisiones de cada línea). tienda_hoy lo hacía hasta 4 veces y la pantalla del operario, otra en
--      cada marca. Ahora sale directo de las líneas, y las paradas se leen una vez.
--   2. Las funciones en lenguaje «sql» se vuelven a analizar y planificar en cada llamada, y cada refresco usa decenas.
--      Las del refresco pasan a «plpgsql», que guarda la consulta preparada en la conexión: el mismo texto dentro de
--      «return (…)» o «return query …».
--
-- Mismas reglas y mismas respuestas; los permisos no cambian (create or replace). La prueba 63 compara las paradas y el
-- seguimiento con los de antes. No hay tablas, índices ni datos nuevos.
--
-- Deshacer: volver a crear estas funciones como estaban (en cada una, la última migración que la define).


-- 1. Por qué tiendas pasa el reparto, sin montar el reparto entero ------------------------------------

create or replace function motor.paradas_bolsas(p_reparto uuid)
returns table (centro_id uuid, codigo text, nombre text, orden integer)
language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
begin
  return query
  -- T-0029: las tiendas con alguna caja que llevar, directamente de las líneas del reparto (antes salían de
  -- motor.reparto_detalle_json, que monta también el texto del WhatsApp). La misma regla: lo quitado (R1e) no cuenta.
  with quitado as materialized (
    select q.destino_id, q.producto, q.formato, sum(q.cantidad) as cajas
      from public.repartos r
      cross join lateral motor.decisiones_sin_granel(r.jornada_id) q
     where r.id = p_reparto and r.tipo = 'reparto' and r.estado = 'aceptado' and q.accion = 'quitar'
     group by 1, 2, 3),
  lineas as (
    select l.destino_id, l.producto, coalesce(l.formato, '') as formato, sum(l.cantidad)::int as cajas
      from public.reparto_lineas l
     where l.reparto_id = p_reparto and l.clase = 'producto' and l.error is null
     group by 1, 2, 3),
  d as (
    select x.destino_id as id
      from lineas x
      left join quitado q on q.destino_id = x.destino_id and q.producto = x.producto and q.formato = x.formato
     where x.cajas - coalesce(q.cajas, 0) > 0
    union
    select (x ->> 'destino_id')::uuid from public.repartos r, jsonb_array_elements(r.peticiones) x where r.id = p_reparto
    union
    select p.destino_id from public.pedidos_cliente p where p.reparto_id = p_reparto and p.entrega = 'tienda'),
  o as (
    select a.codigo, a.n from public.configuracion k,
           jsonb_array_elements_text(k.valor -> 'reparto') with ordinality a(codigo, n)
     where k.clave = 'destinos_reparto' and k.centro_id is null)
  select c.id, c.codigo, c.nombre, (row_number() over (order by coalesce(o.n, 99), c.nombre))::int
    from d join public.centros_trabajo c on c.id = d.id left join o on o.codigo = c.codigo;
end;
$$;

create or replace function motor.seguimiento_reparto_json(p_centro uuid, p_fecha date, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  v_alm uuid := motor.jornada_almacen(p_fecha);
  v_rep uuid;
  v_salida timestamptz;
  v_paradas jsonb;
  v_ultima jsonb;
  v_total integer;
  v_tuya integer;
begin
  select id into v_rep from public.repartos where jornada_id = v_alm and tipo = 'reparto' and estado = 'aceptado';
  if v_rep is null then
    return null;
  end if;
  -- T-0029: las paradas se leen una sola vez (antes, cuatro).
  select jsonb_agg(jsonb_build_object('tienda_id', x.centro_id, 'tienda', x.nombre, 'parada', x.orden,
                                      'pasado_a_las', motor.hora_texto(b.recibida_en)) order by x.orden),
         count(*),
         min(x.orden) filter (where x.centro_id = p_centro),
         (array_agg(jsonb_build_object('tienda', x.nombre, 'a_las', motor.hora_texto(b.recibida_en), 'parada', x.orden)
                    order by b.recibida_en desc) filter (where b.centro_id is not null))[1]
    into v_paradas, v_total, v_tuya, v_ultima
    from motor.paradas_bolsas(v_rep) x
    left join public.bolsas_tienda b on b.centro_id = x.centro_id and b.fecha = p_fecha and b.recibida_en <= p_ahora;
  if v_tuya is null then
    return null;
  end if;
  v_salida := motor.salida_reparto_en(v_alm, p_ahora);
  return jsonb_build_object(
    'salido', v_salida is not null, 'salida', motor.hora_texto(v_salida),
    'paradas', v_paradas, 'total', v_total,
    'tu_parada', v_tuya,
    'ultima', v_ultima,
    'texto', case when v_salida is null then null
                  when v_ultima is null then 'Ha salido a las ' || motor.hora_texto(v_salida)
                  else 'Ha pasado por ' || (v_ultima ->> 'tienda') || ' a las ' || (v_ultima ->> 'a_las')
                       || ' (parada ' || (v_ultima ->> 'parada') || ' de ' || v_total || ')' end);
end;
$$;

create or replace function motor.tiendas_con_bolsa(p_jornada uuid)
returns table (centro_id uuid)
language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
begin
  return query
  with r as (select id from public.repartos where jornada_id = p_jornada and tipo = 'reparto' and estado = 'aceptado')
  select p.centro_id from r cross join lateral motor.paradas_bolsas(r.id) p
  union
  select l.destino_id from r join public.reparto_lineas l on l.reparto_id = r.id
   where l.clase = 'peticion' and l.destino_id is not null
  union
  select c.destino_id from public.pedidos_cliente c join public.repartos k on k.id = c.reparto_id
   where k.jornada_id = p_jornada and k.tipo = 'reparto' and c.entrega = 'tienda';
end;
$$;

create or replace function motor.paradas_reparto(p_jornada uuid)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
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
    from todas);
end;
$$;

create or replace function motor.decisiones_sin_granel(p_jornada uuid)
returns table (elemento_id uuid, destino_id uuid, accion text, origen_id uuid, producto text, formato text, cantidad integer, resuelto_en timestamptz)
language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
begin
  return query
  select e.id, (d ->> 'destino_id')::uuid, d ->> 'accion', (d ->> 'origen_id')::uuid, e.producto, e.formato,
         (d ->> 'cantidad')::int, (e.calculo ->> 'resuelto_en')::timestamptz
    from public.tareas t
    join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'referencia_produccion' and e.lote = 'reparto'
    cross join lateral jsonb_array_elements(e.calculo -> 'decisiones') d
   where t.jornada_id = p_jornada and t.clave = 'produccion_reparto'
     and coalesce((e.calculo ->> 'resuelto')::boolean, false);
end;
$$;

-- 2. Las tareas de la tienda: cada cosa se mira una vez -----------------------------------------------

create or replace function motor.tarea_tienda_json(p_tarea uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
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
    'bolsa', case when t.clave in ('recibe_bolsa', 'reposicion') then motor.bolsa_tienda_json(j.centro_id, j.fecha) end,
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

-- 3. Lo demás que se llama en cada refresco: el mismo texto, con la consulta ya preparada -------------

create or replace function motor.tarea_json(p_tarea uuid)
returns jsonb
language plpgsql stable set search_path = '' as $$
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

create or replace function motor.seguimiento_de(p_persona uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select jsonb_build_object(
    'incidencias_abiertas', (select count(*) from public.incidencias i
                              where i.persona_id = p_persona and i.estado <> 'cerrada' and i.iniciada_en <= p_ahora)::int,
    -- Avisos de Administración de hoy (o de días pasados sin cerrar), arriba de la pantalla.
    'avisos', coalesce((
      select jsonb_agg(jsonb_build_object('id', i.id, 'texto', i.descripcion, 'contacto', i.contacto,
                                          'fecha', motor.fecha_local(i.iniciada_en)) order by i.iniciada_en)
        from public.incidencias i
       where i.persona_id = p_persona and i.opcion = 'aviso' and i.estado <> 'cerrada' and i.iniciada_en <= p_ahora), '[]'::jsonb),
    'incidencia_en_curso', (
      select motor.incidencia_json(i.id, p_ahora)
        from public.incidencias i left join public.tareas t on t.id = i.tarea_resolucion_id
       where i.persona_id = p_persona and i.estado = 'abierta' and (t.estado = 'en_curso' or i.opcion is null)
       order by i.iniciada_en desc limit 1),
    'problemas_abiertos', coalesce((
      select jsonb_agg(motor.problema_json(p.id) || jsonb_build_object('tarea', t.titulo) order by p.abierto_en)
        from public.problemas p join public.tareas t on t.id = p.tarea_id
       where p.persona_id = p_persona and p.estado <> 'resuelto'), '[]'::jsonb)));
end;
$$;

create or replace function motor.requisitos_hechos(p_jornada uuid, p_requiere text)
returns boolean
language plpgsql stable set search_path = '' as $$
begin
  return (
  select p_requiere is null
      or not exists (select 1 from public.tareas r
                      where r.jornada_id = p_jornada
                        and split_part(r.clave, ':', 1) = any (string_to_array(p_requiere, '+'))
                        and r.estado in ('pendiente', 'en_curso', 'bloqueada')));
end;
$$;

create or replace function motor.turno_abierto(p_jornada uuid)
returns public.turnos_tienda
language plpgsql stable set search_path = '' as $$
declare
  o public.turnos_tienda;
begin
  select * into o from public.turnos_tienda
   where jornada_id = p_jornada and persona_tienda_id is null and terminado_en is null
   order by empezado_en desc, id desc limit 1;
  return o;
end;
$$;

create or replace function motor.en_turno(p_jornada uuid, p_ahora timestamptz)
returns boolean
language plpgsql stable set search_path = '' as $$
begin
  return (
  select exists (select 1 from public.turnos_tienda o
                  where o.jornada_id = p_jornada and o.persona_tienda_id is null and o.terminado_en is null
                    and o.empezado_en <= p_ahora));
end;
$$;

create or replace function motor.pasada_la_hora(p_jornada uuid, p_ahora timestamptz)
returns boolean
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce((select p_ahora >= motor.hora_fin_turno(p_jornada, o.turno) from motor.turno_abierto(p_jornada) o
                    where o.id is not null), false));
end;
$$;

create or replace function motor.hora_fin_turno(p_jornada uuid, p_turno text)
returns timestamptz
language plpgsql stable set search_path = '' as $$
begin
  return (
  select motor.en_local(j.fecha, h.hora_fin) from public.jornadas j
    join public.horarios h on h.persona_id = j.persona_id and h.dia_semana = extract(isodow from j.fecha)
   where j.id = p_jornada and h.turno = p_turno);
end;
$$;

create or replace function motor.ultimo_turno(p_jornada uuid)
returns text
language plpgsql stable set search_path = '' as $$
begin
  return (
  select h.turno from public.jornadas j
    join public.horarios h on h.persona_id = j.persona_id and h.dia_semana = extract(isodow from j.fecha)
   where j.id = p_jornada order by h.hora_inicio desc limit 1);
end;
$$;

create or replace function motor.inicio_turno(p_persona uuid, p_fecha date, p_turno text)
returns timestamptz
language plpgsql stable set search_path = '' as $$
begin
  return (
  select motor.en_local(p_fecha, h.hora_inicio)
  from public.horarios h
  where h.persona_id = p_persona
    and h.dia_semana = extract(isodow from p_fecha)
    and (p_turno is null or h.turno = p_turno)
  order by h.hora_inicio
  limit 1);
end;
$$;

create or replace function motor.turno_a_empezar(p_jornada uuid, p_ahora timestamptz)
returns text
language plpgsql stable set search_path = '' as $$
begin
  return (
  select h.turno from public.jornadas j
    join public.horarios h on h.persona_id = j.persona_id and h.dia_semana = extract(isodow from j.fecha)
   where j.id = p_jornada
     and not exists (select 1 from public.cierres c where c.jornada_id = j.id and c.turno = h.turno)
   order by motor.en_local(j.fecha, h.hora_fin) <= p_ahora,
            case when motor.en_local(j.fecha, h.hora_fin) > p_ahora then h.hora_inicio end,
            h.hora_inicio desc
   limit 1);
end;
$$;

create or replace function motor.lo_primero_pendiente(p_jornada uuid, p_ahora timestamptz)
returns boolean
language plpgsql stable set search_path = '' as $$
begin
  return (
  select not motor.requisitos_hechos(p_jornada, 'revision_inicial+pegar_reparto+produccion_reparto+bolsas+preparar_envio_viernes')
     and p_ahora < coalesce((select motor.inicio_turno(j.persona_id, j.fecha, 'tarde') from public.jornadas j where j.id = p_jornada),
                            'infinity'));
end;
$$;

create or replace function motor.salida_reparto_en(p_jornada uuid, p_ahora timestamptz)
returns timestamptz
language plpgsql stable set search_path = '' as $$
begin
  return (
  select case
           when s.id is not null and s.estado in ('en_curso', 'hecha')
                and coalesce(s.iniciada_en, s.terminada_en) <= p_ahora
             then coalesce(s.iniciada_en, s.terminada_en)
           when j.sale = 'administracion' and b.estado = 'hecha'
                and greatest(b.terminada_en, coalesce(b.hora_limite, b.terminada_en)) <= p_ahora
             then greatest(b.terminada_en, coalesce(b.hora_limite, b.terminada_en))
         end
    from public.jornadas j
    left join lateral (select * from public.tareas t where t.jornada_id = j.id and t.clave = 'salida_reparto'
                          and not t.retirada_por_condicion limit 1) s on true
    left join lateral (select * from public.tareas t where t.jornada_id = j.id and t.clave = 'bolsas' limit 1) b on true
   where j.id = p_jornada);
end;
$$;

create or replace function motor.destino_peticion(p_centro uuid)
returns table (tipo text, destino_id uuid, prefijo text)
language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
begin
  return query
  with c as (select * from public.centros_trabajo where id = p_centro),
  dr as (select coalesce((select valor from public.configuracion where clave = 'destinos_reparto' and centro_id is null), '{}') as v),
  pe as (select coalesce((select valor from public.configuracion where clave = 'peticiones_por_envio' and centro_id is null), '{}') as v)
  select case when dr.v -> 'reparto' ? c.codigo then 'reparto'
              when dr.v -> 'envio' ? c.codigo or pe.v ? c.codigo then 'envio' end,
         case when dr.v -> 'reparto' ? c.codigo or dr.v -> 'envio' ? c.codigo then c.id
              else (select x.id from public.centros_trabajo x where x.codigo = pe.v ->> c.codigo) end,
         case when dr.v -> 'reparto' ? c.codigo or dr.v -> 'envio' ? c.codigo then '' else c.nombre || ' · ' end
    from c, dr, pe;
end;
$$;

create or replace function motor.atascados_tienda_json(p_centro uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select jsonb_build_object(
    'atascados', coalesce((
      select jsonb_agg(motor.atascado_json(a.id, 'tiene', p_ahora) order by a.creada_en desc, a.producto)
        from public.atascados a
       where a.centro_id = p_centro
         and (a.estado in ('ofrecido', 'administracion', 'promocion', 'por_recoger')
              or coalesce(a.terminado_en, a.decidido_en, a.creada_en) >= motor.en_local(motor.fecha_local(p_ahora) - 7, '00:00'))),
      '[]'::jsonb),
    'ofertas_atascados', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'tienda_id', a.centro_id, 'tienda', c.nombre,
               'producto', a.producto, 'formato', a.formato, 'cantidad', a.cantidad, 'nota', a.nota,
               'texto', c.nombre || ' tiene ' || motor.cajas_texto(a.cantidad, a.producto, a.formato)
                        || case when a.cantidad = 1 then ' que no se mueve: ¿la quieres?'
                                else ' que no se mueven: ¿las quieres?' end)
               order by a.creada_en, a.producto)
        from public.atascados a join public.centros_trabajo c on c.id = a.centro_id
       where a.estado = 'ofrecido' and a.fecha = motor.fecha_local(p_ahora) and a.centro_id <> p_centro
         and motor.atascados_va_a(a.centro_id) = 'ofrecer'), '[]'::jsonb),
    'atascados_pedidos', coalesce((
      select jsonb_agg(motor.atascado_json(a.id, 'pide', p_ahora) order by a.pedido_en desc)
        from public.atascados a
       where a.pedido_por = p_centro
         and (a.estado = 'por_recoger' or a.pedido_en >= motor.en_local(motor.fecha_local(p_ahora) - 7, '00:00'))),
      '[]'::jsonb),
    'promociones', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'producto', a.producto, 'formato', a.formato, 'cantidad', a.cantidad,
                                          'texto', motor.cajas_texto(a.cantidad, a.producto, a.formato),
                                          'promocion', a.decision_texto, 'desde', motor.fecha_local(a.decidido_en))
                       order by a.decidido_en)
        from public.atascados a where a.centro_id = p_centro and a.estado = 'promocion'), '[]'::jsonb)));
end;
$$;

create or replace function motor.atascado_json(p_id uuid, p_vista text, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select jsonb_build_object(
    'id', a.id, 'tienda_id', a.centro_id, 'tienda', c.nombre, 'fecha', a.fecha,
    'producto', a.producto, 'formato', a.formato, 'cantidad', a.cantidad,
    'texto', motor.cajas_texto(a.cantidad, a.producto, a.formato), 'nota', a.nota, 'por', a.nombre,
    'estado', x.estado,
    'estado_texto', case p_vista
      when 'pide' then case x.estado
        when 'por_recoger' then 'Lo has pedido: el almacén lo recoge en ' || c.nombre
                                || case when dp.tipo = 'envio' then ' y va en tu siguiente envío' else ' y te lo trae' end
        when 'entregado' then case when pt.id is not null then motor.peticion_tienda_json(pt, p_ahora) ->> 'estado_texto'
                                   else 'Entregado el ' || to_char(motor.fecha_local(a.terminado_en), 'DD/MM') end
        else 'Lo has pedido' end
      else case x.estado
        when 'ofrecido' then 'Ofrecido a las demás tiendas hasta el cierre del ' || to_char(a.fecha, 'DD/MM')
        when 'administracion' then case when motor.atascados_va_a(a.centro_id) = 'ofrecer'
                                        then 'Nadie lo ha pedido: decide Administración' else 'Decide Administración' end
        when 'promocion' then 'En promoción: ' || a.decision_texto
        when 'por_recoger' then case when a.pedido_por is not null then 'Lo quiere ' || pc.nombre || ': prepáralo para recogida'
                                     else 'Al almacén: prepáralo para recogida' end
        when 'entregado' then 'Recogido el ' || to_char(motor.fecha_local(a.terminado_en), 'DD/MM')
                              || ' a las ' || motor.hora_texto(a.terminado_en)
        when 'terminado' then 'Promoción terminada: ya no queda'
        else case when a.decision = 'recogida' then 'Recogida: la organiza Administración' || coalesce(' (' || a.decision_texto || ')', '')
                  -- T-0014: se queda en la tienda.
                  when a.decision = 'mantener' then 'Se queda en la tienda' || coalesce(': ' || a.decision_texto, '')
                  else 'Cerrado por Administración' || coalesce(': ' || i.nota_cierre, '') end end end,
    'pedido_por', pc.nombre, 'pedido_por_nombre', a.pedido_por_nombre,
    'promocion', case when a.decision = 'promocion' then a.decision_texto end,
    'decision', a.decision,
    -- Lo que Administración puede decidir mientras está con ella (T-0014: también «mantener», en todas).
    'decisiones', case when x.estado = 'administracion'
                       then case when motor.atascados_va_a(a.centro_id) = 'ofrecer' then '["promocion", "almacen", "mantener"]'::jsonb
                                 else '["promocion", "recogida", "mantener"]'::jsonb end
                       else '[]'::jsonb end)
  from public.atascados a
  join public.centros_trabajo c on c.id = a.centro_id
  left join public.centros_trabajo pc on pc.id = a.pedido_por
  left join public.incidencias i on i.id = a.incidencia_id
  left join public.peticiones_tienda pt on pt.id = a.peticion_id
  left join lateral motor.destino_peticion(a.pedido_por) dp on a.pedido_por is not null
  -- Si Administración la cierra sin decidir (cerrar_incidencia_tienda), queda cerrado.
  cross join lateral (select case when a.estado = 'administracion' and i.estado = 'cerrada' then 'cerrado'
                                  else a.estado end as estado) x
  where a.id = p_id);
end;
$$;

create or replace function motor.operario_por_defecto()
returns uuid
language plpgsql stable set search_path = '' as $$
begin
  return (
  select p.id from public.personas p join public.centros_trabajo c on c.id = p.centro_id
   where p.activo and p.rol = 'operario' and c.tipo = 'almacen'
   order by p.id::text = (select valor #>> '{}' from public.configuracion
                           where clave = 'operario_por_defecto' and centro_id is null) desc nulls last,
            p.nombre, p.id
   limit 1);
end;
$$;

create or replace function motor.jornada_almacen(p_fecha date)
returns uuid
language plpgsql stable set search_path = '' as $$
begin
  return (
  select j.id from public.jornadas j where j.persona_id = motor.operario_por_defecto() and j.fecha = p_fecha);
end;
$$;

create or replace function motor.cierre_tienda_en(p_persona uuid, p_fecha date)
returns timestamptz
language plpgsql stable set search_path = '' as $$
begin
  return (
  select max(motor.en_local(p_fecha, h.hora_fin)) from public.horarios h
   where h.persona_id = p_persona and h.dia_semana = extract(isodow from p_fecha));
end;
$$;

create or replace function motor.limite_tienda_en(p_persona uuid, p_fecha date)
returns timestamptz
language plpgsql stable set search_path = '' as $$
begin
  return (
  select motor.cierre_tienda_en(p_persona, p_fecha)
         + make_interval(mins => coalesce((select (k.valor #>> '{}')::int from public.configuracion k
                                            where k.clave = 'margen_cierre_tienda' and k.centro_id is null), 0)));
end;
$$;

create or replace function motor.ventas_activas(p_centro uuid)
returns boolean
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce((select (k.valor #>> '{}')::boolean from public.configuracion k
                    where k.clave = 'ventas_tienda_activa' and k.centro_id = p_centro), false));
end;
$$;

create or replace function motor.tareas_tienda_json(p_jornada uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce(jsonb_agg(motor.tarea_tienda_json(t.id, p_ahora) order by t.disponible_desde, t.orden, t.creada_en),
                  '[]'::jsonb)
    from public.tareas t where t.jornada_id = p_jornada and not t.retirada_por_condicion);
end;
$$;

create or replace function motor.opciones_incidencia_json(p_centro uuid)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  with k as (select valor from public.configuracion where clave = 'incidencias_tienda' and centro_id = p_centro),
  o (opcion, texto, pide, llama, orden) as (values
    ('material', 'Material de tienda', 'texto', 'pedir_material', 1),
    ('sin_producto', 'Me quedo sin producto', 'producto', 'crear_incidencia_tienda', 2),
    ('descuadre', 'Descuadre de stock o de caja', 'texto', 'crear_incidencia_tienda', 3),
    ('comentario_cliente', 'Comentario de cliente', 'texto', 'crear_incidencia_tienda', 4),
    ('otros', 'Otros', 'texto', 'crear_incidencia_tienda', 5))
  select coalesce(jsonb_agg(jsonb_build_object('opcion', o.opcion, 'texto', o.texto, 'pide', o.pide, 'llama', o.llama)
                            order by o.orden), '[]'::jsonb)
    from o
   where case when o.opcion = 'material'
              then coalesce((select (c.valor #>> '{}')::boolean from public.configuracion c
                              where c.clave = 'pedir_material' and c.centro_id = p_centro), false)
              else coalesce((select k.valor ? o.opcion from k), false) end);
end;
$$;

create or replace function motor.incidencias_tienda_json(p_persona uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', i.id, 'opcion', i.opcion, 'texto', i.descripcion,
           'fecha', motor.fecha_local(i.iniciada_en), 'a_las', motor.hora_texto(i.iniciada_en),
           'estado', case when i.estado = 'cerrada' then 'cerrada' else 'abierta' end,
           'estado_texto', case when i.estado = 'cerrada'
                                then 'Resuelta por Administración' || coalesce(': ' || i.nota_cierre, '')
                                else 'Abierta' end)
           order by (i.estado = 'cerrada'), i.iniciada_en desc), '[]'::jsonb)
    from public.incidencias i
   where i.persona_id = p_persona and i.opcion is distinct from 'aviso' and i.iniciada_en <= p_ahora
     and i.opcion is distinct from 'atascado'
     and (i.estado <> 'cerrada' or motor.fecha_local(i.terminada_en) = motor.fecha_local(p_ahora)));
end;
$$;

create or replace function motor.envios_tienda_json(p_centro uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'id', b.id, 'reparto_id', b.reparto_id, 'fecha', b.fecha, 'preparado', motor.hora_texto(b.salida_en),
             'destino', d.nombre)
           || motor.bolsa_contenido(b.reparto_id, d.id)
           order by b.fecha), '[]'::jsonb)
    from public.bolsas_tienda b
    join public.repartos r on r.id = b.reparto_id and r.tipo = 'envio'
    join public.centros_trabajo d on d.id = motor.destino_envio(b.centro_id)
   where b.centro_id = p_centro and b.reposicion is null);
end;
$$;

create or replace function motor.pedidos_de_tienda_json(p_centro uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce(jsonb_agg(x.j order by x.j ->> 'fecha', x.registrado_en), '[]'::jsonb)
    from (select motor.pedido_json(p.id) - 'datos_envio' as j, p.registrado_en
            from public.pedidos_cliente p where p.entrega = 'tienda' and p.destino_id = p_centro) x
   where x.j ->> 'estado' in ('esperando_reparto', 'por_preparar')
      or (x.j ->> 'estado' = 'preparado' and (x.j ->> 'fecha')::date >= motor.fecha_local(p_ahora)));
end;
$$;

create or replace function motor.avisos_tienda_json(p_persona uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'texto', i.descripcion, 'fecha', motor.fecha_local(i.iniciada_en),
                                               -- Tarea 29: de quién viene («Almacén» o «Administración»).
                                               'de', case when a.rol = 'operario' then 'Almacén' else 'Administración' end)
                            order by i.iniciada_en), '[]'::jsonb)
    from public.incidencias i left join public.personas a on a.id = i.creada_por
   where i.persona_id = p_persona and i.opcion = 'aviso' and i.estado <> 'cerrada' and i.iniciada_en <= p_ahora);
end;
$$;

create or replace function motor.peticiones_tienda_json(p_centro uuid, p_ahora timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  return (
  select coalesce(jsonb_agg(motor.peticion_tienda_json(p, p_ahora) order by p.creada_en desc, p.id), '[]'::jsonb)
    from public.peticiones_tienda p
   where p.centro_id = p_centro
     and (p.estado = 'pendiente' or p.creada_en >= motor.en_local(motor.fecha_local(p_ahora) - 7, '00:00')));
end;
$$;

create or replace function motor.turno_tienda_ahora(p_persona uuid, p_ahora timestamptz)
returns text
language plpgsql stable set search_path = '' as $$
begin
  return (
  select h.turno from public.horarios h
   where h.persona_id = p_persona and h.dia_semana = extract(isodow from motor.fecha_local(p_ahora))
     and p_ahora >= motor.en_local(motor.fecha_local(p_ahora), h.hora_inicio) - interval '60 minutes'
     and p_ahora < motor.en_local(motor.fecha_local(p_ahora), h.hora_fin) + interval '30 minutes'
   order by h.hora_inicio desc limit 1);
end;
$$;

