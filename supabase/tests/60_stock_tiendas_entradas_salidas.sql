-- Prueba 60 · Lo que entra y sale del stock de las tiendas (T-0026, segunda parte; coordinador, 23/12/2026). Con ventas
-- en la tablet en Basauri, Bilbao y Donosti (jueves 11/02/2027): la bolsa del reparto entra en el stock al apuntar la
-- reposición (lo enviado − lo que falta), y la caja que trae de otra tienda (R1e) sale de esa tienda; lo de camino,
-- hasta la reposición; «Retirar producto» (motivos, errores, reintento); los atascados entregados (a otra tienda del
-- reparto, al almacén y a una tienda por envío, que sale del almacén con el envío y entra al confirmarlo); sin ventas
-- en la tablet, nada cambia; permisos. Cuentas, nombres y productos inventados (@osasun.invalid, «Prueba60 …»).
-- Transacción deshecha al final.
begin;

-- Aísla la prueba de las cuentas y nombres reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.bilbao@osasun.invalid", "nombre": "Bilbao", "rol": "tienda", "centro": "BILBAO"},
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"},
  {"correo": "tienda.portu@osasun.invalid", "nombre": "Portugalete", "rol": "tienda", "centro": "PORTU"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b060-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b060-000000000002', 'tienda.bilbao@osasun.invalid'),
               ('00000000-0000-4000-b060-000000000003', 'tienda.renteria@osasun.invalid'),
               ('00000000-0000-4000-b060-000000000004', 'tienda.portu@osasun.invalid')) x(id, correo);

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create temp table _v (clave text primary key, id uuid) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.codigo(j jsonb) returns text language sql as $$ select j #>> '{error,codigo}' $$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$ select motor.en_local('2027-02-11'::date, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$ select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.bas() returns uuid language sql as $$ select '00000000-0000-4000-b060-000000000001'::uuid $$;
create function pg_temp.bil() returns uuid language sql as $$ select '00000000-0000-4000-b060-000000000002'::uuid $$;
create function pg_temp.ren() returns uuid language sql as $$ select '00000000-0000-4000-b060-000000000003'::uuid $$;
create function pg_temp.por() returns uuid language sql as $$ select '00000000-0000-4000-b060-000000000004'::uuid $$;
create function pg_temp.op() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000001'::uuid $$;
create function pg_temp.cat(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_categorias where nombre = p_nombre $$;
create function pg_temp.fmt() returns uuid language sql as $$
  select f.id from public.catalogo_formatos f
   where f.categoria_id = pg_temp.cat('CBDX') and lower(regexp_replace(f.nombre, '\s', '', 'g')) in ('2g', '2gr') $$;
-- El nombre del formato («2g» en local, «2 gr» en pruebas).
create function pg_temp.fn() returns text language sql as $$ select nombre from public.catalogo_formatos where id = pg_temp.fmt() $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.v(p_clave text) returns uuid language sql as $$ select id from _v where clave = p_clave $$;
create function pg_temp.stock(p_centro text, p_prod text) returns integer language sql as $$
  select motor.stock_tienda(pg_temp.d(p_centro), pg_temp.prod(p_prod), pg_temp.fmt()) $$;
create function pg_temp.camino(p_centro text, p_prod text, p_ahora timestamptz) returns integer language sql as $$
  select coalesce(sum(x.cajas), 0)::int from motor.en_camino_tiendas(p_ahora) x
   where x.centro_id = pg_temp.d(p_centro) and x.producto_id = pg_temp.prod(p_prod) and x.formato_id = pg_temp.fmt() $$;
-- Lo movido en el almacén por un atascado.
create function pg_temp.almacen(p_atascado uuid) returns text language sql as $$
  select coalesce(string_agg(m.motivo || ' ' || m.cantidad::int, ', ' order by m.en), '')
    from motor.movimientos_stock_almacen('-infinity') m where m.origen_id = p_atascado $$;
-- Un reparto o envío con su tarea de bolsas hecha.
create function pg_temp.reparto(p_tipo text, p_clave text, p_terminada timestamptz) returns uuid language plpgsql as $$
declare v_t uuid; v_r uuid;
begin
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, terminada_en, orden)
  select j.id, p_clave, 'evento', 'Prueba60 ' || p_clave, false, 'hecha', p_terminada - interval '1 hour', p_terminada, 997
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = motor.fecha_local(p_terminada)
  returning id into v_t;
  insert into public.repartos (jornada_id, tipo, texto_original, huella, estado, resultado)
  select t.jornada_id, p_tipo, 'Prueba60', 'prueba60-' || p_clave, 'aceptado', jsonb_build_object('tareas', jsonb_build_object('bolsas', t.id))
    from public.tareas t where t.id = v_t
  returning id into v_r;
  return v_r;
