-- T-0021 · Tarea 49 · Ventas en la tablet: venta a venta, mis ventas, cajas pendientes de entregar y anulaciones
-- (decisión del propietario del 14/12/2026). Las tiendas dejarán la plantilla de Sheets y apuntarán cada venta en la
-- tablet; el TPV sigue cobrando y dando el ticket (fiscal). Usa el catálogo de la Tarea 48.
-- Todo va detrás del ajuste por tienda ventas_tienda_activa (configuracion, con centro_id; false en todas). Con false
-- nada cambia para esa tienda: tienda_hoy igual (solo la clave ventas_activas: false) y las funciones nuevas dan
-- NO_AUTORIZADO («Las ventas en la tablet todavía no están activadas en esta tienda.»).
-- No toca el reparto, los envíos, las peticiones, los atascados, el sin granel, los pedidos de cliente, las muestras,
-- la lectura de la hoja, servidor_guardar_stock, el catálogo ni los puntos de las tareas de cierre.
-- Decisión del propietario (14/12/2026): el «nº de ventas» que se compara con la Z cuenta solo las de efectivo y
-- tarjeta con total mayor que 0; Glovo y las de solo regalos van aparte.
-- Deshacer: con el ajuste en false todo queda como hoy. Si hace falta: volver a crear motor.tienda_hoy_de como en
-- 20261104190512; borrar las funciones nuevas (public.catalogo_venta, precio_venta, vender, pendientes_entregar,
-- entregar_pendiente, mis_ventas, anular_venta, pedir_anulacion, decidir_anulacion, solicitudes_ventas_pendientes, sus
-- motor.api_* y motor.*_de, y las ayudas motor.*venta*), las tablas public.ventas, venta_lineas,
-- movimientos_stock_tienda y solicitudes_anulacion_venta, y la clave ventas_tienda_activa.

-- ---------------------------------------------------------------------------
-- 1. Ajuste por tienda
-- ---------------------------------------------------------------------------
insert into public.configuracion (clave, centro_id, valor)
select 'ventas_tienda_activa', c.id, 'false'::jsonb from public.centros_trabajo c where c.tipo = 'tienda'
on conflict (clave, centro_id) do nothing;

