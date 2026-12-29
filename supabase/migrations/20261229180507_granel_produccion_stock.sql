-- T-0031 — Producción para el stock: solo las cajas que salen con el granel que hay (propietario, 29/12/2026; P-R3a).
--
-- El recorte se calcula en el servidor (lista_stock, _compartido/r3.ts). Aquí, lo que necesita de la base de datos:
--   1. servidor_guardar_stock: en p_faltas, además de «X» (0 de granel, como siempre), acepta
--      {"producto": "BZ1", "texto": "granel de BZ1 (unos 75 g)"}: el mismo aviso, con lo que falta. Sigue siendo un aviso
--      por producto y día; si aún no se ha empezado, se queda con lo último que falta.
--   2. La lista se calcula sola cada vez que llega la tarea «Producción para el stock» (propietario, 29/12/2026), con las
--      cajas y el granel de ese momento: motor.pedir_lista_stock, desde tarea_activa. Antes, una vez por turno y con un
--      botón, y si quedaban cajas de la mañana, por la tarde seguían las mismas. Lo hecho se conserva.
-- Con stock_almacen_activo en false no cambia nada. Sin tablas ni datos nuevos.
--
-- Deshacer: volver a desplegar la lista_stock anterior; servidor_guardar_stock, de 20261026190300; servidor_preparar y
-- motor.tarea_activa_de, de su última migración anterior; y drop function motor.pedir_lista_stock(uuid, uuid, timestamptz).

