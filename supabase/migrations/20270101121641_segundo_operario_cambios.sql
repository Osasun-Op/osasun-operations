-- T-0030 y T-0044 — Segundo operario en el almacén y «He hecho menos», segunda parte: lo que cambia en las funciones que ya
-- existían (las nuevas, y cómo se deshace, en la migración segundo_operario).
-- Cambios en lo que ya existe. De cada función, solo lo que cambia: cambia(función, antes, ahora, antes, ahora, …). Cada
-- «antes» tiene que estar una sola vez; si no, la migración entera se para sin cambiar nada.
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

-- Las plantillas: cada jornada, las que le tocan; el ayudante, además, su «Producción de cajas».
select pg_temp.cambia('motor.generar_tareas',
$a$    v_cumple := motor.condiciones_cumplidas(j, p.condicion, p.condiciones_extra);
$a$,
$b$    v_cumple := motor.condiciones_cumplidas(j, p.condicion, p.condiciones_extra);
    v_toca := motor.plantilla_le_toca(j, p);  -- T-0030: para quién es
$b$,
$a$    elsif v_cumple then$a$,
$b$    elsif v_cumple and v_toca then$b$,
$a$  v_cumple boolean;
$a$,
$b$  v_cumple boolean;
  v_toca boolean;
$b$,
$a$motivo_no_hecha = 'Ya no aplica: ' || motor.texto_condiciones(j, p.condicion, p.condiciones_extra)$a$,
$b$motivo_no_hecha = case when v_toca then 'Ya no aplica: ' || motor.texto_condiciones(j, p.condicion, p.condiciones_extra)
                                      else 'La hace la otra persona del almacén' end$b$,
$a$         where jornada_id = j.id and clave = p.codigo and estado = 'pendiente'
$a$,
$b$         where jornada_id = j.id and clave = p.codigo and estado = 'pendiente' and (v_toca or iniciada_en is null)
$b$,
$a$    end if;
  end loop;
end;$a$,
$b$    end if;
  end loop;
  if motor.es_ayudante(j.persona_id) then
    insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, disponible_desde, no_terminada, orden)
    values (j.id, 'cajas', 'plantilla', 'Producción de cajas', 'produccion_reparto', false,
            motor.inicio_turno(j.persona_id, j.fecha, null), 'nada', 30)
    on conflict (jornada_id, clave) do nothing;
  end if;
end;$b$);

