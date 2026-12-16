-- T-0023 · parte A · Stock del almacén: el recuento del operario en la app (decisiones del propietario del 15 y el
-- 16/12/2026). Todo va detrás del ajuste del almacén stock_almacen_activo (configuracion, con el centro del almacén;
-- false). Con false nada cambia: las tareas de recuento siguen como hoy (se cuenta en la hoja STOCK ALMACEN DIARIO y,
-- al marcarlas, la app vuelve a leerla) y las funciones nuevas del operario dan NO_AUTORIZADO. El ajuste no se pone en
-- true antes del cambio (T-0025).
--   1. Marca «Se pesa a granel» en cada producto del catálogo (catalogo_productos.se_pesa_granel), que el propietario
--      gestiona desde el panel: guardar_producto(se_pesa_granel) y catalogo_productos().
--   2. Materias primas: lista nueva (nombre, orden, activa), solo granel en gramos. materias_primas() y
--      guardar_materia_prima() para el panel; desactivar, no borrar.
--   3. Con el ajuste en true, en las tareas de recuento del operario (contenido 'recuento'): primero todas las cajas
--      (cada producto activo, a la venta o solo regalo, en cada formato activo, también a 0; por categoría y en el
--      orden del catálogo) y después lo que se pesa (el granel de los productos con la marca y, al final, las materias
--      primas). A ciegas y en una sola vuelta: no enseña ninguna cifra ni compara con nada. Se guarda en dos envíos
--      (cajas y después gramos), cada uno con su id_cliente; la tarea queda hecha al guardar lo último. Lo contado pasa a
--      ser el stock del almacén en ese momento (motor.stock_almacen_contado).
--   4. ultimo_recuento_almacen(): el último recuento con sus cifras, para Administración (la vista de stock del panel
--      va en la T-0024).
-- No toca lo que hoy lee la hoja (almacén ahora, PRINCIPAL, servidor_guardar_stock), los repartos, los envíos, la
-- producción y su cálculo, las tiendas ni sus ventas.
-- Deshacer: con el ajuste en false todo queda como hoy. Si hace falta: volver a crear motor.tarea_json y
-- motor.terminar_tarea_de como estaban (20261116093012 y 20261104231512), motor.catalogo_productos_de (20261215100012)
-- y motor.guardar_producto_de (20261215100012, sin p_granel); volver a crear motor.api_guardar_producto y
-- public.guardar_producto con seis parámetros (20261214171012); borrar las funciones nuevas (public.recuento_almacen,
-- guardar_recuento_almacen, ultimo_recuento_almacen, materias_primas, guardar_materia_prima, sus motor.api_* y
-- motor.*_de, y las ayudas motor.stock_almacen_activo, error_stock_almacen_inactivo, tarea_recuento_almacen,
-- lineas_almacen_cajas, lineas_almacen_gramos, grupos_almacen_cajas, grupos_almacen_gramos, recuento_almacen_json,
-- lineas_recuento_almacen_pendientes y stock_almacen_contado); las tablas recuento_almacen_lineas, recuentos_almacen y
-- materias_primas; la columna catalogo_productos.se_pesa_granel, y la clave stock_almacen_activo.

-- ---------------------------------------------------------------------------
-- 1. Ajuste del almacén, marca de granel y materias primas
-- ---------------------------------------------------------------------------
insert into public.configuracion (clave, centro_id, valor)
select 'stock_almacen_activo', c.id, 'false'::jsonb from public.centros_trabajo c where c.tipo = 'almacen'
on conflict (clave, centro_id) do nothing;

