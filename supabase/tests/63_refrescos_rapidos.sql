-- Prueba 63 · Los refrescos de las pantallas, rápidos (T-0029, 29/12/2026). Por qué tiendas pasa el reparto
-- (motor.paradas_bolsas) y por dónde va (motor.seguimiento_reparto_json) dan lo mismo que las funciones de antes, copiadas
-- aquí como pg_temp.*: con cajas quitadas por falta de granel (todas o parte), cajas de otra tienda, una petición sin
-- cajas, un pedido de cliente, bolsas recibidas y un reparto sustituido; también con los repartos que haya. Y ya no montan
-- el reparto entero.
-- Datos inventados («Prueba63 …», febrero de 2027). Transacción deshecha al final.
begin;
set local statement_timeout = '110s';

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;

-- Las funciones de antes, tal cual.
create function pg_temp.paradas(p_reparto uuid)
returns table (centro_id uuid, codigo text, nombre text, orden integer)
language sql stable set search_path = '' as $$
  with d as (
    select (x ->> 'destino_id')::uuid as id
      from jsonb_array_elements(motor.reparto_detalle_json(p_reparto, null) -> 'lineas') x
    union
    select (x ->> 'destino_id')::uuid from public.repartos r, jsonb_array_elements(r.peticiones) x where r.id = p_reparto
    union
    select p.destino_id from public.pedidos_cliente p where p.reparto_id = p_reparto and p.entrega = 'tienda'),
  o as (
    select a.codigo, a.n from public.configuracion k,
           jsonb_array_elements_text(k.valor -> 'reparto') with ordinality a(codigo, n)
     where k.clave = 'destinos_reparto' and k.centro_id is null)
  select c.id, c.codigo, c.nombre, (row_number() over (order by coalesce(o.n, 99), c.nombre))::int
    from d join public.centros_trabajo c on c.id = d.id left join o on o.codigo = c.codigo
$$;
create function pg_temp.seguimiento(p_centro uuid, p_fecha date, p_ahora timestamptz)
returns jsonb language plpgsql stable as $$
declare
  v_alm uuid := motor.jornada_almacen(p_fecha);
  v_rep uuid;
  v_salida timestamptz;
  v_paradas jsonb;
  v_ultima jsonb;
  v_total integer;
begin
  select id into v_rep from public.repartos where jornada_id = v_alm and tipo = 'reparto' and estado = 'aceptado';
  if v_rep is null or not exists (select 1 from pg_temp.paradas(v_rep) where centro_id = p_centro) then
    return null;
  end if;
  v_salida := motor.salida_reparto_en(v_alm, p_ahora);
  select jsonb_agg(jsonb_build_object('tienda_id', x.centro_id, 'tienda', x.nombre, 'parada', x.orden,
                                      'pasado_a_las', motor.hora_texto(b.recibida_en)) order by x.orden),
         count(*)
    into v_paradas, v_total
    from pg_temp.paradas(v_rep) x
    left join public.bolsas_tienda b on b.centro_id = x.centro_id and b.fecha = p_fecha and b.recibida_en <= p_ahora;
  select jsonb_build_object('tienda', x.nombre, 'a_las', motor.hora_texto(b.recibida_en), 'parada', x.orden)
    into v_ultima
    from pg_temp.paradas(v_rep) x
    join public.bolsas_tienda b on b.centro_id = x.centro_id and b.fecha = p_fecha and b.recibida_en <= p_ahora
   order by b.recibida_en desc limit 1;
  return jsonb_build_object(
    'salido', v_salida is not null, 'salida', motor.hora_texto(v_salida),
    'paradas', v_paradas, 'total', v_total,
    'tu_parada', (select x.orden from pg_temp.paradas(v_rep) x where x.centro_id = p_centro),
    'ultima', v_ultima,
    'texto', case when v_salida is null then null
                  when v_ultima is null then 'Ha salido a las ' || motor.hora_texto(v_salida)
                  else 'Ha pasado por ' || (v_ultima ->> 'tienda') || ' a las ' || (v_ultima ->> 'a_las')
                       || ' (parada ' || (v_ultima ->> 'parada') || ' de ' || v_total || ')' end);
end;
$$;

create function pg_temp.d(p_codigo text) returns uuid language sql as $$ select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$ select motor.en_local('2027-02-09', p_hora::time) $$;
create function pg_temp.codigos(p_reparto uuid) returns text language sql as $$
  select string_agg(codigo, ' ' order by codigo) from motor.paradas_bolsas(p_reparto) $$;
create function pg_temp.igual(p_reparto uuid) returns boolean language sql as $$
  select not exists (
    (select * from motor.paradas_bolsas(p_reparto) except all select * from pg_temp.paradas(p_reparto))
    union all
    (select * from pg_temp.paradas(p_reparto) except all select * from motor.paradas_bolsas(p_reparto))) $$;
