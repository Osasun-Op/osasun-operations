-- T-0021 · Tarea 50 · Recuento de cajas y cierre de caja con los totales de la app (decisiones del propietario del
-- 14/12/2026). Solo en las tiendas con ventas en la tablet (ajuste ventas_tienda_activa); con el ajuste en false nada
-- cambia: no sale el recuento, el cierre de caja sigue con cerrar_caja y el correo tiendas_diario es el de siempre.
--   1. «Recuento de cajas»: tarea aparte en el último turno, 30 minutos antes de cerrar (contenido recuento_cajas).
--      A ciegas: la tienda nunca ve la cifra de la app. Se cuenta todo de una vez: salen los productos activos (a la
--      venta o solo regalo) con stock distinto de 0 en la tienda (también en negativo), por categoría y en el orden
--      del catálogo. contar_cajas: la primera vuelta manda todas las líneas; las que no coinciden se vuelven a contar
--      (segunda vuelta, solo esas) y lo de la segunda vuelta queda como bueno, con su diferencia. El stock de cada línea
--      queda fijado al contarla (un movimiento «recuento» con la diferencia); las ventas de después siguen restando.
--      Se cierra a mano con «Está todo contado» (terminar_recuento); no se puede cerrar con líneas sin contar (si una
--      caja no aparece, se cuenta 0). Si no se hace, no pasa al día siguiente: queda como no hecha (en las propias,
--      para las «Explica…» como las demás) y el correo dice «sin hacer».
--   2. Anular una venta de hoy devuelve al stock solo las cajas que se movieron después de contar esa línea en el
--      último recuento.
--   3. Cierre de caja (propias, en «Cierre del día»; franquicias, en «Cierre de caja»): espera al recuento («Haz
--      primero el recuento de cajas.») y se cuadra con la Z: cuadrar_caja(elemento_id, coincide, motivo), con los
--      totales de la app; si no coincide, motivo de 10 letras como mínimo. cierres_caja guarda los totales de la app
--      (z = efectivo + tarjeta, nº de ventas, efectivo, tarjeta, Glovo), coincide y motivo. El efectivo que espera
--      «Recibe la bolsa» sale así de las ventas de la app (efectivo_pendiente no cambia: lee cierres_caja).
--   4. Correo tiendas_diario: un apartado para las tiendas con ventas activas (recuento y cierre de caja).
-- No toca el almacén, el reparto, los envíos, las peticiones, los atascados, el sin granel, los pedidos de cliente,
-- las muestras, la lectura de la hoja, servidor_guardar_stock, el catálogo ni los puntos de las tareas de cierre.
-- Deshacer: con el ajuste en false todo queda como hoy. Si hace falta: volver a crear motor.insertar_desde_plantilla
-- (20261102190536), motor.marcar_punto_de y motor.cerrar_caja_de (20261103211530), motor.tarea_tienda_json y
-- motor.correo_tiendas (20261212093012) y motor.anular_venta_guardada (20261214180012) como estaban; borrar las
-- funciones nuevas (public.recuento_cajas, contar_cajas, terminar_recuento, cuadrar_caja, sus motor.api_* y motor.*_de,
-- y las ayudas motor.lineas_recuento, grupos_recuento, recuento_de, recuento_estado_json, cuadra_con_app,
-- caja_app_json, recuento_pendiente), las plantillas recuento_cajas, las tablas recuento_tienda_lineas y
-- recuentos_tienda, la columna movimientos_stock_tienda.recuento_linea_id y las columnas tarjeta, coincide y motivo de
-- cierres_caja; y volver a poner los checks de contenido y de motivo como estaban.

-- ---------------------------------------------------------------------------
-- 1. Contenido nuevo, tablas y columnas
-- ---------------------------------------------------------------------------
alter table public.plantillas_tarea drop constraint plantillas_tarea_contenido_check;
alter table public.plantillas_tarea add constraint plantillas_tarea_contenido_check
  check (contenido in ('simple', 'produccion_reparto', 'bolsas', 'stock_35', 'recuento', 'puntos', 'video',
                       'reposicion', 'muestras', 'atascados', 'recuento_cajas'));
alter table public.tareas drop constraint tareas_contenido_check;
alter table public.tareas add constraint tareas_contenido_check
  check (contenido in ('simple', 'produccion_reparto', 'bolsas', 'stock_35', 'recuento', 'puntos', 'video', 'reposicion',
                       'muestras', 'atascados', 'explicar', 'recuento_cajas'));

create table public.recuentos_tienda (
  id                         uuid primary key default gen_random_uuid(),
  centro_id                  uuid not null references public.centros_trabajo (id),
  fecha                      date not null,
  tarea_id                   uuid not null unique references public.tareas (id),
  estado                     text not null check (estado in ('recontar', 'contado', 'cerrado')),
  vuelta1_id_cliente         uuid unique,
  vuelta1_en                 timestamptz not null,
  vuelta1_persona_tienda_id  uuid references public.personas_tienda (id),
  vuelta1_nombre             text,
  vuelta2_id_cliente         uuid unique,
  vuelta2_en                 timestamptz,
  vuelta2_persona_tienda_id  uuid references public.personas_tienda (id),
  vuelta2_nombre             text,
  cerrado_en                 timestamptz,
  cerrado_persona_tienda_id  uuid references public.personas_tienda (id),
  cerrado_nombre             text,
  check ((estado = 'cerrado') = (cerrado_en is not null))
);
comment on table public.recuentos_tienda is
  'Recuento de cajas de una tienda con ventas en la tablet (T-0021 · Tarea 50): uno por tarea. recontar: hay líneas que '
  'volver a contar; contado: falta «Está todo contado»; cerrado.';
create index recuentos_tienda_centro_idx on public.recuentos_tienda (centro_id, fecha);
create index recuentos_tienda_vuelta1_persona_idx on public.recuentos_tienda (vuelta1_persona_tienda_id);
create index recuentos_tienda_vuelta2_persona_idx on public.recuentos_tienda (vuelta2_persona_tienda_id);
create index recuentos_tienda_cerrado_persona_idx on public.recuentos_tienda (cerrado_persona_tienda_id);

create table public.recuento_tienda_lineas (
  id           uuid primary key default gen_random_uuid(),
  recuento_id  uuid not null references public.recuentos_tienda (id) on delete cascade,
  producto_id  uuid not null references public.catalogo_productos (id),
  formato_id   uuid not null references public.catalogo_formatos (id),
  contadas1    integer not null check (contadas1 between 0 and 9999),
  esperadas1   integer not null,
  contadas2    integer check (contadas2 between 0 and 9999),
  esperadas2   integer,
  diferencia   integer,
  fijada_en    timestamptz,
  unique (recuento_id, producto_id, formato_id),
  check ((fijada_en is null) = (diferencia is null)),
  check ((contadas2 is null) = (esperadas2 is null))
);
comment on table public.recuento_tienda_lineas is
  'Líneas de cada recuento: lo contado y lo que decía la app en cada vuelta. diferencia y fijada_en: desde cuándo el '
  'stock de esa línea es lo contado (contadas - esperadas de la vuelta que la fijó).';
create index recuento_tienda_lineas_producto_idx on public.recuento_tienda_lineas (producto_id, formato_id, fijada_en);
create index recuento_tienda_lineas_formato_idx on public.recuento_tienda_lineas (formato_id);

alter table public.movimientos_stock_tienda drop constraint movimientos_stock_tienda_motivo_check;
alter table public.movimientos_stock_tienda add constraint movimientos_stock_tienda_motivo_check
  check (motivo in ('venta', 'regalo', 'entrega', 'anulacion', 'recuento'));
