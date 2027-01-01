-- T-0030 y T-0044 — Segundo operario en el almacén y «He hecho menos» (decisiones del propietario, 29/12/2026 a 1/1/2027).
--   · Puesto por persona: «responsable» (como hasta ahora) o «ayudante». Y en cada plantilla del almacén, para quién es.
--   · Las cajas, para los dos: las tareas con cajas siguen en la jornada del responsable, con una sola lista. El ayudante
--     tiene la suya, «Producción de cajas» (clave «cajas»), que enseña las cajas de la tarea que toque (tareas.cajas_de).
--     Cada referencia la coge una persona (tarea_elementos.persona_id) y queda quién la hizo y cuánto tardó.
--   · «He hecho menos»: terminar_elemento y terminar_elemento_con_variedades aceptan cuántas se han hecho. Lo hecho se
--     aparta en su propia línea (lote «hecho:…») y lo que falta sigue en la de siempre.
--   · Cuando algo corta una referencia a medias, tarea_activa trae la pregunta «¿Cuántas has hecho?».
--   · Si el ayudante no ha empezado a la media hora de su turno, lo suyo pasa al responsable y Administración recibe un aviso.
--   · anadir_tarea: el operario se pone una tarea.
--   · La producción para el stock pasa del 35 % al 50 % del consumo semanal.
-- Sin ayudante dado de alta, todo sigue como estaba. Va en dos partes: aquí, las columnas y las funciones nuevas; en
-- segundo_operario_cambios, lo que cambia en las que ya existían.
-- Deshacer: volver a crear las funciones que cambian como están en las migraciones anteriores, borrar las nuevas y el cron
-- vigilar_almacen, volver a poner tarea_elementos_una_en_curso por tarea, correos_tipo_check y stock_objetivo_pct en 35, y
-- quitar las columnas.

alter table public.personas add column puesto text not null default 'responsable' check (puesto in ('responsable', 'ayudante'));
alter table public.plantillas_tarea
  add column para text not null default 'responsable' check (para in ('responsable', 'ayudante', 'los_dos')),
  add column hora_ayudante time,
  add column limite_ayudante time;
alter table public.jornadas add column relevado_en timestamptz;
alter table public.tareas add column cajas_de uuid references public.tareas (id) on delete set null;
create index tareas_cajas_de_idx on public.tareas (cajas_de) where cajas_de is not null;
alter table public.tarea_elementos add column persona_id uuid references public.personas (id);
create index tarea_elementos_persona_id_idx on public.tarea_elementos (persona_id) where persona_id is not null;
drop index public.tarea_elementos_una_en_curso;
create unique index tarea_elementos_una_en_curso on public.tarea_elementos (tarea_id, persona_id) nulls not distinct
  where estado = 'en_curso' and tipo = 'referencia_produccion';
alter table motor.correos drop constraint correos_tipo_check;
alter table motor.correos add constraint correos_tipo_check
  check (tipo in ('cierre', 'retraso', 'incidencia', 'tiendas_diario', 'aviso_almacen'));

comment on column public.personas.puesto is 'Operarios del almacén: responsable (todo) o ayudante (las cajas y lo suyo). T-0030.';
comment on column public.plantillas_tarea.para is 'Almacén: para quién es. Lo del ayudante lo hace el responsable los días que el ayudante no está. T-0030.';
comment on column public.jornadas.relevado_en is 'El ayudante no había empezado a su hora: lo suyo pasó al responsable. Vacío si llega después. T-0030.';
comment on column public.tareas.cajas_de is 'La «Producción de cajas» del ayudante: la tarea del responsable cuyas cajas enseña ahora. T-0030.';
comment on column public.tarea_elementos.persona_id is 'Quién tiene en proceso la referencia o quién la hizo. Vacío en lo anterior a la T-0030 (el de la jornada).';

-- El +50 % desde el lunes 4/1/2027 (el almacén no abre hasta ese día).
update public.configuracion set valor = '50' where clave = 'stock_objetivo_pct' and centro_id is null;

-- El recuento de la mañana (12:15) y la limpieza de resinas, del ayudante; «Orden y limpieza», de los dos.
update public.plantillas_tarea p set para = 'ayudante', hora_ayudante = '12:15', limite_ayudante = '12:30'
  from public.centros_trabajo c where c.id = p.centro_id and c.tipo = 'almacen' and p.codigo = 'recuento_manana';
update public.plantillas_tarea p set para = 'ayudante', limite_ayudante = '12:30'
  from public.centros_trabajo c where c.id = p.centro_id and c.tipo = 'almacen' and p.codigo = 'limpieza_resinas';
update public.plantillas_tarea p set para = 'los_dos'
  from public.centros_trabajo c where c.id = p.centro_id and c.tipo = 'almacen' and p.codigo = 'cola_orden';

