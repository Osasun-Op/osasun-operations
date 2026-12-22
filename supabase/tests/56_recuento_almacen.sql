-- Prueba 56 · Stock del almacén: el recuento del operario en la app (T-0023 · parte A; propietario, 15 y 16/12/2026).
-- Con el operario de pruebas el martes 22/12/2026 y un catálogo de prueba propio (categoría, productos y materias
-- primas inventados). No depende de los productos ni de las materias primas que haya: las líneas que no son de la
-- prueba se mandan con 0 y solo se comprueban las propias.
--   - con el ajuste stock_almacen_activo en false (como está): la tarea de recuento, como hoy, y las funciones nuevas
--     del operario dan NO_AUTORIZADO;
--   - la marca «Se pesa a granel» en guardar_producto y catalogo_productos (y en el registro);
--   - materias primas: crear, cambiar, desactivar (no se borran), errores y registro;
--   - con el ajuste en true: las líneas (cajas por categoría; después gramos: granel y materias primas), sin cifras;
--     primero las cajas y después los gramos; errores; guardar sin duplicar (id_cliente); terminar sin guardar pide
--     motivo; al guardar lo último, la tarea queda hecha; el stock queda fijado; la lectura del último recuento;
--   - permisos.
-- T-0024 · parte A: el segundo recuento (sección 7) cuenta todo y pide la segunda vuelta de lo que no cuadra.
-- Transacción deshecha.

begin;
-- Aísla la prueba de las jornadas reales del operario de pruebas. Se deshace al final.
update public.tareas set estado = 'hecha'
 where estado in ('pendiente', 'en_curso', 'bloqueada')
   and jornada_id in (select id from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001');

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
create function pg_temp.fmt(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_formatos where categoria_id = pg_temp.cat('Prueba Almacén') and nombre = p_nombre $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.mp(p_nombre text) returns uuid language sql as $$
  select id from public.materias_primas where nombre = p_nombre $$;
create function pg_temp.tarea(p_clave text) returns uuid language sql as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = pg_temp.op() and j.fecha = '2026-12-22' and t.clave = p_clave $$;
create function pg_temp.en_curso(p_clave text) returns void language sql as $$
  update public.tareas set estado = 'en_curso', iniciada_en = pg_temp.a('12:45') where id = pg_temp.tarea(p_clave) $$;
create function pg_temp.activar(p_valor boolean) returns void language sql as $$
  update public.configuracion set valor = to_jsonb(p_valor)
   where clave = 'stock_almacen_activo' and centro_id in (select id from public.centros_trabajo where tipo = 'almacen') $$;
-- Las líneas de un grupo («Prueba Almacén» o «Materias primas»), en orden: [texto, ...].
create function pg_temp.textos(p_grupos jsonb, p_categoria text) returns jsonb language sql as $$
  select coalesce(jsonb_agg(l ->> 'texto' order by o), '[]')
    from jsonb_array_elements(p_grupos) g, jsonb_array_elements(g -> 'lineas') with ordinality x(l, o)
   where g ->> 'categoria' = p_categoria $$;
-- Todas las cajas para guardar: las de la prueba con su cifra (p_cifras: {«texto»: cajas}) y las demás con 0.
create function pg_temp.cajas(p_cifras jsonb, p_quitar text default null, p_extra jsonb default '[]') returns jsonb
language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('producto_id', e.producto_id, 'formato_id', e.formato_id,
                                               'cajas', coalesce(p_cifras -> (p.nombre || ' ' || f.nombre), '0'))), '[]')
         || p_extra
    from motor.lineas_almacen_cajas() e
    join public.catalogo_productos p on p.id = e.producto_id join public.catalogo_formatos f on f.id = e.formato_id
   where p_quitar is null or p.nombre || ' ' || f.nombre <> p_quitar $$;
-- Todos los gramos para guardar: los de la prueba con su cifra (p_cifras: {«nombre»: gramos}) y los demás con 0.
create function pg_temp.gramos(p_cifras jsonb, p_quitar text default null) returns jsonb language sql as $$
  select coalesce(jsonb_agg(case when e.tipo = 'granel'
                                 then jsonb_build_object('producto_id', e.producto_id,
                                                         'gramos', coalesce(p_cifras -> p.nombre, '0'))
                                 else jsonb_build_object('materia_prima_id', e.materia_prima_id,
                                                         'gramos', coalesce(p_cifras -> m.nombre, '0')) end), '[]')
    from motor.lineas_almacen_gramos() e
    left join public.catalogo_productos p on p.id = e.producto_id
    left join public.materias_primas m on m.id = e.materia_prima_id
   where p_quitar is null or coalesce(p.nombre, m.nombre) <> p_quitar $$;
create function pg_temp.guardar(p_id text, p_clave text, p_parte text, p_lineas jsonb, p_hora text) returns jsonb
language sql as $$
  select motor.guardar_recuento_almacen_de(pg_temp.op(), ('00000000-0000-4000-c056-' || lpad(p_id, 12, '0'))::uuid,
                                           pg_temp.tarea(p_clave), p_parte, p_lineas, pg_temp.a(p_hora)) $$;
-- Ninguna línea de la pantalla del operario trae cifras.
create function pg_temp.sin_cifras(j jsonb) returns boolean language sql as $$
  select not jsonb_path_exists(j, '$.**.lineas[*] ? (exists(@.cajas) || exists(@.gramos))') $$;