alter table public.movimientos_stock_tienda
  add column recuento_linea_id uuid references public.recuento_tienda_lineas (id);
create index movimientos_stock_tienda_recuento_idx on public.movimientos_stock_tienda (recuento_linea_id);

alter table public.cierres_caja
  add column tarjeta numeric(10, 2) check (tarjeta >= 0),
  add column coincide boolean,
  add column motivo text;
comment on column public.cierres_caja.coincide is
  'T-0021 · Tarea 50: con ventas en la tablet, si la Z coincide con los totales de la app (z, ventas, efectivo, tarjeta '
  'y glovo son los de la app). null: cierre apuntado a mano (cerrar_caja).';

do $$
declare t text;
begin
  foreach t in array array['recuentos_tienda', 'recuento_tienda_lineas'] loop
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy lectura on public.%I for select to authenticated using ((select motor.es_admin()))', t);
  end loop;
end;
$$;

-- «Recuento de cajas» en cada tienda: en el último turno, 30 minutos antes de cerrar, los mismos días que su cierre.
-- Solo se crea en las tiendas con ventas en la tablet (motor.insertar_desde_plantilla).
insert into public.plantillas_tarea (centro_id, codigo, titulo, porque, programacion, dias_semana, turno,
                                     hora_desde, minutos_desde, alterna_turno, contenido, puntos, no_terminada, orden, activa)
select c.id, 'recuento_cajas', 'Recuento de cajas',
       'Para que el stock de la app sea el que hay en la tienda. Cuenta todo y pulsa «Está todo contado».',
       'dia_semana', '{1,2,3,4,5,6}'::smallint[], null, 'fin', -30, false, 'recuento_cajas', '{}'::text[], 'nada', 85, true
  from public.centros_trabajo c where c.tipo = 'tienda'
on conflict (centro_id, codigo) do nothing;

-- ---------------------------------------------------------------------------
-- 2. Ayudas del recuento
-- ---------------------------------------------------------------------------
-- Lo que hay que contar en una tienda: productos activos (a la venta o solo regalo) con stock distinto de 0.
create or replace function motor.lineas_recuento(p_centro uuid)
returns table (producto_id uuid, formato_id uuid)
language sql stable set search_path = '' as $$
  select m.producto_id, m.formato_id
    from public.movimientos_stock_tienda m
    join public.catalogo_productos p on p.id = m.producto_id and p.estado in ('venta', 'regalo')
   where m.centro_id = p_centro
   group by m.producto_id, m.formato_id
  having sum(m.cantidad) <> 0
$$;

-- Unas líneas (producto_id, formato_id) por categoría, en el orden del catálogo, sin cifras.
create or replace function motor.grupos_recuento(p_pares jsonb)
returns jsonb language sql stable set search_path = '' as $$
  with l as (
    select (x ->> 'producto_id')::uuid as producto_id, (x ->> 'formato_id')::uuid as formato_id
      from jsonb_array_elements(coalesce(p_pares, '[]')) x),
  d as (
    select c.id as cid, c.nombre as categoria, c.orden as corden, l.producto_id, l.formato_id, p.nombre as producto,
           p.orden as porden, f.nombre as formato, f.orden as forden
      from l join public.catalogo_productos p on p.id = l.producto_id
      join public.catalogo_formatos f on f.id = l.formato_id
      join public.catalogo_categorias c on c.id = p.categoria_id),
  g as (
    select cid, categoria, corden,
           jsonb_agg(jsonb_build_object('producto_id', producto_id, 'formato_id', formato_id, 'producto', producto,
                                        'formato', formato, 'texto', producto || ' ' || formato)
                     order by porden, producto, forden, formato) as lineas
      from d group by cid, categoria, corden)
  select coalesce(jsonb_agg(jsonb_build_object('categoria', categoria, 'lineas', lineas) order by corden, categoria),
                  '[]'::jsonb)
    from g
$$;

