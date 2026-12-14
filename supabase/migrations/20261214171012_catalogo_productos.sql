-- T-0020 · Tarea 48 · Catálogo de productos, precios y packs (decisión del propietario del 14/12/2026).
-- Las tiendas dejarán las plantillas de Sheets y apuntarán cada venta en la tablet (T-0021). Antes, el catálogo vive en la
-- base de datos y lo lleva Administración desde el panel: categorías, formatos con precio, productos y packs. Activar y
-- desactivar; nada se borra. Solo el catálogo: no cambia nada de lo que funciona hoy (productos_tienda, lecturas_sheets,
-- repartos, atascados, peticiones, pedidos de cliente, muestras y tienda_hoy siguen igual).
-- Nombres: se comparan sin mayúsculas y sin ningún espacio («4g» y «4 g» son el mismo) y se guardan como los escriben,
-- sin los espacios de los extremos. Precios en euros con IVA (PVP), dos decimales.
-- Tablas sin acceso directo para escribir (como compras y casos_tienda): solo Administración las lee; todo por funciones.
-- Deshacer: 20261214171012 no tiene nada que dependa de ella todavía; borrar las funciones public.catalogo_productos,
-- public.guardar_categoria, public.guardar_formato, public.guardar_producto, public.guardar_pack, las motor.*catalogo*,
-- motor.guardar_*_de, motor.api_* de estas, y las tablas public.catalogo_* (drop table … cascade).

-- ---------------------------------------------------------------------------
-- 1. Tablas
-- ---------------------------------------------------------------------------
create table public.catalogo_categorias (
  id              uuid primary key default gen_random_uuid(),
  nombre          text not null check (nombre ~ '\S' and nombre !~ '^\s|\s$'),
  orden           integer not null default 100,
  activa          boolean not null default true,
  actualizada_en  timestamptz not null default now(),
  actualizada_por uuid references public.personas (id)
);
comment on table public.catalogo_categorias is
  'Catálogo (T-0020 · Tarea 48): categorías de producto. Quitar = desactivar (activa = false).';
create unique index catalogo_categorias_nombre_idx on public.catalogo_categorias ((lower(regexp_replace(nombre, '\s', '', 'g'))));
create index catalogo_categorias_actualizada_por_idx on public.catalogo_categorias (actualizada_por);

create table public.catalogo_formatos (
  id                 uuid primary key default gen_random_uuid(),
  categoria_id       uuid not null references public.catalogo_categorias (id),
  nombre             text not null check (nombre ~ '\S' and nombre !~ '^\s|\s$'),
  precio             numeric(10, 2) check (precio >= 0),
  precio_complemento numeric(10, 2) check (precio_complemento >= 0),
  orden              integer not null default 100,
  activo             boolean not null default true,
  actualizado_en     timestamptz not null default now(),
  actualizado_por    uuid references public.personas (id),
  check (precio_complemento is null or (precio is not null and precio_complemento <= precio))
);
comment on table public.catalogo_formatos is
  'Catálogo: formatos de cada categoría («4g», «10g», «unidad»…) con su precio (PVP con IVA) y su precio de complemento. Quitar = desactivar.';
create unique index catalogo_formatos_nombre_idx
  on public.catalogo_formatos (categoria_id, (lower(regexp_replace(nombre, '\s', '', 'g'))));
create index catalogo_formatos_actualizado_por_idx on public.catalogo_formatos (actualizado_por);

create table public.catalogo_productos (
  id              uuid primary key default gen_random_uuid(),
  categoria_id    uuid not null references public.catalogo_categorias (id),
  nombre          text not null check (nombre ~ '\S' and nombre !~ '^\s|\s$'),
  estado          text not null check (estado in ('venta', 'regalo', 'desactivado')),
  orden           integer not null default 100,
  actualizado_en  timestamptz not null default now(),
  actualizado_por uuid references public.personas (id)
);
comment on table public.catalogo_productos is
  'Catálogo: productos (variedades). estado: venta (a la venta), regalo (solo regalo) o desactivado. No se borran.';
create unique index catalogo_productos_nombre_idx on public.catalogo_productos ((lower(regexp_replace(nombre, '\s', '', 'g'))));
create index catalogo_productos_categoria_idx on public.catalogo_productos (categoria_id);
create index catalogo_productos_actualizado_por_idx on public.catalogo_productos (actualizado_por);

