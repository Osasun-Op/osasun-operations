-- T-0030 — En el panel, los operarios del almacén son el responsable y el ayudante: una cuenta de pruebas no sale.
-- Deshacer: volver a dejar las dos condiciones como en segundo_operario y segundo_operario_cambios.
do $d$
declare
  v_def text := pg_get_functiondef('motor.operarios_hoy_json'::regproc);
  v_antes text := 'where p.activo and p.rol = ''operario'';';
begin
  if position(v_antes in v_def) = 0 then raise exception 'operarios_hoy_json ha cambiado'; end if;
  execute replace(v_def, v_antes, 'where p.id = motor.operario_por_defecto() or motor.es_ayudante(p.id);');

  v_def := pg_get_functiondef('motor.estado_actual_de'::regproc);
  v_antes := 'where p.activo and p.rol = ''operario'' and c.tipo = ''almacen'' union select id from op),';
  if position(v_antes in v_def) = 0 then raise exception 'estado_actual_de ha cambiado'; end if;
  execute replace(v_def, v_antes, 'where motor.es_ayudante(p.id) and c.tipo = ''almacen'' union select id from op),');
end;
$d$;
