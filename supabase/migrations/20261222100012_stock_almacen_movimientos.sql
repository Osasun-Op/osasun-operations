-- T-0024 · parte A · Stock del almacén con movimientos (decisiones del propietario del 22/12/2026). Todo va detrás del
-- ajuste stock_almacen_activo (T-0023; false). Con false nada cambia: las funciones nuevas dan NO_AUTORIZADO, el
-- recuento y la producción siguen como hoy y nada lee todavía el stock de la app.
--   1. Stock esperado = último recuento + entradas + cajas producidas − gramos usados al producir − salidas, por línea:
--      cajas de producto y formato (también las unidades de lo que se vende por unidad), granel de producto (g) y
--      materias primas (g). motor.movimientos_stock_almacen y motor.stock_almacen_esperado.
--   2. Entradas («Añadir entrada», operario y Administración): granel (g) de un producto, unidades de un producto que
--      se vende por unidad o gramos de una materia prima. En las categorías marcadas «Se fabrica con materias primas»
--      (catalogo_categorias.se_fabrica_con_materias_primas; sin pantalla en el panel por ahora) la entrada de granel
--      pide cuánto se ha usado de cada materia prima y lo descuenta.
--   3. Producir: cada caja hecha descuenta del granel de su producto los gramos de su formato (el número del nombre:
--      «4 gr» = 4). Las cajas de una categoría (catalogo_categorias.se_produce_por_categoria: invernadero e indoor)
--      se terminan diciendo qué variedades se han usado (terminar_elemento_con_variedades), y se pueden repartir.
--   4. Salidas: lo mismo que ya resta «almacén ahora» (las bolsas del reparto, los envíos y los pedidos de Nacex).
--   5. Los nombres: las listas llevan hoy los de la hoja. Se traducen al catálogo por nombre (sin espacios ni
--      mayúsculas) y, si no coincide, con la tabla nombres_hoja (Administración). El formato, por los gramos del texto.
--   6. Recuento (rehecho): a diario solo las líneas que se han movido desde su último recuento (y las que no se han
--      contado nunca); el viernes a las 12:45, todo (configuracion recuento_almacen_completo). A ciegas. Lo contado se
--      compara con el esperado: si no cuadra (cajas distintas; gramos con más de un 5 % o más de 10 g de diferencia),
--      una segunda vuelta solo de esas líneas, y vale la segunda. La diferencia queda como merma, por línea y fecha.
--   7. Administración: stock_almacen() (esperado, último recuento y movimientos) y merma_almacen(desde, hasta).
--   8. +35 %: motor.datos_stock_app, los datos con los que lo calculará el servidor cuando el ajuste esté en true (la
--      media de cajas que han salido de todas las tiendas en las 4 últimas semanas, las cajas del almacén y el granel,
--      de la app). La fórmula sigue en r3.ts; conectarla es la parte B (plan en el PR).
-- No toca lo que hoy lee la hoja (almacén ahora, PRINCIPAL, servidor_preparar, servidor_guardar_stock), los repartos,
-- los envíos, las tiendas ni sus ventas.
-- Deshacer: con el ajuste en false todo queda como hoy. Si hace falta: volver a crear motor.recuento_almacen_json,
-- motor.lineas_recuento_almacen_pendientes y motor.guardar_recuento_almacen_de como estaban (20261216100012) y
-- motor.terminar_elemento_de como estaba (20261026185245); borrar las funciones nuevas (public.anadir_entrada_almacen,
-- opciones_entrada_almacen, variedades_elemento, terminar_elemento_con_variedades, stock_almacen, merma_almacen,
-- nombres_hoja, guardar_nombre_hoja, sus motor.api_* y motor.*_de, y las ayudas motor.error_stock_app_inactivo,
-- gramos_texto, producto_hoja, movimientos_stock_almacen, stock_almacen_esperado, recuento_almacen_completo,
-- lineas_recuento_tarea, lineas_texto y datos_stock_app); las tablas produccion_variedades, entrada_almacen_consumos,
-- entradas_almacen y nombres_hoja; las columnas nuevas de recuentos_almacen y recuento_almacen_lineas (y los checks
-- de estado como estaban), las de catalogo_categorias, y la clave recuento_almacen_completo.

-- ---------------------------------------------------------------------------
-- 1. Marcas de categoría, ajuste del recuento completo y ayudas
-- ---------------------------------------------------------------------------
alter table public.catalogo_categorias
  add column se_fabrica_con_materias_primas boolean not null default false,
  add column se_produce_por_categoria boolean not null default false;
comment on column public.catalogo_categorias.se_fabrica_con_materias_primas is
  'T-0024 · parte A: su granel se fabrica con materias primas (hash). La entrada de granel pide cuánto se ha usado de '
  'cada una y lo descuenta.';
comment on column public.catalogo_categorias.se_produce_por_categoria is
  'T-0024 · parte A: el +35 % pide sus cajas por categoría (invernadero e indoor) y el operario dice qué variedades '
  'ha usado al terminarlas.';

-- El recuento de todo: el día de la semana (ISO, 5 = viernes) y las tareas de ese día. Las demás, lo movido.
insert into public.configuracion (clave, centro_id, valor)
select 'recuento_almacen_completo', c.id, '{"dia_semana": 5, "tareas": ["recuento_manana"]}'::jsonb
  from public.centros_trabajo c where c.tipo = 'almacen'
on conflict (clave, centro_id) do nothing;

create or replace function motor.error_stock_app_inactivo()
returns jsonb language sql immutable set search_path = '' as $$
  select motor.error('NO_AUTORIZADO', 'El stock del almacén en la app todavía no está activado.')
$$;

-- Los gramos de un texto: el primer número («4 gr» = 4, «20gr» = 20, «1,5 g» = 1,5); null si no hay.
create or replace function motor.gramos_texto(p_texto text)
returns numeric language sql immutable set search_path = '' as $$
  select replace((regexp_match(coalesce(p_texto, ''), '(\d+(?:[.,]\d+)?)'))[1], ',', '.')::numeric
$$;

-- Los nombres de la hoja que no coinciden con el catálogo: a qué producto o a qué categoría (cajas por categoría).
create table public.nombres_hoja (
  clave            text primary key,
  texto            text not null check (btrim(texto) <> ''),
  producto_id      uuid references public.catalogo_productos (id),
  categoria_id     uuid references public.catalogo_categorias (id),
  actualizado_en   timestamptz not null default now(),
  actualizado_por  uuid references public.personas (id),
  check ((producto_id is null) <> (categoria_id is null))
);
comment on table public.nombres_hoja is
  'T-0024 · parte A: nombres de la hoja (en las listas de producción, bolsas y envíos) que no coinciden con el '
  'catálogo, y a qué producto o categoría corresponden. clave: el texto sin espacios y en minúsculas.';
create index nombres_hoja_producto_idx on public.nombres_hoja (producto_id);
create index nombres_hoja_categoria_idx on public.nombres_hoja (categoria_id);
create index nombres_hoja_actualizado_por_idx on public.nombres_hoja (actualizado_por);

-- Un producto y formato de una lista (nombres de la hoja o del catálogo) en el catálogo: el producto (o la categoría,
-- si son cajas por categoría) y el formato de su categoría con esos gramos; sin gramos en el texto, el único formato
-- de la categoría o el que se llama igual. Siempre una fila; lo que no se encuentra, null.
create or replace function motor.producto_hoja(p_producto text, p_formato text)
returns table (producto_id uuid, categoria_id uuid, formato_id uuid)
language sql stable set search_path = '' as $$
  with a as (
    select n.producto_id, n.categoria_id from public.nombres_hoja n where n.clave = motor.catalogo_clave(p_producto)),
  p as (
    select coalesce((select a.producto_id from a),
                    case when not exists (select 1 from a)
                         then (select x.id from public.catalogo_productos x
                                where motor.catalogo_clave(x.nombre) = motor.catalogo_clave(p_producto)) end) as producto_id),
  c as (
    select p.producto_id,
           coalesce((select x.categoria_id from public.catalogo_productos x where x.id = p.producto_id),
                    (select a.categoria_id from a),
                    case when p.producto_id is null and not exists (select 1 from a)
                         then (select x.id from public.catalogo_categorias x
                                where motor.catalogo_clave(x.nombre) = motor.catalogo_clave(p_producto)) end) as categoria_id
      from p)
  select c.producto_id, c.categoria_id,
         case when motor.gramos_texto(p_formato) is not null
              then (select f.id from public.catalogo_formatos f
                     where f.categoria_id = c.categoria_id and motor.gramos_texto(f.nombre) = motor.gramos_texto(p_formato)
                     order by f.activo desc, f.orden limit 1)
              else coalesce((select f.id from public.catalogo_formatos f
                              where f.categoria_id = c.categoria_id
                                and motor.catalogo_clave(f.nombre) = motor.catalogo_clave(p_formato)),
                            (select min(f.id::text)::uuid from public.catalogo_formatos f
                              where f.categoria_id = c.categoria_id and f.activo
                             having count(*) = 1)) end
    from c