create table public.catalogo_producto_formatos (
  id                 uuid primary key default gen_random_uuid(),
  producto_id        uuid not null references public.catalogo_productos (id),
  formato_id         uuid not null references public.catalogo_formatos (id),
  precio             numeric(10, 2) check (precio >= 0),
  precio_complemento numeric(10, 2) check (precio_complemento >= 0),
  activo             boolean not null default true,
  unique (producto_id, formato_id)
);
comment on table public.catalogo_producto_formatos is
  'Catálogo: formatos de cada producto, con precio propio opcional (si no, el del formato de la categoría). Quitar = desactivar.';
create index catalogo_producto_formatos_formato_idx on public.catalogo_producto_formatos (formato_id);

create table public.catalogo_packs (
  id              uuid primary key default gen_random_uuid(),
  nombre          text not null check (nombre ~ '\S' and nombre !~ '^\s|\s$'),
  precio          numeric(10, 2) not null check (precio > 0),
  orden           integer not null default 100,
  activo          boolean not null default true,
  actualizado_en  timestamptz not null default now(),
  actualizado_por uuid references public.personas (id)
);
comment on table public.catalogo_packs is 'Catálogo: packs con su precio. Quitar = desactivar.';
create unique index catalogo_packs_nombre_idx on public.catalogo_packs ((lower(regexp_replace(nombre, '\s', '', 'g'))));
create index catalogo_packs_actualizado_por_idx on public.catalogo_packs (actualizado_por);

create table public.catalogo_pack_cajas (
  id         uuid primary key default gen_random_uuid(),
  pack_id    uuid not null references public.catalogo_packs (id) on delete cascade,
  formato_id uuid not null references public.catalogo_formatos (id),
  cantidad   integer not null check (cantidad between 1 and 10),
  orden      integer not null default 100,
  unique (pack_id, formato_id)
);
comment on table public.catalogo_pack_cajas is
  'Catálogo: cajas de cada pack (formato, que lleva la categoría, y cantidad). Nunca la variedad: la elige la tienda al vender.';
create index catalogo_pack_cajas_formato_idx on public.catalogo_pack_cajas (formato_id);

-- Sin acceso directo: nadie escribe en ellas; solo Administración las lee. Todo por funciones.
do $$
declare t text;
begin
  foreach t in array array['catalogo_categorias', 'catalogo_formatos', 'catalogo_productos', 'catalogo_producto_formatos',
                           'catalogo_packs', 'catalogo_pack_cajas'] loop
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy lectura on public.%I for select to authenticated using ((select motor.es_admin()))', t);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Ayudas
-- ---------------------------------------------------------------------------
-- Nombre como se guarda: sin los espacios de los extremos; null si queda vacío.
create or replace function motor.catalogo_nombre(p_nombre text)
returns text language sql immutable set search_path = '' as $$
  select nullif(regexp_replace(p_nombre, '^\s+|\s+$', '', 'g'), '')
$$;

-- Nombre para comparar: sin mayúsculas y sin ningún espacio (el mismo que usan los índices únicos).
create or replace function motor.catalogo_clave(p_nombre text)
returns text language sql immutable set search_path = '' as $$
  select lower(regexp_replace(p_nombre, '\s', '', 'g'))
$$;

-- Error de un precio (null si vale): en euros, no negativo, con dos decimales como mucho.
create or replace function motor.catalogo_error_precio(p_precio numeric, p_que text)
returns jsonb language sql immutable set search_path = '' as $$
  select case
    when p_precio is null then null
    when p_precio < 0 then motor.error('DATOS_NO_VALIDOS', 'El ' || p_que || ' no puede ser negativo.')
    when p_precio <> round(p_precio, 2) then motor.error('DATOS_NO_VALIDOS', 'El ' || p_que || ' va en euros, con dos decimales como mucho.')
    when p_precio >= 100000000 then motor.error('DATOS_NO_VALIDOS', 'El ' || p_que || ' es demasiado alto.')
  end
$$;

