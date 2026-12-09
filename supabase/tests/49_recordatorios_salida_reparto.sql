-- Prueba 49 · Recordatorios en «Salida del reparto»: Nacex del viernes y atascados por recoger (T-0018 · Tarea 46;
-- decisión del propietario, 09/12/2026). Las paradas de reparto_de_hoy (motor.paradas_reparto), en tarea_activa y en
-- estado_actual, traen `tipo` y dos recordatorios nuevos: «A la vuelta, pasa por Nacex…» (antes, la tarea nacex_viernes,
-- que ya no se genera) y los atascados por recoger cuya recogida cae en el reparto de ese día.
-- Viernes 15/01/2027: reparto en Bilbao, Barakaldo, Basauri y Portugalete (en Algorta no), envío y pedidos de Nacex.
-- Viernes 22/01: solo pedidos de Nacex. Viernes 29/01: nada para Nacex; y con sale Administración. Jueves 14/01: con envío.
-- Cuentas y nombres inventados. Transacción deshecha al final.

begin;
-- Aísla la prueba de las jornadas reales del operario de pruebas. Se deshace al final.
update public.tareas set estado = 'hecha'
 where estado in ('pendiente', 'en_curso', 'bloqueada')
   and jornada_id in (select id from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001');
insert into public.configuracion (clave, centro_id, valor) values ('operario_por_defecto', null, '"00000000-0000-4000-a000-000000000001"')
on conflict (clave, centro_id) do update set valor = excluded.valor;

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_fecha date, p_hora text) returns timestamptz language sql as $$
  select motor.en_local(p_fecha, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$
  select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.nombre(p_codigo text) returns text language sql as $$
  select nombre from public.centros_trabajo where codigo = p_codigo $$;
-- El reparto como lo guarda guardar_reparto: [[tienda, cantidad, producto]], en orden de tienda. p_produccion: lo que
-- manda el servidor (aquí, una referencia sin granel si hace falta).
create function pg_temp.reparto(p_jornada uuid, p_fecha date, p_huella text, p_sale text, p_lineas jsonb,
                                p_produccion jsonb default '[]') returns jsonb language plpgsql as $$
declare
  v_lineas jsonb := jsonb_build_array(
    jsonb_build_object('num', 1, 'texto', 'REPARTO ' || to_char(p_fecha, 'DD/MM'), 'clase', 'cabecera'));
  v_texto text := 'REPARTO ' || to_char(p_fecha, 'DD/MM');
  v_bolsas jsonb := '[]';
  v_n integer := 1;
  v_tienda text;
  x jsonb;
begin
  for x in select y from jsonb_array_elements(p_lineas) y loop
    if v_tienda is distinct from x ->> 0 then
      v_tienda := x ->> 0;
      v_lineas := v_lineas || jsonb_build_array(
        jsonb_build_object('num', v_n + 1, 'texto', '', 'clase', 'vacia'),
        jsonb_build_object('num', v_n + 2, 'texto', v_tienda, 'clase', 'tienda', 'destino_id', pg_temp.d(v_tienda)));
      v_texto := v_texto || E'\n\n' || v_tienda;
      v_n := v_n + 2;
    end if;
    v_n := v_n + 1;
    v_lineas := v_lineas || jsonb_build_object('num', v_n, 'texto', (x ->> 1) || 'x ' || (x ->> 2) || ' 4g', 'clase', 'producto',
                                               'destino_id', pg_temp.d(v_tienda), 'cantidad', (x ->> 1)::int,
                                               'producto', x ->> 2, 'formato', '4g');
    v_texto := v_texto || E'\n' || (x ->> 1) || 'x ' || (x ->> 2) || ' 4g';
    v_bolsas := v_bolsas || jsonb_build_object('destino_id', pg_temp.d(v_tienda), 'items', jsonb_build_array(
      jsonb_build_object('producto', x ->> 2, 'formato', '4g', 'cantidad', (x ->> 1)::int, 'orden', 1)));
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('destino_id', d, 'items', i)), '[]') into v_bolsas
    from (select b ->> 'destino_id' as d, jsonb_agg(b -> 'items' -> 0) as i from jsonb_array_elements(v_bolsas) b group by 1) s;
  return public.servidor_guardar_reparto(
    '00000000-0000-4000-a000-000000000002'::uuid, p_jornada, 'reparto', v_texto, p_huella, p_fecha, p_sale, null,
    v_lineas, p_produccion, v_bolsas, true, pg_temp.a(p_fecha, '08:40'));
