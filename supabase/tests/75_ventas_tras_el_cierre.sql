-- Prueba 75 · Ventas hasta las 21:30, con la Z del día al día (T-0036). Una venta o una anulación después del cierre de caja
-- rehace el cierre (Z, ventas, efectivo, tarjeta, Glovo) y lo deja marcado; el aviso de la bolsa del efectivo; a las 21:30 la
-- caja de hoy se cierra; «Recibe la bolsa» del día siguiente espera el efectivo ya actualizado; «coincide», el porqué y
-- «Marcar revisada»; propias, Durango y franquicia. Cuentas, nombres y productos inventados, marzo de 2027.
-- Transacción deshecha al final.
begin;

update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
update public.tareas set estado = 'hecha'
 where estado in ('pendiente', 'en_curso', 'bloqueada')
   and jornada_id in (select id from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001');
delete from public.bolsas_tienda where centro_id in (select id from public.centros_trabajo where codigo in ('BASAURI', 'PORTU'));
delete from public.cierres_caja;
update public.centros_trabajo set activo = true where codigo = 'DURANGO';
insert into public.configuracion (clave, centro_id, valor) values ('operario_por_defecto', null, '"00000000-0000-4000-a000-000000000001"'),
  ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.durango@osasun.invalid", "nombre": "Durango", "rol": "tienda", "centro": "DURANGO"},
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000002', 'tienda.durango@osasun.invalid'),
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
create function pg_temp.dur() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000002'::uuid $$;
create function pg_temp.ren() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000004'::uuid $$;
create function pg_temp.ane() returns uuid language sql as $$ select '00000000-0000-4000-c000-000000000001'::uuid $$;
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
-- El reparto de ese día a Basauri y Portugalete, como lo guarda guardar_reparto; bolsas hechas y sale a las 10:50.
create function pg_temp.reparto(p_fecha date) returns void language plpgsql as $$
declare
  j uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', p_fecha);
begin
  perform public.servidor_guardar_reparto('00000000-0000-4000-a000-000000000002', j, 'reparto',
    E'REPARTO\nSALE: ALMACÉN\n\nBASAURI\n1x V2 4g\n\nPORTU\n1x V2 4g', 'h75-' || p_fecha, p_fecha, 'operario', null,
    jsonb_build_array(
      jsonb_build_object('num', 1, 'texto', 'REPARTO', 'clase', 'cabecera'),
      jsonb_build_object('num', 2, 'texto', 'SALE: ALMACÉN', 'clase', 'sale', 'sale', 'operario'),
      jsonb_build_object('num', 4, 'texto', 'BASAURI', 'clase', 'tienda', 'destino_id', pg_temp.d('BASAURI')),
      jsonb_build_object('num', 5, 'texto', '1x V2 4g', 'clase', 'producto', 'destino_id', pg_temp.d('BASAURI'),
                         'cantidad', 1, 'producto', 'V2', 'formato', '4g'),
      jsonb_build_object('num', 7, 'texto', 'PORTU', 'clase', 'tienda', 'destino_id', pg_temp.d('PORTU')),
      jsonb_build_object('num', 8, 'texto', '1x V2 4g', 'clase', 'producto', 'destino_id', pg_temp.d('PORTU'),
                         'cantidad', 1, 'producto', 'V2', 'formato', '4g')),
    jsonb_build_array(jsonb_build_object('producto', 'V2', 'formato', '4g', 'pedido', 2, 'en_almacen', 10, 'faltan', 0, 'aviso', null, 'orden', 1)),
    jsonb_build_array(
      jsonb_build_object('destino_id', pg_temp.d('BASAURI'), 'items', jsonb_build_array(
        jsonb_build_object('producto', 'V2', 'formato', '4g', 'cantidad', 1, 'orden', 1))),
      jsonb_build_object('destino_id', pg_temp.d('PORTU'), 'items', jsonb_build_array(
        jsonb_build_object('producto', 'V2', 'formato', '4g', 'cantidad', 1, 'orden', 1)))),
    true, motor.en_local(p_fecha, '08:40'));
  update public.tareas set estado = 'hecha', iniciada_en = motor.en_local(p_fecha, '09:00'), terminada_en = motor.en_local(p_fecha, '10:40')
   where jornada_id = j and clave in ('produccion_reparto', 'bolsas');
  update public.tareas set estado = 'en_curso', iniciada_en = motor.en_local(p_fecha, '10:50')
   where jornada_id = j and clave = 'salida_reparto';
end; $$;

create function pg_temp.k() returns jsonb language sql as $$ select pg_temp.caja('Prueba Kush', 'Invernadero', '4g') $$;
create function pg_temp.am() returns jsonb language sql as $$ select pg_temp.caja('Prueba Amnesia', 'CBDX', '2g') $$;
-- El cierre de caja como lo ve Administración.
create function pg_temp.cierre(p_codigo text, p_fecha date default '2027-03-10') returns jsonb language sql as $$
  select motor.cierres_caja_de(p_fecha, p_fecha, pg_temp.d(p_codigo)) #> '{cierres,0}' $$;
-- «z ventas efectivo tarjeta glovo vendido».
create function pg_temp.cifras(j jsonb) returns text language sql as $$
  select concat_ws(' ', (j ->> 'z')::numeric::int, j ->> 'ventas', (j ->> 'efectivo')::numeric::int, (j ->> 'tarjeta')::numeric::int,
                   (j ->> 'glovo')::numeric::int, (j ->> 'vendido')::numeric::int) $$;
-- Cierra el recuento (aquí no se prueba) y cuadra la caja.
create function pg_temp.cuadra(p_persona uuid, p_coincide boolean, p_motivo text, p_hora text, p_fecha date default '2027-03-10') returns jsonb
language plpgsql as $$
begin
  update public.tareas set estado = 'hecha' where id = pg_temp.tarea(p_persona, p_fecha, 'recuento_cajas');
  return motor.cuadrar_caja_de(p_persona, pg_temp.punto_caja(p_persona, p_fecha), p_coincide, p_motivo, pg_temp.a(p_fecha, p_hora));
end; $$;

insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000002', pg_temp.d('DURANGO'), 'Leire Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000004', pg_temp.d('RENTERIA'), 'Nora Prueba', 'siempre', null);
update public.catalogo_categorias set activa = true where nombre in ('CBDX', 'Invernadero');
update public.catalogo_formatos f set activo = true, precio = x.precio, precio_complemento = x.comp
  from (values ('Invernadero', '4g', 18, null), ('CBDX', '2g', 13, 10)) x(cat, fmt, precio, comp)
 where f.id = pg_temp.fmt(x.cat, x.fmt);
insert into public.catalogo_productos (categoria_id, nombre, estado, orden) values
  (pg_temp.cat('CBDX'), 'Prueba Amnesia', 'venta', 1), (pg_temp.cat('Invernadero'), 'Prueba Kush', 'venta', 1);
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo) values
  (pg_temp.prod('Prueba Amnesia'), pg_temp.fmt('CBDX', '2g'), true), (pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '4g'), true);