create or replace function motor.ventas_activas(p_centro uuid)
returns boolean language sql stable set search_path = '' as $$
  select coalesce((select (k.valor #>> '{}')::boolean from public.configuracion k
                    where k.clave = 'ventas_tienda_activa' and k.centro_id = p_centro), false)
$$;

-- La tienda de la cuenta, si vende en la tablet; null si no.
create or replace function motor.centro_ventas(p_persona uuid)
returns uuid language sql stable set search_path = '' as $$
  select pe.centro_id from public.personas pe
   where pe.id = p_persona and pe.rol = 'tienda' and pe.activo and motor.ventas_activas(pe.centro_id)
$$;

create or replace function motor.error_ventas_inactivas()
returns jsonb language sql immutable set search_path = '' as $$
  select motor.error('NO_AUTORIZADO', 'Las ventas en la tablet todavía no están activadas en esta tienda.')
$$;

-- ---------------------------------------------------------------------------
-- 2. Tablas (sin escritura directa; solo Administración las lee, como compras)
-- ---------------------------------------------------------------------------
create table public.ventas (
  id                uuid primary key default gen_random_uuid(),
  centro_id         uuid not null references public.centros_trabajo (id),
  fecha             date not null,
  vendida_en        timestamptz not null,
  jornada_id        uuid references public.jornadas (id),
  persona_tienda_id uuid references public.personas_tienda (id),
  nombre            text,
  forma_pago        text not null check (forma_pago in ('efectivo', 'tarjeta', 'glovo')),
  total             numeric(10, 2) not null check (total >= 0),
  cliente           text check (char_length(cliente) <= 60),
  id_cliente        uuid unique,
  estado            text not null default 'valida' check (estado in ('valida', 'anulada')),
  anulada_en        timestamptz,
  anulada_por       text,
  motivo_anulacion  text,
  corrige_a         uuid references public.ventas (id),
  creada_en         timestamptz not null default now()
);
comment on table public.ventas is
  'Ventas de las tiendas en la tablet (T-0021 · Tarea 49). Operativo, no fiscal: el TPV da el ticket. Nunca se borran: se anulan.';
create index ventas_centro_fecha_idx on public.ventas (centro_id, fecha);
create index ventas_jornada_idx on public.ventas (jornada_id);
create index ventas_persona_tienda_idx on public.ventas (persona_tienda_id);
create index ventas_corrige_a_idx on public.ventas (corrige_a);

create table public.venta_lineas (
  id                          uuid primary key default gen_random_uuid(),
  venta_id                    uuid not null references public.ventas (id),
  padre_id                    uuid references public.venta_lineas (id),
  orden                       integer not null,
  tipo                        text not null check (tipo in ('caja', 'pack', 'pack_caja', 'regalo')),
  producto_id                 uuid references public.catalogo_productos (id),
  formato_id                  uuid references public.catalogo_formatos (id),
  pack_id                     uuid references public.catalogo_packs (id),
  cantidad                    integer not null check (cantidad between 1 and 20),
  precio                      numeric(10, 2),
  precio_complemento          numeric(10, 2),
  unidades_complemento        integer not null default 0,
  importe                     numeric(10, 2),
  texto                       text not null,
  pendiente                   boolean not null default false,
  entrega                     text check (entrega in ('pendiente', 'entregada', 'anulada')),
  producto_entregado_id       uuid references public.catalogo_productos (id),
  entregada_en                timestamptz,
  entregada_persona_tienda_id uuid references public.personas_tienda (id),
  entregada_nombre            text,
  check ((entrega is not null) = pendiente),
  check (tipo in ('pack') = (pack_id is not null)),
  check (tipo = 'pack' or (producto_id is not null and formato_id is not null)),
  check ((tipo = 'pack_caja') = (padre_id is not null))
);
comment on table public.venta_lineas is
  'Líneas de cada venta con el precio aplicado (normal y de complemento) y su importe, para que el histórico no cambie. '
  'Las cajas de un pack cuelgan de su línea a 0 €. Las cajas pendientes de entregar llevan entrega.';
create index venta_lineas_venta_idx on public.venta_lineas (venta_id);
create index venta_lineas_padre_idx on public.venta_lineas (padre_id);
create index venta_lineas_producto_idx on public.venta_lineas (producto_id);
create index venta_lineas_formato_idx on public.venta_lineas (formato_id);
create index venta_lineas_pack_idx on public.venta_lineas (pack_id);
create index venta_lineas_entregado_idx on public.venta_lineas (producto_entregado_id);
create index venta_lineas_entregada_persona_idx on public.venta_lineas (entregada_persona_tienda_id);
create index venta_lineas_pendientes_idx on public.venta_lineas (venta_id) where entrega = 'pendiente';

create table public.movimientos_stock_tienda (
  id                bigint generated always as identity primary key,
  centro_id         uuid not null references public.centros_trabajo (id),
  fecha             date not null,
  producto_id       uuid not null references public.catalogo_productos (id),
  formato_id        uuid not null references public.catalogo_formatos (id),
  cantidad          integer not null check (cantidad <> 0),
  motivo            text not null check (motivo in ('venta', 'regalo', 'entrega', 'anulacion')),
  venta_id          uuid references public.ventas (id),
  venta_linea_id    uuid references public.venta_lineas (id),
  persona_tienda_id uuid references public.personas_tienda (id),
  nombre            text,
  creado_en         timestamptz not null default now()
);
comment on table public.movimientos_stock_tienda is
  'Stock de cada tienda por producto y formato del catálogo: la suma de sus movimientos (T-0021). Lo del reparto y los envíos aún no entra (T-0022).';
create index movimientos_stock_tienda_stock_idx on public.movimientos_stock_tienda (centro_id, producto_id, formato_id);
create index movimientos_stock_tienda_producto_idx on public.movimientos_stock_tienda (producto_id);
create index movimientos_stock_tienda_formato_idx on public.movimientos_stock_tienda (formato_id);
create index movimientos_stock_tienda_venta_idx on public.movimientos_stock_tienda (venta_id);
create index movimientos_stock_tienda_linea_idx on public.movimientos_stock_tienda (venta_linea_id);
create index movimientos_stock_tienda_persona_idx on public.movimientos_stock_tienda (persona_tienda_id);

create table public.solicitudes_anulacion_venta (
  id                uuid primary key default gen_random_uuid(),
  centro_id         uuid not null references public.centros_trabajo (id),
  venta_id          uuid not null references public.ventas (id),
  id_cliente        uuid unique,
  motivo            text not null,
  venta_correcta    jsonb,
  estado            text not null default 'pendiente' check (estado in ('pendiente', 'aprobada', 'rechazada')),
  persona_tienda_id uuid references public.personas_tienda (id),
  nombre            text,
  pedida_en         timestamptz not null,
  decidida_en       timestamptz,
  decidida_por      uuid references public.personas (id),
  nota              text,
  venta_nueva_id    uuid references public.ventas (id)
);
comment on table public.solicitudes_anulacion_venta is
  'Anulaciones (y correcciones) de ventas de días anteriores que pide la tienda y decide Administración (T-0021 · Tarea 49).';
create unique index solicitudes_anulacion_venta_pendiente_idx on public.solicitudes_anulacion_venta (venta_id)
  where estado = 'pendiente';
create index solicitudes_anulacion_venta_venta_idx on public.solicitudes_anulacion_venta (venta_id);
create index solicitudes_anulacion_venta_centro_idx on public.solicitudes_anulacion_venta (centro_id);
create index solicitudes_anulacion_venta_persona_idx on public.solicitudes_anulacion_venta (persona_tienda_id);
create index solicitudes_anulacion_venta_decidida_por_idx on public.solicitudes_anulacion_venta (decidida_por);
create index solicitudes_anulacion_venta_nueva_idx on public.solicitudes_anulacion_venta (venta_nueva_id);

do $$
declare t text;
begin
  foreach t in array array['ventas', 'venta_lineas', 'movimientos_stock_tienda', 'solicitudes_anulacion_venta'] loop
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy lectura on public.%I for select to authenticated using ((select motor.es_admin()))', t);
  end loop;
end;
$$;

-- Stock de una tienda en un producto y formato: la suma de sus movimientos.
create or replace function motor.stock_tienda(p_centro uuid, p_producto uuid, p_formato uuid)
returns integer language sql stable set search_path = '' as $$
  select coalesce(sum(cantidad), 0)::integer from public.movimientos_stock_tienda
   where centro_id = p_centro and producto_id = p_producto and formato_id = p_formato
$$;

-- ---------------------------------------------------------------------------
-- 3. Catálogo para vender: lo activo y a la venta, con el precio que vale
-- ---------------------------------------------------------------------------
-- Formatos de un producto que se pueden vender o regalar: los suyos activos, de formatos activos de su categoría.
create or replace function motor.formatos_vendibles(p_producto uuid)
returns table (formato_id uuid, nombre text, orden integer, precio numeric, precio_complemento numeric)
language sql stable set search_path = '' as $$
  select f.id, f.nombre, f.orden, coalesce(pf.precio, f.precio), coalesce(pf.precio_complemento, f.precio_complemento)
    from public.catalogo_producto_formatos pf
    join public.catalogo_productos p on p.id = pf.producto_id
    join public.catalogo_formatos f on f.id = pf.formato_id and f.categoria_id = p.categoria_id
   where pf.producto_id = p_producto and pf.activo and f.activo
$$;

create or replace function motor.catalogo_venta_de(p_persona uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare v_centro uuid := motor.centro_ventas(p_persona);
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  return jsonb_build_object(
    'categorias', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'nombre', c.nombre, 'productos', ps.productos) order by c.orden, c.nombre)
        from public.catalogo_categorias c
        cross join lateral (
          select jsonb_agg(jsonb_build_object('id', p.id, 'nombre', p.nombre, 'formatos', fs.formatos) order by p.orden, p.nombre) as productos
            from public.catalogo_productos p
            cross join lateral (
              select jsonb_agg(jsonb_build_object('formato_id', v.formato_id, 'nombre', v.nombre, 'precio', v.precio,
                                                  'precio_complemento', v.precio_complemento) order by v.orden, v.nombre) as formatos
                from motor.formatos_vendibles(p.id) v where v.precio is not null) fs
           where p.categoria_id = c.id and p.estado = 'venta' and fs.formatos is not null) ps
       where c.activa and ps.productos is not null), '[]'::jsonb),
    'regalos', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', p.id, 'nombre', p.nombre, 'categoria', c.nombre, 'formatos', fs.formatos)
                       order by c.orden, p.orden, p.nombre)
        from public.catalogo_productos p
        join public.catalogo_categorias c on c.id = p.categoria_id
        cross join lateral (
          select jsonb_agg(jsonb_build_object('formato_id', v.formato_id, 'nombre', v.nombre) order by v.orden, v.nombre) as formatos
            from motor.formatos_vendibles(p.id) v) fs
       where p.estado = 'regalo' and c.activa and fs.formatos is not null), '[]'::jsonb),
    'packs', coalesce((
      select jsonb_agg(jsonb_build_object('id', k.id, 'nombre', k.nombre, 'precio', k.precio, 'cajas', (
               select jsonb_agg(jsonb_build_object(
                        'formato_id', f.id, 'categoria', c.nombre, 'formato', f.nombre, 'cantidad', b.cantidad,
                        'variedades', coalesce((
                          select jsonb_agg(jsonb_build_object('producto_id', p.id, 'nombre', p.nombre) order by p.orden, p.nombre)
                            from public.catalogo_productos p
                           where p.categoria_id = c.id and p.estado = 'venta'
                             and exists (select 1 from motor.formatos_vendibles(p.id) v where v.formato_id = f.id)), '[]'::jsonb))
                        order by b.orden)
                 from public.catalogo_pack_cajas b
                 join public.catalogo_formatos f on f.id = b.formato_id
                 join public.catalogo_categorias c on c.id = f.categoria_id
                where b.pack_id = k.id)) order by k.orden, k.nombre)
        from public.catalogo_packs k
       where k.activo
         and not exists (select 1 from public.catalogo_pack_cajas b
                           join public.catalogo_formatos f on f.id = b.formato_id
                           join public.catalogo_categorias c on c.id = f.categoria_id
                          where b.pack_id = k.id and not (f.activo and c.activa))), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Calcular una venta (sin guardar). La usan precio_venta, vender y pedir_anulacion.
-- ---------------------------------------------------------------------------
-- Devuelve { forma_pago, importe_glovo, cliente, total, hay_pendientes, lineas } o el error (con «linea», la posición
-- de la línea que falla, empezando por 1).
-- Precio de complemento (regla del propietario, 14/12/2026): son de complemento las unidades de cajas sueltas cuyo
-- formato (o producto) tiene precio de complemento. Si en la venta hay algún pack o alguna caja suelta sin precio de
-- complemento, todas van a precio de complemento; si no, las dos más caras van a precio normal y el resto a complemento.
-- Los regalos no cuentan; en Glovo no se calculan precios (el total es el importe de Glovo).
create or replace function motor.calcular_venta(p_lineas jsonb, p_forma_pago text, p_importe_glovo numeric, p_cliente text)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  v_glovo boolean := p_forma_pago = 'glovo';
  v_cliente text := nullif(btrim(regexp_replace(coalesce(p_cliente, ''), '\s+', ' ', 'g')), '');
  v_lineas jsonb := '[]'::jsonb;
  v_final jsonb := '[]'::jsonb;
  x jsonb;
  b jsonb;
  i integer := 0;
  v_tipo text;
  v_prod uuid;
  v_fmt uuid;
  v_num numeric;
  v_cant integer;
  v_pend boolean;
  v_hay_pend boolean := false;
  v_ancla boolean := false;
  r record;
  k public.catalogo_packs;
  v_req jsonb;
  v_cajas jsonb;
  v_uc jsonb := '{}'::jsonb;
  v_total numeric := 0;
  v_imp numeric;
  v_n integer;
  l jsonb;
begin
  if p_forma_pago is null or p_forma_pago not in ('efectivo', 'tarjeta', 'glovo') then
    return motor.error('DATOS_NO_VALIDOS', 'Elige cómo paga: efectivo, tarjeta/Bizum o Glovo.');
  end if;
  if v_glovo then
    if p_importe_glovo is null or p_importe_glovo <= 0 then
      return motor.error('DATOS_NO_VALIDOS', 'Con Glovo, escribe el importe del pedido.');
    end if;
    if p_importe_glovo <> round(p_importe_glovo, 2) or p_importe_glovo >= 100000 then
      return motor.error('DATOS_NO_VALIDOS', 'El importe de Glovo va en euros, con dos decimales como mucho.');
    end if;
  elsif p_importe_glovo is not null then
    return motor.error('DATOS_NO_VALIDOS', 'El importe de Glovo solo va con Glovo.');
  end if;
  if coalesce(jsonb_typeof(p_lineas), '') <> 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'Añade al menos un producto.');
  end if;
  if jsonb_array_length(p_lineas) = 0 then
    return motor.error('DATOS_NO_VALIDOS', 'Añade al menos un producto.');
  end if;
  if jsonb_array_length(p_lineas) > 100 then
    return motor.error('DATOS_NO_VALIDOS', 'Demasiadas líneas en una venta (100 como mucho).');
  end if;

  for x in select value from jsonb_array_elements(p_lineas) loop
    i := i + 1;
    if jsonb_typeof(x) <> 'object' then
      return motor.error('DATOS_NO_VALIDOS', 'Línea no válida.', jsonb_build_object('linea', i));
    end if;
    v_tipo := x ->> 'tipo';
    if x ? 'pendiente' and jsonb_typeof(x -> 'pendiente') not in ('boolean', 'null') then
      return motor.error('DATOS_NO_VALIDOS', 'Pendiente va con sí o no.', jsonb_build_object('linea', i));
    end if;
    v_pend := coalesce((x ->> 'pendiente')::boolean, false);
    if v_tipo in ('caja', 'regalo') then
      v_prod := motor.catalogo_uuid(x -> 'producto_id');
      v_fmt := motor.catalogo_uuid(x -> 'formato_id');
      if v_prod is null or v_fmt is null then
        return motor.error('DATOS_NO_VALIDOS', 'Elige el producto y el formato.', jsonb_build_object('linea', i));
      end if;
      v_num := motor.catalogo_numero(x -> 'cantidad');
      if v_num is null or v_num <> trunc(v_num) or v_num not between 1 and 20 then
        return motor.error('CANTIDAD_FUERA_DE_RANGO', 'La cantidad va de 1 a 20.', jsonb_build_object('linea', i));
      end if;
      v_cant := v_num::integer;
      select p.nombre, c.nombre as categoria, v.nombre as formato, v.precio, v.precio_complemento into r
        from public.catalogo_productos p
        join public.catalogo_categorias c on c.id = p.categoria_id
        join motor.formatos_vendibles(p.id) v on v.formato_id = v_fmt
       where p.id = v_prod and c.activa
         and p.estado = any (case when v_tipo = 'caja' then array['venta'] else array['venta', 'regalo'] end);
      if not found or (v_tipo = 'caja' and r.precio is null) then
        return motor.error('DATOS_NO_VALIDOS', case when v_tipo = 'caja' then 'Ese producto no está a la venta en ese formato.'
                                                    else 'Ese producto no se puede regalar en ese formato.' end,
                           jsonb_build_object('linea', i));
      end if;
      if v_tipo = 'regalo' and v_pend then
        return motor.error('DATOS_NO_VALIDOS', 'Un regalo no queda pendiente: dalo o no lo apuntes.', jsonb_build_object('linea', i));
      end if;
      if v_pend then v_hay_pend := true; end if;
      if v_tipo = 'caja' and r.precio_complemento is null then v_ancla := true; end if;
      v_lineas := v_lineas || jsonb_build_array(jsonb_build_object(
        'indice', i, 'tipo', v_tipo, 'producto_id', v_prod, 'formato_id', v_fmt, 'cantidad', v_cant, 'pendiente', v_pend,
        'nombre', r.nombre || ' (' || r.categoria || ' ' || r.formato || ')',
        'precio', case when v_tipo = 'caja' and not v_glovo then r.precio end,
        'precio_complemento', case when v_tipo = 'caja' and not v_glovo then r.precio_complemento end));
    elsif v_tipo = 'pack' then
      select * into k from public.catalogo_packs where id = motor.catalogo_uuid(x -> 'pack_id') and activo;
      if k.id is null then
        return motor.error('DATOS_NO_VALIDOS', 'Ese pack no está a la venta.', jsonb_build_object('linea', i));
      end if;
      v_ancla := true;
      select coalesce(jsonb_agg(f.id::text order by b2.orden), '[]'::jsonb) into v_req
        from public.catalogo_pack_cajas b2 join public.catalogo_formatos f on f.id = b2.formato_id
        cross join generate_series(1, b2.cantidad)
       where b2.pack_id = k.id;
      if coalesce(jsonb_typeof(x -> 'cajas'), '') <> 'array'
         or jsonb_array_length(x -> 'cajas') <> jsonb_array_length(v_req) then
        return motor.error('DATOS_NO_VALIDOS', 'El pack «' || k.nombre || '» lleva ' || jsonb_array_length(v_req)
                           || ' cajas: elige la variedad de cada una.', jsonb_build_object('linea', i));
      end if;
      v_cajas := '[]'::jsonb;
      for b in select value from jsonb_array_elements(x -> 'cajas') loop
        if jsonb_typeof(b) <> 'object' then
          return motor.error('DATOS_NO_VALIDOS', 'Elige la variedad de cada caja del pack.', jsonb_build_object('linea', i));
        end if;
        if b ? 'pendiente' and jsonb_typeof(b -> 'pendiente') not in ('boolean', 'null') then
          return motor.error('DATOS_NO_VALIDOS', 'Pendiente va con sí o no.', jsonb_build_object('linea', i));
        end if;
        v_prod := motor.catalogo_uuid(b -> 'producto_id');
        v_fmt := motor.catalogo_uuid(b -> 'formato_id');
        select p.nombre, c.nombre as categoria, v.nombre as formato into r
          from public.catalogo_productos p
          join public.catalogo_categorias c on c.id = p.categoria_id
          join motor.formatos_vendibles(p.id) v on v.formato_id = v_fmt
         where p.id = v_prod and p.estado = 'venta' and c.activa and v_req ? v_fmt::text;
        if v_prod is null or v_fmt is null or not found then
          return motor.error('DATOS_NO_VALIDOS', 'En el pack «' || k.nombre || '», cada caja tiene que ser de su categoría y formato.',
                             jsonb_build_object('linea', i));
        end if;
        if coalesce((b ->> 'pendiente')::boolean, false) then v_hay_pend := true; end if;
        v_cajas := v_cajas || jsonb_build_array(jsonb_build_object(
          'producto_id', v_prod, 'formato_id', v_fmt, 'pendiente', coalesce((b ->> 'pendiente')::boolean, false),
          'nombre', r.nombre || ' (' || r.categoria || ' ' || r.formato || ')'));
      end loop;
      -- Tantas cajas de cada formato como lleva el pack.
      if exists (select 1
                   from (select value #>> '{}' as f, count(*) as n from jsonb_array_elements(v_req) group by 1) a
                   full join (select e ->> 'formato_id' as f, count(*) as n from jsonb_array_elements(v_cajas) e group by 1) c2
                     on c2.f = a.f
                  where a.n is distinct from c2.n) then
        return motor.error('DATOS_NO_VALIDOS', 'En el pack «' || k.nombre || '», cada caja tiene que ser de su categoría y formato.',
                           jsonb_build_object('linea', i));
      end if;
      v_lineas := v_lineas || jsonb_build_array(jsonb_build_object(
        'indice', i, 'tipo', 'pack', 'pack_id', k.id, 'cantidad', 1, 'pendiente', false, 'nombre', k.nombre,
        'precio', case when not v_glovo then k.precio end, 'cajas', v_cajas));
    else
      return motor.error('DATOS_NO_VALIDOS', 'Cada línea es una caja, un pack o un regalo.', jsonb_build_object('linea', i));
    end if;
  end loop;

  if v_hay_pend and v_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Hay cajas pendientes de entregar: escribe el nombre del cliente para apartarlas.');
  end if;
  if char_length(v_cliente) > 60 then
    return motor.error('DATOS_NO_VALIDOS', 'El nombre del cliente, 60 letras como mucho.');
  end if;

  -- Unidades a precio de complemento de cada línea.
  if not v_glovo then
    if v_ancla then
      select coalesce(jsonb_object_agg(l2 ->> 'indice', (l2 ->> 'cantidad')::int), '{}'::jsonb) into v_uc
        from jsonb_array_elements(v_lineas) l2 where l2 ->> 'precio_complemento' is not null;
    else
      select coalesce(jsonb_object_agg(idx, n), '{}'::jsonb) into v_uc
        from (select idx, count(*) filter (where rn > 2) as n
                from (select (l2 ->> 'indice')::int as idx,
                             row_number() over (order by (l2 ->> 'precio')::numeric desc, (l2 ->> 'indice')::int, g) as rn
                        from jsonb_array_elements(v_lineas) l2
                        cross join generate_series(1, (l2 ->> 'cantidad')::int) g
                       where l2 ->> 'precio_complemento' is not null) u
               group by idx) s;
    end if;
  end if;

  for l in select value from jsonb_array_elements(v_lineas) loop
    v_n := coalesce((v_uc ->> (l ->> 'indice'))::int, 0);
    v_imp := case when v_glovo or l ->> 'tipo' = 'regalo' then null
                  when l ->> 'tipo' = 'pack' then (l ->> 'precio')::numeric
                  else ((l ->> 'cantidad')::int - v_n) * (l ->> 'precio')::numeric
                       + v_n * coalesce((l ->> 'precio_complemento')::numeric, 0) end;
    v_total := v_total + coalesce(v_imp, 0);
    v_final := v_final || jsonb_build_array(l - 'nombre' - 'cajas' || jsonb_build_object(
      'unidades_complemento', v_n,
      'importe', case when l ->> 'tipo' = 'regalo' and not v_glovo then 0 else v_imp end,
      'texto', case l ->> 'tipo'
                 when 'regalo' then 'Regalo: ' || (l ->> 'cantidad') || ' × ' || (l ->> 'nombre')
                 when 'pack' then (l ->> 'nombre') || coalesce(' — ' || motor.euros(v_imp), '')
                 else (l ->> 'cantidad') || ' × ' || (l ->> 'nombre') || coalesce(' — ' || motor.euros(v_imp), '')
                      || case when v_n = 0 then ''
                              when v_n = (l ->> 'cantidad')::int then ' (a precio de complemento)'
                              else ' (' || v_n || ' a precio de complemento)' end end)
      -- Solo las líneas de pack llevan «cajas».
      || case when l ->> 'tipo' = 'pack' then jsonb_build_object('cajas', (
                 select jsonb_agg(cj - 'nombre' || jsonb_build_object('texto', cj ->> 'nombre'))
                   from jsonb_array_elements(l -> 'cajas') cj)) else '{}'::jsonb end);
  end loop;
  return jsonb_build_object('forma_pago', p_forma_pago, 'importe_glovo', p_importe_glovo, 'cliente', v_cliente,
                            'total', case when v_glovo then p_importe_glovo else v_total end,
                            'hay_pendientes', v_hay_pend, 'lineas', v_final);
end;
$$;

create or replace function motor.precio_venta_de(p_persona uuid, p_lineas jsonb, p_forma_pago text, p_importe_glovo numeric)
returns jsonb language plpgsql stable set search_path = '' as $$
begin
  if motor.centro_ventas(p_persona) is null then
    return motor.error_ventas_inactivas();
  end if;
  -- Sin cliente todavía: la tablet lo pide al cobrar si hay cajas pendientes.
  return motor.calcular_venta(p_lineas, p_forma_pago, p_importe_glovo, 'x');
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Guardar una venta ya calculada, y cómo se enseña
-- ---------------------------------------------------------------------------
-- Guarda la venta y sus líneas tal como las dio calcular_venta (con el precio aplicado, para que el histórico no
-- cambie). Con p_mover_stock resta del stock las cajas vendidas o regaladas que no quedan pendientes.
create or replace function motor.guardar_venta(p_centro uuid, p_fecha date, p_vendida_en timestamptz, p_jornada uuid,
                                               p_persona_tienda uuid, p_nombre text, p_calc jsonb, p_id_cliente uuid,
                                               p_corrige_a uuid, p_mover_stock boolean)
returns uuid language plpgsql set search_path = '' as $$
declare
  v_venta uuid;
  v_linea uuid;
  v_hija uuid;
  l jsonb;
  b jsonb;
  v_orden integer := 0;
  v_orden_hija integer;
begin
  insert into public.ventas (centro_id, fecha, vendida_en, jornada_id, persona_tienda_id, nombre, forma_pago, total, cliente,
                             id_cliente, corrige_a)
  values (p_centro, p_fecha, p_vendida_en, p_jornada, p_persona_tienda, p_nombre, p_calc ->> 'forma_pago',
          (p_calc ->> 'total')::numeric, p_calc ->> 'cliente', p_id_cliente, p_corrige_a)
  returning id into v_venta;
  for l in select value from jsonb_array_elements(p_calc -> 'lineas') loop
    v_orden := v_orden + 1;
    insert into public.venta_lineas (venta_id, orden, tipo, producto_id, formato_id, pack_id, cantidad, precio,
                                     precio_complemento, unidades_complemento, importe, texto, pendiente, entrega)
    values (v_venta, v_orden, l ->> 'tipo', (l ->> 'producto_id')::uuid, (l ->> 'formato_id')::uuid, (l ->> 'pack_id')::uuid,
            (l ->> 'cantidad')::int, (l ->> 'precio')::numeric, (l ->> 'precio_complemento')::numeric,
            (l ->> 'unidades_complemento')::int, (l ->> 'importe')::numeric, l ->> 'texto', (l ->> 'pendiente')::boolean,
            case when (l ->> 'pendiente')::boolean then 'pendiente' end)
    returning id into v_linea;
    if p_mover_stock and l ->> 'tipo' in ('caja', 'regalo') and not (l ->> 'pendiente')::boolean then
      insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                                   venta_linea_id, persona_tienda_id, nombre, creado_en)
      values (p_centro, p_fecha, (l ->> 'producto_id')::uuid, (l ->> 'formato_id')::uuid, -(l ->> 'cantidad')::int,
              case when l ->> 'tipo' = 'regalo' then 'regalo' else 'venta' end, v_venta, v_linea, p_persona_tienda, p_nombre,
              p_vendida_en);
    end if;
    v_orden_hija := 0;
    for b in select value from jsonb_array_elements(case when jsonb_typeof(l -> 'cajas') = 'array' then l -> 'cajas' else '[]'::jsonb end) loop
      v_orden_hija := v_orden_hija + 1;
      insert into public.venta_lineas (venta_id, padre_id, orden, tipo, producto_id, formato_id, cantidad, importe, texto,
                                       pendiente, entrega)
      values (v_venta, v_linea, v_orden_hija, 'pack_caja', (b ->> 'producto_id')::uuid, (b ->> 'formato_id')::uuid, 1, 0,
              b ->> 'texto', (b ->> 'pendiente')::boolean, case when (b ->> 'pendiente')::boolean then 'pendiente' end)
      returning id into v_hija;
      if p_mover_stock and not (b ->> 'pendiente')::boolean then
        insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                                     venta_linea_id, persona_tienda_id, nombre, creado_en)
        values (p_centro, p_fecha, (b ->> 'producto_id')::uuid, (b ->> 'formato_id')::uuid, -1, 'venta', v_venta, v_hija,
                p_persona_tienda, p_nombre, p_vendida_en);
      end if;
    end loop;
  end loop;
  return v_venta;