select pg_temp.cambia('motor.desde_plantilla',
$a$           coalesce(motor.en_local(j.fecha, p.hora_inicio),$a$,
$b$           coalesce(motor.en_local(j.fecha, case when motor.es_ayudante(j.persona_id) then p.hora_ayudante end),  -- T-0030
                    motor.en_local(j.fecha, p.hora_inicio),$b$);

select pg_temp.cambia('motor.insertar_desde_plantilla',
$a$    motor.en_local(j.fecha, p.hora_inicio),
    motor.en_local(j.fecha, p.hora_limite),$a$,
$b$    motor.en_local(j.fecha, coalesce(case when motor.es_ayudante(j.persona_id) then p.hora_ayudante end, p.hora_inicio)),
    motor.en_local(j.fecha, coalesce(case when motor.es_ayudante(j.persona_id) then p.limite_ayudante end, p.hora_limite)),$b$);

-- Qué toca: lo que espera a la otra persona no bloquea, y las cajas del ayudante van en su sitio del orden de siempre.
select pg_temp.cambia('motor.elegir_tarea',
$a$                   and motor.requisitos_hechos(p_jornada, 'produccion_reparto');$a$,
$b$                   and motor.requisitos_hechos(p_jornada, 'produccion_reparto')
                   and not motor.espera_a_otro((select r.id from public.tareas r where r.jornada_id = p_jornada and r.clave = 'produccion_reparto'), p_ahora);$b$,
$a$    and t.id is distinct from p_excluir
    and ((t.estado$a$,
$b$    and t.id is distinct from p_excluir
    -- T-0030: si solo le quedan cajas que tiene en proceso la otra persona, no hay nada que hacer en ella.
    and not motor.espera_a_otro(t.id, p_ahora)
    and (t.clave <> 'cajas' or t.cajas_de is not null)
    and ((t.estado$b$,
$a$             and motor.requisitos_hechos(t.jornada_id, t.requiere_clave)
$a$,
$b$             and (motor.requisitos_hechos(t.jornada_id, t.requiere_clave)
                  -- T-0030: mientras la otra persona termina la última referencia, él ya va llenando las bolsas.
                  or (t.clave = 'bolsas' and motor.espera_a_otro((select r.id from public.tareas r
                                                                   where r.jornada_id = p_jornada and r.clave = 'produccion_reparto'), p_ahora)))
             -- T-0030: lo que va después de las cajas (la limpieza de resinas), al ayudante cuando no quedan.
             and (t.requiere_clave is null or not exists (select 1 from public.tareas w
                                                           where w.jornada_id = p_jornada and w.clave = 'cajas' and w.cajas_de is not null))
$b$,
$a$             and (v_bolsas.id is null or t.clave is distinct from 'salida_reparto')
$a$,
$b$             and (v_bolsas.id is null or t.clave is distinct from 'salida_reparto')
             -- T-0030: ni con una referencia del reparto a medias o que ha quedado libre.
             and (t.clave is distinct from 'salida_reparto' or not exists (
                    select 1 from public.tareas r join public.tarea_elementos e on e.tarea_id = r.id
                     where r.jornada_id = p_jornada and r.clave = 'produccion_reparto' and r.estado in ('pendiente', 'en_curso')
                       and e.tipo = 'referencia_produccion' and e.estado <> 'hecho'))
$b$,
$a$  order by motor.escalon(t),
$a$,
$b$  -- T-0030: las cajas del ayudante, como las obligatorias si lo son las de la tarea que enseña.
  order by case when t.clave = 'cajas' and t.estado = 'pendiente'
                     and exists (select 1 from public.tareas r where r.id = t.cajas_de and (r.obligatoria or r.urgente)) then 5
                else motor.escalon(t) end,
$b$);

create or replace function motor.pausar_si_toca(p_persona uuid, p_tarea uuid, p_ahora timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  t public.tareas;
  v_otra uuid;
begin
  select * into t from public.tareas where id = p_tarea;
  if t.estado is distinct from 'en_curso' then
    return false;
  end if;
  v_otra := motor.que_corta(p_tarea, p_ahora);  -- la regla, en motor.que_corta (T-0030)
  if v_otra is null then
    return false;
  end if;
  update public.tareas set estado = 'pendiente' where id = p_tarea;
  perform motor.registrar('tarea_pausada', p_persona, t.jornada_id, p_tarea,
                          jsonb_build_object('a_las', p_ahora, 'entra', v_otra));
  return true;
end;
$function$;

select pg_temp.cambia('motor.tarea_activa_de',
$a$  c public.tareas;
begin$a$,
$b$  c public.tareas;
  v_ref uuid;
  v_propia public.tareas;
  v_corta uuid;
  v_pregunta jsonb;
begin$b$,
$a$  select * into c from public.tareas t
   where t.jornada_id = v_jornada and t.estado = 'en_curso' and not t.obligatoria
$a$,
$b$  -- T-0030: qué cajas le tocan al ayudante, y la referencia que tiene en proceso la persona.
  perform motor.preparar_cajas(p_persona, p_ahora);
  v_ref := motor.referencia_en_curso(p_persona, j.fecha);
  if v_ref is null then
    -- Sin nada que hacer en la tarea en curso (las cajas que quedan las tiene la otra persona, o no quedan): se pausa.
    select * into c from public.tareas t
     where t.jornada_id = v_jornada and t.estado = 'en_curso'
       and (motor.espera_a_otro(t.id, p_ahora) or (t.clave = 'cajas' and t.cajas_de is null));
    if c.id is not null then
      update public.tareas set estado = 'pendiente' where id = c.id;
      perform motor.registrar('tarea_pausada', p_persona, v_jornada, c.id,
                              jsonb_build_object('a_las', p_ahora, 'motivo', case when c.clave = 'cajas' then 'Sin cajas por hacer'
                                                                                  else 'Las cajas que quedan las está haciendo la otra persona' end));
    end if;
  end if;
  select * into c from public.tareas t
   where t.jornada_id = v_jornada and t.estado = 'en_curso' and not t.obligatoria and v_ref is null
$b$,
$a$  v_tarea := motor.elegir_tarea(v_jornada, p_ahora, null);
$a$,
$b$  v_tarea := motor.elegir_tarea(v_jornada, p_ahora, null);
  -- T-0030: algo corta una referencia en proceso (una con hora, una urgente, un problema o el fin del turno). Antes de
  -- pasar a ello, cuántas ha hecho; mientras no conteste, sigue delante la tarea de la referencia.
  if v_ref is not null and (select motor.por_hacer(e) from public.tarea_elementos e where e.id = v_ref) > 0 then
    select * into v_propia from public.tareas
     where id = motor.tarea_propia(p_persona, (select e.tarea_id from public.tarea_elementos e where e.id = v_ref));
    v_corta := motor.que_corta(v_propia.id, p_ahora);
    if v_corta is not null or v_propia.estado <> 'en_curso' or motor.solo_obligatorio(v_jornada, p_ahora) then
      v_tarea := v_propia.id;
      v_pregunta := motor.pregunta_hechas(v_ref, case
        when v_propia.estado = 'bloqueada' then 'Hay un problema abierto.'
        when v_corta is not null then 'Ahora toca: ' || (select x.titulo from public.tareas x where x.id = v_corta) || '.'
        when motor.solo_obligatorio(v_jornada, p_ahora) then 'Se ha acabado el turno.'
        else 'La tarea se ha parado.' end);
    end if;
  end if;
$b$,
$a$    'pregunta', null,
    'tarea', motor$a$,
$b$    'pregunta', v_pregunta,
    'tarea', motor$b$,
$a$    -- Tarea 35: el turno (los botones$a$,
$b$    'puesto', (select pe.puesto from public.personas pe where pe.id = p_persona),
    -- Tarea 35: el turno (los botones$b$);

-- Coger y terminar una referencia: cada una, una persona.
select pg_temp.cambia('motor.comprobar_elemento',
$a$  v_estado text;
begin$a$,
$b$  v_estado text;
  e public.tarea_elementos;
  v_jornada uuid;
  v_mia boolean;
begin$b$,
$a$  select j.persona_id, j.fecha, t.estado into v_persona, v_fecha, v_estado
    from public.tarea_elementos e
    join public.tareas t on t.id = e.tarea_id
    join public.jornadas j on j.id = t.jornada_id
   where e.id = p_elemento;
  if v_persona is distinct from p_persona then$a$,
$b$  select * into e from public.tarea_elementos where id = p_elemento;
  select j.persona_id, j.fecha, t.estado, j.id into v_persona, v_fecha, v_estado, v_jornada
    from public.tareas t join public.jornadas j on j.id = t.jornada_id where t.id = e.tarea_id;
  -- T-0030: las cajas, también el ayudante.
  if v_persona is null or (v_persona <> p_persona
                           and not (e.tipo = 'referencia_produccion' and motor.puede_con_cajas(p_persona, v_jornada))) then$b$,
$a$  if v_fecha <> motor$a$,
$b$  v_mia := e.tipo = 'referencia_produccion' and e.estado = 'en_curso' and coalesce(e.persona_id, v_persona) = p_persona;
  if e.tipo = 'referencia_produccion' and e.estado = 'en_curso' and not v_mia then
    return motor.error('LA_TIENE_OTRO', 'La está haciendo ' || (select nombre from public.personas where id = coalesce(e.persona_id, v_persona))
                                        || '. Coge otra.', jsonb_build_object('persona_id', coalesce(e.persona_id, v_persona)));
  end if;
  -- Lo que tiene en proceso se puede terminar siempre (aunque la tarea se haya parado por un problema).
  if v_mia and v_fecha = motor.fecha_local(p_ahora) then
    return null;
  end if;
  if v_fecha <> motor$b$);

select pg_temp.cambia('motor.asegurar_en_curso',
$a$begin
  select * into t from public.tareas where id = p_tarea;$a$,
$b$begin
  p_tarea := motor.tarea_propia(p_persona, p_tarea);  -- T-0030: para el ayudante, su «Producción de cajas»
  select * into t from public.tareas where id = p_tarea;
  if t.id is null or t.estado in ('hecha', 'cancelada', 'arrastrada', 'bloqueada') then
    return null;
  end if;$b$);

select pg_temp.cambia('motor.iniciar_elemento_de',
$a$begin
  v_error :=$a$,
$b$begin
  -- T-0030: el mismo orden de bloqueos que tarea_activa_de (la jornada de quien pide y después las filas).
  perform pg_advisory_xact_lock(hashtextextended('jornada:' || p_persona || ':' || motor.fecha_local(p_ahora), 0));
  perform 1 from public.tarea_elementos where id = p_elemento for update;
  v_error :=$b$,
$a$    select id into v_otro from public.tarea_elementos
     where tarea_id = e.tarea_id and tipo = 'referencia_produccion' and estado = 'en_curso';
$a$,
$b$    v_otro := motor.referencia_en_curso(p_persona, motor.fecha_local(p_ahora));
$b$,
$a$set estado = 'en_curso', iniciado_en = coalesce(iniciado_en, p_ahora)$a$,
$b$set estado = 'en_curso', persona_id = p_persona,
           iniciado_en = case when cantidad_hecha = 0 then p_ahora else coalesce(iniciado_en, p_ahora) end$b$);

select pg_temp.cambia('motor.terminar_elemento_de',
$a$p_ahora timestamp with time zone)$a$,
$b$p_ahora timestamp with time zone, p_hechas integer DEFAULT NULL::integer)$b$,
$a$  v_otro uuid;
begin$a$,
$b$  v_otro uuid;
  v_por integer;
  v_estado text;
  v_clave text;
  v_jornada uuid;
  v_queda uuid;
begin
  -- T-0030: el mismo orden de bloqueos que tarea_activa_de. La tarea, para que dos que terminan a la vez la cierren bien.
  perform pg_advisory_xact_lock(hashtextextended('jornada:' || p_persona || ':' || motor.fecha_local(p_ahora), 0));
  perform 1 from public.tareas where id = (select x.tarea_id from public.tarea_elementos x where x.id = p_elemento) for update;$b$,
$a$    select id into v_otro from public.tarea_elementos
     where tarea_id = e.tarea_id and tipo = 'referencia_produccion' and estado = 'en_curso';
$a$,
$b$    v_otro := motor.referencia_en_curso(p_persona, motor.fecha_local(p_ahora));
$b$,
$a$  -- T-0024 · parte A: con el stock en la app,$a$,
$b$  -- T-0044 · «He hecho menos»: de 1 a las pedidas; 0 (ninguna) solo con la referencia en proceso, para dejarla libre.
  v_por := motor.por_hacer(e);
  if p_hechas is not null and (p_hechas > v_por or p_hechas < 0 or (p_hechas = 0 and e.estado <> 'en_curso')) then
    return motor.error('CANTIDAD_FUERA_DE_RANGO', 'Las hechas tienen que estar entre 1 y ' || v_por || '.',
                       jsonb_build_object('pedidas', v_por));
  end if;
  select estado, clave, jornada_id into v_estado, v_clave, v_jornada from public.tareas where id = e.tarea_id;
  if p_hechas = 0 then
    update public.tarea_elementos set estado = 'pendiente', persona_id = null, iniciado_en = null where id = p_elemento;
    perform motor.registrar('elemento_libre', p_persona, v_jornada, e.tarea_id,
                            jsonb_build_object('elemento', p_elemento, 'producto', e.producto, 'formato', e.formato, 'a_las', p_ahora));
    perform motor.tras_elemento(p_persona, e.tarea_id, true, p_ahora);
    return motor.respuesta_elemento(p_persona, p_elemento, p_ahora);
  end if;
  -- T-0024 · parte A: con el stock en la app,$b$,
$a$  update public.tarea_elementos
     set estado = 'hecho', cantidad_hecha = greatest(cantidad, cantidad_hecha),
$a$,
$b$  if p_hechas < v_por then
    v_queda := motor.partir_elemento(p_elemento, p_hechas);
    if v_estado not in ('pendiente', 'en_curso', 'bloqueada') then
      delete from public.tarea_elementos where id = v_queda;  -- la tarea ya está cerrada: lo que falta no se reabre
      v_queda := null;
    end if;
  end if;
  update public.tarea_elementos
     set estado = 'hecho', persona_id = p_persona, cantidad_hecha = greatest(cantidad, cantidad_hecha),
$b$,
$a$'formato', e.formato, 'cajas', e.cantidad));$a$,
$b$'formato', e.formato, 'cajas', coalesce(p_hechas, e.cantidad),
                                             'pedidas', v_por, 'a_las', p_ahora));
  -- En la producción para el stock, lo que falta se recalcula como lo demás.
  if v_queda is not null and v_clave = 'cola_stock' then
    perform motor.pedir_lista_stock(p_persona, e.tarea_id, p_ahora, true);
  end if;$b$);

select pg_temp.cambia('motor.terminar_elemento_con_variedades_de',
$a$p_ahora timestamp with time zone)$a$,
$b$p_ahora timestamp with time zone, p_hechas integer DEFAULT NULL::integer)$b$,
$a$  v_fin jsonb;
begin$a$,
$b$  v_fin jsonb;
  v_cajas integer;
begin
  perform pg_advisory_xact_lock(hashtextextended('jornada:' || p_persona || ':' || motor.fecha_local(p_ahora), 0));$b$,
$a$  for x in select * from jsonb_array_elements(p_variedades) loop$a$,
$b$  -- T-0044 · «He hecho menos»: las variedades suman las hechas.
  v_cajas := coalesce(p_hechas, (v_info ->> 'cajas')::int);
  if p_hechas is not null and (p_hechas < 1 or p_hechas > motor.por_hacer(e)) then
    return motor.error('CANTIDAD_FUERA_DE_RANGO', 'Las hechas tienen que estar entre 1 y ' || motor.por_hacer(e) || '.',
                       jsonb_build_object('pedidas', motor.por_hacer(e)));
  end if;
  for x in select * from jsonb_array_elements(p_variedades) loop$b$,
$a$from jsonb_array_elements(v_lista) d) <> (v_info ->> 'cajas')::int then$a$,
$b$from jsonb_array_elements(v_lista) d) <> v_cajas then$b$,
$a$tienen que sumar ' || (v_info ->> 'cajas') || '.',$a$,
$b$tienen que sumar ' || v_cajas || '.',$b$,
$a$jsonb_build_object('cajas', (v_info ->> 'cajas')::int));$a$,
$b$jsonb_build_object('cajas', v_cajas));$b$,
$a$  v_fin := motor.terminar_elemento_de(p_persona, p_elemento, p_ahora);$a$,
$b$  v_fin := motor.terminar_elemento_de(p_persona, p_elemento, p_ahora, p_hechas);$b$);

