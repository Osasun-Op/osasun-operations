-- Prueba 59 · Rentería y Donosti, un solo stock (T-0026; decisiones del propietario del 22/12/2026). Con ventas en la
-- tablet en las dos (miércoles 10/02/2027; cierran a las 20:30): el grupo GIPUZKOA (stock y líneas del recuento de las
-- dos juntas); el envío a Gipuzkoa va de camino hasta que Rentería lo confirma y lo recibido (con lo que falta) entra
-- en el stock; los pedidos de cliente van de camino como lo demás (T-0040; prueba 71); el recuento conjunto sin segunda vuelta (cada una cuenta lo suyo y
-- la app fija la suma cuando ha contado la última, con lo vendido entre medias); el correo con Gipuzkoa junto; las
-- cajas de las tiendas en los datos del servidor, GIPUZKOA; con una sola con ventas en la tablet, como hasta ahora;
-- permisos. Cuentas, nombres y productos inventados (@osasun.invalid, «Prueba59 …»). Transacción deshecha al final.
begin;

-- Aísla la prueba de las cuentas y nombres reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"},
  {"correo": "tienda.donosti@osasun.invalid", "nombre": "Donosti", "rol": "tienda", "centro": "DONOSTI"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b059-000000000001', 'tienda.renteria@osasun.invalid'),
               ('00000000-0000-4000-b059-000000000002', 'tienda.donosti@osasun.invalid')) x(id, correo);

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create temp table _v (clave text primary key, id uuid) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.codigo(j jsonb) returns text language sql as $$ select j #>> '{error,codigo}' $$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$ select motor.en_local('2027-02-10'::date, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$ select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.ren() returns uuid language sql as $$ select '00000000-0000-4000-b059-000000000001'::uuid $$;
create function pg_temp.don() returns uuid language sql as $$ select '00000000-0000-4000-b059-000000000002'::uuid $$;
create function pg_temp.op() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000001'::uuid $$;
create function pg_temp.nerea() returns uuid language sql as $$ select '00000000-0000-4000-c059-000000000001'::uuid $$;
create function pg_temp.miren() returns uuid language sql as $$ select '00000000-0000-4000-c059-000000000002'::uuid $$;
create function pg_temp.cat(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_categorias where nombre = p_nombre $$;
create function pg_temp.fmt() returns uuid language sql as $$
  select f.id from public.catalogo_formatos f
   where f.categoria_id = pg_temp.cat('CBDX') and lower(regexp_replace(f.nombre, '\s', '', 'g')) in ('2g', '2gr') $$;
-- El nombre del formato («2g» en local, «2 gr» en pruebas).
create function pg_temp.fn() returns text language sql as $$ select nombre from public.catalogo_formatos where id = pg_temp.fmt() $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = p_nombre $$;
create function pg_temp.v(p_clave text) returns uuid language sql as $$ select id from _v where clave = p_clave $$;
create function pg_temp.l(p_prod text, p_cajas int) returns jsonb language sql as $$
  select jsonb_build_object('producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(), 'cajas', p_cajas) $$;
create function pg_temp.vende(p_persona uuid, p_prod text, p_ahora timestamptz) returns jsonb language sql as $$
  select motor.vender_de(p_persona, gen_random_uuid(),
                         jsonb_build_array(jsonb_build_object('tipo', 'caja', 'producto_id', pg_temp.prod(p_prod),
                                                              'formato_id', pg_temp.fmt(), 'cantidad', 1, 'pendiente', false)),
                         'efectivo', null, null, p_ahora) $$;
create function pg_temp.stock(p_centro text, p_prod text) returns integer language sql as $$
  select motor.stock_tienda(pg_temp.d(p_centro), pg_temp.prod(p_prod), pg_temp.fmt()) $$;
create function pg_temp.tarea(p_persona uuid, p_clave text) returns uuid language sql as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = '2027-02-10' and t.clave = p_clave $$;
create function pg_temp.camino(p_prod text, p_ahora timestamptz) returns integer language sql as $$
  select coalesce(sum(x.cajas), 0)::int from motor.en_camino_tiendas(p_ahora) x
   where x.centro_id = pg_temp.d('GIPUZKOA') and x.producto_id = pg_temp.prod(p_prod) and x.formato_id = pg_temp.fmt() $$;

-- Personas de las tiendas, el formato con precio y productos inventados.
insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c059-000000000001', pg_temp.d('RENTERIA'), 'Nerea Prueba', 'siempre', null),
  ('00000000-0000-4000-c059-000000000002', pg_temp.d('DONOSTI'), 'Miren Prueba', 'siempre', null);
update public.catalogo_categorias set activa = true where nombre = 'CBDX';
update public.catalogo_formatos set activo = true, precio = 13 where id = pg_temp.fmt();
insert into public.catalogo_productos (categoria_id, nombre, estado, orden) values
  (pg_temp.cat('CBDX'), 'Prueba59 Amnesia', 'venta', 1), (pg_temp.cat('CBDX'), 'Prueba59 Kush', 'venta', 2);
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo) values
  (pg_temp.prod('Prueba59 Amnesia'), pg_temp.fmt(), true), (pg_temp.prod('Prueba59 Kush'), pg_temp.fmt(), true);
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id in (pg_temp.d('RENTERIA'), pg_temp.d('DONOSTI'));
-- Stock de partida (como si se hubiera contado el martes): Amnesia, 3 en Rentería y 2 en Donosti; Kush, 1 en Donosti.
insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en)
values (pg_temp.d('RENTERIA'), '2027-02-09', pg_temp.prod('Prueba59 Amnesia'), pg_temp.fmt(), 3, 'recuento', motor.en_local('2027-02-09', '20:00')),
       (pg_temp.d('DONOSTI'), '2027-02-09', pg_temp.prod('Prueba59 Amnesia'), pg_temp.fmt(), 2, 'recuento', motor.en_local('2027-02-09', '20:00')),
       (pg_temp.d('DONOSTI'), '2027-02-09', pg_temp.prod('Prueba59 Kush'), pg_temp.fmt(), 1, 'recuento', motor.en_local('2027-02-09', '20:00'));

