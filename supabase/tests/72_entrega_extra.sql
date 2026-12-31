-- Prueba 72 · Entrega extra a una tienda el mismo día (T-0039; decisión del propietario, 30/12/2026). De principio a fin, con
-- las funciones de verdad: Administración o el operario la crean, sale la tarea, el operario mete las cajas (restan del
-- almacén), van de camino, y la tienda la confirma en «Envíos» (suman a su stock). Dos el mismo día a la misma tienda además
-- de la bolsa del reparto, con algo que falta y algo de más, a Rentería (stock de Gipuzkoa) y a Durango, repetida, cancelada,
-- fuera de hora y permisos. Cuentas, nombres y productos inventados. Transacción deshecha al final.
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
  select sum(s.esperado)::int from motor.stock_almacen_esperado(p_ahora) s join public.catalogo_formatos k on k.id = s.formato_id
   where s.tipo = 'cajas' and s.producto_id = pg_temp.prod(p_prod) and k.nombre in ('2g', '4g') $$;
create function pg_temp.lin(p_prod text, p_cat text, p_fmt text, p_cant numeric) returns jsonb language sql as $$
  select jsonb_build_object('producto_id', pg_temp.prod(p_prod), 'formato_id', pg_temp.fmt(p_cat, p_fmt), 'cantidad', p_cant) $$;
create function pg_temp.crea(p_persona uuid, p_clave text, p_centro text, p_lineas jsonb, p_ahora timestamptz) returns jsonb
language plpgsql as $$
declare r jsonb := motor.crear_entrega_extra_de(p_persona, md5(p_clave)::uuid, pg_temp.d(p_centro), p_lineas, p_ahora);
begin
  insert into _v values (p_clave, (r ->> 'tarea_id')::uuid) on conflict do nothing;
  return r;
end; $$;
-- El operario mete todas las cajas, una referencia detrás de otra (marcar_cajas).
create function pg_temp.mete(p_clave text, p_ahora timestamptz) returns jsonb language plpgsql as $$
declare e record; r jsonb;
begin
  for e in select id, cantidad from public.tarea_elementos where tarea_id = pg_temp.v(p_clave) order by orden_sugerido loop
    r := motor.marcar_cajas_de(pg_temp.op(), e.id, e.cantidad, p_ahora);
    if r ? 'error' then return r; end if;
  end loop;
  return r;
end; $$;
-- Los envíos que ve la tienda al refrescar la tablet y el de una entrega extra.
create function pg_temp.envios(p_persona uuid, p_ahora timestamptz) returns jsonb language sql as $$
  select motor.tienda_hoy_de(p_persona, p_ahora) -> 'envios' $$;
create function pg_temp.bolsa(p_clave text) returns uuid language sql as $$
  select id from public.bolsas_tienda b where b.extra
     and b.reparto_id = (select r.id from public.repartos r where r.resultado -> 'tareas' ->> 'bolsas' = pg_temp.v(p_clave)::text) $$;
create function pg_temp.dur() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000005'::uuid $$;

update public.centros_trabajo set activo = true where codigo = 'DURANGO';
-- El almacén, con el stock en la app y un recuento de la víspera: 20 Amnesia 2g y 20 Kush 4g.
insert into public.configuracion (clave, centro_id, valor)
select 'stock_almacen_activo', c.id, 'true' from public.centros_trabajo c where c.tipo = 'almacen'
on conflict (clave, centro_id) do update set valor = 'true';
update public.configuracion set valor = 'true' where clave = 'stock_almacen_activo';
update public.configuracion set valor = 'true' where clave = 'ventas_tienda_activa'
   and centro_id in (pg_temp.d('BASAURI'), pg_temp.d('DONOSTI'), pg_temp.d('RENTERIA'), pg_temp.d('DURANGO'));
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
  values (v_r, 'cajas', pg_temp.prod('Prueba Kush'), pg_temp.fmt('Invernadero', '4g'), 20, pg_temp.a('2027-02-03', '18:00')),
         (v_r, 'cajas', pg_temp.prod('Prueba Amnesia'), pg_temp.fmt('CBDX', '2g'), 20, pg_temp.a('2027-02-03', '18:00'));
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
  v_ev integer;
