-- T-0022 · Tarea 51 · Packs con cajas de producto fijo (decisión del propietario del 15/12/2026).
-- Cada caja de un pack puede ser «cualquiera de la categoría» (como hasta ahora: la variedad se elige al vender) o de
-- «producto fijo» (la caja ya trae su producto y al vender no se elige nada). En un mismo pack se pueden mezclar.
--   1. Catálogo: catalogo_pack_cajas.producto_id (null = cualquiera); la caja es única por pack, formato y producto.
--      guardar_pack acepta producto_id en cada caja: de la categoría del formato y con ese formato activo; en un pack
--      activo, además, a la venta. catalogo_productos() trae producto_id y producto en cada caja. Un producto que es
--      caja fija de un pack activo no se puede desactivar, pasar a solo regalo, cambiar de categoría ni quitarle ese
--      formato (el error dice qué pack lo usa).
--   2. Ventas: catalogo_venta() marca la caja fija (fija, producto_id), con su producto como única variedad.
--      precio_venta, vender y pedir_anulacion solo aceptan ese producto en esa caja. Puede quedar pendiente y, al
--      entregarla, solo vale ese producto (respuesta del propietario del 15/12/2026): venta_lineas.producto_fijo.
-- Los packs precargados no cambian (todas sus cajas, «cualquiera»). No se toca nada más.
-- Deshacer: volver a crear motor.catalogo_productos_de, motor.guardar_producto_de y motor.guardar_pack_de
-- (20261214171012) y motor.catalogo_venta_de, motor.calcular_venta, motor.guardar_venta, motor.pendientes_entregar_de y
-- motor.entregar_pendiente_de (20261214180012) como estaban; borrar motor.catalogo_packs_con_producto,
-- motor.catalogo_error_producto_en_pack y motor.variedades_entrega_linea; borrar las cajas con producto, el índice y la
-- columna catalogo_pack_cajas.producto_id y volver a poner unique (pack_id, formato_id); borrar la restricción y la
-- columna venta_lineas.producto_fijo.

-- ---------------------------------------------------------------------------
-- 1. Columnas
-- ---------------------------------------------------------------------------
alter table public.catalogo_pack_cajas add column producto_id uuid references public.catalogo_productos (id);
alter table public.catalogo_pack_cajas drop constraint catalogo_pack_cajas_pack_id_formato_id_key;
alter table public.catalogo_pack_cajas
  add constraint catalogo_pack_cajas_pack_formato_producto_key unique nulls not distinct (pack_id, formato_id, producto_id);
create index catalogo_pack_cajas_producto_idx on public.catalogo_pack_cajas (producto_id);
comment on table public.catalogo_pack_cajas is
  'Catálogo: cajas de cada pack (formato, que lleva la categoría, y cantidad). producto_id: null = cualquiera de la '
  'categoría (la variedad se elige al vender); si va, la caja es de ese producto (T-0022 · Tarea 51).';

alter table public.venta_lineas add column producto_fijo boolean not null default false;
alter table public.venta_lineas
  add constraint venta_lineas_producto_fijo_check check (not producto_fijo or tipo = 'pack_caja');
comment on column public.venta_lineas.producto_fijo is
  'T-0022 · Tarea 51: caja fija de un pack. Si queda pendiente, al entregarla solo vale ese producto.';

-- ---------------------------------------------------------------------------
-- 2. Ayudas
-- ---------------------------------------------------------------------------
-- Packs activos con una caja fija de ese producto (de ese formato, si se da): { texto, mas, usado_por } o null.
create or replace function motor.catalogo_packs_con_producto(p_producto uuid, p_formato uuid)
returns jsonb language sql stable set search_path = '' as $$
  with usos as (
    select k.orden, k.nombre, 'el pack «' || k.nombre || '»' as texto
      from public.catalogo_packs k
     where k.activo
       and exists (select 1 from public.catalogo_pack_cajas c
                    where c.pack_id = k.id and c.producto_id = p_producto
                      and (p_formato is null or c.formato_id = p_formato))
  )
  select case when count(*) > 0 then jsonb_build_object(
           'texto', (array_agg(texto order by orden, nombre))[1],
           'mas', count(*) - 1,
           'usado_por', jsonb_agg(texto order by orden, nombre)) end
    from usos
$$;

