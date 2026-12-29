-- Prueba 57 · Stock del almacén con movimientos (T-0024 · parte A; propietario, 22/12/2026).
-- T-0024 · parte B: guardar_nombre_hoja_de recibe también los gramos (null: para todos los formatos) y la entrada admite «produccion».
-- Con el operario de pruebas el martes 22/12/2026 y un catálogo de prueba propio (categorías, productos y materias
-- primas inventados). No depende de lo que haya en el catálogo: en los recuentos, las líneas que no son de la prueba
-- se mandan con su esperado (o 0) y solo se comprueban las propias.
--   - con el ajuste stock_almacen_activo en false (como está): las funciones nuevas dan NO_AUTORIZADO y las cajas de
--     una categoría se terminan como hoy;
--   - los nombres de las listas en el catálogo (por nombre, por los gramos del formato y con nombres_hoja);
--   - con el ajuste en true: cada movimiento (entradas de granel, de unidades y de materias primas; el hash que se
--     fabrica con materias primas; producir, que suma cajas y descuenta granel; las cajas de una categoría con sus
--     variedades; salidas en las bolsas y en un pedido de Nacex) y el stock esperado;
--   - el recuento de lo movido (entre semana) y el de todo (el viernes a las 12:45, por el ajuste), la segunda vuelta
--     (cajas distintas; gramos con más de 10 g o más de un 5 %) y la merma;
--   - los datos del +35 % de la app: la media de 4 semanas de lo que sale de las tiendas, las cajas y el granel;
--   - permisos.
-- Transacción deshecha.

begin;
-- Aísla la prueba de las jornadas reales del operario de pruebas. Se deshace al final.
update public.tareas set estado = 'hecha'
 where estado in ('pendiente', 'en_curso', 'bloqueada')
   and jornada_id in (select id from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001');
-- En el proyecto de pruebas puede haber trabajo real del mismo día (o de después): queda a las 00:00 del 22/12, antes
-- del primer recuento de la prueba, para que los movimientos de después sean solo los de la prueba.
update public.tarea_elementos set terminado_en = motor.en_local('2026-12-22', '00:00')
 where terminado_en > motor.en_local('2026-12-22', '00:00');
update public.tareas set terminada_en = motor.en_local('2026-12-22', '00:00')
 where terminada_en > motor.en_local('2026-12-22', '00:00');

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create temp table _v (k text primary key, v jsonb) on commit drop;
grant all on _r, _v to authenticated, anon;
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
  select motor.en_local('2026-12-22'::date, p_hora::time) $$;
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
   where j.persona_id = pg_temp.op() and j.fecha = '2026-12-22' and t.clave = p_clave $$;
-- Una sola tarea en curso por jornada: la que lo esté (según lo que quede pendiente, la producción) pasa a pendiente.
create function pg_temp.pausar() returns void language sql as $$
  update public.tareas set estado = 'pendiente'
   where estado = 'en_curso' and jornada_id = (select jornada_id from public.tareas where id = pg_temp.tarea('recuento_manana')) $$;
create function pg_temp.en_curso(p_clave text, p_hora text) returns void language sql as $$
  select pg_temp.pausar();
  update public.tareas set estado = 'en_curso', iniciada_en = pg_temp.a(p_hora) where id = pg_temp.tarea(p_clave) $$;
create function pg_temp.activar(p_valor boolean) returns void language sql as $$
  update public.configuracion set valor = to_jsonb(p_valor)
   where clave = 'stock_almacen_activo' and centro_id in (select id from public.centros_trabajo where tipo = 'almacen') $$;
create function pg_temp.id(p_n text) returns uuid language sql as $$
  select ('00000000-0000-4000-c057-' || lpad(p_n, 12, '0'))::uuid $$;
-- Una línea del stock esperado a una hora: (tipo, texto) → esperado.
create function pg_temp.esperado(p_tipo text, p_texto text, p_hora text) returns numeric language sql as $$
  select s.esperado from motor.stock_almacen_esperado(pg_temp.a(p_hora)) s
   where s.tipo = p_tipo and motor.lineas_texto(s.tipo, s.producto_id, s.formato_id, s.materia_prima_id) = p_texto $$;
-- Las líneas que pide una tarea de recuento (de la prueba): [texto, ...] por tipo, en orden alfabético.
create function pg_temp.pide(p_clave text, p_cajas boolean) returns jsonb language sql as $$
  select coalesce(jsonb_agg(x.texto order by x.texto), '[]')
    from (select motor.lineas_texto(l.tipo, l.producto_id, l.formato_id, l.materia_prima_id) as texto
            from motor.lineas_recuento_tarea(pg_temp.tarea(p_clave)) l where (l.tipo = 'cajas') = p_cajas) x
   where x.texto like 'Prueba %' $$;
-- Lo que se manda en una parte del recuento: lo que pide la tarea; las de la prueba con su cifra (p_cifras: {«texto»:
-- n}) y las demás con su esperado (o 0), para que cuadren.
create function pg_temp.lineas(p_clave text, p_cajas boolean, p_cifras jsonb, p_hora text) returns jsonb language sql as $$
  select coalesce(jsonb_agg(case when l.tipo = 'cajas'
                                 then jsonb_build_object('producto_id', l.producto_id, 'formato_id', l.formato_id,
                                                         'cajas', coalesce(p_cifras -> x.texto, to_jsonb(coalesce(s.esperado, 0)::int)))
                                 when l.tipo = 'granel'
                                 then jsonb_build_object('producto_id', l.producto_id,
                                                         'gramos', coalesce(p_cifras -> x.texto, to_jsonb(coalesce(s.esperado, 0))))
                                 else jsonb_build_object('materia_prima_id', l.materia_prima_id,
                                                         'gramos', coalesce(p_cifras -> x.texto, to_jsonb(coalesce(s.esperado, 0)))) end), '[]')
    from motor.lineas_recuento_tarea(pg_temp.tarea(p_clave)) l
    cross join lateral (select motor.lineas_texto(l.tipo, l.producto_id, l.formato_id, l.materia_prima_id) as texto) x
    left join motor.stock_almacen_esperado(pg_temp.a(p_hora)) s
      on s.tipo = l.tipo and s.producto_id is not distinct from l.producto_id and s.formato_id is not distinct from l.formato_id
     and s.materia_prima_id is not distinct from l.materia_prima_id
   where (l.tipo = 'cajas') = p_cajas $$;
create function pg_temp.guardar(p_id text, p_clave text, p_parte text, p_lineas jsonb, p_hora text) returns jsonb
language sql as $$
  select motor.guardar_recuento_almacen_de(pg_temp.op(), pg_temp.id(p_id), pg_temp.tarea(p_clave), p_parte, p_lineas,
                                           pg_temp.a(p_hora)) $$;
-- Las líneas de un grupo de la pantalla (de la prueba): [texto, ...].
create function pg_temp.textos(p_grupos jsonb) returns jsonb language sql as $$
  select coalesce(jsonb_agg(l ->> 'texto' order by l ->> 'texto'), '[]')
    from jsonb_array_elements(p_grupos) g, jsonb_array_elements(g -> 'lineas') l where l ->> 'texto' like 'Prueba %' $$;
create function pg_temp.sin_cifras(j jsonb) returns boolean language sql as $$
  select not jsonb_path_exists(j, '$.**.lineas[*] ? (exists(@.cajas) || exists(@.gramos))') $$;
create function pg_temp.entrada(p_id text, p_tipo text, p_producto uuid, p_formato uuid, p_mp uuid, p_cantidad numeric,
                                p_mps jsonb, p_hora text, p_persona uuid default null) returns jsonb language sql as $$
  select motor.anadir_entrada_almacen_de(coalesce(p_persona, pg_temp.op()), pg_temp.id(p_id), p_tipo, p_producto, p_formato,
                                         p_mp, p_cantidad, p_mps, pg_temp.a(p_hora)) $$;

select motor.generar_jornada(pg_temp.op(), '2026-12-22') is not null as jornada;
-- Si la jornada ya existía (en el proyecto de pruebas el mismo 22/12), el aislamiento de arriba ha cerrado sus tareas:
-- las de recuento vuelven a estar sin empezar.
update public.tareas set estado = 'pendiente', iniciada_en = null, terminada_en = null, resultado = null
 where id in (pg_temp.tarea('recuento_manana'), pg_temp.tarea('recuento_tarde'));

-- ---------------------------------------------------------------------------
-- 0. El catálogo de la prueba
-- ---------------------------------------------------------------------------
do $$
begin
  perform motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba Hash', null, null);
  perform motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba Flor', null, null);
  perform motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba Unidad', null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Hash'), '4 gr', 10, null, null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Hash'), '10 gr', 20, null, null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Flor'), '4 gr', 10, null, null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Unidad'), 'unidad', 10, null, null, null);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Hash'), 'Prueba Hash Uno', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba Hash', '4 gr')),
                      jsonb_build_object('formato_id', pg_temp.fmt('Prueba Hash', '10 gr'))), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Flor'), 'Prueba Flor A', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba Flor', '4 gr'))), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Flor'), 'Prueba Flor B', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba Flor', '4 gr'))), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Unidad'), 'Prueba Crema', 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba Unidad', 'unidad'))), null, false);
  perform motor.guardar_materia_prima_de(pg_temp.adm(), null, 'Prueba MP Uno', null, null);
  perform motor.guardar_materia_prima_de(pg_temp.adm(), null, 'Prueba MP Dos', null, null);
  -- Las marcas de categoría (sin pantalla en el panel por ahora).
  update public.catalogo_categorias set se_fabrica_con_materias_primas = true where nombre = 'Prueba Hash';
  -- T-0032: lo dice cada producto (la categoría, solo para los nuevos).
  update public.catalogo_productos set se_fabrica_con_materias_primas = true where categoria_id = pg_temp.cat('Prueba Hash');
  update public.catalogo_categorias set se_produce_por_categoria = true where nombre = 'Prueba Flor';
  perform pg_temp.comprobar('Preparación: el catálogo de la prueba y la jornada del 22/12 con sus dos recuentos',
    pg_temp.prod('Prueba Hash Uno') is not null and pg_temp.prod('Prueba Crema') is not null and pg_temp.mp('Prueba MP Dos') is not null
    and pg_temp.tarea('recuento_manana') is not null and pg_temp.tarea('recuento_tarde') is not null);
  perform pg_temp.comprobar('Las marcas nuevas de categoría están en false si no se dicen (las de la prueba, en true)',
    (select bool_and(not se_fabrica_con_materias_primas and not se_produce_por_categoria) from public.catalogo_categorias
      where nombre in ('Prueba Unidad'))
    and (select se_fabrica_con_materias_primas from public.catalogo_categorias where nombre = 'Prueba Hash'));
  perform pg_temp.comprobar('El recuento de todo: el viernes, en recuento_manana (configuracion recuento_almacen_completo)',
    exists (select 1 from public.configuracion k join public.centros_trabajo c on c.id = k.centro_id and c.tipo = 'almacen'
             where k.clave = 'recuento_almacen_completo' and k.valor = '{"dia_semana": 5, "tareas": ["recuento_manana"]}'::jsonb));
  -- La tarea de producción de la prueba (como la cola de stock): unas cajas de producto con el nombre de la hoja, unas
  -- de categoría y una con un nombre que no está en el catálogo.
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, estado, disponible_desde, orden)
  select t.jornada_id, 'prueba_produccion', 'administracion', 'Producción de prueba', 'stock_35', false, 'pendiente',
         pg_temp.a('13:30'), 998
    from public.tareas t where t.id = pg_temp.tarea('recuento_manana');
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, categoria, cantidad, orden_sugerido)
  values (pg_temp.tarea('prueba_produccion'), 'referencia_produccion', 'manana', 'PRUEBA HASH UNO', '4g', 'HASH', 3, 1),
         (pg_temp.tarea('prueba_produccion'), 'referencia_produccion', 'manana', 'Prueba Flor', '4g', 'Prueba Flor', 4, 2),
         (pg_temp.tarea('prueba_produccion'), 'referencia_produccion', 'manana', 'PRUEBA RARA', '4g', null, 1, 3);
