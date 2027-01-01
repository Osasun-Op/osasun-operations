-- T-0038 — Recuento del almacén: una bajada grande pide explicación y avisa a Administración (propietario, 30/12/2026 y
-- 01/01/2027). En la segunda vuelta (T-0024), si lo contado sigue muy por debajo de lo esperado, esa línea necesita una
-- explicación (10 letras): sin ella no se guarda esa parte. Con ella se guarda como siempre y Administración recibe el
-- aviso de los operarios (T-0030). El recuento sigue a ciegas: nada de lo que ve el operario lleva lo que esperaba la app.
-- Deshacer: quitar con cambia() los trozos añadidos abajo a motor.guardar_recuento_almacen_de y motor.terminar_tarea_de,
-- borrar motor.bajada_grande y motor.linea_contada_texto y las dos columnas nuevas.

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

-- pide_explicacion: se le pidió la explicación (aunque luego la volviera a contar bien). explicacion: lo que contestó.
alter table public.recuento_almacen_lineas add column pide_explicacion boolean not null default false,
                                           add column explicacion text;

-- Bajada grande: en cajas y unidades, más de 5; en lo que se pesa, más de 50 g; y siempre más de un 30 % de lo esperado.
create function motor.bajada_grande(p_tipo text, p_esperado numeric, p_contado numeric) returns boolean
language sql immutable set search_path to '' as $$
  select coalesce(p_esperado - p_contado > case when p_tipo = 'cajas' then 5 else 50 end
                  and p_esperado - p_contado > 0.30 * p_esperado, false);
$$;

-- «0 de CBD Oil 20%», «5 de BZ1 10 gr», «500 g de Kief Crema» (sin «unidad», que no dice nada).
create function motor.linea_contada_texto(p_tipo text, p_producto uuid, p_formato uuid, p_materia uuid, p_cantidad numeric) returns text
language sql stable set search_path to '' as $$
  select replace(trim_scale(p_cantidad)::text, '.', ',') || case when p_tipo = 'cajas' then ' de ' else ' g de ' end
         || regexp_replace(motor.lineas_texto(p_tipo, p_producto, p_formato, p_materia), ' unidad$', '');
$$;
revoke all on function motor.bajada_grande(text, numeric, numeric),
  motor.linea_contada_texto(text, uuid, uuid, uuid, numeric) from public, anon, authenticated;

select pg_temp.cambia('motor.guardar_recuento_almacen_de',
$a$  v_fin jsonb;
begin$a$,
$b$  v_fin jsonb;
  v_grandes jsonb := '[]';
  v_sin jsonb;
begin$b$,
$a$'cantidad', v_n::int);$a$,
$b$'cantidad', v_n::int,
                                                 'explicacion', motor.motivo_venta(x ->> 'explicacion'));$b$,
$a$'materia_prima_id', v_materia, 'cantidad', v_n);$a$,
$b$'materia_prima_id', v_materia, 'cantidad', v_n,
                                                 'explicacion', motor.motivo_venta(x ->> 'explicacion'));$b$,
