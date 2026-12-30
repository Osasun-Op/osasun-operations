-- Prueba 68 · Una venta no se resta dos veces por el recuento de la tienda (T-0033). Los tres casos del encargo: venta
-- anulada después del recuento y metida otra vez (Bilbao, 28 y 30/12); venta apuntada tarde de algo que faltó (Durango,
-- 30/12); venta después del recuento de algo que cuadraba. Además: cada caja que falta la cubre una sola venta; anular
-- la que cubría; una venta repetida no cubre lo que faltaba por otra; regalos; pendientes, retiradas y reposición, igual;
-- otro día y otra tienda, no; el consumo no cambia; Rentería y Donosti juntas. Cuentas, nombres y productos inventados.
-- Transacción deshecha al final.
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

create function pg_temp.cub(p_clave text) returns integer language sql as $$
  select coalesce(sum(cantidad), 0)::int from public.movimientos_stock_tienda where venta_id = pg_temp.v(p_clave) and motivo = 'cubierta' $$;
create function pg_temp.am(p_centro text default 'BASAURI') returns integer language sql as $$ select pg_temp.stock(p_centro, 'Prueba Amnesia', 'CBDX', '2g') $$;
create function pg_temp.cr() returns integer language sql as $$ select pg_temp.stock('BASAURI', 'Prueba Critical', 'CBDX', '2g') $$;
create function pg_temp.le() returns integer language sql as $$ select pg_temp.stock('BASAURI', 'Prueba Lemon', 'CBDX', '2g') $$;
create function pg_temp.re() returns integer language sql as $$ select pg_temp.stock('BASAURI', 'Prueba Regalito', 'CBDX', '2g') $$;
create function pg_temp.ku() returns integer language sql as $$ select pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') $$;
create function pg_temp.ha() returns integer language sql as $$ select pg_temp.stock('BASAURI', 'Prueba Haze', 'Invernadero', '4g') $$;
create function pg_temp.k() returns jsonb language sql as $$ select pg_temp.caja('Prueba Kush', 'Invernadero', '4g') $$;
create function pg_temp.c2(p text) returns jsonb language sql as $$ select pg_temp.caja(p, 'CBDX', '2g') $$;

select pg_temp.mov('BASAURI', 'Prueba Amnesia', 'CBDX', '2g', 5), pg_temp.mov('BASAURI', 'Prueba Critical', 'CBDX', '2g', 5),
       pg_temp.mov('BASAURI', 'Prueba Lemon', 'CBDX', '2g', 4), pg_temp.mov('BASAURI', 'Prueba Regalito', 'CBDX', '2g', 3),
       pg_temp.mov('BASAURI', 'Prueba Kush', 'Invernadero', '4g', 5), pg_temp.mov('BASAURI', 'Prueba Haze', 'Invernadero', '4g', 4),
       pg_temp.mov('BILBAO', 'Prueba Kush', 'Invernadero', '4g', 5);
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa'
   and centro_id in (pg_temp.d('BASAURI'), pg_temp.d('BILBAO'));