create or replace function motor.stock_almacen_activo()
returns boolean language sql stable set search_path = '' as $$
  select coalesce((select bool_or((k.valor #>> '{}')::boolean)
                     from public.configuracion k join public.centros_trabajo c on c.id = k.centro_id and c.tipo = 'almacen'
                    where k.clave = 'stock_almacen_activo'), false)
$$;

create or replace function motor.error_stock_almacen_inactivo()
returns jsonb language sql immutable set search_path = '' as $$
  select motor.error('NO_AUTORIZADO', 'El recuento del almacén en la app todavía no está activado.')
$$;

alter table public.catalogo_productos add column se_pesa_granel boolean not null default false;
comment on column public.catalogo_productos.se_pesa_granel is
  'T-0023 · parte A: «Se pesa a granel». Su granel se cuenta en gramos en el recuento del almacén (además de sus cajas).';

create table public.materias_primas (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null check (btrim(nombre) <> ''),
  orden            integer not null default 100,
  activa           boolean not null default true,
  actualizado_en   timestamptz not null default now(),
  actualizado_por  uuid references public.personas (id)
);
comment on table public.materias_primas is
  'Materias primas del almacén (T-0023 · parte A): solo granel, en gramos. Las gestiona el propietario desde el panel; '
  'no se borran, se desactivan.';
create unique index materias_primas_nombre_idx on public.materias_primas (lower(regexp_replace(nombre, '\s', '', 'g')));
create index materias_primas_actualizado_por_idx on public.materias_primas (actualizado_por);

-- ---------------------------------------------------------------------------
-- 2. Recuento del almacén
-- ---------------------------------------------------------------------------
create table public.recuentos_almacen (
  id                 uuid primary key default gen_random_uuid(),
  tarea_id           uuid not null unique references public.tareas (id),
  jornada_id         uuid not null references public.jornadas (id),
  fecha              date not null,
  persona_id         uuid not null references public.personas (id),
  estado             text not null check (estado in ('gramos', 'cerrado')),
  cajas_id_cliente   uuid not null unique,
  cajas_en           timestamptz not null,
  gramos_id_cliente  uuid unique,
  gramos_en          timestamptz,
  check ((estado = 'cerrado') = (gramos_en is not null))
);
comment on table public.recuentos_almacen is
  'Recuento del almacén en la app (T-0023 · parte A): uno por tarea de recuento. gramos: cajas guardadas, falta lo que '
  'se pesa; cerrado: todo guardado (la tarea, hecha).';
create index recuentos_almacen_jornada_idx on public.recuentos_almacen (jornada_id);
create index recuentos_almacen_persona_idx on public.recuentos_almacen (persona_id);
create index recuentos_almacen_fecha_idx on public.recuentos_almacen (fecha);

create table public.recuento_almacen_lineas (
  id                uuid primary key default gen_random_uuid(),
  recuento_id       uuid not null references public.recuentos_almacen (id) on delete cascade,
  tipo              text not null check (tipo in ('cajas', 'granel', 'materia_prima')),
  producto_id       uuid references public.catalogo_productos (id),
  formato_id        uuid references public.catalogo_formatos (id),
  materia_prima_id  uuid references public.materias_primas (id),
  cantidad          numeric(10, 2) not null check (cantidad >= 0),
  contado_en        timestamptz not null,
  unique nulls not distinct (recuento_id, tipo, producto_id, formato_id, materia_prima_id),
  check ((tipo in ('cajas', 'granel')) = (producto_id is not null)),
  check ((tipo = 'cajas') = (formato_id is not null)),
  check ((tipo = 'materia_prima') = (materia_prima_id is not null)),
  check (tipo <> 'cajas' or cantidad = trunc(cantidad))
);
comment on table public.recuento_almacen_lineas is
  'Lo contado en cada recuento del almacén: cajas por producto y formato, gramos de granel por producto y gramos por '
  'materia prima. Desde contado_en, es el stock del almacén de esa línea.';
create index recuento_almacen_lineas_producto_idx on public.recuento_almacen_lineas (producto_id, formato_id, contado_en);
create index recuento_almacen_lineas_formato_idx on public.recuento_almacen_lineas (formato_id);
create index recuento_almacen_lineas_materia_idx on public.recuento_almacen_lineas (materia_prima_id, contado_en);

do $$
declare t text;
begin
  foreach t in array array['materias_primas', 'recuentos_almacen', 'recuento_almacen_lineas'] loop
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy lectura on public.%I for select to authenticated using ((select motor.es_admin()))', t);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Ayudas del recuento del almacén
-- ---------------------------------------------------------------------------
-- Cajas: cada producto activo (a la venta o solo regalo) en cada uno de sus formatos activos, también a 0.
create or replace function motor.lineas_almacen_cajas()
returns table (producto_id uuid, formato_id uuid)
language sql stable set search_path = '' as $$
  select p.id, f.id
    from public.catalogo_productos p
    join public.catalogo_producto_formatos pf on pf.producto_id = p.id and pf.activo
    join public.catalogo_formatos f on f.id = pf.formato_id and f.activo
   where p.estado in ('venta', 'regalo')
$$;

-- Gramos: el granel de cada producto activo con la marca «Se pesa a granel» y las materias primas activas.
create or replace function motor.lineas_almacen_gramos()
returns table (tipo text, producto_id uuid, materia_prima_id uuid)
language sql stable set search_path = '' as $$
  select 'granel', p.id, null::uuid from public.catalogo_productos p
   where p.se_pesa_granel and p.estado in ('venta', 'regalo')
  union all
  select 'materia_prima', null::uuid, m.id from public.materias_primas m where m.activa
$$;

-- Unas líneas de cajas ([{producto_id, formato_id, cajas?}]) por categoría y en el orden del catálogo. La cifra solo
-- sale si la línea la trae (la lectura de Administración); al operario, nunca.
create or replace function motor.grupos_almacen_cajas(p_lineas jsonb)
returns jsonb language sql stable set search_path = '' as $$
  with l as (
    select (x ->> 'producto_id')::uuid as producto_id, (x ->> 'formato_id')::uuid as formato_id, x -> 'cajas' as cajas
      from jsonb_array_elements(coalesce(p_lineas, '[]')) x),
  d as (
    select c.nombre as categoria, c.orden as corden, l.producto_id, l.formato_id, l.cajas, p.nombre as producto,
           p.orden as porden, f.nombre as formato, f.orden as forden
      from l join public.catalogo_productos p on p.id = l.producto_id
      join public.catalogo_formatos f on f.id = l.formato_id
      join public.catalogo_categorias c on c.id = p.categoria_id),
  g as (
    select categoria, corden,
           jsonb_agg(jsonb_build_object('producto_id', producto_id, 'formato_id', formato_id, 'producto', producto,
                                        'formato', formato, 'texto', producto || ' ' || formato)
                     || case when cajas is not null then jsonb_build_object('cajas', cajas) else '{}'::jsonb end
                     order by porden, producto, forden, formato) as lineas
      from d group by categoria, corden)
  select coalesce(jsonb_agg(jsonb_build_object('categoria', categoria, 'lineas', lineas) order by corden, categoria),
                  '[]'::jsonb)
    from g
$$;

-- Unas líneas de gramos ([{tipo, producto_id, materia_prima_id, gramos?}]): el granel por categoría y en el orden del
-- catálogo y, al final, «Materias primas». Como en las cajas, la cifra solo sale si la línea la trae.
create or replace function motor.grupos_almacen_gramos(p_lineas jsonb)
returns jsonb language sql stable set search_path = '' as $$
  with l as (
    select x ->> 'tipo' as tipo, (x ->> 'producto_id')::uuid as producto_id,
           (x ->> 'materia_prima_id')::uuid as materia_prima_id, x -> 'gramos' as gramos
      from jsonb_array_elements(coalesce(p_lineas, '[]')) x),
  d as (
    select c.nombre as categoria, c.orden as corden, 0 as bloque, l.tipo, l.producto_id, l.materia_prima_id, l.gramos,
           p.nombre as nombre, p.orden as orden
      from l join public.catalogo_productos p on p.id = l.producto_id
      join public.catalogo_categorias c on c.id = p.categoria_id
     where l.tipo = 'granel'
    union all
    select 'Materias primas', 0, 1, l.tipo, null, l.materia_prima_id, l.gramos, m.nombre, m.orden
      from l join public.materias_primas m on m.id = l.materia_prima_id
     where l.tipo = 'materia_prima'),
  g as (
    select categoria, corden, bloque,
           jsonb_agg(jsonb_build_object('tipo', tipo, 'producto_id', producto_id, 'materia_prima_id', materia_prima_id,
                                        'texto', nombre)
                     || case when gramos is not null then jsonb_build_object('gramos', gramos) else '{}'::jsonb end
                     order by orden, nombre) as lineas
      from d group by categoria, corden, bloque)
  select coalesce(jsonb_agg(jsonb_build_object('categoria', categoria, 'lineas', lineas) order by bloque, corden, categoria),
                  '[]'::jsonb)
    from g
$$;

-- La tarea de recuento del operario (o null).
create or replace function motor.tarea_recuento_almacen(p_persona uuid, p_tarea uuid)
returns public.tareas language sql stable set search_path = '' as $$
  select t.* from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where t.id = p_tarea and j.persona_id = p_persona and t.contenido = 'recuento'
$$;

-- Las líneas que quedan por guardar en esa tarea (para «Quedan N sin hacer»).
create or replace function motor.lineas_recuento_almacen_pendientes(p_tarea uuid)
returns integer language sql stable set search_path = '' as $$
  select case when r.estado = 'cerrado' then 0
              when r.id is not null then (select count(*)::int from motor.lineas_almacen_gramos())
              else (select count(*)::int from motor.lineas_almacen_cajas())
                   + (select count(*)::int from motor.lineas_almacen_gramos()) end
    from (select 1) x left join public.recuentos_almacen r on r.tarea_id = p_tarea
$$;

-- El recuento de una tarea para la pantalla del operario, sin ninguna cifra. estado: cajas (toca contar las cajas),
-- gramos (cajas guardadas; toca lo que se pesa) o cerrado. cajas y gramos: lo que queda por contar.
create or replace function motor.recuento_almacen_json(p_tarea uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  r public.recuentos_almacen;
  v_cajas jsonb := '[]';
  v_gramos jsonb := '[]';
begin
  select * into r from public.recuentos_almacen where tarea_id = p_tarea;
  if r.id is null then
    select coalesce(jsonb_agg(jsonb_build_object('producto_id', x.producto_id, 'formato_id', x.formato_id)), '[]')
      into v_cajas from motor.lineas_almacen_cajas() x;
  end if;
  if r.id is null or r.estado = 'gramos' then
    select coalesce(jsonb_agg(jsonb_build_object('tipo', x.tipo, 'producto_id', x.producto_id,
                                                 'materia_prima_id', x.materia_prima_id)), '[]')
      into v_gramos from motor.lineas_almacen_gramos() x;
  end if;
  return jsonb_build_object(
    'tarea_id', p_tarea,
    'estado', coalesce(r.estado, 'cajas'),
    'lineas_cajas', jsonb_array_length(v_cajas),
    'lineas_gramos', jsonb_array_length(v_gramos),
    'cajas', motor.grupos_almacen_cajas(v_cajas),
    'gramos', motor.grupos_almacen_gramos(v_gramos),
    'cajas_en', r.cajas_en,
    'gramos_en', r.gramos_en);
end;
$$;

-- El stock del almacén que fija el recuento: por cada línea (cajas de un producto y formato, gramos de granel de un
-- producto o gramos de una materia prima), lo último contado y desde cuándo. Lo que pasa después (producción y
-- salidas) se suma en la T-0024.
create or replace function motor.stock_almacen_contado()
returns table (tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, cantidad numeric, contado_en timestamptz)
language sql stable set search_path = '' as $$
  select distinct on (l.tipo, l.producto_id, l.formato_id, l.materia_prima_id)
         l.tipo, l.producto_id, l.formato_id, l.materia_prima_id, l.cantidad, l.contado_en
    from public.recuento_almacen_lineas l
   order by l.tipo, l.producto_id, l.formato_id, l.materia_prima_id, l.contado_en desc, l.id
$$;

-- ---------------------------------------------------------------------------
-- 4. El operario: ver y guardar el recuento
-- ---------------------------------------------------------------------------
create or replace function motor.recuento_almacen_de(p_persona uuid, p_tarea uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  t public.tareas;
begin
  if not motor.stock_almacen_activo() then
    return motor.error_stock_almacen_inactivo();
  end if;
  t := motor.tarea_recuento_almacen(p_persona, p_tarea);
  if t.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa tarea no existe.');
  end if;
  return jsonb_build_object('recuento', motor.recuento_almacen_json(t.id));
end;
$$;

-- Una parte del recuento. p_parte 'cajas': [{producto_id, formato_id, cajas}], todas las líneas de cajas. p_parte
-- 'gramos' (después de las cajas): [{producto_id, gramos}] para el granel y [{materia_prima_id, gramos}] para las
-- materias primas, todas. Reintentar con el mismo id_cliente devuelve lo mismo sin guardar otra vez. Al guardar lo
-- último, la tarea queda hecha.
create or replace function motor.guardar_recuento_almacen_de(p_persona uuid, p_id_cliente uuid, p_tarea uuid, p_parte text,
                                                             p_lineas jsonb, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  t public.tareas;
  j public.jornadas;
  r public.recuentos_almacen;
  v_otro public.recuentos_almacen;
  v_conteo jsonb := '[]';
  v_faltan jsonb;
  x jsonb;
  v_producto uuid;
  v_materia uuid;
  v_n numeric;
  v_cajas integer;
  v_gramos integer;
  v_fin jsonb;
begin
  if not motor.stock_almacen_activo() then
    return motor.error_stock_almacen_inactivo();
  end if;
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el id_cliente del recuento.');
  end if;
  t := motor.tarea_recuento_almacen(p_persona, p_tarea);
  if t.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa tarea no existe.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('recuento_almacen:' || t.id, 0));
  -- Reintento: lo mismo, sin guardar otra vez.
  select * into v_otro from public.recuentos_almacen k
   where k.cajas_id_cliente = p_id_cliente or k.gramos_id_cliente = p_id_cliente;
  if v_otro.id is not null then
    if v_otro.tarea_id <> t.id
       or (p_parte = 'cajas') is distinct from (v_otro.cajas_id_cliente = p_id_cliente) then
      return motor.error('DATOS_NO_VALIDOS', 'Ese id_cliente ya se ha usado.');
    end if;
    return jsonb_build_object('recuento', motor.recuento_almacen_json(t.id), 'ya_guardado', true,
                              'tarea', motor.tarea_json(t.id), 'tarea_activa', motor.tarea_activa_de(p_persona, p_ahora));
  end if;
  if p_parte is null or p_parte not in ('cajas', 'gramos') then
    return motor.error('DATOS_NO_VALIDOS', 'La parte del recuento es «cajas» o «gramos».');
  end if;
  select * into r from public.recuentos_almacen where tarea_id = t.id;
  if t.estado = 'hecha' or r.estado = 'cerrado' then
    return motor.error('ESTADO_NO_VALIDO', 'El recuento ya está guardado.');
  end if;
  if t.estado <> 'en_curso' then
    return motor.error('ESTADO_NO_VALIDO', 'Empieza primero la tarea.', jsonb_build_object('estado', t.estado));
  end if;
  if p_parte = 'cajas' and r.id is not null then
    return motor.error('ESTADO_NO_VALIDO', 'Las cajas ya están guardadas: ahora lo que se pesa.');
  end if;
  if p_parte = 'gramos' and r.id is null then
    return motor.error('ESTADO_NO_VALIDO', 'Primero las cajas: guárdalas y después lo que se pesa.');
  end if;
  if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'El recuento tiene que ser una lista de líneas.');
  end if;
  select * into j from public.jornadas where id = t.jornada_id;

  if p_parte = 'cajas' then
    -- Cada línea: producto, formato y cajas (número entero de 0 a 9999), sin repetir.
    for x in select * from jsonb_array_elements(p_lineas) loop
      v_n := case when jsonb_typeof(x) = 'object' and jsonb_typeof(x -> 'cajas') = 'number' then (x ->> 'cajas')::numeric end;
      if v_n is null or motor.catalogo_uuid(x -> 'producto_id') is null or motor.catalogo_uuid(x -> 'formato_id') is null
         or v_n <> trunc(v_n) or v_n not between 0 and 9999 then
        return motor.error('DATOS_NO_VALIDOS', 'Cada línea lleva el producto, el formato y las cajas contadas (de 0 a 9999).');
      end if;
      v_conteo := v_conteo || jsonb_build_object('producto_id', motor.catalogo_uuid(x -> 'producto_id'),
                                                 'formato_id', motor.catalogo_uuid(x -> 'formato_id'), 'cajas', v_n::int);
    end loop;
    if (select count(*) <> count(distinct (c ->> 'producto_id', c ->> 'formato_id')) from jsonb_array_elements(v_conteo) c) then
      return motor.error('DATOS_NO_VALIDOS', 'Hay líneas repetidas.');
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('producto_id', e.producto_id, 'formato_id', e.formato_id)), '[]') into v_faltan
      from motor.lineas_almacen_cajas() e
     where not exists (select 1 from jsonb_array_elements(v_conteo) c
                        where (c ->> 'producto_id')::uuid = e.producto_id and (c ->> 'formato_id')::uuid = e.formato_id);
    if jsonb_array_length(v_faltan) > 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Faltan por contar: '
                         || (select string_agg(l ->> 'texto', ', ')
                               from jsonb_array_elements(motor.grupos_almacen_cajas(v_faltan)) g, jsonb_array_elements(g -> 'lineas') l)
                         || '.', jsonb_build_object('faltan', motor.grupos_almacen_cajas(v_faltan)));
    end if;
    if exists (select 1 from jsonb_array_elements(v_conteo) c
                where not exists (select 1 from motor.lineas_almacen_cajas() e
                                   where e.producto_id = (c ->> 'producto_id')::uuid and e.formato_id = (c ->> 'formato_id')::uuid)) then
      return motor.error('DATOS_NO_VALIDOS', 'Hay líneas que no están en el recuento: vuelve a abrirlo.');
    end if;
    insert into public.recuentos_almacen (tarea_id, jornada_id, fecha, persona_id, estado, cajas_id_cliente, cajas_en)
    values (t.id, j.id, j.fecha, p_persona, 'gramos', p_id_cliente, p_ahora)
    returning * into r;
    insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, cantidad, contado_en)
    select r.id, 'cajas', (c ->> 'producto_id')::uuid, (c ->> 'formato_id')::uuid, (c ->> 'cajas')::int, p_ahora
      from jsonb_array_elements(v_conteo) c;
    perform motor.registrar('recuento_almacen_guardado', p_persona, j.id, t.id,
      jsonb_build_object('parte', 'cajas', 'lineas', jsonb_array_length(v_conteo), 'a_las', p_ahora));
    -- Sin nada que pesar, ya está todo.
    if exists (select 1 from motor.lineas_almacen_gramos()) then
      return jsonb_build_object('recuento', motor.recuento_almacen_json(t.id), 'ya_guardado', false,
                                'tarea', motor.tarea_json(t.id), 'tarea_activa', motor.tarea_activa_de(p_persona, p_ahora));
    end if;
    update public.recuentos_almacen set estado = 'cerrado', gramos_en = p_ahora where id = r.id;
  else
    -- Cada línea: el producto (granel) o la materia prima y los gramos (de 0 a 99999999, con dos decimales como mucho).
    for x in select * from jsonb_array_elements(p_lineas) loop
      v_n := case when jsonb_typeof(x) = 'object' and jsonb_typeof(x -> 'gramos') = 'number' then (x ->> 'gramos')::numeric end;
      v_producto := case when jsonb_typeof(x) = 'object' then motor.catalogo_uuid(x -> 'producto_id') end;
      v_materia := case when jsonb_typeof(x) = 'object' then motor.catalogo_uuid(x -> 'materia_prima_id') end;
      if v_n is null or (v_producto is null) = (v_materia is null) or v_n < 0 or v_n > 99999999 or v_n <> round(v_n, 2) then
        return motor.error('DATOS_NO_VALIDOS',
          'Cada línea lleva el producto o la materia prima y los gramos (de 0 en adelante, con dos decimales como mucho).');
      end if;
      v_conteo := v_conteo || jsonb_build_object('tipo', case when v_producto is not null then 'granel' else 'materia_prima' end,
                                                 'producto_id', v_producto, 'materia_prima_id', v_materia, 'gramos', v_n);
    end loop;
    if (select count(*) <> count(distinct (c ->> 'producto_id', c ->> 'materia_prima_id')) from jsonb_array_elements(v_conteo) c) then
      return motor.error('DATOS_NO_VALIDOS', 'Hay líneas repetidas.');
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('tipo', e.tipo, 'producto_id', e.producto_id,
                                                 'materia_prima_id', e.materia_prima_id)), '[]') into v_faltan
      from motor.lineas_almacen_gramos() e
     where not exists (select 1 from jsonb_array_elements(v_conteo) c
                        where (c ->> 'tipo') = e.tipo
                          and (c ->> 'producto_id')::uuid is not distinct from e.producto_id
                          and (c ->> 'materia_prima_id')::uuid is not distinct from e.materia_prima_id);
    if jsonb_array_length(v_faltan) > 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Faltan por pesar: '
                         || (select string_agg(l ->> 'texto', ', ')
                               from jsonb_array_elements(motor.grupos_almacen_gramos(v_faltan)) g, jsonb_array_elements(g -> 'lineas') l)
                         || '.', jsonb_build_object('faltan', motor.grupos_almacen_gramos(v_faltan)));
    end if;
    if exists (select 1 from jsonb_array_elements(v_conteo) c
                where not exists (select 1 from motor.lineas_almacen_gramos() e
                                   where (c ->> 'tipo') = e.tipo
                                     and (c ->> 'producto_id')::uuid is not distinct from e.producto_id
                                     and (c ->> 'materia_prima_id')::uuid is not distinct from e.materia_prima_id)) then
      return motor.error('DATOS_NO_VALIDOS', 'Hay líneas que no están en el recuento: vuelve a abrirlo.');
    end if;
    insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, materia_prima_id, cantidad, contado_en)
    select r.id, c ->> 'tipo', (c ->> 'producto_id')::uuid, (c ->> 'materia_prima_id')::uuid, (c ->> 'gramos')::numeric, p_ahora
      from jsonb_array_elements(v_conteo) c;
    update public.recuentos_almacen set estado = 'cerrado', gramos_id_cliente = p_id_cliente, gramos_en = p_ahora
     where id = r.id;
    perform motor.registrar('recuento_almacen_guardado', p_persona, j.id, t.id,
      jsonb_build_object('parte', 'gramos', 'lineas', jsonb_array_length(v_conteo), 'a_las', p_ahora));
  end if;

  -- Lo último guardado: la tarea queda hecha.
  select count(*) filter (where tipo = 'cajas'), count(*) filter (where tipo <> 'cajas') into v_cajas, v_gramos
    from public.recuento_almacen_lineas where recuento_id = r.id;
  v_fin := motor.terminar_tarea_de(p_persona, t.id,
    'Recuento en la app: ' || v_cajas || case when v_cajas = 1 then ' línea de cajas' else ' líneas de cajas' end
    || ' y ' || v_gramos || ' de gramos', null, p_ahora);
  if v_fin ? 'error' then
    raise exception 'No se ha podido terminar la tarea del recuento: %', v_fin;
  end if;
  return jsonb_build_object('recuento', motor.recuento_almacen_json(t.id), 'ya_guardado', false)
         || (v_fin - 'error');
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Administración: el último recuento del almacén y las materias primas
-- ---------------------------------------------------------------------------
create or replace function motor.ultimo_recuento_almacen_de()
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  r public.recuentos_almacen;
begin
  select * into r from public.recuentos_almacen order by coalesce(gramos_en, cajas_en) desc, cajas_en desc, id limit 1;
  if r.id is null then
    return jsonb_build_object('recuento', null, 'cajas', '[]'::jsonb, 'gramos', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'recuento', jsonb_build_object(
      'id', r.id, 'fecha', r.fecha, 'tarea_id', r.tarea_id,
      'tarea', (select t.titulo from public.tareas t where t.id = r.tarea_id),
      'estado', r.estado, 'cajas_en', r.cajas_en, 'gramos_en', r.gramos_en,
      'por', (select p.nombre from public.personas p where p.id = r.persona_id)),
    'cajas', motor.grupos_almacen_cajas((
      select coalesce(jsonb_agg(jsonb_build_object('producto_id', l.producto_id, 'formato_id', l.formato_id,
                                                   'cajas', l.cantidad::int)), '[]')
        from public.recuento_almacen_lineas l where l.recuento_id = r.id and l.tipo = 'cajas')),
    'gramos', motor.grupos_almacen_gramos((
      select coalesce(jsonb_agg(jsonb_build_object('tipo', l.tipo, 'producto_id', l.producto_id,
                                                   'materia_prima_id', l.materia_prima_id, 'gramos', l.cantidad)), '[]')
        from public.recuento_almacen_lineas l where l.recuento_id = r.id and l.tipo <> 'cajas')));