drop function public.terminar_elemento(uuid);
drop function motor.api_terminar_elemento(uuid);
drop function motor.terminar_elemento_de(uuid, uuid, timestamptz);
drop function public.terminar_elemento_con_variedades(uuid, jsonb);
drop function motor.api_terminar_elemento_con_variedades(uuid, jsonb);
drop function motor.terminar_elemento_con_variedades_de(uuid, uuid, jsonb, timestamptz);

create function motor.api_terminar_elemento(p_elemento_id uuid, p_hechas integer) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
  v_error jsonb := motor.persona_actual('operario');
begin
  if v_error is not null then return v_error; end if;
  return motor.terminar_elemento_de(auth.uid(), p_elemento_id, now(), p_hechas);
end;
$$;
create function public.terminar_elemento(elemento_id uuid, hechas integer default null) returns jsonb
language sql set search_path to '' as $$ select motor.api_terminar_elemento(elemento_id, hechas) $$;
create function motor.api_terminar_elemento_con_variedades(p_elemento uuid, p_variedades jsonb, p_hechas integer) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
  v_error jsonb := motor.persona_actual('operario');
begin
  if v_error is not null then return v_error; end if;
  return motor.terminar_elemento_con_variedades_de(auth.uid(), p_elemento, p_variedades, now(), p_hechas);
