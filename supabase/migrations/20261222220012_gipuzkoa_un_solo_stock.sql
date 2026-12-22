-- T-0026 · Rentería y Donosti, un solo stock (decisiones del propietario del 22/12/2026). Solo cambia algo en las
-- tiendas con ventas en la tablet (ventas_tienda_activa) y, para el almacén, con stock_almacen_activo en true.
--   1. Grupo de stock: Rentería y Donosti son GIPUZKOA (ajuste grupo_stock por tienda, como recibe_envio). El stock
--      del grupo es la suma de los movimientos de las dos; cada una sigue con su tablet, sus ventas, sus anulaciones y
--      su cierre de caja, y cada venta resta del stock común. Lo que se pasen entre ellas no se apunta.
--   2. Envío recibido: al confirmar un envío (confirmar_envio, «Todo bien» o «Falta algo»), lo recibido entra en el
--      stock de la tienda que lo confirma: lo enviado (sin pedidos de cliente ni peticiones) − lo que falta + lo que
--      llega de más (movimiento «envio»). En Gipuzkoa lo confirma Rentería y va al stock del grupo.
--   3. Lo que va de camino (motor.en_camino_tiendas, R4 y el +35 % con la app): un envío, desde que se prepara hasta
--      que la tienda lo confirma (7 días como mucho, lo que se ve en la tablet), con Gipuzkoa como una sola tienda. Las
--      bolsas del reparto, como hasta ahora (hasta el recuento de esa línea). Los pedidos de cliente no son stock: ya
--      no cuentan como en camino.
--   4. Recuento conjunto (opción A del propietario), cuando las dos tienen ventas en la tablet: las dos ven la lista
--      del grupo y cada una cuenta a ciegas lo de su tienda, sin segunda vuelta. Cuando ha contado la última, la app
--      fija la suma: lo contado por cada una más lo que se ha movido en su tienda desde que contó (ventas, envío), frente
--      al stock del grupo; la diferencia, en la línea de la última que contó. Si una no cuenta, ese día no se fija nada.
--      Con una sola con ventas en la tablet, todo como hasta ahora (con segunda vuelta).
--   5. Correo de tiendas: un apartado «Gipuzkoa (Donosti + Rentería)» con el recuento sumado y el cierre de caja de cada
--      una.
--   6. Los datos del servidor con la app (datos_hoja_app): las cajas de las tiendas por su stock, GIPUZKOA junto.
-- Deshacer: borrar la clave grupo_stock (todo vuelve a ser por tienda) y, si hace falta, volver a crear las funciones
-- como estaban (motor.stock_tienda en 20261214180012; lineas_recuento, contar_cajas_de, terminar_recuento_de,
-- recuento_de y correo_tiendas en 20261214210012; confirmar_envio_de en 20261112093012; en_camino_tiendas y
-- datos_hoja_app en 20261222210012), borrar las nuevas (motor.unidad_stock, miembros_stock, recuento_conjunto,
-- nombre_grupo, grupo_recuento_json, fijar_recuento_grupo, recuento_correo_grupo y recibir_envio_stock), los
-- movimientos «envio», las columnas movimientos_stock_tienda.bolsa_tienda_id y recuentos_tienda.grupo_fijado_en, y
-- volver a poner el check de motivo como estaba.

-- ---------------------------------------------------------------------------
-- 1. Columnas, motivo y el grupo
-- ---------------------------------------------------------------------------
alter table public.movimientos_stock_tienda drop constraint movimientos_stock_tienda_motivo_check;
alter table public.movimientos_stock_tienda add constraint movimientos_stock_tienda_motivo_check
  check (motivo in ('venta', 'regalo', 'entrega', 'anulacion', 'recuento', 'envio'));
alter table public.movimientos_stock_tienda add column bolsa_tienda_id uuid references public.bolsas_tienda (id);
comment on column public.movimientos_stock_tienda.bolsa_tienda_id is
  'T-0026: el envío confirmado del que sale el movimiento «envio» (lo recibido).';
