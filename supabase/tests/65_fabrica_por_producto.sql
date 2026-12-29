-- Prueba 65 · «Se fabrica con materias primas» por producto (T-0032; propietario, 29/12/2026).
-- Con categorías, productos y una materia prima inventados: «Prueba65 CBDX» (se fabrica) y «Prueba65 Exterior» (no). La
-- flor de la prueba hace de Lemoncello CBDX y el hash, de V2. Al final, los de verdad si están en el catálogo.
-- No crea jornadas ni tareas ni toca las que haya. Transacción deshecha.

begin;
create temp table _r (n serial, prueba text, ok boolean, detalle text) on commit drop;
create function pg_temp.comprobar(p_prueba text, p_ok boolean, p_detalle text default null)
returns void language sql as $$
  insert into _r (prueba, ok, detalle) values (p_prueba, coalesce(p_ok, false), case when p_ok then null else p_detalle end)
$$;
create function pg_temp.adm() returns uuid language sql as $$ select '00000000-0000-4000-a000-000000000002'::uuid $$;
create function pg_temp.cat(p text) returns uuid language sql as $$ select id from public.catalogo_categorias where nombre = p $$;
create function pg_temp.prod(p text) returns public.catalogo_productos language sql as $$
  select * from public.catalogo_productos where nombre = p $$;
create function pg_temp.mensaje(j jsonb) returns text language sql as $$ select j #>> '{error,mensaje}' $$;
-- Lo que dicen «Añadir entrada» y el catálogo de un producto.
create function pg_temp.pide(p text) returns boolean language sql as $$
  select (x ->> 'con_materias_primas')::boolean
    from jsonb_array_elements(motor.opciones_entrada_almacen_de() -> 'granel') x where x ->> 'texto' = p $$;
create function pg_temp.en_catalogo(p text) returns boolean language sql as $$
  select (x ->> 'se_fabrica_con_materias_primas')::boolean
    from jsonb_array_elements(motor.catalogo_productos_de() -> 'categorias') c, jsonb_array_elements(c -> 'productos') x
   where x ->> 'nombre' = p $$;
create function pg_temp.entrada(p text, p_mp jsonb) returns jsonb language sql as $$
  select motor.anadir_entrada_almacen_de(pg_temp.adm(), gen_random_uuid(), 'granel', (pg_temp.prod(p)).id, null, null, 500,
                                         p_mp, now()) $$;

update public.configuracion set valor = 'true' where clave = 'stock_almacen_activo';

do $$
declare
  adm uuid := pg_temp.adm();
  v_cbdx uuid;
  v_ext uuid;
  v_mp uuid;
  r jsonb;
  n integer;
