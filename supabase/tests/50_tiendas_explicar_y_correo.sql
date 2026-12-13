-- Prueba 50 · Tiendas: explicar lo no hecho y los retrasos, y correo diario a las 21:45 (T-0019 · Tarea 47; decisión del
-- propietario, 12/12/2026). Miércoles 03/02/2027: Basauri (Ane empieza la mañana a las 11:09; Iker, a las 11:20; la tarde,
-- a las 17:08), Bilbao (la mañana sin abrir en la app; Leire empieza la tarde a las 16:39), Barakaldo (día cerrado) y
-- Rentería (franquicia). Jueves 04/02: «Explica…» a Ane (contesta) y a Leire (no contesta). Viernes 05/02: a Leire le vuelve
-- a salir; Portugalete, con el ajuste a 5 minutos. Lunes 08/02: el motivo del efectivo.
-- Cuentas y nombres inventados (@osasun.invalid). Transacción deshecha al final.

begin;
-- Aísla la prueba de las cuentas y nombres reales de las tiendas y de las jornadas reales del operario. Se deshace al final.
update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
update public.tareas set estado = 'hecha'
 where estado in ('pendiente', 'en_curso', 'bloqueada')
   and jornada_id in (select id from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001');
delete from public.cierres_caja where centro_id in (select id from public.centros_trabajo where codigo = 'BASAURI');
insert into public.configuracion (clave, centro_id, valor) values ('operario_por_defecto', null, '"00000000-0000-4000-a000-000000000001"')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into public.configuracion (clave, centro_id, valor) values ('correo_administracion', null, '"administracion@osasun.invalid"')
on conflict (clave, centro_id) do update set valor = excluded.valor;
-- «Explica…» activa, aunque esté en pausa (prueba 51).
insert into public.configuracion (clave, centro_id, valor) values ('explica_tiendas_activa', null, 'true')
on conflict (clave, centro_id) do update set valor = excluded.valor;

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
grant all on _r to authenticated, anon;
grant usage on sequence _r_n_seq to authenticated, anon;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_fecha date, p_hora text) returns timestamptz language sql as $$ select motor.en_local(p_fecha, p_hora::time) $$;
create function pg_temp.d(p_codigo text) returns uuid language sql as $$
  select id from public.centros_trabajo where codigo = p_codigo $$;
create function pg_temp.cuenta(p_codigo text) returns uuid language sql as $$
  select case p_codigo when 'BASAURI' then '00000000-0000-4000-b000-000000000001'::uuid
                       when 'BILBAO' then '00000000-0000-4000-b000-000000000002'::uuid
                       when 'BARAKALDO' then '00000000-0000-4000-b000-000000000003'::uuid
                       when 'PORTU' then '00000000-0000-4000-b000-000000000004'::uuid
                       when 'RENTERIA' then '00000000-0000-4000-b000-000000000006'::uuid end $$;
create function pg_temp.j(p_codigo text, p_fecha date) returns uuid language sql as $$
  select motor.generar_jornada(pg_temp.cuenta(p_codigo), p_fecha) $$;
-- Empieza el turno en la app (public.empezar_turno).
create function pg_temp.empezar(p_codigo text, p_persona uuid, p_ahora timestamptz) returns jsonb language sql as $$
  select motor.empezar_turno_tienda_de(pg_temp.cuenta(p_codigo), p_persona, p_ahora) $$;
-- Hace las tareas de un turno (las que no se excluyen), como si la tienda las hubiera marcado.
create function pg_temp.hacer(p_jornada uuid, p_turno text, p_excepto text[] default '{}') returns void language sql as $$
  update public.tarea_elementos e set estado = 'hecho', cantidad_hecha = 1
    from public.tareas t
   where e.tarea_id = t.id and t.jornada_id = p_jornada and t.estado = 'pendiente' and t.contenido <> 'explicar'
     and motor.turno_tarea_tienda(t.id) = p_turno and not (t.clave = any (p_excepto));
  update public.tareas t set estado = 'hecha', terminada_en = now()
   where t.jornada_id = p_jornada and t.estado = 'pendiente' and t.contenido <> 'explicar'
     and motor.turno_tarea_tienda(t.id) = p_turno and not (t.clave = any (p_excepto)) $$;
