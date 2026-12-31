-- Prueba 71 · El pedido de cliente para una tienda entra en su stock, como el reparto (T-0040; decisión del propietario,
-- 30/12/2026). De principio a fin: Basauri lo apunta en la tablet, va en el reparto, sale del almacén, va de camino, entra
-- al apuntar la reposición (junto con lo demás del mismo producto) y el cliente lo recoge (venta). También: falta el pedido
-- entero (Bilbao), el que va en el envío a Gipuzkoa (Donosti), el recuento con un pedido sin recoger y una tienda sin
-- ventas en la tablet. Cuentas, nombres y productos inventados. Transacción deshecha al final.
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
create function pg_temp.adm() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000002'::uuid $$;
create function pg_temp.st(p_centro text, p_prod text) returns integer language sql as $$
  select motor.stock_tienda(pg_temp.d(p_centro), pg_temp.prod(p_prod), f.formato_id)
    from public.catalogo_producto_formatos f join public.catalogo_formatos k on k.id = f.formato_id
   where f.producto_id = pg_temp.prod(p_prod) and k.nombre in ('2g', '4g') $$;
create function pg_temp.camino(p_centro text, p_prod text, p_ahora timestamptz) returns integer language sql as $$
  select coalesce(sum(x.cajas), 0)::int from motor.en_camino_tiendas(p_ahora) x
   where x.centro_id = motor.unidad_stock(pg_temp.d(p_centro)) and x.producto_id = pg_temp.prod(p_prod) $$;
-- Lo que sale del almacén de un producto y lo que ve el servidor (la producción para el stock y el reparto) de camino.
create function pg_temp.sale(p_prod text, p_hasta timestamptz) returns integer language sql as $$
  select coalesce(-sum(m.cantidad), 0)::int from motor.movimientos_stock_almacen('-infinity') m
   where m.tipo = 'cajas' and m.producto_id = pg_temp.prod(p_prod) and m.cantidad < 0 and m.en <= p_hasta $$;
create function pg_temp.servidor(p_prod text, p_ahora timestamptz) returns integer language sql as $$
  select sum((f ->> 'en_camino')::int)::int
    from jsonb_array_elements(motor.datos_hoja_app(p_ahora) -> 'productos') p, jsonb_array_elements(p -> 'formatos') f
   where p ->> 'nombre' = p_prod $$;
-- Un reparto o un envío guardado con 1 Prueba Amnesia para cada tienda y los pedidos que esperan (lo que hace el servidor).
create function pg_temp.guarda(p_tipo text, p_fecha date, p_destinos text[], p_clave text, p_ahora timestamptz) returns void
language plpgsql as $$
declare
  r jsonb;
begin
  r := public.servidor_guardar_reparto(pg_temp.adm(), motor.generar_jornada(pg_temp.op(), p_fecha), p_tipo, 'Prueba71', 'prueba71-' || p_clave,
    p_fecha, case when p_tipo = 'reparto' then 'operario' end, null,
    (select jsonb_agg(jsonb_build_object('num', n, 'texto', '1x Prueba Amnesia 2g', 'clase', 'producto', 'destino_id', pg_temp.d(c),
                                         'cantidad', 1, 'producto', 'Prueba Amnesia', 'formato', '2g')) from unnest(p_destinos) with ordinality u(c, n)),
    jsonb_build_array(jsonb_build_object('producto', 'Prueba Amnesia', 'formato', '2g', 'pedido', cardinality(p_destinos), 'en_almacen', 10,
                                         'faltan', 0, 'aviso', null, 'orden', 1)),
    (select jsonb_agg(jsonb_build_object('destino_id', pg_temp.d(c), 'items', jsonb_build_array(
              jsonb_build_object('producto', 'Prueba Amnesia', 'formato', '2g', 'cantidad', 1, 'orden', 1)))) from unnest(p_destinos) c),
    true, p_ahora);
  insert into _v values (p_clave, (r ->> 'reparto_id')::uuid), (p_clave || '_bolsas', (r -> 'tareas' ->> 'bolsas')::uuid);
  perform public.servidor_asignar_pedidos(pg_temp.adm(), (r ->> 'reparto_id')::uuid,
    (select jsonb_agg(jsonb_build_object('pedido_id', p.id, 'elementos',
                (select jsonb_agg(l || '{"orden": 1}') from jsonb_array_elements(p.lineas) l))) from public.pedidos_cliente p
      where p.tarea_id is null and p.entrega = 'tienda'), p_ahora);
