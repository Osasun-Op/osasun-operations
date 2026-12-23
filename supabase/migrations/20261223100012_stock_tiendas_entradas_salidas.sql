-- T-0026 · segunda parte (coordinador, 23/12/2026): lo que entra y sale del stock de las tiendas. Solo cambia algo en
-- las tiendas con ventas en la tablet (ventas_tienda_activa) y, para el almacén, con stock_almacen_activo en true.
--   1. Lo recibido en el reparto: al apuntar la reposición («Coloca y apunta la reposición»), lo recibido entra en el
--      stock de la tienda, con la misma regla que el envío: lo enviado − lo que falta + lo que llega de más (movimiento
--      «reparto»). No hay otro botón de entradas. Las cajas que la bolsa trae de otra tienda (R1e, «Avisa a…») restan
--      en esa tienda (movimiento «traspaso»). Lo que va de camino a una tienda con ventas en la tablet: hasta que apunta
--      la reposición (o recuenta esa línea), 7 días como mucho.
--   2. «Retirar producto» (tablet): por orden de Administración, mal estado / devolución u otros (con el motivo escrito).
--      Resta del stock de la tienda (movimiento «retirada»); queda en retiradas_tienda (Administración la lee).
--   3. Atascados entregados (la tarea de productos atascados que ya existe): restan en la tienda de origen y suman en
--      la que lo ha pedido, si el operario se lo lleva directo (movimiento «atascado»). Los que van al almacén suman en
--      el almacén; si los ha pedido una tienda por envío, salen del almacén con ese envío y entran en la tienda al
--      confirmarlo. Ninguna pantalla cambia.
-- Deshacer: volver a crear motor.recibir_envio_stock, motor.en_camino_tiendas (20261222220012),
-- motor.apuntar_reposicion_de (20261112093012), motor.atascado_entregado (la última que la tocó) y
-- motor.movimientos_stock_almacen (20261222200012); borrar motor.atascado_stock, motor.retirar_producto_de,
-- motor.retiradas_json, motor.api_retirar_producto y public.retirar_producto; borrar los movimientos de los motivos
-- nuevos, las columnas retirada_id y atascado_id, la tabla retiradas_tienda y volver a poner el check de motivo.

-- ---------------------------------------------------------------------------
-- 1. Motivos, columnas y la tabla de lo retirado
-- ---------------------------------------------------------------------------
alter table public.movimientos_stock_tienda drop constraint movimientos_stock_tienda_motivo_check;
alter table public.movimientos_stock_tienda add constraint movimientos_stock_tienda_motivo_check
  check (motivo in ('venta', 'regalo', 'entrega', 'anulacion', 'recuento', 'envio', 'reparto', 'traspaso', 'retirada',
                    'atascado'));
comment on column public.movimientos_stock_tienda.bolsa_tienda_id is
  'T-0026: el envío o la bolsa del reparto de la que sale el movimiento («envio», «reparto», «traspaso» o «atascado»).';

create table public.retiradas_tienda (
  id uuid primary key default gen_random_uuid(),
  centro_id uuid not null references public.centros_trabajo (id),
  fecha date not null,
  producto_id uuid not null references public.catalogo_productos (id),
  formato_id uuid not null references public.catalogo_formatos (id),
  cantidad integer not null check (cantidad between 1 and 999),
  motivo text not null check (motivo in ('administracion', 'mal_estado', 'otros')),
  texto text check (texto is null or length(texto) <= 200),
  jornada_id uuid references public.jornadas (id),
  persona_tienda_id uuid references public.personas_tienda (id),
  nombre text,
  id_cliente uuid not null unique,
  creada_en timestamptz not null default now(),
  check (motivo <> 'otros' or texto is not null)
);
comment on table public.retiradas_tienda is
  'T-0026: «Retirar producto» de la tablet (por orden de Administración, mal estado / devolución u otros). Resta del stock de la tienda.';