$$;

-- El texto de una línea del stock (cajas: «Producto formato»; granel: el producto; materia prima: su nombre).
create or replace function motor.lineas_texto(p_tipo text, p_producto uuid, p_formato uuid, p_materia uuid)
returns text language sql stable set search_path = '' as $$
  select case when p_tipo = 'materia_prima' then (select m.nombre from public.materias_primas m where m.id = p_materia)
              when p_tipo = 'cajas' then (select p.nombre || ' ' || f.nombre from public.catalogo_productos p, public.catalogo_formatos f
                                           where p.id = p_producto and f.id = p_formato)
              else (select p.nombre from public.catalogo_productos p where p.id = p_producto) end
$$;

-- ---------------------------------------------------------------------------
-- 2. Entradas y variedades de la producción por categoría
-- ---------------------------------------------------------------------------
create table public.entradas_almacen (
  id                uuid primary key default gen_random_uuid(),
  id_cliente        uuid not null unique,
  tipo              text not null check (tipo in ('granel', 'unidades', 'materia_prima')),
  producto_id       uuid references public.catalogo_productos (id),
  formato_id        uuid references public.catalogo_formatos (id),
  materia_prima_id  uuid references public.materias_primas (id),
  cantidad          numeric(10, 2) not null check (cantidad > 0),
  persona_id        uuid not null references public.personas (id),
  jornada_id        uuid references public.jornadas (id),
  registrada_en     timestamptz not null,
  check ((tipo in ('granel', 'unidades')) = (producto_id is not null)),
  check ((tipo = 'unidades') = (formato_id is not null)),
  check ((tipo = 'materia_prima') = (materia_prima_id is not null)),
  check (tipo <> 'unidades' or cantidad = trunc(cantidad))
);
comment on table public.entradas_almacen is
  'T-0024 · parte A: lo que entra en el almacén («Añadir entrada»): gramos de granel de un producto, unidades de un '
  'producto que se vende por unidad o gramos de una materia prima. Suma al stock esperado desde registrada_en.';
create index entradas_almacen_producto_idx on public.entradas_almacen (producto_id);
create index entradas_almacen_formato_idx on public.entradas_almacen (formato_id);
create index entradas_almacen_materia_idx on public.entradas_almacen (materia_prima_id);
create index entradas_almacen_persona_idx on public.entradas_almacen (persona_id);
create index entradas_almacen_jornada_idx on public.entradas_almacen (jornada_id);
create index entradas_almacen_registrada_idx on public.entradas_almacen (registrada_en);

create table public.entrada_almacen_consumos (
  entrada_id        uuid not null references public.entradas_almacen (id) on delete cascade,
  materia_prima_id  uuid not null references public.materias_primas (id),
  gramos            numeric(10, 2) not null check (gramos > 0),
  primary key (entrada_id, materia_prima_id)
);
comment on table public.entrada_almacen_consumos is
  'T-0024 · parte A: en una entrada de granel que se fabrica (hash), los gramos usados de cada materia prima. Restan '
  'de esa materia prima.';
create index entrada_almacen_consumos_materia_idx on public.entrada_almacen_consumos (materia_prima_id);

create table public.produccion_variedades (
  elemento_id  uuid not null references public.tarea_elementos (id) on delete cascade,
  producto_id  uuid not null references public.catalogo_productos (id),
  cajas        integer not null check (cajas > 0),
  primary key (elemento_id, producto_id)
);
comment on table public.produccion_variedades is
  'T-0024 · parte A: en las cajas de una categoría (invernadero e indoor), cuántas se han hecho de cada variedad. '
  'Suman las cajas de esa variedad y restan su granel.';
create index produccion_variedades_producto_idx on public.produccion_variedades (producto_id);

do $$
declare t text;
begin
  foreach t in array array['nombres_hoja', 'entradas_almacen', 'entrada_almacen_consumos', 'produccion_variedades'] loop
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy lectura on public.%I for select to authenticated using ((select motor.es_admin()))', t);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Recuento: segunda vuelta y merma
-- ---------------------------------------------------------------------------
alter table public.recuentos_almacen
  drop constraint recuentos_almacen_estado_check,
  drop constraint recuentos_almacen_check,
  add column cajas2_id_cliente uuid unique,
  add column cajas2_en timestamptz,
  add column gramos2_id_cliente uuid unique,
  add column gramos2_en timestamptz,
  add column completo boolean not null default true,
  add constraint recuentos_almacen_estado_check
    check (estado in ('cajas_segunda', 'gramos', 'gramos_segunda', 'cerrado')),
  add constraint recuentos_almacen_check check ((estado in ('cajas_segunda', 'gramos')) = (gramos_en is null));
comment on column public.recuentos_almacen.estado is
  'cajas_segunda: hay cajas que no cuadran y toca volver a contarlas; gramos: cajas guardadas, falta lo que se pesa; '
  'gramos_segunda: hay gramos que no cuadran y toca volver a pesarlos; cerrado: todo guardado (la tarea, hecha).';
comment on column public.recuentos_almacen.completo is
  'T-0024 · parte A: true, se ha contado todo (el viernes a las 12:45 y los de antes); false, solo lo movido.';

alter table public.recuento_almacen_lineas
  add column esperado numeric(12, 2),
  add column primera_vuelta numeric(10, 2),
  add column segunda_vuelta boolean not null default false;
comment on column public.recuento_almacen_lineas.esperado is
  'T-0024 · parte A: el stock esperado de la línea al contarla (null si no tenía recuento antes). La merma es '
  'cantidad − esperado.';
comment on column public.recuento_almacen_lineas.primera_vuelta is
  'T-0024 · parte A: si no cuadraba y se volvió a contar, lo de la primera vuelta (cantidad es la segunda, la que vale).';
comment on column public.recuento_almacen_lineas.segunda_vuelta is
  'T-0024 · parte A: true mientras la línea espera la segunda vuelta.';

-- ---------------------------------------------------------------------------
-- 4. Movimientos y stock esperado
-- ---------------------------------------------------------------------------
-- Los movimientos del almacén después de p_desde, con su hora: entradas (+), materias primas usadas al fabricar (−),
-- cajas producidas (+) y el granel que usan (−, cajas × gramos del formato), y salidas (−: las cajas de las bolsas y
-- de los envíos, y los pedidos de Nacex, al terminar su tarea; como «almacén ahora», R1c). Lo producido de un pedido
-- es lo que se hace (haz), no lo que se coge. Lo que no se encuentra en el catálogo no se cuenta (nombres_hoja).
create or replace function motor.movimientos_stock_almacen(p_desde timestamptz)
returns table (en timestamptz, tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, cantidad numeric,
               motivo text, origen_id uuid)
