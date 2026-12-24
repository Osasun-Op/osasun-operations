-- Prueba 61 · Correo de cierre del almacén con inicio, fin y minutos de cada tarea, y lo empezado sin terminar
-- (T-0028; propietario, 24/12/2026). Un turno de ejemplo del operario de pruebas, el miércoles 10/03/2027:
--   - por la mañana, dos tareas hechas de un tirón, una hecha con una pausa en medio (sus minutos son los trabajados,
--     no los de reloj), y la producción para el stock (tiempo libre) a medias, también con una pausa: sale por orden
--     en HECHO marcada «SIN TERMINAR» y en EMPEZADO SIN TERMINAR, con lo hecho referencia por referencia y lo que queda;
--   - el asunto sigue igual (cuenta solo lo terminado);
--   - por la tarde, la producción se termina: sale en HECHO con lo trabajado en la tarde y ya no en EMPEZADO;
--   - un cierre guardado antes (sin «empezado») se sigue escribiendo como siempre.
-- Tareas y referencias inventadas («Prueba61 …»). Transacción deshecha.
begin;

create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.a(p_hora text) returns timestamptz language sql as $$
  select motor.en_local('2027-03-10'::date, p_hora::time) $$;
create function pg_temp.op() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000001'::uuid $$;
create function pg_temp.tarea(p_titulo text) returns uuid language sql as $$
  select t.id from public.tareas t join public.jornadas j on j.id = t.jornada_id
   where j.persona_id = pg_temp.op() and j.fecha = '2027-03-10' and t.titulo = p_titulo $$;
create function pg_temp.iniciar(p_titulo text, p_hora text) returns jsonb language sql as $$
  select motor.iniciar_tarea_de(pg_temp.op(), pg_temp.tarea(p_titulo), pg_temp.a(p_hora)) $$;
create function pg_temp.terminar(p_titulo text, p_hora text) returns jsonb language sql as $$
  select motor.terminar_tarea_de(pg_temp.op(), pg_temp.tarea(p_titulo), null, null, pg_temp.a(p_hora)) $$;
-- Lo mismo que hace motor.pausar_si_toca cuando entra otra tarea por delante.
create function pg_temp.pausar(p_titulo text, p_hora text, p_entra text) returns void language sql as $$
  update public.tareas set estado = 'pendiente' where id = pg_temp.tarea(p_titulo);
  select motor.registrar('tarea_pausada', pg_temp.op(), (select jornada_id from public.tareas where id = pg_temp.tarea(p_titulo)),
                         pg_temp.tarea(p_titulo), jsonb_build_object('a_las', pg_temp.a(p_hora), 'entra', pg_temp.tarea(p_entra)));
$$;
create function pg_temp.referencia(p_producto text, p_hechas int, p_desde text, p_hasta text) returns void language sql as $$
  update public.tarea_elementos e
     set cantidad_hecha = p_hechas, iniciado_en = coalesce(iniciado_en, pg_temp.a(p_desde)),
         estado = case when p_hechas = e.cantidad then 'hecho' else 'en_curso' end,
         terminado_en = case when p_hechas = e.cantidad then pg_temp.a(p_hasta) end
   where e.tarea_id = pg_temp.tarea('Prueba61 Producción para el stock') and e.producto = p_producto;
$$;
create function pg_temp.linea(p_texto text, p_linea text) returns boolean language sql as $$
  select position(E'\n' || p_linea || E'\n' in p_texto) > 0 $$;

-- Jornada del miércoles 10/03/2027 solo con las tareas de la prueba.
do $$
declare
  j uuid;
  p uuid;
begin
  insert into public.jornadas (persona_id, centro_id, fecha)
  values (pg_temp.op(), (select c.id from public.centros_trabajo c where c.codigo = 'ALMACEN'), '2027-03-10')
  returning id into j;
  insert into public.tareas (jornada_id, clave, origen, titulo, disponible_desde, obligatoria, orden, contenido)
  values (j, 'p61_a', 'administracion', 'Prueba61 Prepara el reparto', pg_temp.a('08:00'), true, 1, 'simple'),
         (j, 'p61_c', 'administracion', 'Prueba61 Producción del reparto', pg_temp.a('08:00'), true, 2, 'simple'),
         (j, 'p61_r', 'administracion', 'Prueba61 Recuento', pg_temp.a('08:00'), true, 3, 'simple'),
         (j, 'p61_d', 'administracion', 'Prueba61 Pedido de cliente', pg_temp.a('08:00'), true, 4, 'simple'),
         (j, 'p61_p', 'administracion', 'Prueba61 Producción para el stock', pg_temp.a('08:00'), false, 5, 'simple');
  p := pg_temp.tarea('Prueba61 Producción para el stock');
  insert into public.tarea_elementos (tarea_id, tipo, producto, formato, cantidad, cantidad_hecha, orden_sugerido, estado, calculo)
  values (p, 'referencia_produccion', 'Prueba61 Amnesia', '2g', 10, 0, 1, 'pendiente', '{}'),
         (p, 'referencia_produccion', 'Prueba61 Kush', '4g', 5, 0, 2, 'pendiente', '{}'),
         (p, 'referencia_produccion', 'Prueba61 Gelato', '10g', 6, 0, 3, 'pendiente', '{}');
