-- Prueba 80 · Durango, los sábados solo por la mañana (T-0049; propietario, 02/01/2027). El sábado: la lista, las horas del
-- recuento y del cierre del día, el cierre de caja, hasta cuándo se puede marcar, los retrasos y lo no hecho, «Explica…», el
-- correo de las 21:45, «Falta el cierre» y las ventas para el envío (T-0047). El viernes de Durango y el sábado de Basauri y
-- de Rentería, igual que antes. Cuentas, nombres y ventas inventados, marzo de 2027. Transacción deshecha al final.
begin;

update public.personas set activo = false where rol = 'tienda';
update public.personas_tienda set activo = false;
update public.tareas set estado = 'hecha'
 where estado in ('pendiente', 'en_curso', 'bloqueada')
   and jornada_id in (select id from public.jornadas where persona_id = '00000000-0000-4000-a000-000000000001');
delete from public.cierres_caja;
update public.centros_trabajo set activo = true where codigo = 'DURANGO';
insert into public.configuracion (clave, centro_id, valor) values ('operario_por_defecto', null, '"00000000-0000-4000-a000-000000000001"'),
  ('cuentas_autorizadas', null, '[
  {"correo": "tienda.basauri@osasun.invalid", "nombre": "Basauri", "rol": "tienda", "centro": "BASAURI"},
  {"correo": "tienda.durango@osasun.invalid", "nombre": "Durango", "rol": "tienda", "centro": "DURANGO"},
  {"correo": "tienda.renteria@osasun.invalid", "nombre": "Rentería", "rol": "tienda", "centro": "RENTERIA"}]')
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', x.id::uuid, 'authenticated', 'authenticated', x.correo,
       '{"provider": "google", "providers": ["google"]}', '{}', now(), now()
  from (values ('00000000-0000-4000-b000-000000000001', 'tienda.basauri@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000002', 'tienda.durango@osasun.invalid'),
               ('00000000-0000-4000-b000-000000000004', 'tienda.renteria@osasun.invalid')) x(id, correo);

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
create function pg_temp.bas() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000001'::uuid $$;
create function pg_temp.dur() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000002'::uuid $$;
create function pg_temp.ren() returns uuid language sql as $$ select '00000000-0000-4000-b000-000000000004'::uuid $$;
-- La lista de un día: «clave hora», en orden.
create function pg_temp.lista(p_persona uuid, p_fecha date) returns text language sql as $$
  select string_agg(t.clave || ' ' || motor.hora_texto(t.disponible_desde), ', ' order by t.disponible_desde, t.orden)
    from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = p_fecha and t.clave not like 'video%' $$;
create function pg_temp.tarea(p_persona uuid, p_fecha date, p_clave text, p_hora text) returns jsonb language sql as $$
  select motor.tarea_tienda_json(t.id, pg_temp.a(p_fecha, p_hora)) from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = p_fecha and t.clave = p_clave $$;