create index retiradas_tienda_centro_fecha_idx on public.retiradas_tienda (centro_id, fecha);
create index retiradas_tienda_producto_idx on public.retiradas_tienda (producto_id);
create index retiradas_tienda_formato_idx on public.retiradas_tienda (formato_id);
create index retiradas_tienda_jornada_idx on public.retiradas_tienda (jornada_id);
create index retiradas_tienda_persona_idx on public.retiradas_tienda (persona_tienda_id);
revoke all on public.retiradas_tienda from anon, authenticated;
grant select on public.retiradas_tienda to authenticated;
alter table public.retiradas_tienda enable row level security;
create policy lectura on public.retiradas_tienda for select to authenticated using ((select motor.es_admin()));

alter table public.movimientos_stock_tienda add column retirada_id uuid references public.retiradas_tienda (id);
alter table public.movimientos_stock_tienda add column atascado_id uuid references public.atascados (id);
comment on column public.movimientos_stock_tienda.retirada_id is 'T-0026: la retirada («Retirar producto») del movimiento «retirada».';
comment on column public.movimientos_stock_tienda.atascado_id is 'T-0026: el atascado entregado del movimiento «atascado».';
create index movimientos_stock_tienda_retirada_idx on public.movimientos_stock_tienda (retirada_id);
create index movimientos_stock_tienda_atascado_idx on public.movimientos_stock_tienda (atascado_id);

-- ---------------------------------------------------------------------------
-- 2. Lo recibido en el reparto y en el envío
-- ---------------------------------------------------------------------------
-- Al confirmar un envío o apuntar la reposición de una bolsa del reparto: lo recibido entra en el stock de la tienda
-- (lo enviado, sin pedidos de cliente ni peticiones, − lo que falta + lo que llega de más), si tiene ventas en la
-- tablet. Lo que la bolsa trae de otra tienda (R1e) resta en esa tienda. Los atascados pedidos por envío entran en la
-- tienda que los pidió. Cada parte, una sola vez por bolsa.
create or replace function motor.recibir_envio_stock(p_bolsa uuid, p_ahora timestamptz, p_persona_tienda uuid, p_nombre text)
returns void language plpgsql set search_path = '' as $$
declare
  b public.bolsas_tienda;
  v_tipo text;
  v_destino uuid;
  v_contenido jsonb;
begin
  select * into b from public.bolsas_tienda where id = p_bolsa;
  if b.id is null then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('recibir:' || b.id, 0));
  select r.tipo into v_tipo from public.repartos r where r.id = b.reparto_id;
  v_destino := coalesce(motor.destino_envio(b.centro_id), b.centro_id);
  v_contenido := motor.bolsa_contenido(b.reparto_id, v_destino);

  -- Lo recibido en la tienda.
  if motor.ventas_activas(b.centro_id)
     and not exists (select 1 from public.movimientos_stock_tienda m
                      where m.bolsa_tienda_id = b.id and m.motivo in ('envio', 'reparto')) then
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                                 persona_tienda_id, nombre, creado_en, bolsa_tienda_id)
    select b.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, sum(s.cantidad)::int,
           case when v_tipo = 'envio' then 'envio' else 'reparto' end, p_persona_tienda, p_nombre, p_ahora, b.id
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
  end if;

  -- Lo que la bolsa trae de otra tienda (R1e): sale de esa tienda.
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en,
                                               bolsa_tienda_id)
  select (d ->> 'origen_id')::uuid, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, -sum((d ->> 'cantidad')::int)::int,
         'traspaso', p_ahora, b.id
    from jsonb_array_elements(v_contenido -> 'productos') c
    cross join lateral jsonb_array_elements(coalesce(c -> 'de', '[]')) d
    cross join lateral motor.producto_hoja(c ->> 'producto', c ->> 'formato') x
   where x.producto_id is not null and x.formato_id is not null and motor.ventas_activas((d ->> 'origen_id')::uuid)
     and not exists (select 1 from public.movimientos_stock_tienda m
                      where m.bolsa_tienda_id = b.id and m.motivo = 'traspaso')
   group by 1, 3, 4;

  -- Los atascados que había pedido una tienda por envío: entran en esa tienda (salvo si faltan).
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en,
                                               bolsa_tienda_id, atascado_id)
  select p.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, a.cantidad, 'atascado', p_ahora, b.id, a.id
    from public.peticiones_tienda p
    join public.atascados a on a.peticion_id = p.id
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where p.reparto_id = b.reparto_id and p.tipo = 'atascado'
     and (select d.destino_id from motor.destino_peticion(p.centro_id) d) = v_destino
     and x.producto_id is not null and x.formato_id is not null and motor.ventas_activas(p.centro_id)
     and not exists (select 1 from jsonb_array_elements(coalesce(b.faltan, '[]')) f
                      where upper(f ->> 'clave') = upper('peticion:' || p.texto))
     and not exists (select 1 from public.movimientos_stock_tienda m where m.atascado_id = a.id and m.cantidad > 0);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Atascados entregados
