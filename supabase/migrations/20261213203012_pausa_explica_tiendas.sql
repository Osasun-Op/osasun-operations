-- T-0019 · Tarea 47 · Pausa de «Explica…» (decisión del propietario en la revisión del PR #54, 12/12/2026): si la
-- pantalla de tienda de «Explica…» no está el domingo 13/12 por la noche, se para solo la creación de las «Explica…».
-- Los casos y el correo diario de las 21:45 siguen igual. Solo en pruebas.
--   · Ajuste nuevo explica_tiendas_activa = false. motor.explicar_al_empezar no crea ninguna «Explica…» mientras sea false.
--   · Los casos sin contestar se quedan como están: saldrán en el siguiente turno de cada persona cuando se reactive.
--   · Reactivar: update public.configuracion set valor = 'true' where clave = 'explica_tiendas_activa' and centro_id is null;
--     (sin migración).
-- Deshacer: volver a crear motor.explicar_al_empezar como está en 20261212093012 y borrar el ajuste.

insert into public.configuracion (clave, centro_id, valor) values ('explica_tiendas_activa', null, 'false')
on conflict (clave, centro_id) do update set valor = excluded.valor;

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
  -- Pausa (revisión del PR #54): con explica_tiendas_activa = false no se crea ninguna.
  if coalesce((select (k.valor #>> '{}')::boolean from public.configuracion k
                where k.clave = 'explica_tiendas_activa' and k.centro_id is null), true) = false then
    return null;
  end if;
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

revoke execute on all functions in schema motor from public;