$a$    -- Segunda vuelta: vale lo de ahora; lo de la primera queda guardado.
$a$,
$b$    -- T-0038: lo que sigue muy por debajo de lo esperado necesita explicación; sin ella no se guarda esta parte.
    select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'esperado', l.esperado, 'cantidad', c -> 'cantidad',
                                                 'explicacion', c ->> 'explicacion',
                                                 'linea', jsonb_build_object('tipo', l.tipo, 'producto_id', l.producto_id,
                                                   'formato_id', l.formato_id, 'materia_prima_id', l.materia_prima_id, 'texto', x.texto,
                                                   'pregunta', 'Has contado ' || x.contado || ': es mucho menos de lo que debería haber, '
                                                     || 'recuerda que hay que contar y pesar todo para estar seguro, así como añadir las entradas. '
                                                     || 'Si has hecho todo bien y no cuadra, explica qué ha podido pasar.'))
                              order by x.texto), '[]') into v_grandes
      from jsonb_array_elements(v_conteo) c
      join public.recuento_almacen_lineas l
        on l.recuento_id = r.id and l.segunda_vuelta and l.tipo = c ->> 'tipo'
       and l.producto_id is not distinct from (c ->> 'producto_id')::uuid
       and l.formato_id is not distinct from (c ->> 'formato_id')::uuid
       and l.materia_prima_id is not distinct from (c ->> 'materia_prima_id')::uuid
      cross join lateral (select motor.lineas_texto(l.tipo, l.producto_id, l.formato_id, l.materia_prima_id) as texto,
                                 motor.linea_contada_texto(l.tipo, l.producto_id, l.formato_id, l.materia_prima_id,
                                                           (c ->> 'cantidad')::numeric) as contado) x
     where motor.bajada_grande(l.tipo, l.esperado, (c ->> 'cantidad')::numeric);
    update public.recuento_almacen_lineas l set pide_explicacion = true
      from jsonb_array_elements(v_grandes) g where l.id = (g ->> 'id')::uuid and not l.pide_explicacion;
    select jsonb_agg(g -> 'linea') into v_sin from jsonb_array_elements(v_grandes) g where motor.letras(g ->> 'explicacion') < 10;
    if v_sin is not null then
      return motor.error('MOTIVO_OBLIGATORIO',
                         case when exists (select 1 from jsonb_array_elements(v_grandes) g
                                            where g ->> 'explicacion' is not null and motor.letras(g ->> 'explicacion') < 10)
                                then 'Explica qué ha podido pasar con ' || (select string_agg(s ->> 'texto', ', ') from jsonb_array_elements(v_sin) s)
                                     || ' (10 letras como mínimo).'
                              when jsonb_array_length(v_sin) = 1 then v_sin -> 0 ->> 'pregunta'
                              else 'Hay ' || jsonb_array_length(v_sin) || ' líneas con mucho menos de lo que debería haber. '
                                   || 'Explica qué ha podido pasar en cada una (10 letras como mínimo).' end,
                         jsonb_build_object('lineas', v_sin));
    end if;
    if exists (select 1 from jsonb_array_elements(v_grandes) g where length(g ->> 'explicacion') > 200) then
      return motor.error('DATOS_NO_VALIDOS', 'La explicación, en una línea (200 letras como máximo).');
    end if;
    update public.recuento_almacen_lineas l set explicacion = g ->> 'explicacion'
      from jsonb_array_elements(v_grandes) g where l.id = (g ->> 'id')::uuid;
    -- Un aviso por línea, cada uno con su «Visto».
    for x in select * from jsonb_array_elements(v_grandes) loop
      perform motor.avisar_administracion(p_persona, j.id,
        'Recuento del almacén: mucho menos ' || (x #>> '{linea,texto}'),
        coalesce((select p.nombre from public.personas p where p.id = p_persona), 'El operario') || ' ha contado '
          || motor.linea_contada_texto(x #>> '{linea,tipo}', (x #>> '{linea,producto_id}')::uuid, (x #>> '{linea,formato_id}')::uuid,
                                       (x #>> '{linea,materia_prima_id}')::uuid, (x ->> 'cantidad')::numeric)
          || ' y la app esperaba ' || replace(trim_scale((x ->> 'esperado')::numeric)::text, '.', ',')
          || case when x #>> '{linea,tipo}' = 'cajas' then '' else ' g' end || '.' || E'\n'
          || 'Su explicación: «' || (x ->> 'explicacion') || '».', p_ahora);
    end loop;
    -- Segunda vuelta: vale lo de ahora; lo de la primera queda guardado.
$b$);

-- «Terminar sin guardar» (con motivo) no vale para saltarse la explicación.
select pg_temp.cambia('motor.terminar_tarea_de',
$a$  if t.clave = 'pegar_reparto'
$a$,
$b$  -- T-0038: ni con motivo, si en la segunda vuelta queda una bajada grande por volver a contar o por explicar.
  if t.contenido = 'recuento' and motor.stock_almacen_activo()
     and exists (select 1 from public.recuentos_almacen r join public.recuento_almacen_lineas l on l.recuento_id = r.id
                  where r.tarea_id = t.id and r.estado in ('cajas_segunda', 'gramos_segunda') and l.segunda_vuelta
                    and (l.pide_explicacion or motor.bajada_grande(l.tipo, l.esperado, l.cantidad))) then
    return motor.error('RECUENTO_PENDIENTE',
                       'Este recuento no se puede terminar sin guardarlo: vuelve a contar lo que no cuadra y guárdalo.',
                       jsonb_build_object('tarea', motor.tarea_json(t.id)));
  end if;
  if t.clave = 'pegar_reparto'
$b$);