-- ---------------------------------------------------------------------------
-- Al entregarse (el operario cierra la recogida): resta en la tienda de origen y, si va directo a la tienda que lo ha
-- pedido, suma en ella. Lo que va al almacén lo suma el almacén (motor.movimientos_stock_almacen).
create or replace function motor.atascado_stock(p_id uuid, p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  a public.atascados;
  x record;
begin
  select * into a from public.atascados where id = p_id;
  if a.id is null or a.estado <> 'entregado' then
    return;
  end if;
  select h.producto_id, h.formato_id into x from motor.producto_hoja(a.producto, a.formato) h;
  if x.producto_id is null or x.formato_id is null then
    return;
  end if;
  if motor.ventas_activas(a.centro_id)
     and not exists (select 1 from public.movimientos_stock_tienda m where m.atascado_id = a.id and m.cantidad < 0) then
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en,
                                                 atascado_id)
    values (a.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, -a.cantidad, 'atascado', p_ahora, a.id);
  end if;
  if a.pedido_por is not null and motor.ventas_activas(a.pedido_por)
     and (select d.tipo from motor.destino_peticion(a.pedido_por) d) is distinct from 'envio'
     and not exists (select 1 from public.movimientos_stock_tienda m where m.atascado_id = a.id and m.cantidad > 0) then
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en,
                                                 atascado_id)
    values (a.pedido_por, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, a.cantidad, 'atascado', p_ahora, a.id);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. «Retirar producto» (tablet)
-- ---------------------------------------------------------------------------
create or replace function motor.retiradas_json(p_centro uuid, p_fecha date)
returns jsonb language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', r.id, 'producto_id', r.producto_id, 'formato_id', r.formato_id,
           'texto', btrim(p.nombre || ' ' || f.nombre), 'cantidad', r.cantidad, 'motivo', r.motivo, 'motivo_texto', r.texto,
           'nombre', r.nombre, 'a_las', to_char(r.creada_en at time zone 'Europe/Madrid', 'HH24:MI'))
         order by r.creada_en), '[]'::jsonb)
    from public.retiradas_tienda r
    join public.catalogo_productos p on p.id = r.producto_id
    join public.catalogo_formatos f on f.id = r.formato_id
   where r.centro_id = p_centro and r.fecha = p_fecha
$$;