end;
$$;
create function public.terminar_elemento_con_variedades(elemento_id uuid, variedades jsonb, hechas integer default null) returns jsonb
language sql set search_path to '' as $$ select motor.api_terminar_elemento_con_variedades(elemento_id, variedades, hechas) $$;

select pg_temp.cambia('motor.variedades_elemento_de',
$a$j.persona_id = p_persona and el.tipo$a$,
$b$motor.puede_con_cajas(p_persona, j.id) and el.tipo$b$);

select pg_temp.cambia('motor.tras_elemento',
$a$  v_cajas integer;
begin
  select * into t from public.tareas where id = p_tarea;
$a$,
$b$  v_cajas integer;
  v_suya boolean;
begin
  select * into t from public.tareas where id = p_tarea;
  v_suya := p_persona is null or p_persona = (select j.persona_id from public.jornadas j where j.id = t.jornada_id);
$b$,
$a$  if t.estado not in ('en_curso', 'pendiente') then
    return;
  end if;

  if not exists (select 1 from public.tarea_elementos where tarea_id = p_tarea and estado <> 'hecho') then$a$,
$b$  if t.estado in ('en_curso', 'pendiente')
     and not exists (select 1 from public.tarea_elementos where tarea_id = p_tarea and estado <> 'hecho')
     -- T-0030: el pedido de Nacex lo cierra el responsable, que lo prepara (al cerrarlo, sale del almacén).
     and (v_suya or t.clave not like 'pedido_nacex%') then$b$,
$a$           resultado = coalesce(resultado, v_cajas || ' cajas')
$a$,
$b$           resultado = coalesce(resultado, v_cajas || ' cajas' || coalesce((
             select ' (' || string_agg(x.nombre || ' ' || x.n, ', ' order by x.nombre) || ')'
               from (select pe.nombre, sum(e.cantidad_hecha) as n
                       from public.tarea_elementos e join public.personas pe on pe.id = e.persona_id
                      where e.tarea_id = p_tarea and e.tipo = 'referencia_produccion'
                        and e.persona_id <> (select j.persona_id from public.jornadas j where j.id = t.jornada_id)
                      group by pe.nombre having sum(e.cantidad_hecha) > 0) x), ''))
$b$,
$a$jsonb_build_object('a_las', p_ahora, 'por', 'todos los elementos hechos'));
    return;
  end if;$a$,
