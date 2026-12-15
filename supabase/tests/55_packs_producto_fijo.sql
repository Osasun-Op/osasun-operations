-- Prueba 55 · Packs con cajas de producto fijo (T-0022 · Tarea 51). Catálogo: pack con 2 × un producto fijo, caja fija
-- y «cualquiera» mezcladas, dos cajas fijas distintas del mismo formato; la misma caja repetida, producto de otra
-- categoría o sin ese formato, producto que no está a la venta en un pack activo; registro con el producto; reglas de
-- uso (desactivar, solo regalo, cambiar de categoría, quitar el formato) con el pack activo y desactivado. Ventas:
-- catalogo_venta con la caja fija; precio_venta y vender con la fija y con otra variedad; caja fija pendiente y su
-- entrega (solo su producto, también si después se desactiva). Los packs precargados, igual. Cuentas, nombres y productos inventados (@osasun.invalid,
-- «Prueba …»). Transacción deshecha al final.
begin;

-- Aísla la prueba de las cuentas y nombres reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', '00000000-0000-4000-b000-000000000001', 'authenticated', 'authenticated',
        'tienda.basauri@osasun.invalid', '{"provider": "google", "providers": ["google"]}', '{}', now(), now());

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create temp table _v (clave text primary key, id uuid) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.codigo(j jsonb) returns text language sql as $$ select j #>> '{error,codigo}' $$;
create function pg_temp.mensaje(j jsonb) returns text language sql as $$ select j #>> '{error,mensaje}' $$;
create function pg_temp.a(p_fecha date, p_hora text) returns timestamptz language sql as $$ select motor.en_local(p_fecha, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$
  select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.bas() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000001'::uuid $$;
create function pg_temp.adm() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000002'::uuid $$;
create function pg_temp.ane() returns uuid language sql as $$ select '00000000-0000-4000-c000-000000000001'::uuid $$;
create function pg_temp.cat(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_categorias where nombre = p_nombre $$;
create function pg_temp.fmt(p_categoria text, p_nombre text) returns uuid language sql as $$
  select f.id from public.catalogo_formatos f where f.categoria_id = pg_temp.cat(p_categoria) and f.nombre = p_nombre $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.packid(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_packs where nombre = p_nombre $$;
create function pg_temp.v(p_clave text) returns uuid language sql as $$ select id from _v where clave = p_clave $$;
-- Una caja de pack en el catálogo: formato, cantidad y producto fijo (null = cualquiera).
create function pg_temp.bx(p_cat text, p_fmt text, p_cant integer, p_prod text default null) returns jsonb language sql as $$
  select jsonb_build_object('formato_id', pg_temp.fmt(p_cat, p_fmt), 'cantidad', p_cant, 'producto_id', pg_temp.prod(p_prod)) $$;
-- Guardar un pack (sin id crea; con id cambia).
create function pg_temp.pack_guardar(p_nombre text, p_precio numeric, p_cajas jsonb, p_activo boolean default true) returns jsonb
language sql as $$ select motor.guardar_pack_de(pg_temp.adm(), pg_temp.packid(p_nombre), p_nombre, p_precio, p_cajas, null, p_activo) $$;
-- Un pack tal como lo devuelve un catálogo.
create function pg_temp.pack_json(j jsonb, p_nombre text) returns jsonb language sql as $$
  select k from jsonb_array_elements(j -> 'packs') k where k ->> 'nombre' = p_nombre $$;
-- Guardar un producto de «Aceites y cremas» o «Invernadero».
create function pg_temp.producto(p_nombre text, p_cat text, p_estado text, p_formatos jsonb) returns jsonb language sql as $$
  select motor.guardar_producto_de(pg_temp.adm(), pg_temp.prod(p_nombre), pg_temp.cat(p_cat), p_nombre, p_estado, p_formatos, null) $$;
create function pg_temp.pf(p_cat text, p_fmt text, p_precio numeric default null) returns jsonb language sql as $$
  select jsonb_build_object('formato_id', pg_temp.fmt(p_cat, p_fmt), 'precio', p_precio) $$;
-- Una caja de un pack en la venta y la línea del pack.
create function pg_temp.pc(p_prod text, p_cat text, p_fmt text, p_pend boolean default false) returns jsonb language sql as $$
  select jsonb_build_object('producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt), 'pendiente', p_pend) $$;
create function pg_temp.pack(p_nombre text, p_cajas jsonb) returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'pack', 'pack_id', pg_temp.packid(p_nombre), 'cajas', p_cajas) $$;
-- Las cajas de la primera línea de un cálculo: [[texto, fija], …].
create function pg_temp.cajas_calc(j jsonb) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_array(c ->> 'texto', (c ->> 'fija')::boolean))
    from jsonb_array_elements(j #> '{lineas,0,cajas}') c $$;

-- Persona de la tienda y productos inventados (con su precio propio en «unidad»).
insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null);
update public.catalogo_categorias set activa = true where nombre in ('Aceites y cremas', 'Invernadero');
update public.catalogo_formatos f set activo = true where f.id in (pg_temp.fmt('Aceites y cremas', 'unidad'),
  pg_temp.fmt('Invernadero', '4g'), pg_temp.fmt('Invernadero', '10g'));
update public.catalogo_formatos set precio = 18 where id = pg_temp.fmt('Invernadero', '4g');
update public.catalogo_formatos set precio = 37 where id = pg_temp.fmt('Invernadero', '10g');

do $$
declare r jsonb;
begin
  r := jsonb_build_array(
    pg_temp.producto('Prueba Forte', 'Aceites y cremas', 'venta', jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 30))),
    pg_temp.producto('Prueba Aceite FS', 'Aceites y cremas', 'venta', jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 35))),
    pg_temp.producto('Prueba Crema', 'Aceites y cremas', 'venta', jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 20))),
    pg_temp.producto('Prueba Muestra crema', 'Aceites y cremas', 'regalo', jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad'))),
    pg_temp.producto('Prueba Kush', 'Invernadero', 'venta',
                     jsonb_build_array(pg_temp.pf('Invernadero', '4g'), pg_temp.pf('Invernadero', '10g'))),
    pg_temp.producto('Prueba Haze', 'Invernadero', 'venta', jsonb_build_array(pg_temp.pf('Invernadero', '4g'))));
  perform pg_temp.comprobar('Preparación: productos inventados guardados',
    (select bool_and(not x ? 'error') from jsonb_array_elements(r) x), r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Catálogo
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  v_k jsonb;
begin
  perform pg_temp.comprobar('Los 6 packs precargados: todas sus cajas, «cualquiera»',
    (select bool_and(b ->> 'producto_id' is null and b ->> 'producto' is null and b ? 'producto_id')
       from jsonb_array_elements(motor.catalogo_productos_de() -> 'packs') k, jsonb_array_elements(k -> 'cajas') b
      where k ->> 'nombre' in ('Pack invernadero', 'Pack high tech', 'Pack CBDX', 'Pack mixto', 'Pack mixto CBDX', '2 vapers'))
    and (select count(distinct k ->> 'nombre') = 6 from jsonb_array_elements(motor.catalogo_productos_de() -> 'packs') k
          where k ->> 'nombre' in ('Pack invernadero', 'Pack high tech', 'Pack CBDX', 'Pack mixto', 'Pack mixto CBDX', '2 vapers'))
    and not exists (select 1 from public.catalogo_pack_cajas where producto_id is not null));

  r := pg_temp.pack_guardar('Prueba 2 Forte', 50, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 2, 'Prueba Forte')));
  v_k := pg_temp.pack_json(r, 'Prueba 2 Forte');
  perform pg_temp.comprobar('Pack con 2 × un producto fijo: la caja trae producto_id y producto',
    not r ? 'error' and v_k -> 'cajas' = jsonb_build_array(jsonb_build_object(
      'formato_id', pg_temp.fmt('Aceites y cremas', 'unidad'), 'categoria', 'Aceites y cremas', 'formato', 'unidad', 'cantidad', 2,
      'producto_id', pg_temp.prod('Prueba Forte'), 'producto', 'Prueba Forte')), r::text);

  r := pg_temp.pack_guardar('Prueba mixto fijo', 45, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Forte'),
                                                                       pg_temp.bx('Aceites y cremas', 'unidad', 1)));
  perform pg_temp.comprobar('Caja fija y «cualquiera» del mismo formato en un pack',
    not r ? 'error' and (select jsonb_agg(jsonb_build_array(b ->> 'producto', (b ->> 'cantidad')::int))
                           from jsonb_array_elements(pg_temp.pack_json(r, 'Prueba mixto fijo') -> 'cajas') b)
                        = '[["Prueba Forte", 1], [null, 1]]'::jsonb, r::text);

  r := pg_temp.pack_guardar('Prueba dos fijas', 60, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Forte'),
                                                                      pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Aceite FS')));
  perform pg_temp.comprobar('Dos cajas fijas distintas del mismo formato',
    not r ? 'error' and (select jsonb_agg(b ->> 'producto') from jsonb_array_elements(pg_temp.pack_json(r, 'Prueba dos fijas') -> 'cajas') b)
                        = '["Prueba Forte", "Prueba Aceite FS"]'::jsonb, r::text);

  r := pg_temp.pack_guardar('Prueba repetida', 40, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Forte'),
                                                                     pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Forte')));
  perform pg_temp.comprobar('La misma caja fija dos veces → error',
    pg_temp.mensaje(r) = '«Prueba Forte» (Aceites y cremas unidad) está dos veces: pon una sola caja con la cantidad.', r::text);
  r := pg_temp.pack_guardar('Prueba repetida', 40, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1),
                                                                     pg_temp.bx('Aceites y cremas', 'unidad', 1)));
  perform pg_temp.comprobar('La misma caja «cualquiera» dos veces → el error de siempre',
    pg_temp.mensaje(r) = 'Aceites y cremas unidad está dos veces: pon una sola caja con la cantidad.', r::text);

  r := pg_temp.pack_guardar('Prueba error', 40, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Kush')));
  perform pg_temp.comprobar('Producto de otra categoría → error',
    pg_temp.mensaje(r) = '«Prueba Kush» no es de Aceites y cremas: en una caja de Aceites y cremas unidad solo va un producto de Aceites y cremas.',
    r::text);
  r := pg_temp.pack_guardar('Prueba error', 40, jsonb_build_array(pg_temp.bx('Invernadero', '10g', 1, 'Prueba Haze')));
  perform pg_temp.comprobar('Producto sin ese formato → error',
    pg_temp.mensaje(r) = '«Prueba Haze» no tiene el formato 10g.', r::text);
  r := pg_temp.pack_guardar('Prueba error', 40, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Muestra crema')));
  perform pg_temp.comprobar('Producto fijo que no está a la venta en un pack activo → error',
    pg_temp.mensaje(r) = '«Prueba Muestra crema» no está a la venta: en un pack activo, cada caja fija tiene que ser de un producto a la venta.',
    r::text);
  r := motor.guardar_pack_de(pg_temp.adm(), null, 'Prueba error', 40,
         jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt('Aceites y cremas', 'unidad'), 'cantidad', 1, 'producto_id', 'xx')),
         null, null);
  perform pg_temp.comprobar('producto_id que no es un id → error', pg_temp.codigo(r) = 'DATOS_NO_VALIDOS', r::text);
  perform pg_temp.comprobar('Nada de lo que falla se guarda', pg_temp.packid('Prueba error') is null and pg_temp.packid('Prueba repetida') is null);
  r := pg_temp.pack_guardar('Prueba pack apagado', 40,
         jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Muestra crema')), false);
  perform pg_temp.comprobar('En un pack desactivado, la caja fija puede ser de un producto que no está a la venta',
    not r ? 'error' and not (pg_temp.pack_json(r, 'Prueba pack apagado') ->> 'activo')::boolean, r::text);

  r := pg_temp.pack_guardar('Prueba dos fijas', 62, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Forte'),
                                                                      pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Aceite FS')));
  perform pg_temp.comprobar('Registro: el cambio de cajas, con su producto, antes y después',
    not r ? 'error' and (select datos -> 'cajas_anteriores' = datos -> 'cajas'
                                and datos -> 'cajas' = jsonb_build_array(
                                  jsonb_build_object('formato_id', pg_temp.fmt('Aceites y cremas', 'unidad'), 'cantidad', 1,
                                                     'producto_id', pg_temp.prod('Prueba Forte')),
                                  jsonb_build_object('formato_id', pg_temp.fmt('Aceites y cremas', 'unidad'), 'cantidad', 1,
                                                     'producto_id', pg_temp.prod('Prueba Aceite FS')))
                           from public.registro_eventos where tipo = 'pack_guardado' order by id desc limit 1), r::text);
  r := pg_temp.pack_guardar('Prueba Kush fija', 30, jsonb_build_array(pg_temp.bx('Invernadero', '10g', 1, 'Prueba Kush')));
  perform pg_temp.comprobar('Preparación: pack con una caja fija de Kush 10g', not r ? 'error', r::text);
end;
$$;

-- Reglas de uso: un producto que es caja fija de un pack activo.
do $$
declare
  r jsonb;
  v_unidad jsonb := jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 30));