language sql stable set search_path = '' as $$
  with prod as (
    select e.id, e.terminado_en as en, x.producto_id, x.categoria_id, x.formato_id,
           case when e.lote = 'pedido' then least(e.cantidad_hecha, coalesce((e.calculo ->> 'haz')::int, e.cantidad_hecha))
                else e.cantidad_hecha end as cajas
      from public.tarea_elementos e
      cross join lateral motor.producto_hoja(e.producto, e.formato) x
     where e.tipo = 'referencia_produccion' and e.estado = 'hecho' and e.terminado_en > p_desde),
  hecho as (
    select p.en, p.producto_id, p.formato_id, p.cajas, p.id from prod p
     where p.producto_id is not null and p.formato_id is not null and p.cajas > 0
    union all
    select p.en, v.producto_id, p.formato_id, v.cajas, p.id
      from prod p join public.produccion_variedades v on v.elemento_id = p.id
     where p.producto_id is null and p.formato_id is not null)
  select e.registrada_en, case when e.tipo = 'unidades' then 'cajas' else e.tipo end, e.producto_id, e.formato_id,
         e.materia_prima_id, e.cantidad, 'entrada', e.id
    from public.entradas_almacen e where e.registrada_en > p_desde
  union all
  select e.registrada_en, 'materia_prima', null, null, c.materia_prima_id, -c.gramos, 'fabricacion', e.id
    from public.entradas_almacen e join public.entrada_almacen_consumos c on c.entrada_id = e.id
   where e.registrada_en > p_desde
  union all
  select h.en, 'cajas', h.producto_id, h.formato_id, null, h.cajas, 'produccion', h.id from hecho h
  union all
  select h.en, 'granel', h.producto_id, null, null, -(h.cajas * motor.gramos_texto(f.nombre)), 'produccion', h.id
    from hecho h join public.catalogo_formatos f on f.id = h.formato_id
   where motor.gramos_texto(f.nombre) is not null
  union all
  select t.terminada_en, 'cajas', x.producto_id, x.formato_id, null, -e.cantidad_hecha, 'salida', e.id
    from public.tareas t
    join public.tarea_elementos e on e.tarea_id = t.id
    cross join lateral motor.producto_hoja(e.producto, e.formato) x
   where t.estado = 'hecha' and t.terminada_en > p_desde and e.cantidad_hecha > 0
     and x.producto_id is not null and x.formato_id is not null
     and ((t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes') and e.tipo = 'caja_bolsa')
          or (t.clave like 'pedido_nacex%' and e.tipo = 'referencia_produccion'))
$$;

-- El stock esperado de cada línea del almacén a p_ahora: lo último contado + lo movido después (hasta p_ahora). Sin
-- recuento todavía, contado y esperado son null. movida: si se ha movido algo desde su último recuento (sin límite).
create or replace function motor.stock_almacen_esperado(p_ahora timestamptz)
returns table (tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, contado numeric,
               contado_en timestamptz, movimientos numeric, esperado numeric, movida boolean)
language sql stable set search_path = '' as $$
  with l as (
    select 'cajas'::text as tipo, x.producto_id, x.formato_id, null::uuid as materia_prima_id from motor.lineas_almacen_cajas() x
    union all
    select x.tipo, x.producto_id, null::uuid, x.materia_prima_id from motor.lineas_almacen_gramos() x),
  c as (select * from motor.stock_almacen_contado()),
  m as (select * from motor.movimientos_stock_almacen((select coalesce(min(c.contado_en), 'infinity') from c)))
  select l.tipo, l.producto_id, l.formato_id, l.materia_prima_id, c.cantidad, c.contado_en,
         case when c.contado_en is not null then coalesce(s.suma, 0) end,
         c.cantidad + coalesce(s.suma, 0),
         c.contado_en is null or s.movida
    from l
    left join c on c.tipo = l.tipo and c.producto_id is not distinct from l.producto_id
               and c.formato_id is not distinct from l.formato_id and c.materia_prima_id is not distinct from l.materia_prima_id
    left join lateral (
      select sum(m.cantidad) filter (where m.en <= p_ahora) as suma, count(*) > 0 as movida
        from m
       where m.en > c.contado_en and m.tipo = l.tipo and m.producto_id is not distinct from l.producto_id
         and m.formato_id is not distinct from l.formato_id and m.materia_prima_id is not distinct from l.materia_prima_id) s
      on c.contado_en is not null
$$;

-- ---------------------------------------------------------------------------
-- 5. Recuento de lo movido y segunda vuelta
-- ---------------------------------------------------------------------------
-- ¿Esta tarea de recuento cuenta todo? El día y las tareas de recuento_almacen_completo (el viernes a las 12:45).
create or replace function motor.recuento_almacen_completo(p_tarea uuid)
returns boolean language sql stable set search_path = '' as $$
  select coalesce((
    select extract(isodow from j.fecha)::int = (k.valor ->> 'dia_semana')::int
           and t.clave in (select jsonb_array_elements_text(k.valor -> 'tareas'))
      from public.tareas t
      join public.jornadas j on j.id = t.jornada_id
      cross join (select k.valor from public.configuracion k join public.centros_trabajo c on c.id = k.centro_id and c.tipo = 'almacen'
                   where k.clave = 'recuento_almacen_completo' limit 1) k
     where t.id = p_tarea), false)
$$;

-- Las líneas que cuenta una tarea de recuento: todas si es la de todo; si no, las que se han movido desde su último
-- recuento y las que no se han contado nunca.
create or replace function motor.lineas_recuento_tarea(p_tarea uuid)
returns table (tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid)
language sql stable set search_path = '' as $$
  select s.tipo, s.producto_id, s.formato_id, s.materia_prima_id
    from motor.stock_almacen_esperado('infinity') s
   where motor.recuento_almacen_completo(p_tarea) or s.movida
$$;

-- Las líneas que quedan por guardar en esa tarea (para «Quedan N sin hacer»).
create or replace function motor.lineas_recuento_almacen_pendientes(p_tarea uuid)
returns integer language sql stable set search_path = '' as $$
  select case when r.estado = 'cerrado' then 0
              when r.estado = 'gramos_segunda'
                then (select count(*)::int from public.recuento_almacen_lineas l where l.recuento_id = r.id and l.segunda_vuelta)
              when r.estado = 'gramos' then (select count(*)::int from motor.lineas_recuento_tarea(p_tarea) x where x.tipo <> 'cajas')
              when r.estado = 'cajas_segunda'
                then (select count(*)::int from public.recuento_almacen_lineas l where l.recuento_id = r.id and l.segunda_vuelta)
                     + (select count(*)::int from motor.lineas_recuento_tarea(p_tarea) x where x.tipo <> 'cajas')
              else (select count(*)::int from motor.lineas_recuento_tarea(p_tarea)) end
    from (select 1) x left join public.recuentos_almacen r on r.tarea_id = p_tarea
$$;

-- El recuento de una tarea para la pantalla del operario, sin ninguna cifra. estado: cajas (toca contar las cajas),
-- cajas_segunda (volver a contar las que no cuadran), gramos (toca lo que se pesa), gramos_segunda (volver a pesar lo
-- que no cuadra) o cerrado. cajas y gramos: lo que queda por contar ahora. completo: todo o solo lo movido.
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
      into v_cajas from motor.lineas_recuento_tarea(p_tarea) x where x.tipo = 'cajas';
  elsif r.estado = 'cajas_segunda' then
    select coalesce(jsonb_agg(jsonb_build_object('producto_id', l.producto_id, 'formato_id', l.formato_id)), '[]')
      into v_cajas from public.recuento_almacen_lineas l where l.recuento_id = r.id and l.tipo = 'cajas' and l.segunda_vuelta;
  end if;
  if r.id is null or r.estado in ('cajas_segunda', 'gramos') then
    select coalesce(jsonb_agg(jsonb_build_object('tipo', x.tipo, 'producto_id', x.producto_id,
                                                 'materia_prima_id', x.materia_prima_id)), '[]')
      into v_gramos from motor.lineas_recuento_tarea(p_tarea) x where x.tipo <> 'cajas';
  elsif r.estado = 'gramos_segunda' then
    select coalesce(jsonb_agg(jsonb_build_object('tipo', l.tipo, 'producto_id', l.producto_id,
                                                 'materia_prima_id', l.materia_prima_id)), '[]')
      into v_gramos from public.recuento_almacen_lineas l where l.recuento_id = r.id and l.tipo <> 'cajas' and l.segunda_vuelta;
  end if;
  return jsonb_build_object(
    'tarea_id', p_tarea,
    'estado', coalesce(r.estado, 'cajas'),
    -- T-0024 · parte A: todo (el viernes a las 12:45) o solo lo movido, y si toca volver a contar.
    'completo', coalesce(r.completo, motor.recuento_almacen_completo(p_tarea)),
    'segunda_vuelta', coalesce(r.estado in ('cajas_segunda', 'gramos_segunda'), false),
    'lineas_cajas', jsonb_array_length(v_cajas),
    'lineas_gramos', jsonb_array_length(v_gramos),
    'cajas', motor.grupos_almacen_cajas(v_cajas),
    'gramos', motor.grupos_almacen_gramos(v_gramos),
    'cajas_en', r.cajas_en,
    'gramos_en', r.gramos_en);
end;
$$;

-- Una parte del recuento. p_parte 'cajas': [{producto_id, formato_id, cajas}], todas las líneas de cajas que toca
-- contar. p_parte 'gramos' (después de las cajas): [{producto_id, gramos}] para el granel y [{materia_prima_id,
-- gramos}] para las materias primas. T-0024 · parte A: si alguna línea no cuadra con el esperado (cajas distintas;
-- gramos con más de un 5 % o más de 10 g de diferencia), se vuelve a mandar la misma parte solo con esas líneas (otro
-- id_cliente) y vale la segunda. Reintentar con el mismo id_cliente devuelve lo mismo sin guardar otra vez. Al guardar
-- lo último, la tarea queda hecha.
create or replace function motor.guardar_recuento_almacen_de(p_persona uuid, p_id_cliente uuid, p_tarea uuid, p_parte text,
                                                             p_lineas jsonb, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  t public.tareas;
  j public.jornadas;
  r public.recuentos_almacen;
  v_otro public.recuentos_almacen;
  v_segunda boolean;
  v_toca jsonb;
  v_conteo jsonb := '[]';
  v_faltan jsonb;
  x jsonb;
  v_producto uuid;
  v_materia uuid;
  v_n numeric;
  v_cajas integer;
  v_gramos integer;
  v_vuelta integer;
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
   where p_id_cliente in (k.cajas_id_cliente, k.cajas2_id_cliente, k.gramos_id_cliente, k.gramos2_id_cliente);
  if v_otro.id is not null then
    if v_otro.tarea_id <> t.id
       or (p_parte = 'cajas') is distinct from (p_id_cliente = v_otro.cajas_id_cliente
                                               or p_id_cliente is not distinct from v_otro.cajas2_id_cliente) then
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
  if p_parte = 'cajas' and r.estado in ('gramos', 'gramos_segunda') then
    return motor.error('ESTADO_NO_VALIDO', 'Las cajas ya están guardadas: ahora lo que se pesa.');
  end if;
  if p_parte = 'gramos' and r.id is null then
    return motor.error('ESTADO_NO_VALIDO', 'Primero las cajas: guárdalas y después lo que se pesa.');
  end if;
  if p_parte = 'gramos' and r.estado = 'cajas_segunda' then
    return motor.error('ESTADO_NO_VALIDO', 'Primero vuelve a contar las cajas que no cuadran.');
  end if;
  if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'El recuento tiene que ser una lista de líneas.');
  end if;
  select * into j from public.jornadas where id = t.jornada_id;
  v_segunda := r.estado in ('cajas_segunda', 'gramos_segunda');

  -- Lo que toca contar ahora: la primera vuelta, lo de la tarea (todo o lo movido); la segunda, lo que no cuadró.
  if coalesce(v_segunda, false) then
    select coalesce(jsonb_agg(jsonb_build_object('tipo', l.tipo, 'producto_id', l.producto_id, 'formato_id', l.formato_id,
                                                 'materia_prima_id', l.materia_prima_id)), '[]') into v_toca
      from public.recuento_almacen_lineas l
     where l.recuento_id = r.id and l.segunda_vuelta and (l.tipo = 'cajas') = (p_parte = 'cajas');
  else
    select coalesce(jsonb_agg(jsonb_build_object('tipo', x.tipo, 'producto_id', x.producto_id, 'formato_id', x.formato_id,
                                                 'materia_prima_id', x.materia_prima_id)), '[]') into v_toca
      from motor.lineas_recuento_tarea(t.id) x where (x.tipo = 'cajas') = (p_parte = 'cajas');
  end if;

  if p_parte = 'cajas' then
    -- Cada línea: producto, formato y cajas (número entero de 0 a 9999), sin repetir.
    for x in select * from jsonb_array_elements(p_lineas) loop
      v_n := case when jsonb_typeof(x) = 'object' and jsonb_typeof(x -> 'cajas') = 'number' then (x ->> 'cajas')::numeric end;
      if v_n is null or motor.catalogo_uuid(x -> 'producto_id') is null or motor.catalogo_uuid(x -> 'formato_id') is null
         or v_n <> trunc(v_n) or v_n not between 0 and 9999 then
        return motor.error('DATOS_NO_VALIDOS', 'Cada línea lleva el producto, el formato y las cajas contadas (de 0 a 9999).');
      end if;
      v_conteo := v_conteo || jsonb_build_object('tipo', 'cajas', 'producto_id', motor.catalogo_uuid(x -> 'producto_id'),
                                                 'formato_id', motor.catalogo_uuid(x -> 'formato_id'), 'cantidad', v_n::int);
    end loop;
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
                                                 'producto_id', v_producto, 'materia_prima_id', v_materia, 'cantidad', v_n);
    end loop;
  end if;
  if (select count(*) <> count(distinct (c ->> 'tipo', c ->> 'producto_id', c ->> 'formato_id', c ->> 'materia_prima_id'))
        from jsonb_array_elements(v_conteo) c) then
    return motor.error('DATOS_NO_VALIDOS', 'Hay líneas repetidas.');
  end if;
  select coalesce(jsonb_agg(e), '[]') into v_faltan
    from jsonb_array_elements(v_toca) e
   where not exists (select 1 from jsonb_array_elements(v_conteo) c
                      where c ->> 'tipo' = e ->> 'tipo' and (c ->> 'producto_id') is not distinct from (e ->> 'producto_id')
                        and (c ->> 'formato_id') is not distinct from (e ->> 'formato_id')
                        and (c ->> 'materia_prima_id') is not distinct from (e ->> 'materia_prima_id'));
  if jsonb_array_length(v_faltan) > 0 then
    v_faltan := case when p_parte = 'cajas' then motor.grupos_almacen_cajas(v_faltan) else motor.grupos_almacen_gramos(v_faltan) end;
    return motor.error('DATOS_NO_VALIDOS',
                       case when p_parte = 'cajas' then 'Faltan por contar: ' else 'Faltan por pesar: ' end
                       || (select string_agg(l ->> 'texto', ', ') from jsonb_array_elements(v_faltan) g, jsonb_array_elements(g -> 'lineas') l)
                       || '.', jsonb_build_object('faltan', v_faltan));
  end if;
  if exists (select 1 from jsonb_array_elements(v_conteo) c
              where not exists (select 1 from jsonb_array_elements(v_toca) e
                                 where c ->> 'tipo' = e ->> 'tipo' and (c ->> 'producto_id') is not distinct from (e ->> 'producto_id')
                                   and (c ->> 'formato_id') is not distinct from (e ->> 'formato_id')
                                   and (c ->> 'materia_prima_id') is not distinct from (e ->> 'materia_prima_id'))) then
    return motor.error('DATOS_NO_VALIDOS', 'Hay líneas que no están en el recuento: vuelve a abrirlo.');
  end if;

  if coalesce(v_segunda, false) then
    -- Segunda vuelta: vale lo de ahora; lo de la primera queda guardado.
    update public.recuento_almacen_lineas l
       set primera_vuelta = l.cantidad, cantidad = (c ->> 'cantidad')::numeric, contado_en = p_ahora, segunda_vuelta = false
      from jsonb_array_elements(v_conteo) c
     where l.recuento_id = r.id and l.segunda_vuelta and l.tipo = c ->> 'tipo'
       and l.producto_id is not distinct from (c ->> 'producto_id')::uuid
       and l.formato_id is not distinct from (c ->> 'formato_id')::uuid
       and l.materia_prima_id is not distinct from (c ->> 'materia_prima_id')::uuid;
    if p_parte = 'cajas' then
      update public.recuentos_almacen set estado = 'gramos', cajas2_id_cliente = p_id_cliente, cajas2_en = p_ahora
       where id = r.id returning * into r;
    else
      update public.recuentos_almacen set estado = 'cerrado', gramos2_id_cliente = p_id_cliente, gramos2_en = p_ahora
       where id = r.id returning * into r;
    end if;
  else
    if p_parte = 'cajas' then
      insert into public.recuentos_almacen (tarea_id, jornada_id, fecha, persona_id, estado, cajas_id_cliente, cajas_en, completo)
      values (t.id, j.id, j.fecha, p_persona, 'gramos', p_id_cliente, p_ahora, motor.recuento_almacen_completo(t.id))
      returning * into r;
    else
      update public.recuentos_almacen set estado = 'cerrado', gramos_id_cliente = p_id_cliente, gramos_en = p_ahora
       where id = r.id returning * into r;
    end if;
    -- Lo contado, con el esperado de ese momento; lo que no cuadra espera la segunda vuelta.
    insert into public.recuento_almacen_lineas (recuento_id, tipo, producto_id, formato_id, materia_prima_id, cantidad,
                                                contado_en, esperado, segunda_vuelta)
    select r.id, c ->> 'tipo', (c ->> 'producto_id')::uuid, (c ->> 'formato_id')::uuid, (c ->> 'materia_prima_id')::uuid,
           (c ->> 'cantidad')::numeric, p_ahora, s.esperado,
           coalesce(case when c ->> 'tipo' = 'cajas' then (c ->> 'cantidad')::numeric <> s.esperado
                         else abs((c ->> 'cantidad')::numeric - s.esperado) > 10
                              or abs((c ->> 'cantidad')::numeric - s.esperado) > 0.05 * abs(s.esperado) end, false)
      from jsonb_array_elements(v_conteo) c
      left join motor.stock_almacen_esperado(p_ahora) s
        on s.tipo = c ->> 'tipo' and s.producto_id is not distinct from (c ->> 'producto_id')::uuid
       and s.formato_id is not distinct from (c ->> 'formato_id')::uuid
       and s.materia_prima_id is not distinct from (c ->> 'materia_prima_id')::uuid;
    select count(*) into v_vuelta from public.recuento_almacen_lineas l where l.recuento_id = r.id and l.segunda_vuelta;
    if v_vuelta > 0 then
      update public.recuentos_almacen set estado = case when p_parte = 'cajas' then 'cajas_segunda' else 'gramos_segunda' end
       where id = r.id returning * into r;
    end if;
  end if;
  perform motor.registrar('recuento_almacen_guardado', p_persona, j.id, t.id,
    jsonb_build_object('parte', p_parte, 'lineas', jsonb_array_length(v_conteo), 'a_las', p_ahora,
                       'vuelta', case when coalesce(v_segunda, false) then 2 else 1 end,
                       'no_cuadran', case when not coalesce(v_segunda, false) then v_vuelta end));
  if r.estado <> 'cerrado' then
    -- Sin nada que pesar después de las cajas, ya está todo.
    if r.estado = 'gramos' and not exists (select 1 from motor.lineas_recuento_tarea(t.id) x where x.tipo <> 'cajas') then
      update public.recuentos_almacen set estado = 'cerrado', gramos_en = p_ahora where id = r.id returning * into r;
    else
      return jsonb_build_object('recuento', motor.recuento_almacen_json(t.id), 'ya_guardado', false,
                                'tarea', motor.tarea_json(t.id), 'tarea_activa', motor.tarea_activa_de(p_persona, p_ahora));
    end if;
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
-- 6. Entradas
-- ---------------------------------------------------------------------------
-- Qué se puede añadir: el granel de los productos que se pesan (con con_materias_primas si se fabrica), las unidades
-- de lo que se vende por unidad (formatos sin gramos) y las materias primas activas.
create or replace function motor.opciones_entrada_almacen_de()
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'granel', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', p.id, 'texto', p.nombre, 'categoria', c.nombre,
                                          'con_materias_primas', c.se_fabrica_con_materias_primas)
                       order by c.orden, c.nombre, p.orden, p.nombre)
        from public.catalogo_productos p join public.catalogo_categorias c on c.id = p.categoria_id
       where p.se_pesa_granel and p.estado in ('venta', 'regalo')), '[]'::jsonb),
    'unidades', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', x.producto_id, 'formato_id', x.formato_id,
                                          'texto', p.nombre || ' ' || f.nombre, 'categoria', c.nombre)
                       order by c.orden, c.nombre, p.orden, p.nombre, f.orden)
        from motor.lineas_almacen_cajas() x
        join public.catalogo_productos p on p.id = x.producto_id
        join public.catalogo_formatos f on f.id = x.formato_id
        join public.catalogo_categorias c on c.id = p.categoria_id
       where motor.gramos_texto(f.nombre) is null), '[]'::jsonb),
    'materias_primas', coalesce((
      select jsonb_agg(jsonb_build_object('materia_prima_id', m.id, 'texto', m.nombre) order by m.orden, m.nombre)
        from public.materias_primas m where m.activa), '[]'::jsonb))