$b$jsonb_build_object('a_las', p_ahora, 'por', 'todos los elementos hechos'));
    if v_suya then
      return;
    end if;
  end if;

  if not v_suya then
    -- El ayudante: lo que se pausa es su «Producción de cajas».
    perform motor.preparar_cajas(p_persona, p_ahora);
    perform motor.pausar_si_toca(p_persona, motor.tarea_propia(p_persona, p_tarea), p_ahora);
    return;
  end if;$b$,
$a$  if p_punto_de_encaje then$a$,
$b$  if p_punto_de_encaje and t.estado = 'en_curso' then$b$);

select pg_temp.cambia('motor.terminar_tarea_de',
$a$  if t.estado = 'hecha' then
$a$,
$b$  if t.clave = 'cajas' then
    return motor.error('ESTADO_NO_VALIDO', 'Esta no se termina a mano: cuando no quedan cajas por hacer, sale lo siguiente.',
                       jsonb_build_object('tarea_activa', motor.tarea_activa_de(p_persona, p_ahora)));
  end if;
  if t.estado = 'hecha' then
$b$,
$a$set estado = 'pendiente' where tarea_id = t.id and estado = 'en_curso';$a$,
$b$set estado = 'pendiente', persona_id = null where tarea_id = t.id and estado = 'en_curso'
     and coalesce(persona_id, p_persona) = p_persona;  -- lo que tenga en proceso la otra persona, lo termina ella$b$);

-- La producción para el stock: el ayudante también la pide, y «He hecho menos» la recalcula al momento.
select pg_temp.cambia('motor.pedir_lista_stock',
$a$p_ahora timestamp with time zone)$a$,
$b$p_ahora timestamp with time zone, p_ya boolean DEFAULT false)$b$,
$a$  v_solicitud uuid;
begin$a$,
$b$  v_solicitud uuid;
  v_de uuid;
begin$b$,
$a$  if t.id is null or not motor.stock_almacen_activo() then return; end if;
$a$,
$b$  if t.id is null or not motor.stock_almacen_activo() then return; end if;
  select persona_id into v_de from public.jornadas where id = t.jornada_id;
$b$,
$a$  if v_pedida > p_ahora - interval '30 seconds' and$a$,
$b$  if not p_ya and v_pedida > p_ahora - interval '30 seconds' and$b$,
$a$  if t.estado = 'en_curso' and coalesce$a$,
$b$  if not p_ya and t.estado = 'en_curso' and coalesce$b$,
$a$  if v_calculada >= coalesce(v_movido, '-infinity') then return; end if;$a$,
$b$  -- T-0030: el ayudante «llega» cuando empieza el turno o viene de otra tarea suya o de otras cajas.
  if p_persona is distinct from v_de then
    select greatest((select max(greatest(o.iniciada_en, o.terminada_en)) from public.tareas o join public.jornadas j on j.id = o.jornada_id
                      where j.persona_id = p_persona and j.fecha = motor.fecha_local(p_ahora) and o.clave <> 'cajas'),
                    (select max(x.empezado_en) from public.turnos_tienda x join public.jornadas j on j.id = x.jornada_id
                      where j.persona_id = p_persona and j.fecha = motor.fecha_local(p_ahora)),
                    (select max(e.terminado_en) from public.tarea_elementos e join public.tareas o on o.id = e.tarea_id
                      where o.jornada_id = t.jornada_id and o.id <> t.id and e.persona_id = p_persona))
      into v_movido;
  end if;
  if not p_ya and v_calculada >= coalesce(v_movido, '-infinity') then return; end if;$b$,
$a$values (p_persona, 'lista_stock')$a$,
$b$values (v_de, 'lista_stock')$b$);

drop function motor.pedir_lista_stock(uuid, uuid, timestamptz);

-- El reparto corregido: lo ya apartado como hecho cuenta, y lo que alguien tiene en proceso no se quita.
select pg_temp.cambia('public.servidor_guardar_reparto',
$a$  v_previas jsonb := '[]';
begin$a$,
$b$  v_previas jsonb := '[]';
  v_producir jsonb;
begin$b$,
$a$  -- Producción: lo que falta. Se conservan las cajas ya hechas.
$a$,
$b$  -- T-0044: lo que ya se ha hecho de una referencia que no se terminó entera está en su línea aparte: falta eso menos.
  select coalesce(jsonb_agg(case when h.n > 0 then x || jsonb_build_object('faltan', greatest((x ->> 'faltan')::int - h.n, 0)) else x end
                            order by z.n), '[]') into v_producir
    from jsonb_array_elements(coalesce(p_produccion, '[]')) with ordinality z(x, n)
    cross join lateral (select coalesce(sum(e.cantidad_hecha), 0)::int as n from public.tarea_elementos e
                         where e.tarea_id = v_prod and e.tipo = 'referencia_produccion' and e.lote like 'hecho:' || p_tipo || ':%'
                           and e.producto = z.x ->> 'producto' and e.formato = coalesce(z.x ->> 'formato', '')) h;

  -- Producción: lo que falta. Se conservan las cajas ya hechas.
$b$,
$a$  from jsonb_array_elements(coalesce(p_produccion, '[]')) x
  where (x ->> 'faltan')::int > 0
  on conflict$a$,
$b$  from jsonb_array_elements(v_producir) x
  where (x ->> 'faltan')::int > 0
  on conflict$b$,
$a$and e.lote = p_tipo and e.cantidad_hecha = 0
     and not exists (select 1 from jsonb_array_elements(coalesce(p_produccion, '[]')) x$a$,
$b$and e.lote = p_tipo and e.cantidad_hecha = 0
     and not (e.estado = 'en_curso' and e.persona_id is not null)
     and not exists (select 1 from jsonb_array_elements(v_producir) x$b$,
$a$and e.lote = p_tipo and e.cantidad_hecha > 0
     and not exists (select 1 from jsonb_array_elements(coalesce(p_produccion, '[]')) x$a$,
$b$and e.lote = p_tipo and e.cantidad_hecha > 0
     and not exists (select 1 from jsonb_array_elements(v_producir) x$b$);

select pg_temp.cambia('motor.calcular_pedido',
$a$            where tarea_id = p_tarea and tipo = 'referencia_produccion'
            order by$a$,
$b$            where tarea_id = p_tarea and tipo = 'referencia_produccion' and lote not like 'hecho:%'
            order by$b$);

select pg_temp.cambia('motor.arrastrar',
$a$motivo, orden_sugerido, calculo, estado, terminado_en)
      select v_id,$a$,
$b$motivo, orden_sugerido, calculo, estado, terminado_en,
                                          persona_id, iniciado_en)
      select v_id,$b$,
$a$case when e.estado = 'hecho' then 'hecho' else 'pendiente' end, e.terminado_en
        from public.tarea_elementos e where e.tarea_id = t.id;$a$,
$b$case when e.estado = 'hecho' then 'hecho' else 'pendiente' end, e.terminado_en,
             case when e.estado = 'hecho' then e.persona_id end, case when e.estado = 'hecho' then e.iniciado_en end
        from public.tarea_elementos e where e.tarea_id = t.id;$b$);

select pg_temp.cambia('motor.mover_pedido_nacex',
$a$orden_sugerido, estado, terminado_en)$a$,
$b$orden_sugerido, estado, terminado_en, persona_id, iniciado_en)$b$,
$a$case when e.estado = 'hecho' then 'hecho' else 'pendiente' end, e.terminado_en
$a$,
$b$case when e.estado = 'hecho' then 'hecho' else 'pendiente' end, e.terminado_en,
         case when e.estado = 'hecho' then e.persona_id end, case when e.estado = 'hecho' then e.iniciado_en end
$b$);