create or replace function motor.pedir_lista_stock(p_persona uuid, p_tarea uuid, p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  t public.tareas;
  v_url text;
  v_pedida timestamptz;
  v_calculada timestamptz;
  v_movido timestamptz;
  v_solicitud uuid;
begin
  -- Solo la producción para el stock, con el stock de la app. Si otra petición la tiene, nada.
  select * into t from public.tareas
   where id = p_tarea and clave = 'cola_stock' and estado in ('pendiente', 'en_curso') for update skip locked;
  if t.id is null or not motor.stock_almacen_activo() then return; end if;

  select max((r.datos ->> 'a_las')::timestamptz) filter (where r.tipo = 'lista_stock_pedida'),
         max(coalesce((r.datos ->> 'a_las')::timestamptz, r.ocurrido_en)) filter (where r.tipo = 'stock_calculado')
    into v_pedida, v_calculada
    from public.registro_eventos r where r.tarea_id = t.id and r.tipo in ('lista_stock_pedida', 'stock_calculado');
  -- Ya se está calculando (tarda unos segundos). Si no llega en medio minuto, se vuelve a pedir.
  if v_pedida > p_ahora - interval '30 seconds' and v_pedida > coalesce(v_calculada, '-infinity') then return; end if;
  -- Empezada, la lista no se mueve; solo se insiste si la que se pidió al llegar no ha llegado.
  if t.estado = 'en_curso' and coalesce(v_pedida, '-infinity') <= coalesce(v_calculada, '-infinity') then return; end if;
  -- «Llega» si desde que se calculó ha hecho otra cosa o ha cambiado de turno. Mientras la tiene delante, no se mueve.
  select greatest((select max(greatest(o.iniciada_en, o.terminada_en)) from public.tareas o
                    where o.jornada_id = t.jornada_id and o.id <> t.id),
                  (select max(greatest(x.empezado_en, x.terminado_en)) from public.turnos_tienda x where x.jornada_id = t.jornada_id))
    into v_movido;
  if v_calculada >= coalesce(v_movido, '-infinity') then return; end if;

  v_url := (select valor #>> '{}' from public.configuracion where clave = 'url_proyecto' and centro_id is null);
  if v_url is null then return; end if;
  -- Lo que quedaba sin empezar ya no vale. Lo hecho y lo que tenga a medias, sí.
  delete from public.tarea_elementos where tarea_id = t.id and estado = 'pendiente';
  perform motor.registrar('lista_stock_pedida', p_persona, t.jornada_id, t.id, jsonb_build_object('a_las', p_ahora));
  insert into motor.solicitudes_servidor (persona_id, funcion) values (p_persona, 'lista_stock') returning id into v_solicitud;
  perform net.http_post(
    url := v_url || '/functions/v1/lista_stock',
    body := '{}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-solicitud', v_solicitud::text),
    timeout_milliseconds := 30000);
end;
$$;
comment on function motor.pedir_lista_stock(uuid, uuid, timestamptz) is
  'T-0031: al llegar «Producción para el stock», pide al servidor que la calcule con las cajas y el granel de ahora.';
revoke all on function motor.pedir_lista_stock(uuid, uuid, timestamptz) from public, anon, authenticated;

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
  v_app boolean := motor.stock_almacen_activo();
  v_lote text := p_lote;
  v_n integer := 1;
begin
  perform pg_advisory_xact_lock(hashtextextended('stock:' || p_jornada, 0));
  select id into v_tarea from public.tareas where jornada_id = p_jornada and clave = 'cola_stock';
  if v_tarea is null then
    return motor.error('SIN_TAREA', 'Hoy no hay tarea de stock.');
  end if;
  -- T-0031: con el stock de la app la lista se calcula cada vez que llega la tarea; ya está calculada si le quedan
  -- referencias sin empezar. Con la hoja, una vez por turno.
  if exists (select 1 from public.tarea_elementos where tarea_id = v_tarea
              and case when v_app then estado = 'pendiente' else lote = p_lote end) then
    return jsonb_build_object('tarea', motor.tarea_json(v_tarea), 'ya_calculado', true);
  end if;

  -- Lo no hecho del turno anterior no se arrastra: se recalcula (§6.5).
  if not v_app then
    delete from public.tarea_elementos where tarea_id = v_tarea and lote <> p_lote and estado <> 'hecho';
  end if;
  -- T-0031: lo ya hecho se queda en su lote («manana»); lo nuevo, en otro («manana:2»).
  while exists (select 1 from public.tarea_elementos where tarea_id = v_tarea and lote = v_lote) loop
    v_n := v_n + 1;
    v_lote := p_lote || ':' || v_n;
  end loop;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, categoria, cantidad, motivo,
                                      orden_sugerido, calculo)
  select v_tarea, 'referencia_produccion', v_lote, x ->> 'producto', coalesce(x ->> 'formato', ''), x ->> 'categoria',
         (x ->> 'cajas')::int, x ->> 'motivo', n::int, x || jsonb_build_object('lectura_id', p_lectura)
  from jsonb_array_elements(coalesce(p_lista, '[]')) with ordinality as l(x, n)
  -- T-0031: la referencia que tiene a medias sigue como está; no se repite.
  where not exists (select 1 from public.tarea_elementos e
                     where e.tarea_id = v_tarea and e.estado = 'en_curso' and e.producto = x ->> 'producto'
                       and e.formato = coalesce(x ->> 'formato', ''));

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
                          jsonb_build_object('a_las', p_ahora, 'lote', v_lote, 'lectura', p_lectura, 'referencias', jsonb_array_length(coalesce(p_lista, '[]'))));
  return jsonb_build_object('tarea', motor.tarea_json(v_tarea), 'ya_calculado', false);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.servidor_preparar(p_persona uuid, p_ahora timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_rol text;
  v_operario uuid;
  v_jornada uuid;
  v_fecha date := motor.fecha_local(p_ahora);
  v_turno text;
  v_stock uuid;
  v_recuento timestamptz;
  v_desde timestamptz;
begin
  select rol into v_rol from public.personas where id = p_persona and activo;
  if v_rol is null or v_rol = 'tienda' then  -- una tienda no usa las funciones del reparto (Tarea 27)
    return motor.error('NO_AUTORIZADO', 'No tienes permiso para esto.');
  end if;
  v_operario := case when v_rol = 'operario' then p_persona else motor.operario_por_defecto() end;
  if v_operario is not null then
    v_jornada := motor.generar_jornada(v_operario, v_fecha);
  end if;
  if v_rol = 'operario' and v_jornada is null then
    return motor.error('SIN_JORNADA', 'Hoy no tienes jornada.');
  end if;

  select h.turno into v_turno from public.horarios h
   where h.persona_id = v_operario and h.dia_semana = extract(isodow from v_fecha)
     and motor.en_local(v_fecha, h.hora_inicio) <= p_ahora
   order by h.hora_inicio desc limit 1;
  v_turno := coalesce(v_turno, 'manana');

  select t.id into v_stock from public.tareas t
   where t.jornada_id = v_jornada and t.clave = 'cola_stock'
     and exists (select 1 from public.tarea_elementos e where e.tarea_id = t.id
                   -- T-0031: con el stock de la app se calcula cada vez que llega la tarea; con la hoja, una vez por turno.
                   and case when motor.stock_almacen_activo() then e.estado = 'pendiente' else e.lote = v_turno end);

  -- La hoja que se lee ahora recoge el último recuento: desde ahí cuentan lo producido y lo salido.
  v_recuento := motor.ultimo_recuento(v_operario, p_ahora);
  v_desde := coalesce(v_recuento, p_ahora);

  return jsonb_build_object(
    'persona_id', p_persona, 'rol', v_rol, 'jornada_id', v_jornada,
    'fecha', v_fecha, 'dia', extract(day from v_fecha)::int, 'mes', extract(month from v_fecha)::int,
    'turno', v_turno,
    'destinos', (select jsonb_agg(jsonb_build_object('id', c.id, 'codigo', c.codigo, 'nombre', c.nombre,
                                                     'tipo', c.tipo, 'activo', c.activo, 'alias', to_jsonb(c.alias))
                                  order by c.codigo)
                 from public.centros_trabajo c where c.tipo <> 'almacen'),
    'config', (select jsonb_object_agg(k.clave, k.valor) from public.configuracion k
               where k.centro_id is null and k.clave in ('sheets_documento_id', 'sheets_pestanas',
                                                         'stock_objetivo_pct', 'stock_excluidos',
                                                         'destinos_reparto')),
    'repartos', jsonb_build_object(
      'reparto', (select jsonb_build_object('id', r.id, 'huella', r.huella, 'resultado', r.resultado)
                  from public.repartos r where r.jornada_id = v_jornada and r.tipo = 'reparto' and r.estado = 'aceptado'),
      'envio', (select jsonb_build_object('id', r.id, 'huella', r.huella, 'resultado', r.resultado)
                from public.repartos r where r.jornada_id = v_jornada and r.tipo = 'envio' and r.estado = 'aceptado')),
    -- R1c: lo que aún no ha salido del almacén (reparto, envío, pedidos) y lo que va en camino a las tiendas.
    'comprometido', motor.comprometido_en(v_jornada, p_ahora),
    -- R1c: lo producido y lo salido desde el último recuento (la hoja aún no lo recoge).
    'almacen', jsonb_build_object(
      'recuento_en', v_recuento,
      'producido', motor.cajas_movimiento(v_operario, v_desde, p_ahora, 'producido'),
      'producido_reparto', motor.cajas_movimiento(v_operario, v_desde, p_ahora, 'producido', true,
                             (select id from public.tareas where jornada_id = v_jornada and clave = 'produccion_reparto')),
      'producido_envio', motor.cajas_movimiento(v_operario, v_desde, p_ahora, 'producido', true,
                           (select id from public.tareas where jornada_id = v_jornada
                               and clave in ('preparar_envio', 'preparar_envio_viernes') order by clave limit 1)),
      'salido', motor.cajas_movimiento(v_operario, v_desde, p_ahora, 'salido')),
    -- Pedidos de cliente para recoger en tienda que van en el reparto de hoy (en orden de llegada).
    'pedidos_tienda', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'cliente', p.cliente, 'destino_id', p.destino_id,
                                          'lineas', p.lineas,
                                          -- Tarea 30c: el destino del envío que lo lleva (Donosti → GIPUZKOA).
                                          'envio_destino_id', (select d.destino_id from motor.destino_pedido(p.destino_id) d
                                                                where d.tipo = 'envio'))
                       order by p.registrado_en)
        from public.pedidos_cliente p
        left join public.tareas t on t.id = p.tarea_id
       where p.entrega = 'tienda' and t.estado is distinct from 'cancelada'
         and (p.jornada_id = v_jornada or (p.jornada_id is null and p.fecha_objetivo <= v_fecha))), '[]'::jsonb),
    -- Tarea 30c: las tiendas que se pueden elegir en «Pedido de cliente» (también las que reciben por envío).
    'tiendas_pedido', motor.tiendas_pedido_json(),
    'stock', case when v_stock is null or v_rol <> 'operario' then null else motor.tarea_json(v_stock) end);
