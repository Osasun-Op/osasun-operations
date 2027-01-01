-- Prueba 77 · Ventas y stock de las tiendas (T-0047; propietario, 01/01/2027). resumen_tienda() con el stock de ahora y las
-- ventas del día; ventas_stock_tiendas() con lo que vende y lo que tiene cada tienda: la media de un lunes con 4 semanas, el
-- viernes con el sábado, el día cerrado y la venta anulada que no cuentan, Gipuzkoa junta, el envío a la semana y los
-- permisos. Cuentas, nombres, productos y ventas inventados, marzo y abril de 2027. Transacción deshecha al final.
begin;
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
-- Las ventas y los días cerrados de verdad, fuera: aquí solo cuentan los de la prueba.
delete from public.dias_cerrados where fecha >= '2027-03-01';
update public.movimientos_stock_tienda set fecha = '2026-01-01' where fecha >= '2027-03-01';
insert into public.configuracion (clave, centro_id, valor) values
  ('destinos_reparto', null, '{"reparto": ["BILBAO", "ALGORTA", "BARAKALDO", "BASAURI", "PORTU"], "envio": ["GIPUZKOA", "DURANGO"]}'),
  ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000004', 'tienda.renteria@osasun.invalid')) x(id, correo);

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.como(p_persona uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_persona, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end;
$$;
create function pg_temp.a(p_fecha date, p_hora text) returns timestamptz language sql as $$ select motor.en_local(p_fecha, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$ select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.bas() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000001'::uuid $$;
create function pg_temp.ane() returns uuid language sql as $$ select '00000000-0000-4000-c000-000000000001'::uuid $$;
create function pg_temp.fmt() returns uuid language sql as $$
  select f.id from public.catalogo_formatos f join public.catalogo_categorias c on c.id = f.categoria_id where c.nombre = 'Prueba77' and f.nombre = '4 gr' $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = 'Prueba77 ' || p_nombre $$;
-- Movimientos de una tienda: p_cajas en negativo, lo que sale.
create function pg_temp.mov(p_codigo text, p_fecha date, p_prod text, p_cajas integer, p_motivo text default 'venta', p_venta uuid default null)
returns void language sql as $$
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id, creado_en)
  values (pg_temp.d(p_codigo), p_fecha, pg_temp.prod(p_prod), pg_temp.fmt(), p_cajas, p_motivo, p_venta, pg_temp.a(p_fecha, '12:00')) $$;
-- Lo que sale de una tienda y un producto ese día: «vende | tiene | texto».
create function pg_temp.dato(p_tipo text, p_codigo text, p_prod text, p_fecha date, p_hora text default '08:30') returns text language sql as $$
  select concat_ws(' | ', x ->> 'vende', x ->> 'tiene', x ->> 'texto')
    from (select motor.ventas_stock_tiendas_json(pg_temp.a(p_fecha, p_hora)) -> p_tipo -> (pg_temp.d(p_codigo)::text) -> ('Prueba77 ' || p_prod || '|4 gr') as x) y $$;

insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null);
insert into public.configuracion (clave, centro_id, valor)
select 'ventas_tienda_activa', pg_temp.d(x), 'true' from unnest(array['BASAURI', 'RENTERIA', 'DONOSTI']) x
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into public.catalogo_categorias (nombre, orden, activa) values ('Prueba77', 9000, true);
insert into public.catalogo_formatos (categoria_id, nombre, orden, activo, precio) select id, '4 gr', 1, true, 18 from public.catalogo_categorias where nombre = 'Prueba77';
insert into public.catalogo_productos (categoria_id, nombre, estado, orden)
select c.id, 'Prueba77 ' || x.n, x.e, x.o from public.catalogo_categorias c
  cross join (values ('Kush', 'venta', 1), ('Haze', 'venta', 2), ('Mini', 'regalo', 3), ('Viejo', 'desactivado', 4)) x(n, e, o) where c.nombre = 'Prueba77';
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo)
select pg_temp.prod(x), pg_temp.fmt(), true from unnest(array['Kush', 'Haze', 'Mini', 'Viejo']) x;

