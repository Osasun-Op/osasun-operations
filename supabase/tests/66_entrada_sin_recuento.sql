-- Prueba 66 · Una entrada cuenta en el stock al momento, también si el producto no se ha contado nunca (T-0032;
-- propietario, 29/12/2026). Datos inventados («Prueba66 …», 10/03/2027). Transacción deshecha al final.
begin;
create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$ select motor.en_local('2027-03-10', p_hora::time) $$;
create function pg_temp.prod(p text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = p $$;
create function pg_temp.fmt() returns uuid language sql as $$
  select f.id from public.catalogo_formatos f join public.catalogo_categorias c on c.id = f.categoria_id
   where c.nombre = 'Prueba66 Flor' and f.nombre = '4 gr' $$;
-- «contado/movimientos/esperado» de una línea, como la ve Administración en stock_almacen.
create function pg_temp.linea(p_producto text, p_tipo text, p_hora text) returns text language sql as $$
  select concat_ws('/', coalesce(l ->> 'contado', '-'), coalesce((l ->> 'movimientos')::numeric::int::text, '-'),
                   coalesce((l ->> 'esperado')::numeric::int::text, '-'))
    from (select motor.stock_almacen_de(pg_temp.a(p_hora)) as s) x
   cross join lateral jsonb_array_elements(x.s -> 'cajas' || (x.s -> 'gramos')) g
   cross join lateral jsonb_array_elements(g -> 'lineas') l
   where l ->> 'producto_id' = pg_temp.prod(p_producto)::text and l ->> 'tipo' = p_tipo $$;
create function pg_temp.entrada(p_producto text, p_tipo text, p_n numeric, p_hora text) returns jsonb language sql as $$
  select motor.anadir_entrada_almacen_de('00000000-0000-4000-a000-000000000002', gen_random_uuid(), p_tipo,
    pg_temp.prod(p_producto), case when p_tipo = 'produccion' then pg_temp.fmt() end, null, p_n, null, pg_temp.a(p_hora)) $$;

do $$
declare
  op uuid := '00000000-0000-4000-a000-000000000001';
  adm uuid := '00000000-0000-4000-a000-000000000002';
  v_cat uuid;
  j uuid;
  v_t uuid;
  v_rec uuid;
  r jsonb;
begin
  update public.configuracion set valor = 'true' where clave = 'stock_almacen_activo';
  perform motor.guardar_categoria_de(adm, null, 'Prueba66 Flor', null, null);
  select id into v_cat from public.catalogo_categorias where nombre = 'Prueba66 Flor';
  perform motor.guardar_formato_de(adm, null, v_cat, '4 gr', 10, null, null, null);
  perform motor.guardar_producto_de(adm, null, v_cat, 'Prueba66 Contado', 'venta', jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt())), null, true);
  perform motor.guardar_producto_de(adm, null, v_cat, 'Prueba66 Nuevo', 'venta', jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt())), null, true);
  j := motor.generar_jornada(op, '2027-03-10');
  -- El recuento de las 08:00, con el otro producto; el nuevo no se ha contado nunca.
  insert into public.tareas (jornada_id, clave, origen, titulo, estado, disponible_desde, terminada_en)
  values (j, 'prueba66_recuento', 'plantilla', 'Recuento', 'hecha', pg_temp.a('08:00'), pg_temp.a('08:00')) returning id into v_t;
  insert into public.recuentos_almacen (tarea_id, jornada_id, fecha, persona_id, estado, cajas_id_cliente, cajas_en, gramos_en)
  values (v_t, j, '2027-03-10', op, 'cerrado', gen_random_uuid(), pg_temp.a('08:00'), pg_temp.a('08:00')) returning id into v_rec;
  insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, cantidad, contado_en)
  values (v_rec, 'granel', pg_temp.prod('Prueba66 Contado'), null, 300, pg_temp.a('08:00')),
         (v_rec, 'cajas', pg_temp.prod('Prueba66 Contado'), pg_temp.fmt(), 5, pg_temp.a('08:00'));

  perform pg_temp.comprobar('Sin recuento y sin entradas: vacío', pg_temp.linea('Prueba66 Nuevo', 'granel', '08:30') = '-/-/-'
    and pg_temp.linea('Prueba66 Nuevo', 'cajas', '08:30') = '-/-/-', pg_temp.linea('Prueba66 Nuevo', 'granel', '08:30'));
  perform pg_temp.entrada('Prueba66 Nuevo', 'granel', 1000, '09:00');
  perform pg_temp.comprobar('Entrada de 1000 g sin recuento: 1000 g al momento',
    pg_temp.linea('Prueba66 Nuevo', 'granel', '09:00') = '-/1000/1000', pg_temp.linea('Prueba66 Nuevo', 'granel', '09:00'));
  perform pg_temp.comprobar('Antes de la entrada, vacío; sus cajas, también',
    pg_temp.linea('Prueba66 Nuevo', 'granel', '08:59') = '-/-/-' and pg_temp.linea('Prueba66 Nuevo', 'cajas', '09:00') = '-/-/-');
  perform pg_temp.entrada('Prueba66 Nuevo', 'granel', 200, '09:10');
  perform pg_temp.entrada('Prueba66 Nuevo', 'produccion', 10, '09:20');
  perform pg_temp.comprobar('Otra de 200 g y 10 cajas de 4 gr: 1160 g y 10 cajas',
    pg_temp.linea('Prueba66 Nuevo', 'granel', '09:20') = '-/1160/1160' and pg_temp.linea('Prueba66 Nuevo', 'cajas', '09:20') = '-/10/10',
    concat_ws(' ', pg_temp.linea('Prueba66 Nuevo', 'granel', '09:20'), pg_temp.linea('Prueba66 Nuevo', 'cajas', '09:20')));
  insert into public.tareas (jornada_id, clave, origen, titulo, estado, disponible_desde, terminada_en)
  values (j, 'pedido_nacex:prueba66', 'plantilla', 'Nacex', 'hecha', pg_temp.a('09:30'), pg_temp.a('09:40')) returning id into v_t;
  insert into public.tarea_elementos (tarea_id, tipo, producto, formato, cantidad, cantidad_hecha, estado, terminado_en)
  values (v_t, 'referencia_produccion', 'Prueba66 Nuevo', '4 gr', 3, 3, 'pendiente', null);
  perform pg_temp.comprobar('Salen 3 cajas: quedan 7', pg_temp.linea('Prueba66 Nuevo', 'cajas', '09:40') = '-/7/7',
    pg_temp.linea('Prueba66 Nuevo', 'cajas', '09:40'));
  select x into r from jsonb_array_elements(motor.almacen_ahora_de(op, pg_temp.a('09:40')) -> 'referencias') x
   where x ->> 'producto' = 'Prueba66 Nuevo';
  perform pg_temp.comprobar('El almacén ahora dice lo mismo: 0 contadas, 10 hechas, 3 salidas, 7 ahora',
    (r ->> 'hoja')::int = 0 and (r ->> 'producido')::int = 10 and (r ->> 'salido')::int = 3 and (r ->> 'ahora')::int = 7, r::text);
  perform pg_temp.comprobar('El próximo recuento la sigue pidiendo',
    (select count(*) from motor.stock_almacen_esperado(pg_temp.a('09:40')) s
      where s.producto_id = pg_temp.prod('Prueba66 Nuevo') and s.movida and s.contado_en is null) = 2);

  -- El que ya se había contado, como siempre.
  perform pg_temp.entrada('Prueba66 Contado', 'granel', 100, '09:00');
  perform pg_temp.comprobar('El que ya estaba contado, como antes: 300 + 100 = 400',
    pg_temp.linea('Prueba66 Contado', 'granel', '09:40') = '300.00/100/400' and pg_temp.linea('Prueba66 Contado', 'cajas', '09:40') = '5.00/0/5',
    pg_temp.linea('Prueba66 Contado', 'granel', '09:40'));

  -- Cuando se cuenta, manda lo contado.
  insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, cantidad, contado_en)
  values (v_rec, 'granel', pg_temp.prod('Prueba66 Nuevo'), null, 1155, pg_temp.a('12:45'));
  perform pg_temp.entrada('Prueba66 Nuevo', 'granel', 50, '13:00');
  perform pg_temp.comprobar('Contado a las 12:45 (1155 g) y otra entrada de 50: 1205, sin sumar otra vez las de antes',
    pg_temp.linea('Prueba66 Nuevo', 'granel', '13:00') = '1155.00/50/1205', pg_temp.linea('Prueba66 Nuevo', 'granel', '13:00'));
end;
$$;
select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
