-- T-0046 · parte B — Datos del panel nuevo del propietario (decisiones del 01/01/2027).
-- 1. «Marcar revisada» una caja que no cuadra. 2 y 7. Lo que falta para 2 semanas y la previsión de todos los productos (las
-- calcula el servidor con cada lectura, r4.ts; aquí se leen). 3. El rojo con todo lo de «Para decidir». 4. Lo vendido (Z +
-- Glovo). 5. Comparación con la media del mismo día de la semana. 6. Cajas del reparto y del envío de hoy. 8. Sin jornada
-- automática para las cuentas de operario que no son ni el responsable ni el ayudante. 9. «Visto» en los avisos.
-- Deshacer: volver a las funciones anteriores (las cambia() de abajo dicen qué había), borrar las nuevas
-- (marcar_caja_revisada, marcar_aviso_visto, prevision_stock y sus motor.*), la tabla avisos_vistos y las columnas
-- cierres_caja.vendido, revisada_por y revisada_en.

-- De cada función que ya existe, solo lo que cambia. Cada «antes» tiene que estar una sola vez; si no, se para todo.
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

-- ---------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------
-- Lo vendido: la Z (efectivo y tarjeta) más Glovo. Las franquicias no tienen Glovo: la Z.
alter table public.cierres_caja
  add column vendido numeric(10,2) generated always as (z + coalesce(glovo, 0)) stored,
  add column revisada_por uuid references public.personas (id),
  add column revisada_en timestamptz;
create index cierres_caja_revisada_por_idx on public.cierres_caja (revisada_por);

-- Los avisos de los operarios con «Visto». El aviso es el del registro (tipo aviso_administracion).
create table public.avisos_vistos (
  aviso_id bigint primary key references public.registro_eventos (id) on delete cascade,
  persona_id uuid not null references public.personas (id),
  visto_en timestamptz not null
);
create index avisos_vistos_persona_id_idx on public.avisos_vistos (persona_id);
alter table public.avisos_vistos enable row level security;
create policy lectura on public.avisos_vistos for select to authenticated using ((select motor.es_admin()));
revoke all on public.avisos_vistos from public, anon, authenticated, service_role;
grant select on public.avisos_vistos to authenticated;
create index registro_eventos_avisos_idx on public.registro_eventos (id) where tipo = 'aviso_administracion';

-- ---------------------------------------------------------------------------
-- Cierres de caja: lo vendido, la comparación y «revisada»
-- ---------------------------------------------------------------------------
-- La media de una tienda: la del mismo día de la semana en las 4 semanas anteriores, solo con los días que tienen cierre.
-- Con menos de 2, no hay media.
create function motor.media_mismo_dia(p_centro uuid, p_fecha date) returns numeric
language sql stable set search_path to '' as $$
  select case when count(*) >= 2 then avg(k.vendido) end
    from public.cierres_caja k
   where k.centro_id = p_centro and k.fecha in (p_fecha - 7, p_fecha - 14, p_fecha - 21, p_fecha - 28);
$$;

create function motor.comparacion_json(p_vendido numeric, p_media numeric, p_fecha date) returns jsonb
language sql immutable set search_path to '' as $$
  select case when p_media > 0 and p_vendido is not null then (
    select jsonb_build_object('media', round(p_media, 2), 'pct', x.pct, 'texto',
             case when x.pct > 0 then x.pct || ' % más que'
                  when x.pct < 0 then -x.pct || ' % menos que'
                  else 'Igual que' end
             || ' un ' || (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])
                            [extract(isodow from p_fecha)::int] || ' normal')
      from (select round((p_vendido - p_media) * 100 / p_media)::int as pct) x) end;
$$;

