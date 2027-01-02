# OSASUN OPERATIONS — Contratos entre la base de datos y las pantallas (V1)

**Versión:** 1.64 · **Fecha:** 02/01/2027 · **Autor:** agente de base de datos · **Estado:** aprobado (PR #1 y #2). ✅ = publicado en el proyecto de pruebas (Tareas 2 a 24) y, desde la Tarea 25, también en producción. 🧪 = solo en pruebas: lo de tiendas **no** pasa a producción al fusionar su PR, sino cuando el propietario lo apruebe tras probarlo en Basauri y Portugalete.

> **Cambios en 1.64 (T-0049) — nada que cambiar en las pantallas.** 🧪 = solo en pruebas. Durango, los sábados, solo abre por la mañana (propietario, 02/01/2027): `horario` trae un turno y la lista, «Apertura de la mañana», «Recuento de cajas» (13:00) y «Cierre del día» (13:20), sin «Cierre de la mañana» ni «Apertura de la tarde» (§9).

> **Cambios en 1.63 (T-0047, ampliación) — para Lovable (ventana de preparar el reparto, el envío y la reposición extra).** 🧪 = solo en pruebas. En las categorías con «se produce por categoría» del catálogo (hoy, Invernadero y Flores Indoor) las variedades van cambiando: se ven las ventas de toda la categoría (decisión del propietario, 01/01/2027).
> 1. **`ventas_stock_tiendas()`** (§3.14 bis) trae una clave nueva, **`categorias`**. En cada tienda, encima de los productos de una categoría, pintar una línea por cada formato: `datos.categorias.reparto[tienda.id]?.[producto.categoria]` es la lista, ya en orden, y de cada uno se pinta `texto` tal cual: «Toda la categoría, 4 gr: vende 7,5 · tiene 12». En el envío, `datos.categorias.envio[…]`; la reposición extra usa `reparto`.
> 2. Si la categoría no está en esa lista, no se pinta nada: es una categoría normal. **No comparar con los nombres** «Invernadero» o «Flores Indoor»: lo decide el catálogo.
> 3. **En las variedades no hay que cambiar nada:** su `texto` ya viene solo con lo que tiene, «Tiene 3». Los demás productos, como hasta ahora.

> **Cambios en 1.62 (T-0037) — para Lovable (tablet de las tiendas; y el panel, para enseñarlo).** 🧪 = solo en pruebas. Descuento de empleado en la venta (decisión del propietario, 30/12/2026 y 01/01/2027). Nada de lo que ya había cambia de forma: sin `empleado`, todo sigue igual.
> 1. **Tablet, al cobrar:** si `catalogo_venta().descuento_empleado` no es `null`, un interruptor con su `texto` («Descuento de empleado (30 %)»), apagado en cada venta nueva. El porcentaje sale siempre de ahí: no escribirlo en la pantalla. Con Glovo se esconde y se apaga.
> 2. Encendido, mandar **`empleado: true`** en `precio_venta` y en `vender`. El total ya viene con el descuento: la tablet no calcula nada. Debajo de las líneas, `descuento_empleado.texto`: «Descuento de empleado (30 %): 93,00 € → 65,10 €». Las líneas siguen con su precio de siempre.
> 3. **«Mis ventas», el panel de la tienda y las anulaciones pedidas:** en cada venta, `descuento_empleado` (`null` si es normal). Si viene, etiqueta «Empleado» y su `texto`.
> 4. **Cierre de caja** (tablet, `caja.totales.empleado`) **y «Cierres de caja»** del panel (`cierres[].empleado`): si no es `null`, su `texto`: «2 ventas de empleado: 58,10 € (descuento, 24,90 €)». La Z ya va con el descuento.
> 5. **«Pedir anulación» con la venta correcta:** el mismo interruptor, `venta_correcta.empleado: true`.

> **Cambios en 1.61 (T-0047) — para Lovable (panel y ventana de preparar).** 🧪 = solo en pruebas. Ver lo que vende y lo que tiene cada tienda (decisión del propietario, 01/01/2027). La app enseña los datos y no propone cantidades. Nada de lo que ya había cambia de forma.
> 1. **Ventana «Preparar reparto», «Modificar reparto», «Preparar envío» y «Reposición extra»** (la misma para el operario y Administración): al abrirla, llamar a la función nueva **`ventas_stock_tiendas()`** a la vez que a `catalogo()`. Junto a cada producto de cada tienda, pintar `texto` tal cual: «Vende 2,3 · tiene 4» o, en el envío, «Vende 5 a la semana · tiene 7».
>    - Se busca así: `datos.reparto[tienda.id][producto.clave].texto` (también en la reposición extra) o `datos.envio[tienda.id][producto.clave].texto`, con la `tienda` y el `producto` de `catalogo()`.
>    - Si falla o no está la clave, no se pinta nada y la ventana funciona igual. No esperar a esta llamada para dejar usar la lista. No rellenar los contadores con estos números. Detalle en §3.14 bis.
> 2. **Panel, «Una tienda»:** `resumen_tienda()` trae **`stock`** (lo que tiene ahora, por categorías, también lo que está a 0), **`ventas`** (las de ese día, el mismo objeto de «Mis ventas», la última primero y con las anuladas) y **`resumen_ventas`** (§9.24). Con `stock.texto`, enseñarlo encima de la lista: es el stock conjunto de Donosti y Rentería.

> **Cambios en 1.60 (T-0038) — para Lovable (operario).** 🧪 = solo en pruebas. En el recuento del almacén, una bajada grande pide explicación (decisiones del propietario, 30/12/2026 y 01/01/2027). Para el responsable y el ayudante, en todos los recuentos. Detalle en §3.23.
> 1. **Al guardar la segunda vuelta** (cajas o gramos) puede llegar `MOTIVO_OBLIGATORIO` con **`lineas`**: las que necesitan explicación. No se ha guardado nada. Por cada una, enseñar su `pregunta` tal cual, un hueco para escribir y un botón para volver a contarla. No borrar lo ya contado.
> 2. **Al contestar**, mandar otra vez la misma parte entera, con las mismas líneas de la segunda vuelta, y en cada línea explicada **`explicacion`**: 10 letras como mínimo, 200 como máximo. Vale el mismo `id_cliente`.
> 3. **Si vuelve a llegar el error**, `lineas` trae solo las que siguen sin explicar o con pocas letras. Conservar y reenviar las demás explicaciones.
> 4. **«Terminar sin guardar»** puede devolver `RECUENTO_PENDIENTE`: enseñar el mensaje y dejar al operario en el recuento.
> 5. **Panel: nada.** El aviso llega a `estado_actual().avisos_operarios`, con «Visto» y en el rojo, como los demás (§4.9).

> **Cambios en 1.59 (T-0036) — para Lovable (tablet y panel).** 🧪 = solo en pruebas. Se vende hasta las 21:30 y la Z del día se actualiza; a las 21:30 la caja se cierra (decisión del propietario, 30/12/2026 y 01/01/2027). En todas las tiendas, también Durango, Donosti y Rentería; en las franquicias, sin aviso de la bolsa. Nada de lo que ya había cambia de forma.
> 1. **Tablet, al cobrar y al anular:** `vender` y `anular_venta` traen **`aviso_efectivo`**: un texto o `null`. Si viene, enseñarlo grande y con un botón para cerrarlo: «Mete también estos 26,00 € en la bolsa del efectivo.» o «Saca estos 26,00 € de la bolsa del efectivo.» En las franquicias (Donosti y Rentería) viene siempre `null`: allí no se controla el efectivo. La tablet no tiene que mirar qué tienda es (§9.27).
> 2. **Tablet, la caja de hoy:** `tienda_hoy().caja` y `mis_ventas().caja`: `{ hasta: "21:30", cerrada, texto }`. Con `cerrada: true`, enseñar `texto` («La caja de hoy está cerrada desde las 21:30.») en lugar de «Nueva venta», y quitar «Anular» de las ventas de hoy. Pasar a cerrada al llegar `hasta`, sin esperar a otra llamada.
> 3. **Tablet, error nuevo `CAJA_CERRADA`** en `vender`, `anular_venta` y `pedir_anulacion`: enseñar el mensaje tal cual y volver a pedir `tienda_hoy()`.
> 4. **Panel, cierres de caja:** en cada cierre, **`actualizado: { en, texto, antes }`** o `null`. Pintar `texto` («Actualizado después del cierre, a las 20:40») junto al cierre; `antes` son las cifras que había al cerrar. Las demás cifras ya son las actualizadas (§9.17).

> **Cambios en 1.58 (T-0046 · punto 10) — para Lovable (panel).** 🧪 = solo en pruebas. En `cierres_caja()`, cada cierre de `cierres` y de `sin_revisar` trae **`franquicia`**: `true` o `false`. Usarlo para pintar las franquicias en su color, en las barras y en la tabla de tiendas. No mirar el nombre de la tienda (§9.17). Lo demás, igual.

> **Cambios en 1.57 (T-0046 · parte B) — para Lovable (panel).** 🧪 = solo en pruebas. Los datos del panel nuevo del propietario (decisiones del 01/01/2027). Todo lo que ya devolvían estas funciones sigue igual: solo hay campos y funciones nuevos.
> 1. **«Marcar revisada» una caja:** `marcar_caja_revisada({ tienda_id, fecha })`. Para «Para decidir», `cierres_caja().sin_revisar`: las que no cuadran y nadie ha revisado, de cualquier día, con su `motivo` tal cual. En cada cierre, `revisada: { por, en }` o `null` (§9.17).
> 2. **Lo que falta para 2 semanas:** `estado_actual().cobertura_baja.productos[]` trae `faltan` y `unidad` (`"g"` o `"unidades"`) (§4.3).
> 3. **El rojo:** `tiendas().centros[].marcas.rojo` cuenta ya todo lo de «Para decidir», y `tiendas().rojo_total` es el número del menú «Resumen». No sumar en la pantalla (§9.25).
> 4. **Lo vendido (Z + Glovo):** `vendido` en cada cierre, en `propias`, en `franquicias` y en el grupo nuevo `red` (§9.17).
> 5. **Comparación con un día normal:** `comparacion: { media, pct, texto }` o `null` en cada cierre y en cada total. Pintar `texto` tal cual («12 % más que un miércoles normal»). Con `null`, nada. En los totales trae además `sin_contar` (§9.17).
> 6. **Cajas de hoy:** `estado_actual().reparto_de_hoy.cajas` y `estado_actual().envio_de_hoy.cajas` (§4.3).
> 7. **Pantalla «Stock»:** `prevision_stock()`, con dos listas: `gramos` y `unidades` (§4.10).
> 8. **«Operario de pruebas»:** ya no se le genera jornada cada día. La pantalla no cambia.
> 9. **«Visto» en los avisos de los operarios:** `marcar_aviso_visto({ aviso_id })`. `estado_actual().avisos_operarios` trae ahora los que no tienen «Visto», de cualquier día, con su `fecha` (§4.9).

> **Cambios en 1.56 (T-0030 y T-0044) — para Lovable (operario y panel).** 🧪 = solo en pruebas. Dos operarios en el almacén (responsable y ayudante), «He hecho menos» y «Añadir tarea» (decisiones del propietario, 29/12/2026 a 01/01/2027). Detalle en §3.26 y §4.9.
> 1. **Operario, lista de cajas (la ven los dos):** cada referencia trae `de_otro`, `persona` y `estado_texto` («En proceso · Nombre», «Hecha · Nombre»). Con `de_otro: true` y sin hacer, pintar `estado_texto` y desactivar «Hacer esta».
> 2. **Operario, «He hecho menos»:** junto a «Terminada». Pide un número de 1 a `por_hacer` y llama a `terminar_elemento({ elemento_id, hechas })`. Sin `hechas`, igual que hoy (todas).
> 3. **Operario, `tarea_activa().pregunta`:** si no es `null`, enseñar solo esa pregunta («¿Cuántas has hecho de V2 10 gr?») con «Todas», «He hecho menos» y «Ninguna». Hasta que se contesta no entra la tarea siguiente.
> 4. **Operario, «Fin de turno»:** error nuevo `CUANTAS_HECHAS`, con la misma `pregunta`. Al contestarla, repetir `fin_turno_almacen`.
> 5. **Operario, «Añadir tarea»:** `anadir_tarea({ id_cliente, titulo, cuando })`. Sustituye a «Apuntar algo que no estaba en la lista».
> 6. **Operario, tarea con `clave: "cajas"`** (la lista de cajas del ayudante): sin botón «Terminada» de la tarea entera; se quita sola.
> 7. **Operario, `tarea_activa().puesto`:** con `"ayudante"`, ocultar «Preparar reparto», «Pedido de cliente», «Preparar envío», «Reposición extra» y «Aviso a tiendas».
> 8. **Panel:** `estado_actual().operarios` (los dos, con lo que hacen y lo que han hecho) y `estado_actual().avisos_operarios`. En el Histórico, cada cierre trae `operario`.

> **Cambios en 1.55 (T-0039) — para Lovable (operario, tablet y panel).** 🧪 = solo en pruebas. Reposición extra a una tienda el mismo día, y el máximo que se puede llevar en ella y en los envíos (decisión del propietario, 30 y 31/12/2026). Detalle en §3.25.
> 1. **Operario y panel: botón «Reposición extra».** Abre la misma pantalla de «Preparar reparto» con las tiendas de `catalogo().tiendas.reparto` y llama a **`guardar_reparto` con `tipo: "extra"`**, sin `sale`. Cambia respecto al reparto: se elige **una sola tienda**, el botón está siempre disponible (puede haber varias al día), siempre empieza vacía (no se pide `reparto_de_hoy_detalle`), y no se piden `peticiones_tiendas_pendientes` ni se enseñan `pedidos_cliente`. Título: «Reposición extra»; al guardar, «Reposición extra guardada».
> 2. **`SIN_GRANEL` también con `tipo: "extra"`:** el mismo cuadro del envío, «Dejarlo en N» o «Quitarlo». Hoy la pantalla solo lo abre si `tipo === "envio"`.
> 3. **Envíos: funciona sin tocar nada.** Ahora `SIN_GRANEL` llega también cuando hay algo de granel pero no llega para todo, con su frase: «Kush 4 gr: pides 10 y puedes llevar 6: 3 hechas y 3 por hacer.».
> 4. **Operario, prepararla: nada.** Tarea urgente con `contenido: "bolsas"`, como el envío: primero las cajas que hay que hacer y luego la bolsa. Cada caja trae `bolsa: "Reposición extra"`.
> 5. **Tablet: nada.** Sale una tarea «Reposición extra» con `tipo: "reposicion"` y su propia `bolsa`; se apunta con `apuntar_reposicion({ tarea_id })`, como la de siempre (§9.12). No sale en «Envíos» ni pide efectivo.

> **Cambios en 1.54 (T-0040) — sin cambios obligatorios para Lovable.** 🧪 = solo en pruebas. El pedido de cliente que se deja en una tienda entra en su stock, como el reparto (decisión del propietario, 30/12/2026). Ninguna función cambia de forma.
> 1. **Operario y panel: nada.** Las cajas del pedido cuentan como «de camino» desde que sale del almacén, también para la producción para el stock y el reparto.
> 2. **Tablet, reposición y «Envíos» (§9.12, §9.21): nada.** Al pulsar «todo bien», el pedido suma al stock con lo demás. Si la tienda marca que falta (`pedido:…` en `faltan`), no suma.
> 3. **Tablet, recogida del cliente: nada.** La tienda lo vende en «Nueva venta», como cualquier venta, y ahí resta.
> 4. **Tablet, recuento (§9.28), recomendado:** un aviso fijo encima de la lista: **«Cuenta también los pedidos de cliente que estén sin recoger.»**. Ya son stock de la tienda; si no se cuentan, saldrán como que faltan.

> **Cambios en 1.53 (T-0045) — para Lovable (agente de pantallas de tienda).** 🧪 = solo en pruebas. Un regalo también se puede marcar «Se lo lleva otro día», como una caja (decisión del propietario, 31/12/2026).
> 1. **«Nueva venta»:** enseñar **«Se lo lleva otro día»** también en el regalo. Al marcarlo, la línea va con **`pendiente: true`**: `{ tipo: "regalo", producto_id, formato_id, cantidad, pendiente: true }`, en `precio_venta`, en `vender` y en la venta correcta de `pedir_anulacion`. Vale para toda la `cantidad`. Pide el nombre del **`cliente`**, igual que con una caja (`hay_pendientes: true`). Sin marcar, como hasta ahora.
> 2. **«Pendientes de entregar»: nada.** El regalo llega en la misma lista, con el `texto` «Regalo: 1 × Lemon (CBDX 2g)», y se entrega con `entregar_pendiente`.
> 3. Ya no existe el error «Un regalo no queda pendiente: dalo o no lo apuntes.».

> **Cambios en 1.52 (T-0035 y T-0043) — para Lovable (agente de pantallas de tienda).** 🧪 = solo en pruebas. Cajas apartadas y atascados: el stock de la tienda se resta una sola vez y nunca queda en negativo (decisión del propietario, 30 y 31/12/2026).
> 1. **Recuento (§9.28): funciona sin tocar nada.** El `texto` de cada línea ya trae lo apartado: «Lemoncello 4 gr (+1 apartada para Rentería)». Además, cada línea trae **`apartadas`** (número, 0 si no hay) y **`apartadas_texto`** («+1 apartada para Rentería» o `null`). Conviene un texto encima de la lista: «Cuenta solo lo que hay en la estantería. Las apartadas las suma la app.», cuando alguna línea traiga `apartadas` > 0.
> 2. **Botón nuevo «Ha llegado» (§9.23):** en lo que la tienda ha pedido (`tienda_hoy().atascados_pedidos`), si el atascado trae **`de_camino: true`**. Llama a **`recibir_atascado({ atascado_id })`**. Sin el botón también funciona: la caja entra sola en el recuento de ese día.
> 3. **Panel: nada.** En `incidencias_tiendas()` puede llegar una `opcion` nueva, **`recogida_sin_stock`**: «Portugalete no tenía Saphire Kush 10 gr en la app y se ha recogido 1». Se pinta y se cierra como las demás.

> **Cambios en 1.51 (T-0033) — para Lovable: nada.** 🧪 = solo en pruebas. Una venta no se resta dos veces por el recuento de la tienda (decisión del propietario, 30/12/2026). Ninguna función cambia de forma; cambia lo que hacen con el stock (§9.28, «Ventas después del recuento»):
> 1. **`anular_venta`** devuelve siempre al stock todo lo que restó la venta, también después del recuento.
> 2. **`vender`**, después del recuento de ese día: si de ese producto faltaron cajas, la venta las cubre primero y solo resta lo que pase.
> 3. `movimientos_stock_tienda` (lectura de Administración) puede traer un `motivo` nuevo, **`cubierta`**, en positivo.

> **Cambios en 1.50 (T-0041) — para Lovable: nada.** 🧪 = solo en pruebas. `estado_actual` (§4.3) ya no trae `almacen_ahora` (decisión del propietario, 30/12/2026). Ninguna pantalla lo lee (comprobado en Lovable por el coordinador). Lo demás de la respuesta no cambia. El stock del almacén se mira en `stock_almacen` (§4.8).

> **Cambios en 1.49 (T-0032) — para Lovable (agente del panel): «Se fabrica con materias primas» en cada producto.** 🧪 = solo en pruebas. Antes iba por categoría; ahora lo dice cada producto.
> 1. **Panel, «Catálogo» (§4.6):** en cada producto, la casilla **«Se fabrica con materias primas»**, junto a «Se pesa a granel». `catalogo_productos()` trae **`se_fabrica_con_materias_primas`** (`true`/`false`) en cada producto y `guardar_producto` recibe **`se_fabrica_con_materias_primas`**. Sin mandarlo (o `null`): el producto que ya existe se queda como estaba; el nuevo toma el de su categoría. **Al crear, no mandarlo si no se ha elegido:** mandar `false` lo deja en No aunque sea de CBDX.
> 2. **«Añadir entrada» (§3.24): nada.** `con_materias_primas` llega igual; ahora sale del producto.
> 3. **`stock_almacen` (§4.8): una entrada cuenta al momento**, también en un producto sin recuento: `esperado` y `movimientos` traen cifra aunque `contado` y `contado_en` sean `null`.

> **Cambios en 1.48 (T-0031) — para Lovable: nada.** 🧪 = solo en pruebas. `lista_stock` (§3.9) pide solo las cajas que salen con el granel que hay. La forma de la respuesta no cambia: `faltas` puede traer también «granel de BZ1 (unos 75 g)», y un elemento recortado lleva `pedidas` (las que pedía) y lo explica en `motivo`. Y la lista se calcula sola cada vez que llega la tarea: aparece unos segundos después, sin tocar «Preparar la lista».

> **Cambios en 1.47 (urgencia del 29/12/2026) — para Lovable (pantallas del almacén, de la tienda y del panel): juntar los avisos en directo.** Ninguna función cambia.
> 1. **§7.4: no llamar a la función por cada aviso.** Guardar un reparto crea más de 70 filas de golpe. El 29/12, la pantalla del operario pidió `tarea_activa` 56 veces en un segundo al guardarlo y otras 106 en un minuto al modificarlo; la base de datos se saturó y salió «canceling statement due to statement timeout». Ahora §7.4 dice cómo hacerlo: esperar 1 s sin avisos, una petición, y nunca dos a la vez.
> 2. **`catalogo` y «Modificar reparto»:** `catalogo` contesta más rápido con el stock de la app (`servidor_stock_app`, de unos 5 s a alrededor de 1 s). Si aun así falla, la pantalla no puede enseñar el reparto guardado a 0: hay que volver a pedir también `reparto_de_hoy_detalle`.

> **Cambios en 1.46 (T-0028) — para Lovable: nada obligatorio.** 🧪 = solo en pruebas. Cambia el correo de cierre del almacén y se añaden campos al `contenido` del cierre (§4.4); las pantallas no tienen que cambiar.
> 1. **`contenido.hecho`** (almacén): cada tarea trae además `inicio`, `fin` («HH:MM»), `minutos` (trabajados, sin las pausas), `pausas` (cuántas veces se paró), `inicio_en` y `en_curso`, y va **por orden de inicio** (antes, por la hora de fin). `hora` sigue siendo la de fin.
> 2. **`contenido.empezado`** (nuevo, almacén): lo empezado en el turno y sin terminar, con los mismos campos de tiempo, más `hecho` [{ producto, formato, cajas, inicio, fin, minutos, pausas }] (lo hecho en el turno, referencia por referencia; minutos trabajados), `pendiente` [{ producto, formato, cajas, hechas }], `cajas` (las hechas en el turno), `referencias` y `referencias_hechas` (de toda la tarea). Si el panel enseña el cierre, puede usar `texto`, que ya lo trae.
> 3. **El asunto, igual.** En las tiendas y en los cierres guardados antes, `contenido` sigue como estaba (sin `empezado`).

> **Cambios en 1.45 (T-0026, segunda parte) — para Lovable (tablet): «Retirar producto».** 🧪 = solo en pruebas. Solo en las tiendas con ventas en la tablet (`tienda_hoy().ventas_activas: true`); en las demás no se enseña.
> 1. **Botón nuevo «Retirar producto»** (§9.29), junto a las ventas: la tienda elige producto y formato (de la misma lista que para vender, `catalogo_venta`), cuántas cajas y **por qué**: «Por orden de Administración», «Mal estado o devolución» u «Otros». Con «Otros» hay que escribir el motivo (10 letras como mínimo). Se llama a **`retirar_producto(id_cliente, producto_id, formato_id, cantidad, motivo, texto?)`**, con `motivo` = `administracion`, `mal_estado` u `otros`. Devuelve `{ retiradas: [...], ya_guardada }`, la lista de lo retirado hoy en esa tienda, para enseñarla debajo. Con una pregunta de confirmación antes: «¿Retirar 1 caja de Amnesia 2g? Se resta del stock de la tienda.».
> 2. **La reposición, «Envíos» y los atascados:** sin cambios en las pantallas ni en las llamadas. Lo que se apunta ya mueve el stock de la tienda (§9.12, §9.21).
> 3. **Errores nuevos:** ninguno; `MOTIVO_OBLIGATORIO` ya existía (el del cierre de caja).
>
> **Cambios en 1.44 (T-0026) — para Lovable (tablet de Rentería y Donosti): un solo stock, GIPUZKOA.** 🧪 = solo en pruebas. Solo cambia algo cuando **las dos** tienen ventas en la tablet (`ventas_tienda_activa`); con una sola, todo como hasta ahora.
> 1. **Recuento de cajas (§9.28):** `recuento_cajas` y `contar_cajas` traen una clave nueva **`grupo: { nombre: "Gipuzkoa", tiendas: ["Donosti", "Rentería"], faltan: [...] }`** (`faltan`: las que no han contado hoy). Las dos ven la **misma lista** (la de las dos tiendas juntas) y cada una cuenta **lo que hay en su tienda** (si no tiene de una línea, 0). **No hay segunda vuelta:** tras contar, `estado: "contado"` aunque algo no cuadre. Enseñar: «Cuenta lo que hay en esta tienda. La app suma lo de Donosti y Rentería.» y, si `faltan` no está vacío, «Falta por contar: Rentería». Sin cifras, como siempre.
> 2. **«Envíos» (`confirmar_envio`, §9.21):** sin cambios en la llamada. Al confirmarlo, lo recibido entra en el stock de la tienda.
> 3. **Errores:** ninguno nuevo.
>
> **Cambios en 1.43 (T-0024 · parte B) — para Lovable (pantalla del operario y agente del panel): el servidor con el stock de la app, apagado hasta el cambio.** 🧪 = solo en pruebas. Todo va detrás de **`stock_almacen_activo`** (`false`). **Con `false` nada cambia.** Con `true`, las funciones del servidor (`lista_stock`, `catalogo`, `guardar_reparto`, `guardar_pedido_cliente`) leen el stock del almacén de la app y no de la hoja. **Las respuestas tienen la misma forma**; solo cambian los nombres y las cifras. Solo se añaden claves y un tipo de entrada.
> 1. **Listas con los nombres del catálogo (§3.13, §3.14, §3.16):** con el ajuste en `true`, `catalogo` da los productos y formatos del catálogo («Temple Balls» «2 gr», «CBD Oil 10%» «unidad»…), no los de la hoja. Las listas se mandan con esos nombres. Un nombre de la hoja da `REFERENCIA_NO_EXISTE`, como cualquier nombre que no está. Las pantallas no tienen que cambiar nada: usan lo que da `catalogo`.
> 2. **Operario y Administración, «Añadir entrada» (§3.24):** un tipo nuevo, **`produccion`** (producción a mano: minis o lo que se haga fuera de las listas). `opciones_entrada_almacen()` trae una lista nueva **`produccion: [{ producto_id, formato_id, texto, categoria, gramos }]`**. Se manda `anadir_entrada_almacen({ id_cliente, tipo: "produccion", producto_id, formato_id, cantidad })`, con las **cajas** (de 1 a 9999). Suman cajas y restan su granel.
> 3. **Panel, nombres de la hoja (§4.8):** `guardar_nombre_hoja(texto, producto_id?, categoria_id?, gramos?)`. Con **`gramos`**, el nombre vale solo para el formato con esos gramos («T BALLS / GELATO DRY» 2 → Temple Balls; 4 → Gelato Dry). `nombres_hoja().nombres[]` trae **`gramos`** (o `null`). Para quitar uno con gramos, se manda el mismo texto y los mismos gramos, sin producto ni categoría.
> 4. **`almacen_ahora` (§4.3) y el «coge / haz» de los pedidos:** clave nueva **`origen`**, «hoja» o «app». Con «app», `hoja` es lo último contado en la app y `ahora` el stock esperado.
> 5. **La lista del +35 % y R4 (sin cambios en la pantalla):** con la app, el +35 % hace la cuenta de la hoja (cajas de todas partes, también lo que va de camino a las tiendas, menos una semana de ventas) y el `motivo` dice de dónde sale: «Se venden 41,75 cajas a la semana. Tienes -27,75 (hay 14 entre el almacén, las tiendas y lo que va de camino, menos una semana de ventas) y el objetivo es +15. Haz 43.». Se muestra tal cual.
> 6. **Errores:** ninguno nuevo. Mensajes nuevos (`DATOS_NO_VALIDOS`): «La entrada es de «granel», «unidades», «materia_prima» o «produccion».» (sustituye al anterior), «Elige un producto y un formato que se produzcan.», «Las cajas van de 1 a 9999.».
>
> **Cambios en 1.42 (T-0024 · parte A) — para Lovable (pantalla del operario y agente del panel): el stock del almacén con movimientos, apagado hasta el cambio.** 🧪 = solo en pruebas. Igual que la 1.41, todo va detrás de **`stock_almacen_activo`** (`false`). **Con `false` nada cambia**: las funciones nuevas dan `NO_AUTORIZADO` «El stock del almacén en la app todavía no está activado.» y las cajas se terminan como hoy. Solo se añaden claves, estados y funciones.
> 1. **Operario, «Añadir entrada» (§3.24):** un botón fuera de las tareas (cualquier día). `opciones_entrada_almacen()` da qué se puede añadir: **granel** (gramos de un producto), **unidades** (de lo que se vende por unidad) o **materia prima** (gramos). Con `anadir_entrada_almacen(id_cliente, tipo, …)` se guarda. Si el producto de granel trae **`con_materias_primas: true`** (Hash CBD y CBDX), la pantalla pide también **cuánto se ha usado de cada materia prima** (todas las de la lista, con 0 las que no) y manda `materias_primas`. Administración usa las mismas dos funciones (§4.8).
> 2. **Operario, cajas de categoría (§3.5 y §3.24):** en una lista de producción, `terminar_elemento` de unas cajas de categoría (invernadero, indoor) da el código nuevo **`VARIEDADES_NECESARIAS`** «Di qué variedades has usado para terminar estas cajas.». La pantalla pide **`variedades_elemento(elemento_id)`**: variedades de la lista, cuántas cajas. El operario reparte las cajas entre una o varias, que tienen que sumar el total. Se termina con **`terminar_elemento_con_variedades(elemento_id, variedades)`**. La respuesta es la de `terminar_elemento`.
> 3. **Operario, recuento (§3.23):** entre semana `tarea.recuento` trae **solo lo que se ha movido** desde su último recuento (puede venir vacío en una parte). El viernes a las 12:45 trae todo. Clave nueva **`completo`** (`true` todo / `false` lo movido). Dos estados nuevos: **`cajas_segunda`** y **`gramos_segunda`**: hay líneas que no cuadran y **toca volver a contarlas** (una vez). `cajas` / `gramos` traen solo esas, sin cifras, y la clave nueva **`segunda_vuelta`** viene en `true`. Se guarda igual (`guardar_recuento_almacen`, misma parte, otro `id_cliente`, solo esas líneas). Sigue a ciegas: la pantalla no enseña ni el esperado ni la diferencia. Basta con un aviso: «Vuelve a contar estas líneas».
> 4. **Panel (§4.8):** `stock_almacen()` (esperado, último recuento y lo movido de cada línea) y `merma_almacen(desde, hasta)`; la pantalla, más adelante (T-0027). Y `nombres_hoja()` / `guardar_nombre_hoja(texto, producto_id?, categoria_id?)`: los nombres de la hoja que no coinciden con el catálogo (para que las listas descuenten el producto correcto).
> 5. **Errores:** un código nuevo, `VARIEDADES_NECESARIAS` (solo en `terminar_elemento`, con el ajuste en `true`). El resto, los de siempre, con los mensajes tal cual.
>
> **Cambios en 1.41 (T-0023 · parte A) — para Lovable (pantalla del operario y agente del panel): el recuento del almacén en la app, apagado hasta el cambio.** 🧪 = solo en pruebas. Todo va detrás del ajuste del almacén **`stock_almacen_activo`**, que está en `false`. **Con `false` nada cambia**: las tareas de recuento (12:45, 17:55 y 18:15) siguen como hoy (se cuenta en la hoja STOCK ALMACEN DIARIO y la app vuelve a leerla) y las dos funciones nuevas del operario dan `NO_AUTORIZADO` «El recuento del almacén en la app todavía no está activado.». Las pantallas se pueden hacer ya; se verán al activarlo (T-0025). Solo se añaden claves y funciones: lo de ahora sigue funcionando.
> 1. **Operario, tarea de recuento (§3.23):** con el ajuste en `true`, la tarea de recuento (`contenido: "recuento"`) trae **`tarea.recuento`** con las líneas por categoría, **sin ninguna cifra** (a ciegas, una sola vuelta, sin comparar con nada). Primero **todas las cajas** (cada producto activo, a la venta o solo regalo, en cada formato activo, también las que están a 0) → **`guardar_recuento_almacen(id_cliente, tarea_id, "cajas", lineas)`**. Después **lo que se pesa**, en gramos (el granel de los productos con «Se pesa a granel» y, al final, «Materias primas») → **`guardar_recuento_almacen(id_cliente, tarea_id, "gramos", lineas)`**. Cada envío lleva **su propio `id_cliente`**. Al guardar lo último, la tarea queda hecha y la respuesta trae `tarea_activa`. **`recuento_almacen(tarea_id)`** da lo mismo que `tarea.recuento` (para recargar). La tarea tiene que estar empezada (`iniciar_tarea`).
> 2. **`terminar_tarea`** (§3.3) de una tarea de recuento sin el recuento guardado: `ELEMENTOS_PENDIENTES` «Falta guardar el recuento (las cajas y lo que se pesa). Escribe el motivo para terminarla así.», con `pendientes` (cuántas líneas faltan). Como una lista sin terminar: con `motivo`, se termina.
> 3. **Panel, «Catálogo» (§4.6):** en cada producto, la casilla **«Se pesa a granel»**. `catalogo_productos()` trae **`se_pesa_granel`** (`true`/`false`) en cada producto y `guardar_producto` recibe **`se_pesa_granel`**: sin mandarlo, se queda como estaba; al crear, `false`.
> 4. **Panel, «Materias primas» (§4.7):** una lista nueva (nombre, orden, activa) con **`materias_primas()`** y **`guardar_materia_prima(id?, nombre?, orden?, activa?)`**: añadir, cambiar el nombre o el orden y **desactivar** (no se borran). Solo se cuentan a granel, en gramos.
> 5. **Panel, último recuento (§4.7):** **`ultimo_recuento_almacen()`** da el último recuento del almacén con sus cifras (cajas y gramos, por categoría), quién y a qué hora. La vista del stock del almacén llega en la T-0024.
> 6. **Errores:** ningún código nuevo. Los mensajes nuevos se enseñan tal cual (`DATOS_NO_VALIDOS`, con `faltan` si falta una línea; `ESTADO_NO_VALIDO`; `NO_ENCONTRADO`; `NO_AUTORIZADO`).

> **Cambios en 1.40 (T-0022 · Tarea 51) — para Lovable (agente del panel y agente de tienda): packs con cajas de producto fijo.** 🧪 = solo en pruebas. Cada caja de un pack es **«Cualquiera de la categoría»** (como hasta ahora) o **«Producto fijo»**; se pueden mezclar en el mismo pack. Solo se añaden claves: lo de ahora sigue funcionando y los 6 packs precargados siguen con todas sus cajas «cualquiera».
> 1. **Panel, «Catálogo» (§4.6):** en cada caja de un pack, un selector **«Cualquiera de la categoría» / «Producto fijo»** (con los productos de esa categoría que tienen ese formato). **`guardar_pack`** recibe las cajas como **`[{ formato_id, cantidad, producto_id }]`** (`producto_id` sin dar o `null` = cualquiera). **`catalogo_productos()`** trae en cada caja **`producto_id`** y **`producto`** (el nombre), `null` si es cualquiera: enseñarlo («Aceites y cremas unidad × 2 · Forte»). Errores nuevos (mostrar el mensaje tal cual): la misma caja dos veces, un producto de otra categoría o sin ese formato, un producto que no está a la venta en un pack activo; y, en **`guardar_producto`**, `ESTADO_NO_VALIDO` con `usado_por` al desactivar, pasar a «Solo regalo», cambiar de categoría o quitar el formato a un producto que es caja fija de un pack activo («No se puede desactivar «Forte»: lo usa el pack «2 Forte».»).
> 2. **Tablet, «Nueva venta» (§9.27):** en `catalogo_venta()`, cada caja de un pack trae **`fija`** (`true`/`false`) y **`producto_id`**. Si `fija: true`, `variedades` trae solo ese producto: **no preguntar la variedad**, enseñarla y mandarla tal cual. Con otra variedad, `precio_venta` y `vender` dan `DATOS_NO_VALIDOS` «En el pack «X» va «Forte»: esa caja no se cambia por otra variedad.» (con `linea`). Una caja fija **puede quedar pendiente** como las demás. En `precio_venta` y `vender`, cada caja del cálculo trae además `fija`.
> 3. **Tablet, «Pendientes de entregar»:** cada pendiente trae **`fija`**; si es `true`, `variedades` trae solo su producto y se entrega solo con ese (decisión del propietario, 15/12/2026): con otro, `DATOS_NO_VALIDOS` «Esta caja es de «Forte»: no se cambia por otra variedad.». Una caja pendiente ya está pagada: **se entrega siempre con el producto pedido, aunque después se haya desactivado**; otra variedad (en una «cualquiera»), solo si está a la venta. No cambia nada en pantalla.

> **Cambios en 1.39 (T-0021 · Tarea 50) — para Lovable (agente de tienda): el recuento de cajas y el cierre de caja con los totales de la app.** 🧪 = solo en pruebas. Solo en las tiendas con **`tienda_hoy().ventas_activas: true`**; con `false` todo sigue exactamente igual (sin recuento, `cerrar_caja` y el punto de siempre). Se añaden cuatro funciones (§9.28).
> 1. **Tarea nueva «Recuento de cajas»** (`tipo: "recuento_cajas"`, `clave: "recuento_cajas"`): en el último turno, **30 minutos antes de cerrar**. Trae **`recuento: { estado, a_recontar }`** (`estado`: `contar`, `recontar`, `contado` o `cerrado`). Al abrirla, **`recuento_cajas(tarea_id)`** da las líneas que hay que contar, **por categoría**, **sin ninguna cifra de la app** (a ciegas): un hueco por línea para escribir cuántas cajas hay.
> 2. **Contar:** **`contar_cajas(id_cliente, tarea_id, conteo)`** con **todas** las líneas (`[{ producto_id, formato_id, cajas }]`). Devuelve lo mismo que `recuento_cajas`: si alguna no coincide, `estado: "recontar"` y **solo esas líneas** («Vuelve a contar estas:»); se vuelven a mandar solo esas, y lo de la segunda vuelta queda como bueno. Después, `estado: "contado"`: botón **«Está todo contado»** (con una pregunta de confirmación) → **`terminar_recuento(tarea_id)`**, que devuelve `tienda_hoy()`. No se puede cerrar con líneas sin contar: si una caja no aparece, se cuenta **0**.
> 3. **Cierre de caja** (el punto de «Cierre del día» en las propias y el de «Cierre de caja» en las franquicias): el punto dice **«Cierre de caja: ¿coincide con la Z?»**, trae **`pide: "cuadrar_caja"`** y **`caja: { totales: { ventas, efectivo, tarjeta, z, glovo, … }, espera_recuento }`**. Enseñar los totales de la app y dos botones: **«Sí, coincide»** y **«No coincide»** (con un porqué de 10 letras como mínimo) → **`cuadrar_caja(elemento_id, coincide, motivo?)`**. Mientras el recuento no esté cerrado: **`RECUENTO_PENDIENTE`** «Haz primero el recuento de cajas.» (con `tarea_id` del recuento).
> 4. **«Recibe la bolsa»** no cambia en pantalla: el efectivo esperado ya sale de las ventas en efectivo de la app.
> 5. **Errores nuevos para la tienda:** `RECUENTO_PENDIENTE` (arriba). Los demás, los de siempre (`DATOS_NO_VALIDOS` con `faltan` si faltan líneas, `ESTADO_NO_VALIDO`, `MOTIVO_OBLIGATORIO`, `TODAVIA_NO`, `SIN_PERSONA`, `NO_ENCONTRADO`, `NO_AUTORIZADO`). Mostrar el mensaje tal cual.
> 6. **Panel (agente del panel), «Tiendas → Cierres de caja»:** `cierres_caja()` (§9.17) trae además, en cada cierre, **`tarjeta`**, **`coincide`** y **`motivo`**. Añadir una columna **«¿Coincide?»**: «Sí», «No» con el motivo debajo, o nada si es `null` (cierre apuntado a mano). Lo demás no cambia.

> **Cambios en 1.38 (T-0021 · Tarea 49) — para Lovable (agente de tienda y agente del panel): las ventas en la tablet.** 🧪 = solo en pruebas. Solo se añaden diez funciones y una clave en `tienda_hoy()` (§9.27); lo de ahora sigue funcionando. **Todo va detrás del ajuste por tienda `ventas_tienda_activa`** (de momento, `false` en todas): con `false` la tienda sigue exactamente igual.
> 1. **`tienda_hoy().ventas_activas`** (`true`/`false`): si es `true`, **la tablet enseña «Nueva venta», «Mis ventas» y «Pendientes de entregar»**; si es `false`, nada de esto (las funciones nuevas devuelven `NO_AUTORIZADO` «Las ventas en la tablet todavía no están activadas en esta tienda.»).
> 2. **Tablet, «Nueva venta»:** el catálogo con **`catalogo_venta()`**; el total mientras se monta con **`precio_venta(lineas, forma_pago, importe_glovo?)`** (no guarda nada); al cobrar, **`vender(id_cliente, lineas, forma_pago, importe_glovo?, cliente?)`**, que devuelve la venta y el resumen del día. Forma de pago: Efectivo, Tarjeta/Bizum o Glovo (con el importe de Glovo).
> 3. **Tablet, «Mis ventas»** (`mis_ventas(fecha?)`, con los totales del día) con **«Anular»** (`anular_venta`, las de hoy) y **«Pedir anulación»** (`pedir_anulacion`, las de otros días, opcionalmente con la venta correcta). **«Pendientes de entregar»** (`pendientes_entregar()`, `entregar_pendiente`).
> 4. **Panel:** **`solicitudes_ventas_pendientes()`** y **`decidir_anulacion(solicitud_id, aprobar, nota?)`** para las anulaciones que piden las tiendas. Administración puede leer las tablas `ventas`, `venta_lineas`, `movimientos_stock_tienda` y `solicitudes_anulacion_venta`.
> 5. **El cierre de caja no cambia todavía** (`cerrar_caja`, `entregar_efectivo`): el recuento de cajas y el cierre con los totales de la app llegan en la Tarea 50.

> **Cambios en 1.37 (T-0020 · Tarea 48) — para Lovable (agente del panel): el catálogo de productos, precios y packs.** 🧪 = solo en pruebas. Solo se añaden cinco funciones de Administración (§4.6); nada de lo que hay cambia (`catalogo` del reparto, §3.13, y `productos_tienda`, §9, siguen igual, con los productos de la hoja). **El panel las usará** para la pantalla nueva «Catálogo» (categorías con sus formatos y precios, productos y packs; activar y desactivar, sin borrar). Las tiendas todavía no lo ven: la venta en la tablet es la T-0021.
> 1. **`catalogo_productos()`** → el catálogo entero, incluido lo desactivado, con los precios que valen ya calculados.
> 2. **`guardar_categoria`**, **`guardar_formato`**, **`guardar_producto`** y **`guardar_pack`**: sin `id` crean; con `id` cambian. Devuelven el catálogo entero actualizado (el mismo objeto que `catalogo_productos()`), para repintar la pantalla sin otra llamada.
> 3. **Errores:** `DATOS_NO_VALIDOS`, `ESTADO_NO_VALIDO` (desactivar algo que se usa: trae `usado_por`), `CANTIDAD_FUERA_DE_RANGO`, `NO_ENCONTRADO`, `NO_AUTORIZADO`. Mostrar el mensaje tal cual.

> **Cambios en 1.36 (T-0019 · Tarea 47) — para Lovable (agente de tienda): la tarea «Explica…».** 🧪 = solo en pruebas. Solo se añaden un tipo de tarea, una función y un mensaje (§9.26); lo de ahora sigue funcionando.
> 1. **`tienda_hoy().tareas`** puede traer una tarea con **`tipo: "explicar"`** («Explica por qué están las siguientes tareas sin hacer.»), con **`para`** (`{ persona_tienda_id, nombre }`: solo esa persona la contesta) y **`lineas`** (`[{ caso_id, texto, respuesta }]`: una por caso, el más antiguo primero; `texto`, ya montado para enseñarlo tal cual). Sale al empezar su turno quien tiene casos sin contestar, y se contesta cuando la Apertura de ese turno está hecha (`se_puede_marcar`).
> 2. **Pantalla:** un cuadro de texto por línea (de 10 letras a 200 caracteres) y un botón para enviarlo todo junto: **`contestar_explicacion({ id_cliente, tarea_id, respuestas: [{ caso_id, texto }] })`**, que devuelve `tienda_hoy()`. Errores: `TODAVIA_NO`, `SIN_PERSONA`, **`OTRA_PERSONA`** (nuevo: otra persona en turno), `DATOS_NO_VALIDOS` (con `caso_id`: la línea que hay que corregir), `ESTADO_NO_VALIDO`, `NO_ENCONTRADO`. Mostrar el mensaje tal cual.
> 3. **Efectivo (§9.11):** en «Otra cantidad», un porqué con menos de 10 letras devuelve `MOTIVO_OBLIGATORIO` con el mensaje «El porqué tiene que tener al menos 10 letras (por ejemplo, monedas para cambio).». La pantalla no cambia: enseña el mensaje como hasta ahora.
> 4. **Sin cambios para el panel** en esta parte: los casos se guardan en `casos_tienda` (solo los lee Administración) y llegan cada día a las 21:45 por correo (`ESTADO_DEL_SISTEMA.md` E2-8).

> **Cambios en 1.35 (T-0018 · Tarea 46) — sin cambios para Lovable.** 🧪 = solo en pruebas. `reparto_de_hoy.paradas` (§3.2, en `tarea_activa` y en `estado_actual`) trae dos recordatorios más y una clave más en cada entrada, `tipo`: `"sin_granel"` (las de siempre), `"atascado"` (un atascado por recoger: «Recoge 1 caja de … en [tienda] y llévalo …») o `"nacex"` (el viernes: «A la vuelta, pasa por Nacex a dejar el envío», «… el pedido de cliente», «… los pedidos de cliente» o «… el envío y el pedido de cliente»; sin origen ni destino, siempre la última). Las pantallas siguen enseñando `texto`, sin pulsar nada. La tarea «Lleva en el reparto lo que va a Nacex…» (`nacex_viernes`) ya no sale.

> **Cambios en 1.34 (T-0017 · Tarea 45) — sin cambios de forma para Lovable.** 🧪 = solo en pruebas. En «Producción del reparto», `tiendas_con_stock` (§3.2) solo trae las tiendas **con bolsa en el reparto de hoy** (productos, peticiones especiales o pedidos de cliente), no todas las de la ruta; puede venir vacío, y entonces solo cabe «Quitarlo». `resolver_sin_granel` (§3.19) rechaza como origen una tienda sin bolsa hoy, con `DATOS_NO_VALIDOS` y un mensaje para enseñar tal cual («Basauri no tiene reparto hoy: elige una tienda que esté en el reparto de hoy.»). Al modificar el reparto, una decisión cuya tienda de origen se queda sin bolsa se va y la referencia vuelve a salir sin resolver.

> **Cambios en 1.33 (T-0014 · Tarea 42) — para Lovable (agente del panel): «Mantener» en los atascados.** 🧪 = solo en pruebas. Solo se añade un valor (§9.23); lo de ahora sigue funcionando.
> 1. **Panel, incidencias de tiendas** (`incidencias_tiendas()`, §9.17): el objeto `atascado` trae **`"mantener"`** en `decisiones`, en todas las tiendas: propias `["promocion", "almacen", "mantener"]`; franquicias y Durango `["promocion", "recogida", "mantener"]`. Un botón más, **«Mantener»** (decisión del propietario en la revisión, 18/11/2026), con un texto opcional (una línea, 180 letras), que llama a **`decidir_atascado({ atascado_id, decision: "mantener", texto? })`**. Pintar los botones que vengan en `decisiones`, en su orden.
> 2. **Al decidirlo:** la incidencia queda cerrada con la nota «Se queda en la tienda» («Se queda en la tienda: [texto]» si lo hay). A la tienda no le llega ningún aviso; en su lista sale con `estado: "cerrado"` y `estado_texto` «Se queda en la tienda» («: [texto]»), y desaparece a la semana, como lo demás cerrado. La pantalla de la tienda no cambia.
> 3. **Errores:** los de siempre. El mensaje de `DATOS_NO_VALIDOS` con una decisión que no toca nombra también «mantener» («Elige: promoción, al almacén o mantener.» / «Elige: promoción, recogida o mantener.»): mostrar el mensaje tal cual.

> **Cambios en 1.32 (T-0013 · Tarea 41) — sin cambios para Lovable.** Solo cambia cuándo el servidor pausa la tarea en curso del operario (`ESTADO_DEL_SISTEMA.md` §6.4): una urgente ya no cede ante lo que tiene hora. `tarea_activa()` devuelve lo mismo.

> **Cambios en 1.31 (T-0012 · Tarea 40) — sin cambios para Lovable.** 🧪 = solo en pruebas. Los campos son los mismos; cambia lo que traen:
> 1. **Tiendas (§9.2):** `no_hecha` pasa a `true` una hora después de la hora de cierre (no a la hora de cierre), y `se_puede_marcar` sigue `true` hasta entonces. Pasado el margen, marcar devuelve `ESTADO_NO_VALIDO` («Ya ha pasado la hora: esta tarea queda como no hecha.»). Las marcas del panel (§9.25, «N sin hacer») y los «faltan» de los cierres de caja (§9.17), con la misma hora.
> 2. **Textos nuevos** de las tareas del almacén y de las tiendas (§9.2), desde la jornada siguiente. Vienen del servidor.
> 3. **Operario (§3.2):** el «para qué» (`porque`) de la tarea del efectivo trae, en varias líneas, lo que ha apuntado cada tienda del reparto. La pantalla ya lo enseña en varias líneas.

> **Cambios en 1.30 (T-0011 · Tarea 39) — para Lovable (agente de tienda).** 🧪 = solo en pruebas. En «Coloca y apunta la reposición» (§9.12) y en «Envíos» (§9.21), la tienda marca también lo que llega de más. Solo se añaden campos: lo de ahora sigue funcionando.
> La pantalla:
> 1. **«Reposición metida, todo bien»** (en «Envíos», «Todo bien»): como ahora.
> 2. **«Falta o sobra algo»:**
>    1. cada caja de la lista (`productos`) empieza en lo que tenía que llegar (`cantidad`), y la tienda pone lo que ha llegado con − y + (− falta, + sobra). Va en `llegado: [{ clave, cantidad }]` (basta con las que cambian);
>    2. las peticiones y los pedidos de cliente, como botones, para lo que falta (como ahora, en `faltan`);
>    3. una casilla **«Ha llegado algo que no está en la lista»** que, al marcarla, enseña la lista de productos (`productos_tienda()`, §9.15: producto y formato) con − y +. Va en `de_mas: [{ producto, formato, cantidad }]`;
>    4. la nota (`nota`, como ahora);
>    5. enviar.
> 3. **Si falta o sobra lo calcula el servidor.** Si al final no falta ni sobra nada, queda como «todo bien».
> 4. **Después**, `bolsa.reposicion` trae además `sobran` (como `faltan`), y en los dos casos la incidencia de Administración dice «Falta: … · Sobra: …».

> **Cambios en 1.29 — sin cambios para Lovable.** §9.9: lo que pasa con el aviso a la tienda de origen si se desmarca o se modifica la línea (decisión del propietario, 11/11/2026). La Tarea 38 está fusionada (PR #45).

> **Cambios en 1.28 (T-0010 · Tarea 38) — sin cambios para Lovable.** El texto viene del servidor y la tablet ya enseña los avisos y el campo `de`. 🧪 = solo en pruebas.
> 1. **Bolsas del operario** (§3.2): el elemento `tipo: "llamada"` dice «Avisa a Algorta para que prepare 2 BZ1 4g para su retirada» (antes, «Llama a…»). Se marca igual.
> 2. **Al marcarlo**, la tienda de origen recibe un aviso del almacén para hoy (§9.9): «Prepara 2 BZ1 4g para Portugalete: lo recoge hoy el reparto». Es uno por elemento.
> 3. **`bolsa.productos`** (§9.11): desde que está marcado, las cajas de la otra tienda se suman a la línea de su producto, con `de: [{ origen_id, origen, cantidad }]`. Es la forma de antes de la Tarea 29; la tablet ya lo pinta como «3 (1 de Algorta)».
> 4. **«Falta algo»** (§9.12), igual. Cada elemento de `faltan` de una línea con `de` trae además `traia` («traía 3: 2 del almacén y 1 de Algorta»), que también va en el texto de la incidencia.

> **Cambios en 1.27 (T-0002) — sin cambios para Lovable.** Solo se pone al día el texto de §9 «Cómo funciona», «Tareas activadas por tienda», que seguía como en la 1.12 (Tarea 27). Ahora dice lo que tienen y no tienen las franquicias, construido en las Tareas 30, 30b, 30c y 31. No cambia ninguna función ni ningún dato.

> **Cambios en 1.26 (Tarea 37) — para Lovable: la pantalla no cambia.** Solo cuándo entra lo que tiene hora (§3.2). 🧪 = solo en pruebas.
> 1. **Si la tarea en curso no es obligatoria y no tiene ninguna referencia empezada** (entre dos referencias del +35 %, o «Orden y limpieza», compras o una de Administración sin hora), lo que tiene hora entra en cuanto llega su hora. También lo urgente y un problema. Basta con que la pantalla pida `tarea_activa` (cada minuto y al volver).
> 2. **La tarea en curso se pausa con lo hecho,** como al terminar una referencia: en «Hoy» consta la interrupción. Vuelve a salir después.
> 3. **No cambia:** a mitad de una referencia, entra al terminarla; lo obligatorio en curso no se pausa.

> **Cambios en 1.25 (Tarea 36) — para Lovable: nada que cambiar en la tableta.** Solo cambian dos datos que ya vienen del servidor (§9.2 y §9.6). 🧪 = solo en pruebas.
> 1. **«Limpieza de cristales»** se llama ahora **«Limpieza semanal: cristales, polvo y baños»**, con su `porque`. La `clave` sigue siendo `limpieza_cristales`. La tarea es la misma: un toque («Hecho»), el jueves por la tarde.
> 2. **El vídeo del sábado** ya no sale en el momento de elegir el nombre. Sale **a la hora de abrir de su turno, después de la apertura**: 11:00 por la mañana y 17:00 por la tarde (Bilbao, 16:30). Hasta esa hora sale en gris (`se_puede_marcar: false`), como las demás. La pantalla enseña `hora` y el orden de la lista tal como vienen.

> **Cambios en 1.24 (Tarea 35) — para Lovable: «Empezar turno» y «Fin de turno» del operario (Chromebook y Pixel).** Se añaden dos funciones (§3.22), el campo `turno` en `tarea_activa` (§3.2) y `turno_operario` en el cierre (§4.4). 🧪 = solo en pruebas. **Cambia una regla:** sin «Empezar turno», `tarea` es `null` siempre.
> 1. **Dos botones, en el Chromebook y en el Pixel,** según `tarea_activa().turno`:
>    - **«Empezar turno»** si `turno.empezar` no es `null`: llama a `empezar_turno_almacen()`.
>    - **«Fin de turno»** si `turno.estado` es `"abierto"`: llama a `fin_turno_almacen()`.
>    - **Pueden salir los dos a la vez**, si la mañana sigue abierta pasada su hora (`empezar: "tarde"`). Empezar la tarde cierra sola la mañana.
>    - **Los dos devuelven la `tarea_activa`** nueva (dentro de `tarea_activa` en «Fin de turno»). Repetir no duplica.
> 2. **Qué enseña la pantalla:**
>    - **Antes de empezar** (`estado: "sin_empezar"`): no hay tarea. Enseñar `turno.mensaje` («Pulsa «Empezar turno» para empezar el turno de mañana.») y el botón.
>    - **Pasada la hora, sin nada obligatorio:** `tarea` es `null` y `turno.mensaje` es «Has terminado. Pulsa «Fin de turno».».
>    - **Con los turnos de hoy cerrados** (`estado: "terminado"`): «Has cerrado los turnos de hoy.», sin botones.
>    - **En los demás casos,** `turno.mensaje` es `null` y se enseña la tarea como siempre.
> 3. **Errores de «Fin de turno»:**
>    - **`RECUENTO_PENDIENTE`:** no se cierra sin el recuento. Mostrar el mensaje y la `tarea_activa` que trae el error, que ya es el recuento (sale en ese momento, aunque no sea su hora).
>    - **`CONFIRMAR_FIN_DE_TURNO`:** quedan obligatorias. Mostrar el mensaje («Te quedan 2 obligatorias sin hacer: … ¿Cerrar el turno igualmente?») con «Cerrar igualmente», que repite la llamada con `confirmar: true`, y «Seguir».
> 4. **Errores de «Empezar turno»:** `TURNOS_CERRADOS` (ya ha cerrado los turnos de hoy) y `SIN_JORNADA` (hoy no trabaja). Mostrar el mensaje.
> 5. **El cierre del turno** (el de siempre, con su correo) sale al pulsar «Fin de turno», ya no a las 13:00 y a las 18:30.
>    - **Si se olvida de pulsarlo,** el turno se cierra solo al empezar el siguiente o a medianoche.
>    - **Si un turno no se empezó,** también tiene su cierre.
>    - **`contenido.turno_operario` dice cómo fue,** y el correo lo pone en la segunda línea.

> **Cambios en 1.23 (Tarea 34) — para Lovable: el efectivo de los días sin reparto.** Solo se añade (§9.11 y §9.24). 🧪 = solo en pruebas.
> 1. **«Recibe la bolsa»:** la X es ahora la suma del efectivo de los cierres que todavía no han ido en ninguna bolsa entregada. El lunes son el viernes y el sábado; también suma los días sin reparto y una bolsa que se quedó sin entregar.
>    - **Con un cierre**, el texto del punto es el de siempre: «Bolsa de ayer entregada con 85,50 € en efectivo».
>    - **Con varios:** «Bolsa entregada con 180,00 € en efectivo (cierres del 03/11 y 04/11)».
>    - **La pantalla enseña el `texto` del punto** tal como viene.
> 2. **`bolsa.efectivo`** (tableta y `resumen_tienda`) trae además **`dias`**: los días de los cierres que lleva. `esperado` es su suma.
> 3. **Dashboard de la tienda:** «Efectivo: 180,00 € entregados (03/11 y 04/11)» en lugar de «Efectivo de ayer». Con un solo día, «Efectivo: 85,50 € entregados (17/12)». Con otra cantidad, la entregada y el motivo, como ahora.
> 4. **«Otra cantidad»**, igual que ahora. Esos cierres quedan entregados y la diferencia queda explicada con el motivo; no pasa a la siguiente bolsa. Si un sábado se recoge algo, la tienda lo marca así en la tarea.

> **Cambios en 1.22 (Tarea 33) — para Lovable: marcas en las pestañas del panel, totales de los cierres de caja y dónde está cada cosa.** Solo se añade (§9.8, §9.9, §9.17, §9.19 y el apartado nuevo §9.25). 🧪 = solo en pruebas. Sustituye al «resumen del día»: no hay aviso al cerrar.
> 1. **Marcas en las pestañas** (solo Administración): cada centro de `tiendas().centros` trae `marcas: { rojo, sin_hacer, sin_abrir, texto }`.
>    - **●N en rojo:** `rojo` es lo que tiene que resolver Administración.
>    - **«N sin hacer» y «sin abrir»:** en texto, sin color.
>    - **Si hay varias, juntas:** «Basauri ●2 · 3 sin hacer». `texto` ya viene montado (sin el nombre), o `null` si no hay nada.
>    - **Refrescar:** volver a pedir `tiendas()` al cambiar de pestaña y cada minuto.
> 2. **Al abrir la pestaña de un centro:** llamar a **`marcar_tienda_vista({ tienda_id })`**. Quita su «N sin hacer» (solo para quien entra) y devuelve sus marcas para pintarlas ya.
> 3. **«Cierres de caja» del menú «Tiendas»:** `cierres_caja()` trae `totales` por día.
>    - **Propias:** Z, ventas, efectivo y Glovo.
>    - **Franquicias:** Z y ventas.
>    - **Cada grupo con `faltan`:** enseñar «Falta [tienda]».
>    - **Las cuentas las hace la base de datos;** la pantalla no suma.
> 4. **Dónde está ahora cada cosa del panel:**
>    - **Avisos** al almacén y a las tiendas: en el botón «Avisos» de abajo (§9.9).
>    - **Peticiones de las tiendas:** solo en «Preparar reparto» / «Preparar envío» (§9.16), fuera del menú «Tiendas» (§9.17).
>    - **Cierres de caja:** en el menú «Tiendas» (con los totales) y en el dashboard de cada tienda (`resumen_tienda().cierre_caja`, §9.24).
>    - **Personas** (§9.8), **Incidencias** (§9.17, con «Cerrar» y las decisiones de los atascados), **Días cerrados** (§9.9) y **Vídeos**: en el menú «Tiendas».

> **Cambios en 1.21 (Tarea 32) — para Lovable: el panel de Administración por centro.** Solo se añade (§9.19 y el apartado nuevo §9.24). 🧪 = solo en pruebas.
> 1. **Selector arriba del panel:** `tiendas().centros`, en este orden: Almacén · Bilbao · Algorta · Barakaldo · Basauri · Portugalete · Donosti · Rentería (Durango, la última, cuando abra). Cada uno con `tipo` (`"almacen"` | `"tienda"`) y `va_en` (`"reparto"` | `"envio"`; `null` en el almacén). `tiendas().tiendas` no cambia (el desplegable de los avisos).
> 2. **Almacén:** el panel de siempre, con `estado_actual()` (§4.3). No cambia nada.
> 3. **Una tienda:** **`resumen_tienda({ tienda_id, fecha? })`** (hoy por defecto). Las mismas secciones que el almacén donde se pueda: quién está y quién ha estado, las tareas del día (el objeto tarea de la tienda, §9.2, con «hecha por» y la hora de fin) y cuántas van, la bolsa y la reposición (o los envíos), lo abierto (incidencias, atascados, avisos sin leer, peticiones y pedidos) y el cierre de caja. **Solo lee:** abrirlo no cambia nada en la tienda. Si ese día no abre, `abre: false` y `motivo`.
> 4. **Las ventas**, con el bloque 2.

> **Cambios en 1.20 (Tarea 29d) — para Lovable: «Calcular» solo con la hoja.** Nada cambia de forma. 🧪 = solo en pruebas.
> 1. **`guardar_reparto`** (§3.14), en el reparto y en el envío: `en_almacen` de cada referencia es **la cifra de la hoja leída al pulsar «Calcular»**, tal cual (`ESTADO_DEL_SISTEMA.md` R1c v1.58). Ya no suma lo producido ni resta lo salido desde el recuento, y el envío ya no aparta el reparto de hoy: `apartado_reparto` es siempre 0. La pantalla no tiene que cambiar nada; si enseña «apartado para el reparto», ya no saldrá.
> 2. **La hoja tiene que estar al día al calcular.** Con 0 en la hoja y sin granel, sale lo de siempre: en el reparto, «quitar o coger de otra tienda» (§3.19); en el envío, `SIN_GRANEL`.
> 3. **No cambia:** el «coge / haz» de los pedidos, la lista del +35 % (`lista_stock`) y las cajas en camino siguen con el almacén ahora (punto 6 de 1.3).
> 4. **`pegar_reparto` ya no existe** (§3.8; **orden del propietario**, 04/11/2026): si alguna pantalla la llamaba todavía, que use `catalogo` + `guardar_reparto`.

> **Cambios en 1.19 (Tarea 31) — para Lovable: productos atascados.** Solo se añade (§3.11, §9.1, §9.2, §9.15 a §9.17 y el apartado nuevo §9.23). 🧪 = solo en pruebas.
> 1. **Tableta, el martes** (§9.23): tarea «Revisa los productos atascados» (`tipo: "atascados"`), por la mañana (Bilbao alterna), en todas las tiendas, franquicias incluidas. Lista de `productos_tienda()` con su formato y − y + (cajas), nota opcional por producto; se guarda con **`revisar_atascados`**. Lista vacía = «Nada atascado esta semana».
> 2. **Tableta, las ofertas:** **`tienda_hoy().ofertas_atascados`**, todo el martes: «Basauri tiene 3 cajas de V2 4g que no se mueven: ¿las quieres?» con el botón **«Las quiero»** (`querer_atascado`). Se lo lleva la primera; a las demás les sale «Ya lo ha pedido [tienda].» y deja de salir.
> 3. **Tableta, lo suyo:** **`tienda_hoy().atascados`** (lo que ha apuntado, con `estado_texto`), **`atascados_pedidos`** (lo que ha pedido a otras) y **`promociones`** (las abiertas, con el botón **«Ya no queda»**, `ya_no_queda`). Los avisos («Prepara N de Y para recogida», «Promoción de …») llegan en `avisos`, como siempre.
> 4. **Panel de Administración:** los atascados llegan a **`incidencias_tiendas()`** como incidencias abiertas (`opcion: "atascado"`) con el objeto **`atascado`** y sus **`decisiones`**: en las propias, al acabar el martes si nadie lo ha pedido («promoción» o «al almacén»); en las franquicias y Durango, en el momento («promoción» o «recogida»). Se decide con **`decidir_atascado`** (la promoción, con el texto que escribe Administración). No usar «Cerrar» para estas.
> 5. **Operario:** la recogida le llega como incidencia abierta (`opcion: "recogida_atascado"`, §3.11), **sin hora y sin tocar el reparto**: «Recoge 3 cajas de V2 4g en Basauri y llévalo a Portugalete». La cierra al entregarlo con `cerrar_incidencia`, como las demás. Si lo ha pedido una tienda que recibe por envío, al cerrarla queda como petición para su siguiente envío (§9.16, `tipo: "atascado"`).

> **Cambios en 1.18 (Tarea 30c) — para Lovable: pedidos de cliente para todas las tiendas (por envío y desde la tableta).** Solo se añade. 🧪 = solo en pruebas.
> 1. **«Pedido de cliente» (almacén y Administración):** la lista de tiendas para «Recoger en tienda» es **`catalogo().tiendas.pedido`** (§3.13): las del reparto y, además, **Donosti y Rentería** (y Durango cuando abra), con `va_en: "reparto" | "envio"`. Las que van por envío esperan al siguiente envío a Gipuzkoa (o a Durango).
> 2. **El pedido** (§3.17) trae `va_en`, `pedido_en_tienda` (si lo apuntó una tienda, cuál) y `pedido_por` (quién estaba en el turno), y `estado_texto` ya dice «Va en el próximo envío a Donosti» / «En el envío del 16/12: por preparar» / «Preparado: va en el envío del 16/12».
> 3. **En el almacén** (§3.2): en «Revisa si toca envío…», **`tarea.aviso`**: «Hay N pedidos de cliente esperando envío a Gipuzkoa» (mostrarlo bien a la vista; `null` en las demás tareas). En el envío, la tarea propia «Hay un pedido de cliente para enviar a [tienda] · [cliente]» (con su «coge / haz», como en el reparto) y la caja aparte «Pedido de cliente · [cliente] · [tienda]».
> 4. **En la tableta** (§9.22): botón **«Pedido de cliente»** en todas las tiendas, franquicias incluidas: nombre del cliente y productos con su formato (con − y +) de **`productos_tienda()`, que ahora trae `formatos`**; se guarda con **`crear_pedido_tienda`**. Es para recoger en esa tienda, nunca por Nacex. **`tienda_hoy().pedidos`**: los pedidos para recoger en la tienda con su `estado_texto`.
> 5. **«Envíos»** (§9.21): cada pedido trae `tienda` (en el envío a Gipuzkoa, Donosti o Rentería).

> **Cambios en 1.17 (Tarea 30b) — para Lovable: «Envíos» y el cierre de caja corto de las franquicias.** Solo se añade (§9.1, §9.14, §9.21). 🧪 = solo en pruebas.
> 1. **Pestaña «Envíos»** arriba, junto a «Avisos», en las tiendas que reciben por envío (hoy **Rentería y Durango**; Donosti no, porque el envío a Gipuzkoa va entero a Rentería, que es quien lo confirma): `tienda_hoy().envios` y, para el número de la pestaña, `tienda_hoy().envios_sin_confirmar`. Enseñar la pestaña solo si hay algo en `envios` o `envios_sin_confirmar > 0`.
> 2. Cada envío sale **desde el día siguiente a prepararlo** (cuando el operario termina «Prepara el envío aprobado», entre semana o el viernes, vaya quien vaya al reparto), con **lo marcado al meterlo en la caja** (como la bolsa) y la hora de preparado (`preparado`). **Sigue ahí hasta confirmarlo** con `confirmar_envio`: «Todo bien» o «Falta algo» (eligiendo qué y cuánto, como la reposición; llega a Administración como incidencia abierta). **Al confirmarlo desaparece en el momento.** No es una tarea con hora.
> 3. **Cierre de caja corto** (Donosti y Rentería): tarea «Cierre de caja» 10 minutos antes de cerrar con un punto `pide: "cierre_caja_corto"`: pedir solo **la Z y el nº de ventas** y llamar a `cerrar_caja({ elemento_id, z, ventas })`. Las propias (Durango incluida) siguen con su «Cierre del día» completo (`pide: "cierre_caja"`).
> 4. `cierres_caja()` trae `efectivo` y `glovo` vacíos (`null`) en los cierres cortos.

> **Cambios en 1.16 (Tarea 30) — para Lovable: incidencias de tienda.** Solo se añade (§9.1 y §9.20). 🧪 = solo en pruebas.
> 1. **Botón «Incidencia»** en la tableta: las opciones de esa tienda vienen en **`tienda_hoy().opciones_incidencia`** (en las propias: «Material de tienda», «Me quedo sin producto», «Descuadre de stock o de caja», «Comentario de cliente» y «Otros»; en Donosti y Rentería, solo «Otros», un cuadro de texto libre). Pintar solo las que vengan. Sin foto ni urgencia.
> 2. **«Material de tienda»** es lo de siempre: `pedir_material` (§9.15). Las demás, **`crear_incidencia_tienda`** (§9.20).
> 3. **«Me quedo sin producto»:** enseñar el botón de **llamar a Administración** (`mi_perfil().telefono_administracion`) y, además, elegir el producto de `productos_tienda()` (nota opcional, por ejemplo el formato): queda apuntado.
> 4. **`tienda_hoy().incidencias`:** las de la tienda abiertas y las cerradas hoy, con `estado_texto` («Abierta» / «Resuelta por Administración: [nota]»).
> 5. **Administración:** llegan a `incidencias_tiendas()` (§9.17) como incidencias abiertas, con su `opcion`, y se cierran con `cerrar_incidencia_tienda`. No hay que cambiar nada.
> 6. El pendiente de §9.11 («Recibe la bolsa» no enseña la lista) ya está en 1.15.

> **Cambios en 1.15 (Tarea 29b) — para Lovable: el aviso de salida solo cuando toca y «Recibe la bolsa» sin lista.** Nada cambia de forma. 🧪 = solo en pruebas.
> 1. **`tarea_activa().aviso_salida`** (§3.2) solo sale antes de que salga el reparto, dentro del turno y con las bolsas de hoy disponibles. Por la tarde, o con el reparto ya fuera, es `null` (el 03/11 salía a las 19:33).
> 2. **`retrasar_salida`** (§3.6): con el reparto ya fuera, `ESTADO_NO_VALIDO` («El reparto ya ha salido.») y no mueve nada. Mostrar el mensaje.
> 3. **«Recibe la bolsa»** (§9.11): la pantalla **no enseña la lista** de lo que trae; solo los dos puntos. La lista se enseña en «Coloca y apunta la reposición» (§9.12). Decisión del propietario (03/11/2026; `ESTADO_DEL_SISTEMA.md` E2-8). La base de datos no cambia: `bolsa` sigue viniendo en las dos.

> **Cambios en 1.14 (Tarea 29) — para Lovable: la ventana de conflicto al crear una tarea de Administración y los avisos del almacén a las tiendas** (`ESTADO_DEL_SISTEMA.md` §6.4 v1.46 y E2-8 v1.47). Solo se añade; lo que ya funciona sigue igual. 🧪 = solo en pruebas.
> 1. **Sin falsa alarma** (§4.1): una tarea **no urgente y sin hora límite** ya no da `CONFLICTO`; se crea y el `encaje` dice cuándo saldrá («Cuando termine lo del reparto, las obligatorias y lo que tiene hora.»).
> 2. **La ventana de conflicto pregunta primero por la tarea nueva** (§4.1): tres botones, «Para mañana» (`{ "accion": "nueva_manana" }`), «Que la haga después» (`{ "accion": "nueva_despues" }`) y «No crearla» (`{ "accion": "no_crear" }`). Mover otra tarea queda aparte, con su nombre bien a la vista («Pasar «X» a mañana»…).
> 3. **Lo del reparto y el envío de hoy no se mueve:** en `obligatorias_en_riesgo`, cada una trae **`se_puede_mover`**; ofrecer mover (`despues`, `manana`, `cancelar`) **solo las que tienen `true`**. Si llega una con `false`, `DATOS_NO_VALIDOS`.
> 4. **Avisos del almacén a las tiendas** (§9.9): el operario también puede mandar avisos con `crear_aviso_tienda` (a una tienda o a todas); para elegir la tienda, **`tiendas()`** (§9.19). Solo mandar: no gestiona personas, días cerrados ni cancela. Cada aviso trae **`de`: «Almacén» o «Administración»**, en la tienda (`tienda_hoy().avisos`) y en `avisos_tiendas()`.
> 5. **Numeración:** la tercera parte de tiendas (incidencias, atascados, panel y resumen del día), que antes se llamaba «Tarea 29», es la **Tarea 30**.
> 6. **Respuestas del propietario en el PR #28** (03/11/2026):
>    - **No se mueve nada de lo que sale hoy** (§4.1): además de lo del reparto, los pedidos de cliente (para la tienda y por Nacex) y lo de Nacex traen `se_puede_mover: false`.
>    - **Bolsas justo después de la producción del reparto** (§3.2): con la producción hecha, solo salen las bolsas (y los pedidos de cliente para la tienda) hasta terminarlas; lo urgente y lo que tiene hora esperan. La salida no sale sin las bolsas.
>    - **`tarea_activa().aviso_salida`** (§3.2): si llega la hora de salida y las bolsas no están, la pantalla muestra el aviso con «Retrasar 15 min» y «Retrasar 30 min» (`retrasar_salida`, §3.6). `null` si no hace falta.
>    - **La bolsa de la tienda** (§9.11): trae lo que el operario ha marcado como metido en ella; lo que no se ha marcado no aparece.
>    - **El operario ve y cancela sus avisos a las tiendas** (§9.9): `avisos_tiendas()` le da los que ha mandado él, y `cancelar_aviso_almacen` cancela solo esos.

> **Cambios en 1.13 (Tarea 28) — para Lovable: la tableta de las tiendas (segunda parte).** Solo se añaden campos y funciones (§9.11 a §9.18); lo de antes no cambia. Corrección: lo de tiendas (🧪) no pasa a producción al fusionar, sino cuando lo apruebe el propietario.
> 1. **«Recibe la bolsa del reparto»** (§9.11): sale sola cuando sale el reparto, en las tiendas con parada, con la hora de salida y **lo que trae la bolsa** (`bolsa`: productos, peticiones y pedidos de cliente). Dos puntos: «Bolsa recibida» (un toque; las demás tiendas lo ven) y «Bolsa de ayer entregada con X € en efectivo» (un toque = X; otra cantidad, con `entregar_efectivo` y el porqué; sin cierre anterior, pide la cantidad).
> 2. **«Coloca y apunta la reposición»** (§9.12): sale al terminar «Recibe la bolsa», con la misma lista. `apuntar_reposicion(tarea_id)` = «Reposición metida, todo bien»; con `faltan` = «Falta algo» (llega a Administración como incidencia abierta).
> 3. **Por dónde va el reparto** (§9.13): `tienda_hoy().reparto` con `texto` listo para mostrar («Ha salido a las 10:50» / «Ha pasado por Basauri a las 11:20 (parada 2 de 3)») y las paradas.
> 4. **Cierre de caja** (§9.14): el «Cierre del día» tiene un punto más, `pide: "cierre_caja"`: Z, nº de ventas, efectivo y Glovo con `cerrar_caja`.
> 5. **Muestras y material** (§9.15): «Revisa las muestras» (jueves por la mañana; también Donosti y Rentería) con la lista de `productos_tienda()`: **solo el producto, sin formato** (al tocarlo cuenta 1; − y + para cambiar la cantidad); material, en cualquier momento, con `pedir_material`. Se ven en `tienda_hoy().peticiones` con su estado («Va en el reparto de hoy»).
> 6. **Pantalla del almacén y de Administración, «Preparar reparto» y «Preparar envío»** (§9.16): al abrirla, `peticiones_tiendas_pendientes(tipo)` y **poner cada `texto` en la casilla de peticiones especiales de su `destino_id`** (se pueden cambiar o quitar). Junto a cada una, **solo para Administración**, un botón **«No va»** (`descartar_peticion_tienda`). `guardar_reparto` no cambia: al guardar, las que van quedan atendidas. Para Eder, nada más.
> 7. **Administración** (§9.17): `cierres_caja`, `incidencias_tiendas` y `cerrar_incidencia_tienda`; y en «Tiendas», la lista de peticiones pendientes (`peticiones_tiendas_pendientes`) con «No va» (`descartar_peticion_tienda`, motivo opcional).
> 8. **Errores nuevos** (§9.18): `FALTAN_DATOS` (con `pide`) y `MOTIVO_OBLIGATORIO` en el efectivo.

> **Cambios en 1.12 (Tarea 27) — para Lovable: la tableta de las tiendas (primera parte).** Solo se añaden cosas: un rol nuevo (`tienda`), funciones nuevas (§9) y un tipo de elemento nuevo (`punto`). Lo del almacén y lo de Administración que ya existía no cambia.
> 1. **Entrar:** cada tienda entra con **su cuenta de Google** (una por tienda). `mi_perfil().rol` es **`"tienda"`** y `centro` es su tienda: la pantalla abre la tableta de la tienda. Una tienda **no puede** usar las funciones del almacén ni las de Administración (`NO_AUTORIZADO`), ni ve sus datos.
> 2. **Pantalla de la tienda (§9.1 a §9.7):** todo sale de **`tienda_hoy()`**: horario, quién está, los nombres para elegir, los avisos de Administración y la lista del día con sus puntos. Al empezar el turno se elige el nombre (`empezar_turno`): ese nombre es el «hecha por» de lo que se marque. Cada tarea de puntos se hace tocando sus puntos (`marcar_punto`); la de cristales, con «Hecho» (`terminar_tarea_tienda`); el vídeo, con `compartir_video`. Los avisos se cierran con `marcar_aviso_leido`. La lista de vídeos de todas las tiendas: `videos_semana()`.
> 3. **Horas orientativas:** cada tarea trae su `hora` («10:50»). Antes de esa hora no se puede marcar (`se_puede_marcar: false`; si se intenta, `TODAVIA_NO`). No hay avisos de retraso. Al cerrar la tienda, lo que quedó sin hacer sale `no_hecha: true` y **no pasa al día siguiente**.
> 4. **Administración (§9.8 y §9.9):** los nombres de cada tienda (`personas_tienda`, `guardar_persona_tienda`), los días cerrados de una tienda o de todas (`marcar_dia_cerrado`, `dias_cerrados`) y los avisos a las tiendas (`crear_aviso_tienda`, `avisos_tiendas`; se cancelan con `cancelar_aviso_almacen`, §3.21).
> 5. **En directo:** la tableta se suscribe a `tareas` y `tarea_elementos` sin filtro (solo recibe lo de su tienda) y, ante cualquier cambio, vuelve a pedir `tienda_hoy()`. Además refresca cada minuto y al volver a la pestaña: las tareas se pueden marcar al llegar su hora sin que cambie nada en la base de datos.
> 6. **Errores nuevos** (§9.10): `TODAVIA_NO`, `SIN_PERSONA`, `YA_COMPARTIDO` y `FECHA_PASADA`. `SIN_JORNADA` también sale en la tienda («Hoy la tienda no abre.»).

> **Cambios en 1.11 (Tarea 25) — para Lovable: ya hay producción.** No cambia ninguna función. §7.1 trae los dos entornos: **pruebas** (donde se prueba todo) y **producción** (la que usarán el almacén y las tiendas), cada uno con su URL y su clave pública. Las dos bases tienen las mismas funciones y responden igual; solo cambian la dirección, la clave y los datos.

> **Cambios en 1.10 (Tarea 24) — para Lovable: quién hizo cada tarea y nada fuera del turno** (`ESTADO_DEL_SISTEMA.md` v1.39). Solo se añade un campo y cambia un comportamiento.
> 1. **`estado_actual().hoy`** (§4.3): cada tarea trae **`hecha_por`**, el nombre de quien la cerró («Prepara el reparto» la cierra quien guarda el reparto, aunque sea Administración). `null` si no está hecha. Para enseñarlo en «Hoy» junto a la hora de fin.
> 2. **`tarea_activa()`** (§3.2): **fuera del turno no sale ninguna tarea** (`tarea: null`, «Ahora no hay nada pendiente»), salvo la que esté **en curso**, que se puede terminar. Al terminarla fuera del turno, `tarea` pasa a `null` y `siguiente` dice lo del siguiente turno. Lo pendiente vuelve a salir al empezar el turno. La pantalla no cambia.
> 3. **Fin del turno** (§3.2, §4.3, §4.4): al acabar cada turno, una tarea **no obligatoria** que quedó en curso (+35 %, compras, «Orden y limpieza», lo de Administración sin hora…) **se pausa sola**: vuelve a `pendiente` con lo hecho guardado. En «Hoy» sale como interrupción con `por: "Fin del turno"` (y `siguio_a_las` al retomarla); en el cierre, con el motivo «Sin terminar: fin del turno». Las obligatorias siguen en curso para terminarlas. **Lo que tenía entre manos se puede terminar** después de la pausa: marcar la referencia (si era la última, la tarea queda hecha) o pulsar «Terminada» funcionan como siempre, pero la tarea no vuelve a ponerse en curso; `tarea_activa().tarea` sigue en `null` hasta el siguiente turno. La pantalla no cambia.

> **Cambios en 1.9 (Tarea 23) — para Lovable: cuatro arreglos tras la prueba del 02/11** (`ESTADO_DEL_SISTEMA.md` v1.38). No cambia la forma de nada; cambian un comportamiento y un orden.
> 1. **`guardar_reparto`** (§3.14): pulsar **«Calcular» con el mismo reparto vuelve a calcular** la producción y las bolsas con la hoja de ese momento, conservando lo hecho y lo decidido (como cualquier modificación). **Ya no existe el aviso `REPARTO_SIN_CAMBIOS`**: la respuesta es la normal (con `sustituye_a`). Repetir la misma petición (mismo `id_cliente`, el mismo toque) sigue devolviendo lo guardado con `REPARTO_YA_GUARDADO`. Cada «Calcular» es una petición nueva: un `id_cliente` nuevo.
> 2. **`estado_actual().hoy`** (§4.3): ahora va **primero lo hecho y lo que está en curso, en el orden en que se empezó**, y después lo pendiente, en el orden de siempre. Los campos son los mismos.
> 3. **`mi_perfil().quien_sale_opciones`** (§3.1): el nombre de Administración es el de la ficha de `administracion_por_defecto` (en pruebas, Asier). Sin cambios para la pantalla.
> 4. **Lo primero de la mañana** (§3.2 `tarea_activa`, §4.1 `crear_tarea_admin`): mientras falten ese día la revisión inicial, «Prepara el reparto», la producción del reparto, las bolsas y la preparación del envío del viernes (las que haya), y antes de que empiece el turno de tarde, no sale ninguna otra tarea, se haya creado ese día o el anterior (Administración, arrastradas, +35 %, compras, incidencias…). Sí entran lo urgente (mercancía, problemas, urgentes de Administración), lo que tiene hora fija, lo de Administración con hora límite y los pedidos de tienda. En los huecos de espera sale «Orden y limpieza». El `encaje` de una tarea de Administración no urgente y sin hora lo dice: «Cuando termine lo del reparto, las obligatorias y lo que tiene hora.».

> **Cambios en 1.8 (Tarea 22) — para Lovable: incidencias nuevas, lista de compras y avisos de Administración** (`ESTADO_DEL_SISTEMA.md` v1.36, §6.6 y §7). Solo se añaden campos y funciones.
> 1. **Botón Incidencia, tres opciones** (§3.11): `comprar` (elige de `compras_lista()` y manda su `compra_id`; «Otra cosa» = sin `compra_id`, con `descripcion`), `varios` (`descripcion`, `quien`, `importancia`) y `bloqueado` (como siempre). `crear_incidencia` gana el parámetro `compra_id` (y `descripcion` ya no es obligatoria con `comprar` de la lista). Las opciones de antes (`llega_mercancia`, `recogida_nacex`, `corregir`, `pedir_comprar`, `pedido_cliente`) ya no se ofrecen en la pantalla, pero se siguen aceptando.
> 2. **Compra por internet:** su tarea («Compra: [nombre]») trae **`enlace`** (nuevo en el objeto tarea, §3.2; `null` en las demás): abrirlo. Al hacerla, la incidencia queda «Pedido, esperando a que llegue». **En una tienda:** «Ve a comprar [nombre] a [sitio]», con la dirección en `porque`; al hacerla, se cierra. **Lo pide Administración** u «otra cosa»: sin tarea, correo en el momento y «Esperando a Administración».
> 3. **Lista de compras** (§3.20): `compras_lista()` (operario y Administración) y `guardar_compra(...)` (solo Administración: añadir, cambiar y quitar = `activo: false`). Para «Lista de compras» del panel.
> 4. **Avisos para el almacén** (§3.21): Administración los crea con `crear_aviso_almacen(id_cliente, fecha, texto, contacto?)` («Aviso para el almacén»: día, texto y, si quiere, un contacto) y los cancela con `cancelar_aviso_almacen(aviso_id)`. Los ve en **`estado_actual().avisos_almacen`**. Al operario, desde su día, le salen arriba en **`tarea_activa().avisos: [{ id, texto, contacto, fecha }]`** y en sus incidencias abiertas («Aviso de Administración»); los cierra con `cerrar_incidencia` como las demás. No son tareas.
> 5. **Botón rojo:** `tarea_activa().incidencias_abiertas` ya cuenta también los avisos (desde su día).

> **Cambios en 1.7 (Tarea 21) — para Lovable: interrupciones, cajas y minutos trabajados en «Hoy»** (`ESTADO_DEL_SISTEMA.md` v1.35, §8 Inicio, punto 4). Solo se añaden campos; nada cambia de forma.
> 1. **`estado_actual().hoy`** (§4.3): cada tarea trae **`interrupciones: [{ a_las, por, siguio_a_las }]`**, en orden: a qué hora la interrumpió otra tarea (con hora o urgente), el título de esa tarea y cuándo siguió (`null` si aún no se ha retomado). Lista vacía si no hubo. Se muestra aunque la tarea siga pendiente: «Interrumpida a las 10:45 por «Salida del reparto»» y, si se retoma, «siguió a las 12:05».
> 2. En las tareas de producción (producción del reparto, +35 % y pedidos de cliente: las que tienen referencias que producir): **`cajas: { hechas, total }`** y **`minutos_trabajados`** (todo el tiempo que la tarea ha estado en marcha, también entre un producto y otro, sin lo que estuvo interrumpida por otra tarea, como la salida y la ruta; si está en curso, hasta ahora; decisión del propietario, 30/10/2026). Para «21 de 43 cajas · 52 min». En las demás tareas, los dos son `null`.
> 3. `iniciada_en`, `terminada_en` y `minutos` (de inicio a fin, con la ruta incluida) siguen igual.

> **Tarea 20 (30/10) — sin cambios para Lovable:** la limpieza de resinas del viernes sale después de preparar el reparto, su producción, los pedidos de cliente (tienda y Nacex), sus bolsas, el envío y el +35 %, y antes de las 12:45; `tarea_activa` la da sola cuando toca. La auditoría avisa si el reparto o el envío aceptado hoy no tiene sus tareas.

> **Tarea 19 (29/10) — sin cambios para Lovable:** nueva función interna `motor.auditoria()` (§5) para las revisiones del coordinador (`docs/AUDITORIA.md`).

> **Tarea 18 (29/10) — sin cambios en los contratos:** las funciones del servidor ya no responden 500 después de guardar cuando llaman a una función de la base de datos que no devuelve nada (`guardar_reparto` era la que lo hacía); la respuesta es la de este documento.

> **Cambios en 1.6 (Tarea 17) — para Lovable: envío sin granel** (`ESTADO_DEL_SISTEMA.md` v1.31, §5 R1e, el punto del envío).
> 1. **`guardar_reparto` con `tipo: "envio"`** (§3.14), al pulsar «Calcular» en «Preparar envío» o «Modificar envío»: si algo hay que hacerlo y no tiene granel, **no se guarda nada** y responde el error nuevo **`SIN_GRANEL`**, con `mensaje` (una línea por referencia) y `referencias: [{ destino_id, destino, producto, formato, pedido, hay, mensaje }]`.
> 2. La pantalla muestra cada referencia con su `mensaje` («SOUR DIESEL 4g: pides 5, en el almacén hay 3 cajas y no hay granel para hacer las otras 2.») y dos botones: **«Dejarlo en N»** (pone esa línea en `hay`) o **«Quitarlo»** (la pone a 0). Si `hay` es 0, solo «Quitarlo». Después vuelve a calcular (puede ser con el mismo `id_cliente`: no se había guardado nada).
> 3. El reparto no cambia (sigue con R1e en la producción, versión 1.5). En el envío no existe «cogerlo de otra tienda».

> **Cambios en 1.5 (Tarea 16) — para Lovable: producto sin granel en el reparto** (`ESTADO_DEL_SISTEMA.md` v1.30, §5 R1e). Solo se añaden campos y una función.
> 1. **«Producción del reparto»** (`tarea_activa`, §3.2): una referencia que hay que hacer y no tiene granel trae `sin_granel: true`, `para` (las tiendas que la reciben y cuántas les faltan), `tiendas_con_stock` (las demás tiendas del reparto con cajas, según PRINCIPAL), `resuelto` y `decisiones`. Al elegirla, en vez de «Haz N», el aviso con dos opciones por tienda: **Quitarlo** o **Cogerlo de otra tienda** (elegir la tienda, viendo cuántas tiene cada una).
> 2. **`resolver_sin_granel(elemento_id, decisiones)`** (nueva, §3.19, operario): guarda la decisión. La referencia queda hecha sin producir y la tarea sigue como siempre.
> 3. **Bolsas** (§3.2 y §3.5): en la tienda que recibe de otra tienda, un elemento nuevo **`tipo: "llamada"`** con su `texto` («Llama a Algorta para que prepare 2 BZ1 4g para su retirada»). Se muestra y se marca como una petición especial (`marcar_cajas` con 1 o 0); la tienda no está completa sin él. Lo quitado o de otra tienda ya no va en la bolsa.
> 4. **`reparto_de_hoy`** (en `tarea_activa` y en `estado_actual`) trae **`paradas: [{ origen, destino, producto, formato, cantidad, texto }]`** con «Recoge 2 BZ1 4g en Algorta y déjalas en Portugalete»: en «Salida del reparto» si sale el operario y en el panel si sale Administración. No es una tarea.
> 5. **Texto para WhatsApp** (`guardar_reparto`, `reparto_de_hoy_detalle` e histórico): lo quitado ya no sale y lo de otra tienda dice «2x BZ1 4g (de Algorta)». Si ya se había copiado, hay que volver a copiarlo. En `reparto_de_hoy_detalle.lineas`, lo quitado ya no cuenta y lo de otra tienda trae `de: [{ origen_id, origen, cantidad }]`.
> 6. «Hoy sales tú / Hoy sale [nombre]» en las tareas del reparto: ya está en `tarea_activa().jornada.sale`, con los nombres de `mi_perfil().quien_sale_opciones`. No hace falta nada nuevo.


> **Cambios en 1.4 (Tarea 15) — para Lovable: Inicio de Administración tras la prueba en el almacén** (`ESTADO_DEL_SISTEMA.md` v1.29, §5 R3 y R4, §8). Solo se añaden campos; nada cambia de forma.
> 1. **`estado_actual().hoy`** (§4.3): cada tarea trae también **`iniciada_en`**, **`terminada_en`** y **`minutos`** (de inicio a fin; hasta ahora si está en curso; `null` si no ha empezado). Para «Hoy» con hora de inicio, hora de fin y minutos.
> 2. **`estado_actual().tiempo_libre`** (nuevo): `{ veces, minutos }` de «Orden y limpieza» hoy (la que está en curso cuenta hasta ahora). Para el bloque «Tiempo libre».
> 3. **`estado_actual().cobertura_baja`** (nuevo, R4): `{ datos_leidos_en, productos: [{ producto, formato, total, necesidad_semana, semanas, motivo }], avisos }`, **solo** los productos con menos de 2 semanas, de menos a más semanas. Para «Productos con menos de 2 semanas», siempre a la vista; si `productos` está vacío, no hay ninguno por debajo. Viene de la última lectura de la hoja del reparto, el envío o la lista de stock (`datos_leidos_en`): abrir el panel no lee la hoja.
> 4. **`almacen_ahora`** sigue en `estado_actual`, pero el panel ya no lo muestra (decisión del propietario, 29/10/2026).
> 5. **`lista_stock`** (§3.9): el mini (**MINI 10g**) ya no sale en la lista; aparece en `excluidos`.


> **Cambios en 1.3 (Tarea 14) — para Lovable: almacén ahora y pedidos de tienda que activan el reparto** (`ESTADO_DEL_SISTEMA.md` v1.27, §5 R1c; decisión del propietario del 28/10/2026).
> 1. **`estado_actual`** (§4.3) trae un bloque nuevo, **`almacen_ahora`**, solo para mostrar: la hora del último recuento, la de la última lectura de la hoja, por referencia con movimiento desde el recuento `hoja`, `producido`, `salido` y `ahora`, y lo que va `en_camino` a cada tienda.
> 2. **`catalogo`** (§3.13) trae **`pedidos_cliente`**: los pedidos para recoger en tienda que van en el reparto de hoy. En «Preparar reparto» se muestran **marcados y fijos** en su tienda, con su `texto` («Pedido de Ane a tienda de Bilbao») y sus cajas; no se pueden quitar.
> 3. **`guardar_reparto`** (§3.14): si hay pedidos de tienda esperando, el reparto se puede guardar **sin productos** (solo con los pedidos). Sin pedidos, sigue haciendo falta al menos un producto.
> 4. **`terminar_tarea`** (§3.3): «Prepara el reparto» con un pedido de tienda esperando **no se cierra sin reparto**, ni con motivo: error nuevo **`PEDIDO_ESPERANDO_REPARTO`** (mostrar el mensaje y llevar a «Preparar reparto»).
> 5. **`guardar_pedido_cliente`** (§3.16): un pedido para recoger en tienda entra en el reparto de hoy mientras las bolsas no estén listas; si el reparto ya está guardado, entra al momento (sale con `estado: "por_preparar"` y su tarea aparece ya). La forma de la respuesta no cambia.
> 6. Los cálculos del reparto, el envío, el «coge / haz» y la lista del +35 % usan el **almacén ahora** (hoja + lo producido − lo salido desde el recuento) y las cajas en camino con hora (reparto hasta las 23:30, envío hasta las 11:59 del día siguiente). Las respuestas no cambian de forma; en `lista_stock`, el `motivo` explica lo hecho desde el recuento y lo que va en camino.


> **Cambios en 1.2 (Tarea 13) — para Lovable: peticiones especiales e histórico** (`ESTADO_DEL_SISTEMA.md` v1.26, §5 R1d y §8).
> 1. **Peticiones especiales en `guardar_reparto`** (§3.14): campo nuevo `peticiones: [{ destino_id, texto }]`, una por línea de la casilla «Peticiones especiales para [tienda]» (texto libre, 120 letras como máximo; las vacías se ignoran). Vale para el reparto y para el envío. La respuesta trae `peticiones` y el `texto_whatsapp` lleva «Además: …» tras los productos de cada tienda.
> 2. **En las bolsas** (§3.2): cada petición es un elemento con `tipo: "peticion"`, `texto` y `cantidad` 1, en la bolsa de su tienda después de las cajas. Mostrarlas bajo **«Además, mete:»**, una por una para tocarlas; se marcan con **`marcar_cajas(elemento_id, 1)`** (o 0 para desmarcar). La bolsa no se termina hasta tocarlas todas.
> 3. **`reparto_de_hoy_detalle`** (§3.15) devuelve también `peticiones`, para abrir «Modificar reparto» con las casillas rellenas.
> 4. **Histórico** (§4.5, solo Administración): **`historico_dia(fecha)`** (reparto y envío con quién salió, tiendas, cajas, peticiones y texto para WhatsApp; pedidos de cliente; cierres; tareas hechas y no hechas) e **`historico_dias(desde, hasta)`** (qué días tienen algo, para marcar el calendario). Solo consulta.


> **Cambios en 1.1 (Tarea 12) — para Lovable: pedidos de cliente con la lista** (`ESTADO_DEL_SISTEMA.md` v1.24, §5 R1b y R1c).
> 1. **`guardar_pedido_cliente(id_cliente, lineas, entrega, destino_id?, cliente, datos_envio?)`** (función del servidor, §3.16; operario y Administración): botón **«Pedido de cliente»**, con **la misma lista** que el reparto (`catalogo`, sin tienda en cada línea) y cómo se entrega: **recoger en tienda** (una de `catalogo().tiendas.reparto`) o **envío por Nacex** (se pegan los datos de envío tal cual).
> 2. **`pedidos_cliente_abiertos()`** (base de datos, §3.17; operario y Administración): los pedidos que siguen abiertos, con cliente, entrega, estado y fecha.
> 3. Recoger en tienda: va en el **siguiente reparto** y `guardar_reparto` lo asigna solo (§3.14, campo `pedidos_cliente`). En las bolsas, la tienda tiene **«Bolsa de reposición»** y aparte **«Pedido de cliente · [cliente]»**: cada elemento de bolsas trae el campo nuevo **`bolsa`** (§3.2). El operario tiene la tarea «Hay un pedido de cliente para dejar en [tienda] · [cliente]» **al terminar la producción del reparto**.
> 4. Nacex: el operario tiene «Prepara el pedido de cliente (Nacex) · [cliente]», con los **datos de envío en `porque`** (varias líneas: mostrarlas tal cual) y la lista. Entran hasta las **18:00** (el viernes, hasta las 10:45); después, al siguiente día de trabajo.
> 5. **«Coge / haz» al salir la tarea:** cuando al operario le sale la tarea del pedido (de tienda o de Nacex), cada referencia dice en `motivo` **«Coge N del almacén»** o **«Haz N»** (o las dos), calculado en ese momento con la última lectura de la hoja.
> 6. **`aplazar_pedido_nacex(pedido_id, motivo?)`** (base de datos, §3.18; operario y Administración): si por la producción un pedido de Nacex no llega a salir ese día, se pasa al día siguiente (botón en la tarea). Si queda sin hacer, pasa solo.
> 7. La opción `pedido_cliente` de `crear_incidencia` y `registrar_evento('pedido_cliente')` quedan **obsoletas para las pantallas** (siguen funcionando).
> 8. «Prepara el reparto» dice quién lo preparó por su nombre: «Reparto preparado por Asier».

> **Cambios en 1.0 (Tarea 10) — para Lovable: el reparto se prepara con una lista, ya no se pega texto** (`ESTADO_DEL_SISTEMA.md` v1.21, §5 R1).
> 1. **`catalogo()`** (función del servidor, §3.13): tiendas del reparto (Bilbao, Algorta, Barakaldo, Basauri, Portu) y del envío (Gipuzkoa, Durango), en ese orden, y las referencias de PRINCIPAL (producto + formato) en el orden de la hoja, con su categoría. Para montar la lista.
> 2. **`guardar_reparto(id_cliente, tipo, sale?, lineas)`** (función del servidor, §3.14): guarda el reparto o el envío preparado con la lista. Mismo cálculo y misma sustitución que antes; devuelve además `texto_whatsapp`, que la pantalla copia **tal cual** con un botón para pegarlo en el grupo (sin abreviar).
> 3. **`reparto_de_hoy_detalle(tipo)`** (base de datos, §3.15): las líneas del reparto (o envío) de hoy, para abrir «Modificar reparto» con la lista ya rellena, con su `texto_whatsapp` y quién sale.
> 4. La tarea del operario se llama **«Prepara el reparto»** (la clave sigue siendo `pegar_reparto`) y se cierra sola al guardarse un reparto, con el resultado «Reparto preparado» o «Reparto preparado por Administración».
> 5. **`pegar_reparto` queda obsoleta** (§3.8): sigue funcionando, pero las pantallas ya no la usan.

> **Cambios en 0.9 (Tarea 9) — para Lovable:** `estado_actual` trae también `reparto_de_hoy` (el mismo objeto que `tarea_activa`: `{ reparto_id, aceptado_en, pegado_por, pegado_por_nombre }` o `null`), para que el panel de Administración muestre «Pegar reparto» o «Modificar reparto». Nada más cambia.

> **Cambios en 0.8 (Tarea 8) — para Lovable:**
> 1. **Desplegable «¿Quién sale?» al pegar el reparto:** se manda en `pegar_reparto` como `sale` (`"operario"` | `"administracion"`) y **manda sobre la línea `SALE:`** del texto, que pasa a ser opcional. Si no coinciden, no es un error (queda anotado). Sin desplegable ni `SALE:`, sigue `FALTA_SALE`.
> 2. **Nueva función `cambiar_quien_sale(sale)`** (operario y Administración): cambia quién sale hoy sin volver a pegar el reparto. Si el mismo texto ya estaba pegado (`REPARTO_YA_PEGADO`) y solo cambia el desplegable, la pantalla llama a esta función.
> 3. **`mi_perfil`** trae `quien_sale_opciones: [{ valor: "administracion", nombre }, { valor: "operario", nombre }]` para rellenar el desplegable con los nombres.

> **Cambios en 0.7 (Tarea 7) — para Lovable:**
> 1. **Incidencias nuevas** (§3.11): `crear_incidencia(id_cliente, opcion, descripcion, quien?, importancia?, tarea_id?, tipo_problema?)`, `incidencias_abiertas()` y `cerrar_incidencia(incidencia_id, nota?)`. Botón **Incidencia** con seis opciones; «Estoy bloqueado» (`opcion: "bloqueado"`) es el flujo de problemas de siempre y sustituye al botón «Tengo un problema». Botón **Cerrar incidencias** con el número de abiertas.
> 2. **`tarea_activa`** trae además `reparto_de_hoy` (para «Pegar reparto» / «Modificar reparto»), `incidencias_abiertas` (número), `incidencia_en_curso` y `problemas_abiertos`: al recargar, la pantalla recupera todo de ahí (§3.2).
> 3. **`pegar_reparto`** también desde Administración (va a la jornada del operario por defecto). «Pega el reparto» se cierra sola al aceptarse el reparto; terminarla sin reparto pide motivo (`MOTIVO_OBLIGATORIO`).
> 4. **Nunca sin tarea:** si no queda nada, `tarea_activa` adelanta las fijas de la tarde y después «Orden y limpieza», que no se gasta. `tarea` solo es `null` fuera del turno.
> 5. `estado_actual` trae `incidencias_abiertas`; el cierre trae las incidencias con opción, quién, estado y tiempo.
> 6. `iniciar_incidencia` / `terminar_incidencia` y `registrar_evento` siguen funcionando igual, pero la pantalla nueva del operario usa `crear_incidencia`.

> **Cambios en 0.6 (Tarea 6):** en `crear_tarea_admin`, las obligatorias que ya han vencido sin hacerse ocupan tiempo (se restan del disponible) aunque no estén «en riesgo»; el objeto `conflicto` trae además `vencidas_min`. Nada más cambia para las pantallas.

> Esto es lo único que las pantallas (Lovable) pueden usar. Cualquier dato o función nueva se pide al coordinador (§11 de `ESTADO_DEL_SISTEMA.md`).
> **Para empezar las pantallas: §7 «Guía para las pantallas»** (conexión, inicio de sesión con Google, cómo llamar a cada función, tiempo real y errores).

---

## 1. Reglas comunes

- **Dos tipos de llamada:**
  - **Funciones de base de datos** (`supabase.rpc('nombre', {...})`): todo lo que no necesita Google Sheets.
  - **Funciones del servidor** (`supabase.functions.invoke('nombre', {...})`): las que leen Sheets (`catalogo`, `guardar_reparto`, `guardar_pedido_cliente` y `lista_stock`; `pegar_reparto` se borró en la Tarea 29d).
- Los **nombres de los parámetros** son los de este documento (ej. `supabase.rpc('iniciar_tarea', { tarea_id })`).
- Las pantallas usan **solo la clave pública** y la sesión del usuario. El rol se comprueba dentro de cada función; esconder un botón no da ni quita permisos.
- **Hora:** la decide el servidor. Las pantallas nunca envían «ahora».
- **Respuesta:** JSON. Si hay error: `{ "error": { "codigo": "...", "mensaje": "frase para mostrar" } }`. El mensaje está en castellano y se puede enseñar tal cual.
- **Reintentos:** las funciones que crean algo aceptan `id_cliente` (uuid generado por la pantalla). Repetir la misma llamada devuelve el mismo resultado sin duplicar.
- **Cambios en directo:** las pantallas se suscriben (Supabase Realtime) a `tareas` y `tarea_elementos` ✅; la base de datos solo les deja ver lo que su rol puede leer. Así una tarea nueva le aparece al Pixel durante el reparto (§6.7). Detalle en §7.4.

### Errores comunes a todas las funciones

| Código | Cuándo |
| --- | --- |
| `NO_AUTENTICADO` | Sin sesión. (Sin sesión, la API ni siquiera deja llamar a las funciones.) |
| `NO_AUTORIZADO` | El rol no puede usar esta función, o el usuario no tiene ficha de persona activa. |
| `NO_ENCONTRADO` | El id no existe o no es de ese usuario. |
| `ESTADO_NO_VALIDO` | La acción no tiene sentido en el estado actual (ej. terminar una tarea que no está en curso). |
| `DATOS_NO_VALIDOS` | Falta un campo obligatorio o tiene un valor no permitido. |
| `VARIEDADES_NECESARIAS` | (T-0024 · parte A, solo con `stock_almacen_activo` en `true`) `terminar_elemento` de unas cajas de categoría: hay que decir las variedades (§3.24). |

## 2. Resumen

| Función | Tipo | Operario | Administración | Estado |
| --- | --- | --- | --- | --- |
| `mi_perfil` | BD | ✔ | ✔ | ✅ Tarea 2 |
| `tarea_activa` | BD | ✔ | — | ✅ Tarea 2 |
| `iniciar_tarea` · `terminar_tarea` · `anotar_motivo` | BD | ✔ | — | ✅ Tarea 2 |
| `iniciar_elemento` · `terminar_elemento` · `marcar_cajas` | BD | ✔ | — | ✅ Tarea 3 |
| `anadir_tarea` | BD | ✔ | — | 🧪 T-0030 (§3.26) |
| `ventas_stock_tiendas` | BD | ✔ | ✔ | 🧪 T-0047 (§3.14 bis) |
| `marcar_caja_revisada` · `marcar_aviso_visto` · `prevision_stock` | BD | — | ✔ | 🧪 T-0046 (§9.17, §4.9 y §4.10) |
| `resolver_sin_granel` | BD | ✔ | — | ✅ Tarea 16 |
| `catalogo` · `guardar_reparto` | Servidor | ✔ | ✔ | ✅ Tarea 10 |
| `reparto_de_hoy_detalle` | BD | ✔ | ✔ | ✅ Tarea 10 |
| `lista_stock` | Servidor | ✔ | ✔ (consulta) | ✅ Tarea 3 |
| `pegar_reparto` (**obsoleta**, la sustituye `guardar_reparto`) | Servidor | ✔ | ✔ | ✅ Tarea 3 y 7 |
| `retrasar_salida` | BD | ✔ | — | ✅ Tarea 4 |
| `cambiar_quien_sale` | BD | ✔ | ✔ | ✅ Tarea 8 |
| `registrar_evento` | BD | ✔ | ✔ (solo `pedido_cliente`, obsoleto desde la Tarea 12) | ✅ Tarea 4 |
| `abrir_problema` · `problema_llamada` · `resolver_problema` | BD | ✔ | ✔ (`resolver_problema`) | ✅ Tarea 4 |
| `crear_incidencia` · `incidencias_abiertas` · `cerrar_incidencia` | BD | ✔ | — | ✅ Tarea 7 |
| `guardar_pedido_cliente` | Servidor | ✔ | ✔ | ✅ Tarea 12 |
| `pedidos_cliente_abiertos` · `aplazar_pedido_nacex` | BD | ✔ | ✔ | ✅ Tarea 12 |
| `iniciar_incidencia` · `terminar_incidencia` (las de antes) | BD | ✔ | — | ✅ Tarea 4 |
| `crear_tarea_admin` · `cancelar_tarea` · `estado_actual` | BD | — | ✔ | ✅ Tarea 4 (🧪 Tarea 29: conflictos, §4.1) |
| `historico_dia` · `historico_dias` | BD | — | ✔ | ✅ Tarea 13 |
| `cierre` · `cierres_recientes` | BD | — | ✔ | ✅ Tarea 4 |
| `catalogo_productos` · `guardar_categoria` · `guardar_formato` · `guardar_producto` · `guardar_pack` | BD | — | ✔ | 🧪 T-0020 · Tarea 48 (§4.6); cajas de producto fijo, T-0022 · Tarea 51; «Se pesa a granel», T-0023 · parte A; «Se fabrica con materias primas», T-0032 |
| `recuento_almacen` · `guardar_recuento_almacen` | BD | ✔ (con `stock_almacen_activo`) | — | 🧪 T-0023 · parte A (§3.23) |
| `materias_primas` · `guardar_materia_prima` · `ultimo_recuento_almacen` | BD | — | ✔ | 🧪 T-0023 · parte A (§4.7) |
| `generar_jornada` · `generar_cierre` · `enviar_correo` | Internas | — | — | ✅ |

Tiendas (Tarea 27, §9; columna «Tienda» = la cuenta de cada tienda):

| Función | Tipo | Tienda | Administración | Estado |
| --- | --- | --- | --- | --- |
| `mi_perfil` | BD | ✔ (`rol: "tienda"`) | ✔ | 🧪 Tarea 27 |
| `tienda_hoy` · `empezar_turno` · `marcar_punto` · `terminar_tarea_tienda` · `compartir_video` · `marcar_aviso_leido` | BD | ✔ | — | 🧪 Tarea 27 |
| `videos_semana` | BD | ✔ | ✔ | 🧪 Tarea 27 |
| `personas_tienda` | BD | ✔ (solo la suya) | ✔ | 🧪 Tarea 27 |
| `guardar_persona_tienda` · `marcar_dia_cerrado` · `dias_cerrados` · `avisos_tiendas` | BD | — | ✔ | 🧪 Tarea 27 |
| `crear_aviso_tienda` · `tiendas` | BD | — (operario ✔, Tarea 29) | ✔ | 🧪 Tareas 27 y 29 |
| `entregar_efectivo` · `cerrar_caja` · `apuntar_reposicion` · `revisar_muestras` · `pedir_material` | BD | ✔ | — | 🧪 Tarea 28 |
| `productos_tienda` | BD | ✔ | ✔ | 🧪 Tarea 28 |
| `peticiones_tiendas_pendientes` | BD | — (operario ✔) | ✔ | 🧪 Tarea 28 |
| `descartar_peticion_tienda` · `cierres_caja` · `incidencias_tiendas` · `cerrar_incidencia_tienda` | BD | — | ✔ | 🧪 Tarea 28 |
| `crear_incidencia_tienda` | BD | ✔ | — | 🧪 Tarea 30 |
| `confirmar_envio` | BD | ✔ | — | 🧪 Tarea 30b |
| `crear_pedido_tienda` | BD | ✔ | — | 🧪 Tarea 30c |
| `catalogo_venta` · `precio_venta` · `vender` · `mis_ventas` · `anular_venta` · `pedir_anulacion` · `pendientes_entregar` · `entregar_pendiente` | BD | ✔ (con `ventas_tienda_activa`) | — | 🧪 T-0021 · Tarea 49 (§9.27); cajas fijas de los packs, T-0022 · Tarea 51 |
| `solicitudes_ventas_pendientes` · `decidir_anulacion` | BD | — | ✔ | 🧪 T-0021 · Tarea 49 (§9.27) |
| `recuento_cajas` · `contar_cajas` · `terminar_recuento` · `cuadrar_caja` | BD | ✔ (con `ventas_tienda_activa`) | — | 🧪 T-0021 · Tarea 50 (§9.28) |
| Todas las del almacén y las de Administración de arriba | — | — (`NO_AUTORIZADO`) | — | 🧪 Tarea 27 |

## 3. Operario

### 3.1 `mi_perfil()` ✅
- **Salida:** `{ id, nombre, rol, centro: {id, nombre} | null, telefono_administracion, quien_sale_opciones }`
- `quien_sale_opciones` ✅ Tarea 8: `[{ "valor": "administracion", "nombre": "…" }, { "valor": "operario", "nombre": "…" }]`, con los nombres de las fichas (Administración y el operario por defecto), para el desplegable «¿Quién sale?». ✅ Tarea 23: la de Administración es la de `administracion_por_defecto` (configuración del entorno); si falta, la primera por orden alfabético, como antes.
- `telefono_administracion` alimenta el botón de llamada del Pixel (sale de la configuración del entorno; si no está, del teléfono de la ficha de Administración).
- Sin ficha de persona (cuenta que entró sin estar autorizada): `NO_AUTORIZADO`.

### 3.2 `tarea_activa()` ✅
Lo que muestra el Chromebook (y el Pixel). Si la jornada de hoy no existe, la genera (idempotente).
- **Entrada:** ninguna.
- **Salida:**
```json
{
  "jornada": { "id": "...", "fecha": "2026-11-03", "sale": "operario|administracion|null", "hay_envio": false },
  "pregunta": null,
  "tarea": {
    "id": "...", "clave": "produccion_reparto", "titulo": "...", "porque": null,
    "estado": "pendiente|en_curso", "origen": "plantilla|administracion|reparto|evento|problema",
    "obligatoria": true, "urgente": false, "contenido": "simple|produccion_reparto|bolsas|stock_35|recuento",
    "hora_programada": null, "hora_limite": "2026-11-03T09:45:00+00:00", "duracion_min": null,
    "arrastrada_de": null, "iniciada_en": null, "terminada_en": null, "enlace": null,
    "elementos": []
  },
  "siguiente": "Salida del reparto · 10:45",
  "reparto_de_hoy": { "reparto_id": "...", "aceptado_en": "2026-11-03T07:48:00+00:00", "pegado_por": "<persona_id>", "pegado_por_nombre": "Administración", "paradas": [] },
  "incidencias_abiertas": 2,
  "avisos": [ { "id": "...", "texto": "Voy al Casco Viejo y llevo yo la bolsa de Bilbao", "contacto": null, "fecha": "2026-11-03" } ],
  "incidencia_en_curso": { "id": "...", "opcion": "corregir", "descripcion": "...", "estado_texto": "En curso desde las 15:47", "minutos": 10, "...": "(objeto incidencia, §3.11)" },
  "problemas_abiertos": [ { "id": "...", "tarea_id": "...", "tarea": "Revisar el envío", "tipo": "no_encuentro", "descripcion": "...", "estado": "abierto|sin_respuesta", "llamadas": 0, "proxima_llamada_en": null } ],
  "turno": { "estado": "abierto", "turno": "tarde", "empezado_a_las": "15:28", "hora_fin": "18:30", "pasada_la_hora": true, "empezar": null, "mensaje": "Has terminado. Pulsa «Fin de turno»." }
}
```
- `jornada` es `null` si hoy no trabaja; `tarea` es `null` solo fuera del turno (antes de empezar o entre turnos).
- **`turno`** (Tarea 35 🧪) — el turno del operario, para los botones «Empezar turno» y «Fin de turno» (§3.22). `null` si hoy no trabaja.
  - **`estado`:** `"sin_empezar"`, `"abierto"` o `"terminado"` (los turnos de hoy, cerrados).
  - **`turno`:** `"manana"` o `"tarde"`: el abierto o, si no hay ninguno, el que empezaría.
  - **`empezado_a_las`** y **`hora_fin`:** «HH:MM». `hora_fin` es la de su horario.
  - **`pasada_la_hora`:** `true` si el turno abierto ya ha pasado su hora de fin.
  - **`empezar`:** el turno que empezaría «Empezar turno». Si no es `null`, se enseña el botón; si hay otro abierto, ese se cierra solo.
  - **`mensaje`:** lo que se enseña en lugar de la tarea, o `null`. Puede ser «Pulsa «Empezar turno» para empezar el turno de mañana.» (o «de tarde»), «Has terminado. Pulsa «Fin de turno».» o «Has cerrado los turnos de hoy.».
- **El turno lo abre y lo cierra el operario** (Tarea 35 🧪, propietario, 04/11/2026; **sustituye a «Fuera del turno» y «Fin del turno» de abajo**):
  - **Antes de «Empezar turno», ninguna tarea,** tampoco la que quedó en curso.
  - **Hasta «Fin de turno»** le siguen saliendo las tareas, también pasada su hora.
  - **Pasada su hora,** solo salen las obligatorias de ese turno que queden (el recuento) y lo obligatorio en curso. Lo no obligatorio (+35 %, compras, «Orden y limpieza», lo de Administración sin hora) se pausa al pedir la tarea, como en «Fin del turno», y espera al siguiente turno. Lo que tenía entre manos se puede marcar o terminar, pero no vuelve a ponerse en curso.
  - **Pasada su hora y sin nada obligatorio:** `tarea` es `null` y `turno.mensaje` dice «Has terminado. Pulsa «Fin de turno».». No sale «Orden y limpieza».
- **Fuera del turno** ✅ Tarea 24 (en pruebas, sustituido por la Tarea 35, arriba): antes de empezar, entre turnos y después del último, `tarea` es `null` aunque quede algo pendiente; solo sigue la tarea **en curso**, para poder terminarla (el recuento de las 12:45 terminado a las 13:04). Lo pendiente vuelve a salir al empezar el siguiente turno. Es la misma comprobación del horario (`horarios`) que usa «Nunca sin tarea».
- **Fin del turno** ✅ Tarea 24 (opción B del propietario): al generarse el cierre del turno, lo **no obligatorio** que quedó en curso pasa a `pendiente`, con lo hecho guardado y una pausa «Fin del turno» a la hora de fin del turno (los minutos trabajados se paran ahí). En el siguiente turno vuelve a salir por su prioridad; al final del día sigue su regla (el +35 % se recalcula, lo de Administración pasa a mañana). Las obligatorias siguen en curso. Fuera del turno, lo que tenía entre manos se puede marcar o terminar (`terminar_elemento`, `terminar_tarea`), pero no vuelve a ponerse en curso.
- **Lo que tiene hora entre dos referencias** (Tarea 37 🧪, propietario, 06/11/2026): al pedir la tarea activa, si la tarea en curso no es obligatoria y no tiene ninguna referencia empezada, se mira lo mismo que al terminar una referencia. Si ya toca algo de escalón 2–4 (un problema, lo urgente, lo que tiene hora: la salida, el recuento, Nacex), la tarea en curso se pausa con lo hecho y sale lo que toca. A mitad de una referencia, entra al terminarla; lo obligatorio en curso no se pausa. (`motor.pausar_si_toca`, la misma regla que usa `motor.tras_elemento`.)
- **Nunca sin tarea** (v1.17): si dentro del turno no queda nada disponible, se adelantan las tareas fijas de la tarde de ese día (minis el lunes, resinas el martes, control de materiales el jueves) y después «Orden y limpieza», que **no se gasta** (al terminarla vuelve a salir). Lo ligado a su hora (recuento, revisión del envío, Nacex, salida) espera a su hora.
- **Lo primero de la mañana** ✅ Tarea 23: mientras falten ese día la revisión inicial, «Prepara el reparto», la producción del reparto, las bolsas y la preparación del envío del viernes (las que haya), y antes del turno de tarde, solo salen esas, lo urgente (mercancía, problemas, urgentes de Administración), lo que tiene hora fija, lo de Administración con hora límite y los pedidos de tienda. Lo demás (Administración sin hora, arrastradas, +35 %, compras, incidencias, fijas de la tarde) espera; en los huecos sale «Orden y limpieza». (`motor.lo_primero_pendiente`, `motor.va_antes_que_lo_primero`.)
- **Bolsas justo después de la producción** (Tarea 29 🧪, propietario, 03/11/2026): con la producción del reparto hecha y las bolsas sin terminar, solo salen **las bolsas** (y los pedidos de cliente para la tienda, que van en ellas). Lo urgente, lo de Administración con hora y lo que tiene hora fija **esperan a que termine las bolsas**; solo las para un problema que abre el operario. «Salida del reparto» no sale hasta que las bolsas están hechas.
- **`aviso_salida`** (Tarea 29 🧪): si es la hora de salida y las bolsas aún no están (Tarea 29b 🧪: y además el reparto **aún no ha salido**, el operario está **en su turno** y las bolsas de hoy **ya están disponibles**), `{ "texto": "Es la hora de salida (10:45) y las bolsas no están listas: retrasa la salida.", "hora_salida": "10:45", "minutos": [15, 30] }`. Mostrarlo bien a la vista, con un botón por cada valor de `minutos` («Retrasar 15 min», «Retrasar 30 min») que llama a `retrasar_salida` (§3.6). Al retrasar, desaparece hasta la nueva hora. `null` en los demás casos.
- `reparto_de_hoy`: el reparto aceptado hoy (`null` si no hay). Con él, el botón de arriba dice «Modificar reparto» (abre la lista con `reparto_de_hoy_detalle`); sin él, «Preparar reparto».
- `reparto_de_hoy.paradas` ✅ Tarea 16 (R1e): `[{ tipo, origen_id, origen, destino_id, destino, producto, formato, cantidad, texto }]`, lo que quien hace la ruta tiene que recordar durante el reparto. Mostrar `texto` en «Salida del reparto» si sale el operario, a la vista todo el reparto y sin pulsar nada. Lista vacía si no hay. (También en `estado_actual().reparto_de_hoy`, para el panel si sale Administración.) Desde la Tarea 46 (T-0018), `tipo`:
  - `"sin_granel"`: lo que recoge en una tienda para dejarlo en otra (R1e, «Recoge 2 BZ1 4g en Algorta y déjalas en Portugalete»);
  - `"atascado"`: un atascado por recoger cuya incidencia de recogida sigue abierta, con el texto de esa incidencia («Recoge 1 caja de V2 4g en Basauri y llévalo a Bilbao»). Sale si la tienda de recogida tiene bolsa en el reparto de ese día y, si va a otra tienda del reparto, también esa (al almacén o a una tienda que recibe por envío, basta la de recogida); si no, espera al primer día en que se cumpla. `origen` es la tienda de recogida y `destino`, la tienda del reparto a la que va (`null` si va al almacén). Desaparece al cerrar la incidencia;
  - `"nacex"`: el viernes, si hay envío y sale el operario, lo que va a Nacex: «A la vuelta, pasa por Nacex a dejar el envío», «… el pedido de cliente» / «… los pedidos de cliente», o «… el envío y el pedido de cliente» / «… el envío y los pedidos de cliente». Sin origen, destino, producto ni cantidad. Siempre la última.

  Orden: sin granel y atascados juntos, por tienda de recogida, de destino, producto y formato; la de Nacex, al final.
- **Al recargar** la pantalla recupera de aquí todo lo abierto: `incidencias_abiertas` (número para «Cerrar incidencias»), `incidencia_en_curso` (la que tiene su tarea en curso, con `minutos`; `null` si no hay) y `problemas_abiertos` (con la tarea bloqueada; el siguiente paso es `problema_llamada` o `resolver_problema`).
- `tarea.enlace` ✅ Tarea 22: el enlace de una compra por internet (tarea «Compra: …»); `null` en las demás.
- `tarea.recuento` (T-0023 · parte A 🧪): solo en las tareas de recuento (`contenido: "recuento"`) y **solo con el ajuste `stock_almacen_activo` en `true`**: el recuento del almacén en la app (§3.23). Con `false` (como está), no viene: la tarea sigue como hoy.
- `avisos` ✅ Tarea 22: los avisos de Administración abiertos de hoy (o de días pasados sin cerrar), para mostrarlos arriba de la pantalla. Se cierran con `cerrar_incidencia` (también están en `incidencias_abiertas()`). Lista vacía si no hay.
- `tarea.aviso` (Tarea 30c 🧪): en «Revisa si toca envío…», los pedidos de cliente que esperan envío: «Hay 2 pedidos de cliente esperando envío a Gipuzkoa» (varios destinos, separados por « · »). `null` si no hay y en las demás tareas.
- `siguiente`: una línea con lo que viene después. Si antes llega una tarea con hora, se anuncia esa con su hora.
- `pregunta`: reservado; hoy siempre `null`. La pregunta «¿Quién sale hoy?» la devuelve `pegar_reparto` (`FALTA_SALE`).
- `elementos` ✅: `[ { id, tipo, producto, formato, texto, categoria, destino, destino_id, bolsa, cantidad, cantidad_hecha, motivo, orden_sugerido, estado } ]`. En bolsas, agrupar por `destino` (una tienda por pantalla) y, dentro de la tienda, por `bolsa`: «Bolsa de reposición» y, si hay pedidos de cliente, «Pedido de cliente · [cliente]» (Tarea 12; en el envío, «Pedido de cliente · [cliente] · [tienda]», Tarea 30c). **Peticiones especiales** (Tarea 13): `tipo: "peticion"`, con su texto en `texto` (y en `producto`), `cantidad` 1 y `formato` vacío; van en la bolsa de su tienda después de las cajas, para mostrarlas bajo «Además, mete:». En los demás elementos, `texto` es `null`. En las listas de producción, `bolsa` es `null`; en los pedidos de cliente, `motivo` dice «Coge N del almacén» o «Haz N».
  - **Aviso de llamada** (Tarea 16, R1e): `tipo: "llamada"`, en la bolsa de reposición de la tienda que recibe algo de otra tienda, con su `texto` («Avisa a Algorta para que prepare 2 BZ1 4g para su retirada»; hasta la Tarea 38, «Llama a…») y `cantidad` 1. Se muestra y se marca como una petición especial; la tienda no está completa sin él. **Desde la Tarea 38 🧪**, al marcarlo la tienda de origen recibe un aviso del almacén (§9.9) y la que recibe ve esas cajas en su lista (§9.11). Ningún paso nuevo para el operario.
  - **La tarea del efectivo** (`clave: "efectivo_reporte"`, Tarea 40 🧪): su `porque` se monta con los datos del momento, por cada tienda con parada en el reparto de hoy y en el orden de la ruta: «Efectivo apuntado por cada tienda:» y una línea por tienda: «· Basauri: 120,00 € (cierre del 15/11)» (con varios, «(cierres del 13/11 y 14/11)»), «· Portugalete: 80,00 € (cierres del 13/11 y 14/11); sus cierres dicen 95,00 €. Motivo: «Monedas para cambio»» (con uno, «(cierre del 15/11); su cierre dice …»), «· Bilbao: 150,00 € (sin cierre de caja en la app)» (lo que ha escrito la tienda, sin cierre anterior con el que comparar), «· Bilbao: todavía no ha apuntado la bolsa de ayer» o «· Algorta: sin datos en la app (todavía no la usa)». Va en varias líneas (`\n`). Sin reparto, el de siempre. Si sale Administración, no hay esa tarea.
  - **Referencia sin granel** (Tarea 16, R1e), solo en «Producción del reparto»: además trae `sin_granel: true`, `para: [{ destino_id, destino, pedido, faltan }]` (las tiendas que la reciben; lo que hay en el almacén se lo llevan las primeras del reparto), `tiendas_con_stock: [{ destino_id, destino, cajas }]` (las demás tiendas **con bolsa en el reparto de hoy** con cajas de esa referencia en PRINCIPAL; desde la Tarea 45, no las de la ruta sin reparto ese día; puede ir vacío), `resuelto` y `decisiones: [{ destino_id, destino, accion, origen_id, origen, cantidad }]`. Sin resolver, al elegirla sale el aviso «No hay granel» con las dos opciones por tienda (§3.19). Resuelta, queda `estado: "hecho"`, `cantidad` 0 y `motivo` «No se produce: 3 se quitan de Bilbao; 2 para Portugalete de Algorta.».
- La elección sigue `PLAN_TECNICO.md` §2.3. **Nunca devuelve avisos de tiempo ni de presión** (§6.7): solo tareas.
- Solo para el operario: Administración recibe `NO_AUTORIZADO`.

### 3.3 `iniciar_tarea(tarea_id)` · `terminar_tarea(tarea_id, resultado?, motivo?)` ✅
- `iniciar_tarea`: pendiente → en_curso. Guarda la hora real. Solo tareas de hoy.
  - Repetirla sobre la misma tarea no es error: devuelve la tarea en curso con la hora de la primera vez.
  - `OTRA_TAREA_EN_CURSO` si hay otra en curso (devuelve cuál en `tarea_en_curso`).
- `terminar_tarea`: en_curso → hecha. `resultado` (texto corto, opcional) va al cierre.
  - Repetirla no es error: devuelve la tarea con su primer final.
  - `ESTADO_NO_VALIDO` si no está en curso.
  - Si la tarea tiene elementos sin terminar: `ELEMENTOS_PENDIENTES` (con `pendientes`), salvo que se mande `motivo`. ✅
  - «Prepara el reparto» se cierra sola al guardarse un reparto (lo prepare quien lo prepare). Terminarla sin reparto exige `motivo`: si no, `MOTIVO_OBLIGATORIO`. ✅ Tarea 7 y 10
  - Con un pedido para recoger en tienda esperando, no se puede terminar sin reparto, ni con motivo: `PEDIDO_ESPERANDO_REPARTO` («Hay un pedido de cliente para recoger en Bilbao (Ane). Prepara el reparto, aunque sea solo con el pedido.»), con el pedido en `error.pedido` (§3.17). ✅ Tarea 14
  - Una tarea con lista se cierra sola cuando se termina su último elemento; no hace falta pulsar «Terminada».
  - Con el recuento del almacén en la app (T-0023 · parte A 🧪, ajuste `stock_almacen_activo` en `true`), una tarea de recuento se cierra sola al guardar lo último (§3.23). Terminarla antes: `ELEMENTOS_PENDIENTES` «Falta guardar el recuento (las cajas y lo que se pesa). Escribe el motivo para terminarla así.», con `pendientes` (cuántas líneas faltan); con `motivo`, se termina.
- **Salida (ambas):** `{ "tarea": {...}, "tarea_activa": {...} }` (la nueva respuesta de `tarea_activa`).

### 3.4 `anotar_motivo(tarea_id, motivo)` ✅
Para que una tarea que no se va a hacer conste en el cierre con su motivo. No cambia el estado. `DATOS_NO_VALIDOS` si el motivo está vacío; `ESTADO_NO_VALIDO` si la tarea ya está cerrada. **Salida:** `{ "tarea": {...} }`.

### 3.5 `iniciar_elemento(elemento_id)` · `terminar_elemento(elemento_id)` · `marcar_cajas(elemento_id, cantidad_hecha)` ✅
- `iniciar_elemento`: el operario elige la referencia o la tienda (él decide el orden, §8). Inicia también la tarea si estaba pendiente.
- `terminar_elemento`: **punto de encaje** (§6.4). En producción, al terminar cada referencia; **en bolsas, al terminar la tienda entera** (decidido). Si hay pendiente una tarea con hora ya vencida o una urgente, la tarea con lista vuelve a `pendiente` (conservando lo hecho) y la respuesta trae la nueva `tarea_activa`.
- `marcar_cajas`: en las bolsas, fija cuántas cajas lleva metidas (valor absoluto, de 0 a `cantidad`). Una petición especial (Tarea 13) o un aviso de llamada (Tarea 16) se marca igual, con 1 (hecho) o 0; la tienda no está completa, ni la bolsa terminada, hasta tocarlos todos.
- `terminar_elemento` es para referencias de producción; en bolsas se usa `marcar_cajas` (si no: `DATOS_NO_VALIDOS`).
- Repetir cualquiera de las tres no es error: devuelve el estado ya alcanzado.
- **Salida:** `{ "elemento": { id, estado, cantidad, cantidad_hecha }, "tarea_activa": {...} }`.
- **Errores:** `CANTIDAD_FUERA_DE_RANGO`, `OTRO_ELEMENTO_EN_CURSO`, `OTRA_TAREA_EN_CURSO`, `NO_ENCONTRADO`, `ESTADO_NO_VALIDO`. Con `stock_almacen_activo` en `true` (T-0024 · parte A), unas cajas de categoría (invernadero, indoor) dan **`VARIEDADES_NECESARIAS`** «Di qué variedades has usado para terminar estas cajas.», con `elemento_id`: se terminan con `terminar_elemento_con_variedades` (§3.24).

### 3.6 `retrasar_salida(id_cliente, minutos)` ✅
Botones «Retrasar 15 min» y «Retrasar 30 min» de la tarea de bolsas (bolsas listas en la mesa de salida a las 10:45, §4).
- **Entrada:** `minutos` (15 o 30) e `id_cliente`.
- **Efecto:** suma los minutos a la hora límite de las bolsas, de la producción del reparto, del envío del viernes y de los pedidos de cliente que salen con el reparto (Tarea 12), y a la hora de la salida (y de Nacex el viernes). Se puede retrasar varias veces (cada vez desde la última hora). Queda registrado. Si sale Administración, se le envía en el momento un correo «Salida retrasada a las HH:MM» y se ve en `estado_actual`. El cierre de la mañana lo cruza con las cajas del reparto y las incidencias de la mañana.
- **Salida:** `{ "nueva_hora_salida": "11:00", "minutos": 15, "aviso": "correo"|"sin_aviso", "tarea_activa": {...} }`. Repetir con el mismo `id_cliente` devuelve lo mismo sin mover nada.
- **Errores:** `DATOS_NO_VALIDOS` (no es 15 ni 30), `SIN_TAREA` (aún no hay bolsas: falta preparar el reparto), `ESTADO_NO_VALIDO` (las bolsas ya están listas o, desde la Tarea 29b 🧪, «El reparto ya ha salido.»: no mueve ninguna hora), `SIN_JORNADA`.

### 3.7 `registrar_evento(id_cliente, tipo, detalle?)` ✅
`llega_mercancia` (recepción, urgente), `pedido_cliente` (botón «Pedido de cliente»), `no_quedan_vapers` (tirada de vapers). Crea la tarea correspondiente en la jornada de hoy; el `detalle` pasa a ser su «por qué». Administración solo puede registrar `pedido_cliente`, que va a la jornada del operario del almacén.
- **Salida:** `{ "evento_id", "tarea": {...}, "tarea_activa": {...} }` (`tarea_activa` solo al operario). Repetir con el mismo `id_cliente` no duplica.
- **Errores:** `DATOS_NO_VALIDOS`, `NO_AUTORIZADO` (Administración con otro tipo), `SIN_JORNADA`.
- **`pedido_cliente`, obsoleto para las pantallas desde la Tarea 12:** el pedido de cliente se registra con `guardar_pedido_cliente` (§3.16). Sigue funcionando.
- Desde la Tarea 7 la pantalla del operario usa `crear_incidencia` (llega mercancía y pedido de cliente crean esta misma tarea por dentro). `registrar_evento` sigue funcionando igual (lo usa Administración para un pedido de cliente).

### 3.8 `pegar_reparto` (función del servidor) — **borrada en la Tarea 29d, por orden del propietario**
> **Ya no existe** (orden del propietario, 04/11/2026, PR #35): estaba obsoleta desde la Tarea 10 y llevaba su propia copia de la regla antigua del envío. El reparto y el envío se preparan con la lista (`catalogo` + `guardar_reparto`, §3.13 y §3.14). Con ella se han quitado `servidor_anotar_sale` y, en `servidor_preparar`, `reparto_hoy` y `recuento_manana_hecho`. Lo que sigue queda solo como historia. La clave de la tarea del operario «Prepara el reparto» se sigue llamando `pegar_reparto` (no es la función).

- **Entrada:** `{ texto, tipo: "reparto"|"envio", sale?: "operario"|"administracion", confirmar_fecha?: true }`
- **`sale` = desplegable «¿Quién sale?»** ✅ Tarea 8: si llega, **manda sobre la línea `SALE:`** del texto (que pasa a ser opcional). Si el texto dice otra cosa, o trae dos `SALE:` distintas, no es un error: se acepta con lo del desplegable y queda anotado en el registro (`sale_distinto_del_texto`). Sin `sale` y sin `SALE:` → `FALTA_SALE`. Sin desplegable, dos `SALE:` distintas siguen siendo `REPARTO_CON_ERRORES` (`SALE_CONTRADICTORIA`).
- Si el mismo texto ya estaba pegado, responde `REPARTO_YA_PEGADO` y **no cambia quién sale**: para eso, `cambiar_quien_sale` (§3.12).
- **Proceso:** lee Sheets, interpreta el texto según `REGLAS_CALCULO.md` §2 y, si no hay errores, crea o actualiza las tareas «Producción del reparto» y «Bolsas» con sus elementos. Si ya había un reparto aceptado hoy, lo sustituye conservando lo hecho (§5 R1).
- **Quién:** el operario o **Administración** (Tarea 7). Si lo pega Administración, va a la jornada del operario por defecto, con el mismo cálculo y la misma sustitución; la respuesta no trae `tarea_activa`. Sin jornada del operario ese día: `SIN_JORNADA`.
- Al aceptarse un reparto, la tarea «Prepara el reparto» queda hecha («Reparto preparado» si lo prepara el operario, o «Reparto preparado por [nombre]», p. ej. «Reparto preparado por Asier», desde la Tarea 12; antes de la Tarea 10, «Reparto pegado»).
- **Salida correcta:**
```json
{
  "reparto_id": "...", "estado": "aceptado", "sale": "operario", "sustituye_a": null,
  "produccion": [ { "producto": "V2", "formato": "4g", "pedido": 12, "en_almacen": 9, "faltan": 3, "aviso": null } ],
  "bolsas": [ { "destino": "Bilbao", "cajas": 14, "cambia": false } ],
  "datos_leidos_en": "2026-11-03T08:47:12+01:00"
}
```
- **Salidas con problema** (no se crea ninguna tarea):

| Código | Significado |
| --- | --- |
| `REPARTO_CON_ERRORES` | Líneas que no se reconocen o nombres que no existen. Devuelve `lineas: [{num, texto, error, mensaje}]`. No se calcula nada hasta corregir el texto. |
| `FALTA_SALE` | No hay línea `SALE:` válida. La pantalla pregunta «¿Quién sale hoy?» y repite con `sale`. |
| `FECHA_NO_ES_HOY` | La fecha de `REPARTO dd/mm` no es hoy. La pantalla pide confirmación y repite con `confirmar_fecha: true`. |
| `SHEETS_NO_DISPONIBLE` | No se ha podido leer Sheets. No se calcula nada. |
| `ESTRUCTURA_SHEETS_CAMBIADA` | La hoja no tiene la forma esperada. No se calcula nada. |
| `REPARTO_YA_PEGADO` | Mismo texto ya aceptado hoy: **no es un error**; devuelve el resultado anterior con `ya_pegado: true` y `aviso: { codigo: "REPARTO_YA_PEGADO" }`. |
| `CATALOGO_AMBIGUO` | Hay nombres repetidos en PRINCIPAL. No se calcula nada. |
| `ERROR_INTERNO` | Fallo inesperado del servidor (HTTP 500). |

### 3.9 `lista_stock` (función del servidor) ✅
Lista de producción para el stock del almacén (R3, cola A).
- **Se calcula sola cada vez que llega la tarea** (T-0031, `REGLAS_CALCULO.md` §3.7), con el stock de la app: `tarea_activa` la pide al servidor con una solicitud interna y la lista llega unos segundos después por el aviso en directo de `tarea_elementos`. Mientras, la tarea puede venir sin `elementos` (o solo con los hechos). «Preparar la lista» sigue valiendo: si ya está calculada, responde `ya_calculado: true`. Con la hoja, una vez por turno, con el botón.
- **T-0024 · parte B:** con `stock_almacen_activo` en `true`, con el stock de la app (`REGLAS_CALCULO.md` §7.6) y no con la hoja. La respuesta tiene la misma forma, con los nombres del catálogo.
- **Salida (operario):** `{ tarea, ya_calculado, lote, faltas, avisos, excluidos, datos_leidos_en }`. `faltas` = productos sin granel («X») y, con el stock de la app, los que tienen poco («granel de X (unos 75 g)», T-0031); con cada uno se crea la tarea «Avisa a Administración: falta …»; `avisos` = datos que no se han podido calcular; `excluidos` = minis (MINI 10g) y vapers.
- **Solo lo que sale con el granel que hay** (T-0031, `REGLAS_CALCULO.md` §3.4.1): con el stock de la app, un elemento recortado trae `pedidas` (las cajas que pedía el +35 %) y su `motivo` acaba en «Haz 10 (pedía 17, no hay granel para más).».
- **Salida (Administración, consulta):** `{ lista, faltas, avisos, excluidos, datos_leidos_en }`, sin guardar nada.
- **Cajas de todas partes** (R1c, rehecha en la Tarea 14): el contador suma lo hecho desde el último recuento, resta lo que ha salido del almacén (los pedidos de Nacex salen del stock) y suma lo que va en camino a las tiendas (el reparto hasta las 23:30; el envío hasta las 11:59 del día siguiente). El elemento dice en `en_camino` las cajas en camino que la hoja aún no cuenta, y el `motivo` lo explica («Tienes +25 (con 6 hechas desde el recuento y 5 en camino a las tiendas)…»).
- **Errores:** `SHEETS_NO_DISPONIBLE`, `ESTRUCTURA_SHEETS_CAMBIADA`, `SIN_TAREA`, `SIN_JORNADA`.

**Quién llama a las funciones del servidor:** la sesión del usuario (cabecera `Authorization`, como hace `supabase.functions.invoke`) o una solicitud interna de un solo uso creada por la base de datos (cabecera `x-solicitud`). Las funciones comprueban la sesión ellas mismas.

### 3.10 Problemas e incidencias ✅
| Función | Entrada | Efecto |
| --- | --- | --- |
| `abrir_problema` | `id_cliente, tarea_id, tipo, descripcion` | `tipo`: `falta_material` · `no_encuentro` · `no_se_hacerlo` · `no_funciona` · `otro`. La tarea pasa a `bloqueada` y el operario sigue con la siguiente. Devuelve `{ problema, pasos, tarea_activa }`; `pasos`: «Si en 1 minuto no está resuelto, llama a Administración.» (con `no_encuentro`: «Llama a Administración ahora.»). |
| `problema_llamada` | `problema_id, contestada` | `true`: pide escribir la solución. `false`: registra la llamada y el WhatsApp; **30 min después del WhatsApp** aparece la tarea «Llama a Administración: …» (escalón 2). Cada llamada deja hecha la anterior. |
| `resolver_problema` | `problema_id, solucion` | Solución obligatoria (una línea). La tarea vuelve a `pendiente` y se retira la llamada pendiente. También Administración, para cualquier problema. Devuelve `{ problema }` con `minutos_hasta_solucion`. |
| `iniciar_incidencia` · `terminar_incidencia` (las de antes) | `id_cliente, descripcion` · `incidencia_id` | Qué y por qué en una línea; guarda la tarea que estaba en curso y queda registrada con su tiempo (`minutos`). Una sola de estas abierta a la vez. Siguen funcionando, pero la pantalla nueva usa §3.11. |

**Errores:** `PROBLEMA_YA_ABIERTO` (la tarea ya tiene uno), `SOLUCION_OBLIGATORIA`, `INCIDENCIA_YA_ABIERTA`, `DATOS_NO_VALIDOS`, `NO_ENCONTRADO` (no es suyo), `ESTADO_NO_VALIDO` (la tarea no está abierta hoy). Resolver o llamar sobre un problema ya resuelto devuelve `aviso: PROBLEMA_YA_RESUELTO`, sin error.

**Campos de los errores de «ya abierto»** (confirmados en la Tarea 7):
- `PROBLEMA_YA_ABIERTO` → `{ error: { codigo, mensaje, problema: { id, tarea_id, tipo, descripcion, estado, abierto_en, llamadas, whatsapp_en, proxima_llamada_en, solucion, resuelto_en, minutos_hasta_solucion } } }`. La pantalla muestra ese problema y sigue su flujo (`problema_llamada` / `resolver_problema`).
- `INCIDENCIA_YA_ABIERTA` (solo `iniciar_incidencia`, la de antes) → `{ error: { codigo, mensaje, incidencia_id, incidencia: {...objeto de §3.11} } }`. Con el modelo nuevo puede haber varias incidencias abiertas, así que `crear_incidencia` nunca devuelve este error.

### 3.11 Incidencias (modelo nuevo, Tarea 7) ✅
Botón **Incidencia**: el operario elige qué pasa, escribe una línea y puede cambiar quién la resuelve y la importancia (§6.6).

**`crear_incidencia(id_cliente, opcion, descripcion?, quien?, importancia?, tarea_id?, tipo_problema?, compra_id?)`**

| `opcion` | Texto | `quien` por defecto | `importancia` por defecto |
| --- | --- | --- | --- |
| `llega_mercancia` | Llega mercancía | `operario` | `ahora` |
| `pedido_cliente` | Pedido de cliente (**obsoleta desde la Tarea 12**: usar `guardar_pedido_cliente`, §3.16) | `operario` | `hoy` |
| `pedir_comprar` | Hay que pedir o comprar algo | `operario` (la pantalla ofrece cambiarlo a `administracion` para materia prima y packaging, §7) | `hoy` |
| `recogida_nacex` | Recogida en Nacex | `operario` | `hoy` |
| `corregir` | Corregir, limpiar o solucionar algo | `operario` | `ahora` |
| `bloqueado` | Estoy bloqueado | — | — |
| `comprar` ✅ Tarea 22 | Hay que comprar algo. Con `compra_id` (de `compras_lista()`): por internet → tarea «Compra: [nombre]» con `enlace`; en una tienda → tarea «Ve a comprar [nombre] a [sitio]» con la dirección en `porque`; lo pide Administración → sin tarea. Sin `compra_id` («Otra cosa»): `descripcion` obligatoria, sin tarea. | según la forma de compra (`administracion` sin `compra_id`) | `hoy` |
| `varios` ✅ Tarea 22 | Varios: `descripcion`, `quien` e `importancia`. Tarea «[descripción]» si la hace él. | `operario` | `hoy` |

**Desde la Tarea 22 la pantalla ofrece solo `comprar`, `varios` y `bloqueado`**; las demás opciones se siguen aceptando (histórico y compatibilidad).

- `quien`: `operario` | `administracion`. `importancia`: `ahora` | `hoy` | `cuando_pueda`. `descripcion`: una línea (los saltos de línea se juntan).
- **La resuelve él** (`quien: operario`): se crea su tarea. `ahora` entra como las urgentes (al terminar la referencia o la bolsa en curso); `hoy` es obligatoria del día; `cuando_pueda` va a su cola de tiempo libre. Lo que no se hace pasa al día siguiente con su incidencia. Llega mercancía y pedido de cliente crean la tarea de siempre («Recepción de mercancía», «Pedido de cliente»); el resto, «Pedir o comprar: …», «Recogida en Nacex: …» o «Corregir: …». **Al hacer la tarea, la incidencia se cierra sola**, salvo `pedir_comprar`, que queda «Pedido, esperando a que llegue» y se cierra a mano.
- **La resuelve Administración** (`quien: administracion`): no crea tarea; se le envía **en el momento** un correo «Incidencia: …» (mismo sistema y reintentos que el cierre). Queda «Esperando a Administración» hasta que él la cierra.
- **`bloqueado`**: es `abrir_problema` sobre `tarea_id` (por defecto, la tarea en curso o la que le toca), con `tipo_problema` (`falta_material` · `no_encuentro` · `no_se_hacerlo` · `no_funciona` · `otro`; por defecto `otro`). Devuelve lo mismo que `abrir_problema` (`problema`, `pasos`, `tarea_activa`) con `incidencia: null`; después sigue con `problema_llamada` y `resolver_problema`. Sin ninguna tarea abierta: `SIN_TAREA`.
- **Salida:** `{ incidencia, tarea (null si la resuelve Administración), tarea_activa }`. Repetir con el mismo `id_cliente` devuelve la misma incidencia.
- **Errores:** `DATOS_NO_VALIDOS` (opción, descripción, quién o importancia no válidos), `SIN_JORNADA`, `SIN_TAREA`, `PROBLEMA_YA_ABIERTO` (con `bloqueado`).

**Objeto incidencia:** `{ id, opcion, opcion_texto, descripcion, quien, importancia, estado: "abierta"|"esperando_llegada"|"esperando_administracion"|"cerrada", estado_texto, abierta_en, desde ("HH:MM"), fecha, cerrada_en, nota, tarea_id, minutos }`.
- `estado_texto` es la frase para mostrar: «Va ahora, al terminar lo que tienes entre manos», «Pendiente para hoy», «En tu cola de tiempo libre», «En curso desde las HH:MM», «Bloqueada por un problema», «Pedido, esperando a que llegue», «Esperando a Administración», «Su tarea se ha cancelado: ciérrala si ya está resuelta», «Cerrada a las HH:MM».
- `minutos`: el tiempo de su tarea, de inicio a fin (o hasta ahora si está en curso; `null` si aún no se ha empezado). Si no tiene tarea (la resuelve Administración), desde que se abrió hasta que se cierra.

**`incidencias_abiertas()`** → `{ total, incidencias: [objeto incidencia, ...] }`, las suyas sin cerrar (de cualquier día), de la más antigua a la más nueva. Para la pantalla «Cerrar incidencias».

**`cerrar_incidencia(incidencia_id, nota?)`** → `{ incidencia, tarea_activa }`. `nota`: una línea opcional (ej. «Ya está en el almacén»). Si su tarea seguía abierta, se cancela («Ya no hace falta: incidencia cerrada»). Ya cerrada: `aviso: INCIDENCIA_YA_CERRADA`, sin error. De otro: `NO_ENCONTRADO`.

Solo el operario: Administración recibe `NO_AUTORIZADO`. Cada incidencia queda registrada con su hora, su tiempo y su cierre, y sale en el cierre del turno (§4.4).

- **Comprar, al hacer su tarea** ✅ Tarea 22: por internet queda «Pedido, esperando a que llegue» (como `pedir_comprar`); en una tienda, se cierra. Errores nuevos: `DATOS_NO_VALIDOS` si el producto ya no está en la lista o si «Otra cosa» va sin `descripcion`.
- **Aviso de Administración** (`opcion: "aviso"`, solo lo crea Administración, §3.21): sin tarea; `estado_texto` «Aviso de Administración para el DD/MM»; el operario lo cierra como las demás.
- **Recogida de un producto atascado** 🧪 Tarea 31 (`opcion: "recogida_atascado"`, la crea la base de datos, §9.23): sin tarea, sin hora y sin tocar el reparto; `descripcion` «Recoge N cajas de Y en [tienda] y llévalo a [tienda]» (o «al almacén», o «al almacén: va en el siguiente envío a [tienda]»); `estado_texto` «Sin hora: cuando puedas, sin tocar el reparto. Ciérrala al entregarlo». La cierra con `cerrar_incidencia` al entregarlo.

### 3.12 `cambiar_quien_sale(sale)` ✅ (Tarea 8)
Cambia quién sale hoy sin volver a pegar el reparto. Para el operario (su jornada) y para Administración (la jornada de hoy del operario por defecto).
- **Entrada:** `sale`: `"operario"` | `"administracion"`.
- **Efecto:** si sale el operario, aparecen «Salida del reparto» (10:45, después de «Bolsas listas en la mesa de salida») y, a la vuelta, «Efectivo y reporte»; si sale Administración, esas dos se retiran (con su motivo). Queda anotado quién lo cambió (`quien_sale_cambiado`). Repetirlo con el mismo valor no cambia nada (`cambiado: false`).
- **Salida:** `{ sale, antes, cambiado, tareas: [{ clave, titulo, estado }] (salida y efectivo), tarea_activa (solo al operario) }`.
- **Errores:** `DATOS_NO_VALIDOS` (valor no válido), `SIN_JORNADA`, `ESTADO_NO_VALIDO` (la salida ya ha empezado o está hecha).

### 3.13 `catalogo` (función del servidor) ✅ (Tarea 10)
Lo que se puede elegir al preparar el reparto o el envío. Solo lee (la hoja y la base de datos); no guarda nada.
- **T-0024 · parte B:** con `stock_almacen_activo` en `true`, los productos y formatos del catálogo (también lo que va por unidad) con las cajas del almacén de la app, sin leer la hoja. Lo mismo para `guardar_reparto` (§3.14) y `guardar_pedido_cliente` (§3.16): validan y calculan con ese catálogo.
- **Quién:** el operario y Administración.
- **Entrada:** ninguna.
- **Salida:**
```json
{
  "tiendas": {
    "reparto": [ { "id": "...", "codigo": "BILBAO", "nombre": "Bilbao" }, { "id": "...", "codigo": "ALGORTA", "nombre": "Algorta" }, "…" ],
    "envio":   [ { "id": "...", "codigo": "GIPUZKOA", "nombre": "Gipuzkoa (envío a Rentería)" }, { "id": "...", "codigo": "DURANGO", "nombre": "Durango" } ],
    "pedido":  [ { "id": "...", "codigo": "BILBAO", "nombre": "Bilbao", "va_en": "reparto" }, "…", { "id": "...", "codigo": "DONOSTI", "nombre": "Donosti", "va_en": "envio" } ]
  },
  "productos": [
    { "clave": "V2|4g", "producto": "V2", "formato": "4g", "categoria": "INVERNADERO", "orden": 2300 },
    { "clave": "SUGAR|CBD", "producto": "SUGAR", "formato": "CBD", "categoria": "HIGH TECH", "orden": 5100 }
  ],
  "pedidos_cliente": [
    { "id": "...", "cliente": "Ane", "destino_id": "...", "destino": "Bilbao", "texto": "Pedido de Ane a tienda de Bilbao",
      "lineas": [ { "producto": "V2", "formato": "4g", "cantidad": 3 } ] }
  ],
  "datos_leidos_en": "2026-11-03T07:47:12.000Z"
}
```
- `pedidos_cliente` (Tarea 14): los pedidos para recoger en tienda que van en el reparto de hoy (los que esperan y los que ya van en él). En «Preparar reparto» y «Modificar reparto» se muestran **marcados y fijos** en su tienda, con su `texto`; la pantalla no los manda en `lineas`: `guardar_reparto` los añade solo. Lista vacía si no hay.
- `tiendas.reparto`: BILBAO, ALGORTA, BARAKALDO, BASAURI, PORTU. `tiendas.envio`: GIPUZKOA, DURANGO. **En el orden de las hojas de tienda de STOCK OSASUN** (decisión del propietario, 28/10). Donosti y Rentería no salen: sus hojas son solo de consulta. La lista y el orden están en la configuración (`destinos_reparto`), así que se pueden cambiar sin tocar las pantallas.
- `tiendas.pedido` (Tarea 30c 🧪): las tiendas para «Recoger en tienda» en «Pedido de cliente» (§3.16): las del reparto en su orden y después las que reciben por envío (Donosti y Rentería; Durango cuando abra), con `va_en`. Sale de la configuración de siempre (`destinos_reparto` y `peticiones_por_envio`).
- `productos`: una referencia por producto y formato de PRINCIPAL (y los productos sin formato, con `formato: ""`), **en el orden de la hoja**. `clave` (`producto|formato`) es estable mientras no cambie el nombre en la hoja: sirve para la lista y para los contadores. `categoria`: el grupo de la pestaña ALMACEN; si el producto no está allí, `"Otros"`.
- **Errores:** `SHEETS_NO_DISPONIBLE` · `ESTRUCTURA_SHEETS_CAMBIADA` (los mismos de siempre), `CATALOGO_AMBIGUO`, `NO_AUTORIZADO`.

### 3.14 `guardar_reparto` (función del servidor) ✅ (Tarea 10)
Guarda el reparto (o el envío) preparado con la lista. **Sustituye a `pegar_reparto`** para las pantallas.
- **Quién:** el operario o Administración (va a la jornada del operario por defecto, como antes).
- **Entrada:**
```json
{
  "id_cliente": "<uuid>",
  "tipo": "reparto",
  "sale": "operario",
  "lineas": [ { "destino_id": "<id de catalogo().tiendas>", "producto": "V2", "formato": "4g", "cantidad": 5 } ],
  "peticiones": [ { "destino_id": "<id de catalogo().tiendas>", "texto": "Rollos de TPV" } ]
}
```
- `tipo`: `"reparto"` (por defecto), `"envio"` o, desde la T-0039 🧪, `"extra"` (reposición extra, §3.25). `sale` (`"operario"` | `"administracion"`) **es obligatorio en el reparto** (desplegable «¿Quién sale?»); en el envío no se usa.
- `lineas`: `producto` y `formato` tal como los da `catalogo`; `destino_id`, una tienda de `catalogo().tiendas.reparto` (reparto) o `.envio` (envío). `cantidad`: entero; **0 se ignora** (contador sin tocar); la misma referencia repetida en la misma tienda se suma.
- `peticiones` (opcional, Tarea 13, R1d): una por línea de la casilla «Peticiones especiales para [tienda]», con la misma tienda que las líneas (`catalogo().tiendas.reparto` o `.envio`). Texto libre de **120 letras como máximo**; los espacios de más se quitan, las vacías se ignoran y la misma petición repetida en la misma tienda cuenta una vez. Una tienda puede llevar solo peticiones, pero la lista necesita al menos un producto.
- **Reparto solo con pedidos** (Tarea 14): si hay pedidos de tienda esperando (`catalogo().pedidos_cliente`), `lineas` puede ir vacía: el reparto se guarda solo con los pedidos (sin producción) y sale como cualquier reparto (bolsas, salida, efectivo si sale el operario). Sin pedidos, hace falta al menos un producto.
- **Proceso:** vuelve a leer la hoja y **comprueba cada referencia** contra lo leído en ese momento. Con la lista escribe el texto de WhatsApp de siempre y lo calcula con R1 (`REGLAS_CALCULO.md` §2): **el mismo cálculo y la misma sustitución que al pegarlo** (si ya había reparto hoy, lo sustituye conservando lo hecho; el envío antes del recuento aparta las cajas del reparto). Crea o actualiza «Producción del reparto» y «Bolsas», y «Prepara el reparto» queda hecha.
- **Salida correcta:** la misma que `pegar_reparto` (§3.8) más `texto_whatsapp`:
```json
{
  "reparto_id": "...", "estado": "aceptado", "tipo": "reparto", "sale": "operario", "sustituye_a": null,
  "produccion": [ { "producto": "V2", "formato": "4g", "pedido": 12, "en_almacen": 9, "faltan": 3, "aviso": null } ],
  "bolsas": [ { "destino": "Bilbao", "cajas": 14, "cambia": false } ],
  "datos_leidos_en": "...",
  "tarea_activa": { "...": "solo si lo guarda el operario" },
  "texto_whatsapp": "REPARTO 03/11\nSALE: ALMACÉN\n\nBILBAO\n12x V2 4g\n\nPORTU\n2x V2 4g",
  "pedidos_cliente": [ { "...": "objeto pedido (§3.17) de los pedidos para recoger en tienda que van en este reparto" } ],
  "peticiones": [ { "destino_id": "...", "destino": "Bilbao", "texto": "Rollos de TPV" } ]
}
```
- **Peticiones especiales** (Tarea 13): se guardan con el reparto (o el envío) y van a la bolsa de su tienda (§3.2). **No van a producción ni cuentan como stock.** Al modificar, las que siguen igual conservan si ya estaban metidas, las quitadas desaparecen y una nueva vuelve a abrir la bolsa si ya estaba terminada. Vienen en `peticiones`, con el nombre de la tienda (lista vacía si no hay). Si algo no está en el almacén, el operario lo avisa con Incidencia → «Hay que pedir o comprar algo».
- **Pedidos de cliente para recoger en tienda** (Tarea 12): los que esperan al reparto de hoy entran solos al guardarlo (también al modificarlo, sin duplicarse). No cambian la producción del reparto: cada uno tiene su tarea, después de la producción, con «coge / haz» calculado al salir la tarea (después de lo oficial), y su bolsa aparte en la tienda. Vienen en `pedidos_cliente` (lista vacía si no hay).
- **Envío** (Tarea 12): *hasta la Tarea 29d*, mientras la hoja aún cuenta en el almacén lo que sale con el reparto (hasta el recuento de la mañana hecho después de terminar las bolsas), aparta también las cajas de los pedidos de tienda de hoy, no solo las del reparto (R1c).
  **Desde la Tarea 29d** (R1c v1.58) no se aparta nada: `en_almacen` es la cifra de la hoja tal cual, en el reparto y en el envío.
- **`texto_whatsapp`:** `REPARTO dd/mm` (o `ENVÍO dd/mm`), `SALE: ALMACÉN` / `SALE: YO` (solo reparto), y por cada tienda una línea en blanco, su código en mayúsculas y `Nx PRODUCTO FORMATO`, con los nombres exactos de la hoja; si la tienda tiene peticiones especiales, después de sus productos una línea `Además: rollos de TPV; muestras de V2` (separadas por «; »). Tiendas en el orden de `catalogo` y productos en el de la hoja. La pantalla lo copia **tal cual** con un botón para pegarlo en WhatsApp: no se abrevia nada.
- **Producto sin granel** (Tarea 16, R1e): las referencias del reparto que hay que hacer y no tienen granel van a la producción con `sin_granel` (§3.2). Lo que decida el operario (§3.19) se conserva al modificar el reparto: lo de otra tienda sigue mientras la tienda lo siga pidiendo (como mucho, lo que pide ahora); lo quitado ya está en la línea, porque «Modificar reparto» la abre con la cantidad nueva. Si lo decidido ya no cubre lo que falta, la referencia vuelve a salir sin resolver. `texto_whatsapp` lleva siempre lo decidido.
- **Reintentos:** repetir con el mismo `id_cliente` devuelve lo ya guardado (con su `texto_whatsapp`), sin volver a leer la hoja ni calcular, con `ya_guardado: true` y `aviso: { codigo: "REPARTO_YA_GUARDADO" }`. Cada vez que se pulsa «Guardar» en una lista nueva o modificada, `id_cliente` nuevo.
- **Avisos (no son errores):** `REPARTO_YA_GUARDADO` (reintento con el mismo `id_cliente`). Desde la Tarea 23 no hay `REPARTO_SIN_CAMBIOS`: el mismo reparto con otro `id_cliente` se vuelve a calcular con la hoja de ahora (sustituye al de antes conservando lo hecho y lo decidido en R1e). Para cambiar solo quién sale, `cambiar_quien_sale` (§3.12).
- **Errores** (no se guarda nada):

| Código | Significado |
| --- | --- |
| `REFERENCIA_NO_EXISTE` | Alguna referencia ya no está en la hoja. Dice cuáles en el mensaje y en `referencias: [{ producto, formato }]`. La pantalla vuelve a pedir `catalogo` y deja quitarla. |
| `FALTA_SALE` | Reparto sin `sale`. Con el desplegable siempre relleno no aparece. |
| `DATOS_NO_VALIDOS` | Sin `id_cliente` o `tipo` no válido, cantidad no entera o negativa, tienda que no vale para ese tipo, lista vacía, o petición especial de más de 120 letras o de una tienda que no vale. |
| `SIN_JORNADA` | Hoy no hay jornada del operario. |
| `SHEETS_NO_DISPONIBLE` · `ESTRUCTURA_SHEETS_CAMBIADA` · `CATALOGO_AMBIGUO` | Como siempre. No se calcula nada. |
| `SIN_GRANEL` | Envío (Tarea 17, R1e) y reposición extra (T-0039 🧪): algo hay que hacerlo y no tiene granel o, con el stock de la app, se pide más de lo que se puede llevar (§3.25). `mensaje`: una línea por referencia; `referencias: [{ destino_id, destino, producto, formato, pedido, hay, mensaje }]`, con lo pedido para ese destino y lo máximo que se puede mandar con las cajas que hay (si dos destinos piden lo mismo, las cajas se las llevan los primeros, en su orden). La pantalla ofrece «Dejarlo en `hay`» o «Quitarlo» y vuelve a calcular. |
| `REPARTO_NO_CALCULADO` | No debería pasar: la lista era válida pero R1 no la acepta. Avisar a Administración. |
| `NO_AUTORIZADO` · `ERROR_INTERNO` | Como siempre. |

### 3.14 bis `ventas_stock_tiendas()` 🧪 (T-0047)
Lo que vende y lo que tiene cada tienda de cada producto, para decidir qué marcar en el reparto, el envío o la reposición extra (decisión del propietario, 01/01/2027). Solo lee, de la base de datos: no lee la hoja ni guarda nada.
- **Quién:** el operario y Administración. Una tienda, `NO_AUTORIZADO`.
- **Entrada:** ninguna. Es siempre para hoy, como `guardar_reparto`.
- **Salida:**
```
{ fecha: "2027-04-12",
  reparto: { "<id de la tienda>": { "<clave>": { vende: 2.3, tiene: 4, texto: "Vende 2,3 · tiene 4" } } },
  envio:   { "<id de la tienda>": { "<clave>": { vende: 5, tiene: 7, texto: "Vende 5 a la semana · tiene 7" } } },
  categorias: {
    reparto: { "<id de la tienda>": { "<categoria>": [ { formato: "4 gr", vende: 7.5, tiene: 12, texto: "Toda la categoría, 4 gr: vende 7,5 · tiene 12" } ] } },
    envio:   { "<id de la tienda>": { "<categoria>": [ { formato: "4 gr", vende: 20, tiene: 12, texto: "Toda la categoría, 4 gr: vende 20 a la semana · tiene 12" } ] } } } }
```
- Las tiendas son las de `catalogo().tiendas.reparto` y `.envio`, por su `id`. La `<clave>` es la de `catalogo().productos[].clave` («V2|4 gr»). Están todos los productos, también los que no se venden (0).
- **`vende`**, con un decimal como mucho:
  - **Reparto y reposición extra:** la media de lo vendido en esa tienda el mismo día de la semana que hoy, en las 4 semanas anteriores. **El viernes**, la de los viernes más la de los sábados. Los días que la tienda estuvo cerrada (`dias_cerrados`) no cuentan en la media.
  - **Envío:** lo de las 4 semanas anteriores ÷ 4.
  - Cuentan las ventas, los regalos y las entregas de pendientes, sin las anuladas: lo mismo que en el +35 %. Lo de hoy no entra.
- **`tiene`:** el stock de ahora de la tienda según la app, sin lo que va de camino. GIPUZKOA, Donosti y Rentería juntas. Puede ser negativo («tiene −2»).
- **`categorias`** (T-0047, ampliación 🧪): solo las que tienen «se produce por categoría» en el catálogo (§4.6), con el nombre de `catalogo().productos[].categoria` y un elemento por formato, en el orden del catálogo. Sin ninguna marcada, `{}`.
  - **`vende`:** la suma de todas sus variedades, **también las ya desactivadas**, con las mismas reglas de arriba.
  - **`tiene`:** la suma de las variedades que salen en la lista.
  - **Sus variedades,** en `reparto` y `envio`, llevan el `texto` «Tiene 3» (o «Tiene −2»). `vende` sigue viniendo, pero no se enseña.
- Con `stock_almacen_activo` en `false`, `catalogo()` da los nombres de la hoja y las claves pueden no coincidir: no se pinta nada.

### 3.15 `reparto_de_hoy_detalle(tipo)` ✅ (Tarea 10)
Las líneas del reparto (o del envío) de hoy, para abrir «Modificar reparto» con la lista rellena y para volver a copiar el texto de WhatsApp.
- **Quién:** el operario (su jornada) y Administración (la jornada de hoy del operario por defecto).
- **Entrada:** `tipo`: `"reparto"` (por defecto) o `"envio"`.
- **Salida:** `{ "reparto": null }` si hoy no hay; si no:
```json
{
  "reparto": {
    "reparto_id": "...", "tipo": "reparto", "sale": "operario",
    "aceptado_en": "...", "pegado_por": "<persona_id>", "pegado_por_nombre": "Administración",
    "texto_whatsapp": "REPARTO 03/11\nSALE: ALMACÉN\n\nBILBAO\n12x V2 4g",
    "lineas": [ { "destino_id": "...", "destino": "Bilbao", "producto": "V2", "formato": "4g", "cantidad": 12 } ],
    "peticiones": [ { "destino_id": "...", "destino": "Bilbao", "texto": "Rollos de TPV" } ]
  }
}
```
- **Producto sin granel** (Tarea 16, R1e): en `lineas`, lo quitado ya no cuenta (la línea baja o desaparece) y lo que viene de otra tienda sigue en su línea con `de: [{ origen_id, origen, cantidad }]`. `texto_whatsapp` lo dice: «2x BZ1 4g (de Algorta)».
- `sale` es quién sale **ahora** (si se cambió con `cambiar_quien_sale`, el texto también lo dice). En el envío, `sale` es `null`.
- `peticiones` (Tarea 13): las peticiones especiales guardadas, para rellenar las casillas al modificar (lista vacía si no hay).
- **Errores:** `DATOS_NO_VALIDOS` (tipo no válido), `SIN_JORNADA`, `NO_AUTORIZADO`.

### 3.16 `guardar_pedido_cliente` (función del servidor) ✅ (Tarea 12)
Botón **«Pedido de cliente»**: las cajas con la misma lista que el reparto y cómo se entrega (`ESTADO_DEL_SISTEMA.md` §5 R1b).
- **Quién:** el operario o Administración (va a la jornada del operario por defecto).
- **Entrada:**
```json
{
  "id_cliente": "<uuid>",
  "cliente": "Ane",
  "entrega": "tienda",
  "destino_id": "<id de catalogo().tiendas.reparto>",
  "datos_envio": null,
  "lineas": [ { "producto": "V2", "formato": "4g", "cantidad": 2 } ]
}
```
- `cliente`: nombre corto, obligatorio (60 letras como máximo). `entrega`: `"tienda"` (recoger en tienda; `destino_id` obligatorio, una tienda del reparto) o `"nacex"` (envío por Nacex; `datos_envio` obligatorio: el texto pegado tal cual, con sus saltos de línea). `lineas`: como en `guardar_reparto` pero **sin tienda**; 0 se ignora, repetidas se suman.
- **Proceso:** lee la hoja y comprueba cada referencia (como `guardar_reparto`).
  - **Recoger en tienda** (Tarea 14: el pedido activa el reparto): va en el reparto de hoy mientras **las bolsas no estén listas** (si aún no hay reparto, mientras «Prepara el reparto» siga abierta); si no, en el del siguiente día de trabajo. Si el reparto de hoy ya está guardado, **entra en él al momento**; si no, entra al guardarlo (§3.14), aunque sea solo con el pedido. En los dos casos: tarea «Hay un pedido de cliente para dejar en [tienda] · [cliente]» (aparece **al terminar la producción del reparto**, antes de las bolsas, con la misma hora límite) y bolsa aparte «Pedido de cliente · [cliente]».
  - **Recoger en una tienda que recibe por envío** (Tarea 30c 🧪; Donosti y Rentería en el envío a Gipuzkoa, Durango en el suyo): `destino_id` de `catalogo().tiendas.pedido` con `va_en: "envio"`. Espera al **siguiente envío** a ese destino (si el de hoy ya está guardado y sin preparar, entra en él al momento); no crea un envío por sí solo. Al guardar el envío: tarea «Hay un pedido de cliente para enviar a [tienda] · [cliente]» (con su «coge / haz», como en el reparto) y caja aparte «Pedido de cliente · [cliente] · [tienda]» en «Prepara el envío aprobado». Sale del almacén con el envío preparado. En la tienda, en «Envíos» (los de Donosti, en los de Rentería).
  - **Nacex:** tarea «Prepara el pedido de cliente (Nacex) · [cliente]» con la lista y los datos de envío en `porque`. De lunes a jueves, por la tarde (después de la revisión y la preparación del envío), antes de las 18:10; el viernes, por la mañana, antes de las 10:45, y lo lleva quien sale de reparto. **Activa Nacex ese día** (recuento a las 17:55 y «Salida a Nacex» a las 18:10; el viernes, «Lleva en el reparto lo que va a Nacex…»). Si ya hay envío, es el mismo viaje. Los pedidos de Nacex **entran hasta las 18:00** de lunes a jueves (el viernes, hasta las 10:45) y mientras la salida a Nacex no esté hecha; si no, van al siguiente día de trabajo. Si por la producción no llega a salir ese día, el operario lo pasa al día siguiente (§3.18); si queda sin hacer, pasa solo, como tarea de Nacex de ese día y con Nacex activado.
  - En las dos, **al salir la tarea** (cuando le toca al operario), cada referencia dice en `motivo` **«Coge N del almacén»** o **«Haz N»** (o las dos cosas: «Coge 2 del almacén y haz 1»). Se calcula en ese momento con el **almacén ahora** (la última lectura de la hoja + lo producido − lo salido desde el recuento), menos lo que aún no ha salido y va antes (reparto, envío y pedidos anteriores, R1c). Al guardar el pedido, `motivo` aún es `null`.
- **Salida:** `{ pedido: (objeto pedido, §3.17), tarea: (la de Nacex; null en tienda), tarea_activa: (solo al operario) }`.
- **Reintentos:** repetir con el mismo `id_cliente` devuelve el mismo pedido, sin leer la hoja, con `ya_guardado: true` y `aviso: { codigo: "PEDIDO_YA_GUARDADO" }`.
- **Errores:** `DATOS_NO_VALIDOS` (sin cliente, sin tienda o tienda que no es del reparto, sin datos de envío en Nacex, entrega no válida, cantidades no válidas o lista vacía), `REFERENCIA_NO_EXISTE` (con cuáles), `SIN_JORNADA`, `SHEETS_NO_DISPONIBLE` · `ESTRUCTURA_SHEETS_CAMBIADA` · `CATALOGO_AMBIGUO`, `NO_AUTORIZADO`.

### 3.17 `pedidos_cliente_abiertos()` ✅ (Tarea 12)
Para el panel de Administración y, si se quiere, para el operario.
- **Salida:** `{ total, pedidos: [objeto pedido, ...] }`, por fecha y orden de llegada. Abiertos = esperando al reparto, por preparar, o preparados que salen hoy o más adelante.
- **Objeto pedido:** `{ id, cliente, entrega: "tienda"|"nacex", entrega_texto ("Recoger en Bilbao" | "Envío por Nacex"), destino_id, destino, datos_envio, lineas: [{ producto, formato, cantidad }], fecha, estado: "esperando_reparto"|"por_preparar"|"preparado"|"cancelado", estado_texto, tarea_id, registrado_en, registrado_por, registrado_por_nombre, va_en, pedido_en_tienda, pedido_por }`.
- **Tarea 30c 🧪:** `va_en`: `"reparto"` o `"envio"` (recoger en tienda; `null` en Nacex). `pedido_en_tienda`: si lo apuntó una tienda desde la tableta, cuál («Basauri»); `pedido_por`: quién estaba en el turno. En los de envío, `estado_texto` dice «Va en el próximo envío a Donosti», «En el envío del 16/12: por preparar» o «Preparado: va en el envío del 16/12».
- `fecha`: el día del reparto que lo lleva o de la salida a Nacex. `estado_texto`, para mostrar: «Va en el próximo reparto a Bilbao (desde el 25/11)», «En el reparto del 24/11: por preparar», «Por preparar: sale a Nacex el 24/11», «Preparado: va en el reparto del 24/11», «Preparado: sale a Nacex el 24/11», «Cancelado».
- Los datos de envío solo los ve el personal (cualquier persona con ficha). Sin ficha: `NO_AUTORIZADO`.

### 3.18 `aplazar_pedido_nacex(pedido_id, motivo?)` ✅ (Tarea 12)
Botón en la tarea «Prepara el pedido de cliente (Nacex)»: si por la producción el pedido no llega a salir ese día, pasa al siguiente día de trabajo (decidido por el propietario, 28/10).
- **Quién:** el operario (sus pedidos) o Administración.
- `motivo`: opcional (decidido por el propietario, 28/10).
- **Efecto:** la tarea de ese día queda «arrastrada» con el motivo «Pasa al 25/11: [motivo]»; el siguiente día de trabajo tiene su tarea de Nacex (por la tarde; el viernes, por la mañana) con la misma lista, y **Nacex activado** ese día. El «coge / haz» se vuelve a calcular al salir la tarea.
- **Salida:** `{ pedido: (objeto pedido, §3.17, con la nueva fecha), tarea_activa: (solo al operario) }`.
- **Errores:** `NO_ENCONTRADO` (no existe o no es suyo), `DATOS_NO_VALIDOS` (no es de Nacex), `ESTADO_NO_VALIDO` (ya preparado o cancelado), `SIN_JORNADA`, `NO_AUTORIZADO`.

### 3.19 `resolver_sin_granel(elemento_id, decisiones)` ✅ (Tarea 16)
En «Producción del reparto», una referencia que hay que hacer y **no tiene granel** (`sin_granel: true`, §3.2): el operario decide, tienda por tienda, si se quita o se coge de otra tienda (`ESTADO_DEL_SISTEMA.md` §5 R1e).
- **Quién:** el operario (su producción del reparto, abierta hoy).
- **Entrada:** `decisiones: [{ destino_id, accion: "quitar" | "otra_tienda", origen_id?, cantidad }]`, **una por tienda** de `para`. `cantidad`: entero, de 1 a lo que pide esa tienda (`para[].pedido`). `origen_id`, solo en `otra_tienda`: otra tienda **con bolsa en el reparto de hoy** (lo normal, una de `tiendas_con_stock`; Tarea 45). Una con bolsa pero sin cajas según la hoja se acepta (la hoja puede no estar al día). **Entre todas suman lo que falta** (`cantidad` de la referencia).
- **Efecto:**
  - la referencia queda hecha sin producir (`cantidad` 0) y la producción sigue como siempre; queda anotado quién y cuándo;
  - **quitar:** la bolsa de esa tienda lleva menos (y la línea del reparto baja);
  - **otra_tienda:** esas cajas no se producen ni van en la bolsa. En la bolsa de la tienda que recibe sale el aviso de llamada (`tipo: "llamada"`), en `reparto_de_hoy.paradas` la parada para quien hace la ruta y, en el texto para WhatsApp, «2x BZ1 4g (de Algorta)»;
  - cuentas (R1c): lo quitado o de otra tienda no sale del almacén. Lo de otra tienda va en camino desde «bolsas listas» hasta las 23:30, como el reparto: −N en la que da y +N en la que recibe.
- Repetir lo mismo no es un error (aunque la producción ya esté hecha). Una vez resuelta y cerrada la producción, otra decisión da `ESTADO_NO_VALIDO`.
- **Al modificar el reparto** (Tarea 45): si la tienda de origen se queda sin bolsa, su decisión se va y la referencia vuelve a salir sin resolver (`resuelto: false`), sin su parada ni su aviso de llamada. Las decisiones con un origen que sigue en el reparto se quedan.
- **Salida:** `{ "elemento": { id, estado, cantidad, cantidad_hecha }, "tarea_activa": {...} }`, como `terminar_elemento`.
- **Errores:** `DATOS_NO_VALIDOS` (no está sin granel; una tienda que no la recibe o repetida; acción, cantidad u origen no válidos; un origen sin bolsa en el reparto de hoy, con `origen_id` y el mensaje «[Tienda] no tiene reparto hoy: elige una tienda que esté en el reparto de hoy.» para enseñar tal cual; no suman lo que falta, con `faltan` y `suman`), `NO_ENCONTRADO`, `ESTADO_NO_VALIDO`, `OTRA_TAREA_EN_CURSO`, `NO_AUTORIZADO` (Administración).

### 3.20 Lista de compras ✅ (Tarea 22)
- **`compras_lista()`** (operario y Administración) → `{ compras: [{ id, nombre, forma: "internet"|"tienda"|"administracion", enlace, sitio, direccion, nota, activo, orden }] }`, solo las activas, en su orden. Para el botón Incidencia → «Hay que comprar algo» y para la pantalla «Lista de compras» del panel.
- **`guardar_compra(nombre, forma, id?, enlace?, sitio?, direccion?, nota?, orden?, activo?)`** (solo Administración) → `{ compra }`. Sin `id`, añade (al final si no se da `orden`); con `id`, cambia. **Quitar = `activo: false`** (no se borra, para el histórico). Por internet exige `enlace` (`http…`); en una tienda, `sitio`. **Errores:** `DATOS_NO_VALIDOS`, `NO_ENCONTRADO`, `NO_AUTORIZADO` (el operario).

### 3.21 Avisos para el almacén ✅ (Tarea 22)
- **`crear_aviso_almacen(id_cliente, fecha, texto, contacto?)`** (solo Administración) → `{ aviso: { id, fecha, texto, contacto, estado, creado_por, cerrado_en, nota } }`. Para el operario por defecto, el día `fecha` (hoy o un día que viene en que trabaje el almacén). No crea tarea. Repetir con el mismo `id_cliente` devuelve el mismo. **Errores:** `DATOS_NO_VALIDOS` (sin texto o fecha pasada), `SIN_JORNADA` (ese día no trabaja el almacén), `NO_AUTORIZADO` (el operario).
- **`cancelar_aviso_almacen(aviso_id)`** (Administración) → `{ aviso }`, cerrado con la nota «Cancelado por Administración». Repetir no cambia nada. Desde la Tarea 29 🧪 el operario la usa solo para sus avisos a las tiendas (§9.9).
- El operario lo ve desde su día en `tarea_activa().avisos` y en `incidencias_abiertas()`, y lo cierra con `cerrar_incidencia`. Consta en el cierre del turno (sin el contacto, que solo está en la base de datos).

### 3.22 «Empezar turno» y «Fin de turno»: `empezar_turno_almacen()` · `fin_turno_almacen(confirmar?)` 🧪 (Tarea 35)
El operario abre y cierra su turno, por la mañana y por la tarde (propietario, 04/11/2026). Van en el Chromebook y en el Pixel, según `tarea_activa().turno` (§3.2). Solo el operario: Administración no ficha en esta tarea (`NO_AUTORIZADO`). Es el mismo registro de turnos de las tiendas (`turnos_tienda`, sin persona de tienda), y servirá después para el «Fin de turno» de las tiendas y para fichar.
- **`empezar_turno_almacen()`** → la `tarea_activa` (§3.2), ya con el turno abierto.
  - **Qué turno empieza:** el primero de hoy sin cerrar que aún no ha pasado su hora de fin; si han pasado todos, el último sin cerrar. Se puede empezar antes de la hora; cada tarea sigue saliendo a su hora.
  - **Si había otro abierto,** se cierra solo («no lo cerró el operario»). También uno de antes que no se empezó (su cierre dice «No empezó el turno»).
  - **Repetir no duplica.** Un turno cerrado no se vuelve a abrir.
  - **Errores:** `TURNOS_CERRADOS` («Ya has cerrado los turnos de hoy.») y `SIN_JORNADA` («Hoy no tienes turno.»).
- **`fin_turno_almacen({ confirmar? })`** → `{ cierre, tarea_activa }`: `cierre` es el id del cierre del turno (§4.4), que sale con su correo.
  - **Sin turno abierto,** no hace nada (`cierre: null`). Repetir no duplica.
  - **`RECUENTO_PENDIENTE`:** con el recuento de stock de ese turno sin hacer, no se cierra. El recuento sale en ese momento, aunque no sea su hora, para que la app vuelva a leer la hoja siempre (propietario, 04/11/2026). Mensaje: «Antes de cerrar el turno, haz el recuento de stock.». Trae `tarea` (el recuento) y `tarea_activa`.
  - **`CONFIRMAR_FIN_DE_TURNO`:** con otras obligatorias de ese turno sin hacer, hay que confirmar. Mensaje: «Te queda 1 obligatoria sin hacer: Revisar la impresora. ¿Cerrar el turno igualmente?». Trae `pendientes` (los títulos). Con `confirmar: true` se cierra, y en el cierre constan como no hechas.
- **Ejemplo:**
```js
const { data } = await supabase.rpc("fin_turno_almacen", { confirmar: false });
if (data.error?.codigo === "CONFIRMAR_FIN_DE_TURNO") { /* «Cerrar igualmente» → rpc con confirmar: true */ }
```

### 3.23 Recuento del almacén en la app: `recuento_almacen(tarea_id)` · `guardar_recuento_almacen(id_cliente, tarea_id, parte, lineas)` 🧪 (T-0023 · parte A)
Decisiones del propietario del 15 y el 16/12/2026, y del 22/12/2026 (T-0024 · parte A: lo movido y la segunda vuelta). **Solo con el ajuste del almacén `stock_almacen_activo` en `true`; está en `false` hasta el cambio (T-0025).** Con `false`, las dos funciones dan `NO_AUTORIZADO` «El recuento del almacén en la app todavía no está activado.» y las tareas de recuento siguen como hoy. Solo el operario (Administración: `NO_AUTORIZADO`).
- **Dónde:** en las tareas de recuento del operario (`contenido: "recuento"`: «Recuento» de las 12:45, el de las 17:55 si hay envío y el de las 18:15). Al abrir la tarea, `tarea.recuento` (§3.2) ya trae las líneas; `recuento_almacen(tarea_id)` → `{ recuento }` da lo mismo (para recargar). La tarea tiene que estar **en curso** (`iniciar_tarea`) para guardar.
- **T-0024 · parte A, qué líneas:** a diario, **solo las que se han movido** desde su último recuento y las que no se han contado nunca. El **viernes en el de las 12:45, todas** (`completo: true`). Con nada movido, una parte puede venir vacía: se manda con `lineas: []`.
- **T-0024 · parte A, segunda vuelta:** al guardar una parte, las líneas que no cuadran con el stock esperado piden **volver a contarlas una vez**: en cajas, si no coinciden; en gramos, si la diferencia es de más de 10 g o de más de un 5 %. El estado pasa a `cajas_segunda` o `gramos_segunda`. `cajas` / `gramos` traen solo esas líneas y `segunda_vuelta` viene en `true`. Se manda la misma parte otra vez, **con otro `id_cliente`** y solo esas líneas. Vale lo segundo. La pantalla sigue sin ver cifras.
- **T-0038 🧪, bajada grande:** si en la segunda vuelta lo contado sigue muy por debajo de lo que esperaba la app, esa línea necesita **`explicacion`** (10 letras como mínimo, 200 como máximo). En cajas y unidades, más de 5 y más de un 30 % por debajo; en gramos, más de 50 g y más de un 30 %. Lo decide el servidor: la pantalla no calcula nada.
  - Sin ella, `MOTIVO_OBLIGATORIO` y no se guarda nada de esa parte. El error trae `lineas: [{ tipo, producto_id, formato_id, materia_prima_id, texto, pregunta }]`, las que faltan por explicar. `pregunta`: «Has contado 0 de CBD Oil 20%: es mucho menos de lo que debería haber, recuerda que hay que contar y pesar todo para estar seguro, así como añadir las entradas. Si has hecho todo bien y no cuadra, explica qué ha podido pasar.» (en gramos, «Has contado 500 g de Kief Crema: …»).
  - Se manda otra vez la misma parte, con las mismas líneas y `explicacion` en las que la piden: `{ producto_id, formato_id, cajas: 0, explicacion: "…" }`. Vale el mismo `id_cliente`. Si al volver a contar sale bien, se manda la cifra nueva sin `explicacion`.
  - Una `explicacion` en una línea que no la necesita, o en la primera vuelta, no se guarda ni da error.
  - Al guardarse, Administración recibe un aviso por línea, con lo esperado, lo contado, quién y la explicación (§4.9).
- **Qué se cuenta, en este orden** (**a ciegas**: ninguna cifra, nada con qué comparar; lo contado es el stock):
  1. **Cajas:** cada producto activo (a la venta o solo regalo) en cada formato activo, **también a 0**, por categoría y en el orden del catálogo. Número entero de 0 a 9999.
  2. **Lo que se pesa, en gramos:** el granel de cada producto activo con **«Se pesa a granel»** (§4.6), por categoría, y **al final «Materias primas»** (las activas, §4.7). De 0 en adelante, con dos decimales como mucho.
- **`recuento`:**
```
{ tarea_id, estado: "cajas" | "cajas_segunda" | "gramos" | "gramos_segunda" | "cerrado", completo, segunda_vuelta,
  lineas_cajas, lineas_gramos,
  cajas: [ { categoria, lineas: [ { producto_id, formato_id, producto, formato, texto } ] } ],
  gramos: [ { categoria, lineas: [ { tipo: "granel" | "materia_prima", producto_id, materia_prima_id, texto } ] } ],
  cajas_en, gramos_en }
```
  - `estado`: `"cajas"` (toca contar las cajas), `"cajas_segunda"` (volver a contar las cajas que no cuadran), `"gramos"` (cajas guardadas; toca lo que se pesa), `"gramos_segunda"` (volver a pesar lo que no cuadra) o `"cerrado"` (todo guardado). `completo`: todo (`true`) o lo movido (`false`). `segunda_vuelta`: `true` en los dos estados de segunda vuelta.
  - `cajas` y `gramos` traen **lo que queda por contar** (vacío lo ya guardado). `lineas_cajas` y `lineas_gramos`, cuántas son. El último grupo de `gramos` es «Materias primas».
  - `texto`: lo que se enseña en cada línea («Lemoncello 4g», «Lemoncello», «Distillate»). Un hueco por línea para escribir la cifra.
- **`guardar_recuento_almacen({ id_cliente, tarea_id, parte, lineas })`**, en **dos envíos**, cada uno con **su propio `id_cliente`** (si se corta a mitad, las cajas no se pierden):
  - `parte: "cajas"`, `lineas: [{ producto_id, formato_id, cajas }]`, **todas** las líneas de cajas.
  - después, `parte: "gramos"`, `lineas: [{ producto_id, gramos }]` para el granel y `[{ materia_prima_id, gramos }]` para las materias primas, **todas**.
  - **Salida:** `{ recuento, ya_guardado, tarea, tarea_activa }`. Al guardar lo último, la tarea queda **hecha** (resultado «Recuento en la app: N líneas de cajas y M de gramos») y `tarea_activa` trae lo siguiente. Si no hay nada que pesar, las cajas ya lo cierran.
  - **Reintentar con el mismo `id_cliente`** no guarda otra vez: devuelve lo mismo con `ya_guardado: true`.
- **Errores** (mensaje tal cual):
  - `DATOS_NO_VALIDOS`: «Falta el id_cliente del recuento.», «Ese id_cliente ya se ha usado.», «La parte del recuento es «cajas» o «gramos».», «El recuento tiene que ser una lista de líneas.», «Cada línea lleva el producto, el formato y las cajas contadas (de 0 a 9999).», «Cada línea lleva el producto o la materia prima y los gramos (de 0 en adelante, con dos decimales como mucho).», «Hay líneas repetidas.», «Faltan por contar: Lemoncello 4g, ….» / «Faltan por pesar: ….» (con **`faltan`**, por categoría como `cajas`/`gramos`), «Hay líneas que no están en el recuento: vuelve a abrirlo.» (el catálogo ha cambiado: volver a pedir `recuento_almacen`).
  - `ESTADO_NO_VALIDO`: «Empieza primero la tarea.», «Primero las cajas: guárdalas y después lo que se pesa.», «Primero vuelve a contar las cajas que no cuadran.», «Las cajas ya están guardadas: ahora lo que se pesa.», «El recuento ya está guardado.».
  - `MOTIVO_OBLIGATORIO` (T-0038), con `lineas`: la `pregunta` si es una sola línea; «Hay 2 líneas con mucho menos de lo que debería haber. Explica qué ha podido pasar en cada una (10 letras como mínimo).»; o «Explica qué ha podido pasar con Kief Crema (10 letras como mínimo).» si lo escrito es corto. Más de 200 letras: `DATOS_NO_VALIDOS` «La explicación, en una línea (200 letras como máximo).».
  - `NO_ENCONTRADO` «Esa tarea no existe.» (no es suya o no es de recuento) y `NO_AUTORIZADO`.
- **Terminar sin guardar:** `terminar_tarea` sin `motivo` → `ELEMENTOS_PENDIENTES` (§3.3); con `motivo`, se termina. **T-0038 🧪:** con una bajada grande en la segunda vuelta, ni con `motivo`: `RECUENTO_PENDIENTE` «Este recuento no se puede terminar sin guardarlo: vuelve a contar lo que no cuadra y guárdalo.», con `tarea`.
- **Ejemplo:**
```js
const r1 = await supabase.rpc("guardar_recuento_almacen", { id_cliente: crypto.randomUUID(), tarea_id, parte: "cajas", lineas: cajas });
// r1.data.recuento.estado === "gramos" → la pantalla de lo que se pesa
const r2 = await supabase.rpc("guardar_recuento_almacen", { id_cliente: crypto.randomUUID(), tarea_id, parte: "gramos", lineas: gramos });
// r2.data.tarea.estado === "hecha"; r2.data.tarea_activa → lo siguiente
```

### 3.24 Entradas y cajas de categoría: `opciones_entrada_almacen` · `anadir_entrada_almacen` · `variedades_elemento` · `terminar_elemento_con_variedades` 🧪 (T-0024 · parte A)
Decisiones del propietario del 22/12/2026. **Solo con `stock_almacen_activo` en `true`** (con `false`: `NO_AUTORIZADO` «El stock del almacén en la app todavía no está activado.»).

**«Añadir entrada»** (el operario y Administración; las tiendas no). Se apunta cualquier día, fuera de las tareas. Suma al stock del almacén desde ese momento.
- **`opciones_entrada_almacen()`** →
```
{ granel: [ { producto_id, texto, categoria, con_materias_primas } ],
  unidades: [ { producto_id, formato_id, texto, categoria } ],
  materias_primas: [ { materia_prima_id, texto } ],
  produccion: [ { producto_id, formato_id, texto, categoria, gramos } ] }
```
  - `granel`: los productos con «Se pesa a granel». `con_materias_primas: true` (los productos con «Se fabrica con materias primas», §4.6; T-0032 🧪): **hay que pedir lo usado de cada materia prima**.
  - `unidades`: lo que se vende por unidad (cremas, aceites, vapers…).
  - `materias_primas`: las activas.
  - `produccion` (T-0024 · parte B): cada producto y formato con gramos (lo que se produce), para la producción a mano.
- **`anadir_entrada_almacen({ id_cliente, tipo, producto_id?, formato_id?, materia_prima_id?, cantidad, materias_primas? })`**:
  - `tipo: "granel"` + `producto_id` + `cantidad` (gramos, más de 0, dos decimales como mucho). Si es `con_materias_primas`, además `materias_primas: [{ materia_prima_id, gramos }]`: lo usado de cada una, con 0 (o sin mandar) las que no. Al menos una con más de 0. Restan de cada materia prima.
  - `tipo: "unidades"` + `producto_id` + `formato_id` + `cantidad` (de 1 a 9999).
  - `tipo: "materia_prima"` + `materia_prima_id` + `cantidad` (gramos).
  - `tipo: "produccion"` (T-0024 · parte B, producción a mano: minis o lo que se haga fuera de las listas) + `producto_id` + `formato_id` (de la lista `produccion`) + `cantidad` (cajas, de 1 a 9999). Suma las cajas y resta del granel cajas × gramos del formato. `entrada.texto`: «Producto formato».
  - **Salida:** `{ entrada: { id, tipo, producto_id, formato_id, materia_prima_id, texto, cantidad, registrada_en, materias_primas: [ { materia_prima_id, texto, gramos } ] }, ya_guardada }`. Reintentar con el mismo `id_cliente` devuelve lo mismo con `ya_guardada: true`.
  - **Errores** (`DATOS_NO_VALIDOS`, tal cual): «Falta el id_cliente de la entrada.», «La entrada es de «granel», «unidades», «materia_prima» o «produccion».», «Elige un producto que se pese a granel.», «Elige un producto que se venda por unidad.», «Elige un producto y un formato que se produzcan.», «Las cajas van de 1 a 9999.», «Elige una materia prima de la lista.», «Las unidades van de 1 a 9999.», «Los gramos tienen que ser más de 0, con dos decimales como mucho.», «Di cuánto has usado de cada materia prima.», «Cada materia prima usada lleva su nombre de la lista y los gramos (0 si no la has usado).», «Hay materias primas repetidas.», «Esta entrada no lleva materias primas.».

**Cajas de categoría** (solo el operario). En el +35 % de invernadero e indoor la lista pide cajas de la categoría («INVERNADERO TOTAL», «INDOOR TOTAL»). Al terminarlas, el operario dice de qué variedad son. `terminar_elemento` da `VARIEDADES_NECESARIAS` (§3.5).
- **`variedades_elemento(elemento_id)`** →
```
{ elemento_id, categoria_id, formato_id, categoria, formato, cajas,
  variedades: [ { producto_id, texto, con_granel, cajas } ] }
```
  - `cajas`: cuántas hay que repartir. `variedades`: los productos a la venta de esa categoría con ese formato.
  - `con_granel`: `true` / `false` según la app, o `null` si no se sabe. Se puede enseñar como «sin granel», sin cifras.
  - `cajas` de cada variedad: lo ya elegido, si lo hay.
  - Errores: `NO_ENCONTRADO` «Esa referencia no existe.»; `DATOS_NO_VALIDOS` «Estas cajas son de un producto: no hay que elegir variedades.».
- **`terminar_elemento_con_variedades({ elemento_id, variedades: [{ producto_id, cajas }] })`**: una o varias, con sus cajas (0 = no usada), que **suman `cajas`**. Cada variedad suma sus cajas y resta su granel. **Salida:** la de `terminar_elemento` (§3.5). Si ya está hecha, devuelve lo mismo.
  - Errores (`DATOS_NO_VALIDOS`): «Di qué variedades has usado y cuántas cajas de cada una.», «Cada variedad lleva un producto de la lista y sus cajas.», «Hay variedades repetidas.», «Las cajas de las variedades tienen que sumar N.» (con `cajas`). Además, los de `terminar_elemento`.

### 3.25 «Reposición extra»: `guardar_reparto` con `tipo: "extra"` 🧪 (T-0039)
Cajas a una tienda el mismo día, aparte de la bolsa de la mañana (decisión del propietario, 30 y 31/12/2026). Funciona como el reparto, pero se activa con su botón cuando hace falta. La piden **el operario y Administración**.
- **Entrada:** la de §3.14, sin `sale`. Todas las `lineas` (y las `peticiones`, si hay) van a **una sola tienda** de `catalogo().tiendas.reparto` (las de cerca; las demás reciben por envío).
- **Lo máximo que se puede llevar** (también en el envío; solo con el stock de la app): las cajas hechas del almacén más las que salen del granel, sin contar lo que ya está comprometido (reparto, envío, otras reposiciones extra y pedidos de cliente). No se coge de otra tienda. Si se pide más, no se guarda nada y responde `SIN_GRANEL` (§3.14), con una entrada en `referencias` por cada producto que se pasa: `hay` = el máximo y `mensaje`:
  - «Kush 4 gr: pides 10 y puedes llevar 6: 3 hechas y 3 por hacer.»
  - «Kush 4 gr: pides 9 y puedes llevar 8: 8 por hacer (en el almacén hay 5 más, para lo que ya está pedido).»
  - «Kush 4 gr: pides 5 y ahora no puedes llevar ninguna: no hay cajas ni granel para hacerlas.»
  - Si dos formatos gastan el mismo granel, se cuenta una sola vez y se reparte entre los dos.
- **Salida:** la de §3.14, con `tipo: "extra"`, `sale: null`, `sustituye_a: null` y `pedidos_cliente: []`. `texto_whatsapp` empieza por `REPOSICIÓN EXTRA dd/mm`. Cada una es nueva: no sustituye a la anterior ni al reparto. Reintentar con el mismo `id_cliente` no la duplica.
- **Errores:** los de §3.14, más `DATOS_NO_VALIDOS` «Una reposición extra va a una sola tienda. Haz una para cada tienda.» y `TURNOS_CERRADOS` «El almacén ya ha terminado por hoy: no se puede preparar una reposición extra.».
- **La tarea del operario:** «Prepara la reposición extra para [tienda]», urgente, con `contenido: "bolsas"`: primero las cajas que faltan (`referencia_produccion`) y luego la bolsa (`caja_bolsa`), como el envío. Se termina sola al marcar la última. Si al final falta alguna caja, se termina con motivo (`terminar_tarea`, §3.3) y va solo lo que se ha metido.
- **La tienda:** en cuanto está preparada le sale la tarea «Reposición extra» (§9.12). Si ya ha cerrado, le sale el siguiente día que abre. Va de camino hasta que la apunta, 7 días como mucho.
- **Para anularla:** Administración cancela la tarea (`cancelar_tarea`, §4.2) antes de que esté preparada. Si no se prepara ese día, no pasa al siguiente.

### 3.26 Dos operarios: cajas compartidas, «He hecho menos», la pregunta y «Añadir tarea» 🧪 (T-0030 y T-0044)
Cada operario tiene un **puesto**: `responsable` (por defecto) o `ayudante`. Está en `mi_perfil().puesto` y en `tarea_activa().puesto`. Las tareas son del responsable salvo lo que dice su plantilla (`plantillas_tarea.para`): del ayudante, el recuento de la mañana (12:15) y la limpieza de resinas; de los dos, «Orden y limpieza».

**Las cajas, una sola lista.** Producción del reparto, producción para el stock, y las cajas de las reposiciones extra, los envíos y los pedidos de cliente. El responsable las ve en su tarea de siempre. Al ayudante le salen en una tarea con `clave: "cajas"`, que enseña la tarea de la que son (`titulo`, `cajas_de` = su id, `elementos`), una detrás de otra y en el orden de siempre: la del reparto, la primera.
- **Elementos de producción, campos nuevos:** `por_hacer` (las que hay que hacer), `persona_id`, `persona`, `de_otro` (la tiene o la hizo el otro) y `estado_texto` («En proceso · Nombre», «Hecha · Nombre»; `null` si está libre o es de quien mira).
- **`iniciar_elemento`** de una que tiene el otro: **`LA_TIENE_OTRO`** «La está haciendo Nombre. Coge otra.». Refrescar la lista. Cada uno solo puede tener una en proceso.
- **`tarea.calculando`**: `true` mientras se calcula la producción para el stock. Mostrar «Calculando las cajas…»; la lista llega sola en unos segundos.
- La tarea con `clave: "cajas"` no se termina a mano (`ESTADO_NO_VALIDO`): se quita sola cuando no quedan cajas y vuelve si hay más.
- Al responsable no se le da por terminada la lista mientras el otro tenga una referencia en proceso: mientras, le sale lo siguiente.

**`terminar_elemento({ elemento_id, hechas? })`** · **`terminar_elemento_con_variedades({ elemento_id, variedades, hechas? })`**
- `hechas`: de 1 a `por_hacer`. Sin ese dato, todas. Con variedades, la suma de `variedades` tiene que ser `hechas`.
- `hechas: 0` («Ninguna») solo si está en proceso: queda libre y no se apunta nada.
- En el stock entran solo las hechas y se resta solo su granel. Lo que falta: en la producción para el stock se recalcula; en las demás queda una línea libre con lo que falta.
- Error `CANTIDAD_FUERA_DE_RANGO` «Las hechas tienen que estar entre 1 y N.», con `pedidas`. `VARIEDADES_NECESARIAS`, como siempre (§3.24).

**La pregunta: `tarea_activa().pregunta`.** `null`, o `{ tipo: "cuantas_hechas", elemento_id, producto, formato, pedidas, texto, motivo }`. Sale cuando algo corta las cajas (una tarea con hora, una urgente, un problema o el fin del turno) y la persona tiene una referencia en proceso. `texto`: «¿Cuántas has hecho de V2 10 gr?»; `motivo`: «Ahora toca: Recuento de stock…».
- Se contesta con `terminar_elemento` (o con variedades): «Todas» sin `hechas`; «He hecho menos» con el número; «Ninguna» con `0`. La respuesta ya trae la tarea que entra en `tarea_activa`.
- **«Fin de turno»** con una referencia en proceso: **`CUANTAS_HECHAS`** «Antes de cerrar el turno, di cuántas has hecho de V2 10 gr.», con `pregunta` y `tarea_activa`. Al contestar, repetir `fin_turno_almacen`.
- Si no se contesta, 15 minutos después del fin del turno la referencia queda libre y Administración recibe un aviso.

**`anadir_tarea({ id_cliente, titulo, cuando })`** → `{ tarea, tarea_activa }`. Solo el operario.
- `cuando`: `"ahora"` (Ahora mismo: urgente), `"hoy"` (Hoy) o `"cuando_pueda"` (Cuando se pueda: cuando no quede otra cosa, antes de «Orden y limpieza»).
- Va a la jornada de quien la pone y cuenta como las demás. Repetir con el mismo `id_cliente` no la duplica.
- Errores: `DATOS_NO_VALIDOS` (sin título, más de 200 letras o sin `cuando`) y `SIN_JORNADA`.

**Si el ayudante no viene.** Si a las 9:30 no ha empezado turno, el recuento de la mañana (12:45) y la limpieza de resinas pasan al responsable y Administración recibe un aviso. Si llega después, le vuelven las que el responsable no haya empezado. Si ese día no trabaja, todo es del responsable. La pantalla no hace nada.

## 4. Administración ✅ (Tarea 4)

### 4.1 `crear_tarea_admin` ✅
| Campo | Obligatorio | Notas |
| --- | --- | --- |
| `id_cliente` | sí | |
| `que` | sí | Título. |
| `para_quien` | no | Por defecto, el operario del almacén. |
| `cuando` | sí | `{ "tipo": "hoy" }` · `{ "tipo": "dia", "fecha": "..." }` · `{ "tipo": "antes_de", "fecha": "...", "hora": "11:30" }` |
| `duracion_min` | **sí** | Duración orientativa (§8). Solo sirve para detectar conflictos; la tarea termina cuando el operario la marca. |
| `urgente` | no | `false` por defecto. |
| `porque` | no | |
| `confirmar` | no | `false` = solo comprobar conflicto. |
| `decision_conflicto` | si hay conflicto | Para la tarea nueva (Tarea 29 🧪): `{ "accion": "nueva_manana" }`, `{ "accion": "nueva_despues" }` o `{ "accion": "no_crear" }`. Para mover otra: `{ "cede": "<tarea_id>", "accion": "despues|manana|cancelar" }` (solo las de `se_puede_mover: true`) |

- **No urgente y sin hora límite** ✅ Tarea 23: no sale mientras falte lo primero de la mañana (revisión inicial, «Prepara el reparto», la producción del reparto, las bolsas y la preparación del envío del viernes, las que haya), por la regla general de `tarea_activa` (§3.2), que vale para todas las tareas, no solo las de Administración. Las urgentes y las que tienen hora límite, como siempre.
- **Ventana** (`PLAN_TECNICO.md` §2.4): desde ahora (o el inicio del día elegido) hasta la hora de `antes_de` o, si no hay hora, hasta el final del turno en que empieza.
- Solo hay conflicto si **no cabe y alguna obligatoria que vence en la ventana queda en riesgo** (§6.4). Las que **ya vencieron** sin hacerse no están en riesgo (ya llegan tarde), pero **su duración cuenta** como tiempo ocupado (`vencidas_min`). Si no cabe pero no hay ninguna obligatoria en riesgo, **se crea** y el `encaje` lo avisa («No le da tiempo entera (faltan unos N min): lo que no termine pasa al día siguiente»), con `minutos_que_faltan`.
- **Sin falsa alarma** (Tarea 29 🧪, §6.4, 03/11/2026): una tarea **no urgente y sin hora límite** no da conflicto (espera a lo primero de la mañana, que va siempre antes): se crea y el `encaje` lo dice. El conflicto queda para las urgentes y las que tienen hora límite.
- Con conflicto, no la crea y devuelve `CONFLICTO` con `conflicto: { disponible_min, necesario_min, vencidas_min, minutos_que_faltan, obligatorias_en_riesgo: [{ tarea_id, titulo, vence, duracion_min, se_puede_mover }] }`. **`se_puede_mover`** (Tarea 29 🧪): `false` en lo que sale hoy del almacén, al reparto o a Nacex (producción del reparto, bolsas, salida, preparación del envío, pedidos de cliente para la tienda y por Nacex, «Lleva en el reparto lo que va a Nacex» y la salida a Nacex: el envío a Nacex es tan prioritario como el reparto), que **nunca se pasan a mañana, se dejan para después ni se cancelan**; con ellas, `DATOS_NO_VALIDOS` («… es del reparto o del envío de hoy…»). **La ventana pregunta primero por la tarea nueva** (§6.4) y, aparte, deja mover una de las que tienen `se_puede_mover: true`, diciendo cuál. Administración repite la llamada con `decision_conflicto`:
  - `nueva_manana` (Tarea 29 🧪): la tarea nueva se crea para **el siguiente día de trabajo** de esa persona, igual (urgente y con su hora límite a la misma hora, si las tenía); `decision.fecha` dice el día. Si no tiene ninguno en las dos semanas siguientes, `SIN_JORNADA`.
  - `nueva_despues` (Tarea 29 🧪): la tarea nueva se crea hoy **sin hora límite ni urgencia**: sale después de lo que está en riesgo.
  - `despues`: la que cede pierde su hora límite (se hace después de la nueva).
  - `manana`: la que cede deja de salir hoy y pasa al día siguiente como arrastrada.
  - `cancelar`: la que cede queda cancelada con su motivo.
  - `no_crear`: no se crea nada.
  La decisión queda en el registro (`conflicto_decidido`).
- `confirmar: false` solo comprueba: `{ tarea_id: null, comprobado: true, encaje, conflicto }` (o el error `CONFLICTO`).
- Una tarea para otro día prepara la jornada de ese día; lo pendiente se arrastra igualmente al llegar el día.
- **Salida:** `{ tarea_id, tarea, encaje: "...", conflicto: null|{...}, minutos_que_faltan, decision }`. Repetir con el mismo `id_cliente` devuelve la misma tarea (`ya_creada: true`).
- **Errores:** `CONFLICTO`, `FECHA_PASADA` (día u hora pasados, o su jornada de hoy ya terminó), `SIN_JORNADA` (ese día no trabaja), `DATOS_NO_VALIDOS` (sin duración, sin qué, «cuando» o decisión no válidos), `NO_ENCONTRADO` (`para_quien`).

### 4.2 `cancelar_tarea(tarea_id, motivo)` ✅
Pasa la tarea a `cancelada` con su motivo (obligatorio) y retira la llamada pendiente si tenía un problema abierto. **Salida:** `{ tarea }`. Ya cancelada: `aviso: YA_CANCELADA`. **Errores:** `DATOS_NO_VALIDOS`, `NO_ENCONTRADO`, `ESTADO_NO_VALIDO` (ya hecha o arrastrada).

### 4.3 `estado_actual()` ✅
Inicio del móvil. Solo lee (no genera nada). **Salida:** `{ ahora, fecha, operario, jornada: { id, sale, hay_envio, estado }, en_curso: tarea con sus elementos, reparto_de_hoy, problemas_abiertos: [...], incidencia_en_curso, incidencias_abiertas: [objeto incidencia, §3.11], arrastradas: [...], hoy: [{ id, titulo, estado, origen, obligatoria, urgente, hora, motivo, iniciada_en, terminada_en, minutos, interrupciones, cajas, minutos_trabajados, hecha_por }], retrasos_salida: [{ a_las, minutos, nueva_hora, sale, aviso }], correos_no_enviados: [{ tipo, asunto, estado: "fallido"|"dudoso", intentos, error, creado_en }], lectura_sheets: { ultima_correcta, ultimo_error } }`. `correos_no_enviados` = cierres o avisos de los últimos 7 días que no se han podido enviar (mostrarlos como aviso). `reparto_de_hoy` ✅ Tarea 9: el reparto aceptado hoy en la jornada del operario por defecto, el mismo objeto que en `tarea_activa` (`null` → «Preparar reparto»; si no, «Modificar reparto»).
- **`hoy`: `hecha_por`** ✅ Tarea 24: el nombre de quien cerró la tarea (la persona del registro «tarea_terminada»; en «Prepara el reparto», quien guardó el reparto). `null` si no está hecha.
- **`hoy`, orden** ✅ Tarea 23: primero lo hecho y lo que está en curso, por cuándo empezó (`iniciada_en`); después lo demás (pendiente, bloqueada, cancelada…), por su hora y su orden, como antes.
- **`hoy`**: `iniciada_en` y `terminada_en` (fecha y hora) y `minutos` ✅ Tarea 15: de inicio a fin; hasta ahora si está en curso; `null` si no ha empezado.
- **`hoy`**: `interrupciones: [{ a_las, por, siguio_a_las }]`, `cajas: { hechas, total }` y `minutos_trabajados` ✅ Tarea 21. `interrupciones`: cada vez que otra tarea (con hora o urgente) entró en un punto de encaje, en orden; `por` = título de la tarea que entró (o «Fin del turno» si se pausó sola al acabar el turno, Tarea 24); `siguio_a_las` = cuando volvió a estar en curso (`null` si aún no). Vacía si no hubo. `cajas` y `minutos_trabajados` solo en las tareas de producción (las que tienen referencias que producir; en las demás, `null`): cajas hechas de las totales, y el tiempo que la tarea ha estado en marcha: de cada vez que empieza o se retoma hasta que entra otra tarea o se termina (si está en curso, hasta ahora). Cuenta también el tiempo entre productos; no cuenta lo que estuvo interrumpida (la salida y la ruta).
- **`avisos_almacen`** ✅ Tarea 22: `[{ id, fecha, texto, contacto, estado, creado_por, cerrado_en, nota }]`, los avisos para el almacén que siguen abiertos (de hoy y de días que vienen), por fecha. Para verlos y cancelarlos (`cancelar_aviso_almacen`). `incidencias_abiertas` solo trae los avisos desde su día.
- **`tiempo_libre`** ✅ Tarea 15: `{ veces, minutos }`. Las tareas «Orden y limpieza» de hoy que se han empezado y sus minutos en total (la que está en curso, hasta ahora). Sin jornada: `{ veces: 0, minutos: 0 }`.
- **`cobertura_baja`** ✅ Tarea 15 (R4, `REGLAS_CALCULO.md` §4): `{ datos_leidos_en, productos: [{ producto, formato, total, necesidad_semana, semanas, motivo }], avisos: [texto] }`. Solo los productos por debajo de 2 semanas («LO QUE HAY EN TOTAL» de PRINCIPAL frente a 2 × «1 SEMANA NECESIDADES»), de menos a más semanas; Invernadero e Indoor, una fila por categoría; `formato` siempre `""` (la hoja da el total por producto). Sin minis, vapers ni lo que tiene necesidad 0. `avisos`: datos de la hoja que no se han podido calcular. Lo calcula el servidor cada vez que lee la hoja para el reparto, el envío o la lista de stock, y lo guarda con esa lectura; aquí sale la última, con su hora (`datos_leidos_en`). Si aún no hay ninguna: `{ datos_leidos_en: null, productos: [], avisos: [] }`.
  - **`faltan` y `unidad`** 🧪 T-0046, en cada producto: lo que falta para llegar a 2 semanas (2 × `necesidad_semana` − `total`, redondeado hacia arriba) y en qué se mide, `"g"` o `"unidades"`.
- **`reparto_de_hoy.cajas` y `envio_de_hoy`** 🧪 T-0046: el total de cajas del reparto de hoy y `{ reparto_id, aceptado_en, cajas }` del envío de hoy (`null` si no hay). Solo cajas de producto: no cuentan las peticiones, el material ni los pedidos de cliente, que van en su propia bolsa. `cajas` solo está aquí; `tarea_activa().reparto_de_hoy` sigue como estaba.
- **`almacen_ahora`**: quitado 🧪 en la v1.50 (T-0041, 30/12/2026). En producción sigue hasta que pase este cambio.

### 4.4 `cierre(cierre_id)` · `cierres_recientes(limite)` ✅
Cierre **por turno** (13:00 y 18:30 de lunes a jueves; 13:00 el viernes, según el horario), generado solo y enviado **por correo**, una sola vez.
- **Desde la Tarea 35 🧪:**
  - **El cierre sale al pulsar «Fin de turno»** (§3.22). Si no se pulsa, el turno se cierra solo al empezar el siguiente o a medianoche (00:05 de Madrid). Un turno que no se empezó también tiene su cierre.
  - **`contenido.turno_operario`:** `{ como, empezado, terminado, al_dia_siguiente }`, con las horas en «HH:MM».
  - **`como`:**
    - `"operario"`: lo cerró él;
    - `"solo"`: no lo cerró el operario;
    - `"sin_empezar"`: no lo empezó (`empezado` y `terminado`, `null`);
    - `"abierto"`: el turno seguía abierto al generarse el cierre.
  - **`al_dia_siguiente`:** `true` si se cerró solo a medianoche.
  - **El correo lo dice en la segunda línea,** con uno de estos textos:
    - «Turno de 08:28 a 11:16.»;
    - «Turno desde las 15:28. No cerrado por el operario: se cerró solo al acabar el día.» (o «a las 15:30»);
    - «No empezó el turno: no pulsó «Empezar turno».».
  - **Un cierre sin recuento no cuenta como recuento:** el almacén sigue contando desde el último recuento hecho (R1c).
- `cierre` → `{ id, fecha, turno, generado_en, enviado_en, canal, contenido, texto }` (`texto` = el del correo).
- **Desde la T-0028 🧪 (propietario, 24/12/2026), en el almacén:**
  - **HECHO** sale por orden de inicio, con todo lo trabajado en el turno: «- 08:50 – 10:00 · 50 min (1 pausa) · Producción del reparto → Hecho». Los minutos son los **trabajados**: los tramos en curso del registro (`tarea_iniciada` hasta `tarea_pausada`, `problema_abierto`, `tarea_terminada` o `tarea_cancelada`), sin las pausas. Los avisos van en el orden en que se guardaron: la pausa de fin de turno lleva la hora de fin del turno aunque se guarde después.
  - Lo empezado sin terminar va en ese orden marcado «SIN TERMINAR (en este turno, 3 referencias y 22 cajas; van 4 de 8)» y en el apartado **EMPEZADO SIN TERMINAR**, antes de NO HECHO: «  · V2 4g: 29 cajas · 11:36 – 12:45 · 68 min» por cada referencia hecha en el turno y «Queda pendiente:» con las que faltan.
  - Los minutos de una referencia también son los trabajados: de su inicio (o de cuando se volvió a la tarea en este turno) a su fin, sin los ratos en que la tarea estuvo parada por otra, que salen en esa otra tarea. Ejemplo: V2 4g de 11:36 a 12:45 con un pedido de 12:00 a 12:20 en medio → «V2 4g: 29 cajas · 11:36 – 12:45 · 49 min (1 pausa)» y el pedido, «12:00 – 12:20 · 20 min», en HECHO.
  - El asunto y el resto del correo, igual; las tiendas, igual.
- `cierres_recientes(limite = 10, máx. 50)` → `{ cierres: [{ id, fecha, turno, generado_en, enviado_en, hechas, sin_hacer, problemas, incidencias }] }`.
- **Contenido** (`MODELO_DATOS.md` §3.12): `hecho` [{ titulo, resultado, hora }] (almacén, desde la T-0028 🧪: + { inicio, fin, minutos, pausas, inicio_en, en_curso }, por orden de inicio) · `empezado` (almacén, T-0028 🧪) [{ titulo, estado, origen, inicio, fin, minutos, pausas, inicio_en, en_curso, hecho: [{ producto, formato, cajas, inicio, fin, minutos, pausas }], pendiente: [{ producto, formato, cajas, hechas }], cajas, referencias, referencias_hechas }] · `no_hecho` [{ titulo, estado, motivo, pasa_a_manana }] (obligatorias y de Administración de ese turno; las de todo el día, en el último) · `problemas` [{ tarea, descripcion, abierto, minutos, mas_de_5_min, solucion, estado, llamadas }] · `incidencias` [objeto incidencia (§3.11) + { tarea, inicio, fin }] (las abiertas o cerradas en el turno y las que siguen abiertas de otros días) · `arrastrados` { llegaron (primer turno), pasan_a_manana (último turno) } · `retrasos_salida` y `cruce_retrasos` { cajas_reparto, cajas_a_producir, cajas_producidas, tiendas, incidencias_manana, minutos_incidencias_manana } (turno de mañana, si hubo retraso) · `siguiente` (lo que queda para la tarde, o lo que toca el próximo día de trabajo) · `calidad` solo el viernes y solo `{ "limpieza_viernes": true|false }`.

### 4.5 `historico_dia(fecha)` · `historico_dias(desde, hasta)` ✅ (Tarea 13)
Pantalla **Histórico** de Administración (`ESTADO_DEL_SISTEMA.md` §8): con un calendario, cualquier día. **Solo consulta**; siempre del operario por defecto.
- **`historico_dia(fecha)`** → `{ fecha, jornada, reparto, envio, pedidos_cliente, cierres, tareas }`:
  - `jornada`: `{ id, sale, hay_envio, estado }` o `null` si ese día no hubo jornada.
  - `reparto` y `envio`: el mismo objeto que `reparto_de_hoy_detalle` (§3.15: quién salió, líneas por tienda, `peticiones` y `texto_whatsapp` para «Copiar para WhatsApp»), o `null`.
  - `pedidos_cliente`: los de ese día (objeto pedido, §3.17; su `fecha` es la del reparto que los lleva o la de la salida a Nacex).
  - `cierres`: los de ese día, como `cierre` (§4.4): `{ id, fecha, turno, generado_en, enviado_en, canal, contenido, texto }`.
  - `tareas`: `{ hechas: [{ titulo, resultado, hora }], no_hechas: [{ titulo, estado, motivo, pasa_al_dia_siguiente }] }`.
  - Un día sin jornada devuelve todo vacío (`null` y listas vacías), sin error.
- **`historico_dias(desde, hasta)`** → `{ dias: [{ fecha, reparto, envio, pedidos_cliente, cierres, tareas_hechas }] }`: solo los días con algo (reparto, envío, pedidos, cierres o tareas hechas), para marcarlos en el calendario. Como mucho un año.
- **Errores:** `NO_AUTORIZADO` (el operario no lo usa), `DATOS_NO_VALIDOS` (sin fecha; periodo al revés o de más de un año).

### 4.6 Catálogo de productos, precios y packs 🧪 (T-0020 · Tarea 48)
Pantalla **«Catálogo»** del panel de Administración (la hará el agente del panel). El catálogo vive en la base de datos: **categorías** (Exterior, Invernadero…), sus **formatos** con precio («4g», «10g», «unidad»…), los **productos** (variedades) de cada categoría y los **packs**. Se activa y se desactiva; **nada se borra** (no hay funciones de borrar). Todo es **solo Administración**: una tienda o el operario reciben `NO_AUTORIZADO`.

**Reglas comunes**
- **Precios:** en euros con IVA (PVP), con dos decimales como mucho, nunca negativos. Van como número (`18`, `13.5`); `null` = sin precio.
- **Nombres:** obligatorios. Se guardan como se escriben, sin los espacios de los extremos. Se comparan **sin mayúsculas y sin ningún espacio**: «4g» y «4 G» son el mismo, «High tech» y «hightech» también. Repetido → `DATOS_NO_VALIDOS` «Ya hay una categoría / un formato / un producto / un pack con ese nombre.» Los formatos no se repiten **dentro de su categoría**; categorías, productos y packs, en todo el catálogo.
- **`orden`:** opcional. Al crear sin `orden`, va al final (de 10 en 10). Al cambiar sin `orden`, se queda el que tenía.
- **Cada cambio queda en el registro** (quién y cuándo). Los cambios de precio guardan el precio anterior y el nuevo.

**`catalogo_productos()`** → (también lo devuelven las cuatro `guardar_*`)
```
{ categorias: [ { id, nombre, orden, activa,
    formatos: [ { id, nombre, precio, precio_complemento, orden, activo } ],
    productos: [ { id, nombre, estado, orden, se_pesa_granel, se_fabrica_con_materias_primas,
      formatos: [ { formato_id, nombre, precio_propio, precio_complemento_propio, precio, precio_complemento, activo } ] } ] } ],
  packs: [ { id, nombre, precio, orden, activo,
    cajas: [ { formato_id, categoria, formato, cantidad, producto_id, producto } ] } ] }
```
- Todo, incluido lo desactivado, en su `orden` (y por nombre a igual orden). Los formatos de cada producto, en el orden de los formatos de su categoría.
- En los formatos de un producto, **`precio` y `precio_complemento` son los que valen**: el propio si lo tiene (`precio_propio`, `precio_complemento_propio`) y, si no, el del formato de la categoría. Cada uno por separado: un producto puede tener precio propio y el complemento de la categoría. `activo: false` = el formato se quitó del producto (sigue ahí con sus precios propios, por si vuelve).
- `estado` del producto: `"venta"` (a la venta), `"regalo"` (solo regalo) o `"desactivado"`.
- **`se_pesa_granel`** (T-0023 · parte A 🧪): la casilla **«Se pesa a granel»**. Si es `true`, en el recuento del almacén su granel se cuenta en gramos, además de sus cajas (§3.23).
- **`se_fabrica_con_materias_primas`** (T-0032 🧪): la casilla **«Se fabrica con materias primas»**. Si es `true`, su entrada de granel pide lo usado de cada materia prima (§3.24).
- Las cajas de un pack llevan la categoría y el formato. **`producto_id` y `producto` (el nombre)** (T-0022 · Tarea 51 🧪): si la caja es de **producto fijo**, ese producto; si es **«cualquiera de la categoría»**, `null` y la variedad la elige la tienda al vender.

**`guardar_categoria(id?, nombre, orden?, activa?)`**
- `activa` sin dar: `true` al crear; al cambiar, la que tenía.
- **No se desactiva** si tiene productos a la venta o la usa un pack activo: `ESTADO_NO_VALIDO` «No se puede desactivar la categoría «Vapers»: la usa el pack «2 vapers».» (con « y N más» si hay más). La respuesta trae `usado_por` con todos (`["el producto «…»", "el pack «…»"]`).

**`guardar_formato(id?, categoria_id, nombre, precio?, precio_complemento?, orden?, activo?)`**
- Guarda los precios **tal como llegan** (`null` = sin precio): al cambiar, mandar siempre los dos.
- El complemento no puede ser mayor que el precio ni ir sin precio. Un formato **no cambia de categoría** (se crea uno nuevo en la otra).
- **No se desactiva** si lo usa un producto a la venta o un pack activo (mismo error que arriba: «… el formato «4g»: lo usa el pack «Pack invernadero» y 2 más.»).
- **No se le quita el precio** si un producto a la venta lo toma de aquí (sin precio propio): «No se puede quitar el precio: «X» está a la venta y no tiene precio propio en 10g. Pon precio a «X» o márcalo como Solo regalo.»

**`guardar_producto(id?, categoria_id, nombre, estado, formatos, orden?, se_pesa_granel?, se_fabrica_con_materias_primas?)`**
- **`se_pesa_granel`** (T-0023 · parte A 🧪): `true`/`false`. Sin mandarlo (o `null`), se queda como estaba; al crear, `false`. El registro guarda el de antes y el nuevo.
- **`se_fabrica_con_materias_primas`** (T-0032 🧪): `true`/`false`. Sin mandarlo (o `null`), se queda como estaba, también si cambia de categoría; al crear, el de su categoría. El registro guarda el de antes y el nuevo.
- `formatos`: `[{ formato_id, precio?, precio_complemento? }]`; `precio` o `precio_complemento` sin dar o `null` = el de la categoría. **La lista sustituye a la anterior**: el formato que no viene se desactiva (no se borra) y, si vuelve, se reactiva. Sin lista = lista vacía.
- Solo formatos **de su categoría**: «El formato «4g» no es de Prueba: un producto solo lleva formatos de su categoría.» El mismo formato dos veces, error.
- **A la venta** necesita al menos un formato, precio en todos (propio o de la categoría), formatos activos y la categoría activa: «Pon precio a «X» en 10g o márcalo como Solo regalo.» / «Elige al menos un formato con precio para «X» o márcalo como Solo regalo.» **Solo regalo** y **desactivado** pueden ir sin precio.
- **Producto fijo de un pack activo** (T-0022 · Tarea 51 🧪): no se puede **desactivar**, pasar a **«Solo regalo»**, **cambiar de categoría** ni **quitarle ese formato**. `ESTADO_NO_VALIDO` con el pack y `usado_por` (todos): «No se puede desactivar «Forte»: lo usa el pack «2 Forte» y 1 más.», «No se puede pasar «Forte» a Solo regalo: …», «No se puede cambiar de categoría «Forte»: …», «No se puede quitar el formato «10g» a «Kush»: …». Con los packs desactivados, se puede. Lo demás (precio, nombre, orden, otros formatos) se cambia como siempre.

**`guardar_pack(id?, nombre, precio, cajas, orden?, activo?)`**
- `cajas`: `[{ formato_id, cantidad, producto_id? }]`, en el orden en que se enseñan. **La lista sustituye a la anterior.** Al menos una caja; `cantidad` de 1 a 10 (si no, `CANTIDAD_FUERA_DE_RANGO` «La cantidad de cada caja va de 1 a 10.»); la misma caja dos veces (el mismo formato y el mismo producto fijo, o el mismo formato «cualquiera»), error («Invernadero 4g está dos veces: pon una sola caja con la cantidad.», ««Forte» (Aceites y cremas unidad) está dos veces: …»).
- **`producto_id`** (T-0022 · Tarea 51 🧪, decisión del propietario del 15/12/2026): sin dar o `null` = **«cualquiera de la categoría»** (la variedad se elige al vender); con un producto = **caja de producto fijo** (en la venta solo vale ese producto). En un mismo pack se pueden mezclar, también del mismo formato (una fija de «Forte» y otra «cualquiera»; o dos fijas de productos distintos). El producto tiene que ser **de la categoría del formato** («… no es de Aceites y cremas: en una caja de Aceites y cremas unidad solo va un producto de Aceites y cremas.») y **tener ese formato activo** (««X» no tiene el formato 10g.»); en un pack activo, además, **a la venta** (««X» no está a la venta: en un pack activo, cada caja fija tiene que ser de un producto a la venta.»). Un `producto_id` que no existe: `NO_ENCONTRADO`. Todo `DATOS_NO_VALIDOS` salvo eso.
- El registro guarda las cajas de antes y de después, con su `producto_id`.
- `precio` mayor que 0. Un pack activo solo lleva formatos activos de categorías activas.
- `activo` sin dar: `true` al crear; al cambiar, el que tenía.

**Errores:** los de arriba, `NO_ENCONTRADO` (el `id`, la categoría o un formato no existen) y `NO_AUTORIZADO`.

**Precarga (en pruebas):** Exterior (3g 10 € · 10g 25 €), Invernadero (4g 18 € · 10g 37 €), High tech (4g 22 € · 10g 47 €), CBDX (2g 13 €, complemento 10 € · 4g 26 € · 10g 57 €), Aceites y cremas (unidad, sin precio), Vapers (unidad 40 €), Otros (unidad, sin precio); packs: Pack invernadero (Invernadero 4g + 10g, 50 €), Pack high tech (High tech 4g + 10g, 65 €), Pack CBDX (CBDX 4g + 10g, 80 €), Pack mixto (1 Invernadero 4g + 2 High tech 4g, 50 €), Pack mixto CBDX (Invernadero 4g + High tech 4g + CBDX 4g, 54 €), 2 vapers (2 Vapers unidad, 59 €). Sin productos: los da de alta Administración.

### 4.7 Materias primas y último recuento del almacén 🧪 (T-0023 · parte A)
Decisiones del propietario del 15 y el 16/12/2026. **Solo Administración** (el operario y las tiendas: `NO_AUTORIZADO`). No dependen del ajuste `stock_almacen_activo`: la lista se puede preparar ya.

**`materias_primas()`** → `{ materias_primas: [ { id, nombre, orden, activa } ] }`, todas (también las desactivadas), por `orden` y nombre. Solo se cuentan a granel, en gramos, al final del recuento del almacén (§3.23). En pruebas: Distillate y CBDX.

**`guardar_materia_prima(id?, nombre?, orden?, activa?)`** → lo mismo que `materias_primas()`, ya actualizado.
- Sin `id`, añade: `nombre` obligatorio; sin `orden`, al final (de 10 en 10); activa.
- Con `id`, cambia lo que se manda (lo que no, se queda). **Quitar = `activa: false`**: no se borran.
- Nombres como en el catálogo (§4.6): sin los espacios de los extremos y comparados sin mayúsculas ni espacios.
- **Errores:** `DATOS_NO_VALIDOS` «Escribe el nombre de la materia prima.» / «Ya hay una materia prima con ese nombre.»; `NO_ENCONTRADO` «Esa materia prima no está en la lista.».
- Cada cambio queda en el registro (quién y cuándo, con el nombre y el estado de antes).

**`ultimo_recuento_almacen()`** → el último recuento del almacén, con sus cifras:
```
{ recuento: { id, fecha, tarea_id, tarea, estado: "cajas_segunda" | "gramos" | "gramos_segunda" | "cerrado", cajas_en, gramos_en, por } | null,
  cajas: [ { categoria, lineas: [ { producto_id, formato_id, producto, formato, texto, cajas } ] } ],
  gramos: [ { categoria, lineas: [ { tipo, producto_id, materia_prima_id, texto, gramos } ] } ] }
```
- `estado: "gramos"` = solo se guardaron las cajas (la tarea se terminó con motivo o sigue a medias); `gramos` viene vacío.
- `por`: el nombre de quien lo hizo. Sin recuentos: `recuento: null` y listas vacías.
- **Lo contado es el stock del almacén desde ese momento** (cada línea, desde su hora). La vista del stock con lo que pasa después (producción y salidas) es la T-0024.

### 4.8 Stock del almacén, merma y nombres de la hoja 🧪 (T-0024 · parte A)
Decisiones del propietario del 22/12/2026. **Solo Administración.** `stock_almacen` y `merma_almacen` **solo con `stock_almacen_activo` en `true`** (si no, `NO_AUTORIZADO`). Los nombres de la hoja se pueden preparar ya. La pantalla del stock es la T-0027. «Añadir entrada»: las mismas funciones que el operario (§3.24).

**`stock_almacen()`** → el stock del almacén según la app, ahora:
```
{ a_las, sin_recuento,
  cajas: [ { categoria, lineas: [ { tipo: "cajas", producto_id, formato_id, materia_prima_id, texto, esperado, contado, contado_en, movimientos } ] } ],
  gramos: [ { categoria, lineas: [ { tipo: "granel" | "materia_prima", … lo mismo } ] } ] }
```
- `esperado` = `contado` (el último recuento de esa línea, a las `contado_en`) + `movimientos` (entradas, producción y salidas desde entonces). Sin recuento todavía (T-0032 🧪): `contado` y `contado_en`, `null`; con alguna entrada o producción, `esperado` = `movimientos`, desde 0; sin ninguna, los tres `null`. `sin_recuento`: cuántas líneas no se han contado nunca.
- Lo que se vende por unidad va en `cajas` (unidades). El último grupo de `gramos` es «Materias primas».

**`merma_almacen(desde, hasta)`** → las diferencias de los recuentos entre esas fechas (las dos, obligatorias; un año como mucho):
```
{ desde, hasta, lineas: [ { fecha, recuento_id, tipo, producto_id, formato_id, materia_prima_id, texto,
                            esperado, contado, primera_vuelta, diferencia, contado_en } ] }
```
- Una línea por cada línea contada que no cuadraba: `diferencia` = `contado` − `esperado`, negativa si falta. `primera_vuelta`: lo de la primera vuelta, si se volvió a contar; si no, `null`.
- Error: `DATOS_NO_VALIDOS` «Elige las fechas: desde y hasta (un año como mucho).».

**`nombres_hoja()`** → `{ nombres: [ { texto, gramos, producto_id, categoria_id, producto, categoria } ], sin_catalogo: [ texto ] }`.
- `nombres`: los guardados.
- `sin_catalogo`: los nombres de las listas de los últimos 30 días que no se encuentran en el catálogo. Mientras estén ahí, esas cajas no cuentan en el stock de la app.

**`guardar_nombre_hoja(texto, producto_id?, categoria_id?, gramos?)`** → lo mismo que `nombres_hoja()`.
- A qué producto (o, para cajas de categoría, a qué categoría) corresponde un nombre de la hoja.
- `gramos` (T-0024 · parte B): solo para el formato con esos gramos; sin `gramos`, para todos. Un mismo nombre puede ir a un producto con 2 g y a otro con 4 g. Primero vale el de los gramos del formato; si no hay, el de sin gramos.
- Sin producto ni categoría, se quita (el de esos gramos, o el de sin gramos).
- Errores: `DATOS_NO_VALIDOS` «Escribe el nombre como aparece en la hoja.» / «Elige un producto o una categoría, no los dos.» / «Los gramos tienen que ser más de 0, con dos decimales como mucho.»; `NO_ENCONTRADO`.

### 4.9 Los operarios del almacén en el panel 🧪 (T-0030)
- **`estado_actual().operarios`**: uno por operario, el responsable primero: `{ id, nombre, puesto, trabaja_hoy, entra: "09:00", sale: "12:30", sin_empezar_desde, turno, en_curso, en_proceso, cajas_hechas, tareas }`.
  - `sin_empezar_desde`: la hora a la que sus tareas pasaron al responsable por no haber empezado turno; `null` si no ha pasado.
  - `turno`: como en `tarea_activa` (§3.2); `null` si no tiene jornada. `en_curso`: su tarea, como en §3.2, o `null`.
  - `en_proceso`: `{ producto, formato, cajas, desde, para }` o `null`.
  - `cajas_hechas`: `[{ producto, formato, cajas, pedidas, para, inicio, fin, minutos }]`, quién hizo cada referencia y cuánto tardó.
  - `tareas`: `[{ id, titulo, estado, hora, iniciada_en, terminada_en, motivo }]`, las de su jornada.
- **`estado_actual().avisos_operarios`**: `[{ id, asunto, texto, fecha, hora }]`: no ha empezado turno, una referencia que quedó sin apuntar o una bajada grande en el recuento del almacén (T-0038 🧪: «Recuento del almacén: mucho menos CBD Oil 20% unidad» · «Nombre ha contado 0 de CBD Oil 20% y la app esperaba 20.» y «Su explicación: «…»»). También llegan por correo. Desde la T-0046, los que no tienen «Visto», de cualquier día, los más nuevos primero (antes, solo los de hoy).
- **`marcar_aviso_visto({ aviso_id })`** (T-0046), botón «Visto». Guarda quién y cuándo; deja de salir y de contar en el rojo para todas las personas de Administración. Repetirla no cambia nada. **Salida:** `{ avisos_operarios }`, la lista que queda. **Errores:** `NO_ENCONTRADO`; `NO_AUTORIZADO` para el operario o una tienda.
- Lo demás de `estado_actual` (`en_curso`, `hoy`, `turno`…) sigue siendo del responsable.
- **`historico_dia(fecha).cierres`**: cada cierre trae `operario` (el nombre), porque puede haber uno por persona y turno.

### 4.10 Previsión de todos los productos: `prevision_stock()` 🧪 (T-0046)
Solo Administración y solo lectura, para la pantalla «Stock». **Salida:** `{ datos_leidos_en, gramos: [fila], unidades: [fila], avisos: [texto] }`.
- **`gramos`**, lo que se pesa; **`unidades`**, lo demás.
- **Fila:** `{ producto, tipo: "producto" | "materia_prima", unidad: "g" | "unidades", necesidad_semana, total, semanas, faltan, avisa }`.
  - `necesidad_semana`: la venta semanal (lo salido de las tiendas en las 4 semanas anteriores ÷ 4). `total`: lo que hay entre el almacén y las tiendas.
  - `semanas`: para cuántas da; `null` si no se vende. `faltan`: lo que falta para 2 semanas; 0 si ya hay.
  - Sin recuento, las cuatro cifras son `null` y el porqué va en `avisos`.
  - `avisa: false`: minis y vapers, que no entran en «Productos con menos de 2 semanas». Aquí salen con sus cifras, sin pintarlos como aviso.
- **Orden:** de menos a más semanas; al final, lo que no se vende o no tiene recuento.
- **Las mismas cifras que `cobertura_baja`:** sale de la misma lectura, que el servidor guarda entera. No se recalcula al abrir la pantalla; `datos_leidos_en` dice de cuándo es.
- **Errores:** `NO_AUTORIZADO`.

## 5. Internas (no las llaman las pantallas)

| Función | Quién la llama | Qué hace |
| --- | --- | --- |
| `motor.generar_jornada(persona, fecha)` ✅ | Tarea programada de las 06:00 y `tarea_activa` | Crea la jornada, arrastra lo pendiente y crea las tareas del día. Idempotente. |
| `motor.generar_cierre(jornada, turno, ahora)` ✅ | Tarea programada `generar_cierres_turno` (a y media y en punto de 11, 12, 16 y 17 UTC, lunes a viernes: cubre las 13:00 y las 18:30 de Madrid en verano e invierno). 🧪 Tarea 35: `motor.cerrar_turno_almacen`, al pulsar «Fin de turno», al empezar el siguiente o con la tarea programada `cerrar_turnos_olvidados` (a las 22:05 y 23:05 UTC: las 00:05 de Madrid en verano e invierno), que solo cierra los turnos de ayer que quedaron sin cerrar | Congela el cierre, cierra la jornada tras el último turno y pide el correo. Idempotente. |
| `enviar_correo` (función del servidor) ✅ | Solo la base de datos, con solicitud interna de un solo uso (`x-solicitud`); las pantallas no pueden | Reclama el envío (`servidor_correo_reclamar`), lo manda con Resend (secreto `RESEND_API_KEY`) y anota la respuesta (`servidor_correo_respuesta`): enviado; **rechazado** (Resend respondió con un error) → se reintenta a los 5 min, hasta 3 intentos; **dudoso** (sin respuesta a tiempo) → no se reintenta. El fallo final sale en `estado_actual`. |
| `motor.reintentar_correos(ahora)` ✅ | Tarea programada `reintentar_correos`, cada minuto | Vuelve a pedir los correos rechazados cuya espera de 5 min ha pasado. |
| `hook_antes_de_crear_usuario(event)` ✅ | Supabase Auth, antes de crear un usuario (hook «Before User Created») | Solo deja crear el usuario si su correo está en `cuentas_autorizadas` (configuración del entorno). Si no: error 403 «Esta cuenta no tiene acceso a Osasun Operations. Pide acceso a Administración.» |
| `motor.tras_crear_usuario` (disparador en `auth.users`) ✅ | Al crearse el usuario | Da de alta su persona con el rol, el centro y el horario de la lista. Nunca impide el alta. |
| `motor.auditoria()` · `motor.huella_estructura()` ✅ (Tarea 19) | El coordinador, con el conector (`postgres`); también `service_role`. Nadie con sesión | Solo leen. La auditoría: migraciones, huella de la estructura, RLS, permisos de las funciones, disparadores, tareas programadas, configuración, últimos datos y `avisos` (ver `docs/AUDITORIA.md`). La huella es la de la prueba 00. |
| `prueba.fijar_condicion(jornada, condicion, valor)` ✅ | Solo las pruebas, solo en el entorno de pruebas | Simula `SALE:`, envío y eventos hasta que tengan su función real. Nadie tiene permiso para usarla. |
| `prueba.invocar(funcion, persona, cuerpo)` ✅ | Solo las pruebas, solo en el entorno de pruebas | Llama a una función del servidor desde la base de datos con una solicitud interna. |
| `servidor_preparar` · `servidor_guardar_lectura` · `servidor_guardar_reparto` · `servidor_reparto_por_id_cliente` · `servidor_reparto_anotar_id_cliente` (Tarea 10) · `servidor_preparar_pedido` · `servidor_guardar_pedido_cliente` · `servidor_asignar_pedidos` (Tarea 12) · `servidor_guardar_peticiones` (Tarea 13) · `servidor_guardar_cobertura` (Tarea 15) · `servidor_guardar_stock` · `servidor_canjear_solicitud` · `servidor_correo_reclamar` · `servidor_correo_respuesta` (y `servidor_correo_resultado`, de la Tarea 4) ✅ | Solo las funciones del servidor (rol `service_role`) | Guardan lo que el servidor ha calculado. Ningún usuario puede llamarlas: nadie guarda un reparto o una lista sin pasar por el cálculo. |

## 6. Trazabilidad con las pantallas de §8

| Pantalla (§8) | Funciones |
| --- | --- |
| Chromebook: una tarea, su porqué, abajo Empezar/Terminada e Incidencia, «lo que viene después» | `tarea_activa`, `iniciar_tarea`, `terminar_tarea`, `crear_incidencia` |
| Chromebook, arriba: «Preparar reparto» / «Modificar reparto» y «Cerrar incidencias» (con el número) | `tarea_activa` (`reparto_de_hoy`, `incidencias_abiertas`), `incidencias_abiertas`, `cerrar_incidencia` |
| Listas de producción (él elige el orden) | `tarea_activa` (elementos), `iniciar_elemento`, `terminar_elemento`, `lista_stock` |
| «Producción del reparto»: referencia sin granel → «Quitarlo» o «Cogerlo de otra tienda» | `tarea_activa` (elementos con `sin_granel`), `resolver_sin_granel` |
| «Salida del reparto» (o el panel, si sale Administración): paradas «Recoge N … en … y déjalas en …», atascados por recoger y, el viernes, «A la vuelta, pasa por Nacex…» (Tarea 46) | `tarea_activa` / `estado_actual` (`reparto_de_hoy.paradas`) |
| Bolsas en el Pixel (una tienda por pantalla, con su bolsa de reposición, «Además, mete:» con las peticiones especiales y las bolsas de pedidos de cliente; toca cada caja y cada petición; retrasar 15/30 min) | `tarea_activa` (elementos con `bolsa`; peticiones con `tipo: "peticion"`; avisos de llamada con `tipo: "llamada"`), `marcar_cajas`, `retrasar_salida` |
| Incidencia: llega mercancía, pedir o comprar, recogida en Nacex, corregir | `crear_incidencia` |
| «Pedido de cliente» (operario o Administración): la lista, recoger en tienda o Nacex, y los pedidos abiertos | `catalogo`, `guardar_pedido_cliente`, `pedidos_cliente_abiertos` |
| Tarea «Prepara el pedido de cliente (Nacex)»: «Pasar a mañana» | `aplazar_pedido_nacex` |
| Incidencia → Estoy bloqueado (llamar, no contestan, solución) | `crear_incidencia` (`bloqueado`) o `abrir_problema`, `problema_llamada`, `resolver_problema` |
| Preparar o modificar el reparto o el envío con la lista (operario o Administración), con el desplegable «¿Quién sale?», las casillas «Peticiones especiales para [tienda]» y el texto para WhatsApp | `catalogo`, `reparto_de_hoy_detalle`, `guardar_reparto`, `mi_perfil` (`quien_sale_opciones`), `cambiar_quien_sale` |
| Inicio de Administración (móvil): ahora, avisos, productos con menos de 2 semanas, hoy con horas y minutos, tiempo libre, pedidos de cliente, arrastradas y cierres; «Preparar reparto» / «Modificar reparto» | `estado_actual` (`en_curso`, `problemas_abiertos`, `incidencias_abiertas`, `cobertura_baja`, `hoy`, `tiempo_libre`, `arrastradas`, `reparto_de_hoy`), `pedidos_cliente_abiertos`, `cierres_recientes`, `catalogo`, `reparto_de_hoy_detalle`, `guardar_reparto` |
| Nueva tarea (qué, para quién, cuándo, duración, urgente, por qué) | `crear_tarea_admin` |
| Cierre | `cierre` (y correo) |
| Histórico (Administración): calendario y un día (reparto y envío con «Copiar para WhatsApp», pedidos de cliente, cierres) | `historico_dias`, `historico_dia` |

## 7. Guía para las pantallas (Lovable) ✅

Las pantallas están en otro repositorio (`osasun-pantallas`) y **no usan la integración de Supabase de Lovable**: solo la URL del proyecto y la clave pública, y **solo las funciones de este documento**. No crean ni cambian tablas, no escriben en ellas (la base de datos lo rechaza), no calculan nada y no envían la hora.

### 7.1 Conexión (pruebas y producción)
| Dato | Pruebas (`osasun-pruebas`) | Producción (`osasun-produccion`) |
| --- | --- | --- |
| URL del proyecto | `https://rvypswuoafnjwqdwxjvo.supabase.co` | `https://iqjkysfbtpkukkvfyumf.supabase.co` |
| Clave pública (*publishable*) | `sb_publishable_IKa8qY4SO04BeRe0WWhy-Q_nE2OIwQg` | `sb_publishable_32yrYIfaB8FT6PFMyIw3nQ_u6sJHjVu` |

La clave pública no es secreta: no da permisos por sí sola; los da la sesión de cada persona. Las dos bases tienen las mismas funciones (`CONTRATOS.md` entero vale para las dos); en producción solo entra lo ya probado en pruebas y fusionado en `main` (`AUDITORIA.md` §5). Se cambia de una a otra solo con la URL y la clave:
```js
import { createClient } from '@supabase/supabase-js'
// Pruebas
export const supabase = createClient('https://rvypswuoafnjwqdwxjvo.supabase.co', 'sb_publishable_IKa8qY4SO04BeRe0WWhy-Q_nE2OIwQg')
// Producción
// export const supabase = createClient('https://iqjkysfbtpkukkvfyumf.supabase.co', 'sb_publishable_32yrYIfaB8FT6PFMyIw3nQ_u6sJHjVu')
```
En producción, las cuentas autorizadas entran con Google igual que en pruebas; su ficha se crea sola la primera vez (§7.2).

### 7.2 Iniciar sesión (solo Google)
- Un único botón «Entrar con Google». No hay registro ni contraseña.
```js
await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.origin } })
```
- Al volver, la sesión se recoge sola (`supabase.auth.onAuthStateChange`). Después, siempre `supabase.rpc('mi_perfil')` y, según `rol`, la pantalla del operario o la de Administración.
- **Cuenta no autorizada:** Google vuelve a la app con `error_description` en la dirección («Esta cuenta no tiene acceso a Osasun Operations. Pide acceso a Administración.»). Se muestra tal cual, con el botón de entrar.
- Si `mi_perfil` devuelve `NO_AUTORIZADO` (usuario sin ficha): mostrar el mensaje y un botón «Salir» (`supabase.auth.signOut()`).
- Direcciones de vuelta permitidas en pruebas: las previsualizaciones de Lovable (`*.lovable.app`, `*.lovableproject.com`). Otra dirección se pide al coordinador.
- En producción, la Site URL y las direcciones de vuelta las pone el propietario en el panel de Auth de producción (la dirección publicada de la app). Hasta entonces, entrar con Google en producción no funciona.

### 7.3 Llamar a las funciones
- **Base de datos:** `const { data, error } = await supabase.rpc('nombre', { parametros })`, con los nombres de parámetro de este documento. Ej.: `supabase.rpc('terminar_tarea', { tarea_id, resultado: 'Hecho' })`.
- **Servidor** (`catalogo`, `guardar_reparto`, `lista_stock`): `const { data, error } = await supabase.functions.invoke('guardar_reparto', { body: { id_cliente, tipo: 'reparto', sale, lineas } })`. La sesión va sola.
- **Cómo leer la respuesta:**
  1. `error` (de Supabase): sin conexión o fallo del servidor → «No hay conexión. Vuelve a intentarlo.» y permitir reintentar. Si la sesión ha caducado (`error.code` `42501` o HTTP 401), volver a «Entrar con Google».
  2. `data.error`: respuesta de negocio → mostrar **`data.error.mensaje` tal cual** (§7.5).
  3. `data.aviso`: no es un error (ej. «Este reparto ya estaba guardado») → mostrarlo como información.
  4. Si no, `data` es el resultado (casi siempre trae la nueva `tarea_activa`: pintarla directamente).
- **`id_cliente`:** las que crean algo lo piden. Generarlo con `crypto.randomUUID()` al pulsar el botón y **reutilizar el mismo** si se reintenta esa misma acción; así nunca se duplica.
- **Horas:** los campos con fecha y hora (`*_en`, `hora_programada`, `hora_limite`…) llegan en ISO (UTC); se muestran en hora de Madrid: `new Date(v).toLocaleTimeString('es-ES', { timeZone: 'Europe/Madrid', hour: '2-digit', minute: '2-digit' })`. Los que ya son texto «HH:MM» (`hora`, `a_las`, `nueva_hora`, `nueva_hora_salida`, `vence`, `siguiente`) se muestran tal cual.
- **Nada de cálculos ni avisos de tiempo en la pantalla** (§6.7): lo que hay que hacer lo dice `tarea_activa`.

### 7.4 En directo (Realtime)
Publicadas: `tareas` y `tarea_elementos`. Cada persona solo recibe los cambios que puede leer. Ante cualquier cambio, **volver a pedir la función** (`tarea_activa` o `estado_actual`); la pantalla no recalcula nada.

**Los avisos llegan de uno en uno por fila, y pueden llegar más de 70 juntos** (guardar un reparto). No se llama a la función por cada aviso (29/12/2026):
- esperar **1 segundo sin avisos nuevos** y pedirla **una vez**; si siguen llegando, como mucho una vez cada 3 segundos;
- **nunca dos peticiones de refresco a la vez**: si llega un aviso con una en marcha, una sola más al terminar;
- el refresco de cada minuto, el de volver a la pestaña y el de recuperar la conexión pasan por el mismo sitio;
- si falla, dejar en pantalla lo último que se veía y reintentar a los 5, 10 y 20 segundos.

En el ejemplo, `refrescar` es esa función que junta los avisos:
```js
supabase.channel('jornada')
  .on('postgres_changes', { event: '*', schema: 'public', table: 'tareas', filter: `jornada_id=eq.${jornadaId}` }, refrescar)
  .on('postgres_changes', { event: '*', schema: 'public', table: 'tarea_elementos' }, refrescar)
  .subscribe()
```
- **Operario (Chromebook y Pixel):** `jornadaId` = `tarea_activa().jornada.id`. Así lo que marca el Pixel (cajas) se ve en el Chromebook y una tarea nueva aparece sola.
- **Administración:** suscribirse a `tareas` sin filtro y refrescar `estado_actual()`.
- **Además, refrescar cada minuto y al volver a la pestaña:** las tareas con hora (y «Llama a Administración» a los 30 min) aparecen al llegar su hora, sin que cambie nada en la base de datos.

### 7.5 Mensajes de error
Todos se muestran tal cual (`data.error.mensaje`). Los que piden algo más a la pantalla:

| Código | Qué hace la pantalla |
| --- | --- |
| `NO_AUTENTICADO` | Volver a «Entrar con Google». |
| `NO_AUTORIZADO` | Mostrar el mensaje; si viene de `mi_perfil`, botón «Salir». |
| `PEDIDO_YA_GUARDADO` (aviso) | No es un error: el pedido ya estaba guardado; mostrarlo. |
| `FALTA_SALE` | Preguntar «¿Quién sale hoy?» (`opciones`) y repetir `guardar_reparto` con `sale`. Con el desplegable siempre relleno no aparece. |
| `REFERENCIA_NO_EXISTE` | Volver a pedir `catalogo`, marcar las referencias de `error.referencias` y dejar quitarlas antes de guardar. |
| `SIN_GRANEL` | En el envío y en la reposición extra: cada referencia de `referencias` con su `mensaje` y los botones «Dejarlo en N» (`hay`) y «Quitarlo»; después, volver a calcular. |
| `REPARTO_NO_CALCULADO` | Mostrar el mensaje (avisar a Administración). |
| `FECHA_NO_ES_HOY` · `REPARTO_CON_ERRORES` | Solo `pegar_reparto` (obsoleta). |
| `CONFLICTO` | Mostrar `conflicto.obligatorias_en_riesgo` y los minutos que faltan; Administración elige qué cede (o no crear) y se repite `crear_tarea_admin` con `decision_conflicto` y `confirmar: true`. |
| `PROBLEMA_YA_ABIERTO` · `INCIDENCIA_YA_ABIERTA` | Mostrar el abierto en vez de crear otro: `error.problema` (objeto problema) / `error.incidencia_id` y `error.incidencia` (§3.10). |
| `MOTIVO_OBLIGATORIO` | «Prepara el reparto» sin reparto: ofrecer «Preparar reparto» o escribir el motivo y repetir `terminar_tarea` con `motivo`. En `guardar_recuento_almacen` (T-0038 🧪): pedir la explicación de cada una de `error.lineas` y repetir (§3.23). |
| `PEDIDO_ESPERANDO_REPARTO` | «Prepara el reparto» con un pedido de tienda esperando: mostrar el mensaje y llevar a «Preparar reparto» (con el pedido ya marcado). No se puede cerrar con motivo. |
| `SIN_TAREA` | Mostrar el mensaje (ej. «Estoy bloqueado» sin ninguna tarea abierta). |
| `RECUENTO_PENDIENTE` (Tarea 35 🧪) | «Fin de turno» sin el recuento: mostrar el mensaje y `error.tarea_activa` (ya es el recuento). En `terminar_tarea` (T-0038 🧪): el recuento tiene una bajada grande sin explicar; volver al recuento (§3.23). |
| `CONFIRMAR_FIN_DE_TURNO` (Tarea 35 🧪) | Mostrar el mensaje con «Cerrar igualmente» (repetir `fin_turno_almacen` con `confirmar: true`) y «Seguir». |
| `CUANTAS_HECHAS` (T-0030 🧪) | «Fin de turno» con una referencia en proceso: mostrar `error.pregunta` (§3.26) y, al contestarla, repetir `fin_turno_almacen`. |
| `LA_TIENE_OTRO` (T-0030 🧪) | Mostrar el mensaje y volver a pedir `tarea_activa`. |
| `TURNOS_CERRADOS` · `SIN_JORNADA` (Tarea 35 🧪) | «Empezar turno»: mostrar el mensaje. |
| `SOLUCION_OBLIGATORIA` · `DATOS_NO_VALIDOS` · `CANTIDAD_FUERA_DE_RANGO` | Mostrar junto al campo y dejar corregir. |
| `SHEETS_NO_DISPONIBLE` · `ESTRUCTURA_SHEETS_CAMBIADA` | Mostrar el mensaje; el resto de la app sigue funcionando. |
| Cualquier otro | Mostrar el mensaje. |

## 8. Dudas

1. **Ver la lista de stock desde Administración:** la incluyo como consulta. Si no se quiere, se quita.
2. **Tarea 7 · «Pedir o comprar»:** por defecto lo resuelve él; la pantalla ofrece cambiarlo a Administración (materia prima y packaging). La base de datos no distingue el material.
3. **Tarea 7 · «Cuando pueda»:** la tarea va a la cola de tiempo libre como compras y aprovisionamientos (C), antes de «Orden y limpieza», para que no quede detrás de una tarea que no se gasta.
4. **Tarea 7 · «Estoy bloqueado»:** no crea una incidencia aparte; es el problema de siempre (sale en `problemas_abiertos` y en PROBLEMAS del cierre), para no contarlo dos veces.
5. **Tarea 7 · Nunca sin tarea:** solo dentro del turno; entre turnos (13:00–15:30) `tarea` es `null` y `siguiente` dice lo que viene.
6. **Tarea 10 · Solo cambia quién sale:** si la lista no cambia y solo cambia el desplegable, la pantalla llama a `cambiar_quien_sale` (si llama a `guardar_reparto`, se recalcula y se sustituye el reparto con lo mismo, conservando lo hecho).
7. **Tarea 10 · Tiendas y orden** (decidido por el propietario, 28/10): reparto BILBAO, ALGORTA, BARAKALDO, BASAURI, PORTU; envío GIPUZKOA, DURANGO; en el orden de las hojas de STOCK OSASUN. Donosti y Rentería, solo de consulta.
8. **Tarea 10 · `pegar_reparto`:** se deja publicada (obsoleta) hasta que el coordinador diga quitarla.
9. **Tarea 12 · Un pedido de tienda que no se hace el día de su reparto:** su tarea pasa al día siguiente con su lista, pero no vuelve a entrar sola en el reparto siguiente (la bolsa era del reparto de ese día).
10. **Tarea 12 · Nacex:** los títulos de las tareas de Nacex dicen ahora «envío o pedido de cliente», porque Nacex también se activa solo por un pedido.
11. **Tarea 13 · Varias peticiones de una tienda en el texto para WhatsApp:** van en una sola línea «Además: …», separadas por «; » (no por comas, porque una petición puede llevar comas: «Cajas vacías, 3»).
12. **Tarea 13 · Peticiones repetidas:** la misma petición dos veces en la misma tienda (sin contar mayúsculas) cuenta una vez; para pedir más, se escribe en el texto («Rollos de TPV x2»).
13. **Tarea 13 · Pedidos de cliente del histórico:** los del día del reparto que los lleva o de la salida a Nacex (no los del día en que se apuntaron).
14. **Tarea 13 · Solo peticiones, sin productos** (decidido por el propietario, 28/10): no se guarda un reparto ni un envío solo con peticiones especiales. Las peticiones van en el siguiente reparto que salga o en una visita. Más adelante, las tiendas tendrán un botón para cerrar sus peticiones especiales.
15. **Tarea 14 · Un pedido de tienda activa el reparto** (decidido por el propietario, 28/10): si «Prepara el reparto» ya se cerró sin reparto (sin pedidos esperando entonces), un pedido apuntado después va al siguiente día de trabajo.
16. **Tarea 14 · Primer reparto del día** (decidido por el propietario, 28/10): también con el almacén ahora; a primera hora da lo mismo que la hoja.
17. **Tarea 15 · R4 por producto** (decidido por el propietario, 29/10): cada fila es un producto entero (`formato: ""`), porque la hoja da el total y la necesidad por producto y así sirve para organizar el pedido a proveedores. Los excluidos (MINI, VAPER) se quitan por su nombre.
18. **Tarea 15 · Total negativo en PRINCIPAL** (decidido por el propietario, 29/10; hoy, TXABAKO SUST con −40): es un dato raro y va a `avisos`, no a la lista.
19. **Tarea 15 · De cuándo es la cobertura:** de la última lectura del reparto, el envío o la lista de stock (varias al día; las ventas solo cambian con el FIN DE DÍA). Las lecturas de los pedidos de cliente no la calculan.
20. **Tarea 16 · De dónde salen las cajas de las otras tiendas:** de sus columnas en PRINCIPAL (FIN DIA de cada tienda, que viene de su pestaña). Es lo que ya se lee al calcular: no se lee ninguna pestaña de tienda.
21. **Tarea 16 · Lo que hay en el almacén, para qué tienda** (decidido por el propietario, 29/10): si hay algunas cajas pero no todas, se las llevan las primeras tiendas del reparto (en su orden) y `para` dice cuántas le faltan a cada una. El operario puede repartir la decisión de otra forma (como mucho, lo que pide cada tienda).
22. **Tarea 16 · Quién decide** (decidido por el propietario, 29/10): solo el operario, en su producción (como el resto de su lista). Administración no tiene esta función.
23. **Tarea 16 · Cambiar lo decidido** (decidido por el propietario, 29/10): con la producción ya cerrada no se puede; repetir lo mismo sí. Para cambiarlo, se modifica el reparto.
24. **Tarea 17 · Dónde va la lista de `SIN_GRANEL`:** en `error.referencias`, como en `REFERENCIA_NO_EXISTE` (los datos del error van junto a `codigo` y `mensaje`).

## 9. Tiendas (Tareas 27 y 28) 🧪

La tableta de las tiendas (`AGENTE_BASE_DE_DATOS.md` Tareas 27 y 28; `ESTADO_DEL_SISTEMA.md` E2-8). Solo en pruebas: pasa a producción cuando el propietario lo apruebe (no al fusionar). La segunda parte (Tarea 28) va de §9.11 a §9.18.

**Cómo funciona:**
- **Una cuenta de Google por tienda** (cuentas autorizadas con `rol: "tienda"` y su tienda; la ficha se crea sola la primera vez, §7.2). `mi_perfil()` devuelve `rol: "tienda"` y `centro: { id, nombre }` de la tienda; con ese rol la pantalla abre la tableta. Durango está inactiva: no tiene cuenta ni tareas.
- **Lo que ve una tienda:** solo lo suyo. Las funciones del almacén (`tarea_activa`, `crear_incidencia`, `catalogo`, `guardar_reparto`…) y las de Administración le responden `NO_AUTORIZADO`, y la base de datos no le deja leer nada de Administración ni de otras tiendas.
- **Horario de cada tienda** (se configura por tienda; hoy): de lunes a viernes, 11:00–13:30 y 17:00–20:30 (Bilbao, tarde 16:30–20:30); sábado, igual, pero cierran a las 19:30, salvo Bilbao (20:30); Donosti, Rentería y **Durango** (T-0049 🧪), el sábado por la tarde cerrado; domingo, nada. En Durango, el sábado, el cierre del día es el de las 13:30: «Recuento de cajas» a las 13:00 y «Cierre del día» a las 13:20, sin «Cierre de la mañana». Un **día cerrado** (§9.9) no tiene lista.
- **Tareas activadas por tienda.** Las propias tienen todas. Las franquicias (Donosti y Rentería), desde las Tareas 30, 30b, 30c y 31:
  - **tienen** los avisos, el vídeo de la semana, las muestras, los atascados (§9.23), las incidencias con un solo cuadro de texto libre (§9.20), los pedidos de cliente para recoger en su tienda (§9.22), «Envíos» (solo Rentería, §9.21) y el cierre de caja corto, con la Z y el nº de ventas (§9.14);
  - **no tienen** aperturas, cierres de turno, limpieza, «Recibe la bolsa», reposición ni pedir material.
  - **Lo que tiene cada tienda se activa por tienda en la configuración** (las plantillas activas de cada tienda, `incidencias_tienda`, `pedir_material` y `recibe_envio`), no en el código. **Lo manda el servidor en `tienda_hoy()`:** la pantalla enseña lo que llega.

### 9.1 `tienda_hoy()` 🧪
Todo lo de la tableta para hoy, de una vez. Si la jornada de hoy no existe, la crea (como `tarea_activa`). `empezar_turno`, `marcar_punto`, `terminar_tarea_tienda`, `compartir_video` y `marcar_aviso_leido` devuelven también esto, ya actualizado: pintarlo directamente.
- **En directo:** suscribirse a `tareas` y `tarea_elementos` sin filtro (la tienda solo recibe lo suyo, §7.4) y volver a pedir `tienda_hoy()`; además, refrescar cada minuto y al volver a la pestaña.
- **Salida:**
```json
{
  "tienda": { "id": "…", "codigo": "BILBAO", "nombre": "Bilbao" },
  "fecha": "2026-11-02", "ahora": "16:25",
  "abierta_hoy": true, "cerrado": false,
  "horario": [ { "turno": "manana", "inicio": "11:00", "fin": "13:30" }, { "turno": "tarde", "inicio": "16:30", "fin": "20:30" } ],
  "turno": "tarde",
  "en_turno": { "persona_id": "…", "nombre": "…", "turno": "tarde", "desde": "16:21" },
  "personas": [ { "id": "…", "nombre": "…", "cuando": "siempre", "turno": "tarde", "sugerida": true } ],
  "avisos": [ { "id": "…", "texto": "…", "fecha": "2026-11-02" } ],
  "tareas": [ /* objeto tarea de la tienda, §9.2 */ ]
}
```
- `abierta_hoy: false` → hoy no abre (domingo o día cerrado; `cerrado: true` si lo ha marcado Administración): mostrar «Hoy la tienda está cerrada» y nada más.
- `turno`: `manana`, `tarde` o `null` (fuera de los dos; cuenta desde 1 hora antes de empezar hasta media hora después de acabar).
- `en_turno`: quién está ahora (el último nombre elegido hoy); `null` si nadie ha empezado. **Si es `null`, o su `turno` no es el `turno` de ahora, la pantalla pide primero «¿Quién eres?»** con `personas` y llama a `empezar_turno`.
- `personas`: los nombres de la tienda; primero los que trabajan hoy y en ese turno (`sugerida: true`). Se pueden elegir todos.
- `avisos`: los avisos de Administración sin leer (los de hoy y los de días anteriores que no se leyeron). **Se enseñan al entrar** (antes de la lista); cada uno con «Leído» (`marcar_aviso_leido`). Desde la Tarea 29 cada uno trae **`de`**: «Almacén» o «Administración» (mostrarlo: «Aviso del almacén»).
- `tareas`: la lista del día, por hora.
- **Tarea 28:** `reparto` (por dónde va, §9.13), `peticiones` (muestras y material, §9.15) y `pedir_material` (si la tienda puede pedir material, §9.15).
- **Tarea 30:** `incidencias` y `opciones_incidencia` (§9.20).
- **Tarea 30b:** `envios` y `envios_sin_confirmar` (§9.21).
- **Tarea 30c:** `pedidos` (§9.22).
- **Tarea 31:** `atascados`, `ofertas_atascados`, `atascados_pedidos` y `promociones` (§9.23).
- **T-0021 · Tarea 49:** `ventas_activas` (`true`/`false`): si la tienda apunta las ventas en la tablet (§9.27).
- **T-0036 🧪:** `caja: { hasta, cerrada, texto }` (`null` sin ventas en la tablet): hasta qué hora se vende hoy y si la caja ya está cerrada (§9.27).
- **T-0021 · Tarea 50:** con `ventas_activas: true`, `tareas` trae la tarea «Recuento de cajas» (`tipo: "recuento_cajas"`) y el punto del cierre de caja se cuadra con la Z (§9.28).

### 9.2 Objeto tarea de la tienda 🧪
```json
{
  "id": "…", "clave": "apertura_manana", "titulo": "Apertura de la mañana", "porque": "…",
  "tipo": "puntos", "hora": "10:50", "desde": "2026-11-02T09:50:00Z",
  "estado": "pendiente", "se_puede_marcar": true, "no_hecha": false, "motivo": null,
  "terminada_en": null, "hora_fin": null, "hecha_por": null,
  "puntos": [ { "id": "…", "texto": "Fichar en Woffu", "hecho": false, "hecho_por": null, "a_las": null } ],
  "video": null
}
```
- **`tipo`:** `puntos` (se hace tocando sus puntos uno a uno, §9.4; con el último queda hecha), `simple` («Hecho», §9.5) o `video` (§9.6).
- **Tarea 28:** `tipo` también `reposicion` (§9.12) y `muestras` (§9.15). Cada punto trae además `pide` (`null`, `"efectivo"` o `"cierre_caja"`), `efectivo_esperado` (solo en el del efectivo) y `datos` (lo apuntado). La tarea trae `bolsa` («Recibe la bolsa» y la reposición, §9.11) y `muestras` («Revisa las muestras»); en las demás, `null`.
- **`hora`:** orientativa. Antes de esa hora, `se_puede_marcar: false` (mostrarla en gris con «desde las 10:50»). No hay avisos de retraso.
- **`estado`:** `pendiente`, `hecha` o `cancelada` (el vídeo con «Hoy no he podido», o la tienda cerrada ese día: `motivo`). `hecha_por` y `hora_fin` dicen quién y a qué hora; cada punto, igual (`hecho_por`, `a_las`).
- **`no_hecha: true`:** ha pasado **una hora desde la hora de cierre** de la tienda (Tarea 40 🧪; antes, a la hora de cierre) y quedó sin hacer. Queda así; **no pasa al día siguiente**. Hasta entonces, `se_puede_marcar` sigue `true` (entre semana, hasta las 21:30; el sábado, una hora después de su cierre; también el «Cierre de caja» de las franquicias). Pasado el margen, marcar devuelve `ESTADO_NO_VALIDO` («Ya ha pasado la hora: esta tarea queda como no hecha.»). El margen es un ajuste del servidor (60 minutos).
- **`video`** (solo en `tipo: video`, cuando ya se ha hecho): `{ enlace, aprendido, no_pudo }`.
- **Las tareas** (decididas por el propietario; el horario de cada tienda manda):

| Tarea | Días | Desde | Puntos |
| --- | --- | --- | --- |
| Apertura de la mañana (sin «para qué», Tarea 40) | L–S | 10 min antes de abrir (10:50) | Fichar en Woffu · Abrir · Cartelería · Glovo · Barrido y puesta a punto |
| Cierre de la mañana | L–S | 10 min antes de cerrar (13:20) | Ventas y stock de la plantilla al día (todo en verde) · Cerrar turno en Woffu (Tarea 40) · Incidencias del turno registradas |
| Apertura de la tarde (sin «para qué», Tarea 40) | L–S, si hay tarde | 10 min antes (16:50; Bilbao 16:20) | Fichar en Woffu (Tarea 40; antes «Fichar») · Abrir · Cartelería · Glovo |
| Cierre del día | L–S | 10 min antes del cierre del día | Ventas del día en la plantilla (todo en verde) · Suelo fregado · **Cierre de caja en la app: Z, nº de ventas, efectivo y Glovo** (Tarea 28, §9.14) · Cerrar turno en Woffu (Tarea 40) · Efectivo contado y en la bolsa para mañana · Incidencias de la tarde registradas |
| Limpieza semanal: cristales, polvo y baños (Tarea 36; antes «Limpieza de cristales», `clave` `limpieza_cristales`) | jueves, tarde | al abrir la tarde | — («Hecho») |
| Vídeo de la semana | viernes, mañana (y el sábado, §9.6) | al abrir la mañana | — (enlace y una línea) |
| Recibe la bolsa del reparto (Tarea 28) | cuando sale el reparto, si trae bolsa para la tienda | la hora de salida | Bolsa recibida · Bolsa de ayer entregada con X € en efectivo (§9.11) |
| Coloca y apunta la reposición (Tarea 28) | al terminar «Recibe la bolsa» | en ese momento | — (§9.12) |
| Revisa las muestras (Tarea 28) | jueves, mañana | al abrir la mañana | — (§9.15) |
| Revisa los productos atascados (Tarea 31) | martes, mañana | al abrir la mañana | — (§9.23) |

  En **Bilbao** las semanales (cristales, vídeo, muestras y atascados) cambian de turno cada semana: semana ISO **par**, por la mañana; **impar**, por la tarde. Donosti y Rentería: el vídeo, las muestras y los atascados.

### 9.3 `empezar_turno(persona_id)` 🧪
Al empezar el turno, la persona toca su nombre (de `tienda_hoy().personas`). Desde ese momento es quien está (`en_turno`) y lo que se marque queda a su nombre. Se puede cambiar en cualquier momento (otra persona entra): vuelve a llamarse con el otro nombre.
- **Salida:** `tienda_hoy()` actualizado.
- **Errores:** `SIN_JORNADA` («Hoy la tienda no abre.»), `NO_ENCONTRADO` (el nombre no es de esta tienda o se ha quitado).
- El **sábado**, si a esa persona aún no le ha salido el vídeo esa semana, le aparece en la lista (§9.6).

### 9.4 `marcar_punto(elemento_id)` 🧪
Tocar un punto de una tarea `puntos` (`tareas[].puntos[].id`). Con el último, la tarea queda `hecha`. Tocar uno ya hecho no hace nada (devuelve lo mismo).
- **Salida:** `tienda_hoy()` actualizado.
- **Errores:** `NO_ENCONTRADO`, `ESTADO_NO_VALIDO` (la tarea ya está cerrada), `TODAVIA_NO` («Esta tarea es desde las 16:50.»), `SIN_PERSONA` («Elige primero quién está en la tienda.»: pedir el nombre y repetir).

### 9.5 `terminar_tarea_tienda(tarea_id)` 🧪
«Hecho» de una tarea `simple` (la limpieza de cristales). **Salida** y **errores**: como §9.4.

### 9.6 Vídeo de la semana: `compartir_video(tarea_id, enlace?, aprendido?, no_he_podido?)` · `videos_semana(limite?)` 🧪
- **El texto** de la tarea (`porque`) es el aprobado por el propietario; se muestra entero.
- **Compartir:** `compartir_video({ tarea_id, enlace, aprendido })`: `enlace` de YouTube (`youtube.com/watch?v=…`, `youtu.be/…`, `shorts/…`) y `aprendido`, una línea (200 letras como máximo). La tarea queda `hecha` y el vídeo entra en la lista.
- **«Hoy no he podido»:** `compartir_video({ tarea_id, no_he_podido: true })`. La tarea queda `cancelada` (no hecha) y no pasa al día siguiente.
- **Un vídeo por persona y semana** (la que está en `en_turno`): si ya compartió uno esa semana, `YA_COMPARTIDO`. **El sábado** le sale a quien trabaje si esa semana no ha compartido ni ha dicho «Hoy no he podido». **Desde la Tarea 36,** sale a la hora de abrir de su turno, después de la apertura: 11:00 si empieza por la mañana; 17:00 si empieza por la tarde (Bilbao, 16:30). Si empieza entre turnos, sale a la hora de abrir del siguiente. Hasta esa hora sale en gris.
- **Errores:** los de §9.4, más `DATOS_NO_VALIDOS` (falta el enlace, no es de YouTube o falta la línea) y `YA_COMPARTIDO`.
- **`videos_semana(limite?)`** (tiendas y Administración; 50 por defecto, 200 como máximo): `{ videos: [{ id, enlace, aprendido, tienda, persona, fecha }] }`, los más nuevos primero. La lista la ven todas las tiendas. Los «Hoy no he podido» no salen.

### 9.7 Avisos de Administración en la tienda: `marcar_aviso_leido(aviso_id)` 🧪
Cierra el aviso (`tienda_hoy().avisos[].id`) y anota quién lo leyó (el de `en_turno`). Leerlo dos veces no hace nada. **Salida:** `tienda_hoy()` actualizado. **Error:** `NO_ENCONTRADO`.

### 9.8 Administración: personas de las tiendas · `personas_tienda(tienda_id?)` · `guardar_persona_tienda(nombre, tienda_id?, id?, cuando?, turno?, activo?)` 🧪
- **`personas_tienda(tienda_id?)`:** `{ personas: [{ id, tienda_id, tienda, nombre, cuando, turno, activo }] }`, por tienda y nombre; sin `tienda_id`, las de todas. (Una tienda también puede llamarla: solo ve las suyas.)
- **`guardar_persona_tienda`** (solo Administración):
  - **Añadir:** sin `id`, con `nombre` (40 letras como máximo) y `tienda_id`.
  - **Cambiar:** con `id` y los datos nuevos (el `nombre` siempre).
  - **Quitar:** con `id`, `nombre` y `activo: false`. Deja de salir en la tienda; lo que hizo sigue a su nombre.
  - `cuando`: `siempre` (por defecto), `entre_semana` o `sabados`. `turno`: `manana`, `tarde` o `null` (los dos). Solo sirven para poner su nombre el primero en la tienda (`sugerida`).
  - **Salida:** `{ persona: { … } }`. **Errores:** `NO_ENCONTRADO`, `DATOS_NO_VALIDOS` («Elige la tienda.», el nombre, `cuando` o `turno` no válidos).
- `tienda_id` de cada tienda: el de `personas_tienda()`.
- **Dónde** (Tarea 33): en el menú «Tiendas» del panel, «Personas».

### 9.9 Administración: días cerrados y avisos a las tiendas 🧪
- **`marcar_dia_cerrado(fecha, tienda_id?, cerrado?, motivo?)`:** festivos y cierres. Sin `tienda_id`, **todas las tiendas**. `cerrado: false` lo quita. Ese día la tienda no tiene lista; si la lista ya estaba hecha (el mismo día), lo pendiente queda `cancelada` con el motivo «Tienda cerrada ese día» (y vuelve si se quita).
  - **Salida:** `{ dias: [{ fecha, tienda_id, tienda, motivo }] }`, de hoy a un año («Todas las tiendas» cuando `tienda_id` es `null`).
  - **Errores:** `FECHA_PASADA` («Elige hoy o un día que viene.»), `DATOS_NO_VALIDOS`.
- **`dias_cerrados(desde?, hasta?)`:** la misma lista (por defecto, de hoy a un año).
- **`crear_aviso_tienda(id_cliente, fecha, texto, tienda_id?)`:** un aviso para una tienda o, sin `tienda_id`, para todas, para ese día (hoy o uno que viene). A la tienda le sale al entrar (§9.1). Repetir con el mismo `id_cliente` no lo duplica. **Desde la Tarea 29 también el operario** (en el almacén: «Aviso a una tienda», para que metan algo en una bolsa, preparen algo…): solo mandar; la tienda se elige con `tiendas()` (§9.19).
  - **Salida:** `{ avisos: [aviso], sin_aviso: [{ tienda, motivo }] }`. `sin_aviso`: las tiendas que no lo reciben («Todavía no ha entrado con su cuenta» o «Ese día no abre»).
  - **Errores:** `DATOS_NO_VALIDOS` (falta el texto, fecha pasada, tienda no válida), `SIN_JORNADA` (para una sola tienda que no puede recibirlo; `error.sin_aviso` dice por qué).
- **`avisos_tiendas()`:** `{ avisos: [{ id, fecha, texto, tienda_id, tienda, estado, leido, cerrado_en, nota, creado_por, de }] }`, de la última semana y los que vienen, los más nuevos primero. `nota` dice quién lo leyó («Leído por …»); `creado_por`, el nombre de quien lo mandó, y `de` (Tarea 29), «Almacén» o «Administración». Administración los ve todos; **el operario, solo los que ha mandado él** (Tarea 29 🧪).
- **Aviso automático de cajas de otra tienda** (Tarea 38 🧪, propietario, 11/11/2026). Cuando el operario marca en las bolsas «Avisa a [origen]…» (§3.2), el servidor crea un aviso del almacén (`de: "Almacén"`) para la tienda de origen, con fecha de hoy: «Prepara N [producto formato] para [destino]: lo recoge hoy el reparto». Es el mismo aviso de `crear_aviso_tienda`, uno por elemento: marcarlo otra vez no crea otro. Antes de marcarlo, no hay aviso (por si hay que modificar algo). Si la tienda de origen todavía no ha entrado con su cuenta, o ese día no abre, no se crea, y la respuesta de `marcar_cajas` es la de siempre (propietario, 11/11/2026: se deja así). Si el operario desmarca la línea, o se modifica la decisión o el reparto después de marcarla, el aviso ya creado se queda como está; si la línea se rehace (por ejemplo, otra cantidad) y se vuelve a marcar, sale otro aviso (propietario, 11/11/2026: se deja así, es un caso puntual; si da problemas, se revisará).
- **Dónde** (Tarea 33):
  - **Los días cerrados**, en el menú «Tiendas» del panel.
  - **Los avisos**, en un solo botón «Avisos» abajo, que sustituye a «Aviso para el almacén» y a «Avisos» del menú «Tiendas»:
    - para el almacén (`crear_aviso_almacen`, con su contacto), para una tienda o para todas (`crear_aviso_tienda`), y el día;
    - ahí se ven los mandados (`avisos_tiendas()` y los del almacén, §3.21), con «Leído» y «Cancelar».
- **Cancelar un aviso:** `cancelar_aviso_almacen(aviso_id)` (§3.21), la misma de los avisos del almacén. Administración, todos (también los que manda el almacén). **El operario, solo los suyos a las tiendas** (Tarea 29 🧪), con la nota «Cancelado por el almacén»; uno que no ha mandado él da `NO_AUTORIZADO` («Solo puedes cancelar los avisos a las tiendas que has mandado tú.»).

### 9.10 Errores nuevos 🧪
| Código | Qué hace la pantalla |
| --- | --- |
| `TODAVIA_NO` | Mostrar el mensaje («Esta tarea es desde las …»). Con `se_puede_marcar` no debería salir. |
| `CAJA_CERRADA` (T-0036 🧪) | Son las 21:30 o más: no se hacen ni se anulan ventas de hoy. Mostrar el mensaje y pedir `tienda_hoy()` (§9.27). |
| `SIN_PERSONA` | Pedir «¿Quién eres?» (`personas`), llamar a `empezar_turno` y repetir lo que se iba a marcar. |
| `YA_COMPARTIDO` | Mostrar el mensaje; ofrecer «Hoy no he podido» o dejarlo. |
| `FECHA_PASADA` | Mostrar junto a la fecha y dejar corregir. |
| `SIN_JORNADA` | En la tienda: «Hoy la tienda no abre.». En `crear_aviso_tienda`: mostrar el mensaje. |

### 9.11 «Recibe la bolsa del reparto» 🧪 (Tarea 28)
Sale sola en `tienda_hoy().tareas` **cuando sale el reparto**, en las tiendas que llevan algo en él (productos, peticiones o pedidos de cliente). Las franquicias no la tienen. Una al día.
- **Cuándo sale el reparto** (sin que quien reparte haga nada nuevo): si sale el operario, cuando empieza su «Salida del reparto»; si sale Administración, a la hora de salida (10:45, o la retrasada) con las bolsas listas.
- `hora` = la hora de salida; `porque` empieza por «El reparto ha salido a las HH:MM.».
- **La pantalla de «Recibe la bolsa» no enseña la lista** de lo que trae (propietario, 03/11/2026; `ESTADO_DEL_SISTEMA.md` E2-8): solo los dos puntos de abajo. La lista sale en «Coloca y apunta la reposición» (§9.12). `bolsa` viene igual en las dos tareas; aquí no se muestra.
- **`bolsa`** (en esta tarea y en la de reposición): lo que trae la bolsa, para ver si falta algo. Desde la Tarea 29 🧪 (propietario, 03/11/2026) es **lo que el operario ha marcado como metido en la bolsa** de esa tienda (cajas, peticiones y pedidos de cliente); lo que no se ha marcado no aparece:
```json
{
  "reparto_id": "…", "fecha": "2026-12-18", "salida": "10:50", "recibida_a_las": null, "recibida_por": null,
  "efectivo": { "esperado": 85.50, "de_fecha": "2026-12-17", "entregado": null, "motivo": null, "dias": ["2026-12-17"] },
  "productos": [ { "clave": "producto:V2|4g", "producto": "V2", "formato": "4g", "cantidad": 3 } ],
  "peticiones": [ { "clave": "peticion:Muestra: V2 x2", "texto": "Muestra: V2 x2" } ],
  "pedidos": [ { "clave": "pedido:…", "pedido_id": "…", "cliente": "…", "lineas": [ { "producto": "BZ1", "formato": "4g", "cantidad": 1 } ] } ],
  "reposicion": null
}
```
  Desde la Tarea 29 ya no trae `de` (lo que viene de otra tienda no va en la bolsa del almacén). **Desde la Tarea 38 🧪 (propietario, 11/11/2026), vuelve:** cuando el operario marca «Avisa a [origen]…» (§3.2), las cajas de la otra tienda se suman a la línea de su producto, con `de: [{ origen_id, origen, cantidad }]` (por ejemplo, `"cantidad": 3, "de": [{ "origen": "Algorta", "cantidad": 1 }]`: 2 del almacén y 1 de Algorta). Si no lleva nada de ese producto del almacén, la línea trae solo lo de la otra tienda. La `clave` no cambia. Una tienda que solo recibe cajas de otra tienda tiene igualmente su «Recibe la bolsa».
- **Dos puntos** (`puntos`):
  1. **«Bolsa recibida»**: un toque con `marcar_punto`. La bolsa consta como recibida a esa hora, por quien está (`recibida_a_las`, `recibida_por`), y las demás tiendas lo ven (§9.13).
  2. **«Bolsa de ayer entregada con X € en efectivo»** (`pide: "efectivo"`, `efectivo_esperado: X`): X es el efectivo del último cierre de caja de la tienda (§9.14).
     - **Desde la Tarea 34**, X es la suma del efectivo de los cierres que todavía no han ido en ninguna bolsa entregada. Son los posteriores al último cierre ya entregado (decisión del propietario, 04/11/2026):
       - si el reparto pasa todos los días, es el de ayer, y **el lunes, el del viernes y el del sábado** (el sábado no hay reparto);
       - si no ha pasado algún día, o una bolsa se quedó con el efectivo sin entregar, esos cierres van en la siguiente;
       - si la tienda nunca ha entregado una bolsa, solo el último cierre.
     - **Con varios cierres, el texto es otro:** «Bolsa entregada con 180,00 € en efectivo (cierres del 03/11 y 04/11)». `bolsa.efectivo.dias` dice cuáles son.
     - **Un toque** (`marcar_punto`) = entrega X.
     - **Otra cantidad:** `entregar_efectivo({ elemento_id, cantidad, motivo })`, con el porqué (por ejemplo, «Monedas para cambio»). Sin porqué: `MOTIVO_OBLIGATORIO`. **Desde la Tarea 47 🧪**, el porqué necesita al menos 10 letras (no cuentan espacios, números ni signos): si no, `MOTIVO_OBLIGATORIO` con «El porqué tiene que tener al menos 10 letras (por ejemplo, monedas para cambio).». Esos cierres quedan entregados y la diferencia no pasa a la siguiente bolsa (Tarea 34).
     - **Sin cierre anterior** (`efectivo_esperado: null`, texto «Bolsa de ayer entregada: di cuánto efectivo»): hay que decir la cantidad; un toque responde `FALTAN_DATOS` con `pide: "efectivo"`. Desde la Tarea 34, también si todos los cierres anteriores ya se han entregado.
- Con los dos puntos, la tarea queda hecha y sale «Coloca y apunta la reposición».
- **`entregar_efectivo(elemento_id, cantidad?, motivo?)`:** euros con dos decimales como máximo; `motivo`, una línea (200 letras). **Salida:** `tienda_hoy()` actualizado. **Errores:** `NO_ENCONTRADO`, `TODAVIA_NO`, `SIN_PERSONA`, `ESTADO_NO_VALIDO`, `FALTAN_DATOS`, `MOTIVO_OBLIGATORIO`, `DATOS_NO_VALIDOS`.

### 9.12 «Coloca y apunta la reposición» · `apuntar_reposicion(tarea_id, faltan?, nota?, llegado?, de_mas?)` 🧪 (Tarea 28; Tarea 39)
Sale al terminar «Recibe la bolsa» (`tipo: "reposicion"`), con la misma `bolsa` (lo que tenía que llegar).
- **«Reposición extra»** (T-0039 🧪, §3.25): la misma tarea, con `clave: "reposicion_extra:…"`, `tipo: "reposicion"` y en `bolsa` solo lo suyo. Puede haber varias el mismo día. No lleva «Recibe la bolsa» ni efectivo (va con la bolsa de la mañana). Su incidencia dice «Reposición extra del 28/12. Falta: …».
- **«Reposición metida, todo bien»:** `apuntar_reposicion({ tarea_id })`.
- **«Falta algo»:** `apuntar_reposicion({ tarea_id, faltan: [{ clave, cantidad? }], nota? })`, eligiendo de la lista (`clave` de `bolsa.productos`, `bolsa.peticiones` o `bolsa.pedidos`) y cuántas (de 1 a lo que traía; sin `cantidad`, todas). `nota`, una línea (200 letras).
  - Llega a **Administración como incidencia abierta** (§9.17, `incidencias_tiendas`), que la cierra al resolverla. **A Eder no le sale nada.**
  - **Si falta algo de una línea con `de`** (Tarea 38 🧪), la incidencia dice de dónde venía cada caja: «1x CBD DRY 4g (traía 3: 2 del almacén y 1 de Algorta)». En `faltan`, ese elemento trae además `traia`.
- **«Falta o sobra algo»** (Tarea 39 🧪, propietario, 12/11/2026): además de `faltan`, o en su lugar:
  - **`llegado: [{ clave, cantidad }]`:** por cada caja de `bolsa.productos`, lo que ha llegado de verdad (entero, 0 o más; puede ser más de lo que traía). El servidor lo compara con lo que traía: menos, falta la diferencia; más, sobra la diferencia; igual, nada. Las cajas que no vengan, como siempre (lo que traía). Solo cajas de `productos`; una misma `clave` no puede ir en `faltan` y en `llegado`.
  - **`de_mas: [{ producto, formato, cantidad? }]`:** lo que ha llegado y no está en la lista, de `productos_tienda()` (§9.15; `formato` uno de los de ese producto, `""` si no tiene). `cantidad` de 1 a 99 (sin ella, 1). Cada producto, una vez; si ya está en la lista, va en `llegado`.
  - **Si falta o sobra algo:** la incidencia de siempre (`falta_reposicion`), con «Bolsa del reparto del 15/12. Falta: 1x V2 4g · Sobra: 1x CBD DRY 4g (traía 3: 2 del almacén y 1 de Algorta); 1x BZ1 4g (no estaba en la lista). La caja venía abierta (Nombre)», y la tarea queda con «Falta o sobra algo». **Si no falta ni sobra nada,** «todo bien», como `apuntar_reposicion({ tarea_id })`.
- En los dos casos la tarea queda hecha y `bolsa.reposicion` dice `{ resultado: "bien" | "falta", a_las, por, faltan, sobran, incidencia_id }`. `resultado: "falta"` es «Falta o sobra algo». `sobran` (Tarea 39), como `faltan`: `[{ clave, texto, cantidad, traia?, fuera_de_lista? }]`; `fuera_de_lista: true` en lo de `de_mas` (su `clave` empieza por `de_mas:`).
- **Salida:** `tienda_hoy()` actualizado. **Errores:** `NO_ENCONTRADO`, `ESTADO_NO_VALIDO` (ya apuntada: repetir no crea otra incidencia), `SIN_PERSONA`, `DATOS_NO_VALIDOS`, con una frase para enseñar tal cual: «Elige de la lista lo que falta.», «Pon lo que ha llegado de cada caja de la lista.», «Cuántas han llegado de V2 4g: un número entero, 0 o más.», «Elige de la lista: «X 4g» no está.», «V2 4g ya está en la lista: pon ahí lo que ha llegado.», «Cuántas cajas de BZ1 4g: de 1 a 99.», «Cada cosa, una sola vez.», «Cada producto, una sola vez.», cantidad de `faltan` fuera de rango y nota larga.

### 9.13 Por dónde va el reparto: `tienda_hoy().reparto` 🧪 (Tarea 28)
`null` si hoy la tienda no tiene parada en el reparto. Si la tiene:
```json
{
  "salido": true, "salida": "10:50",
  "texto": "Ha pasado por Basauri a las 11:20 (parada 2 de 3)",
  "paradas": [ { "tienda_id": "…", "tienda": "Bilbao", "parada": 1, "pasado_a_las": null },
               { "tienda_id": "…", "tienda": "Basauri", "parada": 2, "pasado_a_las": "11:20" } ],
  "total": 3, "tu_parada": 3,
  "ultima": { "tienda": "Basauri", "a_las": "11:20", "parada": 2 }
}
```
- Antes de salir: `salido: false` y `texto: null`. Al salir: «Ha salido a las HH:MM». Cada vez que una tienda marca «Bolsa recibida»: «Ha pasado por [tienda] a las HH:MM (parada N de M)». Mostrar `texto` tal cual.
- Las paradas van en el orden del reparto (BILBAO, ALGORTA, BARAKALDO, BASAURI, PORTU), solo las que llevan algo ese día.

### 9.14 Cierre de caja: `cerrar_caja(elemento_id, z, ventas, efectivo?, glovo?)` 🧪 (Tarea 28)
En el «Cierre del día», el punto «Cierre de caja en la app: Z, nº de ventas, efectivo y Glovo» trae `pide: "cierre_caja"`. No se marca con un toque (`FALTAN_DATOS`, `pide: "cierre_caja"`): se apunta con `cerrar_caja`.
- `z`, `efectivo` y `glovo` en euros (dos decimales como máximo; Glovo 0 si no hay); `ventas`, el número de ventas (entero).
- Se guarda por tienda y día; **el efectivo es la X de la bolsa del día siguiente** (§9.11). Se puede corregir (volver a llamar) mientras el «Cierre del día» siga abierto. El punto queda hecho, con sus datos en `datos`.
- **Salida:** `tienda_hoy()` actualizado. **Errores:** `NO_ENCONTRADO`, `TODAVIA_NO`, `SIN_PERSONA`, `ESTADO_NO_VALIDO`, `DATOS_NO_VALIDOS`.
- **Cierre corto de las franquicias** (Tarea 30b 🧪, Donosti y Rentería): tarea **«Cierre de caja»** (`clave: "cierre_caja"`) 10 minutos antes de cerrar (20:20 entre semana; 13:20 el sábado, que no abren por la tarde), con un solo punto «Cierre de caja en la app: Z y nº de ventas», `pide: "cierre_caja_corto"`. Un toque da `FALTAN_DATOS` con `pide: "cierre_caja_corto"`. Se apunta con **`cerrar_caja({ elemento_id, z, ventas })`**: sin efectivo ni Glovo (si llegan, no se guardan). En `cierres_caja()` salen con `efectivo` y `glovo` a `null` (con ventas en la tablet, los de la app: §9.28). Las propias (Durango incluida) siguen pidiendo los cuatro.

### 9.15 Muestras y material: `productos_tienda()` · `revisar_muestras(tarea_id, muestras?)` · `pedir_material(id_cliente, texto)` 🧪 (Tarea 28)
- **«Revisa las muestras»** (`tipo: "muestras"`): jueves por la mañana (en Bilbao alterna por semanas, como las demás semanales); también en Donosti y Rentería. Comprobar que están en buen estado y elegir qué hay que traer nuevo.
  - **Las muestras se piden por producto, sin formato** (son de ~1 g; decisión del propietario, 03/11/2026).
  - **`productos_tienda()`:** `{ productos: [{ clave, producto, categoria, formatos }], leidos_en }` (`formatos`, Tarea 30c: los de la hoja, `[""]` si no tiene; las muestras no lo usan), cada producto una vez, de la última lectura de la hoja (la del último reparto, envío o lista de stock), en el orden de la hoja.
  - **Elegir:** tocar el producto = 1; con − y + se cambia la cantidad (de 1 a 99).
  - **`revisar_muestras({ tarea_id, muestras: [{ producto, cantidad? }] })`**: sin `cantidad`, 1. Lista vacía = están bien y no hace falta nada. La tarea queda hecha; lo elegido sale en `muestras` de la tarea (`{ producto, formato: "", cantidad, estado }`).
  - En la casilla del reparto llega como «Muestra: V2» o, con más de una, «Muestra: V2 x2».
- **Pedir material de tienda** (bolsas, rollos de TPV…), en cualquier momento: **`pedir_material({ id_cliente, texto })`** (80 letras). Solo si `tienda_hoy().pedir_material` es `true` (en esta tarea, no en las franquicias). Hay que haber elegido quién está (`SIN_PERSONA`).
- **`tienda_hoy().peticiones`:** las muestras y el material de la tienda (pendientes y los de la última semana): `[{ id, tipo: "muestra" | "material" | "atascado", detalle, texto, estado, estado_texto, pedida_por, fecha, a_las }]` (`"atascado"`, Tarea 31: lo que ha pedido a otra tienda y le llega por envío, §9.23). Mostrar `estado_texto`: «Pendiente: irá en el siguiente reparto» (o «envío»), «Va en el reparto de hoy / de mañana / del 18/12» o «No va: [motivo]».
- **Salida** (`revisar_muestras`, `pedir_material`): `tienda_hoy()` actualizado. **Errores:** `NO_ENCONTRADO`, `TODAVIA_NO`, `SIN_PERSONA`, `ESTADO_NO_VALIDO`, `SIN_JORNADA`, `NO_AUTORIZADO` (material en una franquicia), `DATOS_NO_VALIDOS` (producto que no está en la lista, cantidad, producto repetido, texto).

### 9.16 «Preparar reparto» y «Preparar envío»: `peticiones_tiendas_pendientes(tipo?)` 🧪 (Tarea 28)
Para la pantalla que ya existe (operario y Administración). Las muestras y el material de las tiendas van en su **siguiente reparto o envío como peticiones especiales** (R1d), ya puestos:
- Al abrir «Preparar reparto» (`tipo: "reparto"`, por defecto) o «Preparar envío» (`"envio"`), llamar a `peticiones_tiendas_pendientes(tipo)`: `{ peticiones: [{ id, destino_id, destino, tienda_id, tienda, tipo, texto, detalle, pedida_por, creada_en }] }`.
- **Poner cada `texto` como una línea más en la casilla «Peticiones especiales para [destino]» de su `destino_id`.** Las de Donosti y Rentería van en la casilla de **Gipuzkoa** (envío), con el nombre de la tienda delante («Donosti · Muestra: BZ1»). Desde la Tarea 31, también `tipo: "atascado"` («Rentería · Atascado de Basauri: 3 cajas de V2 4g»: lo ha recogido Eder y está en el almacén); se ponen igual.
- `guardar_reparto` **no cambia**: al guardarlo, las líneas que siguen igual (sin contar mayúsculas) quedan **atendidas** con ese reparto (la tienda ve «Va en el reparto de hoy»). Las que se han quitado o cambiado **siguen pendientes** y vuelven a salir la próxima vez (decisión del propietario, 03/11/2026: así ninguna se pierde sin que nadie lo decida).
- **Botón «No va»** (solo si quien prepara es Administración), junto a cada línea que viene de una tienda: `descartar_peticion_tienda({ peticion_id: id })`, con `motivo` opcional. La petición deja de salir y la tienda ve «No va: [motivo]» (sin motivo, «No va: lo ha quitado Administración»). Quitar la línea de la casilla al pulsarlo. Para mandar otra cosa (por ejemplo, 1 en vez de 2): «No va» en la original y escribir la nueva en la casilla. El operario no tiene el botón: deja las líneas como vienen.
- Nada cambia en las bolsas ni en la salida: en las bolsas salen como cualquier petición especial («Además, mete:»).

### 9.17 Administración: `cierres_caja` · `incidencias_tiendas` · `cerrar_incidencia_tienda` · `descartar_peticion_tienda` 🧪 (Tarea 28)
- **`cierres_caja(desde?, hasta?, tienda_id?)`:** `{ cierres: [{ fecha, tienda_id, tienda, z, ventas, efectivo, glovo, por, guardado_en, tarjeta, coincide, motivo }] }`, los más nuevos primero (por defecto, la última semana). Lectura preparada para el panel (Tarea 30).
  - **`tarjeta`, `coincide` y `motivo`** (T-0021 · Tarea 50 🧪): en las tiendas con ventas en la tablet, la tarjeta de la app, si la tienda dijo que coincidía con la Z y, si no, por qué (§9.28). En los cierres apuntados a mano, `null`.
  - **`empleado`** (T-0037 🧪), en cada cierre: las ventas de empleado de ese día en esa tienda, como en el resumen del día (§9.27), o `null`. Sale también en `sin_revisar` y en `resumen_tienda().cierre_caja`.
  - **`totales`** (Tarea 33): `[{ fecha, propias: { z, ventas, efectivo, glovo, cierres, faltan }, franquicias: { z, ventas, cierres, faltan } }]`, un día por elemento y los más nuevos primero.
    - **Qué días salen:** los días en que abría alguna tienda o hay algún cierre.
    - **`faltan`:** `[{ tienda_id, tienda }]`, las tiendas de ese grupo que abrían ese día (con su horario y sin día cerrado) y no tienen cierre. Hoy, solo las que ya han pasado una hora de su hora de cierre (Tarea 40 🧪; antes, su hora de cierre). Enseñar «Falta [tienda]».
    - **Qué es franquicia:** la tienda con el cierre de caja corto (Z y nº de ventas; hoy Donosti y Rentería). Sale de la configuración: Durango, con su «Cierre del día» completo, va con las propias.
    - **Con `tienda_id`:** los totales son los de esa tienda.
  - **`franquicia`** (T-0046 🧪), en cada cierre de `cierres` y de `sin_revisar`: `true` o `false`, con la misma regla que separa `propias` y `franquicias` en `totales`. También lo trae el `cierre` que devuelven `marcar_caja_revisada` y el panel de una tienda (`resumen_tienda().cierre_caja`, §9.24), porque es el mismo objeto.
  - **Lo vendido** (T-0046 🧪): `vendido` = Z + Glovo, en cada cierre, en `propias` y en `franquicias` (en estas, que no tienen Glovo, la Z). En cada día de `totales`, un grupo nuevo, `red: { vendido, ventas, comparacion }`, con toda la red.
  - **`comparacion`** (T-0046 🧪), en cada cierre y en `propias`, `franquicias` y `red`: `{ media, pct, texto }` o `null`. Pintar `texto` tal cual: «12 % más que un miércoles normal», «5 % menos que un sábado normal» o «Igual que un lunes normal». `pct`, entero (negativo si es menos).
    - **Media:** lo vendido el mismo día de la semana en las 4 semanas anteriores, solo con los días que tienen cierre. Con menos de 2, `null`.
    - **En un total,** la media es la suma de las de sus tiendas. Las que aún no tienen media no entran, ni en lo vendido ni en la media: salen en `comparacion.sin_contar: [{ tienda_id, tienda }]`. `vendido` sí las incluye.
    - **Si falta el cierre de alguna tienda que abría,** `null`. Hoy, hasta que cierren todas.
  - **`revisada`** (T-0046 🧪), en cada cierre: `{ por, en }` o `null`.
  - **`sin_revisar`** (T-0046 🧪): los cierres con `coincide: false` sin revisar, de cualquier día, los más nuevos primero y con los mismos campos que `cierres`. No depende de `desde` ni `hasta`; con `tienda_id`, solo los de esa tienda. Son los de «Para decidir».
  - **`actualizado`** (T-0036 🧪), en cada cierre: `{ en, texto, antes: { z, ventas, efectivo, tarjeta, glovo } }` o `null`. La tienda vendió o anuló después de cerrar la caja y el cierre se ha rehecho. `en`: cuándo, la última vez. `antes`: lo que había al cerrar. `z`, `ventas`, `efectivo`, `tarjeta`, `glovo`, `vendido`, `comparacion` y los totales ya van con lo nuevo. Sale también en `sin_revisar` y en `resumen_tienda().cierre_caja`.
    - `coincide` y `motivo` no cambian: son lo que dijo la tienda al cerrar.
    - `revisada` pasa a `null` si cambia la Z (la regla de siempre de «Marcar revisada»). Si solo cambia Glovo, sigue revisada.
    - Si la tienda vuelve a cuadrar la caja, es un cierre nuevo: `actualizado: null`.
- **`marcar_caja_revisada({ tienda_id, fecha })`** (T-0046 🧪): guarda quién y cuándo; repetirla no cambia nada. Si la tienda vuelve a cuadrar esa caja y cambia la Z, si coincide o el motivo, hay que revisarla otra vez. **Salida:** `{ cierre, sin_revisar }`. **Errores:** `NO_ENCONTRADO` (no hay cierre ese día), `ESTADO_NO_VALIDO` (la caja cuadra o se apuntó a mano), `NO_AUTORIZADO`.
  - **Dónde** (Tarea 33): en el menú «Tiendas», «Cierres de caja», todos juntos con el total de cada día; y en el dashboard de cada tienda (§9.24).
- **`incidencias_tiendas()`:** `{ incidencias: [{ id, tienda_id, tienda, opcion, texto, fecha, a_las, estado, cerrada_en, nota }] }`: las abiertas primero y las cerradas de la última semana. `opcion`: `"falta_reposicion"` (Tarea 28); desde la Tarea 30, `"sin_producto"`, `"descuadre"`, `"comentario_cliente"` y `"otros"` (§9.20); y desde la Tarea 30b, `"falta_envio"` (§9.21); y desde la Tarea 31, `"atascado"`, con el objeto `atascado` (§9.23; `null` en las demás); y desde la T-0043 🧪, `"recogida_sin_stock"` («Portugalete no tenía Saphire Kush 10 gr en la app y se ha recogido 1»; si tenía menos, «… solo tenía 1 de … en la app y se han recogido 3»), que la tienda no ve en `tienda_hoy()`. Por ejemplo, `"falta_reposicion"` («Falta en la bolsa del reparto del 18/12: 1x V2 4g; Material: Rollos de TPV. La caja venía abierta (Nombre)»). Es el aviso en la app: mostrarlas en el panel.
- **`cerrar_incidencia_tienda(incidencia_id, nota?)`:** la cierra al resolverla (`nota`, una línea). **Salida:** `incidencias_tiendas()`. **Errores:** `NO_ENCONTRADO`, `DATOS_NO_VALIDOS`.
- **`descartar_peticion_tienda(peticion_id, motivo?)`** («No va»): quitar una muestra o un material pendiente que no va a ir. `motivo` opcional (una línea, 120 letras); la tienda ve «No va: [motivo]» o, sin motivo, «No va: lo ha quitado Administración». **Salida:** `{ peticion: {…} }`. **Errores:** `NO_ENCONTRADO`, `ESTADO_NO_VALIDO` (ya atendida o descartada), `DATOS_NO_VALIDOS` (motivo demasiado largo).
- **Dónde:** en «Preparar reparto» / «Preparar envío» (§9.16), con el botón «No va» en cada una. **Desde la Tarea 33 salen del menú «Tiendas»** (ESTADO v1.61): ya no hay lista de peticiones pendientes en el panel. Siguen llegando solas a la casilla y a la bolsa de Eder («Además, mete:»).
- **`incidencias_tiendas()` y `cerrar_incidencia_tienda`, dónde** (Tarea 33): en el menú «Tiendas», «Incidencias», con «Cerrar» y las decisiones de los atascados (§9.23). El número en rojo de cada pestaña sale de aquí (§9.25).

### 9.18 Errores nuevos (Tarea 28) 🧪
| Código | Qué hace la pantalla |
| --- | --- |
| `FALTAN_DATOS` | `error.pide` dice qué: `"efectivo"` → pedir la cantidad y llamar a `entregar_efectivo`; `"cierre_caja"` → pedir Z, nº de ventas, efectivo y Glovo y llamar a `cerrar_caja`; `"cierre_caja_corto"` (Tarea 30b) → pedir Z y nº de ventas y llamar a `cerrar_caja` sin efectivo ni Glovo. |
| `MOTIVO_OBLIGATORIO` | En el efectivo: pedir el porqué de la otra cantidad y repetir `entregar_efectivo` con `motivo`. Desde la Tarea 47, también si el porqué tiene menos de 10 letras: mostrar el mensaje tal cual. |

### 9.19 `tiendas()` 🧪 (Tarea 29)
Las tiendas activas, para elegir a cuál mandar un aviso (Administración y el operario; una tienda, `NO_AUTORIZADO`): `{ tiendas: [{ id, codigo, nombre }] }`, por nombre. Con «Todas» se manda sin `tienda_id`.
- **`centros`** (Tarea 32): el selector del panel, `[{ id, codigo, nombre, tipo: "almacen" | "tienda", va_en: "reparto" | "envio" | null }]`. Primero el almacén; después las tiendas activas en el orden de la ruta: las del reparto en el orden de `destinos_reparto` (Bilbao, Algorta, Barakaldo, Basauri, Portugalete), después las que reciben por el envío de otro destino (Donosti y Rentería, por Gipuzkoa) y después las de envío propio (Durango, cuando abra). Sale de la configuración.
- **`marcas`** (Tarea 33, solo para Administración; el operario no las recibe): `{ rojo, sin_hacer, sin_abrir, texto }` en cada centro (§9.25).
- **`rojo_total`** (T-0046, solo para Administración): la suma de los `rojo` de todos los centros, para el número del menú «Resumen».

### 9.20 Incidencias de tienda: `crear_incidencia_tienda(id_cliente, opcion, texto?, producto?)` 🧪 (Tarea 30)
Botón «Incidencia» de la tableta, en cualquier momento (`ESTADO_DEL_SISTEMA.md` E2-8). Sin foto ni urgencia. Todas llegan a **Administración como incidencia abierta** (§9.17). **A Eder no le sale nada.**
- **`tienda_hoy().opciones_incidencia`:** las opciones de esa tienda, en orden: `[{ opcion, texto, pide, llama }]`. Se activan por tienda en la configuración (`incidencias_tienda`; el material, `pedir_material`), no en el código.
  - Propias: `material` («Material de tienda», `llama: "pedir_material"`), `sin_producto` («Me quedo sin producto», `pide: "producto"`), `descuadre` («Descuadre de stock o de caja»), `comentario_cliente` («Comentario de cliente») y `otros` («Otros»). Las cuatro últimas, `llama: "crear_incidencia_tienda"`.
  - Franquicias (Donosti y Rentería): solo `otros`, un cuadro de texto libre.
  - `pide`: `"texto"` (cuadro para escribir) o `"producto"` (elegir de `productos_tienda()`).
- **«Me quedo sin producto»:** botón de **llamar a Administración** (`mi_perfil().telefono_administracion`) y, además, `crear_incidencia_tienda({ id_cliente, opcion: "sin_producto", producto, texto? })`. `producto` = la `clave` de `productos_tienda()`; `texto`, nota opcional en una línea (200 letras; por ejemplo, el formato). Queda «Sin producto: V2. Del de 4g (Nombre)».
- **Descuadre, comentario de cliente y otros:** `crear_incidencia_tienda({ id_cliente, opcion, texto })`, texto obligatorio en una o dos líneas (300 letras). Queda «Descuadre de stock o de caja: …», «Comentario de cliente: …» o el texto tal cual (otros), con el nombre de quien está en el turno.
- Hay que haber elegido quién está (`SIN_PERSONA`). Repetir con el mismo `id_cliente` no la duplica.
- **`tienda_hoy().incidencias`:** las de la tienda abiertas y las cerradas hoy (las abiertas primero): `[{ id, opcion, texto, fecha, a_las, estado: "abierta" | "cerrada", estado_texto }]`. Mostrar `estado_texto`: «Abierta» o «Resuelta por Administración: [nota]» (sin nota, «Resuelta por Administración»). Incluye la de «Falta algo» de la reposición. Los avisos van aparte (`avisos`).
- **Salida:** `tienda_hoy()` actualizado. **Errores:** `DATOS_NO_VALIDOS` (opción que no existe, producto que no está en la lista, sin texto, demasiado largo), `NO_AUTORIZADO` (la tienda no tiene esa opción; el operario y Administración), `SIN_PERSONA`, `SIN_JORNADA` (hoy la tienda no abre).

### 9.21 «Envíos»: `tienda_hoy().envios` · `confirmar_envio(envio_id, faltan?, nota?, llegado?, de_mas?)` 🧪 (Tarea 30b; Tarea 39)
Para las tiendas que **reciben por envío** en lugar de bolsa del reparto (configuración `recibe_envio` por tienda: hoy **Rentería**, que recibe el envío a Gipuzkoa entero y lo reparte con Donosti, y **Durango**, con el suyo; decisión del propietario, 03/11/2026). Para ellas no hay «Recibe la bolsa» ni reposición. **A Eder no le sale nada nuevo:** se usa lo que ya marca al preparar el envío.
- **Cuándo sale:** desde el **día siguiente** a prepararlo, es decir, cuando el operario termina «Prepara el envío aprobado» (todo metido en la caja), entre semana por la tarde o el viernes por la mañana, **vaya quien vaya al reparto** (propietario, 03/11/2026). **No es una tarea con hora:** sigue en `envios` hasta que se confirma; **al confirmarlo desaparece en el momento**. Se miran los envíos de la última semana sin confirmar.
- **`tienda_hoy().envios`:** los que quedan por confirmar, los más antiguos primero:
```json
[ {
  "id": "…", "reparto_id": "…", "fecha": "2026-12-16", "preparado": "17:00", "destino": "Gipuzkoa (envío a Rentería)",
  "productos": [ { "clave": "producto:V2|4g", "producto": "V2", "formato": "4g", "cantidad": 3 } ],
  "peticiones": [ { "clave": "peticion:Donosti · Muestra: V2", "texto": "Donosti · Muestra: V2" } ],
  "pedidos": []
} ]
```
  Cada pedido de `pedidos` trae además `tienda` (Tarea 30c: en el envío a Gipuzkoa, Donosti o Rentería). `preparado`: la hora a la que se terminó de preparar (mostrar «Preparado a las 17:00»). Lo que trae es **lo marcado al meterlo en la caja** (como `bolsa`, §9.11): lo que no se ha marcado no aparece. El envío a Gipuzkoa es uno para las dos tiendas, calculado con lo que hay en Donosti y Rentería juntas.
- **`tienda_hoy().envios_sin_confirmar`:** cuántos quedan por confirmar (el número de la pestaña).
- **«Todo bien»:** `confirmar_envio({ envio_id })`.
- **«Falta algo»:** `confirmar_envio({ envio_id, faltan: [{ clave, cantidad? }], nota? })`, como en la reposición (§9.12): `clave` de `productos`, `peticiones` o `pedidos`, de 1 a lo que traía (sin `cantidad`, todas); `nota`, una línea (200 letras). Llega a **Administración como incidencia abierta** (`incidencias_tiendas()`, `opcion: "falta_envio"`, «Envío del 16/12. Falta: 1x V2 4g. La caja venía abierta (Nombre)»; hasta la Tarea 39, «Falta en el envío del 16/12: …»), y la tienda la ve en `tienda_hoy().incidencias`.
- **«Falta o sobra algo»** (Tarea 39 🧪): `confirmar_envio({ envio_id, faltan?, llegado?, de_mas?, nota? })`, igual que en la reposición (§9.12), con `productos` del envío: lo que ha llegado de cada caja (`llegado`) y lo que no está en la lista (`de_mas`). La incidencia dice «Envío del 16/12. Falta: … · Sobra: …». Si no falta ni sobra nada, «Todo bien».
- Hay que haber elegido quién está (`SIN_PERSONA`).
- **Salida:** `tienda_hoy()` actualizado. **Errores:** `NO_ENCONTRADO` (no es un envío de esta tienda), `ESTADO_NO_VALIDO` («Ese envío ya está confirmado.»), `DATOS_NO_VALIDOS` (los mismos que en §9.12: algo que no está en la lista, cantidad, nota larga), `SIN_PERSONA`, `SIN_JORNADA`; el operario y Administración, `NO_AUTORIZADO`.

### 9.22 Pedidos de cliente desde la tableta: `crear_pedido_tienda(id_cliente, cliente, lineas)` · `tienda_hoy().pedidos` 🧪 (Tarea 30c)
Botón **«Pedido de cliente»** en todas las tiendas, franquicias incluidas (decisión del propietario, bloque 1 punto 20; 04/11/2026). Solo **para recoger en esa misma tienda**; nunca por Nacex (eso sigue siendo de Administración y del almacén).
- **La lista:** `productos_tienda()` (§9.15), con `formatos`: elegir producto y formato y la cantidad con − y +. Es la última lectura de la hoja: la tableta no llama a Google.
- **`crear_pedido_tienda({ id_cliente, cliente, lineas: [{ producto, formato, cantidad }] })`:** `cliente`, nombre corto (60 letras); `formato` uno de los de ese producto (`""` si no tiene); `cantidad` de 1 a 99 (0 no cuenta; repetidos se suman). Queda con el nombre de quien está en el turno (`SIN_PERSONA` si no hay nadie). Repetir con el mismo `id_cliente` no lo duplica.
- **Después, el camino de siempre** (§3.16): las propias lo reciben en el reparto (hoy si las bolsas aún no están hechas; si no, en el siguiente), con su tarea en el almacén y su bolsa aparte; Donosti, Rentería y Durango, en el siguiente envío (§9.21). Administración lo ve en `pedidos_cliente_abiertos()` con `pedido_en_tienda` y `pedido_por`.
- **`tienda_hoy().pedidos`:** los pedidos para recoger en la tienda (los que ha apuntado ella y los de Administración), los que esperan o están por preparar y los preparados hasta su día: objeto pedido (§3.17) sin `datos_envio`. Mostrar `cliente`, `lineas` y `estado_texto`.
- **Salida:** `tienda_hoy()` actualizado. **Errores:** `DATOS_NO_VALIDOS` (sin cliente, producto o formato que no está en la lista, cantidad, lista vacía), `SIN_PERSONA`, `SIN_JORNADA` (hoy la tienda no abre o no hay día de trabajo del almacén), `NO_AUTORIZADO` (el operario, Administración o una tienda sin reparto ni envío).

### 9.23 Productos atascados: `revisar_atascados` · `querer_atascado` · `ya_no_queda` · `decidir_atascado` 🧪 (Tarea 31)
Decisión del propietario (`ESTADO_DEL_SISTEMA.md` E2-8 v1.56 y v1.57; 04/11/2026). Lo atascado se ofrece primero a las demás tiendas; si nadie lo quiere (o es de una franquicia), decide Administración. **El reparto de Eder no cambia.**
- **«Revisa los productos atascados»** (`tipo: "atascados"`): martes por la mañana (en Bilbao alterna por semanas), en todas las tiendas, franquicias incluidas. Lista de `productos_tienda()` (§9.15) **con formato**: tocar el producto y formato = 1 caja; con − y + se cambia (de 1 a 99); nota opcional por producto (200 letras).
  - **`revisar_atascados({ tarea_id, atascados: [{ producto, formato, cantidad?, nota? }] })`:** `formato` uno de los de ese producto (`""` si no tiene); sin `cantidad`, 1. **Lista vacía = «Nada atascado esta semana».** La tarea queda hecha; lo apuntado sale en `atascados` de la tarea (objeto atascado).
  - **Errores:** `NO_ENCONTRADO`, `TODAVIA_NO`, `SIN_PERSONA`, `ESTADO_NO_VALIDO`, `DATOS_NO_VALIDOS` (producto o formato que no está en la lista, cantidad, repetido, nota larga).
- **Objeto atascado:** `{ id, tienda_id, tienda, fecha, producto, formato, cantidad, texto ("3 cajas de V2 4g"), nota, por, estado, estado_texto, pedido_por, pedido_por_nombre, promocion, decision, decisiones, de_camino }`. Mostrar `texto`, `nota` y `estado_texto`.
  - **`de_camino`** (T-0043 🧪): `true` si ya se ha recogido para una tienda del reparto y esa tienda todavía no la ha recibido.
  - `estado`: `ofrecido` (a las demás tiendas, su martes) · `administracion` (decide Administración) · `promocion` · `por_recoger` (Eder lo va a recoger) · `entregado` · `terminado` (ya no queda) · `cerrado` (Administración: recogida, se queda en la tienda, o cerrada sin decidir).
  - `estado_texto` en la tienda que lo tiene: «Ofrecido a las demás tiendas hasta el cierre del 15/12», «Lo quiere Portugalete: prepáralo para recogida», «Nadie lo ha pedido: decide Administración», «En promoción: …», «Al almacén: prepáralo para recogida», «Recogido el 16/12 a las 10:30», «Promoción terminada: ya no queda», «Recogida: la organiza Administración (…)», «Se queda en la tienda» («Se queda en la tienda: …» con texto; T-0014)…
  - `decision`: `promocion` · `almacen` · `recogida` · `mantener` (T-0014) · `null` mientras no se ha decidido. `decisiones`: lo que Administración puede elegir mientras está con ella (vacío en los demás estados).
- **`tienda_hoy()`:**
  - **`atascados`:** lo de la tienda (lo abierto y lo de la última semana).
  - **`ofertas_atascados`:** lo de las demás tiendas, **solo su martes**: `[{ id, tienda_id, tienda, producto, formato, cantidad, nota, texto }]`, con `texto` «Basauri tiene 3 cajas de V2 4g que no se mueven: ¿las quieres?» (con 1, «… 1 caja de CREMA que no se mueve: ¿la quieres?»). Botón **«Las quiero»** → **`querer_atascado({ atascado_id: id })`**. Lo de las franquicias y Durango no se ofrece.
  - **`atascados_pedidos`:** lo que la tienda ha pedido (objeto atascado; `estado_texto` «Lo has pedido: el almacén lo recoge en Basauri y te lo trae» o «… y va en tu siguiente envío»; recogido, «De camino: el almacén lo ha recogido en Basauri» (T-0043 🧪); al recibirlo, «Entregado el 16/12» o el de su petición del envío: «Pendiente: irá en el siguiente envío», «Va en el envío de hoy»).
  - **`promociones`:** las promociones abiertas de la tienda: `[{ id, producto, formato, cantidad, texto, promocion, desde }]`. Botón **«Ya no queda»** → **`ya_no_queda({ atascado_id: id })`**.
  - **Avisos** (en `avisos`, como siempre): «Prepara 3 cajas de V2 4g para recogida» (`de: "Almacén"` si lo ha pedido otra tienda; `"Administración"` si va al almacén) y «Promoción de 1 caja de CREMA: [texto de Administración]».
- **`querer_atascado`:** **se lo lleva la primera que lo pide.** Lo deja de ver el resto; a Eder le llega la recogida (§3.11) y a la tienda que lo tiene, el aviso. Repetirlo desde la misma tienda no hace nada nuevo. **Salida:** `tienda_hoy()` actualizado. **Errores:** `ESTADO_NO_VALIDO` («Ya lo ha pedido [tienda].» o «Esta oferta ya ha terminado.»: mostrar el mensaje), `NO_ENCONTRADO` (su propia oferta o una que no existe), `SIN_PERSONA`, `SIN_JORNADA`.
- **`recibir_atascado({ atascado_id })`** (T-0043 🧪), botón **«Ha llegado»** en `atascados_pedidos` cuando `de_camino` es `true`: la caja entra en el stock de la tienda. Repetirlo no suma otra vez. **Salida:** `tienda_hoy()` actualizado. **Errores:** `ESTADO_NO_VALIDO` («El almacén todavía no ha marcado que la ha recogido.»), `NO_ENCONTRADO` (no viene para esta tienda, o le llega por envío), `SIN_PERSONA`, `SIN_JORNADA`.
- **`ya_no_queda`:** cierra la promoción (con quien está en el turno). **Salida:** `tienda_hoy()` actualizado. **Errores:** `NO_ENCONTRADO`, `SIN_PERSONA`, `SIN_JORNADA`.
- **Panel de Administración:** en `incidencias_tiendas()` (§9.17), las de `opcion: "atascado"` traen `atascado` (objeto atascado con `decisiones`). Lo de las propias llega **al acabar su martes** si nadie lo ha pedido (para decidir el miércoles por la mañana); lo de las franquicias y Durango, en el momento. Mientras `decisiones` no esté vacío, enseñar sus botones (en lugar de «Cerrar»):
  - **`decidir_atascado({ atascado_id, decision, texto? })`**, `decision`:
    - `"promocion"` (todas): **`texto` obligatorio**, lo escribe Administración (180 letras). La tienda recibe el aviso y la promoción sigue abierta hasta «Ya no queda».
    - `"almacen"` (propias): Eder lo recoge y lo lleva al almacén (`texto` opcional).
    - `"recogida"` (franquicias y Durango): la organiza Administración; se cierra con su nota (`texto` opcional). Cuando llegue, Administración manda a Eder un aviso o una tarea, como siempre (§3.21, §4.1).
    - `"mantener"` (todas; decisión del propietario, 18/11/2026, T-0014): **se queda en la tienda** (`texto` opcional, 180 letras). El atascado queda cerrado (`estado: "cerrado"`, `decision: "mantener"`) con su texto y quién y cuándo lo decidió; **sin aviso a la tienda** ni recogida. En la tienda, «Se queda en la tienda» («: …» si hay texto), hasta una semana después.
  - La incidencia queda cerrada con la decisión («Promoción: …», «Al almacén», «Recogida: …», «Se queda en la tienda: …»). **Salida:** `incidencias_tiendas()`. **Errores:** `ESTADO_NO_VALIDO` (ya decidido), `DATOS_NO_VALIDOS` (decisión que no toca —«Elige: promoción, al almacén o mantener.» o «Elige: promoción, recogida o mantener.»—, promoción sin texto o texto de más de 180 letras), `NO_ENCONTRADO`, `SIN_JORNADA`.
- **Operario:** sus recogidas en `incidencias_abiertas()` (§3.11). Al cerrarla, el atascado queda entregado; si lo ha pedido una tienda que recibe por envío (Donosti, Rentería, Durango), queda como petición de esa tienda para **su siguiente envío** (decisión del propietario, 04/11/2026; §9.16).
- **Configuración** (por tienda, clave `atascados`): `"ofrecer"` o `"administracion"` (Donosti, Rentería y Durango, que recibe por envío; decisión del propietario, 04/11/2026).

### 9.24 Panel de Administración por centro: `resumen_tienda(tienda_id, fecha?)` 🧪 (Tarea 32)
Decisión del propietario (`ESTADO_DEL_SISTEMA.md` E2-8, «Panel de Administración»; bloque 1, punto 23). **El panel solo informa:** cada cosa llega sola a quien toca.
- **Selector:** `tiendas().centros` (§9.19). Al elegir el **Almacén**, el panel de siempre (`estado_actual()`, §4.3). Al elegir una **tienda**, `resumen_tienda`.
- **`resumen_tienda({ tienda_id, fecha? })`:** solo Administración (el operario y las tiendas, `NO_AUTORIZADO`).
  - `fecha` es hoy por defecto. Un día pasado sale como quedó al final del día; un día que viene da `DATOS_NO_VALIDOS`.
  - **Solo lee:** no crea la lista del día ni tareas, no prepara la bolsa ni los envíos y no pasa atascados a Administración. Lo que la app de la tienda hace al entrar, aquí no.
  - Por eso «Recibe la bolsa» y los envíos nuevos salen cuando la tienda entra en la app (lo hace nada más conectarse), igual que los ve ella.
- **Salida:**
```json
{
  "tienda": { "id": "…", "codigo": "BASAURI", "nombre": "Basauri" }, "fecha": "2026-12-15", "ahora": "12:00",
  "abre": true, "motivo": null, "cerrado": false, "horario": [ { "turno": "manana", "inicio": "11:00", "fin": "13:30" } ],
  "va_en": "reparto",
  "en_turno": { "persona_id": "…", "nombre": "…", "turno": "manana", "desde": "10:55" },
  "turnos": [ { "nombre": "…", "turno": "manana", "desde": "10:55" } ],
  "tareas": [ /* objeto tarea de la tienda, §9.2 */ ],
  "cuantas": { "total": 6, "hechas": 2, "pendientes": 4, "no_hechas": 0 },
  "bolsa": { /* §9.11: salida, recibida_a_las, recibida_por, efectivo (con dias, Tarea 34), reposicion, contenido */ },
  "reparto": { /* §9.13: por dónde va */ },
  "envios": [ /* §9.21 */ ], "envios_sin_confirmar": 0,
  "incidencias": [ /* §9.20 */ ], "atascados": [ /* objeto atascado, §9.23 (solo los abiertos) */ ],
  "avisos": [ { "id": "…", "texto": "…", "fecha": "…", "de": "Administración" } ],
  "peticiones": [ /* §9.15, solo las pendientes */ ], "pedidos": [ /* §9.22 */ ],
  "cierre_caja": { "fecha": "2026-12-14", "z": 812.4, "ventas": 37, "efectivo": 120, "glovo": 15.5, "por": "…", "es_de_ese_dia": false },
  "stock": { "conjunto": false, "texto": null,
             "cajas": [ { "categoria": "…", "lineas": [ { "producto_id": "…", "formato_id": "…", "producto": "V2", "formato": "4 gr", "texto": "V2 4 gr", "cajas": 6 } ] } ] },
  "ventas": [ /* objeto venta, §9.27 */ ], "resumen_ventas": { /* resumen del día, §9.27 */ }
}
```
- **`stock`** (T-0047 🧪): lo que tiene **ahora** la tienda (también al mirar un día pasado), en el orden del catálogo. Todos los productos y formatos activos, también a 0. Es la cuenta de siempre de la venta y el recuento. En Donosti y Rentería, el de las dos: `conjunto: true` y `texto: "Stock de Gipuzkoa: Donosti y Rentería juntas."`; en las demás, `texto: null`.
- **`ventas` y `resumen_ventas`** (T-0047 🧪): las ventas de ese día y su resumen, iguales que `mis_ventas()` (§9.27): la última primero, con las anuladas y su `estado`. Solo para ver: aquí no se anula. En Donosti y Rentería, las de esa tienda. Vacío (`[]`) si no hay. Pueden venir también con `abre: false`.
- **`abre: false`:** enseñar solo `motivo`. Puede ser:
  - «Ese día no abre»;
  - «Ese día la tienda está cerrada (lo ha marcado Administración)»;
  - «Todavía no tiene la lista del día (se prepara a las 06:00 o al entrar en la app)»;
  - «Todavía no ha entrado con su cuenta».
- **Quién está:** `en_turno` es quien está ahora (solo hoy; `null` si nadie ha empezado). `turnos` es quién ha estado ese día, en orden.
- **Tareas:** las mismas que ve la tienda, con su hora, `estado`, `hecha_por` y `hora_fin`. `no_hecha: true` quiere decir que la tienda ya cerró sin hacerla. `cuantas` resume las tareas para la cabecera.
- **Bolsa o envíos:**
  - `bolsa` y `reparto` son de las tiendas del reparto (`null` si ese día no hay);
  - `envios` y `envios_sin_confirmar` son de las que reciben por envío (Rentería; Durango cuando abra).
- **Lo abierto:** las mismas listas que ve la tienda en la app. `atascados` solo trae los abiertos (ofrecidos, con Administración, en promoción o por recoger).
- **Cierre de caja:** el de ese día o, si no lo hay, el último de los 60 días anteriores. `es_de_ese_dia` dice cuál es. En las franquicias, `efectivo` y `glovo` vienen vacíos.
- **Errores:** `NO_ENCONTRADO` (no es una tienda), `DATOS_NO_VALIDOS` (un día que viene) y `NO_AUTORIZADO`.

### 9.25 Marcas en las pestañas del panel: `tiendas().centros[].marcas` · `marcar_tienda_vista(tienda_id)` 🧪 (Tarea 33)
Decisión del propietario (`ESTADO_DEL_SISTEMA.md` E2-8 v1.62, «Marcas en las pestañas»). **Sustituyen al «resumen del día»:** no hay aviso ni correo al cerrar.
- **`marcas`** de cada centro, solo para Administración:
  - **`rojo`** (número): lo que tiene que resolver Administración. Se pinta **●N en rojo**.
    - **En una tienda:** sus incidencias abiertas de `incidencias_tiendas()` (§9.17), con los atascados por decidir. Desde la T-0046, también sus anulaciones pendientes (`solicitudes_ventas_pendientes`, §9.27) y sus cajas que no cuadran sin revisar (`sin_revisar`, §9.17).
    - **En el almacén:** los problemas abiertos (`estado_actual().problemas_abiertos`, los del botón «Resolver»). Desde la T-0046, también los avisos de los operarios sin «Visto» (§4.9) y los productos con menos de 2 semanas, uno por línea de `cobertura_baja.productos` (§4.3).
    - **Baja** al cerrarlos, decidirlos, revisarlos o marcarlos «Visto»; los productos, cuando una lectura nueva los deja por encima de 2 semanas.
  - **`sin_hacer`** (número): las tareas que la tienda dejó sin hacer (las `no_hecha`, de los últimos 7 días: desde una hora después de cerrar, Tarea 40 🧪) que esa persona de Administración no ha visto. Se pinta **«N sin hacer»**, en texto y sin color.
    - **Se quita cuando entra en esa tienda** del panel (`marcar_tienda_vista`).
    - **Es por persona:** cada persona de Administración tiene las suyas.
  - **`sin_abrir`** (sí o no): hoy la tienda abre (no es domingo ni está marcada cerrada), ha pasado media hora desde que empieza un turno (mañana o tarde, con su horario; Bilbao, por la tarde, desde las 16:30) y nadie ha empezado ese turno. Se pinta **«sin abrir»**, en texto y sin color.
    - **Se quita** cuando alguien empieza ese turno o cuando acaba el turno (solo sale mientras dura; decisión del propietario, PR #37).
    - **Sirve también para un festivo sin marcar.**
  - **`texto`:** lo que se pinta junto al nombre de la pestaña, ya montado, por ejemplo «●2 · 3 sin hacer» (`null` si no hay nada). Pintar el «●N» en rojo y lo demás sin color.
- **`marcar_tienda_vista({ tienda_id })`:** llamarlo **al abrir la pestaña de un centro** (`tienda_id` es el `id` de `tiendas().centros`; también vale el del almacén).
  - **Qué guarda:** quién ha entrado y cuándo. `resumen_tienda` sigue siendo solo de lectura.
  - **Salida:** `{ centro_id, marcas }`, con las marcas de ese centro ya al día.
  - **Errores:** `NO_ENCONTRADO`; `NO_AUTORIZADO` para el operario o una tienda.

### 9.26 «Explica por qué están las siguientes tareas sin hacer.»: `tienda_hoy()` · `contestar_explicacion(id_cliente, tarea_id, respuestas)` 🧪 (T-0019 · Tarea 47)
Decisión del propietario (12/12/2026; `ESTADO_DEL_SISTEMA.md` E2-8, «Explicar lo no hecho y los retrasos»). La tablet es el registro válido: cada día, a las 21:45, el servidor apunta lo que una tienda propia ha dejado sin hacer o a medias, los retrasos al abrir y los turnos sin abrir en la app (los **casos**). Quien estaba en ese turno lo explica en su próximo turno, con esta tarea.
- **Cuándo sale:** al empezar su turno (`empezar_turno`, §9.3) una persona que tiene casos sin contestar. Una por persona y turno. Las franquicias no la tienen.
- **El objeto** (§9.2), con dos claves más:
```json
{
  "id": "…", "clave": "explicar:…:manana", "titulo": "Explica por qué están las siguientes tareas sin hacer.", "porque": null,
  "tipo": "explicar", "hora": "10:50", "estado": "pendiente", "se_puede_marcar": false, "no_hecha": false, "motivo": null,
  "puntos": [],
  "para": { "persona_tienda_id": "…", "nombre": "Ane" },
  "lineas": [
    { "caso_id": "…", "texto": "jue 10/12 · mañana · Retraso al abrir: 23 min (empezó a las 11:23; abre a las 11:00)", "respuesta": null },
    { "caso_id": "…", "texto": "jue 10/12 · mañana · No hecha: Revisa las muestras", "respuesta": null },
    { "caso_id": "…", "texto": "mié 03/12 · tarde · A medias: Cierre del día (falta: Cierre de caja en la app: Z, nº de ventas, efectivo y Glovo)", "respuesta": null }
  ]
}
```
  - **`lineas`:** una por caso, el más antiguo primero. Enseñar `texto` tal cual. `respuesta` viene rellena cuando ya se ha contestado.
  - **`para`:** solo esa persona la contesta, y mientras esté en turno. Si está otra, se puede enseñar la tarea, pero contestar da `OTRA_PERSONA`.
  - **`se_puede_marcar`:** `true` cuando la Apertura de ese turno está hecha y no ha pasado su hora límite (el fin del turno más el margen de 60 minutos). Antes de la Apertura, en gris («Primero, la apertura del turno.»). **No bloquea** las demás tareas ni el cierre.
  - **`no_hecha`:** siempre `false`: no cuenta como tarea sin hacer.
  - **Si no se contesta a tiempo:** a las 21:45 queda `estado: "cancelada"` con `motivo` «Sin respuesta: le vuelve a salir en su próximo turno». Los casos quedan «sin respuesta» y vuelven a salir en su próximo turno, con lo que falte. Los casos no desaparecen nunca.
- **`contestar_explicacion({ id_cliente, tarea_id, respuestas })`:** todas las líneas a la vez. `respuestas` = `[{ caso_id, texto }]`, una por línea.
  - Cada `texto`: **al menos 10 letras** (no cuentan espacios, números ni signos) y **200 caracteres como máximo**. Los espacios de más se quitan.
  - **Salida:** `tienda_hoy()` actualizado. La tarea queda hecha (`hecha_por`: quien está) y cada línea, con su `respuesta`.
  - **`id_cliente`** (uuid generado en la pantalla): repetir la misma llamada no da error.
  - **Errores:**

| Código | Cuándo | Qué hace la pantalla |
| --- | --- | --- |
| `TODAVIA_NO` | Falta la Apertura del turno («Primero, la apertura del turno.»). | Mostrar el mensaje. |
| `SIN_PERSONA` | No hay nadie en turno. | Como siempre (§9.10). |
| `OTRA_PERSONA` | Está en turno otra persona («Esta tarea es de Ane: solo puede contestarla esa persona, en su turno.»; trae `persona_tienda_id` y `nombre`). | Mostrar el mensaje. |
| `DATOS_NO_VALIDOS` | Falta una línea («Falta la respuesta de «…».»), es muy corta («… es muy corta: escribe al menos 10 letras.»), muy larga («… es demasiado larga: 200 caracteres como máximo.»), o no es de esta tarea («Esa línea no es de esta tarea.»). Trae `caso_id`. | Mostrar el mensaje junto a esa línea y dejar corregir. |
| `ESTADO_NO_VALIDO` | Ha pasado la hora («Ya ha pasado la hora: te vuelve a salir en tu próximo turno.») o ya está cerrada («Esta tarea ya está cerrada.»). | Mostrar el mensaje y recargar `tienda_hoy()`. |
| `NO_ENCONTRADO` | La tarea no es de esta tienda. | Mostrar el mensaje. |

### 9.27 Ventas en la tablet: `catalogo_venta` · `precio_venta` · `vender` · `mis_ventas` · `pendientes_entregar` · `entregar_pendiente` · `anular_venta` · `pedir_anulacion` · `solicitudes_ventas_pendientes` · `decidir_anulacion` 🧪 (T-0021 · Tarea 49)
Decisión del propietario (14/12/2026). Todas las tiendas (propias y franquicias) apuntarán cada venta en la tablet; **el TPV sigue cobrando y dando el ticket** (lo fiscal). La tablet es lo operativo: qué se vende, el stock de la tienda y el cierre de caja. Usa el catálogo de §4.6.
- **Ajuste por tienda `ventas_tienda_activa`** (lo cambia el propietario; de momento `false` en todas). Con `false`, `tienda_hoy().ventas_activas` es `false`, la tablet no enseña nada de esto y las funciones de la tienda devuelven `NO_AUTORIZADO` «Las ventas en la tablet todavía no están activadas en esta tienda.».
- **Quién:** las ocho primeras, la cuenta de la tienda (y siempre con alguien en turno para guardar: si no, `SIN_PERSONA`, y la pantalla pide «¿Quién eres?» como siempre). Las dos de las anulaciones pedidas, solo Administración. El resto, `NO_AUTORIZADO`.
- **Importes:** en euros, números (`13`, `13.5`). `*_texto` ya viene montado para enseñarlo tal cual («13,00 €»).

**`catalogo_venta()`** (tablet) → lo que se puede vender ahora, en su orden:
```
{ descuento_empleado /* T-0037 */, categorias: [ { id, nombre, productos: [ { id, nombre, formatos: [ { formato_id, nombre, precio, precio_complemento } ] } ] } ],
  regalos:    [ { producto_id, nombre, categoria, formatos: [ { formato_id, nombre } ] } ],
  packs:      [ { id, nombre, precio, cajas: [ { formato_id, categoria, formato, cantidad, fija, producto_id, variedades: [ { producto_id, nombre } ] } ] } ] }
```
- **`descuento_empleado`** (T-0037 🧪): `{ pct: 30, texto: "Descuento de empleado (30 %)" }`, o `null` si no está puesto en la configuración (entonces no se enseña el botón).
- `categorias`: solo categorías activas con productos **a la venta**, y de cada uno sus formatos activos con precio (`precio_complemento`: `null` si no tiene).
- `regalos`: los productos **solo regalo**. Los productos a la venta también se pueden regalar (con sus formatos de `categorias`).
- `packs`: los activos. Cada caja dice su categoría y formato y **cuántas** lleva (`cantidad`); `variedades` son las que se pueden elegir para esa caja. Nada desactivado sale.
- **Cajas de producto fijo** (T-0022 · Tarea 51 🧪, §4.6): **`fija: true`** y **`producto_id`** el producto; `variedades` trae **solo ese** (la tablet no pregunta la variedad). Las «cualquiera»: `fija: false`, `producto_id: null`. Un pack con una caja fija cuyo producto no se puede vender en ese formato no sale.

**Las líneas de una venta** (`lineas`, para `precio_venta`, `vender` y la venta correcta de `pedir_anulacion`): de 1 a 100.
```
{ tipo: "caja",   producto_id, formato_id, cantidad, pendiente? }
{ tipo: "pack",   pack_id, cajas: [ { producto_id, formato_id, pendiente? } ] }    // una entrada por caja del pack
{ tipo: "regalo", producto_id, formato_id, cantidad, pendiente? }
```
- `cantidad`: de 1 a 20 (si no, `CANTIDAD_FUERA_DE_RANGO`). En un pack, tantas `cajas` como lleva (un pack con «High tech 4g × 2» lleva dos entradas de 4g; pueden ser la misma variedad o distintas).
- **Caja fija** (T-0022 · Tarea 51 🧪): va con su producto, en cualquier orden entre las del pack; con otra variedad, `DATOS_NO_VALIDOS` «En el pack «X» va «Forte»: esa caja no se cambia por otra variedad.» (con `linea`). Puede quedar pendiente.
- **`pendiente: true`** (una caja suelta, una caja de un pack o, desde la T-0045 🧪, un regalo): el cliente la paga hoy (el regalo, 0 €) pero se la lleva otro día. En una caja suelta y en un regalo, vale para toda la `cantidad`. Con alguna pendiente hace falta **`cliente`** (su nombre, 60 letras como mucho).
- Se puede vender **solo regalos** (total 0): sigue haciendo falta la forma de pago (efectivo o tarjeta).

**Precio de complemento** (regla del propietario): son «de complemento» las cajas sueltas cuyo formato (o producto) tiene precio de complemento (hoy, CBDX 2g: 13 €, complemento 10 €).
- Si en la venta hay **algún pack o alguna caja suelta sin precio de complemento**, todas las de complemento van a precio de complemento (invernadero 4g + 2g + 2g = 18 + 10 + 10).
- Si no, **las dos más caras van a precio normal** y el resto a complemento (2g = 13; 2g + 2g = 26; 2g × 3 = 36).
- Los regalos no cuentan. Una caja pendiente cuenta como las demás. En Glovo no se calcula.

**Descuento de empleado** (T-0037 🧪; propietario, 30/12/2026 y 01/01/2027): con `empleado: true`, el total de la venta (cajas sueltas y packs, con el precio de complemento ya aplicado) baja el porcentaje de la configuración (`descuento_empleado`, 30), redondeado a céntimos.
- Las líneas no cambian: cada una lleva su precio de siempre y el descuento va aparte. La suma de las líneas es `sin_descuento`.
- **`descuento_empleado`**, en `precio_venta`, en el objeto venta y en la venta correcta de una anulación pedida: `null` si es una venta normal, o `{ pct: 30, sin_descuento: 93, sin_descuento_texto: "93,00 €", descuento: 27.9, descuento_texto: "−27,90 €", texto: "Descuento de empleado (30 %): 93,00 € → 65,10 €" }`.
- La venta guarda el porcentaje aplicado: si luego cambia en la configuración, lo vendido no cambia.
- El stock, los regalos, las pendientes y las anulaciones, como en cualquier venta. Cuenta en la Z, en lo vendido, en la comparación del panel y después del cierre, con el total ya descontado.
- **Con Glovo no va:** `DATOS_NO_VALIDOS` «El descuento de empleado no va con Glovo.».

**`precio_venta(lineas, forma_pago, importe_glovo?, empleado?)`** (tablet) → el cálculo, **sin guardar nada**, para ir enseñando el total:
```
{ forma_pago, importe_glovo, cliente, total, descuento_empleado /* T-0037 */, hay_pendientes,
  lineas: [ { indice, tipo, producto_id, formato_id, pack_id, cantidad, pendiente, precio, precio_complemento,
              unidades_complemento, importe, texto, cajas?: [ { producto_id, formato_id, pendiente, texto, fija } ] } ] }
```
- `fija` en cada caja de un pack (T-0022 · Tarea 51 🧪): `true` si cubre una caja fija del pack (si el mismo producto va también en una «cualquiera» del mismo formato, la primera que llega es la fija).
- `texto` listo para enseñar: «3 × Amnesia (CBDX 2g) — 36,00 € (1 a precio de complemento)», «Pack invernadero — 50,00 €» (con el `texto` de cada caja), «Regalo: 1 × Lemon (CBDX 2g)». `importe` de un regalo: 0.
- **`forma_pago`**: `"efectivo"`, `"tarjeta"` (en pantalla «Tarjeta/Bizum») o `"glovo"`. **Glovo** necesita `importe_glovo` (mayor que 0): el total es ese importe y las líneas van sin precio (`importe: null`, `texto` sin euros). Con las otras dos, `importe_glovo` va vacío.
- Errores: `DATOS_NO_VALIDOS` (con `linea`: la posición, desde 1, de la línea que hay que corregir, cuando es de una línea) y `CANTIDAD_FUERA_DE_RANGO` (con `linea`). Mostrar el mensaje tal cual. Algunos: «Ese producto no está a la venta en ese formato.», «El pack «X» lleva 2 cajas: elige la variedad de cada una.», «En el pack «X», cada caja tiene que ser de su categoría y formato.», «Con Glovo, escribe el importe del pedido.».

**`vender(id_cliente, lineas, forma_pago, importe_glovo?, cliente?, empleado?)`** (tablet, botón «Cobrar») → `{ venta, resumen, ya_guardada }`
- Guarda la venta con la tienda, la fecha y la hora, quién está en turno, la forma de pago, el total y cada línea con **el precio aplicado** (normal o de complemento) y su importe: si luego cambia el catálogo, la venta guardada no cambia. Las cajas de un pack cuelgan de su línea a 0 €.
- **Stock de la tienda** (por producto y formato): las cajas vendidas o regaladas (también las de los packs) restan; **las pendientes no restan hasta que se entregan**. No bloquea nunca, aunque quede en negativo.
- **`id_cliente`** (uuid generado en la pantalla al pulsar «Cobrar»): repetir la misma llamada devuelve la misma venta con `ya_guardada: true`, sin repetirla.
- `venta`: el objeto de venta (abajo). `resumen`: los totales del día (abajo).
- **`aviso_efectivo`** (T-0036 🧪): `null` o lo que hay que hacer con la bolsa del efectivo (abajo, «Después del cierre de caja»). Repetir la misma llamada devuelve el mismo aviso.
- Errores: los de `precio_venta`, `DATOS_NO_VALIDOS` (falta `cliente` con cajas pendientes: «Hay cajas pendientes de entregar: escribe el nombre del cliente para apartarlas.»), `CAJA_CERRADA` (desde las 21:30), `SIN_PERSONA`, `SIN_JORNADA`, `NO_AUTORIZADO`.

**Objeto venta**
```
{ id, fecha, hora: "12:05", nombre /* quién vendió */, forma_pago, forma_pago_texto: "Tarjeta/Bizum", total, total_texto, cliente,
  descuento_empleado /* T-0037 */,
  estado: "valida" | "anulada" | "anulacion_pedida", motivo_anulacion, corrige_a, tras_cierre, aviso_efectivo /* T-0036 */,
  lineas: [ { id, tipo, texto, importe, pendiente, entrega, cajas: [ { id, texto, pendiente, entrega } ] | null } ] }
```
- `texto` de cada línea, listo para enseñar, con cómo va la caja si quedó pendiente: «… — pendiente de entregar a Ana», «… — entregada el 15/12» (y la variedad que se dio, si fue otra: «(Lemon)»), «… — pendiente anulada».
- `estado`: `anulacion_pedida` = la tienda ha pedido anularla y Administración aún no ha decidido. `corrige_a`: si es la venta correcta que guardó Administración al aprobar una anulación, la venta a la que corrige.

**Resumen del día** (`resumen`): `{ ventas, efectivo, tarjeta, z, glovo, ventas_glovo, solo_regalos, empleado }`. Las anuladas no cuentan.
- **`empleado`** (T-0037 🧪): `null` o `{ ventas: 2, total: 58.1, descuento: 24.9, texto: "2 ventas de empleado: 58,10 € (descuento, 24,90 €)" }`. Ya están dentro de la Z, del efectivo y de la tarjeta.
- **`ventas`**: el nº de ventas que se compara con la Z del TPV: **solo las de efectivo y tarjeta con total mayor que 0** (decisión del propietario, 14/12/2026). **`z`** = efectivo + tarjeta. **Glovo va aparte** (`glovo`, `ventas_glovo`), y las de solo regalos también (`solo_regalos`).

**`mis_ventas(fecha?)`** (tablet, «Mis ventas») → `{ fecha, es_hoy, ventas: [ venta ], resumen }`
- Las ventas de la tienda ese día (hoy si no se da), **la última primero**, incluidas las anuladas (con su estado). Con el resumen del día.
- **En las de hoy**, botón **«Anular»** (`anular_venta`). **En las de otros días**, **«Pedir anulación»** (`pedir_anulacion`). Ninguno si ya está anulada o con la anulación pedida.

**`anular_venta(venta_id, motivo)`** (tablet, solo ventas de hoy) → `mis_ventas()` de hoy
- `motivo`: **al menos 10 letras** (si no, `MOTIVO_OBLIGATORIO` «Explica por qué se anula (10 letras como mínimo).»), 200 caracteres como mucho.
- La venta no se borra: queda `anulada`, deja de contar en los totales, **vuelve al stock lo que restó** y sus cajas pendientes sin entregar quedan anuladas.
- Errores: `ESTADO_NO_VALIDO` («Esta venta ya está anulada.», «Esta venta es de otro día: pide la anulación a Administración.»), `NO_ENCONTRADO`, `SIN_PERSONA`.

**Después del cierre de caja** (T-0036 🧪, propietario, 30/12/2026 y 01/01/2027; todas las tiendas):
- **Hasta las 21:30** (ajuste `hora_fin_ventas`, el mismo para todas y todos los días) se vende y se anula aunque la caja ya esté cuadrada. El cierre de ese día se rehace solo con los totales de la app: Z, nº de ventas, efectivo, tarjeta y Glovo. Queda marcado para Administración (`actualizado`, §9.17).
- **`aviso_efectivo`**, en `vender`, en `anular_venta` y en el objeto venta: si la venta es en efectivo y se hizo después del cierre, «Mete también estos 26,00 € en la bolsa del efectivo.»; si se anuló después del cierre, «Saca estos 26,00 € de la bolsa del efectivo.». Si no, `null`. **En las franquicias, siempre `null`:** no se controla el efectivo (propietario, 01/01/2027). `tras_cierre` en la venta: se hizo o se anuló después del cierre.
- **Desde las 21:30**, `CAJA_CERRADA`: «La caja de hoy está cerrada desde las 21:30. Ya no se pueden hacer ventas.» Anular una venta de hoy, tampoco: «… Mañana puedes pedir la anulación a Administración.» Entregar pendientes sí se puede: no mueve dinero.
- **`caja`** en `tienda_hoy()` y en `mis_ventas()` (en esta, `null` si no es hoy): `{ hasta, cerrada, texto }`.
- El stock sigue las reglas de siempre (§9.28, «Ventas después del recuento»).
- Un cierre apuntado a mano (`coincide: null`) no se toca.

**`pedir_anulacion(id_cliente, venta_id, motivo, venta_correcta?)`** (tablet, ventas de días anteriores) → `mis_ventas(fecha de esa venta)`
- `motivo`, como en `anular_venta`. `venta_correcta` (opcional): `{ lineas, forma_pago, importe_glovo?, cliente?, empleado? }`, como en `vender`; se calcula al pedirlo y se guarda así. Si tiene un error, viene el del cálculo con **`en: "venta_correcta"`**.
- Una sola petición pendiente por venta. `id_cliente`: repetir la misma llamada no la duplica.
- Errores: `ESTADO_NO_VALIDO` («Esta venta es de hoy: anúlala desde «Mis ventas».», «Ya se ha pedido anular esta venta: la decide Administración.», ya anulada), `MOTIVO_OBLIGATORIO`, `DATOS_NO_VALIDOS`, `NO_ENCONTRADO`, `SIN_PERSONA`.

**`pendientes_entregar()`** (tablet, «Pendientes de entregar») → `{ pendientes: [ { pendiente_id, venta_id, fecha, hora, cliente, texto, cantidad, producto_id, formato_id, variedades: [ { producto_id, nombre } ], fija } ] }`
- Las cajas y los regalos (T-0045 🧪) pendientes de la tienda (de cualquier día), la más antigua primero. `variedades`: la pedida primero y las demás de su categoría a la venta en ese formato.
- **`fija: true`** (T-0022 · Tarea 51 🧪): es la caja fija de un pack; `variedades` trae solo su producto y **se entrega solo con ese** (decisión del propietario, 15/12/2026).

**`entregar_pendiente(pendiente_id, producto_id)`** (tablet, botón «Entregada») → `pendientes_entregar()`
- `producto_id`: la variedad que se da (puede ser otra, de la misma categoría y formato). **Resta del stock ese día** y guarda quién y cuándo; la venta guarda la pedida y la entregada.
- **La pedida se entrega siempre**, aunque después se haya desactivado o pasado a solo regalo: la caja ya está pagada. **Otra variedad, solo si está a la venta** en ese formato (respuesta del propietario, 15/12/2026, PR #60). Así son también las `variedades` de `pendientes_entregar()`.
- Errores: `ESTADO_NO_VALIDO` («Esta caja ya está entregada.», venta anulada), `DATOS_NO_VALIDOS` («Elige una variedad de la misma categoría y formato.»; en una caja fija, «Esta caja es de «Forte»: no se cambia por otra variedad.»), `NO_ENCONTRADO`, `SIN_PERSONA`.

**`solicitudes_ventas_pendientes()`** (panel, Administración) → `{ solicitudes: [ { id, tienda_id, tienda, pedida_en, pedida_por, motivo, venta, venta_correcta } ] }`
- `venta`: el objeto venta. `venta_correcta`: `null` o `{ forma_pago, forma_pago_texto, total, total_texto, cliente, descuento_empleado, lineas: [ { texto, cajas } ] }`. La más antigua primero.

**`decidir_anulacion(solicitud_id, aprobar, nota?)`** (panel, Administración) → `solicitudes_ventas_pendientes()`
- `aprobar: true`: la venta queda anulada y, si había venta correcta, se guarda **con la fecha, la hora y la persona de la original**. **El stock no se toca** (son días pasados). `aprobar: false`: la venta sigue como estaba. `nota`: opcional, 200 caracteres como mucho.
- Errores: `ESTADO_NO_VALIDO` («Esta petición ya está decidida.»), `DATOS_NO_VALIDOS`, `NO_ENCONTRADO`, `NO_AUTORIZADO`.

**Desde la Tarea 50 (§9.28):** con ventas en la tablet, el cierre de caja se cuadra con la Z (`cuadrar_caja`) y hay recuento de cajas. **Al anular una venta de hoy vuelve siempre al stock todo lo que restó**, también después del recuento (T-0033; antes, solo lo movido después de contar). El reparto y los envíos aún no suman al stock de la tienda (T-0022).

### 9.28 Recuento de cajas y cierre de caja con la app: `recuento_cajas` · `contar_cajas` · `terminar_recuento` · `cuadrar_caja` 🧪 (T-0021 · Tarea 50)
Solo en las tiendas con `ventas_tienda_activa` (`tienda_hoy().ventas_activas: true`; propias y franquicias). Con `false`, ninguna de estas funciones sirve (`NO_AUTORIZADO` «Las ventas en la tablet todavía no están activadas en esta tienda.»), no sale el recuento y el cierre de caja sigue con `cerrar_caja` (§9.14). Decisiones del propietario del 14/12/2026.

**Tarea «Recuento de cajas»** (`clave: "recuento_cajas"`, `tipo: "recuento_cajas"`, sin puntos): en el último turno del día, **30 minutos antes de cerrar** (lunes a sábado, si ese día abre). Se puede seguir vendiendo mientras se cuenta. Si no se hace, a la hora de siempre queda como no hecha (`no_hecha`) y **no pasa al día siguiente**; en las propias cuenta para las «Explica…» como las demás (§9.26). Trae:
```
recuento: { estado: "contar" | "recontar" | "contado" | "cerrado", a_recontar /* cuántas hay que volver a contar */ }
```

**`recuento_cajas(tarea_id)`** (tablet, al abrir la tarea) → el recuento, **sin cifras de la app**:
```
{ tarea_id, estado, vuelta: 1 | 2 | null, lineas /* cuántas */, contadas,
  categorias: [ { categoria, lineas: [ { producto_id, formato_id, producto, formato, texto: "Amnesia 2g",
                                         apartadas: 0, apartadas_texto: null } ] } ] }
```
- **Qué sale** (`estado: "contar"`, `vuelta: 1`): los productos **activos** («a la venta» o «solo regalo») con **stock distinto de 0** en esa tienda, también en negativo (un error al apuntar). Un producto con stock 0 no sale (salvo si le viene una caja de otra tienda, §9.23, T-0043); los desactivados, tampoco. Por categoría, en el orden del catálogo.
- **Apartadas** (T-0035 🧪, propietario, 30/12/2026): las cajas que esperan la recogida del almacén («Prepara 1 caja de … para recogida») no están en la estantería y **no se cuentan**: la app las suma sola antes de comparar. La línea lo dice en `texto` («Lemoncello 4 gr (+1 apartada para Rentería)»), en `apartadas` (1) y en `apartadas_texto` («+1 apartada para Rentería»; al almacén, «para el almacén»). El correo de las tiendas lo pone solo si hay diferencia: «contadas 0 + 1 apartada, la app decía 2 (faltan 1)».
- `estado: "recontar"` (`vuelta: 2`): solo las líneas que hay que volver a contar. `contado` o `cerrado`: sin líneas.

**`contar_cajas(id_cliente, tarea_id, conteo)`** (tablet) → lo mismo que `recuento_cajas`, con `ya_guardado`
- `conteo`: `[ { producto_id, formato_id, cajas } ]`, `cajas` entero de 0 a 9999, sin repetir líneas. Se cuenta **todo de una vez**.
- **Primera vuelta:** todas las líneas de `recuento_cajas` (puede llevar alguna más de un producto activo que no salía, por ejemplo cajas de algo que estaba a 0). Si falta alguna: `DATOS_NO_VALIDOS` «Faltan por contar: …» con **`faltan`** (las líneas, como en `categorias`). Las que coinciden con la app quedan fijadas; si alguna no coincide, vuelve `estado: "recontar"` con **solo esas**, sin decir la cifra.
- **Segunda vuelta:** solo esas líneas, todas (si no, `DATOS_NO_VALIDOS`). Lo que se cuenta ahora queda como bueno: **el stock de esa línea pasa a ser lo contado en ese momento** y la diferencia se guarda (va al correo). Las ventas de después siguen restando, salvo las que cubren cajas que faltaron (T-0033, abajo). Vuelve `estado: "contado"`.
- Repetir la llamada con el mismo `id_cliente` devuelve lo mismo sin guardar otra vez (`ya_guardado: true`).
- Errores: `TODAVIA_NO` (antes de su hora), `ESTADO_NO_VALIDO` («Ya está todo contado: pulsa «Está todo contado».», la tarea ya cerrada o pasada la hora), `DATOS_NO_VALIDOS`, `SIN_PERSONA`, `NO_ENCONTRADO`.

- **Una caja que viene de otra tienda** (T-0043 🧪): si se cuentan más de las que dice la app y hay una de camino, la app la da por recibida en ese momento, sin diferencia. Si no se cuentan de más, sigue de camino.

**`terminar_recuento(tarea_id)`** (tablet, botón **«Está todo contado»**, con una pregunta de confirmación) → `tienda_hoy()`
- Cierra el recuento y la tarea queda hecha. Si no hay nada que contar (`lineas: 0`), se puede pulsar directamente.
- Errores: `ESTADO_NO_VALIDO` («Primero cuenta todas las cajas.», «Vuelve a contar primero las que no coinciden.»), `TODAVIA_NO`, `SIN_PERSONA`, `NO_ENCONTRADO`.

**Cierre de caja con los totales de la app.** El punto del cierre de caja (en «Cierre del día» de las propias y en «Cierre de caja» de las franquicias) trae:
```
{ id, texto: "Cierre de caja: ¿coincide con la Z?", pide: "cuadrar_caja", …,
  caja: { totales: { ventas, efectivo, tarjeta, z, glovo, ventas_glovo, solo_regalos, empleado }, espera_recuento: true | false } }
```
- `totales`: los de la app (§9.27, «Resumen del día»): `ventas` = nº de ventas de efectivo y tarjeta con total mayor que 0; `z` = efectivo + tarjeta. `espera_recuento: true` → el recuento de hoy no está cerrado: enseñar «Haz primero el recuento de cajas.».
- Un toque (`marcar_punto`) da `FALTAN_DATOS` con `pide: "cuadrar_caja"`; `cerrar_caja` da `ESTADO_NO_VALIDO` con `pide: "cuadrar_caja"`.

**`cuadrar_caja(elemento_id, coincide, motivo?)`** (tablet) → `tienda_hoy()`
- `coincide: true` («Sí, coincide») o `false` («No coincide», con **`motivo` de 10 letras como mínimo**, 200 caracteres como mucho).
- Guarda en `cierres_caja` los totales de la app en ese momento (`z`, `ventas`, `efectivo`, `tarjeta`, `glovo`), `coincide` y `motivo`; la Z real del TPV no se apunta. El punto queda hecho con todo en `datos`. Se puede corregir (volver a llamar) mientras la tarea siga abierta.
- **El efectivo que espera «Recibe la bolsa» al día siguiente** (§9.11) es el efectivo de las ventas de la app, también las de después del cierre (T-0036 🧪).
- Errores: **`RECUENTO_PENDIENTE`** («Haz primero el recuento de cajas.», con `tarea_id` del recuento), `DATOS_NO_VALIDOS` («Di si el cierre de caja coincide con la Z.»), `MOTIVO_OBLIGATORIO`, `TODAVIA_NO`, `SIN_PERSONA`, `ESTADO_NO_VALIDO`, `NO_ENCONTRADO`.

**Recuento conjunto: Rentería y Donosti** (T-0026, propietario, 22/12/2026; solo cuando las dos tienen ventas en la tablet): un solo stock, GIPUZKOA.
- `recuento_cajas` y `contar_cajas` traen **`grupo: { nombre, tiendas, faltan }`**. Las líneas son las del stock de las dos (activos con stock distinto de 0 entre las dos); cada una cuenta lo de su tienda.
- **Sin segunda vuelta:** la primera vuelta deja `estado: "contado"`. Cuando ha contado la última, la app fija la suma (lo contado por cada una + lo vendido o recibido en su tienda desde que contó) y guarda la diferencia. Si una no cuenta ese día, no se fija nada.
- `terminar_recuento` y el cierre de caja, como siempre, cada una el suyo.

**Ventas después del recuento** (T-0033 🧪, propietario, 30/12/2026). Solo cuenta el recuento de ese día y de esa tienda (Rentería y Donosti, juntas):
- **Anular** devuelve siempre las cajas al stock. Si se mete la venta otra vez, resta otra vez: el stock queda en lo contado.
- **Una venta apuntada después** de contar un producto del que **faltaron cajas** cubre primero esa falta y no la resta otra vez; solo resta lo que pase. Cada caja que falta la cubre una sola venta. Si no faltó nada, resta normal. Los regalos de la venta cuentan igual.
- Una venta anulada y metida otra vez gasta primero las cajas que devolvió la anulación. Anular una venta que cubría devuelve lo que restó de verdad, y esa falta queda libre para la siguiente.
- No cubren ni cambian: la reposición apuntada después del recuento, las entregas de pendientes, las retiradas ni los atascados.

**Correo de las tiendas (21:45, `ESTADO_DEL_SISTEMA.md` E2-8):** un apartado más, «VENTAS EN LA TABLET · recuento de cajas y cierre de caja», solo si ese día abre alguna tienda con ventas activas: por tienda, el recuento («sin hacer», «sin diferencias (N líneas)» o las diferencias, línea a línea, con lo contado y lo que decía la app) y el cierre de caja («coincide con la Z», «NO coincide con la Z … : «motivo»» o «sin hacer»). Rentería y Donosti, con el recuento conjunto, van juntas: «Gipuzkoa (Donosti + Rentería):», el recuento sumado («contadas 5 (Donosti 1 + Rentería 4), la app decía 6 (faltan 1)», o «sin hacer en Donosti») y «- Donosti · Cierre de caja: …», «- Rentería · Cierre de caja: …».

**Administración** puede leer las tablas `recuentos_tienda` y `recuento_tienda_lineas`; `cierres_caja` lleva además `tarjeta`, `coincide` y `motivo` (null en los cierres apuntados a mano), y **`cierres_caja()` (§9.17) los trae** en cada cierre (respuesta del propietario a la duda 2 del PR #59). En las franquicias con ventas activas, `efectivo` y `glovo` ya no van vacíos: son los de la app.

**Lo que entra y sale del stock de la tienda** (T-0026, segunda parte; coordinador, 23/12/2026; solo con ventas en la tablet en esa tienda):
- **Pedidos de cliente que se dejan en la tienda** (T-0040 🧪, propietario, 30/12/2026): entran en su stock al apuntar la reposición o confirmar el envío, con lo demás; si se marca que falta el pedido, no entra. Hasta que el cliente lo recoge, se cuentan en el recuento. Al recogerlo, se vende como cualquier venta.
- **Entra:** lo recibido al apuntar la reposición de la bolsa del reparto o una reposición extra (`apuntar_reposicion`, §9.12) o al confirmar un envío (`confirmar_envio`, §9.21): lo enviado − lo que falta + lo que llega de más. No hay otro botón de entradas.
- **Sale:** las ventas y los regalos (§9.27), lo retirado (§9.29) y las cajas que el reparto se lleva a otra tienda («Avisa a…», al apuntar la reposición la tienda que las recibe).
- **Atascados** (§9.23; T-0035 y T-0043 🧪, propietario, 30 y 31/12/2026):
  - **Apartar no mueve el stock:** la caja sigue siendo de la tienda hasta que Eder cierra la recogida. Entonces resta, una sola vez.
  - **Al almacén:** suma en el almacén. **A otra tienda del reparto:** va de camino hasta que esa tienda la recibe («Ha llegado» o su recuento) y entonces suma en ella; antes sumaba al cerrar la recogida. **A una tienda por envío:** está en el almacén hasta que sale el envío y, desde ahí, de camino hasta que la tienda lo confirma.
  - **Si la tienda no la tenía en la app:** su stock queda en 0, nunca en negativo, con una corrección de recuento («La caja que se llevó el almacén no estaba contada»), y Administración recibe la incidencia `recogida_sin_stock`. El almacén la suma igual.

### 9.29 «Retirar producto»: `retirar_producto(id_cliente, producto_id, formato_id, cantidad, motivo, texto?)` 🧪 (T-0026)
Solo en las tiendas con `ventas_tienda_activa` (si no, `NO_AUTORIZADO`, como las ventas). Decisión del coordinador del 23/12/2026: solo por orden de Administración, por mal estado o devolución, u otros con el motivo escrito.
```
retirar_producto(id_cliente, producto_id, formato_id, cantidad /* 1 a 999 */, motivo /* "administracion" | "mal_estado" | "otros" */, texto?)
→ { retiradas: [ { id, producto_id, formato_id, texto: "Amnesia 2g", cantidad, motivo, motivo_texto, nombre, a_las: "12:00" } ], ya_guardada }
```
- Resta `cantidad` del stock de la tienda en ese momento (movimiento «retirada»). Quién: la persona en turno (como las ventas; si no hay, `SIN_PERSONA`).
- `texto`: obligatorio con `otros` (**10 letras como mínimo**, 200 como mucho); con los otros dos, opcional.
- El mismo `id_cliente` otra vez: devuelve lo mismo sin restar otra vez (`ya_guardada: true`).
- `retiradas`: lo retirado hoy en esa tienda, en orden.
- Errores: `DATOS_NO_VALIDOS` («Elige el producto y el formato de la lista.», «Cuántas cajas: de 1 a 999.», «Elige por qué: …»), `MOTIVO_OBLIGATORIO` («Escribe por qué lo retiras (10 letras como mínimo).»), `SIN_PERSONA`, `SIN_JORNADA`, `NO_AUTORIZADO`.
- **Administración** puede leer la tabla `retiradas_tienda` (centro, fecha, producto, formato, cantidad, motivo, texto, nombre, a qué hora).