end;
$$;
-- El envío a Gipuzkoa del día (aceptado).
create function pg_temp.envio(p_jornada uuid, p_fecha date) returns jsonb language sql as $$
  select public.servidor_guardar_reparto('00000000-0000-4000-a000-000000000002'::uuid, p_jornada, 'envio',
    E'ENVÍO\n\nGIPUZKOA\n2x V2 4g', 'h49-envio-' || p_fecha, p_fecha, null, null,
    jsonb_build_array(
      jsonb_build_object('num', 3, 'texto', 'GIPUZKOA', 'clase', 'tienda', 'destino_id', pg_temp.d('GIPUZKOA')),
      jsonb_build_object('num', 4, 'texto', '2x V2 4g', 'clase', 'producto', 'destino_id', pg_temp.d('GIPUZKOA'),
                         'cantidad', 2, 'producto', 'V2', 'formato', '4g')),
    jsonb_build_array(jsonb_build_object('producto', 'V2', 'formato', '4g', 'pedido', 2, 'en_almacen', 2, 'faltan', 0,
                                         'aviso', null, 'orden', 1)),
    jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('GIPUZKOA'), 'items', jsonb_build_array(
      jsonb_build_object('producto', 'V2', 'formato', '4g', 'cantidad', 2, 'orden', 1)))),
    true, pg_temp.a(p_fecha, '08:45')) $$;
-- Un pedido de cliente por Nacex para ese día, como lo guarda guardar_pedido_cliente.
create function pg_temp.nacex(p_jornada uuid, p_fecha date, p_cliente text) returns jsonb language sql as $$
  select public.servidor_guardar_pedido_cliente('00000000-0000-4000-a000-000000000002'::uuid, gen_random_uuid(), p_cliente,
    'nacex', null, 'Cliente Prueba, calle Inventada 1', '[{"producto": "V2", "formato": "4g", "cantidad": 1}]', p_fecha,
    p_jornada, null, '[{"producto": "V2", "formato": "4g", "cantidad": 1, "orden": 1}]', pg_temp.a(p_fecha, '08:50')) $$;
create function pg_temp.textos(p_jornada uuid) returns jsonb language sql as $$
  select coalesce(jsonb_agg(x ->> 'texto'), '[]') from jsonb_array_elements(motor.paradas_reparto(p_jornada)) x $$;
create function pg_temp.nacex_linea(p_jornada uuid) returns text language sql as $$
  select x ->> 'texto' from jsonb_array_elements(motor.paradas_reparto(p_jornada)) x where x ->> 'tipo' = 'nacex' $$;
-- Un atascado por recoger, como lo deja motor.mover_atascado (incidencia de recogida abierta para el operario).
create function pg_temp.atascado(p_jornada uuid, p_fecha date, p_tienda text, p_pedido_por text, p_producto text)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  insert into public.atascados (centro_id, fecha, producto, formato, cantidad, estado, pedido_por)
  values (pg_temp.d(p_tienda), p_fecha - 3, p_producto, '4g', 1, 'administracion', pg_temp.d(p_pedido_por))
  returning id into v_id;
  perform motor.mover_atascado(v_id, '00000000-0000-4000-a000-000000000002', p_jornada, pg_temp.a(p_fecha, '08:00'),
                               pg_temp.a(p_fecha, '08:00'));
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- La plantilla nacex_viernes ya no genera la tarea; lo demás del motor, igual
-- ---------------------------------------------------------------------------
do $$
declare
  op constant uuid := '00000000-0000-4000-a000-000000000001';
  f constant date := '2027-01-15';
  j uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-01-15');
  c1 jsonb;
  c2 jsonb;
  r jsonb;
  v_salida timestamptz;