end;
$$;

create or replace function motor.materias_primas_de()
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('materias_primas', coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'nombre', m.nombre, 'orden', m.orden, 'activa', m.activa)
                     order by m.orden, m.nombre)
      from public.materias_primas m), '[]'::jsonb))
$$;

-- Sin id, añade (al final si no se da orden; activa). Con id, cambia lo que se manda. Quitar = activa false.
create or replace function motor.guardar_materia_prima_de(p_persona uuid, p_id uuid, p_nombre text, p_orden integer,
                                                          p_activa boolean)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_nombre text := motor.catalogo_nombre(p_nombre);
  v_antes public.materias_primas;
  m public.materias_primas;
begin
  if p_id is not null then
    select * into v_antes from public.materias_primas where id = p_id for update;
    if v_antes.id is null then
      return motor.error('NO_ENCONTRADO', 'Esa materia prima no está en la lista.');
    end if;
    v_nombre := coalesce(v_nombre, v_antes.nombre);
  end if;
  if v_nombre is null then
    return motor.error('DATOS_NO_VALIDOS', 'Escribe el nombre de la materia prima.');
  end if;
  if exists (select 1 from public.materias_primas x
              where motor.catalogo_clave(x.nombre) = motor.catalogo_clave(v_nombre) and x.id is distinct from p_id) then
    return motor.error('DATOS_NO_VALIDOS', 'Ya hay una materia prima con ese nombre.');
  end if;
  if p_id is null then
    insert into public.materias_primas (nombre, orden, activa, actualizado_en, actualizado_por)
    values (v_nombre, coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.materias_primas)),
            coalesce(p_activa, true), now(), p_persona)
    returning * into m;
  else
    update public.materias_primas
       set nombre = v_nombre, orden = coalesce(p_orden, orden), activa = coalesce(p_activa, activa),
           actualizado_en = now(), actualizado_por = p_persona
     where id = p_id
    returning * into m;
  end if;
  perform motor.registrar('materia_prima_guardada', p_persona, null, null,
    jsonb_build_object('materia_prima', m.id, 'nombre', m.nombre, 'orden', m.orden, 'activa', m.activa,
                       'nueva', p_id is null, 'nombre_anterior', v_antes.nombre, 'activa_anterior', v_antes.activa));
  return motor.materias_primas_de();
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Funciones rehechas (solo lo marcado «T-0023 · parte A»)
-- ---------------------------------------------------------------------------
-- La tarea del operario: con el ajuste en true, la de recuento trae las líneas para contar.
create or replace function motor.tarea_json(p_tarea uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', t.id, 'clave', t.clave, 'titulo', t.titulo,
    -- Tarea 40: en la del efectivo, lo que ha apuntado cada tienda (con los datos del momento, como aviso_salida).
    'porque', case when t.clave = 'efectivo_reporte' then coalesce(motor.efectivo_tiendas_texto(t.jornada_id), t.porque)
                   else t.porque end,
    'estado', t.estado, 'origen', t.origen, 'obligatoria', t.obligatoria,
    'urgente', t.urgente, 'contenido', t.contenido,
    'hora_programada', t.hora_programada, 'hora_limite', t.hora_limite,
    'duracion_min', t.duracion_min, 'arrastrada_de', t.tarea_origen_id,
    'iniciada_en', t.iniciada_en, 'terminada_en', t.terminada_en,
    -- Compra por internet (Tarea 22): el enlace de la lista de compras.
    'enlace', (select c.enlace from public.incidencias i join public.compras c on c.id = i.compra_id
                where i.tarea_resolucion_id = t.id and c.forma = 'internet' limit 1),
    'elementos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'tipo', e.tipo, 'producto', e.producto, 'formato', e.formato,
               'texto', case when e.tipo in ('peticion', 'llamada') then e.producto end,
               'categoria', e.categoria, 'destino', c.nombre, 'destino_id', e.destino_id,
               'bolsa', case when e.tipo = 'referencia_produccion' then null
                             when e.lote like 'pedido:%' then 'Pedido de cliente · ' || pc.cliente
                                                              -- Tarea 30c: en el envío, para qué tienda es.
                                                              || case when pc.destino_id is distinct from e.destino_id
                                                                      then ' · ' || pcd.nombre else '' end
                             when e.lote = 'envio' then 'Envío'
                             else 'Bolsa de reposición' end,
               'cantidad', e.cantidad, 'cantidad_hecha', e.cantidad_hecha, 'motivo', e.motivo,
               'orden_sugerido', e.orden_sugerido, 'estado', e.estado)
             -- R1e: referencia sin granel, con quién la recibe, quién tiene y lo decidido.
             || case when e.tipo = 'referencia_produccion' and coalesce((e.calculo ->> 'sin_granel')::boolean, false)
                     then jsonb_build_object('sin_granel', true, 'para', coalesce(e.calculo -> 'para', '[]'::jsonb),
                                             'tiendas_con_stock', coalesce(e.calculo -> 'tiendas_con_stock', '[]'::jsonb),
                                             'resuelto', coalesce((e.calculo ->> 'resuelto')::boolean, false),
                                             'decisiones', motor.decisiones_json(e.calculo -> 'decisiones'))
                     else '{}'::jsonb end
             order by e.tipo = 'referencia_produccion' desc, c.nombre nulls first, e.lote like 'pedido:%',
                      e.tipo in ('peticion', 'llamada'), e.tipo = 'llamada', e.lote, e.orden_sugerido, e.producto, e.formato)
      from public.tarea_elementos e
      left join public.centros_trabajo c on c.id = e.destino_id
      left join public.pedidos_cliente pc on e.lote like 'pedido:%' and pc.id::text = substr(e.lote, 8)
      left join public.centros_trabajo pcd on pcd.id = pc.destino_id
      where e.tarea_id = t.id), '[]'::jsonb),
    -- Tarea 30c: en «Revisa si toca envío…», los pedidos de cliente que esperan envío.
    'aviso', case when t.clave = 'revisar_envio' then motor.aviso_pedidos_envio() end)
    -- T-0023 · parte A: con el recuento del almacén en la app, las líneas para contar (sin cifras).
    || case when t.contenido = 'recuento' and motor.stock_almacen_activo()
            then jsonb_build_object('recuento', motor.recuento_almacen_json(t.id)) else '{}'::jsonb end
  from public.tareas t where t.id = p_tarea;