create function motor.es_ayudante(p_persona uuid) returns boolean
language sql stable set search_path to '' as $$
  select exists (select 1 from public.personas p where p.id = p_persona and p.activo and p.rol = 'operario' and p.puesto = 'ayudante');
$$;

-- De quién es lo que no son cajas: lo del reparto, los envíos y la mercancía va siempre a la jornada del responsable.
create function motor.operario_de(p_persona uuid) returns uuid
language sql stable set search_path to '' as $$
  select case when p.rol = 'operario' and p.puesto = 'responsable' then p.id else motor.operario_por_defecto() end
    from public.personas p where p.id = p_persona;
$$;

-- Las cajas de una jornada las hace su persona y, si es la del responsable, también el ayudante de ese almacén.
create function motor.puede_con_cajas(p_persona uuid, p_jornada uuid) returns boolean
language sql stable set search_path to '' as $$
  select exists (select 1 from public.jornadas j
                  where j.id = p_jornada
                    and (j.persona_id = p_persona
                         or (motor.es_ayudante(p_persona) and j.persona_id = motor.operario_por_defecto()
                             and j.centro_id = (select p.centro_id from public.personas p where p.id = p_persona))));
$$;

-- La tarea de la persona en la que cuenta esa tarea con cajas: la misma o, para el ayudante, su «Producción de cajas».
create function motor.tarea_propia(p_persona uuid, p_tarea uuid) returns uuid
language sql stable set search_path to '' as $$
  select case when j.persona_id = p_persona then t.id
              else (select w.id from public.jornadas s join public.tareas w on w.jornada_id = s.id and w.clave = 'cajas'
                     where s.persona_id = p_persona and s.fecha = j.fecha) end
    from public.tareas t join public.jornadas j on j.id = t.jornada_id where t.id = p_tarea;
$$;

-- Cuántas cajas quedan por hacer de una línea: en un pedido de cliente, solo las que hay que hacer (no las que se cogen).
create function motor.por_hacer(e public.tarea_elementos) returns integer
language sql immutable set search_path to '' as $$
  select greatest(case when e.lote = 'pedido' and e.calculo ? 'haz' then (e.calculo ->> 'haz')::int
                       else coalesce(e.cantidad, 0) - e.cantidad_hecha end, 0);
$$;

create function motor.libre_para_ayudante(e public.tarea_elementos) returns boolean
language sql immutable set search_path to '' as $$
  select e.tipo = 'referencia_produccion' and e.estado = 'pendiente' and motor.por_hacer(e) > 0
     and not (coalesce((e.calculo ->> 'sin_granel')::boolean, false) and not coalesce((e.calculo ->> 'resuelto')::boolean, false));
$$;

-- La lista de la producción para el stock está pedida y aún no ha llegado.
create function motor.lista_stock_en_marcha(p_tarea uuid, p_ahora timestamptz) returns boolean
language sql stable set search_path to '' as $$
  select coalesce(max((r.datos ->> 'a_las')::timestamptz) filter (where r.tipo = 'lista_stock_pedida'), '-infinity')
         > greatest(p_ahora - interval '30 seconds',
                    coalesce(max(coalesce((r.datos ->> 'a_las')::timestamptz, r.ocurrido_en)) filter (where r.tipo = 'stock_calculado'), '-infinity'))
    from public.registro_eventos r where r.tarea_id = p_tarea and r.tipo in ('lista_stock_pedida', 'stock_calculado');
$$;

-- La referencia que una persona tiene en proceso hoy.
create function motor.referencia_en_curso(p_persona uuid, p_fecha date) returns uuid
language sql stable set search_path to '' as $$
  select e.id
    from public.tarea_elementos e
    join public.tareas t on t.id = e.tarea_id
    join public.jornadas j on j.id = t.jornada_id
   where j.fecha = p_fecha and e.tipo = 'referencia_produccion' and e.estado = 'en_curso'
     and coalesce(e.persona_id, j.persona_id) = p_persona
   order by e.iniciado_en desc nulls last, e.id limit 1;
$$;

-- A una tarea con cajas solo le quedan las que tiene en proceso la otra persona: no hay nada que hacer en ella.
create function motor.espera_a_otro(p_tarea uuid, p_ahora timestamptz) returns boolean
language sql stable set search_path to '' as $$
  select exists (select 1 from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id
                   join public.jornadas j on j.id = t.jornada_id
                  where e.tarea_id = p_tarea and e.tipo = 'referencia_produccion' and e.estado = 'en_curso' and e.persona_id <> j.persona_id)
     and not exists (select 1 from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id
                       join public.jornadas j on j.id = t.jornada_id
                      where e.tarea_id = p_tarea and e.estado <> 'hecho'
                        and not (e.tipo = 'referencia_produccion' and e.estado = 'en_curso' and coalesce(e.persona_id, j.persona_id) <> j.persona_id))
     and not motor.lista_stock_en_marcha(p_tarea, p_ahora);