-- ---------------------------------------------------------------------------
-- El grupo y el envío a Gipuzkoa
-- ---------------------------------------------------------------------------
do $$
declare
  v_t uuid;
  v_reparto uuid;
  v_bolsa uuid;
  v_pedido uuid := gen_random_uuid();
begin
  perform pg_temp.comprobar('El grupo: Rentería y Donosti son GIPUZKOA; las demás, ellas mismas; recuento conjunto con las dos',
    motor.unidad_stock(pg_temp.d('RENTERIA')) = pg_temp.d('GIPUZKOA') and motor.unidad_stock(pg_temp.d('DONOSTI')) = pg_temp.d('GIPUZKOA')
    and motor.unidad_stock(pg_temp.d('BILBAO')) = pg_temp.d('BILBAO') and motor.recuento_conjunto(pg_temp.d('GIPUZKOA'))
    and motor.nombre_grupo(pg_temp.d('GIPUZKOA')) = 'Gipuzkoa (Donosti + Rentería)');
  perform pg_temp.comprobar('Un solo stock: Amnesia 5 (3 + 2) desde las dos; Kush 1',
    pg_temp.stock('RENTERIA', 'Prueba59 Amnesia') = 5 and pg_temp.stock('DONOSTI', 'Prueba59 Amnesia') = 5
    and pg_temp.stock('RENTERIA', 'Prueba59 Kush') = 1);

  -- El martes por la tarde se prepara el envío a Gipuzkoa: 3 Amnesia y un pedido de cliente (1 Kush).
  perform motor.generar_jornada(pg_temp.op(), '2027-02-09');
  select t.id into v_t from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = pg_temp.op() and j.fecha = '2027-02-09' and t.clave = 'preparar_envio';
  if v_t is null then
    insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, estado, disponible_desde, orden)
    select j.id, 'preparar_envio', 'evento', 'Prepara el envío', false, 'pendiente', motor.en_local('2027-02-09', '17:00'), 998
      from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = '2027-02-09'
    returning id into v_t;
  end if;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, destino_id, cantidad, cantidad_hecha, estado)
  values (v_t, 'caja_bolsa', 'envio', 'Prueba59 Amnesia', pg_temp.fn(), pg_temp.d('GIPUZKOA'), 3, 3, 'hecho'),
         (v_t, 'caja_bolsa', 'pedido:' || v_pedido, 'Prueba59 Kush', pg_temp.fn(), pg_temp.d('GIPUZKOA'), 1, 1, 'hecho');
  update public.tareas set estado = 'hecha', terminada_en = motor.en_local('2027-02-09', '18:00') where id = v_t;
  insert into public.repartos (jornada_id, tipo, texto_original, huella, estado, resultado)
  select t.jornada_id, 'envio', 'Envío de prueba', 'prueba59', 'aceptado', jsonb_build_object('tareas', jsonb_build_object('bolsas', v_t))
    from public.tareas t where t.id = v_t
  returning id into v_reparto;
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en)
  values (pg_temp.d('RENTERIA'), '2027-02-09', v_reparto, motor.en_local('2027-02-09', '18:00'))
  returning id into v_bolsa;
  insert into _v values ('bolsa', v_bolsa);

  perform pg_temp.comprobar('De camino a GIPUZKOA desde que se prepara: las 3 Amnesia y la Kush del pedido de cliente (T-0040)',
    pg_temp.camino('Prueba59 Amnesia', motor.en_local('2027-02-09', '17:59')) = 0
    and pg_temp.camino('Prueba59 Amnesia', pg_temp.a('10:00')) = 3 and pg_temp.camino('Prueba59 Kush', pg_temp.a('10:00')) = 1
    and pg_temp.camino('Prueba59 Amnesia', motor.en_local('2027-02-16', '18:01')) = 0);
