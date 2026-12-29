-- Prueba 62 · «Lo que va de camino a las tiendas», rápido (urgencia del 29/12/2026). La función nueva da lo mismo que la
-- de antes (T-0026, copiada aquí como pg_temp.antes) en todos los casos: tienda con y sin ventas en la tablet, con y sin
-- recuento, bolsa recibida, envío a un destino, dos bolsas con la misma caja, pedidos de cliente, nombres que no están en
-- el catálogo y bolsas de más de 7 días; también con los datos que haya. Y busca cada nombre una sola vez.
-- Datos inventados («Prueba62 …», febrero de 2027). Transacción deshecha al final.
begin;
set local statement_timeout = '110s';

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;

-- La función de antes, tal cual (20261223100012_stock_tiendas_entradas_salidas).
create function pg_temp.antes(p_ahora timestamptz)
returns table (centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
language sql stable set search_path = '' as $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma; la bolsa del reparto a una tienda
  -- con ventas en la tablet, hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho (lo recibido pasa
  -- a su stock); a las demás, como hasta ahora; sin los pedidos de cliente.
  select motor.unidad_stock(e.destino_id), x.producto_id, x.formato_id, sum(e.cantidad_hecha)::int
    from public.tareas t
    join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa' and e.cantidad_hecha > 0
                                 and coalesce(e.lote, '') not like 'pedido:%'
    join public.centros_trabajo c on c.id = e.destino_id and c.tipo in ('tienda', 'destino')
    cross join lateral motor.producto_hoja(e.producto, e.formato) x
    left join lateral (
      select max(l.fijada_en) as en
        from public.recuento_tienda_lineas l join public.recuentos_tienda r on r.id = l.recuento_id
       where r.centro_id = e.destino_id and l.producto_id = x.producto_id and l.formato_id = x.formato_id
         and l.fijada_en <= p_ahora) u on true
    left join lateral (
      select min(b.reposicion_en) as en
        from public.repartos rp join public.bolsas_tienda b on b.reparto_id = rp.id
       where (rp.resultado -> 'tareas' ->> 'bolsas')::uuid = t.id
         and coalesce(motor.destino_envio(b.centro_id), b.centro_id) = e.destino_id) rc on true
   where t.estado = 'hecha' and t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes')
     and t.terminada_en <= p_ahora and x.producto_id is not null and x.formato_id is not null
     and case when t.clave <> 'bolsas'
              then (rc.en is null or rc.en > p_ahora) and t.terminada_en > p_ahora - interval '7 days'
              when motor.ventas_activas(e.destino_id)
              then (rc.en is null or rc.en > p_ahora) and (u.en is null or t.terminada_en > u.en)
                   and t.terminada_en > p_ahora - interval '7 days'
              when u.en is not null then t.terminada_en > u.en
              else p_ahora <= motor.en_local(motor.fecha_local(t.terminada_en),
                                             motor.config_hora('en_camino_reparto_hasta', '23:30'))
                   and t.terminada_en > p_ahora - interval '1 day' end
   group by 1, 2, 3
$$;

create function pg_temp.a(p_dia date, p_hora text) returns timestamptz language sql as $$ select motor.en_local(p_dia, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$ select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.op() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000001'::uuid $$;
create function pg_temp.fmt() returns uuid language sql as $$
  select f.id from public.catalogo_formatos f join public.catalogo_categorias c on c.id = f.categoria_id
   where c.nombre = 'CBDX' and lower(regexp_replace(f.nombre, '\s', '', 'g')) in ('2g', '2gr') $$;
create function pg_temp.fn() returns text language sql as $$ select nombre from public.catalogo_formatos where id = pg_temp.fmt() $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.camino(p_centro text, p_prod text, p_ahora timestamptz) returns integer language sql as $$
  select coalesce(sum(x.cajas), 0)::int from motor.en_camino_tiendas(p_ahora) x
   where x.centro_id = pg_temp.d(p_centro) and x.producto_id = pg_temp.prod(p_prod) and x.formato_id = pg_temp.fmt() $$;
-- Líneas en las que las dos versiones no dan lo mismo.
create function pg_temp.distintas(p_ahora timestamptz) returns integer language sql as $$
  select count(*)::int from (
    (select * from motor.en_camino_tiendas(p_ahora) except all select * from pg_temp.antes(p_ahora))
    union all
    (select * from pg_temp.antes(p_ahora) except all select * from motor.en_camino_tiendas(p_ahora))) q $$;
-- Una tarea de bolsas (o envío) hecha, con su reparto.
create function pg_temp.salida(p_clave text, p_en timestamptz) returns uuid language plpgsql as $$
declare v_t uuid;
begin
  perform motor.generar_jornada(pg_temp.op(), motor.fecha_local(p_en));
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, terminada_en, orden)
  select j.id, p_clave, 'evento', 'Prueba62', false, 'hecha', p_en - interval '1 hour', p_en, 997
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = motor.fecha_local(p_en)
  returning id into v_t;
  insert into public.repartos (jornada_id, tipo, texto_original, huella, estado, resultado)
  select t.jornada_id, case when p_clave = 'bolsas' then 'reparto' else 'envio' end, 'Prueba62', 'prueba62-' || v_t, 'aceptado',
         jsonb_build_object('tareas', jsonb_build_object('bolsas', v_t))
    from public.tareas t where t.id = v_t and p_clave in ('bolsas', 'preparar_envio');
  return v_t;
end; $$;
create function pg_temp.caja(p_tarea uuid, p_centro text, p_prod text, p_n integer, p_lote text default 'reparto') returns void language sql as $$
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, destino_id, cantidad, cantidad_hecha, estado, calculo)
  values (p_tarea, 'caja_bolsa', p_lote, p_prod, pg_temp.fn(), pg_temp.d(p_centro), p_n, p_n, 'hecho', '{}') $$;
