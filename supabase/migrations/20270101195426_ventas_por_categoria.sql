-- T-0047, ampliación — Las ventas de toda la categoría en las que se producen por categoría (propietario, 01/01/2027).
-- En esas categorías (marca «se produce por categoría» del catálogo) las variedades van cambiando: lo que vende cada una engaña.
-- ventas_stock_tiendas() trae `categorias`: por tienda, categoría y formato, lo que vende toda la categoría, también las variedades
-- ya desactivadas, y lo que tiene. En sus variedades, el texto es solo «Tiene 3». Los demás productos, igual.
-- Deshacer: volver a la función de 20270101185503_ventas_stock_tiendas_rapido.

-- Solo lo que cambia. Cada «antes» tiene que estar una sola vez; si no, se para todo.
create function pg_temp.cambia(p_funcion text, variadic p_pares text[]) returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_funcion::regproc);
  i integer;
begin
  for i in 1 .. array_length(p_pares, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p_pares[i], ''))) <> length(p_pares[i]) then
      raise exception 'cambia %: «%» no está una sola vez', p_funcion, p_pares[i];
    end if;
    v_def := replace(v_def, p_pares[i], p_pares[i + 1]);
  end loop;
  execute v_def;
end;
$f$;

select pg_temp.cambia('motor.ventas_stock_tiendas_json',
$a$    select d.tipo, d.id, p.nombre || '|' || f.nombre as clave,
$a$, $b$    select d.tipo, d.id, p.nombre || '|' || f.nombre as clave, c.se_produce_por_categoria as por_categoria,
$b$,
$a$      join public.catalogo_productos p on p.id = l.producto_id
$a$, $b$      join public.catalogo_productos p on p.id = l.producto_id
      join public.catalogo_categorias c on c.id = p.categoria_id
$b$,
$a$             'texto', 'Vende ' || $a$,
$b$             'texto', case when l.por_categoria then 'Tiene ' || replace(l.tiene::text, '-', '−') else 'Vende ' || $b$,
$a$' · tiene ' || replace(l.tiene::text, '-', '−'))) as productos
      from lineas l group by l.tipo, l.id)
$a$, $b$' · tiene ' || replace(l.tiene::text, '-', '−') end)) as productos
      from lineas l group by l.tipo, l.id),
  -- Las categorías que se producen por categoría, en cada formato con alguna variedad activa. Vende: todas sus variedades, también
  -- las desactivadas; se suma y luego se redondea. Tiene: las activas, las que salen en la lista.
  vende_cat as (
    select x.tipo, x.unidad, p.categoria_id, x.formato_id, sum(x.vende) as vende
      from (select 'reparto' as tipo, m.* from media m union all select 'envio', w.* from semana w) x
      join public.catalogo_productos p on p.id = x.producto_id
     group by 1, 2, 3, 4),
  formatos_cat as (
    select c.nombre as categoria, c.id as categoria_id, f.id as formato_id, f.nombre as formato, f.orden
      from motor.lineas_almacen_cajas() l
      join public.catalogo_productos p on p.id = l.producto_id
      join public.catalogo_categorias c on c.id = p.categoria_id and c.se_produce_por_categoria
      join public.catalogo_formatos f on f.id = l.formato_id
     group by c.id, f.id),
  tiene_cat as (
    select s.unidad, p.categoria_id, s.formato_id, sum(s.cajas) as tiene
      from stock s
      join motor.lineas_almacen_cajas() l on l.producto_id = s.producto_id and l.formato_id = s.formato_id
      join public.catalogo_productos p on p.id = s.producto_id
     group by 1, 2, 3),
  lineas_cat as (
    select d.tipo, d.id, k.categoria, k.formato, k.orden, trim_scale(round(coalesce(v.vende, 0), 1)) as vende, coalesce(t.tiene, 0) as tiene
      from destinos d cross join formatos_cat k
      left join vende_cat v on v.tipo = d.tipo and v.unidad = d.unidad and v.categoria_id = k.categoria_id and v.formato_id = k.formato_id
      left join tiene_cat t on t.unidad = d.unidad and t.categoria_id = k.categoria_id and t.formato_id = k.formato_id),
  por_categoria as (
    select y.tipo, y.id, jsonb_object_agg(y.categoria, y.formatos) as categorias
      from (select k.tipo, k.id, k.categoria, jsonb_agg(jsonb_build_object(
                     'formato', k.formato, 'vende', k.vende, 'tiene', k.tiene,
                     'texto', 'Toda la categoría, ' || k.formato || ': vende ' || replace(k.vende::text, '.', ',')
                              || case when k.tipo = 'envio' then ' a la semana' else '' end
                              || ' · tiene ' || replace(k.tiene::text, '-', '−')) order by k.orden, k.formato) as formatos
              from lineas_cat k group by k.tipo, k.id, k.categoria) y
     group by y.tipo, y.id)
$b$,
$a$    'envio', coalesce((select jsonb_object_agg(t.id, t.productos) from por_tienda t where t.tipo = 'envio'), '{}'::jsonb))$a$,
$b$    'envio', coalesce((select jsonb_object_agg(t.id, t.productos) from por_tienda t where t.tipo = 'envio'), '{}'::jsonb),
    'categorias', jsonb_build_object(
      'reparto', coalesce((select jsonb_object_agg(t.id, t.categorias) from por_categoria t where t.tipo = 'reparto'), '{}'::jsonb),
      'envio', coalesce((select jsonb_object_agg(t.id, t.categorias) from por_categoria t where t.tipo = 'envio'), '{}'::jsonb)))$b$);
