-- Prueba 64 · Producción para el stock: solo las cajas que salen con el granel que hay (T-0031, P-R3a; propietario,
-- 29/12/2026). El recorte se calcula en el servidor (r3_test.ts, R3-28 a R3-33, con el caso de BZ1). Aquí, la base de datos:
-- el aviso con lo que falta y que la lista se calcula sola cada vez que llega la tarea, sin perder lo hecho.
-- Datos inventados («Prueba64 …», 10/02/2027). Transacción deshecha al final.
begin;
create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$ select motor.en_local('2027-02-10', p_hora::time) $$;
create function pg_temp.avisos(p_jornada uuid) returns text language sql as $$
  select string_agg(titulo, ' | ' order by clave) from public.tareas where jornada_id = p_jornada and clave like 'avisa_falta:%' $$;

create function pg_temp.lista(p_tarea uuid) returns text language sql as $$
  select string_agg(concat_ws(' ', producto, formato, cantidad, estado), ', ' order by producto, formato, cantidad)
    from public.tarea_elementos where tarea_id = p_tarea $$;

do $$
declare
  op uuid := motor.operario_por_defecto();
  adm uuid := (select id from public.personas where rol = 'administracion' and activo order by id limit 1);
  j uuid;
  v_cat uuid;
  v_flor uuid;
  v_cola uuid;
  v_antes bigint;
  r jsonb;
