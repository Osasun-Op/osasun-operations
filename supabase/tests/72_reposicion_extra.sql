-- Prueba 72 · Reposición extra a una tienda el mismo día (T-0039; decisión del propietario, 30 y 31/12/2026). De principio a
-- fin, con las funciones de verdad: se guarda como la guarda guardar_reparto (el máximo lo comprueban las pruebas del
-- servidor, reparto_lista_test.ts), el operario hace las cajas que faltan (gastan granel) y prepara la bolsa (resta del
-- almacén), va de camino, y en la tienda sale «Reposición extra», que se apunta como la reposición (suma a su stock). Dos el
-- mismo día además de la bolsa del reparto, con algo que falta y algo de más, repetida, cancelada, la que llega con la tienda
-- ya cerrada, el recuento, el almacén cerrado y los permisos. Todo inventado. Transacción deshecha al final.
begin;

-- Aísla la prueba de las cuentas y nombres reales de las tiendas. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.durango@osasun.invalid", "nombre": "Durango", "rol": "tienda", "centro": "DURANGO"},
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
               ('00000000-0000-4000-b000-000000000004', 'tienda.renteria@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000005', 'tienda.durango@osasun.invalid')) x(id, correo);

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
-- Una línea del conteo.
create function pg_temp.l(p_prod text, p_cat text, p_fmt text, p_cajas numeric) returns jsonb language sql as $$
  select jsonb_build_object('producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt), 'cajas', p_cajas) $$;
create function pg_temp.stock(p_centro text, p_prod text, p_cat text, p_fmt text) returns integer language sql as $$
  select motor.stock_tienda(pg_temp.d(p_centro), pg_temp.prod(p_prod), pg_temp.fmt(p_cat, p_fmt)) $$;
create function pg_temp.mov(p_centro text, p_prod text, p_cat text, p_fmt text, p_cant integer) returns void language sql as $$
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en)
  values (pg_temp.d(p_centro), '2027-02-01', pg_temp.prod(p_prod), pg_temp.fmt(p_cat, p_fmt), p_cant, 'recuento',
          pg_temp.a('2027-02-01', '20:00')) $$;
-- La tarea de una jornada por su clave.
create function pg_temp.tarea(p_persona uuid, p_fecha date, p_clave text) returns uuid language sql as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = p_fecha and t.clave = p_clave $$;
-- Personas de las tiendas, precios y productos inventados.
insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000002', pg_temp.d('BILBAO'), 'Leire Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000003', pg_temp.d('DONOSTI'), 'Miren Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000004', pg_temp.d('RENTERIA'), 'Nora Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000005', pg_temp.d('DURANGO'), 'Olaia Prueba', 'siempre', null);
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
update public.catalogo_productos set se_pesa_granel = true where nombre = 'Prueba Kush';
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
-- Lo que hay en el almacén de un producto (4g o 2g) según la app.
create function pg_temp.alm(p_prod text, p_ahora timestamptz) returns integer language sql as $$
  select coalesce(sum(s.esperado), 0)::int from motor.stock_almacen_esperado(p_ahora) s join public.catalogo_formatos k on k.id = s.formato_id
   where s.tipo = 'cajas' and s.producto_id = pg_temp.prod(p_prod) and k.nombre in ('2g', '4g') $$;
-- El granel de un producto según la app.
create function pg_temp.granel(p_prod text, p_ahora timestamptz) returns numeric language sql as $$
  select s.esperado from motor.stock_almacen_esperado(p_ahora) s where s.tipo = 'granel' and s.producto_id = pg_temp.prod(p_prod) $$;
-- Lo que manda guardar_reparto con tipo «extra» ya calculado: p_lineas = [[producto, formato, pedido, faltan], …].
create function pg_temp.crea(p_persona uuid, p_clave text, p_centro text, p_lineas jsonb, p_ahora timestamptz) returns jsonb
language plpgsql as $$
declare
  r jsonb;
  v_j uuid := (select id from public.jornadas where persona_id = pg_temp.op() and fecha = motor.fecha_local(p_ahora));
