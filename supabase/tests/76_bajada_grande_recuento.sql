-- Prueba 76 · Bajada grande en el recuento del almacén (T-0038; decisiones del propietario, 30/12/2026 y 01/01/2027).
-- Con las funciones de verdad y los dos operarios (el de pruebas, responsable, y «Ayudante Prueba»): en la segunda vuelta,
-- lo que sigue muy por debajo de lo esperado pide explicación (10 letras); sin ella no se guarda la parte, ni se termina
-- la tarea, ni se cierra el turno; con ella se guarda y Administración recibe un aviso por línea. Los límites, la bajada pequeña y la subida, que siguen igual, y los permisos.
-- Datos inventados («Prueba76 …», febrero de 2027). Transacción deshecha al final.
begin;
create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated;
grant usage on sequence _r_n_seq to authenticated;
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
create function pg_temp.op() returns uuid language sql as $$ select motor.operario_por_defecto() $$;
create function pg_temp.ay() returns uuid language sql as $$ select '00000000-0000-4000-d000-000000000076'::uuid $$;
create function pg_temp.adm() returns uuid language sql as $$
  select id from public.personas where rol = 'administracion' and activo order by id limit 1 $$;
create function pg_temp.codigo(r jsonb) returns text language sql as $$ select r #>> '{error,codigo}' $$;
create function pg_temp.mensaje(r jsonb) returns text language sql as $$ select r #>> '{error,mensaje}' $$;
create function pg_temp.tarea(p_persona uuid, p_clave text) returns uuid language sql as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = '2027-02-09' and t.clave = p_clave $$;
create function pg_temp.prod(p_nombre text) returns uuid language sql as $$ select id from public.catalogo_productos where nombre = 'Prueba76 ' || p_nombre $$;
create function pg_temp.fmt(p_nombre text) returns uuid language sql as $$
  select f.id from public.catalogo_formatos f join public.catalogo_categorias c on c.id = f.categoria_id where c.nombre = 'Prueba76' and f.nombre = p_nombre $$;
create function pg_temp.mp() returns uuid language sql as $$ select id from public.materias_primas where nombre = 'Prueba76 Base' $$;
-- Una línea de la segunda vuelta.
create function pg_temp.l(p_nombre text, p_cantidad numeric, p_explica text default null) returns jsonb language sql as $$
  select jsonb_strip_nulls(case when p_nombre = 'Base' then jsonb_build_object('materia_prima_id', pg_temp.mp(), 'gramos', p_cantidad, 'explicacion', p_explica)
              when p_nombre in ('Kief', 'Flor') then jsonb_build_object('producto_id', pg_temp.prod(p_nombre), 'gramos', p_cantidad, 'explicacion', p_explica)
              else jsonb_build_object('producto_id', pg_temp.prod(p_nombre), 'formato_id', pg_temp.fmt(case when p_nombre = 'Caja' then '10 gr' else 'unidad' end),
                                      'cajas', p_cantidad, 'explicacion', p_explica) end) $$;
-- La primera vuelta entera: las de la prueba con su cifra (p_cifras: {«nombre»: n}) y el resto, con su esperado.
create function pg_temp.todo(p_tarea uuid, p_cajas boolean, p_cifras jsonb, p_ahora timestamptz) returns jsonb language sql as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('producto_id', l.producto_id, 'formato_id', l.formato_id, 'materia_prima_id', l.materia_prima_id,
           case when p_cajas then 'cajas' else 'gramos' end,
           coalesce((p_cifras ->> regexp_replace(motor.lineas_texto(l.tipo, l.producto_id, null, l.materia_prima_id), '^Prueba76 ', ''))::numeric,
                    (p_cifras ->> (select replace(p.nombre, 'Prueba76 ', '') from public.catalogo_productos p where p.id = l.producto_id))::numeric,
                    s.esperado, 0))))
    from motor.lineas_recuento_tarea(p_tarea) l
    left join motor.stock_almacen_esperado(p_ahora) s on s.tipo = l.tipo and s.producto_id is not distinct from l.producto_id
     and s.formato_id is not distinct from l.formato_id and s.materia_prima_id is not distinct from l.materia_prima_id
   where (l.tipo = 'cajas') = p_cajas $$;