-- La tarea como la reciben las pantallas: quién tiene o hizo cada referencia, y las cajas del ayudante.
select pg_temp.cambia('motor.tarea_json',
$a$  select jsonb_build_object(
    'id', t.id, 'clave', t.clave,$a$,
$b$  select jsonb_build_object(
    'id', t.id, 'clave', t.clave, 'cajas_de', (select r.clave from public.tareas r where r.id = t.cajas_de),
    'calculando', case when t.clave in ('cajas', 'cola_stock') then coalesce((
                    select r.clave = 'cola_stock' and motor.lista_stock_en_marcha(r.id, now())
                      from public.tareas r where r.id = coalesce(t.cajas_de, t.id)), false) else false end,$b$,
$a$               'cantidad', e.cantidad, 'cantidad_hecha', e.cantidad_hecha, 'motivo', e.motivo,$a$,
$b$               -- T-0030: al ayudante, en un pedido, solo las que hay que hacer (las del almacén las coge el responsable).
               'cantidad', case when t.cajas_de is not null and e.estado <> 'hecho' then motor.por_hacer(e) else e.cantidad end,
               'cantidad_hecha', e.cantidad_hecha,
               'motivo', case when t.cajas_de is not null and e.lote = 'pedido' then null else e.motivo end,$b$,
$a$               'orden_sugerido', e.orden_sugerido, 'estado', e.estado)
$a$,
$b$               'orden_sugerido', e.orden_sugerido, 'estado', e.estado)
             -- T-0030: quién la tiene en proceso o la hizo; «de_otro» no se puede coger.
             || case when e.tipo = 'referencia_produccion' then jsonb_build_object(
                       'por_hacer', motor.por_hacer(e), 'persona_id', e.persona_id, 'persona', pq.nombre,
                       'de_otro', e.estado <> 'pendiente' and coalesce(e.persona_id <> jt.persona_id, false),
                       'estado_texto', case when coalesce(e.persona_id <> jt.persona_id, false) then
                                              case e.estado when 'en_curso' then 'En proceso · ' || pq.nombre
                                                            when 'hecho' then 'Hecha · ' || pq.nombre end end)
                     else '{}'::jsonb end
$b$,
$a$      left join public.centros_trabajo pcd on pcd.id = pc.destino_id
      where e.tarea_id = t.id), '[]'::jsonb),$a$,
$b$      left join public.centros_trabajo pcd on pcd.id = pc.destino_id
      left join public.personas pq on pq.id = coalesce(e.persona_id, case when e.estado <> 'pendiente' and t.cajas_de is not null
                                                                          then (select jr.persona_id from public.tareas r join public.jornadas jr on jr.id = r.jornada_id where r.id = t.cajas_de) end)
      where e.tarea_id = coalesce(t.cajas_de, t.id)
        and (t.cajas_de is null or (e.tipo = 'referencia_produccion' and (e.estado <> 'pendiente' or motor.libre_para_ayudante(e))))), '[]'::jsonb),$b$,
$a$  from public.tareas t where t.id = p_tarea);$a$,
$b$  from public.tareas t join public.jornadas jt on jt.id = t.jornada_id where t.id = p_tarea);$b$);

-- El turno: no se cierra con una referencia en proceso sin contestar; al llegar el ayudante tarde, le vuelve lo suyo.
select pg_temp.cambia('motor.fin_turno_almacen_de',
$a$  v_cierre uuid;
begin$a$,
$b$  v_cierre uuid;
  v_ref uuid;
begin$b$,
$a$  v_ultimo := motor.ultimo_turno(v_jornada);

$a$,
$b$  v_ultimo := motor.ultimo_turno(v_jornada);

  -- T-0030: con una referencia en proceso, primero cuántas ha hecho.
  v_ref := motor.referencia_en_curso(p_persona, motor.fecha_local(p_ahora));
  if v_ref is not null and (select motor.por_hacer(e) from public.tarea_elementos e where e.id = v_ref) > 0 then
    return motor.error('CUANTAS_HECHAS', 'Antes de cerrar el turno, di cuántas has hecho de '
                                         || (select btrim(e.producto || ' ' || coalesce(e.formato, '')) from public.tarea_elementos e where e.id = v_ref) || '.',
                       jsonb_build_object('pregunta', motor.pregunta_hechas(v_ref, 'Vas a cerrar el turno.'),
                                          'tarea_activa', motor.tarea_activa_de(p_persona, p_ahora)));
  end if;

$b$);