$$;

-- Terminar una tarea: con el ajuste en true, una de recuento sin guardar pide motivo, como una lista sin terminar.
create or replace function motor.terminar_tarea_de(p_persona uuid, p_tarea uuid, p_resultado text, p_motivo text, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  t public.tareas;
  j public.jornadas;
  v_pendientes integer;
  v_pedido public.pedidos_cliente;
begin
  select * into t from public.tareas where id = p_tarea;
  select * into j from public.jornadas where id = t.jornada_id;
  if t.id is null or j.persona_id is distinct from p_persona then
    return motor.error('NO_ENCONTRADO', 'Esa tarea no existe.');
  end if;
  if t.estado = 'hecha' then
    return jsonb_build_object('tarea', motor.tarea_json(t.id), 'tarea_activa', motor.tarea_activa_de(p_persona, p_ahora));
  end if;
  -- También la pausada al acabar el turno (Tarea 24): lo que tenía entre manos se puede terminar.
  if t.estado <> 'en_curso'
     and not (t.estado = 'pendiente' and not t.obligatoria and t.iniciada_en is not null
              and motor.solo_obligatorio(j.id, p_ahora)) then
    return motor.error('ESTADO_NO_VALIDO', 'Solo se puede terminar una tarea en curso.', jsonb_build_object('estado', t.estado));
  end if;
  select count(*) into v_pendientes from public.tarea_elementos where tarea_id = t.id and estado <> 'hecho';
  if v_pendientes > 0 and nullif(btrim(p_motivo), '') is null then
    return motor.error('ELEMENTOS_PENDIENTES', 'Quedan ' || v_pendientes || ' sin hacer. Escribe el motivo para terminarla así.',
                       jsonb_build_object('pendientes', v_pendientes));
  end if;
  -- T-0023 · parte A: con el recuento del almacén en la app, el recuento se termina al guardarlo (o con motivo).
  if t.contenido = 'recuento' and motor.stock_almacen_activo() and nullif(btrim(p_motivo), '') is null
     and not exists (select 1 from public.recuentos_almacen r where r.tarea_id = t.id and r.estado = 'cerrado') then
    return motor.error('ELEMENTOS_PENDIENTES',
                       'Falta guardar el recuento (las cajas y lo que se pesa). Escribe el motivo para terminarla así.',
                       jsonb_build_object('pendientes', motor.lineas_recuento_almacen_pendientes(t.id)));
  end if;
  if t.clave = 'pegar_reparto'
     and not exists (select 1 from public.repartos r where r.jornada_id = j.id and r.tipo = 'reparto' and r.estado = 'aceptado') then
    select * into v_pedido from motor.pedidos_tienda_esperando(j.id) limit 1;
    if v_pedido.id is not null then
      return motor.error('PEDIDO_ESPERANDO_REPARTO',
                         'Hay un pedido de cliente para recoger en '
                         || (select nombre from public.centros_trabajo where id = v_pedido.destino_id)
                         || ' (' || v_pedido.cliente || '). Prepara el reparto, aunque sea solo con el pedido.',
                         jsonb_build_object('pedido', motor.pedido_json(v_pedido.id)));
    end if;
    if nullif(btrim(p_motivo), '') is null then
      return motor.error('MOTIVO_OBLIGATORIO', 'Todavía no hay reparto. Prepáralo, o escribe el motivo para terminarla así.');
    end if;
  end if;

  update public.tareas
     set estado = 'hecha', terminada_en = p_ahora,
         resultado = nullif(btrim(p_resultado), ''),
         motivo_no_hecha = coalesce(nullif(btrim(p_motivo), ''), motivo_no_hecha)
   where id = t.id and estado in ('en_curso', 'pendiente');
  update public.tarea_elementos set estado = 'pendiente' where tarea_id = t.id and estado = 'en_curso';
  perform motor.registrar('tarea_terminada', p_persona, j.id, t.id,
                          jsonb_build_object('a_las', p_ahora, 'resultado', p_resultado,
                                             'motivo', p_motivo, 'pendientes', v_pendientes));
  return jsonb_build_object('tarea', motor.tarea_json(t.id), 'tarea_activa', motor.tarea_activa_de(p_persona, p_ahora));
end;
$$;

-- El catálogo para el panel: cada producto trae se_pesa_granel.
create or replace function motor.catalogo_productos_de()
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'categorias', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'nombre', c.nombre, 'orden', c.orden, 'activa', c.activa,
               'formatos', coalesce((
                 select jsonb_agg(jsonb_build_object(
                          'id', f.id, 'nombre', f.nombre, 'precio', f.precio, 'precio_complemento', f.precio_complemento,
                          'orden', f.orden, 'activo', f.activo) order by f.orden, f.nombre)
                   from public.catalogo_formatos f where f.categoria_id = c.id), '[]'::jsonb),
               'productos', coalesce((
                 select jsonb_agg(jsonb_build_object(
                          'id', p.id, 'nombre', p.nombre, 'estado', p.estado, 'orden', p.orden,
                          -- T-0023 · parte A: «Se pesa a granel».
                          'se_pesa_granel', p.se_pesa_granel,
                          'formatos', coalesce((
                            select jsonb_agg(jsonb_build_object(
                                     'formato_id', f.id, 'nombre', f.nombre,
                                     'precio_propio', pf.precio, 'precio_complemento_propio', pf.precio_complemento,
                                     'precio', coalesce(pf.precio, f.precio),
                                     'precio_complemento', coalesce(pf.precio_complemento, f.precio_complemento),
                                     'activo', pf.activo) order by f.orden, f.nombre)
                              from public.catalogo_producto_formatos pf
                              join public.catalogo_formatos f on f.id = pf.formato_id
                             where pf.producto_id = p.id), '[]'::jsonb)) order by p.orden, p.nombre)
                   from public.catalogo_productos p where p.categoria_id = c.id), '[]'::jsonb))
             order by c.orden, c.nombre)
        from public.catalogo_categorias c), '[]'::jsonb),
    'packs', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', k.id, 'nombre', k.nombre, 'precio', k.precio, 'orden', k.orden, 'activo', k.activo,
               'cajas', coalesce((
                 select jsonb_agg(jsonb_build_object(
                          'formato_id', f.id, 'categoria', c.nombre, 'formato', f.nombre, 'cantidad', b.cantidad,
                          -- T-0022 · Tarea 51: el producto fijo de la caja (null = cualquiera de la categoría).
                          'producto_id', b.producto_id, 'producto', p.nombre)
                          order by b.orden, c.orden, f.orden)
                   from public.catalogo_pack_cajas b
                   join public.catalogo_formatos f on f.id = b.formato_id
                   join public.catalogo_categorias c on c.id = f.categoria_id
                   left join public.catalogo_productos p on p.id = b.producto_id
                  where b.pack_id = k.id), '[]'::jsonb))
             order by k.orden, k.nombre)
        from public.catalogo_packs k), '[]'::jsonb))