create index movimientos_stock_tienda_bolsa_idx on public.movimientos_stock_tienda (bolsa_tienda_id);
alter table public.recuentos_tienda add column grupo_fijado_en timestamptz;
comment on column public.recuentos_tienda.grupo_fijado_en is
  'T-0026: en un recuento conjunto (Rentería y Donosti), cuándo se fijó la suma del grupo.';

insert into public.configuracion (clave, centro_id, valor)
select 'grupo_stock', c.id, '"GIPUZKOA"'::jsonb from public.centros_trabajo c where c.codigo in ('RENTERIA', 'DONOSTI')
on conflict (clave, centro_id) do nothing;

-- ---------------------------------------------------------------------------
-- 2. El stock por grupo
-- ---------------------------------------------------------------------------
-- El stock en el que cuenta una tienda: su grupo (GIPUZKOA para Rentería y Donosti) o ella misma.
create or replace function motor.unidad_stock(p_centro uuid)
returns uuid language sql stable set search_path = '' as $$
  select coalesce((select d.id from public.configuracion k join public.centros_trabajo d on d.codigo = k.valor #>> '{}'
                    where k.clave = 'grupo_stock' and k.centro_id = p_centro), p_centro)
$$;

-- Las tiendas de un stock.
create or replace function motor.miembros_stock(p_unidad uuid)
returns setof uuid language sql stable set search_path = '' as $$
  select c.id from public.centros_trabajo c where c.tipo = 'tienda' and motor.unidad_stock(c.id) = p_unidad
$$;

-- Recuento conjunto: dos tiendas o más del mismo stock con ventas en la tablet.
create or replace function motor.recuento_conjunto(p_unidad uuid)
returns boolean language sql stable set search_path = '' as $$
  select (select count(*) from motor.miembros_stock(p_unidad) m where motor.ventas_activas(m)) >= 2
$$;

-- «Gipuzkoa (Donosti + Rentería)»: el grupo y sus tiendas con ventas en la tablet.
create or replace function motor.nombre_grupo(p_unidad uuid)
returns text language sql stable set search_path = '' as $$
  select initcap(lower(u.codigo)) || ' (' || (select string_agg(c.nombre, ' + ' order by c.nombre)
                                                from public.centros_trabajo c
                                               where c.id in (select motor.miembros_stock(p_unidad)) and motor.ventas_activas(c.id))
         || ')'
    from public.centros_trabajo u where u.id = p_unidad
$$;

create or replace function motor.stock_tienda(p_centro uuid, p_producto uuid, p_formato uuid)
returns integer language sql stable set search_path = '' as $$
  -- T-0026: el del grupo (Rentería y Donosti, la suma de las dos).
  select coalesce(sum(m.cantidad), 0)::integer from public.movimientos_stock_tienda m
   where m.centro_id in (select motor.miembros_stock(motor.unidad_stock(p_centro)))
     and m.producto_id = p_producto and m.formato_id = p_formato
$$;

create or replace function motor.lineas_recuento(p_centro uuid)
returns table (producto_id uuid, formato_id uuid)
language sql stable set search_path = '' as $$
  -- T-0026: las del grupo (Rentería y Donosti ven la misma lista).
  select m.producto_id, m.formato_id
    from public.movimientos_stock_tienda m
    join public.catalogo_productos p on p.id = m.producto_id and p.estado in ('venta', 'regalo')
   where m.centro_id in (select motor.miembros_stock(motor.unidad_stock(p_centro)))
   group by m.producto_id, m.formato_id
  having sum(m.cantidad) <> 0
$$;