begin
  v_j := motor.generar_jornada(pg_temp.op(), f);
  -- Lo de la mañana, hecho; el operario, en su turno.
  perform motor.empezar_turno_almacen_de(pg_temp.op(), pg_temp.a(f, '08:30'));
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a(f, '10:30')
   where jornada_id = v_j and (hora_programada is null or hora_programada < pg_temp.a(f, '13:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), pg_temp.ane(), pg_temp.a(f, '11:00'));

  -- 1. Administración crea una entrega extra para Basauri.
  v_e := motor.opciones_entrega_extra_de(pg_temp.a(f, '11:00'));
  perform pg_temp.comprobar('Para elegir: las tiendas y las cajas del catálogo, con las que hay en el almacén',
    exists (select 1 from jsonb_array_elements(v_e -> 'tiendas') t where t ->> 'tienda_id' = pg_temp.d('BASAURI')::text)
    and not exists (select 1 from jsonb_array_elements(v_e -> 'tiendas') t join public.centros_trabajo c on c.id::text = t ->> 'tienda_id' where c.tipo <> 'tienda')
    and exists (select 1 from jsonb_array_elements(v_e -> 'productos') p where p ->> 'texto' = 'Prueba Kush 4g' and (p ->> 'en_almacen')::int = 20)
    and not exists (select 1 from jsonb_array_elements(v_e -> 'productos') p where p ->> 'texto' like 'Prueba Vieja%'), left(v_e::text, 600));
  v_r := pg_temp.crea(pg_temp.adm(), 'x1', 'BASAURI', jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 3),
                                                                     pg_temp.lin('Prueba Amnesia', 'CBDX', '2g', 2)), pg_temp.a(f, '11:05'));
  perform pg_temp.comprobar('Administración la crea: tarea urgente de bolsas para el operario, a esa tienda y con sus cajas',
    v_r #>> '{tarea,titulo}' = 'Prepara la entrega extra para Basauri' and v_r #>> '{tarea,contenido}' = 'bolsas'
    and (v_r #>> '{tarea,urgente}')::boolean and jsonb_array_length(v_r #> '{tarea,elementos}') = 2
    and v_r #>> '{tarea,elementos,0,bolsa}' = 'Entrega extra' and v_r #>> '{tarea,elementos,0,destino}' = 'Basauri'
    and v_r -> 'avisos' = '[]' and not (v_r ->> 'ya_creada')::boolean and not v_r ? 'tarea_activa', v_r::text);
  v_e := pg_temp.crea(pg_temp.adm(), 'x1', 'BASAURI', '[]', pg_temp.a(f, '11:06'));
  perform pg_temp.comprobar('Enviarla otra vez (mismo id_cliente) no la duplica',
    (v_e ->> 'ya_creada')::boolean and v_e ->> 'tarea_id' = v_r ->> 'tarea_id'
    and (select count(*) = 1 from public.repartos where jornada_id = v_j and tipo = 'extra'), v_e::text);
  perform pg_temp.comprobar('Al operario le sale la primera', motor.tarea_activa_de(pg_temp.op(), pg_temp.a(f, '11:06')) #>> '{tarea,id}' = pg_temp.v('x1')::text,
    left(motor.tarea_activa_de(pg_temp.op(), pg_temp.a(f, '11:06'))::text, 400));
  perform pg_temp.comprobar('Antes de prepararla: todo en el almacén, nada de camino y nada en «Envíos»; cuenta como comprometido',
    pg_temp.alm('Prueba Kush', pg_temp.a(f, '11:07')) = 20 and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '11:07')) = 0
    and pg_temp.envios(pg_temp.bas(), pg_temp.a(f, '11:07')) = '[]'
    and exists (select 1 from jsonb_array_elements(motor.comprometido_en(v_j, pg_temp.a(f, '11:07')) -> 'reparto') c
                 where c ->> 'producto' = 'Prueba Kush' and (c ->> 'cantidad')::int = 3));

  -- 2. El operario la prepara.
  v_r := motor.iniciar_tarea_de(pg_temp.op(), pg_temp.v('x1'), pg_temp.a(f, '11:10'));
  v_r := pg_temp.mete('x1', pg_temp.a(f, '11:15'));
  perform pg_temp.comprobar('Mete las cajas y la tarea se termina sola',
    not v_r ? 'error' and (select estado = 'hecha' from public.tareas where id = pg_temp.v('x1')), v_r::text);
  perform pg_temp.comprobar('Restan del almacén (Kush 20 → 17, Amnesia 20 → 18) y ya no están comprometidas',
    pg_temp.alm('Prueba Kush', pg_temp.a(f, '11:16')) = 17 and pg_temp.alm('Prueba Amnesia', pg_temp.a(f, '11:16')) = 18
    and motor.comprometido_en(v_j, pg_temp.a(f, '11:16')) -> 'reparto' = '[]', pg_temp.alm('Prueba Kush', pg_temp.a(f, '11:16'))::text);
  perform pg_temp.comprobar('Van de camino a Basauri (3 Kush y 2 Amnesia); en su stock, todavía no',
    pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '11:16')) = 3 and pg_temp.camino('BASAURI', 'Prueba Amnesia', pg_temp.a(f, '11:16')) = 2
    and pg_temp.st('BASAURI', 'Prueba Kush') = 1);

  -- 3. La tienda la ve en «Envíos» y la confirma.
  v_e := pg_temp.envios(pg_temp.bas(), pg_temp.a(f, '11:30'));
  perform pg_temp.comprobar('Basauri la ve en «Envíos», con su tipo y sus cajas',
    jsonb_array_length(v_e) = 1 and v_e #>> '{0,tipo}' = 'extra' and v_e #>> '{0,destino}' = 'Basauri'
    and jsonb_array_length(v_e #> '{0,productos}') = 2 and motor.envios_sin_confirmar(pg_temp.d('BASAURI')) = 1, v_e::text);
  v_r := motor.confirmar_envio_de(pg_temp.bas(), pg_temp.bolsa('x1'), null, null, pg_temp.a(f, '11:31'), null, null);
  perform pg_temp.comprobar('«Todo bien»: suman a su stock (Kush 1 → 4, Amnesia 0 → 2) y ya no van de camino',
    not v_r ? 'error' and pg_temp.st('BASAURI', 'Prueba Kush') = 4 and pg_temp.st('BASAURI', 'Prueba Amnesia') = 2
    and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '11:31')) = 0 and v_r -> 'envios' = '[]', left(v_r::text, 500));
  v_r := motor.confirmar_envio_de(pg_temp.bas(), pg_temp.bolsa('x1'), null, null, pg_temp.a(f, '11:32'), null, null);
  perform pg_temp.comprobar('Otra vez «Todo bien»: no suma dos veces', pg_temp.st('BASAURI', 'Prueba Kush') = 4);

  -- 4. La segunda del mismo día (la crea el operario), con la bolsa del reparto del mismo día aparte. Falta una y sobra otra.
  insert into public.repartos (jornada_id, tipo, texto_original, huella, estado, resultado)
  values (v_j, 'reparto', 'x', 'prueba72', 'aceptado', '{}') returning id into v_rep;
  insert into public.bolsas_tienda (centro_id, fecha, reparto_id, salida_en) values (pg_temp.d('BASAURI'), f, v_rep, pg_temp.a(f, '10:30'));
  v_r := pg_temp.crea(pg_temp.op(), 'x2', 'BASAURI', jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 2),
                                                                    pg_temp.lin('Prueba Haze', 'Invernadero', '4g', 1)), pg_temp.a(f, '12:00'));
  perform pg_temp.comprobar('El operario crea la segunda y le vuelve su pantalla; avisa de lo que no hay (Haze), sin impedirlo',
    v_r ? 'tarea_activa' and v_r -> 'avisos' = '["De Prueba Haze 4g hay 0 en el almacén según la app y pides 1."]', left(v_r::text, 700));
  perform motor.iniciar_tarea_de(pg_temp.op(), pg_temp.v('x2'), pg_temp.a(f, '12:01'));
  perform pg_temp.mete('x2', pg_temp.a(f, '12:05'));
  v_e := pg_temp.envios(pg_temp.bas(), pg_temp.a(f, '12:30'));
  perform pg_temp.comprobar('Dos el mismo día y la bolsa del reparto: cada una por su lado',
    jsonb_array_length(v_e) = 1 and v_e #>> '{0,id}' = pg_temp.bolsa('x2')::text and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '12:30')) = 2
    and (select count(*) = 3 and count(*) filter (where extra) = 2 from public.bolsas_tienda where centro_id = pg_temp.d('BASAURI') and fecha = f)
    and motor.bolsa_tienda_json(pg_temp.d('BASAURI'), f) is distinct from null, v_e::text);
  v_r := motor.confirmar_envio_de(pg_temp.bas(), pg_temp.bolsa('x2'), null, 'Llega con una menos', pg_temp.a(f, '12:31'),
    jsonb_build_array(jsonb_build_object('clave', (select p ->> 'clave' from jsonb_array_elements(v_e #> '{0,productos}') p where p ->> 'producto' = 'Prueba Kush'), 'cantidad', 1)),
    '[{"producto": "Prueba Amnesia", "formato": "2g", "cantidad": 1}]');
  perform pg_temp.comprobar('«Falta o sobra algo»: entra lo que ha llegado (Kush 4 → 5, Haze 0 → 1, Amnesia de más 2 → 3)',
    not v_r ? 'error' and pg_temp.st('BASAURI', 'Prueba Kush') = 5 and pg_temp.st('BASAURI', 'Prueba Haze') = 1
    and pg_temp.st('BASAURI', 'Prueba Amnesia') = 3 and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '12:31')) = 0, left(v_r::text, 500));
  perform pg_temp.comprobar('… y avisa a Administración como siempre',
    (select count(*) = 1 from public.incidencias where opcion = 'falta_envio' and descripcion like 'Entrega extra del 04/02%Prueba Kush%'),
    (select string_agg(descripcion, ' // ') from public.incidencias where opcion = 'falta_envio'));

  -- 5. A Rentería (su stock es el de Gipuzkoa) y a Durango, que reciben por envío.
  perform motor.empezar_turno_tienda_de(pg_temp.ren(), '00000000-0000-4000-c000-000000000004', pg_temp.a(f, '11:00'));
  perform motor.empezar_turno_tienda_de(pg_temp.dur(), '00000000-0000-4000-c000-000000000005', pg_temp.a(f, '11:00'));
  perform pg_temp.crea(pg_temp.adm(), 'x3', 'RENTERIA', jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 2)), pg_temp.a(f, '12:35'));
  perform pg_temp.crea(pg_temp.adm(), 'x4', 'DURANGO', jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 4)), pg_temp.a(f, '12:36'));
  perform motor.iniciar_tarea_de(pg_temp.op(), pg_temp.v('x3'), pg_temp.a(f, '12:37'));
  perform pg_temp.mete('x3', pg_temp.a(f, '12:38'));
  perform motor.iniciar_tarea_de(pg_temp.op(), pg_temp.v('x4'), pg_temp.a(f, '12:39'));
  perform pg_temp.mete('x4', pg_temp.a(f, '12:40'));
  perform pg_temp.comprobar('De camino a Gipuzkoa (2) y a Durango (4); la ve la tienda a la que va, Donosti no',
    pg_temp.camino('RENTERIA', 'Prueba Kush', pg_temp.a(f, '12:41')) = 2 and pg_temp.camino('DURANGO', 'Prueba Kush', pg_temp.a(f, '12:41')) = 4
    and jsonb_array_length(pg_temp.envios(pg_temp.ren(), pg_temp.a(f, '12:41'))) = 1
    and jsonb_array_length(pg_temp.envios(pg_temp.dur(), pg_temp.a(f, '12:41'))) = 1
    and pg_temp.envios(pg_temp.don(), pg_temp.a(f, '12:41')) = '[]', pg_temp.envios(pg_temp.ren(), pg_temp.a(f, '12:41'))::text);
  v_r := motor.confirmar_envio_de(pg_temp.ren(), pg_temp.bolsa('x3'), null, null, pg_temp.a(f, '12:45'), null, null);
  v_e := motor.confirmar_envio_de(pg_temp.dur(), pg_temp.bolsa('x4'), null, null, pg_temp.a(f, '12:45'), null, null);
  perform pg_temp.comprobar('Las confirman el mismo día: Gipuzkoa 0 → 2 y Durango 0 → 4; nada de camino',
    not v_r ? 'error' and not v_e ? 'error' and pg_temp.st('DONOSTI', 'Prueba Kush') = 2 and pg_temp.st('DURANGO', 'Prueba Kush') = 4
    and pg_temp.camino('RENTERIA', 'Prueba Kush', pg_temp.a(f, '12:45')) = 0 and pg_temp.camino('DURANGO', 'Prueba Kush', pg_temp.a(f, '12:45')) = 0,
    left(v_r::text, 300));
  perform pg_temp.comprobar('Almacén al final: Kush 20 − 3 − 2 − 2 − 4 = 9', pg_temp.alm('Prueba Kush', pg_temp.a(f, '12:50')) = 9, pg_temp.alm('Prueba Kush', pg_temp.a(f, '12:50'))::text);

  -- 6. Cancelada antes de prepararla: no se mueve nada.
  perform pg_temp.crea(pg_temp.adm(), 'x5', 'BASAURI', jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 1)), pg_temp.a(f, '12:51'));
  v_r := motor.cancelar_tarea_de(pg_temp.adm(), pg_temp.v('x5'), 'No hace falta', pg_temp.a(f, '12:52'));
  perform pg_temp.comprobar('Administración la cancela: ni sale, ni va de camino, ni la ve la tienda',
    not v_r ? 'error' and pg_temp.alm('Prueba Kush', pg_temp.a(f, '12:53')) = 9 and pg_temp.camino('BASAURI', 'Prueba Kush', pg_temp.a(f, '12:53')) = 0
    and motor.comprometido_en(v_j, pg_temp.a(f, '12:53')) -> 'reparto' = '[]' and pg_temp.envios(pg_temp.bas(), pg_temp.a(f, '12:53')) = '[]', v_r::text);

  -- 7. Lo que no se admite.
  perform pg_temp.comprobar('Sin tienda, sin cajas, 0 cajas, medias cajas, repetido o un producto que no se vende: error claro y nada guardado',
    pg_temp.codigo(motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), null, '[]', pg_temp.a(f, '12:55'))) = 'DATOS_NO_VALIDOS'
    and pg_temp.mensaje(motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), pg_temp.d('BASAURI'), '[]', pg_temp.a(f, '12:55'))) = 'Elige al menos un producto.'
    and pg_temp.mensaje(motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), pg_temp.d('BASAURI'), jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 0)), pg_temp.a(f, '12:55'))) = 'Cuántas cajas de Prueba Kush 4g: de 1 a 99.'
    and pg_temp.codigo(motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), pg_temp.d('BASAURI'), jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 1.5)), pg_temp.a(f, '12:55'))) = 'DATOS_NO_VALIDOS'
    and pg_temp.mensaje(motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), pg_temp.d('BASAURI'), jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 1), pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 2)), pg_temp.a(f, '12:55'))) like 'Cada producto, una sola vez%'
    and pg_temp.mensaje(motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), pg_temp.d('BASAURI'), jsonb_build_array(pg_temp.lin('Prueba Vieja', 'CBDX', '2g', 1)), pg_temp.a(f, '12:55'))) = 'Elige los productos de la lista.'
    and (select count(*) = 5 from public.repartos where jornada_id = v_j and tipo = 'extra'),
    (select count(*)::text from public.repartos where jornada_id = v_j and tipo = 'extra'));
  perform pg_temp.comprobar('Un día que el almacén no trabaja (domingo): no se puede',
    pg_temp.codigo(motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), pg_temp.d('BASAURI'), jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 1)), pg_temp.a('2027-02-07', '11:00'))) = 'SIN_JORNADA');
  perform motor.cerrar_turno_almacen(v_j, 'manana', pg_temp.a(f, '13:00'), false);
  perform motor.empezar_turno_almacen_de(pg_temp.op(), pg_temp.a(f, '15:30'));
  perform motor.cerrar_turno_almacen(v_j, 'tarde', pg_temp.a(f, '18:30'), false);
  v_r := motor.crear_entrega_extra_de(pg_temp.adm(), gen_random_uuid(), pg_temp.d('BASAURI'), jsonb_build_array(pg_temp.lin('Prueba Kush', 'Invernadero', '4g', 1)), pg_temp.a(f, '18:40'));
  perform pg_temp.comprobar('Con el almacén ya cerrado: no se puede', pg_temp.codigo(v_r) = 'TURNOS_CERRADOS', left(v_r::text, 300));