end;
$$;

create or replace function motor.forma_pago_texto(p_forma text)
returns text language sql immutable set search_path = '' as $$
  select case p_forma when 'efectivo' then 'Efectivo' when 'tarjeta' then 'Tarjeta/Bizum' when 'glovo' then 'Glovo' end
$$;

-- Texto de una línea para enseñar, con cómo va la caja si quedó pendiente.
create or replace function motor.texto_linea_venta(l public.venta_lineas, p_cliente text)
returns text language sql stable set search_path = '' as $$
  select l.texto || case l.entrega
    when 'pendiente' then ' — pendiente de entregar a ' || coalesce(p_cliente, 'el cliente')
    when 'entregada' then ' — entregada el ' || to_char(l.entregada_en at time zone 'Europe/Madrid', 'DD/MM')
                          || case when l.producto_entregado_id is distinct from l.producto_id
                                  then ' (' || coalesce((select p.nombre from public.catalogo_productos p
                                                          where p.id = l.producto_entregado_id), '') || ')' else '' end
    when 'anulada' then ' — pendiente anulada'
    else '' end
$$;

create or replace function motor.venta_json(p_venta uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', v.id, 'fecha', v.fecha, 'hora', motor.hora_texto(v.vendida_en), 'nombre', v.nombre,
    'forma_pago', v.forma_pago, 'forma_pago_texto', motor.forma_pago_texto(v.forma_pago), 'total', v.total,
    'total_texto', motor.euros(v.total), 'cliente', v.cliente,
    'estado', case when v.estado = 'anulada' then 'anulada'
                   when exists (select 1 from public.solicitudes_anulacion_venta s
                                 where s.venta_id = v.id and s.estado = 'pendiente') then 'anulacion_pedida'
                   else 'valida' end,
    'motivo_anulacion', v.motivo_anulacion, 'corrige_a', v.corrige_a,
    'lineas', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', l.id, 'tipo', l.tipo, 'texto', motor.texto_linea_venta(l, v.cliente), 'importe', l.importe,
               'pendiente', l.pendiente, 'entrega', l.entrega,
               'cajas', case when l.tipo = 'pack' then (
                          select jsonb_agg(jsonb_build_object('id', h.id, 'texto', motor.texto_linea_venta(h, v.cliente),
                                                              'pendiente', h.pendiente, 'entrega', h.entrega) order by h.orden)
                            from public.venta_lineas h where h.padre_id = l.id) end) order by l.orden)
        from public.venta_lineas l where l.venta_id = v.id and l.padre_id is null), '[]'::jsonb))
    from public.ventas v where v.id = p_venta