create function motor.cierre_caja_json(k public.cierres_caja) returns jsonb
language sql stable set search_path to '' as $$
  select jsonb_build_object(
           'fecha', k.fecha, 'tienda_id', k.centro_id, 'tienda', (select c.nombre from public.centros_trabajo c where c.id = k.centro_id),
           'z', k.z, 'ventas', k.ventas, 'efectivo', k.efectivo, 'glovo', k.glovo, 'por', k.nombre, 'guardado_en', k.guardado_en,
           -- T-0021 · Tarea 50: con las ventas en la tablet, la tarjeta de la app y si coincidía con la Z (y por qué no).
           'tarjeta', k.tarjeta, 'coincide', k.coincide, 'motivo', k.motivo,
           -- T-0046: lo vendido, comparado con un día normal, y si Administración ya la ha revisado.
           'vendido', k.vendido,
           'comparacion', motor.comparacion_json(k.vendido, motor.media_mismo_dia(k.centro_id, k.fecha), k.fecha),
           'revisada', case when k.revisada_en is not null then jsonb_build_object(
             'por', (select p.nombre from public.personas p where p.id = k.revisada_por), 'en', k.revisada_en) end);
$$;

create or replace function motor.cierres_caja_de(p_desde date, p_hasta date, p_centro uuid) returns jsonb
language sql stable set search_path to '' as $$
  select jsonb_build_object('cierres', coalesce(jsonb_agg(motor.cierre_caja_json(k) order by k.fecha desc, c.nombre), '[]'::jsonb))
    from public.cierres_caja k join public.centros_trabajo c on c.id = k.centro_id
   where k.fecha between p_desde and p_hasta and (p_centro is null or k.centro_id = p_centro);
$$;

-- Las que no cuadran y nadie ha revisado, de cualquier día.
create function motor.cajas_sin_revisar(p_centro uuid) returns jsonb
language sql stable set search_path to '' as $$
  select coalesce(jsonb_agg(motor.cierre_caja_json(k) order by k.fecha desc, c.nombre), '[]'::jsonb)
    from public.cierres_caja k join public.centros_trabajo c on c.id = k.centro_id
   where k.coincide = false and k.revisada_en is null and (p_centro is null or k.centro_id = p_centro);
$$;

select pg_temp.cambia('motor.api_cierres_caja',
$a$totales_cierres_de(v_desde, v_hasta, p_tienda_id, now()));$a$,
$b$totales_cierres_de(v_desde, v_hasta, p_tienda_id, now()),
                               'sin_revisar', motor.cajas_sin_revisar(p_tienda_id));$b$);

-- El panel de una tienda solo necesita el último cierre.
select pg_temp.cambia('motor.resumen_tienda_de',
$a$v_ultimo := motor.cierres_caja_de(v_fecha - 60, v_fecha, c.id) -> 'cierres' -> 0;$a$,
$b$v_ultimo := (select motor.cierre_caja_json(k) from public.cierres_caja k
                where k.centro_id = c.id and k.fecha between v_fecha - 60 and v_fecha order by k.fecha desc limit 1);$b$);

-- Si la tienda vuelve a cuadrar la caja y cambia algo, la revisión de antes ya no vale.
select pg_temp.cambia('motor.cuadrar_caja_de',
$a$glovo = excluded.glovo, coincide = excluded.coincide, motivo = excluded.motivo,$a$,
$b$glovo = excluded.glovo, coincide = excluded.coincide, motivo = excluded.motivo,
        revisada_por = case when (cierres_caja.z, cierres_caja.coincide, cierres_caja.motivo)
                                 is not distinct from (excluded.z, excluded.coincide, excluded.motivo) then cierres_caja.revisada_por end,
        revisada_en = case when (cierres_caja.z, cierres_caja.coincide, cierres_caja.motivo)
                                is not distinct from (excluded.z, excluded.coincide, excluded.motivo) then cierres_caja.revisada_en end,$b$);

create function motor.marcar_caja_revisada_de(p_admin uuid, p_centro uuid, p_fecha date, p_ahora timestamptz) returns jsonb
language plpgsql set search_path to '' as $$
declare
  k public.cierres_caja;
