-- Prueba 58 · El servidor con el stock del almacén de la app (T-0024 · parte B; propietario y coordinador, 22/12/2026).
-- Con el operario de pruebas el miércoles 23/12/2026 y un catálogo de prueba propio («Prueba58 …»). No depende de lo
-- que haya en el catálogo: solo se comprueban las líneas propias.
--   - con el ajuste stock_almacen_activo en false (como está): servidor_stock_app da { activo: false } (el servidor lee
--     la hoja), almacén ahora y el «coge / haz» salen de la hoja y la producción a mano da NO_AUTORIZADO;
--   - los nombres de la hoja con gramos («T BALLS / GELATO DRY»: 2g a un producto, 4g a otro);
--   - con el ajuste en true: la producción a mano (suma cajas y resta granel), servidor_stock_app (productos con el
--     stock del almacén y de las tiendas, consumo de 4 semanas, lo que hay en total y la necesidad de R4 en gramos,
--     materias primas con su necesidad, las líneas del +35 % y las exclusiones con los nombres del catálogo), almacén
--     ahora, lo que va de camino a las tiendas y el contador del +35 % como la hoja (dudas del PR #64) y el «coge / haz» de un pedido con el stock de la app;
--   - permisos.
-- Transacción deshecha.

begin;
-- Aísla la prueba de las jornadas reales del operario de pruebas. Se deshace al final.
update public.tareas set estado = 'hecha'
 where estado in ('pendiente', 'en_curso', 'bloqueada')
   and jornada_id in (select id from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001');
-- Lo real de después de las 00:00 del 23/12 queda a esa hora, antes del recuento de la prueba.
update public.tarea_elementos set terminado_en = motor.en_local('2026-12-23', '00:00')
 where terminado_en > motor.en_local('2026-12-23', '00:00');
update public.tareas set terminada_en = motor.en_local('2026-12-23', '00:00')
 where terminada_en > motor.en_local('2026-12-23', '00:00');

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.como(p_persona uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_persona, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end;
$$;
create function pg_temp.op() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000001'::uuid $$;
create function pg_temp.adm() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000002'::uuid $$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$
  select motor.en_local('2026-12-23'::date, p_hora::time) $$;
create function pg_temp.codigo(j jsonb) returns text language sql as $$ select j #>> '{error,codigo}' $$;
create function pg_temp.mensaje(j jsonb) returns text language sql as $$ select j #>> '{error,mensaje}' $$;
create function pg_temp.cat(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_categorias where nombre = p_nombre $$;
create function pg_temp.fmt(p_categoria text, p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_formatos where categoria_id = pg_temp.cat(p_categoria) and nombre = p_nombre $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.mp(p_nombre text) returns uuid language sql as $$
  select id from public.materias_primas where nombre = p_nombre $$;
create function pg_temp.tarea(p_clave text) returns uuid language sql as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = pg_temp.op() and j.fecha = '2026-12-23' and t.clave = p_clave $$;
create function pg_temp.activar(p_valor boolean) returns void language sql as $$
  update public.configuracion set valor = to_jsonb(p_valor)
   where clave = 'stock_almacen_activo' and centro_id in (select id from public.centros_trabajo where tipo = 'almacen') $$;
create function pg_temp.id(p_n text) returns uuid language sql as $$
  select ('00000000-0000-4000-c058-' || lpad(p_n, 12, '0'))::uuid $$;
create function pg_temp.tienda() returns uuid language sql as $$
  select id from public.centros_trabajo where tipo = 'tienda' order by codigo limit 1 $$;
create function pg_temp.esperado(p_tipo text, p_texto text, p_hora text) returns numeric language sql as $$
  select s.esperado from motor.stock_almacen_esperado(pg_temp.a(p_hora)) s
   where s.tipo = p_tipo and motor.lineas_texto(s.tipo, s.producto_id, s.formato_id, s.materia_prima_id) = p_texto $$;
create function pg_temp.entrada(p_id text, p_tipo text, p_producto uuid, p_formato uuid, p_cantidad numeric, p_hora text)
returns jsonb language sql as $$
  select motor.anadir_entrada_almacen_de(pg_temp.op(), pg_temp.id(p_id), p_tipo, p_producto, p_formato, null, p_cantidad,
                                         null, pg_temp.a(p_hora)) $$;
-- Un producto de servidor_stock_app por su nombre.
create function pg_temp.producto(j jsonb, p_nombre text) returns jsonb language sql as $$
  select x from jsonb_array_elements(j -> 'productos') x where x ->> 'nombre' = p_nombre $$;
create function pg_temp.formato(j jsonb, p_nombre text, p_formato text) returns jsonb language sql as $$
  select f from jsonb_array_elements(pg_temp.producto(j, p_nombre) -> 'formatos') f where f ->> 'formato' = p_formato $$;
-- La referencia de una tarea de pedido: el cálculo del «coge / haz».
create function pg_temp.calculo(p_producto text) returns jsonb language sql as $$
  select e.calculo from public.tarea_elementos e where e.tarea_id = pg_temp.tarea('pedido_nacex:prueba58') and e.producto = p_producto $$;

select motor.generar_jornada(pg_temp.op(), '2026-12-23') is not null as jornada;

-- ---------------------------------------------------------------------------
-- 0. El catálogo de la prueba
-- ---------------------------------------------------------------------------
do $$
begin
  perform motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba58 Hash', null, null);
  perform motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba58 Flor', null, null);
  perform motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba58 Unidad', null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Hash'), '2 gr', 10, null, null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Hash'), '4 gr', 20, null, null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Flor'), '4 gr', 10, null, null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Unidad'), 'unidad', 10, null, null, null);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Hash'), 'Prueba58 Hash Uno', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba58 Hash', '2 gr')),
                      jsonb_build_object('formato_id', pg_temp.fmt('Prueba58 Hash', '4 gr'))), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Hash'), 'Prueba58 Hash Dos', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba58 Hash', '4 gr'))), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Flor'), 'Prueba58 Flor A', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba58 Flor', '4 gr'))), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Flor'), 'Prueba58 Flor B', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba58 Flor', '4 gr'))), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba58 Unidad'), 'Prueba58 Crema', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba58 Unidad', 'unidad'))), null, false);
  perform motor.guardar_materia_prima_de(pg_temp.adm(), null, 'Prueba58 MP', null, null);
  update public.catalogo_categorias set se_fabrica_con_materias_primas = true where nombre = 'Prueba58 Hash';
  -- T-0032: lo dice cada producto (la categoría, solo para los nuevos).
  update public.catalogo_productos set se_fabrica_con_materias_primas = true where categoria_id = pg_temp.cat('Prueba58 Hash');
  update public.catalogo_categorias set se_produce_por_categoria = true where nombre = 'Prueba58 Flor';
  -- Las exclusiones del +35 %, con nombres de la hoja: uno que va a un producto (por nombres_hoja) y una categoría.
  update public.configuracion set valor = '[{"producto": "PRUEBA58 EXCL", "formato": "4g", "motivo": "Excluido"},
                                            {"producto": "Prueba58 Flor", "formato": "", "motivo": "Por categoría"}]'
   where clave = 'stock_excluidos' and centro_id is null;
  -- Una tarea de recuento de la prueba (el recuento se guarda directamente: lo de la app se prueba en la 56 y la 57).
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, estado, disponible_desde, orden)
  select j.id, 'prueba58_recuento', 'administracion', 'Recuento de prueba', 'recuento', false, 'hecha', pg_temp.a('08:00'), 990
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = '2026-12-23';
  perform pg_temp.comprobar('Preparación: el catálogo de la prueba y la jornada del 23/12',
    pg_temp.prod('Prueba58 Hash Uno') is not null and pg_temp.prod('Prueba58 Crema') is not null
    and pg_temp.mp('Prueba58 MP') is not null and pg_temp.tarea('prueba58_recuento') is not null);