insert into public.configuracion (clave, centro_id, valor)
select 'ventas_tienda_activa', pg_temp.d(x), 'true' from unnest(array['BASAURI', 'DURANGO', 'RENTERIA']) x
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en)
values (pg_temp.d('BASAURI'), '2027-03-09', pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '4g'), 9, 'recuento', pg_temp.a('2027-03-09', '20:00'));

select motor.empezar_turno_tienda_de(x.p, x.q, pg_temp.a('2027-03-10', '11:00')) is not null as turno
  from (values (pg_temp.bas(), pg_temp.ane()), (pg_temp.dur(), '00000000-0000-4000-c000-000000000002'::uuid),
               (pg_temp.ren(), '00000000-0000-4000-c000-000000000004')) x(p, q);

-- ---------------------------------------------------------------------------
-- 1. Basauri, miércoles 10/03: cierra a las 20:31 y sigue vendiendo
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-03-10';
  v_id uuid := gen_random_uuid();
  r jsonb;
  c jsonb;
  c2 jsonb;
begin
  r := pg_temp.vende(pg_temp.bas(), 'a', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('Antes del cierre, una venta normal: sin aviso',
    r -> 'aviso_efectivo' = 'null' and r #> '{venta,tras_cierre}' = 'false', r::text);
  perform pg_temp.vende(pg_temp.bas(), 'b', jsonb_build_array(pg_temp.am()), 'tarjeta', pg_temp.a(f, '13:00'));
  r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('b'), 'Se ha cobrado dos veces', pg_temp.a(f, '13:05'));
  perform pg_temp.comprobar('Antes del cierre, una anulación normal: sin aviso',
    r ? 'aviso_efectivo' and r -> 'aviso_efectivo' = 'null' and not (select anulada_tras_cierre from public.ventas where id = pg_temp.v('b')), r::text);
  perform pg_temp.vende(pg_temp.bas(), 'b2', jsonb_build_array(pg_temp.am()), 'tarjeta', pg_temp.a(f, '13:06'));
  r := pg_temp.cuadra(pg_temp.bas(), true, null, '20:31');
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Cierre a las 20:31: 31 €, sin marcar', pg_temp.cifras(c) = '31 2 18 13 0 31' and c -> 'actualizado' = 'null', c::text || r::text);

  r := motor.vender_de(pg_temp.bas(), v_id, jsonb_build_array(pg_temp.k()), 'efectivo', null, null, pg_temp.a(f, '20:40'));
  insert into _v values ('c', (r #>> '{venta,id}')::uuid);
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Venta en efectivo después del cierre: la Z, las ventas y el efectivo suben', pg_temp.cifras(c) = '49 3 36 13 0 49', c::text);
  perform pg_temp.comprobar('Y la tablet dice que la meta en la bolsa',
    r ->> 'aviso_efectivo' = 'Mete también estos 18,00 € en la bolsa del efectivo.'
    and r #> '{venta,aviso_efectivo}' = r -> 'aviso_efectivo' and r #> '{venta,tras_cierre}' = 'true', r::text);
  perform pg_temp.comprobar('El cierre queda «Actualizado después del cierre», con la hora y lo que había',
    c #>> '{actualizado,texto}' = 'Actualizado después del cierre, a las 20:40'
    and (c #>> '{actualizado,en}')::timestamptz = pg_temp.a(f, '20:40')
    and c #> '{actualizado,antes}' = '{"z": 31.00, "ventas": 2, "efectivo": 18.00, "tarjeta": 13.00, "glovo": 0.00}', c ->> 'actualizado');
  perform pg_temp.comprobar('Lo que dijo la tienda al cerrar no cambia',
    c -> 'coincide' = 'true' and c ->> 'por' = 'Ane Prueba' and (c ->> 'guardado_en')::timestamptz = pg_temp.a(f, '20:31'), c::text);
  perform pg_temp.comprobar('El punto del cierre enseña los totales nuevos',
    (select e.calculo #>> '{datos,z}' = '49.00' and e.calculo #>> '{datos,efectivo}' = '36.00' and e.calculo #> '{datos,coincide}' = 'true'
       from public.tarea_elementos e where e.id = pg_temp.punto_caja(pg_temp.bas(), f)));
  perform pg_temp.comprobar('Queda en el registro, con el antes y el ahora',
    (select count(*) = 1 and bool_and(datos #>> '{antes,z}' = '31.00' and datos #>> '{ahora,z}' = '49.00' and datos ->> 'por' = 'venta')
       from public.registro_eventos where tipo = 'cierre_caja_actualizado' and datos ->> 'venta_id' = pg_temp.v('c')::text));
  perform pg_temp.comprobar('El stock resta como siempre', pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = 7);
  r := motor.vender_de(pg_temp.bas(), v_id, jsonb_build_array(pg_temp.k()), 'efectivo', null, null, pg_temp.a(f, '20:41'));
  perform pg_temp.comprobar('Repetir la misma venta: el mismo aviso y el cierre igual',
    (r ->> 'ya_guardada')::boolean and r ->> 'aviso_efectivo' = 'Mete también estos 18,00 € en la bolsa del efectivo.'
    and pg_temp.cierre('BASAURI') = c, r::text);

  r := pg_temp.vende(pg_temp.bas(), 'd', jsonb_build_array(pg_temp.am()), 'tarjeta', pg_temp.a(f, '20:45'));
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Con tarjeta después del cierre: suben la Z y la tarjeta, sin aviso de la bolsa',
    pg_temp.cifras(c) = '62 4 36 26 0 62' and r -> 'aviso_efectivo' = 'null' and r #> '{venta,tras_cierre}' = 'true', c::text || r::text);
  perform pg_temp.comprobar('La hora es la de la última, y «antes» sigue siendo lo del cierre',
    c #>> '{actualizado,texto}' like '% 20:45' and c #>> '{actualizado,antes,z}' = '31.00', c ->> 'actualizado');
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.am()), 'glovo', 20, null, pg_temp.a(f, '20:50'));
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('De Glovo: sube Glovo y lo vendido; la Z, igual', pg_temp.cifras(c) = '62 4 36 26 20 82' and r -> 'aviso_efectivo' = 'null', c::text);

  r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('a'), 'El cliente la ha devuelto', pg_temp.a(f, '20:55'));
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Anular después del cierre una en efectivo: baja el cierre y hay que sacar el dinero',
    pg_temp.cifras(c) = '44 3 18 26 20 64' and r ->> 'aviso_efectivo' = 'Saca estos 18,00 € de la bolsa del efectivo.'
    and (select x ->> 'aviso_efectivo' = r ->> 'aviso_efectivo' from jsonb_array_elements(r -> 'ventas') x where x ->> 'id' = pg_temp.v('a')::text),
    c::text || (r ->> 'aviso_efectivo'));
  perform pg_temp.comprobar('Y las cajas vuelven al stock, como siempre', pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = 8);
  r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('d'), 'Era con otra forma de pago', pg_temp.a(f, '20:56'));
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Anular una con tarjeta: baja el cierre, sin aviso', pg_temp.cifras(c) = '31 2 18 13 20 51' and r -> 'aviso_efectivo' = 'null', c::text);
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.k() || '{"tipo": "regalo"}'), 'efectivo', null, null, pg_temp.a(f, '21:00'));
  c2 := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Solo un regalo: no cambia el cierre ni avisa', not r ? 'error' and c2 = c and r -> 'aviso_efectivo' = 'null', r::text);

  perform pg_temp.comprobar('El correo de las 21:45, con las cifras nuevas y la marca',
    motor.caja_correo(pg_temp.d('BASAURI'), f) = array['- Cierre de caja: coincide con la Z (2 ventas, 31,00 €) · actualizado después del cierre, a las 20:56'],
    motor.caja_correo(pg_temp.d('BASAURI'), f)::text);

  -- A las 21:30
  r := motor.tienda_hoy_de(pg_temp.bas(), pg_temp.a(f, '21:29')) -> 'caja';
  perform pg_temp.comprobar('21:29: la caja, abierta hasta las 21:30', r = '{"hasta": "21:30", "cerrada": false, "texto": null}', r::text);
  r := pg_temp.vende(pg_temp.bas(), 'e', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '21:29'));
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Venta a las 21:29: entra', pg_temp.cifras(c) = '49 3 36 13 20 69', r::text || c::text);
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.k()), 'efectivo', null, null, pg_temp.a(f, '21:30'));
  perform pg_temp.comprobar('A las 21:30 en punto: no', pg_temp.codigo(r) = 'CAJA_CERRADA', r::text);
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.k()), 'tarjeta', null, null, pg_temp.a(f, '21:31'));
  perform pg_temp.comprobar('Venta a las 21:31: la caja de hoy está cerrada, y no se guarda nada',
    pg_temp.codigo(r) = 'CAJA_CERRADA' and pg_temp.mensaje(r) = 'La caja de hoy está cerrada desde las 21:30. Ya no se pueden hacer ventas.'
    and pg_temp.cierre('BASAURI') = c and not exists (select 1 from public.ventas where vendida_en >= pg_temp.a(f, '21:30')), r::text);
  r := motor.vender_de(pg_temp.bas(), v_id, jsonb_build_array(pg_temp.k()), 'efectivo', null, null, pg_temp.a(f, '21:31'));
  perform pg_temp.comprobar('Repetir a las 21:31 una que ya entró: la devuelve', (r ->> 'ya_guardada')::boolean, r::text);
  r := jsonb_build_array(motor.anular_venta_de(pg_temp.bas(), pg_temp.v('e'), 'Se ha cobrado dos veces', pg_temp.a(f, '21:31')),
                         motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('e'), 'Se ha cobrado dos veces', null, pg_temp.a(f, '21:31')));
  perform pg_temp.comprobar('Anular a las 21:31: tampoco; mañana, a Administración',
    (select bool_and(pg_temp.codigo(x) = 'CAJA_CERRADA'
                     and pg_temp.mensaje(x) = 'La caja de hoy está cerrada desde las 21:30. Mañana puedes pedir la anulación a Administración.')
       from jsonb_array_elements(r) x) and pg_temp.cierre('BASAURI') = c, r::text);
  perform pg_temp.comprobar('La tablet sabe que está cerrada: en la pantalla de la tienda y en «Mis ventas»',
    motor.tienda_hoy_de(pg_temp.bas(), pg_temp.a(f, '21:31')) -> 'caja'
      = '{"hasta": "21:30", "cerrada": true, "texto": "La caja de hoy está cerrada desde las 21:30."}'
    and (motor.mis_ventas_de(pg_temp.bas(), null, pg_temp.a(f, '21:31')) #>> '{caja,cerrada}')::boolean
    and motor.mis_ventas_de(pg_temp.bas(), '2027-03-09', pg_temp.a(f, '21:31')) -> 'caja' = 'null');
end; $$;

-- ---------------------------------------------------------------------------
-- 2. La bolsa del día siguiente
-- ---------------------------------------------------------------------------
select motor.generar_jornada(x.p, '2027-03-11') is not null as jornada
  from (values (pg_temp.bas()), ('00000000-0000-4000-a000-000000000001'::uuid)) x(p);
select pg_temp.reparto('2027-03-11');
do $$
declare
  f constant date := '2027-03-11';
  r jsonb;
  p jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '10:54'));
  r := motor.tienda_hoy_de(pg_temp.bas(), pg_temp.a(f, '10:55'));
  select x into p from jsonb_array_elements(motor.tienda_hoy_de(pg_temp.bas(), pg_temp.a(f, '10:56')) -> 'tareas') t,
                       jsonb_array_elements(t -> 'puntos') x
   where t ->> 'clave' = 'recibe_bolsa' and x ->> 'pide' = 'efectivo';
  perform pg_temp.comprobar('«Recibe la bolsa»: espera 36 € (18 € al cerrar y 18 € de después)',
    (p ->> 'efectivo_esperado')::numeric = 36 and p ->> 'texto' = 'Bolsa de ayer entregada con 36,00 € en efectivo', p::text);
  r := motor.entregar_efectivo_de(pg_temp.bas(), (p ->> 'id')::uuid, 36, null, pg_temp.a(f, '11:00'));
  perform pg_temp.comprobar('Entregar los 36 €: sin pedir porqué', not r ? 'error', r::text);
  r := motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('e'), 'Se ha cobrado dos veces', null, pg_temp.a(f, '11:05'));
  perform pg_temp.comprobar('Al día siguiente, la anulación se pide como siempre', not r ? 'error', r::text);
  r := pg_temp.vende(pg_temp.bas(), 'f', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '11:10'));
  perform pg_temp.comprobar('Y se vende otra vez', not r ? 'error' and r -> 'aviso_efectivo' = 'null', r::text);