$$;

-- Totales del día de una tienda (las anuladas no cuentan). Decisión del propietario (14/12/2026): el nº de ventas que
-- se compara con la Z cuenta solo las de efectivo y tarjeta con total mayor que 0; Glovo y solo regalos, aparte.
create or replace function motor.resumen_ventas(p_centro uuid, p_fecha date)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'ventas', count(*) filter (where forma_pago in ('efectivo', 'tarjeta') and total > 0),
    'efectivo', coalesce(sum(total) filter (where forma_pago = 'efectivo'), 0),
    'tarjeta', coalesce(sum(total) filter (where forma_pago = 'tarjeta'), 0),
    'z', coalesce(sum(total) filter (where forma_pago in ('efectivo', 'tarjeta')), 0),
    'glovo', coalesce(sum(total) filter (where forma_pago = 'glovo'), 0),
    'ventas_glovo', count(*) filter (where forma_pago = 'glovo'),
    'solo_regalos', count(*) filter (where forma_pago <> 'glovo' and total = 0))
    from public.ventas where centro_id = p_centro and fecha = p_fecha and estado = 'valida'
$$;

-- ---------------------------------------------------------------------------
-- 6. Vender, mis ventas, pendientes y anulaciones (la tienda)
-- ---------------------------------------------------------------------------
-- La jornada de hoy y quién está en el turno; error si no se puede.
create or replace function motor.turno_venta(p_persona uuid, p_ahora timestamptz, out jornada_id uuid,
                                             out turno public.turnos_tienda, out error jsonb)