$$;

create or replace function motor.entrada_almacen_json(p_id uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', e.id, 'tipo', e.tipo, 'producto_id', e.producto_id, 'formato_id', e.formato_id,
    'materia_prima_id', e.materia_prima_id,
    'texto', motor.lineas_texto(case when e.tipo = 'unidades' then 'cajas' else e.tipo end, e.producto_id, e.formato_id,
                                e.materia_prima_id),
    'cantidad', e.cantidad, 'registrada_en', e.registrada_en,
    'materias_primas', coalesce((
      select jsonb_agg(jsonb_build_object('materia_prima_id', c.materia_prima_id, 'texto', m.nombre, 'gramos', c.gramos)
                       order by m.orden, m.nombre)
        from public.entrada_almacen_consumos c join public.materias_primas m on m.id = c.materia_prima_id
       where c.entrada_id = e.id), '[]'::jsonb))
    from public.entradas_almacen e where e.id = p_id
$$;

-- Añadir una entrada. p_tipo 'granel' (p_producto, gramos; si se fabrica, p_materias_primas [{materia_prima_id,
-- gramos}] con lo usado: las que no se han usado, con 0 o sin mandar), 'unidades' (p_producto y p_formato, unidades) o
-- 'materia_prima' (p_materia_prima, gramos). Reintentar con el mismo id_cliente devuelve lo mismo sin guardar otra vez.
create or replace function motor.anadir_entrada_almacen_de(
  p_persona uuid, p_id_cliente uuid, p_tipo text, p_producto uuid, p_formato uuid, p_materia_prima uuid,
  p_cantidad numeric, p_materias_primas jsonb, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  e public.entradas_almacen;
  p public.catalogo_productos;
  c public.catalogo_categorias;
  v_consumo jsonb := '[]';
  x jsonb;
  v_mp uuid;
  v_g numeric;
begin
  if not motor.stock_almacen_activo() then
    return motor.error_stock_app_inactivo();
  end if;
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el id_cliente de la entrada.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('entrada_almacen:' || p_id_cliente, 0));
  select * into e from public.entradas_almacen where id_cliente = p_id_cliente;
  if e.id is not null then
    return jsonb_build_object('entrada', motor.entrada_almacen_json(e.id), 'ya_guardada', true);
  end if;
  if p_tipo is null or p_tipo not in ('granel', 'unidades', 'materia_prima') then
    return motor.error('DATOS_NO_VALIDOS', 'La entrada es de «granel», «unidades» o «materia_prima».');
  end if;
  if p_tipo = 'materia_prima' then
    if p_producto is not null or p_formato is not null
       or not exists (select 1 from public.materias_primas m where m.id = p_materia_prima and m.activa) then
      return motor.error('DATOS_NO_VALIDOS', 'Elige una materia prima de la lista.');
    end if;
  else
    select * into p from public.catalogo_productos where id = p_producto and estado in ('venta', 'regalo');
    select * into c from public.catalogo_categorias where id = p.categoria_id;
    if p.id is null or p_materia_prima is not null
       or (p_tipo = 'granel' and (not p.se_pesa_granel or p_formato is not null))
       or (p_tipo = 'unidades' and not exists (
             select 1 from motor.lineas_almacen_cajas() l join public.catalogo_formatos f on f.id = l.formato_id
              where l.producto_id = p.id and l.formato_id = p_formato and motor.gramos_texto(f.nombre) is null)) then
      return motor.error('DATOS_NO_VALIDOS',
        case when p_tipo = 'granel' then 'Elige un producto que se pese a granel.'
             else 'Elige un producto que se venda por unidad.' end);
    end if;
  end if;
  if p_cantidad is null or p_cantidad <= 0 or p_cantidad > 99999999
     or (p_tipo = 'unidades' and (p_cantidad <> trunc(p_cantidad) or p_cantidad > 9999))
     or p_cantidad <> round(p_cantidad, 2) then
    return motor.error('DATOS_NO_VALIDOS',
      case when p_tipo = 'unidades' then 'Las unidades van de 1 a 9999.'
           else 'Los gramos tienen que ser más de 0, con dos decimales como mucho.' end);
  end if;

  -- El hash se fabrica: cuánto se ha usado de cada materia prima.
  if p_tipo = 'granel' and c.se_fabrica_con_materias_primas then
    if p_materias_primas is null or jsonb_typeof(p_materias_primas) <> 'array' then
      return motor.error('DATOS_NO_VALIDOS', 'Di cuánto has usado de cada materia prima.');
    end if;
    for x in select * from jsonb_array_elements(p_materias_primas) loop
      v_mp := case when jsonb_typeof(x) = 'object' then motor.catalogo_uuid(x -> 'materia_prima_id') end;
      v_g := case when jsonb_typeof(x) = 'object' then motor.catalogo_numero(x -> 'gramos') end;
      if v_mp is null or v_g is null or v_g < 0 or v_g > 99999999 or v_g <> round(v_g, 2)
         or not exists (select 1 from public.materias_primas m where m.id = v_mp and m.activa) then
        return motor.error('DATOS_NO_VALIDOS',
          'Cada materia prima usada lleva su nombre de la lista y los gramos (0 si no la has usado).');
      end if;
      if v_g > 0 then
        v_consumo := v_consumo || jsonb_build_object('materia_prima_id', v_mp, 'gramos', v_g);
      end if;
    end loop;
    if (select count(*) <> count(distinct m ->> 'materia_prima_id') from jsonb_array_elements(p_materias_primas) m) then
      return motor.error('DATOS_NO_VALIDOS', 'Hay materias primas repetidas.');
    end if;
    if jsonb_array_length(v_consumo) = 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Di cuánto has usado de cada materia prima.');
    end if;
  elsif p_materias_primas is not null and jsonb_typeof(p_materias_primas) = 'array'
        and exists (select 1 from jsonb_array_elements(p_materias_primas) m
                     where coalesce(motor.catalogo_numero(m -> 'gramos'), 1) <> 0) then
    return motor.error('DATOS_NO_VALIDOS', 'Esta entrada no lleva materias primas.');
  end if;

  insert into public.entradas_almacen (id_cliente, tipo, producto_id, formato_id, materia_prima_id, cantidad, persona_id,
                                       jornada_id, registrada_en)
  values (p_id_cliente, p_tipo, p_producto, p_formato, p_materia_prima, p_cantidad, p_persona,
          (select j.id from public.jornadas j where j.persona_id = p_persona and j.fecha = motor.fecha_local(p_ahora)),
          p_ahora)
  returning * into e;
  insert into public.entrada_almacen_consumos (entrada_id, materia_prima_id, gramos)
  select e.id, (m ->> 'materia_prima_id')::uuid, (m ->> 'gramos')::numeric from jsonb_array_elements(v_consumo) m;
  perform motor.registrar('entrada_almacen', p_persona, e.jornada_id, null,
    jsonb_build_object('entrada', e.id, 'tipo', e.tipo, 'producto', e.producto_id, 'formato', e.formato_id,
                       'materia_prima', e.materia_prima_id, 'cantidad', e.cantidad, 'materias_primas', v_consumo));
  return jsonb_build_object('entrada', motor.entrada_almacen_json(e.id), 'ya_guardada', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Producción por categoría: qué variedades
-- ---------------------------------------------------------------------------
-- Las variedades que se pueden usar en unas cajas de categoría: los productos a la venta de esa categoría con ese
-- formato. Sin cifras (con_granel: si según la app le queda granel; null si no se sabe).
create or replace function motor.variedades_elemento_de(p_persona uuid, p_elemento uuid, p_ahora timestamptz)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  e public.tarea_elementos;
  x record;
begin
  if not motor.stock_almacen_activo() then
    return motor.error_stock_app_inactivo();
  end if;
  select el.* into e from public.tarea_elementos el join public.tareas t on t.id = el.tarea_id
    join public.jornadas j on j.id = t.jornada_id
   where el.id = p_elemento and j.persona_id = p_persona and el.tipo = 'referencia_produccion';
  if e.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa referencia no existe.');
  end if;
  select * into x from motor.producto_hoja(e.producto, e.formato);
  if x.producto_id is not null or x.categoria_id is null or x.formato_id is null then
    return motor.error('DATOS_NO_VALIDOS', 'Estas cajas son de un producto: no hay que elegir variedades.');
  end if;
  return jsonb_build_object(
    'elemento_id', e.id, 'categoria_id', x.categoria_id, 'formato_id', x.formato_id,
    'categoria', (select c.nombre from public.catalogo_categorias c where c.id = x.categoria_id),
    'formato', (select f.nombre from public.catalogo_formatos f where f.id = x.formato_id),
    'cajas', greatest(e.cantidad, e.cantidad_hecha),
    'variedades', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', p.id, 'texto', p.nombre,
                                          'con_granel', (select s.esperado > 0 from motor.stock_almacen_esperado(p_ahora) s
                                                          where s.tipo = 'granel' and s.producto_id = p.id),
                                          'cajas', (select v.cajas from public.produccion_variedades v
                                                     where v.elemento_id = e.id and v.producto_id = p.id))
                       order by p.orden, p.nombre)
        from public.catalogo_productos p
        join public.catalogo_producto_formatos pf on pf.producto_id = p.id and pf.formato_id = x.formato_id and pf.activo
       where p.categoria_id = x.categoria_id and p.estado = 'venta'), '[]'::jsonb));
