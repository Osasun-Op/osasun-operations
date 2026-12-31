-- T-0035 y T-0043 — Cajas apartadas y atascados: el stock de la tienda se resta una sola vez y nunca queda en negativo
-- (decisión del propietario, 30 y 31/12/2026).
-- 1. Apartada = atascado «por_recoger» («Prepara 1 caja de … para recogida»). Apartar no mueve el stock (como hasta ahora).
-- 2. En el recuento, la persona cuenta la estantería y la app suma sola lo apartado de esa tienda
--    (recuento_tienda_lineas.apartadas). Cada línea lo enseña: «Lemoncello 4 gr (+1 apartada para Rentería)».
-- 3. Al recogerla, resta de la tienda. Al almacén, suma al almacén. A otra tienda del reparto, va de camino hasta que la
--    recibe: con «Ha llegado» (recibir_atascado) o, sola, en el recuento, si la caja ya está en la estantería. A una que
--    recibe por envío: en el almacén hasta que sale el envío y, desde ahí, de camino hasta que la tienda lo confirma.
-- 4. Si la tienda no la tiene en la app: corrección de recuento, su stock queda en 0 y aviso a Administración
--    (incidencia de la tienda, «recogida_sin_stock»; la tienda no la ve). El almacén la suma igual.
-- 5. Lo entregado antes queda como recibido: no se mueve nada guardado.
-- Deshacer: volver a crear las 14 funciones cambiadas como estaban en 20261230221540 y anteriores y quitar las 8 nuevas;
-- las columnas nuevas pueden quedarse.

alter table public.atascados add column recibido_en timestamptz;
comment on column public.atascados.recibido_en is 'T-0043: cuándo entró en el stock de la tienda que lo pidió.';
update public.atascados set recibido_en = terminado_en
 where estado = 'entregado' and pedido_por is not null and peticion_id is null;
update public.atascados a set recibido_en = m.creado_en
  from public.movimientos_stock_tienda m
 where a.peticion_id is not null and m.atascado_id = a.id and m.cantidad > 0;

alter table public.recuento_tienda_lineas add column apartadas integer not null default 0 check (apartadas >= 0);
comment on column public.recuento_tienda_lineas.apartadas is
  'T-0035: cajas apartadas al contar; se suman a las contadas para comparar con el stock.';

alter table public.incidencias drop constraint incidencias_opcion_check;
alter table public.incidencias add constraint incidencias_opcion_check check (opcion in (
  'comprar', 'varios', 'aviso', 'llega_mercancia', 'pedido_cliente', 'pedir_comprar', 'recogida_nacex', 'corregir',
  'falta_reposicion', 'sin_producto', 'descuadre', 'comentario_cliente', 'otros', 'falta_envio', 'atascado',
  'recogida_atascado', 'recogida_sin_stock'));

-- Lo apartado en una tienda, por línea del recuento, con su texto: «+1 apartada para Rentería».
create or replace function motor.apartadas_tienda(p_centro uuid)
returns table (producto_id uuid, formato_id uuid, cajas integer, texto text)
language sql stable set search_path = '' as $$
  select s.producto_id, s.formato_id, sum(s.cajas)::int,
         string_agg('+' || s.cajas || case when s.cajas = 1 then ' apartada para ' else ' apartadas para ' end || s.destino,
                    ' y ' order by s.destino)
    from (select x.producto_id, x.formato_id, coalesce(c.nombre, 'el almacén') as destino, sum(a.cantidad)::int as cajas
            from public.atascados a
            left join public.centros_trabajo c on c.id = a.pedido_por
            cross join lateral motor.producto_hoja(a.producto, a.formato) x
           where a.centro_id = p_centro and a.estado = 'por_recoger'
             and x.producto_id is not null and x.formato_id is not null
           group by 1, 2, 3) s
   group by 1, 2
$$;

-- Los atascados recogidos para esta tienda (de las del reparto) que todavía no ha recibido, 7 días como mucho.
create or replace function motor.atascados_de_camino(p_centro uuid)
returns table (atascado_id uuid, producto_id uuid, formato_id uuid, cajas integer, recogido_en timestamptz)
language sql stable set search_path = '' as $$
  select a.id, x.producto_id, x.formato_id, a.cantidad, a.terminado_en
    from public.atascados a
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.pedido_por = p_centro and a.estado = 'entregado' and a.peticion_id is null and a.recibido_en is null
     and a.terminado_en > now() - interval '7 days'
     and x.producto_id is not null and x.formato_id is not null