begin
  r := pg_temp.producto('Prueba Forte', 'Aceites y cremas', 'desactivado', v_unidad);
  perform pg_temp.comprobar('Desactivar un producto fijo de un pack activo → error con el pack',
    pg_temp.codigo(r) = 'ESTADO_NO_VALIDO'
    and pg_temp.mensaje(r) = 'No se puede desactivar «Prueba Forte»: lo usa el pack «Prueba 2 Forte» y 2 más.'
    and r #> '{error,usado_por}' = '["el pack «Prueba 2 Forte»", "el pack «Prueba mixto fijo»", "el pack «Prueba dos fijas»"]'::jsonb,
    r::text);
  r := pg_temp.producto('Prueba Forte', 'Aceites y cremas', 'regalo', v_unidad);
  perform pg_temp.comprobar('Pasarlo a «solo regalo» → error con el pack',
    pg_temp.mensaje(r) = 'No se puede pasar «Prueba Forte» a Solo regalo: lo usa el pack «Prueba 2 Forte» y 2 más.', r::text);
  r := pg_temp.producto('Prueba Forte', 'Invernadero', 'venta', jsonb_build_array(pg_temp.pf('Invernadero', '4g')));
  perform pg_temp.comprobar('Cambiarlo de categoría → error con el pack',
    pg_temp.mensaje(r) = 'No se puede cambiar de categoría «Prueba Forte»: lo usa el pack «Prueba 2 Forte» y 2 más.', r::text);
  r := pg_temp.producto('Prueba Kush', 'Invernadero', 'venta', jsonb_build_array(pg_temp.pf('Invernadero', '4g')));
  perform pg_temp.comprobar('Quitarle ese formato → error con el pack',
    pg_temp.mensaje(r) = 'No se puede quitar el formato «10g» a «Prueba Kush»: lo usa el pack «Prueba Kush fija».', r::text);
  perform pg_temp.comprobar('Nada de eso se guarda',
    (select estado = 'venta' and categoria_id = pg_temp.cat('Aceites y cremas') from public.catalogo_productos where id = pg_temp.prod('Prueba Forte'))
    and exists (select 1 from public.catalogo_producto_formatos where producto_id = pg_temp.prod('Prueba Kush')
                   and formato_id = pg_temp.fmt('Invernadero', '10g') and activo));
  r := pg_temp.producto('Prueba Forte', 'Aceites y cremas', 'venta', jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 32)));
  perform pg_temp.comprobar('Cambiar otra cosa (el precio) sí se puede', not r ? 'error', r::text);
  r := pg_temp.producto('Prueba Kush', 'Invernadero', 'venta', jsonb_build_array(pg_temp.pf('Invernadero', '10g')));
  perform pg_temp.comprobar('Quitarle otro formato (4g, que no es el del pack) sí se puede', not r ? 'error', r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Ventas (Basauri con ventas activas, jueves 04/02/2027)
-- ---------------------------------------------------------------------------
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('BASAURI');

do $$
declare
  f constant date := '2027-02-04';
  v_c jsonb;
  v_k jsonb;
  r jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));
  v_c := motor.catalogo_venta_de(pg_temp.bas());
  v_k := pg_temp.pack_json(v_c, 'Prueba 2 Forte');
  perform pg_temp.comprobar('catalogo_venta: la caja fija, marcada, con su producto como única variedad',
    v_k #> '{cajas,0}' @> jsonb_build_object('fija', true, 'producto_id', pg_temp.prod('Prueba Forte'), 'cantidad', 2,
                                             'variedades', jsonb_build_array(jsonb_build_object('producto_id', pg_temp.prod('Prueba Forte'),
                                                                                                'nombre', 'Prueba Forte'))),
    v_k::text);
  v_k := pg_temp.pack_json(v_c, 'Prueba mixto fijo');
  perform pg_temp.comprobar('catalogo_venta: en el mixto, la fija con su producto y la otra con todas las variedades',
    (select jsonb_agg(jsonb_build_array((b ->> 'fija')::boolean,
                                        (select jsonb_agg(x ->> 'nombre' order by x ->> 'nombre') from jsonb_array_elements(b -> 'variedades') x
                                          where x ->> 'nombre' like 'Prueba %')))
       from jsonb_array_elements(v_k -> 'cajas') b)
    = '[[true, ["Prueba Forte"]], [false, ["Prueba Aceite FS", "Prueba Crema", "Prueba Forte"]]]'::jsonb, v_k::text);
  perform pg_temp.comprobar('catalogo_venta: los packs precargados, sin cajas fijas; el desactivado no sale',
    (select bool_and(not (b ->> 'fija')::boolean and b ->> 'producto_id' is null)
       from jsonb_array_elements(v_c -> 'packs') k, jsonb_array_elements(k -> 'cajas') b where k ->> 'nombre' not like 'Prueba %')
    and pg_temp.pack_json(v_c, 'Prueba pack apagado') is null, (v_c -> 'packs')::text);

  r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.pack('Prueba 2 Forte', jsonb_build_array(
         pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad'), pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad')))), 'efectivo', null);
  perform pg_temp.comprobar('precio_venta con la caja fija: bien, 50 €',
    (r ->> 'total')::numeric = 50 and pg_temp.cajas_calc(r)
      = '[["Prueba Forte (Aceites y cremas unidad)", true], ["Prueba Forte (Aceites y cremas unidad)", true]]'::jsonb, r::text);
  r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.pack('Prueba 2 Forte', jsonb_build_array(
         pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad'), pg_temp.pc('Prueba Aceite FS', 'Aceites y cremas', 'unidad')))), 'efectivo', null);
  perform pg_temp.comprobar('Con otra variedad en la caja fija → error',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS'
    and pg_temp.mensaje(r) = 'En el pack «Prueba 2 Forte» va «Prueba Forte»: esa caja no se cambia por otra variedad.'
    and (r #>> '{error,linea}')::int = 1, r::text);
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.pack('Prueba mixto fijo', jsonb_build_array(
         pg_temp.pc('Prueba Crema', 'Aceites y cremas', 'unidad'), pg_temp.pc('Prueba Aceite FS', 'Aceites y cremas', 'unidad')))),
         'efectivo', null, null, pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('vender: en el mixto sin la fija → error y no se guarda',
    pg_temp.mensaje(r) = 'En el pack «Prueba mixto fijo» va «Prueba Forte»: esa caja no se cambia por otra variedad.'
    and not exists (select 1 from public.ventas where fecha = f), r::text);
  r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.pack('Prueba mixto fijo', jsonb_build_array(
         pg_temp.pc('Prueba Crema', 'Aceites y cremas', 'unidad'), pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad')))), 'efectivo', null);
  perform pg_temp.comprobar('Mixto: la fija con su producto y la otra con cualquiera, en cualquier orden',
    pg_temp.cajas_calc(r) = '[["Prueba Crema (Aceites y cremas unidad)", false], ["Prueba Forte (Aceites y cremas unidad)", true]]'::jsonb,
    r::text);
  r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.pack('Prueba mixto fijo', jsonb_build_array(
         pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad'), pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad')))), 'efectivo', null);
  perform pg_temp.comprobar('Mixto con el mismo producto en las dos: solo la primera queda como fija',
    pg_temp.cajas_calc(r) = '[["Prueba Forte (Aceites y cremas unidad)", true], ["Prueba Forte (Aceites y cremas unidad)", false]]'::jsonb,
    r::text);
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.pack('Prueba dos fijas', jsonb_build_array(
         pg_temp.pc('Prueba Aceite FS', 'Aceites y cremas', 'unidad'), pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad')))),
         'tarjeta', null, null, pg_temp.a(f, '12:05'));
  perform pg_temp.comprobar('vender: dos cajas fijas distintas del mismo formato, bien (total 62 €)',
    not r ? 'error' and (r #>> '{venta,total}')::numeric = 62
    and (select count(*) = 2 and bool_and(producto_fijo) from public.venta_lineas where tipo = 'pack_caja'
                and venta_id = (r #>> '{venta,id}')::uuid), r::text);
end;
$$;

-- Caja fija pendiente («se lo lleva otro día») y su entrega.
do $$
declare
  f constant date := '2027-02-04';
  r jsonb;
  v_p jsonb;
  v_fija uuid;
  v_otra uuid;
  v_stock integer := motor.stock_tienda(pg_temp.d('BASAURI'), pg_temp.prod('Prueba Forte'), pg_temp.fmt('Aceites y cremas', 'unidad'));
begin
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(
         pg_temp.pack('Prueba 2 Forte', jsonb_build_array(pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad', true),
                                                          pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad'))),
         pg_temp.pack('Prueba mixto fijo', jsonb_build_array(pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad'),
                                                             pg_temp.pc('Prueba Crema', 'Aceites y cremas', 'unidad', true)))),
         'efectivo', null, 'Cliente Prueba', pg_temp.a(f, '12:10'));
  perform pg_temp.comprobar('vender: una caja fija y una «cualquiera» pendientes, bien; el stock baja solo por las entregadas',
    not r ? 'error' and (r #>> '{venta,total}')::numeric = 95
    and motor.stock_tienda(pg_temp.d('BASAURI'), pg_temp.prod('Prueba Forte'), pg_temp.fmt('Aceites y cremas', 'unidad')) = v_stock - 2,
    r::text);
  v_p := motor.pendientes_entregar_de(pg_temp.bas());
  select (x ->> 'pendiente_id')::uuid into v_fija from jsonb_array_elements(v_p -> 'pendientes') x where (x ->> 'fija')::boolean;
  select (x ->> 'pendiente_id')::uuid into v_otra from jsonb_array_elements(v_p -> 'pendientes') x where not (x ->> 'fija')::boolean;
  perform pg_temp.comprobar('Pendientes: la fija, marcada y solo con su producto; la otra, con las variedades de siempre',
    (select jsonb_agg(jsonb_build_array((x ->> 'fija')::boolean,
                                        (select jsonb_agg(y ->> 'nombre' order by y ->> 'nombre') from jsonb_array_elements(x -> 'variedades') y
                                          where y ->> 'nombre' like 'Prueba %'))
                      order by (x ->> 'fija')::boolean desc)
       from jsonb_array_elements(v_p -> 'pendientes') x)
    = '[[true, ["Prueba Forte"]], [false, ["Prueba Aceite FS", "Prueba Crema", "Prueba Forte"]]]'::jsonb, v_p::text);
  r := motor.entregar_pendiente_de(pg_temp.bas(), v_fija, pg_temp.prod('Prueba Aceite FS'), pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Entregar la fija con otra variedad → error',
    pg_temp.mensaje(r) = 'Esta caja es de «Prueba Forte»: no se cambia por otra variedad.'
    and (select entrega = 'pendiente' from public.venta_lineas where id = v_fija), r::text);
  r := motor.entregar_pendiente_de(pg_temp.bas(), v_fija, pg_temp.prod('Prueba Forte'), pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Entregar la fija con su producto, bien (resta del stock)',
    not r ? 'error' and (select entrega = 'entregada' and producto_entregado_id = pg_temp.prod('Prueba Forte')
                           from public.venta_lineas where id = v_fija)
    and motor.stock_tienda(pg_temp.d('BASAURI'), pg_temp.prod('Prueba Forte'), pg_temp.fmt('Aceites y cremas', 'unidad')) = v_stock - 3,
    r::text);
  r := motor.entregar_pendiente_de(pg_temp.bas(), v_otra, pg_temp.prod('Prueba Aceite FS'), pg_temp.a(f, '13:05'));
  perform pg_temp.comprobar('La «cualquiera» pendiente se sigue entregando con otra variedad de su categoría y formato',
    not r ? 'error' and (select producto_entregado_id = pg_temp.prod('Prueba Aceite FS') from public.venta_lineas where id = v_otra), r::text);
  -- Otras dos pendientes (una fija de Forte y una «cualquiera» de Crema) que se entregan al final, con los productos ya
  -- desactivados (respuesta del propietario del 15/12/2026, PR #60).
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(
         pg_temp.pack('Prueba mixto fijo', jsonb_build_array(pg_temp.pc('Prueba Forte', 'Aceites y cremas', 'unidad', true),
                                                             pg_temp.pc('Prueba Crema', 'Aceites y cremas', 'unidad', true)))),
         'efectivo', null, 'Cliente Prueba', pg_temp.a(f, '13:10'));
  perform pg_temp.comprobar('Preparación: otra venta con una fija y una «cualquiera» pendientes', not r ? 'error', r::text);
end;
$$;

-- Con el pack desactivado, el producto ya se puede tocar; y no se vuelve a activar con el producto fuera de la venta.
-- Las pendientes de productos desactivados se siguen entregando con lo pedido.
do $$
declare
  r jsonb;
  v_p jsonb;
  v_fija uuid;
  v_otra uuid;
  v_unidad jsonb := jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 32));
begin
  r := jsonb_build_array(
    pg_temp.pack_guardar('Prueba 2 Forte', 50, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 2, 'Prueba Forte')), false),
    pg_temp.pack_guardar('Prueba mixto fijo', 45, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Forte'),
                                                                    pg_temp.bx('Aceites y cremas', 'unidad', 1)), false));
  r := pg_temp.producto('Prueba Forte', 'Aceites y cremas', 'regalo', v_unidad);
  perform pg_temp.comprobar('Con un pack activo todavía, sigue sin poder: error con ese pack',
    pg_temp.mensaje(r) = 'No se puede pasar «Prueba Forte» a Solo regalo: lo usa el pack «Prueba dos fijas».', r::text);
  perform pg_temp.pack_guardar('Prueba dos fijas', 62, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Forte'),
                                                                         pg_temp.bx('Aceites y cremas', 'unidad', 1, 'Prueba Aceite FS')), false);
  r := pg_temp.producto('Prueba Forte', 'Aceites y cremas', 'regalo', v_unidad);
  perform pg_temp.comprobar('Con los packs desactivados, pasar a «solo regalo» se puede', not r ? 'error', r::text);
  r := pg_temp.producto('Prueba Forte', 'Aceites y cremas', 'desactivado', v_unidad);
  perform pg_temp.comprobar('… y desactivarlo también', not r ? 'error', r::text);

  -- Una caja pendiente ya está pagada: se entrega con el producto pedido aunque después se haya desactivado; otra variedad
  -- (en una «cualquiera»), solo si está a la venta (respuesta del propietario del 15/12/2026, PR #60).
  r := pg_temp.producto('Prueba Crema', 'Aceites y cremas', 'desactivado', jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 20)));
  v_p := motor.pendientes_entregar_de(pg_temp.bas());
  select (x ->> 'pendiente_id')::uuid into v_fija from jsonb_array_elements(v_p -> 'pendientes') x where (x ->> 'fija')::boolean;
  select (x ->> 'pendiente_id')::uuid into v_otra from jsonb_array_elements(v_p -> 'pendientes') x where not (x ->> 'fija')::boolean;
  perform pg_temp.comprobar('Pendientes con los productos desactivados: la fija con su producto; la otra, la pedida y las que están a la venta',
    not r ? 'error' and (select jsonb_agg(jsonb_build_array((x ->> 'fija')::boolean,
                                        (select jsonb_agg(y ->> 'nombre') from jsonb_array_elements(x -> 'variedades') y
                                          where y ->> 'nombre' like 'Prueba %'))
                      order by (x ->> 'fija')::boolean desc)
       from jsonb_array_elements(v_p -> 'pendientes') x)
    = '[[true, ["Prueba Forte"]], [false, ["Prueba Crema", "Prueba Aceite FS"]]]'::jsonb, v_p::text);
  r := motor.entregar_pendiente_de(pg_temp.bas(), v_fija, pg_temp.prod('Prueba Forte'), pg_temp.a('2027-02-04', '14:00'));
  perform pg_temp.comprobar('La fija se entrega con su producto aunque esté desactivado',
    not r ? 'error' and (select entrega = 'entregada' and producto_entregado_id = pg_temp.prod('Prueba Forte')
                           from public.venta_lineas where id = v_fija), r::text);
  r := motor.entregar_pendiente_de(pg_temp.bas(), v_otra, pg_temp.prod('Prueba Muestra crema'), pg_temp.a('2027-02-04', '14:05'));
  perform pg_temp.comprobar('En la «cualquiera», otra variedad que no está a la venta (solo regalo) → error',
    pg_temp.mensaje(r) = 'Elige una variedad de la misma categoría y formato.', r::text);
  r := motor.entregar_pendiente_de(pg_temp.bas(), v_otra, pg_temp.prod('Prueba Forte'), pg_temp.a('2027-02-04', '14:05'));
  perform pg_temp.comprobar('… ni otra variedad desactivada',
    pg_temp.mensaje(r) = 'Elige una variedad de la misma categoría y formato.'
    and (select entrega = 'pendiente' from public.venta_lineas where id = v_otra), r::text);
  r := motor.entregar_pendiente_de(pg_temp.bas(), v_otra, pg_temp.prod('Prueba Crema'), pg_temp.a('2027-02-04', '14:05'));
  perform pg_temp.comprobar('La «cualquiera» se entrega con la pedida aunque esté desactivada',
    not r ? 'error' and (select entrega = 'entregada' and producto_entregado_id = pg_temp.prod('Prueba Crema')
                           from public.venta_lineas where id = v_otra), r::text);
  r := pg_temp.pack_guardar('Prueba Kush fija', 30, jsonb_build_array(pg_temp.bx('Invernadero', '10g', 1, 'Prueba Kush')), false);
  r := pg_temp.producto('Prueba Kush', 'Invernadero', 'venta', jsonb_build_array(pg_temp.pf('Invernadero', '4g')));
  perform pg_temp.comprobar('… y quitarle el formato', not r ? 'error', r::text);
  r := pg_temp.producto('Prueba Kush', 'Aceites y cremas', 'venta', jsonb_build_array(pg_temp.pf('Aceites y cremas', 'unidad', 12)));
  perform pg_temp.comprobar('… y cambiarlo de categoría', not r ? 'error', r::text);
  r := pg_temp.pack_guardar('Prueba 2 Forte', 50, jsonb_build_array(pg_temp.bx('Aceites y cremas', 'unidad', 2, 'Prueba Forte')), true);
  perform pg_temp.comprobar('Volver a activar el pack con su producto fuera de la venta → error',
    pg_temp.mensaje(r) = '«Prueba Forte» no está a la venta: en un pack activo, cada caja fija tiene que ser de un producto a la venta.'
    and not (select activo from public.catalogo_packs where id = pg_temp.packid('Prueba 2 Forte')), r::text);
  perform pg_temp.comprobar('Los packs precargados siguen igual (sin cajas fijas)',
    not exists (select 1 from public.catalogo_pack_cajas b join public.catalogo_packs k on k.id = b.pack_id
                 where b.producto_id is not null and k.nombre not like 'Prueba %'));
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
