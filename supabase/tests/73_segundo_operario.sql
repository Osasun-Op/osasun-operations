-- Prueba 73 · Segundo operario en el almacén y «He hecho menos» (T-0030 y T-0044; decisiones del propietario, 29/12/2026 a
-- 1/1/2027). Con las funciones de verdad y dos operarios: el de pruebas (responsable) y otro inventado, «Ayudante Prueba»
-- (ayudante, L–V de 9:00 a 12:30), dado de alta con su cuenta. Los dos en la misma producción, las cajas de una reposición
-- extra, de un envío y de un pedido, la pregunta «¿Cuántas has hecho?» cuando algo corta, el recuento de las 12:15, el
-- ayudante que no viene o llega tarde, el recálculo de la producción para el stock, «He hecho menos» entera, parcial y con
-- variedades, «Añadir tarea», los avisos a Administración, el cierre de cada uno, el panel y los permisos.
-- Datos inventados («Prueba73 …», febrero de 2027). Transacción deshecha al final.
begin;
create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_fecha date, p_hora text) returns timestamptz language sql as $$ select motor.en_local(p_fecha, p_hora::time) $$;
create function pg_temp.op() returns uuid language sql as $$ select motor.operario_por_defecto() $$;
create function pg_temp.ay() returns uuid language sql as $$ select '00000000-0000-4000-d000-000000000073'::uuid $$;
create function pg_temp.adm() returns uuid language sql as $$
  select id from public.personas where rol = 'administracion' and activo order by id limit 1 $$;
create function pg_temp.codigo(r jsonb) returns text language sql as $$ select r #>> '{error,codigo}' $$;
create function pg_temp.tarea(p_persona uuid, p_fecha date, p_clave text) returns public.tareas language sql as $$
  select t from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = p_fecha and t.clave = p_clave $$;
create function pg_temp.j(p_persona uuid, p_fecha date) returns uuid language sql as $$
  select id from public.jornadas where persona_id = p_persona and fecha = p_fecha $$;
-- La referencia de una tarea que no está hecha.
create function pg_temp.ref(p_tarea uuid, p_producto text, p_formato text default '4g') returns uuid language sql as $$
  select id from public.tarea_elementos where tarea_id = p_tarea and tipo = 'referencia_produccion' and producto = p_producto
     and formato = p_formato and estado <> 'hecho' limit 1 $$;
create function pg_temp.lista(p_tarea uuid) returns text language sql as $$
  select string_agg(concat_ws(' ', replace(e.producto, 'Prueba73 ', ''), e.formato, e.cantidad_hecha || '/' || e.cantidad, e.estado,
                              case when e.persona_id = pg_temp.ay() then 'ayudante' when e.persona_id is not null then 'responsable' end),
                    ', ' order by e.producto, e.formato, e.lote like 'hecho:%' desc, e.lote, e.cantidad)
    from public.tarea_elementos e where e.tarea_id = p_tarea and e.tipo = 'referencia_produccion' $$;
create function pg_temp.cajas(p_producto text, p_formato text, p_ahora timestamptz) returns integer language sql as $$
  select coalesce(sum(s.esperado), 0)::int from motor.stock_almacen_esperado(p_ahora) s
    join public.catalogo_productos p on p.id = s.producto_id join public.catalogo_formatos f on f.id = s.formato_id
   where s.tipo = 'cajas' and p.nombre = p_producto and f.nombre = p_formato $$;
create function pg_temp.granel(p_producto text, p_ahora timestamptz) returns numeric language sql as $$
  select s.esperado from motor.stock_almacen_esperado(p_ahora) s join public.catalogo_productos p on p.id = s.producto_id
   where s.tipo = 'granel' and p.nombre = p_producto $$;
-- Termina lo que tenga delante y no sea de cajas, hasta que salga la tarea pedida.
create function pg_temp.hasta(p_persona uuid, p_clave text, p_ahora timestamptz) returns jsonb language plpgsql as $$
declare r jsonb; n integer := 0;
begin
  loop
    r := motor.tarea_activa_de(p_persona, p_ahora);
    if r #>> '{tarea,clave}' is null or r #>> '{tarea,clave}' like p_clave or n > 12 then return r; end if;
    if r #>> '{tarea,estado}' = 'pendiente' then perform motor.iniciar_tarea_de(p_persona, (r #>> '{tarea,id}')::uuid, p_ahora); end if;
    perform motor.terminar_tarea_de(p_persona, (r #>> '{tarea,id}')::uuid, null, 'Prueba', p_ahora);
    n := n + 1;
  end loop;
end; $$;
-- Un reparto a Basauri: p_lineas = [[producto, formato, pedido, faltan], …].
create function pg_temp.reparte(p_tipo text, p_fecha date, p_lineas jsonb, p_ahora timestamptz) returns jsonb language sql as $$
  select public.servidor_guardar_reparto(pg_temp.op(), pg_temp.j(pg_temp.op(), p_fecha), p_tipo, 'PRUEBA', md5(p_lineas::text), p_fecha, 'operario', null, '[]',
    (select jsonb_agg(jsonb_build_object('producto', l ->> 0, 'formato', l ->> 1, 'pedido', (l ->> 2)::int, 'faltan', (l ->> 3)::int, 'orden', n))
       from jsonb_array_elements(p_lineas) with ordinality x(l, n)),
    jsonb_build_array(jsonb_build_object('destino_id', (select id from public.centros_trabajo where codigo = 'BASAURI'), 'items',
      (select jsonb_agg(jsonb_build_object('producto', l ->> 0, 'formato', l ->> 1, 'cantidad', (l ->> 2)::int, 'orden', n))
         from jsonb_array_elements(p_lineas) with ordinality x(l, n)))), true, p_ahora) $$;
-- La lista de la producción para el stock que manda el servidor: p_lineas = [[producto, formato, cajas], …].
create function pg_temp.stock(p_fecha date, p_lineas jsonb, p_ahora timestamptz) returns jsonb language sql as $$
  select public.servidor_guardar_stock(pg_temp.op(), pg_temp.j(pg_temp.op(), p_fecha), 'manana', null,
    (select coalesce(jsonb_agg(jsonb_build_object('producto', l ->> 0, 'formato', l ->> 1, 'cajas', (l ->> 2)::int, 'motivo', 'Haz ' || (l ->> 2)) order by n), '[]')
       from jsonb_array_elements(p_lineas) with ordinality x(l, n)), '[]', p_ahora) $$;
create function pg_temp.coge(p_persona uuid, p_ref uuid, p_ahora timestamptz) returns jsonb language sql as $$
  select motor.iniciar_elemento_de(p_persona, p_ref, p_ahora) $$;
create function pg_temp.hace(p_persona uuid, p_ref uuid, p_ahora timestamptz, p_hechas integer default null) returns jsonb language sql as $$
  select motor.terminar_elemento_de(p_persona, p_ref, p_ahora, p_hechas) $$;
create function pg_temp.avisos(p_fecha date) returns text language sql as $$
  select string_agg(r.datos ->> 'asunto', ' | ' order by r.id) from public.registro_eventos r join public.jornadas j on j.id = r.jornada_id
   where r.tipo = 'aviso_administracion' and j.fecha = p_fecha $$;

-- El ayudante, con su cuenta (la de verdad, solo en pruebas), y nadie más en el almacén que el operario de pruebas.
update public.personas set activo = false where rol = 'operario' and id not in (pg_temp.op());
update public.personas set activo = false where rol = 'tienda';
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null,
  '[{"correo": "ayudante73@osasun.invalid", "nombre": "Ayudante Prueba", "rol": "operario", "puesto": "ayudante",
     "horario": [{"dias": [1, 2, 3, 4, 5], "turno": "manana", "inicio": "09:00", "fin": "12:30"}]}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', pg_temp.ay(), 'authenticated', 'authenticated', 'ayudante73@osasun.invalid',
        '{"provider": "google", "providers": ["google"]}', '{}', now(), now());
