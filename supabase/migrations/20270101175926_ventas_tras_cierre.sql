-- T-0036 — Ventas hasta las 21:30, con la Z del día al día (propietario, 30/12/2026; punto 2, 01/01/2027).
-- 1. Una venta o una anulación después de guardar el cierre de caja rehace ese cierre con los totales de la app y lo deja
--    marcado «actualizado después del cierre». 2. Si es en efectivo, el aviso de la bolsa del efectivo. 3. Desde las 21:30
--    (ajuste hora_fin_ventas), la caja de hoy está cerrada: ni ventas ni anulaciones de hoy. 4. «Recibe la bolsa» ya lee el
--    efectivo del cierre: no cambia. El stock no cambia (T-0033).
-- Deshacer: volver a las funciones anteriores (las cambia() de abajo dicen qué había), borrar motor.caja_hoy_json,
-- motor.actualizar_cierre_caja y motor.aviso_efectivo, el ajuste hora_fin_ventas y las columnas nuevas.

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
-- Columnas y ajuste
-- ---------------------------------------------------------------------------
-- al_cerrar: los totales que había al guardar el cierre, antes de la primera venta o anulación de después.
alter table public.cierres_caja add column actualizado_en timestamptz, add column al_cerrar jsonb;
-- Las ventas hechas o anuladas después de guardar el cierre de ese día.
alter table public.ventas add column tras_cierre boolean not null default false,
                          add column anulada_tras_cierre boolean not null default false;
insert into public.configuracion (clave, centro_id, valor) values ('hora_fin_ventas', null, '"21:30"')
on conflict (clave, centro_id) do nothing;

-- ---------------------------------------------------------------------------
-- Funciones nuevas
-- ---------------------------------------------------------------------------
-- Hasta cuándo se vende hoy y si la caja de hoy ya está cerrada.
create function motor.caja_hoy_json(p_ahora timestamptz) returns jsonb
language sql stable set search_path to '' as $$
  select jsonb_build_object('hasta', x.hasta, 'cerrada', x.cerrada,
                            'texto', case when x.cerrada then 'La caja de hoy está cerrada desde las ' || x.hasta || '.' end)
    from (select h.hasta, p_ahora >= motor.en_local(motor.fecha_local(p_ahora), h.hasta::time) as cerrada
            from (select coalesce((select k.valor #>> '{}' from public.configuracion k
                                    where k.clave = 'hora_fin_ventas' and k.centro_id is null), '21:30') as hasta) h) x;
$$;

-- Lo que hay que hacer con la bolsa del efectivo por una venta en efectivo hecha o anulada después del cierre.
create function motor.aviso_efectivo(v public.ventas) returns text
language sql immutable set search_path to '' as $$
  select case when v.forma_pago <> 'efectivo' or v.total <= 0 then null
              when v.estado = 'valida' and v.tras_cierre
                then 'Mete también estos ' || motor.euros(v.total) || ' en la bolsa del efectivo.'
              when v.estado = 'anulada' and v.anulada_tras_cierre
                then 'Saca estos ' || motor.euros(v.total) || ' de la bolsa del efectivo.' end;
$$;

-- Después de guardar o anular una venta: si la caja de ese día ya estaba cuadrada, el cierre pasa a los totales de la app de
-- ahora. «Coincide» y el porqué no cambian: son lo que dijo la tienda al cerrar. Si cambia la Z, lo revisado se revisa otra
-- vez (la misma regla que al volver a cuadrar, T-0046). Un cierre apuntado a mano no se toca.
create function motor.actualizar_cierre_caja(p_venta uuid, p_persona uuid, p_jornada uuid, p_ahora timestamptz) returns void
language plpgsql set search_path to '' as $$
declare
  v public.ventas;
  k public.cierres_caja;
  r jsonb;
  v_antes jsonb;
