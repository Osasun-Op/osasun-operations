-- Prueba 79 · Las ventas de toda la categoría al preparar el reparto (T-0047, ampliación; propietario, 01/01/2027). En las
-- categorías con «se produce por categoría»: una variedad desactivada que vendía, una nueva sin ventas, el viernes con el sábado,
-- el envío a la semana, los días cerrados y las anuladas; las variedades, solo «Tiene 3»; los demás productos, igual que antes; y
-- al quitar la marca del catálogo, como los demás. Nombres, productos y ventas inventados, marzo y abril de 2027. Transacción
-- deshecha al final.
begin;
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
-- Las ventas y los días cerrados de verdad, fuera: aquí solo cuentan los de la prueba.
delete from public.dias_cerrados where fecha >= '2027-03-01';
update public.movimientos_stock_tienda set fecha = '2026-01-01' where fecha >= '2027-03-01';
insert into public.configuracion (clave, centro_id, valor) values
  ('destinos_reparto', null, '{"reparto": ["BILBAO", "ALGORTA", "BARAKALDO", "BASAURI", "PORTU"], "envio": ["GIPUZKOA", "DURANGO"]}')
on conflict (clave, centro_id) do update set valor = excluded.valor;
create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_fecha date, p_hora text) returns timestamptz language sql as $$ select motor.en_local(p_fecha, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$ select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.fmt(p_cat text, p_nombre text) returns uuid language sql as $$
  select f.id from public.catalogo_formatos f join public.catalogo_categorias c on c.id = f.categoria_id where c.nombre = p_cat and f.nombre = p_nombre $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = 'Prueba79 ' || p_nombre $$;
-- Movimientos de una tienda: p_cajas en negativo, lo que sale.
create function pg_temp.mov(p_codigo text, p_fecha date, p_prod text, p_cajas integer, p_fmt text default '4 gr', p_motivo text default 'venta', p_venta uuid default null)
returns void language sql as $$
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id, creado_en)
  select pg_temp.d(p_codigo), p_fecha, p.id, f.id, p_cajas, p_motivo, p_venta, pg_temp.a(p_fecha, '12:00')
    from public.catalogo_productos p join public.catalogo_formatos f on f.categoria_id = p.categoria_id and f.nombre = p_fmt
   where p.id = pg_temp.prod(p_prod) $$;
-- Una categoría en una tienda ese día: los textos de sus formatos, en orden.
create function pg_temp.cat(p_tipo text, p_codigo text, p_fecha date, p_cat text default 'Prueba79 Flor') returns text language sql as $$
  select string_agg(x ->> 'texto', ' / ' order by n)
    from jsonb_array_elements(motor.ventas_stock_tiendas_json(pg_temp.a(p_fecha, '08:30')) -> 'categorias' -> p_tipo -> (pg_temp.d(p_codigo)::text) -> p_cat)
         with ordinality y(x, n) $$;
create function pg_temp.texto(p_tipo text, p_codigo text, p_prod text, p_fecha date) returns text language sql as $$
  select motor.ventas_stock_tiendas_json(pg_temp.a(p_fecha, '08:30')) -> p_tipo -> (pg_temp.d(p_codigo)::text) -> ('Prueba79 ' || p_prod || '|4 gr') ->> 'texto' $$;

-- Flor se produce por categoría; Hash, no.
insert into public.catalogo_categorias (nombre, orden, activa, se_produce_por_categoria) values ('Prueba79 Flor', 9000, true, true), ('Prueba79 Hash', 9001, true, false);
insert into public.catalogo_formatos (categoria_id, nombre, orden, activo, precio)
select c.id, x.f, x.o, true, 18 from public.catalogo_categorias c join (values ('Prueba79 Flor', '4 gr', 1), ('Prueba79 Flor', '10 gr', 2), ('Prueba79 Hash', '4 gr', 1)) x(c, f, o) on x.c = c.nombre;
insert into public.catalogo_productos (categoria_id, nombre, estado, orden)
select c.id, 'Prueba79 ' || x.n, x.e, x.o from public.catalogo_categorias c
  join (values ('Prueba79 Flor', 'Vieja', 'desactivado', 1), ('Prueba79 Flor', 'Kush', 'venta', 2), ('Prueba79 Flor', 'Nueva', 'venta', 3), ('Prueba79 Hash', 'V2', 'venta', 1)) x(c, n, e, o) on x.c = c.nombre;
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo)
select p.id, f.id, true from public.catalogo_productos p join public.catalogo_formatos f on f.categoria_id = p.categoria_id where p.nombre like 'Prueba79 %';