-- Basauri, los cuatro lunes de antes del 12/04: 3, 2, 4 y 2 (un regalo y una entrega de un pendiente) = 11.
select pg_temp.mov('BASAURI', '2027-03-14', 'Kush', 40, 'recuento');
select pg_temp.mov('BASAURI', '2027-04-05', 'Kush', -3), pg_temp.mov('BASAURI', '2027-03-29', 'Kush', -2), pg_temp.mov('BASAURI', '2027-03-22', 'Kush', -4),
       pg_temp.mov('BASAURI', '2027-03-15', 'Kush', -1, 'regalo'), pg_temp.mov('BASAURI', '2027-03-15', 'Kush', -1, 'entrega');
-- Lo que no cuenta: hace cinco lunes, otro día, lo que no es vender y una venta anulada.
select pg_temp.mov('BASAURI', '2027-03-08', 'Kush', -9), pg_temp.mov('BASAURI', '2027-04-06', 'Kush', -5), pg_temp.mov('BASAURI', '2027-04-05', 'Kush', -2, 'retirada'),
       pg_temp.mov('BASAURI', '2027-04-05', 'Kush', 6, 'reparto');
insert into public.ventas (id, centro_id, fecha, vendida_en, forma_pago, total, estado) values
  ('00000000-0000-4000-e077-000000000001', pg_temp.d('BASAURI'), '2027-04-05', pg_temp.a('2027-04-05', '13:00'), 'tarjeta', 126, 'anulada');
select pg_temp.mov('BASAURI', '2027-04-05', 'Kush', -7, 'venta', '00000000-0000-4000-e077-000000000001'),
       pg_temp.mov('BASAURI', '2027-04-05', 'Kush', 7, 'anulacion', '00000000-0000-4000-e077-000000000001');
-- Viernes: 4, cerrado el 2/04 para todas, 2 y 0; sábados: 1, 2, 1 y 1.
insert into public.dias_cerrados (fecha, centro_id, motivo) values ('2027-04-02', null, 'Viernes Santo');
select pg_temp.mov('BASAURI', '2027-04-09', 'Haze', -4), pg_temp.mov('BASAURI', '2027-03-26', 'Haze', -2), pg_temp.mov('BASAURI', '2027-04-10', 'Haze', -1),
       pg_temp.mov('BASAURI', '2027-04-03', 'Haze', -2), pg_temp.mov('BASAURI', '2027-03-27', 'Haze', -1), pg_temp.mov('BASAURI', '2027-03-20', 'Haze', -1);
-- Portugalete: 3 cada lunes, y uno de ellos cerrada (aunque haya algo apuntado, no cuenta). Bilbao, los cuatro cerrada.
insert into public.dias_cerrados (fecha, centro_id) values ('2027-03-22', pg_temp.d('PORTU'));
insert into public.dias_cerrados (fecha, centro_id) select d, pg_temp.d('BILBAO') from unnest(array['2027-04-05', '2027-03-29', '2027-03-22', '2027-03-15']::date[]) d;
select pg_temp.mov('PORTU', '2027-04-05', 'Kush', -3), pg_temp.mov('PORTU', '2027-03-29', 'Kush', -3), pg_temp.mov('PORTU', '2027-03-15', 'Kush', -3),
       pg_temp.mov('PORTU', '2027-03-22', 'Kush', -12), pg_temp.mov('BILBAO', '2027-04-05', 'Kush', -2);
-- Gipuzkoa: Donosti 5 y Rentería 3 y 2 regalos en las 4 semanas; fuera, lo del 14/03. Durango, 1.
select pg_temp.mov('RENTERIA', '2027-03-14', 'Kush', 20, 'recuento'), pg_temp.mov('DONOSTI', '2027-03-14', 'Kush', -6), pg_temp.mov('DONOSTI', '2027-04-02', 'Kush', -5),
       pg_temp.mov('RENTERIA', '2027-04-11', 'Kush', -3), pg_temp.mov('RENTERIA', '2027-03-15', 'Kush', -2, 'regalo'), pg_temp.mov('DURANGO', '2027-04-07', 'Kush', -1);

-- ---------------------------------------------------------------------------
-- 1. Lo que vende y lo que tiene
-- ---------------------------------------------------------------------------
select pg_temp.comprobar('Un lunes: la media de los 4 lunes anteriores (11 ÷ 4), con regalos y entregas; sin la anulada, ni otros días, ni lo que no es vender',
  pg_temp.dato('reparto', 'BASAURI', 'Kush', '2027-04-12') = '2.8 | 19 | Vende 2,8 · tiene 19', pg_temp.dato('reparto', 'BASAURI', 'Kush', '2027-04-12'));