create function pg_temp.faltan(p_fecha date, p_hora text) returns boolean language sql as $$
  select exists (select 1 from jsonb_array_elements(motor.totales_cierres_de(p_fecha, p_fecha, pg_temp.d('DURANGO'), pg_temp.a(p_fecha, p_hora))
                   #> '{0,propias,faltan}')) $$;
create function pg_temp.casos(p_codigo text, p_fecha date) returns text language sql as $$
  select string_agg(tipo || ' ' || turno || coalesce(' ' || tarea_titulo, ''), ', ' order by turno, tipo, tarea_titulo)
    from public.casos_tienda where centro_id = pg_temp.d(p_codigo) and fecha = p_fecha $$;

insert into public.personas_tienda (id, centro_id, nombre, cuando, turno) values
  ('00000000-0000-4000-c000-000000000001', pg_temp.d('BASAURI'), 'Ane Prueba', 'siempre', null),
  ('00000000-0000-4000-c000-000000000002', pg_temp.d('DURANGO'), 'Leire Prueba', 'siempre', null);
insert into public.configuracion (clave, centro_id, valor)
select 'ventas_tienda_activa', pg_temp.d(x), 'true' from unnest(array['BASAURI', 'DURANGO', 'RENTERIA']) x
on conflict (clave, centro_id) do update set valor = excluded.valor;
insert into public.configuracion (clave, centro_id, valor) values ('explica_tiendas_activa', null, 'true')
on conflict (clave, centro_id) do update set valor = excluded.valor;

select count(motor.generar_jornada(x.p, x.f)) as jornadas
  from (values (pg_temp.dur(), date '2027-03-12'), (pg_temp.dur(), '2027-03-13'), (pg_temp.bas(), '2027-03-13'), (pg_temp.ren(), '2027-03-13')) x(p, f);
select pg_temp.comprobar('Durango, en su ficha: el sábado solo la mañana (11:00–13:30); de lunes a viernes, los dos turnos',
  (select string_agg(h.turno || ' ' || to_char(h.hora_inicio, 'HH24:MI') || '-' || to_char(h.hora_fin, 'HH24:MI'), ', ') from public.horarios h
    where h.persona_id = pg_temp.dur() and h.dia_semana = 6) = 'manana 11:00-13:30'
  and (select count(*) from public.horarios where persona_id = pg_temp.dur() and dia_semana between 1 and 5) = 10);
select pg_temp.comprobar('El sábado en Durango: apertura, recuento a las 13:00 y cierre del día a las 13:20; nada más',
  pg_temp.lista(pg_temp.dur(), '2027-03-13') = 'apertura_manana 10:50, recuento_cajas 13:00, cierre_dia 13:20', pg_temp.lista(pg_temp.dur(), '2027-03-13'));
select pg_temp.comprobar('El viernes en Durango, como siempre',
  pg_temp.lista(pg_temp.dur(), '2027-03-12') = 'apertura_manana 10:50, cierre_manana 13:20, apertura_tarde 16:50, recuento_cajas 20:00, cierre_dia 20:20',
  pg_temp.lista(pg_temp.dur(), '2027-03-12'));
select pg_temp.comprobar('El sábado en Basauri, como siempre',
  pg_temp.lista(pg_temp.bas(), '2027-03-13') = 'apertura_manana 10:50, cierre_manana 13:20, apertura_tarde 16:50, recuento_cajas 19:00, cierre_dia 19:20',
  pg_temp.lista(pg_temp.bas(), '2027-03-13'));
select pg_temp.comprobar('El sábado en Rentería, como siempre',
  pg_temp.lista(pg_temp.ren(), '2027-03-13') = 'recuento_cajas 13:00, cierre_caja 13:20', pg_temp.lista(pg_temp.ren(), '2027-03-13'));

-- El viernes, Durango empieza la mañana a las 11:20 (retraso). El sábado, a su hora, y no hace nada más.
do $$
declare
  v jsonb;
  v_punto uuid;
  c_leire uuid := '00000000-0000-4000-c000-000000000002';
  c_ane uuid := '00000000-0000-4000-c000-000000000001';
begin
  perform motor.empezar_turno_tienda_de(pg_temp.dur(), c_leire, pg_temp.a('2027-03-12', '11:20'));
  perform motor.casos_tienda_de('2027-03-12', pg_temp.a('2027-03-12', '21:45'));
  perform pg_temp.comprobar('El viernes sin abrir por la tarde sí es un caso', pg_temp.casos('DURANGO', '2027-03-12') like '%retraso manana%turno_no_abierto tarde%',
    pg_temp.casos('DURANGO', '2027-03-12'));

  perform motor.empezar_turno_tienda_de(pg_temp.dur(), c_leire, pg_temp.a('2027-03-13', '10:55'));
  perform motor.empezar_turno_tienda_de(pg_temp.bas(), c_ane, pg_temp.a('2027-03-13', '10:55'));
  perform pg_temp.comprobar('«Explica…» del sábado: hasta una hora después de cerrar la mañana (14:30)',
    (select t.hora_limite = pg_temp.a('2027-03-13', '14:30') from public.tareas t join public.jornadas j on j.id = t.jornada_id
      where j.persona_id = pg_temp.dur() and j.fecha = '2027-03-13' and t.contenido = 'explicar'));
  perform pg_temp.comprobar('El cierre del día se puede marcar de 13:20 a 14:30; después consta como no hecho',
    not (pg_temp.tarea(pg_temp.dur(), '2027-03-13', 'cierre_dia', '13:19') ->> 'se_puede_marcar')::boolean
    and (pg_temp.tarea(pg_temp.dur(), '2027-03-13', 'cierre_dia', '13:20') ->> 'se_puede_marcar')::boolean
    and (pg_temp.tarea(pg_temp.dur(), '2027-03-13', 'cierre_dia', '14:29') ->> 'se_puede_marcar')::boolean
    and (pg_temp.tarea(pg_temp.dur(), '2027-03-13', 'cierre_dia', '14:30') ->> 'no_hecha')::boolean);
  perform pg_temp.comprobar('«Falta el cierre» sale en el panel desde las 14:30, no a las 20:30',
    not pg_temp.faltan('2027-03-13', '14:29') and pg_temp.faltan('2027-03-13', '14:30') and not pg_temp.faltan('2027-03-12', '21:29'));
  perform pg_temp.comprobar('Por la tarde no hay turno: entrar a las 17:20 no es un retraso',
    motor.turno_tienda_ahora(pg_temp.dur(), pg_temp.a('2027-03-13', '17:20')) is null
    and motor.empezar_turno_tienda_de(pg_temp.dur(), c_leire, pg_temp.a('2027-03-13', '17:20')) is not null);
  perform motor.casos_tienda_de('2027-03-13', pg_temp.a('2027-03-13', '21:45'));
  perform pg_temp.comprobar('Lo que queda sin hacer el sábado es de la mañana, sin «turno sin abrir» por la tarde',
    pg_temp.casos('DURANGO', '2027-03-13') not like '%tarde%' and pg_temp.casos('DURANGO', '2027-03-13') not like '%retraso%'
    and pg_temp.casos('DURANGO', '2027-03-13') like '%no_hecha manana Cierre del día%no_hecha manana Recuento de cajas%', pg_temp.casos('DURANGO', '2027-03-13'));
  perform pg_temp.comprobar('En Basauri, la tarde del sábado sin abrir sigue siendo un caso', pg_temp.casos('BASAURI', '2027-03-13') like '%turno_no_abierto tarde%',
    pg_temp.casos('BASAURI', '2027-03-13'));
  v := motor.correo_tiendas('2027-03-13', pg_temp.a('2027-03-13', '21:45'));
  perform pg_temp.comprobar('El correo de las 21:45: Basauri · tarde sale como turno sin abrir; Durango · tarde, no',
    v ->> 'texto' like '%Basauri · tarde%' and v ->> 'texto' not like '%Durango · tarde%', v ->> 'texto');

  -- El sábado siguiente lo hace todo: el recuento y la caja, al cerrar la mañana.
  perform motor.empezar_turno_tienda_de(pg_temp.dur(), c_leire, pg_temp.a('2027-03-20', '10:55'));
  select e.id into v_punto from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = pg_temp.dur() and j.fecha = '2027-03-20' and motor.punto_especial(e) = 'cierre_caja';
  v := motor.cuadrar_caja_de(pg_temp.dur(), v_punto, true, null, pg_temp.a('2027-03-20', '13:25'));
  perform pg_temp.comprobar('La caja, después del recuento, también el sábado', v #>> '{error,codigo}' = 'RECUENTO_PENDIENTE', v ->> 'error');
  update public.tareas t set estado = 'hecha' from public.jornadas j
   where j.id = t.jornada_id and j.persona_id = pg_temp.dur() and j.fecha = '2027-03-20' and t.clave = 'recuento_cajas';
  v := motor.cuadrar_caja_de(pg_temp.dur(), v_punto, true, null, pg_temp.a('2027-03-20', '13:25'));
  perform pg_temp.comprobar('La caja del sábado se cierra a las 13:25 y ya no falta',
    v -> 'error' is null and exists (select 1 from public.cierres_caja where centro_id = pg_temp.d('DURANGO') and fecha = '2027-03-20' and coincide)
    and not pg_temp.faltan('2027-03-20', '15:00'), v ->> 'error');
  perform pg_temp.comprobar('Las ventas de hoy se cierran a las 21:30 para todas, como antes',
    not (motor.caja_hoy_json(pg_temp.a('2027-03-20', '21:29')) ->> 'cerrada')::boolean and (motor.caja_hoy_json(pg_temp.a('2027-03-20', '21:30')) ->> 'cerrada')::boolean);
end $$;

-- T-0047: las ventas del sábado por la mañana siguen contando en lo que vende a la semana.
insert into public.catalogo_categorias (nombre, orden, activa) values ('Prueba80', 9000, true);
insert into public.catalogo_formatos (categoria_id, nombre, orden, activo, precio) select id, '4 gr', 1, true, 18 from public.catalogo_categorias where nombre = 'Prueba80';
insert into public.catalogo_productos (categoria_id, nombre, estado, orden) select id, 'Prueba80 Kush', 'venta', 1 from public.catalogo_categorias where nombre = 'Prueba80';
insert into public.catalogo_producto_formatos (producto_id, formato_id, activo)
select p.id, f.id, true from public.catalogo_productos p join public.catalogo_formatos f on f.categoria_id = p.categoria_id where p.nombre = 'Prueba80 Kush';
insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en)
select pg_temp.d('DURANGO'), x.f, p.id, t.id, x.n, x.m, pg_temp.a(x.f, '12:00')
  from public.catalogo_productos p join public.catalogo_formatos t on t.categoria_id = p.categoria_id
  cross join (values (date '2027-03-01', 20, 'recuento'), ('2027-03-06', -2, 'venta'), ('2027-03-13', -4, 'venta'), ('2027-03-12', -2, 'venta')) x(f, n, m)
 where p.nombre = 'Prueba80 Kush';
select pg_temp.comprobar('El envío a Durango: (2 + 4 de los sábados + 2 del viernes) ÷ 4 semanas',
  x = 'Vende 2 a la semana · tiene 12', x)
  from (select motor.ventas_stock_tiendas_json(pg_temp.a('2027-03-15', '08:30')) -> 'envio' -> (pg_temp.d('DURANGO')::text) -> 'Prueba80 Kush|4 gr' ->> 'texto' as x) q;

select n, prueba, case when ok then 'OK' else 'FALLO' end, detalle from _r order by n;
rollback;