end; $$;
-- El operario mete todo y termina las bolsas (o el envío).
create function pg_temp.sale_ya(p_clave text, p_ahora timestamptz) returns void language plpgsql as $$
begin
  update public.tarea_elementos set estado = 'hecho', cantidad_hecha = cantidad where tarea_id = pg_temp.v(p_clave || '_bolsas');
  update public.tareas set estado = 'hecha', terminada_en = p_ahora where id = pg_temp.v(p_clave || '_bolsas');
end; $$;
-- La tienda apunta la reposición de su bolsa.
create function pg_temp.repone(p_persona uuid, p_clave text, p_centro text, p_faltan jsonb, p_ahora timestamptz) returns jsonb
language plpgsql as $$
declare v_t uuid;
begin
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en)
  values (pg_temp.d(p_centro), motor.fecha_local(p_ahora), pg_temp.v(p_clave), p_ahora - interval '1 hour');
  v_t := motor.crear_reposicion((select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
                                  where j.persona_id = p_persona and j.fecha = motor.fecha_local(p_ahora) limit 1), p_ahora - interval '10 minutes');
  return motor.apuntar_reposicion_de(p_persona, v_t, p_faltan, null, p_ahora);
end; $$;
create function pg_temp.pide(p_persona uuid, p_clave text, p_cliente text, p_lineas jsonb, p_ahora timestamptz) returns jsonb
language plpgsql as $$
declare v_c uuid := gen_random_uuid(); r jsonb := motor.crear_pedido_tienda_de(p_persona, v_c, p_cliente, p_lineas, p_ahora);
begin
  insert into _v select p_clave, id from public.pedidos_cliente where id_cliente = v_c;
  return r;
end; $$;

update public.pedidos_cliente set tarea_id = null, jornada_id = null, reparto_id = null, entrega = 'nacex', destino_id = null, datos_envio = 'x'
 where tarea_id is null and entrega = 'tienda';
insert into public.lecturas_sheets (leido_en, motivo, correcto, datos) values ('2027-02-03 08:00+01', 'stock', true, '{
  "productos": [
    {"nombre": "Prueba Amnesia", "orden": 1, "conTiendas": false, "formatos": [{"formato": "2g", "almacen": "10"}]},
    {"nombre": "Prueba Kush", "orden": 2, "conTiendas": false, "formatos": [{"formato": "4g", "almacen": "10"}]}],
  "categorias": {}, "conteo": [], "variedades": {}}');
update public.configuracion set valor = 'false' where clave = 'ventas_tienda_activa';
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa'
   and centro_id in (pg_temp.d('BASAURI'), pg_temp.d('BILBAO'), pg_temp.d('DONOSTI'), pg_temp.d('RENTERIA'));
select pg_temp.mov('BASAURI', 'Prueba Amnesia', 'CBDX', '2g', 3);

do $$
declare
  a constant date := '2027-02-03';
  f constant date := '2027-02-04';
  m constant date := '2027-02-05';
  v_r jsonb;
  v_t uuid;