-- ---------------------------------------------------------------------------
-- 3. El recuento conjunto
-- ---------------------------------------------------------------------------
-- Cuando han contado todas las tiendas del grupo con ventas en la tablet ese día, la suma: por línea, lo contado por
-- cada una más lo movido en su tienda desde que contó, frente al stock del grupo. La diferencia va en la línea de la
-- última que la contó (con un movimiento «recuento»). Una sola vez por día.
create or replace function motor.fijar_recuento_grupo(p_persona uuid, p_unidad uuid, p_fecha date, p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  x record;
  v_lineas integer := 0;
  v_dif integer := 0;
begin
  perform pg_advisory_xact_lock(hashtextextended('recuento_grupo:' || p_unidad || ':' || p_fecha, 0));
  if exists (select 1 from motor.miembros_stock(p_unidad) m
              where motor.ventas_activas(m)
                and not exists (select 1 from public.recuentos_tienda k
                                 where k.centro_id = m and k.fecha = p_fecha and k.vuelta1_en is not null
                                   and k.estado <> 'recontar'))
     or exists (select 1 from public.recuentos_tienda k
                 where k.centro_id in (select motor.miembros_stock(p_unidad)) and k.fecha = p_fecha
                   and k.grupo_fijado_en is not null) then
    return;
  end if;
  for x in
    with r as (
      select k.id, k.centro_id, k.vuelta1_en, k.vuelta1_persona_tienda_id, k.vuelta1_nombre
        from public.recuentos_tienda k
       where k.centro_id in (select motor.miembros_stock(p_unidad)) and motor.ventas_activas(k.centro_id)
         and k.fecha = p_fecha and k.vuelta1_en is not null),
    pares as (select distinct l.producto_id, l.formato_id from public.recuento_tienda_lineas l join r on r.id = l.recuento_id),
    real as (
      select p.producto_id, p.formato_id,
             sum(coalesce((select l.contadas1 from public.recuento_tienda_lineas l
                            where l.recuento_id = r.id and l.producto_id = p.producto_id and l.formato_id = p.formato_id), 0)
                 + coalesce((select sum(m.cantidad) from public.movimientos_stock_tienda m
                              where m.centro_id = r.centro_id and m.producto_id = p.producto_id
                                and m.formato_id = p.formato_id and m.creado_en > r.vuelta1_en), 0))::int as cajas
        from pares p cross join r group by 1, 2),
    ultima as (
      select distinct on (l.producto_id, l.formato_id) l.id, l.producto_id, l.formato_id, r.centro_id,
             r.vuelta1_persona_tienda_id as persona_tienda_id, r.vuelta1_nombre as nombre
        from public.recuento_tienda_lineas l join r on r.id = l.recuento_id
       order by l.producto_id, l.formato_id, r.vuelta1_en desc, r.id)
    select u.*, re.cajas - motor.stock_tienda(u.centro_id, u.producto_id, u.formato_id) as diferencia
      from ultima u join real re on re.producto_id = u.producto_id and re.formato_id = u.formato_id
     order by u.producto_id, u.formato_id
  loop
    v_lineas := v_lineas + 1;
    update public.recuento_tienda_lineas set diferencia = x.diferencia where id = x.id;
    if x.diferencia <> 0 then
      v_dif := v_dif + 1;
      insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                                   persona_tienda_id, nombre, creado_en, recuento_linea_id)
      values (x.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, x.diferencia, 'recuento',
              x.persona_tienda_id, x.nombre, p_ahora, x.id);
    end if;
  end loop;
  update public.recuentos_tienda set grupo_fijado_en = p_ahora
   where centro_id in (select motor.miembros_stock(p_unidad)) and fecha = p_fecha and vuelta1_en is not null;
  perform motor.registrar('recuento_grupo_fijado', p_persona, null, null,
    jsonb_build_object('grupo', p_unidad, 'fecha', p_fecha, 'lineas', v_lineas, 'con_diferencia', v_dif, 'a_las', p_ahora));
end;
$$;

-- Para la tablet: el grupo, sus tiendas y las que faltan por contar hoy («Rentería y Donosti: la app suma lo de las dos»).
create or replace function motor.grupo_recuento_json(p_unidad uuid, p_fecha date)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'nombre', (select initcap(lower(u.codigo)) from public.centros_trabajo u where u.id = p_unidad),
    'tiendas', coalesce(jsonb_agg(c.nombre order by c.nombre), '[]'::jsonb),
    'faltan', coalesce(jsonb_agg(c.nombre order by c.nombre)
                         filter (where not exists (select 1 from public.recuentos_tienda k
                                                    where k.centro_id = c.id and k.fecha = p_fecha
                                                      and k.vuelta1_en is not null)), '[]'::jsonb))
    from public.centros_trabajo c
   where c.id in (select motor.miembros_stock(p_unidad)) and motor.ventas_activas(c.id)