-- Precio de un elemento de una lista (formatos o cajas) de jsonb: número o null; error si es otra cosa.
create or replace function motor.catalogo_numero(p_valor jsonb)
returns numeric language sql immutable set search_path = '' as $$
  select case when p_valor is null or jsonb_typeof(p_valor) = 'null' then null
              when jsonb_typeof(p_valor) = 'number' then (p_valor #>> '{}')::numeric end
$$;

create or replace function motor.catalogo_uuid(p_valor jsonb)
returns uuid language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p_valor) = 'string'
               and (p_valor #>> '{}') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then (p_valor #>> '{}')::uuid end
$$;

-- Quién usa una categoría o un formato (productos a la venta y packs activos), para no dejar desactivarlos.
-- Devuelve el texto «el producto «X»» / «el pack «Y»» (el primero en su orden) y cuántos más hay, o null.
create or replace function motor.catalogo_quien_usa(p_categoria uuid, p_formato uuid)
returns jsonb language sql stable set search_path = '' as $$
  with usos as (
    select 1 as tipo, p.orden, p.nombre, 'el producto «' || p.nombre || '»' as texto
      from public.catalogo_productos p
     where p.estado = 'venta'
       and ((p_categoria is not null and p.categoria_id = p_categoria)
            or (p_formato is not null and exists (select 1 from public.catalogo_producto_formatos pf
                                                   where pf.producto_id = p.id and pf.formato_id = p_formato and pf.activo)))
    union all
    select 2, k.orden, k.nombre, 'el pack «' || k.nombre || '»'
      from public.catalogo_packs k
     where k.activo
       and exists (select 1 from public.catalogo_pack_cajas c join public.catalogo_formatos f on f.id = c.formato_id
                    where c.pack_id = k.id
                      and ((p_categoria is not null and f.categoria_id = p_categoria)
                           or (p_formato is not null and c.formato_id = p_formato)))
  )
  select case when count(*) > 0 then jsonb_build_object(
           'texto', (array_agg(texto order by tipo, orden, nombre))[1],
           'mas', count(*) - 1,
           'usado_por', jsonb_agg(texto order by tipo, orden, nombre)) end
    from usos
$$;

create or replace function motor.catalogo_error_en_uso(p_que text, p_pronombre text, p_usos jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select motor.error('ESTADO_NO_VALIDO',
    'No se puede desactivar ' || p_que || ': ' || p_pronombre || ' usa ' || (p_usos ->> 'texto')
      || case when (p_usos ->> 'mas')::int = 1 then ' y 1 más'
              when (p_usos ->> 'mas')::int > 1 then ' y ' || (p_usos ->> 'mas') || ' más' else '' end || '.',
    jsonb_build_object('usado_por', p_usos -> 'usado_por'))
$$;

-- ---------------------------------------------------------------------------
-- 3. El catálogo entero (incluido lo desactivado), con los precios que valen ya calculados
-- ---------------------------------------------------------------------------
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
                          'formato_id', f.id, 'categoria', c.nombre, 'formato', f.nombre, 'cantidad', b.cantidad)
                          order by b.orden, c.orden, f.orden)
                   from public.catalogo_pack_cajas b
                   join public.catalogo_formatos f on f.id = b.formato_id
                   join public.catalogo_categorias c on c.id = f.categoria_id
                  where b.pack_id = k.id), '[]'::jsonb))
             order by k.orden, k.nombre)
        from public.catalogo_packs k), '[]'::jsonb))
$$;

-- ---------------------------------------------------------------------------
-- 4. Guardar: sin id crea; con id cambia. Devuelven el catálogo entero actualizado.
-- ---------------------------------------------------------------------------
create or replace function motor.guardar_categoria_de(
  p_persona uuid, p_id uuid, p_nombre text, p_orden integer, p_activa boolean)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_nombre text := motor.catalogo_nombre(p_nombre);
  c public.catalogo_categorias;
  v_usos jsonb;