select pg_temp.comprobar('Un viernes: la media de los viernes (6 ÷ 3, uno cerrado) más la de los sábados (5 ÷ 4)',
  pg_temp.dato('reparto', 'BASAURI', 'Haze', '2027-04-16') = '3.3 | -11 | Vende 3,3 · tiene −11', pg_temp.dato('reparto', 'BASAURI', 'Haze', '2027-04-16'));
select pg_temp.comprobar('Un sábado (reposición extra): solo los sábados (5 ÷ 4); un jueves, solo los jueves',
  pg_temp.dato('reparto', 'BASAURI', 'Haze', '2027-04-17') like '1.3 | %' and pg_temp.dato('reparto', 'BASAURI', 'Haze', '2027-04-15') like '0 | %Vende 0 · tiene%',
  pg_temp.dato('reparto', 'BASAURI', 'Haze', '2027-04-17') || ' // ' || pg_temp.dato('reparto', 'BASAURI', 'Haze', '2027-04-15'));
select pg_temp.comprobar('El lunes que estuvo cerrada no cuenta: 9 ÷ 3', pg_temp.dato('reparto', 'PORTU', 'Kush', '2027-04-12') like '3 | %', pg_temp.dato('reparto', 'PORTU', 'Kush', '2027-04-12'));
select pg_temp.comprobar('Los cuatro cerrada, o sin ventas: 0',
  pg_temp.dato('reparto', 'BILBAO', 'Kush', '2027-04-12') like '0 | -2 | Vende 0 · tiene −2' and pg_temp.dato('reparto', 'ALGORTA', 'Kush', '2027-04-12') = '0 | 0 | Vende 0 · tiene 0',
  pg_temp.dato('reparto', 'BILBAO', 'Kush', '2027-04-12'));
select pg_temp.comprobar('Lo vendido hoy no cambia la media, pero sí lo que tiene',
  (select true from (select pg_temp.mov('ALGORTA', '2027-04-12', 'Kush', -4)) x) and pg_temp.dato('reparto', 'ALGORTA', 'Kush', '2027-04-12') = '0 | -4 | Vende 0 · tiene −4');
select pg_temp.comprobar('Envío: Gipuzkoa, las dos juntas, (5 + 3 + 2) ÷ 4 a la semana, con el stock de las dos',
  pg_temp.dato('envio', 'GIPUZKOA', 'Kush', '2027-04-12') = '2.5 | 4 | Vende 2,5 a la semana · tiene 4', pg_temp.dato('envio', 'GIPUZKOA', 'Kush', '2027-04-12'));