-- El recuento de una tarea para la tablet, sin cifras de la app. estado: contar (primera vuelta: todas las líneas),
-- recontar (segunda vuelta: solo las que no coinciden), contado (falta «Está todo contado») o cerrado.
create or replace function motor.recuento_de(p_tarea uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  t public.tareas;
  j public.jornadas;
  r public.recuentos_tienda;
  v_pares jsonb;
begin
  select * into t from public.tareas where id = p_tarea;
  select * into j from public.jornadas where id = t.jornada_id;
  select * into r from public.recuentos_tienda where tarea_id = p_tarea;
  if r.id is null then
    select coalesce(jsonb_agg(jsonb_build_object('producto_id', x.producto_id, 'formato_id', x.formato_id)), '[]')
      into v_pares from motor.lineas_recuento(j.centro_id) x;
  elsif r.estado = 'recontar' then
    select coalesce(jsonb_agg(jsonb_build_object('producto_id', l.producto_id, 'formato_id', l.formato_id)), '[]')
      into v_pares from public.recuento_tienda_lineas l where l.recuento_id = r.id and l.fijada_en is null;
  else
    v_pares := '[]';
  end if;
  return jsonb_build_object(
    'tarea_id', t.id,
    'estado', coalesce(r.estado, 'contar'),
    'vuelta', case when r.id is null then 1 when r.estado = 'recontar' then 2 end,
    'lineas', jsonb_array_length(v_pares),
    'categorias', motor.grupos_recuento(v_pares),
    'contadas', (select count(*)::int from public.recuento_tienda_lineas l where l.recuento_id = r.id));
end;
$$;

-- Lo que enseña la tarea en tienda_hoy: en qué punto está, sin cifras.
create or replace function motor.recuento_estado_json(p_tarea uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'estado', coalesce(r.estado, 'contar'),
    'a_recontar', (select count(*)::int from public.recuento_tienda_lineas l where l.recuento_id = r.id and l.fijada_en is null))
    from (select 1) x left join public.recuentos_tienda r on r.tarea_id = p_tarea
$$;

-- El recuento de cajas de esa jornada que falta por cerrar (null si no hay o ya está hecho).
create or replace function motor.recuento_pendiente(p_jornada uuid)
returns uuid language sql stable set search_path = '' as $$
  select t.id from public.tareas t
   where t.jornada_id = p_jornada and t.contenido = 'recuento_cajas' and t.estado in ('pendiente', 'en_curso')
   order by t.creada_en limit 1
$$;

-- La tarea de recuento de la cuenta de tienda (o null).
create or replace function motor.tarea_recuento(p_persona uuid, p_tarea uuid)
returns public.tareas language sql stable set search_path = '' as $$
  select t.* from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where t.id = p_tarea and j.persona_id = p_persona and t.contenido = 'recuento_cajas'
$$;

-- ---------------------------------------------------------------------------
-- 3. La tienda: ver, contar y cerrar el recuento
-- ---------------------------------------------------------------------------
create or replace function motor.recuento_cajas_de(p_persona uuid, p_tarea uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  t public.tareas;
begin
  if motor.centro_ventas(p_persona) is null then
    return motor.error_ventas_inactivas();
  end if;
  t := motor.tarea_recuento(p_persona, p_tarea);
  if t.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa tarea no existe.');
  end if;
  return motor.recuento_de(t.id);
end;
$$;

-- Una vuelta del recuento. p_conteo: [{producto_id, formato_id, cajas}]. Primera vuelta: todas las líneas que salen
-- (puede llevar alguna más de un producto activo); segunda: solo las que no coincidían. Reintentar con el mismo
-- id_cliente devuelve lo mismo sin guardar otra vez.
create or replace function motor.contar_cajas_de(p_persona uuid, p_id_cliente uuid, p_tarea uuid, p_conteo jsonb,
                                                 p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  t public.tareas;
  r public.recuentos_tienda;
  tt public.turnos_tienda;
  v_error jsonb;
  v_otro uuid;
  v_conteo jsonb := '[]';
  v_faltan jsonb;
  v_sobran jsonb;
  v_recontar integer;
  v_vuelta integer;
  x jsonb;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el id_cliente del recuento.');
  end if;
  t := motor.tarea_recuento(p_persona, p_tarea);
  if t.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa tarea no existe.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('recuento:' || t.id, 0));
  -- Reintento: lo mismo, sin guardar otra vez.
  select k.tarea_id into v_otro from public.recuentos_tienda k
   where k.vuelta1_id_cliente = p_id_cliente or k.vuelta2_id_cliente = p_id_cliente;
  if v_otro is not null then
    if v_otro <> t.id then
      return motor.error('DATOS_NO_VALIDOS', 'Ese id_cliente ya se ha usado.');
    end if;
    return motor.recuento_de(t.id) || jsonb_build_object('ya_guardado', true);
  end if;
  v_error := motor.tarea_tienda_marcable(p_persona, t.id, 'recuento_cajas', p_ahora);
  if v_error is not null then
    return v_error;
  end if;
  select * into r from public.recuentos_tienda where tarea_id = t.id;
  if r.estado in ('contado', 'cerrado') then
    return motor.error('ESTADO_NO_VALIDO', 'Ya está todo contado: pulsa «Está todo contado».');
  end if;
  -- El conteo: una lista de líneas con producto, formato y cajas (número entero de 0 a 9999), sin repetir.
  if p_conteo is null or jsonb_typeof(p_conteo) <> 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'El conteo tiene que ser una lista de líneas.');
  end if;
  for x in select * from jsonb_array_elements(p_conteo) loop
    if jsonb_typeof(x) <> 'object'
       or coalesce(x ->> 'producto_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or coalesce(x ->> 'formato_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or jsonb_typeof(x -> 'cajas') is distinct from 'number'
       or (x ->> 'cajas')::numeric <> trunc((x ->> 'cajas')::numeric)
       or (x ->> 'cajas')::numeric not between 0 and 9999 then
      return motor.error('DATOS_NO_VALIDOS', 'Cada línea lleva el producto, el formato y las cajas contadas (de 0 a 9999).');
    end if;
    v_conteo := v_conteo || jsonb_build_object('producto_id', (x ->> 'producto_id')::uuid, 'formato_id', (x ->> 'formato_id')::uuid,
                                               'cajas', (x ->> 'cajas')::int);
  end loop;
  if (select count(*) <> count(distinct (c ->> 'producto_id', c ->> 'formato_id')) from jsonb_array_elements(v_conteo) c) then
    return motor.error('DATOS_NO_VALIDOS', 'Hay líneas repetidas.');
  end if;
  tt := motor.en_turno_tienda(t.jornada_id);

  if r.id is null then
    -- Primera vuelta: todas las líneas que salen ahora.
    v_vuelta := 1;
    select coalesce(jsonb_agg(jsonb_build_object('producto_id', e.producto_id, 'formato_id', e.formato_id)), '[]') into v_faltan
      from motor.lineas_recuento(v_centro) e
     where not exists (select 1 from jsonb_array_elements(v_conteo) c
                        where (c ->> 'producto_id')::uuid = e.producto_id and (c ->> 'formato_id')::uuid = e.formato_id);
    if jsonb_array_length(v_faltan) > 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Faltan por contar: '
                         || (select string_agg(l ->> 'texto', ', ')
                               from jsonb_array_elements(motor.grupos_recuento(v_faltan)) g, jsonb_array_elements(g -> 'lineas') l) || '.',
                         jsonb_build_object('faltan', motor.grupos_recuento(v_faltan)));
    end if;
    -- Alguna más: solo de productos activos, con un formato de su categoría.
    if exists (select 1 from jsonb_array_elements(v_conteo) c
                where not exists (select 1 from public.catalogo_productos p
                                    join public.catalogo_formatos f on f.categoria_id = p.categoria_id
                                   where p.id = (c ->> 'producto_id')::uuid and f.id = (c ->> 'formato_id')::uuid
                                     and p.estado in ('venta', 'regalo'))) then
      return motor.error('DATOS_NO_VALIDOS', 'Hay líneas que no son de un producto activo con ese formato.');
    end if;
    insert into public.recuentos_tienda (centro_id, fecha, tarea_id, estado, vuelta1_id_cliente, vuelta1_en,
                                         vuelta1_persona_tienda_id, vuelta1_nombre)
    values (v_centro, motor.fecha_local(p_ahora), t.id, 'recontar', p_id_cliente, p_ahora, tt.persona_tienda_id, tt.nombre)
    returning * into r;
    insert into public.recuento_tienda_lineas (recuento_id, producto_id, formato_id, contadas1, esperadas1, diferencia, fijada_en)
    select r.id, s.producto_id, s.formato_id, s.cajas, s.esperadas,
           case when s.cajas = s.esperadas then 0 end, case when s.cajas = s.esperadas then p_ahora end
      from (select (c ->> 'producto_id')::uuid as producto_id, (c ->> 'formato_id')::uuid as formato_id, (c ->> 'cajas')::int as cajas,
                   motor.stock_tienda(v_centro, (c ->> 'producto_id')::uuid, (c ->> 'formato_id')::uuid) as esperadas
              from jsonb_array_elements(v_conteo) c) s;
  else
    -- Segunda vuelta: solo las que no coincidían; queda lo que se cuenta ahora, con su diferencia.
    v_vuelta := 2;
    select coalesce(jsonb_agg(jsonb_build_object('producto_id', l.producto_id, 'formato_id', l.formato_id)), '[]') into v_faltan
      from public.recuento_tienda_lineas l
     where l.recuento_id = r.id and l.fijada_en is null
       and not exists (select 1 from jsonb_array_elements(v_conteo) c
                        where (c ->> 'producto_id')::uuid = l.producto_id and (c ->> 'formato_id')::uuid = l.formato_id);
    if jsonb_array_length(v_faltan) > 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Faltan por volver a contar: '
                         || (select string_agg(l ->> 'texto', ', ')
                               from jsonb_array_elements(motor.grupos_recuento(v_faltan)) g, jsonb_array_elements(g -> 'lineas') l) || '.',
                         jsonb_build_object('faltan', motor.grupos_recuento(v_faltan)));
    end if;
    select coalesce(jsonb_agg(c), '[]') into v_sobran from jsonb_array_elements(v_conteo) c
     where not exists (select 1 from public.recuento_tienda_lineas l
                        where l.recuento_id = r.id and l.fijada_en is null
                          and l.producto_id = (c ->> 'producto_id')::uuid and l.formato_id = (c ->> 'formato_id')::uuid);
    if jsonb_array_length(v_sobran) > 0 then
      return motor.error('DATOS_NO_VALIDOS', 'En esta vuelta solo se vuelven a contar las que no coincidían.');
    end if;
    update public.recuento_tienda_lineas l
       set contadas2 = s.cajas, esperadas2 = s.esperadas, diferencia = s.cajas - s.esperadas, fijada_en = p_ahora
      from (select (c ->> 'producto_id')::uuid as producto_id, (c ->> 'formato_id')::uuid as formato_id, (c ->> 'cajas')::int as cajas,
                   motor.stock_tienda(v_centro, (c ->> 'producto_id')::uuid, (c ->> 'formato_id')::uuid) as esperadas
              from jsonb_array_elements(v_conteo) c) s
     where l.recuento_id = r.id and l.producto_id = s.producto_id and l.formato_id = s.formato_id;
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                                 persona_tienda_id, nombre, creado_en, recuento_linea_id)
    select v_centro, motor.fecha_local(p_ahora), l.producto_id, l.formato_id, l.diferencia, 'recuento',
           tt.persona_tienda_id, tt.nombre, p_ahora, l.id
      from public.recuento_tienda_lineas l
     where l.recuento_id = r.id and l.contadas2 is not null and l.diferencia <> 0
     order by l.producto_id, l.formato_id;
    update public.recuentos_tienda
       set vuelta2_id_cliente = p_id_cliente, vuelta2_en = p_ahora, vuelta2_persona_tienda_id = tt.persona_tienda_id,
           vuelta2_nombre = tt.nombre
     where id = r.id;
  end if;
  select count(*) into v_recontar from public.recuento_tienda_lineas where recuento_id = r.id and fijada_en is null;
  update public.recuentos_tienda set estado = case when v_recontar > 0 then 'recontar' else 'contado' end where id = r.id;
  update public.tareas set iniciada_en = coalesce(iniciada_en, p_ahora) where id = t.id;
  perform motor.registrar('recuento_contado', p_persona, t.jornada_id, t.id,
    jsonb_build_object('vuelta', v_vuelta, 'lineas', jsonb_array_length(v_conteo), 'a_recontar', v_recontar,
                       'a_las', p_ahora, 'por', tt.nombre));
  return motor.recuento_de(t.id) || jsonb_build_object('ya_guardado', false);