-- Jueves 04/02/2027: a las 19:00, una venta de 2 Amnesia y 1 Critical. 20:02 y 20:05, el recuento: Amnesia y Haze
-- cuadran; faltan 2 Kush, 1 Critical, 2 Lemon y 1 Regalito.
do $$
declare
  f constant date := '2027-02-04';
  v_t uuid;
  v_r jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '11:00'));
  perform pg_temp.vende(pg_temp.bas(), 'a', jsonb_build_array(pg_temp.c2('Prueba Amnesia'), pg_temp.c2('Prueba Amnesia'),
                                                              pg_temp.c2('Prueba Critical')), 'efectivo', pg_temp.a(f, '19:00'));
  v_r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.c2('Prueba Lemon') || '{"pendiente": true}'),
                         'efectivo', null, 'Cliente Prueba', pg_temp.a(f, '19:01'));
  insert into _v values ('pend', (v_r #>> '{venta,id}')::uuid);
  v_t := pg_temp.tarea(pg_temp.bas(), f, 'recuento_cajas');
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, jsonb_build_array(
    pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 3), pg_temp.l('Prueba Critical', 'CBDX', '2g', 3), pg_temp.l('Prueba Lemon', 'CBDX', '2g', 2),
    pg_temp.l('Prueba Regalito', 'CBDX', '2g', 2), pg_temp.l('Prueba Kush', 'Invernadero', '4g', 3),
    pg_temp.l('Prueba Haze', 'Invernadero', '4g', 4)), pg_temp.a(f, '20:02'));
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, jsonb_build_array(
    pg_temp.l('Prueba Critical', 'CBDX', '2g', 3), pg_temp.l('Prueba Lemon', 'CBDX', '2g', 2), pg_temp.l('Prueba Regalito', 'CBDX', '2g', 2),
    pg_temp.l('Prueba Kush', 'Invernadero', '4g', 3)), pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('Recuento: el stock queda en lo contado',
    v_r ->> 'estado' = 'contado' and pg_temp.am() = 3 and pg_temp.cr() = 3 and pg_temp.le() = 2 and pg_temp.re() = 2
    and pg_temp.ku() = 3 and pg_temp.ha() = 4, v_r::text);

  -- Caso 1: anulada después del recuento y metida otra vez.
  v_r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('a'), 'Falta el regalo en la venta', pg_temp.a(f, '20:10'));
  perform pg_temp.comprobar('Caso 1 · Anular después del recuento devuelve las cajas (Amnesia 3 → 5, Critical 3 → 4)',
    not v_r ? 'error' and pg_temp.am() = 5 and pg_temp.cr() = 4, v_r::text);
  perform pg_temp.vende(pg_temp.bas(), 'a2', jsonb_build_array(pg_temp.c2('Prueba Amnesia'), pg_temp.c2('Prueba Amnesia'),
    pg_temp.c2('Prueba Critical'), pg_temp.c2('Prueba Regalito') || '{"tipo": "regalo"}'), 'efectivo', pg_temp.a(f, '20:11'));
  perform pg_temp.comprobar('Caso 1 · Metida otra vez: el stock queda en lo contado (Amnesia 3)', pg_temp.am() = 3, pg_temp.am()::text);
  perform pg_temp.comprobar('La repetida gasta lo que devolvió la anulación, no lo que faltaba (Critical 3, no 4)', pg_temp.cr() = 3, pg_temp.cr()::text);
  perform pg_temp.comprobar('El regalo que faltaba en la venta y en el recuento no resta otra vez (Regalito 2)',
    pg_temp.re() = 2 and pg_temp.cub('a2') = 1, pg_temp.re() || ' ' || pg_temp.cub('a2'));

  -- Caso 2: apuntada tarde, con cajas de menos en el recuento.
  perform pg_temp.vende(pg_temp.bas(), 'k1', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '20:12'));
  perform pg_temp.comprobar('Caso 2 · Venta apuntada tarde de algo que faltó: cubre y no resta (Kush 3)',
    pg_temp.ku() = 3 and pg_temp.cub('k1') = 1, pg_temp.ku()::text);
  perform pg_temp.comprobar('La venta guarda su movimiento entero; lo cubierto, aparte y con su línea del recuento',
    (select count(*) = 2 and sum(cantidad) = 0 and bool_or(motivo = 'venta' and cantidad = -1)
            and bool_or(motivo = 'cubierta' and cantidad = 1 and recuento_linea_id is not null and nombre = 'Ane Prueba')
       from public.movimientos_stock_tienda where venta_id = pg_temp.v('k1')));
  perform pg_temp.vende(pg_temp.bas(), 'k2', jsonb_build_array(pg_temp.k(), pg_temp.k()), 'tarjeta', pg_temp.a(f, '20:13'));
  perform pg_temp.comprobar('Solo resta lo que pasa de la diferencia: faltaban 2, van 3 (Kush 2)', pg_temp.ku() = 2 and pg_temp.cub('k2') = 1,
    pg_temp.ku()::text);
  perform pg_temp.vende(pg_temp.bas(), 'k3', jsonb_build_array(pg_temp.k()), 'tarjeta', pg_temp.a(f, '20:14'));
  perform pg_temp.comprobar('Cada caja que falta la cubre una sola venta: la siguiente resta (Kush 1)', pg_temp.ku() = 1 and pg_temp.cub('k3') = 0,
    pg_temp.ku()::text);
  perform motor.anular_venta_de(pg_temp.bas(), pg_temp.v('k1'), 'Se cobró con tarjeta, no efectivo', pg_temp.a(f, '20:15'));
  perform pg_temp.comprobar('Anular la que cubría devuelve lo que restó: nada (Kush 1)', pg_temp.ku() = 1, pg_temp.ku()::text);
  perform pg_temp.vende(pg_temp.bas(), 'k4', jsonb_build_array(pg_temp.k()), 'tarjeta', pg_temp.a(f, '20:16'));
  perform pg_temp.comprobar('Y metida otra vez, vuelve a cubrir (Kush 1)', pg_temp.ku() = 1 and pg_temp.cub('k4') = 1, pg_temp.ku()::text);
  perform pg_temp.vende(pg_temp.bas(), 'c1', jsonb_build_array(pg_temp.c2('Prueba Critical')), 'tarjeta', pg_temp.a(f, '20:16'));
  perform pg_temp.comprobar('La Critical que faltaba la cubre su venta, apuntada tarde (sigue en 3)', pg_temp.cr() = 3 and pg_temp.cub('c1') = 1,
    pg_temp.cr()::text);

  -- Caso 3: después del recuento, de algo que cuadraba.
  perform pg_temp.vende(pg_temp.bas(), 'h1', jsonb_build_array(pg_temp.caja('Prueba Haze', 'Invernadero', '4g')), 'efectivo', pg_temp.a(f, '20:17'));
  perform pg_temp.comprobar('Caso 3 · Si no faltaba nada, resta normal (Haze 4 → 3)', pg_temp.ha() = 3 and pg_temp.cub('h1') = 0, pg_temp.ha()::text);

  -- Lo que no es una venta no cubre. Faltaban 2 Lemon.
  v_r := motor.entregar_pendiente_de(pg_temp.bas(), (select id from public.venta_lineas where venta_id = pg_temp.v('pend')),
                                     pg_temp.prod('Prueba Lemon'), pg_temp.a(f, '20:18'));
  perform pg_temp.comprobar('Entregar una pendiente resta como siempre (Lemon 2 → 1)', not v_r ? 'error' and pg_temp.le() = 1, v_r::text);
  v_r := motor.retirar_producto_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba Lemon'), pg_temp.fmt('CBDX', '2g'), 1,
                                   'mal_estado', null, pg_temp.a(f, '20:19'));
  perform pg_temp.comprobar('Retirar un producto resta como siempre (Lemon 1 → 0)', not v_r ? 'error' and pg_temp.le() = 0, v_r::text);
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en)
  values (pg_temp.d('BASAURI'), f, pg_temp.prod('Prueba Lemon'), pg_temp.fmt('CBDX', '2g'), 3, 'reparto', pg_temp.a(f, '20:20'));
  perform pg_temp.comprobar('La reposición apuntada después del recuento suma como siempre (Lemon 3)', pg_temp.le() = 3, pg_temp.le()::text);

  -- Otra tienda.
  perform pg_temp.vende(pg_temp.bil(), 'b1', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '20:20'));
  perform pg_temp.comprobar('El recuento de una tienda no cuenta para otra (Bilbao, Kush 5 → 4)',
    pg_temp.stock('BILBAO', 'Prueba Kush', 'Invernadero', '4g') = 4 and pg_temp.cub('b1') = 0);