select pg_temp.comprobar('Envío: Durango, 1 ÷ 4', pg_temp.dato('envio', 'DURANGO', 'Kush', '2027-04-12') = '0.3 | -1 | Vende 0,3 a la semana · tiene −1', pg_temp.dato('envio', 'DURANGO', 'Kush', '2027-04-12'));
do $$
declare r jsonb := motor.ventas_stock_tiendas_json(pg_temp.a('2027-04-12', '08:30'));
begin
  perform pg_temp.comprobar('Todas las tiendas del reparto y del envío, cada una en lo suyo, y la fecha',
    r ->> 'fecha' = '2027-04-12'
    and (select count(*) from jsonb_object_keys(r -> 'reparto')) = 5 and r -> 'reparto' ? pg_temp.d('BASAURI')::text
    and (select array_agg(k order by k) from jsonb_object_keys(r -> 'envio') k) = (select array_agg(c.id::text order by c.id::text) from public.centros_trabajo c where c.codigo in ('GIPUZKOA', 'DURANGO')));
  perform pg_temp.comprobar('Cada una, todos los productos y formatos activos del catálogo (también los de regalo) y ninguno más',
    (select bool_and((select count(*) from jsonb_object_keys(t.value)) = (select count(*) from motor.lineas_almacen_cajas()))
       from (select * from jsonb_each(r -> 'reparto') union all select * from jsonb_each(r -> 'envio')) t)
    and r -> 'reparto' -> (pg_temp.d('BASAURI')::text) ? 'Prueba77 Mini|4 gr' and not r -> 'reparto' -> (pg_temp.d('BASAURI')::text) ? 'Prueba77 Viejo|4 gr');
  -- Con todas en «envío», la suma es la del +35 %: se cuenta lo mismo.
  update public.configuracion set valor = '{"reparto": [], "envio": ["BILBAO", "ALGORTA", "BARAKALDO", "BASAURI", "PORTU", "GIPUZKOA", "DURANGO"]}' where clave = 'destinos_reparto';
  r := motor.ventas_stock_tiendas_json(pg_temp.a('2027-04-12', '08:30'));
  perform pg_temp.comprobar('Cuenta como vendido lo mismo que el +35 %: la suma de las tiendas es salidas_tiendas_semana (salvo el redondeo)',
    (select bool_and(abs((select sum((t.value -> x.clave ->> 'vende')::numeric) from jsonb_each(r -> 'envio') t) - x.consumo) <= 0.35) and count(*) >= 2
       from (select p.nombre || '|4 gr' as clave, s.consumo from motor.salidas_tiendas_semana(pg_temp.a('2027-04-12', '08:30')) s
               join public.catalogo_productos p on p.id = s.producto_id where p.nombre like 'Prueba77 %') x));
  update public.configuracion set valor = '{"reparto": ["BILBAO", "ALGORTA", "BARAKALDO", "BASAURI", "PORTU"], "envio": ["GIPUZKOA", "DURANGO"]}' where clave = 'destinos_reparto';
  perform pg_temp.comprobar('Solo leen', (select bool_and(provolatile = 's') from pg_proc
    where proname in ('stock_unidades', 'stock_tienda_json', 'ventas_stock_tiendas_json', 'api_ventas_stock_tiendas', 'ventas_stock_tiendas', 'resumen_tienda_de')));
end $$;

-- ---------------------------------------------------------------------------
-- 2. El panel: resumen_tienda con el stock y las ventas
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-04-12';
  r jsonb; m jsonb; v jsonb;
  caja jsonb := jsonb_build_object('tipo', 'caja', 'producto_id', pg_temp.prod('Kush'), 'formato_id', pg_temp.fmt(), 'cantidad', 2, 'pendiente', false);
  regalo jsonb := jsonb_build_object('tipo', 'regalo', 'producto_id', pg_temp.prod('Mini'), 'formato_id', pg_temp.fmt(), 'cantidad', 1, 'pendiente', false);
