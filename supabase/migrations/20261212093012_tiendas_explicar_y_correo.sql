-- T-0019 · Tarea 47 · Tiendas: explicar lo no hecho y los retrasos, y correo diario a las 21:45 (parte A, base de datos)
-- (ESTADO_DEL_SISTEMA.md E2-8; decisión del propietario, 12/12/2026). Solo en pruebas: producción espera.
--   · La tablet es el registro válido de tareas y aperturas: cada tarea tiene su hora; empezar el turno tarde en la app es
--     un retraso que hay que justificar. En un turno no hay cambio de persona: si hay más de un inicio en el mismo turno,
--     vale el primero (para el retraso y para saber a quién se pregunta). Solo tiendas propias (sin cierre corto) y no
--     los días cerrados.
--   1. public.casos_tienda: un caso por fallo (no_hecha, a_medias, retraso, turno_no_abierto), sin duplicados (fecha,
--      tienda, turno, tipo y tarea), con la respuesta y la decisión del propietario (pendiente, justificado, asesoria).
--      Solo el servidor y Administración (como los demás datos de tienda).
--   2. motor.procesar_tiendas_diario (cron a las 19:45 y 20:45 UTC; solo hace algo a las 21:45 de Madrid): los casos del
--      día (motor.casos_tienda_de), cierra las «Explica…» que ya han pasado su hora (sus casos quedan sin respuesta) y
--      encola el correo del día (tipo tiendas_diario, ref = la fecha).
--   3. «Explica por qué están las siguientes tareas sin hacer.» (contenido explicar): sale al empezar su siguiente turno
--      quien tiene casos sin contestar (public.empezar_turno), se contesta cuando la Apertura de ese turno está hecha, solo
--      esa persona, todo a la vez (public.contestar_explicacion). Si no la contesta antes del fin de su turno más el margen,
--      vuelve a salir en su siguiente turno con lo que falte. No bloquea nada ni cuenta como fallo.
--   4. El correo diario a Administración (motor.correo_tiendas), por el mecanismo de siempre.
--   5. entregar_efectivo_de: el motivo de «Otra cantidad», con al menos 10 letras.
--
-- Deshacer: cron.unschedule('casos_tiendas_diario'), volver a crear motor.empezar_turno_tienda_de, motor.tarea_tienda_json,
-- motor.entregar_efectivo_de y public.servidor_correo_reclamar como estaban (20261102190536, 20261116093012,
-- 20261104223012 y 20261027120100). Los casos guardados se quedan.

-- ---------------------------------------------------------------------------
-- 1. Ajuste, tabla de casos y tipos nuevos
-- ---------------------------------------------------------------------------
insert into public.configuracion (clave, centro_id, valor) values ('minutos_retraso_tienda', null, '8')
on conflict (clave, centro_id) do nothing;

create table public.casos_tienda (
  id                uuid primary key default gen_random_uuid(),
  fecha             date not null,
  centro_id         uuid not null references public.centros_trabajo (id),
  jornada_id        uuid not null references public.jornadas (id),
  turno             text not null check (turno in ('manana', 'tarde')),
  tipo              text not null check (tipo in ('no_hecha', 'a_medias', 'retraso', 'turno_no_abierto')),
  tarea_id          uuid references public.tareas (id),
  tarea_titulo      text,
  puntos_faltan     text[],                       -- a_medias: los puntos que faltan
  minutos_retraso   integer,                      -- retraso
  empezo_en         timestamptz,                  -- retraso: el primer inicio del turno
  abre_en           timestamptz,                  -- retraso: la hora de apertura del horario
  tareas_sin_hacer  integer,                      -- turno_no_abierto
  persona_tienda_id uuid references public.personas_tienda (id),   -- nula en turno_no_abierto
  persona_nombre    text,
  respuesta         text,
  respondida_en     timestamptz,
  tarea_explica_id  uuid references public.tareas (id),            -- la última «Explica…» en la que se preguntó
  limite_respuesta  timestamptz,                                   -- hasta cuándo se podía contestar esa vez
  decision          text not null default 'pendiente' check (decision in ('pendiente', 'justificado', 'asesoria')),
  creado_en         timestamptz not null default now(),
  constraint casos_tienda_unico unique nulls not distinct (fecha, centro_id, turno, tipo, tarea_id)
);
create index casos_tienda_centro_id_idx on public.casos_tienda (centro_id);
create index casos_tienda_jornada_id_idx on public.casos_tienda (jornada_id);
create index casos_tienda_tarea_id_idx on public.casos_tienda (tarea_id);
create index casos_tienda_persona_tienda_id_idx on public.casos_tienda (persona_tienda_id);
create index casos_tienda_tarea_explica_id_idx on public.casos_tienda (tarea_explica_id);
revoke all on public.casos_tienda from anon, authenticated;
grant select on public.casos_tienda to authenticated;
alter table public.casos_tienda enable row level security;
create policy lectura on public.casos_tienda for select to authenticated using ((select motor.es_admin()));

