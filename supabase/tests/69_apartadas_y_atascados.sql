-- Prueba 69 · Cajas apartadas y atascados (T-0035 y T-0043; decisión del propietario, 30 y 31/12/2026). Apartar no mueve el
-- stock; el recuento suma solo lo apartado (y lo enseña en su línea); al recoger resta una vez: al almacén, a otra tienda
-- del reparto (de camino hasta «Ha llegado» o el recuento) o a una por envío (de camino desde que sale hasta que lo
-- confirma); una caja que la tienda no tiene en la app: nunca en negativo, corrección y aviso a Administración; recuento
-- conjunto de Rentería y Donosti; permisos. Cuentas, nombres y productos inventados. Transacción deshecha al final.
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

create function pg_temp.op() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000001'::uuid $$;
create function pg_temp.st(p_centro text, p_prod text) returns integer language sql as $$
  select motor.stock_tienda(pg_temp.d(p_centro), p.id, f.formato_id) from public.catalogo_productos p
    join lateral (select formato_id from public.catalogo_producto_formatos x join public.catalogo_formatos k on k.id = x.formato_id
                   where x.producto_id = p.id order by k.orden limit 1) f on true where p.nombre = p_prod $$;
create function pg_temp.camino(p_centro text, p_prod text, p_ahora timestamptz) returns integer language sql as $$
  select coalesce(sum(x.cajas), 0)::int from motor.en_camino_tiendas(p_ahora) x
   where x.centro_id = motor.unidad_stock(pg_temp.d(p_centro)) and x.producto_id = pg_temp.prod(p_prod) $$;
create function pg_temp.almacen(p_clave text) returns text language sql as $$
  select coalesce(string_agg(m.motivo || ' ' || m.cantidad::int, ', ' order by m.en), '')
    from motor.movimientos_stock_almacen('-infinity') m where m.origen_id = pg_temp.v(p_clave) $$;
-- Un atascado que ya va a otra tienda o al almacén: queda apartado (la recogida de Eder y el aviso «Prepara…»).
create function pg_temp.aparta(p_clave text, p_centro text, p_prod text, p_fmt text, p_cant integer, p_para text, p_ahora timestamptz)
returns void language plpgsql as $$
declare v_id uuid;
begin
  insert into public.atascados (centro_id, fecha, producto, formato, cantidad, estado, pedido_por, pedido_en)
  values (pg_temp.d(p_centro), motor.fecha_local(p_ahora), p_prod, p_fmt, p_cant, 'ofrecido', pg_temp.d(p_para), p_ahora)
  returning id into v_id;
  insert into _v values (p_clave, v_id);
  perform motor.mover_atascado(v_id, pg_temp.op(), (select j.id from public.jornadas j where j.persona_id = pg_temp.op()
                                                     and j.fecha = '2027-02-05'), pg_temp.a('2027-02-05', '08:30'), p_ahora);
end; $$;
-- Eder cierra la recogida.
create function pg_temp.recoge(p_clave text, p_ahora timestamptz) returns jsonb language sql as $$
  select motor.cerrar_incidencia_de(pg_temp.op(), (select recogida_id from public.atascados where id = pg_temp.v(p_clave)), null, p_ahora) $$;
create function pg_temp.lin(j jsonb, p_prod text) returns jsonb language sql as $$
  select l from jsonb_array_elements(j -> 'categorias') c, jsonb_array_elements(c -> 'lineas') l where l ->> 'producto' = p_prod $$;
create function pg_temp.at(p_clave text, p_vista text, p_ahora timestamptz) returns jsonb language sql as $$
  select motor.atascado_json(pg_temp.v(p_clave), p_vista, p_ahora) $$;
create function pg_temp.avisos_panel(p_ahora timestamptz) returns text language sql as $$
  select string_agg(i ->> 'texto', ' | ' order by i ->> 'texto') from jsonb_array_elements(motor.incidencias_tiendas_de(p_ahora) -> 'incidencias') i
   where i ->> 'opcion' = 'recogida_sin_stock' $$;