end;
$$;

-- Terminar unas cajas de categoría diciendo cuántas de cada variedad ([{producto_id, cajas}], que suman las cajas).
create or replace function motor.terminar_elemento_con_variedades_de(p_persona uuid, p_elemento uuid, p_variedades jsonb,
                                                                     p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_info jsonb;
  e public.tarea_elementos;
  v_lista jsonb := '[]';
  x jsonb;
  v_p uuid;
  v_n numeric;
  v_fin jsonb;
begin
  v_info := motor.variedades_elemento_de(p_persona, p_elemento, p_ahora);
  if v_info ? 'error' then return v_info; end if;
  select * into e from public.tarea_elementos where id = p_elemento for update;
  if e.estado = 'hecho' then
    return motor.terminar_elemento_de(p_persona, p_elemento, p_ahora);  -- repetición: nada cambia
  end if;
  if p_variedades is null or jsonb_typeof(p_variedades) <> 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'Di qué variedades has usado y cuántas cajas de cada una.');
  end if;
  for x in select * from jsonb_array_elements(p_variedades) loop
    v_p := case when jsonb_typeof(x) = 'object' then motor.catalogo_uuid(x -> 'producto_id') end;
    v_n := case when jsonb_typeof(x) = 'object' then motor.catalogo_numero(x -> 'cajas') end;
    if v_p is null or v_n is null or v_n <> trunc(v_n) or v_n < 0 or v_n > 9999
       or not exists (select 1 from jsonb_array_elements(v_info -> 'variedades') d where (d ->> 'producto_id')::uuid = v_p) then
      return motor.error('DATOS_NO_VALIDOS', 'Cada variedad lleva un producto de la lista y sus cajas.');
    end if;
    if v_n > 0 then
      v_lista := v_lista || jsonb_build_object('producto_id', v_p, 'cajas', v_n::int);
    end if;
  end loop;
  if (select count(*) <> count(distinct d ->> 'producto_id') from jsonb_array_elements(p_variedades) d) then
    return motor.error('DATOS_NO_VALIDOS', 'Hay variedades repetidas.');
  end if;
  if (select coalesce(sum((d ->> 'cajas')::int), 0) from jsonb_array_elements(v_lista) d) <> (v_info ->> 'cajas')::int then
    return motor.error('DATOS_NO_VALIDOS', 'Las cajas de las variedades tienen que sumar ' || (v_info ->> 'cajas') || '.',
                       jsonb_build_object('cajas', (v_info ->> 'cajas')::int));
  end if;
  delete from public.produccion_variedades where elemento_id = e.id;
  insert into public.produccion_variedades (elemento_id, producto_id, cajas)
  select e.id, (d ->> 'producto_id')::uuid, (d ->> 'cajas')::int from jsonb_array_elements(v_lista) d;
  v_fin := motor.terminar_elemento_de(p_persona, p_elemento, p_ahora);
  if v_fin ? 'error' then
    delete from public.produccion_variedades where elemento_id = e.id;
    return v_fin;
  end if;
  perform motor.registrar('variedades_producidas', p_persona, null, e.tarea_id,
                          jsonb_build_object('elemento', e.id, 'variedades', v_lista));
  return v_fin;