$$;

-- De qué tarea del responsable son las cajas que le tocan al ayudante: la que tenga empezada; si no, primero la producción
-- del reparto y después el orden de siempre. Vale lo de todo el día (un envío o un pedido de la tarde se adelanta).
create function motor.tarea_de_cajas(p_persona uuid, p_jornada uuid, p_ahora timestamptz) returns uuid
language sql stable set search_path to '' as $$
  select t.id
    from public.tareas t
    cross join lateral (select exists (select 1 from public.tarea_elementos e
                                        where e.tarea_id = t.id and e.tipo = 'referencia_produccion' and e.estado = 'en_curso'
                                          and e.persona_id = p_persona) as mia,
                               case when t.estado = 'pendiente' then motor.escalon(t)
                                    else motor.escalon(jsonb_populate_record(t, '{"estado": "pendiente"}')) end as escalon) x
   where t.jornada_id = p_jornada
     and (x.mia
          or (t.estado in ('pendiente', 'en_curso') and motor.fecha_local(t.disponible_desde) <= motor.fecha_local(p_ahora)
              and (exists (select 1 from public.tarea_elementos e where e.tarea_id = t.id and motor.libre_para_ayudante(e))
                   or (t.clave = 'cola_stock' and motor.lista_stock_en_marcha(t.id, p_ahora)))))
   order by x.mia desc, t.clave = 'produccion_reparto' desc, x.escalon,
            case t.prioridad_cola when 'A' then 1 when 'C' then 2 when 'D' then 3 end nulls first,
            t.hora_programada nulls last, t.hora_limite nulls last, t.obligatoria desc, t.orden, t.creada_en, t.id
   limit 1;
$$;

-- Pone al día qué cajas enseña la «Producción de cajas» del ayudante (en su turno).
create function motor.preparar_cajas(p_persona uuid, p_ahora timestamptz) returns uuid
language plpgsql set search_path to '' as $$
declare
  w public.tareas;
  r public.tareas;
  v_jornada uuid;
  v_de uuid;
  v_stock uuid;
  v_t uuid;
begin
  select t.* into w from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = p_persona and j.fecha = motor.fecha_local(p_ahora) and t.clave = 'cajas';
  if w.id is null then
    return null;
  end if;
  select id into v_jornada from public.jornadas
   where persona_id = motor.operario_por_defecto() and persona_id <> p_persona and fecha = motor.fecha_local(p_ahora);
  if v_jornada is not null and not motor.solo_obligatorio(w.jornada_id, p_ahora) then
    -- Pedidos de cliente: «coge / haz» (una sola vez, como cuando le sale al responsable).
    for v_t in
      select t.id from public.tareas t
       where t.jornada_id = v_jornada and t.estado in ('pendiente', 'en_curso')
         and motor.fecha_local(t.disponible_desde) <= motor.fecha_local(p_ahora)
         and exists (select 1 from public.pedidos_cliente p where p.tarea_id = t.id)
         and exists (select 1 from public.tarea_elementos e where e.tarea_id = t.id and e.estado = 'pendiente')
         and not exists (select 1 from public.tarea_elementos e where e.tarea_id = t.id and e.calculo ? 'calculado_en')
       order by t.creada_en
    loop
      perform motor.calcular_pedido(v_t, p_ahora);
    end loop;
    v_de := motor.tarea_de_cajas(p_persona, v_jornada, p_ahora);
    select id into v_stock from public.tareas where jornada_id = v_jornada and clave = 'cola_stock' and estado in ('pendiente', 'en_curso');
    if v_stock is not null and (v_de is null or v_de = v_stock) then
      perform motor.pedir_lista_stock(p_persona, v_stock, p_ahora);
      v_de := motor.tarea_de_cajas(p_persona, v_jornada, p_ahora);
    end if;
  end if;
  if v_de is distinct from w.cajas_de then
    select * into r from public.tareas where id = v_de;
    update public.tareas
       set cajas_de = v_de, titulo = coalesce(r.titulo, 'Producción de cajas'), porque = r.porque, hora_limite = r.hora_limite
     where id = w.id;
  end if;
  return v_de;
end;
$$;

-- Lo que entra por delante de la tarea en curso (escalones 2 a 4: un problema, una urgente o una con hora). Tarea 41: solo
-- si va delante en el orden de siempre (el escalón que tendría la tarea en curso estando pendiente). Así una urgente en
-- curso no cede ante una con hora (si no, elegir_tarea la vuelve a elegir: el bucle del 17/11); sí ante un problema.
create function motor.que_corta(p_tarea uuid, p_ahora timestamptz) returns uuid
language plpgsql stable set search_path to '' as $$
declare
  t public.tareas;
  v_pendiente public.tareas;
  v_otra uuid;
  v_escalon integer;