end;
$$;

-- Mañana: Donosti vende una Amnesia a las 12:00; Rentería confirma el envío a las 13:00 con 2 de las 3 Amnesia.
do $$
declare
  v_r jsonb;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a('11:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), pg_temp.nerea(), pg_temp.a('11:00'));
  v_r := pg_temp.vende(pg_temp.don(), 'Prueba59 Amnesia', pg_temp.a('12:00'));
  perform pg_temp.comprobar('Donosti vende y resta del stock común: Amnesia 4', not v_r ? 'error'
    and pg_temp.stock('RENTERIA', 'Prueba59 Amnesia') = 4, v_r::text);
  v_r := motor.confirmar_envio_de(pg_temp.ren(), pg_temp.v('bolsa'), null, null, pg_temp.a('13:00'),
                                  jsonb_build_array(jsonb_build_object('clave', 'producto:Prueba59 Amnesia|' || pg_temp.fn(), 'cantidad', 2)), null);
  perform pg_temp.comprobar('Rentería confirma («Falta algo»: 2 de 3): lo recibido entra en el stock (+2, movimiento «envio»)',
    not v_r ? 'error' and pg_temp.stock('DONOSTI', 'Prueba59 Amnesia') = 6
    and (select count(*) = 1 and sum(m.cantidad) = 2 and bool_and(m.centro_id = pg_temp.d('RENTERIA'))
           from public.movimientos_stock_tienda m where m.motivo = 'envio' and m.bolsa_tienda_id = pg_temp.v('bolsa'))
    and pg_temp.stock('RENTERIA', 'Prueba59 Kush') = 1, v_r::text);
  perform pg_temp.comprobar('Confirmado, ya no va de camino',
    pg_temp.camino('Prueba59 Amnesia', pg_temp.a('12:59')) = 3 and pg_temp.camino('Prueba59 Amnesia', pg_temp.a('13:00')) = 0);
  v_r := motor.confirmar_envio_de(pg_temp.ren(), pg_temp.v('bolsa'), null, null, pg_temp.a('13:05'), null, null);
  perform pg_temp.comprobar('Otra vez: ya está confirmado y no suma dos veces',
    pg_temp.codigo(v_r) = 'ESTADO_NO_VALIDO' and pg_temp.stock('RENTERIA', 'Prueba59 Amnesia') = 6, v_r::text);
  perform pg_temp.comprobar('Los datos del servidor con la app: las cajas de las tiendas como GIPUZKOA (6), sin Rentería ni Donosti',
    (select (f -> 'tiendas' ->> 'GIPUZKOA')::int = 6 and not (f -> 'tiendas') ? 'RENTERIA' and not (f -> 'tiendas') ? 'DONOSTI'
       from jsonb_array_elements(motor.datos_hoja_app(pg_temp.a('13:10')) -> 'productos') p, jsonb_array_elements(p -> 'formatos') f
      where p ->> 'nombre' = 'Prueba59 Amnesia' and f ->> 'formato' = pg_temp.fn()),
    (select p::text from jsonb_array_elements(motor.datos_hoja_app(pg_temp.a('13:10')) -> 'productos') p
      where p ->> 'nombre' = 'Prueba59 Amnesia'));
end;
$$;

-- ---------------------------------------------------------------------------
-- El recuento conjunto (tarde)
-- ---------------------------------------------------------------------------
-- Donosti cuenta a las 20:01 (1 Amnesia y 1 Kush), vende la Kush a las 20:02 y cierra; Rentería cuenta a las 20:05
-- (4 Amnesia, 0 Kush). Lo real: Amnesia 1 + 4 = 5 frente a 6 de la app (falta 1); Kush 1 − 1 vendida + 0 = 0, como la app.
do $$
declare
  v_td uuid;
  v_tr uuid;
  v_r jsonb;
  v_txt text;
begin
  perform motor.empezar_turno_tienda_de(pg_temp.don(), pg_temp.miren(), pg_temp.a('17:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), pg_temp.nerea(), pg_temp.a('17:00'));
  v_td := pg_temp.tarea(pg_temp.don(), 'recuento_cajas');
  v_tr := pg_temp.tarea(pg_temp.ren(), 'recuento_cajas');
  insert into _v values ('recuento_don', v_td), ('recuento_ren', v_tr);
  v_r := motor.recuento_cajas_de(pg_temp.don(), v_td);
  perform pg_temp.comprobar('Las dos ven la lista del grupo, a ciegas, y a quién le falta contar',
    (v_r ->> 'lineas')::int = 2 and v_r -> 'grupo' = '{"nombre": "Gipuzkoa", "tiendas": ["Donosti", "Rentería"], "faltan": ["Donosti", "Rentería"]}'::jsonb
    and (motor.recuento_cajas_de(pg_temp.ren(), v_tr) ->> 'lineas')::int = 2
    and not (v_r - 'grupo')::text ~* 'esperad|stock|"cajas"', v_r::text);
  v_r := motor.contar_cajas_de(pg_temp.don(), gen_random_uuid(), v_td,
                               jsonb_build_array(pg_temp.l('Prueba59 Amnesia', 1), pg_temp.l('Prueba59 Kush', 1)), pg_temp.a('20:01'));
  perform pg_temp.comprobar('Donosti cuenta: sin segunda vuelta aunque no cuadre; falta Rentería; aún no se fija nada',
    v_r ->> 'estado' = 'contado' and v_r #> '{grupo,faltan}' = '["Rentería"]'::jsonb
    and pg_temp.stock('DONOSTI', 'Prueba59 Amnesia') = 6
    and not exists (select 1 from public.recuentos_tienda where tarea_id = v_td and grupo_fijado_en is not null), v_r::text);
  v_r := pg_temp.vende(pg_temp.don(), 'Prueba59 Kush', pg_temp.a('20:02'));
  v_r := motor.terminar_recuento_de(pg_temp.don(), v_td, pg_temp.a('20:03'));
  v_txt := motor.correo_tiendas('2027-02-10', pg_temp.a('20:04')) ->> 'texto';
  perform pg_temp.comprobar('Correo antes de que cuente Rentería: Gipuzkoa junto, «sin hacer en Rentería»',
    position(E'Gipuzkoa (Donosti + Rentería):\n- Recuento de cajas: sin hacer en Rentería\n- Donosti · Cierre de caja: sin hacer\n'
             || E'- Rentería · Cierre de caja: sin hacer' in v_txt) > 0
    and position(E'\nDonosti:' in v_txt) = 0 and position(E'\nRentería:' in v_txt) = 0, v_txt);

  v_r := motor.contar_cajas_de(pg_temp.ren(), gen_random_uuid(), v_tr,
                               jsonb_build_array(pg_temp.l('Prueba59 Amnesia', 4), pg_temp.l('Prueba59 Kush', 0)), pg_temp.a('20:05'));
  perform pg_temp.comprobar('Rentería cuenta: se fija la suma (Amnesia 5, falta 1; Kush 0, con la venta de las 20:02)',
    v_r ->> 'estado' = 'contado' and v_r #> '{grupo,faltan}' = '[]'::jsonb
    and pg_temp.stock('DONOSTI', 'Prueba59 Amnesia') = 5 and pg_temp.stock('RENTERIA', 'Prueba59 Kush') = 0
    and (select count(*) = 1 and sum(m.cantidad) = -1 and bool_and(m.centro_id = pg_temp.d('RENTERIA'))
           from public.movimientos_stock_tienda m where m.motivo = 'recuento' and m.creado_en = pg_temp.a('20:05'))
    and (select count(*) = 2 from public.recuentos_tienda where tarea_id in (v_td, v_tr) and grupo_fijado_en = pg_temp.a('20:05')),
    v_r::text);
  v_r := motor.terminar_recuento_de(pg_temp.ren(), v_tr, pg_temp.a('20:06'));
  perform pg_temp.comprobar('«Está todo contado» en Rentería, sin fijar otra vez',
    not v_r ? 'error' and (select count(*) = 1 from public.movimientos_stock_tienda where motivo = 'recuento' and creado_en >= pg_temp.a('20:00')),
    v_r::text);
  v_txt := motor.correo_tiendas('2027-02-10', pg_temp.a('21:45')) ->> 'texto';
  perform pg_temp.comprobar('Correo: el recuento sumado de Gipuzkoa (de dónde sale) y el cierre de caja de cada una',
    position(E'Gipuzkoa (Donosti + Rentería):\n- Recuento de cajas: 1 con diferencia:\n'
             || E'  · Prueba59 Amnesia ' || pg_temp.fn() || E': contadas 5 (Donosti 1 + Rentería 4), la app decía 6 (faltan 1)\n'
             || E'- Donosti · Cierre de caja: sin hacer\n- Rentería · Cierre de caja: sin hacer' in v_txt) > 0, v_txt);
end;
$$;

-- ---------------------------------------------------------------------------
-- Con una sola con ventas en la tablet, como hasta ahora; permisos
-- ---------------------------------------------------------------------------
do $$
begin
  update public.configuracion set valor = 'false' where clave = 'ventas_tienda_activa' and centro_id = pg_temp.d('DONOSTI');
  perform pg_temp.comprobar('Con solo Rentería con ventas en la tablet no hay recuento conjunto (segunda vuelta, como siempre)',
    not motor.recuento_conjunto(pg_temp.d('GIPUZKOA'))
    and not motor.recuento_de(pg_temp.v('recuento_ren')) ? 'grupo');
  perform pg_temp.comprobar('Las ayudas nuevas no son para la app',
    not has_function_privilege('authenticated', 'motor.fijar_recuento_grupo(uuid, uuid, date, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.recibir_envio_stock(uuid, timestamptz, uuid, text)', 'execute')
    and not has_function_privilege('authenticated', 'motor.unidad_stock(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'motor.recuento_correo_grupo(uuid, date)', 'execute'));
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
