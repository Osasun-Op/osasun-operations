-- T-0049 — Durango: los sábados solo abre por la mañana, 11:00–13:30 (propietario, 02/01/2027).
-- El sábado, al cerrar a las 13:30, es el cierre del día: «Recuento de cajas» y «Cierre del día», sin «Cierre de la mañana» ni
-- «Apertura de la tarde». Las horas salen del horario (la última del día), así que no hace falta cambiar ninguna función.
-- Solo datos de Durango. Deshacer: volver a poner {"dias":[6],"turno":"tarde","inicio":"17:00","fin":"19:30"} en su
-- horario_tienda, los días 1 a 6 en las dos plantillas y motor.aplicar_horario_tienda a su cuenta.
update public.configuracion k
   set valor = '[{"dias": [1, 2, 3, 4, 5, 6], "turno": "manana", "inicio": "11:00", "fin": "13:30"},
                 {"dias": [1, 2, 3, 4, 5], "turno": "tarde", "inicio": "17:00", "fin": "20:30"}]'
  from public.centros_trabajo c where c.id = k.centro_id and c.codigo = 'DURANGO' and k.clave = 'horario_tienda';

update public.plantillas_tarea p
   set dias_semana = array_remove(p.dias_semana, 6::smallint)
  from public.centros_trabajo c where c.id = p.centro_id and c.codigo = 'DURANGO' and p.codigo in ('cierre_manana', 'apertura_tarde');

-- El horario, también en la ficha de su cuenta.
do $$
begin
  perform motor.aplicar_horario_tienda(p.id)
    from public.personas p join public.centros_trabajo c on c.id = p.centro_id
   where p.rol = 'tienda' and c.codigo = 'DURANGO';
end $$;