language plpgsql set search_path = '' as $$
begin
  jornada_id := motor.generar_jornada(p_persona, motor.fecha_local(p_ahora));
  if jornada_id is null then
    error := motor.error('SIN_JORNADA', 'Hoy la tienda no abre.');
    return;
  end if;
  turno := motor.en_turno_tienda(jornada_id);
  if turno.id is null then
    error := motor.error('SIN_PERSONA', 'Elige primero quién está en la tienda.');
  end if;
end;
$$;

create or replace function motor.vender_de(p_persona uuid, p_id_cliente uuid, p_lineas jsonb, p_forma_pago text,
                                           p_importe_glovo numeric, p_cliente text, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  v public.ventas;
  t record;
  v_calc jsonb;
  v_venta uuid;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el id_cliente de la venta.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('venta:' || p_id_cliente, 0));
  select * into v from public.ventas where id_cliente = p_id_cliente;
  if v.id is not null then
    if v.centro_id <> v_centro then
      return motor.error('DATOS_NO_VALIDOS', 'Ese id_cliente ya se ha usado.');
    end if;
    return jsonb_build_object('venta', motor.venta_json(v.id), 'resumen', motor.resumen_ventas(v.centro_id, v.fecha),
                              'ya_guardada', true);
  end if;
  v_calc := motor.calcular_venta(p_lineas, p_forma_pago, p_importe_glovo, p_cliente);
  if v_calc ? 'error' then
    return v_calc;
  end if;
  select * into t from motor.turno_venta(p_persona, p_ahora);
  if t.error is not null then
    return t.error;
  end if;
  v_venta := motor.guardar_venta(v_centro, motor.fecha_local(p_ahora), p_ahora, t.jornada_id, (t.turno).persona_tienda_id,
                                 (t.turno).nombre, v_calc, p_id_cliente, null, true);
  perform motor.registrar('venta', p_persona, t.jornada_id, null,
    jsonb_build_object('venta_id', v_venta, 'forma_pago', p_forma_pago, 'total', v_calc -> 'total',
                       'pendientes', v_calc -> 'hay_pendientes', 'a_las', p_ahora, 'por', (t.turno).nombre));
  return jsonb_build_object('venta', motor.venta_json(v_venta),
                            'resumen', motor.resumen_ventas(v_centro, motor.fecha_local(p_ahora)), 'ya_guardada', false);
end;
$$;

create or replace function motor.mis_ventas_de(p_persona uuid, p_fecha date, p_ahora timestamptz)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  v_fecha date := coalesce(p_fecha, motor.fecha_local(p_ahora));
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  return jsonb_build_object(
    'fecha', v_fecha, 'es_hoy', v_fecha = motor.fecha_local(p_ahora),
    'ventas', coalesce((select jsonb_agg(motor.venta_json(v.id) order by v.vendida_en desc, v.creada_en desc)
                          from public.ventas v where v.centro_id = v_centro and v.fecha = v_fecha), '[]'::jsonb),
    'resumen', motor.resumen_ventas(v_centro, v_fecha));
