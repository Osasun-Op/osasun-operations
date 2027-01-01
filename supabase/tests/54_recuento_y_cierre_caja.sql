-- Prueba 54 · Recuento de cajas y cierre de caja con los totales de la app (T-0021 · Tarea 50). Con el ajuste apagado,
-- todo igual (sin recuento, cerrar_caja, punto y correo de siempre). Encendido: la tarea en el último turno 30 minutos
-- antes de cerrar; líneas (activos con stock distinto de 0, también en negativo; sin desactivados ni stock 0), a
-- ciegas y por categoría; primera vuelta con todas, segunda solo con las que no coinciden; reintento; stock fijado al
-- contar y ventas de después; «Está todo contado»; anular devuelve siempre (T-0033); cuadrar_caja (espera al recuento, motivo,
-- cierres_caja, efectivo de la bolsa); franquicia; recuento sin hacer (correo, «Explica…», no pasa al día siguiente);
-- recuento sin nada que contar; permisos. Cuentas, nombres y productos inventados (@osasun.invalid, «Prueba …»).
-- Transacción deshecha al final.
begin;

-- Aísla la prueba de las cuentas y nombres reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.bilbao@osasun.invalid", "nombre": "Bilbao", "rol": "tienda", "centro": "BILBAO"},
  {"correo": "tienda.donosti@osasun.invalid", "nombre": "Donosti", "rol": "tienda", "centro": "DONOSTI"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000002', 'tienda.bilbao@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000003', 'tienda.donosti@osasun.invalid')) x(id, correo);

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
  ('00000000-0000-4000-c000-000000000003', pg_temp.d('DONOSTI'), 'Miren Prueba', 'siempre', null);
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
-- Stock de Basauri (como si se hubiera cargado): Critical queda en 0 y Lemon en −1.
select pg_temp.mov('BASAURI', 'Prueba Amnesia', 'CBDX', '2g', 5), pg_temp.mov('BASAURI', 'Prueba Kush', 'Invernadero', '4g', 3),
       pg_temp.mov('BASAURI', 'Prueba Kush', 'Invernadero', '10g', 2), pg_temp.mov('BASAURI', 'Prueba Regalito', 'CBDX', '2g', 1),
       pg_temp.mov('BASAURI', 'Prueba Vieja', 'CBDX', '2g', 4), pg_temp.mov('BASAURI', 'Prueba Critical', 'CBDX', '2g', 2),
       pg_temp.mov('BASAURI', 'Prueba Critical', 'CBDX', '2g', -2), pg_temp.mov('BASAURI', 'Prueba Lemon', 'CBDX', '2g', -1);

-- ---------------------------------------------------------------------------
-- Ajuste apagado (miércoles 03/02/2027): todo como siempre
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-03';
  v_r jsonb;
  v_p jsonb;
  v_t uuid;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '17:00'));
  perform pg_temp.comprobar('Apagado: no sale «Recuento de cajas»',
    not exists (select 1 from public.tareas t join public.jornadas j on j.id = t.jornada_id
                 where j.persona_id = pg_temp.bas() and j.fecha = f and t.contenido = 'recuento_cajas'));
  v_t := pg_temp.tarea(pg_temp.bas(), f, 'cierre_dia');
  v_r := jsonb_build_array(motor.recuento_cajas_de(pg_temp.bas(), v_t),
           motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, '[]', pg_temp.a(f, '20:21')),
           motor.terminar_recuento_de(pg_temp.bas(), v_t, pg_temp.a(f, '20:21')),
           motor.cuadrar_caja_de(pg_temp.bas(), pg_temp.punto_caja(pg_temp.bas(), f), true, null, pg_temp.a(f, '20:21')));
  perform pg_temp.comprobar('Apagado: recuento_cajas, contar_cajas, terminar_recuento y cuadrar_caja dicen que no está activado',
    (select bool_and(pg_temp.codigo(x) = 'NO_AUTORIZADO') from jsonb_array_elements(v_r) x), v_r::text);
  v_p := pg_temp.punto_json(pg_temp.bas(), f, pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Apagado: el punto del cierre de caja es el de siempre (texto, pide, sin totales)',
    v_p ->> 'texto' = 'Cierre de caja en la app: Z, nº de ventas, efectivo y Glovo' and v_p ->> 'pide' = 'cierre_caja'
    and not v_p ? 'caja', v_p::text);
  v_r := motor.marcar_punto_de(pg_temp.bas(), pg_temp.punto_caja(pg_temp.bas(), f), pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Apagado: tocar el punto pide la Z como siempre', v_r #>> '{error,pide}' = 'cierre_caja', v_r::text);
  v_r := motor.cerrar_caja_de(pg_temp.bas(), pg_temp.punto_caja(pg_temp.bas(), f), 100, 7, 60, 5, pg_temp.a(f, '20:22'));
  perform pg_temp.comprobar('Apagado: cerrar_caja guarda la Z a mano (coincide y tarjeta vacíos)',
    not v_r ? 'error' and exists (select 1 from public.cierres_caja where centro_id = pg_temp.d('BASAURI') and fecha = f
                                     and z = 100 and ventas = 7 and efectivo = 60 and glovo = 5 and coincide is null
                                     and tarjeta is null and motivo is null), v_r::text);
  perform pg_temp.comprobar('Apagado: el correo de tiendas no tiene el apartado de ventas en la tablet',
    position('VENTAS EN LA TABLET' in motor.correo_tiendas(f, pg_temp.a(f, '21:45')) ->> 'texto') = 0);
end;
$$;

-- ---------------------------------------------------------------------------
-- Encendido en Basauri (jueves 04/02/2027; cierra a las 20:30)
-- ---------------------------------------------------------------------------
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('BASAURI');

do $$
declare
  f constant date := '2027-02-04';
  v_t uuid;
  v_r jsonb;
  v_j jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));
  v_t := pg_temp.tarea(pg_temp.bas(), f, 'recuento_cajas');
  insert into _v values ('recuento', v_t);
  perform pg_temp.comprobar('Encendido: sale «Recuento de cajas» 30 minutos antes de cerrar (20:00)',
    (select t.titulo = 'Recuento de cajas' and t.disponible_desde = pg_temp.a(f, '20:00') and t.estado = 'pendiente'
       from public.tareas t where t.id = v_t));
  v_j := motor.tarea_tienda_json(v_t, pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('La tarea en tienda_hoy: tipo recuento_cajas, por contar, sin cifras',
    v_j ->> 'tipo' = 'recuento_cajas' and v_j -> 'recuento' = '{"estado": "contar", "a_recontar": 0}'::jsonb
    and not (v_j - 'porque')::text ~* 'esperad|stock', v_j::text);
  v_r := motor.recuento_cajas_de(pg_temp.bas(), v_t);
  perform pg_temp.comprobar('Líneas: activos con stock distinto de 0 (también −1), por categoría y en orden; sin desactivados ni 0',
    v_r ->> 'estado' = 'contar' and (v_r ->> 'vuelta')::int = 1 and (v_r ->> 'lineas')::int = 5
    and pg_temp.textos(v_r) = 'Prueba Amnesia 2g, Prueba Lemon 2g, Prueba Regalito 2g, Prueba Kush 4g, Prueba Kush 10g'
    and (select string_agg(c ->> 'categoria', ',' order by n) from jsonb_array_elements(v_r -> 'categorias') with ordinality x(c, n))
        = 'CBDX,Invernadero', v_r::text);
  perform pg_temp.comprobar('A ciegas: ninguna cifra de la app en lo que ve la tienda',
    not v_r::text ~* 'esperad|stock|cantidad|"cajas"', v_r::text);
  v_r := motor.recuento_cajas_de(pg_temp.bil(), v_t);
  perform pg_temp.comprobar('Otra tienda no ve este recuento (sin activar, NO_AUTORIZADO)', pg_temp.codigo(v_r) = 'NO_AUTORIZADO', v_r::text);
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, '[]', pg_temp.a(f, '19:59'));
  perform pg_temp.comprobar('Antes de las 20:00 no se puede contar (TODAVIA_NO)', pg_temp.codigo(v_r) = 'TODAVIA_NO', v_r::text);