begin
  select * into t from public.tareas where id = p_tarea;
  if t.estado is distinct from 'en_curso' then
    return null;
  end if;
  v_otra := motor.elegir_tarea(t.jornada_id, p_ahora, p_tarea);
  select motor.escalon(o) into v_escalon from public.tareas o where o.id = v_otra;
  v_pendiente := t;
  v_pendiente.estado := 'pendiente';
  if v_escalon is null or v_escalon not in (2, 3, 4) or v_escalon >= motor.escalon(v_pendiente) then
    return null;
  end if;
  return v_otra;
end;
$$;

-- «¿Cuántas has hecho?»: antes de pasar a lo que corta. De 0 (ninguna) a las pedidas; se contesta con terminar_elemento.
create function motor.pregunta_hechas(p_elemento uuid, p_motivo text) returns jsonb
language sql stable set search_path to '' as $$
  select jsonb_build_object(
    'tipo', 'cuantas_hechas', 'elemento_id', e.id, 'producto', e.producto, 'formato', e.formato,
    'pedidas', motor.por_hacer(e),
    'texto', '¿Cuántas has hecho de ' || btrim(e.producto || ' ' || coalesce(e.formato, '')) || '?',
    'motivo', p_motivo)
  from public.tarea_elementos e where e.id = p_elemento;
$$;

-- «He hecho menos»: lo hecho se aparta en su línea (la misma referencia que se ha terminado, lote «hecho:…») y lo que falta
-- queda libre en una línea nueva con el lote de siempre.
create function motor.partir_elemento(p_elemento uuid, p_hechas integer) returns uuid
language plpgsql set search_path to '' as $$
declare
  e public.tarea_elementos;
  v_por integer;
  v_queda integer;
  v_pedido boolean;
  v_n integer;
  v_id uuid;
  v_calculo jsonb;
begin
  select * into e from public.tarea_elementos where id = p_elemento for update;
  v_por := motor.por_hacer(e);
  v_pedido := e.lote = 'pedido' and e.calculo ? 'haz';
  v_queda := v_por - p_hechas;
  select count(*) + 1 into v_n from public.tarea_elementos x
   where x.tarea_id = e.tarea_id and x.tipo = e.tipo and x.producto = e.producto and x.formato = e.formato
     and x.lote like 'hecho:' || e.lote || ':%';
  v_calculo := case when v_pedido then e.calculo || jsonb_build_object('haz', v_queda)
                    when e.calculo ? 'faltan' then e.calculo || jsonb_build_object('faltan', v_queda)
                    else e.calculo end;
  update public.tarea_elementos
     set lote = 'hecho:' || e.lote || ':' || v_n,
         cantidad = case when v_pedido then p_hechas else e.cantidad_hecha + p_hechas end,
         calculo = (e.calculo - array['sin_granel', 'decisiones', 'resuelto', 'calculado_en', 'coge', 'haz'])
                   || jsonb_build_object('pedidas', v_por),
         motivo = 'Pedía ' || v_por || ': hechas ' || p_hechas || '.'
   where id = e.id;
  insert into public.tarea_elementos (tarea_id, tipo, lote, producto, formato, categoria, destino_id, cantidad, motivo, orden_sugerido, calculo)
  values (e.tarea_id, e.tipo, e.lote, e.producto, e.formato, e.categoria, e.destino_id,
          case when v_pedido then e.cantidad - p_hechas else v_queda end,
          case when v_pedido then motor.texto_coge_haz((e.calculo ->> 'coge')::int, v_queda)
               else concat_ws(' ', (case when v_queda = 1 then 'Queda 1 de ' else 'Quedan ' || v_queda || ' de ' end) || v_por || '.',
                              e.calculo ->> 'aviso') end,
          e.orden_sugerido, v_calculo)
  returning id into v_id;
  return v_id;
end;
$$;

-- Un aviso del almacén para Administración: por correo y en estado_actual().avisos_operarios.
create function motor.avisar_administracion(p_persona uuid, p_jornada uuid, p_asunto text, p_texto text, p_ahora timestamptz) returns void
language plpgsql set search_path to '' as $$
declare
  v_id bigint;
begin
  insert into public.registro_eventos (tipo, persona_id, jornada_id, datos)
  values ('aviso_administracion', p_persona, p_jornada, jsonb_build_object('asunto', p_asunto, 'texto', p_texto, 'a_las', p_ahora))
  returning id into v_id;
  perform motor.encolar_correo('aviso_almacen', v_id::text);
end;
$$;

-- El turno se ha acabado sin decir cuántas: la referencia queda libre y Administración recibe un aviso.
create function motor.soltar_sin_contestar(p_persona uuid, p_jornada uuid, p_ahora timestamptz) returns integer
language plpgsql set search_path to '' as $$
declare
  e public.tarea_elementos;
  v_nombre text := (select nombre from public.personas where id = p_persona);
  n integer := 0;