create function pg_temp.guarda(p_persona uuid, p_tarea uuid, p_parte text, p_lineas jsonb, p_hora text, p_id uuid default gen_random_uuid()) returns jsonb
language sql as $$ select motor.guardar_recuento_almacen_de(p_persona, p_id, p_tarea, p_parte, p_lineas, pg_temp.a('2027-02-09', p_hora)) $$;
create function pg_temp.avisos() returns jsonb language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'asunto', r.datos ->> 'asunto', 'texto', r.datos ->> 'texto', 'persona', r.persona_id) order by r.id), '[]')
    from public.registro_eventos r where r.tipo = 'aviso_administracion' and r.datos ->> 'asunto' like 'Recuento del almacén: mucho menos Prueba76%' $$;
create function pg_temp.contado(p_nombre text) returns numeric language sql as $$
  select cantidad from motor.stock_almacen_contado() s
   where s.producto_id = pg_temp.prod(p_nombre) and s.tipo = case when p_nombre in ('Kief', 'Flor') then 'granel' else 'cajas' end $$;
-- Otra tarea de recuento de ese día, en curso.
create function pg_temp.otra(p_clave text, p_hora text) returns uuid language plpgsql as $$
begin
  -- Lo demás de la jornada, fuera: aquí solo se prueba el recuento.
  update public.tareas set estado = 'hecha' where estado in ('pendiente', 'en_curso', 'bloqueada')
     and jornada_id = (select id from public.jornadas where persona_id = pg_temp.op() and fecha = '2027-02-09');
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, estado, disponible_desde, iniciada_en, orden)
  select j.id, p_clave, 'administracion', 'Recuento de prueba', 'recuento', false, 'en_curso', pg_temp.a('2027-02-09', p_hora), pg_temp.a('2027-02-09', p_hora), 990
    from public.jornadas j where j.persona_id = pg_temp.op() and j.fecha = '2027-02-09';
  return pg_temp.tarea(pg_temp.op(), p_clave);
end; $$;

-- El ayudante, con su cuenta, y nadie más en el almacén que el operario de pruebas.
update public.personas set activo = false where rol = 'operario' and id not in (pg_temp.op());
update public.personas set activo = false where rol = 'tienda';
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null,
  '[{"correo": "ayudante76@osasun.invalid", "nombre": "Ayudante Prueba", "rol": "operario", "puesto": "ayudante",
     "horario": [{"dias": [1, 2, 3, 4, 5], "turno": "manana", "inicio": "09:00", "fin": "12:30"}]}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', pg_temp.ay(), 'authenticated', 'authenticated', 'ayudante76@osasun.invalid',
        '{"provider": "google", "providers": ["google"]}', '{}', now(), now());
delete from public.horarios where persona_id = pg_temp.op();
insert into public.horarios (persona_id, dia_semana, turno, hora_inicio, hora_fin)
select pg_temp.op(), d, 'manana', '08:30'::time, '13:00'::time from generate_series(1, 5) d union all
select pg_temp.op(), d, 'tarde', '15:30'::time, '18:30'::time from generate_series(1, 4) d;
insert into public.configuracion (clave, centro_id, valor) values ('correo_administracion', null, '"prueba@osasun.invalid"')
on conflict (clave, centro_id) do update set valor = excluded.valor;
update public.configuracion set valor = 'true' where clave = 'stock_almacen_activo';
-- Las tareas de la prueba cuentan todo (como el viernes a las 12:45).
update public.configuracion set valor = '{"dia_semana": 2, "tareas": ["recuento_manana", "p76_b", "p76_c", "p76_d"]}' where clave = 'recuento_almacen_completo';

do $$
declare
  adm uuid := pg_temp.adm();
  v_cat uuid;
  v_r uuid;
