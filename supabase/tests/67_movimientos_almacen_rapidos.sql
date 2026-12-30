-- Prueba 67 · Los movimientos del stock del almacén, rápidos (urgencia del 30/12/2026). La función nueva da lo mismo que la
-- de antes (T-0026, copiada aquí como pg_temp.antes): con los datos que haya y con casos inventados (el mismo nombre
-- escrito de varias maneras, sin formato, uno que no está en el catálogo, el «haz» de un pedido, una categoría repartida
-- en variedades, bolsas, envío y pedido de Nacex). Y busca cada nombre una sola vez.
-- Datos inventados («Prueba67 …», febrero de 2027). Transacción deshecha al final.
begin;
set local statement_timeout = '110s';

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;

-- La función de antes, tal cual (20261223100012_stock_tiendas_entradas_salidas).
create function pg_temp.antes(p_desde timestamp with time zone)
 RETURNS TABLE(en timestamp with time zone, tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, cantidad numeric, motivo text, origen_id uuid)
 language sql
 STABLE
 SET search_path TO ''
AS $$
  with prod as (
    select e.id, e.terminado_en as en, x.producto_id, x.categoria_id, x.formato_id,
           case when e.lote = 'pedido' then least(e.cantidad_hecha, coalesce((e.calculo ->> 'haz')::int, e.cantidad_hecha))
                else e.cantidad_hecha end as cajas
      from public.tarea_elementos e
      cross join lateral motor.producto_hoja(e.producto, e.formato) x
     where e.tipo = 'referencia_produccion' and e.estado = 'hecho' and e.terminado_en > p_desde),
  hecho as (
    select p.en, p.producto_id, p.formato_id, p.cajas, p.id, 'produccion'::text as motivo from prod p
     where p.producto_id is not null and p.formato_id is not null and p.cajas > 0
    union all
    select p.en, v.producto_id, p.formato_id, v.cajas, p.id, 'produccion'
      from prod p join public.produccion_variedades v on v.elemento_id = p.id
     where p.producto_id is null and p.formato_id is not null
    union all
    select e.registrada_en, e.producto_id, e.formato_id, e.cantidad::int, e.id, 'produccion_a_mano'
      from public.entradas_almacen e where e.tipo = 'produccion' and e.registrada_en > p_desde)
  select e.registrada_en, case when e.tipo = 'unidades' then 'cajas' else e.tipo end, e.producto_id, e.formato_id,
         e.materia_prima_id, e.cantidad, 'entrada', e.id
    from public.entradas_almacen e where e.registrada_en > p_desde and e.tipo <> 'produccion'
  union all
  select e.registrada_en, 'materia_prima', null, null, c.materia_prima_id, -c.gramos, 'fabricacion', e.id
    from public.entradas_almacen e join public.entrada_almacen_consumos c on c.entrada_id = e.id
   where e.registrada_en > p_desde
  union all
  select h.en, 'cajas', h.producto_id, h.formato_id, null, h.cajas, h.motivo, h.id from hecho h
  union all
  select h.en, 'granel', h.producto_id, null, null, -(h.cajas * motor.gramos_texto(f.nombre)), h.motivo, h.id
    from hecho h join public.catalogo_formatos f on f.id = h.formato_id
   where motor.gramos_texto(f.nombre) is not null
  union all
  select t.terminada_en, 'cajas', x.producto_id, x.formato_id, null, -e.cantidad_hecha, 'salida', e.id
    from public.tareas t
    join public.tarea_elementos e on e.tarea_id = t.id
    cross join lateral motor.producto_hoja(e.producto, e.formato) x
   where t.estado = 'hecha' and t.terminada_en > p_desde and e.cantidad_hecha > 0
     and x.producto_id is not null and x.formato_id is not null
     and ((t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') and e.tipo = 'caja_bolsa')
          or (t.clave like 'pedido_nacex%' and e.tipo = 'referencia_produccion'))
  union all
  -- T-0026: los atascados que el operario deja en el almacén (sin pedir, o pedidos por una tienda que recibe por envío).
  select a.terminado_en, 'cajas', x.producto_id, x.formato_id, null, a.cantidad, 'atascado', a.id
    from public.atascados a
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and a.terminado_en > p_desde and x.producto_id is not null and x.formato_id is not null
     and (a.pedido_por is null or (select d.tipo from motor.destino_peticion(a.pedido_por) d) = 'envio')
  union all
  -- … y los que salen en el envío a la tienda que los pidió (su petición va en ese envío).
  select t.terminada_en, 'cajas', x.producto_id, x.formato_id, null, -a.cantidad, 'salida', a.id
    from public.atascados a
    join public.peticiones_tienda p on p.id = a.peticion_id
    join public.repartos r on r.id = p.reparto_id
    join public.tareas t on t.id = (r.resultado -> 'tareas' ->> 'bolsas')::uuid
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and t.estado = 'hecha' and t.terminada_en > p_desde and t.terminada_en > a.terminado_en
     and x.producto_id is not null and x.formato_id is not null
$$;

create function pg_temp.distintas(p_desde timestamptz) returns integer language sql as $$
  select count(*)::int from (
    (select * from motor.movimientos_stock_almacen(p_desde) except all select * from pg_temp.antes(p_desde))
    union all
    (select * from pg_temp.antes(p_desde) except all select * from motor.movimientos_stock_almacen(p_desde))) q $$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$ select motor.en_local('2027-02-11', p_hora::time) $$;
create function pg_temp.op() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000001'::uuid $$;
create function pg_temp.fmt() returns uuid language sql as $$
  select f.id from public.catalogo_formatos f join public.catalogo_categorias c on c.id = f.categoria_id
   where c.nombre = 'CBDX' and lower(regexp_replace(f.nombre, '\s', '', 'g')) in ('4g', '4gr') $$;
create function pg_temp.fn() returns text language sql as $$ select nombre from public.catalogo_formatos where id = pg_temp.fmt() $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.tarea(p_clave text, p_en timestamptz) returns uuid language plpgsql as $$
declare v_t uuid;
begin
  perform motor.generar_jornada(pg_temp.op(), motor.fecha_local(p_en));
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, terminada_en, orden)
  select j.id, p_clave, 'evento', 'Prueba67', false, 'hecha', p_en - interval '1 hour', p_en, 997
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = motor.fecha_local(p_en)
  returning id into v_t;
  return v_t;