-- «No se puede desactivar «X»: lo usa el pack «Y» y 1 más.» (con usado_por, como catalogo_error_en_uso).
create or replace function motor.catalogo_error_producto_en_pack(p_accion text, p_usos jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select motor.error('ESTADO_NO_VALIDO',
    'No se puede ' || p_accion || ': lo usa ' || (p_usos ->> 'texto')
      || case when (p_usos ->> 'mas')::int = 1 then ' y 1 más'
              when (p_usos ->> 'mas')::int > 1 then ' y ' || (p_usos ->> 'mas') || ' más' else '' end || '.',
    jsonb_build_object('usado_por', p_usos -> 'usado_por'))
$$;

-- Variedades que se pueden entregar por una caja pendiente: la caja fija de un pack, solo su producto; las demás, como
-- motor.variedades_entrega.
create or replace function motor.variedades_entrega_linea(l public.venta_lineas)
returns jsonb language sql stable set search_path = '' as $$
  select case when l.producto_fijo
              then coalesce((select jsonb_build_array(jsonb_build_object('producto_id', p.id, 'nombre', p.nombre))
                               from public.catalogo_productos p where p.id = l.producto_id), '[]'::jsonb)
              else motor.variedades_entrega(l.producto_id, l.formato_id) end
$$;

-- ---------------------------------------------------------------------------
-- 3. Catálogo (Tarea 48): funciones que se rehacen (solo lo marcado «T-0022 · Tarea 51»)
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

-- cajas: [{ formato_id, cantidad, producto_id }] (el formato lleva la categoría). producto_id (T-0022 · Tarea 51):
-- sin él o null, cualquiera de la categoría (la variedad se elige al vender); con él, caja de ese producto. La lista
-- sustituye a la anterior.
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
  v_p public.catalogo_productos;
  v_prod uuid;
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
    -- T-0022 · Tarea 51: caja de producto fijo (producto_id) o cualquiera de la categoría (sin producto_id o null).
    v_p := null;
    v_prod := null;
    if coalesce(jsonb_typeof(v_x -> 'producto_id'), 'null') <> 'null' then
      v_prod := motor.catalogo_uuid(v_x -> 'producto_id');
      if v_prod is null then
        return motor.error('DATOS_NO_VALIDOS', 'El producto de la caja no es válido.');
      end if;
      select * into v_p from public.catalogo_productos where id = v_prod;
      if v_p.id is null then
        return motor.error('NO_ENCONTRADO', 'Ese producto no está en el catálogo.');
      end if;
      if v_p.categoria_id <> v_f.categoria_id then
        return motor.error('DATOS_NO_VALIDOS', '«' || v_p.nombre || '» no es de ' || v_c.nombre || ': en una caja de '
          || v_c.nombre || ' ' || v_f.nombre || ' solo va un producto de ' || v_c.nombre || '.');
      end if;
      if not exists (select 1 from public.catalogo_producto_formatos pf
                      where pf.producto_id = v_p.id and pf.formato_id = v_f.id and pf.activo) then
        return motor.error('DATOS_NO_VALIDOS', '«' || v_p.nombre || '» no tiene el formato ' || v_f.nombre || '.');
      end if;
      if v_activo and v_p.estado <> 'venta' then
        return motor.error('DATOS_NO_VALIDOS', '«' || v_p.nombre
          || '» no está a la venta: en un pack activo, cada caja fija tiene que ser de un producto a la venta.');
      end if;
    end if;
    if v_lista @> jsonb_build_array(jsonb_build_object('formato_id', v_id, 'producto_id', v_prod)) then
      return motor.error('DATOS_NO_VALIDOS', coalesce('«' || v_p.nombre || '» (' || v_c.nombre || ' ' || v_f.nombre || ')',
                                                      v_c.nombre || ' ' || v_f.nombre)
        || ' está dos veces: pon una sola caja con la cantidad.');
    end if;
    if v_activo and not v_f.activo then
      return motor.error('DATOS_NO_VALIDOS', 'El formato ' || v_c.nombre || ' ' || v_f.nombre || ' está desactivado.');
    end if;
    if v_activo and not v_c.activa then
      return motor.error('DATOS_NO_VALIDOS', 'La categoría «' || v_c.nombre || '» está desactivada.');
    end if;
    v_n := v_n + 1;
    v_lista := v_lista || jsonb_build_array(jsonb_build_object('formato_id', v_id, 'cantidad', v_cantidad,
                                                               'producto_id', v_prod, 'orden', v_n * 10));
  end loop;

  if p_id is null then
    insert into public.catalogo_packs (nombre, precio, orden, activo, actualizado_en, actualizado_por)
    values (v_nombre, p_precio, coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.catalogo_packs)),
            v_activo, now(), p_persona)
    returning * into k;
  else
    select coalesce(jsonb_agg(jsonb_build_object('formato_id', b.formato_id, 'cantidad', b.cantidad,
                                                 'producto_id', b.producto_id) order by b.orden), '[]')
      into v_cajas_antes from public.catalogo_pack_cajas b where b.pack_id = p_id;
    update public.catalogo_packs
       set nombre = v_nombre, precio = p_precio, orden = coalesce(p_orden, orden), activo = v_activo,
           actualizado_en = now(), actualizado_por = p_persona
     where id = p_id
    returning * into k;
    delete from public.catalogo_pack_cajas where pack_id = k.id;
  end if;
  insert into public.catalogo_pack_cajas (pack_id, formato_id, cantidad, orden, producto_id)
  select k.id, (x ->> 'formato_id')::uuid, (x ->> 'cantidad')::integer, (x ->> 'orden')::integer,
         (x ->> 'producto_id')::uuid  -- T-0022 · Tarea 51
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
-- 4. Ventas (Tarea 49): funciones que se rehacen (solo lo marcado «T-0022 · Tarea 51»)
-- ---------------------------------------------------------------------------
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
                        -- T-0022 · Tarea 51: caja fija; su producto es la única variedad (la tablet no pregunta).
                        'fija', b.producto_id is not null, 'producto_id', b.producto_id,
                        'variedades', coalesce((
                          select jsonb_agg(jsonb_build_object('producto_id', p.id, 'nombre', p.nombre) order by p.orden, p.nombre)
                            from public.catalogo_productos p
                           where p.categoria_id = c.id and p.estado = 'venta'
                             and (b.producto_id is null or p.id = b.producto_id)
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
                          where b.pack_id = k.id
                            and (not (f.activo and c.activa)
                                 -- T-0022 · Tarea 51: ni con una caja fija cuyo producto no se pueda vender en ese formato.
                                 or (b.producto_id is not null
                                     and not exists (select 1 from public.catalogo_productos p
                                                      where p.id = b.producto_id and p.estado = 'venta'
                                                        and exists (select 1 from motor.formatos_vendibles(p.id) v
                                                                     where v.formato_id = f.id)))))), '[]'::jsonb));