end $$;

-- ---------------------------------------------------------------------------
-- 1. Con el ajuste en false, como hoy
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_flor uuid := (select id from public.tarea_elementos where tarea_id = pg_temp.tarea('prueba_produccion') and producto = 'Prueba Flor');
begin
  perform pg_temp.comprobar('El ajuste stock_almacen_activo está en false', not motor.stock_almacen_activo());
  r := jsonb_build_array(
    pg_temp.entrada('1', 'unidades', pg_temp.prod('Prueba Crema'), pg_temp.fmt('Prueba Unidad', 'unidad'), null, 5, null, '13:00'),
    motor.variedades_elemento_de(pg_temp.op(), v_flor, pg_temp.a('13:00')),
    motor.terminar_elemento_con_variedades_de(pg_temp.op(), v_flor, '[]', pg_temp.a('13:00')));
  perform pg_temp.comprobar('Con false: añadir entrada y las variedades → NO_AUTORIZADO, sin guardar nada',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO'
                     and pg_temp.mensaje(x) = 'El stock del almacén en la app todavía no está activado.') from jsonb_array_elements(r) x)
    and not exists (select 1 from public.entradas_almacen), r::text);
  r := motor.terminar_elemento_de(pg_temp.op(), v_flor, pg_temp.a('13:31'));
  perform pg_temp.comprobar('Con false, las cajas de una categoría se terminan como hoy (sin variedades)',
    (r ->> 'error') is null and (select estado from public.tarea_elementos where id = v_flor) = 'hecho', r::text);
  -- Se deshace para seguir con el ajuste en true.
  update public.tarea_elementos set estado = 'pendiente', cantidad_hecha = 0, iniciado_en = null, terminado_en = null
   where id = v_flor;
end $$;

select pg_temp.como(pg_temp.op());
do $$
declare v jsonb;
begin
  v := jsonb_build_array(public.opciones_entrada_almacen(),
         public.anadir_entrada_almacen(gen_random_uuid(), 'materia_prima', materia_prima_id => pg_temp.mp('Prueba MP Uno'), cantidad => 1));
  perform pg_temp.comprobar('Con false, por la API del operario → NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') from jsonb_array_elements(v) x), v::text);
end $$;
reset role;
select pg_temp.como(pg_temp.adm());
do $$
declare v jsonb;
begin
  v := jsonb_build_array(public.stock_almacen(), public.merma_almacen('2026-12-01', '2026-12-31'));
  perform pg_temp.comprobar('Con false, el stock y la merma de Administración → NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') from jsonb_array_elements(v) x), v::text);
end $$;
reset role;