create function pg_temp.casos(p_codigo text, p_fecha date) returns jsonb language sql as $$
  select coalesce(jsonb_agg(jsonb_build_array(k.turno, k.tipo, coalesce(k.tarea_titulo, ''), coalesce(k.persona_nombre, ''))
                            order by k.turno, k.tipo, k.tarea_titulo), '[]')
    from public.casos_tienda k where k.centro_id = pg_temp.d(p_codigo) and k.fecha = p_fecha $$;
create function pg_temp.explica(p_codigo text, p_fecha date, p_ahora timestamptz) returns jsonb language sql as $$
  select x from jsonb_array_elements(motor.tienda_hoy_de(pg_temp.cuenta(p_codigo), p_ahora) -> 'tareas') x
   where x ->> 'tipo' = 'explicar' and x ->> 'estado' = 'pendiente' limit 1 $$;
create function pg_temp.textos(t jsonb) returns jsonb language sql as $$
  select coalesce(jsonb_agg(x ->> 'texto'), '[]') from jsonb_array_elements(t -> 'lineas') x $$;
-- Respuestas a todas las líneas: el mismo texto en cada una, salvo las que se den aparte.
create function pg_temp.respuestas(t jsonb, p_texto text) returns jsonb language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('caso_id', x ->> 'caso_id', 'texto', p_texto)), '[]')
    from jsonb_array_elements(t -> 'lineas') x $$;
create function pg_temp.err(r jsonb) returns text language sql as $$ select r -> 'error' ->> 'codigo' $$;

-- Cuentas de tienda (inventadas) y sus personas.
insert into public.configuracion (clave, centro_id, valor) values ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.bilbao@osasun.invalid", "nombre": "Bilbao", "rol": "tienda", "centro": "BILBAO"},
  {"correo": "tienda.barakaldo@osasun.invalid", "nombre": "Barakaldo", "rol": "tienda", "centro": "BARAKALDO"},
  {"correo": "tienda.portu@osasun.invalid", "nombre": "Portugalete", "rol": "tienda", "centro": "PORTU"},
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000002', 'tienda.bilbao@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000003', 'tienda.barakaldo@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000004', 'tienda.portu@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000006', 'tienda.renteria@osasun.invalid')) x(id, correo);
insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000003', pg_temp.d('BASAURI'), 'Iker Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000002', pg_temp.d('BILBAO'), 'Leire Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000004', pg_temp.d('BILBAO'), 'Jon Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000005', pg_temp.d('PORTU'), 'Unai Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000007', pg_temp.d('RENTERIA'), 'Maite Prueba', 'siempre', null);

-- ---------------------------------------------------------------------------
-- Miércoles 03/02: los casos del día
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-03';
  ane constant uuid := '00000000-0000-4000-c000-000000000001';
  iker constant uuid := '00000000-0000-4000-c000-000000000003';
  leire constant uuid := '00000000-0000-4000-c000-000000000002';
  jb uuid := pg_temp.j('BASAURI', '2027-02-03');
  jl uuid := pg_temp.j('BILBAO', '2027-02-03');
  jk uuid := pg_temp.j('BARAKALDO', '2027-02-03');
  jr uuid := pg_temp.j('RENTERIA', '2027-02-03');
  v_n integer;
  r jsonb;