-- Stock: a Kush le quedan 9 de 4 gr y 2 de 10 gr; de la nueva han llegado 3; la vieja, a 0.
select pg_temp.mov('BASAURI', '2027-03-14', 'Vieja', 31, '4 gr', 'recuento'), pg_temp.mov('BASAURI', '2027-03-14', 'Kush', 20, '4 gr', 'recuento'),
       pg_temp.mov('BASAURI', '2027-03-14', 'Kush', 4, '10 gr', 'recuento'), pg_temp.mov('BASAURI', '2027-04-11', 'Nueva', 3, '4 gr', 'reparto'),
       pg_temp.mov('BASAURI', '2027-03-14', 'V2', 10, '4 gr', 'recuento');
-- Los cuatro lunes de antes del 12/04. Vieja: 7, 7, 7 y 5 = 26. Kush: 1, 1, 1 y 1 (un regalo). En 10 gr: 2. V2: 6.
select pg_temp.mov('BASAURI', '2027-04-05', 'Vieja', -7), pg_temp.mov('BASAURI', '2027-03-29', 'Vieja', -7), pg_temp.mov('BASAURI', '2027-03-22', 'Vieja', -7),
       pg_temp.mov('BASAURI', '2027-03-15', 'Vieja', -5), pg_temp.mov('BASAURI', '2027-04-05', 'Kush', -1), pg_temp.mov('BASAURI', '2027-03-29', 'Kush', -1),
       pg_temp.mov('BASAURI', '2027-03-22', 'Kush', -1), pg_temp.mov('BASAURI', '2027-03-15', 'Kush', -1, '4 gr', 'regalo'), pg_temp.mov('BASAURI', '2027-04-05', 'Kush', -2, '10 gr'),
       pg_temp.mov('BASAURI', '2027-04-05', 'V2', -6);
-- Una venta anulada no cuenta.
insert into public.ventas (id, centro_id, fecha, vendida_en, forma_pago, total, estado) values
  ('00000000-0000-4000-e079-000000000001', pg_temp.d('BASAURI'), '2027-04-05', pg_temp.a('2027-04-05', '13:00'), 'tarjeta', 90, 'anulada');
select pg_temp.mov('BASAURI', '2027-04-05', 'Kush', -5, '4 gr', 'venta', '00000000-0000-4000-e079-000000000001'),
       pg_temp.mov('BASAURI', '2027-04-05', 'Kush', 5, '4 gr', 'anulacion', '00000000-0000-4000-e079-000000000001');
-- Viernes (uno, cerrado para todas): Vieja 3 y Kush 2; sábados: Kush 1 y Vieja 2 (los cuatro abiertos). 5 ÷ 3 + 3 ÷ 4 = 2,4.
insert into public.dias_cerrados (fecha, centro_id, motivo) values ('2027-04-02', null, 'Viernes Santo');
select pg_temp.mov('BASAURI', '2027-03-26', 'Vieja', -3), pg_temp.mov('BASAURI', '2027-04-09', 'Kush', -2), pg_temp.mov('BASAURI', '2027-04-10', 'Kush', -1),
       pg_temp.mov('BASAURI', '2027-03-27', 'Vieja', -2);
-- Portugalete: una caja de cada una un solo lunes: 0,25 + 0,25 (se suma antes de redondear).
select pg_temp.mov('PORTU', '2027-04-05', 'Vieja', -1), pg_temp.mov('PORTU', '2027-03-29', 'Kush', -1);
-- Gipuzkoa, las dos tiendas: Vieja 30 y Kush 50 en las 4 semanas.
select pg_temp.mov('RENTERIA', '2027-03-14', 'Vieja', 30, '4 gr', 'recuento'), pg_temp.mov('RENTERIA', '2027-03-14', 'Kush', 60, '4 gr', 'recuento'),
       pg_temp.mov('RENTERIA', '2027-04-06', 'Vieja', -30), pg_temp.mov('DONOSTI', '2027-04-07', 'Kush', -50), pg_temp.mov('DONOSTI', '2027-04-11', 'Nueva', 2, '4 gr', 'reparto');

select pg_temp.comprobar('Un lunes: la categoría suma también la variedad desactivada que vendía (26 + 4) ÷ 4; cada formato, lo suyo; sin la anulada',
  pg_temp.cat('reparto', 'BASAURI', '2027-04-12') = 'Toda la categoría, 4 gr: vende 7,5 · tiene 16 / Toda la categoría, 10 gr: vende 0,5 · tiene 2', pg_temp.cat('reparto', 'BASAURI', '2027-04-12'));
select pg_temp.comprobar('Sus variedades, solo lo que tienen: también la nueva, sin ventas',
  pg_temp.texto('reparto', 'BASAURI', 'Kush', '2027-04-12') = 'Tiene 13' and pg_temp.texto('reparto', 'BASAURI', 'Nueva', '2027-04-12') = 'Tiene 3'
  and pg_temp.texto('reparto', 'BASAURI', 'Vieja', '2027-04-12') is null, pg_temp.texto('reparto', 'BASAURI', 'Kush', '2027-04-12'));
select pg_temp.comprobar('Un viernes: los viernes (5 ÷ 3, uno cerrado) más los sábados (3 ÷ 4)',
  pg_temp.cat('reparto', 'BASAURI', '2027-04-16') like 'Toda la categoría, 4 gr: vende 2,4 · tiene %', pg_temp.cat('reparto', 'BASAURI', '2027-04-16'));
