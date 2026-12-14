-- Prueba 53 · Ventas en la tablet (T-0021 · Tarea 49). Ajuste por tienda apagado y encendido; permisos; catálogo para
-- vender; precio de complemento (los ejemplos del encargo); cajas, packs, regalos y solo regalos; Glovo; reintento;
-- el precio guardado no cambia con el catálogo; pendientes y su entrega; stock; mis ventas y totales; anular hoy;
-- pedir y decidir anulaciones de otro día; tienda_hoy.ventas_activas. Cuentas, nombres y productos inventados
-- (@osasun.invalid, «Prueba …»). Transacción deshecha al final.
begin;

-- Aísla la prueba de las cuentas y nombres reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.bilbao@osasun.invalid", "nombre": "Bilbao", "rol": "tienda", "centro": "BILBAO"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000002', 'tienda.bilbao@osasun.invalid')) x(id, correo);

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create temp table _v (clave text primary key, id uuid) on commit drop;
grant all on _v to authenticated;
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
create function pg_temp.bil() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000002'::uuid $$;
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
-- Líneas de venta.
create function pg_temp.caja(p_prod text, p_cat text, p_fmt text, p_cant numeric default 1, p_pend boolean default false)
returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'caja', 'producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt),
                            'cantidad', p_cant, 'pendiente', p_pend) $$;
create function pg_temp.regalo(p_prod text, p_cat text, p_fmt text, p_cant numeric default 1) returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'regalo', 'producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt),
                            'cantidad', p_cant) $$;
create function pg_temp.pc(p_prod text, p_cat text, p_fmt text, p_pend boolean default false) returns jsonb language sql as $$
  select jsonb_build_object('producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt), 'pendiente', p_pend) $$;
create function pg_temp.pack(p_nombre text, p_cajas jsonb) returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'pack', 'pack_id', pg_temp.packid(p_nombre), 'cajas', p_cajas) $$;
create function pg_temp.precio(p_lineas jsonb, p_forma text default 'efectivo', p_glovo numeric default null) returns jsonb
language sql as $$ select motor.precio_venta_de(pg_temp.bas(), p_lineas, p_forma, p_glovo) $$;
-- Importes de cada línea de un cálculo.
create function pg_temp.importes(j jsonb) returns jsonb language sql as $$
  select jsonb_agg((l ->> 'importe')::numeric) from jsonb_array_elements(j -> 'lineas') l $$;
create function pg_temp.vende(p_clave text, p_lineas jsonb, p_forma text, p_ahora timestamptz, p_glovo numeric default null,
                              p_cliente text default null) returns jsonb language plpgsql as $$
declare
  v_id uuid := coalesce(pg_temp.v(p_clave || ':id'), gen_random_uuid());
  r jsonb;
begin
  insert into _v values (p_clave || ':id', v_id) on conflict do nothing;
  r := motor.vender_de(pg_temp.bas(), v_id, p_lineas, p_forma, p_glovo, p_cliente, p_ahora);
  if r #>> '{venta,id}' is not null then
    insert into _v values (p_clave, (r #>> '{venta,id}')::uuid) on conflict do nothing;
  end if;
  return r;
end; $$;
create function pg_temp.stock(p_prod text, p_cat text, p_fmt text) returns integer language sql as $$
  select motor.stock_tienda(pg_temp.d('BASAURI'), pg_temp.prod(p_prod), pg_temp.fmt(p_cat, p_fmt)) $$;
create function pg_temp.venta(j jsonb, p_id uuid) returns jsonb language sql as $$
  select x from jsonb_array_elements(j -> 'ventas') x where (x ->> 'id')::uuid = p_id $$;

-- Personas de las tiendas, precios conocidos y productos y packs inventados.
insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000002', pg_temp.d('BILBAO'), 'Leire Prueba', 'siempre', null);
update public.catalogo_categorias set activa = true where nombre in ('Exterior', 'Invernadero', 'High tech', 'CBDX', 'Vapers');
update public.catalogo_formatos f set activo = true, precio = x.precio, precio_complemento = x.comp
  from (values ('Exterior', '3g', 10, null), ('Invernadero', '4g', 18, null), ('Invernadero', '10g', 37, null),
               ('High tech', '4g', 22, null), ('High tech', '10g', 47, null), ('CBDX', '2g', 13, 10), ('CBDX', '4g', 26, null),
               ('Vapers', 'unidad', 40, null)) x(cat, fmt, precio, comp)
 where f.id = pg_temp.fmt(x.cat, x.fmt);
insert into public.catalogo_productos (categoria_id, nombre, estado) values
  (pg_temp.cat('CBDX'), 'Prueba Amnesia', 'venta'), (pg_temp.cat('CBDX'), 'Prueba Critical', 'venta'),
  (pg_temp.cat('CBDX'), 'Prueba Lemon', 'venta'), (pg_temp.cat('CBDX'), 'Prueba Regalito', 'regalo'),
  (pg_temp.cat('CBDX'), 'Prueba Vieja', 'desactivado'), (pg_temp.cat('Invernadero'), 'Prueba Kush', 'venta'),
  (pg_temp.cat('Invernadero'), 'Prueba Haze', 'venta'), (pg_temp.cat('High tech'), 'Prueba Gelato', 'venta'),
  (pg_temp.cat('Vapers'), 'Prueba Vaper', 'venta'), (pg_temp.cat('Exterior'), 'Prueba Sin formato', 'venta');
insert into public.catalogo_producto_formatos (producto_id, formato_id, precio, precio_complemento, activo) values
  (pg_temp.prod('Prueba Amnesia'), pg_temp.fmt('CBDX', '2g'), null, null, true),
  (pg_temp.prod('Prueba Amnesia'), pg_temp.fmt('CBDX', '4g'), null, null, true),
  (pg_temp.prod('Prueba Critical'), pg_temp.fmt('CBDX', '2g'), null, null, true),
  (pg_temp.prod('Prueba Lemon'), pg_temp.fmt('CBDX', '2g'), 15, 11, true),
  (pg_temp.prod('Prueba Regalito'), pg_temp.fmt('CBDX', '2g'), null, null, true),
  (pg_temp.prod('Prueba Vieja'), pg_temp.fmt('CBDX', '2g'), null, null, true),
  (pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '4g'), null, null, true),
  (pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '10g'), null, null, true),
  (pg_temp.prod('Prueba Haze'), pg_temp.fmt('Invernadero', '4g'), null, null, true),
  (pg_temp.prod('Prueba Haze'), pg_temp.fmt('Invernadero', '10g'), null, null, true),
  (pg_temp.prod('Prueba Gelato'), pg_temp.fmt('High tech', '4g'), null, null, true),
  (pg_temp.prod('Prueba Vaper'), pg_temp.fmt('Vapers', 'unidad'), null, null, true),
  (pg_temp.prod('Prueba Sin formato'), pg_temp.fmt('Exterior', '3g'), null, null, false);