begin
  perform motor.guardar_categoria_de(adm, null, 'Prueba65 CBDX', null, null);
  perform motor.guardar_categoria_de(adm, null, 'Prueba65 Exterior', null, null);
  v_cbdx := pg_temp.cat('Prueba65 CBDX');
  v_ext := pg_temp.cat('Prueba65 Exterior');
  update public.catalogo_categorias set se_fabrica_con_materias_primas = true where id = v_cbdx;
  perform motor.guardar_materia_prima_de(adm, null, 'Prueba65 MP', null, null);
  select id into v_mp from public.materias_primas where nombre = 'Prueba65 MP';

  -- 1. Al crear.
  r := motor.guardar_producto_de(adm, null, v_cbdx, 'Prueba65 Hash', 'regalo', '[]', null, true);
  perform pg_temp.comprobar('Producto nuevo en CBDX sin decir nada: Sí, como su categoría',
    not r ? 'error' and (pg_temp.prod('Prueba65 Hash')).se_fabrica_con_materias_primas and pg_temp.en_catalogo('Prueba65 Hash'), r::text);
  r := motor.guardar_producto_de(adm, null, v_ext, 'Prueba65 Exterior Uno', 'regalo', '[]', null, true);
  perform pg_temp.comprobar('Producto nuevo en Exterior sin decir nada: No, como su categoría',
    not r ? 'error' and pg_temp.en_catalogo('Prueba65 Exterior Uno') = false and pg_temp.pide('Prueba65 Exterior Uno') = false, r::text);
  r := motor.guardar_producto_de(adm, null, v_cbdx, 'Prueba65 Flor', 'regalo', '[]', null, true, false);
  perform pg_temp.comprobar('Producto nuevo en CBDX diciendo No: No (Lemoncello CBDX)',
    not r ? 'error' and pg_temp.en_catalogo('Prueba65 Flor') = false, r::text);

  -- 2. «Añadir entrada».
  perform pg_temp.comprobar('opciones_entrada_almacen: el hash pide materias primas y la flor de su misma categoría, no',
    pg_temp.pide('Prueba65 Hash') and pg_temp.pide('Prueba65 Flor') = false);
  r := pg_temp.entrada('Prueba65 Flor', null);
  perform pg_temp.comprobar('Entrada de la flor sin materias primas: se guarda y no gasta ninguna',
    r #>> '{entrada,cantidad}' is not null and (r #>> '{entrada,cantidad}')::numeric = 500
    and not exists (select 1 from public.entrada_almacen_consumos where entrada_id = (r #>> '{entrada,id}')::uuid), r::text);
  r := pg_temp.entrada('Prueba65 Hash', null);
  perform pg_temp.comprobar('Entrada del hash sin materias primas: las sigue pidiendo',
    pg_temp.mensaje(r) = 'Di cuánto has usado de cada materia prima.', r::text);
  r := pg_temp.entrada('Prueba65 Hash', jsonb_build_array(jsonb_build_object('materia_prima_id', v_mp, 'gramos', 0)));
  perform pg_temp.comprobar('… y con todas a 0, también', pg_temp.mensaje(r) = 'Di cuánto has usado de cada materia prima.', r::text);
  r := pg_temp.entrada('Prueba65 Hash', jsonb_build_array(jsonb_build_object('materia_prima_id', v_mp, 'gramos', 200)));
  perform pg_temp.comprobar('… y con lo usado, se guarda y lo descuenta',
    (select gramos from public.entrada_almacen_consumos where entrada_id = (r #>> '{entrada,id}')::uuid) = 200, r::text);

  -- 3. Al cambiar.
  perform motor.guardar_producto_de(adm, (pg_temp.prod('Prueba65 Flor')).id, v_cbdx, 'Prueba65 Flor', 'regalo', '[]', 77);
  perform motor.guardar_producto_de(adm, (pg_temp.prod('Prueba65 Hash')).id, v_cbdx, 'Prueba65 Hash', 'regalo', '[]', 78);
  perform pg_temp.comprobar('Guardar un producto sin el dato nuevo no lo cambia (ni el No ni el Sí)',
    (pg_temp.prod('Prueba65 Flor')).orden = 77 and not (pg_temp.prod('Prueba65 Flor')).se_fabrica_con_materias_primas
    and (pg_temp.prod('Prueba65 Hash')).orden = 78 and (pg_temp.prod('Prueba65 Hash')).se_fabrica_con_materias_primas);
  perform motor.guardar_producto_de(adm, (pg_temp.prod('Prueba65 Hash')).id, v_ext, 'Prueba65 Hash', 'regalo', '[]', null);
  perform pg_temp.comprobar('Cambiarlo de categoría sin el dato nuevo, tampoco',
    (pg_temp.prod('Prueba65 Hash')).categoria_id = v_ext and (pg_temp.prod('Prueba65 Hash')).se_fabrica_con_materias_primas);
  perform motor.guardar_producto_de(adm, (pg_temp.prod('Prueba65 Flor')).id, v_cbdx, 'Prueba65 Flor', 'regalo', '[]', null, null, true);
  perform pg_temp.comprobar('Mandándolo, cambia, y el registro guarda el de antes y el nuevo',
    pg_temp.pide('Prueba65 Flor') and exists (select 1 from public.registro_eventos
      where tipo = 'producto_guardado' and datos ->> 'nombre' = 'Prueba65 Flor'
        and datos -> 'se_fabrica_con_materias_primas' = 'true' and datos -> 'fabrica_anterior' = 'false'));
  update public.catalogo_categorias set se_fabrica_con_materias_primas = false where id = v_cbdx;
  perform pg_temp.comprobar('Cambiar el dato de la categoría no toca sus productos', pg_temp.pide('Prueba65 Flor'));

  -- 4. Los de verdad (en la base local no están).
  select count(*) into n from public.catalogo_productos p join public.catalogo_categorias c on c.id = p.categoria_id
   where p.nombre not like 'Prueba65%' and p.nombre <> 'Lemoncello CBDX'
     and p.nombre in ('V2', 'BZ1', 'Gelato Dry', 'Temple Balls', 'Kush Waterhash', 'Ice O Lator', 'CBD Dry')
     and not p.se_fabrica_con_materias_primas;
  perform pg_temp.comprobar('V2, BZ1, Gelato Dry, Temple Balls y el hash CBD siguen pidiendo materias primas',
    n = 0 or not exists (select 1 from public.catalogo_productos where nombre = 'Lemoncello CBDX'), n || ' no');
  if (pg_temp.prod('V2')).id is not null and (pg_temp.prod('Lemoncello CBDX')).id is not null then
    r := pg_temp.entrada('V2', null);
    perform pg_temp.comprobar('Entrada de V2 sin materias primas: las pide', pg_temp.mensaje(r) = 'Di cuánto has usado de cada materia prima.', r::text);
    r := pg_temp.entrada('Lemoncello CBDX', null);
    perform pg_temp.comprobar('Entrada de Lemoncello CBDX sin materias primas: se guarda', r #>> '{entrada,texto}' = 'Lemoncello CBDX', r::text);
  end if;
end;
$$;

select pg_temp.comprobar('Permisos: guardar_producto, una sola versión, para quien ha entrado; sin entrar, no; las de dentro, nadie',
  (select count(*) from pg_proc where proname in ('guardar_producto', 'api_guardar_producto', 'guardar_producto_de')) = 3
  and has_function_privilege('authenticated', 'public.guardar_producto(uuid,uuid,text,text,jsonb,integer,boolean,boolean)', 'execute')
  and not has_function_privilege('anon', 'public.guardar_producto(uuid,uuid,text,text,jsonb,integer,boolean,boolean)', 'execute')
  and not has_function_privilege('anon', 'motor.api_guardar_producto(uuid,uuid,text,text,jsonb,integer,boolean,boolean)', 'execute')
  and not has_function_privilege('authenticated', 'motor.guardar_producto_de(uuid,uuid,uuid,text,text,jsonb,integer,boolean,boolean)', 'execute'));

select prueba, case when ok then 'OK' else 'FALLO' end as resultado, detalle from _r order by n;
rollback;