-- ---------------------------------------------------------------------------
-- 2. Los nombres de las listas en el catálogo
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  perform pg_temp.comprobar('Los gramos de un texto: «4 gr» 4, «20gr» 20, «1,5 g» 1,5, «CBDX» y «» nada',
    motor.gramos_texto('4 gr') = 4 and motor.gramos_texto('20gr') = 20 and motor.gramos_texto('1,5 g') = 1.5
    and motor.gramos_texto('CBDX') is null and motor.gramos_texto('') is null);
  perform pg_temp.comprobar('«PRUEBA HASH UNO» «4g» (la hoja) → el producto y su formato «4 gr»',
    (select producto_id = pg_temp.prod('Prueba Hash Uno') and categoria_id = pg_temp.cat('Prueba Hash')
            and formato_id = pg_temp.fmt('Prueba Hash', '4 gr') from motor.producto_hoja('PRUEBA HASH UNO', '4g')));
  perform pg_temp.comprobar('«Prueba Hash Uno» «10 gr» (el catálogo) → el formato «10 gr»',
    (select formato_id = pg_temp.fmt('Prueba Hash', '10 gr') from motor.producto_hoja('Prueba Hash Uno', '10 gr')));
  perform pg_temp.comprobar('«Prueba Flor» «4g» → la categoría (cajas por categoría), sin producto',
    (select producto_id is null and categoria_id = pg_temp.cat('Prueba Flor') and formato_id = pg_temp.fmt('Prueba Flor', '4 gr')
       from motor.producto_hoja('Prueba Flor', '4g')));
  perform pg_temp.comprobar('«PRUEBA CREMA» sin formato → su único formato («unidad»)',
    (select formato_id = pg_temp.fmt('Prueba Unidad', 'unidad') from motor.producto_hoja('PRUEBA CREMA', '')));
  perform pg_temp.comprobar('Un nombre que no está → nada',
    (select producto_id is null and categoria_id is null and formato_id is null from motor.producto_hoja('PRUEBA RARA', '4g')));
  r := motor.nombres_hoja_de(pg_temp.a('13:00'));
  perform pg_temp.comprobar('nombres_hoja: los de las listas que no se encuentran (PRUEBA RARA)',
    r -> 'sin_catalogo' ? 'PRUEBA RARA' and not r -> 'sin_catalogo' ? 'PRUEBA HASH UNO', r::text);
  r := motor.guardar_nombre_hoja_de(pg_temp.adm(), ' PRUEBA RARA ', pg_temp.prod('Prueba Hash Uno'), null, null, pg_temp.a('13:01'));
  perform pg_temp.comprobar('guardar_nombre_hoja: «PRUEBA RARA» → Prueba Hash Uno; ya se encuentra',
    (select producto_id = pg_temp.prod('Prueba Hash Uno') and formato_id = pg_temp.fmt('Prueba Hash', '4 gr')
       from motor.producto_hoja('PRUEBA RARA', '4g'))
    and not r -> 'sin_catalogo' ? 'PRUEBA RARA'
    and exists (select 1 from jsonb_array_elements(r -> 'nombres') n where n ->> 'texto' = 'PRUEBA RARA' and n ->> 'producto' = 'Prueba Hash Uno')
    and exists (select 1 from public.registro_eventos where tipo = 'nombre_hoja_guardado' and datos ->> 'texto' = 'PRUEBA RARA'), r::text);
  perform pg_temp.comprobar('guardar_nombre_hoja: producto y categoría a la vez, o sin nombre → error',
    pg_temp.mensaje(motor.guardar_nombre_hoja_de(pg_temp.adm(), 'X', pg_temp.prod('Prueba Hash Uno'), pg_temp.cat('Prueba Flor'), null, pg_temp.a('13:01')))
      = 'Elige un producto o una categoría, no los dos.'
    and pg_temp.mensaje(motor.guardar_nombre_hoja_de(pg_temp.adm(), '  ', null, null, null, pg_temp.a('13:01')))
      = 'Escribe el nombre como aparece en la hoja.');
  -- Se quita (sin producto ni categoría) para que la prueba siga sin ella.
  perform motor.guardar_nombre_hoja_de(pg_temp.adm(), 'PRUEBA RARA', null, null, null, pg_temp.a('13:02'));
  perform pg_temp.comprobar('… y sin producto ni categoría, se quita',
    not exists (select 1 from public.nombres_hoja where texto = 'PRUEBA RARA'));
end $$;

-- ---------------------------------------------------------------------------
-- 3. Primer recuento (martes a las 12:45): lo no contado nunca entra; sin esperado no hay segunda vuelta
-- ---------------------------------------------------------------------------
select pg_temp.activar(true);
do $$
declare r jsonb;
begin
  perform pg_temp.en_curso('recuento_manana', '12:45');
  r := motor.recuento_almacen_json(pg_temp.tarea('recuento_manana'));
  perform pg_temp.comprobar('Martes: no es el de todo, pero lo no contado nunca entra (todas las de la prueba)',
    r ->> 'completo' = 'false' and r ->> 'segunda_vuelta' = 'false'
    and pg_temp.textos(r -> 'cajas') = '["Prueba Crema unidad", "Prueba Flor A 4 gr", "Prueba Flor B 4 gr", "Prueba Hash Uno 10 gr", "Prueba Hash Uno 4 gr"]'
    and pg_temp.textos(r -> 'gramos') = '["Prueba Flor A", "Prueba Flor B", "Prueba Hash Uno", "Prueba MP Dos", "Prueba MP Uno"]'
    and pg_temp.sin_cifras(r), r::text);
  perform pg_temp.comprobar('Sin recuento todavía, el esperado de las líneas de la prueba es null',
    pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '12:46') is null and pg_temp.esperado('granel', 'Prueba Hash Uno', '12:46') is null);
  r := pg_temp.guardar('10', 'recuento_manana', 'cajas', pg_temp.lineas('recuento_manana', true,
         '{"Prueba Hash Uno 4 gr": 10, "Prueba Hash Uno 10 gr": 2, "Prueba Flor A 4 gr": 5, "Prueba Flor B 4 gr": 0, "Prueba Crema unidad": 20}',
         '12:50'), '12:50');
  perform pg_temp.comprobar('Las cajas: sin esperado no hay segunda vuelta; pasa a los gramos',
    r -> 'recuento' ->> 'estado' = 'gramos' and r -> 'recuento' ->> 'segunda_vuelta' = 'false', r::text);
  r := pg_temp.guardar('11', 'recuento_manana', 'gramos', pg_temp.lineas('recuento_manana', false,
         '{"Prueba Hash Uno": 500, "Prueba Flor A": 1000, "Prueba Flor B": 300, "Prueba MP Uno": 200, "Prueba MP Dos": 100}',
         '12:55'), '12:55');
  perform pg_temp.comprobar('Los gramos: la tarea queda hecha; el recuento no es «de todo» (completo false)',
    r -> 'tarea' ->> 'estado' = 'hecha' and r -> 'recuento' ->> 'estado' = 'cerrado'
    and not (select completo from public.recuentos_almacen where tarea_id = pg_temp.tarea('recuento_manana')), r::text);
  perform pg_temp.comprobar('Lo contado es el esperado (Hash 4 gr 10, granel 500 g, MP Dos 100 g) y queda sin esperado anterior',
    pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '13:00') = 10 and pg_temp.esperado('granel', 'Prueba Hash Uno', '13:00') = 500
    and pg_temp.esperado('materia_prima', 'Prueba MP Dos', '13:00') = 100
    and not exists (select 1 from public.recuento_almacen_lineas l where l.producto_id = pg_temp.prod('Prueba Hash Uno') and l.esperado is not null));
  perform pg_temp.comprobar('Sin moverse nada, la tarde no pide ninguna línea de la prueba',
    pg_temp.pide('recuento_tarde', true) = '[]' and pg_temp.pide('recuento_tarde', false) = '[]');
end $$;

-- ---------------------------------------------------------------------------
-- 4. Entradas
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_hash uuid := pg_temp.prod('Prueba Hash Uno');
  v_mps jsonb := jsonb_build_array(jsonb_build_object('materia_prima_id', pg_temp.mp('Prueba MP Uno'), 'gramos', 50),
                                   jsonb_build_object('materia_prima_id', pg_temp.mp('Prueba MP Dos'), 'gramos', 0));