end;
$$;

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
  v_fijas jsonb;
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
      -- T-0022 · Tarea 51: las cajas fijas del pack ({ formato_id, producto_id, n, nombre }).
      select coalesce(jsonb_agg(jsonb_build_object('formato_id', b2.formato_id, 'producto_id', b2.producto_id,
                                                   'n', b2.cantidad, 'nombre', p.nombre) order by b2.orden), '[]'::jsonb)
        into v_fijas
        from public.catalogo_pack_cajas b2 join public.catalogo_productos p on p.id = b2.producto_id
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
      -- T-0022 · Tarea 51: en las cajas fijas solo vale su producto; las primeras que lo traen quedan como fijas.
      for b in select value from jsonb_array_elements(v_fijas) loop
        if (select count(*) from jsonb_array_elements(v_cajas) e
             where e ->> 'formato_id' = b ->> 'formato_id' and e ->> 'producto_id' = b ->> 'producto_id') < (b ->> 'n')::int then
          return motor.error('DATOS_NO_VALIDOS', 'En el pack «' || k.nombre || '» va «' || (b ->> 'nombre')
                             || '»: esa caja no se cambia por otra variedad.', jsonb_build_object('linea', i));
        end if;
      end loop;
      select jsonb_agg(s.v || jsonb_build_object('fija', s.rn <= s.nf) order by s.o) into v_cajas
        from (select e.value as v, e.ordinality as o,
                     row_number() over (partition by e.value ->> 'formato_id', e.value ->> 'producto_id' order by e.ordinality) as rn,
                     coalesce((select sum((fx ->> 'n')::int) from jsonb_array_elements(v_fijas) fx
                                where fx ->> 'formato_id' = e.value ->> 'formato_id'
                                  and fx ->> 'producto_id' = e.value ->> 'producto_id'), 0) as nf
                from jsonb_array_elements(v_cajas) with ordinality e) s;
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
                                       pendiente, entrega, producto_fijo)
      values (v_venta, v_linea, v_orden_hija, 'pack_caja', (b ->> 'producto_id')::uuid, (b ->> 'formato_id')::uuid, 1, 0,
              b ->> 'texto', (b ->> 'pendiente')::boolean, case when (b ->> 'pendiente')::boolean then 'pendiente' end,
              coalesce((b ->> 'fija')::boolean, false))  -- T-0022 · Tarea 51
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
             'formato_id', l.formato_id,
             -- T-0022 · Tarea 51: la caja fija de un pack solo se entrega con su producto (la tablet no pregunta).
             'fija', l.producto_fijo, 'variedades', motor.variedades_entrega_linea(l))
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
  -- T-0022 · Tarea 51: la caja fija de un pack solo se entrega con su producto.
  if l.producto_fijo and p_producto is distinct from l.producto_id then
    return motor.error('DATOS_NO_VALIDOS', 'Esta caja es de «' || (select p.nombre from public.catalogo_productos p where p.id = l.producto_id)
                       || '»: no se cambia por otra variedad.');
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

revoke execute on all functions in schema motor from public;