$$;

-- Aviso a Administración: la tienda no tenía en la app lo que se ha recogido.
create or replace function motor.avisar_recogida_sin_stock(p_atascado uuid, p_producto uuid, p_formato uuid, p_tenia integer,
                                                           p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  a public.atascados;
  v_persona uuid;
  v_jornada uuid;
begin
  select * into a from public.atascados where id = p_atascado;
  select p.id into v_persona from public.personas p
   where p.centro_id = a.centro_id and p.rol = 'tienda' order by p.activo desc, p.id limit 1;
  if v_persona is null then
    return;
  end if;
  v_jornada := coalesce(motor.generar_jornada(v_persona, motor.fecha_local(p_ahora)),
                        (select j.id from public.jornadas j where j.persona_id = v_persona order by j.fecha desc limit 1));
  if v_jornada is null then
    return;
  end if;
  insert into public.incidencias (jornada_id, persona_id, descripcion, iniciada_en, id_cliente, opcion, quien, estado, creada_por)
  select v_jornada, v_persona,
         c.nombre || case when p_tenia <= 0 then ' no tenía ' else ' solo tenía ' || p_tenia || ' de ' end
         || p.nombre || ' ' || f.nombre || ' en la app y '
         || case when a.cantidad = 1 then 'se ha recogido 1' else 'se han recogido ' || a.cantidad end,
         p_ahora, md5('atascado:' || a.id || ':sin_stock')::uuid, 'recogida_sin_stock', 'administracion', 'abierta', v_persona
    from public.centros_trabajo c, public.catalogo_productos p, public.catalogo_formatos f
   where c.id = a.centro_id and p.id = p_producto and f.id = p_formato
  on conflict (id_cliente) do nothing;
end;
$$;

-- La recogida: resta en la tienda de origen, sin dejarla nunca en negativo.
create or replace function motor.atascado_stock(p_id uuid, p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  a public.atascados;
  x record;
  v_tenia integer;
begin
  select * into a from public.atascados where id = p_id for update;
  if a.id is null or a.estado <> 'entregado' then
    return;
  end if;
  select h.producto_id, h.formato_id into x from motor.producto_hoja(a.producto, a.formato) h;
  if x.producto_id is not null and x.formato_id is not null and motor.ventas_activas(a.centro_id)
     and not exists (select 1 from public.movimientos_stock_tienda m where m.atascado_id = a.id and m.cantidad < 0) then
    -- T-0043: si no la tenía en la app, la diferencia es una corrección de recuento y avisa a Administración.
    v_tenia := motor.stock_tienda(a.centro_id, x.producto_id, x.formato_id);
    if v_tenia < a.cantidad then
      insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, nombre, creado_en)
      values (a.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, a.cantidad - v_tenia, 'recuento',
              case when a.cantidad - v_tenia = 1 then 'La caja que se llevó el almacén no estaba contada'
                   else 'Las cajas que se llevó el almacén no estaban contadas' end, p_ahora);
      perform motor.avisar_recogida_sin_stock(a.id, x.producto_id, x.formato_id, v_tenia, p_ahora);
      perform motor.registrar('recogida_sin_stock', null, null, null,
                              jsonb_build_object('atascado', a.id, 'tenia', v_tenia, 'recogidas', a.cantidad, 'a_las', p_ahora));
    end if;
    insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo, creado_en,
                                                 atascado_id)
    values (a.centro_id, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, -a.cantidad, 'atascado', p_ahora, a.id);
  end if;
  -- Si la pidió una tienda del reparto sin ventas en la tablet, no hay stock en que recibirla.
  if a.pedido_por is not null and a.peticion_id is null and not motor.ventas_activas(a.pedido_por) then
    update public.atascados set recibido_en = coalesce(recibido_en, p_ahora) where id = a.id;
  end if;
end;
$$;

