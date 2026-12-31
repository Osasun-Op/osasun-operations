-- T-0045 — Un regalo también se puede marcar «Se lo lleva otro día» (decisión del propietario, 31/12/2026).
-- calcular_venta acepta «pendiente» en las líneas de regalo, con el nombre del cliente, como en una caja. Sigue a 0 €.
-- Lo demás ya servía igual para cajas y regalos: guardar_venta no resta lo pendiente, sale en pendientes_entregar y
-- entregar_pendiente resta al entregarlo. No toca datos guardados.
-- Deshacer: volver a crear motor.calcular_venta como está en 20261215100012_packs_producto_fijo.

create or replace function motor.calcular_venta(p_lineas jsonb, p_forma_pago text, p_importe_glovo numeric, p_cliente text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $$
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
      -- T-0045: también un regalo («Se lo lleva otro día»).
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
