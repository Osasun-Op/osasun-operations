-- T-0019 · Tarea 47 · Arreglo: la respuesta del envío del correo diario de tiendas (tiendas_diario).
-- El 12/12 a las 21:45, enviar_correo mandó el correo y, al apuntar el resultado, servidor_correo_respuesta falló:
-- para los tipos que no son cierre ni incidencia busca la jornada en registro_eventos con ref::bigint, y la ref de
-- tiendas_diario es la fecha («2026-12-12»). El error deshacía el cambio de estado: el correo se quedó en «enviando»
-- (no se reintenta, así que no se duplica). Ahora tiendas_diario no tiene jornada (es de todas las tiendas). Solo en pruebas.
-- Deshacer: volver a crear public.servidor_correo_respuesta como está en 20261027120100.

create or replace function public.servidor_correo_respuesta(p_tipo text, p_ref text, p_estado text, p_detalle text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  m motor.correos;
  v_max integer := coalesce((select (valor #>> '{}')::int from public.configuracion
                             where clave = 'correo_max_intentos' and centro_id is null), 3);
  v_min integer := coalesce((select (valor #>> '{}')::int from public.configuracion
                             where clave = 'correo_minutos_reintento' and centro_id is null), 5);
  v_nuevo text;
  v_jornada uuid;
begin
  if p_estado is null or p_estado not in ('enviado', 'rechazado', 'dudoso') then
    return motor.error('DATOS_NO_VALIDOS', 'Estado de envío no válido.');
  end if;
  select * into m from motor.correos where tipo = p_tipo and ref = p_ref for update;
  if m.id is null or m.estado <> 'enviando' then
    return jsonb_build_object('ok', false, 'motivo', 'no_estaba_enviando');
  end if;
  v_nuevo := case p_estado
               when 'enviado' then 'enviado'
               when 'dudoso' then 'dudoso'
               else case when m.intentos < v_max then 'reintentar' else 'fallido' end end;
  update motor.correos
     set estado = v_nuevo,
         enviado_en = case when v_nuevo = 'enviado' then now() end,
         ultimo_error = case when v_nuevo = 'enviado' then null else left(p_detalle, 500) end,
         proximo_intento_en = case when v_nuevo = 'reintentar' then now() + make_interval(mins => v_min) end
   where id = m.id;

  if p_tipo = 'cierre' then
    update public.cierres
       set enviado_en = case when v_nuevo = 'enviado' then now() end,
           canal = case when v_nuevo = 'enviado' then 'correo' end,
           error_envio = case when v_nuevo = 'enviado' then null else left(p_detalle, 500) end
     where id = p_ref::uuid
    returning jornada_id into v_jornada;
  elsif p_tipo = 'incidencia' then
    select jornada_id into v_jornada from public.incidencias where id = p_ref::uuid;
  elsif p_tipo = 'tiendas_diario' then
    v_jornada := null;   -- Tarea 47: la ref es la fecha; el correo es de todas las tiendas.
  else
    select jornada_id into v_jornada from public.registro_eventos where id = p_ref::bigint;
  end if;
  perform motor.registrar(case v_nuevo when 'enviado' then 'correo_enviado' when 'reintentar' then 'correo_rechazado'
                                       when 'dudoso' then 'correo_dudoso' else 'correo_fallido' end,
                          null, v_jornada, null,
                          jsonb_build_object('tipo', p_tipo, 'ref', p_ref, 'intento', m.intentos, 'detalle', left(p_detalle, 500)));
  return jsonb_build_object('ok', true, 'estado', v_nuevo);
end;
$$;