begin
  r := motor.opciones_entrada_almacen_de();
  perform pg_temp.comprobar('Opciones: el granel (el hash, con materias primas), las unidades (sin gramos) y las materias primas',
    exists (select 1 from jsonb_array_elements(r -> 'granel') g where g ->> 'texto' = 'Prueba Hash Uno' and (g -> 'con_materias_primas')::boolean)
    and exists (select 1 from jsonb_array_elements(r -> 'granel') g where g ->> 'texto' = 'Prueba Flor A' and not (g -> 'con_materias_primas')::boolean)
    and exists (select 1 from jsonb_array_elements(r -> 'unidades') g where g ->> 'texto' = 'Prueba Crema unidad')
    and not exists (select 1 from jsonb_array_elements(r -> 'unidades') g where g ->> 'texto' like 'Prueba Hash%')
    and exists (select 1 from jsonb_array_elements(r -> 'materias_primas') g where g ->> 'texto' = 'Prueba MP Dos'), r::text);
  perform pg_temp.comprobar('Errores: sin id_cliente, tipo, producto que no se pesa, unidades de algo con gramos, cantidades',
    pg_temp.mensaje(motor.anadir_entrada_almacen_de(pg_temp.op(), null, 'granel', v_hash, null, null, 5, v_mps, pg_temp.a('13:05')))
      = 'Falta el id_cliente de la entrada.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'cajas', v_hash, null, null, 5, null, '13:05'))
      = 'La entrada es de «granel», «unidades», «materia_prima» o «produccion».'
    and pg_temp.mensaje(pg_temp.entrada('2', 'granel', pg_temp.prod('Prueba Crema'), null, null, 5, null, '13:05'))
      = 'Elige un producto que se pese a granel.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'unidades', v_hash, pg_temp.fmt('Prueba Hash', '4 gr'), null, 5, null, '13:05'))
      = 'Elige un producto que se venda por unidad.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'unidades', pg_temp.prod('Prueba Crema'), pg_temp.fmt('Prueba Unidad', 'unidad'), null, 2.5, null, '13:05'))
      = 'Las unidades van de 1 a 9999.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'materia_prima', null, null, pg_temp.mp('Prueba MP Uno'), 0, null, '13:05'))
      = 'Los gramos tienen que ser más de 0, con dos decimales como mucho.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'materia_prima', null, null, gen_random_uuid(), 10, null, '13:05'))
      = 'Elige una materia prima de la lista.');
  perform pg_temp.comprobar('El hash sin decir las materias primas, o todas a 0 → «Di cuánto has usado de cada materia prima.»',
    pg_temp.mensaje(pg_temp.entrada('2', 'granel', v_hash, null, null, 200, null, '13:05')) = 'Di cuánto has usado de cada materia prima.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'granel', v_hash, null, null, 200,
          jsonb_build_array(jsonb_build_object('materia_prima_id', pg_temp.mp('Prueba MP Uno'), 'gramos', 0)), '13:05'))
        = 'Di cuánto has usado de cada materia prima.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'granel', v_hash, null, null, 200, v_mps || v_mps, '13:05')) = 'Hay materias primas repetidas.'
    and pg_temp.mensaje(pg_temp.entrada('2', 'granel', pg_temp.prod('Prueba Flor A'), null, null, 200, v_mps, '13:05'))
        = 'Esta entrada no lleva materias primas.');
  perform pg_temp.comprobar('Nada de lo anterior guarda nada', not exists (select 1 from public.entradas_almacen));

  r := pg_temp.entrada('2', 'granel', v_hash, null, null, 200, v_mps, '13:10');
  perform pg_temp.comprobar('Entrada de hash: 200 g, con 50 g de MP Uno (la que está a 0 no se guarda)',
    r ->> 'ya_guardada' = 'false' and r -> 'entrada' ->> 'texto' = 'Prueba Hash Uno' and (r -> 'entrada' ->> 'cantidad')::numeric = 200
    and r -> 'entrada' -> 'materias_primas' = jsonb_build_array(jsonb_build_object('materia_prima_id', pg_temp.mp('Prueba MP Uno'),
                                                                                  'texto', 'Prueba MP Uno', 'gramos', 50.00))
    and (select jornada_id is not null from public.entradas_almacen where id_cliente = pg_temp.id('2')), r::text);
  perform pg_temp.comprobar('Repetir con el mismo id_cliente: ya_guardada, sin duplicar',
    pg_temp.entrada('2', 'granel', v_hash, null, null, 200, v_mps, '13:11') ->> 'ya_guardada' = 'true'
    and (select count(*) from public.entradas_almacen) = 1 and (select count(*) from public.entrada_almacen_consumos) = 1);
  r := pg_temp.entrada('3', 'unidades', pg_temp.prod('Prueba Crema'), pg_temp.fmt('Prueba Unidad', 'unidad'), null, 6, null, '13:15');
  perform pg_temp.comprobar('Entrada de 6 unidades de Prueba Crema', r -> 'entrada' ->> 'texto' = 'Prueba Crema unidad', r::text);
  r := pg_temp.entrada('4', 'materia_prima', null, null, pg_temp.mp('Prueba MP Dos'), 40, null, '13:20', pg_temp.adm());
  perform pg_temp.comprobar('Administración también añade: 40 g de MP Dos (sin jornada)',
    r -> 'entrada' ->> 'texto' = 'Prueba MP Dos'
    and (select jornada_id is null and persona_id = pg_temp.adm() from public.entradas_almacen where id_cliente = pg_temp.id('4')), r::text);
  perform pg_temp.comprobar('… y en el registro (entrada_almacen)',
    (select count(*) from public.registro_eventos where tipo = 'entrada_almacen') = 3);
  perform pg_temp.comprobar('Esperado a las 13:30: hash 500 + 200 = 700 g; MP Uno 200 − 50 = 150; MP Dos 100 + 40 = 140; crema 26',
    pg_temp.esperado('granel', 'Prueba Hash Uno', '13:30') = 700 and pg_temp.esperado('materia_prima', 'Prueba MP Uno', '13:30') = 150
    and pg_temp.esperado('materia_prima', 'Prueba MP Dos', '13:30') = 140 and pg_temp.esperado('cajas', 'Prueba Crema unidad', '13:30') = 26);
  perform pg_temp.comprobar('… y a las 13:12 aún no cuentan las de después (MP Dos 100; crema 20)',
    pg_temp.esperado('materia_prima', 'Prueba MP Dos', '13:12') = 100 and pg_temp.esperado('cajas', 'Prueba Crema unidad', '13:12') = 20);
end $$;

-- ---------------------------------------------------------------------------
-- 5. Producir: cajas de producto y cajas de categoría con sus variedades
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_hash uuid := (select id from public.tarea_elementos where tarea_id = pg_temp.tarea('prueba_produccion') and producto = 'PRUEBA HASH UNO');
  v_flor uuid := (select id from public.tarea_elementos where tarea_id = pg_temp.tarea('prueba_produccion') and producto = 'Prueba Flor');
  v_a uuid := pg_temp.prod('Prueba Flor A');
  v_b uuid := pg_temp.prod('Prueba Flor B');