end;
$$;

-- Variedades que se pueden entregar por una caja pendiente: la pedida y las de su categoría a la venta en ese formato.
create or replace function motor.variedades_entrega(p_producto uuid, p_formato uuid)
returns jsonb language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('producto_id', p.id, 'nombre', p.nombre)
                            order by (p.id = p_producto) desc, p.orden, p.nombre), '[]'::jsonb)
    from public.catalogo_productos p
   where p.categoria_id = (select categoria_id from public.catalogo_productos where id = p_producto)
     and (p.id = p_producto
          or (p.estado = 'venta' and exists (select 1 from motor.formatos_vendibles(p.id) v where v.formato_id = p_formato)))
$$;

create or replace function motor.pendientes_entregar_de(p_persona uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare v_centro uuid := motor.centro_ventas(p_persona);
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  return jsonb_build_object('pendientes', coalesce((
    select jsonb_agg(jsonb_build_object(
             'pendiente_id', l.id, 'venta_id', v.id, 'fecha', v.fecha, 'hora', motor.hora_texto(v.vendida_en),
             'cliente', v.cliente, 'texto', l.texto, 'cantidad', l.cantidad, 'producto_id', l.producto_id,
             'formato_id', l.formato_id, 'variedades', motor.variedades_entrega(l.producto_id, l.formato_id))
             order by v.vendida_en, l.padre_id nulls first, l.orden)
      from public.venta_lineas l join public.ventas v on v.id = l.venta_id
     where v.centro_id = v_centro and v.estado = 'valida' and l.entrega = 'pendiente'), '[]'::jsonb));
end;
$$;

create or replace function motor.entregar_pendiente_de(p_persona uuid, p_linea uuid, p_producto uuid, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  l public.venta_lineas;
  v public.ventas;
  t record;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  select vl.* into l from public.venta_lineas vl join public.ventas ve on ve.id = vl.venta_id
   where vl.id = p_linea and vl.pendiente and ve.centro_id = v_centro
     for update of vl;
  if l.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa caja pendiente no existe.');
  end if;
  select * into v from public.ventas where id = l.venta_id;
  if l.entrega = 'entregada' then
    return motor.error('ESTADO_NO_VALIDO', 'Esta caja ya está entregada.');
  end if;
  if l.entrega = 'anulada' or v.estado = 'anulada' then
    return motor.error('ESTADO_NO_VALIDO', 'Esta venta está anulada: la caja ya no se entrega.');
  end if;
  if p_producto is null
     or not exists (select 1 from jsonb_array_elements(motor.variedades_entrega(l.producto_id, l.formato_id)) x
                     where x ->> 'producto_id' = p_producto::text) then
    return motor.error('DATOS_NO_VALIDOS', 'Elige una variedad de la misma categoría y formato.');
  end if;
  select * into t from motor.turno_venta(p_persona, p_ahora);
  if t.error is not null then
    return t.error;
  end if;
  update public.venta_lineas
     set entrega = 'entregada', producto_entregado_id = p_producto, entregada_en = p_ahora,
         entregada_persona_tienda_id = (t.turno).persona_tienda_id, entregada_nombre = (t.turno).nombre
   where id = l.id;
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, venta_id,
                                               venta_linea_id, persona_tienda_id, nombre, creado_en)
  values (v_centro, motor.fecha_local(p_ahora), p_producto, l.formato_id, -l.cantidad, 'entrega', v.id, l.id,
          (t.turno).persona_tienda_id, (t.turno).nombre, p_ahora);
  perform motor.registrar('pendiente_entregada', p_persona, t.jornada_id, null,
    jsonb_build_object('venta_id', v.id, 'linea_id', l.id, 'producto_id', p_producto, 'a_las', p_ahora, 'por', (t.turno).nombre));
  return motor.pendientes_entregar_de(p_persona);
end;
$$;

-- Anula una venta: no se borra; sus cajas pendientes sin entregar quedan anuladas y, si p_devolver_stock, vuelve al
-- stock lo que restó (con un movimiento «anulacion» por cada uno).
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
     order by m.id;
  end if;
end;
$$;

create or replace function motor.motivo_venta(p_motivo text)
returns text language sql immutable set search_path = '' as $$
  select nullif(btrim(regexp_replace(coalesce(p_motivo, ''), '\s+', ' ', 'g')), '')
$$;

create or replace function motor.anular_venta_de(p_persona uuid, p_venta uuid, p_motivo text, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  v public.ventas;
  v_motivo text := motor.motivo_venta(p_motivo);
  t record;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  select * into v from public.ventas where id = p_venta and centro_id = v_centro for update;
  if v.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa venta no existe.');
  end if;
  if v.estado = 'anulada' then
    return motor.error('ESTADO_NO_VALIDO', 'Esta venta ya está anulada.');
  end if;
  if v.fecha <> motor.fecha_local(p_ahora) then
    return motor.error('ESTADO_NO_VALIDO', 'Esta venta es de otro día: pide la anulación a Administración.');
  end if;
  if motor.letras(v_motivo) < 10 then
    return motor.error('MOTIVO_OBLIGATORIO', 'Explica por qué se anula (10 letras como mínimo).');
  end if;
  if char_length(v_motivo) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'El porqué, 200 caracteres como mucho.');
  end if;
  select * into t from motor.turno_venta(p_persona, p_ahora);
  if t.error is not null then
    return t.error;
  end if;
  perform motor.anular_venta_guardada(v.id, (t.turno).nombre, v_motivo, p_ahora, true, (t.turno).persona_tienda_id);
  perform motor.registrar('venta_anulada', p_persona, t.jornada_id, null,
    jsonb_build_object('venta_id', v.id, 'total', v.total, 'motivo', v_motivo, 'a_las', p_ahora, 'por', (t.turno).nombre));
  return motor.mis_ventas_de(p_persona, v.fecha, p_ahora);
end;
$$;

create or replace function motor.pedir_anulacion_de(p_persona uuid, p_id_cliente uuid, p_venta uuid, p_motivo text,
                                                     p_venta_correcta jsonb, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  v public.ventas;
  s public.solicitudes_anulacion_venta;
  v_motivo text := motor.motivo_venta(p_motivo);
  v_calc jsonb;
  t record;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el id_cliente de la petición.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('anulacion:' || p_id_cliente, 0));
  select * into s from public.solicitudes_anulacion_venta where id_cliente = p_id_cliente;
  if s.id is not null then
    if s.centro_id <> v_centro then
      return motor.error('DATOS_NO_VALIDOS', 'Ese id_cliente ya se ha usado.');
    end if;
    return motor.mis_ventas_de(p_persona, (select fecha from public.ventas where id = s.venta_id), p_ahora);
  end if;
  select * into v from public.ventas where id = p_venta and centro_id = v_centro for update;
  if v.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa venta no existe.');
  end if;
  if v.estado = 'anulada' then
    return motor.error('ESTADO_NO_VALIDO', 'Esta venta ya está anulada.');
  end if;
  if v.fecha >= motor.fecha_local(p_ahora) then
    return motor.error('ESTADO_NO_VALIDO', 'Esta venta es de hoy: anúlala desde «Mis ventas».');
  end if;
  if exists (select 1 from public.solicitudes_anulacion_venta where venta_id = v.id and estado = 'pendiente') then
    return motor.error('ESTADO_NO_VALIDO', 'Ya se ha pedido anular esta venta: la decide Administración.');
  end if;
  if motor.letras(v_motivo) < 10 then
    return motor.error('MOTIVO_OBLIGATORIO', 'Explica por qué se anula (10 letras como mínimo).');
  end if;
  if char_length(v_motivo) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'El porqué, 200 caracteres como mucho.');
  end if;
  if p_venta_correcta is not null and jsonb_typeof(p_venta_correcta) <> 'null' then
    if jsonb_typeof(p_venta_correcta) <> 'object' then
      return motor.error('DATOS_NO_VALIDOS', 'La venta correcta no es válida.');
    end if;
    v_calc := motor.calcular_venta(p_venta_correcta -> 'lineas', p_venta_correcta ->> 'forma_pago',
                                   motor.catalogo_numero(p_venta_correcta -> 'importe_glovo'), p_venta_correcta ->> 'cliente');
    if v_calc ? 'error' then
      return jsonb_set(v_calc, '{error,en}', '"venta_correcta"');
    end if;
  end if;
  select * into t from motor.turno_venta(p_persona, p_ahora);
  if t.error is not null then
    return t.error;
  end if;
  insert into public.solicitudes_anulacion_venta (centro_id, venta_id, id_cliente, motivo, venta_correcta, persona_tienda_id,
                                                  nombre, pedida_en)
  values (v_centro, v.id, p_id_cliente, v_motivo, v_calc, (t.turno).persona_tienda_id, (t.turno).nombre, p_ahora);
  perform motor.registrar('anulacion_pedida', p_persona, t.jornada_id, null,
    jsonb_build_object('venta_id', v.id, 'motivo', v_motivo, 'con_venta_correcta', v_calc is not null, 'a_las', p_ahora,
                       'por', (t.turno).nombre));
  return motor.mis_ventas_de(p_persona, v.fecha, p_ahora);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Administración: las anulaciones pedidas