begin
  perform pg_temp.reparto(j, f, 'h49-a', 'operario', '[["BILBAO", 1, "V2"], ["BARAKALDO", 1, "V2"], ["BASAURI", 1, "V2"], ["PORTU", 1, "V2"]]');
  perform pg_temp.envio(j, f);
  perform pg_temp.comprobar('La plantilla nacex_viernes está desactivada (no borrada) y no genera la tarea, ni con hay_envio y sale el operario',
    (select not activa from public.plantillas_tarea where codigo = 'nacex_viernes')
    and (select hay_envio and sale = 'operario' from public.jornadas where id = j)
    and not exists (select 1 from public.tareas where jornada_id = j and clave = 'nacex_viernes')
    and exists (select 1 from public.tareas where jornada_id = j and clave = 'salida_reparto' and estado = 'pendiente'));

  -- conflicto: la tarea no tenía duración, así que da lo mismo con ella que sin ella.
  c1 := motor.conflicto(j, pg_temp.a(f, '09:00'), pg_temp.a(f, '13:00'), 30);
  perform motor.insertar_desde_plantilla(j, (select id from public.plantillas_tarea where codigo = 'nacex_viernes'),
                                         'nacex_viernes', 'plantilla');
  c2 := motor.conflicto(j, pg_temp.a(f, '09:00'), pg_temp.a(f, '13:00'), 30);
  delete from public.tareas where jornada_id = j and clave = 'nacex_viernes';
  perform pg_temp.comprobar('conflicto da lo mismo sin la tarea que con ella (no tenía duración)', c1 = c2, c1::text || ' / ' || c2::text);
  perform pg_temp.comprobar('es_del_reparto(nacex_viernes) sigue igual', motor.es_del_reparto('nacex_viernes'));

  -- «Retrasar 15» mueve la salida, como antes.
  v_salida := (select hora_programada from public.tareas where jornada_id = j and clave = 'salida_reparto');
  r := motor.retrasar_salida_de(op, gen_random_uuid(), 15, pg_temp.a(f, '10:30'));
  perform pg_temp.comprobar('«Retrasar 15» mueve la salida del reparto 15 minutos',
    r -> 'error' is null
    and (select hora_programada from public.tareas where jornada_id = j and clave = 'salida_reparto') = v_salida + interval '15 minutes',
    r::text);

  -- Pedido de Nacex el viernes: a las 10:40, ese día; a las 10:50, el siguiente día de trabajo.
  r := public.servidor_preparar_pedido(op, gen_random_uuid(), 'nacex', null, pg_temp.a(f, '10:40'));
  perform pg_temp.comprobar('Pedido de Nacex el viernes a las 10:40: sale ese día', r ->> 'fecha' = '2027-01-15', r::text);
  r := public.servidor_preparar_pedido(op, gen_random_uuid(), 'nacex', null, pg_temp.a(f, '10:50'));
  perform pg_temp.comprobar('… a las 10:50: el siguiente día de trabajo',
    (r ->> 'fecha')::date = motor.siguiente_dia_trabajo(op, f) and (r ->> 'fecha')::date > f, r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Nacex del viernes: la línea, al final, según lo que vaya ese día
-- ---------------------------------------------------------------------------
do $$
declare
  op constant uuid := '00000000-0000-4000-a000-000000000001';
  f constant date := '2027-01-15';
  j uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-01-15');
  j2 uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-01-22');
  j3 uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-01-29');
  j4 uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-01-14');
  r jsonb;
  v_ped jsonb;
begin
  -- Viernes 15/01 con el envío (guardado arriba).
  perform pg_temp.comprobar('Viernes con el envío: «A la vuelta, pasa por Nacex a dejar el envío», tipo nacex, sin origen ni destino',
    pg_temp.nacex_linea(j) = 'A la vuelta, pasa por Nacex a dejar el envío'
    and (select x from jsonb_array_elements(motor.paradas_reparto(j)) x where x ->> 'tipo' = 'nacex')
        = jsonb_build_object('tipo', 'nacex', 'origen_id', null, 'origen', null, 'destino_id', null, 'destino', null,
                             'producto', null, 'formato', null, 'cantidad', null,
                             'texto', 'A la vuelta, pasa por Nacex a dejar el envío'),
    motor.paradas_reparto(j)::text);
  v_ped := pg_temp.nacex(j, f, 'Ane');
  perform pg_temp.comprobar('… y un pedido de cliente: «el envío y el pedido de cliente»',
    pg_temp.nacex_linea(j) = 'A la vuelta, pasa por Nacex a dejar el envío y el pedido de cliente', pg_temp.nacex_linea(j));
  perform pg_temp.nacex(j, f, 'Iker');
  perform pg_temp.comprobar('… y dos: «el envío y los pedidos de cliente»',
    pg_temp.nacex_linea(j) = 'A la vuelta, pasa por Nacex a dejar el envío y los pedidos de cliente', pg_temp.nacex_linea(j));
  update public.tareas set estado = 'cancelada' where id = (v_ped -> 'pedido' ->> 'tarea_id')::uuid;
  perform pg_temp.comprobar('Un pedido cancelado no cuenta: vuelve a «el envío y el pedido de cliente»',
    pg_temp.nacex_linea(j) = 'A la vuelta, pasa por Nacex a dejar el envío y el pedido de cliente', pg_temp.nacex_linea(j));

  -- Viernes 22/01: solo pedidos de Nacex.
  perform pg_temp.reparto(j2, '2027-01-22', 'h49-b', 'operario', '[["BILBAO", 1, "V2"]]');
  perform pg_temp.comprobar('Viernes sin nada para Nacex: no sale', pg_temp.nacex_linea(j2) is null, pg_temp.textos(j2)::text);
  perform pg_temp.nacex(j2, '2027-01-22', 'Leire');
  perform pg_temp.comprobar('Viernes solo con un pedido: «A la vuelta, pasa por Nacex a dejar el pedido de cliente», al final',
    pg_temp.nacex_linea(j2) = 'A la vuelta, pasa por Nacex a dejar el pedido de cliente'
    and pg_temp.textos(j2) ->> -1 = 'A la vuelta, pasa por Nacex a dejar el pedido de cliente', pg_temp.textos(j2)::text);
  perform pg_temp.nacex(j2, '2027-01-22', 'Mikel');
  perform pg_temp.comprobar('… con dos: «los pedidos de cliente»',
    pg_temp.nacex_linea(j2) = 'A la vuelta, pasa por Nacex a dejar los pedidos de cliente', pg_temp.nacex_linea(j2));

  -- Viernes 29/01: hay_envio marcado a mano sin nada para Nacex; después, con el envío, pero sale Administración.
  perform pg_temp.reparto(j3, '2027-01-29', 'h49-c', 'operario', '[["BILBAO", 1, "V2"]]');
  perform motor.fijar_envio(j3, true, null);
  perform pg_temp.comprobar('Viernes con «hay envío» pero sin envío ni pedidos de Nacex: no sale',
    (select hay_envio from public.jornadas where id = j3) and pg_temp.nacex_linea(j3) is null, pg_temp.textos(j3)::text);
  perform pg_temp.envio(j3, '2027-01-29');
  perform pg_temp.reparto(j3, '2027-01-29', 'h49-d', 'administracion', '[["BILBAO", 1, "V2"]]');
  perform pg_temp.comprobar('Viernes con el envío pero sale Administración: no sale (ni en el panel)',
    (select sale from public.jornadas where id = j3) = 'administracion' and pg_temp.nacex_linea(j3) is null,
    pg_temp.textos(j3)::text);

  -- Jueves 14/01 con el envío.
  perform pg_temp.reparto(j4, '2027-01-14', 'h49-e', 'operario', '[["BILBAO", 1, "V2"]]');
  perform pg_temp.envio(j4, '2027-01-14');
  perform pg_temp.comprobar('De lunes a jueves, aunque haya envío: no sale', pg_temp.nacex_linea(j4) is null, pg_temp.textos(j4)::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Atascados por recoger, con la regla de las tiendas con reparto
-- ---------------------------------------------------------------------------
do $$
declare
  op constant uuid := '00000000-0000-4000-a000-000000000001';
  f constant date := '2027-01-15';
  j uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-01-15');
  v_alm uuid;
  r jsonb;
  t jsonb;
begin
  v_alm := pg_temp.atascado(j, f, 'BASAURI', null, 'AA UNO');          -- al almacén, Basauri con reparto
  perform pg_temp.atascado(j, f, 'ALGORTA', null, 'AA DOS');          -- al almacén, Algorta sin reparto
  perform pg_temp.atascado(j, f, 'BARAKALDO', 'BILBAO', 'AA TRES');   -- a Bilbao, las dos con reparto
  perform pg_temp.atascado(j, f, 'PORTU', 'ALGORTA', 'AA CUATRO');    -- a Algorta, que no tiene reparto
  perform pg_temp.atascado(j, f, 'BASAURI', 'RENTERIA', 'AA CINCO');  -- a Rentería, que recibe por envío
  r := (select jsonb_agg(x) from jsonb_array_elements(motor.paradas_reparto(j)) x where x ->> 'tipo' = 'atascado');
  perform pg_temp.comprobar('Atascados: salen el del almacén (Basauri), el de Barakaldo a Bilbao y el de Basauri a Rentería; no el de Algorta ni el que va a Algorta',
    (select jsonb_agg(x ->> 'producto' order by x ->> 'producto') from jsonb_array_elements(r) x) = '["AA CINCO", "AA TRES", "AA UNO"]',
    r::text);
  perform pg_temp.comprobar('Texto: la descripción de su incidencia, tal cual',
    (select jsonb_agg(x ->> 'texto' order by x ->> 'producto') from jsonb_array_elements(r) x)
      = (select jsonb_agg(i.descripcion order by a.producto) from public.atascados a join public.incidencias i on i.id = a.recogida_id
          where a.producto in ('AA CINCO', 'AA TRES', 'AA UNO'))
    and (select x ->> 'texto' from jsonb_array_elements(r) x where x ->> 'producto' = 'AA TRES')
        = 'Recoge ' || motor.cajas_texto(1, 'AA TRES', '4g') || ' en Barakaldo y llévalo a Bilbao', r::text);
  perform pg_temp.comprobar('Origen, la tienda de recogida; destino, la tienda del reparto (al almacén o por envío, sin destino)',
    (select jsonb_agg(jsonb_build_array(x ->> 'producto', x ->> 'origen', x ->> 'destino')) from
       (select x from jsonb_array_elements(r) x order by x ->> 'producto') s)
      = jsonb_build_array(jsonb_build_array('AA CINCO', 'Basauri', null), jsonb_build_array('AA TRES', 'Barakaldo', 'Bilbao'),
                          jsonb_build_array('AA UNO', 'Basauri', null)), r::text);
  perform pg_temp.comprobar('Orden: por tienda de recogida, de destino y producto; Nacex, la última',
    (select jsonb_agg(x ->> 'tipo') from jsonb_array_elements(motor.paradas_reparto(j)) x)
      = '["atascado", "atascado", "atascado", "nacex"]'
    and (select jsonb_agg(x ->> 'producto') from jsonb_array_elements(motor.paradas_reparto(j)) x where x ->> 'tipo' = 'atascado')
      = '["AA TRES", "AA CINCO", "AA UNO"]', motor.paradas_reparto(j)::text);

  -- tarea_activa (pantalla del operario) y estado_actual (panel) traen las mismas paradas; lo demás de reparto_de_hoy, igual.
  t := motor.tarea_activa_de(op, pg_temp.a(f, '10:50')) -> 'reparto_de_hoy';
  perform pg_temp.comprobar('tarea_activa: reparto_de_hoy.paradas son las nuevas y sus claves, las de siempre',
    t -> 'paradas' = motor.paradas_reparto(j)
    and (select jsonb_agg(k order by k) from jsonb_object_keys(t) k)
        = '["aceptado_en", "paradas", "pegado_por", "pegado_por_nombre", "reparto_id"]', t::text);
  t := motor.estado_actual_de(pg_temp.a(f, '10:50')) -> 'reparto_de_hoy';
  perform pg_temp.comprobar('estado_actual (panel): las mismas paradas', t -> 'paradas' = motor.paradas_reparto(j), t::text);

  -- Se cierra la incidencia (a mano, en «Cerrar incidencias»): desaparece.
  r := motor.cerrar_incidencia_de(op, (select recogida_id from public.atascados where id = v_alm), null, pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('Al cerrar su incidencia, el atascado desaparece de la lista',
    r -> 'error' is null
    and not exists (select 1 from jsonb_array_elements(motor.paradas_reparto(j)) x where x ->> 'producto' = 'AA UNO')
    and (select count(*) from jsonb_array_elements(motor.paradas_reparto(j)) x where x ->> 'tipo' = 'atascado') = 2, r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Sin granel y atascados, juntos y en el orden de siempre
-- ---------------------------------------------------------------------------
do $$
declare
  op constant uuid := '00000000-0000-4000-a000-000000000001';
  f constant date := '2027-01-21';
  j uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-01-21');
  r jsonb;
begin
  perform pg_temp.reparto(j, f, 'h49-f', 'operario', '[["BILBAO", 2, "BZ1"], ["BARAKALDO", 1, "V2"], ["PORTU", 1, "V2"]]',
    jsonb_build_array(jsonb_build_object('producto', 'BZ1', 'formato', '4g', 'pedido', 2, 'en_almacen', 0, 'faltan', 2,
      'aviso', null, 'orden', 1, 'sin_granel', true,
      'para', jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('BILBAO'), 'destino', 'Bilbao', 'pedido', 2, 'faltan', 2)),
      'tiendas_con_stock', jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('PORTU'), 'destino', 'Portugalete', 'cajas', 3)))));
  r := motor.resolver_sin_granel_de(op, (select e.id from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id
                                          where t.jornada_id = j and t.clave = 'produccion_reparto' and e.producto = 'BZ1'),
         jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('BILBAO'), 'accion', 'otra_tienda',
                                              'origen_id', pg_temp.d('PORTU'), 'cantidad', 2)), pg_temp.a(f, '09:00'));
  perform pg_temp.atascado(j, f, 'BARAKALDO', null, 'AA SEIS');
  -- El de Barakaldo a Bilbao del 15/01 sigue por recoger: hoy también tienen reparto las dos, así que vuelve a salir.
  -- Los de Basauri y el que va a Algorta, no (hoy no tienen reparto): esperan.
  perform pg_temp.comprobar('Sin granel (con su texto de siempre y tipo sin_granel) y atascados, por tienda de recogida; el atascado que sigue por recoger sale el primer día que se cumple',
    r -> 'error' is null
    and pg_temp.textos(j) = jsonb_build_array(
          'Recoge ' || motor.cajas_texto(1, 'AA TRES', '4g') || ' en Barakaldo y llévalo a Bilbao',
          'Recoge ' || motor.cajas_texto(1, 'AA SEIS', '4g') || ' en Barakaldo y llévalo al almacén',
          'Recoge 2 BZ1 4g en Portugalete y déjalas en Bilbao')
    and (select jsonb_agg(x ->> 'tipo') from jsonb_array_elements(motor.paradas_reparto(j)) x)
        = '["atascado", "atascado", "sin_granel"]',
    motor.paradas_reparto(j)::text);
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