begin
  -- 1. La víspera, Basauri y Bilbao apuntan un pedido cada una en la tablet.
  perform motor.generar_jornada(pg_temp.op(), a), motor.generar_jornada(pg_temp.op(), f), motor.generar_jornada(pg_temp.op(), m);
  update public.tareas t set estado = 'hecha', terminada_en = pg_temp.a(a, '10:00')
    from public.jornadas j where j.id = t.jornada_id and j.persona_id = pg_temp.op() and j.fecha = a and t.clave in ('pegar_reparto', 'bolsas');
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(a, '17:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(a, '17:00'));
  v_r := pg_temp.pide(pg_temp.bas(), 'p1', 'Gorka', '[{"producto": "Prueba Kush", "formato": "4g", "cantidad": 2},
                                                      {"producto": "Prueba Amnesia", "formato": "2g", "cantidad": 1}]', pg_temp.a(a, '18:00'));
  perform pg_temp.pide(pg_temp.bil(), 'p2', 'Nerea', '[{"producto": "Prueba Kush", "formato": "4g", "cantidad": 1}]', pg_temp.a(a, '18:00'));
  perform pg_temp.guarda('reparto', f, array['BASAURI', 'BILBAO'], 'rep', pg_temp.a(f, '08:50'));
  perform pg_temp.comprobar('El pedido va en el reparto; antes de salir, ni de camino ni en la tienda',
    motor.pedido_json(pg_temp.v('p1')) ->> 'estado' = 'por_preparar' and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '09:00')) = 0
    and pg_temp.st('BASAURI', 'Prueba Kush') = 0, motor.pedido_json(pg_temp.v('p1'))::text);

  -- 2. Sale del almacén: de camino.
  perform pg_temp.sale_ya('rep', pg_temp.a(f, '10:30'));
  perform pg_temp.comprobar('Salen del almacén las 3 Kush de los dos pedidos y las 3 Amnesia (2 del reparto y 1 del pedido)',
    pg_temp.sale('Prueba Kush', pg_temp.a(f, '10:29')) = 0 and pg_temp.sale('Prueba Kush', pg_temp.a(f, '10:30')) = 3
    and pg_temp.sale('Prueba Amnesia', pg_temp.a(f, '10:30')) = 3,
    pg_temp.sale('Prueba Kush', pg_temp.a(f, '10:30')) || ' / ' || pg_temp.sale('Prueba Amnesia', pg_temp.a(f, '10:30')));
  perform pg_temp.comprobar('De camino a Basauri: 2 Kush y 2 Amnesia (la del reparto y la del pedido); a Bilbao, 1 Kush y 1 Amnesia',
    pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '10:31')) = 2 and pg_temp.camino('BASAURI', 'Prueba Amnesia', pg_temp.a(f, '10:31')) = 2
    and pg_temp.camino('BILBAO', 'Prueba Kush', pg_temp.a(f, '10:31')) = 1 and pg_temp.camino('BILBAO', 'Prueba Amnesia', pg_temp.a(f, '10:31')) = 1);
  perform pg_temp.comprobar('… también para la producción para el stock y el reparto (datos del servidor): 3 Kush de camino',
    pg_temp.servidor('Prueba Kush', pg_temp.a(f, '10:31')) = 3, pg_temp.servidor('Prueba Kush', pg_temp.a(f, '10:31'))::text);

  -- 3. Basauri lo recibe con la reposición.
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));
  v_r := pg_temp.repone(pg_temp.bas(), 'rep', 'BASAURI', null, pg_temp.a(f, '11:45'));
  perform pg_temp.comprobar('Apunta la reposición: entran las 2 Kush (0 → 2) y las 2 Amnesia (3 → 5), con motivo «reparto»',
    not v_r ? 'error' and pg_temp.st('BASAURI', 'Prueba Kush') = 2 and pg_temp.st('BASAURI', 'Prueba Amnesia') = 5
    and (select count(*) = 2 and sum(cantidad) = 4 from public.movimientos_stock_tienda where centro_id = pg_temp.d('BASAURI') and motivo = 'reparto'), v_r::text);
  perform pg_temp.comprobar('Y ya no va de camino (las de Bilbao, sí)',
    pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '11:45')) = 0 and pg_temp.camino('BASAURI', 'Prueba Amnesia', pg_temp.a(f, '11:45')) = 0
    and pg_temp.camino('BILBAO', 'Prueba Kush', pg_temp.a(f, '11:45')) = 1);
  perform motor.recibir_envio_stock((select id from public.bolsas_tienda where reparto_id = pg_temp.v('rep') and centro_id = pg_temp.d('BASAURI')),
                                    pg_temp.a(f, '11:50'), null, null);
  perform pg_temp.comprobar('Otra vez: no suma dos veces', pg_temp.st('BASAURI', 'Prueba Kush') = 2 and pg_temp.st('BASAURI', 'Prueba Amnesia') = 5);

  -- 4. Bilbao dice que falta el pedido: entra lo demás.
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '11:00'));
  v_r := pg_temp.repone(pg_temp.bil(), 'rep', 'BILBAO', jsonb_build_array(jsonb_build_object('clave', 'pedido:' || pg_temp.v('p2'))), pg_temp.a(f, '11:55'));
  perform pg_temp.comprobar('Falta el pedido en Bilbao: no entra (0 Kush), la Amnesia sí, y avisa como siempre',
    not v_r ? 'error' and pg_temp.st('BILBAO', 'Prueba Kush') = 0 and pg_temp.st('BILBAO', 'Prueba Amnesia') = 1
    and exists (select 1 from public.incidencias where opcion = 'falta_reposicion' and descripcion like '%Pedido de Nerea%'), v_r::text);

  -- 5. Sin recoger, se cuenta como las demás; el cliente lo recoge al día siguiente: venta normal.
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '17:00'));
  v_t := pg_temp.tarea(pg_temp.bas(), f, 'recuento_cajas');
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t,
    jsonb_build_array(pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 5), pg_temp.l('Prueba Kush', 'Invernadero', '4g', 2)), pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('Recuento con el pedido sin recoger: sale en la lista y cuadra contándolo', v_r ->> 'estado' = 'contado', v_r::text);
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(m, '11:00'));
  v_r := pg_temp.vende(pg_temp.bas(), 'v1', jsonb_build_array(pg_temp.caja('Prueba Kush', 'Invernadero', '4g') || '{"cantidad": 2}',
                                                              pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'efectivo', pg_temp.a(m, '11:30'));
  perform pg_temp.comprobar('El cliente lo recoge: se vende y resta como cualquier venta (Kush 2 → 0, Amnesia 5 → 4), sin negativos',
    not v_r ? 'error' and pg_temp.st('BASAURI', 'Prueba Kush') = 0 and pg_temp.st('BASAURI', 'Prueba Amnesia') = 4, v_r::text);
end;
$$;

-- 6. Un pedido de Donosti: va en el envío a Gipuzkoa, que confirma Rentería (un solo stock).
do $$
declare
  a constant date := '2027-02-09';
  b constant date := '2027-02-10';
  v_r jsonb;
  v_b uuid;
begin
  perform motor.generar_jornada(pg_temp.op(), a);
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a(a, '11:00'));
  perform pg_temp.pide(pg_temp.don(), 'p3', 'Mikel', '[{"producto": "Prueba Kush", "formato": "4g", "cantidad": 2}]', pg_temp.a(a, '11:10'));
  perform pg_temp.guarda('envio', a, array['GIPUZKOA'], 'env', pg_temp.a(a, '15:40'));
  perform pg_temp.comprobar('Antes de preparar el envío no va de camino', pg_temp.camino('DONOSTI', 'Prueba Kush', pg_temp.a(a, '16:00')) = 0);
  perform pg_temp.sale_ya('env', pg_temp.a(a, '17:30'));
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en)
  values (pg_temp.d('RENTERIA'), a, pg_temp.v('env'), pg_temp.a(a, '17:30')) returning id into v_b;
  perform pg_temp.comprobar('Preparado: de camino a Gipuzkoa las 2 Kush del pedido, hasta que se confirma',
    pg_temp.camino('DONOSTI', 'Prueba Kush', pg_temp.a(a, '17:30')) = 2 and pg_temp.camino('RENTERIA', 'Prueba Kush', pg_temp.a(b, '11:00')) = 2);
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), '00000000-0000-4000-c000-000000000004', pg_temp.a(b, '11:00'));
  v_r := motor.confirmar_envio_de(pg_temp.ren(), v_b, null, null, pg_temp.a(b, '11:20'), null, null);
  perform pg_temp.comprobar('Rentería confirma el envío: entran en el stock de Gipuzkoa (0 → 2) y ya no van de camino',
    not v_r ? 'error' and pg_temp.st('DONOSTI', 'Prueba Kush') = 2 and pg_temp.st('RENTERIA', 'Prueba Kush') = 2
    and pg_temp.camino('DONOSTI', 'Prueba Kush', pg_temp.a(b, '11:20')) = 0, v_r::text);
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a(b, '11:00'));
  v_r := pg_temp.vende(pg_temp.don(), 'v3', jsonb_build_array(pg_temp.caja('Prueba Kush', 'Invernadero', '4g') || '{"cantidad": 2}'), 'tarjeta', pg_temp.a(b, '12:00'));
  perform pg_temp.comprobar('Donosti lo vende cuando lo recoge: 2 → 0', not v_r ? 'error' and pg_temp.st('DONOSTI', 'Prueba Kush') = 0, v_r::text);
end;
$$;

-- 7. Una tienda sin ventas en la tablet: sin stock, sin movimientos.
do $$
declare v_b uuid;
begin
  update public.configuracion set valor = 'false' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('BASAURI');
  delete from public.movimientos_stock_tienda where bolsa_tienda_id is not null and centro_id = pg_temp.d('BASAURI');
  select id into v_b from public.bolsas_tienda where reparto_id = pg_temp.v('rep') and centro_id = pg_temp.d('BASAURI');
  perform motor.recibir_envio_stock(v_b, pg_temp.a('2027-02-04', '11:45'), null, null);
  perform pg_temp.comprobar('Sin ventas en la tablet: ningún movimiento',
    not exists (select 1 from public.movimientos_stock_tienda where bolsa_tienda_id = v_b));
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