begin
  for e in
    select x.* from public.tarea_elementos x join public.tareas t on t.id = x.tarea_id join public.jornadas j on j.id = t.jornada_id
     where j.fecha = (select fecha from public.jornadas where id = p_jornada)
       and x.tipo = 'referencia_produccion' and x.estado = 'en_curso' and coalesce(x.persona_id, j.persona_id) = p_persona
     for update of x
  loop
    update public.tarea_elementos set estado = 'pendiente', persona_id = null, iniciado_en = null where id = e.id;
    perform motor.registrar('elemento_sin_apuntar', p_persona, p_jornada, e.tarea_id,
                            jsonb_build_object('elemento', e.id, 'producto', e.producto, 'formato', e.formato, 'a_las', p_ahora));
    continue when motor.por_hacer(e) = 0;  -- un pedido que solo se coge del almacén: no había nada que hacer
    perform motor.avisar_administracion(p_persona, p_jornada,
      'Producción sin apuntar: ' || btrim(e.producto || ' ' || coalesce(e.formato, '')),
      coalesce(v_nombre, 'El operario') || ' ha acabado el turno con ' || btrim(e.producto || ' ' || coalesce(e.formato, ''))
        || ' en proceso (pedía ' || motor.por_hacer(e) || ') y no ha dicho cuántas cajas ha hecho.' || E'\n'
        || 'La referencia queda libre en la lista y en el stock no se ha apuntado nada. Si hizo alguna, apúntala a mano.', p_ahora);
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- ¿Le toca esta plantilla a esta jornada? Lo del ayudante lo hace él los días que trabaja; si no viene, el responsable.
create function motor.plantilla_le_toca(j public.jornadas, p public.plantillas_tarea) returns boolean
language plpgsql stable set search_path to '' as $$
begin
  if p.para = 'los_dos' then
    return true;
  end if;
  if motor.es_ayudante(j.persona_id) then
    -- No le vuelve lo que el responsable ya ha empezado.
    return p.para = 'ayudante' and j.relevado_en is null
       and not exists (select 1 from public.tareas t join public.jornadas o on o.id = t.jornada_id
                        where o.fecha = j.fecha and o.persona_id = motor.operario_por_defecto() and t.clave = p.codigo
                          and not t.retirada_por_condicion and (t.iniciada_en is not null or t.estado in ('en_curso', 'hecha', 'bloqueada')));
  end if;
  if p.para = 'responsable' then
    return true;
  end if;
  return exists (select 1 from public.tareas t
                  where t.jornada_id = j.id and t.clave = p.codigo and not t.retirada_por_condicion
                    and (t.iniciada_en is not null or t.estado in ('en_curso', 'hecha', 'bloqueada')))
      or not exists (select 1 from public.personas a
                      where a.centro_id = j.centro_id and a.id <> j.persona_id and motor.es_ayudante(a.id)
                        and exists (select 1 from public.horarios h
                                     where h.persona_id = a.id and h.dia_semana = extract(isodow from j.fecha))
                        and not exists (select 1 from public.jornadas s
                                         where s.persona_id = a.id and s.fecha = j.fecha and s.relevado_en is not null));
end;
$$;

-- Cada 5 minutos (cron vigilar_almacen): el ayudante que no ha empezado a la media hora de su turno (9:30) y las
-- referencias que se quedaron en proceso al acabar el turno (15 minutos después de la hora de salida).
create function motor.vigilar_almacen(p_ahora timestamptz) returns integer
language plpgsql set search_path to '' as $$
declare
  v_fecha date := motor.fecha_local(p_ahora);
  v_resp uuid := motor.operario_por_defecto();
  v_jr uuid;
  v_ja uuid;
  a record;
  r record;
  v_suyas text;
  n integer := 0;