begin
  r := motor.terminar_elemento_de(pg_temp.op(), v_hash, pg_temp.a('14:00'));
  perform pg_temp.comprobar('3 cajas de «PRUEBA HASH UNO 4g»: +3 cajas de 4 gr y −12 g de su granel',
    (r ->> 'error') is null and pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '14:01') = 13
    and pg_temp.esperado('granel', 'Prueba Hash Uno', '14:01') = 688, r::text);
  r := motor.terminar_elemento_de(pg_temp.op(), v_flor, pg_temp.a('14:05'));
  perform pg_temp.comprobar('Las cajas de la categoría sin variedades → VARIEDADES_NECESARIAS',
    pg_temp.codigo(r) = 'VARIEDADES_NECESARIAS' and pg_temp.mensaje(r) = 'Di qué variedades has usado para terminar estas cajas.'
    and (select estado from public.tarea_elementos where id = v_flor) = 'pendiente', r::text);
  r := motor.variedades_elemento_de(pg_temp.op(), v_flor, pg_temp.a('14:05'));
  perform pg_temp.comprobar('Las variedades: las de la categoría con ese formato, con o sin granel y sin cifras; 4 cajas',
    r ->> 'categoria' = 'Prueba Flor' and r ->> 'formato' = '4 gr' and (r ->> 'cajas')::int = 4
    and r -> 'variedades' = jsonb_build_array(
          jsonb_build_object('producto_id', v_a, 'texto', 'Prueba Flor A', 'con_granel', true, 'cajas', null),
          jsonb_build_object('producto_id', v_b, 'texto', 'Prueba Flor B', 'con_granel', true, 'cajas', null)), r::text);
  perform pg_temp.comprobar('Las variedades de unas cajas de producto → error',
    pg_temp.mensaje(motor.variedades_elemento_de(pg_temp.op(), v_hash, pg_temp.a('14:05')))
      = 'Estas cajas son de un producto: no hay que elegir variedades.');
  perform pg_temp.comprobar('Errores: que no suman, un producto que no es de la lista, repetidas, sin lista',
    pg_temp.mensaje(motor.terminar_elemento_con_variedades_de(pg_temp.op(), v_flor,
      jsonb_build_array(jsonb_build_object('producto_id', v_a, 'cajas', 3)), pg_temp.a('14:06')))
      = 'Las cajas de las variedades tienen que sumar 4.'
    and pg_temp.mensaje(motor.terminar_elemento_con_variedades_de(pg_temp.op(), v_flor,
      jsonb_build_array(jsonb_build_object('producto_id', pg_temp.prod('Prueba Hash Uno'), 'cajas', 4)), pg_temp.a('14:06')))
      = 'Cada variedad lleva un producto de la lista y sus cajas.'
    and pg_temp.mensaje(motor.terminar_elemento_con_variedades_de(pg_temp.op(), v_flor,
      jsonb_build_array(jsonb_build_object('producto_id', v_a, 'cajas', 2), jsonb_build_object('producto_id', v_a, 'cajas', 2)), pg_temp.a('14:06')))
      = 'Hay variedades repetidas.'
    and pg_temp.mensaje(motor.terminar_elemento_con_variedades_de(pg_temp.op(), v_flor, null, pg_temp.a('14:06')))
      = 'Di qué variedades has usado y cuántas cajas de cada una.'
    and not exists (select 1 from public.produccion_variedades));
  r := motor.terminar_elemento_con_variedades_de(pg_temp.op(), v_flor,
         jsonb_build_array(jsonb_build_object('producto_id', v_a, 'cajas', 3), jsonb_build_object('producto_id', v_b, 'cajas', 1)),
         pg_temp.a('14:10'));
  perform pg_temp.comprobar('3 de A y 1 de B: hecha; +3 cajas de A y +1 de B; −12 g de A y −4 g de B',
    (r ->> 'error') is null and (select estado from public.tarea_elementos where id = v_flor) = 'hecho'
    and pg_temp.esperado('cajas', 'Prueba Flor A 4 gr', '14:11') = 8 and pg_temp.esperado('cajas', 'Prueba Flor B 4 gr', '14:11') = 1
    and pg_temp.esperado('granel', 'Prueba Flor A', '14:11') = 988 and pg_temp.esperado('granel', 'Prueba Flor B', '14:11') = 296
    and exists (select 1 from public.registro_eventos where tipo = 'variedades_producidas'), r::text);
  perform pg_temp.comprobar('Repetir sobre lo ya hecho: nada cambia',
    (motor.terminar_elemento_con_variedades_de(pg_temp.op(), v_flor, '[]', pg_temp.a('14:12')) ->> 'error') is null
    and (select count(*) from public.produccion_variedades) = 2);
end $$;

-- ---------------------------------------------------------------------------
-- 6. Salidas: las bolsas y un pedido de Nacex (lo que se coge sale; lo que se hace, se produce y sale)
-- ---------------------------------------------------------------------------
do $$
declare v_bolsas uuid;
begin
  v_bolsas := pg_temp.tarea('bolsas');
  if v_bolsas is null then
    insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, orden)
    select t.jornada_id, 'bolsas', 'evento', 'Bolsas', false, 'pendiente', pg_temp.a('14:30'), 997
      from public.tareas t where t.id = pg_temp.tarea('recuento_manana')
    returning id into v_bolsas;
  end if;
  insert into public.tarea_elementos (tarea_id, tipo, producto, formato, destino_id, cantidad, cantidad_hecha, estado)
  values (v_bolsas, 'caja_bolsa', 'PRUEBA HASH UNO', '4g', (select id from public.centros_trabajo where tipo = 'tienda' order by codigo limit 1), 2, 2, 'hecho');
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a('15:00') where id = v_bolsas;
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, terminada_en, orden)
  select t.jornada_id, 'pedido_nacex:prueba57', 'evento', 'Pedido de prueba', false, 'hecha', pg_temp.a('15:00'), pg_temp.a('15:10'), 996
    from public.tareas t where t.id = pg_temp.tarea('recuento_manana');
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad, cantidad_hecha, estado, calculo, terminado_en)
  values (pg_temp.tarea('pedido_nacex:prueba57'), 'referencia_produccion', 'pedido', 'Prueba Crema', '', 1, 1, 'hecho',
          '{"coge": 1, "haz": 0}', pg_temp.a('15:05')),
         (pg_temp.tarea('pedido_nacex:prueba57'), 'referencia_produccion', 'pedido', 'Prueba Hash Uno', '10 gr', 2, 2, 'hecho',
          '{"coge": 1, "haz": 1}', pg_temp.a('15:06'));
  perform pg_temp.comprobar('Las bolsas: −2 cajas de Hash 4 gr al terminarlas (15:00), no antes',
    pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '14:59') = 13 and pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '15:00') = 11);
  perform pg_temp.comprobar('El pedido: la crema que se coge sale (26 → 25); de Hash 10 gr se hace 1 y salen 2 (2 → 1), −10 g de granel',
    pg_temp.esperado('cajas', 'Prueba Crema unidad', '15:30') = 25 and pg_temp.esperado('cajas', 'Prueba Hash Uno 10 gr', '15:30') = 1
    and pg_temp.esperado('cajas', 'Prueba Hash Uno 10 gr', '15:07') = 3 and pg_temp.esperado('granel', 'Prueba Hash Uno', '15:30') = 678);
end $$;

-- ---------------------------------------------------------------------------
-- 7. Administración: el stock del almacén
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb := motor.stock_almacen_de(pg_temp.a('16:00'));
  v jsonb;