begin
  select * into v from public.ventas where id = p_venta;
  -- A la vez que «Cierre de caja» en otra tablet: o la venta entra en el cierre o el cierre se rehace.
  perform pg_advisory_xact_lock(hashtextextended('caja:' || v.centro_id || ':' || v.fecha, 0));
  select * into k from public.cierres_caja where centro_id = v.centro_id and fecha = v.fecha for update;
  if k.id is null or k.coincide is null then
    return;
  end if;
  r := motor.resumen_ventas(v.centro_id, v.fecha);
  if (k.z, k.ventas, k.efectivo, k.tarjeta, k.glovo) is not distinct from
     ((r ->> 'z')::numeric, (r ->> 'ventas')::int, (r ->> 'efectivo')::numeric, (r ->> 'tarjeta')::numeric, (r ->> 'glovo')::numeric) then
    return;
  end if;
  v_antes := jsonb_build_object('z', k.z, 'ventas', k.ventas, 'efectivo', k.efectivo, 'tarjeta', k.tarjeta, 'glovo', k.glovo);
  r := jsonb_build_object('z', r -> 'z', 'ventas', r -> 'ventas', 'efectivo', r -> 'efectivo', 'tarjeta', r -> 'tarjeta',
                          'glovo', r -> 'glovo');
  update public.cierres_caja
     set z = (r ->> 'z')::numeric, ventas = (r ->> 'ventas')::int, efectivo = (r ->> 'efectivo')::numeric,
         tarjeta = (r ->> 'tarjeta')::numeric, glovo = (r ->> 'glovo')::numeric,
         actualizado_en = p_ahora, al_cerrar = coalesce(k.al_cerrar, v_antes),
         revisada_por = case when k.z = (r ->> 'z')::numeric then k.revisada_por end,
         revisada_en = case when k.z = (r ->> 'z')::numeric then k.revisada_en end
   where id = k.id;
  update public.ventas
     set tras_cierre = tras_cierre or estado = 'valida', anulada_tras_cierre = anulada_tras_cierre or estado = 'anulada'
   where id = v.id;
  -- El punto del cierre enseña lo mismo.
  update public.tarea_elementos e
     set calculo = e.calculo || jsonb_build_object('datos', e.calculo -> 'datos' || r)
   where e.tarea_id = k.tarea_id and e.tipo = 'punto' and e.estado = 'hecho' and jsonb_typeof(e.calculo -> 'datos') = 'object'
     and motor.punto_especial(e) in ('cierre_caja', 'cierre_caja_corto');
  perform motor.registrar('cierre_caja_actualizado', p_persona, p_jornada, k.tarea_id,
                          jsonb_build_object('venta_id', v.id, 'por', case v.estado when 'anulada' then 'anulacion' else 'venta' end,
                                             'antes', v_antes, 'ahora', r, 'a_las', p_ahora));
end;
$$;

-- ---------------------------------------------------------------------------
-- La tablet
-- ---------------------------------------------------------------------------
select pg_temp.cambia('motor.vender_de',
  'declare
  v_centro uuid',
  'declare
  v_caja jsonb := motor.caja_hoy_json(p_ahora);
  v_centro uuid',
  '''ya_guardada'', true);',
  '''aviso_efectivo'', motor.aviso_efectivo(v), ''ya_guardada'', true);',
  '  select * into t from motor.turno_venta(p_persona, p_ahora);',
  '  -- T-0036: desde las 21:30, la caja de hoy está cerrada.
  if (v_caja ->> ''cerrada'')::boolean then
    return motor.error(''CAJA_CERRADA'', (v_caja ->> ''texto'') || '' Ya no se pueden hacer ventas.'');
  end if;
  select * into t from motor.turno_venta(p_persona, p_ahora);',
  '''por'', (t.turno).nombre));
  return',
  '''por'', (t.turno).nombre));
  -- T-0036: si la caja de hoy ya está cuadrada, el cierre se rehace con esta venta.
  perform motor.actualizar_cierre_caja(v_venta, p_persona, t.jornada_id, p_ahora);
  select * into v from public.ventas where id = v_venta;
  return',
  '''ya_guardada'', false);',
  '''aviso_efectivo'', motor.aviso_efectivo(v), ''ya_guardada'', false);');