select motor.generar_jornada(pg_temp.op(), '2026-12-22') is not null as jornada;
-- Si la jornada ya existía (en el proyecto de pruebas el mismo 22/12), el aislamiento de arriba ha cerrado sus tareas:
-- las de recuento vuelven a estar sin empezar.
update public.tareas set estado = 'pendiente', iniciada_en = null, terminada_en = null, resultado = null
 where id in (pg_temp.tarea('recuento_manana'), pg_temp.tarea('recuento_tarde'));

-- ---------------------------------------------------------------------------
-- 1. Con el ajuste en false, como hoy
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  perform pg_temp.comprobar('El ajuste stock_almacen_activo está en false (en el almacén)',
    not motor.stock_almacen_activo()
    and exists (select 1 from public.configuracion k join public.centros_trabajo c on c.id = k.centro_id and c.tipo = 'almacen'
                 where k.clave = 'stock_almacen_activo' and k.valor = 'false'::jsonb));
  perform pg_temp.comprobar('Preparación: el 22/12 tiene «recuento_manana» y «recuento_tarde» (contenido recuento)',
    pg_temp.tarea('recuento_manana') is not null and pg_temp.tarea('recuento_tarde') is not null);
  perform pg_temp.en_curso('recuento_manana');
  perform pg_temp.comprobar('Con false, la tarea de recuento no trae líneas (sin la clave recuento)',
    not motor.tarea_json(pg_temp.tarea('recuento_manana')) ? 'recuento');
  r := motor.recuento_almacen_de(pg_temp.op(), pg_temp.tarea('recuento_manana'));
  perform pg_temp.comprobar('Con false, ver el recuento → NO_AUTORIZADO',
    pg_temp.codigo(r) = 'NO_AUTORIZADO'
    and pg_temp.mensaje(r) = 'El recuento del almacén en la app todavía no está activado.', r::text);
  r := pg_temp.guardar('1', 'recuento_manana', 'cajas', '[]', '12:50');
  perform pg_temp.comprobar('Con false, guardar el recuento → NO_AUTORIZADO',
    pg_temp.codigo(r) = 'NO_AUTORIZADO' and not exists (select 1 from public.recuentos_almacen), r::text);
  r := motor.terminar_tarea_de(pg_temp.op(), pg_temp.tarea('recuento_manana'), null, null, pg_temp.a('13:00'));
  perform pg_temp.comprobar('Con false, la tarea de recuento se termina como hoy (sin motivo)',
    r -> 'tarea' ->> 'estado' = 'hecha', r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 2. «Se pesa a granel» en el catálogo
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  f4 uuid;
  f10 uuid;
begin
  perform motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba Almacén', null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Almacén'), 'P4', 10, null, null, null);
  perform motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Almacén'), 'P10', 20, null, null, null);
  f4 := pg_temp.fmt('P4');
  f10 := pg_temp.fmt('P10');
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Almacén'), 'Prueba Uno', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4), jsonb_build_object('formato_id', f10)), null, true);
  perform pg_temp.comprobar('Producto nuevo con «Se pesa a granel»: catalogo_productos trae se_pesa_granel true',
    exists (select 1 from jsonb_array_elements(r -> 'categorias') c, jsonb_array_elements(c -> 'productos') p
             where p ->> 'nombre' = 'Prueba Uno' and (p -> 'se_pesa_granel') = 'true'::jsonb), r::text);
  perform pg_temp.comprobar('… y en el registro (se_pesa_granel true, granel_anterior null)',
    (select datos -> 'se_pesa_granel' = 'true'::jsonb and datos -> 'granel_anterior' = 'null'::jsonb
       from public.registro_eventos where tipo = 'producto_guardado' and datos ->> 'nombre' = 'Prueba Uno' order by id desc limit 1));
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Almacén'), 'Prueba Dos', 'venta',
            jsonb_build_array(jsonb_build_object('formato_id', f4)), null);
  perform pg_temp.comprobar('Producto nuevo sin decir nada: no se pesa a granel (también con 7 parámetros, como antes)',
    not (select se_pesa_granel from public.catalogo_productos where id = pg_temp.prod('Prueba Dos')));
  perform motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Prueba Dos'), pg_temp.cat('Prueba Almacén'), 'Prueba Dos',
            'venta', jsonb_build_array(jsonb_build_object('formato_id', f4)), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Prueba Dos'), pg_temp.cat('Prueba Almacén'), 'Prueba Dos',
            'venta', jsonb_build_array(jsonb_build_object('formato_id', f4)), null, null);
  perform pg_temp.comprobar('Marcarla y después guardar sin decir nada: se queda marcada',
    (select se_pesa_granel from public.catalogo_productos where id = pg_temp.prod('Prueba Dos')));
  perform motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Prueba Dos'), pg_temp.cat('Prueba Almacén'), 'Prueba Dos',
            'venta', jsonb_build_array(jsonb_build_object('formato_id', f4)), null, false);
  perform pg_temp.comprobar('Quitarla: no; el registro guarda la de antes (true) y la nueva (false)',
    not (select se_pesa_granel from public.catalogo_productos where id = pg_temp.prod('Prueba Dos'))
    and (select datos -> 'se_pesa_granel' = 'false'::jsonb and datos -> 'granel_anterior' = 'true'::jsonb
           from public.registro_eventos where tipo = 'producto_guardado' and datos ->> 'nombre' = 'Prueba Dos'
          order by id desc limit 1));
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Almacén'), 'Prueba Tres', 'regalo',
            jsonb_build_array(jsonb_build_object('formato_id', f10)), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Almacén'), 'Prueba Cuatro', 'desactivado',
            jsonb_build_array(jsonb_build_object('formato_id', f4)), null, true);
  perform motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba Almacén'), 'Prueba Cinco', 'venta',
            jsonb_build_array(jsonb_build_object('formato_id', f4), jsonb_build_object('formato_id', f10)), null);
  perform motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Prueba Cinco'), pg_temp.cat('Prueba Almacén'), 'Prueba Cinco',
            'venta', jsonb_build_array(jsonb_build_object('formato_id', f4)), null);
  perform pg_temp.comprobar('Preparación: Tres (solo regalo, granel), Cuatro (desactivado, granel) y Cinco (P10 quitado)',
    pg_temp.prod('Prueba Tres') is not null and pg_temp.prod('Prueba Cuatro') is not null
    and not (select activo from public.catalogo_producto_formatos where producto_id = pg_temp.prod('Prueba Cinco') and formato_id = f10));