begin
  if p_id is not null then
    select * into c from public.catalogo_categorias where id = p_id for update;
    if c.id is null then
      return motor.error('NO_ENCONTRADO', 'Esa categoría no está en el catálogo.');
    end if;
  end if;
  if v_nombre is null then
    return motor.error('DATOS_NO_VALIDOS', 'Escribe el nombre de la categoría.');
  end if;
  if exists (select 1 from public.catalogo_categorias x
              where motor.catalogo_clave(x.nombre) = motor.catalogo_clave(v_nombre) and x.id is distinct from p_id) then
    return motor.error('DATOS_NO_VALIDOS', 'Ya hay una categoría con ese nombre.');
  end if;
  if p_id is not null and c.activa and p_activa is false then
    v_usos := motor.catalogo_quien_usa(c.id, null);
    if v_usos is not null then
      return motor.catalogo_error_en_uso('la categoría «' || c.nombre || '»', 'la', v_usos);
    end if;
  end if;
  if p_id is null then
    insert into public.catalogo_categorias (nombre, orden, activa, actualizada_en, actualizada_por)
    values (v_nombre, coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.catalogo_categorias)),
            coalesce(p_activa, true), now(), p_persona)
    returning * into c;
  else
    update public.catalogo_categorias
       set nombre = v_nombre, orden = coalesce(p_orden, orden), activa = coalesce(p_activa, activa),
           actualizada_en = now(), actualizada_por = p_persona
     where id = p_id
    returning * into c;
  end if;
  perform motor.registrar('categoria_guardada', p_persona, null, null,
    jsonb_build_object('categoria', c.id, 'nombre', c.nombre, 'activa', c.activa, 'nueva', p_id is null));
  return motor.catalogo_productos_de();
end;
$$;

create or replace function motor.guardar_formato_de(
  p_persona uuid, p_id uuid, p_categoria_id uuid, p_nombre text, p_precio numeric, p_precio_complemento numeric,
  p_orden integer, p_activo boolean)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_nombre text := motor.catalogo_nombre(p_nombre);
  f public.catalogo_formatos;
  v_antes public.catalogo_formatos;
  v_categoria public.catalogo_categorias;
  v_error jsonb;
  v_usos jsonb;
  v_producto text;