$$;

-- El recuento del grupo en el correo: «- Recuento de cajas: 1 con diferencia:» y «· X 4g: contadas 5 (Donosti 1 +
-- Rentería 4), la app decía 6 (faltan 1)», o «sin hacer en Donosti».
create or replace function motor.recuento_correo_grupo(p_unidad uuid, p_fecha date)
returns text[] language sql stable set search_path = '' as $$
  with m as (select c.id, c.nombre from public.centros_trabajo c
              where c.id in (select motor.miembros_stock(p_unidad)) and motor.ventas_activas(c.id)),
  r as (select k.id, k.centro_id, m.nombre from public.recuentos_tienda k join m on m.id = k.centro_id
         where k.fecha = p_fecha and k.estado = 'cerrado'),
  l as (select l.producto_id, l.formato_id, l.contadas1, l.diferencia, r.nombre
          from public.recuento_tienda_lineas l join r on r.id = l.recuento_id),
  g as (select l.producto_id, l.formato_id, sum(l.contadas1)::int as contadas, sum(l.diferencia)::int as diferencia,
               string_agg(l.nombre || ' ' || l.contadas1, ' + ' order by l.nombre) as detalle
          from l group by 1, 2),
  d as (select p.nombre || ' ' || f.nombre || ': contadas ' || g.contadas || ' (' || g.detalle || '), la app decía '
               || (g.contadas - g.diferencia) || ' ('
               || case when g.diferencia < 0 then 'faltan ' || -g.diferencia else 'sobran ' || g.diferencia end || ')' as texto,
               c.orden as co, c.nombre as cn, p.orden as po, p.nombre as pn, f.orden as fo, f.nombre as fn
          from g join public.catalogo_productos p on p.id = g.producto_id
          join public.catalogo_formatos f on f.id = g.formato_id
          join public.catalogo_categorias c on c.id = p.categoria_id
         where g.diferencia <> 0)
  select case
    when exists (select 1 from m where not exists (select 1 from r where r.centro_id = m.id))
      then array['- Recuento de cajas: sin hacer en '
                 || (select string_agg(m.nombre, ' y ' order by m.nombre) from m
                      where not exists (select 1 from r where r.centro_id = m.id))]
    when not exists (select 1 from d) then array['- Recuento de cajas: sin diferencias (' || (select count(*) from g)
                                                 || case when (select count(*) from g) = 1 then ' línea)' else ' líneas)' end]
    else array['- Recuento de cajas: ' || (select count(*) from d)
               || case when (select count(*) from d) = 1 then ' con diferencia:' else ' con diferencias:' end]
         || array(select '  · ' || d.texto from d order by d.co, d.cn, d.po, d.pn, d.fo, d.fn) end
$$;

-- ---------------------------------------------------------------------------
-- 4. Lo recibido en un envío entra en el stock de la tienda
-- ---------------------------------------------------------------------------
-- Lo enviado (los productos, sin pedidos de cliente ni peticiones) − lo que falta + lo que llega de más, con los
-- nombres del catálogo. Solo con ventas en la tablet en esa tienda; una sola vez por envío.
create or replace function motor.recibir_envio_stock(p_bolsa uuid, p_ahora timestamptz, p_persona_tienda uuid, p_nombre text)
returns void language plpgsql set search_path = '' as $$
declare
  b public.bolsas_tienda;
  v_contenido jsonb;