begin
  select jsonb_object_agg(l ->> 'texto', jsonb_build_array((l ->> 'esperado')::numeric, (l ->> 'contado')::numeric, (l ->> 'movimientos')::numeric))
    into v
    from jsonb_array_elements((r -> 'cajas') || (r -> 'gramos')) x(g), jsonb_array_elements(x.g -> 'lineas') l
   where l ->> 'texto' like 'Prueba %';
  perform pg_temp.comprobar('stock_almacen: [esperado, contado, movimientos] de cada línea de la prueba',
    v = '{"Prueba Hash Uno 4 gr": [11, 10, 1], "Prueba Hash Uno 10 gr": [1, 2, -1], "Prueba Flor A 4 gr": [8, 5, 3],
          "Prueba Flor B 4 gr": [1, 0, 1], "Prueba Crema unidad": [25, 20, 5], "Prueba Hash Uno": [678, 500, 178],
          "Prueba Flor A": [988, 1000, -12], "Prueba Flor B": [296, 300, -4], "Prueba MP Uno": [150, 200, -50],
          "Prueba MP Dos": [140, 100, 40]}'::jsonb, coalesce(v::text, r::text));
  perform pg_temp.comprobar('… por categoría y con las materias primas al final',
    r -> 'gramos' -> -1 ->> 'categoria' = 'Materias primas'
    and exists (select 1 from jsonb_array_elements(r -> 'cajas') g where g ->> 'categoria' = 'Prueba Hash'), r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 8. Recuento de lo movido (martes por la tarde), segunda vuelta y merma
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  perform pg_temp.comprobar('La tarde pide lo movido desde el recuento de las 12:50 (aquí, todas las de la prueba)',
    pg_temp.pide('recuento_tarde', true) = '["Prueba Crema unidad", "Prueba Flor A 4 gr", "Prueba Flor B 4 gr", "Prueba Hash Uno 10 gr", "Prueba Hash Uno 4 gr"]'
    and pg_temp.pide('recuento_tarde', false) = '["Prueba Flor A", "Prueba Flor B", "Prueba Hash Uno", "Prueba MP Dos", "Prueba MP Uno"]');
  -- Una línea quieta: Prueba Hash Uno 10 gr se cuenta ahora (17:00) y ya no se mueve.
  perform pg_temp.pausar();
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, estado, disponible_desde, iniciada_en, orden)
  select t.jornada_id, 'prueba_recuento_17', 'administracion', 'Recuento de prueba', 'recuento', false, 'en_curso',
         pg_temp.a('17:00'), pg_temp.a('17:00'), 995
    from public.tareas t where t.id = pg_temp.tarea('recuento_manana');
  r := pg_temp.guardar('20', 'prueba_recuento_17', 'cajas', pg_temp.lineas('prueba_recuento_17', true, '{}', '17:00'), '17:00');
  r := pg_temp.guardar('21', 'prueba_recuento_17', 'gramos', pg_temp.lineas('prueba_recuento_17', false, '{}', '17:01'), '17:01');
  perform pg_temp.comprobar('Contado todo con su esperado: cuadra, sin segunda vuelta ni merma; hecha',
    r -> 'tarea' ->> 'estado' = 'hecha'
    and not exists (select 1 from public.recuento_almacen_lineas l where l.primera_vuelta is not null or l.cantidad <> l.esperado), r::text);
  perform pg_temp.comprobar('Sin moverse nada desde entonces, la tarde no pide nada de la prueba',
    pg_temp.pide('recuento_tarde', true) = '[]' and pg_temp.pide('recuento_tarde', false) = '[]');

  -- Después se mueven unas líneas: 2 cajas más de Hash 4 gr (y su granel), 1 de Flor A y B a las bolsas, MP Dos.
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad, cantidad_hecha, estado, terminado_en)
  values (pg_temp.tarea('prueba_produccion'), 'referencia_produccion', 'tarde', 'Prueba Hash Uno', '4 gr', 2, 2, 'hecho', pg_temp.a('17:30'));
  perform pg_temp.entrada('5', 'materia_prima', null, null, pg_temp.mp('Prueba MP Dos'), 0.5, null, '17:35');
  perform pg_temp.entrada('6', 'granel', pg_temp.prod('Prueba Flor A'), null, null, 12, null, '17:36');
  perform pg_temp.entrada('7', 'granel', pg_temp.prod('Prueba Flor B'), null, null, 4, null, '17:37');
  perform pg_temp.entrada('8', 'unidades', pg_temp.prod('Prueba Crema'), pg_temp.fmt('Prueba Unidad', 'unidad'), null, 1, null, '17:38');
  perform pg_temp.comprobar('La tarde pide lo movido después de las 17:00 (no Hash 10 gr ni MP Uno)',
    pg_temp.pide('recuento_tarde', true) = '["Prueba Crema unidad", "Prueba Hash Uno 4 gr"]'
    and pg_temp.pide('recuento_tarde', false) = '["Prueba Flor A", "Prueba Flor B", "Prueba Hash Uno", "Prueba MP Dos"]');
  perform pg_temp.comprobar('Esperado a las 18:15: Hash 4 gr 13; crema 26; granel Hash 670, Flor A 1000, Flor B 300; MP Dos 140,5',
    pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '18:15') = 13 and pg_temp.esperado('cajas', 'Prueba Crema unidad', '18:15') = 26
    and pg_temp.esperado('granel', 'Prueba Hash Uno', '18:15') = 670 and pg_temp.esperado('granel', 'Prueba Flor A', '18:15') = 1000
    and pg_temp.esperado('granel', 'Prueba Flor B', '18:15') = 300 and pg_temp.esperado('materia_prima', 'Prueba MP Dos', '18:15') = 140.5);

  perform pg_temp.en_curso('recuento_tarde', '18:15');
  r := motor.recuento_almacen_json(pg_temp.tarea('recuento_tarde'));
  perform pg_temp.comprobar('La pantalla de la tarde: solo lo movido, sin cifras, completo false',
    r ->> 'completo' = 'false' and pg_temp.textos(r -> 'cajas') = '["Prueba Crema unidad", "Prueba Hash Uno 4 gr"]'
    and pg_temp.sin_cifras(r), r::text);
  r := pg_temp.guardar('30', 'recuento_tarde', 'cajas',
         pg_temp.lineas('recuento_tarde', true, '{"Prueba Hash Uno 4 gr": 12, "Prueba Crema unidad": 26}', '18:20'), '18:20');
  perform pg_temp.comprobar('Hash 4 gr 12 (esperado 13) no cuadra: segunda vuelta solo de esa línea, sin cifras',
    r -> 'recuento' ->> 'estado' = 'cajas_segunda' and r -> 'recuento' ->> 'segunda_vuelta' = 'true'
    and pg_temp.textos(r -> 'recuento' -> 'cajas') = '["Prueba Hash Uno 4 gr"]' and pg_temp.sin_cifras(r -> 'recuento')
    and r -> 'tarea' ->> 'estado' = 'en_curso', r::text);
  perform pg_temp.comprobar('Mientras, los gramos → «Primero vuelve a contar las cajas que no cuadran.»',
    pg_temp.mensaje(pg_temp.guardar('31', 'recuento_tarde', 'gramos', '[]', '18:21')) = 'Primero vuelve a contar las cajas que no cuadran.');
  perform pg_temp.comprobar('La segunda vuelta con otra línea → error; terminar sin acabar pide motivo (quedan 1 + 4 de la prueba)',
    pg_temp.mensaje(pg_temp.guardar('31', 'recuento_tarde', 'cajas', jsonb_build_array(jsonb_build_object(
      'producto_id', pg_temp.prod('Prueba Crema'), 'formato_id', pg_temp.fmt('Prueba Unidad', 'unidad'), 'cajas', 26)), '18:21'))
      like 'Faltan por contar: Prueba Hash Uno 4 gr%'
    and pg_temp.codigo(motor.terminar_tarea_de(pg_temp.op(), pg_temp.tarea('recuento_tarde'), null, null, pg_temp.a('18:21')))
      = 'ELEMENTOS_PENDIENTES');
  r := pg_temp.guardar('31', 'recuento_tarde', 'cajas', jsonb_build_array(jsonb_build_object(
         'producto_id', pg_temp.prod('Prueba Hash Uno'), 'formato_id', pg_temp.fmt('Prueba Hash', '4 gr'), 'cajas', 11)), '18:22');
  perform pg_temp.comprobar('Segunda vuelta: 11; vale la segunda (primera 12), pasa a los gramos',
    r -> 'recuento' ->> 'estado' = 'gramos'
    and (select (cantidad, primera_vuelta, esperado, contado_en) = (11::numeric, 12::numeric, 13::numeric, pg_temp.a('18:22'))
           from public.recuento_almacen_lineas where recuento_id = (select id from public.recuentos_almacen where tarea_id = pg_temp.tarea('recuento_tarde'))
            and producto_id = pg_temp.prod('Prueba Hash Uno') and formato_id = pg_temp.fmt('Prueba Hash', '4 gr'))
    and pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '18:23') = 11, r::text);
  perform pg_temp.comprobar('Repetir la segunda vuelta con su id_cliente: ya_guardado; con el de la primera para los gramos → error',
    pg_temp.guardar('31', 'recuento_tarde', 'cajas', '[]', '18:23') ->> 'ya_guardado' = 'true'
    and pg_temp.mensaje(pg_temp.guardar('30', 'recuento_tarde', 'gramos', '[]', '18:23')) = 'Ese id_cliente ya se ha usado.');
  -- Gramos: Hash 670 → 670 (cuadra); Flor A 1000 → 992 (8 g, 0,8 %: cuadra, merma −8); Flor B 300 → 280 (20 g: no cuadra);
  -- MP Dos 140,5 → 133 (7,5 g pero un 5,3 %: no cuadra).
  r := pg_temp.guardar('32', 'recuento_tarde', 'gramos', pg_temp.lineas('recuento_tarde', false,
         '{"Prueba Hash Uno": 670, "Prueba Flor A": 992, "Prueba Flor B": 280, "Prueba MP Dos": 133}', '18:25'), '18:25');
  perform pg_temp.comprobar('Gramos: segunda vuelta de Flor B (más de 10 g) y MP Dos (más de un 5 %); Flor A (8 g, 0,8 %) cuadra',
    r -> 'recuento' ->> 'estado' = 'gramos_segunda'
    and pg_temp.textos(r -> 'recuento' -> 'gramos') = '["Prueba Flor B", "Prueba MP Dos"]' and pg_temp.sin_cifras(r -> 'recuento'), r::text);
  r := pg_temp.guardar('33', 'recuento_tarde', 'gramos', jsonb_build_array(
         jsonb_build_object('producto_id', pg_temp.prod('Prueba Flor B'), 'gramos', 290),
         jsonb_build_object('materia_prima_id', pg_temp.mp('Prueba MP Dos'), 'gramos', 140.5)), '18:28');
  perform pg_temp.comprobar('Segunda vuelta de los gramos: cerrado y la tarea hecha',
    r -> 'recuento' ->> 'estado' = 'cerrado' and r -> 'tarea' ->> 'estado' = 'hecha', r::text);
  perform pg_temp.comprobar('… en el registro: vuelta 1 con las que no cuadran y vuelta 2',
    exists (select 1 from public.registro_eventos where tipo = 'recuento_almacen_guardado' and tarea_id = pg_temp.tarea('recuento_tarde')
             and datos ->> 'parte' = 'gramos' and datos ->> 'vuelta' = '1' and (datos ->> 'no_cuadran')::int >= 2)
    and exists (select 1 from public.registro_eventos where tipo = 'recuento_almacen_guardado' and tarea_id = pg_temp.tarea('recuento_tarde')
             and datos ->> 'parte' = 'gramos' and datos ->> 'vuelta' = '2'));
  r := motor.merma_almacen_de('2026-12-22', '2026-12-22');
  perform pg_temp.comprobar('La merma del día: [texto, esperado, contado, primera vuelta, diferencia] de lo que no cuadra',
    (select jsonb_agg(jsonb_build_array(l ->> 'texto', (l ->> 'esperado')::numeric, (l ->> 'contado')::numeric,
                                        (l ->> 'primera_vuelta')::numeric, (l ->> 'diferencia')::numeric) order by l ->> 'texto')
       from jsonb_array_elements(r -> 'lineas') l where l ->> 'texto' like 'Prueba %')
    = '[["Prueba Flor A", 1000, 992, null, -8], ["Prueba Flor B", 300, 290, 280, -10], ["Prueba Hash Uno 4 gr", 13, 11, 12, -2]]', r::text);
  perform pg_temp.comprobar('Otro día no hay merma de la prueba',
    not exists (select 1 from jsonb_array_elements(motor.merma_almacen_de('2026-12-21', '2026-12-21') -> 'lineas') l
                 where l ->> 'texto' like 'Prueba %'));
  perform pg_temp.comprobar('Después, el esperado es lo contado (Flor A 992, Flor B 290, Hash 4 gr 11)',
    pg_temp.esperado('granel', 'Prueba Flor A', '18:30') = 992 and pg_temp.esperado('granel', 'Prueba Flor B', '18:30') = 290
    and pg_temp.esperado('cajas', 'Prueba Hash Uno 4 gr', '18:30') = 11);