-- ---------------------------------------------------------------------------
create or replace function motor.solicitudes_ventas_pendientes_de()
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('solicitudes', coalesce(jsonb_agg(jsonb_build_object(
           'id', s.id, 'tienda_id', s.centro_id, 'tienda', c.nombre, 'pedida_en', s.pedida_en, 'pedida_por', s.nombre,
           'motivo', s.motivo, 'venta', motor.venta_json(s.venta_id),
           'venta_correcta', case when s.venta_correcta is not null then jsonb_build_object(
             'forma_pago', s.venta_correcta ->> 'forma_pago',
             'forma_pago_texto', motor.forma_pago_texto(s.venta_correcta ->> 'forma_pago'),
             'total', (s.venta_correcta ->> 'total')::numeric,
             'total_texto', motor.euros((s.venta_correcta ->> 'total')::numeric),
             'cliente', s.venta_correcta ->> 'cliente',
             'lineas', (select jsonb_agg(jsonb_build_object('texto', l ->> 'texto',
                                                            'cajas', (select jsonb_agg(b ->> 'texto')
                                                                        from jsonb_array_elements(l -> 'cajas') b)))
                          from jsonb_array_elements(s.venta_correcta -> 'lineas') l)) end)
           order by s.pedida_en), '[]'::jsonb))
    from public.solicitudes_anulacion_venta s join public.centros_trabajo c on c.id = s.centro_id
   where s.estado = 'pendiente'
$$;

