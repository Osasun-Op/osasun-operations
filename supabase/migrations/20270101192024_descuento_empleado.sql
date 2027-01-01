-- T-0037 — Descuento de empleado en la venta (propietario, 30/12/2026 y 01/01/2027).
-- El 30 % sobre el total de la venta (cajas sueltas y packs), redondeado a céntimos. El porcentaje está en la configuración
-- (descuento_empleado). La venta guarda el porcentaje y el total de antes; `total` ya va con el descuento, así que la Z, el
-- efectivo, la comparación del panel (T-0046) y las ventas después del cierre (T-0036) lo cogen sin cambiar sus reglas.
-- Con Glovo no va: el total es el importe del pedido.
-- Deshacer: volver a las funciones de antes (con sus parámetros de antes), quitar la clave de configuración y las dos columnas.

insert into public.configuracion (clave, centro_id, valor) values ('descuento_empleado', null, '30')
on conflict (clave, centro_id) do nothing;

alter table public.ventas
  add column descuento_empleado numeric(5, 2),
  add column total_sin_descuento numeric(10, 2),
  add constraint ventas_descuento_empleado_check check (
    (descuento_empleado is null and total_sin_descuento is null)
    or (descuento_empleado > 0 and descuento_empleado < 100 and total_sin_descuento is not null and total_sin_descuento >= total));
comment on column public.ventas.descuento_empleado is 'T-0037: venta de empleado, el % de descuento que se aplicó. Null: venta normal.';
comment on column public.ventas.total_sin_descuento is 'T-0037: lo que sumaba la venta de empleado antes del descuento. Null: venta normal.';

-- De cada función que ya existe, solo lo que cambia. Cada «antes» tiene que estar una sola vez; si no, se para todo.
-- Si cambian los parámetros, la de antes se borra: no quedan dos con el mismo nombre.
create function pg_temp.cambia(p_funcion text, variadic p_pares text[]) returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_funcion::regproc);
  v_antes text := p_funcion::regproc::oid::regprocedure::text;
  i integer;
begin
  for i in 1 .. array_length(p_pares, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p_pares[i], ''))) <> length(p_pares[i]) then
      raise exception 'cambia %: «%» no está una sola vez', p_funcion, p_pares[i];
    end if;
    v_def := replace(v_def, p_pares[i], p_pares[i + 1]);
  end loop;
  if p_pares[1] like 'p\_%' or p_pares[1] like 'importe\_glovo %' or p_pares[1] like 'cliente text %' then
    execute 'drop function ' || v_antes;
  end if;
  execute v_def;
end;
$f$;

-- El % que se aplica ahora; null si no está puesto o no vale (entonces no se ofrece).
create function motor.pct_empleado() returns numeric
language sql stable set search_path to '' as $$
  select round(x.pct, 2)
    from (select case when jsonb_typeof(k.valor) = 'number' then (k.valor #>> '{}')::numeric end as pct
            from public.configuracion k where k.clave = 'descuento_empleado' and k.centro_id is null) x
   where x.pct > 0 and x.pct < 100;
$$;

-- El descuento de una venta, listo para enseñar; null si es una venta normal.
create function motor.descuento_empleado_json(p_pct numeric, p_antes numeric, p_total numeric) returns jsonb
language sql immutable set search_path to '' as $$
  select case when p_pct is not null then jsonb_build_object(
    'pct', trim_scale(p_pct), 'sin_descuento', p_antes, 'sin_descuento_texto', motor.euros(p_antes),
    'descuento', p_antes - p_total, 'descuento_texto', '−' || motor.euros(p_antes - p_total),
    'texto', 'Descuento de empleado (' || replace(trim_scale(p_pct)::text, '.', ',') || ' %): ' || motor.euros(p_antes)
             || ' → ' || motor.euros(p_total)) end;
$$;

-- Las ventas de empleado de una tienda un día (sin las anuladas); null si no hay.
create function motor.ventas_empleado_json(p_centro uuid, p_fecha date) returns jsonb
language sql stable set search_path to '' as $$
  select case when count(*) > 0 then jsonb_build_object(
    'ventas', count(*), 'total', sum(v.total), 'descuento', sum(v.total_sin_descuento - v.total),
    'texto', case when count(*) = 1 then '1 venta de empleado' else count(*) || ' ventas de empleado' end || ': '
             || motor.euros(sum(v.total)) || ' (descuento, ' || motor.euros(sum(v.total_sin_descuento - v.total)) || ')') end
    from public.ventas v
   where v.centro_id = p_centro and v.fecha = p_fecha and v.estado = 'valida' and v.descuento_empleado is not null;
$$;

-- El cálculo: el descuento, al final y sobre el total.
select pg_temp.cambia('motor.calcular_venta',
$a$p_cliente text)$a$, $b$p_cliente text, p_empleado boolean DEFAULT false)$b$,
$a$  v_total numeric := 0;
$a$, $b$  v_total numeric := 0;
  v_pct numeric := case when p_empleado then motor.pct_empleado() end;  -- T-0037