begin
  for a in
    select p.id, p.nombre, h.ini, h.fin
      from public.personas p
      join lateral (select motor.en_local(v_fecha, min(x.hora_inicio)) as ini, motor.en_local(v_fecha, max(x.hora_fin)) as fin
                      from public.horarios x where x.persona_id = p.id and x.dia_semana = extract(isodow from v_fecha)) h on true
     where motor.es_ayudante(p.id) and not motor.dia_cerrado(p.centro_id, v_fecha)
       and p_ahora >= h.ini + interval '30 minutes' and p_ahora < h.fin
     order by p.nombre
  loop
    v_jr := motor.generar_jornada(v_resp, v_fecha);
    v_ja := motor.generar_jornada(a.id, v_fecha);
    if v_ja is null or exists (select 1 from public.turnos_tienda o where o.jornada_id = v_ja)
       or exists (select 1 from public.jornadas j where j.id = v_ja and j.relevado_en is not null) then
      continue;
    end if;
    select string_agg('«' || t.titulo || '»', ' y ' order by t.orden, t.creada_en) into v_suyas
      from public.tareas t join public.plantillas_tarea p on p.id = t.plantilla_id
     where t.jornada_id = v_ja and p.para = 'ayudante' and t.estado = 'pendiente';
    update public.jornadas set relevado_en = p_ahora where id = v_ja;
    perform motor.generar_tareas(v_ja);
    if v_jr is not null then
      perform motor.generar_tareas(v_jr);
    end if;
    perform motor.registrar('ayudante_sin_empezar', a.id, v_ja, null, jsonb_build_object('a_las', p_ahora));
    perform motor.avisar_administracion(a.id, v_ja, a.nombre || ' no ha empezado el turno',
      'A las ' || motor.hora_texto(p_ahora) || ' ' || a.nombre || ' no ha empezado el turno (entra a las ' || motor.hora_texto(a.ini) || ').'
      || coalesce(E'\n' || case when v_jr is null then 'No hay nadie más en el almacén hoy: queda sin hacer '
                                else 'Pasa a ' || (select nombre from public.personas where id = v_resp) || ': ' end || v_suyas || '.', '')
      || E'\n' || 'Si llega después, le vuelve lo que no esté empezado.', p_ahora);
    n := n + 1;
  end loop;

  for r in
    select distinct coalesce(e.persona_id, j.persona_id) as persona, s.id as jornada
      from public.tarea_elementos e
      join public.tareas t on t.id = e.tarea_id
      join public.jornadas j on j.id = t.jornada_id
      join public.jornadas s on s.fecha = j.fecha and s.persona_id = coalesce(e.persona_id, j.persona_id)
     where j.fecha = v_fecha and e.tipo = 'referencia_produccion' and e.estado = 'en_curso'
  loop
    if not motor.en_turno(r.jornada, p_ahora)
       or p_ahora >= motor.hora_fin_turno(r.jornada, (motor.turno_abierto(r.jornada)).turno) + interval '15 minutes' then
      n := n + motor.soltar_sin_contestar(r.persona, r.jornada, p_ahora);
    end if;
  end loop;
  return n;
end;
$$;

-- «Añadir tarea»: el operario se pone una tarea en su jornada. Ahora mismo: como las urgentes. Hoy: obligatoria del día.
-- Cuando se pueda: cola de tiempo libre (lo mismo que crear_incidencia).
create function motor.anadir_tarea_de(p_persona uuid, p_id_cliente uuid, p_titulo text, p_cuando text, p_ahora timestamptz) returns jsonb
language plpgsql set search_path to '' as $$
declare
  v_titulo text := nullif(btrim(regexp_replace(coalesce(p_titulo, ''), '\s+', ' ', 'g')), '');
  v_jornada uuid;
  v_id uuid;