alter table public.tareas drop constraint tareas_contenido_check;
alter table public.tareas add constraint tareas_contenido_check
  check (contenido in ('simple', 'produccion_reparto', 'bolsas', 'stock_35', 'recuento', 'puntos', 'video', 'reposicion',
                       'muestras', 'atascados', 'explicar'));

alter table motor.correos drop constraint correos_tipo_check;
alter table motor.correos add constraint correos_tipo_check
  check (tipo in ('cierre', 'retraso', 'incidencia', 'tiendas_diario'));

-- ---------------------------------------------------------------------------
-- 2. Ayudas de texto
-- ---------------------------------------------------------------------------
-- Cuántas letras tiene un texto (sin espacios, números ni signos).
create or replace function motor.letras(p_texto text)
returns integer language sql immutable set search_path = '' as $$
  select length(regexp_replace(coalesce(p_texto, ''), '[^A-Za-zÀ-ÖØ-öø-ÿ]', '', 'g'))
$$;

create or replace function motor.dia_corto(p_fecha date)
returns text language sql immutable set search_path = '' as $$
  select (array['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'])[extract(isodow from p_fecha)::int]
$$;

-- Una línea de un caso: «jue 10/12 · mañana · Retraso al abrir: 23 min (empezó a las 11:23; abre a las 11:00)».
create or replace function motor.texto_caso(c public.casos_tienda)
returns text language sql stable set search_path = '' as $$
  select motor.dia_corto(c.fecha) || ' ' || to_char(c.fecha, 'DD/MM') || ' · '
         || case c.turno when 'manana' then 'mañana' else 'tarde' end || ' · '
         || case c.tipo
              when 'retraso' then 'Retraso al abrir: ' || c.minutos_retraso || ' min (empezó a las '
                                  || motor.hora_texto(c.empezo_en) || '; abre a las ' || motor.hora_texto(c.abre_en) || ')'
              when 'no_hecha' then 'No hecha: ' || c.tarea_titulo
              when 'a_medias' then 'A medias: ' || c.tarea_titulo || ' (falta: ' || array_to_string(c.puntos_faltan, '; ') || ')'
              else 'Turno sin abrir en la app (' || c.tareas_sin_hacer || case when c.tareas_sin_hacer = 1 then ' tarea'
                                                                               else ' tareas' end || ' sin hacer)' end
$$;

-- ---------------------------------------------------------------------------
-- 3. Los casos del día
-- ---------------------------------------------------------------------------
-- El turno de una tarea de tienda: el de motor.turno_de_tarea; si no lo tiene (Cierre del día, Recibe la bolsa,
-- reposición), por la hora en que sale (desde la apertura de la tarde, tarde).
create or replace function motor.turno_tarea_tienda(p_tarea uuid)
returns text language sql stable set search_path = '' as $$
  select coalesce(motor.turno_de_tarea(t.id),
                  case when t.disponible_desde >= motor.inicio_turno(j.persona_id, j.fecha, 'tarde') then 'tarde' else 'manana' end)
    from public.tareas t join public.jornadas j on j.id = t.jornada_id where t.id = p_tarea
$$;