$b$,
$a$  if coalesce(jsonb_typeof(p_lineas), '') <> 'array' then
$a$, $b$  -- T-0037: el descuento de empleado.
  if p_empleado and v_glovo then
    return motor.error('DATOS_NO_VALIDOS', 'El descuento de empleado no va con Glovo.');
  end if;
  if p_empleado and v_pct is null then
    return motor.error('DATOS_NO_VALIDOS', 'El descuento de empleado no está puesto en la configuración.');
  end if;
  if coalesce(jsonb_typeof(p_lineas), '') <> 'array' then
$b$,
$a$'total', case when v_glovo then p_importe_glovo else v_total end,$a$,
$b$'total', case when v_glovo then p_importe_glovo when v_pct is not null then round(v_total * (100 - v_pct) / 100, 2)
                                          else v_total end,
                            'descuento_empleado', motor.descuento_empleado_json(v_pct, v_total, round(v_total * (100 - v_pct) / 100, 2)),$b$);

select pg_temp.cambia('motor.precio_venta_de',
$a$p_importe_glovo numeric)$a$, $b$p_importe_glovo numeric, p_empleado boolean DEFAULT false)$b$,
$a$p_importe_glovo, 'x')$a$, $b$p_importe_glovo, 'x', p_empleado)$b$);
select pg_temp.cambia('motor.api_precio_venta',
$a$p_importe_glovo numeric)$a$, $b$p_importe_glovo numeric, p_empleado boolean DEFAULT false)$b$,
$a$p_forma_pago, p_importe_glovo);$a$, $b$p_forma_pago, p_importe_glovo, coalesce(p_empleado, false));$b$);
select pg_temp.cambia('public.precio_venta',
$a$importe_glovo numeric DEFAULT NULL::numeric)$a$, $b$importe_glovo numeric DEFAULT NULL::numeric, empleado boolean DEFAULT false)$b$,
$a$forma_pago, importe_glovo)$a$, $b$forma_pago, importe_glovo, empleado)$b$);

select pg_temp.cambia('motor.vender_de',
$a$p_ahora timestamp with time zone)$a$, $b$p_ahora timestamp with time zone, p_empleado boolean DEFAULT false)$b$,
$a$p_importe_glovo, p_cliente);$a$, $b$p_importe_glovo, p_cliente, p_empleado);$b$,
$a$'a_las', p_ahora, 'por', (t.turno).nombre));$a$,
$b$'a_las', p_ahora, 'por', (t.turno).nombre)
    || case when p_empleado then jsonb_build_object('descuento_empleado', v_calc -> 'descuento_empleado') else '{}'::jsonb end);$b$);
select pg_temp.cambia('motor.api_vender',
$a$p_cliente text)$a$, $b$p_cliente text, p_empleado boolean DEFAULT false)$b$,
$a$p_cliente, now());$a$, $b$p_cliente, now(), coalesce(p_empleado, false));$b$);
select pg_temp.cambia('public.vender',
$a$cliente text DEFAULT NULL::text)$a$, $b$cliente text DEFAULT NULL::text, empleado boolean DEFAULT false)$b$,
$a$importe_glovo, cliente)$a$, $b$importe_glovo, cliente, empleado)$b$);

