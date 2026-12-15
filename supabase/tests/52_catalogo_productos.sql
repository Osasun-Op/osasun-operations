-- Prueba 52 · Catálogo de productos, precios y packs (T-0020 · Tarea 48). Permisos, crear y cambiar categorías, formatos,
-- productos y packs; nombres repetidos (mayúsculas y espacios) y vacíos; precio que vale; complemento; productos a la
-- venta y solo regalo; desactivar lo que se usa; packs; registro de los cambios de precio; precarga completa y sin
-- duplicar. Nombres y cuentas inventados (@osasun.invalid). Transacción deshecha al final.
-- T-0022 · Tarea 51: no depende de los productos ni de los packs que se hayan dado de alta en pruebas (solo mira lo
-- precargado y lo que crea la prueba).
begin;

-- Aísla la prueba de las cuentas reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', '00000000-0000-4000-b000-000000000001', 'authenticated', 'authenticated',
        'tienda.basauri@osasun.invalid', '{"provider": "google", "providers": ["google"]}', '{}', now(), now());

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.codigo(j jsonb) returns text language sql as $$ select j #>> '{error,codigo}' $$;
create function pg_temp.mensaje(j jsonb) returns text language sql as $$ select j #>> '{error,mensaje}' $$;
create function pg_temp.adm() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000002'::uuid $$;
create function pg_temp.cat(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_categorias where nombre = p_nombre $$;
create function pg_temp.fmt(p_categoria text, p_nombre text) returns uuid language sql as $$
  select f.id from public.catalogo_formatos f where f.categoria_id = pg_temp.cat(p_categoria) and f.nombre = p_nombre $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.pack(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_packs where nombre = p_nombre $$;
-- Un producto tal como lo devuelve el catálogo.
create function pg_temp.producto_json(j jsonb, p_nombre text) returns jsonb language sql as $$
  select p from jsonb_array_elements(j -> 'categorias') c, jsonb_array_elements(c -> 'productos') p
   where p ->> 'nombre' = p_nombre $$;
create function pg_temp.pf_json(j jsonb, p_producto text, p_formato text) returns jsonb language sql as $$
  select f from jsonb_array_elements(pg_temp.producto_json(j, p_producto) -> 'formatos') f where f ->> 'nombre' = p_formato $$;
create function pg_temp.ultimo(p_tipo text) returns jsonb language sql as $$
  select datos from public.registro_eventos where tipo = p_tipo order by id desc limit 1 $$;

-- ---------------------------------------------------------------------------
-- Precarga
-- ---------------------------------------------------------------------------
do $$
declare
  v_cat jsonb := motor.catalogo_productos_de();
  v_antes int[];
begin
  perform pg_temp.comprobar('Precarga: las 7 categorías, en su orden',
    (select jsonb_agg(c ->> 'nombre') from jsonb_array_elements(v_cat -> 'categorias') c
      where c ->> 'nombre' in ('Exterior', 'Invernadero', 'High tech', 'CBDX', 'Aceites y cremas', 'Vapers', 'Otros'))
    = '["Exterior", "Invernadero", "High tech", "CBDX", "Aceites y cremas", "Vapers", "Otros"]',
    (v_cat -> 'categorias')::text);
  perform pg_temp.comprobar('Precarga: formatos y precios de cada categoría',
    (select jsonb_object_agg(c ->> 'nombre', (select jsonb_agg(jsonb_build_array(f ->> 'nombre', (f ->> 'precio')::numeric,
                                                                                  (f ->> 'precio_complemento')::numeric))
                                                 from jsonb_array_elements(c -> 'formatos') f))
       from jsonb_array_elements(v_cat -> 'categorias') c
      where c ->> 'nombre' in ('Exterior', 'Invernadero', 'High tech', 'CBDX', 'Aceites y cremas', 'Vapers', 'Otros'))
    = '{"Exterior": [["3g", 10, null], ["10g", 25, null]], "Invernadero": [["4g", 18, null], ["10g", 37, null]],
        "High tech": [["4g", 22, null], ["10g", 47, null]], "CBDX": [["2g", 13, 10], ["4g", 26, null], ["10g", 57, null]],
        "Aceites y cremas": [["unidad", null, null]], "Vapers": [["unidad", 40, null]], "Otros": [["unidad", null, null]]}'::jsonb,
    (v_cat -> 'categorias')::text);
  perform pg_temp.comprobar('Precarga: los 6 packs con sus cajas y precios',
    (select jsonb_agg(jsonb_build_array(k ->> 'nombre', (k ->> 'precio')::numeric,
                                        (select jsonb_agg(jsonb_build_array(b ->> 'categoria', b ->> 'formato', (b ->> 'cantidad')::int))
                                           from jsonb_array_elements(k -> 'cajas') b)))
       from jsonb_array_elements(v_cat -> 'packs') k
      where k ->> 'nombre' in ('Pack invernadero', 'Pack high tech', 'Pack CBDX', 'Pack mixto', 'Pack mixto CBDX', '2 vapers'))
    = '[["Pack invernadero", 50, [["Invernadero", "4g", 1], ["Invernadero", "10g", 1]]],
        ["Pack high tech", 65, [["High tech", "4g", 1], ["High tech", "10g", 1]]],
        ["Pack CBDX", 80, [["CBDX", "4g", 1], ["CBDX", "10g", 1]]],
        ["Pack mixto", 50, [["Invernadero", "4g", 1], ["High tech", "4g", 2]]],
        ["Pack mixto CBDX", 54, [["Invernadero", "4g", 1], ["High tech", "4g", 1], ["CBDX", "4g", 1]]],
        ["2 vapers", 59, [["Vapers", "unidad", 2]]]]'::jsonb,
    (v_cat -> 'packs')::text);
  perform pg_temp.comprobar('Precarga: las categorías, sus formatos y los packs precargados, activos',
    not exists (select 1 from public.catalogo_categorias c
                 where c.nombre in ('Exterior', 'Invernadero', 'High tech', 'CBDX', 'Aceites y cremas', 'Vapers', 'Otros')
                   and (not c.activa or exists (select 1 from public.catalogo_formatos f where f.categoria_id = c.id and not f.activo)))
    and not exists (select 1 from public.catalogo_packs
                     where nombre in ('Pack invernadero', 'Pack high tech', 'Pack CBDX', 'Pack mixto', 'Pack mixto CBDX', '2 vapers')
                       and not activo));
  v_antes := array[(select count(*) from public.catalogo_categorias)::int, (select count(*) from public.catalogo_formatos)::int,
                   (select count(*) from public.catalogo_packs)::int, (select count(*) from public.catalogo_pack_cajas)::int];
  perform motor.precargar_catalogo();
  perform pg_temp.comprobar('Precarga otra vez: no duplica nada',
    array[(select count(*) from public.catalogo_categorias)::int, (select count(*) from public.catalogo_formatos)::int,
          (select count(*) from public.catalogo_packs)::int, (select count(*) from public.catalogo_pack_cajas)::int] = v_antes
    and motor.catalogo_productos_de() = v_cat, v_antes::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Categorías
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_max int := (select max(orden) from public.catalogo_categorias);
begin
  r := motor.guardar_categoria_de(pg_temp.adm(), null, '  Prueba Uno  ', null, null);
  perform pg_temp.comprobar('Categoría nueva: sin los espacios de los extremos, al final y activa; devuelve el catálogo',
    exists (select 1 from jsonb_array_elements(r -> 'categorias') c
             where c ->> 'nombre' = 'Prueba Uno' and (c ->> 'orden')::int = v_max + 10 and (c ->> 'activa')::boolean
               and c -> 'formatos' = '[]' and c -> 'productos' = '[]')
    and r ? 'packs', r::text);
  perform pg_temp.comprobar('Categoría nueva: queda en el registro con quién',
    exists (select 1 from public.registro_eventos where tipo = 'categoria_guardada' and persona_id = pg_temp.adm()
               and datos ->> 'nombre' = 'Prueba Uno' and (datos ->> 'nueva')::boolean));
  r := motor.guardar_categoria_de(pg_temp.adm(), null, 'pruebauno', null, null);
  perform pg_temp.comprobar('Categoría repetida sin mayúsculas ni espacios → error',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS' and pg_temp.mensaje(r) = 'Ya hay una categoría con ese nombre.', r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), null, 'PRUEBA   UNO', null, null);
  perform pg_temp.comprobar('Categoría repetida con mayúsculas y otros espacios → error',
    pg_temp.mensaje(r) = 'Ya hay una categoría con ese nombre.', r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), null, '   ', null, null);
  perform pg_temp.comprobar('Categoría sin nombre → error',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS' and pg_temp.mensaje(r) = 'Escribe el nombre de la categoría.', r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), pg_temp.cat('Prueba Uno'), 'Prueba uno', 5, null);
  perform pg_temp.comprobar('Cambiar una categoría (su propio nombre con otras mayúsculas y el orden)',
    exists (select 1 from public.catalogo_categorias where nombre = 'Prueba uno' and orden = 5 and activa), r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), pg_temp.cat('Prueba uno'), 'Invernadero', null, null);
  perform pg_temp.comprobar('Cambiar el nombre a uno que ya está → error',
    pg_temp.mensaje(r) = 'Ya hay una categoría con ese nombre.', r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), gen_random_uuid(), 'Otra', null, null);
  perform pg_temp.comprobar('Categoría que no existe → NO_ENCONTRADO', pg_temp.codigo(r) = 'NO_ENCONTRADO', r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba Dos', null, null);
  -- Una categoría con un formato que no usa nada y otra con un pack (inventados: no dependen de lo que haya en pruebas).
  r := motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba Tres', null, null);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Tres'), 'unidad', 5, null, null, null);
  r := motor.guardar_categoria_de(pg_temp.adm(), null, 'Prueba Cuatro', null, null);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Cuatro'), 'unidad', 5, null, null, null);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Prueba pack cuatro', 9,
         jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba Cuatro', 'unidad'), 'cantidad', 2)), null, null);
  r := motor.guardar_categoria_de(pg_temp.adm(), pg_temp.cat('Prueba Tres'), 'Prueba Tres', null, false);
  perform pg_temp.comprobar('Desactivar una categoría que no se usa',
    exists (select 1 from public.catalogo_categorias where nombre = 'Prueba Tres' and not activa), r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), pg_temp.cat('Prueba Cuatro'), 'Prueba Cuatro', null, false);
  perform pg_temp.comprobar('Desactivar una categoría que usa un pack activo → error que lo nombra',
    pg_temp.codigo(r) = 'ESTADO_NO_VALIDO'
    and pg_temp.mensaje(r) = 'No se puede desactivar la categoría «Prueba Cuatro»: la usa el pack «Prueba pack cuatro».'
    and exists (select 1 from public.catalogo_categorias where nombre = 'Prueba Cuatro' and activa), r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Formatos
-- ---------------------------------------------------------------------------
do $$
declare r jsonb;
begin
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), ' 4g ', 20, 15, null, null);
  perform pg_temp.comprobar('Formato nuevo con precio y complemento',
    exists (select 1 from jsonb_array_elements(r -> 'categorias') c, jsonb_array_elements(c -> 'formatos') f
             where c ->> 'nombre' = 'Prueba uno' and f ->> 'nombre' = '4g' and (f ->> 'precio')::numeric = 20
               and (f ->> 'precio_complemento')::numeric = 15 and (f ->> 'orden')::int = 10 and (f ->> 'activo')::boolean),
    r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), '4 G', 30, null, null, null);
  perform pg_temp.comprobar('Formato repetido en su categoría («4g» y «4 G») → error',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS' and pg_temp.mensaje(r) = 'Ya hay un formato con ese nombre en Prueba uno.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba Dos'), '4 g', 30, null, null, null);
  perform pg_temp.comprobar('El mismo nombre en otra categoría sí vale', r ? 'categorias' and pg_temp.fmt('Prueba Dos', '4 g') is not null, r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), '', 30, null, null, null);
  perform pg_temp.comprobar('Formato sin nombre → error', pg_temp.mensaje(r) = 'Escribe el nombre del formato.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), '10g', 30, 31, null, null);
  perform pg_temp.comprobar('Complemento mayor que el precio → error',
    pg_temp.mensaje(r) = 'El precio de complemento no puede ser mayor que el precio.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), '10g', null, 5, null, null);
  perform pg_temp.comprobar('Complemento sin precio → error',
    pg_temp.mensaje(r) = 'Pon también el precio: el de complemento no puede ir sin él.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), '10g', -1, null, null, null);
  perform pg_temp.comprobar('Precio negativo → error', pg_temp.mensaje(r) = 'El precio no puede ser negativo.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), '10g', 30.005, null, null, null);
  perform pg_temp.comprobar('Precio con más de dos decimales → error',
    pg_temp.mensaje(r) = 'El precio va en euros, con dos decimales como mucho.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, null, '10g', 30, null, null, null);
  perform pg_temp.comprobar('Formato sin categoría → error', pg_temp.mensaje(r) = 'Elige la categoría del formato.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), '10g', null, null, null, null);
  perform pg_temp.comprobar('Formato sin precio vale', pg_temp.fmt('Prueba uno', '10g') is not null, r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), pg_temp.fmt('Prueba uno', '10g'), pg_temp.cat('Prueba Dos'), '10g', null, null, null, null);
  perform pg_temp.comprobar('Un formato no cambia de categoría',
    pg_temp.mensaje(r) = 'Un formato no puede cambiar de categoría: crea uno nuevo en la otra.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), pg_temp.fmt('Prueba uno', '4g'), pg_temp.cat('Prueba uno'), '4g', 22, 15, null, null);
  perform pg_temp.comprobar('Cambio de precio de un formato: en el registro con el anterior y el nuevo',
    (select datos ->> 'precio_anterior' = '20.00' and datos ->> 'precio_nuevo' = '22.00'
            and datos ->> 'complemento_anterior' = '15.00' and datos ->> 'complemento_nuevo' = '15.00'
            and (datos ->> 'cambia_precio')::boolean and not (datos ->> 'nuevo')::boolean
       from public.registro_eventos where tipo = 'formato_guardado' and persona_id = pg_temp.adm()
        and datos ->> 'formato' = pg_temp.fmt('Prueba uno', '4g')::text order by id desc limit 1),
    pg_temp.ultimo('formato_guardado')::text);
  r := motor.guardar_formato_de(pg_temp.adm(), pg_temp.fmt('Invernadero', '4g'), pg_temp.cat('Invernadero'), '4g', 18, null, null, false);
  -- En pruebas puede haber productos con ese formato: salen antes que los packs en usado_por.
  perform pg_temp.comprobar('Desactivar un formato que usan packs activos → error que nombra el primero',
    pg_temp.codigo(r) = 'ESTADO_NO_VALIDO'
    and pg_temp.mensaje(r) = 'No se puede desactivar el formato «4g»: lo usa ' || (r #>> '{error,usado_por,0}') || ' y '
                             || (jsonb_array_length(r #> '{error,usado_por}') - 1) || ' más.'
    and r #> '{error,usado_por}' @> '["el pack «Pack invernadero»", "el pack «Pack mixto»", "el pack «Pack mixto CBDX»"]'
    and exists (select 1 from public.catalogo_formatos where id = pg_temp.fmt('Invernadero', '4g') and activo), r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Productos
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  f4 uuid := pg_temp.fmt('Prueba uno', '4g');
  f10 uuid := pg_temp.fmt('Prueba uno', '10g');
  v_n int;
begin
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), ' Variedad A ', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4)), null);
  perform pg_temp.comprobar('Producto a la venta sin precio propio: vale el de la categoría (precio y complemento)',
    pg_temp.pf_json(r, 'Variedad A', '4g') = jsonb_build_object('formato_id', f4, 'nombre', '4g', 'precio_propio', null,
      'precio_complemento_propio', null, 'precio', 22.00, 'precio_complemento', 15.00, 'activo', true)
    and pg_temp.producto_json(r, 'Variedad A') ->> 'estado' = 'venta', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4, 'precio', 25)), null);
  perform pg_temp.comprobar('Precio propio: gana al de la categoría; el complemento sigue siendo el de la categoría',
    (pg_temp.pf_json(r, 'Variedad A', '4g') ->> 'precio')::numeric = 25
    and (pg_temp.pf_json(r, 'Variedad A', '4g') ->> 'precio_propio')::numeric = 25
    and (pg_temp.pf_json(r, 'Variedad A', '4g') ->> 'precio_complemento')::numeric = 15, r::text);
  perform pg_temp.comprobar('Cambio de precio de un producto: en el registro con el anterior y el nuevo',
    pg_temp.ultimo('producto_guardado') -> 'precios' = jsonb_build_array(jsonb_build_object('formato', f4, 'nombre', '4g',
      'precio_anterior', null, 'precio_nuevo', 25, 'complemento_anterior', null, 'complemento_nuevo', null))
    and (pg_temp.ultimo('producto_guardado') ->> 'cambia_precio')::boolean, pg_temp.ultimo('producto_guardado')::text);
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4, 'precio', 25, 'precio_complemento', 12)), null);
  perform pg_temp.comprobar('Complemento propio: gana al de la categoría',
    (pg_temp.pf_json(r, 'Variedad A', '4g') ->> 'precio_complemento')::numeric = 12
    and (pg_temp.pf_json(r, 'Variedad A', '4g') ->> 'precio_complemento_propio')::numeric = 12, r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4, 'precio', 10, 'precio_complemento', 12)), null);
  perform pg_temp.comprobar('Complemento propio mayor que el precio → error',
    pg_temp.mensaje(r) = 'En 4g, el precio de complemento no puede ser mayor que el precio.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4, 'precio', 25, 'precio_complemento', 12),
                           jsonb_build_object('formato_id', f10)), null);
  perform pg_temp.comprobar('A la venta con un formato sin precio (ni propio ni de la categoría) → error',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS'
    and pg_temp.mensaje(r) = 'Pon precio a «Variedad A» en 10g o márcalo como Solo regalo.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), 'Variedad B', 'venta', '[]', null);
  perform pg_temp.comprobar('A la venta sin formatos → error',
    pg_temp.mensaje(r) = 'Elige al menos un formato con precio para «Variedad B» o márcalo como Solo regalo.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), 'Variedad B', 'regalo',
         jsonb_build_array(jsonb_build_object('formato_id', f10)), null);
  perform pg_temp.comprobar('Solo regalo sin precio vale',
    pg_temp.producto_json(r, 'Variedad B') ->> 'estado' = 'regalo'
    and pg_temp.pf_json(r, 'Variedad B', '10g') ->> 'precio' is null, r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), 'Variedad C', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Invernadero', '4g'))), null);
  perform pg_temp.comprobar('Formato de otra categoría → error',
    pg_temp.mensaje(r) = 'El formato «4g» no es de Prueba uno: un producto solo lleva formatos de su categoría.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Invernadero'), 'VARIEDAD a', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Invernadero', '4g'))), null);
  perform pg_temp.comprobar('Producto repetido en otra categoría (mayúsculas y espacios) → error',
    pg_temp.mensaje(r) = 'Ya hay un producto con ese nombre.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), ' ', 'regalo', '[]', null);
  perform pg_temp.comprobar('Producto sin nombre → error', pg_temp.mensaje(r) = 'Escribe el nombre del producto.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), 'Variedad D', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4), jsonb_build_object('formato_id', f4)), null);
  perform pg_temp.comprobar('El mismo formato dos veces → error', pg_temp.mensaje(r) = 'El formato «4g» está dos veces.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), 'Variedad D', 'agotado', '[]', null);
  perform pg_temp.comprobar('Estado que no existe → error',
    pg_temp.mensaje(r) = 'Elige si está a la venta, es solo regalo o está desactivado.', r::text);

  -- Quitar un formato de la lista lo desactiva, no lo borra; y volver a ponerlo lo reactiva con su precio.
  r := motor.guardar_formato_de(pg_temp.adm(), f10, pg_temp.cat('Prueba uno'), '10g', 40, null, null, null);
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4, 'precio', 25, 'precio_complemento', 12),
                           jsonb_build_object('formato_id', f10)), null);
  perform pg_temp.comprobar('Con precio en la categoría, ya vale a la venta',
    (pg_temp.pf_json(r, 'Variedad A', '10g') ->> 'precio')::numeric = 40, r::text);
  v_n := (select count(*) from public.catalogo_producto_formatos where producto_id = pg_temp.prod('Variedad A'));
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f10)), null);
  perform pg_temp.comprobar('Quitar un formato de la lista lo desactiva y no lo borra (con sus precios propios)',
    (select count(*) from public.catalogo_producto_formatos where producto_id = pg_temp.prod('Variedad A')) = v_n
    and exists (select 1 from public.catalogo_producto_formatos where producto_id = pg_temp.prod('Variedad A')
                   and formato_id = f4 and not activo and precio = 25 and precio_complemento = 12)
    and (pg_temp.pf_json(r, 'Variedad A', '4g') ->> 'activo')::boolean = false, r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), f10, pg_temp.cat('Prueba uno'), '10g', null, null, null, null);
  perform pg_temp.comprobar('Quitar el precio de un formato que un producto a la venta toma de la categoría → error',
    pg_temp.mensaje(r) = 'No se puede quitar el precio: «Variedad A» está a la venta y no tiene precio propio en 10g. '
                         'Pon precio a «Variedad A» o márcalo como Solo regalo.', r::text);
  r := motor.guardar_formato_de(pg_temp.adm(), f10, pg_temp.cat('Prueba uno'), '10g', 40, null, null, false);
  perform pg_temp.comprobar('Desactivar un formato que usa un producto a la venta → error que lo nombra',
    pg_temp.mensaje(r) = 'No se puede desactivar el formato «10g»: lo usa el producto «Variedad A».', r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), pg_temp.cat('Prueba uno'), 'Prueba uno', null, false);
  perform pg_temp.comprobar('Desactivar una categoría con productos a la venta → error que lo nombra',
    pg_temp.mensaje(r) = 'No se puede desactivar la categoría «Prueba uno»: la usa el producto «Variedad A».', r::text);
  -- El regalo no impide desactivar; con el formato desactivado, un producto no puede salir a la venta con él.
  r := motor.guardar_formato_de(pg_temp.adm(), f4, pg_temp.cat('Prueba uno'), '4g', 22, 15, null, false);
  perform pg_temp.comprobar('Desactivar un formato que solo tiene desactivado en un producto vale',
    exists (select 1 from public.catalogo_formatos where id = f4 and not activo), r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), null, pg_temp.cat('Prueba uno'), 'Variedad E', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f4, 'precio', 30)), null);
  perform pg_temp.comprobar('A la venta con un formato desactivado → error',
    pg_temp.mensaje(r) = 'El formato «4g» está desactivado.', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'desactivado',
         jsonb_build_array(jsonb_build_object('formato_id', f10)), null);
  r := motor.guardar_categoria_de(pg_temp.adm(), pg_temp.cat('Prueba uno'), 'Prueba uno', null, false);
  perform pg_temp.comprobar('Sin productos a la venta, la categoría se desactiva; el producto sigue en el catálogo',
    exists (select 1 from jsonb_array_elements(r -> 'categorias') c where c ->> 'nombre' = 'Prueba uno'
             and not (c ->> 'activa')::boolean)
    and pg_temp.producto_json(r, 'Variedad A') ->> 'estado' = 'desactivado', r::text);
  r := motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod('Variedad A'), pg_temp.cat('Prueba uno'), 'Variedad A', 'venta',
         jsonb_build_array(jsonb_build_object('formato_id', f10)), null);
  perform pg_temp.comprobar('A la venta en una categoría desactivada → error',
    pg_temp.mensaje(r) = 'La categoría «Prueba uno» está desactivada: no puede tener productos a la venta.', r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Packs
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  i4 uuid := pg_temp.fmt('Invernadero', '4g');
  h4 uuid := pg_temp.fmt('High tech', '4g');
  v_id uuid;
  v_orden int := (select max(orden) + 10 from public.catalogo_packs);  -- al final, haya los packs que haya
begin
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45, '[]', null, null);
  perform pg_temp.comprobar('Pack sin cajas → error', pg_temp.mensaje(r) = 'Un pack necesita al menos una caja.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45, null, null, null);
  perform pg_temp.comprobar('Pack sin lista de cajas → error', pg_temp.mensaje(r) = 'Un pack necesita al menos una caja.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 0)), null, null);
  perform pg_temp.comprobar('Caja con cantidad 0 → error',
    pg_temp.codigo(r) = 'CANTIDAD_FUERA_DE_RANGO' and pg_temp.mensaje(r) = 'La cantidad de cada caja va de 1 a 10.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 11)), null, null);
  perform pg_temp.comprobar('Caja con cantidad 11 → error', pg_temp.codigo(r) = 'CANTIDAD_FUERA_DE_RANGO', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 'dos')), null, null);
  perform pg_temp.comprobar('Caja con cantidad que no es número → error', pg_temp.codigo(r) = 'CANTIDAD_FUERA_DE_RANGO', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45,
         jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba uno', '4g'), 'cantidad', 1)), null, null);
  perform pg_temp.comprobar('Pack con un formato desactivado → error',
    pg_temp.mensaje(r) = 'El formato Prueba uno 4g está desactivado.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45,
         jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba Tres', 'unidad'), 'cantidad', 1)), null, null);
  perform pg_temp.comprobar('Pack con un formato de una categoría desactivada → error',
    pg_temp.mensaje(r) = 'La categoría «Prueba Tres» está desactivada.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 0,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 1)), null, null);
  perform pg_temp.comprobar('Pack con precio 0 → error', pg_temp.mensaje(r) = 'Pon el precio del pack.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, ' pack  MIXTO ', 45,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 1)), null, null);
  perform pg_temp.comprobar('Pack repetido (mayúsculas y espacios) → error', pg_temp.mensaje(r) = 'Ya hay un pack con ese nombre.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, '', 45,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 1)), null, null);
  perform pg_temp.comprobar('Pack sin nombre → error', pg_temp.mensaje(r) = 'Escribe el nombre del pack.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 1), jsonb_build_object('formato_id', i4, 'cantidad', 1)),
         null, null);
  perform pg_temp.comprobar('La misma caja dos veces → error',
    pg_temp.mensaje(r) = 'Invernadero 4g está dos veces: pon una sola caja con la cantidad.', r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Pack prueba', 45,
         jsonb_build_array(jsonb_build_object('formato_id', h4, 'cantidad', 2), jsonb_build_object('formato_id', i4, 'cantidad', 1)),
         null, null);
  perform pg_temp.comprobar('Pack nuevo: al final, con sus cajas en el orden de la lista',
    (select k from jsonb_array_elements(r -> 'packs') k where k ->> 'nombre' = 'Pack prueba')
      - 'id' = jsonb_build_object('nombre', 'Pack prueba', 'precio', 45.00, 'orden', v_orden, 'activo', true, 'cajas', jsonb_build_array(
          jsonb_build_object('formato_id', h4, 'categoria', 'High tech', 'formato', '4g', 'cantidad', 2,
                             'producto_id', null, 'producto', null),  -- T-0022 · Tarea 51: «cualquiera»
          jsonb_build_object('formato_id', i4, 'categoria', 'Invernadero', 'formato', '4g', 'cantidad', 1,
                             'producto_id', null, 'producto', null))), r::text);
  v_id := pg_temp.pack('Pack prueba');
  r := motor.guardar_pack_de(pg_temp.adm(), v_id, 'Pack prueba', 48,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 3)), null, null);
  perform pg_temp.comprobar('Cambiar el pack: la lista de cajas sustituye a la anterior',
    (select jsonb_agg(jsonb_build_array(formato_id, cantidad)) from public.catalogo_pack_cajas where pack_id = v_id)
      = jsonb_build_array(jsonb_build_array(i4, 3)), r::text);
  perform pg_temp.comprobar('Cambio de precio de un pack: en el registro con el anterior y el nuevo',
    (select datos ->> 'precio_anterior' = '45.00' and datos ->> 'precio_nuevo' = '48.00' and (datos ->> 'cambia_precio')::boolean
            and datos -> 'cajas_anteriores' = jsonb_build_array(jsonb_build_object('formato_id', h4, 'cantidad', 2, 'producto_id', null),
                                                               jsonb_build_object('formato_id', i4, 'cantidad', 1, 'producto_id', null))
       from public.registro_eventos where tipo = 'pack_guardado' and persona_id = pg_temp.adm()
        and datos ->> 'pack' = v_id::text order by id desc limit 1),
    pg_temp.ultimo('pack_guardado')::text);
  r := motor.guardar_pack_de(pg_temp.adm(), pg_temp.pack('Prueba pack cuatro'), 'Prueba pack cuatro', 9,
         jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Prueba Cuatro', 'unidad'), 'cantidad', 2)), null, false);
  perform pg_temp.comprobar('Desactivar un pack',
    exists (select 1 from public.catalogo_packs where nombre = 'Prueba pack cuatro' and not activo), r::text);
  r := motor.guardar_categoria_de(pg_temp.adm(), pg_temp.cat('Prueba Cuatro'), 'Prueba Cuatro', null, false);
  perform pg_temp.comprobar('Con el pack desactivado, la categoría ya se puede desactivar',
    exists (select 1 from public.catalogo_categorias where nombre = 'Prueba Cuatro' and not activa), r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), gen_random_uuid(), 'Otro', 45,
         jsonb_build_array(jsonb_build_object('formato_id', i4, 'cantidad', 1)), null, null);
  perform pg_temp.comprobar('Pack que no existe → NO_ENCONTRADO', pg_temp.codigo(r) = 'NO_ENCONTRADO', r::text);
  perform pg_temp.comprobar('No hay funciones para borrar del catálogo',
    not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname in ('public', 'motor') and p.proname ~ '^(borrar|eliminar|quitar)_(categoria|formato|producto|pack)'));
end;
$$;

-- ---------------------------------------------------------------------------
-- Permisos: una tienda y el operario reciben el error de permisos; Administración, el catálogo
-- ---------------------------------------------------------------------------
create function pg_temp.todas() returns jsonb language sql as $$
  select jsonb_build_array(
    public.catalogo_productos(),
    public.guardar_categoria(nombre => 'Prueba permisos'),
    public.guardar_formato(categoria_id => pg_temp.cat('Invernadero'), nombre => '7g', precio => 1),
    public.guardar_producto(categoria_id => pg_temp.cat('Invernadero'), nombre => 'Prueba permisos', estado => 'regalo'),
    public.guardar_pack(nombre => 'Prueba permisos', precio => 1,
                        cajas => jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Invernadero', '4g'), 'cantidad', 1)))) $$;

select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_r jsonb := pg_temp.todas();
begin
  perform pg_temp.comprobar('Una tienda: las 5 funciones dan NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') and count(*) = 5 from jsonb_array_elements(v_r) x), v_r::text);
  perform pg_temp.comprobar('Una tienda no ve las tablas del catálogo',
    not exists (select 1 from public.catalogo_categorias) and not exists (select 1 from public.catalogo_formatos)
    and not exists (select 1 from public.catalogo_productos) and not exists (select 1 from public.catalogo_producto_formatos)
    and not exists (select 1 from public.catalogo_packs) and not exists (select 1 from public.catalogo_pack_cajas));
  begin
    insert into public.catalogo_categorias (nombre) values ('Directa');
    perform pg_temp.comprobar('Una tienda no escribe directamente en las tablas', false, 'insertó');
  exception when insufficient_privilege then
    perform pg_temp.comprobar('Una tienda no escribe directamente en las tablas', true);
  end;
end;
$$;
reset role;

select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-a000-000000000001', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_r jsonb := pg_temp.todas();
begin
  perform pg_temp.comprobar('El operario (almacén): las 5 funciones dan NO_AUTORIZADO',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') and count(*) = 5 from jsonb_array_elements(v_r) x), v_r::text);
  perform pg_temp.comprobar('El operario no ve las tablas del catálogo', not exists (select 1 from public.catalogo_categorias));
end;
$$;
reset role;

select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-a000-000000000002', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_r jsonb := pg_temp.todas();
begin
  perform pg_temp.comprobar('Administración: las 5 funciones devuelven el catálogo entero',
    (select bool_and(x ? 'categorias' and x ? 'packs' and not x ? 'error') and count(*) = 5 from jsonb_array_elements(v_r) x)
    and pg_temp.producto_json(v_r -> 4, 'Prueba permisos') ->> 'estado' = 'regalo'
    and exists (select 1 from jsonb_array_elements(v_r -> 4 -> 'packs') k where k ->> 'nombre' = 'Prueba permisos'), v_r::text);
  perform pg_temp.comprobar('Administración lee las tablas del catálogo', exists (select 1 from public.catalogo_categorias));
end;
$$;
reset role;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