begin
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));
  v := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(caja, regalo), 'efectivo', null, null, pg_temp.a(f, '11:30'));
  v := motor.vender_de(pg_temp.bas(), gen_random_uuid(), jsonb_build_array(caja), 'tarjeta', null, null, pg_temp.a(f, '12:00'));
  perform motor.anular_venta_de(pg_temp.bas(), (v #>> '{venta,id}')::uuid, 'Se ha cobrado dos veces', pg_temp.a(f, '12:05'));
  r := motor.resumen_tienda_de(pg_temp.d('BASAURI'), f, pg_temp.a(f, '13:00'));
  m := motor.mis_ventas_de(pg_temp.bas(), f, pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Las ventas del día, iguales que en «Mis ventas»: la última primero, con la anulada y el resumen',
    r -> 'ventas' = m -> 'ventas' and r -> 'resumen_ventas' = m -> 'resumen' and jsonb_array_length(r -> 'ventas') = 2
    and r #>> '{ventas,0,estado}' = 'anulada' and r #>> '{ventas,1,hora}' = '11:30' and r #>> '{ventas,1,nombre}' = 'Ane Prueba'
    and jsonb_array_length(r #> '{ventas,1,lineas}') = 2 and r #>> '{ventas,1,total_texto}' = '36,00 €' and r #>> '{resumen_ventas,ventas}' = '1', (r -> 'ventas')::text);
  perform pg_temp.comprobar('El stock de ahora: todos los activos en el orden del catálogo, también a 0; lo desactivado no',
    (select jsonb_agg(jsonb_build_array(l ->> 'texto', l -> 'cajas')) from jsonb_array_elements(r #> '{stock,cajas}') g, jsonb_array_elements(g -> 'lineas') l where g ->> 'categoria' = 'Prueba77')
      = '[["Prueba77 Kush 4 gr", 17], ["Prueba77 Haze 4 gr", -11], ["Prueba77 Mini 4 gr", -1]]'
    and r #> '{stock,conjunto}' = 'false' and r #> '{stock,texto}' = 'null', (r -> 'stock')::text);
  perform pg_temp.comprobar('Un producto sin movimientos sale a 0',
    (select l -> 'cajas' from jsonb_array_elements(motor.stock_tienda_json(pg_temp.d('ALGORTA')) -> 'cajas') g, jsonb_array_elements(g -> 'lineas') l where l ->> 'producto' = 'Prueba77 Haze') = '0');
  perform pg_temp.comprobar('Es la misma cuenta que la de la venta y el recuento (motor.stock_tienda), en todas las tiendas',
    (select bool_and((l ->> 'cajas')::int = motor.stock_tienda(c.id, (l ->> 'producto_id')::uuid, (l ->> 'formato_id')::uuid)) and count(*) >= 24
       from public.centros_trabajo c, jsonb_array_elements(motor.stock_tienda_json(c.id) -> 'cajas') g, jsonb_array_elements(g -> 'lineas') l where c.tipo = 'tienda'));
  r := motor.resumen_tienda_de(pg_temp.d('DONOSTI'), f, pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Donosti y Rentería: el stock de las dos, con su texto',
    r #>> '{stock,texto}' = 'Stock de Gipuzkoa: Donosti y Rentería juntas.' and r #> '{stock,conjunto}' = 'true'
    and r -> 'stock' = motor.stock_tienda_json(pg_temp.d('RENTERIA'))
    and (select l -> 'cajas' from jsonb_array_elements(r #> '{stock,cajas}') g, jsonb_array_elements(g -> 'lineas') l where l ->> 'producto' = 'Prueba77 Kush') = '4'
    and r -> 'ventas' = '[]', (r -> 'stock')::text);
  r := motor.resumen_tienda_de(pg_temp.d('BASAURI'), '2027-04-05', pg_temp.a(f, '13:00'));
  perform pg_temp.comprobar('Un día pasado: sus ventas, con el stock de ahora',
    jsonb_array_length(r -> 'ventas') = 1 and r #>> '{ventas,0,id}' = '00000000-0000-4000-e077-000000000001' and r #>> '{resumen_ventas,ventas}' = '0'
    and r -> 'stock' = motor.stock_tienda_json(pg_temp.d('BASAURI')), (r -> 'ventas')::text);
end $$;

-- ---------------------------------------------------------------------------
-- 3. Permisos
-- ---------------------------------------------------------------------------
select pg_temp.como('00000000-0000-4000-a000-000000000001');  -- operario
select pg_temp.comprobar('El operario: ve lo de preparar el reparto; resumen_tienda, no',
  public.ventas_stock_tiendas() ? 'reparto' and public.resumen_tienda(pg_temp.d('BASAURI')) #>> '{error,codigo}' = 'NO_AUTORIZADO');
reset role;
select pg_temp.como('00000000-0000-4000-a000-000000000002');  -- Administración
select pg_temp.comprobar('Administración: las dos', public.ventas_stock_tiendas() ? 'envio' and public.resumen_tienda(pg_temp.d('BASAURI')) ? 'stock');
reset role;
select pg_temp.como(pg_temp.bas());
select pg_temp.comprobar('Una tienda: ninguna', public.ventas_stock_tiendas() #>> '{error,codigo}' = 'NO_AUTORIZADO'
  and public.resumen_tienda(pg_temp.d('BASAURI')) #>> '{error,codigo}' = 'NO_AUTORIZADO');
reset role;
select pg_temp.comprobar('Sin entrar, nadie; y las internas no se llaman desde fuera',
  not has_function_privilege('anon', 'public.ventas_stock_tiendas()', 'execute') and not has_function_privilege('authenticated', 'motor.ventas_stock_tiendas_json(timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'motor.stock_tienda_json(uuid)', 'execute') and not has_function_privilege('authenticated', 'motor.stock_unidades()', 'execute'));

select n, prueba, case when ok then 'OK' else 'FALLO' end, detalle from _r order by n;
rollback;
