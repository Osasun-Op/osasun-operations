-- T-0028 — Correo de cierre del almacén: inicio, fin y minutos de cada tarea, y lo empezado sin terminar.
--
-- Decisión del propietario (24/12/2026). En el cierre del almacén («Cierre mañana» y «Cierre tarde»):
--   1. Cada tarea hecha sale con «inicio – fin · N min». Los minutos son los TRABAJADOS: se suman los tramos en curso
--      que ya guarda el registro (tarea_iniciada → tarea_pausada / problema_abierto / tarea_terminada / tarea_cancelada),
--      así que una tarea parada por otra en medio (la producción para el stock, que se para para el recuento) no cuenta
--      la pausa. Si se paró, se dice cuántas veces: «(1 pausa)».
--   2. HECHO sale por orden de inicio con todo lo trabajado en el turno; lo empezado sin terminar va ahí marcado
--      «SIN TERMINAR» y en un apartado propio, EMPEZADO SIN TERMINAR, con lo hecho en el turno referencia por referencia
--      (producto, formato, cajas, inicio – fin · N min) y lo que queda pendiente.
--   3. El asunto y el resto del correo, igual (el asunto sigue contando solo lo terminado y lo obligatorio sin hacer).
-- Solo cambia el cierre del almacén: el de las tiendas y los cierres ya guardados se escriben como siempre
-- (texto_cierre usa el formato nuevo solo si el contenido trae «empezado»).
--
-- Funciones nuevas: motor.tramos_tarea, motor.tiempo_tarea_cierre, motor.tiempo_cierre_texto, motor.empezado_cierre_json.
-- Copias modificadas: motor.contenido_cierre (la última que la tocó: 20261104231512_turno_almacen) y motor.texto_cierre
-- (ídem).

-- Tramos en curso de una tarea dentro de (p_desde, p_hasta]. Un tramo empieza con «tarea_iniciada» y acaba con el
-- primer aviso que la saca de en curso; si sigue abierta, acaba en p_hasta. Los avisos van en el orden en que se
-- guardaron (no por su hora): la pausa de fin de turno lleva la hora de fin del turno (13:00:00) aunque se guarde al
-- generar el cierre, después de que la tarea se volviera a poner en curso (13:00:21 el 23/12). Un tramo así dura 0.
create or replace function motor.tramos_tarea(p_tarea uuid, p_desde timestamptz, p_hasta timestamptz)
returns table (inicio timestamptz, fin timestamptz, abierto boolean)
language sql
stable
set search_path = ''
as $$
  with ev as (
    select coalesce((r.datos ->> 'a_las')::timestamptz, p.abierto_en, r.ocurrido_en) as en, r.id,
           r.tipo = 'tarea_iniciada' as empieza
      from public.registro_eventos r
      left join public.problemas p on r.tipo = 'problema_abierto' and p.id::text = r.datos ->> 'problema'
     where r.tarea_id = p_tarea
       and r.tipo in ('tarea_iniciada', 'tarea_pausada', 'tarea_terminada', 'tarea_cancelada', 'problema_abierto')),
  g as (
    select ev.*, sum(case when ev.empieza then 0 else 1 end) over (order by ev.id)
                 - case when ev.empieza then 0 else 1 end as grupo
      from ev),
  tr as (
    select min(g.en) filter (where g.empieza) as ini,
           greatest(max(g.en) filter (where not g.empieza), min(g.en) filter (where g.empieza)) as fin
      from g group by g.grupo having bool_or(g.empieza))
  select greatest(tr.ini, p_desde), least(coalesce(tr.fin, p_hasta), p_hasta), tr.fin is null or tr.fin > p_hasta
    from tr
   where tr.ini <= p_hasta and coalesce(tr.fin, p_hasta) > p_desde
   order by tr.ini;
$$;