begin
  update public.configuracion set valor = 'true' where clave = 'stock_almacen_activo';
  perform motor.guardar_categoria_de(adm, null, 'Prueba64 Hash', null, null);
  perform motor.guardar_categoria_de(adm, null, 'Prueba64 Flor', null, null);
  select id into v_cat from public.catalogo_categorias where nombre = 'Prueba64 Hash';
  select id into v_flor from public.catalogo_categorias where nombre = 'Prueba64 Flor';
  perform motor.guardar_formato_de(adm, null, v_cat, '4 gr', 10, null, null, null);
  perform motor.guardar_formato_de(adm, null, v_cat, '10 gr', 20, null, null, null);
  perform motor.guardar_formato_de(adm, null, v_flor, '4 gr', 10, null, null, null);
  perform motor.guardar_producto_de(adm, null, v_cat, 'Prueba64 BZ', 'venta',
    (select jsonb_agg(jsonb_build_object('formato_id', id)) from public.catalogo_formatos where categoria_id = v_cat), null, true);
  perform motor.guardar_producto_de(adm, null, v_flor, 'Prueba64 Garlic', 'venta',
    (select jsonb_agg(jsonb_build_object('formato_id', id)) from public.catalogo_formatos where categoria_id = v_flor), null, true);
  update public.catalogo_categorias set se_produce_por_categoria = true where id = v_flor;

  j := motor.generar_jornada(op, '2027-02-10');
  perform motor.crear_tarea_condicionada(j, 'reparto_pegado');

  -- 1. El aviso: sin granel, como siempre; con poco, con lo que falta. Uno por producto y día.
  r := public.servidor_guardar_stock(op, j, 'manana', null,
    '[{"producto": "Prueba64 BZ", "formato": "4 gr", "cajas": 10, "pedidas": 17, "motivo": "Haz 10 (pedía 17, no hay granel para más)."}]',
    '["Prueba64 Garlic", {"producto": "Prueba64 BZ", "texto": "granel de Prueba64 BZ (unos 75 g)"}]', pg_temp.a('09:30'));
  perform pg_temp.comprobar('«falta X» con 0 de granel, como antes, y «falta granel de X (unos 75 g)» con poco',
    pg_temp.avisos(j) = 'Avisa a Administración: falta granel de Prueba64 BZ (unos 75 g) | Avisa a Administración: falta Prueba64 Garlic',
    coalesce(pg_temp.avisos(j), r::text));
  perform pg_temp.comprobar('Las cajas recortadas y su motivo van a la tarea; el tiempo, con las recortadas',
    r #>> '{tarea,elementos,0,cantidad}' = '10' and r #>> '{tarea,elementos,0,motivo}' = 'Haz 10 (pedía 17, no hay granel para más).'
    and (select duracion_min = 10 * coalesce((select (valor #>> '{}')::int from public.configuracion where clave = 'duracion_min_por_caja' and centro_id is null), 1)
           from public.tareas where jornada_id = j and clave = 'cola_stock'), r::text);

  -- Lo que ya tiene calculado y sin empezar no se calcula otra vez (el botón y el cálculo solo, a la vez).
  r := public.servidor_guardar_stock(op, j, 'manana', null, '[{"producto": "Prueba64 BZ", "formato": "4 gr", "cajas": 3}]', '[]', pg_temp.a('09:31'));
  perform pg_temp.comprobar('Con referencias sin empezar, no se calcula dos veces', r ->> 'ya_calculado' = 'true'
    and public.servidor_preparar(op, pg_temp.a('09:31')) -> 'stock' <> 'null', r::text);

  -- 2. Se calcula sola cada vez que llega. Ha hecho 3 cajas, tiene otra referencia a medias y ha terminado otras tareas.
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a('09:35') where jornada_id = j and clave <> 'cola_stock';
  select id into v_cola from public.tareas where jornada_id = j and clave = 'cola_stock';
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad, cantidad_hecha, estado, terminado_en, orden_sugerido)
  values (v_cola, 'referencia_produccion', 'manana', 'Prueba64 BZ', '10 gr', 3, 3, 'hecho', pg_temp.a('09:33'), 2),
         (v_cola, 'referencia_produccion', 'manana', 'Prueba64 Garlic', '4 gr', 2, 0, 'en_curso', null, 3);
  v_antes := (select count(*) from net.http_request_queue);
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a('09:40'));
  perform pg_temp.comprobar('Al volver a ella después de otra tarea, se pide sola (lista_stock) y se quita lo que quedaba sin empezar; lo hecho y lo que está a medias, no',
    pg_temp.lista(v_cola) = 'Prueba64 BZ 10 gr 3 hecho, Prueba64 Garlic 4 gr 2 en_curso'
    and (select count(*) from net.http_request_queue) = v_antes + 1
    and exists (select 1 from motor.solicitudes_servidor where persona_id = op and funcion = 'lista_stock' and usada_en is null and creada_en = now())
    and coalesce(public.servidor_preparar(op, pg_temp.a('09:40')) -> 'stock', 'null') = 'null', pg_temp.lista(v_cola));
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a('09:40') + interval '10 seconds');
  perform pg_temp.comprobar('Mientras se calcula no se pide otra vez', (select count(*) from net.http_request_queue) = v_antes + 1);
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a('09:41'));
  perform pg_temp.comprobar('Si en medio minuto no llega, se vuelve a pedir', (select count(*) from net.http_request_queue) = v_antes + 2);

  r := public.servidor_guardar_stock(op, j, 'manana', null,
    '[{"producto": "Prueba64 BZ", "formato": "10 gr", "cajas": 1}, {"producto": "Prueba64 Garlic", "formato": "4 gr", "cajas": 5}, {"producto": "Prueba64 BZ", "formato": "4 gr", "cajas": 7}]',
    '[]', pg_temp.a('09:42'));
  perform pg_temp.comprobar('La lista nueva se suma a lo hecho (también del mismo producto) y no repite lo que está a medias',
    pg_temp.lista(v_cola) = 'Prueba64 BZ 10 gr 1 pendiente, Prueba64 BZ 10 gr 3 hecho, Prueba64 BZ 4 gr 7 pendiente, Prueba64 Garlic 4 gr 2 en_curso',
    coalesce(pg_temp.lista(v_cola), r::text));
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a('09:50'));
  perform pg_temp.comprobar('Con la tarea delante y sin haber hecho otra cosa, la lista no se mueve',
    (select count(*) from net.http_request_queue) = v_antes + 2 and pg_temp.lista(v_cola) like '%7 pendiente%');
  update public.tareas set estado = 'en_curso', iniciada_en = pg_temp.a('09:55') where id = v_cola;
  update public.tareas set terminada_en = pg_temp.a('10:00') where jornada_id = j and clave = 'produccion_reparto';
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a('10:01'));
  perform pg_temp.comprobar('Empezada, tampoco', (select count(*) from net.http_request_queue) = v_antes + 2 and pg_temp.lista(v_cola) like '%7 pendiente%');
  insert into public.registro_eventos (tipo, jornada_id, tarea_id, datos)
  values ('lista_stock_pedida', j, v_cola, jsonb_build_object('a_las', pg_temp.a('10:02')));
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a('10:03'));
  perform pg_temp.comprobar('Empezada antes de que llegue la lista: si en medio minuto no llega, se insiste',
    (select count(*) from net.http_request_queue) = v_antes + 3);
  v_antes := v_antes + 1;
  perform public.servidor_guardar_stock(op, j, 'manana', null, '[{"producto": "Prueba64 BZ", "formato": "4 gr", "cajas": 7}]', '[]', pg_temp.a('10:04'));
  update public.tareas set estado = 'pendiente' where id = v_cola;
  insert into public.turnos_tienda (jornada_id, turno, nombre, empezado_en) values (j, 'tarde', 'Prueba64', pg_temp.a('15:30'));
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a('15:31'));
  perform pg_temp.comprobar('Por la tarde, al llegar, se calcula de nuevo aunque quedaran cajas de la mañana',
    (select count(*) from net.http_request_queue) = v_antes + 3 and pg_temp.lista(v_cola) not like '%pendiente%');

  -- 3. El aviso, por la tarde.
  update public.tareas set estado = 'pendiente' where jornada_id = j and clave = 'avisa_falta:PRUEBA64BZ';
  perform public.servidor_guardar_stock(op, j, 'tarde', null, '[]',
    '[{"producto": "Prueba64 Garlic", "texto": "granel de Prueba64 Garlic (unos 8 g)"}, {"producto": "Prueba64 BZ", "texto": "granel de Prueba64 BZ (unos 40 g)"}]',
    pg_temp.a('15:40'));
  perform pg_temp.comprobar('El aviso sin empezar se queda con lo último; el que ya se dio no se repite ni cambia',
    pg_temp.avisos(j) = 'Avisa a Administración: falta granel de Prueba64 BZ (unos 40 g) | Avisa a Administración: falta Prueba64 Garlic',
    pg_temp.avisos(j));

  -- 4. La pantalla: tarea_activa la pide al salir la tarea.
  delete from public.tarea_elementos where tarea_id = v_cola;
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a('15:45') where jornada_id = j and id <> v_cola;
  update public.tareas set estado = 'pendiente', terminada_en = null where id = v_cola;
  v_antes := (select count(*) from net.http_request_queue);
  r := motor.tarea_activa_de(op, pg_temp.a('15:46'));
  perform pg_temp.comprobar('tarea_activa: sale «Producción para el stock» y se pide su lista',
    r #>> '{tarea,clave}' = 'cola_stock' and (select count(*) from net.http_request_queue) = v_antes + 1, (r -> 'tarea')::text);

  -- 5. Con el ajuste apagado, nada.
  update public.configuracion set valor = 'false' where clave = 'stock_almacen_activo';
  perform pg_temp.comprobar('Con el stock de la app apagado, el servidor lee la hoja, como siempre',
    public.servidor_stock_app(pg_temp.a('09:30')) = '{"activo": false}');
  update public.tareas set terminada_en = pg_temp.a('16:00') where jornada_id = j and id <> v_cola;
  perform motor.tarea_activa_de(op, pg_temp.a('16:01'));
  perform pg_temp.comprobar('Apagado, la lista no se pide sola', (select count(*) from net.http_request_queue) = v_antes + 1);
end;
$$;

select pg_temp.comprobar('Permisos: las pantallas no pueden llamar a la función nueva ni a las del servidor',
  not exists (select 1 from unnest(array['motor.pedir_lista_stock(uuid,uuid,timestamptz,boolean)', 'public.servidor_stock_app(timestamptz,boolean)',
                                         'public.servidor_guardar_stock(uuid,uuid,text,uuid,jsonb,jsonb,timestamptz)']) f,
                            unnest(array['anon', 'authenticated']) q where has_function_privilege(q, f, 'execute')));

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