begin
  if p_id_cliente is null then
    return motor.error('DATOS_NO_VALIDOS', 'Falta el identificador de la petición.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('anadir_tarea:' || p_id_cliente, 0));
  select id into v_id from public.tareas where id_cliente = p_id_cliente and creada_por = p_persona;
  if v_id is null then
    if v_titulo is null then
      return motor.error('DATOS_NO_VALIDOS', 'Escribe qué hay que hacer.');
    end if;
    if length(v_titulo) > 200 then
      return motor.error('DATOS_NO_VALIDOS', 'Escríbelo más corto (200 letras como mucho).');
    end if;
    if p_cuando is null or p_cuando not in ('ahora', 'hoy', 'cuando_pueda') then
      return motor.error('DATOS_NO_VALIDOS', 'Elige cuándo: ahora mismo, hoy o cuando se pueda.');
    end if;
    v_jornada := motor.generar_jornada(p_persona, motor.fecha_local(p_ahora));
    if v_jornada is null then
      return motor.error('SIN_JORNADA', 'Hoy no tienes jornada.');
    end if;
    insert into public.tareas (jornada_id, clave, origen, titulo, disponible_desde, urgente, obligatoria, prioridad_cola,
                               no_terminada, orden, creada_por, id_cliente)
    values (v_jornada, 'propia:' || p_id_cliente, 'evento', v_titulo, p_ahora, p_cuando = 'ahora', p_cuando <> 'cuando_pueda',
            case when p_cuando = 'cuando_pueda' then 'C' end,
            case when p_cuando = 'cuando_pueda' then 'sigue_abierta' else 'arrastrar' end, 35, p_persona, p_id_cliente)
    returning id into v_id;
    perform motor.registrar('tarea_creada', p_persona, v_jornada, v_id,
                            jsonb_build_object('clave', 'propia:' || p_id_cliente, 'origen', 'evento', 'cuando', p_cuando, 'a_las', p_ahora));
  end if;
  return jsonb_build_object('tarea', motor.tarea_json(v_id), 'tarea_activa', motor.tarea_activa_de(p_persona, p_ahora));
end;
$$;

create function motor.api_anadir_tarea(p_id_cliente uuid, p_titulo text, p_cuando text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
  v_error jsonb := motor.persona_actual('operario');
begin
  if v_error is not null then return v_error; end if;
  return motor.anadir_tarea_de(auth.uid(), p_id_cliente, p_titulo, p_cuando, now());
end;
$$;
create function public.anadir_tarea(id_cliente uuid, titulo text, cuando text) returns jsonb
language sql set search_path to '' as $$ select motor.api_anadir_tarea(id_cliente, titulo, cuando) $$;

-- Al calcular la producción para el stock, lo que alguien tiene en proceso cuenta como hecho: sus cajas y su granel.
create function motor.con_lo_cogido(p_datos jsonb, p_ahora timestamptz) returns jsonb
language sql stable set search_path to '' as $$
  with cogido as (
    select coalesce(pr.nombre, ca.nombre) as producto, fo.nombre as formato, pr.nombre as del_producto, motor.por_hacer(e) as cajas,
           motor.por_hacer(e) * coalesce(motor.gramos_texto(fo.nombre), 0) as gramos
      from public.tarea_elementos e
      join public.tareas t on t.id = e.tarea_id and t.clave = 'cola_stock'
      join public.jornadas j on j.id = t.jornada_id and j.fecha = motor.fecha_local(p_ahora) and j.persona_id = motor.operario_por_defecto()
      cross join lateral motor.producto_hoja(e.producto, e.formato) x
      left join public.catalogo_productos pr on pr.id = x.producto_id
      left join public.catalogo_categorias ca on ca.id = x.categoria_id and x.producto_id is null
      join public.catalogo_formatos fo on fo.id = x.formato_id
     where e.tipo = 'referencia_produccion' and e.estado = 'en_curso')
  select case when not exists (select 1 from cogido) then p_datos else p_datos || jsonb_build_object(
    'productos', (select coalesce(jsonb_agg(
                    p.x || case when jsonb_typeof(p.x -> 'granel') = 'number'
                                then jsonb_build_object('granel', (p.x ->> 'granel')::numeric
                                       - coalesce((select sum(c.gramos) from cogido c where c.del_producto = p.x ->> 'nombre'), 0))
                                else '{}'::jsonb end order by p.n), '[]'::jsonb)
                    from jsonb_array_elements(p_datos -> 'productos') with ordinality p(x, n)),
    'conteo', (select coalesce(jsonb_agg(
                 l.x || case when jsonb_typeof(l.x -> 'contador') = 'number'
                             then jsonb_build_object('contador', (l.x ->> 'contador')::numeric + y.cajas,
                                                     'total', (l.x ->> 'total')::numeric + y.cajas)
                             else '{}'::jsonb end order by l.n), '[]'::jsonb)
                 from jsonb_array_elements(p_datos -> 'conteo') with ordinality l(x, n)
                 cross join lateral (select coalesce(sum(c.cajas), 0) as cajas from cogido c
                                      where c.producto = l.x ->> 'producto' and c.formato = l.x ->> 'formato') y)) end;
$$;

drop function public.servidor_stock_app(timestamptz);
create function public.servidor_stock_app(p_ahora timestamptz default now(), p_para_producir boolean default false) returns jsonb
language sql stable security definer set search_path to '' as $$
  select case when motor.stock_almacen_activo()
              then jsonb_build_object('activo', true)
                   || case when p_para_producir then motor.con_lo_cogido(motor.datos_hoja_app(p_ahora), p_ahora)
                           else motor.datos_hoja_app(p_ahora) end
              else jsonb_build_object('activo', false) end
$$;

-- Lo que han hecho hoy los operarios del almacén, para el panel (estado_actual().operarios).
create function motor.operarios_hoy_json(p_ahora timestamptz) returns jsonb
language sql stable set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'nombre', p.nombre, 'puesto', p.puesto,
           'trabaja_hoy', h.ini is not null and not motor.dia_cerrado(p.centro_id, motor.fecha_local(p_ahora)),
           'entra', motor.hora_texto(h.ini), 'sale', motor.hora_texto(h.fin),
           'sin_empezar_desde', motor.hora_texto(j.relevado_en),
           'turno', case when j.id is not null then motor.turno_json(j.id, p_ahora, null) end,
           'en_curso', (select motor.tarea_json(t.id) from public.tareas t where t.jornada_id = j.id and t.estado = 'en_curso'),
           'en_proceso', (select jsonb_build_object('producto', e.producto, 'formato', e.formato, 'cajas', motor.por_hacer(e),
                                                    'desde', motor.hora_texto(e.iniciado_en), 'para', t.titulo)
                            from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id
                           where e.id = motor.referencia_en_curso(p.id, motor.fecha_local(p_ahora))),
           'cajas_hechas', coalesce((
             select jsonb_agg(jsonb_build_object('producto', e.producto, 'formato', e.formato, 'cajas', e.cantidad_hecha,
                                                 'pedidas', coalesce((e.calculo ->> 'pedidas')::int, e.cantidad), 'para', t.titulo,
                                                 'inicio', motor.hora_texto(e.iniciado_en), 'fin', motor.hora_texto(e.terminado_en),
                                                 'minutos', round(extract(epoch from (e.terminado_en - e.iniciado_en)) / 60)::int)
                              order by e.terminado_en, e.id)
               from public.tarea_elementos e join public.tareas t on t.id = e.tarea_id join public.jornadas o on o.id = t.jornada_id
              where o.fecha = motor.fecha_local(p_ahora) and e.tipo = 'referencia_produccion' and e.estado = 'hecho'
                and e.cantidad_hecha > 0 and motor.fecha_local(e.terminado_en) = o.fecha
                and coalesce(e.persona_id, o.persona_id) = p.id), '[]'::jsonb),
           'tareas', coalesce((
             select jsonb_agg(jsonb_build_object('id', t.id, 'titulo', case when t.clave = 'cajas' then 'Producción de cajas' else t.titulo end,
                                                 'estado', t.estado, 'hora', motor.hora_texto(coalesce(t.hora_programada, t.hora_limite)),
                                                 'iniciada_en', t.iniciada_en, 'terminada_en', t.terminada_en, 'motivo', t.motivo_no_hecha)
                              order by coalesce(t.hora_programada, t.hora_limite) nulls last, t.orden, t.creada_en)
               from public.tareas t where t.jornada_id = j.id and not t.retirada_por_condicion and t.origen <> 'problema'), '[]'::jsonb))
         order by p.puesto = 'ayudante', p.nombre), '[]'::jsonb)
    from public.personas p
    join public.centros_trabajo c on c.id = p.centro_id and c.tipo = 'almacen'
    left join public.jornadas j on j.persona_id = p.id and j.fecha = motor.fecha_local(p_ahora)
    left join lateral (select motor.en_local(motor.fecha_local(p_ahora), min(x.hora_inicio)) as ini,
                              motor.en_local(motor.fecha_local(p_ahora), max(x.hora_fin)) as fin
                         from public.horarios x
                        where x.persona_id = p.id and x.dia_semana = extract(isodow from motor.fecha_local(p_ahora))) h on true
   where p.activo and p.rol = 'operario';