begin
  select * into k from public.cierres_caja where centro_id = p_centro and fecha = p_fecha for update;
  if k.id is null then
    return motor.error('NO_ENCONTRADO', 'No hay cierre de caja de esa tienda ese día.');
  end if;
  if k.coincide is distinct from false then
    return motor.error('ESTADO_NO_VALIDO', 'Solo se marca revisada una caja que no cuadra.');
  end if;
  if k.revisada_en is null then
    update public.cierres_caja set revisada_por = p_admin, revisada_en = p_ahora where id = k.id returning * into k;
    perform motor.registrar('caja_revisada', p_admin, null, null,
                            jsonb_build_object('centro_id', p_centro, 'fecha', p_fecha, 'a_las', p_ahora));
  end if;
  return jsonb_build_object('cierre', motor.cierre_caja_json(k), 'sin_revisar', motor.cajas_sin_revisar(null));
end;
$$;
create function motor.api_marcar_caja_revisada(p_tienda_id uuid, p_fecha date) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.marcar_caja_revisada_de(auth.uid(), p_tienda_id, p_fecha, now());
end;
$$;
create function public.marcar_caja_revisada(tienda_id uuid, fecha date) returns jsonb
language sql set search_path to '' as $$ select motor.api_marcar_caja_revisada(tienda_id, fecha) $$;

-- Los totales de cada día: lo vendido, la red entera y la comparación. La media de un total es la suma de las medias de sus
-- tiendas. La tienda que aún no tiene media (menos de 2 días) no entra en la comparación, ni en lo vendido ni en la media:
-- sale en sin_contar. Si a alguna que abría le falta el cierre (hoy, también si aún no ha cerrado), no hay comparación.
select pg_temp.cambia('motor.totales_cierres_de',
$a$where k.fecha between p_desde and p_hasta)
  select$a$,
$b$where k.fecha between p_desde and p_hasta),
  km as (select k.fecha, k.corto, k.vendido, k.centro_id, t.nombre, motor.media_mismo_dia(k.centro_id, k.fecha) as media
           from k join t on t.id = k.centro_id),
  comp as (
    select d.f, g.grupo,
           case when exists (select 1 from abre a where a.f = d.f and (g.corto is null or a.corto = g.corto)
                                and not exists (select 1 from k where k.centro_id = a.id and k.fecha = d.f)) then null
                else (select motor.comparacion_json(sum(km.vendido) filter (where km.media is not null), sum(km.media), d.f)
                             || jsonb_build_object('sin_contar', coalesce(
                                  jsonb_agg(jsonb_build_object('tienda_id', km.centro_id, 'tienda', km.nombre) order by km.nombre)
                                    filter (where km.media is null), '[]'::jsonb))
                        from km where km.fecha = d.f and (g.corto is null or km.corto = g.corto)) end as x
      from d cross join (values ('propias', false), ('franquicias', true), ('red', null)) g(grupo, corto))
  select$b$,
$a$             'glovo', coalesce((select sum(k.glovo) from k where k.fecha = d.f and not k.corto), 0),
$a$,
$b$             'glovo', coalesce((select sum(k.glovo) from k where k.fecha = d.f and not k.corto), 0),
             'vendido', coalesce((select sum(k.vendido) from k where k.fecha = d.f and not k.corto), 0),
             'comparacion', (select c.x from comp c where c.f = d.f and c.grupo = 'propias'),
$b$,
$a$             'ventas', coalesce((select sum(k.ventas) from k where k.fecha = d.f and k.corto), 0),
$a$,
$b$             'ventas', coalesce((select sum(k.ventas) from k where k.fecha = d.f and k.corto), 0),
             'vendido', coalesce((select sum(k.vendido) from k where k.fecha = d.f and k.corto), 0),
             'comparacion', (select c.x from comp c where c.f = d.f and c.grupo = 'franquicias'),