end; $$;
-- La recogida del operario (la incidencia «Recoge… y llévalo…»).
create function pg_temp.recogida() returns uuid language sql as $$
  insert into public.incidencias (jornada_id, persona_id, descripcion, iniciada_en, id_cliente, opcion, quien, estado, creada_por)
  select j.id, j.persona_id, 'Recoge Prueba60', motor.en_local('2027-02-11', '12:30'), gen_random_uuid(), 'recogida_atascado',
         'operario', 'abierta', j.persona_id
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = '2027-02-11'
  returning id $$;
create function pg_temp.bolsas(p_reparto uuid) returns uuid language sql as $$
  select (resultado -> 'tareas' ->> 'bolsas')::uuid from public.repartos where id = p_reparto $$;

-- Personas, el formato con precio y productos inventados; ventas en la tablet en Basauri, Bilbao y Donosti.
insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c060-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null),
  ('00000000-0000-4000-c060-000000000002', pg_temp.d('BILBAO'), 'Leire Prueba', 'siempre', null),
  ('00000000-0000-4000-c060-000000000003', pg_temp.d('RENTERIA'), 'Nerea Prueba', 'siempre', null),
  ('00000000-0000-4000-c060-000000000004', pg_temp.d('PORTU'), 'Iker Prueba', 'siempre', null);
update public.catalogo_categorias set activa = true where nombre = 'CBDX';
update public.catalogo_formatos set activo = true, precio = 13 where id = pg_temp.fmt();
insert into public.catalogo_productos (categoria_id, nombre, estado, orden) values
  (pg_temp.cat('CBDX'), 'Prueba60 Amnesia', 'venta', 1), (pg_temp.cat('CBDX'), 'Prueba60 Kush', 'venta', 2);
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo) values
  (pg_temp.prod('Prueba60 Amnesia'), pg_temp.fmt(), true), (pg_temp.prod('Prueba60 Kush'), pg_temp.fmt(), true);
update public.configuracion set valor = 'false' where clave = 'ventas_tienda_activa';
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa'
   and centro_id in (pg_temp.d('BASAURI'), pg_temp.d('BILBAO'), pg_temp.d('DONOSTI'));
-- Stock de partida (contado el miércoles): Bilbao, 2 Amnesia; Basauri, 2 Kush.
insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en)
values (pg_temp.d('BILBAO'), '2027-02-10', pg_temp.prod('Prueba60 Amnesia'), pg_temp.fmt(), 2, 'recuento', motor.en_local('2027-02-10', '20:00')),
       (pg_temp.d('BASAURI'), '2027-02-10', pg_temp.prod('Prueba60 Kush'), pg_temp.fmt(), 2, 'recuento', motor.en_local('2027-02-10', '20:00'));

-- ---------------------------------------------------------------------------
-- 1. La bolsa del reparto
-- ---------------------------------------------------------------------------
do $$
declare
  v_rep uuid;
  v_t uuid;
  v_rep_tienda uuid;
  v_r jsonb;