begin
  select * into b from public.bolsas_tienda where id = p_bolsa;
  if b.id is null or not motor.ventas_activas(b.centro_id)
     or exists (select 1 from public.movimientos_stock_tienda m where m.bolsa_tienda_id = b.id) then
    return;
  end if;
  v_contenido := motor.bolsa_contenido(b.reparto_id, motor.destino_envio(b.centro_id));
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                               persona_tienda_id, nombre, creado_en, bolsa_tienda_id)
  select b.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, sum(s.cantidad)::int, 'envio',
         p_persona_tienda, p_nombre, p_ahora, b.id
    from (
      -- Lo enviado, y lo que falta o sobra de cada caja de la lista (por su clave).
      select c ->> 'producto' as producto, c ->> 'formato' as formato,
             (c ->> 'cantidad')::int
             - coalesce((select sum((f ->> 'cantidad')::int) from jsonb_array_elements(coalesce(b.faltan, '[]')) f
                          where f ->> 'clave' = c ->> 'clave'), 0)
             + coalesce((select sum((f ->> 'cantidad')::int) from jsonb_array_elements(coalesce(b.sobran, '[]')) f
                          where f ->> 'clave' = c ->> 'clave'), 0) as cantidad
        from jsonb_array_elements(v_contenido -> 'productos') c
      union all
      -- Lo que ha llegado y no estaba en la lista («de_mas:producto|formato»).
      select split_part(substr(f ->> 'clave', 8), '|', 1), split_part(substr(f ->> 'clave', 8), '|', 2), (f ->> 'cantidad')::int
        from jsonb_array_elements(coalesce(b.sobran, '[]')) f where f ->> 'clave' like 'de_mas:%') s
    cross join lateral motor.producto_hoja(s.producto, s.formato) x
   where x.producto_id is not null and x.formato_id is not null
   group by x.producto_id, x.formato_id
  having sum(s.cantidad) <> 0;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Lo que va de camino a las tiendas