$b$,
$a$           'franquicias', jsonb_build_object($a$,
$b$           'red', jsonb_build_object(
             'vendido', coalesce((select sum(k.vendido) from k where k.fecha = d.f), 0),
             'ventas', coalesce((select sum(k.ventas) from k where k.fecha = d.f), 0),
             'comparacion', (select c.x from comp c where c.f = d.f and c.grupo = 'red')),
           'franquicias', jsonb_build_object($b$);

-- ---------------------------------------------------------------------------
-- El almacén en el panel
-- ---------------------------------------------------------------------------
-- Los operarios del almacén de verdad: el responsable y el ayudante. Una cuenta de pruebas, no.
create function motor.operarios_almacen() returns setof uuid
language sql stable set search_path to '' as $$
  select p.id from public.personas p where p.activo and (p.id = motor.operario_por_defecto() or motor.es_ayudante(p.id));
$$;

-- Los avisos de los operarios sin «Visto», de cualquier día.
create function motor.avisos_operarios_json(p_ahora timestamptz) returns jsonb
language sql stable set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', r.id, 'asunto', r.datos ->> 'asunto', 'texto', r.datos ->> 'texto',
           'fecha', motor.fecha_local((r.datos ->> 'a_las')::timestamptz),
           'hora', motor.hora_texto((r.datos ->> 'a_las')::timestamptz)) order by (r.datos ->> 'a_las')::timestamptz desc, r.id desc), '[]'::jsonb)
    from public.registro_eventos r
   where r.tipo = 'aviso_administracion' and (r.datos ->> 'a_las')::timestamptz <= p_ahora
     and not exists (select 1 from public.avisos_vistos v where v.aviso_id = r.id);
$$;

create function motor.marcar_aviso_visto_de(p_admin uuid, p_aviso bigint, p_ahora timestamptz) returns jsonb
language plpgsql set search_path to '' as $$
begin
  if not exists (select 1 from public.registro_eventos where id = p_aviso and tipo = 'aviso_administracion') then
    return motor.error('NO_ENCONTRADO', 'Ese aviso no existe.');
  end if;
  insert into public.avisos_vistos (aviso_id, persona_id, visto_en) values (p_aviso, p_admin, p_ahora) on conflict do nothing;
  return jsonb_build_object('avisos_operarios', motor.avisos_operarios_json(p_ahora));
end;
$$;
create function motor.api_marcar_aviso_visto(p_aviso_id bigint) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.marcar_aviso_visto_de(auth.uid(), p_aviso_id, now());
end;
$$;
create function public.marcar_aviso_visto(aviso_id bigint) returns jsonb
language sql set search_path to '' as $$ select motor.api_marcar_aviso_visto(aviso_id) $$;

-- R4 (cobertura a 2 semanas) de la última lectura que la trae.
create function motor.ultima_cobertura(p_ahora timestamptz, out leido_en timestamptz, out cobertura jsonb)
language sql stable set search_path to '' as $$
  select l.leido_en, l.cobertura from public.lecturas_sheets l
   where l.correcto and l.cobertura is not null and l.leido_en <= p_ahora order by l.leido_en desc limit 1;
$$;

-- «Stock»: todos los productos, en los mismos grupos y con las mismas cifras que «Productos con menos de 2 semanas».
create function motor.prevision_stock_de(p_ahora timestamptz) returns jsonb
language sql stable set search_path to '' as $$
  select jsonb_build_object(
           'datos_leidos_en', u.leido_en,
           'gramos', coalesce((select jsonb_agg(x order by n) from jsonb_array_elements(u.cobertura -> 'todos') with ordinality a(x, n)
                                where x ->> 'unidad' = 'g'), '[]'::jsonb),
           'unidades', coalesce((select jsonb_agg(x order by n) from jsonb_array_elements(u.cobertura -> 'todos') with ordinality a(x, n)
                                  where x ->> 'unidad' = 'unidades'), '[]'::jsonb),
           'avisos', coalesce(u.cobertura -> 'avisos', '[]'::jsonb))
    from motor.ultima_cobertura(p_ahora) u;
