-- Prueba 70 · Un regalo también se puede marcar «Se lo lleva otro día» (T-0045; decisión del propietario, 31/12/2026).
-- Regalo pendiente (con cliente, a 0 €, sin restar), su entrega, una caja y un regalo pendientes en la misma venta, otra
-- variedad al entregar, anulación, regalo de siempre sin cambios, consumo y recuento. Cuentas, nombres y productos
-- inventados. Transacción deshecha al final.
begin;

-- Aísla la prueba de las cuentas y nombres reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.bilbao@osasun.invalid", "nombre": "Bilbao", "rol": "tienda", "centro": "BILBAO"},
  {"correo": "tienda.donosti@osasun.invalid", "nombre": "Donosti", "rol": "tienda", "centro": "DONOSTI"},
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000002', 'tienda.bilbao@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000003', 'tienda.donosti@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000004', 'tienda.renteria@osasun.invalid')) x(id, correo);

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
create function pg_temp.don() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000003'::uuid $$;
create function pg_temp.ren() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000004'::uuid $$;
create function pg_temp.ane() returns uuid language sql as $$ select '00000000-0000-4000-c000-000000000001'::uuid $$;
create function pg_temp.leire() returns uuid language sql as $$ select '00000000-0000-4000-c000-000000000002'::uuid $$;
create function pg_temp.miren() returns uuid language sql as $$ select '00000000-0000-4000-c000-000000000003'::uuid $$;
create function pg_temp.cat(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_categorias where nombre = p_nombre $$;
create function pg_temp.fmt(p_categoria text, p_nombre text) returns uuid language sql as $$
  select f.id from public.catalogo_formatos f where f.categoria_id = pg_temp.cat(p_categoria) and f.nombre = p_nombre $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$
  select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.v(p_clave text) returns uuid language sql as $$ select id from _v where clave = p_clave $$;
-- Una línea del conteo y una caja de venta.
create function pg_temp.l(p_prod text, p_cat text, p_fmt text, p_cajas numeric) returns jsonb language sql as $$
  select jsonb_build_object('producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt), 'cajas', p_cajas) $$;
create function pg_temp.caja(p_prod text, p_cat text, p_fmt text) returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'caja', 'producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt),
                            'cantidad', 1, 'pendiente', false) $$;
create function pg_temp.vende(p_persona uuid, p_clave text, p_lineas jsonb, p_forma text, p_ahora timestamptz) returns jsonb
language plpgsql as $$
declare r jsonb;
begin
  r := motor.vender_de(p_persona, gen_random_uuid(), p_lineas, p_forma, null, null, p_ahora);
  if r #>> '{venta,id}' is not null then
    insert into _v values (p_clave, (r #>> '{venta,id}')::uuid);
  end if;
  return r;
end; $$;
create function pg_temp.stock(p_centro text, p_prod text, p_cat text, p_fmt text) returns integer language sql as $$
  select motor.stock_tienda(pg_temp.d(p_centro), pg_temp.prod(p_prod), pg_temp.fmt(p_cat, p_fmt)) $$;
create function pg_temp.mov(p_centro text, p_prod text, p_cat text, p_fmt text, p_cant integer) returns void language sql as $$
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en)
  values (pg_temp.d(p_centro), '2027-02-01', pg_temp.prod(p_prod), pg_temp.fmt(p_cat, p_fmt), p_cant, 'recuento',
          pg_temp.a('2027-02-01', '20:00')) $$;
-- La tarea de una jornada por su clave y el punto del cierre de caja.
create function pg_temp.tarea(p_persona uuid, p_fecha date, p_clave text) returns uuid language sql as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = p_fecha and t.clave = p_clave $$;
create function pg_temp.punto_caja(p_persona uuid, p_fecha date) returns uuid language sql as $$
  select e.id from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = p_fecha and e.tipo = 'punto'
     and motor.punto_especial(e) in ('cierre_caja', 'cierre_caja_corto') $$;
create function pg_temp.punto_json(p_persona uuid, p_fecha date, p_ahora timestamptz) returns jsonb language sql as $$
  select p from public.tareas t, jsonb_array_elements(motor.tarea_tienda_json(t.id, p_ahora) -> 'puntos') p
   where t.id = (select e.tarea_id from public.tarea_elementos e where e.id = pg_temp.punto_caja(p_persona, p_fecha))
     and (p ->> 'id')::uuid = pg_temp.punto_caja(p_persona, p_fecha) $$;
-- Los textos de las líneas de un recuento (categorías en orden).
create function pg_temp.textos(j jsonb) returns text language sql as $$
  select string_agg(l ->> 'texto', ', ' order by g.n, k.m)
    from jsonb_array_elements(j -> 'categorias') with ordinality g(c, n),
         jsonb_array_elements(g.c -> 'lineas') with ordinality k(l, m) $$;

-- Personas de las tiendas, precios y productos inventados.
insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000002', pg_temp.d('BILBAO'), 'Leire Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000003', pg_temp.d('DONOSTI'), 'Miren Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000004', pg_temp.d('RENTERIA'), 'Nora Prueba', 'siempre', null);
update public.catalogo_categorias set activa = true, orden = x.o
  from (values ('CBDX', 1), ('Invernadero', 2)) x(n, o) where nombre = x.n;
update public.catalogo_formatos f set activo = true, precio = x.precio, precio_complemento = x.comp, orden = x.o
  from (values ('Invernadero', '4g', 18, null, 1), ('Invernadero', '10g', 37, null, 2), ('CBDX', '2g', 13, 10, 1)) x(cat, fmt, precio, comp, o)
 where f.id = pg_temp.fmt(x.cat, x.fmt);
insert into public.catalogo_productos (categoria_id, nombre, estado, orden) values
  (pg_temp.cat('CBDX'), 'Prueba Amnesia', 'venta', 1), (pg_temp.cat('CBDX'), 'Prueba Critical', 'venta', 2),
  (pg_temp.cat('CBDX'), 'Prueba Lemon', 'venta', 3), (pg_temp.cat('CBDX'), 'Prueba Regalito', 'regalo', 4),
  (pg_temp.cat('CBDX'), 'Prueba Vieja', 'desactivado', 5), (pg_temp.cat('Invernadero'), 'Prueba Kush', 'venta', 1),
  (pg_temp.cat('Invernadero'), 'Prueba Haze', 'venta', 2);
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo) values
  (pg_temp.prod('Prueba Amnesia'), pg_temp.fmt('CBDX', '2g'), true),
  (pg_temp.prod('Prueba Critical'), pg_temp.fmt('CBDX', '2g'), true),
  (pg_temp.prod('Prueba Lemon'), pg_temp.fmt('CBDX', '2g'), true),
  (pg_temp.prod('Prueba Regalito'), pg_temp.fmt('CBDX', '2g'), true),
  (pg_temp.prod('Prueba Vieja'), pg_temp.fmt('CBDX', '2g'), true),
  (pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '4g'), true),
  (pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '10g'), true),
  (pg_temp.prod('Prueba Haze'), pg_temp.fmt('Invernadero', '4g'), true);