create or replace function motor.decidir_anulacion_de(p_persona uuid, p_solicitud uuid, p_aprobar boolean, p_nota text,
                                                       p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  s public.solicitudes_anulacion_venta;
  v public.ventas;
  v_nota text := motor.motivo_venta(p_nota);
  v_quien text := (select nombre from public.personas where id = p_persona);
  v_nueva uuid;
begin
  select * into s from public.solicitudes_anulacion_venta where id = p_solicitud for update;
  if s.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa petición no existe.');
  end if;
  if s.estado <> 'pendiente' then
    return motor.error('ESTADO_NO_VALIDO', 'Esta petición ya está decidida.');
  end if;
  if p_aprobar is null then
    return motor.error('DATOS_NO_VALIDOS', 'Di si apruebas o no la anulación.');
  end if;
  if char_length(v_nota) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'La nota, 200 caracteres como mucho.');
  end if;
  select * into v from public.ventas where id = s.venta_id for update;
  if p_aprobar then
    if v.estado = 'anulada' then
      return motor.error('ESTADO_NO_VALIDO', 'Esa venta ya está anulada.');
    end if;
    -- Días pasados: el stock no se toca.
    perform motor.anular_venta_guardada(v.id, coalesce(v_quien, 'Administración'), s.motivo, p_ahora, false, null);
    if s.venta_correcta is not null then
      v_nueva := motor.guardar_venta(v.centro_id, v.fecha, v.vendida_en, v.jornada_id, v.persona_tienda_id, v.nombre,
                                     s.venta_correcta, null, v.id, false);
    end if;
  end if;
  update public.solicitudes_anulacion_venta
     set estado = case when p_aprobar then 'aprobada' else 'rechazada' end, decidida_en = p_ahora, decidida_por = p_persona,
         nota = v_nota, venta_nueva_id = v_nueva
   where id = s.id;
  perform motor.registrar('anulacion_decidida', p_persona, null, null,
    jsonb_build_object('solicitud_id', s.id, 'venta_id', v.id, 'aprobada', p_aprobar, 'venta_nueva_id', v_nueva,
                       'nota', v_nota, 'a_las', p_ahora));
  return motor.solicitudes_ventas_pendientes_de();
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. tienda_hoy: solo la clave ventas_activas
-- ---------------------------------------------------------------------------
create or replace function motor.tienda_hoy_de(p_persona uuid, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_hoy date := motor.fecha_local(p_ahora);
  v_dia integer := extract(isodow from v_hoy);
  pe public.personas;
  c public.centros_trabajo;
  v_jornada uuid;
  v_turno text;
  tt public.turnos_tienda;
  v_atascados jsonb;
begin
  select * into pe from public.personas where id = p_persona;
  select * into c from public.centros_trabajo where id = pe.centro_id;
  v_jornada := motor.generar_jornada(p_persona, v_hoy);
  -- Tarea 28: si ha salido el reparto y trae bolsa para esta tienda, «Recibe la bolsa».
  perform motor.preparar_bolsa_tienda(p_persona, v_jornada, p_ahora);
  -- Tarea 30b: las tiendas que reciben por envío, los envíos que les han salido.
  perform motor.preparar_envios_tienda(p_persona, p_ahora);
  -- Tarea 31: lo ofrecido el martes que nadie ha pedido pasa a Administración.
  perform motor.vencer_atascados(p_ahora);
  v_atascados := motor.atascados_tienda_json(c.id, p_ahora);
  v_turno := motor.turno_tienda_ahora(p_persona, p_ahora);
  tt := motor.en_turno_tienda(v_jornada);
  return jsonb_build_object(
    'tienda', jsonb_build_object('id', c.id, 'codigo', c.codigo, 'nombre', c.nombre),
    'fecha', v_hoy,
    'ahora', motor.hora_texto(p_ahora),
    'abierta_hoy', v_jornada is not null,
    'cerrado', motor.dia_cerrado(c.id, v_hoy),
    -- Tarea 32: el horario, los avisos y las tareas, con las mismas ayudas que el panel de Administración.
    'horario', motor.horario_tienda_json(p_persona, v_hoy),
    'turno', v_turno,
    'en_turno', case when tt.id is not null then
      jsonb_build_object('persona_id', tt.persona_tienda_id, 'nombre', tt.nombre, 'turno', tt.turno,
                         'desde', motor.hora_texto(tt.empezado_en)) end,
    'personas', coalesce((
      select jsonb_agg(x.o order by x.sugerida desc, x.nombre)
        from (select pt.nombre,
                     (pt.cuando = 'siempre' or (pt.cuando = 'entre_semana' and v_dia <= 5) or (pt.cuando = 'sabados' and v_dia = 6))
                     and (pt.turno is null or v_turno is null or pt.turno = v_turno) as sugerida,
                     jsonb_build_object('id', pt.id, 'nombre', pt.nombre, 'cuando', pt.cuando, 'turno', pt.turno,
                       'sugerida', (pt.cuando = 'siempre' or (pt.cuando = 'entre_semana' and v_dia <= 5) or (pt.cuando = 'sabados' and v_dia = 6))
                                   and (pt.turno is null or v_turno is null or pt.turno = v_turno)) as o
                from public.personas_tienda pt where pt.centro_id = c.id and pt.activo) x), '[]'::jsonb),
    'avisos', motor.avisos_tienda_json(p_persona, p_ahora),
    'tareas', motor.tareas_tienda_json(v_jornada, p_ahora),
    -- Tarea 28: por dónde va el reparto, las peticiones (muestras y material) y si puede pedir material.
    'reparto', motor.seguimiento_reparto_json(c.id, v_hoy, p_ahora),
    'peticiones', motor.peticiones_tienda_json(c.id, p_ahora),
    'pedir_material', coalesce((select (k.valor #>> '{}')::boolean from public.configuracion k
                                 where k.clave = 'pedir_material' and k.centro_id = c.id), false),
    -- Tarea 30: las incidencias de la tienda (abiertas y cerradas hoy) y qué opciones tiene.
    'incidencias', motor.incidencias_tienda_json(p_persona, p_ahora),
    'opciones_incidencia', motor.opciones_incidencia_json(c.id),
    -- Tarea 30b: «Envíos» (tiendas que reciben por envío) y cuántos quedan sin confirmar.
    'envios', motor.envios_tienda_json(c.id, p_ahora),
    'envios_sin_confirmar', motor.envios_sin_confirmar(c.id),
    -- Tarea 30c: los pedidos de cliente para recoger en la tienda, con su estado.
    'pedidos', motor.pedidos_de_tienda_json(c.id, p_ahora),
    -- Tarea 31: lo atascado de la tienda, las ofertas de las demás («Las quiero»), lo que ha pedido y sus promociones
    -- abiertas («Ya no queda»).
    'atascados', v_atascados -> 'atascados',
    'ofertas_atascados', v_atascados -> 'ofertas_atascados',
    'atascados_pedidos', v_atascados -> 'atascados_pedidos',
    'promociones', v_atascados -> 'promociones',
    -- T-0021 · Tarea 49: si la tienda vende en la tablet («Nueva venta», «Mis ventas» y «Pendientes de entregar»).
    'ventas_activas', motor.ventas_activas(c.id));
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Lo que llama la tablet y el panel
-- ---------------------------------------------------------------------------
create or replace function motor.api_catalogo_venta()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.catalogo_venta_de(auth.uid());
end; $$;

create or replace function motor.api_precio_venta(p_lineas jsonb, p_forma_pago text, p_importe_glovo numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.precio_venta_de(auth.uid(), p_lineas, p_forma_pago, p_importe_glovo);
end; $$;

create or replace function motor.api_vender(p_id_cliente uuid, p_lineas jsonb, p_forma_pago text, p_importe_glovo numeric,
                                            p_cliente text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.vender_de(auth.uid(), p_id_cliente, p_lineas, p_forma_pago, p_importe_glovo, p_cliente, now());
end; $$;

create or replace function motor.api_pendientes_entregar()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.pendientes_entregar_de(auth.uid());
end; $$;

create or replace function motor.api_entregar_pendiente(p_pendiente_id uuid, p_producto_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.entregar_pendiente_de(auth.uid(), p_pendiente_id, p_producto_id, now());
end; $$;

create or replace function motor.api_mis_ventas(p_fecha date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.mis_ventas_de(auth.uid(), p_fecha, now());
end; $$;

create or replace function motor.api_anular_venta(p_venta_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.anular_venta_de(auth.uid(), p_venta_id, p_motivo, now());
end; $$;

create or replace function motor.api_pedir_anulacion(p_id_cliente uuid, p_venta_id uuid, p_motivo text, p_venta_correcta jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.pedir_anulacion_de(auth.uid(), p_id_cliente, p_venta_id, p_motivo, p_venta_correcta, now());
end; $$;

create or replace function motor.api_decidir_anulacion(p_solicitud_id uuid, p_aprobar boolean, p_nota text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.decidir_anulacion_de(auth.uid(), p_solicitud_id, p_aprobar, p_nota, now());
end; $$;

create or replace function motor.api_solicitudes_ventas_pendientes()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.solicitudes_ventas_pendientes_de();
end; $$;

create or replace function public.catalogo_venta()
returns jsonb language sql set search_path = '' as $$ select motor.api_catalogo_venta() $$;
create or replace function public.precio_venta(lineas jsonb, forma_pago text, importe_glovo numeric default null)
returns jsonb language sql set search_path = '' as $$ select motor.api_precio_venta(lineas, forma_pago, importe_glovo) $$;
create or replace function public.vender(id_cliente uuid, lineas jsonb, forma_pago text, importe_glovo numeric default null,
                                         cliente text default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_vender(id_cliente, lineas, forma_pago, importe_glovo, cliente) $$;
create or replace function public.pendientes_entregar()
returns jsonb language sql set search_path = '' as $$ select motor.api_pendientes_entregar() $$;
create or replace function public.entregar_pendiente(pendiente_id uuid, producto_id uuid)
returns jsonb language sql set search_path = '' as $$ select motor.api_entregar_pendiente(pendiente_id, producto_id) $$;
create or replace function public.mis_ventas(fecha date default null)
returns jsonb language sql set search_path = '' as $$ select motor.api_mis_ventas(fecha) $$;
create or replace function public.anular_venta(venta_id uuid, motivo text)
returns jsonb language sql set search_path = '' as $$ select motor.api_anular_venta(venta_id, motivo) $$;
create or replace function public.pedir_anulacion(id_cliente uuid, venta_id uuid, motivo text, venta_correcta jsonb default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_pedir_anulacion(id_cliente, venta_id, motivo, venta_correcta) $$;
create or replace function public.decidir_anulacion(solicitud_id uuid, aprobar boolean, nota text default null)
returns jsonb language sql set search_path = '' as $$ select motor.api_decidir_anulacion(solicitud_id, aprobar, nota) $$;
create or replace function public.solicitudes_ventas_pendientes()
returns jsonb language sql set search_path = '' as $$ select motor.api_solicitudes_ventas_pendientes() $$;

revoke execute on all functions in schema motor from public;
grant execute on function
  motor.api_catalogo_venta(), motor.api_precio_venta(jsonb, text, numeric),
  motor.api_vender(uuid, jsonb, text, numeric, text), motor.api_pendientes_entregar(),
  motor.api_entregar_pendiente(uuid, uuid), motor.api_mis_ventas(date), motor.api_anular_venta(uuid, text),
  motor.api_pedir_anulacion(uuid, uuid, text, jsonb), motor.api_decidir_anulacion(uuid, boolean, text),
  motor.api_solicitudes_ventas_pendientes()
to authenticated;
revoke execute on function
  public.catalogo_venta(), public.precio_venta(jsonb, text, numeric), public.vender(uuid, jsonb, text, numeric, text),
  public.pendientes_entregar(), public.entregar_pendiente(uuid, uuid), public.mis_ventas(date),
  public.anular_venta(uuid, text), public.pedir_anulacion(uuid, uuid, text, jsonb),
  public.decidir_anulacion(uuid, boolean, text), public.solicitudes_ventas_pendientes()
from public, anon;
grant execute on function
  public.catalogo_venta(), public.precio_venta(jsonb, text, numeric), public.vender(uuid, jsonb, text, numeric, text),
  public.pendientes_entregar(), public.entregar_pendiente(uuid, uuid), public.mis_ventas(date),
  public.anular_venta(uuid, text), public.pedir_anulacion(uuid, uuid, text, jsonb),
  public.decidir_anulacion(uuid, boolean, text), public.solicitudes_ventas_pendientes()
to authenticated;