begin
  perform motor.generar_jornada(pg_temp.op(), '2027-02-11');
  -- La bolsa de Basauri: 3 Amnesia del almacén y 1 de Bilbao («Avisa a Bilbao…», R1e); la de Portugalete, 1 Amnesia.
  v_rep := pg_temp.reparto('reparto', 'bolsas', pg_temp.a('10:30'));
  insert into _v values ('reparto', v_rep);
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, destino_id, cantidad, cantidad_hecha, estado, calculo)
  values (pg_temp.bolsas(v_rep), 'caja_bolsa', 'reparto', 'Prueba60 Amnesia', pg_temp.fn(), pg_temp.d('BASAURI'), 3, 3, 'hecho', '{}'),
         (pg_temp.bolsas(v_rep), 'llamada', 'reparto', 'Avisa a Bilbao para que prepare 1 Prueba60 Amnesia', '', pg_temp.d('BASAURI'),
          1, 1, 'hecho', jsonb_build_object('origen_id', pg_temp.d('BILBAO'), 'producto', 'Prueba60 Amnesia', 'formato', pg_temp.fn(),
                                            'cantidad', 1)),
         (pg_temp.bolsas(v_rep), 'caja_bolsa', 'reparto', 'Prueba60 Amnesia', pg_temp.fn(), pg_temp.d('PORTU'), 1, 1, 'hecho', '{}');
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en)
  values (pg_temp.d('BASAURI'), '2027-02-11', v_rep, pg_temp.a('10:45')), (pg_temp.d('PORTU'), '2027-02-11', v_rep, pg_temp.a('10:45'));
  perform pg_temp.comprobar('De camino a Basauri (ventas en la tablet) las 3 del almacén, también por la tarde',
    pg_temp.camino('BASAURI', 'Prueba60 Amnesia', pg_temp.a('11:00')) = 3
    and pg_temp.camino('BASAURI', 'Prueba60 Amnesia', pg_temp.a('23:45')) = 3);

  -- Basauri apunta la reposición: falta 1 Amnesia (llegan 3 de 4).
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), '00000000-0000-4000-c060-000000000001', pg_temp.a('11:00'));
  v_t := (select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
           where j.persona_id = pg_temp.bas() and j.fecha = '2027-02-11' limit 1);
  v_rep_tienda := motor.crear_reposicion(v_t, pg_temp.a('11:10'));
  v_r := motor.apuntar_reposicion_de(pg_temp.bas(), v_rep_tienda,
                                     jsonb_build_array(jsonb_build_object('clave', 'producto:Prueba60 Amnesia|' || pg_temp.fn(), 'cantidad', 1)),
                                     null, pg_temp.a('11:30'));
  perform pg_temp.comprobar('Reposición con «Falta algo»: entran en Basauri las 3 que han llegado (movimiento «reparto»)',
    not v_r ? 'error' and pg_temp.stock('BASAURI', 'Prueba60 Amnesia') = 3
    and (select count(*) = 1 and sum(cantidad) = 3 from public.movimientos_stock_tienda
          where motivo = 'reparto' and centro_id = pg_temp.d('BASAURI')), v_r::text);
  perform pg_temp.comprobar('La caja de Bilbao (R1e) sale de Bilbao: 2 → 1 (movimiento «traspaso»)',
    pg_temp.stock('BILBAO', 'Prueba60 Amnesia') = 1
    and (select count(*) = 1 and sum(cantidad) = -1 from public.movimientos_stock_tienda where motivo = 'traspaso'));
  perform pg_temp.comprobar('Apuntada la reposición, ya no va de camino',
    pg_temp.camino('BASAURI', 'Prueba60 Amnesia', pg_temp.a('11:29')) = 3
    and pg_temp.camino('BASAURI', 'Prueba60 Amnesia', pg_temp.a('11:30')) = 0);
  perform motor.recibir_envio_stock((select id from public.bolsas_tienda where reparto_id = v_rep and centro_id = pg_temp.d('BASAURI')),
                                    pg_temp.a('11:40'), null, null);
  perform pg_temp.comprobar('Otra vez: no suma ni resta dos veces',
    pg_temp.stock('BASAURI', 'Prueba60 Amnesia') = 3 and pg_temp.stock('BILBAO', 'Prueba60 Amnesia') = 1);

  -- Portugalete, sin ventas en la tablet: como hasta ahora.
  perform motor.recibir_envio_stock((select id from public.bolsas_tienda where reparto_id = v_rep and centro_id = pg_temp.d('PORTU')),
                                    pg_temp.a('11:40'), null, null);
  perform pg_temp.comprobar('Sin ventas en la tablet (Portugalete): ningún movimiento; de camino, hasta las 23:30 como siempre',
    not exists (select 1 from public.movimientos_stock_tienda where centro_id = pg_temp.d('PORTU'))
    and pg_temp.camino('PORTU', 'Prueba60 Amnesia', pg_temp.a('23:00')) = 1
    and pg_temp.camino('PORTU', 'Prueba60 Amnesia', pg_temp.a('23:45')) = 0);
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. «Retirar producto»
-- ---------------------------------------------------------------------------
do $$
declare
  v_id uuid := gen_random_uuid();
  v_r jsonb;