-- Inicio, fin y minutos trabajados de una tarea en el turno (p_desde, p_hasta].
create or replace function motor.tiempo_tarea_cierre(p_tarea uuid, p_desde timestamptz, p_hasta timestamptz)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with t as (select * from public.tareas where id = p_tarea),
  tr as (select * from motor.tramos_tarea(p_tarea, p_desde, p_hasta)),
  r as (
    select coalesce((select min(tr.inicio) from tr),
                    case when t.iniciada_en > p_desde and t.iniciada_en <= p_hasta then t.iniciada_en end,
                    case when t.estado = 'hecha' then t.terminada_en end) as ini,
           case when t.estado = 'hecha' then t.terminada_en else (select max(tr.fin) from tr) end as fin,
           case when exists (select 1 from tr)
                then round((select extract(epoch from sum(tr.fin - tr.inicio)) from tr) / 60)::int
                when t.estado = 'hecha' and t.iniciada_en > p_desde and t.iniciada_en <= t.terminada_en
                then round(extract(epoch from (t.terminada_en - t.iniciada_en)) / 60)::int end as minutos,
           greatest((select count(*) from tr) - 1, 0)::int as pausas,
           coalesce((select bool_or(tr.abierto) from tr), false) and t.estado = 'en_curso' as en_curso
      from t)
  select jsonb_build_object('inicio', motor.hora_texto(r.ini), 'fin', motor.hora_texto(r.fin), 'inicio_en', r.ini,
                            'minutos', r.minutos, 'pausas', r.pausas, 'en_curso', r.en_curso)
    from r;
$$;

-- «11:30 – 12:57 · 75 min (1 pausa)»
create or replace function motor.tiempo_cierre_texto(x jsonb)
returns text
language sql
immutable
set search_path = ''
as $$
  select coalesce(x ->> 'inicio', '?') || ' – ' || coalesce(x ->> 'fin', '?')
         || coalesce(' · ' || (x ->> 'minutos') || ' min', '')
         || case when coalesce((x ->> 'pausas')::int, 0) = 1 then ' (1 pausa)'
                 when coalesce((x ->> 'pausas')::int, 0) > 1 then ' (' || (x ->> 'pausas') || ' pausas)' else '' end;
$$;

-- Una tarea empezada sin terminar: su tiempo en el turno, lo hecho referencia por referencia y lo que queda.
create or replace function motor.empezado_cierre_json(p_tarea uuid, p_desde timestamptz, p_hasta timestamptz)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object('titulo', t.titulo, 'estado', t.estado, 'origen', t.origen)
         || motor.tiempo_tarea_cierre(t.id, p_desde, p_hasta)
         || jsonb_build_object(
              'hecho', coalesce((
                select jsonb_agg(jsonb_build_object(
                         'producto', e.producto, 'formato', e.formato, 'cajas', e.cantidad_hecha,
                         'inicio', motor.hora_texto(i.ini), 'fin', motor.hora_texto(e.terminado_en),
                         -- Minutos trabajados en la referencia: sin los ratos en que la tarea estuvo parada por otra.
                         'minutos', case when o.n > 0 then round(extract(epoch from o.dur) / 60)::int
                                         else round(extract(epoch from (e.terminado_en - i.ini)) / 60)::int end,
                         'pausas', greatest(o.n - 1, 0))
                       order by e.terminado_en, e.orden_sugerido)
                  from public.tarea_elementos e
                 -- Una referencia empezada en el turno anterior cuenta desde que se volvió a la tarea en este.
                 cross join (select coalesce((select min(r.inicio) from motor.tramos_tarea(t.id, p_desde, p_hasta) r), p_desde) as desde) x
                 cross join lateral (select least(greatest(coalesce(e.iniciado_en, e.terminado_en), x.desde), e.terminado_en) as ini) i
                 cross join lateral (
                   select count(*)::int as n, sum(least(r.fin, e.terminado_en) - greatest(r.inicio, i.ini)) as dur
                     from motor.tramos_tarea(t.id, p_desde, p_hasta) r
                    where r.inicio < e.terminado_en and r.fin > i.ini) o
                 where e.tarea_id = t.id and e.estado = 'hecho' and e.terminado_en > p_desde and e.terminado_en <= p_hasta), '[]'::jsonb),
              'pendiente', coalesce((
                select jsonb_agg(jsonb_build_object('producto', e.producto, 'formato', e.formato,
                                                    'cajas', greatest(coalesce(e.cantidad, 0) - coalesce(e.cantidad_hecha, 0), 0),
                                                    'hechas', coalesce(e.cantidad_hecha, 0))
                       order by e.orden_sugerido nulls last, e.id)
                  from public.tarea_elementos e
                 where e.tarea_id = t.id and e.estado <> 'hecho'), '[]'::jsonb),
              'cajas', (select coalesce(sum(e.cantidad_hecha), 0)::int from public.tarea_elementos e
                         where e.tarea_id = t.id and e.estado = 'hecho' and e.terminado_en > p_desde and e.terminado_en <= p_hasta),
              'referencias', (select count(*)::int from public.tarea_elementos e where e.tarea_id = t.id),
              'referencias_hechas', (select count(*)::int from public.tarea_elementos e where e.tarea_id = t.id and e.estado = 'hecho'))
    from public.tareas t where t.id = p_tarea;