end $$;

-- ---------------------------------------------------------------------------
-- 9. El recuento de todo (el viernes a las 12:45; aquí, por el ajuste, el martes en una tarea de prueba)
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  perform pg_temp.pausar();
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, estado, disponible_desde, iniciada_en, orden)
  select t.jornada_id, 'prueba_recuento_todo', 'administracion', 'Recuento de prueba', 'recuento', false, 'en_curso',
         pg_temp.a('19:00'), pg_temp.a('19:00'), 994
    from public.tareas t where t.id = pg_temp.tarea('recuento_manana');
  perform pg_temp.comprobar('Con el ajuste como está (viernes, recuento_manana), esta tarea del martes cuenta lo movido (nada)',
    not motor.recuento_almacen_completo(pg_temp.tarea('prueba_recuento_todo')) and pg_temp.pide('prueba_recuento_todo', true) = '[]');
  update public.configuracion set valor = '{"dia_semana": 2, "tareas": ["prueba_recuento_todo"]}' where clave = 'recuento_almacen_completo';
  r := motor.recuento_almacen_json(pg_temp.tarea('prueba_recuento_todo'));
  perform pg_temp.comprobar('Con el ajuste en martes y esa tarea: pide todo (también lo quieto) y completo true',
    r ->> 'completo' = 'true'
    and pg_temp.textos(r -> 'cajas') = '["Prueba Crema unidad", "Prueba Flor A 4 gr", "Prueba Flor B 4 gr", "Prueba Hash Uno 10 gr", "Prueba Hash Uno 4 gr"]'
    and pg_temp.textos(r -> 'gramos') = '["Prueba Flor A", "Prueba Flor B", "Prueba Hash Uno", "Prueba MP Dos", "Prueba MP Uno"]'
    and not motor.recuento_almacen_completo(pg_temp.tarea('recuento_tarde')), r::text);
  r := pg_temp.guardar('40', 'prueba_recuento_todo', 'cajas', pg_temp.lineas('prueba_recuento_todo', true, '{}', '19:05'), '19:05');
  r := pg_temp.guardar('41', 'prueba_recuento_todo', 'gramos', pg_temp.lineas('prueba_recuento_todo', false, '{}', '19:06'), '19:06');
  perform pg_temp.comprobar('Contado todo con su esperado: hecha y guardado como «de todo»',
    r -> 'tarea' ->> 'estado' = 'hecha' and (select completo from public.recuentos_almacen where tarea_id = pg_temp.tarea('prueba_recuento_todo')), r::text);
  update public.configuracion set valor = '{"dia_semana": 5, "tareas": ["recuento_manana"]}' where clave = 'recuento_almacen_completo';
end $$;

-- ---------------------------------------------------------------------------
-- 10. +35 %: los datos de la app (la media de 4 semanas de todas las tiendas)
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_t1 uuid := (select id from public.centros_trabajo where tipo = 'tienda' order by codigo limit 1);
  v_t2 uuid := (select id from public.centros_trabajo where tipo = 'tienda' order by codigo offset 1 limit 1);
  v_h4 uuid := pg_temp.fmt('Prueba Hash', '4 gr');
  v_hash uuid := pg_temp.prod('Prueba Hash Uno');
  v_anulada uuid;
  l jsonb;
  v_cajas int;