end;
$$;

-- Terminar una referencia: con el ajuste en true, unas cajas de categoría piden las variedades.
create or replace function motor.terminar_elemento_de(p_persona uuid, p_elemento uuid, p_ahora timestamptz)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  e public.tarea_elementos;
  v_error jsonb;
  v_otro uuid;
begin
  v_error := motor.comprobar_elemento(p_persona, p_elemento, p_ahora);
  if v_error is not null then
    -- Repetir sobre algo ya hecho no es un error.
    if exists (select 1 from public.tarea_elementos where id = p_elemento and estado = 'hecho') then
      return motor.respuesta_elemento(p_persona, p_elemento, p_ahora);
    end if;
    return v_error;
  end if;
  select * into e from public.tarea_elementos where id = p_elemento;
  if e.tipo <> 'referencia_produccion' then
    return motor.error('DATOS_NO_VALIDOS', 'En las bolsas se marca cada caja.');
  end if;
  if e.estado = 'hecho' then
    return motor.respuesta_elemento(p_persona, p_elemento, p_ahora);
  end if;
  if e.estado = 'pendiente' then
    select id into v_otro from public.tarea_elementos
     where tarea_id = e.tarea_id and tipo = 'referencia_produccion' and estado = 'en_curso';
    if v_otro is not null then
      return motor.error('OTRO_ELEMENTO_EN_CURSO', 'Termina primero la referencia que tienes empezada.',
                         jsonb_build_object('elemento_en_curso', v_otro));
    end if;
  end if;
  -- T-0024 · parte A: con el stock en la app, las cajas de una categoría se terminan diciendo qué variedades.
  if motor.stock_almacen_activo()
     and not exists (select 1 from public.produccion_variedades v where v.elemento_id = e.id)
     and exists (select 1 from motor.producto_hoja(e.producto, e.formato) x
                  where x.producto_id is null and x.categoria_id is not null) then
    return motor.error('VARIEDADES_NECESARIAS', 'Di qué variedades has usado para terminar estas cajas.',
                       jsonb_build_object('elemento_id', e.id));
  end if;

  v_error := motor.asegurar_en_curso(p_persona, e.tarea_id, p_ahora);
  if v_error is not null then return v_error; end if;

  update public.tarea_elementos
     set estado = 'hecho', cantidad_hecha = greatest(cantidad, cantidad_hecha),
         iniciado_en = coalesce(iniciado_en, p_ahora), terminado_en = p_ahora
   where id = p_elemento;
  perform motor.registrar('elemento_terminado', p_persona, null, e.tarea_id,
                          jsonb_build_object('elemento', p_elemento, 'producto', e.producto,
                                             'formato', e.formato, 'cajas', e.cantidad));
  perform motor.tras_elemento(p_persona, e.tarea_id, true, p_ahora);
  return motor.respuesta_elemento(p_persona, p_elemento, p_ahora);
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Administración: stock, merma y nombres de la hoja
-- ---------------------------------------------------------------------------
-- El stock del almacén según la app: por cada línea, el esperado, lo último contado (y cuándo) y lo movido después.
create or replace function motor.stock_almacen_de(p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  with s as (
    select s.*, motor.lineas_texto(s.tipo, s.producto_id, s.formato_id, s.materia_prima_id) as texto,
           coalesce(c.nombre, 'Materias primas') as categoria, coalesce(c.orden, 1000000) as corden,
           coalesce(p.orden, m.orden) as orden, f.orden as forden
      from motor.stock_almacen_esperado(p_ahora) s
      left join public.catalogo_productos p on p.id = s.producto_id
      left join public.catalogo_categorias c on c.id = p.categoria_id
      left join public.catalogo_formatos f on f.id = s.formato_id
      left join public.materias_primas m on m.id = s.materia_prima_id),
  g as (
    select (s.tipo = 'cajas') as cajas, s.categoria, s.corden,
           jsonb_agg(jsonb_build_object('tipo', s.tipo, 'producto_id', s.producto_id, 'formato_id', s.formato_id,
                                        'materia_prima_id', s.materia_prima_id, 'texto', s.texto,
                                        'esperado', s.esperado, 'contado', s.contado, 'contado_en', s.contado_en,
                                        'movimientos', s.movimientos)
                     order by s.orden, s.texto, s.forden) as lineas
      from s group by 1, 2, 3)
  select jsonb_build_object(
    'a_las', p_ahora,
    'cajas', coalesce((select jsonb_agg(jsonb_build_object('categoria', g.categoria, 'lineas', g.lineas)
                                        order by g.corden, g.categoria) from g where g.cajas), '[]'::jsonb),
    'gramos', coalesce((select jsonb_agg(jsonb_build_object('categoria', g.categoria, 'lineas', g.lineas)
                                         order by g.corden, g.categoria) from g where not g.cajas), '[]'::jsonb),
    'sin_recuento', (select count(*) from s where s.contado_en is null))
$$;

-- La merma entre dos fechas: cada línea contada con esperado que no cuadra (lo contado − lo esperado), por fecha.
create or replace function motor.merma_almacen_de(p_desde date, p_hasta date)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('desde', p_desde, 'hasta', p_hasta, 'lineas', coalesce((
    select jsonb_agg(jsonb_build_object(
             'fecha', r.fecha, 'recuento_id', r.id, 'tipo', l.tipo, 'producto_id', l.producto_id,
             'formato_id', l.formato_id, 'materia_prima_id', l.materia_prima_id,
             'texto', motor.lineas_texto(l.tipo, l.producto_id, l.formato_id, l.materia_prima_id),
             'esperado', l.esperado, 'contado', l.cantidad, 'primera_vuelta', l.primera_vuelta,
             'diferencia', l.cantidad - l.esperado, 'contado_en', l.contado_en)
           order by r.fecha, l.contado_en, l.tipo, motor.lineas_texto(l.tipo, l.producto_id, l.formato_id, l.materia_prima_id))
      from public.recuento_almacen_lineas l join public.recuentos_almacen r on r.id = l.recuento_id
     where r.fecha between p_desde and p_hasta and l.esperado is not null and l.cantidad <> l.esperado
       and not l.segunda_vuelta), '[]'::jsonb))
$$;

-- Los nombres de la hoja: los guardados y los de las listas de los últimos 30 días que no se encuentran en el catálogo.
create or replace function motor.nombres_hoja_de(p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'nombres', coalesce((
      select jsonb_agg(jsonb_build_object('texto', n.texto, 'producto_id', n.producto_id, 'categoria_id', n.categoria_id,
                                          'producto', p.nombre, 'categoria', c.nombre) order by n.texto)
        from public.nombres_hoja n
        left join public.catalogo_productos p on p.id = n.producto_id
        left join public.catalogo_categorias c on c.id = n.categoria_id), '[]'::jsonb),
    'sin_catalogo', coalesce((
      select jsonb_agg(d.producto order by d.producto)
        from (select distinct e.producto
                from public.tarea_elementos e
                join public.tareas t on t.id = e.tarea_id
                join public.jornadas j on j.id = t.jornada_id
               where e.tipo in ('referencia_produccion', 'caja_bolsa') and j.fecha >= motor.fecha_local(p_ahora) - 30
                 and not exists (select 1 from motor.producto_hoja(e.producto, e.formato) x
                                  where x.producto_id is not null or x.categoria_id is not null)) d), '[]'::jsonb))
$$;

-- Guardar a qué producto (o categoría) corresponde un nombre de la hoja; sin ninguno de los dos, se quita.
create or replace function motor.guardar_nombre_hoja_de(p_persona uuid, p_texto text, p_producto uuid, p_categoria uuid,
                                                        p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_texto text := motor.catalogo_nombre(p_texto);
begin
  if v_texto is null then
    return motor.error('DATOS_NO_VALIDOS', 'Escribe el nombre como aparece en la hoja.');
  end if;
  if p_producto is not null and p_categoria is not null then
    return motor.error('DATOS_NO_VALIDOS', 'Elige un producto o una categoría, no los dos.');
  end if;
  if (p_producto is not null and not exists (select 1 from public.catalogo_productos where id = p_producto))
     or (p_categoria is not null and not exists (select 1 from public.catalogo_categorias where id = p_categoria)) then
    return motor.error('NO_ENCONTRADO', 'Ese producto o esa categoría no está en el catálogo.');
  end if;
  if p_producto is null and p_categoria is null then
    delete from public.nombres_hoja where clave = motor.catalogo_clave(v_texto);
  else
    insert into public.nombres_hoja (clave, texto, producto_id, categoria_id, actualizado_en, actualizado_por)
    values (motor.catalogo_clave(v_texto), v_texto, p_producto, p_categoria, p_ahora, p_persona)
    on conflict (clave) do update
      set texto = excluded.texto, producto_id = excluded.producto_id, categoria_id = excluded.categoria_id,
          actualizado_en = excluded.actualizado_en, actualizado_por = excluded.actualizado_por;
  end if;
  perform motor.registrar('nombre_hoja_guardado', p_persona, null, null,
    jsonb_build_object('texto', v_texto, 'producto', p_producto, 'categoria', p_categoria));
  return motor.nombres_hoja_de(p_ahora);
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. +35 %: los datos de la app
-- ---------------------------------------------------------------------------
-- Lo que necesita el +35 % (R3) cuando el stock está en la app, por producto y formato que se produce (con gramos):
-- consumo = la media semanal de cajas que han salido de todas las tiendas en las 4 semanas antes de hoy (ventas
-- sueltas, cajas de packs, regalos y Glovo, también las entregas de lo pendiente; sin las ventas anuladas); cajas = las
-- del almacén (esperado; null sin recuento). Las categorías que se producen por categoría van juntas (por formato), con
-- sus variedades y su granel. granel: el esperado de cada producto que se pesa.
create or replace function motor.datos_stock_app(p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  with dias as (select motor.fecha_local(p_ahora) - 28 as desde, motor.fecha_local(p_ahora) - 1 as hasta),
  salido as (
    select m.producto_id, m.formato_id, sum(-m.cantidad) as cajas
      from public.movimientos_stock_tienda m cross join dias d
     where m.fecha between d.desde and d.hasta and m.motivo in ('venta', 'regalo', 'entrega')
       and not exists (select 1 from public.ventas v where v.id = m.venta_id and v.estado = 'anulada')
     group by 1, 2),
  s as (select * from motor.stock_almacen_esperado(p_ahora)),
  l as (
    select p.id as producto_id, p.nombre as producto, p.orden as porden, c.id as categoria_id, c.nombre as categoria,
           c.orden as corden, c.se_produce_por_categoria as por_categoria, f.id as formato_id, f.nombre as formato,
           f.orden as forden, coalesce(o.cajas, 0) / 4.0 as consumo, s.esperado as cajas
      from motor.lineas_almacen_cajas() x
      join public.catalogo_productos p on p.id = x.producto_id
      join public.catalogo_categorias c on c.id = p.categoria_id
      join public.catalogo_formatos f on f.id = x.formato_id
      left join salido o on o.producto_id = x.producto_id and o.formato_id = x.formato_id
      left join s on s.tipo = 'cajas' and s.producto_id = x.producto_id and s.formato_id = x.formato_id
     where motor.gramos_texto(f.nombre) is not null),
  g as (
    select s.producto_id, p.nombre as producto, p.categoria_id, s.esperado as gramos
      from s join public.catalogo_productos p on p.id = s.producto_id where s.tipo = 'granel'),
  lineas as (
    select l.producto_id, l.producto, l.categoria_id, l.categoria, false as por_categoria, l.formato_id, l.formato,
           round(l.consumo, 2) as consumo, l.cajas, null::jsonb as variedades, l.corden, l.porden, l.forden
      from l where not l.por_categoria
    union all
    select null, l.categoria, l.categoria_id, l.categoria, true, l.formato_id, l.formato, round(sum(l.consumo), 2),
           case when bool_and(l.cajas is not null) then sum(l.cajas) end,
           jsonb_agg(jsonb_build_object('producto_id', l.producto_id, 'producto', l.producto,
                                        'granel', (select g.gramos from g where g.producto_id = l.producto_id))
                     order by l.porden, l.producto) filter (where (select p.estado from public.catalogo_productos p where p.id = l.producto_id) = 'venta'),
           l.corden, -1, l.forden
      from l where l.por_categoria group by l.categoria_id, l.categoria, l.formato_id, l.formato, l.corden, l.forden)
  select jsonb_build_object(
    'desde', (select desde from dias), 'hasta', (select hasta from dias), 'semanas', 4,
    'lineas', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', x.producto_id, 'producto', x.producto, 'categoria_id', x.categoria_id,
                                          'categoria', x.categoria, 'por_categoria', x.por_categoria,
                                          'formato_id', x.formato_id, 'formato', x.formato, 'consumo', x.consumo,
                                          'cajas', x.cajas)
                       || case when x.por_categoria then jsonb_build_object('variedades', coalesce(x.variedades, '[]'))
                               else '{}'::jsonb end
                       order by x.corden, x.categoria, x.porden, x.producto, x.forden)
        from lineas x), '[]'::jsonb),
    'granel', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', g.producto_id, 'producto', g.producto, 'gramos', g.gramos)
                       order by g.producto)
        from g), '[]'::jsonb))
