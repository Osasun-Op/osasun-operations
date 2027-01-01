-- Prueba 78 · Descuento de empleado en la venta (T-0037; propietario, 30/12/2026 y 01/01/2027). El 30 % sobre el total: cajas
-- sueltas, packs y precio de complemento, redondeado a céntimos; con regalo; anulada; el % de la configuración; Glovo, no; la
-- marca en «Mis ventas», el cierre y el panel; la Z con el descuento; el stock, igual; después del cierre (T-0036), lo vendido
-- (T-0046 y T-0047) y la anulación pedida con la venta correcta de empleado. Cuentas, nombres, productos y ventas inventados,
-- marzo de 2027. Transacción deshecha al final.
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

insert into public.catalogo_packs (id, nombre, precio, orden, activo) values ('00000000-0000-4000-d078-000000000001', 'Prueba Pack', 65, 900, true);
insert into public.catalogo_pack_cajas (pack_id, formato_id, cantidad, orden) values
  ('00000000-0000-4000-d078-000000000001', pg_temp.fmt('Invernadero', '4g'), 1, 1), ('00000000-0000-4000-d078-000000000001', pg_temp.fmt('CBDX', '2g'), 1, 2);
create function pg_temp.pack() returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'pack', 'pack_id', '00000000-0000-4000-d078-000000000001', 'cajas', jsonb_build_array(
    jsonb_build_object('producto_id', pg_temp.prod('Prueba Kush'), 'formato_id', pg_temp.fmt('Invernadero', '4g')),
    jsonb_build_object('producto_id', pg_temp.prod('Prueba Amnesia'), 'formato_id', pg_temp.fmt('CBDX', '2g')))) $$;
create function pg_temp.regalo() returns jsonb language sql as $$ select pg_temp.am() || '{"tipo": "regalo"}' $$;
-- Con ese valor en la configuración, ni botón ni descuento.
create function pg_temp.pct_mal(p jsonb) returns boolean language plpgsql as $$
begin
  update public.configuracion set valor = p where clave = 'descuento_empleado';
  return motor.catalogo_venta_de(pg_temp.bas()) -> 'descuento_empleado' = 'null'
    and pg_temp.mensaje(motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.k()), 'efectivo', null, true)) = 'El descuento de empleado no está puesto en la configuración.'
    and motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.k()), 'efectivo', null) -> 'total' = '18';
end; $$;
-- Una venta de empleado.
create function pg_temp.emp(p_persona uuid, p_clave text, p_lineas jsonb, p_forma text, p_ahora timestamptz) returns jsonb
language plpgsql as $$
declare r jsonb := motor.vender_de(p_persona, gen_random_uuid(), p_lineas, p_forma, null, null, p_ahora, true);
begin
  if r #>> '{venta,id}' is not null then insert into _v values (p_clave, (r #>> '{venta,id}')::uuid); end if;
  return r;
end; $$;
select motor.empezar_turno_tienda_de(x.p, x.q, pg_temp.a('2027-03-10', '11:00')) is not null as turno
  from (values (pg_temp.bas(), pg_temp.ane()), (pg_temp.ren(), '00000000-0000-4000-c000-000000000004'::uuid)) x(p, q);