begin
  perform motor.guardar_categoria_de(adm, null, 'Prueba76', null, null);
  select id into v_cat from public.catalogo_categorias where nombre = 'Prueba76';
  perform motor.guardar_formato_de(adm, null, v_cat, 'unidad', 10, null, null, null);
  perform motor.guardar_formato_de(adm, null, v_cat, '10 gr', 20, null, null, null);
  perform motor.guardar_producto_de(adm, null, v_cat, 'Prueba76 ' || n, 'venta',
    jsonb_build_array(jsonb_build_object('formato_id', pg_temp.fmt(case when n = 'Caja' then '10 gr' else 'unidad' end))), null, n in ('Kief', 'Flor'))
    from unnest(array['Aceite', 'Forte', 'Caja', 'Kief', 'Flor']) n;
  insert into public.materias_primas (nombre, orden) values ('Prueba76 Base', 999);
  -- Recuento de la víspera, de todo: lo de la prueba con su cifra y el resto a 0.
  perform motor.generar_jornada(pg_temp.op(), '2027-02-08');
  insert into public.recuentos_almacen (tarea_id, jornada_id, fecha, persona_id, estado, cajas_id_cliente, cajas_en, gramos_id_cliente, gramos_en)
  select t.id, t.jornada_id, '2027-02-08', pg_temp.op(), 'cerrado', gen_random_uuid(), pg_temp.a('2027-02-08', '18:00'), gen_random_uuid(), pg_temp.a('2027-02-08', '18:00')
    from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = pg_temp.op() and j.fecha = '2027-02-08' and t.contenido = 'recuento' limit 1 returning id into v_r;
  insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, materia_prima_id, cantidad, contado_en)
  select v_r, s.tipo, s.producto_id, s.formato_id, s.materia_prima_id,
         case when s.producto_id = pg_temp.prod('Aceite') then 60 when s.producto_id = pg_temp.prod('Forte') then 45
              when s.producto_id = pg_temp.prod('Caja') then 20 when s.tipo = 'granel' and s.producto_id = pg_temp.prod('Kief') then 1500
              when s.tipo = 'granel' and s.producto_id = pg_temp.prod('Flor') then 300 when s.materia_prima_id = pg_temp.mp() then 400 else 0 end,
         pg_temp.a('2027-02-08', '18:00')
    from motor.stock_almacen_esperado(pg_temp.a('2027-02-08', '18:00')) s;
end $$;

-- 1. Los límites de la regla.
select pg_temp.comprobar('Cajas y unidades: más de 5 y más de un 30 %; los dos justos no cuentan',
  motor.bajada_grande('cajas', 60, 0) and motor.bajada_grande('cajas', 12, 5) and motor.bajada_grande('cajas', 6, 0)
  and not motor.bajada_grande('cajas', 5, 0) and not motor.bajada_grande('cajas', 12, 7)
  and not motor.bajada_grande('cajas', 20, 14) and motor.bajada_grande('cajas', 20, 13) and not motor.bajada_grande('cajas', 100, 75));
select pg_temp.comprobar('Gramos: más de 50 g y más de un 30 %; los dos justos no cuentan',
  motor.bajada_grande('granel', 1500, 500) and motor.bajada_grande('materia_prima', 60, 9.99) and not motor.bajada_grande('granel', 60, 10)
  and not motor.bajada_grande('granel', 1000, 700) and motor.bajada_grande('granel', 1000, 699.99) and not motor.bajada_grande('granel', 144, 95));
select pg_temp.comprobar('Una subida, lo mismo o sin esperado: nunca',
  not motor.bajada_grande('cajas', 10, 50) and not motor.bajada_grande('granel', 300, 300) and not motor.bajada_grande('cajas', null, 0)
  and not motor.bajada_grande('cajas', 0, 0) and not motor.bajada_grande('cajas', -4, 0));

-- 2. El ayudante, en el recuento de la mañana: 60 → 0 y 45 → 0, el granel 1.500 → 500 g.
do $$
declare
  ay uuid := pg_temp.ay();
  t uuid;
  r jsonb;
  v_id uuid := gen_random_uuid();
  v_bueno text := 'Se sacaron para la feria y nadie lo apuntó';
  v_frase text := ': es mucho menos de lo que debería haber, recuerda que hay que contar y pesar todo para estar seguro, así como añadir las entradas. '
                  || 'Si has hecho todo bien y no cuadra, explica qué ha podido pasar.';