create function pg_temp.sigue_igual() returns boolean language sql as $$
  select bool_and(motor.seguimiento_reparto_json(c.id, '2027-02-09', h.a) is not distinct from pg_temp.seguimiento(c.id, '2027-02-09', h.a))
    from public.centros_trabajo c cross join (values (pg_temp.a('10:00')), (pg_temp.a('11:10')), (pg_temp.a('12:30'))) h(a)
   where c.tipo = 'tienda' $$;

do $$
declare
  op uuid := motor.operario_por_defecto();
  j uuid;
  r jsonb;
  v_rep uuid;
  s jsonb;
begin
  j := motor.generar_jornada(op, '2027-02-09');
  r := public.servidor_guardar_reparto(op, j, 'reparto', 'REPARTO prueba 63', 'huella-63', '2027-02-09', 'operario', null,
    jsonb_build_array(
      jsonb_build_object('num', 1, 'texto', 'BASAURI', 'clase', 'tienda', 'destino_id', pg_temp.d('BASAURI')),
      jsonb_build_object('num', 2, 'texto', '2x Prueba63 A 4g', 'clase', 'producto', 'destino_id', pg_temp.d('BASAURI'),
                         'producto', 'Prueba63 A', 'formato', '4g', 'cantidad', 2),
      jsonb_build_object('num', 3, 'texto', 'BILBAO', 'clase', 'tienda', 'destino_id', pg_temp.d('BILBAO')),
      jsonb_build_object('num', 4, 'texto', '3x Prueba63 A 4g', 'clase', 'producto', 'destino_id', pg_temp.d('BILBAO'),
                         'producto', 'Prueba63 A', 'formato', '4g', 'cantidad', 3),
      jsonb_build_object('num', 5, 'texto', '1x Prueba63 B', 'clase', 'producto', 'destino_id', pg_temp.d('PORTU'),
                         'producto', 'Prueba63 B', 'formato', '', 'cantidad', 1)),
    '[{"producto": "Prueba63 A", "formato": "4g", "pedido": 5, "en_almacen": 0, "faltan": 5, "aviso": null, "orden": 1},
      {"producto": "Prueba63 B", "formato": "", "pedido": 1, "en_almacen": 0, "faltan": 1, "aviso": null, "orden": 2}]',
    jsonb_build_array(
      jsonb_build_object('destino_id', pg_temp.d('BASAURI'), 'items', '[{"producto": "Prueba63 A", "formato": "4g", "cantidad": 2, "orden": 1}]'::jsonb),
      jsonb_build_object('destino_id', pg_temp.d('BILBAO'), 'items', '[{"producto": "Prueba63 A", "formato": "4g", "cantidad": 3, "orden": 1}]'::jsonb),
      jsonb_build_object('destino_id', pg_temp.d('PORTU'), 'items', '[{"producto": "Prueba63 B", "formato": "", "cantidad": 1, "orden": 2}]'::jsonb)),
    true, pg_temp.a('09:00'));
  select id into v_rep from public.repartos where jornada_id = j and tipo = 'reparto' and estado = 'aceptado';
  perform pg_temp.comprobar('Un reparto con tres tiendas: las tres paradas, como antes',
    pg_temp.codigos(v_rep) = 'BASAURI BILBAO PORTU' and pg_temp.igual(v_rep) and pg_temp.sigue_igual(),
    coalesce(pg_temp.codigos(v_rep), r::text));

  -- Sin granel: a Basauri se le quita todo; a Bilbao, una caja; a Portugalete se la lleva otra tienda.
  update public.tarea_elementos e
     set calculo = coalesce(e.calculo, '{}') || jsonb_build_object('sin_granel', true, 'resuelto', true, 'resuelto_en', pg_temp.a('09:10'),
           'decisiones', case e.producto when 'Prueba63 A' then jsonb_build_array(
               jsonb_build_object('destino_id', pg_temp.d('BASAURI'), 'accion', 'quitar', 'origen_id', null, 'cantidad', 2),
               jsonb_build_object('destino_id', pg_temp.d('BILBAO'), 'accion', 'quitar', 'origen_id', null, 'cantidad', 1))
             else jsonb_build_array(
               jsonb_build_object('destino_id', pg_temp.d('PORTU'), 'accion', 'otra_tienda', 'origen_id', pg_temp.d('BILBAO'), 'cantidad', 1)) end)
    from public.tareas t
   where t.id = e.tarea_id and t.jornada_id = j and t.clave = 'produccion_reparto' and e.tipo = 'referencia_produccion';
  perform pg_temp.comprobar('Con todas sus cajas quitadas, la tienda deja de ser parada; con parte quitada o de otra tienda, sigue',
    pg_temp.codigos(v_rep) = 'BILBAO PORTU' and pg_temp.igual(v_rep) and pg_temp.sigue_igual(), pg_temp.codigos(v_rep));
  perform pg_temp.comprobar('La tienda que no es parada no tiene seguimiento',
    motor.seguimiento_reparto_json(pg_temp.d('BASAURI'), '2027-02-09', pg_temp.a('10:00')) is null);

  -- Una petición sin cajas y un pedido de cliente para recoger en la tienda también hacen parada.
  update public.repartos set peticiones = jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('ALGORTA'), 'texto', 'Rollos'))
   where id = v_rep;
  perform pg_temp.comprobar('Una petición sin cajas también es parada',
    pg_temp.codigos(v_rep) = 'ALGORTA BILBAO PORTU' and pg_temp.igual(v_rep) and pg_temp.sigue_igual(), pg_temp.codigos(v_rep));
  insert into public.pedidos_cliente (id_cliente, cliente, entrega, destino_id, lineas, fecha_objetivo, jornada_id, reparto_id, registrado_por, registrado_en)
  values (gen_random_uuid(), 'Prueba63', 'tienda', pg_temp.d('BARAKALDO'), '[{"producto": "Prueba63 B", "formato": "", "cantidad": 1}]',
          '2027-02-09', j, v_rep, op, pg_temp.a('09:20'));
  perform pg_temp.comprobar('Un pedido de cliente para recoger en la tienda también es parada',
    pg_temp.codigos(v_rep) = 'ALGORTA BARAKALDO BILBAO PORTU' and pg_temp.igual(v_rep) and pg_temp.sigue_igual(), pg_temp.codigos(v_rep));

  -- Sale el reparto y dos tiendas reciben su bolsa.
  update public.tareas set estado = 'hecha', iniciada_en = pg_temp.a('10:00'), terminada_en = pg_temp.a('10:40')
   where jornada_id = j and clave = 'bolsas';
  update public.tareas set estado = 'hecha', iniciada_en = pg_temp.a('11:00'), terminada_en = pg_temp.a('11:05')
   where jornada_id = j and clave = 'salida_reparto';
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en, recibida_en)
  values (pg_temp.d('BILBAO'), '2027-02-09', v_rep, pg_temp.a('11:00'), pg_temp.a('12:20')),
         (pg_temp.d('PORTU'), '2027-02-09', v_rep, pg_temp.a('11:00'), pg_temp.a('11:40'));
  s := motor.seguimiento_reparto_json(pg_temp.d('ALGORTA'), '2027-02-09', pg_temp.a('11:10'));
  perform pg_temp.comprobar('Recién salido: «Ha salido a las 11:00», con la parada de cada una',
    s ->> 'texto' = 'Ha salido a las 11:00' and s -> 'ultima' = 'null'::jsonb and (s ->> 'tu_parada')::int > 0, s::text);
  s := motor.seguimiento_reparto_json(pg_temp.d('ALGORTA'), '2027-02-09', pg_temp.a('12:30'));
  perform pg_temp.comprobar('Con dos bolsas recibidas: la última por la que ha pasado, y todo como antes',
    s ->> 'texto' like 'Ha pasado por Bilbao a las 12:20 (parada %' and pg_temp.sigue_igual(), s::text);

  update public.repartos set estado = 'sustituido' where id = v_rep;
  perform pg_temp.comprobar('Un reparto sustituido: sin seguimiento y con las mismas paradas que antes',
    motor.seguimiento_reparto_json(pg_temp.d('BILBAO'), '2027-02-09', pg_temp.a('12:30')) is null and pg_temp.igual(v_rep));