$$;

-- ---------------------------------------------------------------------------
-- 10. Funciones para las pantallas
-- ---------------------------------------------------------------------------
-- Operario y Administración
create or replace function motor.api_opciones_entrada_almacen()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual();
begin
  if v_error is not null then return v_error; end if;
  if not motor.stock_almacen_activo() then return motor.error_stock_app_inactivo(); end if;
  return motor.opciones_entrada_almacen_de();
end; $$;

create or replace function motor.api_anadir_entrada_almacen(p_id_cliente uuid, p_tipo text, p_producto uuid, p_formato uuid,
                                                            p_materia_prima uuid, p_cantidad numeric, p_materias_primas jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual();
begin
  if v_error is not null then return v_error; end if;
  return motor.anadir_entrada_almacen_de(auth.uid(), p_id_cliente, p_tipo, p_producto, p_formato, p_materia_prima,
                                         p_cantidad, p_materias_primas, now());
end; $$;

-- Operario
create or replace function motor.api_variedades_elemento(p_elemento uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('operario');
begin
  if v_error is not null then return v_error; end if;
  return motor.variedades_elemento_de(auth.uid(), p_elemento, now());
end; $$;

create or replace function motor.api_terminar_elemento_con_variedades(p_elemento uuid, p_variedades jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('operario');
begin
  if v_error is not null then return v_error; end if;
  return motor.terminar_elemento_con_variedades_de(auth.uid(), p_elemento, p_variedades, now());
end; $$;

-- Administración
create or replace function motor.api_stock_almacen()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  if not motor.stock_almacen_activo() then return motor.error_stock_app_inactivo(); end if;
  return motor.stock_almacen_de(now());
end; $$;

create or replace function motor.api_merma_almacen(p_desde date, p_hasta date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  if not motor.stock_almacen_activo() then return motor.error_stock_app_inactivo(); end if;
  if p_desde is null or p_hasta is null or p_desde > p_hasta or p_hasta - p_desde > 366 then
    return motor.error('DATOS_NO_VALIDOS', 'Elige las fechas: desde y hasta (un año como mucho).');
  end if;
  return motor.merma_almacen_de(p_desde, p_hasta);
end; $$;

create or replace function motor.api_nombres_hoja()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.nombres_hoja_de(now());
end; $$;

create or replace function motor.api_guardar_nombre_hoja(p_texto text, p_producto uuid, p_categoria uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_nombre_hoja_de(auth.uid(), p_texto, p_producto, p_categoria, now());
end; $$;

create or replace function public.opciones_entrada_almacen()
returns jsonb language sql set search_path = '' as $$ select motor.api_opciones_entrada_almacen() $$;
create or replace function public.anadir_entrada_almacen(
  id_cliente uuid, tipo text, producto_id uuid default null, formato_id uuid default null,
  materia_prima_id uuid default null, cantidad numeric default null, materias_primas jsonb default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_anadir_entrada_almacen(id_cliente, tipo, producto_id, formato_id, materia_prima_id, cantidad,
                                          materias_primas) $$;
create or replace function public.variedades_elemento(elemento_id uuid)
returns jsonb language sql set search_path = '' as $$ select motor.api_variedades_elemento(elemento_id) $$;
create or replace function public.terminar_elemento_con_variedades(elemento_id uuid, variedades jsonb)
returns jsonb language sql set search_path = '' as $$
  select motor.api_terminar_elemento_con_variedades(elemento_id, variedades) $$;
create or replace function public.stock_almacen()
returns jsonb language sql set search_path = '' as $$ select motor.api_stock_almacen() $$;
create or replace function public.merma_almacen(desde date, hasta date)
returns jsonb language sql set search_path = '' as $$ select motor.api_merma_almacen(desde, hasta) $$;
create or replace function public.nombres_hoja()
returns jsonb language sql set search_path = '' as $$ select motor.api_nombres_hoja() $$;
create or replace function public.guardar_nombre_hoja(texto text, producto_id uuid default null, categoria_id uuid default null)
returns jsonb language sql set search_path = '' as $$ select motor.api_guardar_nombre_hoja(texto, producto_id, categoria_id) $$;

revoke execute on all functions in schema motor from public;
grant execute on function
  motor.api_opciones_entrada_almacen(), motor.api_anadir_entrada_almacen(uuid, text, uuid, uuid, uuid, numeric, jsonb),
  motor.api_variedades_elemento(uuid), motor.api_terminar_elemento_con_variedades(uuid, jsonb),
  motor.api_stock_almacen(), motor.api_merma_almacen(date, date), motor.api_nombres_hoja(),
  motor.api_guardar_nombre_hoja(text, uuid, uuid)
to authenticated;
revoke execute on function
  public.opciones_entrada_almacen(), public.anadir_entrada_almacen(uuid, text, uuid, uuid, uuid, numeric, jsonb),
  public.variedades_elemento(uuid), public.terminar_elemento_con_variedades(uuid, jsonb),
  public.stock_almacen(), public.merma_almacen(date, date), public.nombres_hoja(), public.guardar_nombre_hoja(text, uuid, uuid)
from public, anon;
grant execute on function
  public.opciones_entrada_almacen(), public.anadir_entrada_almacen(uuid, text, uuid, uuid, uuid, numeric, jsonb),
  public.variedades_elemento(uuid), public.terminar_elemento_con_variedades(uuid, jsonb),
  public.stock_almacen(), public.merma_almacen(date, date), public.nombres_hoja(), public.guardar_nombre_hoja(text, uuid, uuid)
to authenticated;