-- La tienda que lo pidió (de las del reparto) lo recibe: entra en su stock, una sola vez.
create or replace function motor.atascado_recibido(p_id uuid, p_persona_tienda uuid, p_nombre text, p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  a public.atascados;
begin
  select * into a from public.atascados where id = p_id for update;
  if a.id is null or a.estado <> 'entregado' or a.pedido_por is null or a.peticion_id is not null or a.recibido_en is not null then
    return;
  end if;
  insert into public.movimientos_stock_tienda (centro_id, fecha, producto_id, formato_id, cantidad, motivo,
                                               persona_tienda_id, nombre, creado_en, atascado_id)
  select a.pedido_por, motor.fecha_local(p_ahora), x.producto_id, x.formato_id, a.cantidad, 'atascado',
         p_persona_tienda, p_nombre, p_ahora, a.id
    from motor.producto_hoja(a.producto, a.formato) x
   where x.producto_id is not null and x.formato_id is not null and motor.ventas_activas(a.pedido_por);
  update public.atascados set recibido_en = p_ahora where id = a.id;
  perform motor.registrar('atascado_recibido', null, null, null,
                          jsonb_build_object('atascado', a.id, 'por', p_nombre, 'a_las', p_ahora));
end;
$$;

-- En el recuento: si se cuentan más de las que dice la app y hay una de camino, es que ya ha llegado.
create or replace function motor.recibir_atascados_contados(p_centro uuid, p_conteo jsonb, p_persona_tienda uuid, p_nombre text,
                                                            p_ahora timestamptz)
returns void language plpgsql set search_path = '' as $$
declare
  x record;
begin
  for x in
    select d.atascado_id, d.producto_id, d.formato_id, (c ->> 'cajas')::int as cajas
      from motor.atascados_de_camino(p_centro) d
      join jsonb_array_elements(p_conteo) c
        on (c ->> 'producto_id')::uuid = d.producto_id and (c ->> 'formato_id')::uuid = d.formato_id
     where d.recogido_en <= p_ahora
     order by d.recogido_en, d.atascado_id
  loop
    if x.cajas + coalesce((select a.cajas from motor.apartadas_tienda(p_centro) a
                            where a.producto_id = x.producto_id and a.formato_id = x.formato_id), 0)
       > motor.stock_tienda(p_centro, x.producto_id, x.formato_id) then
      perform motor.atascado_recibido(x.atascado_id, p_persona_tienda, p_nombre, p_ahora);
    end if;
  end loop;
end;
$$;

-- «Ha llegado», en la tablet de la tienda que lo pidió.
create or replace function motor.recibir_atascado_de(p_persona uuid, p_id uuid, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  pe public.personas;
  a public.atascados;
  v_jornada uuid;
  tt public.turnos_tienda;
begin
  select * into pe from public.personas where id = p_persona;
  v_jornada := motor.generar_jornada(p_persona, motor.fecha_local(p_ahora));
  if v_jornada is null then
    return motor.error('SIN_JORNADA', 'Hoy la tienda no abre.');
  end if;
  tt := motor.en_turno_tienda(v_jornada);
  if tt.id is null then
    return motor.error('SIN_PERSONA', 'Elige primero quién está en la tienda.');
  end if;
  select * into a from public.atascados where id = p_id for update;
  if a.id is null or a.pedido_por is distinct from pe.centro_id or a.peticion_id is not null then
    return motor.error('NO_ENCONTRADO', 'Esa caja no viene para esta tienda.');
  end if;
  if a.estado <> 'entregado' then
    return motor.error('ESTADO_NO_VALIDO', 'El almacén todavía no ha marcado que la ha recogido.');
  end if;
  perform motor.atascado_recibido(a.id, tt.persona_tienda_id, tt.nombre, p_ahora);
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

create or replace function motor.api_recibir_atascado(p_atascado_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.recibir_atascado_de(auth.uid(), p_atascado_id, now());
end; $$;

create or replace function public.recibir_atascado(atascado_id uuid)
returns jsonb language sql set search_path = '' as $$ select motor.api_recibir_atascado(atascado_id) $$;

create or replace function motor.texto_opcion(p_opcion text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $$
  select case p_opcion
    when 'llega_mercancia' then 'Llega mercancía'
    when 'pedido_cliente' then 'Pedido de cliente'
    when 'pedir_comprar' then 'Hay que pedir o comprar algo'
    when 'recogida_nacex' then 'Recogida en Nacex'
    when 'corregir' then 'Corregir, limpiar o solucionar algo'
    when 'bloqueado' then 'Estoy bloqueado'
    when 'comprar' then 'Hay que comprar algo'
    when 'varios' then 'Varios'
    when 'aviso' then 'Aviso de Administración'
    -- Tarea 31.
    when 'recogida_atascado' then 'Recoger un producto atascado'
    when 'atascado' then 'Producto atascado'
    when 'recogida_sin_stock' then 'Recogida de una caja que no estaba en la app'
    else 'Incidencia' end;
$$;

create or replace function motor.atascado_entregado(p_incidencia uuid, p_persona uuid, p_ahora timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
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
  -- T-0026: resta en la tienda de origen. T-0043: a otra tienda del reparto, va de camino hasta que la recibe.
  perform motor.atascado_stock(a.id, p_ahora);
  perform motor.registrar('atascado_entregado', p_persona, null, null,
                          jsonb_build_object('atascado', a.id, 'peticion', v_pet, 'a_las', p_ahora));
end;
$$;

create or replace function motor.atascado_json(p_id uuid, p_vista text, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $$
begin
  return (
  select jsonb_build_object(
    'id', a.id, 'tienda_id', a.centro_id, 'tienda', c.nombre, 'fecha', a.fecha,
    'producto', a.producto, 'formato', a.formato, 'cantidad', a.cantidad,
    'texto', motor.cajas_texto(a.cantidad, a.producto, a.formato), 'nota', a.nota, 'por', a.nombre,
    'estado', x.estado,
    'estado_texto', case p_vista
      when 'pide' then case x.estado
        when 'por_recoger' then 'Lo has pedido: el almacén lo recoge en ' || c.nombre
                                || case when dp.tipo = 'envio' then ' y va en tu siguiente envío' else ' y te lo trae' end
        when 'entregado' then case when pt.id is not null then motor.peticion_tienda_json(pt, p_ahora) ->> 'estado_texto'
                                   when a.recibido_en is null then 'De camino: el almacén lo ha recogido en ' || c.nombre
                                   else 'Entregado el ' || to_char(motor.fecha_local(a.recibido_en), 'DD/MM') end
        else 'Lo has pedido' end
      else case x.estado
        when 'ofrecido' then 'Ofrecido a las demás tiendas hasta el cierre del ' || to_char(a.fecha, 'DD/MM')
        when 'administracion' then case when motor.atascados_va_a(a.centro_id) = 'ofrecer'
                                        then 'Nadie lo ha pedido: decide Administración' else 'Decide Administración' end
        when 'promocion' then 'En promoción: ' || a.decision_texto
        when 'por_recoger' then case when a.pedido_por is not null then 'Lo quiere ' || pc.nombre || ': prepáralo para recogida'
                                     else 'Al almacén: prepáralo para recogida' end
        when 'entregado' then 'Recogido el ' || to_char(motor.fecha_local(a.terminado_en), 'DD/MM')
                              || ' a las ' || motor.hora_texto(a.terminado_en)
        when 'terminado' then 'Promoción terminada: ya no queda'
        else case when a.decision = 'recogida' then 'Recogida: la organiza Administración' || coalesce(' (' || a.decision_texto || ')', '')
                  -- T-0014: se queda en la tienda.
                  when a.decision = 'mantener' then 'Se queda en la tienda' || coalesce(': ' || a.decision_texto, '')
                  else 'Cerrado por Administración' || coalesce(': ' || i.nota_cierre, '') end end end,
    'pedido_por', pc.nombre, 'pedido_por_nombre', a.pedido_por_nombre,
    'promocion', case when a.decision = 'promocion' then a.decision_texto end,
    'decision', a.decision,
    -- T-0043: recogida y sin llegar todavía a la tienda que la pidió (las del reparto: botón «Ha llegado»).
    'de_camino', a.estado = 'entregado' and a.pedido_por is not null and a.peticion_id is null and a.recibido_en is null,
    -- Lo que Administración puede decidir mientras está con ella (T-0014: también «mantener», en todas).
    'decisiones', case when x.estado = 'administracion'
                       then case when motor.atascados_va_a(a.centro_id) = 'ofrecer' then '["promocion", "almacen", "mantener"]'::jsonb
                                 else '["promocion", "recogida", "mantener"]'::jsonb end
                       else '[]'::jsonb end)
  from public.atascados a
  join public.centros_trabajo c on c.id = a.centro_id
  left join public.centros_trabajo pc on pc.id = a.pedido_por
  left join public.incidencias i on i.id = a.incidencia_id
  left join public.peticiones_tienda pt on pt.id = a.peticion_id
  left join lateral motor.destino_peticion(a.pedido_por) dp on a.pedido_por is not null
  -- Si Administración la cierra sin decidir (cerrar_incidencia_tienda), queda cerrado.
  cross join lateral (select case when a.estado = 'administracion' and i.estado = 'cerrada' then 'cerrado'
                                  else a.estado end as estado) x
  where a.id = p_id);
end;
$$;

create or replace function motor.recibir_envio_stock(p_bolsa uuid, p_ahora timestamp with time zone, p_persona_tienda uuid, p_nombre text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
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
  update public.atascados a set recibido_en = p_ahora
    from public.peticiones_tienda p
   where p.reparto_id = b.reparto_id and p.tipo = 'atascado' and a.peticion_id = p.id and a.recibido_en is null
     and exists (select 1 from public.movimientos_stock_tienda m where m.atascado_id = a.id and m.bolsa_tienda_id = b.id);
end;
$$;

create or replace function motor.en_camino_tiendas(p_ahora timestamp with time zone)
 RETURNS TABLE(centro_id uuid, producto_id uuid, formato_id uuid, cajas integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  -- T-0026: por stock (Gipuzkoa, una sola); el envío, hasta que la tienda lo confirma; la bolsa del reparto a una tienda
  -- con ventas en la tablet, hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho (lo recibido pasa
  -- a su stock); a las demás, como hasta ahora; sin los pedidos de cliente.
  with de as materialized (
    select c.id, motor.unidad_stock(c.id) as unidad, coalesce(motor.ventas_activas(c.id), false) as ventas,
           exists (select 1 from public.recuentos_tienda r join public.recuento_tienda_lineas l on l.recuento_id = r.id
                    where r.centro_id = c.id and l.fijada_en <= p_ahora) as recontada
      from public.centros_trabajo c where c.tipo in ('tienda', 'destino')),
  -- Las bolsas que pueden ir de camino: las de los últimos 7 días y, en una tienda sin ventas en la tablet pero con
  -- recuento, también las de antes (cuentan desde su último recuento).
  el as materialized (
    select t.id as tarea_id, t.clave, t.terminada_en, e.destino_id, de.unidad, de.ventas, e.producto, e.formato,
           sum(e.cantidad_hecha) as cajas
      from public.tareas t
      join public.tarea_elementos e on e.tarea_id = t.id and e.tipo = 'caja_bolsa' and e.cantidad_hecha > 0
                                   and coalesce(e.lote, '') not like 'pedido:%'
      join de on de.id = e.destino_id
     where t.estado = 'hecha' and t.clave in ('bolsas', 'preparar_envio', 'preparar_envio_viernes')
       and t.terminada_en <= p_ahora
       and (t.terminada_en > p_ahora - interval '7 days'
            or (t.clave = 'bolsas' and not de.ventas and de.recontada))
     group by 1, 2, 3, 4, 5, 6, 7, 8),
  -- Cada nombre de la hoja, una sola vez.
  ho as materialized (
    select n.producto, n.formato, x.producto_id, x.formato_id
      from (select distinct el.producto, el.formato from el) n
      cross join lateral motor.producto_hoja(n.producto, n.formato) x
     where x.producto_id is not null and x.formato_id is not null),
  -- Cuándo la recibió la tienda (reposición apuntada o envío confirmado).
  rc as materialized (
    select d.tarea_id, d.destino_id,
           (select min(b.reposicion_en)
              from public.repartos rp join public.bolsas_tienda b on b.reparto_id = rp.id
             where (rp.resultado -> 'tareas' ->> 'bolsas')::uuid = d.tarea_id
               and coalesce(motor.destino_envio(b.centro_id), b.centro_id) = d.destino_id) as en
      from (select distinct el.tarea_id, el.destino_id from el) d),
  caja as (
  select el.unidad, ho.producto_id, ho.formato_id, el.cajas
    from el
    join ho on ho.producto = el.producto and ho.formato is not distinct from el.formato
    join rc on rc.tarea_id = el.tarea_id and rc.destino_id = el.destino_id
    left join lateral (
      select max(l.fijada_en) as en
        from public.recuento_tienda_lineas l join public.recuentos_tienda r on r.id = l.recuento_id
       where r.centro_id = el.destino_id and l.producto_id = ho.producto_id and l.formato_id = ho.formato_id
         and l.fijada_en <= p_ahora) u on true
   where case when el.clave <> 'bolsas'
              then (rc.en is null or rc.en > p_ahora) and el.terminada_en > p_ahora - interval '7 days'
              when el.ventas
              then (rc.en is null or rc.en > p_ahora) and (u.en is null or el.terminada_en > u.en)
                   and el.terminada_en > p_ahora - interval '7 days'
              when u.en is not null then el.terminada_en > u.en
              else p_ahora <= motor.en_local(motor.fecha_local(el.terminada_en),
                                             motor.config_hora('en_camino_reparto_hasta', '23:30'))
                   and el.terminada_en > p_ahora - interval '1 day' end
  union all
  -- T-0043: los atascados recogidos para otra tienda del reparto, hasta que los recibe (7 días como mucho).
  select motor.unidad_stock(a.pedido_por), x.producto_id, x.formato_id, a.cantidad
    from public.atascados a cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and a.pedido_por is not null and a.peticion_id is null
     and a.terminado_en <= p_ahora and a.terminado_en > p_ahora - interval '7 days'
     and (a.recibido_en is null or a.recibido_en > p_ahora)
     and x.producto_id is not null and x.formato_id is not null
  union all
  -- … y los que van en un envío: están en el almacén hasta que sale; desde ahí, de camino hasta que la tienda lo confirma.
  select motor.unidad_stock(a.pedido_por), x.producto_id, x.formato_id, a.cantidad
    from public.atascados a
    join public.peticiones_tienda p on p.id = a.peticion_id
    join public.repartos rp on rp.id = p.reparto_id
    join public.tareas t on t.id = (rp.resultado -> 'tareas' ->> 'bolsas')::uuid
    cross join lateral motor.producto_hoja(a.producto, a.formato) x
   where a.estado = 'entregado' and a.pedido_por is not null and t.estado = 'hecha'
     and t.terminada_en <= p_ahora and t.terminada_en > p_ahora - interval '7 days' and t.terminada_en > a.terminado_en
     and not exists (select 1 from public.bolsas_tienda b
                      where b.reparto_id = rp.id and b.reposicion_en <= p_ahora
                        and coalesce(motor.destino_envio(b.centro_id), b.centro_id)
                            = (select d.destino_id from motor.destino_peticion(a.pedido_por) d))
     and x.producto_id is not null and x.formato_id is not null)
  select caja.unidad, caja.producto_id, caja.formato_id, sum(caja.cajas)::int from caja group by 1, 2, 3
$$;

create or replace function motor.lineas_recuento(p_centro uuid)
 RETURNS TABLE(producto_id uuid, formato_id uuid)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  -- T-0026: las del grupo (Rentería y Donosti ven la misma lista).
  select m.producto_id, m.formato_id
    from public.movimientos_stock_tienda m
    join public.catalogo_productos p on p.id = m.producto_id and p.estado in ('venta', 'regalo')
   where m.centro_id in (select motor.miembros_stock(motor.unidad_stock(p_centro)))
   group by m.producto_id, m.formato_id
  having sum(m.cantidad) <> 0
  union
  -- T-0043: las que le llegan de otra tienda (atascados de camino), aunque en la app no tenga ninguna.
  select d.producto_id, d.formato_id
    from motor.atascados_de_camino(p_centro) d
    join public.catalogo_productos p on p.id = d.producto_id and p.estado in ('venta', 'regalo')
$$;

create or replace function motor.grupos_recuento(p_pares jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  with l as (
    select (x ->> 'producto_id')::uuid as producto_id, (x ->> 'formato_id')::uuid as formato_id,
           -- T-0035: las apartadas, que no están en la estantería (las suma la app).
           (x ->> 'apartadas')::int as apartadas, x ->> 'apartadas_texto' as apartadas_texto
      from jsonb_array_elements(coalesce(p_pares, '[]')) x),
  d as (
    select c.id as cid, c.nombre as categoria, c.orden as corden, l.producto_id, l.formato_id, p.nombre as producto,
           p.orden as porden, f.nombre as formato, f.orden as forden, l.apartadas, l.apartadas_texto
      from l join public.catalogo_productos p on p.id = l.producto_id
      join public.catalogo_formatos f on f.id = l.formato_id
      join public.catalogo_categorias c on c.id = p.categoria_id),
  g as (
    select cid, categoria, corden,
           jsonb_agg(jsonb_build_object('producto_id', producto_id, 'formato_id', formato_id, 'producto', producto,
                                        'formato', formato, 'texto', producto || ' ' || formato || coalesce(' (' || apartadas_texto || ')', ''),
                                        'apartadas', coalesce(apartadas, 0), 'apartadas_texto', apartadas_texto)
                     order by porden, producto, forden, formato) as lineas
      from d group by cid, categoria, corden)
  select coalesce(jsonb_agg(jsonb_build_object('categoria', categoria, 'lineas', lineas) order by corden, categoria),
                  '[]'::jsonb)
    from g
$$;

create or replace function motor.recuento_de(p_tarea uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $$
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
  -- T-0035: lo apartado de cada línea («+1 apartada para Rentería»): no se cuenta, lo suma la app.
  select coalesce(jsonb_agg(v.p || case when a.cajas is null then '{}'::jsonb
                                        else jsonb_build_object('apartadas', a.cajas, 'apartadas_texto', a.texto) end), '[]')
    into v_pares
    from jsonb_array_elements(v_pares) v(p)
    left join motor.apartadas_tienda(j.centro_id) a
      on a.producto_id = (v.p ->> 'producto_id')::uuid and a.formato_id = (v.p ->> 'formato_id')::uuid;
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

create or replace function motor.contar_cajas_de(p_persona uuid, p_id_cliente uuid, p_tarea uuid, p_conteo jsonb, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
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
    -- T-0043: la caja que venía de otra tienda y ya está en la estantería queda recibida ahora.
    perform motor.recibir_atascados_contados(v_centro, v_conteo, tt.persona_tienda_id, tt.nombre, p_ahora);
    insert into public.recuentos_tienda (centro_id, fecha, tarea_id, estado, vuelta1_id_cliente, vuelta1_en,
                                         vuelta1_persona_tienda_id, vuelta1_nombre)
    values (v_centro, motor.fecha_local(p_ahora), t.id, 'recontar', p_id_cliente, p_ahora, tt.persona_tienda_id, tt.nombre)
    returning * into r;
    insert into public.recuento_tienda_lineas (recuento_id, producto_id, formato_id, contadas1, esperadas1, apartadas, diferencia, fijada_en)
    select r.id, s.producto_id, s.formato_id, s.cajas, s.esperadas, s.apartadas,
           -- T-0026: en un recuento conjunto (Rentería y Donosti), sin segunda vuelta: cada línea queda contada a esa hora
           -- y la diferencia del grupo la pone motor.fijar_recuento_grupo cuando han contado todas.
           case when v_conjunto or s.cajas + s.apartadas = s.esperadas then 0 end,
           case when v_conjunto or s.cajas + s.apartadas = s.esperadas then p_ahora end
      from (select (c ->> 'producto_id')::uuid as producto_id, (c ->> 'formato_id')::uuid as formato_id, (c ->> 'cajas')::int as cajas,
                   motor.stock_tienda(v_centro, (c ->> 'producto_id')::uuid, (c ->> 'formato_id')::uuid) as esperadas,
                   coalesce(a.cajas, 0) as apartadas
              from jsonb_array_elements(v_conteo) c
              left join motor.apartadas_tienda(v_centro) a
                on a.producto_id = (c ->> 'producto_id')::uuid and a.formato_id = (c ->> 'formato_id')::uuid) s;
  else
    -- Segunda vuelta: solo las que no coincidían; queda lo que se cuenta ahora (más lo apartado), con su diferencia.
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
    -- T-0043: la caja que venía de otra tienda y ya está en la estantería queda recibida ahora.
    perform motor.recibir_atascados_contados(v_centro, v_conteo, tt.persona_tienda_id, tt.nombre, p_ahora);
    update public.recuento_tienda_lineas l
       set contadas2 = s.cajas, esperadas2 = s.esperadas, apartadas = s.apartadas,
           diferencia = s.cajas + s.apartadas - s.esperadas, fijada_en = p_ahora
      from (select (c ->> 'producto_id')::uuid as producto_id, (c ->> 'formato_id')::uuid as formato_id, (c ->> 'cajas')::int as cajas,
                   motor.stock_tienda(v_centro, (c ->> 'producto_id')::uuid, (c ->> 'formato_id')::uuid) as esperadas,
                   coalesce(a.cajas, 0) as apartadas
              from jsonb_array_elements(v_conteo) c
              left join motor.apartadas_tienda(v_centro) a
                on a.producto_id = (c ->> 'producto_id')::uuid and a.formato_id = (c ->> 'formato_id')::uuid) s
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

create or replace function motor.fijar_recuento_grupo(p_persona uuid, p_unidad uuid, p_fecha date, p_ahora timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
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
             sum(coalesce((select l.contadas1 + l.apartadas from public.recuento_tienda_lineas l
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
  -- T-0033: lo vendido en cada tienda después de contar y antes de fijar la suma cubre primero lo que falta.
  for x in
    select v.id from public.ventas v join public.recuentos_tienda k on k.centro_id = v.centro_id and k.fecha = v.fecha
     where v.centro_id in (select motor.miembros_stock(p_unidad)) and v.fecha = p_fecha and v.estado <> 'anulada'
       and k.vuelta1_en is not null and v.vendida_en > k.vuelta1_en
     order by v.vendida_en, v.id
  loop
    perform motor.cubrir_recuento(x.id, p_ahora);
  end loop;
  perform motor.registrar('recuento_grupo_fijado', p_persona, null, null,
    jsonb_build_object('grupo', p_unidad, 'fecha', p_fecha, 'lineas', v_lineas, 'con_diferencia', v_dif, 'a_las', p_ahora));
end;
$$;

create or replace function motor.recuento_correo(p_jornada uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  with t as (select tr.id from public.tareas tr
              where tr.jornada_id = p_jornada and tr.contenido = 'recuento_cajas' order by tr.creada_en limit 1),
  r as (select k.id from public.recuentos_tienda k join t on t.id = k.tarea_id where k.estado = 'cerrado'),
  l as (select l.* from public.recuento_tienda_lineas l join r on r.id = l.recuento_id),
  d as (select p.nombre || ' ' || f.nombre || ': contadas ' || coalesce(l.contadas2, l.contadas1)
               || case l.apartadas when 0 then '' when 1 then ' + 1 apartada' else ' + ' || l.apartadas || ' apartadas' end || ', la app decía '
               || coalesce(l.esperadas2, l.esperadas1) || ' ('
               || case when l.diferencia < 0 then 'faltan ' || -l.diferencia else 'sobran ' || l.diferencia end || ')' as texto,
               c.orden as co, c.nombre as cn, p.orden as po, p.nombre as pn, f.orden as fo, f.nombre as fn
          from l join public.catalogo_productos p on p.id = l.producto_id
          join public.catalogo_formatos f on f.id = l.formato_id
          join public.catalogo_categorias c on c.id = p.categoria_id
         where l.diferencia <> 0)
  select case
    when not exists (select 1 from t) then array['- Recuento de cajas: no había ese día']
    when not exists (select 1 from r) then array['- Recuento de cajas: sin hacer']
    when not exists (select 1 from d) then array['- Recuento de cajas: sin diferencias (' || (select count(*) from l)
                                                 || case when (select count(*) from l) = 1 then ' línea)' else ' líneas)' end]
    else array['- Recuento de cajas: ' || (select count(*) from d)
               || case when (select count(*) from d) = 1 then ' con diferencia:' else ' con diferencias:' end]
         || array(select '  · ' || d.texto from d order by d.co, d.cn, d.po, d.pn, d.fo, d.fn) end
$$;

create or replace function motor.recuento_correo_grupo(p_unidad uuid, p_fecha date)
 RETURNS text[]
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $$
  with m as (select c.id, c.nombre from public.centros_trabajo c
              where c.id in (select motor.miembros_stock(p_unidad)) and motor.ventas_activas(c.id)),
  r as (select k.id, k.centro_id, m.nombre from public.recuentos_tienda k join m on m.id = k.centro_id
         where k.fecha = p_fecha and k.estado = 'cerrado'),
  l as (select l.producto_id, l.formato_id, l.contadas1, l.apartadas, l.diferencia, r.nombre
          from public.recuento_tienda_lineas l join r on r.id = l.recuento_id),
  g as (select l.producto_id, l.formato_id, sum(l.contadas1 + l.apartadas)::int as contadas, sum(l.diferencia)::int as diferencia,
               string_agg(l.nombre || ' ' || l.contadas1
                          || case l.apartadas when 0 then '' when 1 then ' y 1 apartada' else ' y ' || l.apartadas || ' apartadas' end, ' + ' order by l.nombre) as detalle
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

create or replace function motor.tienda_hoy_de(p_persona uuid, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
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
    'incidencias', (select coalesce(jsonb_agg(i.x order by i.n), '[]'::jsonb)
                      from jsonb_array_elements(motor.incidencias_tienda_json(p_persona, p_ahora)) with ordinality i(x, n)
                     -- T-0043: este aviso es solo para Administración.
                     where i.x ->> 'opcion' is distinct from 'recogida_sin_stock'),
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

revoke all on function motor.apartadas_tienda(uuid), motor.atascados_de_camino(uuid),
  motor.avisar_recogida_sin_stock(uuid, uuid, uuid, integer, timestamptz), motor.atascado_recibido(uuid, uuid, text, timestamptz),
  motor.recibir_atascados_contados(uuid, jsonb, uuid, text, timestamptz), motor.recibir_atascado_de(uuid, uuid, timestamptz),
  motor.api_recibir_atascado(uuid), public.recibir_atascado(uuid) from public, anon, authenticated;
grant execute on function motor.api_recibir_atascado(uuid), public.recibir_atascado(uuid) to authenticated;