begin
  if p_id is not null then
    select * into v_antes from public.catalogo_formatos where id = p_id for update;
    if v_antes.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese formato no está en el catálogo.');
    end if;
  end if;
  select * into v_categoria from public.catalogo_categorias where id = coalesce(p_categoria_id, v_antes.categoria_id);
  if v_categoria.id is null then
    return motor.error(case when p_categoria_id is null then 'DATOS_NO_VALIDOS' else 'NO_ENCONTRADO' end,
                       case when p_categoria_id is null then 'Elige la categoría del formato.'
                            else 'Esa categoría no está en el catálogo.' end);
  end if;
  if p_id is not null and v_categoria.id <> v_antes.categoria_id then
    return motor.error('DATOS_NO_VALIDOS', 'Un formato no puede cambiar de categoría: crea uno nuevo en la otra.');
  end if;
  if v_nombre is null then
    return motor.error('DATOS_NO_VALIDOS', 'Escribe el nombre del formato.');
  end if;
  if exists (select 1 from public.catalogo_formatos x
              where x.categoria_id = v_categoria.id and motor.catalogo_clave(x.nombre) = motor.catalogo_clave(v_nombre)
                and x.id is distinct from p_id) then
    return motor.error('DATOS_NO_VALIDOS', 'Ya hay un formato con ese nombre en ' || v_categoria.nombre || '.');
  end if;
  v_error := coalesce(motor.catalogo_error_precio(p_precio, 'precio'),
                      motor.catalogo_error_precio(p_precio_complemento, 'precio de complemento'));
  if v_error is not null then return v_error; end if;
  if p_precio_complemento is not null and p_precio is null then
    return motor.error('DATOS_NO_VALIDOS', 'Pon también el precio: el de complemento no puede ir sin él.');
  end if;
  if p_precio_complemento > p_precio then
    return motor.error('DATOS_NO_VALIDOS', 'El precio de complemento no puede ser mayor que el precio.');
  end if;
  if p_id is not null then
    -- Desactivar: no si lo usa un producto a la venta o un pack activo.
    if v_antes.activo and p_activo is false then
      v_usos := motor.catalogo_quien_usa(null, v_antes.id);
      if v_usos is not null then
        return motor.catalogo_error_en_uso('el formato «' || v_antes.nombre || '»', 'lo', v_usos);
      end if;
    end if;
    -- Los productos a la venta que toman el precio de la categoría siguen necesitando uno.
    if p_precio is null then
      select p.nombre into v_producto
        from public.catalogo_producto_formatos pf join public.catalogo_productos p on p.id = pf.producto_id
       where pf.formato_id = p_id and pf.activo and p.estado = 'venta' and pf.precio is null
       order by p.orden, p.nombre limit 1;
      if v_producto is not null then
        return motor.error('DATOS_NO_VALIDOS', 'No se puede quitar el precio: «' || v_producto
          || '» está a la venta y no tiene precio propio en ' || v_nombre || '. Pon precio a «' || v_producto
          || '» o márcalo como Solo regalo.');
      end if;
    end if;
    -- El complemento que vale en cada producto no puede pasar del precio que vale.
    select p.nombre into v_producto
      from public.catalogo_producto_formatos pf join public.catalogo_productos p on p.id = pf.producto_id
     where pf.formato_id = p_id and pf.activo
       and coalesce(pf.precio_complemento, p_precio_complemento) > coalesce(pf.precio, p_precio)
     order by p.orden, p.nombre limit 1;
    if v_producto is not null then
      return motor.error('DATOS_NO_VALIDOS', 'En «' || v_producto
        || '» el precio de complemento quedaría mayor que el precio: cambia antes sus precios propios.');
    end if;
  end if;
  if p_id is null then
    insert into public.catalogo_formatos (categoria_id, nombre, precio, precio_complemento, orden, activo,
                                          actualizado_en, actualizado_por)
    values (v_categoria.id, v_nombre, p_precio, p_precio_complemento,
            coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.catalogo_formatos
                                where categoria_id = v_categoria.id)),
            coalesce(p_activo, true), now(), p_persona)
    returning * into f;
  else
    update public.catalogo_formatos
       set nombre = v_nombre, precio = p_precio, precio_complemento = p_precio_complemento,
           orden = coalesce(p_orden, orden), activo = coalesce(p_activo, activo),
           actualizado_en = now(), actualizado_por = p_persona
     where id = p_id
    returning * into f;
  end if;
  perform motor.registrar('formato_guardado', p_persona, null, null,
    jsonb_build_object('formato', f.id, 'categoria', f.categoria_id, 'nombre', f.nombre, 'activo', f.activo,
                       'nuevo', p_id is null,
                       'precio_anterior', v_antes.precio, 'precio_nuevo', f.precio,
                       'complemento_anterior', v_antes.precio_complemento, 'complemento_nuevo', f.precio_complemento,
                       'cambia_precio', v_antes.precio is distinct from f.precio
                                        or v_antes.precio_complemento is distinct from f.precio_complemento));
  return motor.catalogo_productos_de();
end;
$$;

-- formatos: [{ formato_id, precio, precio_complemento }]; precio null = el de la categoría. La lista sustituye a la
-- anterior: el formato que sale de la lista se desactiva (no se borra).
create or replace function motor.guardar_producto_de(
  p_persona uuid, p_id uuid, p_categoria_id uuid, p_nombre text, p_estado text, p_formatos jsonb, p_orden integer)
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

  if p_id is null then
    insert into public.catalogo_productos (categoria_id, nombre, estado, orden, actualizado_en, actualizado_por)
    values (v_categoria.id, v_nombre, p_estado,
            coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.catalogo_productos
                                where categoria_id = v_categoria.id)),
            now(), p_persona)
    returning * into p;
  else
    update public.catalogo_productos
       set categoria_id = v_categoria.id, nombre = v_nombre, estado = p_estado, orden = coalesce(p_orden, orden),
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
                       'formatos', (select coalesce(jsonb_agg(x ->> 'formato_id'), '[]'::jsonb)
                                      from jsonb_array_elements(v_lista) x),
                       'cambia_precio', jsonb_array_length(v_precios) > 0, 'precios', v_precios));
  return motor.catalogo_productos_de();
end;
$$;

-- cajas: [{ formato_id, cantidad }] (el formato lleva la categoría; nunca la variedad). La lista sustituye a la anterior.
create or replace function motor.guardar_pack_de(
  p_persona uuid, p_id uuid, p_nombre text, p_precio numeric, p_cajas jsonb, p_orden integer, p_activo boolean)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_nombre text := motor.catalogo_nombre(p_nombre);
  k public.catalogo_packs;
  v_antes public.catalogo_packs;
  v_activo boolean;
  v_error jsonb;
  v_x jsonb;
  v_lista jsonb := '[]'::jsonb;
  v_f public.catalogo_formatos;
  v_c public.catalogo_categorias;
  v_id uuid;
  v_cantidad integer;
  v_num numeric;
  v_cajas_antes jsonb;
  v_n integer := 0;