create or replace function motor.retirar_producto_de(p_persona uuid, p_id_cliente uuid, p_producto uuid, p_formato uuid,
                                                     p_cantidad integer, p_motivo text, p_texto text, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_centro uuid := motor.centro_ventas(p_persona);
  v_texto text := nullif(btrim(regexp_replace(coalesce(p_texto, ''), '\s+', ' ', 'g')), '');
  r public.retiradas_tienda;
  t record;
  v_id uuid;
begin
  if v_centro is null then
    return motor.error_ventas_inactivas();
  end if;
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el id_cliente.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('retirada:' || p_id_cliente, 0));
  select * into r from public.retiradas_tienda where id_cliente = p_id_cliente;
  if r.id is not null then
    if r.centro_id <> v_centro then
      return motor.error('DATOS_NO_VALIDOS', 'Ese id_cliente ya se ha usado.');
    end if;
    return jsonb_build_object('retiradas', motor.retiradas_json(r.centro_id, r.fecha), 'ya_guardada', true);
  end if;
  if not exists (select 1 from public.catalogo_producto_formatos pf
                  where pf.producto_id = p_producto and pf.formato_id = p_formato) then
    return motor.error('DATOS_NO_VALIDOS', 'Elige el producto y el formato de la lista.');
  end if;
  if p_cantidad is null or p_cantidad not between 1 and 999 then
    return motor.error('DATOS_NO_VALIDOS', 'Cuántas cajas: de 1 a 999.');
  end if;
  if p_motivo is null or p_motivo not in ('administracion', 'mal_estado', 'otros') then
    return motor.error('DATOS_NO_VALIDOS', 'Elige por qué: orden de Administración, mal estado o devolución, u otros.');
  end if;
  if p_motivo = 'otros' and (v_texto is null or length(v_texto) < 10) then
    return motor.error('MOTIVO_OBLIGATORIO', 'Escribe por qué lo retiras (10 letras como mínimo).');
  end if;
  if length(v_texto) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'El motivo, en una línea (200 letras como máximo).');
  end if;
  select * into t from motor.turno_venta(p_persona, p_ahora);
  if t.error is not null then
    return t.error;
  end if;
  insert into public.retiradas_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, texto, jornada_id,
                                       persona_tienda_id, nombre, id_cliente, creada_en)
  values (v_centro, motor.fecha_local(p_ahora), p_producto, p_formato, p_cantidad, p_motivo, v_texto, t.jornada_id,
          (t.turno).persona_tienda_id, (t.turno).nombre, p_id_cliente, p_ahora)
  returning id into v_id;
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                               persona_tienda_id, nombre, creado_en, retirada_id)
  values (v_centro, motor.fecha_local(p_ahora), p_producto, p_formato, -p_cantidad, 'retirada',
          (t.turno).persona_tienda_id, (t.turno).nombre, p_ahora, v_id);
  perform motor.registrar('producto_retirado', p_persona, t.jornada_id, null,
                          jsonb_build_object('retirada', v_id, 'motivo', p_motivo, 'cantidad', p_cantidad, 'a_las', p_ahora,
                                             'por', (t.turno).nombre));
  return jsonb_build_object('retiradas', motor.retiradas_json(v_centro, motor.fecha_local(p_ahora)), 'ya_guardada', false);
end;
$$;