-- Los casos de un día en las tiendas propias, con lo que ya ha pasado su límite. Repetirlo no duplica nada.
create or replace function motor.casos_tienda_de(p_fecha date, p_ahora timestamptz)
returns integer language plpgsql set search_path = '' as $$
declare
  j public.jornadas;
  h public.horarios;
  v_inicio public.turnos_tienda;
  v_t record;
  v_umbral integer := coalesce((select (valor #>> '{}')::int from public.configuracion
                                where clave = 'minutos_retraso_tienda' and centro_id is null), 8);
  v_min integer;
  v_n integer := 0;
begin
  for j in select jo.* from public.jornadas jo
             join public.personas p on p.id = jo.persona_id and p.rol = 'tienda'
             join public.centros_trabajo c on c.id = jo.centro_id and c.tipo = 'tienda'
            where jo.fecha = p_fecha and not motor.cierre_corto(jo.centro_id) and not motor.dia_cerrado(jo.centro_id, jo.fecha)
              and p_ahora >= motor.limite_tienda_en(jo.persona_id, jo.fecha)
  loop
    for h in select * from public.horarios
              where persona_id = j.persona_id and dia_semana = extract(isodow from j.fecha) order by hora_inicio
    loop
      -- El primer inicio del turno; los demás no cuentan.
      select * into v_inicio from public.turnos_tienda
       where jornada_id = j.id and turno = h.turno and persona_tienda_id is not null
       order by empezado_en, id limit 1;
      if v_inicio.id is null then
        insert into public.casos_tienda (fecha, centro_id, jornada_id, turno, tipo, tareas_sin_hacer)
        select j.fecha, j.centro_id, j.id, h.turno, 'turno_no_abierto', count(*)
          from public.tareas t
         where t.jornada_id = j.id and t.estado in ('pendiente', 'en_curso') and not t.retirada_por_condicion
           and t.contenido <> 'explicar' and motor.turno_tarea_tienda(t.id) = h.turno
        on conflict on constraint casos_tienda_unico do nothing;
      else
        v_min := floor(extract(epoch from v_inicio.empezado_en - motor.en_local(j.fecha, h.hora_inicio)) / 60);
        if v_min > v_umbral then
          insert into public.casos_tienda (fecha, centro_id, jornada_id, turno, tipo, minutos_retraso, empezo_en, abre_en,
                                           persona_tienda_id, persona_nombre)
          values (j.fecha, j.centro_id, j.id, h.turno, 'retraso', v_min, v_inicio.empezado_en,
                  motor.en_local(j.fecha, h.hora_inicio), v_inicio.persona_tienda_id, v_inicio.nombre)
          on conflict on constraint casos_tienda_unico do nothing;
        end if;
        for v_t in select tr.id, tr.titulo,
                        array(select e.producto from public.tarea_elementos e
                               where e.tarea_id = tr.id and e.tipo = 'punto' and e.estado <> 'hecho'
                               order by e.orden_sugerido, e.producto) as faltan,
                        exists (select 1 from public.tarea_elementos e
                                 where e.tarea_id = tr.id and e.tipo = 'punto' and e.estado = 'hecho') as alguno
                   from public.tareas tr
                  where tr.jornada_id = j.id and tr.estado in ('pendiente', 'en_curso') and not tr.retirada_por_condicion
                    and tr.contenido <> 'explicar' and motor.turno_tarea_tienda(tr.id) = h.turno
        loop
          insert into public.casos_tienda (fecha, centro_id, jornada_id, turno, tipo, tarea_id, tarea_titulo, puntos_faltan,
                                           persona_tienda_id, persona_nombre)
          values (j.fecha, j.centro_id, j.id, h.turno, case when v_t.alguno then 'a_medias' else 'no_hecha' end, v_t.id, v_t.titulo,
                  case when v_t.alguno then v_t.faltan end, v_inicio.persona_tienda_id, v_inicio.nombre)
          on conflict on constraint casos_tienda_unico do nothing;
        end loop;
      end if;
    end loop;
  end loop;
  select count(*) into v_n from public.casos_tienda where fecha = p_fecha;
  return v_n;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. «Explica por qué están las siguientes tareas sin hacer.»
-- ---------------------------------------------------------------------------
-- Si se puede contestar ya: pendiente, antes de su hora (fin del turno + margen) y con la Apertura de ese turno hecha.
create or replace function motor.explicar_abierta(p_tarea uuid, p_ahora timestamptz)
returns boolean language sql stable set search_path = '' as $$
  select t.estado = 'pendiente' and t.contenido = 'explicar' and p_ahora < coalesce(t.hora_limite, 'infinity'::timestamptz)
         and not exists (select 1 from public.tareas a
                          where a.jornada_id = t.jornada_id and a.clave = 'apertura_' || split_part(t.clave, ':', 3)
                            and a.estado in ('pendiente', 'en_curso'))
    from public.tareas t where t.id = p_tarea
$$;

-- Al empezar su turno, quien tiene casos sin contestar recibe la tarea con todos ellos. Las «Explica…» anteriores de
-- esa persona que siguieran pendientes se cierran (sus casos pasan a esta).
create or replace function motor.explicar_al_empezar(p_jornada uuid, p_persona_tienda uuid, p_turno text, p_ahora timestamptz)
returns uuid language plpgsql set search_path = '' as $$
declare
  j public.jornadas;
  a public.tareas;
  v_id uuid;
  v_limite timestamptz;
  v_clave text := 'explicar:' || p_persona_tienda || ':' || p_turno;
begin
  select * into j from public.jornadas where id = p_jornada;
  if p_turno is null or j.id is null or motor.cierre_corto(j.centro_id)
     or not exists (select 1 from public.casos_tienda c where c.persona_tienda_id = p_persona_tienda and c.respuesta is null) then
    return null;
  end if;
  select id into v_id from public.tareas where jornada_id = j.id and clave = v_clave;
  if v_id is not null then
    return v_id;   -- ya la tiene en este turno (vuelve a empezar el mismo turno)
  end if;
  v_limite := motor.hora_fin_turno(j.id, p_turno)
              + make_interval(mins => coalesce((select (k.valor #>> '{}')::int from public.configuracion k
                                                 where k.clave = 'margen_cierre_tienda' and k.centro_id is null), 0));
  select * into a from public.tareas where jornada_id = j.id and clave = 'apertura_' || p_turno;
  insert into public.tareas (jornada_id, clave, origen, titulo, contenido, obligatoria, disponible_desde, hora_limite, orden)
  values (j.id, v_clave, 'evento', 'Explica por qué están las siguientes tareas sin hacer.', 'explicar', false,
          coalesce(a.disponible_desde, p_ahora), v_limite, coalesce(a.orden, 0) + 1)
  returning id into v_id;
  -- Las anteriores que siguieran sin contestar se cierran: sus casos pasan a esta.
  update public.tareas set estado = 'cancelada', motivo_no_hecha = 'Sin respuesta: le vuelve a salir en su próximo turno'
   where clave like 'explicar:' || p_persona_tienda || ':%' and estado = 'pendiente' and id <> v_id;
  update public.casos_tienda set tarea_explica_id = v_id, limite_respuesta = v_limite
   where persona_tienda_id = p_persona_tienda and respuesta is null;
  perform motor.registrar('tarea_creada', null, j.id, v_id, jsonb_build_object('clave', v_clave, 'origen', 'evento'));
  return v_id;
end;
$$;

-- Contestar todas las líneas a la vez. respuestas: [{ caso_id, texto }].
create or replace function motor.contestar_explicacion_de(p_persona uuid, p_id_cliente uuid, p_tarea uuid, p_respuestas jsonb,
                                                          p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  t public.tareas;
  tt public.turnos_tienda;
  c public.casos_tienda;
  pt public.personas_tienda;
  x jsonb;
  v_texto text;
  v_respuestas jsonb := '{}';
begin
  select tr.* into t from public.tareas tr join public.jornadas j on j.id = tr.jornada_id
   where tr.id = p_tarea and j.persona_id = p_persona and tr.contenido = 'explicar';
  if t.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa tarea no existe.');
  end if;
  if p_id_cliente is not null and exists (select 1 from public.registro_eventos r
                                           where r.tarea_id = t.id and r.tipo = 'explicacion_contestada'
                                             and r.datos ->> 'id_cliente' = p_id_cliente::text) then
    return motor.tienda_hoy_de(p_persona, p_ahora);   -- repetición
  end if;
  if t.estado = 'cancelada' or (t.estado = 'pendiente' and p_ahora >= coalesce(t.hora_limite, 'infinity'::timestamptz)) then
    return motor.error('ESTADO_NO_VALIDO', 'Ya ha pasado la hora: te vuelve a salir en tu próximo turno.',
                       jsonb_build_object('estado', 'sin_respuesta'));
  end if;
  if t.estado <> 'pendiente' then
    return motor.error('ESTADO_NO_VALIDO', 'Esta tarea ya está cerrada.', jsonb_build_object('estado', t.estado));
  end if;
  if not motor.explicar_abierta(t.id, p_ahora) then
    return motor.error('TODAVIA_NO', 'Primero, la apertura del turno.');
  end if;
  select * into pt from public.personas_tienda where id = split_part(t.clave, ':', 2)::uuid;
  tt := motor.en_turno_tienda(t.jornada_id);
  if tt.id is null then
    return motor.error('SIN_PERSONA', 'Elige primero quién está en la tienda.');
  end if;
  if tt.persona_tienda_id is distinct from pt.id then
    return motor.error('OTRA_PERSONA', 'Esta tarea es de ' || pt.nombre || ': solo puede contestarla esa persona, en su turno.',
                       jsonb_build_object('persona_tienda_id', pt.id, 'nombre', pt.nombre));
  end if;
  if jsonb_typeof(p_respuestas) is distinct from 'array' then
    return motor.error('DATOS_NO_VALIDOS', 'Contesta cada línea.');
  end if;
  for x in select y from jsonb_array_elements(p_respuestas) y loop
    if not exists (select 1 from public.casos_tienda k where k.id::text = x ->> 'caso_id' and k.tarea_explica_id = t.id) then
      return motor.error('DATOS_NO_VALIDOS', 'Esa línea no es de esta tarea.', jsonb_build_object('caso_id', x ->> 'caso_id'));
    end if;
    v_respuestas := v_respuestas || jsonb_build_object(x ->> 'caso_id',
                      btrim(regexp_replace(coalesce(x ->> 'texto', ''), '\s+', ' ', 'g')));
  end loop;
  for c in select * from public.casos_tienda k where k.tarea_explica_id = t.id
            order by k.fecha, k.turno, k.tipo <> 'retraso', k.creado_en, k.tarea_titulo loop
    v_texto := v_respuestas ->> c.id::text;
    if v_texto is null or v_texto = '' then
      return motor.error('DATOS_NO_VALIDOS', 'Falta la respuesta de «' || motor.texto_caso(c) || '».',
                         jsonb_build_object('caso_id', c.id));
    end if;
    if motor.letras(v_texto) < 10 then
      return motor.error('DATOS_NO_VALIDOS', 'La respuesta de «' || motor.texto_caso(c) || '» es muy corta: escribe al menos 10 letras.',
                         jsonb_build_object('caso_id', c.id));
    end if;
    if length(v_texto) > 200 then
      return motor.error('DATOS_NO_VALIDOS', 'La respuesta de «' || motor.texto_caso(c) || '» es demasiado larga: 200 caracteres como máximo.',
                         jsonb_build_object('caso_id', c.id));
    end if;
  end loop;
  update public.casos_tienda k set respuesta = v_respuestas ->> k.id::text, respondida_en = p_ahora
   where k.tarea_explica_id = t.id;
  perform motor.cerrar_tarea_tienda(p_persona, t.id, 'hecha', null, null, 'tarea_terminada', p_ahora);
  perform motor.registrar('explicacion_contestada', p_persona, t.jornada_id, t.id,
                          jsonb_build_object('id_cliente', p_id_cliente, 'persona_tienda', pt.id,
                                             'casos', (select count(*) from public.casos_tienda k where k.tarea_explica_id = t.id),
                                             'a_las', p_ahora));
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;

create or replace function motor.api_contestar_explicacion(p_id_cliente uuid, p_tarea_id uuid, p_respuestas jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_error jsonb := motor.persona_actual('tienda');
begin
  if v_error is not null then return v_error; end if;
  return motor.contestar_explicacion_de(auth.uid(), p_id_cliente, p_tarea_id, p_respuestas, now());
end; $$;

create or replace function public.contestar_explicacion(id_cliente uuid, tarea_id uuid, respuestas jsonb)
returns jsonb language sql set search_path = '' as $$ select motor.api_contestar_explicacion(id_cliente, tarea_id, respuestas) $$;

-- ---------------------------------------------------------------------------
-- 5. El correo diario a Administración
-- ---------------------------------------------------------------------------
create or replace function motor.correo_tiendas(p_fecha date, p_ahora timestamptz)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  v_dia text := (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[extract(isodow from p_fecha)::int];
  v_lineas text[] := '{}';
  v_tienda record;
  v_n integer;
  v_m integer;
  v_texto text;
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
  v_texto := array_to_string(v_lineas, E'\n');
  return jsonb_build_object(
    'asunto', 'Tiendas · ' || v_dia || ' ' || to_char(p_fecha, 'DD/MM') || ' · ' || v_n || ' sin hacer o con retraso · '
              || v_m || ' sin respuesta',
    'texto', v_texto);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. El proceso de las 21:45 (cron a las 19:45 y 20:45 UTC; solo a las 21:xx de Madrid)
-- ---------------------------------------------------------------------------
create or replace function motor.procesar_tiendas_diario(p_ahora timestamptz default now())
returns integer language plpgsql set search_path = '' as $$
declare
  v_fecha date := motor.fecha_local(p_ahora);
  v_n integer;
  t record;
begin
  if extract(hour from (p_ahora at time zone 'Europe/Madrid')) <> 21 then
    return 0;
  end if;
  v_n := motor.casos_tienda_de(v_fecha, p_ahora);
  -- Las «Explica…» que han pasado su hora sin contestar se cierran: sus casos quedan sin respuesta y vuelven a salir en
  -- el siguiente turno de esa persona.
  for t in update public.tareas
              set estado = 'cancelada', motivo_no_hecha = 'Sin respuesta: le vuelve a salir en su próximo turno'
            where contenido = 'explicar' and estado = 'pendiente' and hora_limite <= p_ahora
           returning id, jornada_id
  loop
    perform motor.registrar('explicacion_sin_respuesta', null, t.jornada_id, t.id, jsonb_build_object('a_las', p_ahora));
  end loop;
  -- El correo del día, si hoy abren tiendas propias (también si todo está bien). Una sola vez.
  if exists (select 1 from public.jornadas jo
               join public.personas p on p.id = jo.persona_id and p.rol = 'tienda'
               join public.centros_trabajo c on c.id = jo.centro_id and c.tipo = 'tienda'
              where jo.fecha = v_fecha and not motor.cierre_corto(c.id) and not motor.dia_cerrado(c.id, v_fecha)) then
    perform motor.encolar_correo('tiendas_diario', v_fecha::text);
  end if;
  return v_n;
end;
$$;

select cron.schedule('casos_tiendas_diario', '45 19,20 * * *', $$select motor.procesar_tiendas_diario(now())$$);

-- ---------------------------------------------------------------------------
-- 7. Funciones que se rehacen
-- ---------------------------------------------------------------------------
create or replace function public.servidor_correo_reclamar(p_tipo text, p_ref text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_destino text := (select valor #>> '{}' from public.configuracion where clave = 'correo_administracion' and centro_id is null);
  v_remitente text := (select valor #>> '{}' from public.configuracion where clave = 'correo_remitente' and centro_id is null);
  m motor.correos;
  c public.cierres;
  r public.registro_eventos;
  i public.incidencias;
  v_texto jsonb;
begin
  if v_destino is null then
    return motor.error('SIN_DESTINO', 'Falta el correo de Administración en la configuración.');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('correo:' || p_tipo || ':' || p_ref, 0));
  select * into m from motor.correos where tipo = p_tipo and ref = p_ref for update;
  if m.id is null then
    return jsonb_build_object('enviar', false, 'motivo', 'no_encolado');
  end if;
  if m.estado <> 'pendiente' then
    return jsonb_build_object('enviar', false, 'motivo', 'ya_reclamado');
  end if;

  if p_tipo = 'cierre' then
    select * into c from public.cierres where id = p_ref::uuid;
    if c.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese cierre no existe.');
    end if;
    v_texto := motor.texto_cierre(c.contenido);
    update public.cierres set envio_reclamado_en = coalesce(envio_reclamado_en, now()) where id = c.id;
  elsif p_tipo = 'retraso' then
    select * into r from public.registro_eventos where id = p_ref::bigint and tipo = 'salida_retrasada';
    if r.id is null then
      return motor.error('NO_ENCONTRADO', 'Ese aviso no existe.');
    end if;
    v_texto := jsonb_build_object(
      'asunto', 'Salida retrasada a las ' || (r.datos ->> 'nueva_hora'),
      'texto', 'El operario ha retrasado la salida del reparto ' || (r.datos ->> 'minutos') || ' minutos.' || E'\n'
               || 'Nueva hora de salida: ' || (r.datos ->> 'nueva_hora') || '.' || E'\n'
               || 'Aviso enviado a las ' || motor.hora_texto((r.datos ->> 'a_las')::timestamptz) || '.');
  elsif p_tipo = 'incidencia' then
    select * into i from public.incidencias where id = p_ref::uuid;
    if i.id is null then
      return motor.error('NO_ENCONTRADO', 'Esa incidencia no existe.');
    end if;
    v_texto := jsonb_build_object(
      'asunto', 'Incidencia: ' || i.descripcion,
      'texto', motor.texto_opcion(i.opcion) || ' · Importancia: '
               || case i.importancia when 'ahora' then 'ahora' when 'hoy' then 'hoy' else 'cuando se pueda' end || E'\n'
               || i.descripcion || E'\n\n'
               || 'La ha abierto ' || coalesce((select nombre from public.personas where id = i.persona_id), 'el operario')
               || ' el ' || to_char(motor.fecha_local(i.iniciada_en), 'DD/MM') || ' a las ' || motor.hora_texto(i.iniciada_en)
               || ' para que la resuelva Administración.' || E'\n'
               || 'Queda «esperando a Administración» hasta que el operario la cierre.');
  elsif p_tipo = 'tiendas_diario' then
    -- T-0019 · Tarea 47: el correo diario de las tiendas propias (ref = la fecha).
    v_texto := motor.correo_tiendas(p_ref::date, now());
  else
    return motor.error('DATOS_NO_VALIDOS', 'Tipo de correo no válido.');
  end if;

  update motor.correos set estado = 'enviando', intentos = intentos + 1, asunto = v_texto ->> 'asunto',
         proximo_intento_en = null
   where id = m.id;
  perform motor.registrar('correo_reclamado', null, coalesce(c.jornada_id, r.jornada_id, i.jornada_id), null,
                          jsonb_build_object('tipo', p_tipo, 'ref', p_ref, 'intento', m.intentos + 1));
  return jsonb_build_object('enviar', true, 'destino', v_destino, 'remitente', v_remitente,
                            'asunto', v_texto ->> 'asunto', 'texto', v_texto ->> 'texto');
end;
$$;


create or replace function motor.empezar_turno_tienda_de(p_persona uuid, p_persona_tienda uuid, p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_jornada uuid := motor.generar_jornada(p_persona, motor.fecha_local(p_ahora));
  pt public.personas_tienda;
  tt public.turnos_tienda;
  v_turno text := motor.turno_tienda_ahora(p_persona, p_ahora);
begin
  if v_jornada is null then
    return motor.error('SIN_JORNADA', 'Hoy la tienda no abre.');
  end if;
  select * into pt from public.personas_tienda
   where id = p_persona_tienda and activo and centro_id = (select centro_id from public.personas where id = p_persona);
  if pt.id is null then
    return motor.error('NO_ENCONTRADO', 'Esa persona no está en la lista de la tienda.');
  end if;
  tt := motor.en_turno_tienda(v_jornada);
  if tt.id is null or tt.persona_tienda_id <> pt.id or tt.turno is distinct from v_turno then
    insert into public.turnos_tienda (jornada_id, turno, persona_tienda_id, nombre, empezado_en)
    values (v_jornada, v_turno, pt.id, pt.nombre, p_ahora);
    perform motor.registrar('turno_tienda_empezado', p_persona, v_jornada, null,
                            jsonb_build_object('persona_tienda', pt.id, 'nombre', pt.nombre, 'turno', v_turno, 'a_las', p_ahora));
  end if;
  perform motor.video_sabado(v_jornada, pt.id, p_ahora);
  -- T-0019 · Tarea 47: si tiene casos sin contestar, «Explica por qué están las siguientes tareas sin hacer.».
  perform motor.explicar_al_empezar(v_jornada, pt.id, v_turno, p_ahora);
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;


create or replace function motor.tarea_tienda_json(p_tarea uuid, p_ahora timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', t.id, 'clave', t.clave, 'titulo', t.titulo, 'porque', t.porque, 'tipo', t.contenido,
    'hora', motor.hora_texto(t.disponible_desde), 'desde', t.disponible_desde,
    'estado', t.estado,
    -- Tarea 40: se puede marcar hasta una hora después de cerrar (limite_tienda_en); pasado eso, no.
    'se_puede_marcar', case when t.contenido = 'explicar' then motor.explicar_abierta(t.id, p_ahora)  -- Tarea 47
                            else t.estado = 'pendiente' and t.disponible_desde <= p_ahora
                                 and p_ahora < coalesce(motor.limite_tienda_en(j.persona_id, j.fecha), 'infinity'::timestamptz) end,
    -- Pasado el margen del cierre, lo que no se ha hecho queda como no hecho (no pasa al día siguiente).
    -- Tarea 33: con la ayuda que usan también las marcas del panel y los cierres de caja (Tarea 40: con el margen).
    -- Tarea 47: «Explica…» no cuenta nunca como no hecha.
    'no_hecha', t.estado = 'pendiente' and t.contenido <> 'explicar' and p_ahora >= motor.limite_tienda_en(j.persona_id, j.fecha),
    'motivo', t.motivo_no_hecha,
    'terminada_en', t.terminada_en, 'hora_fin', motor.hora_texto(t.terminada_en),
    'hecha_por', case when t.estado in ('hecha', 'cancelada') then (
      select r.datos ->> 'hecha_por' from public.registro_eventos r
       where r.tarea_id = t.id and r.tipo in ('tarea_terminada', 'video_no_pudo') order by r.id desc limit 1) end,
    'puntos', coalesce((
      select jsonb_agg(jsonb_build_object('id', e.id, 'texto', e.producto, 'hecho', e.estado = 'hecho',
                                          'hecho_por', e.calculo ->> 'hecho_por', 'a_las', motor.hora_texto(e.terminado_en),
                                          -- Tarea 28: los puntos que piden algo más que un toque.
                                          'pide', case motor.punto_especial(e) when 'efectivo' then 'efectivo'
                                                                               when 'cierre_caja' then 'cierre_caja'
                                                                               -- Tarea 30b: Z y nº de ventas.
                                                                               when 'cierre_caja_corto' then 'cierre_caja_corto' end,
                                          'efectivo_esperado', case when motor.punto_especial(e) = 'efectivo'
                                                                    then (e.calculo ->> 'esperado')::numeric end,
                                          'datos', e.calculo -> 'datos')
                       order by e.orden_sugerido, e.producto)
        from public.tarea_elementos e where e.tarea_id = t.id and e.tipo = 'punto'), '[]'::jsonb),
    'video', (select jsonb_build_object('enlace', v.enlace, 'aprendido', v.aprendido, 'no_pudo', v.no_pudo)
                from public.videos_tienda v where v.tarea_id = t.id),
    -- Tarea 28: lo que trae la bolsa («Recibe la bolsa» y «Coloca y apunta la reposición»).
    'bolsa', case when t.clave in ('recibe_bolsa', 'reposicion') then motor.bolsa_tienda_json(j.centro_id, j.fecha) end,
    -- Tarea 28: lo que se ha pedido en «Revisa las muestras».
    'muestras', case when t.contenido = 'muestras' then coalesce((
      select jsonb_agg(jsonb_build_object('producto', p.producto, 'formato', p.formato, 'cantidad', p.cantidad,
                                          'estado', p.estado) order by p.creada_en, p.id)
        from public.peticiones_tienda p where p.tarea_id = t.id), '[]'::jsonb) end,
    -- Tarea 31: lo que se ha apuntado en «Revisa los productos atascados», con su estado.
    'atascados', case when t.contenido = 'atascados' then coalesce((
      select jsonb_agg(motor.atascado_json(a.id, 'tiene', p_ahora) order by a.creada_en, a.producto)
        from public.atascados a where a.tarea_id = t.id), '[]'::jsonb) end)
    -- T-0019 · Tarea 47: «Explica…», con para quién es y una línea por caso (el más antiguo primero).
    || case when t.contenido = 'explicar' then jsonb_build_object(
         'para', (select jsonb_build_object('persona_tienda_id', pt.id, 'nombre', pt.nombre)
                    from public.personas_tienda pt where pt.id = split_part(t.clave, ':', 2)::uuid),
         'lineas', coalesce((
           select jsonb_agg(jsonb_build_object('caso_id', c.id, 'texto', motor.texto_caso(c), 'respuesta', c.respuesta)
                            order by c.fecha, c.turno, c.tipo <> 'retraso', c.creado_en, c.tarea_titulo)
             from public.casos_tienda c where c.tarea_explica_id = t.id), '[]'::jsonb))
       else '{}'::jsonb end
  from public.tareas t join public.jornadas j on j.id = t.jornada_id
  where t.id = p_tarea;
$$;


create or replace function motor.entregar_efectivo_de(p_persona uuid, p_elemento uuid, p_cantidad numeric, p_motivo text,
                                                      p_ahora timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  e public.tarea_elementos;
  v_error jsonb;
  v_esperado numeric;
  v_cantidad numeric;
  v_motivo text := nullif(btrim(regexp_replace(coalesce(p_motivo, ''), '\s+', ' ', 'g')), '');
begin
  select el.* into e from public.tarea_elementos el
    join public.tareas tr on tr.id = el.tarea_id join public.jornadas j on j.id = tr.jornada_id
   where el.id = p_elemento and el.tipo = 'punto' and j.persona_id = p_persona;
  if e.id is null or motor.punto_especial(e) is distinct from 'efectivo' then
    return motor.error('NO_ENCONTRADO', 'Ese punto no existe.');
  end if;
  if e.estado = 'hecho' then
    return motor.tienda_hoy_de(p_persona, p_ahora);
  end if;
  v_error := motor.tarea_tienda_marcable(p_persona, e.tarea_id, 'puntos', p_ahora);
  if v_error is not null then
    return v_error;
  end if;
  v_esperado := (e.calculo ->> 'esperado')::numeric;
  v_cantidad := coalesce(p_cantidad, v_esperado);
  if v_cantidad is null then
    return motor.error('FALTAN_DATOS', 'Di cuánto efectivo entregas en la bolsa de ayer.', jsonb_build_object('pide', 'efectivo'));
  end if;
  if v_cantidad < 0 or v_cantidad >= 100000 or v_cantidad <> round(v_cantidad, 2) then
    return motor.error('DATOS_NO_VALIDOS', 'La cantidad de efectivo no es válida (en euros, con dos decimales como máximo).');
  end if;
  if v_esperado is not null and v_cantidad <> v_esperado and v_motivo is null then
    return motor.error('MOTIVO_OBLIGATORIO', 'Entregas otra cantidad que la '
                       || case when jsonb_array_length(coalesce(e.calculo -> 'dias', '[]')) > 1 then 'de los cierres'
                               else 'del cierre' end || ' (' || motor.euros(v_esperado)
                       || '): di por qué (por ejemplo, monedas para cambio).');
  end if;
  -- T-0019 · Tarea 47: el motivo de «Otra cantidad», con al menos 10 letras (sin contar espacios, números ni signos).
  if v_esperado is not null and v_cantidad <> v_esperado and motor.letras(v_motivo) < 10 then
    return motor.error('MOTIVO_OBLIGATORIO', 'El porqué tiene que tener al menos 10 letras (por ejemplo, monedas para cambio).');
  end if;
  if v_motivo is not null and length(v_motivo) > 200 then
    return motor.error('DATOS_NO_VALIDOS', 'El porqué, en una línea (200 letras como máximo).');
  end if;
  update public.bolsas_tienda
     set efectivo_entregado = v_cantidad, efectivo_motivo = v_motivo, efectivo_en = p_ahora
   where tarea_id = e.tarea_id;
  perform motor.hacer_punto(p_persona, e.id,
                            jsonb_build_object('entregado', v_cantidad, 'esperado', v_esperado, 'motivo', v_motivo), p_ahora);
  perform motor.registrar('efectivo_entregado', p_persona, (select jornada_id from public.tareas where id = e.tarea_id), e.tarea_id,
                          jsonb_build_object('entregado', v_cantidad, 'esperado', v_esperado, 'motivo', v_motivo, 'a_las', p_ahora));
  return motor.tienda_hoy_de(p_persona, p_ahora);
end;
$$;


revoke execute on all functions in schema motor from public;
grant execute on function motor.api_contestar_explicacion(uuid, uuid, jsonb) to authenticated;
revoke execute on function public.contestar_explicacion(uuid, uuid, jsonb) from public, anon;
grant execute on function public.contestar_explicacion(uuid, uuid, jsonb) to authenticated;