begin
  -- Basauri: Ane empieza a las 11:09 (9 min) e Iker a las 11:20 (no cuenta). «Cierre de la mañana», a medias (1 de 3).
  -- Una tarea cancelada no cuenta. Por la tarde, Ane a las 17:08 (8 min: no es retraso); «Cierre del día», sin hacer.
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a(f, '11:09'));
  perform pg_temp.empezar('BASAURI', iker, pg_temp.a(f, '11:20'));
  perform pg_temp.hacer(jb, 'manana', array['cierre_manana']);
  update public.tarea_elementos set estado = 'hecho', cantidad_hecha = 1
   where id = (select e.id from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id
                where t.jornada_id = jb and t.clave = 'cierre_manana' and e.tipo = 'punto' order by e.orden_sugerido limit 1);
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, disponible_desde, estado)
  values (jb, 'prueba_cancelada', 'administracion', 'Tarea cancelada de prueba', 'simple', pg_temp.a(f, '11:30'), 'cancelada');
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a(f, '17:08'));
  perform pg_temp.hacer(jb, 'tarde', array['cierre_dia']);
  -- Bilbao: nadie empieza la mañana (2 tareas sin hacer); Leire, la tarde a las 16:39 (abre a las 16:30) y la hace toda.
  perform pg_temp.empezar('BILBAO', leire, pg_temp.a(f, '16:39'));
  perform pg_temp.hacer(jl, 'tarde');
  -- Barakaldo, día cerrado; Rentería, franquicia (cierre corto): sin abrir y sin hacer nada.
  insert into public.dias_cerrados (fecha, centro_id, motivo, creado_por)
  values (f, pg_temp.d('BARAKALDO'), 'Prueba', '00000000-0000-4000-a000-000000000002');

  -- Solo lo que ya ha pasado su límite (21:30): a las 21:29, nada; el proceso, solo a las 21:xx de Madrid.
  v_n := motor.casos_tienda_de(f, pg_temp.a(f, '21:29'));
  perform pg_temp.comprobar('Antes del límite (21:29): ningún caso', v_n = 0 and not exists (select 1 from public.casos_tienda where fecha = f),
                            v_n::text);
  perform pg_temp.comprobar('El proceso a otra hora (20:45 de Madrid) no hace nada',
    motor.procesar_tiendas_diario(pg_temp.a(f, '20:45')) = 0 and not exists (select 1 from motor.correos where tipo = 'tiendas_diario'));

  v_n := motor.procesar_tiendas_diario(pg_temp.a(f, '21:45'));
  perform pg_temp.comprobar('Basauri: retraso de Ane (9 min, no de Iker), «Cierre de la mañana» a medias y «Cierre del día» sin hacer; la cancelada y la tarde (8 min), no',
    pg_temp.casos('BASAURI', f) = '[["manana", "a_medias", "Cierre de la mañana", "Ane Prueba"], ["manana", "retraso", "", "Ane Prueba"],
                                    ["tarde", "no_hecha", "Cierre del día", "Ane Prueba"]]', pg_temp.casos('BASAURI', f)::text);
  perform pg_temp.comprobar('El retraso: 9 min, empezó a las 11:09, abre a las 11:00; a medias, con los dos puntos que faltan',
    (select minutos_retraso = 9 and empezo_en = pg_temp.a(f, '11:09') and abre_en = pg_temp.a(f, '11:00')
       from public.casos_tienda where centro_id = pg_temp.d('BASAURI') and fecha = f and tipo = 'retraso')
    and (select motor.texto_caso(k) from public.casos_tienda k where k.centro_id = pg_temp.d('BASAURI') and k.fecha = f and k.tipo = 'retraso')
        = 'mié 03/02 · mañana · Retraso al abrir: 9 min (empezó a las 11:09; abre a las 11:00)'
    and (select motor.texto_caso(k) from public.casos_tienda k where k.centro_id = pg_temp.d('BASAURI') and k.fecha = f and k.tipo = 'a_medias')
        = 'mié 03/02 · mañana · A medias: Cierre de la mañana (falta: Cerrar turno en Woffu; Incidencias del turno registradas)');
  perform pg_temp.comprobar('Bilbao: la mañana sin abrir (un caso sin persona, 2 tareas sin hacer, sin más casos) y el retraso de la tarde con las 16:30',
    pg_temp.casos('BILBAO', f) = '[["manana", "turno_no_abierto", "", ""], ["tarde", "retraso", "", "Leire Prueba"]]'
    and (select tareas_sin_hacer = 2 and persona_tienda_id is null from public.casos_tienda
          where centro_id = pg_temp.d('BILBAO') and fecha = f and tipo = 'turno_no_abierto')
    and (select minutos_retraso = 9 and abre_en = pg_temp.a(f, '16:30') from public.casos_tienda
          where centro_id = pg_temp.d('BILBAO') and fecha = f and tipo = 'retraso'), pg_temp.casos('BILBAO', f)::text);
  perform pg_temp.comprobar('Franquicia (Rentería) y día cerrado (Barakaldo): ningún caso',
    pg_temp.casos('RENTERIA', f) = '[]' and pg_temp.casos('BARAKALDO', f) = '[]');
  perform pg_temp.comprobar('El correo del día queda encolado',
    (select count(*) from motor.correos where tipo = 'tiendas_diario' and ref = '2027-02-03') = 1);

  -- Repetir el proceso: sin duplicados y el correo, una sola vez.
  v_n := (select count(*) from public.casos_tienda where fecha = f);
  perform motor.procesar_tiendas_diario(pg_temp.a(f, '21:46'));
  perform pg_temp.comprobar('Repetir el proceso: los mismos casos y un solo correo',
    (select count(*) from public.casos_tienda where fecha = f) = v_n and v_n = 5
    and (select count(*) from motor.correos where tipo = 'tiendas_diario' and ref = '2027-02-03') = 1, v_n::text);

  -- El correo del día.
  r := motor.correo_tiendas(f, pg_temp.a(f, '21:45'));
  perform pg_temp.comprobar('Correo: el asunto',
    r ->> 'asunto' = 'Tiendas · miércoles 03/02 · 5 sin hacer o con retraso · 0 sin respuesta', r ->> 'asunto');
  perform pg_temp.comprobar('Correo: tiendas propias en el orden de la ruta (Bilbao, Basauri), con sus casos y la persona',
    r ->> 'texto' like 'TIENDAS PROPIAS · miércoles 03/02/2027%'
    and position('Bilbao:' in r ->> 'texto') < position('Basauri:' in r ->> 'texto')
    and position(E'Basauri:\n- mañana · Retraso al abrir: 9 min (empezó a las 11:09; abre a las 11:00) · Ane Prueba' in r ->> 'texto') > 0
    and position('- tarde · No hecha: Cierre del día · Ane Prueba' in r ->> 'texto') > 0
    and position('Rentería' in r ->> 'texto') = 0 and position('Barakaldo' in r ->> 'texto') = 0, r ->> 'texto');
  perform pg_temp.comprobar('Correo: turnos sin abrir, a quién se pregunta, sin respuestas de hoy ni sin respuesta',
    position(E'Turnos sin abrir en la app:\n- Bilbao · mañana (2 tareas sin hacer)' in r ->> 'texto') > 0
    and position(E'A estas personas se les pregunta en su próximo turno.\n- Leire Prueba (Bilbao)\n- Ane Prueba (Basauri)' in r ->> 'texto') = 0
    and position('- Ane Prueba (Basauri)' in r ->> 'texto') > 0 and position('- Leire Prueba (Bilbao)' in r ->> 'texto') > 0
    and position(E'RESPUESTAS DE HOY (fallos de días anteriores)\n- ninguna' in r ->> 'texto') > 0
    and position(E'SIN RESPUESTA (ya tenían que haber contestado)\n- ninguno' in r ->> 'texto') > 0, r ->> 'texto');
  r := public.servidor_correo_reclamar('tiendas_diario', '2027-02-03');
  perform pg_temp.comprobar('El correo sale por el mecanismo de siempre (servidor_correo_reclamar), con su asunto',
    (r -> 'enviar')::boolean and r ->> 'destino' = 'administracion@osasun.invalid'
    and r ->> 'asunto' like 'Tiendas · miércoles 03/02 · 5 sin hacer o con retraso · %', r::text);
  -- Arreglo (13/12): apuntar el resultado del envío, con la fecha como ref.
  r := public.servidor_correo_respuesta('tiendas_diario', '2027-02-03', 'enviado', 'resend:prueba');
  perform pg_temp.comprobar('El resultado del envío se apunta (la ref es la fecha): el correo queda enviado',
    (r ->> 'ok')::boolean and r ->> 'estado' = 'enviado'
    and (select estado from motor.correos where tipo = 'tiendas_diario' and ref = '2027-02-03') = 'enviado', r::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Jueves 04/02: «Explica…» en el siguiente turno
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-04';
  ane constant uuid := '00000000-0000-4000-c000-000000000001';
  iker constant uuid := '00000000-0000-4000-c000-000000000003';
  leire constant uuid := '00000000-0000-4000-c000-000000000002';
  jon constant uuid := '00000000-0000-4000-c000-000000000004';
  jb uuid := pg_temp.j('BASAURI', '2027-02-04');
  jl uuid := pg_temp.j('BILBAO', '2027-02-04');
  t jsonb;
  r jsonb;
  v_id uuid := gen_random_uuid();
begin
  -- Ane empieza a las 10:55: le sale la tarea, con sus 3 casos, el más antiguo primero; antes de la Apertura, no se contesta.
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a(f, '10:55'));
  t := pg_temp.explica('BASAURI', f, pg_temp.a(f, '10:56'));
  perform pg_temp.comprobar('«Explica…» sale a Ane en su siguiente turno, con sus 3 casos, el más antiguo primero',
    t ->> 'titulo' = 'Explica por qué están las siguientes tareas sin hacer.' and t -> 'para' ->> 'nombre' = 'Ane Prueba'
    and pg_temp.textos(t) = jsonb_build_array(
      'mié 03/02 · mañana · Retraso al abrir: 9 min (empezó a las 11:09; abre a las 11:00)',
      'mié 03/02 · mañana · A medias: Cierre de la mañana (falta: Cerrar turno en Woffu; Incidencias del turno registradas)',
      'mié 03/02 · tarde · No hecha: Cierre del día'), t::text);
  perform pg_temp.comprobar('Antes de la Apertura de la mañana no se puede contestar (TODAVIA_NO)',
    not (t ->> 'se_puede_marcar')::boolean
    and pg_temp.err(motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid,
                                                   pg_temp.respuestas(t, 'Se me olvidó marcarlo en la tablet'), pg_temp.a(f, '10:57'))) = 'TODAVIA_NO');
  perform pg_temp.hacer(jb, 'manana');
  t := pg_temp.explica('BASAURI', f, pg_temp.a(f, '11:05'));
  perform pg_temp.comprobar('Con la Apertura hecha, se puede contestar; no bloquea las demás tareas', (t ->> 'se_puede_marcar')::boolean, t::text);

  -- Otra persona en turno no puede contestar.
  perform pg_temp.empezar('BASAURI', iker, pg_temp.a(f, '11:06'));
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid,
                                      pg_temp.respuestas(t, 'Se me olvidó marcarlo en la tablet'), pg_temp.a(f, '11:07'));
  perform pg_temp.comprobar('Otra persona en turno: OTRA_PERSONA, con un mensaje claro',
    pg_temp.err(r) = 'OTRA_PERSONA' and r -> 'error' ->> 'mensaje' = 'Esta tarea es de Ane Prueba: solo puede contestarla esa persona, en su turno.',
    r::text);
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a(f, '11:08'));

  -- «,» o «.» o «20 €» → error, que dice cuál; una sin contestar → error; una de más de 200 → error.
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid, pg_temp.respuestas(t, ','), pg_temp.a(f, '11:10'));
  perform pg_temp.comprobar('«,» → DATOS_NO_VALIDOS: dice cuál y que hacen falta 10 letras',
    pg_temp.err(r) = 'DATOS_NO_VALIDOS'
    and r -> 'error' ->> 'mensaje' = 'La respuesta de «mié 03/02 · mañana · Retraso al abrir: 9 min (empezó a las 11:09; abre a las 11:00)» es muy corta: escribe al menos 10 letras.'
    and r -> 'error' ->> 'caso_id' = t -> 'lineas' -> 0 ->> 'caso_id', r::text);
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid,
         jsonb_build_array(jsonb_build_object('caso_id', t -> 'lineas' -> 0 ->> 'caso_id', 'texto', 'Llegué tarde por el autobús'),
                           jsonb_build_object('caso_id', t -> 'lineas' -> 1 ->> 'caso_id', 'texto', '.'),
                           jsonb_build_object('caso_id', t -> 'lineas' -> 2 ->> 'caso_id', 'texto', 'Se fue la luz y no pude 1234')),
         pg_temp.a(f, '11:10'));
  perform pg_temp.comprobar('«.» en la segunda → error que nombra la segunda',
    pg_temp.err(r) = 'DATOS_NO_VALIDOS' and r -> 'error' ->> 'caso_id' = t -> 'lineas' -> 1 ->> 'caso_id', r::text);
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid,
         jsonb_build_array(jsonb_build_object('caso_id', t -> 'lineas' -> 0 ->> 'caso_id', 'texto', 'Llegué tarde por el autobús')),
         pg_temp.a(f, '11:10'));
  perform pg_temp.comprobar('Una sin contestar → «Falta la respuesta de …»',
    pg_temp.err(r) = 'DATOS_NO_VALIDOS' and r -> 'error' ->> 'mensaje' like 'Falta la respuesta de «mié 03/02 · mañana · A medias%', r::text);
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid, pg_temp.respuestas(t, repeat('a', 201)),
                                      pg_temp.a(f, '11:10'));
  perform pg_temp.comprobar('Más de 200 caracteres → error', pg_temp.err(r) = 'DATOS_NO_VALIDOS'
    and r -> 'error' ->> 'mensaje' like '%es demasiado larga: 200 caracteres como máximo.', r::text);
  perform pg_temp.comprobar('Las letras: sin espacios, números ni signos (con tildes y ñ)',
    motor.letras('20 €, ... !!') = 0 and motor.letras('Año pasó él') = 9 and motor.letras('  ñandú   ') = 5);

  -- Todo contestado: la tarea queda hecha y cada caso guarda su respuesta y la hora. Repetirlo no da error.
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid,
         jsonb_build_array(jsonb_build_object('caso_id', t -> 'lineas' -> 0 ->> 'caso_id', 'texto', 'Llegué tarde por el autobús'),
                           jsonb_build_object('caso_id', t -> 'lineas' -> 1 ->> 'caso_id', 'texto', 'Se me olvidó marcar  los puntos'),
                           jsonb_build_object('caso_id', t -> 'lineas' -> 2 ->> 'caso_id', 'texto', 'Se fue la luz y no pude 1234')),
         pg_temp.a(f, '11:12'));
  perform pg_temp.comprobar('Todo contestado: la tarea, hecha (por Ane); los casos, con su respuesta y la hora',
    r -> 'error' is null
    and (select estado from public.tareas where id = (t ->> 'id')::uuid) = 'hecha'
    and (select jsonb_agg(respuesta order by fecha, turno, tipo <> 'retraso') from public.casos_tienda where tarea_explica_id = (t ->> 'id')::uuid)
        = '["Llegué tarde por el autobús", "Se me olvidó marcar los puntos", "Se fue la luz y no pude 1234"]'
    and (select bool_and(respondida_en = pg_temp.a(f, '11:12')) from public.casos_tienda where tarea_explica_id = (t ->> 'id')::uuid)
    and (select x ->> 'hecha_por' from jsonb_array_elements(r -> 'tareas') x where x ->> 'id' = t ->> 'id') = 'Ane Prueba', r::text);
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BASAURI'), v_id, (t ->> 'id')::uuid, pg_temp.respuestas(t, ','), pg_temp.a(f, '11:13'));
  perform pg_temp.comprobar('La misma llamada otra vez (id_cliente): sin error', r -> 'error' is null, r::text);
  perform pg_temp.empezar('BASAURI', iker, pg_temp.a(f, '17:00'));
  perform pg_temp.comprobar('Quien no tiene casos (Iker) no recibe la tarea',
    not exists (select 1 from public.tareas where jornada_id = jb and clave like 'explicar:' || iker || ':%'));
  perform pg_temp.hacer(jb, 'tarde');

  -- Leire empieza la mañana en Bilbao a las 11:00: le sale su caso; no la contesta. Jon hace la tarde.
  perform pg_temp.empezar('BILBAO', leire, pg_temp.a(f, '11:00'));
  t := pg_temp.explica('BILBAO', f, pg_temp.a(f, '11:01'));
  perform pg_temp.comprobar('A Leire le sale su caso (el retraso de la tarde del miércoles)',
    pg_temp.textos(t) = '["mié 03/02 · tarde · Retraso al abrir: 9 min (empezó a las 16:39; abre a las 16:30)"]', t::text);
  perform pg_temp.hacer(jl, 'manana');
  r := motor.contestar_explicacion_de(pg_temp.cuenta('BILBAO'), v_id, (t ->> 'id')::uuid, pg_temp.respuestas(t, 'Había mucho tráfico en la entrada'),
                                      pg_temp.a(f, '14:31'));
  perform pg_temp.comprobar('Pasado su turno (13:30 + 60 min), ya no se puede: ESTADO_NO_VALIDO',
    pg_temp.err(r) = 'ESTADO_NO_VALIDO' and r -> 'error' ->> 'mensaje' = 'Ya ha pasado la hora: te vuelve a salir en tu próximo turno.', r::text);
  perform pg_temp.empezar('BILBAO', jon, pg_temp.a(f, '16:30'));
  perform pg_temp.hacer(jl, 'tarde');

  -- El proceso de las 21:45: la «Explica…» de Leire, sin respuesta (no es un caso); la tienda, todo hecho y en hora.
  perform motor.procesar_tiendas_diario(pg_temp.a(f, '21:45'));
  perform pg_temp.comprobar('La «Explica…» sin contestar no cuenta como fallo y se cierra sin respuesta',
    pg_temp.casos('BILBAO', f) = '[]' and pg_temp.casos('BASAURI', f) = '[]'
    and (select estado = 'cancelada' and motivo_no_hecha = 'Sin respuesta: le vuelve a salir en su próximo turno'
           from public.tareas where id = (t ->> 'id')::uuid));
  r := motor.correo_tiendas(f, pg_temp.a(f, '21:45'));
  perform pg_temp.comprobar('Correo del jueves: todo hecho y en hora, las respuestas de Ane y Leire sin respuesta',
    r ->> 'asunto' = 'Tiendas · jueves 04/02 · 0 sin hacer o con retraso · 1 sin respuesta'
    and position('Bilbao: todo hecho y en hora.' in r ->> 'texto') > 0 and position('Basauri: todo hecho y en hora.' in r ->> 'texto') > 0
    and position('- Basauri · mié 03/02 · mañana · Retraso al abrir: 9 min (empezó a las 11:09; abre a las 11:00) · Ane Prueba, 11:12: «Llegué tarde por el autobús»' in r ->> 'texto') > 0
    and position(E'SIN RESPUESTA (ya tenían que haber contestado)\n- Bilbao · mié 03/02 · tarde · Retraso al abrir: 9 min (empezó a las 16:39; abre a las 16:30) · Leire Prueba · le vuelve a salir en su próximo turno' in r ->> 'texto') > 0
    and position(E'Turnos sin abrir en la app:\n- ninguno' in r ->> 'texto') > 0, r ->> 'texto');