insert into public.catalogo_packs (nombre, precio, activo) values
  ('Prueba pack inv', 50, true), ('Prueba pack HT', 45, true), ('Prueba pack viejo', 30, false);
insert into public.catalogo_pack_cajas (pack_id, formato_id, cantidad, orden) values
  (pg_temp.packid('Prueba pack inv'), pg_temp.fmt('Invernadero', '4g'), 1, 1),
  (pg_temp.packid('Prueba pack inv'), pg_temp.fmt('Invernadero', '10g'), 1, 2),
  (pg_temp.packid('Prueba pack HT'), pg_temp.fmt('High tech', '4g'), 2, 1),
  (pg_temp.packid('Prueba pack viejo'), pg_temp.fmt('CBDX', '2g'), 1, 1);

-- ---------------------------------------------------------------------------
-- Ajuste apagado: nada cambia
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-03';
  v_ahora timestamptz := pg_temp.a('2027-02-03', '12:00');
  v_l jsonb := jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g'));
  v_r jsonb;
begin
  perform pg_temp.comprobar('El ajuste ventas_tienda_activa existe en false en cada tienda',
    (select count(*) = (select count(*) from public.centros_trabajo where tipo = 'tienda') and bool_and(valor = 'false'::jsonb)
       from public.configuracion where clave = 'ventas_tienda_activa' and centro_id is not null));
  v_r := jsonb_build_array(motor.catalogo_venta_de(pg_temp.bas()), motor.precio_venta_de(pg_temp.bas(), v_l, 'efectivo', null),
           motor.vender_de(pg_temp.bas(), gen_random_uuid(), v_l, 'efectivo', null, null, v_ahora),
           motor.pendientes_entregar_de(pg_temp.bas()), motor.entregar_pendiente_de(pg_temp.bas(), gen_random_uuid(), null, v_ahora),
           motor.mis_ventas_de(pg_temp.bas(), null, v_ahora), motor.anular_venta_de(pg_temp.bas(), gen_random_uuid(), 'x', v_ahora),
           motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), gen_random_uuid(), 'x', null, v_ahora));
  perform pg_temp.comprobar('Apagado: las 8 funciones de la tienda dicen que no está activado',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO'
                     and pg_temp.mensaje(x) = 'Las ventas en la tablet todavía no están activadas en esta tienda.') and count(*) = 8
       from jsonb_array_elements(v_r) x), v_r::text);
  perform pg_temp.comprobar('Apagado: tienda_hoy trae ventas_activas false',
    (motor.tienda_hoy_de(pg_temp.bas(), v_ahora) -> 'ventas_activas') = 'false'::jsonb);
  perform pg_temp.comprobar('Apagado: no se guarda nada', not exists (select 1 from public.ventas where centro_id = pg_temp.d('BASAURI')));
end;
$$;

update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('BASAURI');

-- ---------------------------------------------------------------------------
-- Catálogo para vender
-- ---------------------------------------------------------------------------
do $$
declare
  v_c jsonb := motor.catalogo_venta_de(pg_temp.bas());
  v_p jsonb;