begin
  v_r := motor.retirar_producto_de(pg_temp.bas(), v_id, pg_temp.prod('Prueba60 Amnesia'), pg_temp.fmt(), 1, 'mal_estado', null, pg_temp.a('12:00'));
  perform pg_temp.comprobar('Mal estado o devolución: resta del stock (3 → 2) y sale en la lista de hoy',
    not v_r ? 'error' and pg_temp.stock('BASAURI', 'Prueba60 Amnesia') = 2
    and jsonb_array_length(v_r -> 'retiradas') = 1
    and v_r -> 'retiradas' -> 0 @> jsonb_build_object('cantidad', 1, 'motivo', 'mal_estado', 'nombre', 'Ane Prueba', 'a_las', '12:00',
                                                      'texto', 'Prueba60 Amnesia ' || pg_temp.fn())
    and (v_r ->> 'ya_guardada')::boolean = false, v_r::text);
  v_r := motor.retirar_producto_de(pg_temp.bas(), v_id, pg_temp.prod('Prueba60 Amnesia'), pg_temp.fmt(), 1, 'mal_estado', null, pg_temp.a('12:01'));
  perform pg_temp.comprobar('Reintento con el mismo id_cliente: lo mismo, sin restar otra vez',
    (v_r ->> 'ya_guardada')::boolean and pg_temp.stock('BASAURI', 'Prueba60 Amnesia') = 2, v_r::text);
  v_r := motor.retirar_producto_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba60 Kush'), pg_temp.fmt(), 1, 'otros', 'roto', pg_temp.a('12:05'));
  perform pg_temp.comprobar('«Otros» sin motivo escrito (o muy corto): MOTIVO_OBLIGATORIO', pg_temp.codigo(v_r) = 'MOTIVO_OBLIGATORIO', v_r::text);
  v_r := motor.retirar_producto_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba60 Kush'), pg_temp.fmt(), 1, 'otros',
                                   'Se lo lleva el comercial de muestra', pg_temp.a('12:06'));
  perform pg_temp.comprobar('«Otros» con motivo: resta (Kush 2 → 1) y guarda el motivo',
    not v_r ? 'error' and pg_temp.stock('BASAURI', 'Prueba60 Kush') = 1
    and v_r -> 'retiradas' -> 1 ->> 'motivo_texto' = 'Se lo lleva el comercial de muestra', v_r::text);
  v_r := motor.retirar_producto_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba60 Kush'), pg_temp.fmt(), 1, 'administracion', null, pg_temp.a('12:07'));
  perform pg_temp.comprobar('Por orden de Administración: resta (Kush 1 → 0), sin motivo escrito',
    not v_r ? 'error' and pg_temp.stock('BASAURI', 'Prueba60 Kush') = 0
    and (select count(*) = 3 from public.retiradas_tienda where centro_id = pg_temp.d('BASAURI'))
    and (select count(*) = 3 from public.movimientos_stock_tienda where motivo = 'retirada' and retirada_id is not null), v_r::text);
  perform pg_temp.comprobar('Errores: motivo que no existe, 0 cajas, producto sin ese formato',
    pg_temp.codigo(motor.retirar_producto_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba60 Kush'), pg_temp.fmt(), 1, 'perdido', null, pg_temp.a('12:08'))) = 'DATOS_NO_VALIDOS'
    and pg_temp.codigo(motor.retirar_producto_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba60 Kush'), pg_temp.fmt(), 0, 'mal_estado', null, pg_temp.a('12:08'))) = 'DATOS_NO_VALIDOS'
    and pg_temp.codigo(motor.retirar_producto_de(pg_temp.bas(), gen_random_uuid(), pg_temp.prod('Prueba60 Kush'), gen_random_uuid(), 1, 'mal_estado', null, pg_temp.a('12:08'))) = 'DATOS_NO_VALIDOS');
  v_r := motor.retirar_producto_de(pg_temp.por(), gen_random_uuid(), pg_temp.prod('Prueba60 Amnesia'), pg_temp.fmt(), 1, 'mal_estado', null, pg_temp.a('12:10'));
  perform pg_temp.comprobar('Sin ventas en la tablet (Portugalete): NO_AUTORIZADO, nada se resta',
    pg_temp.codigo(v_r) = 'NO_AUTORIZADO' and not exists (select 1 from public.retiradas_tienda where centro_id = pg_temp.d('PORTU')), v_r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Atascados entregados
-- ---------------------------------------------------------------------------
-- Basauri tiene 2 Amnesia; tres atascados de 1 caja: a Bilbao (reparto, directo), al almacén (nadie lo pide) y a Donosti
-- (que recibe por envío: va al almacén y sale en el envío a Gipuzkoa).
do $$
declare
  v_bil uuid;
  v_alm uuid;
  v_don uuid;
  v_env uuid;
  v_bolsa uuid;
  v_r jsonb;
begin
  insert into public.atascados (centro_id, fecha, producto, formato, cantidad, estado, pedido_por, recogida_id)
  values (pg_temp.d('BASAURI'), '2027-02-04', 'Prueba60 Amnesia', pg_temp.fn(), 1, 'por_recoger', pg_temp.d('BILBAO'), pg_temp.recogida())
  returning id into v_bil;
  insert into public.atascados (centro_id, fecha, producto, formato, cantidad, estado, pedido_por, recogida_id)
  values (pg_temp.d('BASAURI'), '2027-02-04', 'Prueba60 Amnesia', pg_temp.fn(), 1, 'por_recoger', null, pg_temp.recogida())
  returning id into v_alm;
  insert into public.atascados (centro_id, fecha, producto, formato, cantidad, estado, pedido_por, recogida_id)
  values (pg_temp.d('BILBAO'), '2027-02-04', 'Prueba60 Amnesia', pg_temp.fn(), 1, 'por_recoger', pg_temp.d('DONOSTI'), pg_temp.recogida())
  returning id into v_don;

  perform motor.atascado_entregado((select recogida_id from public.atascados where id = v_bil), pg_temp.op(), pg_temp.a('13:00'));
  -- T-0043: va de camino hasta que Bilbao la recibe (antes sumaba al recogerla).
  perform pg_temp.comprobar('A otra tienda del reparto: resta en Basauri (2 → 1) y va de camino a Bilbao',
    pg_temp.stock('BASAURI', 'Prueba60 Amnesia') = 1 and pg_temp.stock('BILBAO', 'Prueba60 Amnesia') = 1
    and pg_temp.camino('BILBAO', 'Prueba60 Amnesia', pg_temp.a('13:00')) = 1 and pg_temp.almacen(v_bil) = '');
  perform motor.atascado_recibido(v_bil, null, null, pg_temp.a('13:03'));
  perform pg_temp.comprobar('Bilbao la recibe: suma en su stock (1 → 2)',
    pg_temp.stock('BILBAO', 'Prueba60 Amnesia') = 2 and pg_temp.camino('BILBAO', 'Prueba60 Amnesia', pg_temp.a('13:03')) = 0);
  perform motor.atascado_stock(v_bil, pg_temp.a('13:05'));
  perform motor.atascado_recibido(v_bil, null, null, pg_temp.a('13:05'));
  perform pg_temp.comprobar('Otra vez: no se mueve dos veces',
    pg_temp.stock('BASAURI', 'Prueba60 Amnesia') = 1 and pg_temp.stock('BILBAO', 'Prueba60 Amnesia') = 2);

  perform motor.atascado_entregado((select recogida_id from public.atascados where id = v_alm), pg_temp.op(), pg_temp.a('13:10'));
  perform pg_temp.comprobar('Al almacén: resta en Basauri (1 → 0) y suma en el almacén',
    pg_temp.stock('BASAURI', 'Prueba60 Amnesia') = 0 and pg_temp.almacen(v_alm) = 'atascado 1', pg_temp.almacen(v_alm));

  -- A Donosti (por envío): al entregarlo, al almacén y la petición para el envío.
  perform motor.atascado_entregado((select recogida_id from public.atascados where id = v_don), pg_temp.op(), pg_temp.a('13:20'));
  perform pg_temp.comprobar('Pedido por Donosti (envío): resta en Bilbao (2 → 1) y queda en el almacén con su petición',
    pg_temp.stock('BILBAO', 'Prueba60 Amnesia') = 1 and pg_temp.almacen(v_don) = 'atascado 1'
    and (select peticion_id is not null from public.atascados where id = v_don)
    and pg_temp.stock('DONOSTI', 'Prueba60 Amnesia') = 0, pg_temp.almacen(v_don));
  -- El envío a Gipuzkoa lleva la petición; sale a las 18:00 y Rentería lo confirma mañana.
  v_env := pg_temp.reparto('envio', 'preparar_envio', pg_temp.a('18:00'));
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, destino_id, cantidad, cantidad_hecha, estado)
  select pg_temp.bolsas(v_env), 'peticion', 'envio', p.texto, '', pg_temp.d('GIPUZKOA'), 1, 1, 'hecho'
    from public.peticiones_tienda p join public.atascados a on a.peticion_id = p.id where a.id = v_don;
  update public.peticiones_tienda set estado = 'atendida', reparto_id = v_env, atendida_en = pg_temp.a('17:00')
   where id = (select peticion_id from public.atascados where id = v_don);
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en)
  values (pg_temp.d('RENTERIA'), '2027-02-11', v_env, pg_temp.a('18:00'))
  returning id into v_bolsa;
  perform pg_temp.comprobar('Con el envío, sale del almacén', pg_temp.almacen(v_don) = 'atascado 1, salida -1', pg_temp.almacen(v_don));
  update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('RENTERIA');
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), '00000000-0000-4000-c060-000000000003', motor.en_local('2027-02-12', '11:00'));
  v_r := motor.confirmar_envio_de(pg_temp.ren(), v_bolsa, null, null, motor.en_local('2027-02-12', '11:30'), null, null);
  perform pg_temp.comprobar('Rentería confirma el envío («Todo bien»): el atascado entra en Donosti (stock de Gipuzkoa)',
    not v_r ? 'error' and pg_temp.stock('DONOSTI', 'Prueba60 Amnesia') = 1
    and (select count(*) = 1 from public.movimientos_stock_tienda
          where atascado_id = v_don and cantidad = 1 and centro_id = pg_temp.d('DONOSTI')), v_r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Permisos
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.comprobar('«Retirar producto» es para la tablet (con sesión); las ayudas nuevas, no',
    has_function_privilege('authenticated', 'public.retirar_producto(uuid, uuid, uuid, integer, text, text)', 'execute')
    and not has_function_privilege('anon', 'public.retirar_producto(uuid, uuid, uuid, integer, text, text)', 'execute')
    and not has_function_privilege('authenticated', 'motor.retirar_producto_de(uuid, uuid, uuid, uuid, integer, text, text, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.atascado_stock(uuid, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.recibir_envio_stock(uuid, timestamptz, uuid, text)', 'execute'));
end;
$$;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-b060-000000000001", "role": "authenticated"}', true);
do $$
declare v_r jsonb := public.retirar_producto(gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), 1, 'mal_estado');
begin
  perform pg_temp.comprobar('Desde la tablet: llega a la función (producto que no existe → DATOS_NO_VALIDOS); la tienda no lee las retiradas',
    pg_temp.codigo(v_r) = 'DATOS_NO_VALIDOS' and not exists (select 1 from public.retiradas_tienda), v_r::text);
end;
$$;
reset role;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