end;
$$;

select pg_temp.comprobar('Los últimos 20 repartos y envíos que haya: las mismas paradas que antes',
  coalesce(bool_and(pg_temp.igual(r.id)), true), string_agg(r.id::text, ' ') filter (where not pg_temp.igual(r.id)))
  from (select id from public.repartos order by pegado_en desc limit 20) r;
select pg_temp.comprobar('Las paradas ya no montan el reparto entero (motor.reparto_detalle_json)',
  not exists (select 1 from pg_proc where pronamespace = 'motor'::regnamespace and proname in ('paradas_bolsas', 'seguimiento_reparto_json')
               and prosrc ~ 'motor\.reparto_detalle_json\('));
select pg_temp.comprobar('Lo que se llama en cada refresco guarda su consulta preparada (plpgsql)',
  bool_and(l.lanname = 'plpgsql'), string_agg(p.proname, ' ') filter (where l.lanname <> 'plpgsql'))
  from pg_proc p join pg_language l on l.oid = p.prolang
 where p.pronamespace = 'motor'::regnamespace
   and p.proname in ('tarea_json', 'tarea_tienda_json', 'paradas_bolsas', 'paradas_reparto', 'tiendas_con_bolsa', 'seguimiento_de',
                     'requisitos_hechos', 'decisiones_sin_granel', 'atascado_json', 'atascados_tienda_json');

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