end;
$$;

-- Viernes 05/02/2027: lo que faltó ayer y no se cubrió (2 Lemon) ya no lo cubre nadie.
do $$
declare f constant date := '2027-02-05';
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));
  perform pg_temp.vende(pg_temp.bas(), 'l1', jsonb_build_array(pg_temp.c2('Prueba Lemon')), 'efectivo', pg_temp.a(f, '11:05'));
  perform pg_temp.comprobar('Al día siguiente, la venta resta normal (Lemon 3 → 2)', pg_temp.le() = 2 and pg_temp.cub('l1') = 0, pg_temp.le()::text);
  perform pg_temp.comprobar('El consumo de la semana cuenta las ventas enteras: 4 Kush de Basauri y 1 de Bilbao',
    (select consumo * 4 from motor.salidas_tiendas_semana(pg_temp.a(f, '12:00')) s
      where s.producto_id = pg_temp.prod('Prueba Kush') and s.formato_id = pg_temp.fmt('Invernadero', '4g')) = 5);
end;
$$;

-- Rentería y Donosti (un solo stock; se fija cuando cuenta la última). Amnesia 6 en la app; en las tiendas, 5: Donosti
-- vendió una y la apunta después de contar.
select pg_temp.mov('RENTERIA', 'Prueba Amnesia', 'CBDX', '2g', 4), pg_temp.mov('DONOSTI', 'Prueba Amnesia', 'CBDX', '2g', 2);
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa'
   and centro_id in (pg_temp.d('RENTERIA'), pg_temp.d('DONOSTI'));
do $$
declare
  f constant date := '2027-02-04';
  v_r jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a(f, '11:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), '00000000-0000-4000-c000-000000000004', pg_temp.a(f, '11:00'));
  v_r := motor.contar_cajas_de(pg_temp.don(), gen_random_uuid(), pg_temp.tarea(pg_temp.don(), f, 'recuento_cajas'),
                               jsonb_build_array(pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 1)), pg_temp.a(f, '20:01'));
  perform pg_temp.vende(pg_temp.don(), 'd1', jsonb_build_array(pg_temp.c2('Prueba Amnesia')), 'efectivo', pg_temp.a(f, '20:02'));
  perform pg_temp.comprobar('Gipuzkoa: antes de que cuente la última no se cubre nada (6 → 5)', pg_temp.am('DONOSTI') = 5 and pg_temp.cub('d1') = 0, v_r::text);
  v_r := motor.contar_cajas_de(pg_temp.ren(), gen_random_uuid(), pg_temp.tarea(pg_temp.ren(), f, 'recuento_cajas'),
                               jsonb_build_array(pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 4)), pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('Gipuzkoa: al fijar la suma, la venta apuntada tarde cubre la que falta (5, no 4)',
    pg_temp.am('RENTERIA') = 5 and pg_temp.cub('d1') = 1, v_r::text || pg_temp.am('RENTERIA'));
  perform pg_temp.vende(pg_temp.ren(), 'r1', jsonb_build_array(pg_temp.c2('Prueba Amnesia')), 'efectivo', pg_temp.a(f, '20:06'));
  perform pg_temp.comprobar('Gipuzkoa: la siguiente, en la otra tienda, resta (4)', pg_temp.am('DONOSTI') = 4 and pg_temp.cub('r1') = 0);
end;
$$;

select pg_temp.comprobar('La ayuda nueva no es para la app',
  not has_function_privilege('authenticated', 'motor.cubrir_recuento(uuid, timestamptz)', 'execute')
  and not has_function_privilege('anon', 'motor.cubrir_recuento(uuid, timestamptz)', 'execute'));

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