delete from public.horarios where persona_id = pg_temp.op();
insert into public.horarios (persona_id, dia_semana, turno, hora_inicio, hora_fin)
select pg_temp.op(), d, 'manana', '08:30'::time, '13:00'::time from generate_series(1, 5) d union all
select pg_temp.op(), d, 'tarde', '15:30'::time, '18:30'::time from generate_series(1, 4) d;
insert into public.configuracion (clave, centro_id, valor) values ('correo_administracion', null, '"prueba@osasun.invalid"')
on conflict (clave, centro_id) do update set valor = excluded.valor;
select pg_temp.comprobar('Alta: la cuenta del ayudante entra como operario, puesto ayudante, L–V de 9:00 a 12:30; el responsable sigue siendo el de siempre',
  (select p.rol = 'operario' and p.puesto = 'ayudante' and p.nombre = 'Ayudante Prueba' from public.personas p where p.id = pg_temp.ay())
  and (select count(*) = 5 and min(hora_inicio) = '09:00' and max(hora_fin) = '12:30' from public.horarios where persona_id = pg_temp.ay())
  and pg_temp.op() <> pg_temp.ay()
  and motor.mi_perfil_de(pg_temp.ay()) ->> 'puesto' = 'ayudante' and motor.mi_perfil_de(pg_temp.op()) ->> 'puesto' = 'responsable');

-- Catálogo: Kush y Haze por producto (4g y 10g, con granel) y una categoría que se produce por categoría.
update public.configuracion set valor = 'true' where clave = 'stock_almacen_activo';
do $$
declare
  adm uuid := pg_temp.adm();
  v_cat uuid;
  v_flor uuid;
  v_r uuid;
begin
  perform motor.guardar_categoria_de(adm, null, 'Prueba73 Hash', null, null);
  perform motor.guardar_categoria_de(adm, null, 'Prueba73 Flor', null, null);
  select id into v_cat from public.catalogo_categorias where nombre = 'Prueba73 Hash';
  select id into v_flor from public.catalogo_categorias where nombre = 'Prueba73 Flor';
  perform motor.guardar_formato_de(adm, null, v_cat, '4g', 10, null, null, null);
  perform motor.guardar_formato_de(adm, null, v_cat, '10g', 20, null, null, null);
  perform motor.guardar_formato_de(adm, null, v_flor, '4g', 10, null, null, null);
  perform motor.guardar_producto_de(adm, null, v_cat, n, 'venta',
    (select jsonb_agg(jsonb_build_object('formato_id', id)) from public.catalogo_formatos where categoria_id = v_cat), null, true)
    from unnest(array['Prueba73 Kush', 'Prueba73 Haze']) n;
  perform motor.guardar_producto_de(adm, null, v_flor, n, 'venta',
    (select jsonb_agg(jsonb_build_object('formato_id', id)) from public.catalogo_formatos where categoria_id = v_flor), null, true)
    from unnest(array['Prueba73 Garlic', 'Prueba73 Mango']) n;
  update public.catalogo_categorias set se_produce_por_categoria = true where id = v_flor;
  -- Recuento de la víspera: 0 cajas y 2.000 g de granel de cada uno.
  perform motor.generar_jornada(pg_temp.op(), '2027-02-08');
  insert into public.recuentos_almacen (tarea_id, jornada_id, fecha, persona_id, estado, cajas_id_cliente, cajas_en, gramos_id_cliente, gramos_en)
  select t.id, t.jornada_id, '2027-02-08', pg_temp.op(), 'cerrado', gen_random_uuid(), pg_temp.a('2027-02-08', '18:00'), gen_random_uuid(), pg_temp.a('2027-02-08', '18:00')
    from public.tareas t where t.jornada_id = pg_temp.j(pg_temp.op(), '2027-02-08') and t.contenido = 'recuento' limit 1 returning id into v_r;
  insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, cantidad, contado_en)
  select v_r, 'cajas', pf.producto_id, pf.formato_id, 0, pg_temp.a('2027-02-08', '18:00')
    from public.catalogo_producto_formatos pf join public.catalogo_productos p on p.id = pf.producto_id where p.nombre like 'Prueba73 %'
  union all
  select v_r, 'granel', p.id, null, 2000, pg_temp.a('2027-02-08', '18:00') from public.catalogo_productos p where p.nombre like 'Prueba73 %';
end $$;

-- 1. Martes 9/2: cada uno, lo suyo; y las cajas, los dos a la vez.
do $$
declare
  d date := '2027-02-09';
  op uuid := pg_temp.op();
  ay uuid := pg_temp.ay();
  r jsonb;
  q jsonb;
  v_prod uuid;
  v_cola uuid;
  v_w uuid;
  x uuid;
  v_n bigint;
