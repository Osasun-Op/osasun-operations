-- Prueba 51 · Pausa de «Explica…» (T-0019 · Tarea 47; revisión del PR #54, 12/12/2026). Con explica_tiendas_activa = false
-- no se crea ninguna «Explica…» al empezar el turno; los casos y el correo siguen igual. Con true, vuelve a salir con los
-- casos que quedaban. Cuentas y nombres inventados (@osasun.invalid). Transacción deshecha al final.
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

do $$
declare
  f constant date := '2027-02-03';
  ane constant uuid := '00000000-0000-4000-c000-000000000001';
  jb uuid := pg_temp.j('BASAURI', '2027-02-03');
  jb2 uuid := pg_temp.j('BASAURI', '2027-02-04');
  jb3 uuid := pg_temp.j('BASAURI', '2027-02-05');
begin
  perform pg_temp.comprobar('El ajuste está en false', (select valor #>> '{}' from public.configuracion
                                                         where clave = 'explica_tiendas_activa' and centro_id is null) = 'false');
  -- Miércoles: Ane abre la mañana a las 11:09 (retraso de 9 min) y deja sin hacer el «Cierre del día».
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a(f, '11:09'));
  perform pg_temp.hacer(jb, 'manana');
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a(f, '16:58'));
  perform pg_temp.hacer(jb, 'tarde', array['cierre_dia']);
  perform motor.procesar_tiendas_diario(pg_temp.a(f, '21:45'));
  perform pg_temp.comprobar('Los casos se siguen creando',
    pg_temp.casos('BASAURI', f) = '[["manana", "retraso", "", "Ane Prueba"], ["tarde", "no_hecha", "Cierre del día", "Ane Prueba"]]',
    pg_temp.casos('BASAURI', f)::text);
  perform pg_temp.comprobar('El correo se sigue encolando',
    (select count(*) from motor.correos where tipo = 'tiendas_diario' and ref = '2027-02-03') = 1
    and motor.correo_tiendas(f, pg_temp.a(f, '21:45')) ->> 'asunto' = 'Tiendas · miércoles 03/02 · 2 sin hacer o con retraso · 0 sin respuesta');

  -- Jueves: Ane empieza su turno con casos sin contestar: no le sale «Explica…».
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a('2027-02-04', '10:55'));
  perform pg_temp.comprobar('En pausa, al empezar el turno no sale «Explica…»',
    pg_temp.explica('BASAURI', '2027-02-04', pg_temp.a('2027-02-04', '11:05')) is null
    and not exists (select 1 from public.tareas where contenido = 'explicar')
    and (select bool_and(tarea_explica_id is null and respuesta is null) from public.casos_tienda where persona_tienda_id = ane));
  perform pg_temp.hacer(jb2, 'manana');
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a('2027-02-04', '16:58'));
  perform pg_temp.hacer(jb2, 'tarde');
  perform motor.procesar_tiendas_diario(pg_temp.a('2027-02-04', '21:45'));
  perform pg_temp.comprobar('El correo del jueves: nada «sin respuesta» (no se ha preguntado)',
    motor.correo_tiendas('2027-02-04', pg_temp.a('2027-02-04', '21:45')) ->> 'asunto'
      = 'Tiendas · jueves 04/02 · 0 sin hacer o con retraso · 0 sin respuesta');

  -- Se reactiva: el viernes le sale con los dos casos.
  update public.configuracion set valor = 'true' where clave = 'explica_tiendas_activa' and centro_id is null;
  perform pg_temp.empezar('BASAURI', ane, pg_temp.a('2027-02-05', '10:55'));
  perform pg_temp.comprobar('Reactivada, le sale en su siguiente turno con lo que quedaba',
    pg_temp.textos(pg_temp.explica('BASAURI', '2027-02-05', pg_temp.a('2027-02-05', '11:05'))) = jsonb_build_array(
      'mié 03/02 · mañana · Retraso al abrir: 9 min (empezó a las 11:09; abre a las 11:00)',
      'mié 03/02 · tarde · No hecha: Cierre del día'));
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