$$;
create function motor.api_prevision_stock() returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_error jsonb := motor.persona_actual('administracion');
begin
  if v_error is not null then return v_error; end if;
  return motor.prevision_stock_de(now());
end;
$$;
create function public.prevision_stock() returns jsonb
language sql set search_path to '' as $$ select motor.api_prevision_stock() $$;

-- Las cajas de un reparto o de un envío: las de sus líneas, sin lo que se ha quitado por falta de granel (lo mismo que suman
-- las líneas de reparto_de_hoy_detalle). Las peticiones y el material no son cajas.
create function motor.cajas_reparto(p_reparto uuid) returns integer
language sql stable set search_path to '' as $$
  select (coalesce((select sum(l.cantidad) from public.reparto_lineas l
                     where l.reparto_id = r.id and l.clase = 'producto' and l.error is null), 0)
          - case when r.tipo = 'reparto' then coalesce((select sum(d.cantidad) from motor.decisiones_sin_granel(r.jornada_id) d
                                                         where d.accion = 'quitar'), 0) else 0 end)::int
    from public.repartos r where r.id = p_reparto;
$$;

select pg_temp.cambia('motor.estado_actual_de',
$a$  ops as (select p.id from public.personas p join public.centros_trabajo c on c.id = p.centro_id
           where motor.es_ayudante(p.id) and c.tipo = 'almacen' union select id from op),$a$,
$b$  ops as (select o.id from motor.operarios_almacen() o(id)),$b$,
$a$                                'paradas', motor.paradas_reparto(j.id))$a$,
$b$                                'paradas', motor.paradas_reparto(j.id), 'cajas', motor.cajas_reparto(r.id))$b$,
$a$    'operarios', motor.operarios_hoy_json(p_ahora),$a$,
$b$    'envio_de_hoy', (
      select jsonb_build_object('reparto_id', r.id, 'aceptado_en', r.pegado_en, 'cajas', motor.cajas_reparto(r.id))
        from public.repartos r join j on j.id = r.jornada_id where r.tipo = 'envio' and r.estado = 'aceptado'),
    'operarios', motor.operarios_hoy_json(p_ahora),$b$,
$a$coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'asunto', r.datos ->> 'asunto', 'texto', r.datos ->> 'texto',
                                          'hora', motor.hora_texto((r.datos ->> 'a_las')::timestamptz)) order by r.id desc)
        from public.registro_eventos r
       where r.tipo = 'aviso_administracion' and motor.fecha_local((r.datos ->> 'a_las')::timestamptz) = motor.fecha_local(p_ahora)), '[]'::jsonb),$a$,
$b$motor.avisos_operarios_json(p_ahora),$b$,
$a$    'cobertura_baja', coalesce((
      select jsonb_build_object('datos_leidos_en', l.leido_en, 'productos', coalesce(l.cobertura -> 'productos', '[]'::jsonb),
                                'avisos', coalesce(l.cobertura -> 'avisos', '[]'::jsonb))
        from public.lecturas_sheets l where l.correcto and l.cobertura is not null and l.leido_en <= p_ahora
       order by l.leido_en desc limit 1),
      jsonb_build_object('datos_leidos_en', null, 'productos', '[]'::jsonb, 'avisos', '[]'::jsonb)),$a$,
$b$    'cobertura_baja', (
      select jsonb_build_object('datos_leidos_en', u.leido_en, 'productos', coalesce(u.cobertura -> 'productos', '[]'::jsonb),
                                'avisos', coalesce(u.cobertura -> 'avisos', '[]'::jsonb)) from motor.ultima_cobertura(p_ahora) u),$b$);