begin
  if p_id is not null then
    select * into v_antes from public.catalogo_packs where id = p_id for update;
    if v_antes.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese pack no está en el catálogo.');
    end if;
  end if;
  v_activo := coalesce(p_activo, v_antes.activo, true);
  if v_nombre is null then
    return motor.error('DATOS_NO_VALIDOS', 'Escribe el nombre del pack.');
  end if;
  if exists (select 1 from public.catalogo_packs x
              where motor.catalogo_clave(x.nombre) = motor.catalogo_clave(v_nombre) and x.id is distinct from p_id) then
    return motor.error('DATOS_NO_VALIDOS', 'Ya hay un pack con ese nombre.');
  end if;
  if p_precio is null or p_precio <= 0 then
    return motor.error('DATOS_NO_VALIDOS', 'Pon el precio del pack.');
  end if;
  v_error := motor.catalogo_error_precio(p_precio, 'precio');
  if v_error is not null then return v_error; end if;
  if coalesce(jsonb_typeof(p_cajas), '') <> 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'Un pack necesita al menos una caja.');
  end if;
  if jsonb_array_length(p_cajas) = 0 then
    return motor.error('DATOS_NO_VALIDOS', 'Un pack necesita al menos una caja.');
  end if;
  for v_x in select value from jsonb_array_elements(p_cajas) loop
    v_id := motor.catalogo_uuid(v_x -> 'formato_id');
    if jsonb_typeof(v_x) <> 'object' or v_id is null then
      return motor.error('DATOS_NO_VALIDOS', 'Elige el formato de cada caja.');
    end if;
    select * into v_f from public.catalogo_formatos where id = v_id;
    if v_f.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese formato no está en el catálogo.');
    end if;
    select * into v_c from public.catalogo_categorias where id = v_f.categoria_id;
    v_num := motor.catalogo_numero(v_x -> 'cantidad');
    if v_num is null or v_num <> trunc(v_num) or v_num not between 1 and 10 then
      return motor.error('CANTIDAD_FUERA_DE_RANGO', 'La cantidad de cada caja va de 1 a 10.');
    end if;
    v_cantidad := v_num::integer;
    if v_lista @> jsonb_build_array(jsonb_build_object('formato_id', v_id)) then
      return motor.error('DATOS_NO_VALIDOS', v_c.nombre || ' ' || v_f.nombre
        || ' está dos veces: pon una sola caja con la cantidad.');
    end if;
    if v_activo and not v_f.activo then
      return motor.error('DATOS_NO_VALIDOS', 'El formato ' || v_c.nombre || ' ' || v_f.nombre || ' está desactivado.');
    end if;
    if v_activo and not v_c.activa then
      return motor.error('DATOS_NO_VALIDOS', 'La categoría «' || v_c.nombre || '» está desactivada.');
    end if;
    v_n := v_n + 1;
    v_lista := v_lista || jsonb_build_array(jsonb_build_object('formato_id', v_id, 'cantidad', v_cantidad, 'orden', v_n * 10));
  end loop;

  if p_id is null then
    insert into public.catalogo_packs (nombre, precio, orden, activo, actualizado_en, actualizado_por)
    values (v_nombre, p_precio, coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.catalogo_packs)),
            v_activo, now(), p_persona)
    returning * into k;
  else
    select coalesce(jsonb_agg(jsonb_build_object('formato_id', b.formato_id, 'cantidad', b.cantidad) order by b.orden), '[]')
      into v_cajas_antes from public.catalogo_pack_cajas b where b.pack_id = p_id;
    update public.catalogo_packs
       set nombre = v_nombre, precio = p_precio, orden = coalesce(p_orden, orden), activo = v_activo,
           actualizado_en = now(), actualizado_por = p_persona
     where id = p_id
    returning * into k;
    delete from public.catalogo_pack_cajas where pack_id = k.id;
  end if;
  insert into public.catalogo_pack_cajas (pack_id, formato_id, cantidad, orden)
  select k.id, (x ->> 'formato_id')::uuid, (x ->> 'cantidad')::integer, (x ->> 'orden')::integer
    from jsonb_array_elements(v_lista) x;
  perform motor.registrar('pack_guardado', p_persona, null, null,
    jsonb_build_object('pack', k.id, 'nombre', k.nombre, 'activo', k.activo, 'nuevo', p_id is null,
                       'precio_anterior', v_antes.precio, 'precio_nuevo', k.precio,
                       'cambia_precio', v_antes.precio is distinct from k.precio,
                       'cajas_anteriores', v_cajas_antes,
                       'cajas', (select jsonb_agg(x - 'orden') from jsonb_array_elements(v_lista) x)));
  return motor.catalogo_productos_de();
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Precarga (idempotente: lo que ya está, por nombre, no se toca)
-- ---------------------------------------------------------------------------
create or replace function motor.precargar_catalogo()
returns void language plpgsql set search_path = '' as $$
declare
  r record;
  v_categoria uuid;
  v_pack uuid;