select motor.generar_jornada(pg_temp.op(), '2027-02-04'), motor.generar_jornada(pg_temp.op(), '2027-02-05');
select pg_temp.mov('BASAURI', 'Prueba Amnesia', 'CBDX', '2g', 3), pg_temp.mov('BASAURI', 'Prueba Critical', 'CBDX', '2g', 2),
       pg_temp.mov('BASAURI', 'Prueba Lemon', 'CBDX', '2g', 1), pg_temp.mov('BASAURI', 'Prueba Regalito', 'CBDX', '2g', 2),
       pg_temp.mov('BASAURI', 'Prueba Haze', 'Invernadero', '4g', 2), pg_temp.mov('BILBAO', 'Prueba Kush', 'Invernadero', '4g', 1);
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa'
   and centro_id in (pg_temp.d('BASAURI'), pg_temp.d('BILBAO'), pg_temp.d('DONOSTI'), pg_temp.d('RENTERIA'));

-- ---------------------------------------------------------------------------
-- 1. Apartar (jueves 04/02/2027): no mueve el stock
-- ---------------------------------------------------------------------------
do $$
declare
  t constant timestamptz := pg_temp.a('2027-02-04', '12:00');
  v_movs integer := (select count(*) from public.movimientos_stock_tienda);
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a('2027-02-04', '11:00'));
  perform pg_temp.aparta('amn', 'BASAURI', 'Prueba Amnesia', '2g', 1, 'BILBAO', t);
  perform pg_temp.aparta('cri', 'BASAURI', 'Prueba Critical', '2g', 1, null, t);
  perform pg_temp.aparta('haz', 'BASAURI', 'Prueba Haze', '4g', 1, 'RENTERIA', t);
  perform pg_temp.aparta('reg', 'BASAURI', 'Prueba Regalito', '2g', 1, 'BILBAO', t);
  perform pg_temp.comprobar('Apartar: «Prepara 1 caja de … para recogida» y el stock de la tienda no se mueve',
    (select count(*) = 4 from public.atascados where centro_id = pg_temp.d('BASAURI') and estado = 'por_recoger' and aviso_id is not null)
    and (select count(*) from public.movimientos_stock_tienda) = v_movs
    and pg_temp.st('BASAURI', 'Prueba Amnesia') = 3 and pg_temp.st('BASAURI', 'Prueba Critical') = 2);
  perform pg_temp.comprobar('Apartada: todavía no va de camino ni está en el almacén',
    pg_temp.camino('BILBAO', 'Prueba Amnesia', t) = 0 and pg_temp.almacen('cri') = '');
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. El recuento con apartadas (esa tarde)
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-04';
  v_t uuid;
  v_r jsonb;
  v_linea uuid;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '17:00'));
  v_t := pg_temp.tarea(pg_temp.bas(), f, 'recuento_cajas');
  v_r := motor.recuento_cajas_de(pg_temp.bas(), v_t);
  perform pg_temp.comprobar('La línea lo enseña: «… (+1 apartada para Bilbao)», «para el almacén», y sus campos',
    pg_temp.lin(v_r, 'Prueba Amnesia') @> '{"texto": "Prueba Amnesia 2g (+1 apartada para Bilbao)", "apartadas": 1, "apartadas_texto": "+1 apartada para Bilbao"}'
    and pg_temp.lin(v_r, 'Prueba Critical') ->> 'apartadas_texto' = '+1 apartada para el almacén'
    and pg_temp.lin(v_r, 'Prueba Lemon') @> '{"texto": "Prueba Lemon 2g", "apartadas": 0, "apartadas_texto": null}', v_r::text);
  -- En la estantería: 2 Amnesia, 1 Critical, 1 Regalito (todo bien con la apartada), 0 Lemon (falta 1) y 0 Haze (falta 1).
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, jsonb_build_array(
    pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 2), pg_temp.l('Prueba Critical', 'CBDX', '2g', 1), pg_temp.l('Prueba Lemon', 'CBDX', '2g', 0),
    pg_temp.l('Prueba Regalito', 'CBDX', '2g', 1), pg_temp.l('Prueba Haze', 'Invernadero', '4g', 0)), pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('Se cuenta la estantería: con la apartada cuadran; solo se vuelven a contar Lemon y Haze, que faltan de verdad',
    v_r ->> 'estado' = 'recontar' and pg_temp.textos(v_r) = 'Prueba Lemon 2g, Prueba Haze 4g (+1 apartada para Rentería)', v_r::text);
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, jsonb_build_array(
    pg_temp.l('Prueba Lemon', 'CBDX', '2g', 0), pg_temp.l('Prueba Haze', 'Invernadero', '4g', 0)), pg_temp.a(f, '20:10'));
  perform pg_temp.comprobar('Queda en el stock lo contado más lo apartado: Amnesia 3, Critical 2, Regalito 2, Lemon 0, Haze 1',
    v_r ->> 'estado' = 'contado' and pg_temp.st('BASAURI', 'Prueba Amnesia') = 3 and pg_temp.st('BASAURI', 'Prueba Critical') = 2
    and pg_temp.st('BASAURI', 'Prueba Regalito') = 2 and pg_temp.st('BASAURI', 'Prueba Lemon') = 0 and pg_temp.st('BASAURI', 'Prueba Haze') = 1, v_r::text);
  perform motor.terminar_recuento_de(pg_temp.bas(), v_t, pg_temp.a(f, '20:12'));
  perform pg_temp.comprobar('El correo lo dice: «contadas 0 + 1 apartada, la app decía 2 (faltan 1)»',
    motor.recuento_correo((select jornada_id from public.tareas where id = v_t))
      @> array['  · Prueba Haze 4g: contadas 0 + 1 apartada, la app decía 2 (faltan 1)', '  · Prueba Lemon 2g: contadas 0, la app decía 1 (faltan 1)'],
    array_to_string(motor.recuento_correo((select jornada_id from public.tareas where id = v_t)), ' / '));
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Recoger (viernes 05/02/2027)
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-05';
  v_r jsonb;
  v_n integer;