$$;

-- Guardar un producto: p_granel («Se pesa a granel»; null, como estaba; nuevo, no).
drop function motor.guardar_producto_de(uuid, uuid, uuid, text, text, jsonb, integer);
create or replace function motor.guardar_producto_de(
  p_persona uuid, p_id uuid, p_categoria_id uuid, p_nombre text, p_estado text, p_formatos jsonb, p_orden integer,
  p_granel boolean default null)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_nombre text := motor.catalogo_nombre(p_nombre);
  v_formatos jsonb := coalesce(p_formatos, '[]'::jsonb);
  p public.catalogo_productos;
  v_antes public.catalogo_productos;
  v_categoria public.catalogo_categorias;
  v_error jsonb;
  v_x jsonb;
  v_lista jsonb := '[]'::jsonb;   -- [{ formato_id, precio, precio_complemento }] ya comprobada
  v_f public.catalogo_formatos;
  v_id uuid;
  v_precio numeric;
  v_comp numeric;
  v_precios jsonb := '[]'::jsonb;
  v_previo public.catalogo_producto_formatos;
  v_usos jsonb;
  v_quitado text;
begin
  if p_id is not null then
    select * into v_antes from public.catalogo_productos where id = p_id for update;
    if v_antes.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese producto no está en el catálogo.');
    end if;
  end if;
  if p_categoria_id is null then
    return motor.error('DATOS_NO_VALIDOS', 'Elige la categoría del producto.');
  end if;
  select * into v_categoria from public.catalogo_categorias where id = p_categoria_id;
  if v_categoria.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa categoría no está en el catálogo.');
  end if;
  if v_nombre is null then
    return motor.error('DATOS_NO_VALIDOS', 'Escribe el nombre del producto.');
  end if;
  if exists (select 1 from public.catalogo_productos x
              where motor.catalogo_clave(x.nombre) = motor.catalogo_clave(v_nombre) and x.id is distinct from p_id) then
    return motor.error('DATOS_NO_VALIDOS', 'Ya hay un producto con ese nombre.');
  end if;
  if p_estado is null or p_estado not in ('venta', 'regalo', 'desactivado') then
    return motor.error('DATOS_NO_VALIDOS', 'Elige si está a la venta, es solo regalo o está desactivado.');
  end if;
  if jsonb_typeof(v_formatos) <> 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'Los formatos van en una lista.');
  end if;
  for v_x in select value from jsonb_array_elements(v_formatos) loop
    v_id := motor.catalogo_uuid(v_x -> 'formato_id');
    if jsonb_typeof(v_x) <> 'object' or v_id is null then
      return motor.error('DATOS_NO_VALIDOS', 'Elige el formato de cada línea.');
    end if;
    select * into v_f from public.catalogo_formatos where id = v_id;
    if v_f.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese formato no está en el catálogo.');
    end if;
    if v_f.categoria_id <> v_categoria.id then
      return motor.error('DATOS_NO_VALIDOS', 'El formato «' || v_f.nombre || '» no es de ' || v_categoria.nombre
        || ': un producto solo lleva formatos de su categoría.');
    end if;
    if v_lista @> jsonb_build_array(jsonb_build_object('formato_id', v_id)) then
      return motor.error('DATOS_NO_VALIDOS', 'El formato «' || v_f.nombre || '» está dos veces.');
    end if;
    if (v_x ? 'precio' and jsonb_typeof(v_x -> 'precio') not in ('number', 'null'))
       or (v_x ? 'precio_complemento' and jsonb_typeof(v_x -> 'precio_complemento') not in ('number', 'null')) then
      return motor.error('DATOS_NO_VALIDOS', 'Los precios van en euros, como número.');
    end if;
    v_precio := motor.catalogo_numero(v_x -> 'precio');
    v_comp := motor.catalogo_numero(v_x -> 'precio_complemento');
    v_error := coalesce(motor.catalogo_error_precio(v_precio, 'precio'),
                        motor.catalogo_error_precio(v_comp, 'precio de complemento'));
    if v_error is not null then return v_error; end if;
    if coalesce(v_comp, v_f.precio_complemento) > coalesce(v_precio, v_f.precio) then
      return motor.error('DATOS_NO_VALIDOS', 'En ' || v_f.nombre
        || ', el precio de complemento no puede ser mayor que el precio.');
    end if;
    if coalesce(v_comp, v_f.precio_complemento) is not null and coalesce(v_precio, v_f.precio) is null then
      return motor.error('DATOS_NO_VALIDOS', 'En ' || v_f.nombre
        || ', pon también el precio: el de complemento no puede ir sin él.');
    end if;
    if p_estado = 'venta' then
      if not v_f.activo then
        return motor.error('DATOS_NO_VALIDOS', 'El formato «' || v_f.nombre || '» está desactivado.');
      end if;
      if coalesce(v_precio, v_f.precio) is null then
        return motor.error('DATOS_NO_VALIDOS', 'Pon precio a «' || v_nombre || '» en ' || v_f.nombre
          || ' o márcalo como Solo regalo.');
      end if;
    end if;
    v_lista := v_lista || jsonb_build_array(jsonb_build_object(
      'formato_id', v_id, 'precio', v_precio, 'precio_complemento', v_comp, 'nombre', v_f.nombre));
  end loop;
  if p_estado = 'venta' then
    if not v_categoria.activa then
      return motor.error('DATOS_NO_VALIDOS', 'La categoría «' || v_categoria.nombre
        || '» está desactivada: no puede tener productos a la venta.');
    end if;
    if jsonb_array_length(v_lista) = 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Elige al menos un formato con precio para «' || v_nombre
        || '» o márcalo como Solo regalo.');
    end if;
  end if;

  -- T-0022 · Tarea 51: un producto que es caja fija de un pack activo sigue a la venta, en su categoría y con ese formato.
  if p_id is not null then
    v_usos := motor.catalogo_packs_con_producto(p_id, null);
    if v_usos is not null and p_estado <> 'venta' then
      return motor.catalogo_error_producto_en_pack(
        case when p_estado = 'desactivado' then 'desactivar «' || v_antes.nombre || '»'
             else 'pasar «' || v_antes.nombre || '» a Solo regalo' end, v_usos);
    end if;
    if v_usos is not null and v_categoria.id <> v_antes.categoria_id then
      return motor.catalogo_error_producto_en_pack('cambiar de categoría «' || v_antes.nombre || '»', v_usos);
    end if;
    select f.nombre, motor.catalogo_packs_con_producto(p_id, f.id) into v_quitado, v_usos
      from public.catalogo_pack_cajas b
      join public.catalogo_packs k on k.id = b.pack_id and k.activo
      join public.catalogo_formatos f on f.id = b.formato_id
     where b.producto_id = p_id and not v_lista @> jsonb_build_array(jsonb_build_object('formato_id', b.formato_id))
     order by f.orden, f.nombre limit 1;
    if v_quitado is not null then
      return motor.catalogo_error_producto_en_pack('quitar el formato «' || v_quitado || '» a «' || v_antes.nombre || '»', v_usos);
    end if;
  end if;

  if p_id is null then
    -- T-0023 · parte A: «Se pesa a granel» (sin decir nada, no).
    insert into public.catalogo_productos (categoria_id, nombre, estado, orden, se_pesa_granel, actualizado_en, actualizado_por)
    values (v_categoria.id, v_nombre, p_estado,
            coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.catalogo_productos
                                where categoria_id = v_categoria.id)),
            coalesce(p_granel, false), now(), p_persona)
    returning * into p;
  else
    update public.catalogo_productos
       set categoria_id = v_categoria.id, nombre = v_nombre, estado = p_estado, orden = coalesce(p_orden, orden),
           -- T-0023 · parte A: sin decir nada, se queda como estaba.
           se_pesa_granel = coalesce(p_granel, se_pesa_granel),
           actualizado_en = now(), actualizado_por = p_persona
     where id = p_id
    returning * into p;
  end if;

  -- Los que salen de la lista se desactivan (sus precios propios se quedan, por si vuelven).
  update public.catalogo_producto_formatos pf set activo = false
   where pf.producto_id = p.id and pf.activo
     and not v_lista @> jsonb_build_array(jsonb_build_object('formato_id', pf.formato_id));
  for v_x in select value from jsonb_array_elements(v_lista) loop
    v_id := (v_x ->> 'formato_id')::uuid;
    v_precio := motor.catalogo_numero(v_x -> 'precio');
    v_comp := motor.catalogo_numero(v_x -> 'precio_complemento');
    select * into v_previo from public.catalogo_producto_formatos where producto_id = p.id and formato_id = v_id;
    if v_previo.id is null then
      insert into public.catalogo_producto_formatos (producto_id, formato_id, precio, precio_complemento, activo)
      values (p.id, v_id, v_precio, v_comp, true);
    else
      update public.catalogo_producto_formatos set precio = v_precio, precio_complemento = v_comp, activo = true
       where id = v_previo.id;
    end if;
    if v_previo.precio is distinct from v_precio or v_previo.precio_complemento is distinct from v_comp then
      v_precios := v_precios || jsonb_build_array(jsonb_build_object(
        'formato', v_id, 'nombre', v_x ->> 'nombre',
        'precio_anterior', v_previo.precio, 'precio_nuevo', v_precio,
        'complemento_anterior', v_previo.precio_complemento, 'complemento_nuevo', v_comp));
    end if;
  end loop;
  perform motor.registrar('producto_guardado', p_persona, null, null,
    jsonb_build_object('producto', p.id, 'categoria', p.categoria_id, 'nombre', p.nombre, 'estado', p.estado,
                       'nuevo', p_id is null, 'estado_anterior', v_antes.estado,
                       -- T-0023 · parte A: la marca de granel, antes y después.
                       'se_pesa_granel', p.se_pesa_granel, 'granel_anterior', v_antes.se_pesa_granel,
                       'formatos', (select coalesce(jsonb_agg(x ->> 'formato_id'), '[]'::jsonb)
                                      from jsonb_array_elements(v_lista) x),
                       'cambia_precio', jsonb_array_length(v_precios) > 0, 'precios', v_precios));
  return motor.catalogo_productos_de();
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Funciones para las pantallas
-- ---------------------------------------------------------------------------
-- Operario
create or replace function motor.api_recuento_almacen(p_tarea uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('operario');
begin
  if v_error is not null then return v_error; end if;
  return motor.recuento_almacen_de(auth.uid(), p_tarea);
end; $$;

create or replace function motor.api_guardar_recuento_almacen(p_id_cliente uuid, p_tarea uuid, p_parte text, p_lineas jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('operario');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_recuento_almacen_de(auth.uid(), p_id_cliente, p_tarea, p_parte, p_lineas, now());
end; $$;

-- Administración
create or replace function motor.api_ultimo_recuento_almacen()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.ultimo_recuento_almacen_de();
end; $$;

create or replace function motor.api_materias_primas()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.materias_primas_de();
end; $$;

create or replace function motor.api_guardar_materia_prima(p_id uuid, p_nombre text, p_orden integer, p_activa boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_materia_prima_de(auth.uid(), p_id, p_nombre, p_orden, p_activa);
end; $$;

-- guardar_producto con se_pesa_granel (T-0023 · parte A). Sin mandarlo, el producto se queda como estaba.
drop function public.guardar_producto(uuid, uuid, text, text, jsonb, integer);
drop function motor.api_guardar_producto(uuid, uuid, text, text, jsonb, integer);
create or replace function motor.api_guardar_producto(
  p_id uuid, p_categoria_id uuid, p_nombre text, p_estado text, p_formatos jsonb, p_orden integer, p_granel boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_producto_de(auth.uid(), p_id, p_categoria_id, p_nombre, p_estado, p_formatos, p_orden, p_granel);
end; $$;

create or replace function public.guardar_producto(
  id uuid default null, categoria_id uuid default null, nombre text default null, estado text default null,
  formatos jsonb default null, orden integer default null, se_pesa_granel boolean default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_guardar_producto(id, categoria_id, nombre, estado, formatos, orden, se_pesa_granel) $$;
create or replace function public.recuento_almacen(tarea_id uuid)
returns jsonb language sql set search_path = '' as $$ select motor.api_recuento_almacen(tarea_id) $$;
create or replace function public.guardar_recuento_almacen(id_cliente uuid, tarea_id uuid, parte text, lineas jsonb)
returns jsonb language sql set search_path = '' as $$
  select motor.api_guardar_recuento_almacen(id_cliente, tarea_id, parte, lineas) $$;
create or replace function public.ultimo_recuento_almacen()
returns jsonb language sql set search_path = '' as $$ select motor.api_ultimo_recuento_almacen() $$;
create or replace function public.materias_primas()
returns jsonb language sql set search_path = '' as $$ select motor.api_materias_primas() $$;
create or replace function public.guardar_materia_prima(
  id uuid default null, nombre text default null, orden integer default null, activa boolean default null)
returns jsonb language sql set search_path = '' as $$ select motor.api_guardar_materia_prima(id, nombre, orden, activa) $$;

revoke execute on all functions in schema motor from public;
grant execute on function
  motor.api_recuento_almacen(uuid), motor.api_guardar_recuento_almacen(uuid, uuid, text, jsonb),
  motor.api_ultimo_recuento_almacen(), motor.api_materias_primas(),
  motor.api_guardar_materia_prima(uuid, text, integer, boolean),
  motor.api_guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean)
to authenticated;
revoke execute on function
  public.recuento_almacen(uuid), public.guardar_recuento_almacen(uuid, uuid, text, jsonb),
  public.ultimo_recuento_almacen(), public.materias_primas(), public.guardar_materia_prima(uuid, text, integer, boolean),
  public.guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean)
from public, anon;
grant execute on function
  public.recuento_almacen(uuid), public.guardar_recuento_almacen(uuid, uuid, text, jsonb),
  public.ultimo_recuento_almacen(), public.materias_primas(), public.guardar_materia_prima(uuid, text, integer, boolean),
  public.guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean)
to authenticated;