select pg_temp.cambia('motor.cerrar_turno_almacen',
$a$begin
  update public.turnos_tienda$a$,
$b$begin
  -- T-0030: si se cierra solo con una referencia en proceso, queda libre y Administración recibe un aviso.
  perform motor.soltar_sin_contestar((select persona_id from public.jornadas where id = p_jornada), p_jornada, p_ahora);
  update public.turnos_tienda$b$);

select pg_temp.cambia('motor.empezar_turno_almacen_de',
$a$jsonb_build_object('turno', v_turno, 'a_las', p_ahora));
  end if;
$a$,
$b$jsonb_build_object('turno', v_turno, 'a_las', p_ahora));
  end if;
  -- T-0030: al empezar el ayudante, sus tareas dejan de estar en la jornada del responsable, salvo lo que ya haya
  -- empezado (si llega tarde, y también el primer día, si la jornada del responsable se generó antes de darle de alta).
  if motor.es_ayudante(p_persona) then
    if exists (select 1 from public.jornadas where id = v_jornada and relevado_en is not null) then
      update public.jornadas set relevado_en = null where id = v_jornada;
      perform motor.registrar('ayudante_llega', p_persona, v_jornada, null, jsonb_build_object('a_las', p_ahora));
    end if;
    for r in select j.id from public.jornadas j
              where j.fecha = motor.fecha_local(p_ahora) and j.persona_id = motor.operario_por_defecto() and j.id <> v_jornada
    loop
      perform motor.generar_tareas(r.id);
    end loop;
    perform motor.generar_tareas(v_jornada);
  end if;
$b$);

-- Lo que no son cajas va a la jornada del responsable, lo apunte quien lo apunte.
select pg_temp.cambia('motor.cambiar_quien_sale_de',
$a$case when v_rol = 'operario' then p_persona else motor.operario_por_defecto() end$a$,
$b$motor.operario_de(p_persona)$b$);

select pg_temp.cambia('motor.registrar_evento_de',
$a$case when v_rol = 'operario' then p_persona else motor.operario_por_defecto() end$a$,
$b$motor.operario_de(p_persona)$b$);

select pg_temp.cambia('public.servidor_preparar',
$a$case when v_rol = 'operario' then p_persona else motor.operario_por_defecto() end$a$,
$b$motor.operario_de(p_persona)$b$);

select pg_temp.cambia('motor.reparto_de_hoy_detalle_de',
$a$case when v_rol = 'operario' then p_persona else motor.operario_por_defecto() end$a$,
$b$motor.operario_de(p_persona)$b$);

select pg_temp.cambia('motor.crear_incidencia_de',
$a$  v_evento jsonb;
begin$a$,
$b$  v_evento jsonb;
  v_de_quien uuid;
begin$b$,
$a$    if v_tarea is null then
      insert into public.tareas$a$,
$b$    -- T-0030: las compras, los avisos de mercancía y las recogidas son del responsable, las apunte quien las apunte.
    v_de_quien := case when p_opcion in ('comprar', 'pedir_comprar', 'recogida_nacex', 'llega_mercancia', 'pedido_cliente')
                       then coalesce(motor.generar_jornada(motor.operario_de(p_persona), motor.fecha_local(p_ahora)), v_jornada)
                       else v_jornada end;
    if v_tarea is null then
      insert into public.tareas$b$,
$a$      values (v_jornada, 'incidencia:' || v_id,$a$,
$b$      values (v_de_quien, 'incidencia:' || v_id,$b$,
$a$'tarea_creada', p_persona, v_jornada, v_tarea,$a$,
$b$'tarea_creada', p_persona, v_de_quien, v_tarea,$b$);

select pg_temp.cambia('motor.ultimo_recuento',
$a$   where j.persona_id = p_operario and$a$,
$b$   -- T-0030: también el recuento del ayudante.
   where (j.persona_id = p_operario or motor.es_ayudante(j.persona_id)) and$b$);

-- El cierre de cada uno: las cajas que ha hecho él, con su tiempo.
-- Las líneas que cuentan en el cierre de una tarea: en «Producción de cajas», las que ha hecho el ayudante ese día; en las
-- del responsable, todas menos las cajas que ha hecho la otra persona.
create function motor.cajas_de_cierre(p_tarea uuid) returns setof uuid
language sql stable set search_path to '' as $$
  select e.id from public.tareas t join public.jornadas j on j.id = t.jornada_id join public.tarea_elementos e on e.tarea_id = t.id
   where t.id = p_tarea and (e.persona_id is null or e.persona_id = j.persona_id)
  union all
  select e.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
    join public.jornadas o on o.fecha = j.fecha and o.id <> j.id
    join public.tareas x on x.jornada_id = o.id
    join public.tarea_elementos e on e.tarea_id = x.id and e.persona_id = j.persona_id
   where t.id = p_tarea and t.clave = 'cajas';
$$;

select pg_temp.cambia('motor.empezado_cierre_json',
$a$jsonb_build_object('titulo', t.titulo,$a$,
$b$jsonb_build_object('titulo', case when t.clave = 'cajas' then 'Producción de cajas' else t.titulo end,$b$,
$a$                 where e.tarea_id = t.id and e.estado = 'hecho' and e.terminado_en > p_desde and e.terminado_en <= p_hasta), '[]'::jsonb),$a$,
$b$                 where e.id in (select motor.cajas_de_cierre(t.id)) and e.estado = 'hecho' and e.terminado_en > p_desde and e.terminado_en <= p_hasta), '[]'::jsonb),$b$,
$a$                         where e.tarea_id = t.id and e.estado = 'hecho' and e.terminado_en > p_desde and e.terminado_en <= p_hasta),$a$,
$b$                         where e.id in (select motor.cajas_de_cierre(t.id)) and e.estado = 'hecho' and e.terminado_en > p_desde and e.terminado_en <= p_hasta),$b$);