end;
$$;

-- 8. La auditoría no confunde las entregas extra con repartos repetidos.
do $$
begin
  perform pg_temp.comprobar('La auditoría no avisa de dos repartos el mismo día',
    not exists (select 1 from jsonb_array_elements_text(motor.auditoria() -> 'avisos') a where a ~* 'reparto.*aceptad'),
    (select string_agg(a, ' // ') from jsonb_array_elements_text(motor.auditoria() -> 'avisos') a));
end;
$$;

-- 9. Permisos: el operario y Administración; una tienda, no.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-b000-000000000001", "role": "authenticated"}', true);
set local role authenticated;
select pg_temp.comprobar('Una tienda no puede crearla ni ver las opciones',
  pg_temp.codigo(public.crear_entrega_extra(gen_random_uuid(), null, '[]')) = 'NO_AUTORIZADO'
  and pg_temp.codigo(public.opciones_entrega_extra()) = 'NO_AUTORIZADO');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-a000-000000000001", "role": "authenticated"}', true);
select pg_temp.comprobar('El operario, sí', public.opciones_entrega_extra() ? 'tiendas'
  and pg_temp.codigo(public.crear_entrega_extra(gen_random_uuid(), null, '[]')) = 'DATOS_NO_VALIDOS');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-4000-a000-000000000002", "role": "authenticated"}', true);
select pg_temp.comprobar('Administración, sí', public.opciones_entrega_extra() ? 'productos'
  and pg_temp.codigo(public.crear_entrega_extra(gen_random_uuid(), null, '[]')) = 'DATOS_NO_VALIDOS');
reset role;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