end;
$$;

-- 1. La mañana
-- ---------------------------------------------------------------------------
do $$
declare
  v_c uuid;
  c jsonb;
  t text;
  x jsonb;
begin
  perform pg_temp.iniciar('Prueba61 Prepara el reparto', '08:35');
  perform pg_temp.terminar('Prueba61 Prepara el reparto', '08:50');
  perform pg_temp.iniciar('Prueba61 Producción del reparto', '08:50');
  perform pg_temp.pausar('Prueba61 Producción del reparto', '09:00', 'Prueba61 Recuento');
  perform pg_temp.iniciar('Prueba61 Recuento', '09:00');
  perform pg_temp.terminar('Prueba61 Recuento', '09:20');
  perform pg_temp.iniciar('Prueba61 Producción del reparto', '09:20');
  perform pg_temp.terminar('Prueba61 Producción del reparto', '10:00');
  -- La producción para el stock: una referencia hecha, otra a medias; se para para el pedido y sigue hasta el fin del turno.
  perform pg_temp.iniciar('Prueba61 Producción para el stock', '10:00');
  -- Amnesia se empieza a las 10:05; a las 11:00 entra el pedido de cliente (15 min) y Amnesia se acaba a las 11:30:
  -- 70 min trabajados en ella (85 de reloj), y los 15 del pedido, en el pedido.
  perform pg_temp.pausar('Prueba61 Producción para el stock', '11:00', 'Prueba61 Pedido de cliente');
  perform pg_temp.iniciar('Prueba61 Pedido de cliente', '11:00');
  perform pg_temp.terminar('Prueba61 Pedido de cliente', '11:15');
  perform pg_temp.iniciar('Prueba61 Producción para el stock', '11:15');
  perform pg_temp.referencia('Prueba61 Amnesia', 10, '10:05', '11:30');
  perform pg_temp.referencia('Prueba61 Kush', 2, '11:35', null);
  -- El caso del 23/12: se para a las 12:58 y se vuelve a poner en curso a las 13:00:21, ya pasada la hora; la pausa de
  -- fin de turno se guarda después pero con la hora de fin (13:00:00). Ese tramo dura 0 y no se arrastra a la tarde.
  perform pg_temp.pausar('Prueba61 Producción para el stock', '12:58', 'Prueba61 Pedido de cliente');
  perform pg_temp.iniciar('Prueba61 Producción para el stock', '13:00:21');

  -- El turno se cierra a las 13:05: lo no obligatorio en curso se pausa a la hora de fin (13:00), como siempre.
  v_c := motor.generar_cierre((select id from public.jornadas where persona_id = pg_temp.op() and fecha = '2027-03-10'),
                              'manana', pg_temp.a('13:05'));
  c := (select contenido from public.cierres where id = v_c);
  t := motor.texto_cierre(c) ->> 'texto';

  perform pg_temp.comprobar('Mañana: cada tarea hecha con inicio, fin y minutos, por orden de inicio',
    (select jsonb_agg(h ->> 'titulo' order by n) from jsonb_array_elements(c -> 'hecho') with ordinality a(h, n))
      = '["Prueba61 Prepara el reparto", "Prueba61 Producción del reparto", "Prueba61 Recuento", "Prueba61 Pedido de cliente"]'
    and c -> 'hecho' @> '[{"titulo": "Prueba61 Prepara el reparto", "inicio": "08:35", "fin": "08:50", "minutos": 15, "pausas": 0, "hora": "08:50"},
                          {"titulo": "Prueba61 Recuento", "inicio": "09:00", "fin": "09:20", "minutos": 20, "pausas": 0},
                          {"titulo": "Prueba61 Pedido de cliente", "inicio": "11:00", "fin": "11:15", "minutos": 15}]',
    (c -> 'hecho')::text);
  perform pg_temp.comprobar('La tarea parada por el recuento cuenta los minutos trabajados (50), no los de reloj (70), y dice la pausa',
    c -> 'hecho' @> '[{"titulo": "Prueba61 Producción del reparto", "inicio": "08:50", "fin": "10:00", "minutos": 50, "pausas": 1}]',
    (c -> 'hecho')::text);

  x := c -> 'empezado' -> 0;
  perform pg_temp.comprobar('La producción para el stock a medias sale en «empezado»: 10:00 – 13:00, 163 min trabajados, 2 pausas',
    jsonb_array_length(c -> 'empezado') = 1 and x ->> 'titulo' = 'Prueba61 Producción para el stock'
    and x ->> 'inicio' = '10:00' and x ->> 'fin' = '13:00' and (x ->> 'minutos')::int = 163 and (x ->> 'pausas')::int = 2
    and not (x ->> 'en_curso')::boolean
    and (select estado from public.tareas where id = pg_temp.tarea('Prueba61 Producción para el stock')) = 'pendiente', x::text);
  perform pg_temp.comprobar('… con lo hecho referencia por referencia (70 min trabajados en Amnesia, sin los 15 del pedido) y lo que queda',
    x -> 'hecho' = '[{"producto": "Prueba61 Amnesia", "formato": "2g", "cajas": 10, "inicio": "10:05", "fin": "11:30", "minutos": 70, "pausas": 1}]'
    and x -> 'pendiente' = '[{"producto": "Prueba61 Kush", "formato": "4g", "cajas": 3, "hechas": 2},
                             {"producto": "Prueba61 Gelato", "formato": "10g", "cajas": 6, "hechas": 0}]'
    and (x ->> 'cajas')::int = 10 and (x ->> 'referencias')::int = 3 and (x ->> 'referencias_hechas')::int = 1, x::text);

  perform pg_temp.comprobar('Texto: HECHO por orden de inicio, con «inicio – fin · N min» y lo empezado marcado',
    t like E'%\nHECHO\n'
            '- 08:35 – 08:50 · 15 min · Prueba61 Prepara el reparto\n'
            '- 08:50 – 10:00 · 50 min (1 pausa) · Prueba61 Producción del reparto\n'
            '- 09:00 – 09:20 · 20 min · Prueba61 Recuento\n'
            '- 10:00 – 13:00 · 163 min (2 pausas) · Prueba61 Producción para el stock · SIN TERMINAR (en este turno, 1 referencia y 10 cajas; van 1 de 3)\n'
            '- 11:00 – 11:15 · 15 min · Prueba61 Pedido de cliente\n'
            '\nEMPEZADO SIN TERMINAR\n%', t);
  perform pg_temp.comprobar('Texto: el apartado EMPEZADO SIN TERMINAR, referencia por referencia, antes de NO HECHO',
    t like E'%\nEMPEZADO SIN TERMINAR\n'
            '- Prueba61 Producción para el stock: 10:00 – 13:00 · 163 min (2 pausas)\n'
            '  Hecho en este turno:\n'
            '  · Prueba61 Amnesia 2g: 10 cajas · 10:05 – 11:30 · 70 min (1 pausa)\n'
            '  Queda pendiente:\n'
            '  · Prueba61 Kush 4g: 3 cajas (2 ya hechas)\n'
            '  · Prueba61 Gelato 10g: 6 cajas\n'
            '\nNO HECHO\n%', t);
  perform pg_temp.comprobar('El asunto, igual que siempre (cuenta solo lo terminado)',
    motor.texto_cierre(c) ->> 'asunto' = 'Cierre mañana · miércoles 10/03 · Hecho: 4 · Sin hacer: ' || jsonb_array_length(c -> 'no_hecho'),
    motor.texto_cierre(c) ->> 'asunto');

  -- Un cierre guardado antes de este cambio (sin «empezado») se escribe como siempre.
  t := motor.texto_cierre((c - 'empezado') || jsonb_build_object('hecho',
         (select jsonb_agg(h - 'inicio' - 'fin' - 'minutos' - 'pausas' - 'inicio_en' - 'en_curso') from jsonb_array_elements(c -> 'hecho') h))) ->> 'texto';
  perform pg_temp.comprobar('Un cierre antiguo se sigue escribiendo como antes («- 08:50 Título»), sin el apartado nuevo',
    pg_temp.linea(t, '- 08:50 Prueba61 Prepara el reparto') and pg_temp.linea(t, '- 10:00 Prueba61 Producción del reparto')
    and t not like '%EMPEZADO SIN TERMINAR%', t);