end; $$;
create function pg_temp.linea(p_tarea uuid, p_tipo text, p_prod text, p_formato text, p_n integer, p_en timestamptz,
                              p_lote text default 'prueba67', p_calculo jsonb default '{}') returns uuid language sql as $$
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad, cantidad_hecha, estado, calculo, terminado_en)
  values (p_tarea, p_tipo, p_lote, p_prod, p_formato, p_n, p_n, 'hecho', p_calculo, p_en) returning id $$;
-- Cajas (o gramos) de un producto por motivo desde las 7:00 del día inventado.
create function pg_temp.suma(p_tipo text, p_prod text, p_motivo text) returns numeric language sql as $$
  select coalesce(sum(m.cantidad), 0) from motor.movimientos_stock_almacen(pg_temp.a('07:00')) m
   where m.tipo = p_tipo and m.producto_id = pg_temp.prod(p_prod) and m.motivo = p_motivo $$;

-- 1. Con los datos que haya (en pruebas, los reales).
do $$
declare m timestamptz; v_dif integer := 0;
begin
  foreach m in array array[now() - interval '10 days', now() - interval '2 days', now(), 'infinity'::timestamptz,
                           (select coalesce(min(c.contado_en), 'infinity') from motor.stock_almacen_contado() c)] loop
    v_dif := v_dif + pg_temp.distintas(m);
  end loop;
  perform pg_temp.comprobar('Con los datos que hay: lo mismo que antes, desde cinco momentos', v_dif = 0, v_dif || ' líneas distintas');
end; $$;

-- 2. Casos inventados.
update public.catalogo_categorias set activa = true where nombre = 'CBDX';
update public.catalogo_formatos set activo = true where id = pg_temp.fmt();
insert into public.catalogo_productos (categoria_id, nombre, estado, orden)
select c.id, x.n, 'venta', 1 from public.catalogo_categorias c, (values ('Prueba67 Amnesia'), ('Prueba67 Kush')) x(n) where c.nombre = 'CBDX';
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo)
values (pg_temp.prod('Prueba67 Amnesia'), pg_temp.fmt(), true), (pg_temp.prod('Prueba67 Kush'), pg_temp.fmt(), true);

do $$
declare
  v_prod uuid := pg_temp.tarea('prueba67_produccion', pg_temp.a('10:00'));
  v_bolsas uuid := pg_temp.tarea('bolsas', pg_temp.a('10:30'));
  v_nacex uuid := pg_temp.tarea('pedido_nacex_prueba67', pg_temp.a('12:00'));
  v_envio uuid := pg_temp.tarea('preparar_envio', pg_temp.a('17:30'));
  v_cat uuid;
