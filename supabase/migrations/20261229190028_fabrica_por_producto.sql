-- T-0032 — «Se fabrica con materias primas» por producto, no por categoría (propietario, 29/12/2026).
--
-- «Lemoncello CBDX» es flor, va en la categoría CBDX y no se fabrica: «Añadir entrada» no le puede pedir materias primas.
--   1. catalogo_productos.se_fabrica_con_materias_primas. Los que ya existen, lo de su categoría; Lemoncello CBDX, no.
--   2. El dato de la categoría se queda solo como valor de los productos nuevos si no se dice otra cosa. Cambiarlo en la
--      categoría no toca los productos que ya existen.
--   3. opciones_entrada_almacen (con_materias_primas) y anadir_entrada_almacen usan el del producto.
--   4. guardar_producto lo acepta (sin mandarlo: el producto se queda como estaba; nuevo, el de su categoría),
--      catalogo_productos lo devuelve y el registro guarda el de antes y el nuevo.
-- Lo demás de esas funciones, igual que estaba.
--
-- Deshacer: guardar_producto, api_guardar_producto, guardar_producto_de y catalogo_productos_de, de 20261216100012;
-- opciones_entrada_almacen_de y anadir_entrada_almacen_de, de 20261222200012; y quitar la columna.

alter table public.catalogo_productos
  add column se_fabrica_con_materias_primas boolean not null default false;
comment on column public.catalogo_productos.se_fabrica_con_materias_primas is
  'T-0032: su granel se fabrica con materias primas. La entrada de granel pide cuánto se ha usado de cada una y lo '
  'descuenta. guardar_producto pone el de su categoría al crearlo si no se dice otra cosa.';
comment on column public.catalogo_categorias.se_fabrica_con_materias_primas is
  'T-0032: solo el valor por defecto de sus productos nuevos. Quien manda es '
  'catalogo_productos.se_fabrica_con_materias_primas.';

update public.catalogo_productos p
   set se_fabrica_con_materias_primas = true
  from public.catalogo_categorias c
 where c.id = p.categoria_id and c.se_fabrica_con_materias_primas
   and motor.catalogo_clave(p.nombre) <> motor.catalogo_clave('Lemoncello CBDX');

-- «Añadir entrada».
CREATE OR REPLACE FUNCTION motor.opciones_entrada_almacen_de()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'granel', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', p.id, 'texto', p.nombre, 'categoria', c.nombre,
                                          'con_materias_primas', p.se_fabrica_con_materias_primas)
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
        from public.materias_primas m where m.activa), '[]'::jsonb),
    'produccion', coalesce((
      select jsonb_agg(jsonb_build_object('producto_id', x.producto_id, 'formato_id', x.formato_id,
                                          'texto', p.nombre || ' ' || f.nombre, 'categoria', c.nombre,
                                          'gramos', motor.gramos_texto(f.nombre))
                       order by c.orden, c.nombre, p.orden, p.nombre, f.orden)
        from motor.lineas_almacen_cajas() x
        join public.catalogo_productos p on p.id = x.producto_id
        join public.catalogo_formatos f on f.id = x.formato_id
        join public.catalogo_categorias c on c.id = p.categoria_id
       where motor.gramos_texto(f.nombre) is not null), '[]'::jsonb))
$function$;