end;
$$;

-- «Está todo contado»: cierra el recuento (todo contado y vuelto a contar lo que no coincidía) y la tarea.
create or replace function motor.terminar_recuento_de(p_persona uuid, p_tarea uuid, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  t public.tareas;
  r public.recuentos_tienda;
  tt public.turnos_tienda;
  v_error jsonb;
  v_lineas integer;
  v_dif integer;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  t := motor.tarea_recuento(p_persona, p_tarea);
  if t.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa tarea no existe.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('recuento:' || t.id, 0));
  v_error := motor.tarea_tienda_marcable(p_persona, t.id, 'recuento_cajas', p_ahora);
  if v_error is not null then
    return v_error;
  end if;
  select * into r from public.recuentos_tienda where tarea_id = t.id;
  tt := motor.en_turno_tienda(t.jornada_id);
  if r.id is null then
    -- Sin nada que contar, se puede cerrar directamente.
    if exists (select 1 from motor.lineas_recuento(v_centro)) then
      return motor.error('ESTADO_NO_VALIDO', 'Primero cuenta todas las cajas.');
    end if;
    insert into public.recuentos_tienda (centro_id, fecha, tarea_id, estado, vuelta1_en, vuelta1_persona_tienda_id, vuelta1_nombre)
    values (v_centro, motor.fecha_local(p_ahora), t.id, 'contado', p_ahora, tt.persona_tienda_id, tt.nombre)
    returning * into r;
  elsif r.estado = 'recontar' then
    return motor.error('ESTADO_NO_VALIDO', 'Vuelve a contar primero las que no coinciden.');
  end if;
  update public.recuentos_tienda
     set estado = 'cerrado', cerrado_en = p_ahora, cerrado_persona_tienda_id = tt.persona_tienda_id, cerrado_nombre = tt.nombre
   where id = r.id;
  select count(*), count(*) filter (where diferencia <> 0) into v_lineas, v_dif
    from public.recuento_tienda_lineas where recuento_id = r.id;
  perform motor.cerrar_tarea_tienda(p_persona, t.id, 'hecha',
    'Recuento: ' || v_lineas || case when v_lineas = 1 then ' línea' else ' líneas' end || ', ' || v_dif
    || case when v_dif = 1 then ' con diferencia' else ' con diferencias' end, null, 'tarea_terminada', p_ahora);
  perform motor.registrar('recuento_cerrado', p_persona, t.jornada_id, t.id,
    jsonb_build_object('lineas', v_lineas, 'con_diferencia', v_dif, 'a_las', p_ahora, 'por', tt.nombre));
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Cierre de caja con los totales de la app
-- ---------------------------------------------------------------------------
-- Si un punto es el cierre de caja de una tienda con ventas en la tablet (se cuadra con la Z).
create or replace function motor.cuadra_con_app(p_centro uuid, e public.tarea_elementos)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(motor.punto_especial(e) in ('cierre_caja', 'cierre_caja_corto'), false) and motor.ventas_activas(p_centro)
$$;