-- Un recuento de la tienda con esa línea fijada.
create function pg_temp.recuento(p_centro text, p_prod text, p_en timestamptz) returns void language plpgsql as $$
declare v_t uuid; v_r uuid;
begin
  v_t := pg_temp.salida('prueba62_recuento', p_en);
  insert into public.recuentos_tienda (centro_id, fecha, tarea_id, estado, vuelta1_en, cerrado_en)
  values (pg_temp.d(p_centro), motor.fecha_local(p_en), v_t, 'cerrado', p_en, p_en) returning id into v_r;
  insert into public.recuento_tienda_lineas (recuento_id, producto_id, formato_id, contadas1, esperadas1, diferencia, fijada_en)
  values (v_r, pg_temp.prod(p_prod), pg_temp.fmt(), 1, 1, 0, p_en);
end; $$;

-- 1. Con los datos que haya (en pruebas, los reales).
do $$
declare m timestamptz; v_dif integer := 0;
begin
  foreach m in array array[now(), now() - interval '15 hours', now() - interval '20 hours'] loop
    v_dif := v_dif + pg_temp.distintas(m);
  end loop;
  perform pg_temp.comprobar('Con los datos que hay: lo mismo que antes, ahora y en otros dos momentos', v_dif = 0, v_dif || ' líneas distintas');
end; $$;

-- 2. Casos inventados.
update public.catalogo_categorias set activa = true where nombre = 'CBDX';
update public.catalogo_formatos set activo = true where id = pg_temp.fmt();
insert into public.catalogo_productos (categoria_id, nombre, estado, orden)
select c.id, x.n, 'venta', 1 from public.catalogo_categorias c, (values ('Prueba62 Amnesia'), ('Prueba62 Kush')) x(n) where c.nombre = 'CBDX';
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo)
values (pg_temp.prod('Prueba62 Amnesia'), pg_temp.fmt(), true), (pg_temp.prod('Prueba62 Kush'), pg_temp.fmt(), true);
update public.configuracion set valor = 'false' where clave = 'ventas_tienda_activa';
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id in (pg_temp.d('BASAURI'), pg_temp.d('BILBAO'));

do $$
declare
  v_vieja uuid := pg_temp.salida('bolsas', pg_temp.a('2027-02-01', '10:30'));
  v_hoy uuid := pg_temp.salida('bolsas', pg_temp.a('2027-02-11', '10:30'));
  v_envio uuid := pg_temp.salida('preparar_envio', pg_temp.a('2027-02-11', '17:30'));
  m timestamptz;
  v_dif text := '';
