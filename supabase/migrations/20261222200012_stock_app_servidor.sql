-- T-0024 · parte B — El servidor con el stock del almacén de la app (apagado hasta el cambio). Decisiones del
-- propietario del 22/12/2026 (puntos 5, 7 y 8 del encargo de la T-0024) y respuestas del coordinador a las dudas del
-- PR #63 (22/12/2026).
--
-- Todo detrás del ajuste del almacén stock_almacen_activo (false): con false nada cambia.
--   1. Nombres de la hoja con gramos: un nombre puede ir a un producto u otro según los gramos del formato
--      («T BALLS / GELATO DRY» 2g → Temple Balls, 4g → Gelato Dry). nombres_hoja.gramos; producto_hoja,
--      nombres_hoja_de y guardar_nombre_hoja, rehechas (guardar_nombre_hoja recibe gramos).
--   2. Producción a mano (duda 1 del PR #63, «sí, en la parte B»): «Añadir entrada» de tipo «produccion», cajas de un
--      producto y un formato con gramos: suman cajas y restan del granel cajas × gramos, como una lista.
--      entradas_almacen admite el tipo; movimientos_stock_almacen, opciones_entrada_almacen_de, entrada_almacen_json y
--      anadir_entrada_almacen_de, rehechas.
--   3. Los datos del servidor: public.servidor_stock_app() (solo el servidor) da, con el ajuste en true, lo que hoy lee
--      de la hoja (PRINCIPAL, CONTEO DE CAJAS TOTAL y ALMACEN) con los nombres del catálogo y las cifras de la app: el
--      stock esperado del almacén, las cajas de cada tienda, el consumo de 4 semanas, lo que hay en total y la
--      necesidad semanal (R4) y las exclusiones del +35 %. Con false, { activo: false } y el servidor lee la hoja.
--   4. Almacén ahora y «coge / haz» de los pedidos: con el ajuste en true, del stock esperado de la app (no de la hoja
--      más lo movido desde el recuento). motor.almacen_ahora_de y motor.calcular_pedido, rehechas.
--
-- No toca: lo de las tiendas (T-0026), la propuesta de reparto ni las pantallas de stock del panel (T-0027),
-- producción.
--
-- Deshacer: volver a crear las funciones rehechas desde 20261222100012_stock_almacen_movimientos (producto_hoja,
-- nombres_hoja_de, guardar_nombre_hoja_de y sus api/public, movimientos_stock_almacen, opciones_entrada_almacen_de,
-- entrada_almacen_json, anadir_entrada_almacen_de), 20261028114125_pedidos_revision (calcular_pedido) y
-- 20261028160000_almacen_ahora (almacen_ahora_de); borrar motor.datos_hoja_app, motor.salidas_tiendas_semana,
-- motor.clave_stock y public.servidor_stock_app; volver a poner las restricciones de entradas_almacen sin «produccion»
-- (sin entradas de ese tipo) y quitar nombres_hoja.gramos (sin nombres con gramos).

-- ---------------------------------------------------------------------------
-- 1. Nombres de la hoja con gramos
-- ---------------------------------------------------------------------------
alter table public.nombres_hoja add column gramos numeric(10, 2) check (gramos > 0);
comment on column public.nombres_hoja.gramos is
  'T-0024 · parte B: solo para el formato con estos gramos (null: todos). clave: el texto sin espacios y en minúsculas '
  'y, con gramos, «|» y los gramos.';

-- La clave de un nombre de la hoja (con gramos, solo para ese formato).
create or replace function motor.clave_nombre_hoja(p_texto text, p_gramos numeric)
returns text language sql immutable set search_path = '' as $$
  select motor.catalogo_clave(p_texto) || coalesce('|' || trim_scale(p_gramos)::text, '')
$$;

-- T-0024 · parte B: primero el nombre con los gramos del formato; si no, el nombre solo.
create or replace function motor.producto_hoja(p_producto text, p_formato text)
returns table (producto_id uuid, categoria_id uuid, formato_id uuid)
language sql stable set search_path = '' as $$
  with a as (
    select n.producto_id, n.categoria_id from public.nombres_hoja n
     where n.clave in (motor.clave_nombre_hoja(p_producto, motor.gramos_texto(p_formato)),
                       motor.catalogo_clave(p_producto))
     order by n.gramos is null limit 1),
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

-- T-0024 · parte B: con los gramos de cada nombre.
create or replace function motor.nombres_hoja_de(p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'nombres', coalesce((
      select jsonb_agg(jsonb_build_object('texto', n.texto, 'gramos', n.gramos, 'producto_id', n.producto_id,
                                          'categoria_id', n.categoria_id, 'producto', p.nombre, 'categoria', c.nombre)
                       order by n.texto, n.gramos nulls first)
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

-- T-0024 · parte B: con p_gramos (solo para el formato con esos gramos; null: todos).
drop function public.guardar_nombre_hoja(text, uuid, uuid);
drop function motor.api_guardar_nombre_hoja(text, uuid, uuid);
drop function motor.guardar_nombre_hoja_de(uuid, text, uuid, uuid, timestamptz);
create or replace function motor.guardar_nombre_hoja_de(p_persona uuid, p_texto text, p_producto uuid, p_categoria uuid,
                                                        p_gramos numeric, p_ahora timestamptz)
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
  if p_gramos is not null and (p_gramos <= 0 or p_gramos > 99999999 or p_gramos <> round(p_gramos, 2)) then
    return motor.error('DATOS_NO_VALIDOS', 'Los gramos tienen que ser más de 0, con dos decimales como mucho.');
  end if;
  if (p_producto is not null and not exists (select 1 from public.catalogo_productos where id = p_producto))
     or (p_categoria is not null and not exists (select 1 from public.catalogo_categorias where id = p_categoria)) then
    return motor.error('NO_ENCONTRADO', 'Ese producto o esa categoría no está en el catálogo.');
  end if;
  if p_producto is null and p_categoria is null then
    delete from public.nombres_hoja where clave = motor.clave_nombre_hoja(v_texto, p_gramos);
  else
    insert into public.nombres_hoja (clave, texto, gramos, producto_id, categoria_id, actualizado_en, actualizado_por)
    values (motor.clave_nombre_hoja(v_texto, p_gramos), v_texto, p_gramos, p_producto, p_categoria, p_ahora, p_persona)
    on conflict (clave) do update
      set texto = excluded.texto, gramos = excluded.gramos, producto_id = excluded.producto_id,
          categoria_id = excluded.categoria_id, actualizado_en = excluded.actualizado_en,
          actualizado_por = excluded.actualizado_por;
  end if;
  perform motor.registrar('nombre_hoja_guardado', p_persona, null, null,
    jsonb_build_object('texto', v_texto, 'gramos', p_gramos, 'producto', p_producto, 'categoria', p_categoria));
  return motor.nombres_hoja_de(p_ahora);
end;
$$;

create or replace function motor.api_guardar_nombre_hoja(p_texto text, p_producto uuid, p_categoria uuid, p_gramos numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.guardar_nombre_hoja_de(auth.uid(), p_texto, p_producto, p_categoria, p_gramos, now());
end; $$;

create or replace function public.guardar_nombre_hoja(texto text, producto_id uuid default null,
                                                      categoria_id uuid default null, gramos numeric default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_guardar_nombre_hoja(texto, producto_id, categoria_id, gramos) $$;

-- ---------------------------------------------------------------------------
-- 2. Producción a mano
-- ---------------------------------------------------------------------------
alter table public.entradas_almacen
  drop constraint entradas_almacen_tipo_check,
  drop constraint entradas_almacen_check,
  drop constraint entradas_almacen_check1,
  drop constraint entradas_almacen_check3,
  add constraint entradas_almacen_tipo_check check (tipo in ('granel', 'unidades', 'materia_prima', 'produccion')),
  add constraint entradas_almacen_check check ((tipo in ('granel', 'unidades', 'produccion')) = (producto_id is not null)),
  add constraint entradas_almacen_check1 check ((tipo in ('unidades', 'produccion')) = (formato_id is not null)),
  add constraint entradas_almacen_check3 check (tipo not in ('unidades', 'produccion') or cantidad = trunc(cantidad));
comment on table public.entradas_almacen is
  'T-0024 · parte A: lo que entra en el almacén («Añadir entrada»): gramos de granel de un producto, unidades de un '
  'producto que se vende por unidad o gramos de una materia prima. Suma al stock esperado desde registrada_en. '
  'Parte B: «produccion», cajas hechas fuera de las listas de la app (las minis…): suman cajas y restan su granel.';

-- T-0024 · parte B: la producción a mano suma cajas y resta del granel cajas × gramos del formato, como una lista.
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
    select p.en, p.producto_id, p.formato_id, p.cajas, p.id, 'produccion'::text as motivo from prod p
     where p.producto_id is not null and p.formato_id is not null and p.cajas > 0
    union all
    select p.en, v.producto_id, p.formato_id, v.cajas, p.id, 'produccion'
      from prod p join public.produccion_variedades v on v.elemento_id = p.id
     where p.producto_id is null and p.formato_id is not null
    union all
    select e.registrada_en, e.producto_id, e.formato_id, e.cantidad::int, e.id, 'produccion_a_mano'
      from public.entradas_almacen e where e.tipo = 'produccion' and e.registrada_en > p_desde)
  select e.registrada_en, case when e.tipo = 'unidades' then 'cajas' else e.tipo end, e.producto_id, e.formato_id,
         e.materia_prima_id, e.cantidad, 'entrada', e.id
    from public.entradas_almacen e where e.registrada_en > p_desde and e.tipo <> 'produccion'
  union all
  select e.registrada_en, 'materia_prima', null, null, c.materia_prima_id, -c.gramos, 'fabricacion', e.id
    from public.entradas_almacen e join public.entrada_almacen_consumos c on c.entrada_id = e.id
   where e.registrada_en > p_desde
  union all
  select h.en, 'cajas', h.producto_id, h.formato_id, null, h.cajas, h.motivo, h.id from hecho h
  union all
  select h.en, 'granel', h.producto_id, null, null, -(h.cajas * motor.gramos_texto(f.nombre)), h.motivo, h.id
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

-- T-0024 · parte B: «produccion», cada producto y formato con gramos (lo que se produce).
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
$$;

-- T-0024 · parte B: la producción a mano se enseña como sus cajas («Producto formato»).
create or replace function motor.entrada_almacen_json(p_id uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', e.id, 'tipo', e.tipo, 'producto_id', e.producto_id, 'formato_id', e.formato_id,
    'materia_prima_id', e.materia_prima_id,
    'texto', motor.lineas_texto(case when e.tipo in ('unidades', 'produccion') then 'cajas' else e.tipo end, e.producto_id,
                                e.formato_id, e.materia_prima_id),
    'cantidad', e.cantidad, 'registrada_en', e.registrada_en,
    'materias_primas', coalesce((
      select jsonb_agg(jsonb_build_object('materia_prima_id', c.materia_prima_id, 'texto', m.nombre, 'gramos', c.gramos)
                       order by m.orden, m.nombre)
        from public.entrada_almacen_consumos c join public.materias_primas m on m.id = c.materia_prima_id
       where c.entrada_id = e.id), '[]'::jsonb))
    from public.entradas_almacen e where e.id = p_id
$$;

-- Añadir una entrada. p_tipo 'granel' (p_producto, gramos; si se fabrica, p_materias_primas [{materia_prima_id,
-- gramos}] con lo usado: las que no se han usado, con 0 o sin mandar), 'unidades' (p_producto y p_formato, unidades),
-- 'materia_prima' (p_materia_prima, gramos) o, desde la parte B, 'produccion' (p_producto y p_formato con gramos,
-- cajas hechas a mano). Reintentar con el mismo id_cliente devuelve lo mismo sin guardar otra vez.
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
    select * into c from public.catalogo_categorias where id = p.categoria_id;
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
-- 3. Los datos del servidor
-- ---------------------------------------------------------------------------
-- Las cajas que han salido de las tiendas (todas) en las 4 semanas antes de hoy, por producto y formato, ÷ 4: ventas
-- sueltas, cajas de packs, regalos y Glovo, y las entregas de lo pendiente; sin las ventas anuladas. Lo mismo que el
-- consumo de motor.datos_stock_app (parte A), también de lo que va por unidad.
create or replace function motor.salidas_tiendas_semana(p_ahora timestamptz)
returns table (producto_id uuid, formato_id uuid, consumo numeric)
language sql stable set search_path = '' as $$
  select m.producto_id, m.formato_id, sum(-m.cantidad) / 4.0
    from public.movimientos_stock_tienda m
   where m.fecha between motor.fecha_local(p_ahora) - 28 and motor.fecha_local(p_ahora) - 1
     and m.motivo in ('venta', 'regalo', 'entrega')
     and not exists (select 1 from public.ventas v where v.id = m.venta_id and v.estado = 'anulada')
   group by 1, 2
$$;

-- Lo que el servidor lee hoy de la hoja, de la app (con los nombres del catálogo), para R1 («Calcular» del reparto y
-- del envío), R3 (+35 %), R4 (menos de 2 semanas), sin granel y los pedidos:
--   productos: cada producto con cajas en el almacén (a la venta o solo regalo) y los que se pesan, por categoría y en el
--     orden del catálogo: granel (el esperado; null si no se pesa o sin recuento) y, por formato, las cajas del almacén
--     (esperado; null sin recuento), las de cada tienda (por su código), los gramos y el consumo semanal.
--     total (R4) = granel + (cajas del almacén + de las tiendas) × gramos del formato (1 si va por unidad), y
--     necesidad = consumo × gramos, como «LO QUE HAY EN TOTAL» y «1 SEMANA NECESIDADES» de la hoja (en gramos).
--   materias_primas: las activas, con el esperado y la necesidad semanal (lo usado al fabricar en 4 semanas ÷ 4).
--   conteo: las líneas del +35 % (motor.datos_stock_app).
--   excluidos: stock_excluidos (con los nombres de la hoja) en el catálogo: por producto o, si el nombre es de una
--     categoría, todos sus productos; por formato o, sin formato, todos.
create or replace function motor.datos_hoja_app(p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  with s as (select * from motor.stock_almacen_esperado(p_ahora)),
  o as (select * from motor.salidas_tiendas_semana(p_ahora)),
  t as (select c.id, c.codigo from public.centros_trabajo c where c.tipo = 'tienda'),
  mt as (select m.centro_id, m.producto_id, m.formato_id, sum(m.cantidad)::int as cajas
           from public.movimientos_stock_tienda m group by 1, 2, 3),
  f as (
    select x.producto_id, x.formato_id, fo.nombre, fo.orden, motor.gramos_texto(fo.nombre) as gramos,
           (select s.esperado from s where s.tipo = 'cajas' and s.producto_id = x.producto_id and s.formato_id = x.formato_id)
             as almacen,
           coalesce((select o.consumo from o where o.producto_id = x.producto_id and o.formato_id = x.formato_id), 0) as consumo,
           (select coalesce(jsonb_object_agg(t.codigo, coalesce(mt.cajas, 0)), '{}'::jsonb)
              from t left join mt on mt.centro_id = t.id and mt.producto_id = x.producto_id and mt.formato_id = x.formato_id)
             as tiendas,
           coalesce((select sum(mt.cajas) from mt join t on t.id = mt.centro_id
                      where mt.producto_id = x.producto_id and mt.formato_id = x.formato_id), 0) as en_tiendas
      from motor.lineas_almacen_cajas() x join public.catalogo_formatos fo on fo.id = x.formato_id),
  p as (
    select pr.id, pr.nombre, pr.orden, pr.se_pesa_granel, c.nombre as categoria, c.orden as corden,
           case when pr.se_pesa_granel then (select s.esperado from s where s.tipo = 'granel' and s.producto_id = pr.id) end
             as granel
      from public.catalogo_productos pr join public.catalogo_categorias c on c.id = pr.categoria_id
     where exists (select 1 from f where f.producto_id = pr.id)
        or exists (select 1 from s where s.tipo = 'granel' and s.producto_id = pr.id)),
  pj as (
    select p.*,
           case when (p.se_pesa_granel and p.granel is null) or exists (select 1 from f where f.producto_id = p.id and f.almacen is null)
                then null
                else coalesce(p.granel, 0) + coalesce((select sum((f.almacen + f.en_tiendas) * coalesce(f.gramos, 1))
                                                         from f where f.producto_id = p.id), 0) end as total,
           coalesce((select sum(f.consumo * coalesce(f.gramos, 1)) from f where f.producto_id = p.id), 0) as necesidad
      from p),
  ex as (
    select e ->> 'producto' as producto, coalesce(e ->> 'formato', '') as formato, e ->> 'motivo' as motivo, x.*
      from public.configuracion k
      cross join lateral jsonb_array_elements(case when jsonb_typeof(k.valor) = 'array' then k.valor else '[]' end) e
      cross join lateral motor.producto_hoja(e ->> 'producto', e ->> 'formato') x
     where k.clave = 'stock_excluidos' and k.centro_id is null)
  select jsonb_build_object(
    'a_las', p_ahora,
    'productos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'nombre', pj.nombre, 'categoria', pj.categoria, 'granel', pj.granel,
               'total', round(pj.total, 2), 'necesidad', round(pj.necesidad, 2),
               'formatos', coalesce((
                 select jsonb_agg(jsonb_build_object('formato', f.nombre, 'gramos', f.gramos, 'almacen', f.almacen,
                                                     'consumo', round(f.consumo, 2), 'tiendas', f.tiendas)
                                  order by f.orden, f.nombre)
                   from f where f.producto_id = pj.id), '[]'::jsonb))
             order by pj.corden, pj.categoria, pj.orden, pj.nombre)
        from pj), '[]'::jsonb),
    'materias_primas', coalesce((
      select jsonb_agg(jsonb_build_object(
               'nombre', m.nombre,
               'gramos', (select s.esperado from s where s.tipo = 'materia_prima' and s.materia_prima_id = m.id),
               'necesidad', round(coalesce((
                  select sum(c.gramos) / 4.0
                    from public.entrada_almacen_consumos c join public.entradas_almacen e on e.id = c.entrada_id
                   where c.materia_prima_id = m.id
                     and motor.fecha_local(e.registrada_en) between motor.fecha_local(p_ahora) - 28
                                                                and motor.fecha_local(p_ahora) - 1), 0), 2))
             order by m.orden, m.nombre)
        from public.materias_primas m where m.activa), '[]'::jsonb),
    'conteo', motor.datos_stock_app(p_ahora) -> 'lineas',
    'excluidos', coalesce((
      select jsonb_agg(y.x order by y.x ->> 'producto', y.x ->> 'formato')
        from (
          -- El producto (R4 los excluye por producto) con su formato o, sin formato, «».
          select jsonb_build_object('producto', pr.nombre, 'formato', case when ex.formato = '' then '' else fo.nombre end,
                                    'motivo', ex.motivo) as x
            from ex
            join public.catalogo_productos pr on pr.id = ex.producto_id
                                               or (ex.producto_id is null and pr.categoria_id = ex.categoria_id)
            left join public.catalogo_formatos fo on fo.id = ex.formato_id
           where ex.formato = '' or ex.formato_id is not null
          union
          -- Sin formato: también cada formato del producto (el +35 % excluye por producto y formato).
          select jsonb_build_object('producto', pr.nombre, 'formato', fo.nombre, 'motivo', ex.motivo)
            from ex
            join public.catalogo_productos pr on pr.id = ex.producto_id
                                               or (ex.producto_id is null and pr.categoria_id = ex.categoria_id)
            join public.catalogo_formatos fo on fo.categoria_id = pr.categoria_id
           where ex.formato = '') y), '[]'::jsonb))
$$;

-- El servidor (lista_stock, catalogo, guardar_reparto, guardar_pedido_cliente) pregunta primero aquí: con el ajuste
-- del almacén en true, los datos de la app; con false, { activo: false } y lee la hoja como siempre.
create or replace function public.servidor_stock_app(p_ahora timestamptz default now())
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when motor.stock_almacen_activo()
              then jsonb_build_object('activo', true) || motor.datos_hoja_app(p_ahora)
              else jsonb_build_object('activo', false) end
$$;

-- ---------------------------------------------------------------------------
-- 4. Almacén ahora y «coge / haz» con el stock de la app
-- ---------------------------------------------------------------------------
-- La clave de una referencia en el stock de la app: el producto y el formato del catálogo («id|id»); si no se
-- encuentra, la del nombre (motor.clave_ref), que no está en el stock.
create or replace function motor.clave_stock(p_producto text, p_formato text)
returns text language sql stable set search_path = '' as $$
  select coalesce((select x.producto_id::text || '|' || x.formato_id::text from motor.producto_hoja(p_producto, p_formato) x
                    where x.producto_id is not null and x.formato_id is not null),
                  motor.clave_ref(p_producto, p_formato))
$$;

-- T-0024 · parte B: con stock_almacen_activo en true, lo de la app: lo último contado de cada línea de cajas que se ha
-- movido después (hoja), lo que ha entrado o se ha producido (producido), lo que ha salido (salido) y el esperado
-- (ahora), con los nombres del catálogo. origen: «hoja» o «app».
create or replace function motor.almacen_ahora_de(p_operario uuid, p_ahora timestamp with time zone)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  l public.lecturas_sheets;
  v_desde timestamptz;
  v_en_camino jsonb;
begin
  v_en_camino := coalesce((
    select jsonb_agg(jsonb_build_object('destino_id', c.destino_id, 'destino', ct.nombre, 'producto', c.producto,
                                        'formato', c.formato, 'cantidad', c.cantidad)
                     order by ct.nombre, c.producto, c.formato)
      from motor.en_camino_en(p_operario, p_ahora) c join public.centros_trabajo ct on ct.id = c.destino_id),
    '[]'::jsonb);
  if motor.stock_almacen_activo() then
    return jsonb_build_object(
      'origen', 'app',
      'recuento_en', (select max(r.cajas_en) from public.recuentos_almacen r where r.cajas_en <= p_ahora),
      'datos_leidos_en', p_ahora,
      'referencias', coalesce((
        select jsonb_agg(jsonb_build_object('producto', m.producto, 'formato', m.formato, 'hoja', m.contado,
                                            'producido', m.producido, 'salido', m.salido, 'ahora', m.esperado)
                         order by m.producto, m.formato)
          from (select pr.nombre as producto, fo.nombre as formato, s.contado::int as contado, s.esperado::int as esperado,
                       coalesce(sum(x.cantidad) filter (where x.cantidad > 0), 0)::int as producido,
                       coalesce(-sum(x.cantidad) filter (where x.cantidad < 0), 0)::int as salido
                  from motor.stock_almacen_esperado(p_ahora) s
                  join public.catalogo_productos pr on pr.id = s.producto_id
                  join public.catalogo_formatos fo on fo.id = s.formato_id
                  join motor.movimientos_stock_almacen(
                         (select coalesce(min(c.contado_en), 'infinity') from motor.stock_almacen_contado() c)) x
                    on x.tipo = 'cajas' and x.producto_id = s.producto_id and x.formato_id = s.formato_id
                   and x.en > s.contado_en and x.en <= p_ahora
                 where s.tipo = 'cajas' and s.contado_en is not null
                 group by 1, 2, 3, 4) m
         where m.producido <> 0 or m.salido <> 0), '[]'::jsonb),
      'en_camino', v_en_camino);
  end if;

  select * into l from public.lecturas_sheets where correcto and leido_en <= p_ahora order by leido_en desc limit 1;
  v_desde := coalesce(motor.ultimo_recuento(p_operario, coalesce(l.leido_en, p_ahora)), l.leido_en, p_ahora);
  return jsonb_build_object(
    'origen', 'hoja',
    'recuento_en', motor.ultimo_recuento(p_operario, coalesce(l.leido_en, p_ahora)),
    'datos_leidos_en', l.leido_en,
    'referencias', coalesce((
      select jsonb_agg(jsonb_build_object('producto', m.producto, 'formato', m.formato, 'hoja', m.hoja,
                                          'producido', m.producido, 'salido', m.salido,
                                          'ahora', m.hoja + m.producido - m.salido)
                       order by m.producto, m.formato)
        from (select x.producto, x.formato,
                     coalesce((select motor.cajas_hoja(f ->> 'almacen')
                                 from jsonb_array_elements(l.datos -> 'productos') pr, jsonb_array_elements(pr -> 'formatos') f
                                where motor.clave_ref(pr ->> 'nombre', f ->> 'formato') = motor.clave_ref(x.producto, x.formato)
                                limit 1),
                              (select motor.cajas_hoja(pr ->> 'granel')
                                 from jsonb_array_elements(l.datos -> 'productos') pr
                                where jsonb_array_length(pr -> 'formatos') = 0
                                  and motor.clave_ref(pr ->> 'nombre', '') = motor.clave_ref(x.producto, x.formato)
                                limit 1), 0) as hoja,
                     coalesce(sum(x.cantidad) filter (where x.movimiento = 'producido'), 0)::int as producido,
                     coalesce(sum(x.cantidad) filter (where x.movimiento = 'salido'), 0)::int as salido
                from motor.movimientos_almacen(p_operario, v_desde, p_ahora) x
               group by 1, 2) m
       where m.producido <> 0 or m.salido <> 0), '[]'::jsonb),
    'en_camino', v_en_camino);
end;
$$;

-- T-0024 · parte B: con stock_almacen_activo en true, lo que hay en el almacén es el esperado de la app ahora, sin lo que
-- ya haya hecho este mismo pedido; lo apartado (pendiente de salir) se resta igual. Las referencias se buscan en el
-- catálogo (motor.clave_stock), con el nombre de la hoja o del catálogo.
create or replace function motor.calcular_pedido(p_tarea uuid, p_ahora timestamp with time zone)
returns void language plpgsql set search_path = '' as $$
declare
  p public.pedidos_cliente;
  t public.tareas;
  j public.jornadas;
  l public.lecturas_sheets;
  v_app boolean := motor.stock_almacen_activo();
  v_desde timestamptz;
  m record;
  e public.tarea_elementos;
  v_alm jsonb := '{}';
  v_usado jsonb := '{}';
  v_k text;
  v_queda integer;
  v_coge integer;
begin
  select * into p from public.pedidos_cliente where tarea_id = p_tarea;
  select * into t from public.tareas where id = p_tarea;
  if p.id is null or t.id is null then
    return;
  end if;
  select * into j from public.jornadas where id = t.jornada_id;

  if v_app then
    with propio as (
      select x.producto_id, x.formato_id, x.en, x.cantidad
        from motor.movimientos_stock_almacen(
               (select coalesce(min(c.contado_en), 'infinity') from motor.stock_almacen_contado() c)) x
       where x.tipo = 'cajas' and x.en <= p_ahora
         and x.origen_id in (select te.id from public.tarea_elementos te where te.tarea_id = p_tarea))
    select coalesce(jsonb_object_agg(a.k, a.c), '{}') into v_alm from (
      select s.producto_id::text || '|' || s.formato_id::text as k,
             greatest(coalesce(s.esperado, 0)
                      - coalesce((select sum(x.cantidad) from propio x
                                   where x.producto_id = s.producto_id and x.formato_id = s.formato_id
                                     and x.en > s.contado_en), 0), 0)::int as c
        from motor.stock_almacen_esperado(p_ahora) s where s.tipo = 'cajas') a;
    v_desde := (select max(r.cajas_en) from public.recuentos_almacen r where r.cajas_en <= p_ahora);
  else
    select * into l from public.lecturas_sheets where correcto and leido_en <= p_ahora order by leido_en desc limit 1;
    if l.id is not null then
      select coalesce(jsonb_object_agg(k, c), '{}') into v_alm from (
        select motor.clave_ref(pr ->> 'nombre', f ->> 'formato') as k, motor.cajas_hoja(f ->> 'almacen') as c
          from jsonb_array_elements(l.datos -> 'productos') pr, jsonb_array_elements(pr -> 'formatos') f
        union all
        select motor.clave_ref(pr ->> 'nombre', ''), motor.cajas_hoja(pr ->> 'granel')
          from jsonb_array_elements(l.datos -> 'productos') pr
         where jsonb_array_length(pr -> 'formatos') = 0 and (pr ->> 'conTiendas')::boolean) a;
    end if;

    -- La hoja recoge el último recuento anterior a la lectura; desde ahí, lo producido y lo salido.
    v_desde := coalesce(motor.ultimo_recuento(j.persona_id, coalesce(l.leido_en, p_ahora)), l.leido_en, p_ahora);
    for m in select * from motor.movimientos_almacen(j.persona_id, v_desde, p_ahora) x where x.tarea_id <> p_tarea loop
      v_k := motor.clave_ref(m.producto, m.formato);
      v_alm := jsonb_set(v_alm, array[v_k], to_jsonb(coalesce((v_alm ->> v_k)::int, 0)
                                                     + case m.movimiento when 'producido' then m.cantidad else -m.cantidad end));
    end loop;
  end if;

  select coalesce(jsonb_object_agg(k, c), '{}') into v_usado from (
    select case when v_app then motor.clave_stock(x.producto, x.formato) else motor.clave_ref(x.producto, x.formato) end as k,
           sum(x.cantidad) as c
      from motor.pendiente_salir(j.id, p_ahora) x
     where x.pedido_id is null or (x.pedido_id <> p.id and x.registrado_en < p.registrado_en)
     group by 1) u;

  for e in select * from public.tarea_elementos
            where tarea_id = p_tarea and tipo = 'referencia_produccion'
            order by orden_sugerido, producto, formato loop
    v_k := case when v_app then motor.clave_stock(e.producto, e.formato) else motor.clave_ref(e.producto, e.formato) end;
    v_queda := greatest(coalesce((v_alm ->> v_k)::int, 0) - coalesce((v_usado ->> v_k)::int, 0), 0);
    v_coge := least(e.cantidad, v_queda);
    update public.tarea_elementos
       set motivo = motor.texto_coge_haz(v_coge, e.cantidad - v_coge),
           calculo = jsonb_build_object('coge', v_coge, 'haz', e.cantidad - v_coge, 'en_almacen', v_queda,
                                        'lectura_id', l.id, 'datos_leidos_en', case when v_app then p_ahora else l.leido_en end,
                                        'recuento_en', v_desde, 'calculado_en', p_ahora,
                                        'origen', case when v_app then 'app' else 'hoja' end)
     where id = e.id;
    v_usado := jsonb_set(v_usado, array[v_k], to_jsonb(coalesce((v_usado ->> v_k)::int, 0) + e.cantidad));
  end loop;
  perform motor.registrar('pedido_cliente_calculado', null, j.id, p_tarea,
                          jsonb_build_object('pedido', p.id, 'lectura', l.id, 'a_las', p_ahora,
                                             'origen', case when v_app then 'app' else 'hoja' end));
end;
$$;

-- ---------------------------------------------------------------------------
-- Permisos
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema motor from public;
grant execute on function motor.api_guardar_nombre_hoja(text, uuid, uuid, numeric) to authenticated;
revoke execute on function public.guardar_nombre_hoja(text, uuid, uuid, numeric) from public, anon;
grant execute on function public.guardar_nombre_hoja(text, uuid, uuid, numeric) to authenticated;
revoke execute on function public.servidor_stock_app(timestamptz) from public, anon, authenticated;
grant execute on function public.servidor_stock_app(timestamptz) to service_role;