begin
  -- Antes de recogerla, la tienda que la pidió no la puede dar por llegada.
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '11:00'));
  v_r := motor.recibir_atascado_de(pg_temp.bil(), pg_temp.v('amn'), pg_temp.a(f, '11:05'));
  perform pg_temp.comprobar('Sin recoger todavía: «Ha llegado» da ESTADO_NO_VALIDO', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO', v_r::text);

  perform pg_temp.recoge('cri', pg_temp.a(f, '11:30'));
  perform pg_temp.comprobar('Para el almacén: resta en la tienda una sola vez (2 → 1) y suma en el almacén; sin aviso',
    pg_temp.st('BASAURI', 'Prueba Critical') = 1 and pg_temp.almacen('cri') = 'atascado 1' and pg_temp.avisos_panel(pg_temp.a(f, '11:30')) is null,
    pg_temp.st('BASAURI', 'Prueba Critical') || ' ' || pg_temp.almacen('cri'));

  perform pg_temp.recoge('amn', pg_temp.a(f, '11:35'));
  perform pg_temp.recoge('reg', pg_temp.a(f, '11:35'));
  perform pg_temp.comprobar('Para otra tienda: resta en Basauri (3 → 2), todavía no suma en Bilbao y va de camino',
    pg_temp.st('BASAURI', 'Prueba Amnesia') = 2 and pg_temp.st('BILBAO', 'Prueba Amnesia') = 0
    and pg_temp.camino('BILBAO', 'Prueba Amnesia', pg_temp.a(f, '11:35')) = 1 and pg_temp.almacen('amn') = '');
  perform pg_temp.comprobar('Bilbao lo ve: «De camino…», con de_camino para el botón',
    pg_temp.at('amn', 'pide', pg_temp.a(f, '11:40')) @> '{"de_camino": true, "estado_texto": "De camino: el almacén lo ha recogido en Basauri"}'
    and (pg_temp.at('cri', 'tiene', pg_temp.a(f, '11:40')) ->> 'de_camino')::boolean = false, pg_temp.at('amn', 'pide', pg_temp.a(f, '11:40'))::text);
  perform motor.atascado_stock(pg_temp.v('amn'), pg_temp.a(f, '11:41'));
  perform pg_temp.comprobar('Otra vez: no resta dos veces', pg_temp.st('BASAURI', 'Prueba Amnesia') = 2);

  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));
  v_r := motor.recibir_atascado_de(pg_temp.bas(), pg_temp.v('amn'), pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('«Ha llegado» desde otra tienda: NO_ENCONTRADO', pg_temp.codigo(v_r) = 'NO_ENCONTRADO', v_r::text);
  v_r := motor.recibir_atascado_de(pg_temp.bil(), pg_temp.v('amn'), pg_temp.a(f, '12:00'));
  v_n := pg_temp.st('BILBAO', 'Prueba Amnesia');
  perform motor.recibir_atascado_de(pg_temp.bil(), pg_temp.v('amn'), pg_temp.a(f, '12:01'));
  perform pg_temp.comprobar('Bilbao pulsa «Ha llegado»: suma en su stock (0 → 1), una sola vez, y ya no va de camino',
    not v_r ? 'error' and v_n = 1 and pg_temp.st('BILBAO', 'Prueba Amnesia') = 1
    and pg_temp.camino('BILBAO', 'Prueba Amnesia', pg_temp.a(f, '12:02')) = 0
    and pg_temp.at('amn', 'pide', pg_temp.a(f, '12:02')) @> '{"de_camino": false, "estado_texto": "Entregado el 05/02"}', v_r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Una caja que la tienda no tiene en la app
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-05';
  t constant timestamptz := pg_temp.a('2027-02-05', '12:35');
  v_antes integer := coalesce((motor.marcas_panel_json(pg_temp.op(), t) -> pg_temp.d('BASAURI')::text ->> 'rojo')::int, 0);
begin
  perform pg_temp.aparta('kus', 'BASAURI', 'Prueba Kush', '4g', 1, 'BILBAO', pg_temp.a(f, '12:10'));
  perform pg_temp.aparta('lem', 'BASAURI', 'Prueba Lemon', '2g', 1, null, pg_temp.a(f, '12:10'));
  perform pg_temp.recoge('kus', t);
  perform pg_temp.comprobar('Basauri no tenía Kush: queda en 0 (nunca en negativo), con la corrección de recuento y la salida',
    pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = 0
    and (select string_agg(motivo || ' ' || cantidad || ' ' || coalesce(nombre, ''), ', ' order by cantidad desc)
           from public.movimientos_stock_tienda where centro_id = pg_temp.d('BASAURI') and producto_id = pg_temp.prod('Prueba Kush'))
        = 'recuento 1 La caja que se llevó el almacén no estaba contada, atascado -1 ');
  perform pg_temp.comprobar('Va de camino a Bilbao igual', pg_temp.camino('BILBAO', 'Prueba Kush', t) = 1);
  perform pg_temp.comprobar('Aviso a Administración: «Basauri no tenía Prueba Kush 4g en la app y se ha recogido 1», y en la marca roja',
    pg_temp.avisos_panel(t) = 'Basauri no tenía Prueba Kush 4g en la app y se ha recogido 1'
    and (motor.marcas_panel_json(pg_temp.op(), t) -> pg_temp.d('BASAURI')::text ->> 'rojo')::int = v_antes + 1, pg_temp.avisos_panel(t));
  perform pg_temp.comprobar('La tienda no lo ve en sus incidencias',
    not (motor.tienda_hoy_de(pg_temp.bas(), t) -> 'incidencias')::text like '%no tenía%');
  perform pg_temp.recoge('lem', t);
  perform pg_temp.comprobar('Lo mismo para el almacén: la tienda en 0 y el almacén suma la caja igual',
    pg_temp.st('BASAURI', 'Prueba Lemon') = 0 and pg_temp.almacen('lem') = 'atascado 1');
  -- Tenía 1 de Critical y se recogen 3.
  perform pg_temp.aparta('cr3', 'BASAURI', 'Prueba Critical', '2g', 3, null, t);
  perform pg_temp.recoge('cr3', t);
  perform pg_temp.comprobar('Si tenía menos de las recogidas: queda en 0 y el aviso dice cuántas tenía',
    pg_temp.st('BASAURI', 'Prueba Critical') = 0
    and pg_temp.avisos_panel(t) like '%Basauri solo tenía 1 de Prueba Critical 2g en la app y se han recogido 3%', pg_temp.avisos_panel(t));
  perform pg_temp.comprobar('Las correcciones no cuentan como consumo ni quedan movimientos repetidos',
    (select count(*) = 1 from public.movimientos_stock_tienda where atascado_id = pg_temp.v('kus'))
    and (select count(*) = 1 from public.movimientos_stock_tienda where atascado_id = pg_temp.v('cr3')));
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Bilbao la recibe en su recuento, sin pulsar nada
-- ---------------------------------------------------------------------------
do $$
declare
  f date := '2027-02-05';
  v_t uuid;
  v_r jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '17:00'));
  v_t := pg_temp.tarea(pg_temp.bil(), f, 'recuento_cajas');
  v_r := motor.recuento_cajas_de(pg_temp.bil(), v_t);
  perform pg_temp.comprobar('En su lista sale también la que viene de camino y no tiene en la app (Regalito)',
    pg_temp.textos(v_r) = 'Prueba Amnesia 2g, Prueba Regalito 2g, Prueba Kush 4g', v_r::text);
  -- Regalito ya ha llegado (cuenta 1); Kush, no (cuenta la suya, 1).
  v_r := motor.contar_cajas_de(pg_temp.bil(), gen_random_uuid(), v_t, jsonb_build_array(
    pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 1), pg_temp.l('Prueba Regalito', 'CBDX', '2g', 1),
    pg_temp.l('Prueba Kush', 'Invernadero', '4g', 1)), pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('La que ya está en la estantería queda recibida, sin diferencia ni segunda vuelta',
    v_r ->> 'estado' = 'contado' and pg_temp.st('BILBAO', 'Prueba Regalito') = 1
    and pg_temp.camino('BILBAO', 'Prueba Regalito', pg_temp.a(f, '20:06')) = 0
    and (select string_agg(motivo || ' ' || cantidad, ',') from public.movimientos_stock_tienda
          where centro_id = pg_temp.d('BILBAO') and producto_id = pg_temp.prod('Prueba Regalito')) = 'atascado 1', v_r::text);
  perform pg_temp.comprobar('La que no ha llegado sigue de camino, sin diferencia',
    pg_temp.stock('BILBAO', 'Prueba Kush', 'Invernadero', '4g') = 1 and pg_temp.camino('BILBAO', 'Prueba Kush', pg_temp.a(f, '20:06')) = 1);
  perform motor.terminar_recuento_de(pg_temp.bil(), v_t, pg_temp.a(f, '20:10'));
  -- El lunes ya está.
  f := '2027-02-08';
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '11:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '17:00'));
  v_t := pg_temp.tarea(pg_temp.bil(), f, 'recuento_cajas');
  v_r := motor.contar_cajas_de(pg_temp.bil(), gen_random_uuid(), v_t, jsonb_build_array(
    pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 1), pg_temp.l('Prueba Regalito', 'CBDX', '2g', 1),
    pg_temp.l('Prueba Kush', 'Invernadero', '4g', 2)), pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('El lunes la cuenta (2): recibida, stock 2 y nada de camino',
    v_r ->> 'estado' = 'contado' and pg_temp.stock('BILBAO', 'Prueba Kush', 'Invernadero', '4g') = 2
    and pg_temp.camino('BILBAO', 'Prueba Kush', pg_temp.a(f, '20:06')) = 0, v_r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. A una tienda que recibe por envío
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-05';
  v_t uuid;
  v_env uuid;
  v_bolsa uuid;
  v_r jsonb;
begin
  perform pg_temp.recoge('haz', pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Para Rentería: resta en Basauri (1 → 0) y queda en el almacén hasta que sale el envío',
    pg_temp.st('BASAURI', 'Prueba Haze') = 0 and pg_temp.almacen('haz') = 'atascado 1'
    and pg_temp.camino('RENTERIA', 'Prueba Haze', pg_temp.a(f, '13:00')) = 0);
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, terminada_en, orden)
  select j.id, 'preparar_envio', 'evento', 'Prueba69 envío', false, 'hecha', pg_temp.a(f, '17:00'), pg_temp.a(f, '18:00'), 997
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = f returning id into v_t;
  insert into public.repartos (jornada_id, tipo, texto_original, huella, estado, resultado)
  select j.id, 'envio', 'Prueba69', 'prueba69-envio', 'aceptado', jsonb_build_object('tareas', jsonb_build_object('bolsas', v_t))
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = f returning id into v_env;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, destino_id, cantidad, cantidad_hecha, estado)
  select v_t, 'peticion', 'envio', p.texto, '', pg_temp.d('GIPUZKOA'), 1, 1, 'hecho'
    from public.peticiones_tienda p join public.atascados a on a.peticion_id = p.id where a.id = pg_temp.v('haz');
  update public.peticiones_tienda set estado = 'atendida', reparto_id = v_env, atendida_en = pg_temp.a(f, '17:00')
   where id = (select peticion_id from public.atascados where id = pg_temp.v('haz'));
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en) values (pg_temp.d('RENTERIA'), f, v_env, pg_temp.a(f, '18:00'))
  returning id into v_bolsa;
  perform pg_temp.comprobar('Sale el envío: ya no está en el almacén y va de camino',
    pg_temp.almacen('haz') = 'atascado 1, salida -1' and pg_temp.camino('RENTERIA', 'Prueba Haze', pg_temp.a(f, '18:30')) = 1);
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), '00000000-0000-4000-c000-000000000004', pg_temp.a('2027-02-08', '11:00'));
  v_r := motor.confirmar_envio_de(pg_temp.ren(), v_bolsa, null, null, pg_temp.a('2027-02-08', '11:30'), null, null);
  perform pg_temp.comprobar('Rentería lo confirma: entra en su stock (el de Rentería y Donosti) y ya no va de camino',
    not v_r ? 'error' and pg_temp.st('DONOSTI', 'Prueba Haze') = 1 and pg_temp.camino('RENTERIA', 'Prueba Haze', pg_temp.a('2027-02-08', '11:30')) = 0
    and (select recibido_en is not null from public.atascados where id = pg_temp.v('haz')), v_r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. El recuento conjunto de Rentería y Donosti, con una apartada en Rentería
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-08';
  v_r jsonb;
begin
  perform pg_temp.mov('DONOSTI', 'Prueba Amnesia', 'CBDX', '2g', 3);
  perform pg_temp.aparta('ren', 'RENTERIA', 'Prueba Amnesia', '2g', 1, null, pg_temp.a(f, '12:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a(f, '11:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a(f, '17:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), '00000000-0000-4000-c000-000000000004', pg_temp.a(f, '17:00'));
  perform motor.contar_cajas_de(pg_temp.don(), gen_random_uuid(), pg_temp.tarea(pg_temp.don(), f, 'recuento_cajas'), jsonb_build_array(
    pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 2), pg_temp.l('Prueba Haze', 'Invernadero', '4g', 0)), pg_temp.a(f, '20:05'));
  v_r := motor.contar_cajas_de(pg_temp.ren(), gen_random_uuid(), pg_temp.tarea(pg_temp.ren(), f, 'recuento_cajas'), jsonb_build_array(
    pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 0), pg_temp.l('Prueba Haze', 'Invernadero', '4g', 1)), pg_temp.a(f, '20:07'));
  perform pg_temp.comprobar('Donosti cuenta 2, Rentería 0 y tiene 1 apartada: son 3, sin diferencia',
    not v_r ? 'error' and pg_temp.st('DONOSTI', 'Prueba Amnesia') = 3 and pg_temp.st('DONOSTI', 'Prueba Haze') = 1
    and exists (select 1 from public.recuentos_tienda where centro_id = pg_temp.d('RENTERIA') and fecha = f and grupo_fijado_en is not null), v_r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Permisos
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.comprobar('«Ha llegado» es para la tablet (con sesión); las ayudas nuevas, no',
    has_function_privilege('authenticated', 'public.recibir_atascado(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.recibir_atascado(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'motor.recibir_atascado_de(uuid, uuid, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.atascado_recibido(uuid, uuid, text, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.recibir_atascados_contados(uuid, jsonb, uuid, text, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.apartadas_tienda(uuid)', 'execute'));
end;
$$;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-b000-000000000001", "role": "authenticated"}', true);
do $$
declare v_r jsonb := public.recibir_atascado(gen_random_uuid());
begin
  perform pg_temp.comprobar('Desde la tablet: llega a la función (no existe, o nadie en el turno hoy)',
    pg_temp.codigo(v_r) in ('NO_ENCONTRADO', 'SIN_PERSONA', 'SIN_JORNADA'), v_r::text);
end;
$$;
reset role;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