select pg_temp.comprobar('Se suma y luego se redondea: 0,25 + 0,25 = 0,5; lo que tiene puede ser negativo',
  pg_temp.cat('reparto', 'PORTU', '2027-04-12') like 'Toda la categoría, 4 gr: vende 0,5 · tiene −1 /%', pg_temp.cat('reparto', 'PORTU', '2027-04-12'));
select pg_temp.comprobar('Una tienda sin ventas ni stock: 0',
  pg_temp.cat('reparto', 'ALGORTA', '2027-04-12') = 'Toda la categoría, 4 gr: vende 0 · tiene 0 / Toda la categoría, 10 gr: vende 0 · tiene 0', pg_temp.cat('reparto', 'ALGORTA', '2027-04-12'));
select pg_temp.comprobar('En el envío, a la semana y Gipuzkoa junta: (30 + 50) ÷ 4',
  pg_temp.cat('envio', 'GIPUZKOA', '2027-04-12') like 'Toda la categoría, 4 gr: vende 20 a la semana · tiene 12 /%' and pg_temp.texto('envio', 'GIPUZKOA', 'Nueva', '2027-04-12') = 'Tiene 2',
  pg_temp.cat('envio', 'GIPUZKOA', '2027-04-12'));
select pg_temp.comprobar('Los demás productos, igual que antes, y su categoría no sale',
  pg_temp.texto('reparto', 'BASAURI', 'V2', '2027-04-12') = 'Vende 1,5 · tiene 4' and pg_temp.texto('envio', 'DURANGO', 'V2', '2027-04-12') = 'Vende 0 a la semana · tiene 0'
  and pg_temp.cat('reparto', 'BASAURI', '2027-04-12', 'Prueba79 Hash') is null, pg_temp.texto('reparto', 'BASAURI', 'V2', '2027-04-12'));
do $$
declare
  r jsonb := motor.ventas_stock_tiendas_json(pg_temp.a('2027-04-12', '08:30'));
  n jsonb;
begin
  perform pg_temp.comprobar('Los números, además del texto, y todas las tiendas en lo suyo',
    r #> array['categorias', 'reparto', pg_temp.d('BASAURI')::text, 'Prueba79 Flor', '0'] = '{"formato": "4 gr", "vende": 7.5, "tiene": 16, "texto": "Toda la categoría, 4 gr: vende 7,5 · tiene 16"}'
    and (select count(*) from jsonb_object_keys(r #> '{categorias,reparto}')) = 5 and (select count(*) from jsonb_object_keys(r #> '{categorias,envio}')) = 2, (r -> 'categorias')::text);
  perform pg_temp.comprobar('Lo que tiene la categoría es la suma de las variedades que salen en la lista',
    (select sum((x.value ->> 'tiene')::int) from jsonb_each(r -> 'reparto' -> (pg_temp.d('BASAURI')::text)) x where x.key in ('Prueba79 Kush|4 gr', 'Prueba79 Nueva|4 gr')) = 16);
  -- Lo que decide es la marca del catálogo, no el nombre.
  update public.catalogo_categorias set se_produce_por_categoria = not se_produce_por_categoria where nombre like 'Prueba79 %';
  n := motor.ventas_stock_tiendas_json(pg_temp.a('2027-04-12', '08:30'));
  perform pg_temp.comprobar('Al cambiar la marca del catálogo: Flor, como los demás; Hash, por categoría',
    pg_temp.texto('reparto', 'BASAURI', 'Kush', '2027-04-12') = 'Vende 1 · tiene 13' and pg_temp.texto('reparto', 'BASAURI', 'V2', '2027-04-12') = 'Tiene 4'
    and pg_temp.cat('reparto', 'BASAURI', '2027-04-12') is null and pg_temp.cat('reparto', 'BASAURI', '2027-04-12', 'Prueba79 Hash') = 'Toda la categoría, 4 gr: vende 1,5 · tiene 4');
  perform pg_temp.comprobar('Lo que vende y tiene cada producto no cambia con la marca: solo el texto',
    (select bool_and((a.value - 'texto') = (n -> 'reparto' -> (pg_temp.d('BASAURI')::text) -> a.key) - 'texto') from jsonb_each(r -> 'reparto' -> (pg_temp.d('BASAURI')::text)) a));
  update public.catalogo_categorias set se_produce_por_categoria = false;
  n := motor.ventas_stock_tiendas_json(pg_temp.a('2027-04-12', '08:30'));
  perform pg_temp.comprobar('Sin ninguna categoría marcada: «categorias», vacío', n -> 'categorias' = '{"reparto": {}, "envio": {}}', (n -> 'categorias')::text);
end $$;

select n, prueba, case when ok then 'OK' else 'FALLO' end, detalle from _r order by n;
rollback;