-- ---------------------------------------------------------------------------
-- 1. El cálculo
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb; n jsonb;
begin
  perform pg_temp.comprobar('En la configuración, el 30 %', motor.pct_empleado() = 30);
  r := motor.catalogo_venta_de(pg_temp.bas());
  perform pg_temp.comprobar('La tablet recibe el botón con su %', r -> 'descuento_empleado' = '{"pct": 30, "texto": "Descuento de empleado (30 %)"}', (r -> 'descuento_empleado')::text);
  r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.pack(), pg_temp.k(), pg_temp.am()), 'tarjeta', null, true);
  n := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.pack(), pg_temp.k(), pg_temp.am()), 'tarjeta', null);
  perform pg_temp.comprobar('Un pack (65), una caja (18) y otra a precio de complemento (10): 93 → 65,10',
    n -> 'total' = '93' and (r ->> 'total')::numeric = 65.10
    and r -> 'descuento_empleado' @> '{"pct": 30, "sin_descuento_texto": "93,00 €", "descuento_texto": "−27,90 €", "texto": "Descuento de empleado (30 %): 93,00 € → 65,10 €"}'
    and (r #>> '{descuento_empleado,sin_descuento}')::numeric = 93 and (r #>> '{descuento_empleado,descuento}')::numeric = 27.90, r::text);
  perform pg_temp.comprobar('Las líneas, con su precio de siempre; sin empleado, nada cambia',
    r -> 'lineas' = n -> 'lineas' and n -> 'descuento_empleado' = 'null', n::text);
  update public.catalogo_formatos set precio = 13.35 where id = pg_temp.fmt('CBDX', '2g');
  r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.am()), 'efectivo', null, true);
  perform pg_temp.comprobar('A céntimos: 13,35 × 70 % = 9,345 → 9,35', (r ->> 'total')::numeric = 9.35, r::text);
  update public.catalogo_formatos set precio = 13 where id = pg_temp.fmt('CBDX', '2g');
  r := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(pg_temp.k()), 'glovo', 20, null, pg_temp.a('2027-03-10', '11:30'), true);
  perform pg_temp.comprobar('Con Glovo no va, y no se guarda', pg_temp.codigo(r) = 'DATOS_NO_VALIDOS'
    and pg_temp.mensaje(r) = 'El descuento de empleado no va con Glovo.' and not exists (select 1 from public.ventas where centro_id = pg_temp.d('BASAURI') and fecha = '2027-03-10'), r::text);

  update public.configuracion set valor = '12.5' where clave = 'descuento_empleado';
  r := motor.precio_venta_de(pg_temp.bas(), jsonb_build_array(pg_temp.k()), 'efectivo', null, true);
  perform pg_temp.comprobar('Otro % en la configuración: 18 € al 12,5 % → 15,75', (r ->> 'total')::numeric = 15.75
    and r #>> '{descuento_empleado,texto}' = 'Descuento de empleado (12,5 %): 18,00 € → 15,75 €', r::text);
  perform pg_temp.comprobar('Un % que no vale (0, 100, texto o nada): no se ofrece y no se aplica',
    (select bool_and(x.ok) from (values ('0'::jsonb), ('100'), ('"30"'), ('null')) v(j)
      cross join lateral (select pg_temp.pct_mal(v.j) as ok) x));
  update public.configuracion set valor = '30' where clave = 'descuento_empleado';
end $$;

-- ---------------------------------------------------------------------------
-- 2. Basauri, miércoles 10/03: las ventas, el cierre y después del cierre
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-03-10';
  v_id uuid := gen_random_uuid();
  s0 integer := pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g');
  a0 integer := pg_temp.stock('BASAURI', 'Prueba Amnesia', 'CBDX', '2g');
  r jsonb; c jsonb; x jsonb;
begin
  perform pg_temp.vende(pg_temp.bas(), 'n', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '12:00'));
  r := motor.resumen_ventas(pg_temp.d('BASAURI'), f);
  perform pg_temp.comprobar('Sin ventas de empleado: la venta y el resumen no llevan la marca',
    r -> 'empleado' = 'null' and motor.venta_json(pg_temp.v('n')) -> 'descuento_empleado' = 'null', r::text);

  r := motor.vender_de(pg_temp.bas(), v_id, jsonb_build_array(pg_temp.k()), 'tarjeta', null, null, pg_temp.a(f, '12:10'), true);
  insert into _v values ('suelta', (r #>> '{venta,id}')::uuid);
  perform pg_temp.comprobar('Una caja de 18 € con tarjeta: 12,60 €, marcada',
    r #>> '{venta,total_texto}' = '12,60 €' and r #>> '{venta,descuento_empleado,texto}' = 'Descuento de empleado (30 %): 18,00 € → 12,60 €'
    and (select total = 12.60 and total_sin_descuento = 18 and descuento_empleado = 30 from public.ventas where id = pg_temp.v('suelta')), r::text);
  x := motor.vender_de(pg_temp.bas(), v_id, jsonb_build_array(pg_temp.k()), 'tarjeta', null, null, pg_temp.a(f, '12:11'), true);
  perform pg_temp.comprobar('Repetir la misma: no se duplica ni se descuenta otra vez', (x ->> 'ya_guardada')::boolean and x -> 'venta' = r -> 'venta', x::text);
  r := pg_temp.emp(pg_temp.bas(), 'pack', jsonb_build_array(pg_temp.pack(), pg_temp.regalo()), 'efectivo', pg_temp.a(f, '12:20'));
  perform pg_temp.comprobar('Un pack de 65 € con un regalo: 45,50 €; el regalo, a 0',
    r #>> '{venta,total_texto}' = '45,50 €' and r #>> '{venta,lineas,0,texto}' = 'Prueba Pack — 65,00 €' and r #> '{venta,lineas,1,importe}' = '0.00', r::text);
  perform pg_temp.comprobar('El resumen: Z, efectivo y tarjeta con el descuento, y las de empleado aparte',
    (r #>> '{resumen,z}')::numeric = 76.10 and (r #>> '{resumen,tarjeta}')::numeric = 12.60 and (r #>> '{resumen,efectivo}')::numeric = 63.50
    and r #> '{resumen,ventas}' = '3' and r #>> '{resumen,empleado,texto}' = '2 ventas de empleado: 58,10 € (descuento, 24,90 €)'
    and r #> '{resumen,empleado,ventas}' = '2', (r -> 'resumen')::text);
  perform pg_temp.comprobar('El stock, como en cualquier venta: 3 Kush y 2 Amnesia menos (una, de regalo)',
    pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = s0 - 3 and pg_temp.stock('BASAURI', 'Prueba Amnesia', 'CBDX', '2g') = a0 - 2
    and (select array_agg(motivo order by id) from public.movimientos_stock_tienda where venta_id = pg_temp.v('pack')) = array['venta', 'venta', 'regalo']);
  perform pg_temp.comprobar('Queda en el registro con su descuento', (select datos #>> '{descuento_empleado,pct}' = '30' and (datos ->> 'total')::numeric = 45.5
    from public.registro_eventos where tipo = 'venta' and datos ->> 'venta_id' = pg_temp.v('pack')::text));

  perform pg_temp.emp(pg_temp.bas(), 'mal', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '12:30'));
  r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('mal'), 'No era un empleado', pg_temp.a(f, '12:35'));
  perform pg_temp.comprobar('Anulada: sale con su marca, no cuenta y el stock vuelve',
    r #>> '{ventas,0,estado}' = 'anulada' and r #> '{ventas,0,descuento_empleado,pct}' = '30' and (r #>> '{resumen,z}')::numeric = 76.10
    and r #> '{resumen,empleado,ventas}' = '2' and pg_temp.stock('BASAURI', 'Prueba Kush', 'Invernadero', '4g') = s0 - 3, r::text);
  perform pg_temp.comprobar('«Mis ventas» y el panel de la tienda enseñan lo mismo',
    motor.mis_ventas_de(pg_temp.bas(), f, pg_temp.a(f, '13:00')) -> 'ventas' = motor.resumen_tienda_de(pg_temp.d('BASAURI'), f, pg_temp.a(f, '13:00')) -> 'ventas'
    and motor.resumen_tienda_de(pg_temp.d('BASAURI'), f, pg_temp.a(f, '13:00')) #> '{resumen_ventas,empleado,ventas}' = '2');

  x := pg_temp.punto_json(pg_temp.bas(), f, pg_temp.a(f, '20:20'));
  perform pg_temp.comprobar('La tablet, al cuadrar la caja, ve las de empleado', x #> '{caja,totales,empleado,ventas}' = '2' and (x #>> '{caja,totales,z}')::numeric = 76.10, x::text);
  r := pg_temp.cuadra(pg_temp.bas(), true, null, '20:31');
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('El cierre: la Z y lo vendido con el descuento, y las de empleado',
    (c ->> 'z')::numeric = 76.10 and (c ->> 'vendido')::numeric = 76.10 and c ->> 'ventas' = '3'
    and c #>> '{empleado,texto}' = '2 ventas de empleado: 58,10 € (descuento, 24,90 €)', c::text);
  r := pg_temp.emp(pg_temp.bas(), 'tarde', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '20:40'));
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Después del cierre (T-0036): el cierre se rehace y a la bolsa va lo cobrado, 12,60 €',
    r ->> 'aviso_efectivo' = 'Mete también estos 12,60 € en la bolsa del efectivo.' and (c ->> 'z')::numeric = 88.70
    and c #> '{empleado,ventas}' = '3' and c #>> '{actualizado,antes,z}' = '76.10', c::text);
  r := motor.anular_venta_de(pg_temp.bas(), pg_temp.v('tarde'), 'Se ha equivocado de venta', pg_temp.a(f, '20:45'));
  c := pg_temp.cierre('BASAURI');
  perform pg_temp.comprobar('Y anularla después del cierre: fuera esos 12,60 €',
    r ->> 'aviso_efectivo' = 'Saca estos 12,60 € de la bolsa del efectivo.' and (c ->> 'z')::numeric = 76.10 and c #> '{empleado,ventas}' = '2', c::text);
  perform pg_temp.comprobar('Cuenta en lo que vende la tienda (T-0047): 3 cajas de Kush ese miércoles ÷ 4',
    motor.ventas_stock_tiendas_json(pg_temp.a('2027-03-17', '08:30')) -> 'reparto' -> (pg_temp.d('BASAURI')::text) -> 'Prueba Kush|4g' -> 'vende' = '0.8',
    (motor.ventas_stock_tiendas_json(pg_temp.a('2027-03-17', '08:30')) -> 'reparto' -> (pg_temp.d('BASAURI')::text) -> 'Prueba Kush|4g')::text);

  r := pg_temp.emp(pg_temp.ren(), 'ren', jsonb_build_array(pg_temp.k()), 'efectivo', pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('En una franquicia, igual', r #>> '{venta,total_texto}' = '12,60 €', r::text);
end $$;

-- ---------------------------------------------------------------------------
-- 3. Al día siguiente: pedir la anulación con la venta correcta de empleado
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-03-10';
  f2 constant date := '2027-03-11';
  r jsonb; s jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f2, '11:00'));
  r := motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('n'), 'Era de un empleado de la tienda',
    jsonb_build_object('lineas', jsonb_build_array(pg_temp.k()), 'forma_pago', 'efectivo', 'empleado', 'quizá'), pg_temp.a(f2, '11:05'));
  perform pg_temp.comprobar('«empleado» va con sí o no', pg_temp.codigo(r) = 'DATOS_NO_VALIDOS' and r #>> '{error,en}' = 'venta_correcta', r::text);
  r := motor.pedir_anulacion_de(pg_temp.bas(), gen_random_uuid(), pg_temp.v('n'), 'Era de un empleado de la tienda',
    jsonb_build_object('lineas', jsonb_build_array(pg_temp.k()), 'forma_pago', 'efectivo', 'empleado', true), pg_temp.a(f2, '11:06'));
  select x into s from jsonb_array_elements(motor.solicitudes_ventas_pendientes_de() -> 'solicitudes') x where x #>> '{venta,id}' = pg_temp.v('n')::text;
  perform pg_temp.comprobar('Administración ve que la correcta es de empleado', s #>> '{venta_correcta,total_texto}' = '12,60 €'
    and s #>> '{venta_correcta,descuento_empleado,texto}' = 'Descuento de empleado (30 %): 18,00 € → 12,60 €', s::text);
  -- Aunque cambie el % antes de decidir, vale el de cuando se pidió.
  update public.configuracion set valor = '50' where clave = 'descuento_empleado';
  perform motor.decidir_anulacion_de('00000000-0000-4000-a000-000000000002', (s ->> 'id')::uuid, true, null, pg_temp.a(f2, '12:00'));
  perform pg_temp.comprobar('Al aprobarla se guarda como venta de empleado, al 30 %', (select total = 12.60 and total_sin_descuento = 18 and descuento_empleado = 30 and fecha = f
    from public.ventas where corrige_a = pg_temp.v('n')));
  perform pg_temp.comprobar('Las guardadas no cambian al cambiar el %', motor.venta_json(pg_temp.v('suelta')) ->> 'total_texto' = '12,60 €');
end $$;

-- ---------------------------------------------------------------------------
-- 4. La API y los permisos
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.bas(), 'role', 'authenticated')::text, true) is not null as dentro;
set local role authenticated;
select pg_temp.comprobar('La tablet de ahora, sin «empleado», sigue funcionando; y con «empleado» calcula el descuento',
  (select public.precio_venta(lineas => l, forma_pago => 'efectivo') -> 'total' = '18' and (public.precio_venta(lineas => l, forma_pago => 'efectivo', empleado => true) ->> 'total')::numeric = 9
          and public.precio_venta(lineas => l, forma_pago => 'efectivo', empleado => null) -> 'total' = '18'
          and public.vender(id_cliente => gen_random_uuid(), lineas => '[]', forma_pago => 'efectivo', empleado => true) #>> '{error,mensaje}' = 'Añade al menos un producto.'
     from (select jsonb_build_array(jsonb_build_object('tipo', 'caja', 'cantidad', 1, 'producto_id', p -> 'id', 'formato_id', p #> '{formatos,0,formato_id}')) as l
             from jsonb_array_elements(public.catalogo_venta() -> 'categorias') c, jsonb_array_elements(c -> 'productos') p where p ->> 'nombre' = 'Prueba Kush') x));
reset role;
select pg_temp.comprobar('Una sola versión de cada función; sin entrar, nadie; las internas, no desde fuera',
  (select count(*) = 7 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('motor', 'public')
     and p.proname in ('vender', 'precio_venta', 'api_vender', 'api_precio_venta', 'vender_de', 'precio_venta_de', 'calcular_venta'))
  and not has_function_privilege('anon', 'public.vender(uuid, jsonb, text, numeric, text, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.precio_venta(jsonb, text, numeric, boolean)', 'execute')
  and not has_function_privilege('authenticated', 'motor.vender_de(uuid, uuid, jsonb, text, numeric, text, timestamptz, boolean)', 'execute')
  and not has_function_privilege('authenticated', 'motor.ventas_empleado_json(uuid, date)', 'execute')
  and not has_function_privilege('authenticated', 'motor.pct_empleado()', 'execute'));

select n, prueba, case when ok then 'OK' else 'FALLO' end, detalle from _r order by n;
rollback;