end $$;

-- ---------------------------------------------------------------------------
-- 1. Con el ajuste en false, como hoy
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  perform pg_temp.activar(false);
  perform pg_temp.comprobar('Ajuste en false: servidor_stock_app → { activo: false } (el servidor lee la hoja)',
    public.servidor_stock_app(pg_temp.a('11:00')) = '{"activo": false}'::jsonb);
  perform pg_temp.comprobar('Ajuste en false: almacén ahora sale de la hoja',
    motor.almacen_ahora_de(pg_temp.op(), pg_temp.a('11:00')) ->> 'origen' = 'hoja');
  r := pg_temp.entrada('1', 'produccion', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '2 gr'), 3, '09:00');
  perform pg_temp.comprobar('Ajuste en false: la producción a mano → NO_AUTORIZADO', pg_temp.codigo(r) = 'NO_AUTORIZADO', r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 2. Nombres de la hoja con gramos (no dependen del ajuste)
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  r := motor.guardar_nombre_hoja_de(pg_temp.adm(), 'PRUEBA58 BOLAS / DRY', pg_temp.prod('Prueba58 Hash Uno'), null, 2, pg_temp.a('07:00'));
  r := motor.guardar_nombre_hoja_de(pg_temp.adm(), 'PRUEBA58 BOLAS / DRY', pg_temp.prod('Prueba58 Hash Dos'), null, null, pg_temp.a('07:00'));
  r := motor.guardar_nombre_hoja_de(pg_temp.adm(), 'PRUEBA58 EXCL', pg_temp.prod('Prueba58 Hash Dos'), null, null, pg_temp.a('07:00'));
  perform pg_temp.comprobar('Un nombre con 2 g va a un producto y sin gramos a otro: los dos en la lista, con sus gramos',
    (select count(*) from jsonb_array_elements(r -> 'nombres') n where n ->> 'texto' = 'PRUEBA58 BOLAS / DRY') = 2
    and exists (select 1 from jsonb_array_elements(r -> 'nombres') n
                 where n ->> 'texto' = 'PRUEBA58 BOLAS / DRY' and (n ->> 'gramos')::numeric = 2 and n ->> 'producto' = 'Prueba58 Hash Uno'),
    r::text);
  perform pg_temp.comprobar('«PRUEBA58 BOLAS / DRY» 2g → Hash Uno 2 gr; 4g → Hash Dos 4 gr (el de sin gramos)',
    (select x.producto_id = pg_temp.prod('Prueba58 Hash Uno') and x.formato_id = pg_temp.fmt('Prueba58 Hash', '2 gr')
       from motor.producto_hoja('PRUEBA58 BOLAS / DRY', '2g') x)
    and (select x.producto_id = pg_temp.prod('Prueba58 Hash Dos') and x.formato_id = pg_temp.fmt('Prueba58 Hash', '4 gr')
           from motor.producto_hoja('Prueba58 bolas/dry', '4g') x));
  r := motor.guardar_nombre_hoja_de(pg_temp.adm(), 'PRUEBA58 BOLAS / DRY', null, null, 2, pg_temp.a('07:00'));
  perform pg_temp.comprobar('Quitar el de 2 g deja el de sin gramos: 2g → Hash Dos',
    (select count(*) from jsonb_array_elements(r -> 'nombres') n where n ->> 'texto' = 'PRUEBA58 BOLAS / DRY') = 1
    and (select x.producto_id = pg_temp.prod('Prueba58 Hash Dos') from motor.producto_hoja('PRUEBA58 BOLAS / DRY', '2g') x));
  r := motor.guardar_nombre_hoja_de(pg_temp.adm(), 'PRUEBA58 X', pg_temp.prod('Prueba58 Hash Dos'), null, 0, pg_temp.a('07:00'));
  perform pg_temp.comprobar('Gramos 0 → «Los gramos tienen que ser más de 0…»',
    pg_temp.mensaje(r) = 'Los gramos tienen que ser más de 0, con dos decimales como mucho.', r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 3. Con el ajuste en true: el recuento de partida y la producción a mano
-- ---------------------------------------------------------------------------
do $$
declare
  v_rec uuid;
  r jsonb;
begin
  perform pg_temp.activar(true);
  -- Una fabricación de hash del 15/12 (antes del recuento: no cambia el stock, cuenta en la necesidad de la materia prima).
  insert into public.entradas_almacen (id, id_cliente, tipo, producto_id, cantidad, persona_id, registrada_en)
  values (pg_temp.id('900'), pg_temp.id('901'), 'granel', pg_temp.prod('Prueba58 Hash Uno'), 80, pg_temp.op(),
          motor.en_local('2026-12-15', '10:00'));
  insert into public.entrada_almacen_consumos (entrada_id, materia_prima_id, gramos)
  values (pg_temp.id('900'), pg_temp.mp('Prueba58 MP'), 100);
  -- El recuento de las 08:00.
  insert into public.recuentos_almacen (tarea_id, jornada_id, fecha, persona_id, estado, cajas_id_cliente, cajas_en,
                                        gramos_id_cliente, gramos_en, completo)
  select t.id, t.jornada_id, '2026-12-23', pg_temp.op(), 'cerrado', pg_temp.id('10'), pg_temp.a('08:00'), pg_temp.id('11'),
         pg_temp.a('08:00'), true
    from public.tareas t where t.id = pg_temp.tarea('prueba58_recuento')
  returning id into v_rec;
  insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, materia_prima_id, cantidad, contado_en)
  values (v_rec, 'cajas', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '2 gr'), null, 0, pg_temp.a('08:00')),
         (v_rec, 'cajas', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), null, 11, pg_temp.a('08:00')),
         (v_rec, 'cajas', pg_temp.prod('Prueba58 Hash Dos'), pg_temp.fmt('Prueba58 Hash', '4 gr'), null, 0, pg_temp.a('08:00')),
         (v_rec, 'cajas', pg_temp.prod('Prueba58 Flor A'), pg_temp.fmt('Prueba58 Flor', '4 gr'), null, 0, pg_temp.a('08:00')),
         (v_rec, 'cajas', pg_temp.prod('Prueba58 Flor B'), pg_temp.fmt('Prueba58 Flor', '4 gr'), null, 0, pg_temp.a('08:00')),
         (v_rec, 'cajas', pg_temp.prod('Prueba58 Crema'), pg_temp.fmt('Prueba58 Unidad', 'unidad'), null, 5, pg_temp.a('08:00')),
         (v_rec, 'granel', pg_temp.prod('Prueba58 Hash Uno'), null, null, 100, pg_temp.a('08:00')),
         (v_rec, 'granel', pg_temp.prod('Prueba58 Hash Dos'), null, null, 0, pg_temp.a('08:00')),
         (v_rec, 'granel', pg_temp.prod('Prueba58 Flor A'), null, null, 300, pg_temp.a('08:00')),
         (v_rec, 'granel', pg_temp.prod('Prueba58 Flor B'), null, null, 0, pg_temp.a('08:00')),
         (v_rec, 'materia_prima', null, null, pg_temp.mp('Prueba58 MP'), 400, pg_temp.a('08:00'));

  r := motor.opciones_entrada_almacen_de();
  perform pg_temp.comprobar('«Añadir entrada»: la producción a mano ofrece los formatos con gramos (no lo que va por unidad)',
    exists (select 1 from jsonb_array_elements(r -> 'produccion') x
             where x ->> 'texto' = 'Prueba58 Hash Uno 2 gr' and (x ->> 'gramos')::numeric = 2)
    and not exists (select 1 from jsonb_array_elements(r -> 'produccion') x where x ->> 'texto' like 'Prueba58 Crema%'), r::text);
  r := pg_temp.entrada('20', 'produccion', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '2 gr'), 3, '09:00');
  perform pg_temp.comprobar('Producción a mano: 3 cajas de Hash Uno 2 gr, con su texto',
    r #>> '{entrada,tipo}' = 'produccion' and r #>> '{entrada,texto}' = 'Prueba58 Hash Uno 2 gr'
    and (r #>> '{entrada,cantidad}')::numeric = 3 and r ->> 'ya_guardada' = 'false', r::text);
  perform pg_temp.comprobar('… suma 3 cajas (0 → 3) y resta 6 g de granel (100 → 94), desde las 09:00',
    pg_temp.esperado('cajas', 'Prueba58 Hash Uno 2 gr', '08:59') = 0 and pg_temp.esperado('cajas', 'Prueba58 Hash Uno 2 gr', '09:00') = 3
    and pg_temp.esperado('granel', 'Prueba58 Hash Uno', '09:00') = 94);
  r := pg_temp.entrada('20', 'produccion', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '2 gr'), 3, '09:05');
  perform pg_temp.comprobar('… reintento con el mismo id_cliente: lo mismo, sin sumar otra vez',
    r ->> 'ya_guardada' = 'true' and pg_temp.esperado('cajas', 'Prueba58 Hash Uno 2 gr', '09:10') = 3, r::text);
  r := jsonb_build_array(
    pg_temp.entrada('21', 'produccion', pg_temp.prod('Prueba58 Crema'), pg_temp.fmt('Prueba58 Unidad', 'unidad'), 1, '09:00'),
    pg_temp.entrada('22', 'produccion', pg_temp.prod('Prueba58 Hash Uno'), null, 1, '09:00'));
  perform pg_temp.comprobar('Producción a mano de lo que va por unidad o sin formato → «Elige un producto y un formato que se produzcan.»',
    (select bool_and(pg_temp.mensaje(x) = 'Elige un producto y un formato que se produzcan.') from jsonb_array_elements(r) x), r::text);
  r := pg_temp.entrada('23', 'produccion', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), 1.5, '09:00');
  perform pg_temp.comprobar('Producción a mano de 1,5 cajas → «Las cajas van de 1 a 9999.»',
    pg_temp.mensaje(r) = 'Las cajas van de 1 a 9999.', r::text);
  r := pg_temp.entrada('24', 'nada', pg_temp.prod('Prueba58 Hash Uno'), null, 1, '09:00');
  perform pg_temp.comprobar('Un tipo que no existe → el mensaje con los cuatro tipos',
    pg_temp.mensaje(r) = 'La entrada es de «granel», «unidades», «materia_prima» o «produccion».', r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 4. Lo que da el servidor: servidor_stock_app
-- ---------------------------------------------------------------------------
do $$
declare
  v_ventas uuid;
  j jsonb;
begin
  -- Una tienda: 20 cajas de Hash Uno 4 gr contadas; vendidas 8 el 10/12 (en las 4 semanas: del 25/11 al 22/12), 10 el
  -- 20/11 (antes) y 1 hoy (no cuenta: hasta ayer). Una venta anulada de 5 el 12/12 no cuenta. Le queda 1.
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo)
  values (pg_temp.tienda(), '2026-11-15', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), 20, 'recuento'),
         (pg_temp.tienda(), '2026-12-10', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), -8, 'venta'),
         (pg_temp.tienda(), '2026-11-20', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), -10, 'venta'),
         (pg_temp.tienda(), '2026-12-23', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), -1, 'venta');
  insert into public.ventas (centro_id, fecha, vendida_en, forma_pago, total, estado, anulada_en)
  values (pg_temp.tienda(), '2026-12-12', motor.en_local('2026-12-12', '12:00'), 'efectivo', 50, 'anulada',
          motor.en_local('2026-12-12', '12:30'))
  returning id into v_ventas;
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id)
  values (pg_temp.tienda(), '2026-12-12', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), -5, 'venta', v_ventas),
         (pg_temp.tienda(), '2026-12-12', pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), 5, 'anulacion', v_ventas);

  j := public.servidor_stock_app(pg_temp.a('11:00'));
  perform pg_temp.comprobar('Ajuste en true: servidor_stock_app con activo, la hora y las cinco partes',
    j ->> 'activo' = 'true' and j ? 'a_las' and j ? 'productos' and j ? 'materias_primas' and j ? 'conteo' and j ? 'excluidos',
    left(j::text, 400));
  perform pg_temp.comprobar('Hash Uno: el granel de la app (94) y sus dos formatos con las cajas del almacén (3 y 11) y sus gramos',
    (pg_temp.producto(j, 'Prueba58 Hash Uno') ->> 'granel')::numeric = 94
    and pg_temp.producto(j, 'Prueba58 Hash Uno') ->> 'categoria' = 'Prueba58 Hash'
    and (pg_temp.formato(j, 'Prueba58 Hash Uno', '2 gr') ->> 'almacen')::numeric = 3
    and (pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr') ->> 'almacen')::numeric = 11
    and (pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr') ->> 'gramos')::numeric = 4,
    pg_temp.producto(j, 'Prueba58 Hash Uno')::text);
  perform pg_temp.comprobar('… las cajas de cada tienda por su código (1 en la de la prueba) y el consumo de 4 semanas (8 ÷ 4 = 2)',
    (pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr') -> 'tiendas' ->> (select codigo from public.centros_trabajo where id = pg_temp.tienda()))::int = 1
    and (pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr') ->> 'consumo')::numeric = 2
    and (pg_temp.formato(j, 'Prueba58 Hash Uno', '2 gr') ->> 'consumo')::numeric = 0,
    pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr')::text);
  perform pg_temp.comprobar('… R4 en gramos: total = 94 + 3 × 2 + (11 + 1) × 4 = 148; necesidad = 2 × 4 = 8',
    (pg_temp.producto(j, 'Prueba58 Hash Uno') ->> 'total')::numeric = 148
    and (pg_temp.producto(j, 'Prueba58 Hash Uno') ->> 'necesidad')::numeric = 8, pg_temp.producto(j, 'Prueba58 Hash Uno')::text);
  perform pg_temp.comprobar('La crema (no se pesa): sin granel; su formato «unidad» sin gramos, 5 en el almacén; total 5',
    pg_temp.producto(j, 'Prueba58 Crema') -> 'granel' = 'null'::jsonb
    and pg_temp.formato(j, 'Prueba58 Crema', 'unidad') -> 'gramos' = 'null'::jsonb
    and (pg_temp.formato(j, 'Prueba58 Crema', 'unidad') ->> 'almacen')::numeric = 5
    and (pg_temp.producto(j, 'Prueba58 Crema') ->> 'total')::numeric = 5, pg_temp.producto(j, 'Prueba58 Crema')::text);
  perform pg_temp.comprobar('La materia prima: 400 g y la necesidad = lo usado al fabricar en 4 semanas ÷ 4 (100 ÷ 4 = 25)',
    exists (select 1 from jsonb_array_elements(j -> 'materias_primas') m
             where m ->> 'nombre' = 'Prueba58 MP' and (m ->> 'gramos')::numeric = 400 and (m ->> 'necesidad')::numeric = 25),
    (j -> 'materias_primas')::text);
  perform pg_temp.comprobar('Las líneas del +35 %: Hash Uno 4 gr (11 cajas, consumo 2) y la categoría Flor con sus dos variedades',
    exists (select 1 from jsonb_array_elements(j -> 'conteo') c
             where c ->> 'producto' = 'Prueba58 Hash Uno' and c ->> 'formato' = '4 gr'
               and (c ->> 'cajas')::numeric = 11 and (c ->> 'consumo')::numeric = 2)
    and exists (select 1 from jsonb_array_elements(j -> 'conteo') c
                 where c ->> 'producto' = 'Prueba58 Flor' and (c ->> 'por_categoria')::boolean
                   and jsonb_array_length(c -> 'variedades') = 2),
    (select jsonb_agg(c) from jsonb_array_elements(j -> 'conteo') c where c ->> 'producto' like 'Prueba58%')::text);
  -- R3 como la hoja (propietario, 22/12/2026): contador = almacén + tiendas + en camino − una semana de ventas.
  perform pg_temp.comprobar('El contador del +35 % como la hoja: Hash Uno 4 gr, 11 + 1 en la tienda = 12, menos 2 a la semana → +10; Flor, 0',
    exists (select 1 from jsonb_array_elements(j -> 'conteo') c
             where c ->> 'producto' = 'Prueba58 Hash Uno' and c ->> 'formato' = '4 gr'
               and (c ->> 'total')::numeric = 12 and (c ->> 'contador')::numeric = 10)
    and exists (select 1 from jsonb_array_elements(j -> 'conteo') c
                 where c ->> 'producto' = 'Prueba58 Flor' and (c ->> 'total')::numeric = 0 and (c ->> 'contador')::numeric = 0),
    (select jsonb_agg(c) from jsonb_array_elements(j -> 'conteo') c where c ->> 'producto' like 'Prueba58%')::text);
  perform pg_temp.comprobar('Las exclusiones con los nombres del catálogo: «PRUEBA58 EXCL» 4g → Hash Dos 4 gr; la categoría Flor → sus productos, con y sin formato',
    j -> 'excluidos' @> '[{"producto": "Prueba58 Hash Dos", "formato": "4 gr", "motivo": "Excluido"},
                          {"producto": "Prueba58 Flor A", "formato": "", "motivo": "Por categoría"},
                          {"producto": "Prueba58 Flor B", "formato": "4 gr", "motivo": "Por categoría"}]'::jsonb
    and not (j -> 'excluidos' @> '[{"producto": "Prueba58 Hash Uno"}]'::jsonb), (j -> 'excluidos')::text);
end $$;

-- ---------------------------------------------------------------------------
-- 5. Almacén ahora y el «coge / haz» con el stock de la app
-- ---------------------------------------------------------------------------
do $$
declare
  v_bolsas uuid;
  v_tarea uuid;
  j jsonb;
begin
  -- Las bolsas de las 10:00: 2 cajas de Hash Uno 4 gr (con el nombre de la hoja).
  v_bolsas := pg_temp.tarea('bolsas');
  if v_bolsas is null then
    insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, orden)
    select t.jornada_id, 'bolsas', 'evento', 'Bolsas', false, 'pendiente', pg_temp.a('09:30'), 997
      from public.tareas t where t.id = pg_temp.tarea('prueba58_recuento')
    returning id into v_bolsas;
  end if;
  insert into public.tarea_elementos (tarea_id, tipo, producto, formato, destino_id, cantidad, cantidad_hecha, estado)
  values (v_bolsas, 'caja_bolsa', 'PRUEBA58 HASH UNO', '4g', pg_temp.tienda(), 2, 2, 'hecho');
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a('10:00') where id = v_bolsas;

  j := motor.almacen_ahora_de(pg_temp.op(), pg_temp.a('11:00'));
  perform pg_temp.comprobar('Almacén ahora con la app: Hash Uno 2 gr (0 contadas, 3 producidas, ahora 3) y 4 gr (11, salen 2, ahora 9)',
    j ->> 'origen' = 'app'
    and j -> 'referencias' @> '[{"producto": "Prueba58 Hash Uno", "formato": "2 gr", "hoja": 0, "producido": 3, "salido": 0, "ahora": 3},
                                {"producto": "Prueba58 Hash Uno", "formato": "4 gr", "hoja": 11, "producido": 0, "salido": 2, "ahora": 9}]'::jsonb
    and (j ->> 'recuento_en')::timestamptz = pg_temp.a('08:00'),
    j::text);

  -- Lo que va de camino (duda 3 del PR #64): las 2 cajas de las bolsas no están en el almacén ni (sin recontar) en la
  -- tienda; cuentan en R4: el total sigue en 148 (almacén 9 + tienda 1 + en camino 2).
  j := public.servidor_stock_app(pg_temp.a('11:00'));
  perform pg_temp.comprobar('R4 con lo que va de camino: Hash Uno 4 gr, 2 en camino a la tienda; el total no cambia al mandarlas (148)',
    (pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr') ->> 'en_camino')::int = 2
    and (pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr') ->> 'almacen')::numeric = 9
    and (pg_temp.producto(j, 'Prueba58 Hash Uno') ->> 'total')::numeric = 148,
    pg_temp.producto(j, 'Prueba58 Hash Uno')::text);
  perform pg_temp.comprobar('… y en el contador del +35 %: 9 en el almacén + 1 en la tienda + 2 en camino − 2 → +10 (no cambia al mandarlas)',
    exists (select 1 from jsonb_array_elements(j -> 'conteo') c
             where c ->> 'producto' = 'Prueba58 Hash Uno' and c ->> 'formato' = '4 gr'
               and (c ->> 'cajas')::numeric = 9 and (c ->> 'total')::numeric = 12 and (c ->> 'contador')::numeric = 10),
    (select jsonb_agg(c) from jsonb_array_elements(j -> 'conteo') c where c ->> 'producto' = 'Prueba58 Hash Uno')::text);
  -- La tienda recuenta esa línea a las 10:30 (después de las bolsas): ya no va de camino.
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, orden)
  select t.jornada_id, 'prueba58_recuento_tienda', 'administracion', 'Recuento de tienda de prueba', false, 'hecha',
         pg_temp.a('10:00'), 995
    from public.tareas t where t.id = pg_temp.tarea('prueba58_recuento');
  with r as (
    insert into public.recuentos_tienda (centro_id, fecha, tarea_id, estado, vuelta1_id_cliente, vuelta1_en)
    values (pg_temp.tienda(), '2026-12-23', pg_temp.tarea('prueba58_recuento_tienda'), 'contado', pg_temp.id('40'), pg_temp.a('10:30'))
    returning id)
  insert into public.recuento_tienda_lineas (recuento_id, producto_id, formato_id, contadas1, esperadas1, diferencia, fijada_en)
  select r.id, pg_temp.prod('Prueba58 Hash Uno'), pg_temp.fmt('Prueba58 Hash', '4 gr'), 1, 1, 0, pg_temp.a('10:30') from r;
  j := public.servidor_stock_app(pg_temp.a('11:00'));
  perform pg_temp.comprobar('… recontada la línea en la tienda después de mandarlas: 0 en camino',
    (pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr') ->> 'en_camino')::int = 0,
    pg_temp.formato(j, 'Prueba58 Hash Uno', '4 gr')::text);

  -- Un pedido de Nacex: 12 de Hash Uno 4 gr (con el nombre del catálogo) y 1 de 2 gr (con el de la hoja).
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, orden)
  select t.jornada_id, 'pedido_nacex:prueba58', 'evento', 'Pedido de prueba', false, 'pendiente', pg_temp.a('11:00'), 996
    from public.tareas t where t.id = pg_temp.tarea('prueba58_recuento')
  returning id into v_tarea;
  insert into public.pedidos_cliente (id_cliente, cliente, entrega, datos_envio, lineas, fecha_objetivo, jornada_id, tarea_id,
                                      registrado_por, registrado_en)
  select pg_temp.id('30'), 'Cliente de prueba', 'nacex', 'Dirección de prueba',
         '[{"producto": "Prueba58 Hash Uno", "formato": "4 gr", "cantidad": 12}]', '2026-12-23', t.jornada_id, v_tarea,
         pg_temp.adm(), pg_temp.a('10:30')
    from public.tareas t where t.id = v_tarea;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad, orden_sugerido)
  values (v_tarea, 'referencia_produccion', 'pedido', 'Prueba58 Hash Uno', '4 gr', 12, 1),
         (v_tarea, 'referencia_produccion', 'pedido', 'PRUEBA58 HASH UNO', '2g', 1, 2);
  perform motor.calcular_pedido(v_tarea, pg_temp.a('11:00'));
  perform pg_temp.comprobar('«Coge / haz» con la app: de 4 gr hay 9 → coge 9 y haz 3; de 2 gr (nombre de la hoja) hay 3 → coge 1',
    (pg_temp.calculo('Prueba58 Hash Uno') ->> 'coge')::int = 9 and (pg_temp.calculo('Prueba58 Hash Uno') ->> 'haz')::int = 3
    and (pg_temp.calculo('Prueba58 Hash Uno') ->> 'en_almacen')::int = 9
    and (pg_temp.calculo('PRUEBA58 HASH UNO') ->> 'coge')::int = 1 and pg_temp.calculo('PRUEBA58 HASH UNO') ->> 'origen' = 'app',
    jsonb_build_array(pg_temp.calculo('Prueba58 Hash Uno'), pg_temp.calculo('PRUEBA58 HASH UNO'))::text);

  -- Las 3 que hace el propio pedido no cuentan para su cálculo: hechas a las 11:30 y recalculado, sigue coge 9 y haz 3.
  update public.tarea_elementos set estado = 'hecho', cantidad_hecha = 12, terminado_en = pg_temp.a('11:30')
   where tarea_id = v_tarea and producto = 'Prueba58 Hash Uno';
  perform motor.calcular_pedido(v_tarea, pg_temp.a('11:40'));
  perform pg_temp.comprobar('… lo que ha hecho el propio pedido no cambia su cálculo (recalculado: coge 9, haz 3)',
    (pg_temp.calculo('Prueba58 Hash Uno') ->> 'coge')::int = 9 and (pg_temp.calculo('Prueba58 Hash Uno') ->> 'haz')::int = 3,
    pg_temp.calculo('Prueba58 Hash Uno')::text);

  -- Con el ajuste en false, el mismo pedido se calcula con la hoja, como hoy.
  perform pg_temp.activar(false);
  perform motor.calcular_pedido(v_tarea, pg_temp.a('11:45'));
  perform pg_temp.comprobar('Ajuste en false: el «coge / haz» vuelve a la hoja (origen «hoja»)',
    pg_temp.calculo('Prueba58 Hash Uno') ->> 'origen' = 'hoja', pg_temp.calculo('Prueba58 Hash Uno')::text);
  perform pg_temp.activar(true);
end $$;

-- ---------------------------------------------------------------------------
-- 6. Permisos
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.comprobar('servidor_stock_app: solo el servidor (ni las pantallas ni nadie sin sesión)',
    has_function_privilege('service_role', 'public.servidor_stock_app(timestamptz,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public.servidor_stock_app(timestamptz,boolean)', 'execute')
    and not has_function_privilege('anon', 'public.servidor_stock_app(timestamptz,boolean)', 'execute'));
  perform pg_temp.comprobar('Las ayudas nuevas del motor no las llama nadie desde fuera',
    not has_function_privilege('authenticated', 'motor.datos_hoja_app(timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.clave_stock(text, text)', 'execute')
    and not has_function_privilege('authenticated', 'motor.en_camino_tiendas(timestamptz)', 'execute'));
end $$;

select pg_temp.como(pg_temp.op());
do $$
declare v jsonb;
begin
  v := public.guardar_nombre_hoja('PRUEBA58 Y', null, null, 2);
  perform pg_temp.comprobar('Operario: guardar un nombre de la hoja → NO_AUTORIZADO', pg_temp.codigo(v) = 'NO_AUTORIZADO', v::text);
  v := public.opciones_entrada_almacen();
  perform pg_temp.comprobar('Operario: «Añadir entrada» trae la producción a mano', v ? 'produccion', left(v::text, 300));
end $$;
reset role;

select pg_temp.como(pg_temp.adm());
do $$
declare v jsonb;
begin
  v := public.guardar_nombre_hoja('PRUEBA58 Y', pg_temp.prod('Prueba58 Hash Dos'), null, 2);
  perform pg_temp.comprobar('Administración: guardar un nombre de la hoja con gramos por la API',
    exists (select 1 from jsonb_array_elements(v -> 'nombres') n where n ->> 'texto' = 'PRUEBA58 Y' and (n ->> 'gramos')::numeric = 2),
    left(v::text, 300));
end $$;
reset role;

select n, prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