create function pg_temp.ca(p_prod text, p_pend boolean default false) returns jsonb language sql as $$
  select pg_temp.caja(p_prod, 'CBDX', '2g') || jsonb_build_object('pendiente', p_pend) $$;
create function pg_temp.re(p_prod text, p_cant integer, p_pend boolean) returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'regalo', 'producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt('CBDX', '2g'),
                            'cantidad', p_cant, 'pendiente', p_pend) $$;
create function pg_temp.st(p_prod text) returns integer language sql as $$ select pg_temp.stock('BASAURI', p_prod, 'CBDX', '2g') $$;
create function pg_temp.vende2(p_clave text, p_lineas jsonb, p_cliente text, p_ahora timestamptz, p_forma text default 'efectivo', p_glovo numeric default null)
returns jsonb language plpgsql as $$
declare r jsonb := motor.vender_de(pg_temp.bas(), gen_random_uuid(), p_lineas, p_forma, p_glovo, p_cliente, p_ahora);
begin
  if r #>> '{venta,id}' is not null then insert into _v values (p_clave, (r #>> '{venta,id}')::uuid); end if;
  return r;
end; $$;
-- La línea pendiente de una venta con ese texto, tal como la ve la tienda.
create function pg_temp.pen(p_clave text, p_texto text) returns jsonb language sql as $$
  select p from jsonb_array_elements(motor.pendientes_entregar_de(pg_temp.bas()) -> 'pendientes') p
   where (p ->> 'venta_id')::uuid = pg_temp.v(p_clave) and p ->> 'texto' like '%' || p_texto || '%' $$;
create function pg_temp.entrega(p_clave text, p_texto text, p_prod text, p_ahora timestamptz) returns jsonb language sql as $$
  select motor.entregar_pendiente_de(pg_temp.bas(), (pg_temp.pen(p_clave, p_texto) ->> 'pendiente_id')::uuid, pg_temp.prod(p_prod), p_ahora) $$;