end;
$function$
;

CREATE OR REPLACE FUNCTION motor.tarea_activa_de(p_persona uuid, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_jornada uuid;
  j public.jornadas;
  v_tarea uuid;
  v_sig uuid;
  v_prox uuid;
  s public.tareas;
  o public.turnos_tienda;
  c public.tareas;
begin
  v_jornada := motor.generar_jornada(p_persona, motor.fecha_local(p_ahora));
  if v_jornada is null then
    return jsonb_build_object('jornada', null, 'pregunta', null, 'tarea', null, 'siguiente', null, 'reparto_de_hoy', null,
                              'aviso_salida', null, 'turno', null)
           || motor.seguimiento_de(p_persona, p_ahora);
  end if;
  select * into j from public.jornadas where id = v_jornada;
  -- Tarea 35: pasada la hora del turno abierto, lo no obligatorio en curso se pausa y espera al siguiente turno.
  o := motor.turno_abierto(v_jornada);
  if o.id is not null and motor.pasada_la_hora(v_jornada, p_ahora) then
    perform motor.pausar_fin_de_turno(v_jornada, o.turno);
  end if;
  -- Tarea 37: lo que tiene hora entra también sin ninguna referencia empezada (entre dos referencias de una tarea no
  -- obligatoria, como el +35 %, o en una no obligatoria sin referencias, como «Orden y limpieza»): la misma comprobación
  -- que al terminar una referencia (motor.pausar_si_toca). A mitad de una referencia, espera a que la termine.
  select * into c from public.tareas t
   where t.jornada_id = v_jornada and t.estado = 'en_curso' and not t.obligatoria
     and not exists (select 1 from public.tarea_elementos e where e.tarea_id = t.id and e.estado = 'en_curso')
   limit 1;
  if c.id is not null then
    perform motor.pausar_si_toca(p_persona, c.id, p_ahora);
  end if;

  v_tarea := motor.elegir_tarea(v_jornada, p_ahora, null);
  -- Pedido de cliente: «coge / haz» al salir su tarea (una sola vez).
  if v_tarea is not null
     and exists (select 1 from public.pedidos_cliente where tarea_id = v_tarea)
     and not exists (select 1 from public.tarea_elementos where tarea_id = v_tarea and calculo ? 'calculado_en') then
    perform motor.calcular_pedido(v_tarea, p_ahora);
  end if;
  -- T-0031: la producción para el stock se calcula sola cada vez que llega.
  if v_tarea is not null then
    perform motor.pedir_lista_stock(p_persona, v_tarea, p_ahora);
  end if;
  -- «Lo que viene después»: lo que tocaría sin la tarea actual; pero si antes
  -- llega una tarea con hora (o el siguiente turno), se muestra esa.
  v_sig := motor.elegir_tarea(v_jornada, p_ahora, v_tarea);
  select t.id into v_prox from public.tareas t
   where t.jornada_id = v_jornada and t.estado = 'pendiente'
     and t.disponible_desde > p_ahora and t.id is distinct from v_tarea
   order by t.disponible_desde, t.orden limit 1;
  if v_prox is not null
     and (v_sig is null
          or (select motor.escalon(t) > 4 from public.tareas t where t.id = v_sig)) then
    v_sig := v_prox;
  end if;
  select * into s from public.tareas where id = v_sig;

  return jsonb_build_object(
    'jornada', jsonb_build_object('id', j.id, 'fecha', j.fecha, 'sale', j.sale, 'hay_envio', j.hay_envio),
    'pregunta', null,
    'tarea', motor.tarea_json(v_tarea),
    'siguiente', case when v_sig is null then null else
      s.titulo || coalesce(' · ' || motor.hora_texto(coalesce(s.hora_programada,
                    case when s.disponible_desde > p_ahora then s.disponible_desde end)), '') end,
    'reparto_de_hoy', (
      select jsonb_build_object('reparto_id', r.id, 'aceptado_en', r.pegado_en,
                                'pegado_por', r.pegado_por, 'pegado_por_nombre', pe.nombre,
                                'paradas', motor.paradas_reparto(j.id))
        from public.repartos r left join public.personas pe on pe.id = r.pegado_por
       where r.jornada_id = j.id and r.tipo = 'reparto' and r.estado = 'aceptado'),
    -- Tarea 29: ha llegado la hora de salida y las bolsas no están: retrasar 15 o 30 min (retrasar_salida).
    -- Tarea 29b: solo si el reparto aún no ha salido, en el turno y con las bolsas ya disponibles.
    'aviso_salida', (
      select jsonb_build_object('texto', 'Es la hora de salida (' || motor.hora_texto(b.hora_limite)
                                         || ') y las bolsas no están listas: retrasa la salida.',
                                'hora_salida', motor.hora_texto(b.hora_limite), 'minutos', '[15, 30]'::jsonb)
        from public.tareas b
       where b.jornada_id = j.id and b.clave = 'bolsas' and b.estado in ('pendiente', 'en_curso', 'bloqueada')
         and b.hora_limite is not null and b.hora_limite <= p_ahora
         and b.disponible_desde <= p_ahora
         and motor.en_turno(j.id, p_ahora)
         and motor.salida_reparto_en(j.id, p_ahora) is null
       limit 1),
    -- Tarea 35: el turno (los botones «Empezar turno» y «Fin de turno», y «Has terminado»).
    'turno', motor.turno_json(j.id, p_ahora, v_tarea))
    || motor.seguimiento_de(p_persona, p_ahora);
end;
$function$
;