select pg_temp.cambia('motor.anular_venta_de',
  'declare
  v_centro uuid',
  'declare
  v_caja jsonb := motor.caja_hoy_json(p_ahora);
  v_centro uuid',
  '  if motor.letras(v_motivo) < 10 then',
  '  -- T-0036: desde las 21:30, la caja de hoy está cerrada.
  if (v_caja ->> ''cerrada'')::boolean then
    return motor.error(''CAJA_CERRADA'', (v_caja ->> ''texto'') || '' Mañana puedes pedir la anulación a Administración.'');
  end if;
  if motor.letras(v_motivo) < 10 then',
  '  return motor.mis_ventas_de(p_persona, v.fecha, p_ahora);',
  '  -- T-0036: si la caja de hoy ya está cuadrada, el cierre se rehace sin esta venta.
  perform motor.actualizar_cierre_caja(v.id, p_persona, t.jornada_id, p_ahora);
  select * into v from public.ventas where id = v.id;
  return motor.mis_ventas_de(p_persona, v.fecha, p_ahora) || jsonb_build_object(''aviso_efectivo'', motor.aviso_efectivo(v));');

-- Una venta de hoy, con la caja ya cerrada, no se puede anular hoy: el mensaje lo dice.
select pg_temp.cambia('motor.pedir_anulacion_de',
  '  if v.fecha >= motor.fecha_local(p_ahora) then',
  '  if v.fecha = motor.fecha_local(p_ahora) and (motor.caja_hoy_json(p_ahora) ->> ''cerrada'')::boolean then
    return motor.error(''CAJA_CERRADA'', (motor.caja_hoy_json(p_ahora) ->> ''texto'')
                                       || '' Mañana puedes pedir la anulación a Administración.'');
  end if;
  if v.fecha >= motor.fecha_local(p_ahora) then');

select pg_temp.cambia('motor.venta_json',
  '''motivo_anulacion'', v.motivo_anulacion,',
  '''motivo_anulacion'', v.motivo_anulacion,
    -- T-0036: hecha o anulada después del cierre de caja, y qué hacer con la bolsa del efectivo.
    ''tras_cierre'', v.tras_cierre or v.anulada_tras_cierre, ''aviso_efectivo'', motor.aviso_efectivo(v),');

select pg_temp.cambia('motor.mis_ventas_de',
  '''es_hoy'', v_fecha = motor.fecha_local(p_ahora),',
  '''es_hoy'', v_fecha = motor.fecha_local(p_ahora),
    -- T-0036: con la caja de hoy cerrada, las de hoy ya no se anulan.
    ''caja'', case when v_fecha = motor.fecha_local(p_ahora) then motor.caja_hoy_json(p_ahora) end,');

select pg_temp.cambia('motor.tienda_hoy_de',
  '''ventas_activas'', motor.ventas_activas(c.id));',
  '''ventas_activas'', motor.ventas_activas(c.id),
    -- T-0036: hasta qué hora se vende hoy y si la caja ya está cerrada.
    ''caja'', case when motor.ventas_activas(c.id) then motor.caja_hoy_json(p_ahora) end);');

-- Cuadrar otra vez es un cierre nuevo: la persona ya ha visto los totales con lo de después.
select pg_temp.cambia('motor.cuadrar_caja_de',
  '  v_res := motor.resumen_ventas(j.centro_id, j.fecha);',
  '  perform pg_advisory_xact_lock(hashtextextended(''caja:'' || j.centro_id || '':'' || j.fecha, 0));  -- T-0036
  v_res := motor.resumen_ventas(j.centro_id, j.fecha);',
  'coincide = excluded.coincide, motivo = excluded.motivo,
        revisada_por',
  'coincide = excluded.coincide, motivo = excluded.motivo, actualizado_en = null, al_cerrar = null,
        revisada_por');

-- ---------------------------------------------------------------------------
-- Administración: el panel y el correo de las 21:45
-- ---------------------------------------------------------------------------
select pg_temp.cambia('motor.cierre_caja_json',
  '           -- T-0046: lo vendido,',
  '           -- T-0036: una venta o una anulación después de guardarlo, y lo que había al cerrar.
           ''actualizado'', case when k.actualizado_en is not null then jsonb_build_object(
             ''en'', k.actualizado_en, ''antes'', k.al_cerrar,
             ''texto'', ''Actualizado después del cierre, a las '' || motor.hora_texto(k.actualizado_en)) end,
           -- T-0046: lo vendido,');

select pg_temp.cambia('motor.caja_correo',
  '''»'' end]',
  '''»'' end
    -- T-0036
    || case when k.actualizado_en is not null
            then '' · actualizado después del cierre, a las '' || motor.hora_texto(k.actualizado_en) else '''' end]');

revoke all on function motor.caja_hoy_json(timestamptz), motor.aviso_efectivo(public.ventas),
  motor.actualizar_cierre_caja(uuid, uuid, uuid, timestamptz) from public, anon, authenticated;
