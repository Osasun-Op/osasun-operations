-- Prueba 64 · Producción para el stock: solo las cajas que salen con el granel que hay (T-0031, P-R3a; propietario,
-- 29/12/2026). El recorte se calcula en el servidor (r3_test.ts, R3-28 a R3-34, con el caso de BZ1). Aquí, la base de datos:
-- el granel que necesita la producción del reparto de hoy aún sin hacer, que llega al servidor, y el aviso con lo que falta.
-- Datos inventados («Prueba64 …», 10/02/2027). Transacción deshecha al final.
begin;
create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$ select motor.en_local('2027-02-10', p_hora::time) $$;
create function pg_temp.reparto(p_hora text default '09:30') returns jsonb language sql as $$
  select coalesce(jsonb_object_agg(g.producto, g.gramos), '{}') from motor.granel_reparto_pendiente(pg_temp.a(p_hora)) g $$;
create function pg_temp.avisos(p_jornada uuid) returns text language sql as $$
  select string_agg(titulo, ' | ' order by clave) from public.tareas where jornada_id = p_jornada and clave like 'avisa_falta:%' $$;

do $$
declare
  op uuid := motor.operario_por_defecto();
  adm uuid := (select id from public.personas where rol = 'administracion' and activo order by id limit 1);
  j uuid;
  v_cat uuid;
  v_flor uuid;
  v_prod uuid;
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
  perform pg_temp.comprobar('Sin reparto, no se aparta nada', pg_temp.reparto() = '{}', pg_temp.reparto()::text);

  -- 1. La producción del reparto: 5 de 4 gr y 4 de 10 gr de BZ, 3 de 4 gr de una variedad, y una que no está en el catálogo.
  perform motor.crear_tarea_condicionada(j, 'reparto_pegado');
  select id into v_prod from public.tareas where jornada_id = j and clave = 'produccion_reparto';
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad, orden_sugerido)
  values (v_prod, 'referencia_produccion', 'reparto', 'Prueba64 BZ', '4 gr', 5, 1),
         (v_prod, 'referencia_produccion', 'reparto', 'Prueba64 BZ', '10 gr', 4, 2),
         (v_prod, 'referencia_produccion', 'reparto', 'Prueba64 Garlic', '4 gr', 3, 3),
         (v_prod, 'referencia_produccion', 'reparto', 'Prueba64 Nada', '4 gr', 9, 4);
  perform pg_temp.comprobar('Lo que necesita el reparto sin hacer, por producto: BZ 5 × 4 + 4 × 10 = 60 g; Garlic 12 g',
    pg_temp.reparto() = '{"Prueba64 BZ": 60, "Prueba64 Garlic": 12}', pg_temp.reparto()::text);
  perform pg_temp.comprobar('El servidor lo recibe con el stock de la app (granel_reparto)',
    public.servidor_stock_app(pg_temp.a('09:30')) -> 'granel_reparto'
      = '[{"gramos": 60, "producto": "Prueba64 BZ"}, {"gramos": 12, "producto": "Prueba64 Garlic"}]',
    (public.servidor_stock_app(pg_temp.a('09:30')) -> 'granel_reparto')::text);
  perform pg_temp.comprobar('Al día siguiente ya no se aparta', (select count(*) = 0 from motor.granel_reparto_pendiente(motor.en_local('2027-02-11', '09:30'))));

  -- 2. A medias se aparta entera (el granel se resta al terminarla); hecha, ya no.
  update public.tarea_elementos set estado = 'en_curso', cantidad_hecha = 2 where tarea_id = v_prod and formato = '10 gr';
  perform pg_temp.comprobar('Una referencia a medias se aparta entera', pg_temp.reparto() ->> 'Prueba64 BZ' = '60', pg_temp.reparto()::text);
  update public.tarea_elementos set estado = 'hecho', cantidad_hecha = 4, terminado_en = pg_temp.a('09:20')
   where tarea_id = v_prod and formato = '10 gr';
  perform pg_temp.comprobar('Hecha, ya no se aparta (su granel ya está restado)', pg_temp.reparto() ->> 'Prueba64 BZ' = '20', pg_temp.reparto()::text);
  update public.tareas set estado = 'hecha' where id = v_prod;
  perform pg_temp.comprobar('Con la producción del reparto terminada, nada', pg_temp.reparto() = '{}', pg_temp.reparto()::text);

  -- 3. El aviso: sin granel, como siempre; con poco, con lo que falta. Uno por producto y día.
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

  update public.tareas set estado = 'hecha' where jornada_id = j and clave = 'avisa_falta:PRUEBA64GARLIC';
  perform public.servidor_guardar_stock(op, j, 'tarde', null, '[]',
    '[{"producto": "Prueba64 Garlic", "texto": "granel de Prueba64 Garlic (unos 8 g)"}, {"producto": "Prueba64 BZ", "texto": "granel de Prueba64 BZ (unos 40 g)"}]',
    pg_temp.a('15:40'));
  perform pg_temp.comprobar('Por la tarde: el aviso sin empezar se queda con lo último; el que ya se dio no se repite ni cambia',
    pg_temp.avisos(j) = 'Avisa a Administración: falta granel de Prueba64 BZ (unos 40 g) | Avisa a Administración: falta Prueba64 Garlic',
    pg_temp.avisos(j));

  -- 4. Con el ajuste apagado, nada.
  update public.configuracion set valor = 'false' where clave = 'stock_almacen_activo';
  perform pg_temp.comprobar('Con el stock de la app apagado, el servidor lee la hoja, como siempre',
    public.servidor_stock_app(pg_temp.a('09:30')) = '{"activo": false}');
end;
$$;

select pg_temp.comprobar('Permisos: las pantallas no pueden llamar a la función nueva ni a las del servidor',
  not exists (select 1 from unnest(array['motor.granel_reparto_pendiente(timestamptz)', 'public.servidor_stock_app(timestamptz)',
                                         'public.servidor_guardar_stock(uuid,uuid,text,uuid,jsonb,jsonb,timestamptz)']) f,
                            unnest(array['anon', 'authenticated']) q where has_function_privilege(q, f, 'execute')));

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