-- ---------------------------------------------------------------------------
create or replace function motor.en_camino_tiendas(p_ahora timestamptz)
returns table (centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
language sql stable set search_path = '' as $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma (lo recibido pasa a su stock);
  -- las bolsas del reparto, como hasta ahora; sin los pedidos de cliente.
  select motor.unidad_stock(e.destino_id), x.producto_id, x.formato_id, sum(e.cantidad_hecha)::int
    from public.tareas t
    join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa' and e.cantidad_hecha > 0
                                 and coalesce(e.lote, '') not like 'pedido:%'
    join public.centros_trabajo c on c.id = e.destino_id and c.tipo in ('tienda', 'destino')
    cross join lateral motor.producto_hoja(e.producto, e.formato) x
    left join lateral (
      select max(l.fijada_en) as en
        from public.recuento_tienda_lineas l join public.recuentos_tienda r on r.id = l.recuento_id
       where r.centro_id = e.destino_id and l.producto_id = x.producto_id and l.formato_id = x.formato_id
         and l.fijada_en <= p_ahora) u on true
    left join lateral (
      select min(b.reposicion_en) as en
        from public.repartos rp join public.bolsas_tienda b on b.reparto_id = rp.id
       where rp.tipo = 'envio' and (rp.resultado -> 'tareas' ->> 'bolsas')::uuid = t.id) rc on true
   where t.estado = 'hecha' and t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes')
     and t.terminada_en <= p_ahora and x.producto_id is not null and x.formato_id is not null
     and case when t.clave <> 'bolsas'
              then (rc.en is null or rc.en > p_ahora) and t.terminada_en > p_ahora - interval '7 days'
              when u.en is not null then t.terminada_en > u.en
              else p_ahora <= motor.en_local(motor.fecha_local(t.terminada_en),
                                             motor.config_hora('en_camino_reparto_hasta', '23:30'))
                   and t.terminada_en > p_ahora - interval '1 day' end
   group by 1, 2, 3
$$;

-- ---------------------------------------------------------------------------
-- 6. Las funciones que cambian
-- ---------------------------------------------------------------------------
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
  v_conjunto boolean;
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

  v_conjunto := motor.recuento_conjunto(motor.unidad_stock(v_centro));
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
           -- T-0026: en un recuento conjunto (Rentería y Donosti), sin segunda vuelta: cada línea queda contada a esa hora
           -- y la diferencia del grupo la pone motor.fijar_recuento_grupo cuando han contado todas.
           case when v_conjunto or s.cajas = s.esperadas then 0 end, case when v_conjunto or s.cajas = s.esperadas then p_ahora end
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
  if v_conjunto then
    perform motor.fijar_recuento_grupo(p_persona, motor.unidad_stock(v_centro), r.fecha, p_ahora);
  end if;
  perform motor.registrar('recuento_contado', p_persona, t.jornada_id, t.id,
    jsonb_build_object('vuelta', v_vuelta, 'lineas', jsonb_array_length(v_conteo), 'a_recontar', v_recontar,
                       'a_las', p_ahora, 'por', tt.nombre));
  return motor.recuento_de(t.id) || jsonb_build_object('ya_guardado', false);
end;
$$;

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
    -- T-0026: también cuenta para el recuento conjunto (no tenía nada que contar).
    if motor.recuento_conjunto(motor.unidad_stock(v_centro)) then
      perform motor.fijar_recuento_grupo(p_persona, motor.unidad_stock(v_centro), r.fecha, p_ahora);
    end if;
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

create or replace function motor.recuento_de(p_tarea uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  t public.tareas;
  j public.jornadas;
  r public.recuentos_tienda;
  v_pares jsonb;
  v_unidad uuid;
begin
  select * into t from public.tareas where id = p_tarea;
  select * into j from public.jornadas where id = t.jornada_id;
  select * into r from public.recuentos_tienda where tarea_id = p_tarea;
  v_unidad := motor.unidad_stock(j.centro_id);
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
    'contadas', (select count(*)::int from public.recuento_tienda_lineas l where l.recuento_id = r.id))
    -- T-0026: el recuento conjunto (Rentería y Donosti): cada una cuenta lo de su tienda y la app lo suma.
    || case when motor.recuento_conjunto(v_unidad) then jsonb_build_object('grupo', motor.grupo_recuento_json(v_unidad, j.fecha))
            else '{}'::jsonb end;
end;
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
  v_grupos uuid[] := '{}';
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
    select c.id, c.nombre, jo.id as jornada, motor.unidad_stock(c.id) as unidad,
           motor.recuento_conjunto(motor.unidad_stock(c.id)) as conjunto
      from public.jornadas jo
      join public.personas p on p.id = jo.persona_id and p.rol = 'tienda'
      join public.centros_trabajo c on c.id = jo.centro_id and c.tipo = 'tienda'
     where jo.fecha = p_fecha and motor.ventas_activas(c.id) and not motor.dia_cerrado(c.id, p_fecha)
     order by c.nombre
  loop
    if not v_ventas then
      v_lineas := v_lineas || ''::text || 'VENTAS EN LA TABLET · recuento de cajas y cierre de caja'::text;
      v_ventas := true;
    end if;
    if v_tienda.conjunto then
      -- T-0026: Rentería y Donosti, un solo stock: el recuento sumado y el cierre de caja de cada una.
      continue when v_tienda.unidad = any (v_grupos);
      v_grupos := v_grupos || v_tienda.unidad;
      v_lineas := v_lineas || (motor.nombre_grupo(v_tienda.unidad) || ':');
      v_lineas := v_lineas || motor.recuento_correo_grupo(v_tienda.unidad, p_fecha)
                  || array(select '- ' || c.nombre || ' · ' || substr(x.linea, 3)
                             from public.centros_trabajo c
                             cross join lateral unnest(motor.caja_correo(c.id, p_fecha)) x(linea)
                            where c.id in (select motor.miembros_stock(v_tienda.unidad)) and motor.ventas_activas(c.id)
                            order by c.nombre);
    else
      v_lineas := v_lineas || (v_tienda.nombre || ':');
      v_lineas := v_lineas || motor.recuento_correo(v_tienda.jornada) || motor.caja_correo(v_tienda.id, p_fecha);
    end if;
  end loop;
  v_texto := array_to_string(v_lineas, E'\n');
  return jsonb_build_object(
    'asunto', 'Tiendas · ' || v_dia || ' ' || to_char(p_fecha, 'DD/MM') || ' · ' || v_n || ' sin hacer o con retraso · '
              || v_m || ' sin respuesta',
    'texto', v_texto);
end;
$$;

create or replace function motor.confirmar_envio_de(p_persona uuid, p_envio uuid, p_faltan jsonb, p_nota text,
                                                    p_ahora timestamptz, p_llegado jsonb default null,
                                                    p_de_mas jsonb default null)
returns jsonb language plpgsql set search_path = '' as $$
declare
  pe public.personas;
  b public.bolsas_tienda;
  v_jornada uuid;
  tt public.turnos_tienda;
  v_dif jsonb;
  v_faltan jsonb;
  v_sobran jsonb;
  v_hay boolean;
  v_nota text := nullif(btrim(regexp_replace(coalesce(p_nota, ''), '\s+', ' ', 'g')), '');
  v_incidencia uuid;
begin
  select * into pe from public.personas where id = p_persona;
  select bt.* into b from public.bolsas_tienda bt join public.repartos r on r.id = bt.reparto_id and r.tipo = 'envio'
   where bt.id = p_envio and bt.centro_id = pe.centro_id for update of bt;
  if b.id is null then
    return motor.error('NO_ENCONTRADO', 'Ese envío no existe.');
  end if;
  if b.reposicion is not null then
    return motor.error('ESTADO_NO_VALIDO', 'Ese envío ya está confirmado.', jsonb_build_object('resultado', b.reposicion));
  end if;
  v_jornada := motor.generar_jornada(p_persona, motor.fecha_local(p_ahora));
  if v_jornada is null then
    return motor.error('SIN_JORNADA', 'Hoy la tienda no abre.');
  end if;
  tt := motor.en_turno_tienda(v_jornada);
  if tt.id is null then
    return motor.error('SIN_PERSONA', 'Elige primero quién está en la tienda.');
  end if;
  v_dif := motor.faltan_de_lista(motor.bolsa_contenido(b.reparto_id, motor.destino_envio(b.centro_id)), p_faltan,
                                 p_llegado, p_de_mas);
  if v_dif ? 'error' then
    return v_dif;
  end if;
  v_faltan := v_dif -> 'faltan';
  v_sobran := v_dif -> 'sobran';
  v_hay := jsonb_array_length(v_faltan) + jsonb_array_length(v_sobran) > 0;
  if v_nota is not null and length(v_nota) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'La nota, en una línea (200 letras como máximo).');
  end if;

  if v_hay then
    insert into public.incidencias (jornada_id, persona_id, descripcion, iniciada_en, id_cliente, opcion, quien, estado, creada_por)
    values (v_jornada, p_persona,
            'Envío del ' || to_char(b.fecha, 'DD/MM') || '. ' || motor.diferencias_texto(v_faltan, v_sobran)
              || coalesce('. ' || v_nota, '') || ' (' || tt.nombre || ')',
            p_ahora, md5('falta_envio:' || b.id)::uuid, 'falta_envio', 'administracion', 'abierta', p_persona)
    on conflict (id_cliente) do nothing
    returning id into v_incidencia;
  end if;
  update public.bolsas_tienda
     set reposicion = case when v_hay then 'falta' else 'bien' end,
         reposicion_en = p_ahora, reposicion_por = tt.nombre, faltan = v_faltan, sobran = v_sobran,
         incidencia_id = v_incidencia
   where id = b.id;
  -- T-0026: lo recibido entra en el stock de la tienda (en Gipuzkoa, el de Rentería y Donosti).
  perform motor.recibir_envio_stock(b.id, p_ahora, tt.persona_tienda_id, tt.nombre);
  perform motor.registrar('envio_confirmado', p_persona, v_jornada, null,
                          jsonb_build_object('envio', b.id, 'reparto', b.reparto_id, 'faltan', v_faltan, 'sobran', v_sobran,
                                             'nota', v_nota, 'incidencia', v_incidencia, 'por', tt.nombre, 'a_las', p_ahora));
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