begin
  r := public.servidor_guardar_reposicion_extra(p_persona, v_j, 'REPOSICIÓN EXTRA', 'prueba:' || p_clave, motor.fecha_local(p_ahora), null, '[]',
    (select jsonb_agg(jsonb_build_object('producto', l ->> 0, 'formato', l ->> 1, 'pedido', (l ->> 2)::int, 'faltan', (l ->> 3)::int, 'orden', n))
       from jsonb_array_elements(p_lineas) with ordinality a(l, n)),
    jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d(p_centro), 'items',
      (select jsonb_agg(jsonb_build_object('producto', l ->> 0, 'formato', l ->> 1, 'cantidad', (l ->> 2)::int, 'orden', n))
         from jsonb_array_elements(p_lineas) with ordinality a(l, n)))), md5(p_clave)::uuid, p_ahora);
  if r #>> '{tareas,bolsas}' is not null then
    insert into _v values (p_clave, (r #>> '{tareas,bolsas}')::uuid) on conflict do nothing;
  end if;
  return r;
end; $$;
-- El operario hace las cajas que faltan y mete las de la bolsa, una referencia detrás de otra.
create function pg_temp.prepara(p_clave text, p_ahora timestamptz) returns jsonb language plpgsql as $$
declare e record; r jsonb;
begin
  r := motor.iniciar_tarea_de(pg_temp.op(), pg_temp.v(p_clave), p_ahora);
  if r ? 'error' then return r; end if;
  for e in select id, tipo, cantidad from public.tarea_elementos where tarea_id = pg_temp.v(p_clave)
            order by tipo = 'caja_bolsa', orden_sugerido loop
    if e.tipo = 'referencia_produccion' then
      r := motor.iniciar_elemento_de(pg_temp.op(), e.id, p_ahora);
      if r ? 'error' then return r; end if;
      r := motor.terminar_elemento_de(pg_temp.op(), e.id, p_ahora);
    else
      r := motor.marcar_cajas_de(pg_temp.op(), e.id, e.cantidad, p_ahora);
    end if;
    if r ? 'error' then return r; end if;
  end loop;
  return r;
end; $$;
-- Las tareas «Reposición extra» que ve la tienda al refrescar la tablet (null si no hay).
create function pg_temp.extras(p_persona uuid, p_ahora timestamptz) returns jsonb language sql as $$
  select jsonb_agg(t order by t ->> 'desde') from jsonb_array_elements(motor.tienda_hoy_de(p_persona, p_ahora) -> 'tareas') t
   where t ->> 'titulo' = 'Reposición extra' $$;

-- El almacén, con el stock en la app y un recuento de la víspera: 20 Amnesia 2g, 3 Kush 4g y 100 g de granel de Kush.
insert into public.configuracion (clave, centro_id, valor)
select 'stock_almacen_activo', c.id, 'true' from public.centros_trabajo c where c.tipo = 'almacen'
on conflict (clave, centro_id) do update set valor = 'true';
update public.configuracion set valor = 'true' where clave = 'stock_almacen_activo';
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa' and centro_id in (pg_temp.d('BASAURI'), pg_temp.d('BILBAO'));
do $$
declare
  v_t uuid;
  v_r uuid;
begin
  perform motor.generar_jornada(pg_temp.op(), '2027-02-03');
  select t.id into v_t from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = pg_temp.op() and j.fecha = '2027-02-03' and t.contenido = 'recuento' limit 1;
  insert into public.recuentos_almacen (tarea_id, jornada_id, fecha, persona_id, estado, cajas_id_cliente, cajas_en,
                                        gramos_id_cliente, gramos_en)
  select t.id, t.jornada_id, '2027-02-03', pg_temp.op(), 'cerrado', gen_random_uuid(), pg_temp.a('2027-02-03', '18:00'), gen_random_uuid(), pg_temp.a('2027-02-03', '18:00')
    from public.tareas t where t.id = v_t returning id into v_r;
  insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, cantidad, contado_en)
  values (v_r, 'cajas', pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '4g'), 3, pg_temp.a('2027-02-03', '18:00')),
         (v_r, 'cajas', pg_temp.prod('Prueba Amnesia'), pg_temp.fmt('CBDX', '2g'), 20, pg_temp.a('2027-02-03', '18:00')),
         (v_r, 'granel', pg_temp.prod('Prueba Kush'), null, 100, pg_temp.a('2027-02-03', '18:00'));
end;
$$;
-- La lista de productos de la tablet (para «ha llegado algo que no estaba»).
insert into public.lecturas_sheets (leido_en, motivo, correcto, datos) values ('2027-02-03 08:00+01', 'stock', true, '{
  "productos": [
    {"nombre": "Prueba Amnesia", "orden": 1, "conTiendas": false, "formatos": [{"formato": "2g", "almacen": "20"}]},
    {"nombre": "Prueba Kush", "orden": 2, "conTiendas": false, "formatos": [{"formato": "4g", "almacen": "20"}]}],
  "categorias": {}, "conteo": [], "variedades": {}}');