end;
$$;

-- 2. La tarde: se termina la producción para el stock
-- ---------------------------------------------------------------------------
do $$
declare
  v_c uuid;
  c jsonb;
  t text;
begin
  perform pg_temp.iniciar('Prueba61 Producción para el stock', '15:35');
  perform pg_temp.referencia('Prueba61 Kush', 5, '15:35', '15:50');
  perform pg_temp.referencia('Prueba61 Gelato', 6, '15:50', '16:10');
  perform pg_temp.terminar('Prueba61 Producción para el stock', '16:10');
  v_c := motor.generar_cierre((select id from public.jornadas where persona_id = pg_temp.op() and fecha = '2027-03-10'),
                              'tarde', pg_temp.a('18:35'));
  c := (select contenido from public.cierres where id = v_c);
  t := motor.texto_cierre(c) ->> 'texto';
  perform pg_temp.comprobar('Tarde: la producción terminada sale en HECHO con lo trabajado en la tarde (15:35 – 16:10 · 35 min)',
    c -> 'hecho' = '[]'::jsonb || jsonb_build_array(c -> 'hecho' -> 0)
    and c -> 'hecho' @> '[{"titulo": "Prueba61 Producción para el stock", "inicio": "15:35", "fin": "16:10", "minutos": 35, "pausas": 0}]'
    and c -> 'empezado' = '[]'::jsonb
    and pg_temp.linea(t, '- 15:35 – 16:10 · 35 min · Prueba61 Producción para el stock')
    and t not like '%EMPEZADO SIN TERMINAR%', t);
end;
$$;

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