end $$;

-- ---------------------------------------------------------------------------
-- 3. Materias primas
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_max int := (select coalesce(max(orden), 0) from public.materias_primas);
begin
  r := motor.guardar_materia_prima_de(pg_temp.adm(), null, '  Prueba Destilado  ', null, null);
  perform pg_temp.comprobar('Materia prima nueva: sin espacios en los extremos, al final y activa; devuelve la lista',
    exists (select 1 from jsonb_array_elements(r -> 'materias_primas') m
             where m ->> 'nombre' = 'Prueba Destilado' and (m ->> 'orden')::int = v_max + 10 and (m -> 'activa') = 'true'::jsonb), r::text);
  perform pg_temp.comprobar('… queda en el registro con quién',
    exists (select 1 from public.registro_eventos where tipo = 'materia_prima_guardada' and persona_id = pg_temp.adm()
               and datos ->> 'nombre' = 'Prueba Destilado' and (datos ->> 'nueva')::boolean));
  r := motor.guardar_materia_prima_de(pg_temp.adm(), null, 'PRUEBA destilado', null, null);
  perform pg_temp.comprobar('Repetida (mayúsculas y espacios) → error',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS' and pg_temp.mensaje(r) = 'Ya hay una materia prima con ese nombre.', r::text);
  r := motor.guardar_materia_prima_de(pg_temp.adm(), null, '   ', null, null);
  perform pg_temp.comprobar('Sin nombre → error', pg_temp.mensaje(r) = 'Escribe el nombre de la materia prima.', r::text);
  r := motor.guardar_materia_prima_de(pg_temp.adm(), gen_random_uuid(), 'Otra', null, null);
  perform pg_temp.comprobar('Que no existe → NO_ENCONTRADO', pg_temp.codigo(r) = 'NO_ENCONTRADO', r::text);
  perform motor.guardar_materia_prima_de(pg_temp.adm(), null, 'Prueba Kief', null, null);
  r := motor.guardar_materia_prima_de(pg_temp.adm(), pg_temp.mp('Prueba Kief'), null, null, false);
  perform pg_temp.comprobar('Desactivar (sin mandar el nombre): sigue en la lista, desactivada; no se borra',
    exists (select 1 from jsonb_array_elements(r -> 'materias_primas') m
             where m ->> 'nombre' = 'Prueba Kief' and (m -> 'activa') = 'false'::jsonb)
    and (select datos -> 'activa_anterior' = 'true'::jsonb from public.registro_eventos
          where tipo = 'materia_prima_guardada' and datos ->> 'nombre' = 'Prueba Kief' order by id desc limit 1), r::text);
  r := motor.guardar_materia_prima_de(pg_temp.adm(), pg_temp.mp('Prueba Destilado'), 'Prueba Destilado', v_max + 30, null);
  perform pg_temp.comprobar('Cambiar el orden; la lista va por orden',
    (select jsonb_agg(m ->> 'nombre') from jsonb_array_elements(r -> 'materias_primas') m where m ->> 'nombre' like 'Prueba %')
      = '["Prueba Kief", "Prueba Destilado"]' and r = motor.materias_primas_de(), r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 4. Con el ajuste en true: las líneas, sin cifras
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  t jsonb;
begin
  perform pg_temp.activar(true);
  perform pg_temp.comprobar('Ajuste en true', motor.stock_almacen_activo());
  t := motor.tarea_json(pg_temp.tarea('recuento_tarde'));
  r := t -> 'recuento';
  perform pg_temp.comprobar('La tarea de recuento trae el recuento: estado cajas, con las líneas de cajas y de gramos',
    r ->> 'estado' = 'cajas' and (r ->> 'lineas_cajas')::int = (select count(*) from motor.lineas_almacen_cajas())
    and (r ->> 'lineas_gramos')::int = (select count(*) from motor.lineas_almacen_gramos())
    and r -> 'cajas_en' = 'null'::jsonb, r::text);
  perform pg_temp.comprobar('Cajas de la prueba: cada producto activo en cada formato activo, en el orden del catálogo (no el desactivado ni el formato quitado)',
    pg_temp.textos(r -> 'cajas', 'Prueba Almacén')
      = '["Prueba Uno P4", "Prueba Uno P10", "Prueba Dos P4", "Prueba Tres P10", "Prueba Cinco P4"]', r::text);
  perform pg_temp.comprobar('La línea de cajas lleva producto_id, formato_id, producto, formato y texto, sin cifra',
    (select l from jsonb_array_elements(r -> 'cajas') g, jsonb_array_elements(g -> 'lineas') l
      where l ->> 'texto' = 'Prueba Uno P4')
      = jsonb_build_object('producto_id', pg_temp.prod('Prueba Uno'), 'formato_id', pg_temp.fmt('P4'), 'producto', 'Prueba Uno',
                           'formato', 'P4', 'texto', 'Prueba Uno P4'), r::text);
  perform pg_temp.comprobar('Gramos: el granel de la prueba (los activos con la marca), por categoría',
    pg_temp.textos(r -> 'gramos', 'Prueba Almacén') = '["Prueba Uno", "Prueba Tres"]', r::text);
  perform pg_temp.comprobar('… y al final las materias primas activas (la desactivada no)',
    (r -> 'gramos' -> -1 ->> 'categoria') = 'Materias primas'
    and pg_temp.textos(r -> 'gramos', 'Materias primas') -> -1 = '"Prueba Destilado"'
    and not pg_temp.textos(r -> 'gramos', 'Materias primas') ? 'Prueba Kief', r::text);
  perform pg_temp.comprobar('La línea de gramos lleva tipo, producto_id o materia_prima_id y texto, sin cifra',
    (select l from jsonb_array_elements(r -> 'gramos') g, jsonb_array_elements(g -> 'lineas') l where l ->> 'texto' = 'Prueba Uno')
      = jsonb_build_object('tipo', 'granel', 'producto_id', pg_temp.prod('Prueba Uno'), 'materia_prima_id', null, 'texto', 'Prueba Uno')
    and (select l from jsonb_array_elements(r -> 'gramos') g, jsonb_array_elements(g -> 'lineas') l where l ->> 'texto' = 'Prueba Destilado')
      = jsonb_build_object('tipo', 'materia_prima', 'producto_id', null, 'materia_prima_id', pg_temp.mp('Prueba Destilado'),
                           'texto', 'Prueba Destilado'), r::text);
  perform pg_temp.comprobar('A ciegas: ninguna línea trae cifras', pg_temp.sin_cifras(t), r::text);
  perform pg_temp.comprobar('recuento_almacen da lo mismo que la tarea',
    motor.recuento_almacen_de(pg_temp.op(), pg_temp.tarea('recuento_tarde')) = jsonb_build_object('recuento', r));
  perform pg_temp.comprobar('Las demás tareas no traen recuento; una que no es de recuento → NO_ENCONTRADO',
    not motor.tarea_json(pg_temp.tarea('pegar_reparto')) ? 'recuento'
    and pg_temp.codigo(motor.recuento_almacen_de(pg_temp.op(), pg_temp.tarea('pegar_reparto'))) = 'NO_ENCONTRADO');
  perform pg_temp.comprobar('Otra persona → NO_ENCONTRADO',
    pg_temp.codigo(motor.recuento_almacen_de(pg_temp.adm(), pg_temp.tarea('recuento_tarde'))) = 'NO_ENCONTRADO');
end $$;

-- ---------------------------------------------------------------------------
-- 5. Guardar las cajas
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_n int := (select count(*) from motor.lineas_almacen_cajas());
  v_g int := (select count(*) from motor.lineas_almacen_gramos());
  v_cifras jsonb := '{"Prueba Uno P4": 7, "Prueba Uno P10": 0, "Prueba Dos P4": 12, "Prueba Tres P10": 3, "Prueba Cinco P4": 1}';
begin
  r := pg_temp.guardar('2', 'recuento_tarde', 'cajas', pg_temp.cajas(v_cifras), '18:15');
  perform pg_temp.comprobar('Con la tarea sin empezar → «Empieza primero la tarea.»',
    pg_temp.codigo(r) = 'ESTADO_NO_VALIDO' and pg_temp.mensaje(r) = 'Empieza primero la tarea.', r::text);
  perform pg_temp.en_curso('recuento_tarde');
  r := pg_temp.guardar('2', 'recuento_tarde', 'gramos', pg_temp.gramos('{}'), '18:16');
  perform pg_temp.comprobar('Los gramos antes que las cajas → error',
    pg_temp.mensaje(r) = 'Primero las cajas: guárdalas y después lo que se pesa.', r::text);
  r := pg_temp.guardar('2', 'recuento_tarde', 'botes', '[]', '18:16');
  perform pg_temp.comprobar('Una parte que no existe → error', pg_temp.mensaje(r) = 'La parte del recuento es «cajas» o «gramos».', r::text);
  r := pg_temp.guardar('2', 'recuento_tarde', 'cajas', '{}', '18:16');
  perform pg_temp.comprobar('Sin lista → error', pg_temp.mensaje(r) = 'El recuento tiene que ser una lista de líneas.', r::text);
  r := pg_temp.guardar('2', 'recuento_tarde', 'cajas', pg_temp.cajas(v_cifras, 'Prueba Tres P10'), '18:20');
  perform pg_temp.comprobar('Falta una línea → error que la nombra, con faltan por categoría',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS' and pg_temp.mensaje(r) like 'Faltan por contar: %Prueba Tres P10%'
    and r #> '{error,faltan}' = jsonb_build_array(jsonb_build_object('categoria', 'Prueba Almacén', 'lineas', jsonb_build_array(
          jsonb_build_object('producto_id', pg_temp.prod('Prueba Tres'), 'formato_id', pg_temp.fmt('P10'), 'producto', 'Prueba Tres',
                             'formato', 'P10', 'texto', 'Prueba Tres P10')))), r::text);
  r := pg_temp.guardar('2', 'recuento_tarde', 'cajas', pg_temp.cajas(v_cifras, null, jsonb_build_array(jsonb_build_object(
         'producto_id', pg_temp.prod('Prueba Cuatro'), 'formato_id', pg_temp.fmt('P4'), 'cajas', 2))), '18:20');
  perform pg_temp.comprobar('Una línea que no está (producto desactivado) → error',
    pg_temp.mensaje(r) = 'Hay líneas que no están en el recuento: vuelve a abrirlo.', r::text);
  r := pg_temp.guardar('2', 'recuento_tarde', 'cajas', pg_temp.cajas(v_cifras, null, jsonb_build_array(jsonb_build_object(
         'producto_id', pg_temp.prod('Prueba Uno'), 'formato_id', pg_temp.fmt('P4'), 'cajas', 7))), '18:20');
  perform pg_temp.comprobar('Una línea repetida → error', pg_temp.mensaje(r) = 'Hay líneas repetidas.', r::text);
  perform pg_temp.comprobar('Cajas que no valen (-1, 2,5, 10000 o texto) → error',
    (select bool_and(pg_temp.mensaje(pg_temp.guardar('2', 'recuento_tarde', 'cajas',
                       pg_temp.cajas(v_cifras || jsonb_build_object('Prueba Uno P4', c)), '18:20'))
                     = 'Cada línea lleva el producto, el formato y las cajas contadas (de 0 a 9999).')
       from jsonb_array_elements('[-1, 2.5, 10000, "7"]') c));
  perform pg_temp.comprobar('Nada de lo anterior guarda nada', not exists (select 1 from public.recuentos_almacen));

  r := motor.terminar_tarea_de(pg_temp.op(), pg_temp.tarea('recuento_tarde'), null, null, pg_temp.a('18:22'));
  perform pg_temp.comprobar('Terminar la tarea sin guardar el recuento → ELEMENTOS_PENDIENTES (cajas y gramos), pide motivo',
    pg_temp.codigo(r) = 'ELEMENTOS_PENDIENTES' and (r #>> '{error,pendientes}')::int = v_n + v_g
    and pg_temp.mensaje(r) = 'Falta guardar el recuento (las cajas y lo que se pesa). Escribe el motivo para terminarla así.', r::text);

  r := pg_temp.guardar('2', 'recuento_tarde', 'cajas', pg_temp.cajas(v_cifras), '18:30');
  insert into _v values ('cajas', r);
  perform pg_temp.comprobar('Guardar las cajas: el recuento pasa a gramos; ya no quedan cajas; la tarea sigue en curso',
    r ->> 'ya_guardado' = 'false' and r -> 'recuento' ->> 'estado' = 'gramos' and r -> 'recuento' -> 'cajas' = '[]'
    and (r -> 'recuento' ->> 'lineas_gramos')::int = v_g and r -> 'tarea' ->> 'estado' = 'en_curso'
    and r -> 'recuento' ->> 'cajas_en' is not null and pg_temp.sin_cifras(r -> 'recuento') and r ? 'tarea_activa', r::text);
  perform pg_temp.comprobar('Quedan guardadas todas las líneas de cajas con lo contado, a las 18:30',
    (select count(*) from public.recuento_almacen_lineas where tipo = 'cajas') = v_n
    and (select cajas_en from public.recuentos_almacen where tarea_id = pg_temp.tarea('recuento_tarde')) = pg_temp.a('18:30')
    and (select cantidad from public.recuento_almacen_lineas
          where producto_id = pg_temp.prod('Prueba Dos') and formato_id = pg_temp.fmt('P4')) = 12);
  perform pg_temp.comprobar('… y en el registro (recuento_almacen_guardado, parte cajas)',
    exists (select 1 from public.registro_eventos where tipo = 'recuento_almacen_guardado' and persona_id = pg_temp.op()
               and tarea_id = pg_temp.tarea('recuento_tarde') and datos ->> 'parte' = 'cajas' and (datos ->> 'lineas')::int = v_n));
  r := pg_temp.guardar('2', 'recuento_tarde', 'cajas', pg_temp.cajas(v_cifras), '18:31');
  perform pg_temp.comprobar('Repetir con el mismo id_cliente: ya_guardado, sin duplicar',
    r ->> 'ya_guardado' = 'true' and r -> 'recuento' = (select v -> 'recuento' from _v where k = 'cajas')
    and (select count(*) from public.recuento_almacen_lineas) = v_n and (select count(*) from public.recuentos_almacen) = 1
    and (select count(*) from public.registro_eventos where tipo = 'recuento_almacen_guardado') = 1, r::text);
  r := pg_temp.guardar('2', 'recuento_tarde', 'gramos', pg_temp.gramos('{}'), '18:31');
  perform pg_temp.comprobar('El id_cliente de las cajas para los gramos → error', pg_temp.mensaje(r) = 'Ese id_cliente ya se ha usado.', r::text);
  r := pg_temp.guardar('3', 'recuento_tarde', 'cajas', pg_temp.cajas(v_cifras), '18:31');
  perform pg_temp.comprobar('Otras cajas con otro id_cliente → error (una sola vuelta)',
    pg_temp.mensaje(r) = 'Las cajas ya están guardadas: ahora lo que se pesa.', r::text);
  r := motor.terminar_tarea_de(pg_temp.op(), pg_temp.tarea('recuento_tarde'), null, null, pg_temp.a('18:32'));
  perform pg_temp.comprobar('Terminar con las cajas guardadas → pide motivo; quedan los gramos',
    pg_temp.codigo(r) = 'ELEMENTOS_PENDIENTES' and (r #>> '{error,pendientes}')::int = v_g, r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 6. Guardar los gramos: la tarea queda hecha y el stock fijado
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_n int := (select count(*) from motor.lineas_almacen_cajas());
  v_g int := (select count(*) from motor.lineas_almacen_gramos());
  v_cifras jsonb := '{"Prueba Uno": 1250.5, "Prueba Tres": 0, "Prueba Destilado": 300.25}';
  v_ultimo jsonb;
begin
  r := pg_temp.guardar('3', 'recuento_tarde', 'gramos', pg_temp.gramos(v_cifras, 'Prueba Destilado'), '18:40');
  perform pg_temp.comprobar('Falta una materia prima → error que la nombra',
    pg_temp.mensaje(r) like 'Faltan por pesar: %Prueba Destilado%'
    and r #> '{error,faltan}' -> -1 ->> 'categoria' = 'Materias primas', r::text);
  r := pg_temp.guardar('3', 'recuento_tarde', 'gramos', pg_temp.gramos(v_cifras) || jsonb_build_array(jsonb_build_object(
         'materia_prima_id', pg_temp.mp('Prueba Kief'), 'gramos', 5)), '18:40');
  perform pg_temp.comprobar('Una materia prima desactivada → error', pg_temp.mensaje(r) = 'Hay líneas que no están en el recuento: vuelve a abrirlo.', r::text);
  r := pg_temp.guardar('3', 'recuento_tarde', 'gramos', pg_temp.gramos(v_cifras) || jsonb_build_array(jsonb_build_object(
         'producto_id', pg_temp.prod('Prueba Uno'), 'gramos', 5)), '18:40');
  perform pg_temp.comprobar('Una línea repetida → error', pg_temp.mensaje(r) = 'Hay líneas repetidas.', r::text);
  perform pg_temp.comprobar('Gramos que no valen (negativos, tres decimales, texto o producto y materia prima a la vez) → error',
    (select bool_and(pg_temp.mensaje(pg_temp.guardar('3', 'recuento_tarde', 'gramos', g, '18:40'))
                     = 'Cada línea lleva el producto o la materia prima y los gramos (de 0 en adelante, con dos decimales como mucho).')
       from (select pg_temp.gramos(v_cifras || '{"Prueba Uno": -1}') g
             union all select pg_temp.gramos(v_cifras || '{"Prueba Uno": 1.255}')
             union all select pg_temp.gramos(v_cifras) || jsonb_build_array(jsonb_build_object('producto_id', pg_temp.prod('Prueba Uno'), 'gramos', '5'))
             union all select pg_temp.gramos(v_cifras) || jsonb_build_array(jsonb_build_object(
               'producto_id', pg_temp.prod('Prueba Tres'), 'materia_prima_id', pg_temp.mp('Prueba Kief'), 'gramos', 5))) x));

  r := pg_temp.guardar('3', 'recuento_tarde', 'gramos', pg_temp.gramos(v_cifras), '18:45');
  perform pg_temp.comprobar('Guardar los gramos: recuento cerrado y la tarea hecha a las 18:45, con su resultado',
    r ->> 'ya_guardado' = 'false' and r -> 'recuento' ->> 'estado' = 'cerrado' and r -> 'recuento' -> 'gramos' = '[]'
    and r -> 'tarea' ->> 'estado' = 'hecha' and (r -> 'tarea' ->> 'terminada_en')::timestamptz = pg_temp.a('18:45')
    and (select resultado from public.tareas where id = pg_temp.tarea('recuento_tarde'))
        = 'Recuento en la app: ' || v_n || ' líneas de cajas y ' || v_g || ' de gramos'
    and r ? 'tarea_activa', r::text);
  perform pg_temp.comprobar('… en el registro: los gramos y la tarea terminada',
    exists (select 1 from public.registro_eventos where tipo = 'recuento_almacen_guardado' and datos ->> 'parte' = 'gramos'
               and (datos ->> 'lineas')::int = v_g)
    and exists (select 1 from public.registro_eventos where tipo = 'tarea_terminada' and tarea_id = pg_temp.tarea('recuento_tarde')));
  r := pg_temp.guardar('3', 'recuento_tarde', 'gramos', pg_temp.gramos(v_cifras), '18:50');
  perform pg_temp.comprobar('Repetir los gramos con el mismo id_cliente: ya_guardado, sin duplicar',
    r ->> 'ya_guardado' = 'true' and (select count(*) from public.recuento_almacen_lineas) = v_n + v_g, r::text);
  r := pg_temp.guardar('4', 'recuento_tarde', 'gramos', pg_temp.gramos(v_cifras), '18:50');
  perform pg_temp.comprobar('Con el recuento cerrado, otro envío → «El recuento ya está guardado.»',
    pg_temp.mensaje(r) = 'El recuento ya está guardado.', r::text);

  perform pg_temp.comprobar('Stock fijado: cajas por producto y formato, desde las 18:30',
    exists (select 1 from motor.stock_almacen_contado() s
             where s.tipo = 'cajas' and s.producto_id = pg_temp.prod('Prueba Uno') and s.formato_id = pg_temp.fmt('P4')
               and s.cantidad = 7 and s.contado_en = pg_temp.a('18:30')));
  perform pg_temp.comprobar('Stock fijado: gramos de granel por producto y por materia prima, desde las 18:45',
    exists (select 1 from motor.stock_almacen_contado() s where s.tipo = 'granel' and s.producto_id = pg_temp.prod('Prueba Uno')
               and s.cantidad = 1250.5 and s.contado_en = pg_temp.a('18:45'))
    and exists (select 1 from motor.stock_almacen_contado() s where s.tipo = 'materia_prima'
                   and s.materia_prima_id = pg_temp.mp('Prueba Destilado') and s.cantidad = 300.25));

  v_ultimo := motor.ultimo_recuento_almacen_de();
  perform pg_temp.comprobar('Último recuento (Administración): el de la tarea, cerrado, con sus horas y quién',
    v_ultimo -> 'recuento' ->> 'tarea_id' = pg_temp.tarea('recuento_tarde')::text and v_ultimo -> 'recuento' ->> 'estado' = 'cerrado'
    and (v_ultimo -> 'recuento' ->> 'cajas_en')::timestamptz = pg_temp.a('18:30')
    and (v_ultimo -> 'recuento' ->> 'gramos_en')::timestamptz = pg_temp.a('18:45')
    and v_ultimo -> 'recuento' ->> 'fecha' = '2026-12-22' and v_ultimo -> 'recuento' ->> 'por' is not null, v_ultimo::text);
  perform pg_temp.comprobar('… con las cifras: cajas por categoría',
    (select jsonb_agg(jsonb_build_array(l ->> 'texto', (l ->> 'cajas')::int))
       from jsonb_array_elements(v_ultimo -> 'cajas') g, jsonb_array_elements(g -> 'lineas') l
      where g ->> 'categoria' = 'Prueba Almacén')
    = '[["Prueba Uno P4", 7], ["Prueba Uno P10", 0], ["Prueba Dos P4", 12], ["Prueba Tres P10", 3], ["Prueba Cinco P4", 1]]', v_ultimo::text);
  perform pg_temp.comprobar('… y los gramos (granel y, al final, materias primas)',
    (select jsonb_agg(jsonb_build_array(l ->> 'texto', (l ->> 'gramos')::numeric))
       from jsonb_array_elements(v_ultimo -> 'gramos') g, jsonb_array_elements(g -> 'lineas') l
      where l ->> 'texto' like 'Prueba %')
    = '[["Prueba Uno", 1250.5], ["Prueba Tres", 0], ["Prueba Destilado", 300.25]]'
    and v_ultimo -> 'gramos' -> -1 ->> 'categoria' = 'Materias primas', v_ultimo::text);
end $$;

-- ---------------------------------------------------------------------------
-- 7. Un recuento después: el stock pasa a ser lo nuevo
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  -- Otra tarea de recuento del mismo día (inventada para la prueba).
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, estado, disponible_desde,
                             iniciada_en, orden)
  select t.jornada_id, 'prueba_recuento_2', 'administracion', 'Recuento de prueba', 'recuento', false, 'en_curso',
         pg_temp.a('19:00'), pg_temp.a('19:00'), 999
    from public.tareas t where t.id = pg_temp.tarea('recuento_tarde');
  -- T-0024 · parte A: entre semana solo se cuenta lo movido; esta tarea cuenta todo (como el viernes a las 12:45), y
  -- 7 → 9 no cuadra con lo esperado: segunda vuelta de esa línea, y vale la segunda.
  update public.configuracion set valor = '{"dia_semana": 2, "tareas": ["prueba_recuento_2"]}'
   where clave = 'recuento_almacen_completo';
  r := pg_temp.guardar('5', 'prueba_recuento_2', 'cajas',
         pg_temp.cajas('{"Prueba Uno P4": 9, "Prueba Dos P4": 12, "Prueba Tres P10": 3, "Prueba Cinco P4": 1}'), '19:05');
  perform pg_temp.comprobar('Otro recuento (de todo): 7 → 9 no cuadra, pide volver a contar solo esa línea',
    r -> 'recuento' ->> 'estado' = 'cajas_segunda' and (r -> 'recuento' ->> 'lineas_cajas')::int = 1
    and pg_temp.textos(r -> 'recuento' -> 'cajas', 'Prueba Almacén') = '["Prueba Uno P4"]', r::text);
  r := pg_temp.guardar('6', 'prueba_recuento_2', 'cajas',
         jsonb_build_array(jsonb_build_object('producto_id', pg_temp.prod('Prueba Uno'), 'formato_id', pg_temp.fmt('P4'),
                                              'cajas', 9)), '19:06');
  perform pg_temp.comprobar('Otro recuento: las cajas nuevas son el stock desde las 19:06 (7 → 9)',
    r -> 'recuento' ->> 'estado' = 'gramos'
    and exists (select 1 from motor.stock_almacen_contado() s
                 where s.tipo = 'cajas' and s.producto_id = pg_temp.prod('Prueba Uno') and s.formato_id = pg_temp.fmt('P4')
                   and s.cantidad = 9 and s.contado_en = pg_temp.a('19:06'))
    and exists (select 1 from motor.stock_almacen_contado() s where s.tipo = 'granel' and s.producto_id = pg_temp.prod('Prueba Uno')
                   and s.cantidad = 1250.5), r::text);
  perform pg_temp.comprobar('El último recuento ya es este (a falta de los gramos)',
    motor.ultimo_recuento_almacen_de() -> 'recuento' ->> 'estado' = 'gramos'
    and motor.ultimo_recuento_almacen_de() -> 'recuento' -> 'gramos_en' = 'null'::jsonb);
  r := motor.terminar_tarea_de(pg_temp.op(), pg_temp.tarea('prueba_recuento_2'), null, 'Se ha ido la luz', pg_temp.a('19:10'));
  perform pg_temp.comprobar('Con motivo, la tarea se puede terminar sin los gramos (como una lista sin terminar)',
    r -> 'tarea' ->> 'estado' = 'hecha', r::text);
  perform pg_temp.activar(false);
  perform pg_temp.comprobar('Con el ajuste otra vez en false, la tarea de recuento vuelve a no traer líneas',
    not motor.tarea_json(pg_temp.tarea('recuento_tarde')) ? 'recuento');
  perform pg_temp.activar(true);
end $$;

-- ---------------------------------------------------------------------------
-- 8. Permisos
-- ---------------------------------------------------------------------------
select pg_temp.como(pg_temp.op());
do $$
declare v jsonb;
begin
  v := jsonb_build_array(public.ultimo_recuento_almacen(), public.materias_primas(),
         public.guardar_materia_prima(nombre => 'Prueba permisos'),
         public.guardar_producto(id => pg_temp.prod('Prueba Dos'), se_pesa_granel => true));
  perform pg_temp.comprobar('El operario: lo del panel (último recuento, materias primas y guardar producto) → NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') from jsonb_array_elements(v) x), v::text);
  v := public.recuento_almacen(pg_temp.tarea('recuento_tarde'));
  perform pg_temp.comprobar('El operario ve su recuento (cerrado) por la API', v -> 'recuento' ->> 'estado' = 'cerrado', v::text);
  perform pg_temp.comprobar('El operario no ve las tablas del recuento ni las materias primas',
    not exists (select 1 from public.recuentos_almacen) and not exists (select 1 from public.recuento_almacen_lineas)
    and not exists (select 1 from public.materias_primas));
  begin
    insert into public.materias_primas (nombre) values ('Directa');
    perform pg_temp.comprobar('Nadie escribe directamente en las tablas', false, 'insertó');
  exception when insufficient_privilege then
    perform pg_temp.comprobar('Nadie escribe directamente en las tablas', true);
  end;
end $$;
reset role;

select pg_temp.como(pg_temp.adm());
do $$
declare v jsonb;
begin
  v := jsonb_build_array(public.recuento_almacen(pg_temp.tarea('recuento_tarde')),
         public.guardar_recuento_almacen(gen_random_uuid(), pg_temp.tarea('recuento_tarde'), 'cajas', '[]'));
  perform pg_temp.comprobar('Administración: ver y guardar el recuento del operario → NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') from jsonb_array_elements(v) x), v::text);
  v := public.ultimo_recuento_almacen();
  perform pg_temp.comprobar('Administración: último recuento por la API', v -> 'recuento' ->> 'estado' = 'gramos', v::text);
  v := public.guardar_materia_prima(nombre => 'Prueba permisos');
  perform pg_temp.comprobar('Administración: guarda una materia prima y la lee por la API',
    public.materias_primas() = v and exists (select 1 from jsonb_array_elements(v -> 'materias_primas') m
                                              where m ->> 'nombre' = 'Prueba permisos'), v::text);
  v := public.guardar_producto(id => pg_temp.prod('Prueba Dos'), categoria_id => pg_temp.cat('Prueba Almacén'),
         nombre => 'Prueba Dos', estado => 'venta', formatos => jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('P4'))),
         se_pesa_granel => true);
  perform pg_temp.comprobar('Administración: guardar_producto con se_pesa_granel por la API',
    exists (select 1 from jsonb_array_elements(v -> 'categorias') c, jsonb_array_elements(c -> 'productos') p
             where p ->> 'nombre' = 'Prueba Dos' and p -> 'se_pesa_granel' = 'true'::jsonb)
    and public.catalogo_productos() = v, v::text);
  perform pg_temp.comprobar('Administración lee las tablas del recuento y las materias primas',
    exists (select 1 from public.recuentos_almacen) and exists (select 1 from public.materias_primas));
end $$;
reset role;

select n, prueba, case when ok then 'OK' else 'FALLO' end, detalle from _r order by n;
rollback;