select pg_temp.cambia('motor.guardar_venta',
$a$                             id_cliente, corrige_a)$a$, $b$                             id_cliente, corrige_a, descuento_empleado, total_sin_descuento)$b$,
$a$p_calc ->> 'cliente', p_id_cliente, p_corrige_a)$a$, $b$p_calc ->> 'cliente', p_id_cliente, p_corrige_a,
          (p_calc #>> '{descuento_empleado,pct}')::numeric, (p_calc #>> '{descuento_empleado,sin_descuento}')::numeric)$b$);

-- La venta correcta de una anulación pedida también puede ser de empleado.
select pg_temp.cambia('motor.pedir_anulacion_de',
$a$      return motor.error('DATOS_NO_VALIDOS', 'La venta correcta no es válida.');
    end if;
$a$, $b$      return motor.error('DATOS_NO_VALIDOS', 'La venta correcta no es válida.');
    end if;
    if coalesce(jsonb_typeof(p_venta_correcta -> 'empleado'), 'null') not in ('boolean', 'null') then
      return motor.error('DATOS_NO_VALIDOS', 'El descuento de empleado va con sí o no.', '{"en": "venta_correcta"}');
    end if;
$b$,
$a$p_venta_correcta ->> 'cliente');$a$, $b$p_venta_correcta ->> 'cliente',
                                   coalesce((p_venta_correcta ->> 'empleado')::boolean, false));$b$);
select pg_temp.cambia('motor.solicitudes_ventas_pendientes_de',
$a$             'cliente', s.venta_correcta ->> 'cliente',
$a$, $b$             'cliente', s.venta_correcta ->> 'cliente',
             'descuento_empleado', nullif(s.venta_correcta -> 'descuento_empleado', 'null'),
$b$);

-- Dónde se ve: la venta («Mis ventas» y el panel), el resumen del día (también el del cierre en la tablet) y cada cierre.
select pg_temp.cambia('motor.venta_json',
$a$    'total_texto', motor.euros(v.total), 'cliente', v.cliente,$a$,
$b$    'total_texto', motor.euros(v.total), 'cliente', v.cliente,
    'descuento_empleado', motor.descuento_empleado_json(v.descuento_empleado, v.total_sin_descuento, v.total),  -- T-0037$b$);
select pg_temp.cambia('motor.resumen_ventas',
$a$    'solo_regalos', count(*) filter (where forma_pago <> 'glovo' and total = 0))$a$,
$b$    'solo_regalos', count(*) filter (where forma_pago <> 'glovo' and total = 0),
    'empleado', motor.ventas_empleado_json(p_centro, p_fecha))  -- T-0037$b$);
select pg_temp.cambia('motor.cierre_caja_json',
$a$           'tarjeta', k.tarjeta, 'coincide', k.coincide, 'motivo', k.motivo,$a$,
$b$           'tarjeta', k.tarjeta, 'coincide', k.coincide, 'motivo', k.motivo,
           'empleado', motor.ventas_empleado_json(k.centro_id, k.fecha),  -- T-0037$b$);
select pg_temp.cambia('motor.catalogo_venta_de',
$a$  return jsonb_build_object(
    'categorias',$a$, $b$  return jsonb_build_object(
    -- T-0037: el botón del descuento, con el % de la configuración; null si no está puesto.
    'descuento_empleado', (select jsonb_build_object('pct', trim_scale(x.pct), 'texto',
                             'Descuento de empleado (' || replace(trim_scale(x.pct)::text, '.', ',') || ' %)')
                             from (select motor.pct_empleado() as pct) x where x.pct is not null),
    'categorias',$b$);

revoke all on function motor.pct_empleado(), motor.descuento_empleado_json(numeric, numeric, numeric),
  motor.ventas_empleado_json(uuid, date), motor.calcular_venta(jsonb, text, numeric, text, boolean),
  motor.precio_venta_de(uuid, jsonb, text, numeric, boolean), motor.api_precio_venta(jsonb, text, numeric, boolean),
  public.precio_venta(jsonb, text, numeric, boolean),
  motor.vender_de(uuid, uuid, jsonb, text, numeric, text, timestamptz, boolean),
  motor.api_vender(uuid, jsonb, text, numeric, text, boolean), public.vender(uuid, jsonb, text, numeric, text, boolean)
  from public, anon, authenticated;
grant execute on function motor.api_precio_venta(jsonb, text, numeric, boolean), public.precio_venta(jsonb, text, numeric, boolean),
  motor.api_vender(uuid, jsonb, text, numeric, text, boolean), public.vender(uuid, jsonb, text, numeric, text, boolean) to authenticated;