CREATE OR REPLACE FUNCTION motor.anadir_entrada_almacen_de(p_persona uuid, p_id_cliente uuid, p_tipo text, p_producto uuid, p_formato uuid, p_materia_prima uuid, p_cantidad numeric, p_materias_primas jsonb, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  e public.entradas_almacen;
  p public.catalogo_productos;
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
  if p_tipo is null or p_tipo not in ('granel', 'unidades', 'materia_prima', 'produccion') then
    return motor.error('DATOS_NO_VALIDOS', 'La entrada es de «granel», «unidades», «materia_prima» o «produccion».');
  end if;
  if p_tipo = 'materia_prima' then
    if p_producto is not null or p_formato is not null
       or not exists (select 1 from public.materias_primas m where m.id = p_materia_prima and m.activa) then
      return motor.error('DATOS_NO_VALIDOS', 'Elige una materia prima de la lista.');
    end if;
  else
    select * into p from public.catalogo_productos where id = p_producto and estado in ('venta', 'regalo');
    if p.id is null or p_materia_prima is not null
       or (p_tipo = 'granel' and (not p.se_pesa_granel or p_formato is not null))
       or (p_tipo in ('unidades', 'produccion') and not exists (
             select 1 from motor.lineas_almacen_cajas() l join public.catalogo_formatos f on f.id = l.formato_id
              where l.producto_id = p.id and l.formato_id = p_formato
                and (motor.gramos_texto(f.nombre) is null) = (p_tipo = 'unidades'))) then
      return motor.error('DATOS_NO_VALIDOS',
        case p_tipo when 'granel' then 'Elige un producto que se pese a granel.'
                    when 'unidades' then 'Elige un producto que se venda por unidad.'
                    else 'Elige un producto y un formato que se produzcan.' end);
    end if;
  end if;
  if p_cantidad is null or p_cantidad <= 0 or p_cantidad > 99999999
     or (p_tipo in ('unidades', 'produccion') and (p_cantidad <> trunc(p_cantidad) or p_cantidad > 9999))
     or p_cantidad <> round(p_cantidad, 2) then
    return motor.error('DATOS_NO_VALIDOS',
      case p_tipo when 'unidades' then 'Las unidades van de 1 a 9999.'
                  when 'produccion' then 'Las cajas van de 1 a 9999.'
                  else 'Los gramos tienen que ser más de 0, con dos decimales como mucho.' end);
  end if;

  -- Lo que se fabrica (T-0032: lo dice el producto, no su categoría): cuánto se ha usado de cada materia prima.
  if p_tipo = 'granel' and p.se_fabrica_con_materias_primas then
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
$function$;

-- El catálogo del panel.
CREATE OR REPLACE FUNCTION motor.catalogo_productos_de()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
                          -- T-0032: «Se fabrica con materias primas».
                          'se_fabrica_con_materias_primas', p.se_fabrica_con_materias_primas,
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
$function$;

-- Guardar un producto: p_fabrica («Se fabrica con materias primas»; null, como estaba; nuevo, lo de su categoría).
drop function public.guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean);
drop function motor.api_guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean);
drop function motor.guardar_producto_de(uuid, uuid, uuid, text, text, jsonb, integer, boolean);
CREATE OR REPLACE FUNCTION motor.guardar_producto_de(p_persona uuid, p_id uuid, p_categoria_id uuid, p_nombre text, p_estado text, p_formatos jsonb, p_orden integer, p_granel boolean DEFAULT NULL::boolean, p_fabrica boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
    insert into public.catalogo_productos (categoria_id, nombre, estado, orden, se_pesa_granel,
                                           se_fabrica_con_materias_primas, actualizado_en, actualizado_por)
    values (v_categoria.id, v_nombre, p_estado,
            coalesce(p_orden, (select coalesce(max(orden), 0) + 10 from public.catalogo_productos
                                where categoria_id = v_categoria.id)),
            coalesce(p_granel, false),
            -- T-0032: sin decir nada, lo de su categoría.
            coalesce(p_fabrica, v_categoria.se_fabrica_con_materias_primas), now(), p_persona)
    returning * into p;
  else
    update public.catalogo_productos
       set categoria_id = v_categoria.id, nombre = v_nombre, estado = p_estado, orden = coalesce(p_orden, orden),
           -- T-0023 · parte A: sin decir nada, se queda como estaba.
           se_pesa_granel = coalesce(p_granel, se_pesa_granel),
           -- T-0032: igual, también si cambia de categoría.
           se_fabrica_con_materias_primas = coalesce(p_fabrica, se_fabrica_con_materias_primas),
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
                       'se_fabrica_con_materias_primas', p.se_fabrica_con_materias_primas,
                       'fabrica_anterior', v_antes.se_fabrica_con_materias_primas,
                       'formatos', (select coalesce(jsonb_agg(x ->> 'formato_id'), '[]'::jsonb)
                                      from jsonb_array_elements(v_lista) x),
                       'cambia_precio', jsonb_array_length(v_precios) > 0, 'precios', v_precios));
  return motor.catalogo_productos_de();
end;
$function$;

create or replace function motor.api_guardar_producto(
  p_id uuid, p_categoria_id uuid, p_nombre text, p_estado text, p_formatos jsonb, p_orden integer, p_granel boolean,
  p_fabrica boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_producto_de(auth.uid(), p_id, p_categoria_id, p_nombre, p_estado, p_formatos, p_orden, p_granel,
                                   p_fabrica);
end; $$;

create or replace function public.guardar_producto(
  id uuid default null, categoria_id uuid default null, nombre text default null, estado text default null,
  formatos jsonb default null, orden integer default null, se_pesa_granel boolean default null,
  se_fabrica_con_materias_primas boolean default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_guardar_producto(id, categoria_id, nombre, estado, formatos, orden, se_pesa_granel,
                                    se_fabrica_con_materias_primas) $$;

revoke execute on function
  motor.guardar_producto_de(uuid, uuid, uuid, text, text, jsonb, integer, boolean, boolean),
  motor.api_guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean, boolean)
from public;
grant execute on function motor.api_guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean, boolean)
to authenticated;
revoke execute on function public.guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean, boolean)
from public, anon;
grant execute on function public.guardar_producto(uuid, uuid, text, text, jsonb, integer, boolean, boolean)
to authenticated;