begin
  for r in select * from (values
      (10, 'Exterior',         10, '3g',     10.00::numeric, null::numeric),
      (10, 'Exterior',         20, '10g',    25.00, null),
      (20, 'Invernadero',      10, '4g',     18.00, null),
      (20, 'Invernadero',      20, '10g',    37.00, null),
      (30, 'High tech',        10, '4g',     22.00, null),
      (30, 'High tech',        20, '10g',    47.00, null),
      (40, 'CBDX',             10, '2g',     13.00, 10.00),
      (40, 'CBDX',             20, '4g',     26.00, null),
      (40, 'CBDX',             30, '10g',    57.00, null),
      (50, 'Aceites y cremas', 10, 'unidad', null,  null),
      (60, 'Vapers',           10, 'unidad', 40.00, null),
      (70, 'Otros',            10, 'unidad', null,  null)) v(c_orden, categoria, f_orden, formato, precio, complemento)
  loop
    insert into public.catalogo_categorias (nombre, orden)
    select r.categoria, r.c_orden
     where not exists (select 1 from public.catalogo_categorias
                        where motor.catalogo_clave(nombre) = motor.catalogo_clave(r.categoria));
    select id into v_categoria from public.catalogo_categorias
     where motor.catalogo_clave(nombre) = motor.catalogo_clave(r.categoria);
    insert into public.catalogo_formatos (categoria_id, nombre, precio, precio_complemento, orden)
    select v_categoria, r.formato, r.precio, r.complemento, r.f_orden
     where not exists (select 1 from public.catalogo_formatos
                        where categoria_id = v_categoria and motor.catalogo_clave(nombre) = motor.catalogo_clave(r.formato));
  end loop;

  for r in select v.orden, v.pack, v.precio, v.cajas from (values
      (10, 'Pack invernadero', 50.00::numeric, '[["Invernadero", "4g", 1], ["Invernadero", "10g", 1]]'::jsonb),
      (20, 'Pack high tech',   65.00, '[["High tech", "4g", 1], ["High tech", "10g", 1]]'),
      (30, 'Pack CBDX',        80.00, '[["CBDX", "4g", 1], ["CBDX", "10g", 1]]'),
      (40, 'Pack mixto',       50.00, '[["Invernadero", "4g", 1], ["High tech", "4g", 2]]'),
      (50, 'Pack mixto CBDX',  54.00, '[["Invernadero", "4g", 1], ["High tech", "4g", 1], ["CBDX", "4g", 1]]'),
      (60, '2 vapers',         59.00, '[["Vapers", "unidad", 2]]')) v(orden, pack, precio, cajas)
  loop
    continue when exists (select 1 from public.catalogo_packs where motor.catalogo_clave(nombre) = motor.catalogo_clave(r.pack));
    insert into public.catalogo_packs (nombre, precio, orden) values (r.pack, r.precio, r.orden) returning id into v_pack;
    insert into public.catalogo_pack_cajas (pack_id, formato_id, cantidad, orden)
    select v_pack, f.id, (x.value ->> 2)::integer, x.ordinality * 10
      from jsonb_array_elements(r.cajas) with ordinality x
      join public.catalogo_categorias c on motor.catalogo_clave(c.nombre) = motor.catalogo_clave(x.value ->> 0)
      join public.catalogo_formatos f on f.categoria_id = c.id and motor.catalogo_clave(f.nombre) = motor.catalogo_clave(x.value ->> 1);
  end loop;