begin
  insert into public.ventas (centro_id, fecha, vendida_en, forma_pago, total, estado, anulada_en)
  values (v_t1, '2026-12-05', motor.en_local('2026-12-05', '11:00'), 'efectivo', 0, 'anulada', motor.en_local('2026-12-05', '11:05'))
  returning id into v_anulada;
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id)
  values (v_t1, '2026-12-01', v_hash, v_h4, -100, 'venta', null),     -- ventas sueltas (y Glovo)
         (v_t2, '2026-12-10', v_hash, v_h4, -20, 'regalo', null),     -- regalos, en otra tienda
         (v_t1, '2026-12-15', v_hash, v_h4, -20, 'entrega', null),    -- lo pendiente, al entregarlo
         (v_t2, '2026-12-21', v_hash, v_h4, -20, 'venta', null),      -- cajas de packs (se mueven como venta)
         (v_t1, '2026-11-24', v_hash, v_h4, -7, 'venta', null),       -- el primer día de las 4 semanas
         (v_t1, '2026-11-23', v_hash, v_h4, -50, 'venta', null),      -- antes de las 4 semanas: no
         (v_t1, '2026-12-22', v_hash, v_h4, -50, 'venta', null),      -- hoy: no
         (v_t1, '2026-12-05', v_hash, v_h4, -40, 'venta', v_anulada), -- una venta anulada: no
         (v_t1, '2026-12-05', v_hash, v_h4, 40, 'anulacion', v_anulada),
         (v_t1, '2026-12-12', v_hash, v_h4, 30, 'recuento', null),    -- un recuento de tienda: no
         (v_t1, '2026-12-14', pg_temp.prod('Prueba Flor A'), pg_temp.fmt('Prueba Flor', '4 gr'), -4, 'venta', null),
         (v_t2, '2026-12-14', pg_temp.prod('Prueba Flor B'), pg_temp.fmt('Prueba Flor', '4 gr'), -2, 'venta', null);
  r := motor.datos_stock_app(pg_temp.a('19:30'));
  perform pg_temp.comprobar('Las 4 semanas: del 24/11 al 21/12', r ->> 'desde' = '2026-11-24' and r ->> 'hasta' = '2026-12-21', r::text);
  select x into l from jsonb_array_elements(r -> 'lineas') x where x ->> 'producto' = 'Prueba Hash Uno' and x ->> 'formato' = '4 gr';
  perform pg_temp.comprobar('Hash 4 gr: (100 + 20 + 20 + 20 + 7) / 4 = 41,75 cajas a la semana; 11 en el almacén',
    (l ->> 'consumo')::numeric = 41.75 and (l ->> 'cajas')::numeric = 11 and l ->> 'por_categoria' = 'false', coalesce(l::text, r::text));
  -- R3 (r3.ts, sin cambios): cajas = ⌈(35 × consumo − 100 × cajas) / 100⌉ si es más de 0.
  v_cajas := greatest(ceil((35 * (l ->> 'consumo')::numeric - 100 * (l ->> 'cajas')::numeric) / 100), 0);
  perform pg_temp.comprobar('… y con R3: objetivo 35 % de 41,75 = 14,61; tiene 11 → haz 4', v_cajas = 4, v_cajas::text);
  select x into l from jsonb_array_elements(r -> 'lineas') x where x ->> 'producto' = 'Prueba Hash Uno' and x ->> 'formato' = '10 gr';
  perform pg_temp.comprobar('Hash 10 gr: sin salidas, consumo 0; 1 en el almacén', (l ->> 'consumo')::numeric = 0 and (l ->> 'cajas')::numeric = 1, l::text);
  select x into l from jsonb_array_elements(r -> 'lineas') x where x ->> 'categoria' = 'Prueba Flor';
  perform pg_temp.comprobar('La categoría por categoría va junta: (4 + 2) / 4 = 1,5; cajas 8 + 1; sus variedades con su granel',
    l ->> 'producto' = 'Prueba Flor' and l ->> 'por_categoria' = 'true' and l ->> 'producto_id' is null
    and (l ->> 'consumo')::numeric = 1.5 and (l ->> 'cajas')::numeric = 9
    and (select jsonb_agg(jsonb_build_array(v ->> 'producto', (v ->> 'granel')::numeric)) from jsonb_array_elements(l -> 'variedades') v)
        = '[["Prueba Flor A", 992], ["Prueba Flor B", 290]]'
    and (select count(*) from jsonb_array_elements(r -> 'lineas') x where x ->> 'categoria' = 'Prueba Flor') = 1, coalesce(l::text, r::text));
  perform pg_temp.comprobar('Lo que se vende por unidad no está en el +35 %; el granel, sí',
    not exists (select 1 from jsonb_array_elements(r -> 'lineas') x where x ->> 'producto' = 'Prueba Crema')
    and exists (select 1 from jsonb_array_elements(r -> 'granel') g where g ->> 'producto' = 'Prueba Hash Uno' and (g ->> 'gramos')::numeric = 670), r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 11. Permisos y el ajuste otra vez en false
-- ---------------------------------------------------------------------------
insert into _v values ('mp_uno', to_jsonb(pg_temp.mp('Prueba MP Uno'))), ('crema', to_jsonb(pg_temp.prod('Prueba Crema')));
select pg_temp.como(pg_temp.op());
do $$
declare v jsonb;
begin
  v := public.opciones_entrada_almacen();
  perform pg_temp.comprobar('Operario: las opciones por la API', v ? 'granel' and v ? 'unidades' and v ? 'materias_primas', v::text);
  v := public.anadir_entrada_almacen(gen_random_uuid(), 'materia_prima',
         materia_prima_id => (select (x.v #>> '{}')::uuid from _v x where x.k = 'mp_uno'), cantidad => 3);
  perform pg_temp.comprobar('Operario: añadir entrada por la API', v -> 'entrada' ->> 'texto' = 'Prueba MP Uno', v::text);
  v := jsonb_build_array(public.stock_almacen(), public.merma_almacen('2026-12-01', '2026-12-31'), public.nombres_hoja(),
                         public.guardar_nombre_hoja('X', (select (x.v #>> '{}')::uuid from _v x where x.k = 'crema')));
  perform pg_temp.comprobar('Operario: el stock, la merma y los nombres de la hoja → NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') from jsonb_array_elements(v) x), v::text);
  begin
    insert into public.entradas_almacen (id_cliente, tipo, materia_prima_id, cantidad, persona_id, registrada_en)
    values (gen_random_uuid(), 'materia_prima', (select (x.v #>> '{}')::uuid from _v x where x.k = 'mp_uno'), 1, pg_temp.op(), now());
    perform pg_temp.comprobar('Nadie escribe directamente en las tablas', false);
  exception when insufficient_privilege then
    perform pg_temp.comprobar('Nadie escribe directamente en las tablas', true);
  end;
  perform pg_temp.comprobar('El operario no lee las tablas nuevas', not exists (select 1 from public.entradas_almacen));
end $$;
reset role;

select pg_temp.como(pg_temp.adm());
do $$
declare v jsonb;
begin
  v := public.stock_almacen();
  perform pg_temp.comprobar('Administración: el stock por la API', v ? 'cajas' and v ? 'gramos' and v ? 'sin_recuento', v::text);
  v := public.merma_almacen('2026-12-22', '2026-12-22');
  perform pg_temp.comprobar('Administración: la merma por la API',
    exists (select 1 from jsonb_array_elements(v -> 'lineas') l where l ->> 'texto' = 'Prueba Flor B'), v::text);
  perform pg_temp.comprobar('La merma con fechas al revés o sin fechas → error',
    pg_temp.mensaje(public.merma_almacen('2026-12-22', '2026-12-01')) = 'Elige las fechas: desde y hasta (un año como mucho).'
    and pg_temp.mensaje(public.merma_almacen(null, null)) = 'Elige las fechas: desde y hasta (un año como mucho).');
  v := public.nombres_hoja();
  perform pg_temp.comprobar('Administración: los nombres de la hoja por la API', v ? 'nombres' and v ? 'sin_catalogo', v::text);
  v := public.variedades_elemento(gen_random_uuid());
  perform pg_temp.comprobar('Administración: las variedades del operario → NO_AUTORIZADO', pg_temp.codigo(v) = 'NO_AUTORIZADO', v::text);
  perform pg_temp.comprobar('Administración lee las tablas nuevas',
    exists (select 1 from public.entradas_almacen) and exists (select 1 from public.produccion_variedades));
end $$;
reset role;

do $$
declare r jsonb;
begin
  perform pg_temp.activar(false);
  r := jsonb_build_array(pg_temp.entrada('90', 'materia_prima', null, null, pg_temp.mp('Prueba MP Uno'), 1, null, '20:00'),
                         motor.recuento_almacen_de(pg_temp.op(), pg_temp.tarea('recuento_tarde')));
  perform pg_temp.comprobar('Con el ajuste otra vez en false: añadir entrada y el recuento → NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') from jsonb_array_elements(r) x), r::text);
end $$;

select n, prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