end; $$;

-- ---------------------------------------------------------------------------
-- 3. Durango: coincide, motivo y «Marcar revisada»
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-03-10';
  d uuid := pg_temp.d('DURANGO');
  r jsonb;
  c jsonb;
begin
  perform pg_temp.vende(pg_temp.dur(), 'g', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '12:00'));
  perform pg_temp.cuadra(pg_temp.dur(), false, 'El TPV da 2 euros más', '20:31');
  perform motor.marcar_caja_revisada_de('00000000-0000-4000-a000-000000000002', d, f, pg_temp.a(f, '20:35'));
  r := motor.vender_de(pg_temp.dur(), gen_random_uuid(), jsonb_build_array(pg_temp.k()), 'glovo', 20, null, pg_temp.a(f, '20:36'));
  c := pg_temp.cierre('DURANGO');
  perform pg_temp.comprobar('Ya revisada y solo cambia Glovo (la Z, igual): sigue revisada',
    pg_temp.cifras(c) = '18 1 18 0 20 38' and c #>> '{revisada,en}' is not null and c #>> '{actualizado,en}' is not null, c::text);
  r := pg_temp.vende(pg_temp.dur(), 'h', jsonb_build_array(pg_temp.am()), 'efectivo', pg_temp.a(f, '20:40'));
  c := pg_temp.cierre('DURANGO');
  perform pg_temp.comprobar('Si cambia la Z: sigue sin coincidir, con su porqué, y hay que revisarla otra vez',
    pg_temp.cifras(c) = '31 2 31 0 20 51' and c -> 'coincide' = 'false' and c ->> 'motivo' = 'El TPV da 2 euros más' and c -> 'revisada' = 'null'
    and (select count(*) = 1 from jsonb_array_elements(motor.cajas_sin_revisar(d)) x where x ->> 'z' = '31.00'), c::text);
  perform pg_temp.comprobar('Durango: el mismo aviso de la bolsa', r ->> 'aviso_efectivo' = 'Mete también estos 13,00 € en la bolsa del efectivo.', r::text);
  perform pg_temp.comprobar('El correo: no coincide, con las cifras nuevas y la marca',
    (motor.caja_correo(d, f))[1] like '%NO coincide con la Z (la app: 2 ventas, 31,00 €)%«El TPV da 2 euros más» · actualizado después del cierre, a las 20:40',
    (motor.caja_correo(d, f))[1]);
  r := motor.cuadrar_caja_de(pg_temp.dur(), pg_temp.punto_caja(pg_temp.dur(), f), true, null, pg_temp.a(f, '20:50'));
  c := pg_temp.cierre('DURANGO');
  perform pg_temp.comprobar('Si la tienda vuelve a cuadrar, es un cierre nuevo: sin la marca',
    not r ? 'error' and c -> 'coincide' = 'true' and c -> 'actualizado' = 'null' and pg_temp.cifras(c) = '31 2 31 0 20 51', c::text);
  perform pg_temp.vende(pg_temp.dur(), 'i', jsonb_build_array(pg_temp.am()), 'tarjeta', pg_temp.a(f, '20:55'));
  c := pg_temp.cierre('DURANGO');
  perform pg_temp.comprobar('Y otra venta después la marca otra vez, desde ese cierre',
    c #>> '{actualizado,antes,z}' = '31.00' and c #>> '{actualizado,texto}' like '% 20:55' and pg_temp.cifras(c) = '44 3 31 13 20 64', c::text);
end; $$;

-- ---------------------------------------------------------------------------
-- 4. Rentería (franquicia), y los totales de la red
-- ---------------------------------------------------------------------------
insert into public.cierres_caja (centro_id, fecha, z, ventas, nombre) values
  (pg_temp.d('RENTERIA'), '2027-03-03', 31, 2, 'Nora Prueba'), (pg_temp.d('RENTERIA'), '2027-02-24', 31, 2, 'Nora Prueba');
do $$
declare
  f constant date := '2027-03-10';
  r jsonb;
  c jsonb;
  t jsonb;
begin
  perform pg_temp.vende(pg_temp.ren(), 'j', jsonb_build_array(pg_temp.k()), 'tarjeta', pg_temp.a(f, '12:00'));
  perform pg_temp.cuadra(pg_temp.ren(), true, null, '20:31');
  r := pg_temp.vende(pg_temp.ren(), 'l', jsonb_build_array(pg_temp.am()), 'efectivo', pg_temp.a(f, '20:40'));
  c := pg_temp.cierre('RENTERIA');
  perform pg_temp.comprobar('Franquicia: el cierre se actualiza igual, pero sin aviso de la bolsa (allí no se controla el efectivo)',
    pg_temp.cifras(c) = '31 2 13 18 0 31' and c -> 'franquicia' = 'true' and c #>> '{actualizado,texto}' like '% 20:40'
    and r ? 'aviso_efectivo' and r -> 'aviso_efectivo' = 'null' and r #> '{venta,aviso_efectivo}' = 'null' and r #> '{venta,tras_cierre}' = 'true',
    c::text || r::text);
  perform pg_temp.vende(pg_temp.ren(), 'l2', jsonb_build_array(pg_temp.am()), 'efectivo', pg_temp.a(f, '20:41'));
  r := motor.anular_venta_de(pg_temp.ren(), pg_temp.v('l2'), 'Se ha cobrado dos veces', pg_temp.a(f, '20:42'));
  perform pg_temp.comprobar('Franquicia: al anular, tampoco hay aviso, y el cierre baja',
    r ? 'aviso_efectivo' and r -> 'aviso_efectivo' = 'null' and pg_temp.cifras(pg_temp.cierre('RENTERIA')) = '31 2 13 18 0 31', r::text);
  perform pg_temp.comprobar('La comparación sale con el cierre actualizado', c #>> '{comparacion,texto}' = 'Igual que un miércoles normal', c ->> 'comparacion');
  t := motor.totales_cierres_de(f, f, null, pg_temp.a('2027-03-11', '09:00')) -> 0;
  perform pg_temp.comprobar('Y los totales: propias 69 + 64, franquicias 31',
    (t #>> '{propias,vendido}')::numeric = 133 and (t #>> '{franquicias,vendido}')::numeric = 31 and (t #>> '{red,vendido}')::numeric = 164, t::text);
  c := pg_temp.cierre('RENTERIA', '2027-03-03');
  perform pg_temp.comprobar('Los cierres de otros días no se tocan', c -> 'actualizado' = 'null' and c ->> 'z' = '31.00', c::text);
end; $$;

-- Un cierre apuntado a mano no se toca; y la hora es un ajuste.
do $$
declare
  f constant date := '2027-03-11';
  r jsonb;
begin
  insert into public.cierres_caja (centro_id, fecha, z, ventas, efectivo, glovo, nombre) values (pg_temp.d('BASAURI'), f, 100, 9, 50, 0, 'Ane Prueba');
  r := pg_temp.vende(pg_temp.bas(), 'm', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '20:40'));
  perform pg_temp.comprobar('Un cierre apuntado a mano no se toca',
    pg_temp.cierre('BASAURI', f) ->> 'z' = '100.00' and pg_temp.cierre('BASAURI', f) -> 'actualizado' = 'null' and r -> 'aviso_efectivo' = 'null', r::text);
  update public.configuracion set valor = '"22:00"' where clave = 'hora_fin_ventas';
  r := pg_temp.vende(pg_temp.bas(), 'n', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '21:31'));
  perform pg_temp.comprobar('La hora se cambia en un solo sitio (hora_fin_ventas)',
    not r ? 'error' and motor.caja_hoy_json(pg_temp.a(f, '22:00')) ->> 'texto' = 'La caja de hoy está cerrada desde las 22:00.', r::text);
end; $$;

select pg_temp.comprobar('Las ayudas nuevas no son para la app',
  not exists (select 1 from unnest(array['motor.caja_hoy_json(timestamptz)', 'motor.aviso_efectivo(public.ventas)',
                                         'motor.actualizar_cierre_caja(uuid, uuid, uuid, timestamptz)']) x,
                            unnest(array['anon', 'authenticated']) q where has_function_privilege(q, x, 'execute')));

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