create or replace function motor.api_retirar_producto(p_id_cliente uuid, p_producto_id uuid, p_formato_id uuid,
                                                      p_cantidad integer, p_motivo text, p_texto text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.retirar_producto_de(auth.uid(), p_id_cliente, p_producto_id, p_formato_id, p_cantidad, p_motivo, p_texto, now());
end; $$;

create or replace function public.retirar_producto(id_cliente uuid, producto_id uuid, formato_id uuid, cantidad integer,
                                                   motivo text, texto text default null)
returns jsonb language sql set search_path = '' as $$
  select motor.api_retirar_producto(id_cliente, producto_id, formato_id, cantidad, motivo, texto) $$;

-- ---------------------------------------------------------------------------
-- 5. Lo que va de camino a las tiendas
-- ---------------------------------------------------------------------------
create or replace function motor.en_camino_tiendas(p_ahora timestamptz)
returns table (centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
language sql stable set search_path = '' as $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma; la bolsa del reparto a una tienda
  -- con ventas en la tablet, hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho (lo recibido pasa
  -- a su stock); a las demás, como hasta ahora; sin los pedidos de cliente.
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
       where (rp.resultado -> 'tareas' ->> 'bolsas')::uuid = t.id
         and coalesce(motor.destino_envio(b.centro_id), b.centro_id) = e.destino_id) rc on true
   where t.estado = 'hecha' and t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes')
     and t.terminada_en <= p_ahora and x.producto_id is not null and x.formato_id is not null
     and case when t.clave <> 'bolsas'
              then (rc.en is null or rc.en > p_ahora) and t.terminada_en > p_ahora - interval '7 days'
              when motor.ventas_activas(e.destino_id)
              then (rc.en is null or rc.en > p_ahora) and (u.en is null or t.terminada_en > u.en)
                   and t.terminada_en > p_ahora - interval '7 days'
              when u.en is not null then t.terminada_en > u.en
              else p_ahora <= motor.en_local(motor.fecha_local(t.terminada_en),
                                             motor.config_hora('en_camino_reparto_hasta', '23:30'))
                   and t.terminada_en > p_ahora - interval '1 day' end
   group by 1, 2, 3
$$;

-- ---------------------------------------------------------------------------
-- 6. Las funciones que cambian
-- ---------------------------------------------------------------------------
create or replace function motor.apuntar_reposicion_de(p_persona uuid, p_tarea uuid, p_faltan jsonb, p_nota text, p_ahora timestamp with time zone, p_llegado jsonb DEFAULT NULL::jsonb, p_de_mas jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 language plpgsql
 SET search_path TO ''
AS $$
declare
  v_error jsonb := motor.tarea_tienda_marcable(p_persona, p_tarea, 'reposicion', p_ahora);
  t public.tareas;
  j public.jornadas;
  b public.bolsas_tienda;
  tt public.turnos_tienda;
  v_contenido jsonb;
  v_dif jsonb;
  v_faltan jsonb;
  v_sobran jsonb;
  v_hay boolean;
  v_nota text := nullif(btrim(regexp_replace(coalesce(p_nota, ''), '\s+', ' ', 'g')), '');
  v_incidencia uuid;
begin
  if v_error is not null then
    return v_error;
  end if;
  select * into t from public.tareas where id = p_tarea;
  select * into j from public.jornadas where id = t.jornada_id;
  select * into b from public.bolsas_tienda where centro_id = j.centro_id and fecha = j.fecha;
  tt := motor.en_turno_tienda(j.id);
  v_contenido := motor.bolsa_contenido(b.reparto_id, b.centro_id);
  -- Lo que falta o sobra, con la lista (Tarea 30b: la misma comprobación que en «Envíos»; Tarea 39: también lo de más).
  v_dif := motor.faltan_de_lista(v_contenido, p_faltan, p_llegado, p_de_mas);
  if v_dif ? 'error' then
    return v_dif;
  end if;
  v_faltan := v_dif -> 'faltan';
  v_sobran := v_dif -> 'sobran';
  v_hay := jsonb_array_length(v_faltan) + jsonb_array_length(v_sobran) > 0;
  if v_nota is not null and length(v_nota) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'La nota, en una línea (200 letras como máximo).');
  end if;

  if not v_hay then
    perform motor.cerrar_tarea_tienda(p_persona, t.id, 'hecha', 'Reposición metida, todo bien', null, 'tarea_terminada', p_ahora);
  else
    insert into public.incidencias (jornada_id, persona_id, tarea_id, descripcion, iniciada_en, id_cliente, opcion, quien,
                                    estado, creada_por)
    values (j.id, p_persona, t.id,
            'Bolsa del reparto del ' || to_char(j.fecha, 'DD/MM') || '. ' || motor.diferencias_texto(v_faltan, v_sobran)
              || coalesce('. ' || v_nota, '') || coalesce(' (' || tt.nombre || ')', ''),
            p_ahora, md5('falta_reposicion:' || b.id)::uuid, 'falta_reposicion', 'administracion', 'abierta', p_persona)
    on conflict (id_cliente) do nothing
    returning id into v_incidencia;
    perform motor.cerrar_tarea_tienda(p_persona, t.id, 'hecha', 'Falta o sobra algo', null, 'tarea_terminada', p_ahora);
    perform motor.registrar('falta_reposicion', p_persona, j.id, t.id,
                            jsonb_build_object('incidencia', v_incidencia, 'faltan', v_faltan, 'sobran', v_sobran,
                                               'nota', v_nota, 'a_las', p_ahora));
  end if;
  update public.bolsas_tienda
     set reposicion = case when v_hay then 'falta' else 'bien' end,
         reposicion_en = p_ahora, reposicion_por = tt.nombre, faltan = v_faltan, sobran = v_sobran,
         incidencia_id = v_incidencia
   where id = b.id;
  -- T-0026: lo recibido entra en el stock de la tienda (con ventas en la tablet).
  perform motor.recibir_envio_stock(b.id, p_ahora, tt.persona_tienda_id, tt.nombre);
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

create or replace function motor.atascado_entregado(p_incidencia uuid, p_persona uuid, p_ahora timestamp with time zone)
 RETURNS void
 language plpgsql
 SET search_path TO ''
AS $$
declare
  a public.atascados;
  d record;
  v_pet uuid;
begin
  select * into a from public.atascados where recogida_id = p_incidencia for update;
  if a.id is null or a.estado <> 'por_recoger' then
    return;
  end if;
  if a.pedido_por is not null then
    select x.tipo, x.prefijo into d from motor.destino_peticion(a.pedido_por) x;
    if d.tipo = 'envio' then
      insert into public.peticiones_tienda (centro_id, tipo, detalle, texto, producto, formato, cantidad, id_cliente,
                                            persona_tienda_id, nombre, creada_en)
      values (a.pedido_por, 'atascado', motor.cajas_texto(a.cantidad, a.producto, a.formato),
              left(coalesce(d.prefijo, '') || 'Atascado de ' || (select nombre from public.centros_trabajo where id = a.centro_id)
                   || ': ' || motor.cajas_texto(a.cantidad, a.producto, a.formato), 120),
              a.producto, a.formato, a.cantidad, md5('atascado:' || a.id || ':peticion')::uuid,
              a.pedido_por_persona, a.pedido_por_nombre, p_ahora)
      on conflict (id_cliente) do nothing
      returning id into v_pet;
    end if;
  end if;
  update public.atascados set estado = 'entregado', terminado_en = p_ahora, peticion_id = coalesce(v_pet, peticion_id)
   where id = a.id;
  -- T-0026: resta en la tienda de origen y suma en la que lo ha pedido (con ventas en la tablet).
  perform motor.atascado_stock(a.id, p_ahora);
  perform motor.registrar('atascado_entregado', p_persona, null, null,
                          jsonb_build_object('atascado', a.id, 'peticion', v_pet, 'a_las', p_ahora));
end;
$$;

create or replace function motor.movimientos_stock_almacen(p_desde timestamp with time zone)
 RETURNS TABLE(en timestamp with time zone, tipo text, producto_id uuid, formato_id uuid, materia_prima_id uuid, cantidad numeric, motivo text, origen_id uuid)
 language sql
 STABLE
 SET search_path TO ''
AS $$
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
  union all
  -- T-0026: los atascados que el operario deja en el almacén (sin pedir, o pedidos por una tienda que recibe por envío).
  select a.terminado_en, 'cajas', x.producto_id, x.formato_id, null, a.cantidad, 'atascado', a.id
    from public.atascados a
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and a.terminado_en > p_desde and x.producto_id is not null and x.formato_id is not null
     and (a.pedido_por is null or (select d.tipo from motor.destino_peticion(a.pedido_por) d) = 'envio')
  union all
  -- … y los que salen en el envío a la tienda que los pidió (su petición va en ese envío).
  select t.terminada_en, 'cajas', x.producto_id, x.formato_id, null, -a.cantidad, 'salida', a.id
    from public.atascados a
    join public.peticiones_tienda p on p.id = a.peticion_id
    join public.repartos r on r.id = p.reparto_id
    join public.tareas t on t.id = (r.resultado -> 'tareas' ->> 'bolsas')::uuid
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and t.estado = 'hecha' and t.terminada_en > p_desde and t.terminada_en > a.terminado_en
     and x.producto_id is not null and x.formato_id is not null
$$;

-- ---------------------------------------------------------------------------
-- 7. Permisos
-- ---------------------------------------------------------------------------
revoke execute on function motor.recibir_envio_stock(uuid, timestamptz, uuid, text), motor.atascado_stock(uuid, timestamptz),
  motor.retiradas_json(uuid, date), motor.retirar_producto_de(uuid, uuid, uuid, uuid, integer, text, text, timestamptz),
  motor.api_retirar_producto(uuid, uuid, uuid, integer, text, text)
from public;
grant execute on function motor.api_retirar_producto(uuid, uuid, uuid, integer, text, text) to authenticated;
revoke execute on function public.retirar_producto(uuid, uuid, uuid, integer, text, text) from public, anon;
grant execute on function public.retirar_producto(uuid, uuid, uuid, integer, text, text) to authenticated;