$$;

create or replace function motor.contenido_cierre(p_jornada uuid, p_turno text, p_ahora timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  j public.jornadas;
  v_desde timestamptz;
  v_ultimo boolean;
  v_primero boolean;
  v_siguiente date;
  v_no_hecho jsonb;
  v_retrasos jsonb;
  v_cruce jsonb;
  v_almacen boolean;
begin
  select * into j from public.jornadas where id = p_jornada;
  v_almacen := (select p.rol from public.personas p where p.id = j.persona_id) is distinct from 'tienda';
  v_desde := coalesce((select max(generado_en) from public.cierres where jornada_id = j.id and turno <> p_turno), '-infinity');
  v_ultimo := p_turno = (select h.turno from public.horarios h where h.persona_id = j.persona_id
                          and h.dia_semana = extract(isodow from j.fecha) order by h.hora_inicio desc limit 1);
  v_primero := p_turno = (select h.turno from public.horarios h where h.persona_id = j.persona_id
                           and h.dia_semana = extract(isodow from j.fecha) order by h.hora_inicio limit 1);

  select coalesce(jsonb_agg(jsonb_build_object(
           'titulo', t.titulo, 'estado', t.estado,
           'motivo', coalesce(t.motivo_no_hecha,
                              case t.estado when 'bloqueada' then 'Bloqueada por un problema sin resolver'
                                            when 'en_curso' then 'Se quedó a medias'
                                            else case when exists (select 1 from public.registro_eventos r
                                                                    where r.tarea_id = t.id and r.tipo = 'tarea_pausada'
                                                                      and r.datos ->> 'motivo' = 'Fin del turno')
                                                      then 'Sin terminar: fin del turno' else 'Sin motivo anotado' end end),
           'pasa_a_manana', v_ultimo and t.estado <> 'cancelada' and t.no_terminada in ('arrastrar', 'sigue_abierta'))
         order by coalesce(t.hora_programada, t.hora_limite) nulls last, t.orden), '[]'::jsonb)
    into v_no_hecho
    from public.tareas t
   where t.jornada_id = j.id and not t.retirada_por_condicion and t.origen <> 'problema'
     and (t.obligatoria or t.origen = 'administracion')
     and t.estado in ('pendiente', 'en_curso', 'bloqueada', 'cancelada')
     and t.disponible_desde <= p_ahora
     and (motor.turno_de_tarea(t.id) = p_turno or (motor.turno_de_tarea(t.id) is null and v_ultimo));

  if p_turno = 'manana' then
    select coalesce(jsonb_agg(jsonb_build_object('a_las', motor.hora_texto((r.datos ->> 'a_las')::timestamptz),
                                                 'minutos', (r.datos ->> 'minutos')::int,
                                                 'nueva_hora', r.datos ->> 'nueva_hora', 'sale', r.datos ->> 'sale')
                              order by r.id), '[]'::jsonb)
      into v_retrasos
      from public.registro_eventos r where r.jornada_id = j.id and r.tipo = 'salida_retrasada';
    if jsonb_array_length(v_retrasos) > 0 then
      v_cruce := jsonb_build_object(
        'cajas_reparto', (select coalesce(sum((x ->> 'pedido')::int), 0)
                            from public.repartos r, jsonb_array_elements(r.resultado -> 'produccion') x
                           where r.jornada_id = j.id and r.tipo = 'reparto' and r.estado = 'aceptado'),
        'cajas_a_producir', (select coalesce(sum(e.cantidad), 0) from public.tarea_elementos e
                               join public.tareas t on t.id = e.tarea_id
                              where t.jornada_id = j.id and t.clave = 'produccion_reparto'),
        'cajas_producidas', (select coalesce(sum(e.cantidad_hecha), 0) from public.tarea_elementos e
                               join public.tareas t on t.id = e.tarea_id
                              where t.jornada_id = j.id and t.clave = 'produccion_reparto'),
        'tiendas', (select count(distinct e.destino_id) from public.tarea_elementos e
                      join public.tareas t on t.id = e.tarea_id
                     where t.jornada_id = j.id and t.clave = 'bolsas'),
        'incidencias_manana', (select count(*) from public.incidencias i
                                where i.jornada_id = j.id and i.iniciada_en <= p_ahora),
        'minutos_incidencias_manana', (select coalesce(sum((motor.incidencia_json(i.id, p_ahora) ->> 'minutos')::int), 0)::int
                                         from public.incidencias i where i.jornada_id = j.id and i.iniciada_en <= p_ahora));
    end if;
  end if;

  v_siguiente := (select min(d)::date from generate_series(j.fecha + 1, j.fecha + 7, interval '1 day') d
                   where exists (select 1 from public.horarios h where h.persona_id = j.persona_id
                                   and h.dia_semana = extract(isodow from d)));

  return jsonb_build_object(
    'fecha', j.fecha,
    'turno', p_turno,
    'operario', (select nombre from public.personas where id = j.persona_id),
    'sale', j.sale,
    'hay_envio', j.hay_envio,
    'generado_en', p_ahora,
    -- Tarea 35: cuándo empezó y acabó el turno, y si lo cerró el operario.
    'turno_operario', motor.turno_cierre_json(j.id, p_turno),
    -- T-0028: en el almacén, cada tarea hecha con su inicio, fin y minutos trabajados (sin las pausas), por orden de inicio.
    'hecho', case when v_almacen then coalesce((
      select jsonb_agg(jsonb_build_object('titulo', t.titulo, 'resultado', t.resultado,
                                          'hora', motor.hora_texto(t.terminada_en), 'origen', t.origen)
                       || motor.tiempo_tarea_cierre(t.id, v_desde, p_ahora)
                       order by coalesce((select min(x.inicio) from motor.tramos_tarea(t.id, v_desde, p_ahora) x),
                                         case when t.iniciada_en > v_desde then t.iniciada_en end, t.terminada_en),
                                t.terminada_en)
        from public.tareas t
       where t.jornada_id = j.id and t.estado = 'hecha' and t.origen <> 'problema'
         and t.terminada_en > v_desde and t.terminada_en <= p_ahora), '[]'::jsonb)
    else coalesce((
      select jsonb_agg(jsonb_build_object('titulo', t.titulo, 'resultado', t.resultado,
                                          'hora', motor.hora_texto(t.terminada_en), 'origen', t.origen)
                       order by t.terminada_en)
        from public.tareas t
       where t.jornada_id = j.id and t.estado = 'hecha' and t.origen <> 'problema'
         and t.terminada_en > v_desde and t.terminada_en <= p_ahora), '[]'::jsonb) end,
    -- T-0028: lo empezado en este turno que no se ha terminado (p. ej. la producción para el stock, de tiempo libre),
    -- con lo hecho referencia por referencia y lo que queda.
    'empezado', case when v_almacen then coalesce((
      select jsonb_agg(motor.empezado_cierre_json(t.id, v_desde, p_ahora)
                       order by (select min(x.inicio) from motor.tramos_tarea(t.id, v_desde, p_ahora) x) nulls last, t.orden)
        from public.tareas t
       where t.jornada_id = j.id and t.origen <> 'problema' and not t.retirada_por_condicion
         and t.estado in ('pendiente', 'en_curso', 'bloqueada')
         and (exists (select 1 from motor.tramos_tarea(t.id, v_desde, p_ahora))
              or exists (select 1 from public.tarea_elementos e where e.tarea_id = t.id
                          and e.terminado_en > v_desde and e.terminado_en <= p_ahora))), '[]'::jsonb) end,
    'no_hecho', v_no_hecho,
    'problemas', coalesce((
      select jsonb_agg(jsonb_build_object(
               'tarea', t.titulo, 'tipo', p.tipo, 'descripcion', p.descripcion, 'abierto', motor.hora_texto(p.abierto_en),
               'estado', p.estado, 'solucion', p.solucion, 'llamadas', p.llamadas,
               'minutos', round(extract(epoch from (coalesce(p.resuelto_en, p_ahora) - p.abierto_en)) / 60)::int,
               'mas_de_5_min', coalesce(p.resuelto_en, p_ahora) - p.abierto_en > interval '5 minutes')
             order by p.abierto_en)
        from public.problemas p join public.tareas t on t.id = p.tarea_id
       where p.jornada_id = j.id and p.abierto_en <= p_ahora
         and (p.abierto_en > v_desde or p.resuelto_en > v_desde or p.resuelto_en is null)), '[]'::jsonb),
    'incidencias', coalesce((
      select jsonb_agg(motor.incidencia_json(i.id, p_ahora) || jsonb_build_object(
               'tarea', t.titulo, 'inicio', motor.hora_texto(i.iniciada_en), 'fin', motor.hora_texto(i.terminada_en))
             order by i.iniciada_en)
        from public.incidencias i left join public.tareas t on t.id = i.tarea_id
       where i.persona_id = j.persona_id and i.iniciada_en <= p_ahora
         and ((i.jornada_id = j.id and (i.iniciada_en > v_desde or i.terminada_en > v_desde or i.estado <> 'cerrada'))
              or (i.jornada_id <> j.id
                  and (i.estado <> 'cerrada'
                       or i.terminada_en > greatest(v_desde, motor.en_local(j.fecha, '00:00')))))), '[]'::jsonb),
    'arrastrados', jsonb_build_object(
      'llegaron', case when v_primero then coalesce((
          select jsonb_agg(jsonb_build_object('titulo', t.titulo, 'estado', t.estado) order by t.orden)
            from public.tareas t where t.jornada_id = j.id and t.tarea_origen_id is not null), '[]'::jsonb) end,
      'pasan_a_manana', case when v_ultimo then coalesce((
          select jsonb_agg(t.titulo order by t.orden, t.creada_en) from public.tareas t
           where t.jornada_id = j.id and t.origen <> 'problema' and t.estado in ('pendiente', 'en_curso', 'bloqueada')
             and t.no_terminada in ('arrastrar', 'sigue_abierta')), '[]'::jsonb) end),
    'retrasos_salida', v_retrasos,
    'cruce_retrasos', v_cruce,
    'siguiente', case
      when not v_ultimo then jsonb_build_object('turno', 'tarde', 'tareas', coalesce((
          select jsonb_agg(jsonb_build_object('titulo', t.titulo, 'hora', motor.hora_texto(coalesce(t.hora_programada, t.hora_limite)))
                           order by coalesce(t.hora_programada, t.hora_limite) nulls last, t.orden)
            from public.tareas t
           where t.jornada_id = j.id and t.estado = 'pendiente' and not t.retirada_por_condicion
             and (t.obligatoria or t.origen = 'administracion') and motor.turno_de_tarea(t.id) = 'tarde'), '[]'::jsonb))
      when v_siguiente is not null then jsonb_build_object('fecha', v_siguiente, 'tareas', coalesce((
          select jsonb_agg(x.titulo order by x.h nulls last, x.orden) from (
            select p.titulo, p.hora_inicio as h, p.orden from public.plantillas_tarea p
             where p.activa and p.centro_id = j.centro_id and p.programacion in ('con_hora', 'dia_semana')
               and p.condicion is null and p.obligatoria
               and extract(isodow from v_siguiente)::smallint = any (p.dias_semana)
            union all
            select t.titulo, t.hora_limite::time, t.orden from public.tareas t
              join public.jornadas s on s.id = t.jornada_id
             where s.persona_id = j.persona_id and s.fecha = v_siguiente and t.origen = 'administracion'
               and t.estado = 'pendiente') x), '[]'::jsonb))
    end,
    'calidad', case when extract(isodow from j.fecha) = 5 and v_ultimo then
      jsonb_build_object('limpieza_viernes',
                         exists (select 1 from public.tareas t join public.plantillas_tarea p on p.id = t.plantilla_id
                                  where t.jornada_id = j.id and p.codigo = 'limpieza_resinas' and t.estado = 'hecha')) end);
end;
$function$

;

create or replace function motor.texto_cierre(c jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_fecha date := (c ->> 'fecha')::date;
  v_dia text := (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[extract(isodow from v_fecha)];
  v_turno text := case c ->> 'turno' when 'manana' then 'mañana' else 'tarde' end;
  t text;
  x jsonb;
  y jsonb;
begin
  t := 'Cierre del turno de ' || v_turno || ' · ' || v_dia || ' ' || to_char(v_fecha, 'DD/MM')
       || coalesce(' · ' || (c ->> 'operario'), '') || E'\n';
  -- Tarea 35: cómo empezó y acabó el turno.
  x := c -> 'turno_operario';
  if x is not null then
    t := t || case x ->> 'como'
      when 'sin_empezar' then 'No empezó el turno: no pulsó «Empezar turno».'
      when 'solo' then 'Turno desde las ' || (x ->> 'empezado') || '. No cerrado por el operario: se cerró solo '
                       || case when (x ->> 'al_dia_siguiente')::boolean then 'al acabar el día'
                               else 'a las ' || (x ->> 'terminado') end || '.'
      when 'operario' then 'Turno de ' || (x ->> 'empezado') || ' a ' || (x ->> 'terminado') || '.'
      else 'Turno desde las ' || (x ->> 'empezado') || '.' end || E'\n';
  end if;

  t := t || E'\nHECHO\n';
  if c -> 'empezado' is null or jsonb_typeof(c -> 'empezado') <> 'array' then
    if jsonb_array_length(c -> 'hecho') = 0 then t := t || E'- Nada\n'; end if;
    for x in select * from jsonb_array_elements(c -> 'hecho') loop
      t := t || '- ' || (x ->> 'hora') || ' ' || (x ->> 'titulo') || coalesce(' → ' || (x ->> 'resultado'), '') || E'\n';
    end loop;
  else
    -- T-0028: todo lo trabajado en el turno, por orden de inicio: lo terminado y lo empezado sin terminar.
    if jsonb_array_length(c -> 'hecho') + jsonb_array_length(c -> 'empezado') = 0 then t := t || E'- Nada\n'; end if;
    for x in select v.x from (
        select h.x, h.n, 0 as k from jsonb_array_elements(c -> 'hecho') with ordinality h(x, n)
        union all
        select e.x, e.n, 1 from jsonb_array_elements(c -> 'empezado') with ordinality e(x, n)) v
      order by (v.x ->> 'inicio_en')::timestamptz nulls last, v.k, v.n loop
      t := t || '- ' || motor.tiempo_cierre_texto(x) || ' · ' || (x ->> 'titulo')
           || case when x ? 'pendiente'
                   then ' · SIN TERMINAR' || case when (x ->> 'referencias')::int > 0
                                                  then ' (en este turno, ' || jsonb_array_length(x -> 'hecho')
                                                       || case when jsonb_array_length(x -> 'hecho') = 1 then ' referencia' else ' referencias' end
                                                       || ' y ' || (x ->> 'cajas') || ' cajas; van ' || (x ->> 'referencias_hechas')
                                                       || ' de ' || (x ->> 'referencias') || ')' else '' end
                   else coalesce(' → ' || (x ->> 'resultado'), '') end || E'\n';
    end loop;

    if jsonb_array_length(c -> 'empezado') > 0 then
      t := t || E'\nEMPEZADO SIN TERMINAR\n';
      for x in select * from jsonb_array_elements(c -> 'empezado') loop
        t := t || '- ' || (x ->> 'titulo') || ': ' || motor.tiempo_cierre_texto(x)
             || case when (x ->> 'en_curso')::boolean then ' (en curso al cerrar)' else '' end || E'\n';
        if jsonb_array_length(x -> 'hecho') > 0 then
          t := t || E'  Hecho en este turno:\n';
          for y in select * from jsonb_array_elements(x -> 'hecho') loop
            t := t || '  · ' || (y ->> 'producto') || coalesce(' ' || (y ->> 'formato'), '') || ': ' || (y ->> 'cajas') || ' cajas · '
                 || coalesce(y ->> 'inicio', '?') || ' – ' || coalesce(y ->> 'fin', '?')
                 || coalesce(' · ' || (y ->> 'minutos') || ' min', '')
                 || case when coalesce((y ->> 'pausas')::int, 0) = 1 then ' (1 pausa)'
                         when coalesce((y ->> 'pausas')::int, 0) > 1 then ' (' || (y ->> 'pausas') || ' pausas)' else '' end || E'\n';
          end loop;
        end if;
        if jsonb_array_length(x -> 'pendiente') > 0 then
          t := t || E'  Queda pendiente:\n';
          for y in select * from jsonb_array_elements(x -> 'pendiente') loop
            t := t || '  · ' || (y ->> 'producto') || coalesce(' ' || (y ->> 'formato'), '') || ': ' || (y ->> 'cajas') || ' cajas'
                 || case when (y ->> 'hechas')::int > 0 then ' (' || (y ->> 'hechas') || ' ya hechas)' else '' end || E'\n';
          end loop;
        end if;
      end loop;
    end if;
  end if;

  t := t || E'\nNO HECHO\n';
  if jsonb_array_length(c -> 'no_hecho') = 0 then t := t || E'- Nada\n'; end if;
  for x in select * from jsonb_array_elements(c -> 'no_hecho') loop
    t := t || '- ' || (x ->> 'titulo') || ': ' || (x ->> 'motivo')
         || case when (x ->> 'pasa_a_manana')::boolean then ' (pasa al día siguiente)' else '' end || E'\n';
  end loop;

  t := t || E'\nPROBLEMAS\n';
  if jsonb_array_length(c -> 'problemas') = 0 then t := t || E'- Ninguno\n'; end if;
  for x in select * from jsonb_array_elements(c -> 'problemas') loop
    t := t || '- ' || (x ->> 'abierto') || ' ' || (x ->> 'tarea') || ': ' || (x ->> 'descripcion')
         || ' · ' || (x ->> 'minutos') || ' min'
         || case when (x ->> 'mas_de_5_min')::boolean then ' (más de 5 min)' else '' end
         || coalesce(' · Solución: ' || (x ->> 'solucion'), ' · Sin resolver') || E'\n';
  end loop;

  t := t || E'\nINCIDENCIAS\n';
  if jsonb_array_length(c -> 'incidencias') = 0 then t := t || E'- Ninguna\n'; end if;
  for x in select * from jsonb_array_elements(c -> 'incidencias') loop
    t := t || '- ' || (x ->> 'inicio')
         || case when x ->> 'fecha' is not null and (x ->> 'fecha')::date <> v_fecha
                 then ' del ' || to_char((x ->> 'fecha')::date, 'DD/MM') else '' end
         || ' ' || case when x ->> 'opcion' is not null then (x ->> 'opcion_texto') || ': ' else '' end
         || (x ->> 'descripcion')
         || case when x ->> 'quien' = 'administracion' then ' · la resuelve Administración' else '' end
         || coalesce(' · ' || (x ->> 'minutos') || ' min', '')
         || case when coalesce(x ->> 'estado', case when x ->> 'fin' is null then 'abierta' else 'cerrada' end) = 'cerrada'
                 then coalesce(' · cerrada a las ' || (x ->> 'fin'), '') || coalesce(' («' || (x ->> 'nota') || '»)', '')
                 when x ->> 'opcion' is null then ' (sigue abierta)'
                 else ' · ' || (x ->> 'estado_texto') end
         || E'\n';
  end loop;

  if jsonb_array_length(motor.como_lista(c -> 'arrastrados' -> 'llegaron')) > 0 then
    t := t || E'\nARRASTRADAS DE DÍAS ANTERIORES\n';
    for x in select * from jsonb_array_elements(c -> 'arrastrados' -> 'llegaron') loop
      t := t || '- ' || (x ->> 'titulo') || ' (' || (x ->> 'estado') || E')\n';
    end loop;
  end if;

  if jsonb_array_length(motor.como_lista(c -> 'arrastrados' -> 'pasan_a_manana')) > 0 then
    t := t || E'\nPASAN AL DÍA SIGUIENTE\n';
    for x in select * from jsonb_array_elements(c -> 'arrastrados' -> 'pasan_a_manana') loop
      t := t || '- ' || (x #>> '{}') || E'\n';
    end loop;
  end if;

  if jsonb_array_length(motor.como_lista(c -> 'retrasos_salida')) > 0 then
    t := t || E'\nRETRASOS DE LA SALIDA\n';
    for x in select * from jsonb_array_elements(c -> 'retrasos_salida') loop
      t := t || '- ' || (x ->> 'a_las') || ': +' || (x ->> 'minutos') || ' min, salida a las ' || (x ->> 'nueva_hora') || E'\n';
    end loop;
    t := t || '  Reparto: ' || (c -> 'cruce_retrasos' ->> 'cajas_reparto') || ' cajas pedidas, '
         || (c -> 'cruce_retrasos' ->> 'cajas_a_producir') || ' a producir ('
         || (c -> 'cruce_retrasos' ->> 'cajas_producidas') || ' hechas), '
         || (c -> 'cruce_retrasos' ->> 'tiendas') || ' tiendas. Incidencias de la mañana: '
         || (c -> 'cruce_retrasos' ->> 'incidencias_manana') || ' ('
         || (c -> 'cruce_retrasos' ->> 'minutos_incidencias_manana') || E' min).\n';
  end if;

  if c -> 'siguiente' is not null and c -> 'siguiente' <> 'null'::jsonb then
    t := t || case when c -> 'siguiente' ? 'fecha'
                   then E'\nLO QUE TOCA EL ' || to_char((c -> 'siguiente' ->> 'fecha')::date, 'DD/MM') || E'\n'
                   else E'\nLO QUE QUEDA PARA LA TARDE\n' end;
    for x in select * from jsonb_array_elements(c -> 'siguiente' -> 'tareas') loop
      t := t || '- ' || case when jsonb_typeof(x) = 'string' then x #>> '{}'
                             else coalesce((x ->> 'hora') || ' ', '') || (x ->> 'titulo') end || E'\n';
    end loop;
  end if;

  if c -> 'calidad' is not null and c -> 'calidad' <> 'null'::jsonb then
    t := t || E'\nCALIDAD DEL VIERNES\n- Limpieza hecha: '
         || case when (c -> 'calidad' ->> 'limpieza_viernes')::boolean then 'sí' else 'no' end || E'\n';
  end if;

  return jsonb_build_object(
    'asunto', 'Cierre ' || v_turno || ' · ' || v_dia || ' ' || to_char(v_fecha, 'DD/MM')
              || ' · Hecho: ' || jsonb_array_length(c -> 'hecho') || ' · Sin hacer: ' || jsonb_array_length(c -> 'no_hecho'),
    'texto', t);
end;
$function$

;

revoke execute on function motor.tramos_tarea(uuid, timestamptz, timestamptz),
  motor.tiempo_tarea_cierre(uuid, timestamptz, timestamptz), motor.tiempo_cierre_texto(jsonb),
  motor.empezado_cierre_json(uuid, timestamptz, timestamptz) from public;