select pg_temp.mov('BASAURI', 'Prueba Amnesia', 'CBDX', '2g', 5), pg_temp.mov('BASAURI', 'Prueba Critical', 'CBDX', '2g', 5),
       pg_temp.mov('BASAURI', 'Prueba Regalito', 'CBDX', '2g', 5);
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('BASAURI');

do $$
declare
  f constant date := '2027-02-04';
  m constant date := '2027-02-05';
  v_r jsonb;
  v_t uuid;
  v_id uuid;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));

  -- 1. Regalo pendiente
  v_r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.ca('Prueba Amnesia'), pg_temp.re('Prueba Regalito', 1, true)), 'efectivo', null);
  perform pg_temp.comprobar('precio_venta: acepta el regalo pendiente, a 0 €, y dice que hay pendientes',
    (v_r ->> 'total')::numeric = 13 and (v_r ->> 'hay_pendientes')::boolean and (v_r #>> '{lineas,1,pendiente}')::boolean
    and (v_r #>> '{lineas,1,importe}')::numeric = 0, v_r::text);
  v_r := pg_temp.vende2('x', jsonb_build_array(pg_temp.ca('Prueba Amnesia'), pg_temp.re('Prueba Regalito', 1, true)), null, pg_temp.a(f, '11:30'));
  perform pg_temp.comprobar('Sin el nombre del cliente no se guarda, como en una caja',
    pg_temp.mensaje(v_r) = 'Hay cajas pendientes de entregar: escribe el nombre del cliente para apartarlas.'
    and not exists (select 1 from public.ventas where centro_id = pg_temp.d('BASAURI') and fecha = f), v_r::text);
  v_r := pg_temp.vende2('v1', jsonb_build_array(pg_temp.ca('Prueba Amnesia'), pg_temp.re('Prueba Regalito', 2, true)), 'Gorka', pg_temp.a(f, '11:31'));
  perform pg_temp.comprobar('Regalo pendiente (2): la caja resta (5 → 4) y el regalo no (5); el total, 13 €',
    not v_r ? 'error' and pg_temp.st('Prueba Amnesia') = 4 and pg_temp.st('Prueba Regalito') = 5
    and (v_r #>> '{venta,total}')::numeric = 13, v_r::text);
  perform pg_temp.comprobar('La venta lo dice: «Regalo: 2 × … — pendiente de entregar a Gorka»',
    v_r #>> '{venta,lineas,1,texto}' = 'Regalo: 2 × Prueba Regalito (CBDX 2g) — pendiente de entregar a Gorka', v_r::text);
  perform pg_temp.comprobar('Sale en «Pendientes de entregar» igual que una caja, con su producto el primero',
    pg_temp.pen('v1', 'Regalo') @> jsonb_build_object('cliente', 'Gorka', 'cantidad', 2, 'fija', false, 'producto_id', pg_temp.prod('Prueba Regalito'))
    and (pg_temp.pen('v1', 'Regalo') #>> '{variedades,0,producto_id}')::uuid = pg_temp.prod('Prueba Regalito'), motor.pendientes_entregar_de(pg_temp.bas())::text);

  -- 2. La entrega
  v_id := (pg_temp.pen('v1', 'Regalo') ->> 'pendiente_id')::uuid;
  v_r := pg_temp.entrega('v1', 'Regalo', 'Prueba Regalito', pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('Al entregarlo resta del stock (5 → 3, movimiento «entrega») y sale de pendientes',
    not v_r ? 'error' and pg_temp.st('Prueba Regalito') = 3 and jsonb_array_length(v_r -> 'pendientes') = 0
    and (select string_agg(motivo || ' ' || cantidad, ',') from public.movimientos_stock_tienda where venta_linea_id = v_id) = 'entrega -2', v_r::text);
  v_r := motor.entregar_pendiente_de(pg_temp.bas(), v_id, pg_temp.prod('Prueba Regalito'), pg_temp.a(f, '12:01'));
  perform pg_temp.comprobar('Otra vez: «Esta caja ya está entregada.», sin restar', pg_temp.mensaje(v_r) = 'Esta caja ya está entregada.'
    and pg_temp.st('Prueba Regalito') = 3, v_r::text);

  -- 3. Una caja y un regalo pendientes en la misma venta (la caja y el regalo, del mismo producto)
  v_r := pg_temp.vende2('v2', jsonb_build_array(pg_temp.ca('Prueba Critical', true), pg_temp.re('Prueba Critical', 1, true)), 'Nerea', pg_temp.a(f, '12:10'), 'tarjeta');
  perform pg_temp.comprobar('Caja y regalo pendientes: se cobra la caja (13 €), no resta ninguna y salen las dos',
    not v_r ? 'error' and (v_r #>> '{venta,total}')::numeric = 13 and pg_temp.st('Prueba Critical') = 5
    and jsonb_array_length(motor.pendientes_entregar_de(pg_temp.bas()) -> 'pendientes') = 2, v_r::text);
  v_r := pg_temp.entrega('v2', 'Regalo', 'Prueba Critical', pg_temp.a(f, '12:20'));
  perform pg_temp.comprobar('Se entrega solo el regalo: resta 1 (5 → 4) y la caja sigue pendiente',
    pg_temp.st('Prueba Critical') = 4 and jsonb_array_length(v_r -> 'pendientes') = 1 and v_r #>> '{pendientes,0,texto}' not like 'Regalo%', v_r::text);
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(m, '11:00'));
  v_r := pg_temp.entrega('v2', 'Critical', 'Prueba Critical', pg_temp.a(m, '11:10'));
  perform pg_temp.comprobar('La caja, al día siguiente: resta 1 (4 → 3) y no queda nada pendiente',
    not v_r ? 'error' and pg_temp.st('Prueba Critical') = 3 and jsonb_array_length(v_r -> 'pendientes') = 0, v_r::text);

  -- 4. Lo demás, como en una caja
  perform pg_temp.vende2('v3', jsonb_build_array(pg_temp.re('Prueba Regalito', 1, true)), 'Iker', pg_temp.a(m, '11:20'));
  v_r := pg_temp.entrega('v3', 'Regalo', 'Prueba Amnesia', pg_temp.a(m, '11:25'));
  perform pg_temp.comprobar('Solo un regalo pendiente (0 €) y se da otra variedad a la venta: resta la que se da',
    not v_r ? 'error' and pg_temp.st('Prueba Amnesia') = 3 and pg_temp.st('Prueba Regalito') = 3, v_r::text);
  perform pg_temp.vende2('v4', jsonb_build_array(pg_temp.re('Prueba Regalito', 1, true)), 'Iker', pg_temp.a(m, '11:30'), 'glovo', 20);
  v_id := (pg_temp.pen('v4', 'Regalo') ->> 'pendiente_id')::uuid;
  perform motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v4'), 'Se ha equivocado de cliente', pg_temp.a(m, '11:35'));
  perform pg_temp.comprobar('Anulada la venta (con Glovo): el regalo ya no se entrega y el stock no se mueve',
    pg_temp.st('Prueba Regalito') = 3 and (select entrega = 'anulada' from public.venta_lineas where id = v_id)
    and pg_temp.codigo(motor.entregar_pendiente_de(pg_temp.bas(), v_id, pg_temp.prod('Prueba Regalito'), pg_temp.a(m, '11:36'))) = 'ESTADO_NO_VALIDO');
  v_r := pg_temp.vende2('v5', jsonb_build_array(pg_temp.ca('Prueba Amnesia'), pg_temp.re('Prueba Regalito', 1, false)), null, pg_temp.a(m, '11:40'));
  perform pg_temp.comprobar('El regalo de siempre, sin marcar: resta al momento (3 → 2) y sin nombre de cliente',
    not v_r ? 'error' and pg_temp.st('Prueba Regalito') = 2 and (v_r #>> '{venta,lineas,1,entrega}') is null, v_r::text);
  v_r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.re('Prueba Regalito', 1, true) || '{"pendiente": "si"}'), 'efectivo', null);
  perform pg_temp.comprobar('Pendiente mal escrito: DATOS_NO_VALIDOS con su línea',
    pg_temp.mensaje(v_r) = 'Pendiente va con sí o no.' and (v_r #>> '{error,linea}')::int = 1, v_r::text);
  -- El recuento cuenta lo que hay: el regalo sin entregar sigue en la tienda.
  perform pg_temp.vende2('v6', jsonb_build_array(pg_temp.re('Prueba Regalito', 1, true)), 'Iker', pg_temp.a(m, '11:50'));
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(m, '17:00'));
  v_t := pg_temp.tarea(pg_temp.bas(), m, 'recuento_cajas');
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, jsonb_build_array(pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 2),
    pg_temp.l('Prueba Critical', 'CBDX', '2g', 3), pg_temp.l('Prueba Regalito', 'CBDX', '2g', 2)), pg_temp.a(m, '20:05'));
  perform pg_temp.comprobar('Recuento con un regalo sin entregar: cuadra contándolo', v_r ->> 'estado' = 'contado', v_r::text);
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