end;
$$;
comment on function motor.precargar_catalogo() is
  'Precarga del catálogo (T-0020 · Tarea 48): categorías, formatos con precio y packs. Idempotente. Solo la usan la migración y la prueba 52.';

select motor.precargar_catalogo();

-- ---------------------------------------------------------------------------
-- 6. Funciones para el panel (solo Administración)
-- ---------------------------------------------------------------------------
create or replace function motor.api_catalogo_productos()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.catalogo_productos_de();
end; $$;

create or replace function motor.api_guardar_categoria(p_id uuid, p_nombre text, p_orden integer, p_activa boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_categoria_de(auth.uid(), p_id, p_nombre, p_orden, p_activa);
end; $$;

create or replace function motor.api_guardar_formato(
  p_id uuid, p_categoria_id uuid, p_nombre text, p_precio numeric, p_precio_complemento numeric, p_orden integer,
  p_activo boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_formato_de(auth.uid(), p_id, p_categoria_id, p_nombre, p_precio, p_precio_complemento, p_orden, p_activo);
end; $$;

create or replace function motor.api_guardar_producto(
  p_id uuid, p_categoria_id uuid, p_nombre text, p_estado text, p_formatos jsonb, p_orden integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_producto_de(auth.uid(), p_id, p_categoria_id, p_nombre, p_estado, p_formatos, p_orden);
end; $$;

create or replace function motor.api_guardar_pack(
  p_id uuid, p_nombre text, p_precio numeric, p_cajas jsonb, p_orden integer, p_activo boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_pack_de(auth.uid(), p_id, p_nombre, p_precio, p_cajas, p_orden, p_activo);
end; $$;

create or replace function public.catalogo_productos()
returns jsonb language sql set search_path = '' as $$ select motor.api_catalogo_productos() $$;
create or replace function public.guardar_categoria(
  id uuid default null, nombre text default null, orden integer default null, activa boolean default null)
returns jsonb language sql set search_path = '' as $$ select motor.api_guardar_categoria(id, nombre, orden, activa) $$;
create or replace function public.guardar_formato(
  id uuid default null, categoria_id uuid default null, nombre text default null, precio numeric default null,
  precio_complemento numeric default null, orden integer default null, activo boolean default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_guardar_formato(id, categoria_id, nombre, precio, precio_complemento, orden, activo) $$;
create or replace function public.guardar_producto(
  id uuid default null, categoria_id uuid default null, nombre text default null, estado text default null,
  formatos jsonb default null, orden integer default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_guardar_producto(id, categoria_id, nombre, estado, formatos, orden) $$;
create or replace function public.guardar_pack(
  id uuid default null, nombre text default null, precio numeric default null, cajas jsonb default null,
  orden integer default null, activo boolean default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_guardar_pack(id, nombre, precio, cajas, orden, activo) $$;

revoke execute on all functions in schema motor from public;
grant execute on function
  motor.api_catalogo_productos(), motor.api_guardar_categoria(uuid, text, integer, boolean),
  motor.api_guardar_formato(uuid, uuid, text, numeric, numeric, integer, boolean),
  motor.api_guardar_producto(uuid, uuid, text, text, jsonb, integer),
  motor.api_guardar_pack(uuid, text, numeric, jsonb, integer, boolean)
to authenticated;
revoke execute on function
  public.catalogo_productos(), public.guardar_categoria(uuid, text, integer, boolean),
  public.guardar_formato(uuid, uuid, text, numeric, numeric, integer, boolean),
  public.guardar_producto(uuid, uuid, text, text, jsonb, integer),
  public.guardar_pack(uuid, text, numeric, jsonb, integer, boolean)
from public, anon;
grant execute on function
  public.catalogo_productos(), public.guardar_categoria(uuid, text, integer, boolean),
  public.guardar_formato(uuid, uuid, text, numeric, numeric, integer, boolean),
  public.guardar_producto(uuid, uuid, text, text, jsonb, integer),
  public.guardar_pack(uuid, text, numeric, jsonb, integer, boolean)
to authenticated;