end;
$$;

-- ---------------------------------------------------------------------------
-- Viernes 05/02: a Leire le vuelve a salir; el ajuste a 5 minutos en Portugalete
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-05';
  leire constant uuid := '00000000-0000-4000-c000-000000000002';
  unai constant uuid := '00000000-0000-4000-c000-000000000005';
  jp uuid := pg_temp.j('PORTU', '2027-02-05');
  t jsonb;
begin
  perform pg_temp.empezar('BILBAO', leire, pg_temp.a(f, '16:25'));
  t := pg_temp.explica('BILBAO', f, pg_temp.a(f, '16:26'));
  perform pg_temp.comprobar('A Leire le vuelve a salir en su siguiente turno, con lo que falta',
    pg_temp.textos(t) = '["mié 03/02 · tarde · Retraso al abrir: 9 min (empezó a las 16:39; abre a las 16:30)"]'
    and (select tarea_explica_id from public.casos_tienda where persona_tienda_id = leire) = (t ->> 'id')::uuid, t::text);

  update public.configuracion set valor = '5' where clave = 'minutos_retraso_tienda' and centro_id is null;
  perform pg_temp.empezar('PORTU', unai, pg_temp.a(f, '11:06'));
  perform pg_temp.hacer(jp, 'manana');
  perform pg_temp.empezar('PORTU', unai, pg_temp.a(f, '17:05'));
  perform pg_temp.hacer(jp, 'tarde');
  perform motor.casos_tienda_de(f, pg_temp.a(f, '21:45'));
  perform pg_temp.comprobar('Con el ajuste a 5: 6 minutos → caso; 5 → no',
    pg_temp.casos('PORTU', f) = '[["manana", "retraso", "", "Unai Prueba"]]', pg_temp.casos('PORTU', f)::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Lunes 08/02: el motivo del efectivo (al menos 10 letras)
-- ---------------------------------------------------------------------------
do $$
declare
  f constant date := '2027-02-08';
  ane constant uuid := '00000000-0000-4000-c000-000000000001';
  jo uuid := motor.generar_jornada('00000000-0000-4000-a000-000000000001', '2027-02-08');
  v_punto uuid;
  r jsonb;
begin
  insert into public.cierres_caja (centro_id, fecha, z, ventas, efectivo, glovo, nombre)
  values (pg_temp.d('BASAURI'), '2027-02-05', 100, 10, 150, 0, 'Prueba');
  perform public.servidor_guardar_reparto('00000000-0000-4000-a000-000000000002', jo, 'reparto',
    E'REPARTO\nSALE: ALMACÉN\n\nBASAURI\n1x V2 4g', 'h50-' || f, f, 'operario', null,
    jsonb_build_array(
      jsonb_build_object('num', 1, 'texto', 'REPARTO', 'clase', 'cabecera'),
      jsonb_build_object('num', 2, 'texto', 'SALE: ALMACÉN', 'clase', 'sale', 'sale', 'operario'),
      jsonb_build_object('num', 4, 'texto', 'BASAURI', 'clase', 'tienda', 'destino_id', pg_temp.d('BASAURI')),
      jsonb_build_object('num', 5, 'texto', '1x V2 4g', 'clase', 'producto', 'destino_id', pg_temp.d('BASAURI'),
                         'cantidad', 1, 'producto', 'V2', 'formato', '4g')),
    jsonb_build_array(jsonb_build_object('producto', 'V2', 'formato', '4g', 'pedido', 1, 'en_almacen', 10, 'faltan', 0, 'aviso', null, 'orden', 1)),
    jsonb_build_array(jsonb_build_object('destino_id', pg_temp.d('BASAURI'), 'items', jsonb_build_array(
      jsonb_build_object('producto', 'V2', 'formato', '4g', 'cantidad', 1, 'orden', 1)))),
    true, motor.en_local(f, '08:40'));
  update public.tareas set estado = 'hecha', iniciada_en = motor.en_local(f, '09:00'), terminada_en = motor.en_local(f, '10:40')
   where jornada_id = jo and clave in ('produccion_reparto', 'bolsas');
  update public.tareas set estado = 'en_curso', iniciada_en = motor.en_local(f, '10:50') where jornada_id = jo and clave = 'salida_reparto';
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a(f, '10:55'));
  v_punto := (select (x ->> 'id')::uuid
                from jsonb_array_elements(motor.tienda_hoy_de(pg_temp.cuenta('BASAURI'), pg_temp.a(f, '10:56')) -> 'tareas') t,
                     jsonb_array_elements(t -> 'puntos') x
               where t ->> 'clave' = 'recibe_bolsa' and x ->> 'pide' = 'efectivo');
  r := motor.entregar_efectivo_de(pg_temp.cuenta('BASAURI'), v_punto, 140, ',', pg_temp.a(f, '11:00'));
  perform pg_temp.comprobar('Efectivo: «Otra cantidad» con «,» → MOTIVO_OBLIGATORIO, con un mensaje claro',
    pg_temp.err(r) = 'MOTIVO_OBLIGATORIO'
    and r -> 'error' ->> 'mensaje' = 'El porqué tiene que tener al menos 10 letras (por ejemplo, monedas para cambio).', r::text);
  r := motor.entregar_efectivo_de(pg_temp.cuenta('BASAURI'), v_punto, 140, '10 € menos', pg_temp.a(f, '11:00'));
  perform pg_temp.comprobar('… y con «10 € menos» (5 letras), también', pg_temp.err(r) = 'MOTIVO_OBLIGATORIO', r::text);
  r := motor.entregar_efectivo_de(pg_temp.cuenta('BASAURI'), v_punto, 140, 'Monedas para cambio', pg_temp.a(f, '11:00'));
  perform pg_temp.comprobar('Un motivo válido, como siempre',
    r -> 'error' is null and (select efectivo_entregado = 140 and efectivo_motivo = 'Monedas para cambio' from public.bolsas_tienda
                               where centro_id = pg_temp.d('BASAURI') and fecha = f), r::text);
end;
$$;

-- Permisos ---------------------------------------------------------------------------
select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  perform pg_temp.comprobar('Una tienda no ve los casos (solo el servidor y Administración)',
    not exists (select 1 from public.casos_tienda));
end;
$$;
reset role;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