-- El rojo: todo lo de «Para decidir». Ya no calcula el estado entero del almacén solo para contar los problemas.
select pg_temp.cambia('motor.marcas_panel_json',
$a$  m as (
    select c.id, c.tipo,$a$,
$b$  -- T-0046: en cada tienda, también sus anulaciones pendientes y sus cajas que no cuadran sin revisar.
  anu as (select s.centro_id as centro, count(*)::int as n from public.solicitudes_anulacion_venta s where s.estado = 'pendiente' group by 1),
  caj as (select k.centro_id as centro, count(*)::int as n from public.cierres_caja k
           where k.coincide = false and k.revisada_en is null group by 1),
  m as (
    select c.id, c.tipo,$b$,
$a$           case when c.tipo = 'almacen' then jsonb_array_length(motor.estado_actual_de(p_ahora) -> 'problemas_abiertos')
                else coalesce(inc.n, 0) end as rojo,$a$,
$b$           -- En el almacén: los problemas abiertos, los avisos de los operarios sin «Visto» y los productos con menos de 2 semanas.
           case when c.tipo = 'almacen' then
                  (select count(*)::int from public.problemas p
                    where p.estado <> 'resuelto' and p.persona_id in (select o.id from motor.operarios_almacen() o(id)))
                  + jsonb_array_length(motor.avisos_operarios_json(p_ahora))
                  + coalesce((select jsonb_array_length(u.cobertura -> 'productos') from motor.ultima_cobertura(p_ahora) u), 0)
                else coalesce(inc.n, 0) + coalesce(anu.n, 0) + coalesce(caj.n, 0) end as rojo,$b$,
$a$      left join inc on inc.centro = c.id$a$,
$b$      left join inc on inc.centro = c.id
      left join anu on anu.centro = c.id
      left join caj on caj.centro = c.id$b$);

select pg_temp.cambia('motor.api_tiendas',
$a$        from jsonb_array_elements(motor.centros_panel_json()) with ordinality a(x, n)) end);$a$,
$b$        from jsonb_array_elements(motor.centros_panel_json()) with ordinality a(x, n)) end)
    -- T-0046: el número del menú «Resumen», la suma de todos los centros.
    || case when v_marcas is null then '{}'::jsonb else jsonb_build_object('rojo_total', (
         select coalesce(sum((value ->> 'rojo')::int), 0) from jsonb_each(v_marcas))) end;$b$);

-- La jornada de cada mañana, para las tiendas y los operarios del almacén de verdad. Otra cuenta de operario (la de pruebas)
-- no la tiene hasta que se usa: se crea al entrar con ella.
select pg_temp.cambia('motor.generar_jornadas_programadas',
$a$select id from public.personas where activo and centro_id is not null loop$a$,
$b$select id from public.personas where activo and centro_id is not null
                     and (rol <> 'operario' or id in (select o.id from motor.operarios_almacen() o(id))) loop$b$);

-- ---------------------------------------------------------------------------
-- Permisos: por dentro, nadie; las de las pantallas, quien ha entrado (y cada una comprueba que es Administración).
-- ---------------------------------------------------------------------------
revoke all on function motor.media_mismo_dia(uuid, date), motor.comparacion_json(numeric, numeric, date),
  motor.cierre_caja_json(public.cierres_caja), motor.cajas_sin_revisar(uuid),
  motor.marcar_caja_revisada_de(uuid, uuid, date, timestamptz), motor.api_marcar_caja_revisada(uuid, date),
  motor.operarios_almacen(), motor.avisos_operarios_json(timestamptz), motor.marcar_aviso_visto_de(uuid, bigint, timestamptz),
  motor.api_marcar_aviso_visto(bigint), motor.ultima_cobertura(timestamptz), motor.prevision_stock_de(timestamptz),
  motor.api_prevision_stock(), motor.cajas_reparto(uuid), public.marcar_caja_revisada(uuid, date),
  public.marcar_aviso_visto(bigint), public.prevision_stock()
  from public, anon, authenticated;
grant execute on function motor.api_marcar_caja_revisada(uuid, date), motor.api_marcar_aviso_visto(bigint), motor.api_prevision_stock(),
  public.marcar_caja_revisada(uuid, date), public.marcar_aviso_visto(bigint), public.prevision_stock() to authenticated;