select pg_temp.cambia('motor.contenido_cierre',
$a$              or exists (select 1 from public.tarea_elementos e where e.tarea_id = t.id
$a$,
$b$              or exists (select 1 from public.tarea_elementos e where e.id in (select motor.cajas_de_cierre(t.id))
$b$);

-- El panel y el histórico: los dos operarios.
select pg_temp.cambia('motor.estado_actual_de',
$a$  with op as (select id, nombre from public.personas where id = motor.operario_por_defecto()),$a$,
$b$  with op as (select id, nombre from public.personas where id = motor.operario_por_defecto()),
  -- T-0030: los problemas y las incidencias, de todos los operarios del almacén.
  ops as (select p.id from public.personas p join public.centros_trabajo c on c.id = p.centro_id
           where p.activo and p.rol = 'operario' and c.tipo = 'almacen' union select id from op),$b$,
$a$p.persona_id = (select id from op)$a$,
$b$p.persona_id in (select id from ops)$b$,
$a$i.persona_id = (select id from op) and i.estado <> 'cerrada'
$a$,
$b$i.persona_id in (select id from ops) and i.estado <> 'cerrada'
$b$,
$a$    'problemas_abiertos', coalesce(($a$,
$b$    'operarios', motor.operarios_hoy_json(p_ahora),
    'avisos_operarios', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'asunto', r.datos ->> 'asunto', 'texto', r.datos ->> 'texto',
                                          'hora', motor.hora_texto((r.datos ->> 'a_las')::timestamptz)) order by r.id desc)
        from public.registro_eventos r
       where r.tipo = 'aviso_administracion' and motor.fecha_local((r.datos ->> 'a_las')::timestamptz) = motor.fecha_local(p_ahora)), '[]'::jsonb),
    'problemas_abiertos', coalesce(($b$);

select pg_temp.cambia('motor.historico_dia_de',
$a$                       order by c.turno = 'tarde', c.generado_en)
        from public.cierres c where c.jornada_id = j.id), '[]'::jsonb),$a$,
$b$                       || jsonb_build_object('operario', c.contenido ->> 'operario')
                       order by c.turno = 'tarde', c.generado_en)
        -- T-0030: también los del ayudante.
        from public.cierres c join public.jornadas o on o.id = c.jornada_id
       where o.fecha = p_fecha and (o.id = j.id or motor.es_ayudante(o.persona_id))), '[]'::jsonb),$b$);

select pg_temp.cambia('motor.mi_perfil_de',
$a$'nombre', p.nombre, 'rol', p.rol,$a$,
$b$'nombre', p.nombre, 'rol', p.rol, 'puesto', case when p.rol = 'operario' then p.puesto end,$b$);

select pg_temp.cambia('motor.alta_cuenta_autorizada',
$a$insert into public.personas (id, nombre, rol, centro_id, telefono)$a$,
$b$insert into public.personas (id, nombre, rol, centro_id, telefono, puesto)$b$,
$a$nullif(btrim(e ->> 'telefono'), ''));$a$,
$b$nullif(btrim(e ->> 'telefono'), ''),
          coalesce(e ->> 'puesto', 'responsable'));$b$);

select pg_temp.cambia('motor.operario_por_defecto',
$a$            p.nombre, p.id
$a$,
$b$            p.puesto = 'ayudante', p.nombre, p.id
$b$);

select pg_temp.cambia('public.servidor_correo_reclamar',
$a$  elsif p_tipo = 'tiendas_diario' then$a$,
$b$  elsif p_tipo = 'aviso_almacen' then
    -- T-0030: el ayudante no ha empezado, o una referencia se quedó sin apuntar.
    select * into r from public.registro_eventos where id = p_ref::bigint and tipo = 'aviso_administracion';
    if r.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese aviso no existe.');
    end if;
    v_texto := jsonb_build_object('asunto', r.datos ->> 'asunto', 'texto', r.datos ->> 'texto');
  elsif p_tipo = 'tiendas_diario' then$b$);

-- Permisos: por dentro, nadie; las de las pantallas, quien ha entrado.
revoke all on function motor.cajas_de_cierre(uuid), motor.pedir_lista_stock(uuid, uuid, timestamptz, boolean),
  motor.terminar_elemento_de(uuid, uuid, timestamptz, integer), motor.terminar_elemento_con_variedades_de(uuid, uuid, jsonb, timestamptz, integer),
  motor.api_terminar_elemento(uuid, integer), motor.api_terminar_elemento_con_variedades(uuid, jsonb, integer),
  public.terminar_elemento(uuid, integer), public.terminar_elemento_con_variedades(uuid, jsonb, integer)
  from public, anon, authenticated;
grant execute on function motor.api_terminar_elemento(uuid, integer), motor.api_terminar_elemento_con_variedades(uuid, jsonb, integer),
  public.terminar_elemento(uuid, integer), public.terminar_elemento_con_variedades(uuid, jsonb, integer) to authenticated;

select cron.schedule('vigilar_almacen', '*/5 * * * *', 'select motor.vigilar_almacen(now())');