begin
  perform motor.generar_jornada(op, d);
  perform motor.generar_jornada(ay, d);
  perform pg_temp.comprobar('Las tareas: el recuento de la mañana, del ayudante y a las 12:15; el responsable no lo tiene. Lo demás, del responsable; «Orden y limpieza», de los dos',
    (pg_temp.tarea(ay, d, 'recuento_manana')).hora_programada = pg_temp.a(d, '12:15')
    and (pg_temp.tarea(ay, d, 'recuento_manana')).hora_limite = pg_temp.a(d, '12:30')
    and (pg_temp.tarea(op, d, 'recuento_manana')).id is null
    and (select string_agg(clave, ',' order by clave) from public.tareas where jornada_id = pg_temp.j(ay, d)) = 'cajas,cola_orden,recuento_manana'
    and (pg_temp.tarea(op, d, 'cola_orden')).id is not null and (pg_temp.tarea(op, d, 'recuento_tarde')).id is not null,
    (select string_agg(clave, ',' order by clave) from public.tareas where jornada_id = pg_temp.j(ay, d)));
  v_w := (pg_temp.tarea(ay, d, 'cajas')).id;
  v_cola := (pg_temp.tarea(op, d, 'cola_stock')).id;

  perform motor.empezar_turno_almacen_de(op, pg_temp.a(d, '08:30'));
  v_n := (select count(*) from net.http_request_queue);
  r := motor.empezar_turno_almacen_de(ay, pg_temp.a(d, '09:00'));
  perform pg_temp.comprobar('El ayudante empieza sin reparto preparado: se pide sola la producción para el stock y le sale «Producción de cajas», sin esperar a lo primero de la mañana del responsable',
    r #>> '{tarea,clave}' = 'cajas' and r #>> '{tarea,cajas_de}' = 'cola_stock' and r #>> '{tarea,contenido}' = 'produccion_reparto'
    and r ->> 'puesto' = 'ayudante' and (select count(*) from net.http_request_queue) = v_n + 1
    and exists (select 1 from motor.solicitudes_servidor where persona_id = op and funcion = 'lista_stock' and creada_en = now()), r::text);
  perform pg_temp.stock(d, '[["Prueba73 Kush", "4g", 20], ["Prueba73 Haze", "4g", 8]]', pg_temp.a(d, '09:01'));
  r := motor.tarea_activa_de(ay, pg_temp.a(d, '09:01'));
  perform pg_temp.comprobar('… con las referencias de la lista, libres, y el título de la de verdad',
    jsonb_array_length(r #> '{tarea,elementos}') = 2 and r #>> '{tarea,titulo}' = (pg_temp.tarea(op, d, 'cola_stock')).titulo
    and r #>> '{tarea,elementos,0,de_otro}' = 'false', r::text);
  r := pg_temp.coge(ay, pg_temp.ref(v_cola, 'Prueba73 Kush'), pg_temp.a(d, '09:02'));
  perform pg_temp.comprobar('El ayudante coge una: su tarea pasa a en curso y la del responsable no cambia',
    r #>> '{elemento,estado}' = 'en_curso' and (pg_temp.tarea(ay, d, 'cajas')).estado = 'en_curso'
    and (pg_temp.tarea(op, d, 'cola_stock')).estado = 'pendiente' and r #>> '{tarea_activa,pregunta}' is null, r::text);

  -- El reparto: primero. El ayudante termina lo que tiene y pasa a él.
  r := pg_temp.hasta(op, 'pegar_reparto', pg_temp.a(d, '09:03'));
  perform pg_temp.reparte('reparto', d, '[["Prueba73 Kush", "4g", 10, 10], ["Prueba73 Haze", "10g", 6, 6], ["Prueba73 Haze", "4g", 4, 4]]', pg_temp.a(d, '09:05'));
  v_prod := (pg_temp.tarea(op, d, 'produccion_reparto')).id;
  r := pg_temp.hace(ay, pg_temp.ref(v_cola, 'Prueba73 Kush'), pg_temp.a(d, '09:20'));
  perform pg_temp.comprobar('Con el reparto preparado, al terminar la referencia le sale la producción del reparto',
    r #>> '{tarea_activa,tarea,cajas_de}' = 'produccion_reparto' and jsonb_array_length(r #> '{tarea_activa,tarea,elementos}') = 3, r::text);
  perform pg_temp.comprobar('Queda quién la hizo y cuánto tardó, y las 20 están en el stock con su granel',
    (select persona_id = ay and iniciado_en = pg_temp.a(d, '09:02') and terminado_en = pg_temp.a(d, '09:20') from public.tarea_elementos
      where tarea_id = v_cola and producto = 'Prueba73 Kush')
    and pg_temp.cajas('Prueba73 Kush', '4g', pg_temp.a(d, '09:21')) = 20 and pg_temp.granel('Prueba73 Kush', pg_temp.a(d, '09:21')) = 1920);

  r := motor.tarea_activa_de(op, pg_temp.a(d, '09:21'));
  x := pg_temp.ref(v_prod, 'Prueba73 Kush');
  r := pg_temp.coge(op, x, pg_temp.a(d, '09:21'));
  q := motor.tarea_activa_de(ay, pg_temp.a(d, '09:21'));
  perform pg_temp.comprobar('Los dos en la misma producción: la que tiene el responsable le sale al ayudante «En proceso · Nombre» y no la puede coger',
    (select e ->> 'de_otro' = 'true' and e ->> 'estado_texto' = 'En proceso · ' || (select nombre from public.personas where id = op)
       from jsonb_array_elements(q #> '{tarea,elementos}') e where e ->> 'id' = x::text)
    and pg_temp.codigo(pg_temp.coge(ay, x, pg_temp.a(d, '09:21'))) = 'LA_TIENE_OTRO'
    and pg_temp.codigo(pg_temp.hace(ay, x, pg_temp.a(d, '09:21'))) = 'LA_TIENE_OTRO', q::text);
  r := pg_temp.coge(ay, pg_temp.ref(v_prod, 'Prueba73 Haze', '10g'), pg_temp.a(d, '09:22'));
  perform pg_temp.comprobar('El ayudante coge otra de la misma lista; una sola a la vez cada uno',
    r #>> '{elemento,estado}' = 'en_curso'
    and pg_temp.codigo(pg_temp.coge(ay, pg_temp.ref(v_prod, 'Prueba73 Haze'), pg_temp.a(d, '09:22'))) = 'OTRO_ELEMENTO_EN_CURSO'
    and pg_temp.codigo(pg_temp.coge(op, pg_temp.ref(v_prod, 'Prueba73 Haze', '10g'), pg_temp.a(d, '09:22'))) = 'LA_TIENE_OTRO', r::text);

  -- «He hecho menos» en el reparto: lo que falta queda en la lista, libre para quien la coja.
  perform pg_temp.comprobar('«He hecho menos»: de 1 a las pedidas',
    pg_temp.codigo(pg_temp.hace(op, x, pg_temp.a(d, '09:30'), 11)) = 'CANTIDAD_FUERA_DE_RANGO'
    and pg_temp.codigo(pg_temp.hace(op, x, pg_temp.a(d, '09:30'), -1)) = 'CANTIDAD_FUERA_DE_RANGO');
  r := pg_temp.hace(op, x, pg_temp.a(d, '09:30'), 6);
  perform pg_temp.comprobar('… 6 de 10: cuentan 6 en el stock, con su granel, y quedan 4 libres en la lista',
    pg_temp.lista(v_prod) = 'Haze 10g 0/6 en_curso ayudante, Haze 4g 0/4 pendiente, Kush 4g 6/6 hecho responsable, Kush 4g 0/4 pendiente'
    and pg_temp.cajas('Prueba73 Kush', '4g', pg_temp.a(d, '09:31')) = 26 and pg_temp.granel('Prueba73 Kush', pg_temp.a(d, '09:31')) = 1896
    and (select motivo from public.tarea_elementos where id = x) = 'Pedía 10: hechas 6.'
    and (select motivo from public.tarea_elementos where id = pg_temp.ref(v_prod, 'Prueba73 Kush')) = 'Quedan 4 de 10.', pg_temp.lista(v_prod));
  r := pg_temp.hace(op, x, pg_temp.a(d, '09:31'), 6);
  perform pg_temp.comprobar('Repetir la misma respuesta no apunta otra vez',
    not r ? 'error' and pg_temp.cajas('Prueba73 Kush', '4g', pg_temp.a(d, '09:31')) = 26, r::text);

  -- El reparto corregido con una partida: cuenta lo apartado.
  perform pg_temp.reparte('reparto', d, '[["Prueba73 Kush", "4g", 12, 12], ["Prueba73 Haze", "10g", 6, 6], ["Prueba73 Haze", "4g", 4, 4]]', pg_temp.a(d, '09:32'));
  perform pg_temp.comprobar('Si se corrige el reparto (12 en vez de 10), de la partida faltan 6; lo que tiene el ayudante no se toca',
    pg_temp.lista(v_prod) = 'Haze 10g 0/6 en_curso ayudante, Haze 4g 0/4 pendiente, Kush 4g 6/6 hecho responsable, Kush 4g 0/6 pendiente', pg_temp.lista(v_prod));

  r := pg_temp.coge(op, pg_temp.ref(v_prod, 'Prueba73 Haze'), pg_temp.a(d, '09:33'));
  r := pg_temp.hace(op, pg_temp.ref(v_prod, 'Prueba73 Haze'), pg_temp.a(d, '09:38'));
  r := pg_temp.hace(ay, pg_temp.ref(v_prod, 'Prueba73 Haze', '10g'), pg_temp.a(d, '09:40'));
  r := pg_temp.coge(ay, pg_temp.ref(v_prod, 'Prueba73 Kush'), pg_temp.a(d, '09:41'));
  q := motor.tarea_activa_de(op, pg_temp.a(d, '09:42'));
  perform pg_temp.comprobar('La última la tiene el ayudante: el responsable no se queda parado, ya puede llenar las bolsas',
    q #>> '{tarea,clave}' = 'bolsas' and (select estado from public.tareas where id = v_prod) = 'pendiente', q::text);
  r := motor.iniciar_tarea_de(op, (pg_temp.tarea(op, d, 'bolsas')).id, pg_temp.a(d, '09:43'));
  perform motor.marcar_cajas_de(op, e.id, e.cantidad, pg_temp.a(d, '09:44')) from public.tarea_elementos e where e.tarea_id = (pg_temp.tarea(op, d, 'bolsas')).id;
  q := motor.tarea_activa_de(op, pg_temp.a(d, '10:46'));
  perform pg_temp.comprobar('… pero el reparto no sale con una referencia a medias', q #>> '{tarea,clave}' is distinct from 'salida_reparto', q::text);
  r := pg_temp.hace(ay, pg_temp.ref(v_prod, 'Prueba73 Kush'), pg_temp.a(d, '10:47'));
  q := motor.tarea_activa_de(op, pg_temp.a(d, '10:47'));
  perform pg_temp.comprobar('Al terminarla el ayudante, la producción queda hecha (con lo que ha hecho él) y sale el reparto',
    (select estado = 'hecha' and resultado = '22 cajas (Ayudante Prueba 12)' from public.tareas where id = v_prod)
    and (pg_temp.tarea(op, d, 'bolsas')).estado = 'hecha' and q #>> '{tarea,clave}' = 'salida_reparto',
    (select resultado from public.tareas where id = v_prod) || q::text);

  -- Recuento de las 12:15 con una referencia a medias.
  perform motor.iniciar_tarea_de(op, (pg_temp.tarea(op, d, 'salida_reparto')).id, pg_temp.a(d, '10:48'));
  v_cola := (pg_temp.tarea(op, d, 'cola_stock')).id;
  r := motor.tarea_activa_de(ay, pg_temp.a(d, '10:49'));
  perform pg_temp.stock(d, '[["Prueba73 Haze", "4g", 9], ["Prueba73 Kush", "10g", 20]]', pg_temp.a(d, '10:49'));
  r := pg_temp.coge(ay, pg_temp.ref(v_cola, 'Prueba73 Kush', '10g'), pg_temp.a(d, '12:00'));
  perform pg_temp.comprobar('Antes de las 12:15 no hay pregunta', motor.tarea_activa_de(ay, pg_temp.a(d, '12:14')) ->> 'pregunta' is null);
  r := motor.tarea_activa_de(ay, pg_temp.a(d, '12:15'));
  perform pg_temp.comprobar('A las 12:15, con una referencia a medias: primero «¿Cuántas has hecho?»; la tarea sigue siendo la de las cajas',
    r #>> '{pregunta,tipo}' = 'cuantas_hechas' and r #>> '{pregunta,pedidas}' = '20' and r #>> '{pregunta,texto}' = '¿Cuántas has hecho de Prueba73 Kush 10g?'
    and r #>> '{pregunta,motivo}' like 'Ahora toca: Recuento de stock%' and r #>> '{pregunta,elemento_id}' = pg_temp.ref(v_cola, 'Prueba73 Kush', '10g')::text
    and r #>> '{tarea,clave}' = 'cajas', r::text);
  v_n := (select count(*) from net.http_request_queue);
  r := pg_temp.hace(ay, pg_temp.ref(v_cola, 'Prueba73 Kush', '10g'), pg_temp.a(d, '12:16'), 15);
  perform pg_temp.comprobar('… hechas 15 de 20 (el caso del 30/12): 15 en el stock, lo que falta se recalcula y sigue con el recuento',
    r #>> '{tarea_activa,tarea,clave}' = 'recuento_manana' and r #>> '{tarea_activa,pregunta}' is null
    and pg_temp.cajas('Prueba73 Kush', '10g', pg_temp.a(d, '12:17')) = 15
    and (select count(*) from net.http_request_queue) = v_n + 1
    and pg_temp.lista(v_cola) like '%Kush 10g 15/15 hecho ayudante%' and pg_temp.lista(v_cola) not like '%pendiente%',
    r::text || pg_temp.lista(v_cola));
  perform pg_temp.comprobar('… y el motivo de la pausa queda apuntado en su tarea',
    (pg_temp.tarea(ay, d, 'cajas')).estado = 'pendiente'
    and exists (select 1 from public.registro_eventos where tipo = 'tarea_pausada' and tarea_id = v_w and (datos ->> 'a_las')::timestamptz = pg_temp.a(d, '12:16')));
  perform pg_temp.stock(d, '[["Prueba73 Kush", "10g", 5]]', pg_temp.a(d, '12:17'));

  -- El recuento es suyo; al cerrarlo, el ayudante acaba.
  r := motor.iniciar_tarea_de(ay, (pg_temp.tarea(ay, d, 'recuento_manana')).id, pg_temp.a(d, '12:17'));
  perform pg_temp.comprobar('El recuento de la mañana le sale con sus líneas y lo hace él', r #> '{tarea_activa,tarea,recuento}' is not null and not r ? 'error', r::text);
  perform motor.terminar_tarea_de(ay, (pg_temp.tarea(ay, d, 'recuento_manana')).id, null, 'Prueba', pg_temp.a(d, '12:25'));
  r := motor.fin_turno_almacen_de(ay, false, pg_temp.a(d, '12:30'));
  perform pg_temp.comprobar('Fin de turno del ayudante: su cierre, con las cajas que ha hecho él y sus minutos',
    r ->> 'cierre' is not null and (
      select c.contenido ->> 'operario' = 'Ayudante Prueba' and e ->> 'titulo' = 'Producción de cajas' and e ->> 'cajas' = '47'
             and jsonb_array_length(e -> 'hecho') = 4 and e #>> '{hecho,0,minutos}' = '18'
        from public.cierres c, jsonb_array_elements(c.contenido -> 'empezado') e where c.id = (r ->> 'cierre')::uuid),
    (select contenido::text from public.cierres where id = (r ->> 'cierre')::uuid));
  q := motor.estado_actual_de(pg_temp.a(d, '12:31'));
  perform pg_temp.comprobar('El panel ve a los dos: puesto, lo que ha hecho cada uno y para qué',
    jsonb_array_length(q -> 'operarios') = 2 and q #>> '{operarios,0,puesto}' = 'responsable' and q #>> '{operarios,1,nombre}' = 'Ayudante Prueba'
    and jsonb_array_length(q #> '{operarios,1,cajas_hechas}') = 4 and jsonb_array_length(q #> '{operarios,0,cajas_hechas}') = 2
    and q #>> '{operarios,1,cajas_hechas,3,cajas}' = '15' and q #>> '{operarios,1,cajas_hechas,3,pedidas}' = '20', q -> 'operarios' #>> '{}');
  r := motor.contenido_cierre(pg_temp.j(op, d), 'manana', pg_temp.a(d, '13:00'));
  perform pg_temp.comprobar('En el cierre del responsable no salen como suyas las cajas del ayudante',
    not exists (select 1 from jsonb_array_elements(r -> 'empezado') e where e ->> 'titulo' = (pg_temp.tarea(op, d, 'cola_stock')).titulo), (r -> 'empezado')::text);
  perform pg_temp.comprobar('El histórico del día trae los cierres de los dos',
    (select string_agg(c ->> 'operario', ',') from jsonb_array_elements(motor.historico_dia_de(d) -> 'cierres') c) = 'Ayudante Prueba');
end $$;

-- 2. Miércoles 10/2: el ayudante no viene y llega tarde.
do $$
declare
  d date := '2027-02-10';
  op uuid := pg_temp.op();
  ay uuid := pg_temp.ay();
  r jsonb;
begin
  perform motor.empezar_turno_almacen_de(op, pg_temp.a(d, '08:30'));
  perform motor.vigilar_almacen(pg_temp.a(d, '09:25'));
  perform pg_temp.comprobar('Antes de las 9:30, nada cambia', pg_temp.avisos(d) is null and (pg_temp.tarea(op, d, 'recuento_manana')).id is null);
  perform motor.vigilar_almacen(pg_temp.a(d, '09:30'));
  perform motor.vigilar_almacen(pg_temp.a(d, '09:35'));
  perform pg_temp.comprobar('A las 9:30 sin empezar: el recuento pasa al responsable, a las 12:45, y Administración recibe un aviso (uno)',
    (pg_temp.tarea(op, d, 'recuento_manana')).hora_programada = pg_temp.a(d, '12:45') and (pg_temp.tarea(op, d, 'recuento_manana')).estado = 'pendiente'
    and (pg_temp.tarea(ay, d, 'recuento_manana')).retirada_por_condicion and pg_temp.avisos(d) = 'Ayudante Prueba no ha empezado el turno'
    and exists (select 1 from motor.correos m join public.registro_eventos e on e.id::text = m.ref where m.tipo = 'aviso_almacen' and e.jornada_id = pg_temp.j(ay, d))
    and motor.estado_actual_de(pg_temp.a(d, '09:36')) #>> '{avisos_operarios,0,texto}' like 'A las 09:30 Ayudante Prueba no ha empezado el turno (entra a las 09:00).%Pasa a %Recuento de stock%',
    coalesce(pg_temp.avisos(d), '') || (motor.estado_actual_de(pg_temp.a(d, '09:36')) -> 'avisos_operarios')::text);
  perform pg_temp.comprobar('El correo del aviso se puede enviar', (
    select public.servidor_correo_reclamar('aviso_almacen', m.ref) ->> 'asunto' = 'Ayudante Prueba no ha empezado el turno'
      from motor.correos m join public.registro_eventos e on e.id::text = m.ref where m.tipo = 'aviso_almacen' and e.jornada_id = pg_temp.j(ay, d)));
  r := motor.empezar_turno_almacen_de(ay, pg_temp.a(d, '10:10'));
  perform pg_temp.comprobar('Llega a las 10:10: le vuelve el recuento de las 12:15 y al responsable se le quita',
    (pg_temp.tarea(ay, d, 'recuento_manana')).estado = 'pendiente' and (pg_temp.tarea(ay, d, 'recuento_manana')).hora_programada = pg_temp.a(d, '12:15')
    and (pg_temp.tarea(op, d, 'recuento_manana')).retirada_por_condicion, r::text);
  perform motor.vigilar_almacen(pg_temp.a(d, '10:15'));
  perform pg_temp.comprobar('… y no se vuelve a avisar', pg_temp.avisos(d) = 'Ayudante Prueba no ha empezado el turno');

  -- Jueves 11/2: llega cuando el responsable ya ha empezado el recuento.
  d := '2027-02-11';
  perform motor.empezar_turno_almacen_de(op, pg_temp.a(d, '08:30'));
  perform motor.vigilar_almacen(pg_temp.a(d, '09:30'));
  update public.tareas set estado = 'en_curso', iniciada_en = pg_temp.a(d, '11:00') where id = (pg_temp.tarea(op, d, 'recuento_manana')).id;
  perform motor.empezar_turno_almacen_de(ay, pg_temp.a(d, '11:05'));
  perform pg_temp.comprobar('Si el responsable ya lo ha empezado, se queda con él',
    (pg_temp.tarea(op, d, 'recuento_manana')).estado = 'en_curso' and (pg_temp.tarea(ay, d, 'recuento_manana')).retirada_por_condicion);
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a(d, '11:10') where id = (pg_temp.tarea(op, d, 'recuento_manana')).id;
end $$;

-- 3. Viernes 12/2: la limpieza de resinas; un día que el ayudante no trabaja, todo para el responsable.
do $$
declare
  d date := '2027-02-12';
  op uuid := pg_temp.op();
  ay uuid := pg_temp.ay();
  r jsonb;
begin
  perform motor.empezar_turno_almacen_de(op, pg_temp.a(d, '08:30'));
  perform motor.empezar_turno_almacen_de(ay, pg_temp.a(d, '09:00'));
  perform pg_temp.comprobar('El viernes, la limpieza de la estación de resinas es del ayudante',
    (pg_temp.tarea(ay, d, 'limpieza_resinas')).estado = 'pendiente' and (pg_temp.tarea(op, d, 'limpieza_resinas')).id is null);
  perform pg_temp.stock(d, '[["Prueba73 Haze", "4g", 5]]', pg_temp.a(d, '09:01'));
  r := motor.tarea_activa_de(ay, pg_temp.a(d, '09:01'));
  perform pg_temp.comprobar('… pero antes las cajas', r #>> '{tarea,clave}' = 'cajas', r::text);
  perform pg_temp.coge(ay, pg_temp.ref((pg_temp.tarea(op, d, 'cola_stock')).id, 'Prueba73 Haze'), pg_temp.a(d, '09:02'));
  r := pg_temp.hace(ay, pg_temp.ref((pg_temp.tarea(op, d, 'cola_stock')).id, 'Prueba73 Haze'), pg_temp.a(d, '09:10'));
  perform pg_temp.comprobar('… y, cuando no quedan, la limpieza', r #>> '{tarea_activa,tarea,clave}' = 'limpieza_resinas', r::text);
  perform motor.iniciar_tarea_de(ay, (pg_temp.tarea(ay, d, 'limpieza_resinas')).id, pg_temp.a(d, '09:11'));
  r := motor.terminar_tarea_de(ay, (pg_temp.tarea(ay, d, 'limpieza_resinas')).id, null, null, pg_temp.a(d, '09:40'));
  perform pg_temp.comprobar('Sin nada más que hacer, «Orden y limpieza»', r #>> '{tarea_activa,tarea,clave}' = 'cola_orden', r::text);

  d := '2027-02-15';
  delete from public.horarios where persona_id = ay and dia_semana = 1;
  perform motor.generar_jornada(op, d);
  perform motor.vigilar_almacen(pg_temp.a(d, '09:40'));
  perform pg_temp.comprobar('Un día que no trabaja: el recuento, del responsable a las 12:45, sin aviso',
    (pg_temp.tarea(op, d, 'recuento_manana')).hora_programada = pg_temp.a(d, '12:45') and pg_temp.avisos(d) is null and pg_temp.j(ay, d) is null);

  -- El primer día: la jornada del responsable ya estaba hecha cuando el ayudante entra por primera vez.
  d := '2027-02-18';
  delete from public.horarios where persona_id = ay and dia_semana = 4;
  perform motor.generar_jornada(op, d);
  insert into public.horarios (persona_id, dia_semana, turno, hora_inicio, hora_fin)
  select ay, x, 'manana', '09:00'::time, '12:30'::time from unnest(array[1, 4]) x;
  perform pg_temp.comprobar('El primer día: antes de empezar, el recuento aún está en la jornada del responsable', (pg_temp.tarea(op, d, 'recuento_manana')).estado = 'pendiente');
  perform motor.empezar_turno_almacen_de(ay, pg_temp.a(d, '09:02'));
  perform pg_temp.comprobar('… y en cuanto empieza, pasa al ayudante',
    (pg_temp.tarea(op, d, 'recuento_manana')).retirada_por_condicion and (pg_temp.tarea(ay, d, 'recuento_manana')).hora_programada = pg_temp.a(d, '12:15'));
end $$;

-- 4. Martes 16/2: las cajas de todo (reposición extra, envío, pedido), lo que corta y el recálculo.
do $$
declare
  d date := '2027-02-16';
  op uuid := pg_temp.op();
  ay uuid := pg_temp.ay();
  bas uuid := (select id from public.centros_trabajo where codigo = 'BASAURI');
  r jsonb;
  q jsonb;
  v_cola uuid;
  v_extra uuid;
  v_envio uuid;
  v_tped uuid;
  x uuid;
  v_datos jsonb;
begin
  perform motor.empezar_turno_almacen_de(op, pg_temp.a(d, '08:30'));
  perform motor.empezar_turno_almacen_de(ay, pg_temp.a(d, '09:00'));
  v_cola := (pg_temp.tarea(op, d, 'cola_stock')).id;
  perform pg_temp.stock(d, '[["Prueba73 Kush", "4g", 20], ["Prueba73 Haze", "4g", 8]]', pg_temp.a(d, '09:01'));
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a(d, '09:02') where jornada_id = pg_temp.j(op, d) and clave in ('revision_inicial', 'pegar_reparto');
  r := pg_temp.coge(op, pg_temp.ref(v_cola, 'Prueba73 Haze'), pg_temp.a(d, '09:03'));
  r := public.servidor_guardar_reposicion_extra(pg_temp.adm(), pg_temp.j(op, d), 'PRUEBA', 'prueba73', d, null, '[]',
    '[{"producto": "Prueba73 Kush", "formato": "10g", "pedido": 30, "faltan": 7, "orden": 1}, {"producto": "Prueba73 Haze", "formato": "10g", "pedido": 9, "faltan": 9, "orden": 2}]',
    jsonb_build_array(jsonb_build_object('destino_id', bas, 'items',
      '[{"producto": "Prueba73 Kush", "formato": "10g", "cantidad": 30}, {"producto": "Prueba73 Haze", "formato": "10g", "cantidad": 9}]'::jsonb)),
    gen_random_uuid(), pg_temp.a(d, '09:05'));
  v_extra := (r #>> '{tareas,bolsas}')::uuid;
  r := motor.tarea_activa_de(op, pg_temp.a(d, '09:05'));
  perform pg_temp.comprobar('Llega una urgente (reposición extra) con una referencia a medias: también le pregunta al responsable',
    r #>> '{pregunta,tipo}' = 'cuantas_hechas' and r #>> '{pregunta,motivo}' like 'Ahora toca: Prepara la reposición extra%' and r #>> '{tarea,clave}' = 'cola_stock', r::text);
  r := pg_temp.hace(op, pg_temp.ref(v_cola, 'Prueba73 Haze'), pg_temp.a(d, '09:06'), 0);
  perform pg_temp.comprobar('… «ninguna»: queda libre como estaba y pasa a la reposición extra',
    r #>> '{tarea_activa,tarea,clave}' like 'reposicion_extra:%' and pg_temp.lista(v_cola) like 'Haze 4g 0/8 pendiente%', r::text || pg_temp.lista(v_cola));
  q := motor.tarea_activa_de(ay, pg_temp.a(d, '09:06'));
  perform pg_temp.comprobar('Las cajas de la reposición extra le salen también al ayudante (solo las cajas, no la bolsa)',
    q #>> '{tarea,cajas_de}' like 'reposicion_extra:%' and jsonb_array_length(q #> '{tarea,elementos}') = 2, q::text);
  perform pg_temp.coge(ay, pg_temp.ref(v_extra, 'Prueba73 Kush', '10g'), pg_temp.a(d, '09:07'));
  perform pg_temp.coge(op, pg_temp.ref(v_extra, 'Prueba73 Haze', '10g'), pg_temp.a(d, '09:07'));
  perform pg_temp.hace(op, pg_temp.ref(v_extra, 'Prueba73 Haze', '10g'), pg_temp.a(d, '09:15'));
  perform motor.marcar_cajas_de(op, e.id, e.cantidad, pg_temp.a(d, '09:20')) from public.tarea_elementos e where e.tarea_id = v_extra and e.tipo = 'caja_bolsa';
  perform pg_temp.comprobar('La reposición extra no sale mientras el ayudante tenga una a medias', (select estado from public.tareas where id = v_extra) <> 'hecha');
  r := pg_temp.hace(ay, pg_temp.ref(v_extra, 'Prueba73 Kush', '10g'), pg_temp.a(d, '09:21'));
  perform pg_temp.comprobar('… y al terminarla sale; él sigue con las de la lista del stock',
    (select estado from public.tareas where id = v_extra) = 'hecha' and r #>> '{tarea_activa,tarea,cajas_de}' = 'cola_stock', r::text);

  -- Un envío y un pedido de Nacex para la tarde: las cajas se adelantan por la mañana.
  perform pg_temp.reparte('envio', d, '[["Prueba73 Haze", "4g", 12, 12]]', pg_temp.a(d, '09:25'));
  v_envio := (pg_temp.tarea(op, d, 'preparar_envio')).id;
  q := motor.tarea_activa_de(ay, pg_temp.a(d, '09:25'));
  perform pg_temp.comprobar('Las cajas de un envío de la tarde le salen ya por la mañana, antes que las del stock', q #>> '{tarea,cajas_de}' = 'preparar_envio', q::text);
  perform pg_temp.coge(ay, pg_temp.ref(v_envio, 'Prueba73 Haze'), pg_temp.a(d, '09:26'));
  perform pg_temp.hace(ay, pg_temp.ref(v_envio, 'Prueba73 Haze'), pg_temp.a(d, '09:40'));
  perform pg_temp.comprobar('… hechas, el envío sigue pendiente para el responsable (la bolsa es suya)',
    (select estado from public.tareas where id = v_envio) = 'pendiente' and pg_temp.lista(v_envio) = 'Haze 4g 12/12 hecho ayudante');

  r := public.servidor_guardar_pedido_cliente(pg_temp.adm(), gen_random_uuid(), 'Cliente Prueba73', 'nacex', null, 'Calle Prueba 1',
    '[{"producto": "Prueba73 Kush", "formato": "4g", "cantidad": 32}]', d, pg_temp.j(op, d), null,
    '[{"producto": "Prueba73 Kush", "formato": "4g", "cantidad": 32, "coge": 20, "haz": 12, "orden": 1}]', pg_temp.a(d, '09:41'));
  select id into v_tped from public.tareas where jornada_id = pg_temp.j(op, d) and clave like 'pedido_nacex:%';
  q := motor.tarea_activa_de(ay, pg_temp.a(d, '09:42'));
  perform pg_temp.comprobar('De un pedido de cliente, solo las que hay que hacer (coge 20 del almacén, haz 12)',
    q #>> '{tarea,cajas_de}' like 'pedido_nacex:%' and q #>> '{tarea,elementos,0,cantidad}' = '12' and q #>> '{tarea,elementos,0,por_hacer}' = '12'
    and (select calculo ->> 'coge' = '20' from public.tarea_elementos where tarea_id = v_tped), q::text || pg_temp.lista(v_tped));
  perform pg_temp.coge(ay, pg_temp.ref(v_tped, 'Prueba73 Kush'), pg_temp.a(d, '09:43'));
  perform pg_temp.hace(ay, pg_temp.ref(v_tped, 'Prueba73 Kush'), pg_temp.a(d, '09:50'), 5);
  perform pg_temp.comprobar('… 5 de 12: cuentan 5 y en la línea quedan las 20 del almacén y 7 por hacer',
    pg_temp.lista(v_tped) = 'Kush 4g 5/5 hecho ayudante, Kush 4g 0/27 pendiente'
    and (select motivo from public.tarea_elementos where id = pg_temp.ref(v_tped, 'Prueba73 Kush')) = 'Coge 20 del almacén y haz 7', pg_temp.lista(v_tped));
  perform pg_temp.coge(ay, pg_temp.ref(v_tped, 'Prueba73 Kush'), pg_temp.a(d, '09:51'));
  perform pg_temp.hace(ay, pg_temp.ref(v_tped, 'Prueba73 Kush'), pg_temp.a(d, '09:55'));
  perform pg_temp.comprobar('Con todas las cajas hechas, el pedido de Nacex no se cierra: lo prepara el responsable',
    (select estado from public.tareas where id = v_tped) = 'pendiente' and not exists (select 1 from public.tarea_elementos where tarea_id = v_tped and estado <> 'hecho'));
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a(d, '09:57') where id = v_tped;
  perform pg_temp.comprobar('… y al cerrarlo salen las 32 del almacén, habiendo hecho 12',
    pg_temp.cajas('Prueba73 Kush', '4g', pg_temp.a(d, '09:56')) - pg_temp.cajas('Prueba73 Kush', '4g', pg_temp.a(d, '09:58')) = 32
    and pg_temp.cajas('Prueba73 Kush', '4g', pg_temp.a(d, '09:56')) - pg_temp.cajas('Prueba73 Kush', '4g', pg_temp.a(d, '09:42')) = 12);

  -- Recálculo con una referencia cogida.
  perform motor.tarea_activa_de(ay, pg_temp.a(d, '09:58'));  -- al volver a ella, se pide otra vez sola
  perform pg_temp.stock(d, '[["Prueba73 Kush", "4g", 20], ["Prueba73 Haze", "4g", 8]]', pg_temp.a(d, '09:59'));
  perform pg_temp.coge(ay, pg_temp.ref(v_cola, 'Prueba73 Kush'), pg_temp.a(d, '10:00'));
  v_datos := motor.datos_hoja_app(pg_temp.a(d, '10:01'));
  q := public.servidor_stock_app(pg_temp.a(d, '10:01'), true);
  perform pg_temp.comprobar('Recálculo: lo cogido cuenta como hecho (20 cajas más y 80 g menos de granel); para el reparto, no',
    (select (c ->> 'contador')::numeric from jsonb_array_elements(q -> 'conteo') c where c ->> 'producto' = 'Prueba73 Kush' and c ->> 'formato' = '4g')
      = (select (c ->> 'contador')::numeric + 20 from jsonb_array_elements(v_datos -> 'conteo') c where c ->> 'producto' = 'Prueba73 Kush' and c ->> 'formato' = '4g')
    and (select (c ->> 'granel')::numeric from jsonb_array_elements(q -> 'productos') c where c ->> 'nombre' = 'Prueba73 Kush')
      = (select (c ->> 'granel')::numeric - 80 from jsonb_array_elements(v_datos -> 'productos') c where c ->> 'nombre' = 'Prueba73 Kush')
    and public.servidor_stock_app(pg_temp.a(d, '10:01')) = jsonb_build_object('activo', true) || v_datos);
  perform motor.pedir_lista_stock(op, v_cola, pg_temp.a(d, '10:02'), true);
  perform pg_temp.comprobar('… se quita solo lo libre', pg_temp.lista(v_cola) = 'Kush 4g 0/20 en_curso ayudante', pg_temp.lista(v_cola));
  perform pg_temp.stock(d, '[["Prueba73 Kush", "4g", 9], ["Prueba73 Haze", "10g", 3]]', pg_temp.a(d, '10:03'));
  perform pg_temp.comprobar('… y la cogida no se repite en la lista nueva', pg_temp.lista(v_cola) = 'Haze 10g 0/3 pendiente, Kush 4g 0/20 en_curso ayudante', pg_temp.lista(v_cola));

  -- Un problema con una referencia a medias.
  r := motor.abrir_problema_de(ay, gen_random_uuid(), (pg_temp.tarea(ay, d, 'cajas')).id, 'falta_material', 'No quedan cajas vacías', pg_temp.a(d, '10:10'));
  perform pg_temp.comprobar('Un problema corta: pregunta cuántas antes de seguir',
    r #>> '{tarea_activa,pregunta,motivo}' = 'Hay un problema abierto.' and r #>> '{tarea_activa,pregunta,pedidas}' = '20', r::text);
  r := pg_temp.hace(ay, pg_temp.ref(v_cola, 'Prueba73 Kush'), pg_temp.a(d, '10:11'), 4);
  perform pg_temp.comprobar('… apunta 4 y sale lo siguiente', r #>> '{tarea_activa,pregunta}' is null and pg_temp.lista(v_cola) like '%Kush 4g 4/4 hecho ayudante%'
    and r #>> '{tarea_activa,tarea,clave}' is distinct from 'cajas', r::text);
  perform motor.resolver_problema_de(ay, (select id from public.problemas where persona_id = ay), 'Ya hay', pg_temp.a(d, '10:15'));

  -- Salida del reparto con una referencia a medias (el responsable).
  perform pg_temp.stock(d, '[["Prueba73 Haze", "10g", 6], ["Prueba73 Flor", "4g", 10], ["Prueba73 Kush", "10g", 5]]', pg_temp.a(d, '10:16'));
  insert into public.tareas (jornada_id, clave, origen, titulo, obligatoria, disponible_desde, hora_programada, no_terminada, orden)
  select pg_temp.j(op, d), 'salida_reparto', 'plantilla', 'Salida del reparto', true, pg_temp.a(d, '10:45'), pg_temp.a(d, '10:45'), 'nada', 50
  on conflict (jornada_id, clave) do update set estado = 'pendiente', retirada_por_condicion = false;
  r := pg_temp.hasta(op, 'cola_stock', pg_temp.a(d, '10:17'));
  perform pg_temp.stock(d, '[["Prueba73 Haze", "10g", 6], ["Prueba73 Flor", "4g", 10], ["Prueba73 Kush", "10g", 5]]', pg_temp.a(d, '10:18'));
  r := pg_temp.coge(op, pg_temp.ref(v_cola, 'Prueba73 Haze', '10g'), pg_temp.a(d, '10:40'));
  r := motor.tarea_activa_de(op, pg_temp.a(d, '10:45'));
  perform pg_temp.comprobar('La hora de la salida con una referencia a medias: le pregunta cuántas',
    r #>> '{pregunta,motivo}' = 'Ahora toca: Salida del reparto.' and r #>> '{pregunta,pedidas}' = '6', r::text);
  r := pg_temp.hace(op, pg_temp.ref(v_cola, 'Prueba73 Haze', '10g'), pg_temp.a(d, '10:46'), 6);
  perform pg_temp.comprobar('… todas, y sale el reparto', r #>> '{tarea_activa,tarea,clave}' = 'salida_reparto' and r #>> '{tarea_activa,pregunta}' is null
    and pg_temp.lista(v_cola) not like '%hecho:%', r::text);

  -- «He hecho menos» con variedades (se produce por categoría).
  r := motor.tarea_activa_de(ay, pg_temp.a(d, '10:47'));
  x := pg_temp.ref(v_cola, 'Prueba73 Flor');
  perform pg_temp.coge(ay, x, pg_temp.a(d, '10:48'));
  perform pg_temp.comprobar('Con variedades: las ve el ayudante y, si dice 7 de 10, tienen que sumar 7',
    pg_temp.codigo(pg_temp.hace(ay, x, pg_temp.a(d, '11:00'), 7)) = 'VARIEDADES_NECESARIAS'
    and jsonb_array_length(motor.variedades_elemento_de(ay, x, pg_temp.a(d, '11:00')) -> 'variedades') = 2
    and pg_temp.codigo(motor.terminar_elemento_con_variedades_de(ay, x, (select jsonb_agg(jsonb_build_object('producto_id', id, 'cajas', 5)) from public.catalogo_productos where nombre in ('Prueba73 Garlic', 'Prueba73 Mango')), pg_temp.a(d, '11:00'), 7)) = 'DATOS_NO_VALIDOS'
    and pg_temp.codigo(motor.terminar_elemento_con_variedades_de(ay, x, '[]', pg_temp.a(d, '11:00'), 11)) = 'CANTIDAD_FUERA_DE_RANGO');
  r := motor.terminar_elemento_con_variedades_de(ay, x, (select jsonb_agg(jsonb_build_object('producto_id', id, 'cajas', case nombre when 'Prueba73 Mango' then 3 else 4 end))
                                                             from public.catalogo_productos where nombre in ('Prueba73 Garlic', 'Prueba73 Mango')), pg_temp.a(d, '11:00'), 7);
  perform pg_temp.comprobar('… 4 y 3: cada variedad en su stock, con su granel',
    not r ? 'error' and pg_temp.cajas('Prueba73 Garlic', '4g', pg_temp.a(d, '11:01')) = 4 and pg_temp.cajas('Prueba73 Mango', '4g', pg_temp.a(d, '11:01')) = 3
    and pg_temp.granel('Prueba73 Garlic', pg_temp.a(d, '11:01')) = 1984 and pg_temp.lista(v_cola) like '%Flor 4g 7/7 hecho ayudante%', r::text || pg_temp.lista(v_cola));

  -- El turno se acaba sin contestar.
  perform pg_temp.stock(d, '[["Prueba73 Kush", "10g", 5]]', pg_temp.a(d, '11:02'));
  update public.tareas set estado = 'hecha', terminada_en = pg_temp.a(d, '12:20') where id = (pg_temp.tarea(ay, d, 'recuento_manana')).id;
  perform pg_temp.coge(ay, pg_temp.ref(v_cola, 'Prueba73 Kush', '10g'), pg_temp.a(d, '12:21'));
  r := motor.fin_turno_almacen_de(ay, true, pg_temp.a(d, '12:28'));
  perform pg_temp.comprobar('«Fin de turno» con una referencia a medias: primero cuántas',
    pg_temp.codigo(r) = 'CUANTAS_HECHAS' and r #>> '{error,pregunta,pedidas}' = '5', r::text);
  r := motor.tarea_activa_de(ay, pg_temp.a(d, '12:31'));
  perform pg_temp.comprobar('Acabado el turno, la pregunta sigue delante', r #>> '{pregunta,motivo}' = 'Se ha acabado el turno.', r::text);
  perform motor.vigilar_almacen(pg_temp.a(d, '12:40'));
  perform pg_temp.comprobar('… un cuarto de hora para contestar', pg_temp.lista(v_cola) like '%Kush 10g 0/5 en_curso ayudante%');
  perform motor.vigilar_almacen(pg_temp.a(d, '12:45'));
  perform pg_temp.comprobar('… y si no contesta, queda libre y Administración recibe el aviso de que quedó sin apuntar',
    pg_temp.lista(v_cola) like '%Kush 10g 0/5 pendiente%' and pg_temp.avisos(d) = 'Producción sin apuntar: Prueba73 Kush 10g',
    pg_temp.lista(v_cola) || coalesce(pg_temp.avisos(d), ''));
end $$;

-- 5. Miércoles 17/2: «Añadir tarea», y lo que apunta el ayudante que es del responsable.
do $$
declare
  d date := '2027-02-17';
  op uuid := pg_temp.op();
  ay uuid := pg_temp.ay();
  k uuid := gen_random_uuid();
  r jsonb;
begin
  perform motor.empezar_turno_almacen_de(op, pg_temp.a(d, '08:30'));
  perform motor.empezar_turno_almacen_de(ay, pg_temp.a(d, '09:00'));
  r := motor.anadir_tarea_de(op, k, '  Mueve   las cajas del pasillo ', 'ahora', pg_temp.a(d, '09:10'));
  perform motor.anadir_tarea_de(op, k, 'Mueve las cajas del pasillo', 'ahora', pg_temp.a(d, '09:10'));
  perform pg_temp.comprobar('«Añadir tarea», ahora mismo: sale ya, a quien la pone, una sola vez aunque se repita',
    r #>> '{tarea,titulo}' = 'Mueve las cajas del pasillo' and r #>> '{tarea_activa,tarea,titulo}' = 'Mueve las cajas del pasillo'
    and (select count(*) from public.tareas where titulo = 'Mueve las cajas del pasillo' and jornada_id = pg_temp.j(op, d)) = 1, r::text);
  r := motor.anadir_tarea_de(ay, gen_random_uuid(), 'Ordena las etiquetas', 'hoy', pg_temp.a(d, '09:11'));
  r := motor.anadir_tarea_de(ay, gen_random_uuid(), 'Revisa los botes', 'cuando_pueda', pg_temp.a(d, '09:11'));
  perform pg_temp.comprobar('… hoy (obligatoria) y cuando se pueda (tiempo libre), en la jornada del ayudante',
    (select obligatoria and not urgente and jornada_id = pg_temp.j(ay, d) from public.tareas where titulo = 'Ordena las etiquetas')
    and (select not obligatoria and prioridad_cola = 'C' and jornada_id = pg_temp.j(ay, d) from public.tareas where titulo = 'Revisa los botes'));
  perform pg_temp.comprobar('… con sus errores', pg_temp.codigo(motor.anadir_tarea_de(ay, gen_random_uuid(), ' ', 'hoy', pg_temp.a(d, '09:12'))) = 'DATOS_NO_VALIDOS'
    and pg_temp.codigo(motor.anadir_tarea_de(ay, gen_random_uuid(), 'Algo', 'mañana', pg_temp.a(d, '09:12'))) = 'DATOS_NO_VALIDOS');
  r := motor.crear_incidencia_de(ay, gen_random_uuid(), 'llega_mercancia', 'Un palé', 'operario', 'ahora', null, null, null, pg_temp.a(d, '09:15'));
  perform pg_temp.comprobar('Si el ayudante apunta que llega mercancía, la tarea es del responsable',
    exists (select 1 from public.tareas where jornada_id = pg_temp.j(op, d) and clave like 'recepcion_mercancia%')
    and not exists (select 1 from public.tareas where jornada_id = pg_temp.j(ay, d) and clave like 'recepcion_mercancia%'), r::text);
  perform pg_temp.comprobar('El servidor del reparto trabaja siempre con la jornada del responsable',
    public.servidor_preparar(ay, pg_temp.a(d, '09:16')) ->> 'jornada_id' = pg_temp.j(op, d)::text);
  r := motor.terminar_tarea_de(ay, (pg_temp.tarea(ay, d, 'cajas')).id, null, 'Prueba', pg_temp.a(d, '09:17'));
  perform pg_temp.comprobar('«Producción de cajas» no se termina a mano', pg_temp.codigo(r) = 'ESTADO_NO_VALIDO', r::text);
  perform pg_temp.comprobar('El margen de la producción para el stock, al 50 %',
    (select valor from public.configuracion where clave = 'stock_objetivo_pct' and centro_id is null) = '50');
  perform pg_temp.comprobar('Sin ayudante, las funciones nuevas no se pueden llamar por dentro; las de las pantallas, solo quien ha entrado',
    not exists (select 1 from unnest(array['motor.anadir_tarea_de(uuid,uuid,text,text,timestamptz)', 'motor.vigilar_almacen(timestamptz)', 'motor.preparar_cajas(uuid,timestamptz)',
                                           'motor.terminar_elemento_de(uuid,uuid,timestamptz,integer)', 'public.servidor_stock_app(timestamptz,boolean)']) f
                 where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute'))
    and not exists (select 1 from unnest(array['public.anadir_tarea(uuid,text,text)', 'public.terminar_elemento(uuid,integer)', 'public.terminar_elemento_con_variedades(uuid,jsonb,integer)']) f
                     where not has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')));
end $$;

-- 6. Lo que ve cada uno en directo (RLS, con la fecha de hoy): el ayudante, las cajas de la lista común y nada más del responsable.
do $$
declare
  v_t uuid;
begin
  insert into public.jornadas (persona_id, centro_id, fecha, arrastre_hecho)
  select p.id, p.centro_id, motor.fecha_local(now()), true from public.personas p where p.id in (pg_temp.op(), pg_temp.ay())
  on conflict (persona_id, fecha) do nothing;
  insert into public.tareas (jornada_id, clave, origen, titulo, disponible_desde, no_terminada)
  values (pg_temp.j(pg_temp.op(), motor.fecha_local(now())), 'prueba73', 'evento', 'Prueba73', now(), 'nada') returning id into v_t;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, cantidad)
  values (v_t, 'referencia_produccion', 'prueba', 'Prueba73 RLS', '4g', 1), (v_t, 'caja_bolsa', 'prueba', 'Prueba73 RLS', '4g', 1);
end $$;
grant all on _r to authenticated;
grant usage on sequence _r_n_seq to authenticated;
select set_config('request.jwt.claims', json_build_object('sub', pg_temp.ay(), 'role', 'authenticated')::text, true);
set local role authenticated;
insert into _r (prueba, ok, detalle)
select 'El ayudante ve en directo las cajas del responsable, no sus bolsas ni sus tareas',
       (select string_agg(tipo, ',') from public.tarea_elementos where producto = 'Prueba73 RLS') = 'referencia_produccion'
       and not exists (select 1 from public.tareas where clave = 'prueba73'), null;
reset role;

select n, prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