$$;

-- El ayudante ve (y recibe en directo) las cajas de la lista común: las referencias de hoy del responsable.
create function motor.tareas_de_cajas_comunes() returns setof uuid
language sql stable security definer set search_path to '' as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where motor.es_ayudante(auth.uid()) and j.fecha = motor.fecha_local(now())
     and motor.puede_con_cajas(auth.uid(), j.id);
$$;
create policy cajas_comunes on public.tarea_elementos for select to authenticated
  using (tipo = 'referencia_produccion' and tarea_id in (select motor.tareas_de_cajas_comunes()));

-- Permisos: por dentro, nadie; las de las pantallas, quien ha entrado; las del servidor, el servidor.
revoke all on function motor.es_ayudante(uuid), motor.operario_de(uuid), motor.puede_con_cajas(uuid, uuid), motor.tarea_propia(uuid, uuid),
  motor.por_hacer(public.tarea_elementos), motor.libre_para_ayudante(public.tarea_elementos), motor.lista_stock_en_marcha(uuid, timestamptz),
  motor.referencia_en_curso(uuid, date), motor.espera_a_otro(uuid, timestamptz), motor.tarea_de_cajas(uuid, uuid, timestamptz),
  motor.preparar_cajas(uuid, timestamptz), motor.que_corta(uuid, timestamptz), motor.pregunta_hechas(uuid, text),
  motor.partir_elemento(uuid, integer), motor.avisar_administracion(uuid, uuid, text, text, timestamptz),
  motor.soltar_sin_contestar(uuid, uuid, timestamptz), motor.plantilla_le_toca(public.jornadas, public.plantillas_tarea),
  motor.vigilar_almacen(timestamptz), motor.anadir_tarea_de(uuid, uuid, text, text, timestamptz), motor.con_lo_cogido(jsonb, timestamptz),
  motor.operarios_hoy_json(timestamptz), motor.api_anadir_tarea(uuid, text, text), motor.tareas_de_cajas_comunes(),
  public.anadir_tarea(uuid, text, text), public.servidor_stock_app(timestamptz, boolean)
  from public, anon, authenticated;
grant execute on function motor.api_anadir_tarea(uuid, text, text), motor.tareas_de_cajas_comunes(), public.anadir_tarea(uuid, text, text)
  to authenticated;
grant execute on function public.servidor_stock_app(timestamptz, boolean) to service_role;