begin
  perform motor.empezar_turno_almacen_de(pg_temp.op(), pg_temp.a('2027-02-09', '08:30'));
  perform motor.empezar_turno_almacen_de(ay, pg_temp.a('2027-02-09', '09:00'));
  t := pg_temp.tarea(ay, 'recuento_manana');
  update public.tareas set estado = 'pendiente' where estado = 'en_curso' and jornada_id = (select jornada_id from public.tareas where id = t);
  update public.tareas set estado = 'en_curso', iniciada_en = pg_temp.a('2027-02-09', '12:15') where id = t;
  r := pg_temp.guarda(ay, t, 'cajas', pg_temp.todo(t, true, '{"Aceite": 0, "Forte": 0, "Caja": 18}', pg_temp.a('2027-02-09', '12:16')), '12:16');
  perform pg_temp.comprobar('La primera vuelta no pide explicación: vuelve a contar las tres que no cuadran, sin aviso',
    not r ? 'error' and r #>> '{recuento,estado}' = 'cajas_segunda' and r #>> '{recuento,lineas_cajas}' = '3' and pg_temp.avisos() = '[]', r::text);
  r := motor.terminar_tarea_de(ay, t, null, 'No me da tiempo', pg_temp.a('2027-02-09', '12:17'));
  perform pg_temp.comprobar('Con una bajada grande por volver a contar, ni con motivo se termina la tarea',
    pg_temp.codigo(r) = 'RECUENTO_PENDIENTE' and pg_temp.mensaje(r) like 'Este recuento no se puede terminar sin guardarlo%' and r #>> '{error,tarea,id}' = t::text, r::text);

  r := pg_temp.guarda(ay, t, 'cajas', jsonb_build_array(pg_temp.l('Aceite', 0), pg_temp.l('Forte', 0), pg_temp.l('Caja', 18)), '12:18', v_id);
  perform pg_temp.comprobar('Segunda vuelta sin explicar: no se guarda y dice qué líneas la piden (la bajada pequeña, no)',
    pg_temp.codigo(r) = 'MOTIVO_OBLIGATORIO'
    and (select jsonb_agg(l ->> 'texto') from jsonb_array_elements(r #> '{error,lineas}') l) = '["Prueba76 Aceite unidad", "Prueba76 Forte unidad"]'
    and pg_temp.mensaje(r) = 'Hay 2 líneas con mucho menos de lo que debería haber. Explica qué ha podido pasar en cada una (10 letras como mínimo).'
    and motor.recuento_almacen_json(t) ->> 'estado' = 'cajas_segunda' and motor.recuento_almacen_json(t) ->> 'lineas_cajas' = '3' and pg_temp.avisos() = '[]', r::text);
  perform pg_temp.comprobar('Cada línea trae la frase del propietario con el producto y lo contado, y nada de lo esperado',
    r #>> '{error,lineas,0,pregunta}' = 'Has contado 0 de Prueba76 Aceite' || v_frase
    and r #>> '{error,lineas,0,producto_id}' = pg_temp.prod('Aceite')::text and r #>> '{error,lineas,0,formato_id}' = pg_temp.fmt('unidad')::text
    and r #>> '{error,lineas,0,tipo}' = 'cajas' and r::text !~ 'esperado' and r::text !~ '\m60\M' and r::text !~ '\m45\M', r::text);
  r := pg_temp.guarda(ay, t, 'cajas', jsonb_build_array(pg_temp.l('Aceite', 0, v_bueno), pg_temp.l('Forte', 0, '  no   sé 123456789 '), pg_temp.l('Caja', 18)), '12:19', v_id);
  perform pg_temp.comprobar('Una buena y otra corta (los números y los espacios no cuentan): no se guarda ninguna y pide solo la corta',
    pg_temp.codigo(r) = 'MOTIVO_OBLIGATORIO' and jsonb_array_length(r #> '{error,lineas}') = 1
    and pg_temp.mensaje(r) = 'Explica qué ha podido pasar con Prueba76 Forte unidad (10 letras como mínimo).'
    and motor.recuento_almacen_json(t) ->> 'lineas_cajas' = '3' and pg_temp.avisos() = '[]', r::text);
  r := pg_temp.guarda(ay, t, 'cajas', jsonb_build_array(pg_temp.l('Aceite', 0, v_bueno), pg_temp.l('Forte', 0, repeat('largo ', 40)), pg_temp.l('Caja', 18)), '12:19', v_id);
  perform pg_temp.comprobar('De más de 200 letras: DATOS_NO_VALIDOS y nada guardado',
    pg_temp.codigo(r) = 'DATOS_NO_VALIDOS' and motor.recuento_almacen_json(t) ->> 'lineas_cajas' = '3' and pg_temp.avisos() = '[]', r::text);
  r := motor.fin_turno_almacen_de(ay, true, pg_temp.a('2027-02-09', '12:20'));
  perform pg_temp.comprobar('Sin explicarlo no se cierra el turno', pg_temp.codigo(r) = 'RECUENTO_PENDIENTE', r::text);
  perform pg_temp.comprobar('Ni se sigue con lo que se pesa',
    pg_temp.mensaje(pg_temp.guarda(ay, t, 'gramos', '[]', '12:20')) = 'Primero vuelve a contar las cajas que no cuadran.');

  r := pg_temp.guarda(ay, t, 'cajas', jsonb_build_array(pg_temp.l('Aceite', 0, v_bueno), pg_temp.l('Forte', 0, 'Están en la otra estantería'), pg_temp.l('Caja', 18, 'Esto no hacía falta')), '12:21', v_id);
  perform pg_temp.comprobar('Con las explicaciones (mismo id_cliente) se guarda lo contado y pasa a lo que se pesa',
    not r ? 'error' and r -> 'ya_guardado' = 'false' and r #>> '{recuento,estado}' = 'gramos'
    and pg_temp.contado('Aceite') = 0 and pg_temp.contado('Forte') = 0 and pg_temp.contado('Caja') = 18, r::text);
  perform pg_temp.comprobar('Un aviso por línea: la línea, lo esperado, lo contado, quién y la explicación',
    jsonb_array_length(pg_temp.avisos()) = 2
    and pg_temp.avisos() -> 0 ->> 'asunto' = 'Recuento del almacén: mucho menos Prueba76 Aceite unidad'
    and pg_temp.avisos() -> 0 ->> 'texto' = 'Ayudante Prueba ha contado 0 de Prueba76 Aceite y la app esperaba 60.' || E'\n' || 'Su explicación: «' || v_bueno || '».'
    and pg_temp.avisos() -> 1 ->> 'texto' = 'Ayudante Prueba ha contado 0 de Prueba76 Forte y la app esperaba 45.' || E'\n' || 'Su explicación: «Están en la otra estantería».'
    and pg_temp.avisos() -> 0 ->> 'persona' = ay::text, pg_temp.avisos()::text);
  perform pg_temp.comprobar('Queda en la línea: la explicación donde hacía falta; en la bajada pequeña, nada',
    (select jsonb_agg(jsonb_build_array(l.cantidad::int, l.esperado::int, l.pide_explicacion, l.explicacion) order by l.esperado desc)
       from public.recuento_almacen_lineas l join public.recuentos_almacen k on k.id = l.recuento_id
      where k.tarea_id = t and l.primera_vuelta is not null)
    = jsonb_build_array(jsonb_build_array(0, 60, true, v_bueno), jsonb_build_array(0, 45, true, 'Están en la otra estantería'), jsonb_build_array(18, 20, false, null)));
  r := pg_temp.guarda(ay, t, 'cajas', '[]', '12:22', v_id);
  perform pg_temp.comprobar('Repetir el envío no guarda ni avisa otra vez', r -> 'ya_guardado' = 'true' and jsonb_array_length(pg_temp.avisos()) = 2, r::text);

  -- Lo que se pesa: Kief puesto dos veces sin pesarlo, Flor una subida y la materia prima, bajada pequeña.
  r := pg_temp.guarda(ay, t, 'gramos', pg_temp.todo(t, false, '{"Kief": 500, "Flor": 900, "Base": 340.5}', pg_temp.a('2027-02-09', '12:23')), '12:23');
  perform pg_temp.comprobar('Gramos, primera vuelta: vuelve a pesar las tres', r #>> '{recuento,estado}' = 'gramos_segunda' and r #>> '{recuento,lineas_gramos}' = '3', r::text);
  r := pg_temp.guarda(ay, t, 'gramos', jsonb_build_array(pg_temp.l('Kief', 500), pg_temp.l('Flor', 900), pg_temp.l('Base', 340.5)), '12:24');
  perform pg_temp.comprobar('1.500 → 500 g sin explicar: la frase entera en el mensaje y nada guardado',
    pg_temp.codigo(r) = 'MOTIVO_OBLIGATORIO' and pg_temp.mensaje(r) = 'Has contado 500 g de Prueba76 Kief' || v_frase
    and jsonb_array_length(r #> '{error,lineas}') = 1 and r #>> '{error,lineas,0,tipo}' = 'granel' and r::text !~ '1\.?500'
    and motor.recuento_almacen_json(t) ->> 'estado' = 'gramos_segunda', r::text);
  r := pg_temp.guarda(ay, t, 'gramos', jsonb_build_array(pg_temp.l('Kief', 499.5, 'Se gastó en las cremas del lunes'), pg_temp.l('Flor', 900), pg_temp.l('Base', 340.5)), '12:25');
  perform pg_temp.comprobar('Con explicación se guarda, la tarea queda hecha y avisa con los gramos; la subida y la bajada pequeña, sin aviso',
    not r ? 'error' and r #>> '{tarea,estado}' = 'hecha' and pg_temp.contado('Kief') = 499.5 and pg_temp.contado('Flor') = 900
    and jsonb_array_length(pg_temp.avisos()) = 3
    and pg_temp.avisos() -> 2 ->> 'texto' = 'Ayudante Prueba ha contado 499,5 g de Prueba76 Kief y la app esperaba 1500 g.' || E'\n' || 'Su explicación: «Se gastó en las cremas del lunes».', pg_temp.avisos()::text);
  r := motor.fin_turno_almacen_de(ay, true, pg_temp.a('2027-02-09', '12:30'));
  perform pg_temp.comprobar('Y el turno se cierra', not r ? 'error', r::text);
end $$;

-- 3. El responsable, por la tarde: la materia prima, volver a contar bien y lo que sigue igual.
do $$
declare
  op uuid := pg_temp.op();
  t uuid;
  r jsonb;
begin
  perform motor.empezar_turno_almacen_de(op, pg_temp.a('2027-02-09', '15:30'));
  t := pg_temp.otra('p76_b', '16:00');
  r := pg_temp.guarda(op, t, 'cajas', pg_temp.todo(t, true, '{"Caja": 15, "Aceite": 40}', pg_temp.a('2027-02-09', '16:01')), '16:01');
  r := pg_temp.guarda(op, t, 'cajas', jsonb_build_array(pg_temp.l('Caja', 2), pg_temp.l('Aceite', 40)), '16:02');
  perform pg_temp.comprobar('El responsable, igual: cuenta lo de la segunda vuelta (18 → 15 y después 2)',
    pg_temp.codigo(r) = 'MOTIVO_OBLIGATORIO' and r #>> '{error,lineas,0,pregunta}' like 'Has contado 2 de Prueba76 Caja 10 gr: es mucho menos%', r::text);
  r := motor.terminar_tarea_de(op, t, null, 'Lo dejo para luego', pg_temp.a('2027-02-09', '16:03'));
  perform pg_temp.comprobar('Pedida la explicación, tampoco se termina con motivo', pg_temp.codigo(r) = 'RECUENTO_PENDIENTE', r::text);
  r := pg_temp.guarda(op, t, 'cajas', jsonb_build_array(pg_temp.l('Caja', 18), pg_temp.l('Aceite', 40)), '16:04');
  perform pg_temp.comprobar('Si la vuelve a contar y sale bien, se guarda sin explicación ni aviso; la subida (0 → 40), igual que siempre',
    not r ? 'error' and pg_temp.contado('Caja') = 18 and pg_temp.contado('Aceite') = 40 and jsonb_array_length(pg_temp.avisos()) = 3
    and exists (select 1 from public.recuento_almacen_lineas l where l.producto_id = pg_temp.prod('Caja') and l.pide_explicacion and l.explicacion is null), r::text);
  r := pg_temp.guarda(op, t, 'gramos', pg_temp.todo(t, false, '{"Base": 100}', pg_temp.a('2027-02-09', '16:05')), '16:05');
  r := pg_temp.guarda(op, t, 'gramos', jsonb_build_array(pg_temp.l('Base', 100, 'Hemos hecho hash esta mañana')), '16:06');
  perform pg_temp.comprobar('Materia prima 340,5 → 100 g, con la explicación desde el primer envío: se guarda y avisa',
    r #>> '{tarea,estado}' = 'hecha' and jsonb_array_length(pg_temp.avisos()) = 4
    and pg_temp.avisos() -> 3 ->> 'texto' like '%ha contado 100 g de Prueba76 Base y la app esperaba 340,5 g.%«Hemos hecho hash esta mañana».', r::text);

  -- Bajada pequeña: como siempre, también «Terminar sin guardar».
  t := pg_temp.otra('p76_c', '17:00');
  r := pg_temp.guarda(op, t, 'cajas', pg_temp.todo(t, true, '{"Caja": 13}', pg_temp.a('2027-02-09', '17:01')), '17:01');
  r := motor.terminar_tarea_de(op, t, null, 'Tengo que salir ya', pg_temp.a('2027-02-09', '17:02'));
  perform pg_temp.comprobar('Bajada pequeña (18 → 13) en la segunda vuelta: con motivo se termina, como hoy', r #>> '{tarea,estado}' = 'hecha', r::text);
  t := pg_temp.otra('p76_d', '17:10');
  r := pg_temp.guarda(op, t, 'cajas', pg_temp.todo(t, true, '{"Aceite": 30}', pg_temp.a('2027-02-09', '17:11')), '17:11');
  r := pg_temp.guarda(op, t, 'cajas', jsonb_build_array(pg_temp.l('Aceite', 30)), '17:12');
  perform pg_temp.comprobar('Bajada pequeña (40 → 30) dos veces: se guarda sin pedir nada ni avisar',
    not r ? 'error' and pg_temp.contado('Aceite') = 30 and jsonb_array_length(pg_temp.avisos()) = 4, r::text);
end $$;

-- 4. Administración: el correo, la lista, «Visto» y el rojo.
do $$
declare
  ahora timestamptz := pg_temp.a('2027-02-09', '18:00');
  alm uuid := (select id from public.centros_trabajo where tipo = 'almacen' limit 1);
  v_id bigint := (pg_temp.avisos() -> 0 ->> 'id')::bigint;
  v_rojo integer := (motor.marcas_panel_json(pg_temp.adm(), ahora) -> alm::text ->> 'rojo')::int;
  r jsonb;
begin
  perform pg_temp.comprobar('Cada aviso va por correo a Administración, con su texto',
    (select count(*) from motor.correos c, jsonb_array_elements(pg_temp.avisos()) a where c.tipo = 'aviso_almacen' and c.ref = a ->> 'id') = 4);
  r := public.servidor_correo_reclamar('aviso_almacen', v_id::text);
  perform pg_temp.comprobar('… el correo, tal cual', r ->> 'asunto' = pg_temp.avisos() -> 0 ->> 'asunto' and r ->> 'texto' = pg_temp.avisos() -> 0 ->> 'texto', r::text);
  perform pg_temp.comprobar('Salen los cuatro en avisos_operarios',
    (select count(*) from jsonb_array_elements(motor.avisos_operarios_json(ahora)) a where a ->> 'asunto' like 'Recuento del almacén: mucho menos Prueba76%') = 4);
  perform motor.marcar_aviso_visto_de(pg_temp.adm(), v_id, ahora);
  perform pg_temp.comprobar('«Visto»: uno menos en la lista y en el rojo',
    (select count(*) from jsonb_array_elements(motor.avisos_operarios_json(ahora)) a where a ->> 'asunto' like 'Recuento del almacén: mucho menos Prueba76%') = 3
    and (motor.marcas_panel_json(pg_temp.adm(), ahora) -> alm::text ->> 'rojo')::int = v_rojo - 1);
end $$;

-- 5. Permisos.
select pg_temp.como(pg_temp.adm());
select pg_temp.comprobar('Administración no guarda recuentos',
  public.guardar_recuento_almacen(gen_random_uuid(), gen_random_uuid(), 'cajas', '[]') #>> '{error,codigo}' = 'NO_AUTORIZADO');
reset role;
select pg_temp.comprobar('Las funciones nuevas no se llaman desde fuera',
  not has_function_privilege('authenticated', 'motor.bajada_grande(text, numeric, numeric)', 'execute')
  and not has_function_privilege('authenticated', 'motor.linea_contada_texto(text, uuid, uuid, uuid, numeric)', 'execute')
  and not has_function_privilege('anon', 'motor.bajada_grande(text, numeric, numeric)', 'execute'));

select n, prueba, case when ok then 'OK' else 'FALLO' end, detalle from _r order by n;
rollback;