create or replace function motor.datos_hoja_app(p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  with s as (select * from motor.stock_almacen_esperado(p_ahora)),
  o as (select * from motor.salidas_tiendas_semana(p_ahora)),
  -- T-0026: las tiendas por su stock: Rentería y Donosti juntas, como GIPUZKOA.
  t as (select distinct u.id, u.codigo from public.centros_trabajo c
          join public.centros_trabajo u on u.id = motor.unidad_stock(c.id) where c.tipo = 'tienda'),
  mt as (select motor.unidad_stock(m.centro_id) as centro_id, m.producto_id, m.formato_id, sum(m.cantidad)::int as cajas
           from public.movimientos_stock_tienda m group by 1, 2, 3),
  ec as (select * from motor.en_camino_tiendas(p_ahora)),
  f as (
    select x.producto_id, x.formato_id, fo.nombre, fo.orden, motor.gramos_texto(fo.nombre) as gramos,
           (select s.esperado from s where s.tipo = 'cajas' and s.producto_id = x.producto_id and s.formato_id = x.formato_id)
             as almacen,
           coalesce((select o.consumo from o where o.producto_id = x.producto_id and o.formato_id = x.formato_id), 0) as consumo,
           (select coalesce(jsonb_object_agg(t.codigo, coalesce(mt.cajas, 0)), '{}'::jsonb)
              from t left join mt on mt.centro_id = t.id and mt.producto_id = x.producto_id and mt.formato_id = x.formato_id)
             as tiendas,
           coalesce((select sum(mt.cajas) from mt join t on t.id = mt.centro_id
                      where mt.producto_id = x.producto_id and mt.formato_id = x.formato_id), 0) as en_tiendas,
           coalesce((select sum(ec.cajas) from ec where ec.producto_id = x.producto_id and ec.formato_id = x.formato_id), 0)
             as en_camino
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
                else coalesce(p.granel, 0) + coalesce((select sum((f.almacen + f.en_tiendas + f.en_camino) * coalesce(f.gramos, 1))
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
                                                     'consumo', round(f.consumo, 2), 'tiendas', f.tiendas,
                                                     'en_camino', f.en_camino)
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
    -- R3 como la hoja (propietario, 22/12/2026): contador = cajas de todas partes (almacén + tiendas + en camino)
    -- − una semana de ventas; 0 = una semana cubierta. Sin recuento del almacén, sin contador.
    'conteo', coalesce((
      select jsonb_agg(c.x || jsonb_build_object('total', z.total, 'contador', z.total - (c.x ->> 'consumo')::numeric)
                       order by c.n)
        from jsonb_array_elements(motor.datos_stock_app(p_ahora) -> 'lineas') with ordinality c(x, n)
        cross join lateral (
          select case when c.x ->> 'cajas' is not null
                      then (c.x ->> 'cajas')::numeric + coalesce(sum(f.en_tiendas + f.en_camino), 0) end as total
            from f join public.catalogo_productos pr on pr.id = f.producto_id
           where f.formato_id = (c.x ->> 'formato_id')::uuid
             and case when (c.x ->> 'por_categoria')::boolean then pr.categoria_id = (c.x ->> 'categoria_id')::uuid
                      else f.producto_id = (c.x ->> 'producto_id')::uuid end) z), '[]'::jsonb),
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

revoke execute on function motor.unidad_stock(uuid) from public;
revoke execute on function motor.miembros_stock(uuid) from public;
revoke execute on function motor.recuento_conjunto(uuid) from public;
revoke execute on function motor.nombre_grupo(uuid) from public;
revoke execute on function motor.fijar_recuento_grupo(uuid, uuid, date, timestamptz) from public;
revoke execute on function motor.grupo_recuento_json(uuid, date) from public;
revoke execute on function motor.recuento_correo_grupo(uuid, date) from public;
revoke execute on function motor.recibir_envio_stock(uuid, timestamptz, uuid, text) from public;