begin
  -- Producción: 6, 2 con otra escritura, 5 de un pedido con «haz 3», sin formato, un nombre que no está y una categoría.
  perform pg_temp.linea(v_prod, 'referencia_produccion', 'Prueba67 Amnesia', pg_temp.fn(), 6, pg_temp.a('09:00')),
          pg_temp.linea(v_prod, 'referencia_produccion', ' prueba67 AMNESIA', pg_temp.fn(), 2, pg_temp.a('09:10')),
          pg_temp.linea(v_prod, 'referencia_produccion', 'Prueba67 Kush', pg_temp.fn(), 5, pg_temp.a('09:20'), 'pedido', '{"haz": 3}'),
          pg_temp.linea(v_prod, 'referencia_produccion', 'Prueba67 Kush', '', 1, pg_temp.a('09:30')),
          pg_temp.linea(v_prod, 'referencia_produccion', 'Prueba67 No existe', pg_temp.fn(), 4, pg_temp.a('09:40'));
  v_cat := pg_temp.linea(v_prod, 'referencia_produccion', 'CBDX', pg_temp.fn(), 3, pg_temp.a('09:50'));
  insert into public.produccion_variedades (elemento_id, producto_id, cajas)
  values (v_cat, pg_temp.prod('Prueba67 Amnesia'), 1), (v_cat, pg_temp.prod('Prueba67 Kush'), 2);
  -- Salidas: la misma caja en dos líneas de las bolsas, el pedido de Nacex (que además se produce) y el envío.
  perform pg_temp.linea(v_bolsas, 'caja_bolsa', 'Prueba67 Amnesia', pg_temp.fn(), 4, pg_temp.a('10:20'), 'a'),
          pg_temp.linea(v_bolsas, 'caja_bolsa', 'Prueba67 Amnesia', pg_temp.fn(), 1, pg_temp.a('10:21'), 'b'),
          pg_temp.linea(v_bolsas, 'caja_bolsa', 'Prueba67 No existe', pg_temp.fn(), 9, pg_temp.a('10:22')),
          pg_temp.linea(v_nacex, 'referencia_produccion', 'Prueba67 Kush', pg_temp.fn(), 1, pg_temp.a('11:50')),
          pg_temp.linea(v_envio, 'caja_bolsa', 'Prueba67 Kush', pg_temp.fn(), 2, pg_temp.a('17:20'));

  perform pg_temp.comprobar('Producción: 6 + 2 con otra escritura + 1 de la categoría repartida', pg_temp.suma('cajas', 'Prueba67 Amnesia', 'produccion') = 9,
    pg_temp.suma('cajas', 'Prueba67 Amnesia', 'produccion')::text);
  perform pg_temp.comprobar('De un pedido, solo lo que se hace (3 de 5); más 1 de Nacex y 2 de la categoría repartida',
    pg_temp.suma('cajas', 'Prueba67 Kush', 'produccion') = 6, pg_temp.suma('cajas', 'Prueba67 Kush', 'produccion')::text);
  perform pg_temp.comprobar('La producción resta su granel (4 g por caja)',
    pg_temp.suma('granel', 'Prueba67 Amnesia', 'produccion') = -4 * pg_temp.suma('cajas', 'Prueba67 Amnesia', 'produccion'));
  perform pg_temp.comprobar('Salidas: 4 + 1 de las bolsas; 1 de Nacex + 2 del envío',
    pg_temp.suma('cajas', 'Prueba67 Amnesia', 'salida') = -5 and pg_temp.suma('cajas', 'Prueba67 Kush', 'salida') = -3);
  perform pg_temp.comprobar('Con los casos inventados: lo mismo que antes, desde cuatro momentos',
    pg_temp.distintas(pg_temp.a('07:00')) + pg_temp.distintas(pg_temp.a('09:20')) + pg_temp.distintas(pg_temp.a('10:30'))
      + pg_temp.distintas(pg_temp.a('17:30')) = 0);
end; $$;

-- 3. Cada nombre se busca una sola vez: no depende de cuántas líneas haya desde el último recuento.
do $$
declare v_t uuid := pg_temp.tarea('bolsas', motor.en_local('2027-02-12', '10:30')); v_ini timestamptz; v_ms numeric;
begin
  perform pg_temp.linea(v_t, 'caja_bolsa', 'Prueba67 Amnesia', pg_temp.fn(), 1, motor.en_local('2027-02-12', '10:20'), 'l-' || g)
     from generate_series(1, 5000) g;
  v_ini := clock_timestamp();
  perform pg_temp.comprobar('5.000 cajas más: se restan todas', pg_temp.suma('cajas', 'Prueba67 Amnesia', 'salida') = -5005);
  v_ms := round(extract(epoch from clock_timestamp() - v_ini) * 1000);
  perform pg_temp.comprobar('… en menos de 1 segundo', v_ms < 1000, v_ms || ' ms');
end; $$;

select pg_temp.comprobar('Permisos: las pantallas no la pueden llamar',
  not has_function_privilege('authenticated', 'motor.movimientos_stock_almacen(timestamptz)', 'execute')
  and not has_function_privilege('anon', 'motor.movimientos_stock_almacen(timestamptz)', 'execute'));

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
