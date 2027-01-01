-- Prueba 74 · Datos del panel nuevo del propietario (T-0046 · parte B; decisiones del 01/01/2027): «Marcar revisada» una caja
-- que no cuadra, lo vendido y la comparación con la media del mismo día de la semana (cierres y totales), las cajas del reparto
-- y del envío de hoy, «Visto» en los avisos de los operarios, la previsión de todos los productos, el rojo con todo lo de «Para
-- decidir» y su suma, y la cuenta de operario que no tiene jornada hasta que se usa. Con permisos.
-- Cuentas, nombres y cifras inventados (@osasun.invalid), en marzo de 2027. Transacción deshecha al final.

begin;
-- Aísla la prueba de las tiendas, los cierres, los avisos y las solicitudes reales. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
update public.cierres_caja set coincide = null where coincide = false;
update public.solicitudes_anulacion_venta set estado = 'rechazada' where estado = 'pendiente';
update public.problemas set estado = 'resuelto' where estado <> 'resuelto';
update public.incidencias set estado = 'cerrada', terminada_en = '2026-01-01' where estado <> 'cerrada';
insert into public.avisos_vistos (aviso_id, persona_id, visto_en)
select id, '00000000-0000-4000-a000-000000000002', now() from public.registro_eventos where tipo = 'aviso_administracion'
on conflict do nothing;
insert into public.configuracion (clave, centro_id, valor) values ('operario_por_defecto', null, '"00000000-0000-4000-a000-000000000001"')
on conflict (clave, centro_id) do update set valor = excluded.valor;

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create temp table _v (k text primary key, v jsonb) on commit drop;
grant all on _v to authenticated;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.como(p_persona uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_persona, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end;
$$;
create function pg_temp.a(p_fecha date, p_hora text) returns timestamptz language sql as $$ select motor.en_local(p_fecha, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$ select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.err(r jsonb) returns text language sql as $$ select r -> 'error' ->> 'codigo' $$;
create function pg_temp.adm() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000002'::uuid $$;
create function pg_temp.cierre(p_codigo text, p_fecha date) returns jsonb language sql as $$
  select motor.cierres_caja_de(p_fecha, p_fecha, pg_temp.d(p_codigo)) -> 'cierres' -> 0 $$;
create function pg_temp.t(p_fecha date, p_ahora timestamptz, p_centro uuid default null) returns jsonb language sql as $$
  select motor.totales_cierres_de(p_fecha, p_fecha, p_centro, p_ahora) -> 0 $$;
create function pg_temp.rojo(p_codigo text, p_ahora timestamptz) returns integer language sql as $$
  select (motor.marcas_panel_json(pg_temp.adm(), p_ahora) -> (pg_temp.d(p_codigo)::text) ->> 'rojo')::int $$;

insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.portu@osasun.invalid", "nombre": "Portugalete", "rol": "tienda", "centro": "PORTU"},
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"},
  {"correo": "operario.suelto@osasun.invalid", "nombre": "Operario Suelto", "rol": "operario", "centro": "ALMACEN",
   "horario": [{"dias": [1, 2, 3, 4, 5], "turno": "manana", "inicio": "08:30", "fin": "13:00"}]}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000002', 'tienda.portu@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000005', 'tienda.renteria@osasun.invalid'),
               ('00000000-0000-4000-d000-000000000074', 'operario.suelto@osasun.invalid')) x(id, correo);

-- Miércoles 17/03/2027 y los 4 de antes. Basauri: 100, 120 (con 20 de Glovo), sin cierre y 80 → media 100. Portugalete: solo uno.
-- Rentería (franquicia): 200 y 300 → media 250.
insert into public.cierres_caja (centro_id, fecha, z, ventas, efectivo, glovo, nombre, coincide, motivo) values
  (pg_temp.d('BASAURI'), '2027-03-10', 100, 4, 50, 0, 'Ane Prueba', true, null),
  (pg_temp.d('BASAURI'), '2027-03-03', 100, 4, 50, 20, 'Ane Prueba', true, null),
  (pg_temp.d('BASAURI'), '2027-02-17', 80, 4, 50, 0, 'Ane Prueba', false, 'Faltaban 2 euros en la caja'),
  (pg_temp.d('BASAURI'), '2027-02-10', 900, 4, 50, 0, 'Ane Prueba', true, null),     -- 5 semanas antes: no cuenta
  (pg_temp.d('BASAURI'), '2027-03-16', 900, 4, 50, 0, 'Ane Prueba', true, null),     -- otro día de la semana: no cuenta
  (pg_temp.d('BASAURI'), '2027-03-17', 92, 5, 40, 20, 'Ane Prueba', false, 'El TPV da 3 euros más'),
  (pg_temp.d('PORTU'), '2027-03-10', 70, 2, 30, 0, 'Leire Prueba', true, null),
  (pg_temp.d('PORTU'), '2027-03-17', 500, 9, 30, 0, 'Leire Prueba', true, null),
  (pg_temp.d('RENTERIA'), '2027-03-10', 200, 3, null, null, 'Maite Prueba', null, null),
  (pg_temp.d('RENTERIA'), '2027-03-03', 300, 3, null, null, 'Maite Prueba', null, null),
  (pg_temp.d('RENTERIA'), '2027-03-17', 237.5, 6, null, null, 'Maite Prueba', null, null);

-- ---------------------------------------------------------------------------
-- 1. Lo vendido y la comparación
-- ---------------------------------------------------------------------------
do $$
declare
  b jsonb := pg_temp.cierre('BASAURI', '2027-03-17');
  t jsonb := pg_temp.t('2027-03-17', pg_temp.a('2027-03-18', '09:00'));
  x jsonb;
begin
  perform pg_temp.comprobar('Vendido = Z + Glovo; en la franquicia, la Z',
    (b ->> 'vendido')::numeric = 112 and (pg_temp.cierre('RENTERIA', '2027-03-17') ->> 'vendido')::numeric = 237.5, b::text);
  perform pg_temp.comprobar('Comparado con la media de los miércoles con cierre de las 4 semanas de antes (el que falta no cuenta): 12 % más',
    b -> 'comparacion' = '{"media": 100.00, "pct": 12, "texto": "12 % más que un miércoles normal"}', b ->> 'comparacion');
  perform pg_temp.comprobar('La franquicia, 5 % menos',
    pg_temp.cierre('RENTERIA', '2027-03-17') -> 'comparacion' = '{"media": 250.00, "pct": -5, "texto": "5 % menos que un miércoles normal"}',
    pg_temp.cierre('RENTERIA', '2027-03-17') ->> 'comparacion');
  perform pg_temp.comprobar('Con un solo miércoles antes, sin comparación', pg_temp.cierre('PORTU', '2027-03-17') -> 'comparacion' = 'null');
  perform pg_temp.comprobar('Lo mismo que un día normal: «Igual que un sábado normal»; sin media, nada',
    motor.comparacion_json(100.2, 100, '2027-03-20') ->> 'texto' = 'Igual que un sábado normal'
    and motor.comparacion_json(100, 0, '2027-03-20') is null and motor.comparacion_json(100, null, '2027-03-20') is null);

  -- Punto 10: con la misma regla que los totales. Durango (con su cierre completo), con las propias.
  insert into public.cierres_caja (centro_id, fecha, z, ventas, efectivo, glovo, nombre, coincide, motivo)
  values (pg_temp.d('DURANGO'), '2027-03-20', 50, 1, 20, 0, 'June Prueba', false, 'Falta 1 euro en la caja');
  perform pg_temp.comprobar('franquicia: false en una propia y en Durango; true en la franquicia',
    b -> 'franquicia' = 'false' and pg_temp.cierre('DURANGO', '2027-03-20') -> 'franquicia' = 'false'
    and pg_temp.cierre('RENTERIA', '2027-03-17') -> 'franquicia' = 'true');
  perform pg_temp.comprobar('franquicia, también en sin_revisar, y siempre en el mismo grupo que en los totales',
    (select count(*) = 3 and bool_and(z -> 'franquicia' = 'false') from jsonb_array_elements(motor.cajas_sin_revisar(null)) z)
    and (select bool_and(motor.totales_cierres_de((z ->> 'fecha')::date, (z ->> 'fecha')::date, (z ->> 'tienda_id')::uuid, pg_temp.a('2027-03-21', '09:00'))
                           #>> array['0', case when (z ->> 'franquicia')::boolean then 'franquicias' else 'propias' end, 'cierres'] = '1')
           from jsonb_array_elements(motor.cierres_caja_de('2027-03-17', '2027-03-20', null) -> 'cierres') z));
  delete from public.cierres_caja where centro_id = pg_temp.d('DURANGO') and fecha = '2027-03-20';

  perform pg_temp.comprobar('Totales: lo vendido en propias, en franquicias y en toda la red',
    (t #>> '{propias,vendido}')::numeric = 612 and (t #>> '{franquicias,vendido}')::numeric = 237.5
    and (t #>> '{red,vendido}')::numeric = 849.5 and (t #>> '{red,ventas}')::int = 20, t::text);
  perform pg_temp.comprobar('Propias: Portugalete aún no tiene media y no entra en la comparación (lo dice en sin_contar)',
    t #> '{propias,comparacion}' = jsonb_build_object('media', 100.00, 'pct', 12, 'texto', '12 % más que un miércoles normal',
      'sin_contar', jsonb_build_array(jsonb_build_object('tienda_id', pg_temp.d('PORTU'), 'tienda', 'Portugalete'))), t #>> '{propias,comparacion}');
  perform pg_temp.comprobar('Franquicias y red: la media de un total es la suma de las de sus tiendas (349,5 frente a 350)',
    t #> '{franquicias,comparacion}' = '{"media": 250.00, "pct": -5, "texto": "5 % menos que un miércoles normal", "sin_contar": []}'
    and (t #>> '{red,comparacion,media}')::numeric = 350 and t #>> '{red,comparacion,texto}' = 'Igual que un miércoles normal', t #>> '{red,comparacion}');
  perform pg_temp.comprobar('Lo que ya traían los totales sigue igual',
    (t #>> '{propias,z}')::numeric = 592 and (t #>> '{propias,glovo}')::numeric = 20 and (t #>> '{propias,cierres}')::int = 2
    and t #> '{propias,faltan}' = '[]' and (t #>> '{franquicias,z}')::numeric = 237.5, t::text);

  delete from public.cierres_caja where centro_id = pg_temp.d('PORTU') and fecha = '2027-03-17';
  t := pg_temp.t('2027-03-17', pg_temp.a('2027-03-18', '09:00'));
  perform pg_temp.comprobar('Si falta un cierre (Portugalete): ni propias ni red tienen comparación; las franquicias, sí',
    t #> '{propias,comparacion}' = 'null' and t #> '{red,comparacion}' = 'null' and t #>> '{franquicias,comparacion,pct}' = '-5'
    and jsonb_array_length(t #> '{propias,faltan}') = 1, t::text);
  t := pg_temp.t('2027-03-17', pg_temp.a('2027-03-17', '18:00'));
  perform pg_temp.comprobar('A media tarde, con una tienda sin cerrar todavía: no sale en faltan, pero tampoco se compara',
    t #> '{propias,faltan}' = '[]' and t #> '{propias,comparacion}' = 'null', t::text);
  perform pg_temp.comprobar('Un día sin ningún cierre: sin comparación',
    pg_temp.t('2027-03-18', pg_temp.a('2027-03-18', '12:00')) #> '{red,comparacion}' = 'null');
  x := pg_temp.t('2027-03-17', pg_temp.a('2027-03-18', '09:00'), pg_temp.d('BASAURI'));
  perform pg_temp.comprobar('Con una sola tienda, la red es ella', (x #>> '{red,vendido}')::numeric = 112 and (x #>> '{red,comparacion,pct}')::int = 12, x::text);
  perform pg_temp.comprobar('El panel de la tienda trae el mismo cierre',
    (motor.resumen_tienda_de(pg_temp.d('BASAURI'), '2027-03-17', pg_temp.a('2027-03-18', '09:00')) -> 'cierre_caja') - 'es_de_ese_dia' = b);
end $$;

-- ---------------------------------------------------------------------------
-- 2. «Marcar revisada»
-- ---------------------------------------------------------------------------
do $$
declare
  r jsonb;
  ahora timestamptz := pg_temp.a('2027-03-18', '09:00');
  e1 bigint;
begin
  r := motor.cajas_sin_revisar(null);
  perform pg_temp.comprobar('Sin revisar: las que no cuadran, de cualquier día, las más nuevas primero, con su motivo tal cual',
    (select jsonb_agg(x ->> 'fecha') from jsonb_array_elements(r) x) = '["2027-03-17", "2027-02-17"]'
    and r -> 0 ->> 'motivo' = 'El TPV da 3 euros más' and r -> 0 = pg_temp.cierre('BASAURI', '2027-03-17') and r -> 0 -> 'revisada' = 'null', r::text);
  perform pg_temp.comprobar('Cuentan en el rojo de su tienda', pg_temp.rojo('BASAURI', ahora) = 2 and pg_temp.rojo('PORTU', ahora) = 0);
  r := motor.marcar_caja_revisada_de(pg_temp.adm(), pg_temp.d('BASAURI'), '2027-03-17', ahora);
  perform pg_temp.comprobar('Al marcarla: quién y cuándo, y deja de salir y de contar',
    r #>> '{cierre,revisada,por}' = (select nombre from public.personas where id = pg_temp.adm())
    and (r #>> '{cierre,revisada,en}')::timestamptz = ahora and jsonb_array_length(r -> 'sin_revisar') = 1
    and pg_temp.rojo('BASAURI', ahora) = 1, r::text);
  select count(*) into e1 from public.registro_eventos where tipo = 'caja_revisada';
  r := motor.marcar_caja_revisada_de('00000000-0000-4000-a000-000000000001', pg_temp.d('BASAURI'), '2027-03-17', ahora + interval '1 hour');
  perform pg_temp.comprobar('Repetirla no cambia nada',
    (r #>> '{cierre,revisada,en}')::timestamptz = ahora and (select count(*) from public.registro_eventos where tipo = 'caja_revisada') = e1, r::text);
  perform pg_temp.comprobar('Una que cuadra o apuntada a mano: ESTADO_NO_VALIDO; sin cierre: NO_ENCONTRADO',
    pg_temp.err(motor.marcar_caja_revisada_de(pg_temp.adm(), pg_temp.d('BASAURI'), '2027-03-10', ahora)) = 'ESTADO_NO_VALIDO'
    and pg_temp.err(motor.marcar_caja_revisada_de(pg_temp.adm(), pg_temp.d('RENTERIA'), '2027-03-10', ahora)) = 'ESTADO_NO_VALIDO'
    and pg_temp.err(motor.marcar_caja_revisada_de(pg_temp.adm(), pg_temp.d('BASAURI'), '2027-03-11', ahora)) = 'NO_ENCONTRADO'
    and pg_temp.err(motor.marcar_caja_revisada_de(pg_temp.adm(), null, null, ahora)) = 'NO_ENCONTRADO');
end $$;

-- ---------------------------------------------------------------------------
-- 3. Las anulaciones pendientes, en el rojo de su tienda
-- ---------------------------------------------------------------------------
do $$
declare
  ahora timestamptz := pg_temp.a('2027-03-18', '09:00');
  v uuid;
begin
  insert into public.ventas (centro_id, fecha, vendida_en, forma_pago, total, estado)
  values (pg_temp.d('PORTU'), '2027-03-17', pg_temp.a('2027-03-17', '12:00'), 'efectivo', 10, 'valida') returning id into v;
  insert into public.solicitudes_anulacion_venta (centro_id, venta_id, motivo, pedida_en)
  values (pg_temp.d('PORTU'), v, 'Se cobró dos veces', pg_temp.a('2027-03-17', '12:05'));
  perform pg_temp.comprobar('Una anulación pendiente: uno más en su tienda, con su texto',
    pg_temp.rojo('PORTU', ahora) = 1 and pg_temp.rojo('BASAURI', ahora) = 1
    and motor.marcas_panel_json(pg_temp.adm(), ahora) -> (pg_temp.d('PORTU')::text) ->> 'texto' like '●1%');
  update public.solicitudes_anulacion_venta set estado = 'rechazada' where venta_id = v;
  perform pg_temp.comprobar('Al decidirla, baja', pg_temp.rojo('PORTU', ahora) = 0);
end $$;

-- ---------------------------------------------------------------------------
-- 4. R4 guardado con la lectura: faltan, la previsión y el rojo del almacén
-- ---------------------------------------------------------------------------
do $$
declare
  ahora timestamptz := pg_temp.a('2027-03-18', '09:00');
  l uuid;
  r jsonb;
  base int;
begin
  insert into public.lecturas_sheets (leido_en, motivo, correcto, datos) values (pg_temp.a('2027-03-18', '08:30'), 'stock', true, '{}') returning id into l;
  perform public.servidor_guardar_cobertura(l, '{"productos": [], "avisos": []}');
  base := pg_temp.rojo('ALMACEN', ahora);
  r := motor.prevision_stock_de(ahora);
  perform pg_temp.comprobar('Una lectura de antes de la T-0046, sin la lista completa: vacía, sin error',
    r -> 'gramos' = '[]' and r -> 'unidades' = '[]' and (r ->> 'datos_leidos_en')::timestamptz = pg_temp.a('2027-03-18', '08:30'), r::text);
  insert into public.lecturas_sheets (leido_en, motivo, correcto, datos) values (pg_temp.a('2027-03-18', '08:40'), 'stock', true, '{}') returning id into l;
  perform public.servidor_guardar_cobertura(l, '{"avisos": ["No puedo calcular Tres en la app (Tres: sin recuento)."],
    "productos": [{"producto": "Uno", "formato": "", "total": 302, "necesidad_semana": 219, "semanas": 1.3, "motivo": "Hay 302…", "faltan": 136, "unidad": "g"}],
    "todos": [{"producto": "Uno", "tipo": "producto", "unidad": "g", "total": 302, "necesidad_semana": 219, "semanas": 1.3, "faltan": 136, "avisa": true},
              {"producto": "Crema", "tipo": "producto", "unidad": "unidades", "total": 9, "necesidad_semana": 3, "semanas": 3, "faltan": 0, "avisa": true},
              {"producto": "Tres", "tipo": "materia_prima", "unidad": "g", "total": null, "necesidad_semana": null, "semanas": null, "faltan": null, "avisa": true}]}');
  r := motor.prevision_stock_de(ahora);
  perform pg_temp.comprobar('prevision_stock: en gramos y, aparte, en unidades, con la hora de la lectura y los avisos',
    (select jsonb_agg(x ->> 'producto') from jsonb_array_elements(r -> 'gramos') x) = '["Uno", "Tres"]'
    and (select jsonb_agg(x ->> 'producto') from jsonb_array_elements(r -> 'unidades') x) = '["Crema"]'
    and (r ->> 'datos_leidos_en')::timestamptz = pg_temp.a('2027-03-18', '08:40') and jsonb_array_length(r -> 'avisos') = 1, r::text);
  perform pg_temp.comprobar('cobertura_baja: faltan y unidad, con las mismas cifras, y sin la lista completa',
    motor.estado_actual_de(ahora) #>> '{cobertura_baja,productos,0,faltan}' = '136' and motor.estado_actual_de(ahora) #>> '{cobertura_baja,productos,0,unidad}' = 'g'
    and not (motor.estado_actual_de(ahora) -> 'cobertura_baja' ? 'todos'));
  perform pg_temp.comprobar('Un producto con menos de 2 semanas: uno más en el rojo del almacén', pg_temp.rojo('ALMACEN', ahora) = base + 1);
  insert into public.lecturas_sheets (leido_en, motivo, correcto, datos) values (pg_temp.a('2027-03-18', '08:50'), 'stock', true, '{}') returning id into l;
  perform public.servidor_guardar_cobertura(l, '{"productos": [], "avisos": [], "todos": []}');
  perform pg_temp.comprobar('Una lectura nueva lo deja por encima: baja', pg_temp.rojo('ALMACEN', ahora) = base);
end $$;

-- ---------------------------------------------------------------------------
-- 5. «Visto» en los avisos de los operarios
-- ---------------------------------------------------------------------------
do $$
declare
  ahora timestamptz := pg_temp.a('2027-03-18', '12:00');
  base int := pg_temp.rojo('ALMACEN', pg_temp.a('2027-03-15', '08:00'));
  correos int := (select count(*) from motor.correos where tipo = 'aviso_almacen');
  a1 bigint;
  r jsonb;
begin
  perform motor.avisar_administracion(null, null, 'Aviso Uno', 'El del lunes', pg_temp.a('2027-03-15', '09:30'));
  perform motor.avisar_administracion(null, null, 'Aviso Dos', 'El de hoy', pg_temp.a('2027-03-18', '09:30'));
  r := motor.estado_actual_de(ahora) -> 'avisos_operarios';
  perform pg_temp.comprobar('Salen los de cualquier día sin «Visto», los más nuevos primero y con su fecha',
    (select jsonb_agg(jsonb_build_array(x ->> 'asunto', x ->> 'fecha', x ->> 'hora')) from jsonb_array_elements(r) x)
      = '[["Aviso Dos", "2027-03-18", "09:30"], ["Aviso Uno", "2027-03-15", "09:30"]]', r::text);
  perform pg_temp.comprobar('Cada uno cuenta en el rojo del almacén', pg_temp.rojo('ALMACEN', ahora) = base + 2);
  a1 := (r -> 1 ->> 'id')::bigint;
  r := motor.marcar_aviso_visto_de(pg_temp.adm(), a1, ahora);
  perform pg_temp.comprobar('«Visto»: deja de salir y de contar; queda quién y cuándo',
    jsonb_array_length(r -> 'avisos_operarios') = 1 and r #>> '{avisos_operarios,0,asunto}' = 'Aviso Dos' and pg_temp.rojo('ALMACEN', ahora) = base + 1
    and exists (select 1 from public.avisos_vistos where aviso_id = a1 and persona_id = pg_temp.adm() and visto_en = ahora), r::text);
  r := motor.marcar_aviso_visto_de('00000000-0000-4000-a000-000000000001', a1, ahora + interval '1 hour');
  perform pg_temp.comprobar('Repetirlo no cambia nada',
    exists (select 1 from public.avisos_vistos where aviso_id = a1 and persona_id = pg_temp.adm() and visto_en = ahora) and r ? 'avisos_operarios');
  perform pg_temp.comprobar('Un aviso que no existe u otro apunte del registro: NO_ENCONTRADO',
    pg_temp.err(motor.marcar_aviso_visto_de(pg_temp.adm(), -1, ahora)) = 'NO_ENCONTRADO'
    and pg_temp.err(motor.marcar_aviso_visto_de(pg_temp.adm(), (select max(id) from public.registro_eventos where tipo <> 'aviso_administracion'), ahora)) = 'NO_ENCONTRADO'
    and pg_temp.err(motor.marcar_aviso_visto_de(pg_temp.adm(), null, ahora)) = 'NO_ENCONTRADO');
  perform pg_temp.comprobar('El correo, igual: uno por aviso', (select count(*) from motor.correos where tipo = 'aviso_almacen') = correos + 2);
end $$;

-- ---------------------------------------------------------------------------
-- 6. Las cajas del reparto y del envío de hoy
-- ---------------------------------------------------------------------------
create function pg_temp.guarda(p_tipo text, p_jornada uuid, p_ahora timestamptz) returns jsonb language sql as $$
  select public.servidor_guardar_reparto('00000000-0000-4000-a000-000000000001', p_jornada, p_tipo, 'PRUEBA74', md5(p_tipo || p_ahora), '2027-03-18',
    case when p_tipo = 'reparto' then 'operario' end, null,
    jsonb_build_array(
      jsonb_build_object('num', 1, 'texto', 'BASAURI', 'clase', 'tienda', 'destino_id', pg_temp.d('BASAURI')),
      jsonb_build_object('num', 2, 'texto', '4x V2 4g', 'clase', 'producto', 'destino_id', pg_temp.d('BASAURI'), 'cantidad', 4, 'producto', 'V2', 'formato', '4g'),
      jsonb_build_object('num', 3, 'texto', '3x BZ1 4g', 'clase', 'producto', 'destino_id', pg_temp.d('BASAURI'), 'cantidad', 3, 'producto', 'BZ1', 'formato', '4g'),
      jsonb_build_object('num', 4, 'texto', 'Material: rollos', 'clase', 'peticion', 'destino_id', pg_temp.d('BASAURI'))),
    '[]', jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('BASAURI'), 'items', jsonb_build_array(
      jsonb_build_object('producto', 'V2', 'formato', '4g', 'cantidad', 4, 'orden', 1),
      jsonb_build_object('producto', 'BZ1', 'formato', '4g', 'cantidad', 3, 'orden', 2)))), true, p_ahora) $$;
do $$
declare
  j uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-03-18');
  e jsonb := motor.estado_actual_de(pg_temp.a('2027-03-18', '08:40'));
  r jsonb;
begin
  perform pg_temp.comprobar('Sin reparto ni envío: null', e -> 'reparto_de_hoy' = 'null' and e -> 'envio_de_hoy' = 'null', e ->> 'envio_de_hoy');
  r := pg_temp.guarda('reparto', j, pg_temp.a('2027-03-18', '08:45'));
  e := motor.estado_actual_de(pg_temp.a('2027-03-18', '08:50'));
  perform pg_temp.comprobar('El reparto de hoy: 7 cajas (las peticiones y el material no cuentan); sin envío, null',
    (e #>> '{reparto_de_hoy,cajas}')::int = 7 and e -> 'envio_de_hoy' = 'null', coalesce(r::text, '') || (e ->> 'reparto_de_hoy'));
  perform pg_temp.comprobar('Las mismas que suman las líneas del detalle',
    (select sum((x ->> 'cantidad')::int) from jsonb_array_elements(motor.reparto_detalle_json((e #>> '{reparto_de_hoy,reparto_id}')::uuid, null) -> 'lineas') x) = 7);
  r := pg_temp.guarda('envio', j, pg_temp.a('2027-03-18', '09:00'));
  e := motor.estado_actual_de(pg_temp.a('2027-03-18', '09:05'));
  perform pg_temp.comprobar('El envío de hoy, aparte', (e #>> '{envio_de_hoy,cajas}')::int = 7 and (e #>> '{reparto_de_hoy,cajas}')::int = 7, e ->> 'envio_de_hoy');
end $$;

-- ---------------------------------------------------------------------------
-- 7. La cuenta de operario que no es la del responsable ni la del ayudante
-- ---------------------------------------------------------------------------
do $$
declare
  suelto constant uuid := '00000000-0000-4000-d000-000000000074';
begin
  perform motor.generar_jornadas_programadas(pg_temp.a('2027-03-19', '06:00'));
  perform pg_temp.comprobar('Por la mañana, sin jornada para ella; el responsable y las tiendas, sí',
    not exists (select 1 from public.jornadas where persona_id = suelto)
    and exists (select 1 from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001' and fecha = '2027-03-19')
    and exists (select 1 from public.jornadas where persona_id = '00000000-0000-4000-b000-000000000001' and fecha = '2027-03-19'));
  perform motor.tarea_activa_de(suelto, pg_temp.a('2027-03-19', '09:00'));
  perform pg_temp.comprobar('Al usarla para una prueba, la tiene', exists (select 1 from public.jornadas where persona_id = suelto and fecha = '2027-03-19'));
  update public.personas set puesto = 'ayudante' where id = suelto;
  perform motor.generar_jornadas_programadas(pg_temp.a('2027-03-22', '06:00'));
  perform pg_temp.comprobar('El ayudante, sí: cada mañana', exists (select 1 from public.jornadas where persona_id = suelto and fecha = '2027-03-22'));
end $$;

-- ---------------------------------------------------------------------------
-- 8. Por la API y permisos
-- ---------------------------------------------------------------------------
select pg_temp.como(pg_temp.adm());
select pg_temp.comprobar('Administración: cierres_caja trae sin_revisar, aunque no sea de esos días, y lo de siempre',
  (select jsonb_agg(x ->> 'fecha') from jsonb_array_elements(r -> 'sin_revisar') x) = '["2027-02-17"]' and r ?& array['cierres', 'totales'], r::text)
  from public.cierres_caja('2027-03-17', '2027-03-17') r;
select pg_temp.comprobar('tiendas(): rojo_total es la suma de los rojos de todos los centros',
  (r ->> 'rojo_total')::int = (select sum((x #>> '{marcas,rojo}')::int) from jsonb_array_elements(r -> 'centros') x) and (r ->> 'rojo_total')::int >= 1, r::text)
  from public.tiendas() r;
select pg_temp.comprobar('marcar_caja_revisada, marcar_aviso_visto y prevision_stock responden',
  r1 #>> '{cierre,revisada,por}' is not null and r2 ? 'avisos_operarios' and r3 ?& array['datos_leidos_en', 'gramos', 'unidades', 'avisos'])
  from public.marcar_caja_revisada(pg_temp.d('BASAURI'), '2027-02-17') r1,
       public.marcar_aviso_visto((select max(id) from public.registro_eventos where tipo = 'aviso_administracion')) r2, public.prevision_stock() r3;
reset role;
select pg_temp.como('00000000-0000-4000-a000-000000000001');  -- operario
select pg_temp.comprobar('El operario: NO_AUTORIZADO en las tres; tiendas() sin rojo_total; no ve avisos_vistos',
  pg_temp.err(public.marcar_caja_revisada(pg_temp.d('BASAURI'), '2027-03-17')) = 'NO_AUTORIZADO'
  and pg_temp.err(public.marcar_aviso_visto(1)) = 'NO_AUTORIZADO' and pg_temp.err(public.prevision_stock()) = 'NO_AUTORIZADO'
  and not public.tiendas() ? 'rojo_total' and (select count(*) from public.avisos_vistos) = 0);
reset role;
select pg_temp.como('00000000-0000-4000-b000-000000000001');  -- Basauri
select pg_temp.comprobar('Una tienda: NO_AUTORIZADO en las tres',
  pg_temp.err(public.marcar_caja_revisada(pg_temp.d('BASAURI'), '2027-03-17')) = 'NO_AUTORIZADO'
  and pg_temp.err(public.marcar_aviso_visto(1)) = 'NO_AUTORIZADO' and pg_temp.err(public.prevision_stock()) = 'NO_AUTORIZADO');
reset role;
select pg_temp.comprobar('Sin sesión, nada; lo de dentro no se llama desde las pantallas',
  not has_function_privilege('anon', 'public.marcar_caja_revisada(uuid, date)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.marcar_aviso_visto(bigint)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.prevision_stock()', 'EXECUTE')
  and not has_function_privilege('authenticated', 'motor.marcar_caja_revisada_de(uuid, uuid, date, timestamptz)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'motor.marcar_aviso_visto_de(uuid, bigint, timestamptz)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'motor.prevision_stock_de(timestamptz)', 'EXECUTE')
  and not has_table_privilege('authenticated', 'public.avisos_vistos', 'INSERT') and not has_table_privilege('anon', 'public.avisos_vistos', 'SELECT'));

select n, prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