end;
$$;

-- 17:00 empieza la tarde; 19:00 se vende una Amnesia (antes del recuento).
do $$
declare
  f constant date := '2027-02-04';
  v_r jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '17:00'));
  v_r := pg_temp.vende(pg_temp.bas(), 'v1', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'efectivo',
                       pg_temp.a(f, '19:00'));
  perform pg_temp.comprobar('19:00 venta de una Amnesia: stock 4', not v_r ? 'error' and pg_temp.stock('BASAURI', 'Prueba Amnesia', 'CBDX', '2g') = 4,
    v_r::text);
end;
$$;

-- 20:01 – 20:02: primera vuelta.
do $$
declare
  f constant date := '2027-02-04';
  v_t uuid := pg_temp.v('recuento');
  v_r jsonb;
  v_todas jsonb := jsonb_build_array(pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 4), pg_temp.l('Prueba Kush', 'Invernadero', '4g', 2),
                     pg_temp.l('Prueba Kush', 'Invernadero', '10g', 2), pg_temp.l('Prueba Regalito', 'CBDX', '2g', 1),
                     pg_temp.l('Prueba Lemon', 'CBDX', '2g', 0), pg_temp.l('Prueba Haze', 'Invernadero', '4g', 1));
  v_id uuid := gen_random_uuid();
  v_movs integer := (select count(*) from public.movimientos_stock_tienda);