begin
  perform pg_temp.comprobar('Encendido: tienda_hoy trae ventas_activas true (y Bilbao false)',
    (motor.tienda_hoy_de(pg_temp.bas(), pg_temp.a('2027-02-03', '10:00')) -> 'ventas_activas') = 'true'::jsonb
    and (motor.tienda_hoy_de(pg_temp.bil(), pg_temp.a('2027-02-03', '10:00')) -> 'ventas_activas') = 'false'::jsonb);
  select jsonb_object_agg(p ->> 'nombre', (select jsonb_agg(jsonb_build_array(c ->> 'nombre', f ->> 'nombre', (f ->> 'precio')::numeric,
                                                                             (f ->> 'precio_complemento')::numeric))
                                             from jsonb_array_elements(p -> 'formatos') f))
    into v_p
    from jsonb_array_elements(v_c -> 'categorias') c, jsonb_array_elements(c -> 'productos') p
   where p ->> 'nombre' like 'Prueba %';
  perform pg_temp.comprobar('Catálogo: los productos a la venta con sus formatos activos y su precio (y complemento)',
    v_p = '{"Prueba Amnesia": [["CBDX", "2g", 13, 10], ["CBDX", "4g", 26, null]], "Prueba Critical": [["CBDX", "2g", 13, 10]],
            "Prueba Lemon": [["CBDX", "2g", 15, 11]], "Prueba Kush": [["Invernadero", "4g", 18, null], ["Invernadero", "10g", 37, null]],
            "Prueba Haze": [["Invernadero", "4g", 18, null], ["Invernadero", "10g", 37, null]],
            "Prueba Gelato": [["High tech", "4g", 22, null]], "Prueba Vaper": [["Vapers", "unidad", 40, null]]}'::jsonb,
    v_p::text);
  perform pg_temp.comprobar('Catálogo: el producto solo regalo sale solo en regalos; el desactivado, en ninguno',
    (select jsonb_agg(r ->> 'nombre') from jsonb_array_elements(v_c -> 'regalos') r where r ->> 'nombre' like 'Prueba %')
      = '["Prueba Regalito"]'
    and v_c::text not like '%Prueba Vieja%' and v_c::text not like '%Prueba Sin formato%', (v_c -> 'regalos')::text);
  v_p := (select k from jsonb_array_elements(v_c -> 'packs') k where k ->> 'nombre' = 'Prueba pack inv');
  perform pg_temp.comprobar('Catálogo: packs activos con sus cajas y las variedades que se pueden elegir',
    (select jsonb_agg(jsonb_build_array(b ->> 'categoria', b ->> 'formato', (b ->> 'cantidad')::int,
                                        (select jsonb_agg(x ->> 'nombre') from jsonb_array_elements(b -> 'variedades') x
                                          where x ->> 'nombre' like 'Prueba %')))
       from jsonb_array_elements(v_p -> 'cajas') b)
    = '[["Invernadero", "4g", 1, ["Prueba Haze", "Prueba Kush"]], ["Invernadero", "10g", 1, ["Prueba Haze", "Prueba Kush"]]]'::jsonb
    and (v_p ->> 'precio')::numeric = 50
    and not exists (select 1 from jsonb_array_elements(v_c -> 'packs') k where k ->> 'nombre' = 'Prueba pack viejo'),
    v_p::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Precio de complemento y cálculo (precio_venta no guarda nada)
-- ---------------------------------------------------------------------------
do $$
declare
  v_r jsonb;
begin
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')));
  perform pg_temp.comprobar('Complemento: una 2g, 13 €', (v_r ->> 'total')::numeric = 13, v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g'), pg_temp.caja('Prueba Critical', 'CBDX', '2g')));
  perform pg_temp.comprobar('Complemento: 2g + 2g, 26 €', (v_r ->> 'total')::numeric = 26 and pg_temp.importes(v_r) = '[13, 13]', v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 2)));
  perform pg_temp.comprobar('Complemento: una línea de cantidad 2, 26 €', (v_r ->> 'total')::numeric = 26, v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 3)));
  perform pg_temp.comprobar('Complemento: 2g × 3, 36 € (13 + 13 + 10) y el texto lo dice',
    (v_r ->> 'total')::numeric = 36 and v_r #>> '{lineas,0,texto}' = '3 × Prueba Amnesia (CBDX 2g) — 36,00 € (1 a precio de complemento)'
    and (v_r #>> '{lineas,0,unidades_complemento}')::int = 1, v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Kush', 'Invernadero', '4g'), pg_temp.caja('Prueba Amnesia', 'CBDX', '2g'),
                                          pg_temp.caja('Prueba Critical', 'CBDX', '2g')));
  perform pg_temp.comprobar('Complemento: invernadero 4g + 2g + 2g = 18 + 10 + 10',
    (v_r ->> 'total')::numeric = 38 and pg_temp.importes(v_r) = '[18, 10, 10]'
    and v_r #>> '{lineas,1,texto}' = '1 × Prueba Amnesia (CBDX 2g) — 10,00 € (a precio de complemento)', v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.pack('Prueba pack inv', jsonb_build_array(pg_temp.pc('Prueba Kush', 'Invernadero', '4g'),
                                                                                            pg_temp.pc('Prueba Haze', 'Invernadero', '10g'))),
                                          pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')));
  perform pg_temp.comprobar('Complemento: con un pack, la 2g va a 10 € (50 + 10)',
    (v_r ->> 'total')::numeric = 60 and pg_temp.importes(v_r) = '[50, 10]'
    and v_r #>> '{lineas,0,texto}' = 'Prueba pack inv — 50,00 €'
    and v_r #> '{lineas,0,cajas}' @> '[{"texto": "Prueba Kush (Invernadero 4g)"}, {"texto": "Prueba Haze (Invernadero 10g)"}]', v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 2), pg_temp.caja('Prueba Lemon', 'CBDX', '2g')));
  perform pg_temp.comprobar('Complemento: las dos más caras a precio normal (Lemon 15 y una Amnesia 13; la otra a 10)',
    (v_r ->> 'total')::numeric = 38 and pg_temp.importes(v_r) = '[23, 15]', v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 3), pg_temp.caja('Prueba Lemon', 'CBDX', '2g', 2)));
  perform pg_temp.comprobar('Complemento: el precio de complemento de cada producto (2 Lemon a 15; 3 Amnesia a 10)',
    (v_r ->> 'total')::numeric = 60 and pg_temp.importes(v_r) = '[30, 30]', v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Vaper', 'Vapers', 'unidad'), pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')));
  perform pg_temp.comprobar('Complemento: con una caja sin precio de complemento (vaper), la 2g va a 10 €',
    (v_r ->> 'total')::numeric = 50 and pg_temp.importes(v_r) = '[40, 10]', v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g'), pg_temp.regalo('Prueba Kush', 'Invernadero', '4g'),
                                          pg_temp.regalo('Prueba Regalito', 'CBDX', '2g', 2)));
  perform pg_temp.comprobar('Complemento: los regalos no cuentan (2g + regalos = 13 €; regalos a 0 €)',
    (v_r ->> 'total')::numeric = 13 and pg_temp.importes(v_r) = '[13, 0, 0]'
    and v_r #>> '{lineas,2,texto}' = 'Regalo: 2 × Prueba Regalito (CBDX 2g)', v_r::text);
  v_r := motor.calcular_venta(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 2),
                                                pg_temp.caja('Prueba Critical', 'CBDX', '2g', 1, true)), 'efectivo', null, 'Cliente');
  perform pg_temp.comprobar('Complemento: una pendiente cuenta como las demás (2g × 2 + 2g pendiente = 36 €)',
    (v_r ->> 'total')::numeric = 36 and (v_r ->> 'hay_pendientes')::boolean, v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 3), pg_temp.regalo('Prueba Regalito', 'CBDX', '2g')),
                        'glovo', 30);
  perform pg_temp.comprobar('Glovo: el total es el importe; sin precios por línea ni complemento',
    (v_r ->> 'total')::numeric = 30 and pg_temp.importes(v_r) = '[null, null]'
    and v_r #>> '{lineas,0,texto}' = '3 × Prueba Amnesia (CBDX 2g)' and (v_r #>> '{lineas,0,unidades_complemento}')::int = 0, v_r::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.regalo('Prueba Regalito', 'CBDX', '2g')), 'tarjeta');
  perform pg_temp.comprobar('Solo regalos: se puede, con total 0', (v_r ->> 'total')::numeric = 0 and not v_r ? 'error', v_r::text);
  perform pg_temp.comprobar('precio_venta no guarda nada', not exists (select 1 from public.ventas where centro_id = pg_temp.d('BASAURI')));
end;
$$;

-- ---------------------------------------------------------------------------
-- Errores del cálculo
-- ---------------------------------------------------------------------------
do $$
declare
  ok jsonb := pg_temp.caja('Prueba Amnesia', 'CBDX', '2g');
  v_r jsonb;
  v_casos jsonb := '[]';
  x record;
begin
  for x in select * from (values
    ('forma de pago no válida', pg_temp.precio(jsonb_build_array(ok), 'bizum'), 'DATOS_NO_VALIDOS', 'Elige cómo paga: efectivo, tarjeta/Bizum o Glovo.', null),
    ('Glovo sin importe', pg_temp.precio(jsonb_build_array(ok), 'glovo'), 'DATOS_NO_VALIDOS', 'Con Glovo, escribe el importe del pedido.', null),
    ('Glovo a 0', pg_temp.precio(jsonb_build_array(ok), 'glovo', 0), 'DATOS_NO_VALIDOS', 'Con Glovo, escribe el importe del pedido.', null),
    ('importe de Glovo sin Glovo', pg_temp.precio(jsonb_build_array(ok), 'efectivo', 10), 'DATOS_NO_VALIDOS', 'El importe de Glovo solo va con Glovo.', null),
    ('sin líneas', pg_temp.precio('[]'), 'DATOS_NO_VALIDOS', 'Añade al menos un producto.', null),
    ('cantidad 0', pg_temp.precio(jsonb_build_array(ok, pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 0))), 'CANTIDAD_FUERA_DE_RANGO', 'La cantidad va de 1 a 20.', 2),
    ('cantidad 21', pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 21))), 'CANTIDAD_FUERA_DE_RANGO', 'La cantidad va de 1 a 20.', 1),
    ('cantidad con decimales', pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 1.5))), 'CANTIDAD_FUERA_DE_RANGO', 'La cantidad va de 1 a 20.', 1),
    ('regalo vendido como caja', pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Regalito', 'CBDX', '2g'))), 'DATOS_NO_VALIDOS', 'Ese producto no está a la venta en ese formato.', 1),
    ('producto desactivado', pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Vieja', 'CBDX', '2g'))), 'DATOS_NO_VALIDOS', 'Ese producto no está a la venta en ese formato.', 1),
    ('regalo desactivado', pg_temp.precio(jsonb_build_array(pg_temp.regalo('Prueba Vieja', 'CBDX', '2g'))), 'DATOS_NO_VALIDOS', 'Ese producto no se puede regalar en ese formato.', 1),
    ('formato del producto desactivado', pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Sin formato', 'Exterior', '3g'))), 'DATOS_NO_VALIDOS', 'Ese producto no está a la venta en ese formato.', 1),
    ('formato que no tiene', pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Critical', 'CBDX', '4g'))), 'DATOS_NO_VALIDOS', 'Ese producto no está a la venta en ese formato.', 1),
    ('formato de otra categoría', pg_temp.precio(jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'Invernadero', '4g'))), 'DATOS_NO_VALIDOS', 'Ese producto no está a la venta en ese formato.', 1),
    ('regalo pendiente', pg_temp.precio(jsonb_build_array(pg_temp.regalo('Prueba Regalito', 'CBDX', '2g') || '{"pendiente": true}')), 'DATOS_NO_VALIDOS', 'Un regalo no queda pendiente: dalo o no lo apuntes.', 1),
    ('tipo no válido', pg_temp.precio('[{"tipo": "otro"}]'), 'DATOS_NO_VALIDOS', 'Cada línea es una caja, un pack o un regalo.', 1),
    ('pack desactivado', pg_temp.precio(jsonb_build_array(pg_temp.pack('Prueba pack viejo', jsonb_build_array(pg_temp.pc('Prueba Amnesia', 'CBDX', '2g'))))), 'DATOS_NO_VALIDOS', 'Ese pack no está a la venta.', 1),
    ('pack con una caja de menos', pg_temp.precio(jsonb_build_array(pg_temp.pack('Prueba pack inv', jsonb_build_array(pg_temp.pc('Prueba Kush', 'Invernadero', '4g'))))), 'DATOS_NO_VALIDOS', 'El pack «Prueba pack inv» lleva 2 cajas: elige la variedad de cada una.', 1),
    ('pack con dos cajas del mismo formato', pg_temp.precio(jsonb_build_array(pg_temp.pack('Prueba pack inv', jsonb_build_array(pg_temp.pc('Prueba Kush', 'Invernadero', '4g'), pg_temp.pc('Prueba Haze', 'Invernadero', '4g'))))), 'DATOS_NO_VALIDOS', 'En el pack «Prueba pack inv», cada caja tiene que ser de su categoría y formato.', 1),
    ('pack con una caja de otra categoría', pg_temp.precio(jsonb_build_array(pg_temp.pack('Prueba pack HT', jsonb_build_array(pg_temp.pc('Prueba Gelato', 'High tech', '4g'), pg_temp.pc('Prueba Kush', 'Invernadero', '4g'))))), 'DATOS_NO_VALIDOS', 'En el pack «Prueba pack HT», cada caja tiene que ser de su categoría y formato.', 1)
  ) t(caso, r, cod, msg, linea) loop
    if pg_temp.codigo(x.r) is distinct from x.cod or pg_temp.mensaje(x.r) is distinct from x.msg
       or (x.linea is not null and (x.r #>> '{error,linea}')::int is distinct from x.linea) then
      v_casos := v_casos || jsonb_build_array(jsonb_build_object('caso', x.caso, 'respuesta', x.r));
    end if;
  end loop;
  perform pg_temp.comprobar('Errores del cálculo: 20 casos con su código, mensaje y línea', v_casos = '[]', v_casos::text);
  v_r := pg_temp.precio(jsonb_build_array(pg_temp.pack('Prueba pack HT', jsonb_build_array(pg_temp.pc('Prueba Gelato', 'High tech', '4g'),
                                                                                           pg_temp.pc('Prueba Gelato', 'High tech', '4g')))));
  perform pg_temp.comprobar('Pack con 2 cajas del mismo formato y la misma variedad: vale (45 €)', (v_r ->> 'total')::numeric = 45, v_r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Vender (miércoles 03/02/2027)
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-03';
  v_r jsonb;
  v_r2 jsonb;
  v_largo text := repeat('a', 61);
begin
  v_r := pg_temp.vende('antes', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'efectivo', pg_temp.a(f, '10:50'));
  perform pg_temp.comprobar('Sin nadie en el turno: SIN_PERSONA', pg_temp.codigo(v_r) = 'SIN_PERSONA', v_r::text);
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));

  v_r := pg_temp.vende('v1', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 3)), 'efectivo', pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('Vender: guarda y devuelve la venta y el resumen del día',
    v_r #>> '{venta,hora}' = '12:00' and v_r #>> '{venta,nombre}' = 'Ane Prueba' and v_r #>> '{venta,forma_pago_texto}' = 'Efectivo'
    and (v_r #>> '{venta,total}')::numeric = 36 and v_r #>> '{venta,estado}' = 'valida' and (v_r ->> 'ya_guardada')::boolean = false
    and v_r -> 'resumen' = '{"z": 36, "glovo": 0, "ventas": 1, "tarjeta": 0, "efectivo": 36, "solo_regalos": 0, "ventas_glovo": 0}'::jsonb
    and (select fecha = f and jornada_id is not null and persona_tienda_id = pg_temp.ane() from public.ventas where id = pg_temp.v('v1')),
    v_r::text);
  perform pg_temp.comprobar('Vender: cada línea guarda su precio normal, el de complemento y su importe',
    (select jsonb_agg(jsonb_build_array(tipo, cantidad, precio, precio_complemento, unidades_complemento, importe))
       from public.venta_lineas where venta_id = pg_temp.v('v1')) = '[["caja", 3, 13, 10, 1, 36]]'::jsonb);
  v_r2 := pg_temp.vende('v1', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 3)), 'efectivo', pg_temp.a(f, '12:01'));
  perform pg_temp.comprobar('Reintento con el mismo id_cliente: la misma venta, sin repetirla ni restar otra vez',
    v_r2 #>> '{venta,id}' = v_r #>> '{venta,id}' and (v_r2 ->> 'ya_guardada')::boolean
    and (select count(*) from public.ventas where centro_id = pg_temp.d('BASAURI')) = 1
    and pg_temp.stock('Prueba Amnesia', 'CBDX', '2g') = -3, v_r2::text);

  v_r := pg_temp.vende('v2', jsonb_build_array(
           pg_temp.pack('Prueba pack inv', jsonb_build_array(pg_temp.pc('Prueba Kush', 'Invernadero', '4g'),
                                                             pg_temp.pc('Prueba Kush', 'Invernadero', '10g', true))),
           pg_temp.regalo('Prueba Regalito', 'CBDX', '2g')), 'tarjeta', pg_temp.a(f, '12:05'));
  perform pg_temp.comprobar('Pendiente sin cliente: hay que escribirlo', pg_temp.codigo(v_r) = 'DATOS_NO_VALIDOS'
    and pg_temp.mensaje(v_r) = 'Hay cajas pendientes de entregar: escribe el nombre del cliente para apartarlas.', v_r::text);
  v_r := pg_temp.vende('v2b', jsonb_build_array(pg_temp.caja('Prueba Gelato', 'High tech', '4g', 1, true)), 'tarjeta',
                       pg_temp.a(f, '12:05'), null, v_largo);
  perform pg_temp.comprobar('Cliente de más de 60 letras: no', pg_temp.mensaje(v_r) = 'El nombre del cliente, 60 letras como mucho.', v_r::text);
  v_r := motor.vender_de(pg_temp.bas(), null, jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'efectivo', null, null,
                         pg_temp.a(f, '12:05'));
  perform pg_temp.comprobar('Sin id_cliente: no', pg_temp.codigo(v_r) = 'DATOS_NO_VALIDOS', v_r::text);
  v_r := pg_temp.vende('v2', jsonb_build_array(
           pg_temp.pack('Prueba pack inv', jsonb_build_array(pg_temp.pc('Prueba Kush', 'Invernadero', '4g'),
                                                             pg_temp.pc('Prueba Kush', 'Invernadero', '10g', true))),
           pg_temp.regalo('Prueba Regalito', 'CBDX', '2g')), 'tarjeta', pg_temp.a(f, '12:05'), null, '  Cliente   Prueba ');
  perform pg_temp.comprobar('Pack con una caja pendiente y un regalo: el pack lleva el precio y sus cajas cuelgan a 0 €',
    (v_r #>> '{venta,total}')::numeric = 50 and v_r #>> '{venta,cliente}' = 'Cliente Prueba'
    and (select jsonb_agg(jsonb_build_array(l.tipo, l.importe, l.pendiente, l.entrega, l.padre_id is not null) order by l.padre_id nulls first, l.orden)
           from public.venta_lineas l where l.venta_id = pg_temp.v('v2'))
        = '[["pack", 50, false, null, false], ["regalo", 0, false, null, false], ["pack_caja", 0, false, null, true], ["pack_caja", 0, true, "pendiente", true]]'::jsonb,
    v_r::text);
  v_r := pg_temp.vende('v3', jsonb_build_array(pg_temp.caja('Prueba Critical', 'CBDX', '2g', 2)), 'glovo', pg_temp.a(f, '12:10'), 30);
  perform pg_temp.comprobar('Glovo: total = importe y sin precio en las líneas',
    (v_r #>> '{venta,total}')::numeric = 30
    and (select bool_and(precio is null and importe is null) from public.venta_lineas where venta_id = pg_temp.v('v3')), v_r::text);
  v_r := pg_temp.vende('v4', jsonb_build_array(pg_temp.regalo('Prueba Regalito', 'CBDX', '2g')), 'efectivo', pg_temp.a(f, '12:15'));
  perform pg_temp.comprobar('Solo regalos: se guarda con total 0', (v_r #>> '{venta,total}')::numeric = 0, v_r::text);
  v_r := pg_temp.vende('v5', jsonb_build_array(pg_temp.caja('Prueba Gelato', 'High tech', '4g', 1, true)), 'tarjeta',
                       pg_temp.a(f, '12:20'), null, 'Otra Prueba');
  v_r := pg_temp.vende('v6', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'efectivo', pg_temp.a(f, '12:25'));
  perform pg_temp.comprobar('Resumen del día: nº de ventas (efectivo y tarjeta con total), efectivo, tarjeta, Z y Glovo aparte',
    v_r -> 'resumen' = '{"z": 121, "glovo": 30, "ventas": 4, "tarjeta": 72, "efectivo": 49, "solo_regalos": 1, "ventas_glovo": 1}'::jsonb,
    (v_r -> 'resumen')::text);
  perform pg_temp.comprobar('Stock: restan las cajas vendidas, las del pack y los regalos; la pendiente no',
    jsonb_build_array(pg_temp.stock('Prueba Amnesia', 'CBDX', '2g'), pg_temp.stock('Prueba Kush', 'Invernadero', '4g'),
                      pg_temp.stock('Prueba Kush', 'Invernadero', '10g'), pg_temp.stock('Prueba Regalito', 'CBDX', '2g'),
                      pg_temp.stock('Prueba Critical', 'CBDX', '2g'), pg_temp.stock('Prueba Gelato', 'High tech', '4g'))
    = '[-4, -1, 0, -2, -2, 0]'::jsonb);

  -- El precio guardado no cambia si luego cambia el catálogo.
  update public.catalogo_formatos set precio = 14, precio_complemento = 11 where id = pg_temp.fmt('CBDX', '2g');
  v_r := pg_temp.venta(motor.mis_ventas_de(pg_temp.bas(), f, pg_temp.a(f, '12:30')), pg_temp.v('v1'));
  perform pg_temp.comprobar('Cambia el precio en el catálogo: la venta guardada sigue igual',
    (v_r ->> 'total')::numeric = 36 and v_r #>> '{lineas,0,texto}' = '3 × Prueba Amnesia (CBDX 2g) — 36,00 € (1 a precio de complemento)'
    and (select precio from public.venta_lineas where venta_id = pg_temp.v('v1')) = 13, v_r::text);
  update public.catalogo_formatos set precio = 13, precio_complemento = 10 where id = pg_temp.fmt('CBDX', '2g');
end;
$$;

-- ---------------------------------------------------------------------------
-- Mis ventas y cajas pendientes
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-03';
  v_m jsonb := motor.mis_ventas_de(pg_temp.bas(), null, pg_temp.a(f, '12:40'));
  v_p jsonb := motor.pendientes_entregar_de(pg_temp.bas());
  v_kush uuid;
  v_gelato uuid;
  v_r jsonb;
begin
  perform pg_temp.comprobar('Mis ventas: las del día, la última primero',
    v_m ->> 'fecha' = f::text and (v_m ->> 'es_hoy')::boolean
    and (select jsonb_agg(x ->> 'hora') from jsonb_array_elements(v_m -> 'ventas') x) = '["12:25", "12:20", "12:15", "12:10", "12:05", "12:00"]',
    v_m::text);
  perform pg_temp.comprobar('Mis ventas: textos listos, con la caja pendiente y su cliente',
    (pg_temp.venta(v_m, pg_temp.v('v2')) #>> '{lineas,0,texto}' = 'Prueba pack inv — 50,00 €'
        and (select jsonb_agg(c ->> 'texto') from jsonb_array_elements(pg_temp.venta(v_m, pg_temp.v('v2')) #> '{lineas,0,cajas}') c)
            = '["Prueba Kush (Invernadero 4g)", "Prueba Kush (Invernadero 10g) — pendiente de entregar a Cliente Prueba"]'
        and pg_temp.venta(v_m, pg_temp.v('v2')) #>> '{lineas,1,texto}' = 'Regalo: 1 × Prueba Regalito (CBDX 2g)'
        and pg_temp.venta(v_m, pg_temp.v('v5')) #>> '{lineas,0,texto}'
            = '1 × Prueba Gelato (High tech 4g) — 22,00 € — pendiente de entregar a Otra Prueba'
        and pg_temp.venta(v_m, pg_temp.v('v3')) #>> '{lineas,0,texto}' = '2 × Prueba Critical (CBDX 2g)'
        and pg_temp.venta(v_m, pg_temp.v('v3')) ->> 'forma_pago_texto' = 'Glovo'),
    v_m::text);
  perform pg_temp.comprobar('Pendientes de entregar: las dos, con su cliente y las variedades que se pueden dar',
    (select jsonb_agg(jsonb_build_array(x ->> 'cliente', x ->> 'texto',
                                        (select jsonb_agg(y ->> 'nombre') from jsonb_array_elements(x -> 'variedades') y
                                          where y ->> 'nombre' like 'Prueba %')))
       from jsonb_array_elements(v_p -> 'pendientes') x)
    = '[["Cliente Prueba", "Prueba Kush (Invernadero 10g)", ["Prueba Kush", "Prueba Haze"]],
        ["Otra Prueba", "1 × Prueba Gelato (High tech 4g) — 22,00 €", ["Prueba Gelato"]]]'::jsonb, v_p::text);
  v_kush := (v_p #>> '{pendientes,0,pendiente_id}')::uuid;
  v_gelato := (v_p #>> '{pendientes,1,pendiente_id}')::uuid;
  v_r := motor.entregar_pendiente_de(pg_temp.bas(), v_gelato, pg_temp.prod('Prueba Kush'), pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Entregar otra variedad de otra categoría o formato: no',
    pg_temp.codigo(v_r) = 'DATOS_NO_VALIDOS' and pg_temp.mensaje(v_r) = 'Elige una variedad de la misma categoría y formato.', v_r::text);
  v_r := motor.entregar_pendiente_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba Kush'), pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Entregar una pendiente que no existe: NO_ENCONTRADO', pg_temp.codigo(v_r) = 'NO_ENCONTRADO', v_r::text);
  v_r := motor.entregar_pendiente_de(pg_temp.bas(), v_kush, pg_temp.prod('Prueba Haze'), pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Entregar con otra variedad de la misma categoría y formato: resta ese día y queda quién y cuándo',
    jsonb_array_length(v_r -> 'pendientes') = 1
    and pg_temp.stock('Prueba Haze', 'Invernadero', '10g') = -1 and pg_temp.stock('Prueba Kush', 'Invernadero', '10g') = 0
    and (select entrega = 'entregada' and producto_id = pg_temp.prod('Prueba Kush') and producto_entregado_id = pg_temp.prod('Prueba Haze')
                and entregada_nombre = 'Ane Prueba' and entregada_en = pg_temp.a(f, '13:00')
           from public.venta_lineas where id = v_kush), v_r::text);
  v_r := motor.entregar_pendiente_de(pg_temp.bas(), v_kush, pg_temp.prod('Prueba Kush'), pg_temp.a(f, '13:05'));
  perform pg_temp.comprobar('Entregar dos veces: error', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO'
    and pg_temp.mensaje(v_r) = 'Esta caja ya está entregada.' and pg_temp.stock('Prueba Kush', 'Invernadero', '10g') = 0, v_r::text);
  v_m := motor.mis_ventas_de(pg_temp.bas(), f, pg_temp.a(f, '13:10'));
  perform pg_temp.comprobar('Mis ventas: la caja entregada lo dice, con la variedad que se dio',
    (select jsonb_agg(c ->> 'texto') from jsonb_array_elements(pg_temp.venta(v_m, pg_temp.v('v2')) #> '{lineas,0,cajas}') c)
    = '["Prueba Kush (Invernadero 4g)", "Prueba Kush (Invernadero 10g) — entregada el 03/02 (Prueba Haze)"]', v_m::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Anular hoy
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-03';
  v_r jsonb;
begin
  v_r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v6'), 'mal', pg_temp.a(f, '13:30'));
  perform pg_temp.comprobar('Anular sin un porqué de 10 letras: MOTIVO_OBLIGATORIO', pg_temp.codigo(v_r) = 'MOTIVO_OBLIGATORIO', v_r::text);
  v_r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v6'), 'Cobrada dos veces por error', pg_temp.a(f, '13:30'));
  perform pg_temp.comprobar('Anular hoy: no se borra, sale anulada, vuelve el stock y deja de contar',
    pg_temp.venta(v_r, pg_temp.v('v6')) ->> 'estado' = 'anulada'
    and pg_temp.venta(v_r, pg_temp.v('v6')) ->> 'motivo_anulacion' = 'Cobrada dos veces por error'
    and (v_r #>> '{resumen,ventas}')::int = 3 and (v_r #>> '{resumen,efectivo}')::numeric = 36
    and pg_temp.stock('Prueba Amnesia', 'CBDX', '2g') = -3
    and (select anulada_por = 'Ane Prueba' from public.ventas where id = pg_temp.v('v6')), v_r::text);
  v_r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v6'), 'Cobrada dos veces por error', pg_temp.a(f, '13:31'));
  perform pg_temp.comprobar('Anular otra vez: error', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO'
    and pg_temp.mensaje(v_r) = 'Esta venta ya está anulada.' and pg_temp.stock('Prueba Amnesia', 'CBDX', '2g') = -3, v_r::text);
  v_r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v2'), 'El cliente devuelve el pack entero', pg_temp.a(f, '13:40'));
  perform pg_temp.comprobar('Anular un pack con su caja ya entregada y un regalo: vuelve todo lo que restó',
    pg_temp.stock('Prueba Kush', 'Invernadero', '4g') = 0 and pg_temp.stock('Prueba Haze', 'Invernadero', '10g') = 0
    and pg_temp.stock('Prueba Regalito', 'CBDX', '2g') = -1, v_r::text);
  v_r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v5'), 'El cliente ya no la quiere', pg_temp.a(f, '13:45'));
  perform pg_temp.comprobar('Anular una venta con la caja aún pendiente: la pendiente queda anulada y no se mueve el stock',
    jsonb_array_length(motor.pendientes_entregar_de(pg_temp.bas()) -> 'pendientes') = 0
    and pg_temp.stock('Prueba Gelato', 'High tech', '4g') = 0
    and pg_temp.venta(v_r, pg_temp.v('v5')) #>> '{lineas,0,texto}'
        = '1 × Prueba Gelato (High tech 4g) — 22,00 € — pendiente anulada'
    and v_r -> 'resumen' = '{"z": 36, "glovo": 30, "ventas": 1, "tarjeta": 0, "efectivo": 36, "solo_regalos": 1, "ventas_glovo": 1}'::jsonb,
    v_r::text);
  perform pg_temp.comprobar('Anular: los movimientos de stock quedan (no se borra nada)',
    (select count(*) from public.movimientos_stock_tienda where venta_id = pg_temp.v('v2')) = 6
    and (select count(*) from public.venta_lineas where venta_id in (pg_temp.v('v2'), pg_temp.v('v5'), pg_temp.v('v6'))) = 6);
end;
$$;

-- ---------------------------------------------------------------------------
-- Otro día: pedir la anulación; Administración decide (jueves 04/02/2027)
-- ---------------------------------------------------------------------------
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('BILBAO');
do $$
declare
  f constant date := '2027-02-03';
  f2 constant date := '2027-02-04';
  v_r jsonb;
  v_s1 uuid := gen_random_uuid();
  v_s2 uuid := gen_random_uuid();
  v_mov bigint;
  v_correcta jsonb := jsonb_build_object('lineas', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 2)), 'forma_pago', 'tarjeta');
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f2, '11:00'));
  v_r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v1'), 'Se cobró mal la venta de ayer', pg_temp.a(f2, '12:00'));
  perform pg_temp.comprobar('Anular una venta de otro día: hay que pedirlo', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO'
    and pg_temp.mensaje(v_r) = 'Esta venta es de otro día: pide la anulación a Administración.', v_r::text);
  v_r := pg_temp.vende('v7', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'efectivo', pg_temp.a(f2, '12:00'));
  v_r := motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('v7'), 'Se cobró mal la venta de hoy', null, pg_temp.a(f2, '12:05'));
  perform pg_temp.comprobar('Pedir la anulación de una venta de hoy: no (se anula desde Mis ventas)',
    pg_temp.mensaje(v_r) = 'Esta venta es de hoy: anúlala desde «Mis ventas».', v_r::text);
  v_r := motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('v1'), 'mal', null, pg_temp.a(f2, '12:05'));
  perform pg_temp.comprobar('Pedir sin un porqué de 10 letras: MOTIVO_OBLIGATORIO', pg_temp.codigo(v_r) = 'MOTIVO_OBLIGATORIO', v_r::text);
  v_r := motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('v1'), 'Eran dos cajas y con tarjeta',
           jsonb_build_object('lineas', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g', 0)), 'forma_pago', 'tarjeta'),
           pg_temp.a(f2, '12:05'));
  perform pg_temp.comprobar('Pedir con una venta correcta mal hecha: el error del cálculo, marcado',
    pg_temp.codigo(v_r) = 'CANTIDAD_FUERA_DE_RANGO' and v_r #>> '{error,en}' = 'venta_correcta', v_r::text);
  v_r := motor.pedir_anulacion_de(pg_temp.bil(), gen_random_uuid(), pg_temp.v('v1'), 'Eran dos cajas y con tarjeta', null, pg_temp.a(f2, '12:05'));
  perform pg_temp.comprobar('Otra tienda no ve ni pide sobre ventas ajenas',
    pg_temp.codigo(v_r) = 'NO_ENCONTRADO'
    and jsonb_array_length(motor.mis_ventas_de(pg_temp.bil(), f, pg_temp.a(f2, '12:05')) -> 'ventas') = 0
    and pg_temp.codigo(motor.anular_venta_de(pg_temp.bil(), pg_temp.v('v7'), 'Se cobró mal la venta de hoy', pg_temp.a(f2, '12:05'))) = 'NO_ENCONTRADO',
    v_r::text);
  v_mov := (select count(*) from public.movimientos_stock_tienda);
  v_r := motor.pedir_anulacion_de(pg_temp.bas(), v_s1, pg_temp.v('v1'), 'Eran dos cajas y con tarjeta', v_correcta, pg_temp.a(f2, '12:10'));
  perform pg_temp.comprobar('Pedir la anulación con la venta correcta: queda pedida (Mis ventas de ese día)',
    v_r ->> 'fecha' = f::text and pg_temp.venta(v_r, pg_temp.v('v1')) ->> 'estado' = 'anulacion_pedida'
    and (select estado = 'pendiente' and (venta_correcta ->> 'total')::numeric = 26 and nombre = 'Ane Prueba'
           from public.solicitudes_anulacion_venta where id_cliente = v_s1), v_r::text);
  v_r := motor.pedir_anulacion_de(pg_temp.bas(), v_s1, pg_temp.v('v1'), 'Eran dos cajas y con tarjeta', v_correcta, pg_temp.a(f2, '12:11'));
  perform pg_temp.comprobar('Pedir otra vez con el mismo id_cliente: no se repite',
    not v_r ? 'error' and (select count(*) from public.solicitudes_anulacion_venta where venta_id = pg_temp.v('v1')) = 1, v_r::text);
  v_r := motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('v1'), 'Eran dos cajas y con tarjeta', null, pg_temp.a(f2, '12:12'));
  perform pg_temp.comprobar('Una sola petición pendiente por venta', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO'
    and pg_temp.mensaje(v_r) = 'Ya se ha pedido anular esta venta: la decide Administración.', v_r::text);
  v_r := motor.pedir_anulacion_de(pg_temp.bas(), v_s2, pg_temp.v('v3'), 'Pedido de Glovo cancelado', null, pg_temp.a(f2, '12:15'));

  v_r := motor.solicitudes_ventas_pendientes_de();
  perform pg_temp.comprobar('Administración ve las peticiones con la venta y la venta correcta',
    (select jsonb_agg(jsonb_build_array(x ->> 'tienda', x ->> 'pedida_por', x ->> 'motivo', x #>> '{venta,total_texto}',
                                        x #> '{venta_correcta,total}', x #> '{venta_correcta,lineas,0,texto}'))
       from jsonb_array_elements(v_r -> 'solicitudes') x where (x #>> '{venta,id}')::uuid in (pg_temp.v('v1'), pg_temp.v('v3')))
    = jsonb_build_array(
        jsonb_build_array((select nombre from public.centros_trabajo where codigo = 'BASAURI'), 'Ane Prueba', 'Eran dos cajas y con tarjeta',
                          '36,00 €', 26, '2 × Prueba Amnesia (CBDX 2g) — 26,00 €'),
        jsonb_build_array((select nombre from public.centros_trabajo where codigo = 'BASAURI'), 'Ane Prueba', 'Pedido de Glovo cancelado',
                          '30,00 €', null, null)), v_r::text);
  v_r := motor.decidir_anulacion_de(pg_temp.adm(), (select id from public.solicitudes_anulacion_venta where id_cliente = v_s1), true, null,
                                    pg_temp.a(f2, '16:00'));
  perform pg_temp.comprobar('Aprobar: la venta queda anulada y la correcta se guarda con la fecha, hora y persona de la original',
    (select estado = 'anulada' from public.ventas where id = pg_temp.v('v1'))
    and (select fecha = f and vendida_en = pg_temp.a(f, '12:00') and nombre = 'Ane Prueba' and forma_pago = 'tarjeta' and total = 26
                and estado = 'valida' and id_cliente is null
           from public.ventas where corrige_a = pg_temp.v('v1'))
    and (select estado = 'aprobada' and decidida_por = pg_temp.adm() and venta_nueva_id is not null
           from public.solicitudes_anulacion_venta where id_cliente = v_s1)
    and not exists (select 1 from jsonb_array_elements(v_r -> 'solicitudes') x where (x #>> '{venta,id}')::uuid = pg_temp.v('v1')),
    v_r::text);
  perform pg_temp.comprobar('Aprobar en días pasados no toca el stock', (select count(*) from public.movimientos_stock_tienda) = v_mov);
  v_r := motor.decidir_anulacion_de(pg_temp.adm(), (select id from public.solicitudes_anulacion_venta where id_cliente = v_s1), true, null,
                                    pg_temp.a(f2, '16:01'));
  perform pg_temp.comprobar('Decidir otra vez: error', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO', v_r::text);
  v_r := motor.decidir_anulacion_de(pg_temp.adm(), (select id from public.solicitudes_anulacion_venta where id_cliente = v_s2), null, null,
                                    pg_temp.a(f2, '16:02'));
  perform pg_temp.comprobar('Decidir sin decir sí o no: error', pg_temp.codigo(v_r) = 'DATOS_NO_VALIDOS', v_r::text);
  v_r := motor.decidir_anulacion_de(pg_temp.adm(), gen_random_uuid(), false, null, pg_temp.a(f2, '16:02'));
  perform pg_temp.comprobar('Decidir una petición que no existe: NO_ENCONTRADO', pg_temp.codigo(v_r) = 'NO_ENCONTRADO', v_r::text);
  v_r := motor.decidir_anulacion_de(pg_temp.adm(), (select id from public.solicitudes_anulacion_venta where id_cliente = v_s2), false,
                                    'Glovo lo cobró igual', pg_temp.a(f2, '16:03'));
  v_r := motor.mis_ventas_de(pg_temp.bas(), f, pg_temp.a(f2, '16:05'));
  perform pg_temp.comprobar('Rechazar: la venta sigue válida; los totales de ese día cuentan la correcta',
    pg_temp.venta(v_r, pg_temp.v('v3')) ->> 'estado' = 'valida' and not (v_r ->> 'es_hoy')::boolean
    and (select estado = 'rechazada' and nota = 'Glovo lo cobró igual' from public.solicitudes_anulacion_venta where id_cliente = v_s2)
    and v_r -> 'resumen' = '{"z": 26, "glovo": 30, "ventas": 1, "tarjeta": 26, "efectivo": 0, "solo_regalos": 1, "ventas_glovo": 1}'::jsonb,
    v_r::text);
  perform pg_temp.comprobar('Registro: ventas, anulaciones, entrega y peticiones',
    (select jsonb_object_agg(tipo, n) from (select tipo, count(*) as n from public.registro_eventos
                                             where tipo in ('venta', 'venta_anulada', 'pendiente_entregada', 'anulacion_pedida', 'anulacion_decidida')
                                               and coalesce(persona_id, pg_temp.bas()) in (pg_temp.bas(), pg_temp.adm())
                                               and (datos ->> 'a_las')::timestamptz >= pg_temp.a(f, '00:00')
                                             group by tipo) s)
    = '{"venta": 7, "venta_anulada": 3, "pendiente_entregada": 1, "anulacion_pedida": 2, "anulacion_decidida": 2}'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- Permisos con las funciones públicas
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.comprobar('anon no puede llamar a las funciones nuevas; nadie llama directo al motor',
    not has_function_privilege('anon', 'public.vender(uuid, jsonb, text, numeric, text)', 'execute')
    and not has_function_privilege('anon', 'public.decidir_anulacion(uuid, boolean, text)', 'execute')
    and not has_function_privilege('authenticated', 'motor.vender_de(uuid, uuid, jsonb, text, numeric, text, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.calcular_venta(jsonb, text, numeric, text)', 'execute')
    and has_function_privilege('authenticated', 'public.vender(uuid, jsonb, text, numeric, text)', 'execute'));
end;
$$;

-- El operario.
select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-a000-000000000001', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_r jsonb := jsonb_build_array(public.catalogo_venta(), public.vender(gen_random_uuid(), '[]', 'efectivo'),
                                       public.mis_ventas(), public.solicitudes_ventas_pendientes());
begin
  perform pg_temp.comprobar('El operario: ni vende ni decide (NO_AUTORIZADO)',
    (select bool_and(x #>> '{error,codigo}' = 'NO_AUTORIZADO') from jsonb_array_elements(v_r) x), v_r::text);
end;
$$;
reset role;

-- La tienda.
select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  v_c jsonb := public.catalogo_venta();
  v_p jsonb := public.precio_venta(jsonb_build_array(jsonb_build_object('tipo', 'caja', 'producto_id', (select p -> 'id' from
                 jsonb_array_elements(v_c -> 'categorias') c, jsonb_array_elements(c -> 'productos') p where p ->> 'nombre' = 'Prueba Amnesia'),
                 'formato_id', (select p #> '{formatos,0,formato_id}' from jsonb_array_elements(v_c -> 'categorias') c,
                 jsonb_array_elements(c -> 'productos') p where p ->> 'nombre' = 'Prueba Amnesia'), 'cantidad', 3)), 'efectivo');
  v_d jsonb := jsonb_build_array(public.decidir_anulacion(gen_random_uuid(), true), public.solicitudes_ventas_pendientes());
begin
  perform pg_temp.comprobar('La tienda: catálogo, precio y mis ventas sí',
    v_c ? 'categorias' and (v_p ->> 'total')::numeric = 36 and not public.mis_ventas('2027-02-03') ? 'error', v_p::text);
  perform pg_temp.comprobar('La tienda: decidir y ver las peticiones de Administración, no',
    (select bool_and(x #>> '{error,codigo}' = 'NO_AUTORIZADO') from jsonb_array_elements(v_d) x), v_d::text);
  perform pg_temp.comprobar('La tienda no lee las tablas', not exists (select 1 from public.ventas)
    and not exists (select 1 from public.movimientos_stock_tienda));
end;
$$;
reset role;

-- Administración.
select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-a000-000000000002', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_r jsonb := jsonb_build_array(public.vender(gen_random_uuid(), '[]', 'efectivo'), public.catalogo_venta());
begin
  perform pg_temp.comprobar('Administración: no vende (NO_AUTORIZADO)',
    (select bool_and(x #>> '{error,codigo}' = 'NO_AUTORIZADO') from jsonb_array_elements(v_r) x), v_r::text);
  perform pg_temp.comprobar('Administración: ve las peticiones y lee las tablas',
    public.solicitudes_ventas_pendientes() ? 'solicitudes' and exists (select 1 from public.ventas)
    and exists (select 1 from public.solicitudes_anulacion_venta));
end;
$$;
reset role;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