begin
  -- Hace 10 días: a Basauri (ventas), a Portugalete (sin ventas, con recuento) y a Algorta (sin ventas ni recuento).
  perform pg_temp.caja(v_vieja, 'BASAURI', 'Prueba62 Amnesia', 9), pg_temp.caja(v_vieja, 'PORTU', 'Prueba62 Amnesia', 4),
          pg_temp.caja(v_vieja, 'ALGORTA', 'Prueba62 Amnesia', 6);
  perform pg_temp.recuento('PORTU', 'Prueba62 Amnesia', pg_temp.a('2027-01-29', '20:00'));
  -- Hoy: Basauri, la misma caja en dos líneas, un pedido de cliente y un nombre que no está; Bilbao, ya recibida.
  perform pg_temp.caja(v_hoy, 'BASAURI', 'Prueba62 Amnesia', 2), pg_temp.caja(v_hoy, 'BASAURI', ' prueba62 AMNESIA', 1),
          pg_temp.caja(v_hoy, 'BASAURI', 'Prueba62 Amnesia', 5, 'pedido:x'), pg_temp.caja(v_hoy, 'BASAURI', 'Prueba62 No existe', 3),
          pg_temp.caja(v_hoy, 'BASAURI', 'Prueba62 Kush', 2), pg_temp.caja(v_hoy, 'BILBAO', 'Prueba62 Kush', 3),
          pg_temp.caja(v_hoy, 'PORTU', 'Prueba62 Amnesia', 1), pg_temp.caja(v_hoy, 'ALGORTA', 'Prueba62 Amnesia', 1);
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en, reposicion_en)
  select pg_temp.d('BILBAO'), '2027-02-11', r.id, pg_temp.a('2027-02-11', '10:45'), pg_temp.a('2027-02-11', '12:00')
    from public.repartos r where r.huella = 'prueba62-' || v_hoy;
  perform pg_temp.recuento('BASAURI', 'Prueba62 Kush', pg_temp.a('2027-02-11', '20:00'));
  perform pg_temp.caja(v_envio, 'GIPUZKOA', 'Prueba62 Amnesia', 7);

  perform pg_temp.comprobar('Basauri (ventas en la tablet): 2 + 1 de hoy; ni la de hace 10 días, ni el pedido de cliente',
    pg_temp.camino('BASAURI', 'Prueba62 Amnesia', pg_temp.a('2027-02-11', '21:00')) = 3);
  perform pg_temp.comprobar('Basauri recuenta el Kush a las 20:00: deja de ir de camino',
    pg_temp.camino('BASAURI', 'Prueba62 Kush', pg_temp.a('2027-02-11', '19:59')) = 2
    and pg_temp.camino('BASAURI', 'Prueba62 Kush', pg_temp.a('2027-02-11', '20:00')) = 0);
  perform pg_temp.comprobar('Bilbao apunta la reposición a las 12:00: deja de ir de camino',
    pg_temp.camino('BILBAO', 'Prueba62 Kush', pg_temp.a('2027-02-11', '11:59')) = 3
    and pg_temp.camino('BILBAO', 'Prueba62 Kush', pg_temp.a('2027-02-11', '12:00')) = 0);
  perform pg_temp.comprobar('Portugalete (sin ventas, con recuento): desde su recuento, también la de hace 10 días (4 + 1)',
    pg_temp.camino('PORTU', 'Prueba62 Amnesia', pg_temp.a('2027-02-11', '21:00')) = 5);
  perform pg_temp.comprobar('Algorta (sin ventas ni recuento): solo la de hoy, hasta las 23:30',
    pg_temp.camino('ALGORTA', 'Prueba62 Amnesia', pg_temp.a('2027-02-11', '21:00')) = 1
    and pg_temp.camino('ALGORTA', 'Prueba62 Amnesia', pg_temp.a('2027-02-11', '23:45')) = 0);
  perform pg_temp.comprobar('El envío a Gipuzkoa: 7 días como mucho',
    pg_temp.camino('GIPUZKOA', 'Prueba62 Amnesia', pg_temp.a('2027-02-18', '17:00')) = 7
    and pg_temp.camino('GIPUZKOA', 'Prueba62 Amnesia', pg_temp.a('2027-02-18', '18:00')) = 0);

  foreach m in array array[pg_temp.a('2027-02-01', '11:00'), pg_temp.a('2027-02-09', '11:00'), pg_temp.a('2027-02-11', '11:00'),
                           pg_temp.a('2027-02-11', '12:30'), pg_temp.a('2027-02-11', '21:00'), pg_temp.a('2027-02-11', '23:45'),
                           pg_temp.a('2027-02-18', '17:00')] loop
    if pg_temp.distintas(m) > 0 then v_dif := v_dif || m || ' '; end if;
  end loop;
  perform pg_temp.comprobar('En siete momentos: exactamente lo mismo que la función de antes', v_dif = '', v_dif);
end; $$;

-- 3. Cada nombre se busca una sola vez: no depende de cuántas bolsas haya en el histórico.
do $$
declare v_t uuid := pg_temp.salida('bolsas', pg_temp.a('2027-02-10', '10:30')); v_ini timestamptz; v_ms numeric;
begin
  perform pg_temp.caja(v_t, 'BASAURI', 'Prueba62 Amnesia', 1, 'reparto-' || g) from generate_series(1, 5000) g;
  v_ini := clock_timestamp();
  perform pg_temp.comprobar('5.000 cajas más: se suman todas', pg_temp.camino('BASAURI', 'Prueba62 Amnesia', pg_temp.a('2027-02-11', '21:00')) = 5003);
  v_ms := round(extract(epoch from clock_timestamp() - v_ini) * 1000);
  perform pg_temp.comprobar('… en menos de 2 segundos', v_ms < 2000, v_ms || ' ms');
end; $$;

select pg_temp.comprobar('Permisos: las pantallas no la pueden llamar',
  not has_function_privilege('authenticated', 'motor.en_camino_tiendas(timestamptz)', 'execute')
  and not has_function_privilege('anon', 'motor.en_camino_tiendas(timestamptz)', 'execute'));

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