-- Lo que enseña ese punto: los totales de la app y si espera al recuento.
create or replace function motor.caja_app_json(p_centro uuid, p_fecha date, p_tarea uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('totales', motor.resumen_ventas(p_centro, p_fecha),
                            'espera_recuento', motor.recuento_pendiente(t.jornada_id) is not null)
    from public.tareas t where t.id = p_tarea
$$;

create or replace function motor.cuadrar_caja_de(p_persona uuid, p_elemento uuid, p_coincide boolean, p_motivo text,
                                                 p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  e public.tarea_elementos;
  t public.tareas;
  j public.jornadas;
  tt public.turnos_tienda;
  v_error jsonb;
  v_motivo text := motor.motivo_venta(p_motivo);
  v_recuento uuid;
  v_res jsonb;
  v_datos jsonb;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  select el.* into e from public.tarea_elementos el
    join public.tareas tr on tr.id = el.tarea_id join public.jornadas jo on jo.id = tr.jornada_id
   where el.id = p_elemento and el.tipo = 'punto' and jo.persona_id = p_persona;
  if e.id is null or coalesce(motor.punto_especial(e), '') not in ('cierre_caja', 'cierre_caja_corto') then
    return motor.error('NO_ENCONTRADO', 'Ese punto no existe.');
  end if;
  v_error := motor.tarea_tienda_marcable(p_persona, e.tarea_id, 'puntos', p_ahora);
  if v_error is not null then
    return v_error;
  end if;
  select * into t from public.tareas where id = e.tarea_id;
  select * into j from public.jornadas where id = t.jornada_id;
  v_recuento := motor.recuento_pendiente(j.id);
  if v_recuento is not null then
    return motor.error('RECUENTO_PENDIENTE', 'Haz primero el recuento de cajas.', jsonb_build_object('tarea_id', v_recuento));
  end if;
  if p_coincide is null then
    return motor.error('DATOS_NO_VALIDOS', 'Di si el cierre de caja coincide con la Z.');
  end if;
  if not p_coincide and motor.letras(v_motivo) < 10 then
    return motor.error('MOTIVO_OBLIGATORIO', 'Explica por qué no coincide con la Z (10 letras como mínimo).');
  end if;
  if char_length(v_motivo) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'El porqué, 200 caracteres como mucho.');
  end if;
  if p_coincide then
    v_motivo := null;
  end if;
  tt := motor.en_turno_tienda(j.id);
  v_res := motor.resumen_ventas(j.centro_id, j.fecha);
  v_datos := jsonb_build_object('coincide', p_coincide, 'motivo', v_motivo, 'z', v_res -> 'z', 'ventas', v_res -> 'ventas',
                                'efectivo', v_res -> 'efectivo', 'tarjeta', v_res -> 'tarjeta', 'glovo', v_res -> 'glovo');
  insert into public.cierres_caja (centro_id, fecha, z, ventas, efectivo, tarjeta, glovo, coincide, motivo, tarea_id,
                                   persona_tienda_id, nombre, guardado_en)
  values (j.centro_id, j.fecha, (v_res ->> 'z')::numeric, (v_res ->> 'ventas')::int, (v_res ->> 'efectivo')::numeric,
          (v_res ->> 'tarjeta')::numeric, (v_res ->> 'glovo')::numeric, p_coincide, v_motivo, t.id, tt.persona_tienda_id,
          tt.nombre, p_ahora)
  on conflict (centro_id, fecha) do update
    set z = excluded.z, ventas = excluded.ventas, efectivo = excluded.efectivo, tarjeta = excluded.tarjeta,
        glovo = excluded.glovo, coincide = excluded.coincide, motivo = excluded.motivo, tarea_id = excluded.tarea_id,
        persona_tienda_id = excluded.persona_tienda_id, nombre = excluded.nombre, guardado_en = excluded.guardado_en;
  perform motor.registrar('caja_cuadrada', p_persona, j.id, t.id, v_datos || jsonb_build_object('a_las', p_ahora, 'por', tt.nombre));
  if e.estado = 'hecho' then
    update public.tarea_elementos set calculo = calculo || jsonb_build_object('datos', v_datos) where id = e.id;
  else
    perform motor.hacer_punto(p_persona, e.id, v_datos, p_ahora);
  end if;
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Funciones que se rehacen (solo lo marcado «T-0021 · Tarea 50»)
-- ---------------------------------------------------------------------------
create or replace function motor.insertar_desde_plantilla(
  p_jornada uuid, p_plantilla uuid, p_clave text, p_origen text)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_id uuid;
  v_desde timestamptz := motor.desde_plantilla(p_jornada, p_plantilla);
begin
  if v_desde is null then
    return null;  -- tienda: ese día no hay ese turno (p. ej. el sábado por la tarde de una franquicia)
  end if;
  -- T-0021 · Tarea 50: el recuento de cajas, solo en las tiendas con ventas en la tablet.
  if exists (select 1 from public.plantillas_tarea p, public.jornadas j
              where p.id = p_plantilla and j.id = p_jornada and p.contenido = 'recuento_cajas'
                and not motor.ventas_activas(j.centro_id)) then
    return null;
  end if;
  insert into public.tareas (
    jornada_id, clave, origen, plantilla_id, titulo, porque, contenido, obligatoria, urgente,
    prioridad_cola, condicion, requiere_clave, disponible_desde, hora_programada,
    hora_limite, duracion_min, no_terminada, orden)
  select
    j.id, p_clave, p_origen, p.id, p.titulo, p.porque, p.contenido, p.obligatoria, p.urgente,
    p.prioridad_cola, array_to_string(array_prepend(p.condicion, p.condiciones_extra), '+'), p.requiere_codigo,
    v_desde,
    motor.en_local(j.fecha, p.hora_inicio),
    motor.en_local(j.fecha, p.hora_limite),
    p.duracion_min, p.no_terminada, p.orden
  from public.jornadas j, public.plantillas_tarea p
  where j.id = p_jornada and p.id = p_plantilla
  on conflict (jornada_id, clave) do nothing
  returning id into v_id;

  if v_id is not null then
    -- Tienda: los puntos de la tarea, para tocarlos uno a uno.
    insert into public.tarea_elementos (tarea_id, tipo, producto, cantidad, orden_sugerido)
    select v_id, 'punto', x.texto, 1, x.n
      from public.plantillas_tarea p, unnest(p.puntos) with ordinality x(texto, n)
     where p.id = p_plantilla;
    perform motor.registrar('tarea_creada', null, p_jornada, v_id,
                            jsonb_build_object('clave', p_clave, 'origen', p_origen));
  end if;
  return v_id;
end;
$$;

create or replace function motor.marcar_punto_de(p_persona uuid, p_elemento uuid, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  e public.tarea_elementos;
  v_error jsonb;
begin
  select el.* into e from public.tarea_elementos el
    join public.tareas tr on tr.id = el.tarea_id join public.jornadas j on j.id = tr.jornada_id
   where el.id = p_elemento and el.tipo = 'punto' and j.persona_id = p_persona;
  if e.id is null then
    return motor.error('NO_ENCONTRADO', 'Ese punto no existe.');
  end if;
  if e.estado = 'hecho' then
    return motor.tienda_hoy_de(p_persona, p_ahora);
  end if;
  v_error := motor.tarea_tienda_marcable(p_persona, e.tarea_id, 'puntos', p_ahora);
  if v_error is not null then
    return v_error;
  end if;
  -- T-0021 · Tarea 50: con ventas en la tablet, el cierre de caja se cuadra con la Z (cuadrar_caja).
  if motor.cuadra_con_app((select j.centro_id from public.tareas tr join public.jornadas j on j.id = tr.jornada_id
                            where tr.id = e.tarea_id), e) then
    return motor.error('FALTAN_DATOS', 'Di si el cierre de caja coincide con la Z.', jsonb_build_object('pide', 'cuadrar_caja'));
  elsif motor.punto_especial(e) = 'cierre_caja' then
    return motor.error('FALTAN_DATOS', 'Apunta el cierre de caja: Z, número de ventas, efectivo y Glovo.',
                       jsonb_build_object('pide', 'cierre_caja'));
  elsif motor.punto_especial(e) = 'cierre_caja_corto' then
    -- Tarea 30b: el cierre corto de las franquicias.
    return motor.error('FALTAN_DATOS', 'Apunta el cierre de caja: Z y número de ventas.',
                       jsonb_build_object('pide', 'cierre_caja_corto'));
  elsif motor.punto_especial(e) = 'efectivo' then
    return motor.entregar_efectivo_de(p_persona, p_elemento, null, null, p_ahora);
  end if;
  perform motor.hacer_punto(p_persona, e.id, null, p_ahora);
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

create or replace function motor.cerrar_caja_de(p_persona uuid, p_elemento uuid, p_z numeric, p_ventas integer,
                                                p_efectivo numeric, p_glovo numeric, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  e public.tarea_elementos;
  t public.tareas;
  j public.jornadas;
  tt public.turnos_tienda;
  v_error jsonb;
  v_datos jsonb;
begin
  select el.* into e from public.tarea_elementos el
    join public.tareas tr on tr.id = el.tarea_id join public.jornadas jo on jo.id = tr.jornada_id
   where el.id = p_elemento and el.tipo = 'punto' and jo.persona_id = p_persona;
  if e.id is null or coalesce(motor.punto_especial(e), '') not in ('cierre_caja', 'cierre_caja_corto') then
    return motor.error('NO_ENCONTRADO', 'Ese punto no existe.');
  end if;
  -- T-0021 · Tarea 50: con ventas en la tablet, la Z y los totales salen de la app (cuadrar_caja).
  if motor.cuadra_con_app((select jo.centro_id from public.tareas tr join public.jornadas jo on jo.id = tr.jornada_id
                            where tr.id = e.tarea_id), e) then
    return motor.error('ESTADO_NO_VALIDO', 'Con las ventas en la tablet, el cierre de caja se cuadra con la Z.',
                       jsonb_build_object('pide', 'cuadrar_caja'));
  end if;
  v_error := motor.tarea_tienda_marcable(p_persona, e.tarea_id, 'puntos', p_ahora);
  if v_error is not null then
    return v_error;
  end if;
  -- Tarea 30b: el cierre corto (franquicias) solo lleva la Z y el nº de ventas.
  if motor.punto_especial(e) = 'cierre_caja_corto' then
    p_efectivo := null;
    p_glovo := null;
    if p_z is null or p_ventas is null then
      return motor.error('DATOS_NO_VALIDOS', 'Apunta la Z y el número de ventas.');
    end if;
  elsif p_z is null or p_ventas is null or p_efectivo is null or p_glovo is null then
    return motor.error('DATOS_NO_VALIDOS', 'Apunta la Z, el número de ventas, el efectivo y Glovo (0 si no hay).');
  end if;
  if least(p_z, p_efectivo, p_glovo) < 0 or greatest(p_z, p_efectivo, p_glovo) >= 1000000
     or p_z <> round(p_z, 2) or p_efectivo <> round(p_efectivo, 2) or p_glovo <> round(p_glovo, 2)
     or p_ventas < 0 or p_ventas >= 100000 then
    return motor.error('DATOS_NO_VALIDOS', 'Algún número no es válido: euros con dos decimales como máximo y ventas en número entero.');
  end if;
  select * into t from public.tareas where id = e.tarea_id;
  select * into j from public.jornadas where id = t.jornada_id;
  tt := motor.en_turno_tienda(j.id);
  v_datos := jsonb_build_object('z', p_z, 'ventas', p_ventas, 'efectivo', p_efectivo, 'glovo', p_glovo);
  insert into public.cierres_caja (centro_id, fecha, z, ventas, efectivo, glovo, tarea_id, persona_tienda_id, nombre, guardado_en)
  values (j.centro_id, j.fecha, p_z, p_ventas, p_efectivo, p_glovo, t.id, tt.persona_tienda_id, tt.nombre, p_ahora)
  on conflict (centro_id, fecha) do update
    set z = excluded.z, ventas = excluded.ventas, efectivo = excluded.efectivo, glovo = excluded.glovo,
        persona_tienda_id = excluded.persona_tienda_id, nombre = excluded.nombre, guardado_en = excluded.guardado_en;
  perform motor.registrar('cierre_caja_guardado', p_persona, j.id, t.id, v_datos || jsonb_build_object('a_las', p_ahora, 'por', tt.nombre));
  if e.estado = 'hecho' then
    update public.tarea_elementos set calculo = calculo || jsonb_build_object('datos', v_datos) where id = e.id;
  else
    perform motor.hacer_punto(p_persona, e.id, v_datos, p_ahora);
  end if;
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

create or replace function motor.tarea_tienda_json(p_tarea uuid, p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', t.id, 'clave', t.clave, 'titulo', t.titulo, 'porque', t.porque, 'tipo', t.contenido,
    'hora', motor.hora_texto(t.disponible_desde), 'desde', t.disponible_desde,
    'estado', t.estado,
    -- Tarea 40: se puede marcar hasta una hora después de cerrar (limite_tienda_en); pasado eso, no.
    'se_puede_marcar', case when t.contenido = 'explicar' then motor.explicar_abierta(t.id, p_ahora)  -- Tarea 47
                            else t.estado = 'pendiente' and t.disponible_desde <= p_ahora
                                 and p_ahora < coalesce(motor.limite_tienda_en(j.persona_id, j.fecha), 'infinity'::timestamptz) end,
    -- Pasado el margen del cierre, lo que no se ha hecho queda como no hecho (no pasa al día siguiente).
    -- Tarea 33: con la ayuda que usan también las marcas del panel y los cierres de caja (Tarea 40: con el margen).
    -- Tarea 47: «Explica…» no cuenta nunca como no hecha.
    'no_hecha', t.estado = 'pendiente' and t.contenido <> 'explicar' and p_ahora >= motor.limite_tienda_en(j.persona_id, j.fecha),
    'motivo', t.motivo_no_hecha,
    'terminada_en', t.terminada_en, 'hora_fin', motor.hora_texto(t.terminada_en),
    'hecha_por', case when t.estado in ('hecha', 'cancelada') then (
      select r.datos ->> 'hecha_por' from public.registro_eventos r
       where r.tarea_id = t.id and r.tipo in ('tarea_terminada', 'video_no_pudo') order by r.id desc limit 1) end,
    'puntos', coalesce((
      select jsonb_agg(jsonb_build_object('id', e.id,
                                          -- T-0021 · Tarea 50: con ventas en la tablet, el cierre de caja se cuadra con la Z.
                                          'texto', case when motor.cuadra_con_app(j.centro_id, e)
                                                        then 'Cierre de caja: ¿coincide con la Z?' else e.producto end,
                                          'hecho', e.estado = 'hecho',
                                          'hecho_por', e.calculo ->> 'hecho_por', 'a_las', motor.hora_texto(e.terminado_en),
                                          -- Tarea 28: los puntos que piden algo más que un toque.
                                          'pide', case when motor.cuadra_con_app(j.centro_id, e) then 'cuadrar_caja'
                                                  else case motor.punto_especial(e) when 'efectivo' then 'efectivo'
                                                                               when 'cierre_caja' then 'cierre_caja'
                                                                               -- Tarea 30b: Z y nº de ventas.
                                                                               when 'cierre_caja_corto' then 'cierre_caja_corto' end end,
                                          'efectivo_esperado', case when motor.punto_especial(e) = 'efectivo'
                                                                    then (e.calculo ->> 'esperado')::numeric end,
                                          'datos', e.calculo -> 'datos')
                       -- T-0021 · Tarea 50: los totales de la app y si espera al recuento.
                       || case when motor.cuadra_con_app(j.centro_id, e)
                               then jsonb_build_object('caja', motor.caja_app_json(j.centro_id, j.fecha, t.id)) else '{}'::jsonb end
                       order by e.orden_sugerido, e.producto)
        from public.tarea_elementos e where e.tarea_id = t.id and e.tipo = 'punto'), '[]'::jsonb),
    'video', (select jsonb_build_object('enlace', v.enlace, 'aprendido', v.aprendido, 'no_pudo', v.no_pudo)
                from public.videos_tienda v where v.tarea_id = t.id),
    -- Tarea 28: lo que trae la bolsa («Recibe la bolsa» y «Coloca y apunta la reposición»).
    'bolsa', case when t.clave in ('recibe_bolsa', 'reposicion') then motor.bolsa_tienda_json(j.centro_id, j.fecha) end,
    -- Tarea 28: lo que se ha pedido en «Revisa las muestras».
    'muestras', case when t.contenido = 'muestras' then coalesce((
      select jsonb_agg(jsonb_build_object('producto', p.producto, 'formato', p.formato, 'cantidad', p.cantidad,
                                          'estado', p.estado) order by p.creada_en, p.id)
        from public.peticiones_tienda p where p.tarea_id = t.id), '[]'::jsonb) end,
    -- Tarea 31: lo que se ha apuntado en «Revisa los productos atascados», con su estado.
    'atascados', case when t.contenido = 'atascados' then coalesce((
      select jsonb_agg(motor.atascado_json(a.id, 'tiene', p_ahora) order by a.creada_en, a.producto)
        from public.atascados a where a.tarea_id = t.id), '[]'::jsonb) end)
    -- T-0019 · Tarea 47: «Explica…», con para quién es y una línea por caso (el más antiguo primero).
    || case when t.contenido = 'explicar' then jsonb_build_object(
         'para', (select jsonb_build_object('persona_tienda_id', pt.id, 'nombre', pt.nombre)
                    from public.personas_tienda pt where pt.id = split_part(t.clave, ':', 2)::uuid),
         'lineas', coalesce((
           select jsonb_agg(jsonb_build_object('caso_id', c.id, 'texto', motor.texto_caso(c), 'respuesta', c.respuesta)
                            order by c.fecha, c.turno, c.tipo <> 'retraso', c.creado_en, c.tarea_titulo)
             from public.casos_tienda c where c.tarea_explica_id = t.id), '[]'::jsonb))
       else '{}'::jsonb end
    -- T-0021 · Tarea 50: «Recuento de cajas», en qué punto está (sin cifras).
    || case when t.contenido = 'recuento_cajas' then jsonb_build_object('recuento', motor.recuento_estado_json(t.id))
       else '{}'::jsonb end
  from public.tareas t join public.jornadas j on j.id = t.jornada_id
  where t.id = p_tarea;
$$;

-- Anula una venta: no se borra; sus cajas pendientes sin entregar quedan anuladas y, si p_devolver_stock, vuelve al
-- stock lo que restó (con un movimiento «anulacion» por cada uno), salvo lo que ya estaba en un recuento (Tarea 50).
create or replace function motor.anular_venta_guardada(p_venta uuid, p_por text, p_motivo text, p_ahora timestamptz,
                                                       p_devolver_stock boolean, p_persona_tienda uuid)
returns void language plpgsql set search_path = '' as $$
begin
  update public.ventas set estado = 'anulada', anulada_en = p_ahora, anulada_por = p_por, motivo_anulacion = p_motivo
   where id = p_venta;
  update public.venta_lineas set entrega = 'anulada' where venta_id = p_venta and entrega = 'pendiente';
  if p_devolver_stock then
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                                 venta_linea_id, persona_tienda_id, nombre, creado_en)
    select m.centro_id, motor.fecha_local(p_ahora), m.producto_id, m.formato_id, -m.cantidad, 'anulacion', m.venta_id,
           m.venta_linea_id, p_persona_tienda, p_por, p_ahora
      from public.movimientos_stock_tienda m
     where m.venta_id = p_venta and m.motivo <> 'anulacion'
       -- T-0021 · Tarea 50: lo movido antes de contar esa línea en un recuento ya está en lo contado; no vuelve.
       and not exists (select 1 from public.recuento_tienda_lineas rl join public.recuentos_tienda r on r.id = rl.recuento_id
                        where r.centro_id = m.centro_id and rl.producto_id = m.producto_id and rl.formato_id = m.formato_id
                          and rl.fijada_en >= m.creado_en)
     order by m.id;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. El correo tiendas_diario: recuento y cierre de caja de las tiendas con ventas activas
-- ---------------------------------------------------------------------------
-- «- Recuento de cajas: sin hacer», «… sin diferencias (12 líneas)» o «… 2 con diferencias:» y una línea por cada una
-- («  · Amnesia 2g: contadas 3, la app decía 5 (faltan 2)»).
create or replace function motor.recuento_correo(p_jornada uuid)
returns text[] language sql stable set search_path = '' as $$
  with t as (select tr.id from public.tareas tr
              where tr.jornada_id = p_jornada and tr.contenido = 'recuento_cajas' order by tr.creada_en limit 1),
  r as (select k.id from public.recuentos_tienda k join t on t.id = k.tarea_id where k.estado = 'cerrado'),
  l as (select l.* from public.recuento_tienda_lineas l join r on r.id = l.recuento_id),
  d as (select p.nombre || ' ' || f.nombre || ': contadas ' || coalesce(l.contadas2, l.contadas1) || ', la app decía '
               || coalesce(l.esperadas2, l.esperadas1) || ' ('
               || case when l.diferencia < 0 then 'faltan ' || -l.diferencia else 'sobran ' || l.diferencia end || ')' as texto,
               c.orden as co, c.nombre as cn, p.orden as po, p.nombre as pn, f.orden as fo, f.nombre as fn
          from l join public.catalogo_productos p on p.id = l.producto_id
          join public.catalogo_formatos f on f.id = l.formato_id
          join public.catalogo_categorias c on c.id = p.categoria_id
         where l.diferencia <> 0)
  select case
    when not exists (select 1 from t) then array['- Recuento de cajas: no había ese día']
    when not exists (select 1 from r) then array['- Recuento de cajas: sin hacer']
    when not exists (select 1 from d) then array['- Recuento de cajas: sin diferencias (' || (select count(*) from l)
                                                 || case when (select count(*) from l) = 1 then ' línea)' else ' líneas)' end]
    else array['- Recuento de cajas: ' || (select count(*) from d)
               || case when (select count(*) from d) = 1 then ' con diferencia:' else ' con diferencias:' end]
         || array(select '  · ' || d.texto from d order by d.co, d.cn, d.po, d.pn, d.fo, d.fn) end
$$;

-- «- Cierre de caja: coincide con la Z (14 ventas, 312,00 €)», «… NO coincide con la Z (…) · Ane: «…»» o «… sin hacer».
create or replace function motor.caja_correo(p_centro uuid, p_fecha date)
returns text[] language sql stable set search_path = '' as $$
  select array[case
    when k.id is null then '- Cierre de caja: sin hacer'
    when k.coincide is null then '- Cierre de caja: apuntado a mano (Z ' || motor.euros(k.z) || ', ' || k.ventas
                                 || case when k.ventas = 1 then ' venta)' else ' ventas)' end
    when k.coincide then '- Cierre de caja: coincide con la Z (' || k.ventas || case when k.ventas = 1 then ' venta, ' else ' ventas, ' end
                         || motor.euros(k.z) || ')'
    else '- Cierre de caja: NO coincide con la Z (la app: ' || k.ventas || case when k.ventas = 1 then ' venta, ' else ' ventas, ' end
         || motor.euros(k.z) || ') · ' || coalesce(k.nombre, 'sin nombre') || ': «' || k.motivo || '»' end]
    from (select 1) x left join public.cierres_caja k on k.centro_id = p_centro and k.fecha = p_fecha
$$;

create or replace function motor.correo_tiendas(p_fecha date, p_ahora timestamptz)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  v_dia text := (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[extract(isodow from p_fecha)::int];
  v_lineas text[] := '{}';
  v_tienda record;
  v_n integer;
  v_m integer;
  v_texto text;
  v_ventas boolean := false;
begin
  select count(*) into v_n from public.casos_tienda where fecha = p_fecha;
  select count(*) into v_m from public.casos_tienda
   where respuesta is null and limite_respuesta is not null and limite_respuesta <= p_ahora;
  v_lineas := v_lineas || ('TIENDAS PROPIAS · ' || v_dia || ' ' || to_char(p_fecha, 'DD/MM/YYYY')) || ''::text;
  -- Por tienda, en el orden de la ruta.
  for v_tienda in
    select c.id, c.nombre from public.jornadas jo
      join public.personas p on p.id = jo.persona_id and p.rol = 'tienda'
      join public.centros_trabajo c on c.id = jo.centro_id and c.tipo = 'tienda'
      left join lateral (select coalesce(
                    (select n from public.configuracion k, jsonb_array_elements_text(k.valor -> 'reparto') with ordinality a(cod, n)
                      where k.clave = 'destinos_reparto' and k.centro_id is null and a.cod = c.codigo),
                    100 + (select n from public.configuracion k, jsonb_array_elements_text(k.valor -> 'envio') with ordinality a(cod, n)
                            where k.clave = 'destinos_reparto' and k.centro_id is null and a.cod = c.codigo),
                    999) as orden) o on true
     where jo.fecha = p_fecha and not motor.cierre_corto(c.id) and not motor.dia_cerrado(c.id, p_fecha)
     group by c.id, c.nombre, o.orden order by o.orden, c.nombre
  loop
    if exists (select 1 from public.casos_tienda k where k.fecha = p_fecha and k.centro_id = v_tienda.id) then
      v_lineas := v_lineas || (v_tienda.nombre || ':');
      v_lineas := v_lineas || array(
        select '- ' || substr(motor.texto_caso(k), length(motor.dia_corto(k.fecha)) + 10)
               || coalesce(' · ' || k.persona_nombre, '')
          from public.casos_tienda k where k.fecha = p_fecha and k.centro_id = v_tienda.id
         order by k.turno, k.tipo <> 'retraso', k.tipo = 'turno_no_abierto', k.creado_en, k.tarea_titulo);
    else
      v_lineas := v_lineas || (v_tienda.nombre || ': todo hecho y en hora.');
    end if;
  end loop;
  v_lineas := v_lineas || ''::text || 'Turnos sin abrir en la app:'::text;
  v_lineas := v_lineas || coalesce(nullif(array(
    select '- ' || ct.nombre || ' · ' || case k.turno when 'manana' then 'mañana' else 'tarde' end
           || ' (' || k.tareas_sin_hacer || case when k.tareas_sin_hacer = 1 then ' tarea' else ' tareas' end || ' sin hacer)'
      from public.casos_tienda k join public.centros_trabajo ct on ct.id = k.centro_id
     where k.fecha = p_fecha and k.tipo = 'turno_no_abierto' order by ct.nombre, k.turno), '{}'), array['- ninguno']);
  v_lineas := v_lineas || ''::text || 'A estas personas se les pregunta en su próximo turno.'::text;
  v_lineas := v_lineas || coalesce(nullif(array(
    select '- ' || k.persona_nombre || ' (' || ct.nombre || ')'
      from public.casos_tienda k join public.centros_trabajo ct on ct.id = k.centro_id
     where k.fecha = p_fecha and k.persona_tienda_id is not null
     group by k.persona_nombre, ct.nombre order by ct.nombre, k.persona_nombre), '{}'), array['- nadie']);
  v_lineas := v_lineas || ''::text || 'RESPUESTAS DE HOY (fallos de días anteriores)'::text;
  v_lineas := v_lineas || coalesce(nullif(array(
    select '- ' || ct.nombre || ' · ' || motor.texto_caso(k) || ' · ' || k.persona_nombre || ', '
           || motor.hora_texto(k.respondida_en) || ': «' || k.respuesta || '»'
      from public.casos_tienda k join public.centros_trabajo ct on ct.id = k.centro_id
     where k.respondida_en is not null and motor.fecha_local(k.respondida_en) = p_fecha
     order by ct.nombre, k.fecha, k.turno, k.creado_en), '{}'), array['- ninguna']);
  v_lineas := v_lineas || ''::text || 'SIN RESPUESTA (ya tenían que haber contestado)'::text;
  v_lineas := v_lineas || coalesce(nullif(array(
    select '- ' || ct.nombre || ' · ' || motor.texto_caso(k) || ' · ' || k.persona_nombre
           || ' · le vuelve a salir en su próximo turno'
      from public.casos_tienda k join public.centros_trabajo ct on ct.id = k.centro_id
     where k.respuesta is null and k.limite_respuesta is not null and k.limite_respuesta <= p_ahora
     order by ct.nombre, k.fecha, k.turno, k.creado_en), '{}'), array['- ninguno']);
  -- T-0021 · Tarea 50: las tiendas con ventas en la tablet (también franquicias): recuento de cajas y cierre de caja.
  -- Sin ninguna con ventas activas ese día, el correo es el de siempre.
  for v_tienda in
    select c.id, c.nombre, jo.id as jornada from public.jornadas jo
      join public.personas p on p.id = jo.persona_id and p.rol = 'tienda'
      join public.centros_trabajo c on c.id = jo.centro_id and c.tipo = 'tienda'
     where jo.fecha = p_fecha and motor.ventas_activas(c.id) and not motor.dia_cerrado(c.id, p_fecha)
     order by c.nombre
  loop
    if not v_ventas then
      v_lineas := v_lineas || ''::text || 'VENTAS EN LA TABLET · recuento de cajas y cierre de caja'::text;
      v_ventas := true;
    end if;
    v_lineas := v_lineas || (v_tienda.nombre || ':');
    v_lineas := v_lineas || motor.recuento_correo(v_tienda.jornada) || motor.caja_correo(v_tienda.id, p_fecha);
  end loop;
  v_texto := array_to_string(v_lineas, E'\n');
  return jsonb_build_object(
    'asunto', 'Tiendas · ' || v_dia || ' ' || to_char(p_fecha, 'DD/MM') || ' · ' || v_n || ' sin hacer o con retraso · '
              || v_m || ' sin respuesta',
    'texto', v_texto);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Lo que llama la tablet
-- ---------------------------------------------------------------------------
create or replace function motor.api_recuento_cajas(p_tarea_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.recuento_cajas_de(auth.uid(), p_tarea_id);
end; $$;

create or replace function motor.api_contar_cajas(p_id_cliente uuid, p_tarea_id uuid, p_conteo jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.contar_cajas_de(auth.uid(), p_id_cliente, p_tarea_id, p_conteo, now());
end; $$;

create or replace function motor.api_terminar_recuento(p_tarea_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.terminar_recuento_de(auth.uid(), p_tarea_id, now());
end; $$;

create or replace function motor.api_cuadrar_caja(p_elemento_id uuid, p_coincide boolean, p_motivo text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.cuadrar_caja_de(auth.uid(), p_elemento_id, p_coincide, p_motivo, now());
end; $$;

create or replace function public.recuento_cajas(tarea_id uuid)
returns jsonb language sql set search_path = '' as $$ select motor.api_recuento_cajas(tarea_id) $$;
create or replace function public.contar_cajas(id_cliente uuid, tarea_id uuid, conteo jsonb)
returns jsonb language sql set search_path = '' as $$ select motor.api_contar_cajas(id_cliente, tarea_id, conteo) $$;
create or replace function public.terminar_recuento(tarea_id uuid)
returns jsonb language sql set search_path = '' as $$ select motor.api_terminar_recuento(tarea_id) $$;
create or replace function public.cuadrar_caja(elemento_id uuid, coincide boolean, motivo text default null)
returns jsonb language sql set search_path = '' as $$ select motor.api_cuadrar_caja(elemento_id, coincide, motivo) $$;

revoke execute on all functions in schema motor from public;
grant execute on function
  motor.api_recuento_cajas(uuid), motor.api_contar_cajas(uuid, uuid, jsonb), motor.api_terminar_recuento(uuid),
  motor.api_cuadrar_caja(uuid, boolean, text)
to authenticated;
revoke execute on function
  public.recuento_cajas(uuid), public.contar_cajas(uuid, uuid, jsonb), public.terminar_recuento(uuid),
  public.cuadrar_caja(uuid, boolean, text)
from public, anon;
grant execute on function
  public.recuento_cajas(uuid), public.contar_cajas(uuid, uuid, jsonb), public.terminar_recuento(uuid),
  public.cuadrar_caja(uuid, boolean, text)
to authenticated;