select pg_temp.mov('BASAURI', 'Prueba Kush', 'Invernadero', '4g', 1);

do $$
declare
  f constant date := '2027-02-04';
  v_j uuid;
  v_r jsonb;
  v_e jsonb;
  v_rep uuid;
begin
  v_j := motor.generar_jornada(pg_temp.op(), f);
  -- Lo de la mañana, hecho; el operario, en su turno.
  perform motor.empezar_turno_almacen_de(pg_temp.op(), pg_temp.a(f, '08:30'));
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a(f, '10:30')
   where jornada_id = v_j and (hora_programada is null or hora_programada < pg_temp.a(f, '13:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));

  -- 1. Administración pide una para Basauri: 5 Kush (3 hechas y 2 por hacer) y 2 Amnesia.
  v_r := pg_temp.crea(pg_temp.adm(), 'x1', 'BASAURI', '[["Prueba Kush", "4g", 5, 2], ["Prueba Amnesia", "2g", 2, 0]]', pg_temp.a(f, '11:05'));
  v_e := motor.tarea_json(pg_temp.v('x1'));
  perform pg_temp.comprobar('Se guarda: una tarea urgente para el operario, con las cajas que hay que hacer y la bolsa de esa tienda',
    v_e ->> 'titulo' = 'Prepara la reposición extra para Basauri' and v_e ->> 'contenido' = 'bolsas' and (v_e ->> 'urgente')::boolean
    and jsonb_array_length(v_e -> 'elementos') = 3 and v_e #>> '{elementos,0,tipo}' = 'referencia_produccion' and (v_e #>> '{elementos,0,cantidad}')::int = 2
    and v_e #>> '{elementos,1,bolsa}' = 'Reposición extra' and v_e #>> '{elementos,1,destino}' = 'Basauri'
    and v_r ->> 'tipo' = 'extra' and (v_r #>> '{bolsas,0,cajas}')::int = 7 and v_r -> 'tarea_activa' = 'null', v_r::text || v_e::text);
  v_e := pg_temp.crea(pg_temp.adm(), 'x1', 'BASAURI', '[["Prueba Kush", "4g", 5, 2]]', pg_temp.a(f, '11:06'));
  perform pg_temp.comprobar('Enviarla otra vez (mismo id_cliente) no la duplica',
    (v_e ->> 'ya_guardado')::boolean and v_e ->> 'reparto_id' = v_r ->> 'reparto_id'
    and (select count(*) = 1 from public.repartos where jornada_id = v_j and tipo = 'extra'), v_e::text);
  perform pg_temp.comprobar('Al operario le sale la primera',
    motor.tarea_activa_de(pg_temp.op(), pg_temp.a(f, '11:06')) #>> '{tarea,id}' = pg_temp.v('x1')::text);
  perform pg_temp.comprobar('Antes de prepararla: nada de camino, nada en la tienda, y cuenta como comprometido',
    pg_temp.alm('Prueba Kush', pg_temp.a(f, '11:07')) = 3 and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '11:07')) = 0
    and pg_temp.extras(pg_temp.bas(), pg_temp.a(f, '11:07')) is null
    and exists (select 1 from jsonb_array_elements(motor.comprometido_en(v_j, pg_temp.a(f, '11:07')) -> 'reparto') c
                 where c ->> 'producto' = 'Prueba Kush' and (c ->> 'cantidad')::int = 5));

  -- 2. El operario hace las que faltan y prepara la bolsa.
  v_r := pg_temp.prepara('x1', pg_temp.a(f, '11:15'));
  perform pg_temp.comprobar('Hace las 2 que faltan, mete las cajas y la tarea se termina sola',
    not v_r ? 'error' and (select estado = 'hecha' from public.tareas where id = pg_temp.v('x1')), v_r::text);
  perform pg_temp.comprobar('El granel baja 8 g (100 → 92); del almacén salen todas (Kush 3 + 2 − 5 = 0; Amnesia 20 → 18)',
    pg_temp.granel('Prueba Kush', pg_temp.a(f, '11:16')) = 92 and pg_temp.alm('Prueba Kush', pg_temp.a(f, '11:16')) = 0
    and pg_temp.alm('Prueba Amnesia', pg_temp.a(f, '11:16')) = 18 and motor.comprometido_en(v_j, pg_temp.a(f, '11:16')) -> 'reparto' = '[]',
    pg_temp.granel('Prueba Kush', pg_temp.a(f, '11:16')) || ' g, ' || pg_temp.alm('Prueba Kush', pg_temp.a(f, '11:16')));
  perform pg_temp.comprobar('Van de camino a Basauri; en su stock, todavía no',
    pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '11:16')) = 5 and pg_temp.camino('BASAURI', 'Prueba Amnesia', pg_temp.a(f, '11:16')) = 2
    and pg_temp.st('BASAURI', 'Prueba Kush') = 1);

  -- 3. La tienda: «Reposición extra», no «Envíos».
  v_e := pg_temp.extras(pg_temp.bas(), pg_temp.a(f, '11:30'));
  insert into _v values ('t1', (v_e #>> '{0,id}')::uuid);
  perform pg_temp.comprobar('A la tienda le sale «Reposición extra» con lo suyo, como la reposición; nada en «Envíos» ni pide efectivo',
    jsonb_array_length(v_e) = 1 and v_e #>> '{0,tipo}' = 'reposicion' and (v_e #>> '{0,se_puede_marcar}')::boolean and v_e #> '{0,puntos}' = '[]'
    and jsonb_array_length(v_e #> '{0,bolsa,productos}') = 2 and v_e #> '{0,bolsa,efectivo,esperado}' = 'null'
    and motor.envios_tienda_json(pg_temp.d('BASAURI'), pg_temp.a(f, '11:30')) = '[]' and motor.envios_sin_confirmar(pg_temp.d('BASAURI')) = 0, v_e::text);
  perform pg_temp.comprobar('Refrescar no la repite', jsonb_array_length(pg_temp.extras(pg_temp.bas(), pg_temp.a(f, '11:30'))) = 1);
  v_r := motor.apuntar_reposicion_de(pg_temp.bas(), pg_temp.v('t1'), null, null, pg_temp.a(f, '11:31'));
  perform pg_temp.comprobar('«Todo bien»: suma a su stock (Kush 1 → 6, Amnesia 0 → 2) y ya no va de camino',
    not v_r ? 'error' and pg_temp.st('BASAURI', 'Prueba Kush') = 6 and pg_temp.st('BASAURI', 'Prueba Amnesia') = 2
    and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '11:31')) = 0
    and (select estado = 'hecha' from public.tareas where id = pg_temp.v('t1')), left(v_r::text, 500));
  v_r := motor.apuntar_reposicion_de(pg_temp.bas(), pg_temp.v('t1'), null, null, pg_temp.a(f, '11:32'));
  perform pg_temp.comprobar('Otra vez «Todo bien»: no suma dos veces', v_r ? 'error' and pg_temp.st('BASAURI', 'Prueba Kush') = 6, left(v_r::text, 300));

  -- 4. Dos a la vez el mismo día (una la pide el operario), con la bolsa del reparto de ese día aparte. A una le falta y le sobra.
  insert into public.repartos (jornada_id, tipo, texto_original, huella, estado, resultado)
  values (v_j, 'reparto', 'x', 'prueba72', 'aceptado', '{}') returning id into v_rep;
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en, efectivo_esperado)
  values (pg_temp.d('BASAURI'), f, v_rep, pg_temp.a(f, '10:30'), 50);
  v_r := pg_temp.crea(pg_temp.op(), 'x2', 'BASAURI', '[["Prueba Kush", "4g", 2, 2]]', pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('La pide el operario: le vuelve su pantalla', v_r #>> '{tarea_activa,tarea,id}' = pg_temp.v('x2')::text, left(v_r::text, 500));
  perform pg_temp.crea(pg_temp.adm(), 'x3', 'BASAURI', '[["Prueba Amnesia", "2g", 1, 0]]', pg_temp.a(f, '12:01'));
  perform pg_temp.prepara('x2', pg_temp.a(f, '12:05'));
  perform pg_temp.prepara('x3', pg_temp.a(f, '12:06'));
  v_e := pg_temp.extras(pg_temp.bas(), pg_temp.a(f, '12:30'));
  perform pg_temp.comprobar('La tienda ve las dos, cada una con lo suyo, y la bolsa del reparto sigue aparte con su efectivo',
    (select count(*) = 2 from jsonb_array_elements(v_e) t where t ->> 'estado' = 'pendiente' and jsonb_array_length(t #> '{bolsa,productos}') = 1)
    and motor.bolsa_tienda_json(pg_temp.d('BASAURI'), f) ->> 'reparto_id' = v_rep::text
    and (motor.bolsa_tienda_json(pg_temp.d('BASAURI'), f) #>> '{efectivo,esperado}')::numeric = 50
    and (select count(*) = 4 and count(*) filter (where extra) = 3 from public.bolsas_tienda where centro_id = pg_temp.d('BASAURI') and fecha = f), v_e::text);
  insert into _v select 't2', (t ->> 'id')::uuid from jsonb_array_elements(v_e) t where t #>> '{bolsa,productos,0,producto}' = 'Prueba Kush' and t ->> 'estado' = 'pendiente';
  v_r := motor.apuntar_reposicion_de(pg_temp.bas(), pg_temp.v('t2'),
    '[{"clave": "producto:Prueba Kush|4g", "cantidad": 1}]', 'Llega con una menos', pg_temp.a(f, '12:31'), null,
    '[{"producto": "Prueba Amnesia", "formato": "2g", "cantidad": 1}]');
  perform pg_temp.comprobar('«Falta o sobra algo»: entra lo que ha llegado (Kush 6 → 7; Amnesia, una de más, 2 → 3); la otra sigue de camino',
    not v_r ? 'error' and pg_temp.st('BASAURI', 'Prueba Kush') = 7 and pg_temp.st('BASAURI', 'Prueba Amnesia') = 3
    and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '12:31')) = 0 and pg_temp.camino('BASAURI', 'Prueba Amnesia', pg_temp.a(f, '12:31')) = 1,
    left(v_r::text, 500));
  perform pg_temp.comprobar('… y avisa a Administración, diciendo que es la reposición extra',
    (select count(*) = 1 from public.incidencias where opcion = 'falta_reposicion' and descripcion like 'Reposición extra del 04/02%Prueba Kush%'),
    (select string_agg(descripcion, ' // ') from public.incidencias where opcion = 'falta_reposicion'));

  -- 5. A una tienda no le sale la de otra, y si la tienda ya ha cerrado le sale el siguiente día que abre.
  perform motor.empezar_turno_tienda_de(pg_temp.bil(), pg_temp.leire(), pg_temp.a(f, '11:00'));
  perform pg_temp.crea(pg_temp.adm(), 'x4', 'BILBAO', '[["Prueba Kush", "4g", 1, 1]]', pg_temp.a(f, '12:35'));
  perform pg_temp.prepara('x4', pg_temp.a(f, '12:40'));
  perform pg_temp.comprobar('La de Bilbao no le sale a Basauri', (select count(*) = 3 from jsonb_array_elements(pg_temp.extras(pg_temp.bas(), pg_temp.a(f, '12:41')))));
  perform pg_temp.comprobar('Con Bilbao ya cerrada no le sale (no queda como «no hecha»); al día siguiente, sí',
    pg_temp.extras(pg_temp.bil(), pg_temp.a(f, '23:30')) is null
    and jsonb_array_length(pg_temp.extras(pg_temp.bil(), pg_temp.a(f + 1, '10:35'))) = 1
    and pg_temp.camino('BILBAO', 'Prueba Kush', pg_temp.a(f + 1, '10:35')) = 1);

  -- 6. Cancelada antes de prepararla: no se mueve nada.
  perform pg_temp.crea(pg_temp.adm(), 'x5', 'BASAURI', '[["Prueba Amnesia", "2g", 1, 0]]', pg_temp.a(f, '12:51'));
  v_r := motor.cancelar_tarea_de(pg_temp.adm(), pg_temp.v('x5'), 'No hace falta', pg_temp.a(f, '12:52'));
  perform pg_temp.comprobar('Administración la cancela: ni sale, ni va de camino, ni la ve la tienda',
    not v_r ? 'error' and pg_temp.alm('Prueba Amnesia', pg_temp.a(f, '12:53')) = 17
    and motor.comprometido_en(v_j, pg_temp.a(f, '12:53')) -> 'reparto' = '[]'
    and jsonb_array_length(pg_temp.extras(pg_temp.bas(), pg_temp.a(f, '12:53'))) = 3, v_r::text);

  -- 7. La petición de una tienda (muestras, material) que va en ella queda atendida, sin soltar las de las otras.
  insert into public.peticiones_tienda (id, centro_id, tipo, detalle, texto)
  select x.id, pg_temp.d(x.c), 'material', x.texto, x.texto
    from (values ('00000000-0000-4000-d000-000000000001'::uuid, 'BASAURI', 'Bolsas prueba'),
                 ('00000000-0000-4000-d000-000000000002'::uuid, 'BASAURI', 'Papel prueba')) x(id, c, texto);
  v_r := pg_temp.crea(pg_temp.adm(), 'x6', 'BASAURI', '[["Prueba Amnesia", "2g", 1, 0]]', pg_temp.a(f, '12:54'));
  perform public.servidor_guardar_peticiones(pg_temp.adm(), (v_r ->> 'reparto_id')::uuid,
    jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('BASAURI'), 'texto', 'Bolsas prueba')), pg_temp.a(f, '12:54'));
  v_e := pg_temp.crea(pg_temp.adm(), 'x7', 'BASAURI', '[["Prueba Amnesia", "2g", 1, 0]]', pg_temp.a(f, '12:55'));
  perform public.servidor_guardar_peticiones(pg_temp.adm(), (v_e ->> 'reparto_id')::uuid,
    jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('BASAURI'), 'texto', 'Papel prueba')), pg_temp.a(f, '12:55'));
  perform pg_temp.comprobar('Las peticiones especiales van en su bolsa y quedan atendidas, cada una en la suya',
    (select reparto_id::text = v_r ->> 'reparto_id' and estado = 'atendida' from public.peticiones_tienda where id = '00000000-0000-4000-d000-000000000001')
    and (select reparto_id::text = v_e ->> 'reparto_id' and estado = 'atendida' from public.peticiones_tienda where id = '00000000-0000-4000-d000-000000000002')
    and exists (select 1 from public.tarea_elementos where tarea_id = pg_temp.v('x6') and tipo = 'peticion' and producto = 'Bolsas prueba'));

  -- 8. Lo que no se admite.
  v_r := public.servidor_guardar_reposicion_extra(pg_temp.adm(), v_j, 'x', 'x', f, null, '[]', '[]', '[]', gen_random_uuid(), pg_temp.a(f, '12:56'));
  perform pg_temp.comprobar('Sin tienda: error', pg_temp.codigo(v_r) = 'DATOS_NO_VALIDOS', v_r::text);
  perform motor.cerrar_turno_almacen(v_j, 'manana', pg_temp.a(f, '13:00'), false);
  perform motor.empezar_turno_almacen_de(pg_temp.op(), pg_temp.a(f, '15:30'));
  perform motor.cerrar_turno_almacen(v_j, 'tarde', pg_temp.a(f, '18:30'), false);
  v_r := pg_temp.crea(pg_temp.adm(), 'x9', 'BASAURI', '[["Prueba Amnesia", "2g", 1, 0]]', pg_temp.a(f, '18:40'));
  perform pg_temp.comprobar('Con el almacén ya cerrado: no se puede, y no queda nada guardado',
    pg_temp.codigo(v_r) = 'TURNOS_CERRADOS' and not exists (select 1 from public.repartos where id_cliente = md5('x9')::uuid), left(v_r::text, 300));
end;
$$;

-- 9. La auditoría no confunde las reposiciones extra con repartos repetidos.
do $$
begin
  perform pg_temp.comprobar('La auditoría no avisa de dos repartos el mismo día',
    not exists (select 1 from jsonb_array_elements_text(motor.auditoria() -> 'avisos') a where a ~* 'reparto.*aceptad'),
    (select string_agg(a, ' // ') from jsonb_array_elements_text(motor.auditoria() -> 'avisos') a));
  perform pg_temp.comprobar('Solo la guarda el servidor, no las pantallas',
    not has_function_privilege('authenticated', 'public.servidor_guardar_reposicion_extra(uuid, uuid, text, text, date, uuid, jsonb, jsonb, jsonb, uuid, timestamptz)', 'execute')
    and not has_function_privilege('anon', 'public.servidor_guardar_reposicion_extra(uuid, uuid, text, text, date, uuid, jsonb, jsonb, jsonb, uuid, timestamptz)', 'execute')
    and has_function_privilege('service_role', 'public.servidor_guardar_reposicion_extra(uuid, uuid, text, text, date, uuid, jsonb, jsonb, jsonb, uuid, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'motor.bolsa_tienda_json(uuid, date, uuid)', 'execute'));
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