begin
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, v_todas - 0 - 0, pg_temp.a(f, '20:01'));
  perform pg_temp.comprobar('Primera vuelta sin todas las líneas: «Faltan por contar: …» con cuáles',
    pg_temp.codigo(v_r) = 'DATOS_NO_VALIDOS' and pg_temp.mensaje(v_r) = 'Faltan por contar: Prueba Amnesia 2g, Prueba Kush 4g.'
    and v_r #> '{error,faltan}' is not null, v_r::text);
  v_r := jsonb_build_array(
    motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, jsonb_build_array(pg_temp.l('Prueba Amnesia', 'CBDX', '2g', -1)), pg_temp.a(f, '20:01')),
    motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, jsonb_build_array(pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 1.5)), pg_temp.a(f, '20:01')),
    motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, '{"a": 1}', pg_temp.a(f, '20:01')),
    motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, v_todas || pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 4), pg_temp.a(f, '20:01')),
    motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, v_todas || pg_temp.l('Prueba Vieja', 'CBDX', '2g', 4), pg_temp.a(f, '20:01')),
    motor.contar_cajas_de(pg_temp.bas(), null, v_t, v_todas, pg_temp.a(f, '20:01')));
  perform pg_temp.comprobar('Conteos no válidos (negativo, decimal, no lista, repetida, producto desactivado, sin id_cliente)',
    (select bool_and(pg_temp.codigo(x) = 'DATOS_NO_VALIDOS') from jsonb_array_elements(v_r) x)
    and not exists (select 1 from public.recuentos_tienda), v_r::text);
  v_r := motor.contar_cajas_de(pg_temp.bas(), v_id, v_t, v_todas, pg_temp.a(f, '20:02'));
  insert into _v values ('vuelta1', v_id);
  perform pg_temp.comprobar('Primera vuelta: vuelven las que no coinciden (Lemon, Kush 4g y Haze, que no salía), sin cifras',
    v_r ->> 'estado' = 'recontar' and (v_r ->> 'vuelta')::int = 2 and (v_r ->> 'lineas')::int = 3
    and pg_temp.textos(v_r) = 'Prueba Lemon 2g, Prueba Kush 4g, Prueba Haze 4g' and not (v_r ->> 'ya_guardado')::boolean
    and not v_r::text ~* 'esperad|stock|"cajas"', v_r::text);
  perform pg_temp.comprobar('Primera vuelta: las que coinciden quedan fijadas a las 20:02; las otras, pendientes; sin movimientos',
    (select count(*) filter (where fijada_en = pg_temp.a(f, '20:02') and diferencia = 0) = 3
            and count(*) filter (where fijada_en is null) = 3 and count(*) = 6
       from public.recuento_tienda_lineas)
    and (select count(*) from public.movimientos_stock_tienda) = v_movs
    and (select esperadas1 from public.recuento_tienda_lineas where producto_id = pg_temp.prod('Prueba Lemon')) = -1);
  v_r := motor.contar_cajas_de(pg_temp.bas(), v_id, v_t, v_todas, pg_temp.a(f, '20:03'));
  perform pg_temp.comprobar('Reintento con el mismo id_cliente: lo mismo, sin guardar otra vez',
    (v_r ->> 'ya_guardado')::boolean and v_r ->> 'estado' = 'recontar'
    and (select count(*) from public.recuento_tienda_lineas) = 6, v_r::text);
  v_r := motor.terminar_recuento_de(pg_temp.bas(), v_t, pg_temp.a(f, '20:03'));
  perform pg_temp.comprobar('«Está todo contado» con líneas por volver a contar: no',
    pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO' and pg_temp.mensaje(v_r) = 'Vuelve a contar primero las que no coinciden.', v_r::text);
  perform pg_temp.comprobar('La tarea dice cuántas hay que volver a contar',
    motor.tarea_tienda_json(v_t, pg_temp.a(f, '20:03')) -> 'recuento' = '{"estado": "recontar", "a_recontar": 3}'::jsonb);
end;
$$;

-- 20:04: se vende una Kush 4g (aún sin fijar) y una Amnesia (ya fijada). 20:05: segunda vuelta.
do $$
declare
  f constant date := '2027-02-04';
  v_t uuid := pg_temp.v('recuento');
  v_r jsonb;
  v_otra jsonb := jsonb_build_array(pg_temp.l('Prueba Kush', 'Invernadero', '4g', 1), pg_temp.l('Prueba Lemon', 'CBDX', '2g', 0),
                     pg_temp.l('Prueba Haze', 'Invernadero', '4g', 1));
begin
  v_r := pg_temp.vende(pg_temp.bas(), 'v2', jsonb_build_array(pg_temp.caja('Prueba Kush', 'Invernadero', '4g'),
                                                               pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'tarjeta', pg_temp.a(f, '20:04'));
  perform pg_temp.comprobar('20:04 se sigue vendiendo durante el recuento', not v_r ? 'error'
    and pg_temp.stock('BASAURI', 'Prueba Amnesia', 'CBDX', '2g') = 3 and pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = 2, v_r::text);
  v_r := jsonb_build_array(
    motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, v_otra || pg_temp.l('Prueba Amnesia', 'CBDX', '2g', 3), pg_temp.a(f, '20:05')),
    motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, v_otra - 2, pg_temp.a(f, '20:05')),
    motor.contar_cajas_de(pg_temp.bas(), pg_temp.v('vuelta1'), v_t, v_otra, pg_temp.a(f, '20:05')));
  perform pg_temp.comprobar('Segunda vuelta: solo las que no coincidían, y todas ellas (el id de la primera devuelve la primera)',
    pg_temp.codigo(v_r -> 0) = 'DATOS_NO_VALIDOS'
    and pg_temp.mensaje(v_r -> 0) = 'En esta vuelta solo se vuelven a contar las que no coincidían.'
    and pg_temp.mensaje(v_r -> 1) = 'Faltan por volver a contar: Prueba Haze 4g.'
    and (v_r -> 2 ->> 'ya_guardado')::boolean and v_r -> 2 ->> 'estado' = 'recontar', v_r::text);
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, v_otra, pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('Segunda vuelta: contado (falta «Está todo contado»), sin líneas que contar',
    v_r ->> 'estado' = 'contado' and v_r ->> 'vuelta' is null and (v_r ->> 'lineas')::int = 0 and (v_r ->> 'contadas')::int = 6, v_r::text);
  perform pg_temp.comprobar('La diferencia es con la app en el momento de contar (la venta de las 20:04 ya restaba)',
    (select string_agg(p.nombre || ' ' || l.esperadas2 || '→' || l.contadas2 || ' (' || l.diferencia || ')', ', ' order by p.nombre)
       from public.recuento_tienda_lineas l join public.catalogo_productos p on p.id = l.producto_id where l.contadas2 is not null)
    = 'Prueba Haze 0→1 (1), Prueba Kush 2→1 (-1), Prueba Lemon -1→0 (1)');
  perform pg_temp.comprobar('El stock queda en lo contado con un movimiento «recuento» por diferencia',
    pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = 1 and pg_temp.stock('BASAURI', 'Prueba Lemon', 'CBDX', '2g') = 0
    and pg_temp.stock('BASAURI', 'Prueba Haze', 'Invernadero', '4g') = 1 and pg_temp.stock('BASAURI', 'Prueba Amnesia', 'CBDX', '2g') = 3
    and (select count(*) from public.movimientos_stock_tienda where motivo = 'recuento' and recuento_linea_id is not null
            and creado_en = pg_temp.a(f, '20:05') and nombre = 'Ane Prueba') = 3);
  v_r := motor.contar_cajas_de(pg_temp.bas(), gen_random_uuid(), v_t, v_otra, pg_temp.a(f, '20:05'));
  perform pg_temp.comprobar('Contado: no se cuenta otra vez', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO', v_r::text);
end;
$$;

-- El cierre de caja espera al recuento; «Está todo contado»; anular después del recuento.
do $$
declare
  f constant date := '2027-02-04';
  v_t uuid := pg_temp.v('recuento');
  v_e uuid := pg_temp.punto_caja(pg_temp.bas(), f);
  v_r jsonb;
  v_p jsonb;
begin
  v_p := pg_temp.punto_json(pg_temp.bas(), f, pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Encendido: el punto dice «Cierre de caja: ¿coincide con la Z?», pide cuadrar_caja y espera al recuento',
    v_p ->> 'texto' = 'Cierre de caja: ¿coincide con la Z?' and v_p ->> 'pide' = 'cuadrar_caja'
    and (v_p #>> '{caja,espera_recuento}')::boolean and v_p #> '{caja,totales}' = motor.resumen_ventas(pg_temp.d('BASAURI'), f), v_p::text);
  v_r := motor.cuadrar_caja_de(pg_temp.bas(), v_e, true, null, pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Cuadrar antes de cerrar el recuento: «Haz primero el recuento de cajas.» con su tarea',
    pg_temp.codigo(v_r) = 'RECUENTO_PENDIENTE' and pg_temp.mensaje(v_r) = 'Haz primero el recuento de cajas.'
    and (v_r #>> '{error,tarea_id}')::uuid = v_t, v_r::text);
  v_r := motor.cerrar_caja_de(pg_temp.bas(), v_e, 100, 7, 60, 5, pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Encendido: cerrar_caja (a mano) no, pide cuadrar_caja',
    pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO' and v_r #>> '{error,pide}' = 'cuadrar_caja', v_r::text);
  v_r := motor.marcar_punto_de(pg_temp.bas(), v_e, pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Encendido: tocar el punto pide cuadrar_caja',
    pg_temp.codigo(v_r) = 'FALTAN_DATOS' and v_r #>> '{error,pide}' = 'cuadrar_caja', v_r::text);

  v_r := motor.terminar_recuento_de(pg_temp.bas(), v_t, pg_temp.a(f, '20:06'));
  perform pg_temp.comprobar('«Está todo contado»: recuento cerrado y tarea hecha',
    not v_r ? 'error' and (select estado = 'cerrado' and cerrado_nombre = 'Ane Prueba' and cerrado_en = pg_temp.a(f, '20:06')
                              from public.recuentos_tienda where tarea_id = v_t)
    and (select estado = 'hecha' and resultado = 'Recuento: 6 líneas, 3 con diferencias' from public.tareas where id = v_t)
    and motor.tarea_tienda_json(v_t, pg_temp.a(f, '20:06')) -> 'recuento' = '{"estado": "cerrado", "a_recontar": 0}'::jsonb, v_r::text);
  v_r := motor.terminar_recuento_de(pg_temp.bas(), v_t, pg_temp.a(f, '20:07'));
  perform pg_temp.comprobar('Cerrado: no se cierra otra vez', pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO', v_r::text);

  -- 20:07 una Kush 10g (después de contarla); 20:10 se anulan las tres.
  perform pg_temp.vende(pg_temp.bas(), 'v3', jsonb_build_array(pg_temp.caja('Prueba Kush', 'Invernadero', '10g')), 'efectivo',
                        pg_temp.a(f, '20:07'));
  perform motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v1'), 'Prueba: anulada después del recuento', pg_temp.a(f, '20:10'));
  perform motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v2'), 'Prueba: anulada después del recuento', pg_temp.a(f, '20:10'));
  perform motor.anular_venta_de(pg_temp.bas(), pg_temp.v('v3'), 'Prueba: anulada después del recuento', pg_temp.a(f, '20:10'));
  perform pg_temp.comprobar('Anular después del recuento: vuelve todo lo que restó cada venta, también lo de antes de contar (T-0033)',
    pg_temp.stock('BASAURI', 'Prueba Amnesia', 'CBDX', '2g') = 5      -- v1 (19:00, antes de contar) y v2 (20:04) vuelven
    and pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = 2  -- v2 (20:04, contada a las 20:05) vuelve
    and pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '10g') = 2 -- v3 (20:07) vuelve
    and (select count(*) from public.ventas where estado = 'anulada') = 3);
end;
$$;

-- 20:21 se cuadra la caja (con dos ventas que cuentan).
do $$
declare
  f constant date := '2027-02-04';
  v_e uuid := pg_temp.punto_caja(pg_temp.bas(), f);
  v_r jsonb;
  v_res jsonb;
begin
  perform pg_temp.vende(pg_temp.bas(), 'v4', jsonb_build_array(pg_temp.caja('Prueba Amnesia', 'CBDX', '2g')), 'efectivo', pg_temp.a(f, '20:15'));
  perform pg_temp.vende(pg_temp.bas(), 'v5', jsonb_build_array(pg_temp.caja('Prueba Kush', 'Invernadero', '10g')), 'tarjeta', pg_temp.a(f, '20:16'));
  v_res := motor.resumen_ventas(pg_temp.d('BASAURI'), f);
  perform pg_temp.comprobar('El punto ya no espera al recuento',
    not (pg_temp.punto_json(pg_temp.bas(), f, pg_temp.a(f, '20:21')) #>> '{caja,espera_recuento}')::boolean);
  v_r := jsonb_build_array(motor.cuadrar_caja_de(pg_temp.bas(), v_e, null, null, pg_temp.a(f, '20:21')),
                           motor.cuadrar_caja_de(pg_temp.bas(), v_e, false, 'no sé 123', pg_temp.a(f, '20:21')),
                           motor.cuadrar_caja_de(pg_temp.bas(), gen_random_uuid(), true, null, pg_temp.a(f, '20:21')));
  perform pg_temp.comprobar('Cuadrar: sin decir si coincide, motivo corto, punto que no existe',
    pg_temp.codigo(v_r -> 0) = 'DATOS_NO_VALIDOS' and pg_temp.codigo(v_r -> 1) = 'MOTIVO_OBLIGATORIO'
    and pg_temp.codigo(v_r -> 2) = 'NO_ENCONTRADO', v_r::text);
  v_r := motor.cuadrar_caja_de(pg_temp.bas(), v_e, true, 'esto no se guarda', pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Cuadrar «coincide»: cierres_caja con los totales de la app (Z = efectivo + tarjeta) y el punto hecho',
    not v_r ? 'error' and (v_res ->> 'z')::numeric = 50 and (v_res ->> 'ventas')::int = 2
    and exists (select 1 from public.cierres_caja k where k.centro_id = pg_temp.d('BASAURI') and k.fecha = f
                   and k.z = 50 and k.ventas = 2 and k.efectivo = 13 and k.tarjeta = 37 and k.glovo = 0 and k.coincide
                   and k.motivo is null and k.nombre = 'Ane Prueba')
    and (select e.estado = 'hecho' and (e.calculo #>> '{datos,coincide}')::boolean from public.tarea_elementos e where e.id = v_e), v_r::text);
  v_r := motor.cuadrar_caja_de(pg_temp.bas(), v_e, false, 'Faltan cinco euros en el cajón', pg_temp.a(f, '20:25'));
  perform pg_temp.comprobar('Cuadrar otra vez «no coincide» con motivo: se guarda el motivo',
    not v_r ? 'error' and exists (select 1 from public.cierres_caja k where k.centro_id = pg_temp.d('BASAURI') and k.fecha = f
                                     and not k.coincide and k.motivo = 'Faltan cinco euros en el cajón' and k.z = 50), v_r::text);
  -- T-0046: «revisada» se queda si la tienda repite lo mismo y se quita si cambia el motivo o la Z.
  perform motor.marcar_caja_revisada_de('00000000-0000-4000-a000-000000000002', pg_temp.d('BASAURI'), f, pg_temp.a(f, '20:26'));
  perform motor.cuadrar_caja_de(pg_temp.bas(), v_e, false, 'Faltan cinco euros en el cajón', pg_temp.a(f, '20:27'));
  perform pg_temp.comprobar('Revisada: repetir el mismo cierre no la quita',
    (select k.revisada_en = pg_temp.a(f, '20:26') from public.cierres_caja k where k.centro_id = pg_temp.d('BASAURI') and k.fecha = f));
  perform motor.cuadrar_caja_de(pg_temp.bas(), v_e, false, 'Faltan seis euros en el cajón', pg_temp.a(f, '20:28'));
  perform pg_temp.comprobar('Revisada: con otro motivo, hay que revisarla otra vez',
    (select k.revisada_en is null and k.revisada_por is null from public.cierres_caja k where k.centro_id = pg_temp.d('BASAURI') and k.fecha = f));
  perform motor.cuadrar_caja_de(pg_temp.bas(), v_e, false, 'Faltan cinco euros en el cajón', pg_temp.a(f, '20:29'));
  -- Sin depender de las bolsas ya entregadas: el último día pendiente es este, con el efectivo de la app (13), y el total
  -- es la suma de los cierres pendientes.
  perform pg_temp.comprobar('«Recibe la bolsa» del día siguiente espera el efectivo de la app',
    (select p.dias[array_length(p.dias, 1)] = f
            and p.efectivo = (select sum(k.efectivo) from public.cierres_caja k
                               where k.centro_id = pg_temp.d('BASAURI') and k.fecha = any(p.dias))
       from motor.efectivo_pendiente(pg_temp.d('BASAURI'), f + 1) p)
    and (select k.efectivo from public.cierres_caja k where k.centro_id = pg_temp.d('BASAURI') and k.fecha = f) = 13);
end;
$$;

-- ---------------------------------------------------------------------------
-- Franquicia (Donosti, «Cierre de caja» corto) y Bilbao sin hacer el recuento
-- ---------------------------------------------------------------------------
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id in (pg_temp.d('DONOSTI'), pg_temp.d('BILBAO'));

do $$
declare
  f constant date := '2027-02-04';
  v_t uuid;
  v_e uuid;
  v_r jsonb;
  v_p jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a(f, '17:00'));
  v_t := pg_temp.tarea(pg_temp.don(), f, 'recuento_cajas');
  v_e := pg_temp.punto_caja(pg_temp.don(), f);
  v_p := pg_temp.punto_json(pg_temp.don(), f, pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Franquicia: también recuento y el cierre corto se cuadra con la Z',
    v_t is not null and v_p ->> 'texto' = 'Cierre de caja: ¿coincide con la Z?' and v_p ->> 'pide' = 'cuadrar_caja', v_p::text);
  v_r := motor.recuento_cajas_de(pg_temp.don(), v_t);
  perform pg_temp.comprobar('Sin stock no hay líneas', (v_r ->> 'lineas')::int = 0 and v_r -> 'categorias' = '[]'::jsonb, v_r::text);
  v_r := motor.terminar_recuento_de(pg_temp.don(), v_t, pg_temp.a(f, '20:01'));
  perform pg_temp.comprobar('Sin nada que contar, «Está todo contado» directamente',
    not v_r ? 'error' and (select estado = 'hecha' from public.tareas where id = v_t), v_r::text);
  v_r := motor.cuadrar_caja_de(pg_temp.don(), v_e, true, null, pg_temp.a(f, '20:21'));
  perform pg_temp.comprobar('Franquicia: cuadrar guarda los totales de la app (sin ventas, 0) y cierra «Cierre de caja»',
    not v_r ? 'error' and exists (select 1 from public.cierres_caja where centro_id = pg_temp.d('DONOSTI') and fecha = f
                                     and z = 0 and ventas = 0 and efectivo = 0 and tarjeta = 0 and coincide)
    and (select t.estado = 'hecha' from public.tareas t join public.tarea_elementos e on e.tarea_id = t.id where e.id = v_e), v_r::text);

  -- Bilbao (propia): abre la tarde y no hace el recuento.
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '16:30'));
  v_t := pg_temp.tarea(pg_temp.bil(), f, 'recuento_cajas');
  insert into _v values ('recuento_bilbao', v_t);
  v_r := motor.contar_cajas_de(pg_temp.bil(), gen_random_uuid(), v_t, '[]', pg_temp.a(f, '21:31'));
  perform pg_temp.comprobar('Pasado el margen del cierre ya no se cuenta y queda como no hecha',
    pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO' and (motor.tarea_tienda_json(v_t, pg_temp.a(f, '21:31')) ->> 'no_hecha')::boolean, v_r::text);
  perform motor.casos_tienda_de(f, pg_temp.a(f, '21:45'));
  perform pg_temp.comprobar('Tienda propia: el recuento sin hacer cuenta como tarea no hecha (para las «Explica…»)',
    exists (select 1 from public.casos_tienda where centro_id = pg_temp.d('BILBAO') and fecha = f and tipo = 'no_hecha'
               and tarea_id = v_t and tarea_titulo = 'Recuento de cajas' and turno = 'tarde'));
end;
$$;

do $$
declare
  f constant date := '2027-02-04';
  v_c jsonb := motor.correo_tiendas(f, pg_temp.a(f, '21:45'));
  v_txt text := v_c ->> 'texto';
begin
  perform pg_temp.comprobar('Correo: apartado de las tiendas con ventas activas (Basauri, con diferencias y caja que no coincide)',
    position(E'VENTAS EN LA TABLET · recuento de cajas y cierre de caja\nBasauri:\n- Recuento de cajas: 3 con diferencias:\n'
             || E'  · Prueba Lemon 2g: contadas 0, la app decía -1 (sobran 1)\n'
             || E'  · Prueba Kush 4g: contadas 1, la app decía 2 (faltan 1)\n'
             || E'  · Prueba Haze 4g: contadas 1, la app decía 0 (sobran 1)\n'
             || E'- Cierre de caja: NO coincide con la Z (la app: 2 ventas, 50,00 €) · Ane Prueba: «Faltan cinco euros en el cajón»' in v_txt) > 0,
    v_txt);
  perform pg_temp.comprobar('Correo: Bilbao, recuento y caja sin hacer; Donosti (franquicia), sin diferencias y coincide',
    position(E'Bilbao:\n- Recuento de cajas: sin hacer\n- Cierre de caja: sin hacer' in v_txt) > 0
    and position(E'Donosti:\n- Recuento de cajas: sin diferencias (0 líneas)\n- Cierre de caja: coincide con la Z (0 ventas, 0,00 €)' in v_txt) > 0,
    v_txt);
end;
$$;

-- Al día siguiente el recuento no se arrastra: Bilbao tiene el suyo del día y el de ayer sigue como no hecho.
do $$
declare
  f constant date := '2027-02-05';
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '16:30'));
  perform pg_temp.comprobar('El recuento sin hacer no pasa al día siguiente',
    (select count(*) from public.tareas t join public.jornadas j on j.id = t.jornada_id
      where j.persona_id = pg_temp.bil() and j.fecha = f and t.contenido = 'recuento_cajas') = 1
    and (select estado = 'pendiente' from public.tareas where id = pg_temp.v('recuento_bilbao')));
end;
$$;

-- ---------------------------------------------------------------------------
-- Permisos
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  v_r jsonb := public.recuento_cajas((select id from _v where clave = 'recuento'));
  v_c jsonb := public.contar_cajas(gen_random_uuid(), (select id from _v where clave = 'recuento'), '[]');
begin
  perform pg_temp.comprobar('La tienda: recuento_cajas sí; contar_cajas, ya cerrado',
    v_r ->> 'estado' = 'cerrado' and v_c #>> '{error,codigo}' = 'ESTADO_NO_VALIDO', v_r::text || v_c::text);
  perform pg_temp.comprobar('La tienda no lee las tablas del recuento',
    not exists (select 1 from public.recuentos_tienda) and not exists (select 1 from public.recuento_tienda_lineas));
end;
$$;
reset role;

select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-a000-000000000002', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_r jsonb := jsonb_build_array(public.recuento_cajas(gen_random_uuid()), public.contar_cajas(gen_random_uuid(), gen_random_uuid(), '[]'),
                                       public.terminar_recuento(gen_random_uuid()), public.cuadrar_caja(gen_random_uuid(), true));
begin
  perform pg_temp.comprobar('Administración: no cuenta ni cuadra (NO_AUTORIZADO)',
    (select bool_and(x #>> '{error,codigo}' = 'NO_AUTORIZADO') from jsonb_array_elements(v_r) x), v_r::text);
  perform pg_temp.comprobar('Administración: lee las tablas del recuento',
    exists (select 1 from public.recuentos_tienda) and exists (select 1 from public.recuento_tienda_lineas));
end;
$$;
-- Respuesta a la duda 2 del PR #59: cierres_caja() del panel trae tarjeta, coincide y motivo.
do $$
declare
  v_c jsonb := public.cierres_caja('2027-02-03', '2027-02-04', (select id from public.centros_trabajo where codigo = 'BASAURI')) -> 'cierres';
begin
  perform pg_temp.comprobar('Administración: cierres_caja() trae tarjeta, coincide y motivo (cuadrado con la app y a mano)',
    jsonb_array_length(v_c) = 2
    and v_c -> 0 @> '{"fecha": "2027-02-04", "z": 50, "tarjeta": 37, "coincide": false, "motivo": "Faltan cinco euros en el cajón"}'
    and (v_c -> 0 ->> 'efectivo')::numeric = 13
    and v_c -> 1 @> '{"fecha": "2027-02-03", "z": 100, "tarjeta": null, "coincide": null, "motivo": null}', v_c::text);
end;
$$;
reset role;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
