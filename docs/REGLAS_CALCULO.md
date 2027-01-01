# OSASUN OPERATIONS — Reglas de cálculo R1, R3 y R4 (especificación V1)

**Versión:** 1.22 · **Fecha:** 01/01/2027 · **Autor:** agente de base de datos · **Estado:** aprobada (PR #1). Construida en la Tarea 3: `supabase/functions/_compartido/r1.ts` y `r3.ts`, con sus pruebas (`*_test.ts`). Tarea 4: el envío pegado antes del recuento descuenta el reparto del día (§2.5, R1-22 a R1-24). Tarea 8: el desplegable «¿Quién sale?» manda sobre `SALE:` (§2.3, R1-25 a R1-27). Tarea 10: el reparto se prepara con una lista (§2.9, L-01 a L-09). Tarea 12: pedidos de cliente «coge / haz» al salir la tarea, cajas en camino (salida = bolsas listas) y Nacex hasta las 18:00 (§2.10 y §3.9, P-01 a P-08, C-01 a C-09, R3-21 a R3-23). Tarea 13: peticiones especiales, «Además: …» (§2.9 punto 5, R1-28, R1-29 y L-10). Tarea 14: almacén ahora, cajas en camino con hora y pedidos de tienda que activan el reparto (§2.10, A-01 a A-11, R1-30, R3-24 a R3-27). Tarea 15: el mini se llama MINI 10g (§3.3) y R4, productos con menos de 2 semanas (§4, `r4.ts`, R4-01 a R4-08). Tarea 16: producto sin granel en el reparto (§2.11, `sin_granel.ts`, R1e-01 a R1e-09). Tarea 17: envío sin granel (§2.11, E-01 a E-07). Tarea 29d: «Calcular» del reparto y del envío, solo con la hoja (R1c v1.58; §2.5, §2.10 y §2.11, A-03, A-05, C-06, E-05 y H-01 a H-02). Tarea 38 (T-0010): cajas de otra tienda, el aviso a la tienda de origen y la caja en la lista de la que recibe (§2.11, R1e-10 a R1e-13; prueba SQL 43). T-0017 · Tarea 45: sin granel, de otra tienda solo de las que tienen reparto ese día (§2.11, R1e-14 a R1e-19; prueba SQL 48). T-0024 · parte A: el stock del almacén en la app (movimientos, stock esperado, recuento de lo movido con segunda vuelta, merma y los datos del +35 % de la app), apagado con `stock_almacen_activo` en false (§7, S-01 a S-20; prueba SQL 57). T-0024 · parte B: con el ajuste en true, R1 («Calcular»), R3, R4, sin granel y los pedidos usan los datos de la app con los nombres del catálogo; la producción a mano y los nombres de la hoja con gramos (§7.6, AP-01 a AP-15 en `app_test.ts`; prueba SQL 58). Con false, todo igual. T-0026: Rentería y Donosti, un solo stock (GIPUZKOA): el envío recibido entra en el stock, va de camino hasta que se confirma y el recuento de las dos se suma (§7.8; prueba SQL 59). T-0026, segunda parte: lo recibido en el reparto, «Retirar producto» y los atascados mueven el stock de las tiendas; la bolsa va de camino hasta la reposición (§7.9; prueba SQL 60). T-0031: la producción para el stock pide solo las cajas que salen con el granel que hay (P-R3a; §3.4.1, R3-28 a R3-33) y se calcula sola cada vez que llega la tarea (§3.7; prueba SQL 64). T-0038: bajada grande en el recuento del almacén (§7.3, punto 6, S-21 a S-27; prueba SQL 76). T-0047: lo que vende y lo que tiene cada tienda, para preparar el reparto (§7.14; prueba SQL 77).

> Especificación exacta de las reglas que la V1 calcula con datos de Google Sheets: **R1** (texto del reparto), **R3** (stock del almacén +35 %) y **R4** (cobertura a 2 semanas).
> Lo aprobado en `ESTADO_DEL_SISTEMA.md` §5 se aplica **sin cambios**; donde hacía falta precisar, se indica la decisión y su fecha.
> Todo se calcula en el servidor, con pruebas automáticas. Los casos de este documento serán esas pruebas.

---

## 1. Datos de entrada (Google Sheets, solo lectura)

Documento `STOCK OSASUN-CLAUDE` (ID `1nPhB7U6FoJcYybChUcGOI3mz-yJAv8NkT3uINuQ6qao`):

| Dato | Dónde |
| --- | --- |
| **Catálogo** (producto y formato) | PRINCIPAL, columna A. Cada producto es un bloque: fila con el nombre y, debajo, una fila por formato (`4g`, `10g`, `2g`, `3g`, `20gr`, `CBD`, `CBDX`…), hasta la fila vacía. Los productos sin formato (FORTE, VAPER, 10% FS…) son una sola fila. |
| **Cajas en el almacén** | PRINCIPAL, columna R (`ALMACEN · FIN DIA`) de la fila de formato. |
| **Granel en el almacén** (gramos) | PRINCIPAL, columna R de la fila del nombre del producto. |
| **Total y necesidad semanal** (R4) | PRINCIPAL, columnas «LO QUE HAY EN TOTAL» (T) y «1 SEMANA NECESIDADES» (U) de la fila del nombre del producto. Se buscan por su encabezado. |
| **Cajas de cada tienda** (R1e) | PRINCIPAL: cada tienda tiene su nombre en la fila 1 y sus cajas en la columna de la izquierda («FIN DIA», o «TOTAL» en Durango y Portu), en la fila de cada formato (o en la del nombre si no tiene formato). |
| **Contador** (hechas − consumo semanal) | CONTEO DE CAJAS TOTAL, columna «CAJAS TOTALES HECHAS». |
| **Consumo semanal** (cajas) | CONTEO DE CAJAS TOTAL, columna «CONSUMO CAJAS SEMANAL». |
| **Categoría de cada producto** | ALMACEN, fila 1: EXTERIOR, INVERNADERO, INDOOR POPS, HIGH TECH, ACEITES Y CREMAS. |
| **Categorías que rotan** | CONTEO DE CAJAS TOTAL, filas «INVERNADERO TOTAL» e «INDOOR TOTAL». |
| **Envío a Gipuzkoa** | Se calcula con la pestaña GIPUZKOA (va entero a Rentería). |

Números: enteros, negativos y decimales con coma (`2,5`). Celda vacía o texto no numérico = **dato no válido** (nunca se convierte en 0 sin avisar).

## 2. R1 — Lectura del texto del reparto

### 2.1 Normalización (§5 R1: «ignora espacios y mayúsculas»)
`norm(x)` = mayúsculas y **sin ningún espacio**.
- `norm("V2 ")` = `V2`; `norm("v2 4 g")` = `V24G`; `norm("T BALLS / GELATO DRY")` = `TBALLS/GELATODRY`.
- Clave de catálogo = `norm(producto + formato)`. Si dos entradas dan la misma clave → `CATALOGO_AMBIGUO` (no se calcula; aviso a Administración).
- **No hay búsqueda aproximada ni tabla de equivalencias** (P-R1c rechazada: los nombres se limpian en PRINCIPAL, P2).

### 2.2 Clasificación de cada línea (la primera regla que encaja decide)

| # | Clase | Regla | Ejemplo |
| --- | --- | --- | --- |
| 1 | `vacia` | Solo espacios. Se ignora. | |
| 2 | `cabecera` | `REPARTO dd/mm`. Se guarda la fecha. | `REPARTO 27/10` |
| 3 | `sale` | Empieza por `SALE:` (con o sin espacios). | `SALE: ALMACÉN` |
| 4 | `producto` | `<número> x <nombre>` (`x` mayúscula o minúscula, con o sin espacios). | `10x V2 4g` |
| 5 | `tienda` | `norm(línea)` coincide con un alias de `centros_trabajo`. | `BILBAO`, `LAUDIO` |
| 6 | `no_reconocida` | Cualquier otra cosa. | `bilbao lleva lo de ayer` |

**Tiendas** (decisión del propietario, 26/10/2026): se escriben igual que en la hoja: BILBAO, ALGORTA, DONOSTI, BARAKALDO, RENTERIA, BASAURI, PORTU, GIPUZKOA; Durango como DURANGO o LAUDIO.

**Fecha** (P-R1b aprobada): si la fecha de `REPARTO dd/mm` no es hoy → `FECHA_NO_ES_HOY`; se calcula solo si el operario lo confirma.

### 2.3 Línea `SALE:`
| Valor (tras `norm`) | Resultado |
| --- | --- |
| `ALMACÉN` o `ALMACEN` (P-R1a aprobada) | Sale el operario. |
| `YO` | Sale Administración. |
| Falta la línea u otro valor | `FALTA_SALE`: la app pregunta «¿Quién sale hoy?». |
| Dos líneas `SALE:` distintas | `SALE_CONTRADICTORIA`. |

**Desplegable «¿Quién sale?» (v1.20):** si la pantalla manda `sale`, **manda sobre la línea `SALE:`**, que pasa a ser opcional. Si no coinciden (o hay dos `SALE:` distintas), no es un error: se acepta con lo del desplegable y queda anotado en el registro (`sale_distinto_del_texto`). Sin desplegable, todo sigue como en la tabla.

En el envío (`tipo = envio`) la línea `SALE:` no se usa.

### 2.4 Líneas de producto
- `cantidad`: entero ≥ 1. `0x` o negativo → `CANTIDAD_NO_VALIDA`.
- `norm(nombre)` debe coincidir con **exactamente una** clave del catálogo; si no → `PRODUCTO_DESCONOCIDO`.
- Debe haber una tienda antes; si no → `PRODUCTO_SIN_TIENDA`.
- La misma referencia repetida en la misma tienda se suma.

### 2.5 Cálculo (§5 R1, pasos 3 a 5)
Solo si **no hay ningún error**: con errores **no se calcula** hasta corregir el texto (decidido, D-R1c).
```
pedido(p, f)     = Σ cantidades de (p, f) en todas las tiendas del texto
en_almacen(p, f) = PRINCIPAL!R de la fila de formato
faltan(p, f)     = max(0, pedido − en_almacen)
```
- `en_almacen` vacío o negativo → **cuenta como 0, con aviso** en la línea (decidido, D-R1b).
- **«Calcular» del reparto y del envío: solo la hoja** (`ESTADO_DEL_SISTEMA.md` R1c v1.58, Tarea 29d; **sustituye** a lo que sigue): `en_almacen` es la cifra de la hoja leída al calcular, tal cual. Ni lo producido o salido desde el recuento ni lo apartado de otro reparto, envío o pedido: `apartado_reparto` es siempre 0 en `guardar_reparto`.
- *Antes de la Tarea 29d* — **Envío pegado antes del recuento de la mañana del mismo día** (decidido en el PR #3, `ESTADO_DEL_SISTEMA.md` v1.11): la hoja aún no refleja las cajas del reparto aceptado ese día, así que primero se apartan: `disponible = max(0, en_almacen − pedido en el reparto de hoy)` y `faltan = max(0, pedido − disponible)`. Se devuelve `apartado_reparto` por referencia. Desde la Tarea 14 se aparta lo que aún no ha salido (bolsas sin terminar); lo que ya ha salido se resta como salido del almacén ahora (§2.10). El reparto nunca descuenta.
- Lista de producción = referencias con `faltan > 0`; orden sugerido, el del catálogo. El operario elige el orden.
- Bolsas = una por tienda (o destino) con sus referencias y cantidades del texto.
- Duración prevista de la producción = cajas que faltan × 1 min; de las bolsas = tiendas × 3 min (§6.10).
- La app **no cambia ninguna cantidad** del reparto (§5).

### 2.6 Reparto corregido (decisión del propietario, 26/10/2026)
Si se pega una versión nueva el mismo día, **sustituye** a la anterior:
- Producción: se recalcula lo que falta **sin perder las cajas ya hechas** (las hechas de cada referencia se mantienen; si ahora faltan menos de las hechas, la referencia queda hecha).
- Bolsas: las de tiendas **sin cambios** se conservan tal cual; las de tiendas que **cambian** se vuelven a comprobar caja a caja (su recuento vuelve a 0). Las tiendas que desaparecen se quitan, y las nuevas se añaden.
- Queda registrado qué versión sustituyó a cuál.

### 2.7 Errores
| Código | Bloquea | Mensaje al operario |
| --- | --- | --- |
| `LINEA_NO_RECONOCIDA` | Sí | «Línea N: no entiendo "…". Corrígela o pregunta a Administración.» |
| `PRODUCTO_DESCONOCIDO` | Sí | «Línea N: "…" no está en el catálogo.» |
| `PRODUCTO_SIN_TIENDA` | Sí | «Línea N: falta la tienda antes de esta línea.» |
| `CANTIDAD_NO_VALIDA` | Sí | «Línea N: la cantidad debe ser 1 o más.» |
| `SALE_CONTRADICTORIA` | Sí | «Hay dos líneas SALE: distintas.» |
| `REPARTO_VACIO` | Sí | «No hay ninguna línea de producto.» |
| `FALTA_SALE` | Hasta responder | «¿Quién sale hoy?» |
| `FECHA_NO_ES_HOY` | Hasta confirmar | «Este reparto es del dd/mm. ¿Seguro que es el de hoy?» |
| `SHEETS_NO_DISPONIBLE` · `ESTRUCTURA_SHEETS_CAMBIADA` · `CATALOGO_AMBIGUO` | Sí | No se calcula nada (principio 8). |

Se devuelven **todos** los errores a la vez.

### 2.8 Casos de prueba de R1

Catálogo de prueba (extracto real de PRINCIPAL; «en almacén» inventado para la prueba):

| Producto (tal cual en Sheets) | Formato | En almacén |
| --- | --- | --- |
| `V2 ` (con espacio final) | 4g | 25 |
| `V2 ` | 10g | 10 |
| BZ1 | 4g | 7 |
| T BALLS / GELATO DRY | 2g | 0 |
| KRUSH | 20gr | 0 |
| FORTE | (sin formato) | 107 |

Destinos: BILBAO, ALGORTA, DURANGO (alias `DURANGO`, `LAUDIO`), GIPUZKOA. Hoy = 27/10.

| # | Entrada | Resultado esperado |
| --- | --- | --- |
| R1-01 | `REPARTO 27/10` · `SALE: ALMACÉN` · `BILBAO` · `20x V2 4g` · `5x BZ1 4g` · `ALGORTA` · `10x V2 4g` · `4x BZ1 4g` · `1x FORTE` | Aceptado. Sale el operario. Producción: V2 4g 30−25 → **5**; BZ1 4g 9−7 → **2**; FORTE no aparece. Bolsas: Bilbao (20 V2 4g, 5 BZ1 4g), Algorta (10 V2 4g, 4 BZ1 4g, 1 FORTE). |
| R1-02 | `bilbao` · `  3 X  t balls / gelato dry 2G ` · `1x v2 4 g` · `SALE: YO` | Aceptado. Sale Administración. T BALLS / GELATO DRY 2g faltan 3; V2 4g faltan 0. |
| R1-03 | `SALE: ALMACÉN` · `BILBAO` · `2x V2 5g` | `PRODUCTO_DESCONOCIDO` (línea 3). No se crea nada. |
| R1-04 | `SALE: ALMACÉN` · `BILBAO` · `2x V2 4g` · `lo de ayer también` | `LINEA_NO_RECONOCIDA` (línea 4). |
| R1-05 | `SALE: ALMACÉN` · `2x V2 4g` · `BILBAO` | `PRODUCTO_SIN_TIENDA` (línea 2). |
| R1-06 | `BILBAO` · `2x V2 4g` (sin `SALE:`) | `FALTA_SALE`. Repetido con `sale = administracion` → aceptado. |
| R1-07 | `SALE: ALMACÉN` · `DURANGO` · `2x V2 4g` · `LAUDIO` · `1x V2 4g` | Aceptado. Una sola bolsa para Durango con 3 V2 4g. |
| R1-08 | `SALE: ALMACÉN` · `BILBAO` · `0x V2 4g` | `CANTIDAD_NO_VALIDA`. |
| R1-09 | `SALE: ALMACÉN` · `BILBAO` · `2x V2 4g` · `3x V2 4g` | Aceptado. Bilbao V2 4g = 5. |
| R1-10 | El texto de R1-01 pegado dos veces | La segunda: `REPARTO_YA_PEGADO`, mismo resultado, nada duplicado. |
| R1-11 | Texto de R1-01 con Sheets sin respuesta | `SHEETS_NO_DISPONIBLE`. No se crea nada. |
| R1-12 | `SALE: ALMACÉN` · `SALE: YO` · `BILBAO` · `1x V2 4g` | `SALE_CONTRADICTORIA`. |
| R1-13 | `SALE: ALMACÉN` · `BILBAO` · `1x KRUSH 20gr` / `1x KRUSH 20g` | El primero, aceptado. El segundo, `PRODUCTO_DESCONOCIDO` (no hay equivalencias). |
| R1-14 | `SALE: ALMACÉN` · `BILBAO` · `2x V2 4g` · `1x XX 4g` · `hola` | Los dos errores a la vez (líneas 4 y 5). |
| R1-15 | `SALE: ALMACÉN` · (vacías) · `BILBAO` · (vacía) · `2x V2 4g` | Aceptado; las vacías se ignoran. |
| R1-16 | `SALE: ALMACÉN` | `REPARTO_VACIO`. |
| R1-17 | `SALE: almacen` · `BILBAO` · `1x V2 4g` | Aceptado: sale el operario (sin tilde). |
| R1-18 | `REPARTO 26/10` · `SALE: YO` · `BILBAO` · `1x V2 4g` | `FECHA_NO_ES_HOY`. Repetido con `confirmar_fecha` → aceptado. |
| R1-19 | `SALE: ALMACÉN` · `BILBAO` · `1x LORANAT` con almacén vacío en PRINCIPAL | Aceptado; LORANAT faltan 1, con aviso «dato de almacén vacío en PRINCIPAL». |
| R1-20 | Envío: `GIPUZKOA` · `4x V2 4g` | Aceptado como envío; una bolsa «Gipuzkoa (envío a Rentería)»; `SALE:` no se pide. |
| R1-21 | Reparto R1-01 aceptado, las 5 V2 4g hechas y bolsa de Algorta completa; se pega una versión con Bilbao 22x V2 4g | Sustituye al anterior. V2 4g: faltan 7, hechas 5 (se conservan; quedan 2). Bolsa de Algorta se conserva completa; la de Bilbao vuelve a 0 para comprobarla. |
| R1-22 | Envío antes del recuento: `GIPUZKOA` · `8x V2 4g` · `1x BZ1 4g`; hoy el reparto pidió V2 4g 20 y BZ1 4g 9; en la hoja V2 4g 25, BZ1 4g 7 | V2 4g: apartadas 20, disponible 5, faltan 3. BZ1 4g: disponible 0, falta 1. |
| R1-23 | Envío después del recuento: `GIPUZKOA` · `8x V2 4g` (hoja V2 4g 25) | No se descuenta: disponible 25, faltan 0. |
| R1-24 | Reparto `SALE: YO` · `BILBAO` · `8x V2 4g` aunque se le pase un apartado de 20 | El reparto nunca descuenta: apartado 0, faltan 0. |
| R1-25 | `SALE: ALMACÉN` · `BILBAO` · `1x V2 4g` con desplegable `administracion` | Aceptado. Sale Administración (manda el desplegable); el texto decía el operario y queda anotado. |
| R1-26 | `SALE: ALMACÉN` · `SALE: YO` · `BILBAO` · `1x V2 4g` con desplegable `operario` | Aceptado, sin `SALE_CONTRADICTORIA`. Sale el operario. |
| R1-27 | `BILBAO` · `1x V2 4g` sin desplegable; y `SALE: YO` · … sin desplegable | `FALTA_SALE`; y aceptado con Administración (manda el texto). |
| R1-28 | `BILBAO` · `2x V2 4g` · `Además: rollos de TPV; muestras` · `ALGORTA` · `ademas: cajas vacías` | Aceptado. Las líneas «Además:» son peticiones de su tienda (clase `peticion`): no cuentan para producción ni bolsas. |
| R1-29 | `Además: rollos` antes de ninguna tienda; `Además:` vacío | `LINEA_NO_RECONOCIDA` en las dos. |
| R1-30 | Reparto sin productos (`SALE: ALMACÉN` y nada más); y lo mismo llevando pedidos de cliente (Tarea 14) | `REPARTO_VACIO`; con pedidos, aceptado sin producción ni bolsas. |

### 2.9 Reparto con lista (Tarea 10, `ESTADO_DEL_SISTEMA.md` v1.21)
El texto ya no se pega: se elige cada referencia de una lista (`lista.ts`). R1 no cambia; la lista se convierte en el texto de siempre y se calcula con R1.
1. **Catálogo:** una referencia por producto y formato de PRINCIPAL (y los productos sin formato), en el orden de la hoja. Clave estable `producto|formato`. Categoría: el grupo de la pestaña ALMACEN; si no está, «Otros».
2. **Validación** contra la hoja leída al guardar: referencia que ya no está → `REFERENCIA_NO_EXISTE` (dice cuáles); tienda que no vale para el tipo (reparto: BILBAO, ALGORTA, BARAKALDO, BASAURI, PORTU; envío: GIPUZKOA, DURANGO; Donosti y Rentería son solo de consulta), cantidad no entera o negativa, o lista vacía → `DATOS_NO_VALIDOS`. Cantidad 0 se ignora; la misma referencia en la misma tienda se suma.
3. **Texto:** `REPARTO dd/mm` (o `ENVÍO dd/mm`), `SALE: ALMACÉN|YO` (solo reparto), y por tienda una línea en blanco, su código y `Nx PRODUCTO FORMATO` con los nombres exactos de la hoja. Tiendas en el orden de las hojas de tienda de STOCK OSASUN (configuración `destinos_reparto`); productos en el orden de la hoja. Se copia tal cual con un botón: no se abrevia.
4. **Cálculo:** R1 sobre ese texto, con la fecha de hoy y el desplegable «¿Quién sale?» (§2.3). Mismo cálculo (§2.5), misma sustitución (§2.6) y mismo apartado del envío antes del recuento.
5. **Peticiones especiales** (Tarea 13, `ESTADO_DEL_SISTEMA.md` v1.26, R1d): texto libre por tienda (rollos de TPV, muestras, cajas vacías…), una por línea, 120 letras como máximo; las vacías se ignoran y la misma en la misma tienda (sin contar mayúsculas) cuenta una vez. En el texto, tras los productos de su tienda, una línea `Además: …` con todas, separadas por «; ». R1 la reconoce y la ignora: **no cuentan como stock ni van a producción**. Van a la bolsa de su tienda, una a una para tocarlas.

| # | Entrada | Resultado esperado |
| --- | --- | --- |
| L-01 | Catálogo del extracto de PRINCIPAL | Una referencia por producto y formato, en el orden de la hoja, con su categoría. |
| L-02 | Producto que no está en ALMACEN | Categoría «Otros». |
| L-03 | Línea con `GELATO 4g` (no está en la hoja) | `REFERENCIA_NO_EXISTE` con `GELATO 4g`. |
| L-04 | Tienda de otro tipo, cantidad −1 o lista vacía | `DATOS_NO_VALIDOS`. |
| L-05 | Contadores a 0, la misma referencia dos veces, tiendas desordenadas | Los 0 no cuentan, las repetidas se suman y queda ordenado por tienda y por la hoja. |
| L-06 | Reparto del 03/11 con `sale = operario`: Bilbao 6 MINI 10g y 3 20% FS (sin formato), Portu 2 BZ1 4g; y envío de 4 V2 4g | `REPARTO 03/11` · `SALE: ALMACÉN` · (vacía) · `BILBAO` · `6x MINI 10g` · `3x 20% FS` · (vacía) · `PORTU` · `2x BZ1 4g`; y `ENVÍO 03/11` · (vacía) · `GIPUZKOA` · `4x V2 4g`. |
| L-07 | El reparto real del 28/10 (el que dio 36 de 52 `PRODUCTO_DESCONOCIDO` al pegarlo), rehecho con la lista y la hoja de ese día | Se reconoce entero. Faltan solo INDOOR PR RELAX 4g (2), INDOOR PR AFRU 4g (4), ROYAL BERRY 4g (3) y CBD DRY 4g (5); 20 referencias en producción; bolsas Bilbao 6 referencias / 21 cajas, Algorta 7 / 21, Barakaldo 6 / 16, Basauri 13 / 61, Portugalete 6 / 15. |
| L-08 | Envío `GIPUZKOA 8x V2 4g` antes del recuento; hoy el reparto pidió 25 V2 4g | Se apartan las 25: faltan 3 (como R1-22). |
| L-09 | Envío a Durango y Gipuzkoa (`guardar_reparto`) | `ENVÍO dd/mm` · `GIPUZKOA` … · `DURANGO` …, en ese orden; Donosti, Rentería, Gipuzkoa o Durango en el reparto → `DATOS_NO_VALIDOS`. |
| L-10 | Peticiones: Portu «Rollos de TPV»; Bilbao « muestras de V2 », «   » y «MUESTRAS DE V2»; Bilbao con 6 MINI 10g | `BILBAO` · `6x MINI 10g` · `Además: muestras de V2` · `PORTU` · `Además: Rollos de TPV` (Portu solo con peticiones). Más de 120 letras o tienda que no vale → `DATOS_NO_VALIDOS`. La producción y las bolsas son las mismas que sin peticiones. |

### 2.10 Pedidos de cliente, almacén ahora y cajas en camino (Tareas 12 y 14, `ESTADO_DEL_SISTEMA.md` v1.27, R1b y R1c)
**Almacén ahora (R1c, rehecha en la Tarea 14).** La hoja solo cambia con los recuentos y con el «FIN DE DÍA» de cada tienda. Entre medias la app lleva su propia cuenta, **solo en sus cálculos y nunca en la hoja**. Hay una sola fuente: `motor.movimientos_almacen` y `motor.en_camino_en`, que usan todos (`servidor_preparar`, «coge / haz», `lista_stock`, `estado_actual`).
- **«Calcular» del reparto y del envío no usa el almacén ahora** (R1c v1.58, Tarea 29d): usa la cifra de la hoja tal cual (§2.5). El almacén ahora sigue para el «coge / haz» de los pedidos, la lista del +35 % y las cajas en camino.
- **Almacén ahora** = hoja del almacén + lo producido y marcado desde el último recuento − lo que ha salido desde ese recuento.
  - **Producido:** referencias de producción terminadas (del reparto, del envío, de los pedidos y de la lista del +35 %). De un pedido, solo lo que había que hacer («haz»).
  - **Salido:** las bolsas listas (reparto y pedidos de tienda), el envío preparado y los pedidos de Nacex preparados.
- **Cada recuento** (12:45; 17:55 o 18:15) pone el almacén al día: la hoja leída después ya lo recoge, y lo producido y lo salido vuelven a contar desde él. Cada cálculo usa la última lectura de la hoja y cuenta desde el recuento que esa lectura ya recoge.
- **Cajas de todas partes** (lista del +35 %, §3.9) = almacén ahora + lo que dicen las tiendas en la hoja + **lo que va en camino** a cada tienda:
  - el reparto en coche (y los pedidos para recoger en tienda), desde las bolsas listas **hasta las 23:30** de ese día;
  - el envío a Gipuzkoa o Durango, desde que está preparado **hasta las 11:59 del día siguiente**, todos los días.
  - El recuento no las borra. Las horas están en `configuracion` (`en_camino_reparto_hasta`, `en_camino_envio_hasta`).
  - El envío en camino cuenta **solo para su tienda, nunca para el almacén** (decisión del propietario, 28/10/2026).
- **Pedidos de cliente por Nacex:** salen del stock. Se restan del almacén y no se suman a ninguna tienda.
- **Antes del recuento no se cuenta dos veces:** lo que ha salido sigue en la hoja del almacén hasta el recuento, pero se resta como salido; a la vez se suma en camino a su tienda.
- **Lo comprometido** (`motor.pendiente_salir`) es lo que aún no ha salido: el reparto hasta las bolsas listas, el envío hasta prepararlo y los pedidos. Se aparta para lo que va después: el envío aparta el reparto y los pedidos de tienda de hoy (§2.5); el pedido aparta lo oficial y los pedidos anteriores.
- Se usa en el reparto (también el primero del día: a las 8:30 da lo mismo que la hoja; decidido por el propietario, 28/10/2026), al modificarlo, en el envío, en el «coge / haz» y en la lista del +35 %. Al recalcular un reparto o un envío no se suma lo producido para él mismo, que ya cuenta como hecho en sus elementos.

**Coge / haz** (`motor.calcular_pedido`). Cada referencia de un pedido de cliente dice «Coge N del almacén» o «Haz N» (o las dos: «Coge 2 del almacén y haz 1»). **Se calcula al salir la tarea de prepararlo** (cuando le toca al operario; decidido por el propietario, 28/10/2026), no al guardar el pedido:
- `queda = máx(0, almacén ahora − lo que aún no ha salido y va antes que él)` (almacén vacío, negativo o con texto en PRINCIPAL: 0; con decimales, la parte entera, como en R1).
- `coge = mín(pedido, queda)`; `haz = pedido − coge`.
- **Primero lo oficial y después el pedido:** «antes» es el reparto y el envío de ese día y los pedidos (de tienda o de Nacex) que llegaron antes que él.
- La producción del reparto **no cambia**: solo lleva las cajas del reparto oficial. Lo que haya que hacer para el pedido está en su propia tarea («Haz N»).
- Si la tarea pasa al día siguiente (a mano o sin terminar), se vuelve a calcular al salir ese día.

**Un pedido para recoger en tienda activa el reparto** (decisión del propietario, 28/10/2026, Tarea 14):
- Entra en el reparto de hoy mientras **las bolsas no estén listas**. Si aún no hay reparto, mientras «Prepara el reparto» siga abierta. Si no, va al siguiente día de trabajo.
- Si el reparto de hoy ya está guardado, entra en él al momento, con su tarea y su bolsa aparte.
- Con un pedido esperando, «Prepara el reparto» **no se cierra sin reparto** (ni con motivo): hay que prepararlo, aunque sea **solo con el pedido**. Un reparto sin productos vale solo si lleva pedidos de cliente.
- En «Preparar reparto», los pedidos salen **marcados y fijos** en su tienda («Pedido de Ane a tienda de Bilbao»).

**Nacex: hasta cuándo entra un pedido** (decidido por el propietario, 28/10/2026): de lunes a jueves, **hasta las 18:00** (el viernes, hasta las 10:45) y mientras la salida a Nacex no esté hecha; si no, al siguiente día de trabajo. Si por la producción no llega a salir ese día, el operario lo pasa al día siguiente (`aplazar_pedido_nacex`); si queda sin hacer, pasa solo. En los dos casos va como tarea de Nacex de ese día, con su lista y Nacex activado.

**Desfase aceptado** (decisión del propietario, 28/10/2026): si una tienda rellena su «FIN DE DÍA» antes de las 23:30, esas cajas cuentan dos veces hasta esa hora (en la tienda y en camino) y la lista del +35 % puede pedir un poco menos de lo justo. Lo mismo con el envío hasta las 11:59 del día siguiente. En la etapa 2, la tienda confirmará «bolsa recibida» (E2-2).

| # | Entrada | Resultado esperado |
| --- | --- | --- |
| A-01 | 12:45: almacén 5 y tienda 3 en la hoja, más 3 del reparto en camino | Cajas de todas partes: **11**. |
| A-02 | 17:55: almacén 8 y Gipuzkoa 4 en la hoja, más 4 en la caja de Nacex | **16**. |
| A-03 | El hueco: a las 09:30 se hacen 6 BZ1 4g (con 4 en la hoja); a las 11:00 se modifica el reparto pidiendo 5 más | Desde la Tarea 29d, con la hoja: en el almacén 4, **falta 1** (antes, almacén ahora 10 y ninguna). |
| A-04 | Antes del recuento: la hoja aún cuenta 3 cajas que ya salieron con las bolsas (almacén 8 y tienda 3 en la hoja) | 8 + 3 − 3 salidas + 3 en camino = **11** (no 14). |
| A-05 | Lo producido para el propio reparto | No cambia la cifra de la hoja; lo hecho se conserva en sus elementos al volver a calcular. |
| A-06 | Cada recuento (mañana y tarde) | Pone a cero lo producido y lo salido; lo que va en camino sigue. |
| A-07 | Reparto con bolsas listas a las 10:45 | En camino a su tienda hasta las 23:30 (a las 23:31, ya no). |
| A-08 | Envío del miércoles preparado a las 16:30 | En camino a Gipuzkoa hasta el jueves a las 11:59 (a las 12:00, ya no). |
| A-09 | Pedido de Nacex de 2 (coge 1, haz 1) preparado | Salido 2, producido 1; no va en camino a ninguna tienda. |
| A-10 | Pedido de tienda con el reparto guardado y las bolsas sin terminar; con las bolsas listas | Entra en el de hoy; al siguiente día de trabajo. |
| A-11 | Pedido de tienda sin reparto y «Prepara el reparto» abierta | Para hoy; «Prepara el reparto» no se cierra sin reparto; reparto solo con el pedido. |
| P-01 | Martes: hoja V2 4g 30, reparto 20; al terminar la producción sale el pedido de tienda (3 V2 4g) | «Coge 3 del almacén» (quedan 10). |
| P-02 | El mismo martes, 13:00: pedido de Nacex (4 V2 4g); con la hoja de las 08:30 (30) han salido 29 con las bolsas (reparto 24 y pedidos de tienda 3 + 2) | Queda 1: «Coge 1 del almacén y haz 3». |
| P-03 | Almacén vacío, negativo, con texto o referencia que ya no está; decimales | «Haz N»; con «2,5», 2 cajas. |
| P-04 | Con la hoja del recuento de las 12:50 (hecho antes de las bolsas: aún las contaba, 30): sale Nacex de Miren (4) y después el de Koldo (1, llegó después) | Miren: «Coge 1 del almacén y haz 3». Koldo: «Haz 1». |
| P-05 | Frases | «Coge 2 del almacén», «Haz 3», «Coge 1 del almacén y haz 1». |
| P-06 | Al guardar el pedido | `motivo` aún `null`: se calcula al salir la tarea. |
| P-07 | Nacex el martes a las 18:05; el viernes a las 11:00 | Al miércoles; al lunes. Con Nacex activado ese día. |
| P-08 | Pasar a mañana el pedido de Nacex de Koldo («Producción tarde»); Miren queda sin hacer | Los dos, en la tarde del miércoles con su lista y Nacex activado; la tarea del martes, «Pasa al 25/11: …». |
| C-01 | Antes de las bolsas: reparto 24 V2 4g, pedidos de tienda 3 y 2, dos pedidos de Nacex (4 y 1) | Comprometido: todo; en camino: nada. |
| C-02 | Recuento hecho pero bolsas sin terminar | El reparto y los pedidos de tienda siguen comprometidos. |
| C-03 | Bolsas listas | Reparto y pedidos de tienda: salidos y en camino a su tienda (Bilbao 27, Portugalete 2). Nacex sigue en el almacén. |
| C-04 | Al día siguiente | El reparto de ayer ya no va en camino. |
| C-05 | Viernes: envío 6 y pedido de Nacex 2 preparados | En camino: Gipuzkoa 6. El pedido de Nacex, no (sale del stock). |
| C-06 | Envío con reparto 20 y pedido de tienda 6 sin salir (V2 4g 30 en la hoja) | Desde la Tarea 29d, no se aparta nada: 30 (antes, apartadas 26 y quedaban 4). Con las bolsas ya listas (25 salidas), tampoco se restan: 30. |
| H-01 | 29d · El 04/11: la hoja dice 0; se produjeron 2 el día anterior sin recuento marcado; se piden 2 | En el almacén 0: **hay que producir 2** (antes, la cuenta propia daba 2 y ninguna). |
| H-02 | Lo mismo sin granel | Reparto: a la producción como sin granel (quitar o coger de otra tienda, R1e). Envío: `SIN_GRANEL`. |

A-01, A-02 y A-04 son R3-24 a R3-26; A-03, A-05, H-01 y H-02, en `reparto_lista_test.ts`; A-06 a A-11 y C-01 a C-05, en `supabase/tests/19_almacen_ahora.sql` y `17_pedidos_cliente.sql`; P-01 a P-08, en la 17; C-06, en `reparto_lista_test.ts`.

### 2.11 Producto sin granel en el reparto (Tarea 16, `ESTADO_DEL_SISTEMA.md` v1.30, R1e)

Quien prepara el reparto no mira el almacén: **de dónde sale cada cosa lo decide el almacén, en la producción.**

**Detectarlo** (`_compartido/sin_granel.ts`, al guardar el reparto; el envío no):
- Una referencia de la producción del reparto que hay que hacer (`faltan > 0`) y cuyo producto tiene **granel ≤ 0** en PRINCIPAL (el mismo criterio que «sin granel no se produce» de R3, variedad por variedad) lleva `sin_granel: true`. Un granel vacío o no numérico no se marca (R3 ya lo avisa).
- `para`: las tiendas del reparto que la reciben, con lo que pide cada una y lo que le falta. Lo que hay en el almacén se lo llevan las primeras tiendas del reparto, en su orden.
- `tiendas_con_stock`: las demás tiendas **con bolsa en el reparto de ese día** que tienen cajas de esa referencia según sus columnas de PRINCIPAL (solo las que tienen alguna), sin contar las que la reciben. Tener bolsa es ser parada de la ruta: llevar productos, una petición especial o un pedido de cliente para recoger en la tienda. Una tienda de la ruta que ese día no tiene reparto no sale, aunque tenga cajas. Si ninguna tienda con reparto lo tiene, la lista va vacía y solo cabe quitarlo (decisión del propietario, 24/11/2026, T-0017 · Tarea 45: el 24/11 se eligió Basauri, que ese día no tenía reparto, y hubo un viaje que no hacía falta; antes salían todas las tiendas de la configuración de la ruta). Se usa lo que ya se lee al calcular.

**Decidir** (`resolver_sin_granel`, el operario, una decisión por tienda de `para`): `quitar` u `otra_tienda` (con la tienda de origen) y la cantidad (de 1 a lo que pide esa tienda). Entre todas suman lo que falta. La tienda de origen tiene que tener bolsa en el reparto de hoy; si no, `DATOS_NO_VALIDOS` con «[Tienda] no tiene reparto hoy: elige una tienda que esté en el reparto de hoy.» (Tarea 45). Una tienda con bolsa pero sin cajas según la hoja se acepta: la lista solo enseña las que tienen cajas, y el servidor no bloquea las demás porque la hoja puede no estar al día (propietario, 24/11/2026, en la revisión del PR #52). Las decisiones se guardan en la referencia y **todo lo demás sale de ellas** (una sola fuente):
- la referencia queda hecha sin producir;
- **quitar:** la bolsa de esa tienda lleva menos y la línea del reparto baja (o desaparece);
- **otra tienda:** esas cajas no se producen ni van en la bolsa del almacén. En la bolsa de la tienda que recibe, «Avisa a [origen] para que prepare N [producto formato] para su retirada» (se marca como una petición; hasta la Tarea 38, «Llama a…»).
  - **Al marcarla** (Tarea 38, propietario, 11/11/2026), la tienda de origen recibe un aviso del almacén para hoy: «Prepara N [producto formato] para [destino]: lo recoge hoy el reparto». Es uno por línea: marcarla otra vez no crea otro. Si la tienda de origen todavía no ha entrado con su cuenta, o ese día no abre, no se crea. Si el operario desmarca la línea, o se modifica la decisión o el reparto después de marcarla, el aviso ya creado se queda como está; si la línea se rehace (por ejemplo, otra cantidad) y se vuelve a marcar, sale otro aviso (propietario, 11/11/2026: se deja así, es un caso puntual; si da problemas, se revisará).
  - **Desde que está marcada**, la tienda que recibe ve esas cajas en la lista de su bolsa: se suman a la línea de su producto, con `de: [{ origen, cantidad }]` (sin nada del almacén de ese producto, una línea solo con eso). En «Falta algo», la incidencia dice de dónde venía cada caja («traía 3: 2 del almacén y 1 de Algorta»). La parada «Recoge N [producto formato] en [origen] y déjalas en [destino]» sale a quien hace la ruta;
- **texto para WhatsApp:** lo quitado ya no sale; lo de otra tienda, en una línea propia: «2x BZ1 4g (de Algorta)». Si a la tienda le queda algo del almacén, va en otra línea («1x BZ1 4g»). Una tienda sin nada se quita;
- **cuentas (R1c):** lo quitado o de otra tienda no está pendiente de salir del almacén ni sale de él. Lo de otra tienda va en camino desde «bolsas listas» hasta las 23:30, como el reparto: −N en la que da y +N en la que recibe (en total, igual).

**Modificar el reparto:**
- lo de otra tienda se conserva mientras la tienda lo siga pidiendo (como mucho, lo que pide ahora) **y la tienda de origen siga con bolsa en el reparto** (Tarea 45);
- lo quitado no se conserva como decisión, porque ya está en la línea: «Modificar reparto» la abre con la cantidad nueva. Si se vuelve a subir y sigue sin granel, sale otra vez sin resolver, con la lista calculada de nuevo;
- la lista de tiendas se vuelve a calcular: una tienda que entra en el reparto sale desde ese momento (si tiene el producto); una que se queda sin bolsa deja de salir y, si era el origen de una decisión, esa decisión se va (Tarea 45);
- si lo decidido ya no cubre lo que falta, la referencia vuelve a salir sin resolver (y la parada y el aviso de llamada se quitan hasta decidir otra vez). El aviso a la tienda de origen que ya se hubiera creado al marcar la línea se queda (T-0010);
- caso raro: si en la misma modificación una tienda de origen se queda sin nada y a la vez le entra un pedido de cliente nuevo, su decisión se va (el pedido nuevo aún no está en el reparto al guardarlo) y la referencia vuelve a salir para decidir. Se deja así (propietario, 24/11/2026, en la revisión del PR #52).

| # | Datos | Resultado |
| --- | --- | --- |
| R1e-01 | BZ1 4g sin granel; Bilbao pide 3 y Portu 2; 1 en el almacén; Algorta 4, Barakaldo 0, Basauri −2 en PRINCIPAL | `sin_granel`; `para`: Bilbao 2 (de 3), Portu 2; `tiendas_con_stock`: Algorta 4 |
| R1e-02 | V2 con granel | No se marca: se hace como siempre |
| R1e-03 | BZ1 sin granel, pero lo hay en el almacén | No se marca (no hay que hacer nada) |
| R1e-04 | Granel vacío | No se marca |
| R1e-05 | Producto sin formato (FORTE) | Las cajas de las tiendas, de la fila del nombre |
| R1e-06 | BZ1: Bilbao 3, Portu 2, nada en el almacén. Bilbao quitar 3; Portu, 2 de Algorta | Referencia hecha sin producir; bolsa de Bilbao sin BZ1; la de Portu, sin cajas de BZ1 y con «Avisa a Algorta para que prepare 2 BZ1 4g para su retirada» (antes de la Tarea 38, «Llama a…»); parada «Recoge 2 BZ1 4g en Algorta y déjalas en Portugalete» |
| R1e-07 | Después, se modifica: Bilbao ya sin BZ1 y Portu pide 3 | Lo de Algorta (2) no cubre 3 → vuelve a salir sin resolver. Si Portu vuelve a 2, la decisión vale otra vez |
| R1e-08 | WhatsApp de R1e-06 | «BILBAO / 2x V2 4g» (sin BZ1) y «PORTU / 2x BZ1 4g (de Algorta)» |
| R1e-09 | Bolsas listas a las 10:45 | En camino a las 12:00: Bilbao +2 V2, Portu +2 BZ1, Algorta −2 BZ1; a las 23:45, nada. BZ1 no sale del almacén |
| R1e-10 | El caso del 09/11: Basauri pide 3 CBD DRY 4g; 2 en el almacén, sin granel; 1 de Algorta | Bolsa de Basauri: 2 CBD DRY 4g y «Avisa a Algorta para que prepare 1 CBD DRY 4g para su retirada». Sin marcarla: ni aviso ni caja en la lista |
| R1e-11 | El operario la marca | Algorta: «Prepara 1 CBD DRY 4g para Basauri: lo recoge hoy el reparto». Lista de Basauri: CBD DRY 4g 3, `de` Algorta 1. Marcarla otra vez: el mismo aviso |
| R1e-12 | Portu solo recibe 1 BZ1 4g de Algorta | Su «Recibe la bolsa», con una línea BZ1 4g 1 (`de` Algorta 1) |
| R1e-13 | «Falta algo» de 1 CBD DRY 4g en Basauri | «Falta en la bolsa del reparto del …: 1x CBD DRY 4g (traía 3: 2 del almacén y 1 de Algorta)» |
| R1e-14 | El caso del 24/11: reparto en Algorta, Barakaldo, Bilbao y Portugalete (en Basauri no); Bilbao pide 1 ANKA 4g sin granel; Algorta, Barakaldo, Basauri y Portugalete tienen 1 | `tiendas_con_stock`: Algorta, Barakaldo y Portugalete. Basauri como origen: `DATOS_NO_VALIDOS`, «Basauri no tiene reparto hoy: elige una tienda que esté en el reparto de hoy.». Con Basauri en el reparto (aunque solo lleve una petición especial o un pedido de cliente), sí sale |
| R1e-15 | Ninguna tienda con reparto tiene el producto (solo Basauri, sin reparto) | `tiendas_con_stock` vacío; «quitar» funciona |
| R1e-16 | Se modifica y Basauri entra en el reparto | Sale en la lista y se puede elegir |
| R1e-17 | Se modifica y Basauri, que era el origen, se queda sin bolsa | La decisión se va: la referencia vuelve sin resolver, sin su parada ni su «Avisa a Basauri…»; la bolsa de Bilbao vuelve a llevarla. El aviso que ya tenía Basauri se queda. Una decisión con un origen que sigue en el reparto, se queda |
| R1e-18 | Lo quitado se vuelve a pedir y sigue sin granel | Sale otra vez sin resolver, con la lista nueva |
| R1e-19 | El origen solo tiene una petición especial o un pedido de cliente, y se vuelve a calcular el reparto | La decisión se queda (también mientras se guarda la versión nueva, que aún no tiene sus peticiones ni sus pedidos) |

**En el envío** (Tarea 17, `ESTADO_DEL_SISTEMA.md` v1.31): no hay ruta que pase por otra tienda, así que se comprueba **al calcular**, no en la producción. Con la misma cuenta que decide lo que falta (desde la Tarea 29d, la cifra de la hoja tal cual), si una referencia hay que hacerla y su producto tiene granel ≤ 0, **no se guarda nada** y el error `SIN_GRANEL` dice, por destino, lo pedido y lo que hay (lo máximo que se puede mandar). Las cajas se las llevan los primeros destinos, en su orden (`sinGranelEnvio`, `sin_granel.ts`). La pantalla ofrece «Dejarlo en N» o «Quitarlo» y vuelve a calcular.

| # | Datos | Resultado |
| --- | --- | --- |
| E-01 | Envío: 5 BZ1 4g a Gipuzkoa; 0 en el almacén, con granel | Se guarda como siempre (hacer 5) |
| E-02 | Lo mismo, sin granel | `SIN_GRANEL`: «BZ1 4g: pides 5, en el almacén no hay cajas y no hay granel para hacerlas.» (`hay` 0). No se guarda nada |
| E-03 | 3 en el almacén, sin granel | «BZ1 4g: pides 5, en el almacén hay 3 cajas y no hay granel para hacer las otras 2.» (`hay` 3) |
| E-04 | Gipuzkoa 4 y Durango 3; 5 en el almacén, sin granel | Gipuzkoa se lleva 4; Durango: «pides 3, en el almacén hay 1 caja y no hay granel para hacer las otras 2.» |
| E-05 | Viernes: 6 en el almacén, 4 para el reparto de hoy sin salir; el envío pide 3, sin granel | Desde la Tarea 29d no se aparta lo del reparto: hay 6 y se guarda (antes, «pides 3, en el almacén hay 2 cajas…»). |
| E-06 | Tras `SIN_GRANEL`, el mismo `id_cliente` con «Dejarlo en 3» | Se guarda normal |
| E-07 | El reparto (no el envío) sin granel | Sin cambios: va a la producción (R1e-06) |

**Lo máximo que se puede llevar** (T-0039; propietario, 31/12/2026), en el envío y en la reposición extra, con el stock de la app (`limiteAlmacen`, `sin_granel.ts`). Con la hoja, sigue lo de arriba. No pasan por otra tienda, así que solo cuentan el almacén y el granel:
1. **Hechas y libres** (por formato) = almacén − comprometido, nunca menos de 0. Comprometido: lo del reparto, el envío, las reposiciones extra y los pedidos de cliente que aún no ha salido. Al corregir un envío, el suyo de antes no cuenta (y si ya estaba preparado, sus cajas vuelven).
2. **Granel libre** (por producto) = granel − los gramos de las cajas comprometidas que aún no están hechas.
3. **Por hacer** = las cajas que faltan y salen de ese granel. Si no llega para todos los formatos, se reparte como en la producción para el stock (§3.4.1).
4. **Máximo** = hechas y libres + por hacer. Lo que se vende por unidad no se hace: el máximo son las que hay.
5. Si se pide más, no se guarda nada: `SIN_GRANEL`, con el máximo en `hay`. Con dos destinos, las cajas se las llevan los primeros.

| Caso (`reparto_lista_test.ts`) | Datos | Resultado |
| --- | --- | --- |
| Poco granel | 10 de 4 gr; 3 hechas y 12 g | Máximo 6: 3 hechas y 3 por hacer |
| Dos formatos | 5 de 4 gr y 2 de 10 gr; 0 hechas y 20 g | Máximo 2 de 4 gr y 1 de 10 gr |
| Comprometido | 9 de 4 gr; 5 hechas y 40 g; el reparto lleva 7 | Máximo 8: el reparto se lleva las 5 y 8 g |
| Por unidad | 5 Trankinat; hay 2 | Máximo 2 |
| Envío a dos destinos | Gipuzkoa 4 y Durango 4; 3 hechas y 12 g | Gipuzkoa 4; Durango, máximo 2 |
| Corregir un envío | El mismo de 6, sin preparar o ya preparado | Se guarda; no hay que hacer ninguna más |
| Reparto de la mañana | 10 de 4 gr; 3 hechas y 12 g | Igual que antes: se guarda, faltan 7 |

## 3. R3 — Stock del almacén (+50 %; antes, +35 %)

> **Desde el lunes 04/01/2027, el objetivo es el 50 % del consumo semanal** (propietario, 01/01/2027; T-0030). Es `stock_objetivo_pct` en la configuración del almacén. La cuenta es la misma: donde abajo pone 35, es el porcentaje configurado. Los ejemplos con 35 se dejan como estaban.

### 3.1 Fórmula (§5 R3, sin cambios)
```
contador  = «CAJAS TOTALES HECHAS»      (0 = una semana cubierta)
consumo   = «CONSUMO CAJAS SEMANAL»
objetivo  = 0,35 × consumo
cajas     = objetivo − contador         → solo si sale positivo
```

### 3.2 Redondeo: **hacia arriba** (D1, decidido 26/10/2026)
```
cajas = ⌈ (35 × consumo − 100 × contador) / 100 ⌉   si es > 0; si no, la referencia no aparece
```
Con enteros (o decimal exacto si el consumo trae decimales).

### 3.3 Qué entra y qué no
- **Minis: fuera.** El único mini es **MINI 10g**: así se llama en PRINCIPAL, en CONTEO DE CAJAS TOTAL y en las tiendas (corregido el 29/10/2026; antes ponía «MINIBUDS MIX» y el mini salía en la lista).
- **Vapers: fuera de R3**; los rige R7 (decidido).
- **Invernadero e Indoor:** por categoría, con las filas «INVERNADERO TOTAL» e «INDOOR TOTAL» (una referencia por categoría y formato).
- **FIFO lo decide el operario** (decidido): la app indica las cajas de la categoría, las variedades con granel (en el orden de PRINCIPAL) y la frase «Usa primero el granel más antiguo (FIFO). Mínimo 2 variedades de invernadero y 2 de indoor».

### 3.4 Sin granel no se produce (§5 R3)
- Producto normal: si `cajas > 0` y el granel es 0 o menos → no entra en la lista y aparece la tarea **«Avisa a Administración: falta X»**.
- Categoría que rota: granel = suma de sus variedades. Si es 0 → «Avisa a Administración: falta Invernadero».
- Si hay granel pero no da para todas las cajas: con el stock de la app, **solo las cajas que salen** (§3.4.1; propietario, 29/12/2026). Con la hoja (`stock_almacen_activo` en `false`), se listan todas, como siempre.

#### 3.4.1 Solo las cajas que salen con el granel que hay (P-R3a; T-0031, propietario, 29/12/2026)
```
pedido      = Σ cajas × gramos del formato        → todos los formatos del producto que pide el +35 %
disponible  = granel en la app en ese momento
si pedido ≤ disponible → todo igual
si no → cada formato: ⌊ cajas × disponible / pedido ⌋
        y con lo que sobra, una caja más cada vez al formato con mayor parte decimal que todavía quepa,
        hasta que no quepa ninguna (nunca más de las que pedía)
```
- **No se aparta granel** para el reparto, los envíos ni Nacex (propietario, 29/12/2026): por prioridad, van siempre antes que esta tarea.
- **Por categoría** (Invernadero, Flores Indoor): la misma cuenta con el granel de todas sus variedades en venta juntas, el que ya se usaba. Una variedad con el granel en negativo cuenta como 0. Como el granel va sumado, puede salir una caja que haya que hacer con restos de dos variedades.
- **Motivo:** «… Haz 10 (pedía 17, no hay granel para más).». El elemento lleva en `pedidas` las que pedía. Un formato que se queda en 0 no sale.
- **Aviso:** «Avisa a Administración: falta granel de BZ1 (unos 75 g)», con lo que falta para esta lista (pedido − disponible, hacia arriba). Uno por producto y día, como con 0 de granel; si por la tarde falta otra cantidad y el aviso sigue sin empezar, se pone al día.

#### 3.4.2 Con dos operarios (T-0030, propietario, 01/01/2027)
- **Lo que alguien tiene en proceso cuenta como hecho** al recalcular: sus cajas suman y su granel resta, aunque todavía no estén apuntadas. No se toca ni se repite. Solo se recalcula lo libre.
- **Si luego hace menos,** lo que falta vuelve a entrar en la cuenta en el siguiente cálculo.

#### 3.4.3 «He hecho menos» (T-0044, propietario, 01/01/2027)
```
almacén + hechas        granel − hechas × gramos        (con variedades, cada una la suya)
falta = pedidas − hechas → producción para el stock: se recalcula · las demás: línea libre con lo que falta
```
Caso real: 30/12/2026, V2 10 gr, pedía 20 y se hicieron 15. Ahora: almacén +15, granel −150 g, y faltan 5.

### 3.5 Orden y motivo
- **Consumo semanal de mayor a menor**; empate: orden en la hoja (columnas de izquierda a derecha, filas de arriba abajo).
- Motivo: «Se venden 74 cajas a la semana. Tienes +25 y el objetivo es +26. Haz 1.»
- Es aceptable que las que menos se venden queden en torno a +20 %: no cambia el cálculo.

### 3.6 Datos no válidos
- Contador o consumo vacío o no numérico → esa referencia no se calcula y aparece en `avisos`. El resto sí.
- Pestaña o columnas no encontradas → `ESTRUCTURA_SHEETS_CAMBIADA`: no hay lista.

### 3.7 Cuándo se calcula
**Con el stock de la app, sola, cada vez que llega la tarea** (propietario, 29/12/2026; T-0031), con las cajas que hay en ese momento en el almacén, en las tiendas y de camino, y con el granel que hay. Nada más.
- **«Llega»** cuando le toca hacerla y, desde el último cálculo, ha hecho otra tarea o ha empezado turno. Mientras la tiene delante o está con ella, la lista no se mueve.
- **Lo hecho se queda** y ya cuenta en el stock: 20 cajas de V2 hechas por la mañana son 20 más por la tarde. Lo que quedaba sin empezar se quita y se calcula de nuevo. La referencia que tenga a medias sigue como está y no se repite (su granel se resta al terminarla).
- Si el cálculo no llega en medio minuto, se vuelve a pedir solo.
- Si termina toda la lista, la tarea queda hecha y ese día no vuelve a salir.

**Con la hoja** (`stock_almacen_activo` en `false`), como antes: una vez por turno, al pedirse la lista por primera vez. Sheets solo cambia con el recuento de final de turno. Lo no hecho no se arrastra: se recalcula (§6.5).

### 3.8 Casos de prueba de R3

| # | Datos | Resultado esperado |
| --- | --- | --- |
| R3-01 | **V2 4g**: consumo 74, contador +25, granel 730 | 25,9 − 25 = 0,9 → **1 caja** |
| R3-02 | **Indoor 4g**: consumo 51, contador −27, granel Indoor 700 | 17,85 + 27 = 44,85 → **45 cajas** |
| R3-03 | ICE O LATOR 4g: consumo 17, contador 27 | −21,05 → **no aparece** |
| R3-04 | consumo 20, contador 7 | 0 → **no aparece** |
| R3-05 | consumo 0, contador −3 | **3 cajas** |
| R3-06 | TROPICANA 2025 10g: consumo 36, contador 3, granel 1136 | 9,6 → **10 cajas** |
| R3-07 | MINI 10g: consumo 33, contador −7 | **Excluido** (mini) aunque saldrían 19 |
| R3-08 | Producto X 4g: consumo 10, contador 0, granel 0 | No aparece. «Avisa a Administración: falta X» |
| R3-09 | Invernadero 4g: consumo 45, contador 17 | **no aparece** |
| R3-10 | Invernadero 10g: consumo 12, contador 0; granel Slush Mints 380, Royal Berry 127, Grapefruit 0 | **5 cajas**; motivo con «Slush Mints, Royal Berry» y la frase de FIFO |
| R3-11 | Indoor 4g con granel Relax 0 y Afru 0 | No aparece. «Avisa a Administración: falta Indoor» |
| R3-12 | A (consumo 52, primera en la hoja), B (73), C (52), todas con cajas | Orden: B, A, C |
| R3-13 | Consumo `""` en una referencia | No se calcula; aviso «dato vacío». Las demás sí |
| R3-14 | Consumo `2,5`, contador 0 | 0,875 → **1 caja** |
| R3-15 | Falta la pestaña CONTEO DE CAJAS TOTAL | `ESTRUCTURA_SHEETS_CAMBIADA` |
| R3-16 | Sheets no responde | `SHEETS_NO_DISPONIBLE`; el resto de tareas sigue |
| R3-17 | Pedir la lista dos veces en el mismo turno | Misma lista, sin duplicar |
| R3-18 | consumo 10, contador 3,2 | 0,3 → **1** (hacia arriba) |
| R3-19 | VAPER: consumo 9, contador −5 | **Excluido** (R7) |
| R3-20 | Con la hoja, producto Y 4g: consumo 40, contador 0, granel 8 g (da para 2 cajas) | **14 cajas** (se lista igual) |
| R3-21 | V2 4g: consumo 74, contador de la hoja +20, 5 cajas en camino (R1c) | Contador +25: **1 caja** («Tienes +25 (con 5 en camino a las tiendas)…»). |
| R3-22 | 10 INDOOR PR RELAX 4g en camino; INDOOR TOTAL 4g: consumo 51, contador −27 | Suman al total de la categoría y formato: −17 → **35 cajas** (10g, sin cambios). |
| R3-23 | Sin cajas en camino | La lista de siempre. |
| R3-24 | 12:45: V2 4g, consumo 40; hoja 8 (almacén 5 y tienda 3); 3 del reparto en camino | Contador +11 → **3 cajas** («Tienes +11 (con 3 en camino a las tiendas)…»). |
| R3-25 | 17:55: consumo 60; hoja 12 (almacén 8 y Gipuzkoa 4); 4 en la caja de Nacex | Contador +16 → **5 cajas**. |
| R3-26 | Antes del recuento: hoja 11 (aún cuenta las 3 que salieron); 3 salidas y 3 en camino | Contador +11 (no 14) → **3 cajas**, sin explicación (se compensan). |
| R3-27 | Hoja 8; 6 hechas desde el recuento; 2 salidas en un pedido de Nacex | Contador +12 → **2 cajas** («(con 6 hechas desde el recuento y sin 2 que ya han salido)»). |
| R3-28 | App, BZ1 del 29/12: 17 de 4 gr y 14 de 10 gr (208 g), granel 133 | **10 y 9** (130 g); «Haz 10 (pedía 17, no hay granel para más).»; «falta granel de BZ1 (unos 75 g)» |
| R3-29 | Lo mismo con 208 g o 730 g | **17 y 14**, como antes, sin aviso |
| R3-30 | Lo mismo con 0 g (o menos) | No aparece; «falta BZ1», como antes |
| R3-31 | X: 2 de 4 gr y 1 de 20 gr, granel 9 g; y 2 de 4 gr con 3,5 g | **2 de 4 gr** (el de 20 no sale); no aparece y «falta granel de X (unos 5 g)» |
| R3-32 | Flores Indoor: 10 de 4 gr y 4 de 10 gr (80 g); Garlic 60 y OG 40; y con Garlic 10 y OG 40 | Todo; con 50 g, **7 y 2**, «falta granel de Flores Indoor (unos 30 g)» |
| R3-33 | BZ1 corto y V2 con granel | V2, como siempre |

### 3.9 Cajas de todas partes (R1c, rehecha en la Tarea 14)
El contador de CONTEO DE CAJAS TOTAL se corrige con los movimientos desde el último recuento: **+ lo hecho − lo salido + lo que va en camino** a las tiendas (el reparto hasta las 23:30; el envío hasta las 11:59 del día siguiente). Un pedido de Nacex sale y no va a ninguna tienda: resta. Las variedades de Invernadero e Indoor suman al total de su categoría del mismo formato. Así la lista del +35 % no pide cajas que ya existen. El motivo lo explica: «(con 6 hechas desde el recuento y 5 en camino a las tiendas)»; antes del recuento, lo salido y lo que va en camino se compensan y no se nombran. Regla completa en §2.10.

## 4. R4 — Cobertura a 2 semanas (Tarea 15, `ESTADO_DEL_SISTEMA.md` v1.29)

Una sola cuenta (`supabase/functions/_compartido/r4.ts`, `calcularCobertura`) para el panel de Administración («Productos con menos de 2 semanas», siempre a la vista) y, cuando se construya, para el aviso del jueves.

### 4.1 Cuenta
- Por producto: **«LO QUE HAY EN TOTAL»** frente a **2 × «1 SEMANA NECESIDADES»**, de la fila del nombre en PRINCIPAL. Solo sale si `total < 2 × necesidad` (justo 2 semanas no sale).
- `semanas = total ÷ necesidad`, con un decimal, hacia abajo.
- `faltan = 2 × necesidad − total`, redondeado hacia arriba; 0 si ya hay para 2 semanas (T-0046, propietario, 01/01/2027). Ejemplos del 01/01/2027: V2, 2 × 870,5 − 1515 = **226 g**; Pine + Forbidden, 2 × 187,5 − 345 = **30 g**.
- `unidad`: gramos si el producto se pesa o algún formato va en gramos, y en la materia prima; si no, unidades.
- **Invernadero e Indoor:** una fila por categoría («Invernadero», «Indoor»), sumando el total y la necesidad de todas sus variedades (las de la pestaña ALMACEN, como en R3).
- **La hoja tal cual:** sin «almacén ahora» ni cajas en camino. Producir o mandar a una tienda no cambia el total; solo las ventas, que la hoja recoge con el FIN DE DÍA.
- El total viene por producto, no por formato: `formato` es siempre `""`.

### 4.2 Qué entra y qué no
- **Todo bloque de la columna A de PRINCIPAL** que tenga «LO QUE HAY EN TOTAL» y «1 SEMANA NECESIDADES»: los productos que se reparten, **la materia prima** (DISTILLATE, CBDX) y cualquier consumible que se añada en el futuro (cajas, etc.), con la misma cuenta (decisión del propietario, 23/11/2026, T-0016 · Tarea 44; antes, de la Tarea 15, «La materia prima (DISTILLATE…) no cuenta»).
- **Fuera:** los de `stock_excluidos` (MINI y VAPER), por nombre de producto, y lo que tiene **necesidad 0**.
- **Dato vacío, no numérico o negativo** (total o necesidad): no se inventa. Va a un aviso («No puedo calcular X en PRINCIPAL (…)»). Si es una variedad, el aviso es de toda su categoría.
- Sin las columnas en PRINCIPAL: un solo aviso. El reparto y el stock siguen igual.

### 4.3 Dónde se calcula y cuándo
Cada vez que el servidor lee la hoja para el reparto, el envío o la lista de stock (varias veces al día), calcula R4 y lo guarda con esa lectura (`lecturas_sheets.cobertura`). `estado_actual().cobertura_baja` enseña la última, con su hora (`datos_leidos_en`). **No se lee la hoja al abrir el panel.** Las lecturas de los pedidos de cliente no la traen.

**La lista completa** (T-0046, propietario, 01/01/2027): con la misma cuenta se guardan también todos los grupos (`cobertura.todos`), no solo los de menos de 2 semanas. La lee `prevision_stock()` para la pantalla «Stock», sin calcular nada. Minis y vapers salen ahí con sus cifras y `avisa: false`: siguen fuera de «menos de 2 semanas». Lo que no se vende sale sin `semanas`.

### 4.4 Casos de prueba (`r4_test.ts`)
| # | Datos | Resultado |
| --- | --- | --- |
| R4-01 | BZ1: total 701, necesidad 300 | Por encima (701 ≥ 600): **no sale** |
| R4-02 | KUSH WATERHASH: 302, necesidad 219 | Por debajo (302 < 438): **sale, 1,3 semanas** («Hay 302 en total y se necesitan 219 a la semana: da para 1,3 semanas.») |
| R4-03 | ICE O LATOR: 198, necesidad 99 | Justo 2 semanas: **no sale** |
| R4-04 | Invernadero: Slush 662/68,5, Royal Berry 306/28, Grapefruit 4/105,5 | Por categoría: 972 ≥ 404, **no sale** aunque Grapefruit solo tenga 4. Con 100, 50 y 4: 154 < 404 → **«Invernadero», 0,7 semanas** |
| R4-05 | MINI 10/305, VAPER 1/7, SUGAR 0/0 | **Excluidos** (mini y vaper) y necesidad 0: nada |
| R4-06 | CBD DRY sin total; TXABAKO SUST con total −40; una variedad de Indoor con necesidad «x» | **Avisos**, ninguno en la lista (el de Indoor, de toda la categoría) |
| R4-07 | Varios por debajo, DISTILLATE 0/581 y CBDX 810/114,6 (la lectura del 23/11) | De menos a más semanas; **el DISTILLATE sale, 0 semanas** («Hay 0 en total y se necesitan 581 a la semana: da para 0 semanas.»); el CBDX no (810 ≥ 229,2). Hasta la Tarea 44, la materia prima no contaba |
| R4-08 | Extracto real de la hoja (26/10) | Columnas por su encabezado; sin ellas, un solo aviso. El DISTILLATE de ese extracto no tiene total ni necesidad: aviso (Tarea 44) |
| R4-09 | Materia prima con necesidad 0 | No sale |
| R4-10 | Un consumible nuevo en su propio bloque, sin formatos ni tiendas («CAJAS ENVÍO», 50/40) | **Sale, 1,2 semanas**, sin tocar nada más |
| R4-11 | Materia prima con la necesidad vacía | Aviso, como el resto |
| R4-12 | 345/187,5 y 100/68,3 | Faltan **30** y **37** (36,6 hacia arriba) |
| R4-13 | Nueve productos, con minis, vapers, uno que no se vende y uno sin recuento | La lista completa, en su orden; los de menos de 2 semanas son los mismos, con las mismas cifras |

## 4 bis. Ventas: comparación con un día normal (T-0046; propietario, 01/01/2027)
```
vendido = Z + Glovo                         (franquicias: la Z)
media   = media de vendido del mismo día de la semana en las 4 semanas anteriores, solo días con cierre
pct     = (vendido − media) × 100 ÷ media   (entero)
```
- Con menos de 2 días con cierre, no hay comparación.
- **Total (propias, franquicias, red):** media = suma de las medias de sus tiendas. La tienda sin media no entra en ninguno de los dos lados y se dice cuál es (`sin_contar`). Si falta el cierre de una tienda que abría, no hay comparación.

| Caso (prueba SQL 74) | Resultado |
| --- | --- |
| Miércoles: 112; los de antes, 100, 120, sin cierre y 80 | Media 100: «12 % más que un miércoles normal» |
| Franquicia: 237,50; antes, 200 y 300 | Media 250: «5 % menos que un miércoles normal» |
| Solo un miércoles antes | Sin comparación |
| Red: 112 + 237,50 y otra tienda con 500 sin media | 349,50 frente a 350: «Igual que un miércoles normal»; `sin_contar`, esa tienda |

## 5. Propuestas pendientes (no aprobadas)

| # | Propuesta | Estado |
| --- | --- | --- |
| P-R3a | Limitar la lista a lo que permite el granel (`granel ÷ gramos del formato`) y avisar a Administración por la diferencia. | **Hecha** en la T-0031 (propietario, 29/12/2026): §3.4.1. |

## 6. Dudas

1. **Cabecera del envío a Gipuzkoa/Durango:** ¿empieza por `REPARTO dd/mm`, por `ENVÍO dd/mm` o no lleva cabecera? (Construido así: se acepta `REPARTO` o `ENVÍO`/`ENVIO`, o ninguna.)
2. **Envío del viernes y reparto a la vez:** los dos restan las mismas cajas del almacén de PRINCIPAL (la hoja no cambia hasta el recuento). Si en una caja del almacén se cuenta para las dos cosas, la producción saldría corta. ¿Se calcula el envío descontando lo ya pedido en el reparto del día?

## 7. Stock del almacén en la app (T-0024 · parte A; propietario, 22/12/2026)

> **Apagado.** Todo va detrás del ajuste del almacén `stock_almacen_activo` (T-0023), que está en `false`. Con `false` no cambia nada: R1, R3, R4, «almacén ahora» y «sin granel» siguen leyendo la hoja. Esta parte deja en la base de datos los movimientos, el stock esperado, el recuento nuevo y los datos para el +35 %. Que el servidor (R1c, R3, R4, sin granel, «Calcular») los use con el ajuste en `true` es la **parte B**. Las fórmulas no cambian.

### 7.1 Líneas del stock

Son las del recuento (T-0023):
- **cajas** por producto y formato (cada producto a la venta o solo regalo, en cada formato activo). Los productos que se venden **por unidad** (formato sin gramos en el nombre: cremas, aceites, vapers…) van aquí, en unidades.
- **granel** por producto (gramos; los productos con «Se pesa a granel»).
- **materias primas** (gramos; las activas).

### 7.2 Stock esperado

**Esperado = lo último contado + lo movido después**, por línea. **Sin recuento todavía** (T-0032; propietario, 29/12/2026: «una entrada debería contar inmediatamente al stock»), la línea parte de 0 en su primera entrada o producción y suma lo movido desde ahí; sin ninguna, no hay esperado (`null`). El recuento la sigue pidiendo y, al contarla, manda lo contado. Funciones: `motor.movimientos_stock_almacen(desde)` y `motor.stock_almacen_esperado(a_las)`. Los movimientos no se guardan: se leen al momento de lo que ya está en la base de datos.

| Movimiento | Línea | Cuándo cuenta | Cantidad |
| --- | --- | --- | --- |
| Entrada de granel | granel del producto | al apuntarla | + gramos |
| Entrada de unidades | cajas (unidades) del producto | al apuntarla | + unidades |
| Entrada de materia prima | materia prima | al apuntarla | + gramos |
| Fabricación (entrada de granel de un producto con «se fabrica con materias primas»; T-0032, por producto) | cada materia prima usada | al apuntar la entrada | − gramos usados |
| Producción (una referencia de una lista de producción, hecha) | cajas del producto y formato | al terminarla | + cajas hechas |
| … y el granel que usa | granel del producto | al terminarla | − cajas × gramos del formato («4 gr» = 4, «20 gr» = 20, «1 gr» = 1) |
| Cajas de una categoría (invernadero e indoor) | cada variedad elegida | al terminarlas | + cajas de esa variedad; − cajas × gramos de su granel |
| Salida (bolsas del reparto y envíos: cada caja de la lista; pedidos de Nacex) | cajas del producto y formato | al terminar su tarea | − cajas hechas |

- En un pedido (`lote` pedido), lo producido es lo que se hace (`haz`), no lo que se coge. Lo que sale es todo el pedido. Es lo mismo que «almacén ahora» (R1c, §2.10).
- Lo que va por unidad no se produce: no tiene gramos y no resta granel.
- **Nombres:** las listas llevan el nombre de la hoja. Se busca en el catálogo por nombre, sin espacios ni mayúsculas: primero un producto y, si no, una categoría (cajas por categoría). Si no coincide, se usa la tabla `nombres_hoja` (Administración, `guardar_nombre_hoja`). El formato es el de la categoría con los mismos gramos que el texto («4g» → «4 gr»). Sin gramos en el texto, el formato que se llama igual o el único de la categoría. **Lo que no se encuentra no se cuenta**: sale en `nombres_hoja().sin_catalogo` para darle nombre.

### 7.3 Recuento (rehecho)

1. **Qué se cuenta.** A diario, en las tareas de recuento de siempre, solo las líneas **movidas** desde su último recuento y las que no se han contado nunca. El **viernes en el recuento de las 12:45**, todo: `configuracion.recuento_almacen_completo` = `{"dia_semana": 5, "tareas": ["recuento_manana"]}`.
2. **A ciegas:** la pantalla no ve ninguna cifra.
3. **Segunda vuelta,** una sola vez, solo de las líneas que no cuadran con el esperado: en cajas y unidades, si no coinciden; en gramos, si la diferencia es de **más de 10 g o más de un 5 %** del esperado. Sin esperado (primer recuento) no hay segunda vuelta.
4. **Vale lo último contado.** Lo de la primera vuelta queda guardado (`primera_vuelta`).
5. **Merma** = lo contado − el esperado, por línea y fecha. El esperado es el del momento de la primera vuelta. Se guarda en cada línea (`esperado`) y se lee con `merma_almacen(desde, hasta)`. Sale lo que no cuadra; también lo que no pidió segunda vuelta (p. ej. 8 g de 1.000).
6. **Bajada grande** (T-0038; propietario, 30/12/2026 y 01/01/2027): si lo de la segunda vuelta baja del esperado en **más de 5** (cajas y unidades) o en **más de 50 g** (granel y materias primas), **y además en más de un 30 %** del esperado, hace falta una explicación de 10 letras para guardar. Administración recibe un aviso por línea. Justo 5, 50 g o el 30 % no cuentan. Las subidas y lo que no tiene esperado, nunca. Una sola función: `motor.bajada_grande`.

### 7.4 Datos para el +35 % (`motor.datos_stock_app`)

Con el ajuste en `true`, R3 se calcula con la **misma fórmula y reglas** (§3), pero con estos datos de la app en vez de la hoja:
- **consumo semanal** = las cajas que han salido de **todas las tiendas** en las 4 semanas antes de hoy (de hoy − 28 a ayer), ÷ 4. Cuentan las ventas sueltas, las cajas de packs, los regalos, Glovo y las entregas de lo pendiente: `movimientos_stock_tienda` con motivo venta, regalo o entrega. Las ventas anuladas no.
- **cajas** = el stock esperado de cajas del almacén.
- **granel** = el esperado de cada producto que se pesa.
- Las categorías «se produce por categoría» (invernadero e indoor) van juntas, por formato, con sus variedades y su granel.
- Solo entran los formatos con gramos (lo que va por unidad no se produce). Las exclusiones de hoy (minis, vapers) las sigue aplicando el servidor.

### 7.5 Casos de prueba (prueba SQL 57)

| # | Caso | Resultado |
| --- | --- | --- |
| S-01 | Ajuste en false | Entradas, variedades, stock y merma → `NO_AUTORIZADO`; las cajas de categoría se terminan como hoy |
| S-02 | «PRUEBA HASH UNO» «4g» | El producto y su formato «4 gr» |
| S-03 | «Prueba Flor» «4g» (nombre de categoría) | Cajas por categoría: piden las variedades |
| S-04 | Un nombre que no está | No cuenta; sale en `sin_catalogo`; con `guardar_nombre_hoja`, ya cuenta |
| S-05 | Primer recuento (martes) | Todas las líneas (no contadas nunca); sin segunda vuelta |
| S-06 | Entrada de hash 200 g con 50 g de MP Uno (MP Dos a 0) | Granel +200; MP Uno −50; MP Dos sin tocar |
| S-07 | Producto que se fabrica, sin materias primas, o todas a 0 | Error: «Di cuánto has usado de cada materia prima.» |
| S-08 | Entrada de 6 unidades / 40 g de materia prima | +6 / +40, desde su hora |
| S-09 | 3 cajas de Hash 4 gr | Cajas +3; granel −12 |
| S-10 | 4 cajas de categoría, 3 de A y 1 de B | A +3 cajas y −12 g; B +1 y −4 g |
| S-11 | Bolsas (2 cajas) | −2 al terminar la tarea, no antes |
| S-12 | Pedido: crema coge 1; Hash 10 gr coge 1 y haz 1 | Crema −1; Hash 10 gr +1 −2; granel −10 |
| S-13 | Recuento a las 17:00 que cuadra | Sin segunda vuelta ni merma |
| S-14 | Movimientos después | La tarde pide solo lo movido |
| S-15 | Cajas 12 con esperado 13 | Segunda vuelta de esa línea; vale la segunda (11); merma −2 |
| S-16 | Gramos 1.000 → 992 | Cuadra (8 g y 0,8 %); merma −8 |
| S-17 | Gramos 300 → 280 / 140,5 → 133 | Segunda vuelta (20 g / 5,3 %) |
| S-18 | Recuento de todo (por el ajuste) | Pide también lo quieto; `completo` true |
| S-19 | Hash 4 gr: 100 + 20 + 20 + 20 + 7 cajas en 4 semanas, 11 en el almacén | Consumo 41,75; R3 → 4 cajas |
| S-20 | Ventas anuladas, recuentos de tienda, antes de las 4 semanas u hoy | No cuentan |
| S-21 | Unidades 60 → 0 | Bajada grande: explicación y aviso |
| S-22 | Gramos 1.500 → 500 | Bajada grande (1.000 g, 67 %) |
| S-23 | Cajas 20 → 14 / 20 → 13 | 30 % justo: no / 35 %: sí |
| S-24 | Cajas 5 → 0 / 6 → 0 | 5 justas: no / 6: sí |
| S-25 | Gramos 60 → 10 / 1.000 → 700 / 144 → 95 | No (50 g justos / 30 % justo / 49 g) |
| S-26 | Cajas 100 → 75 | No (25 %) |
| S-27 | Una subida, o sin esperado | No |

### 7.6 El servidor con los datos de la app (T-0024 · parte B; propietario y coordinador, 22/12/2026)

Con `stock_almacen_activo` en `true`, todo lo que hoy lee el stock del almacén de la hoja lo lee de la app: `lista_stock` (R3 y R4), el «Calcular» del reparto y del envío y el catálogo de las listas (R1, sin granel y R4), los pedidos de cliente (validación y «coge / haz») y almacén ahora. **Con `false`, nada cambia: se lee la hoja.** Las fórmulas son las de siempre (§2, §3 y §4); solo cambian los datos. Lo que reciben las pantallas tiene la misma forma.

1. **De dónde salen los datos** (`public.servidor_stock_app()`, solo el servidor; en el servidor, `_compartido/app.ts`). El servidor pregunta primero a la base de datos. Con el ajuste en `true` recibe, con los **nombres del catálogo**:
   - por producto (los que tienen cajas en el almacén y los que se pesan, en el orden del catálogo):
     - el **granel** (esperado);
     - por formato, las **cajas del almacén** (esperado), las **de cada tienda** (por su código; Rentería y Donosti juntas, como GIPUZKOA, §7.8) y el **consumo semanal**, que es el de §7.4: lo salido de todas las tiendas en 4 semanas ÷ 4.
   - las **líneas del +35 %** (§7.4);
   - las **materias primas**;
   - las **exclusiones**.

   Sin recuento ni entradas todavía, el dato va vacío y se avisa («todavía no tiene recuento en la app»), nunca se cuenta como 0.
2. **R1 y las listas:** el catálogo de las listas son los productos y formatos del catálogo. Entran también los que van por unidad, y «Calcular» usa sus cajas. Un nombre de la hoja ya no vale en una lista nueva (`REFERENCIA_NO_EXISTE`). Lo ya guardado con nombres de la hoja se sigue encontrando por `nombres_hoja`.
3. **R3, como la hoja** (propietario, 22/12/2026): contador = cajas de todas partes − una semana de ventas, como «CAJAS TOTALES HECHAS» (0 = una semana cubierta). Las cajas de todas partes = las del almacén según la app (ya llevan lo producido y lo salido) + las de las tiendas + lo que va de camino (punto 4). No se suman los ajustes R1c. La fórmula de siempre: cajas = 35 % del consumo − contador. La frase dice de dónde sale: «Tienes −27,75 (hay 14 entre el almacén, las tiendas y lo que va de camino, menos una semana de ventas)». Las categorías que se producen por categoría (Invernadero, Flores Indoor) van con su nombre del catálogo y sus variedades con granel. Las exclusiones de `stock_excluidos` (con nombres de la hoja) se buscan en el catálogo: un nombre de categoría excluye todos sus productos; sin formato, todos los formatos.
4. **R4, en gramos, como la hoja:**
   - total = granel + (cajas del almacén + de las tiendas + en camino) × gramos del formato. Lo que va por unidad cuenta 1 por unidad (propietario, 22/12/2026).
   - **en camino** (propietario, 22/12/2026; rehecho en la T-0026, §7.8): lo que se ha mandado a una tienda y todavía no está en su stock de la app. **Las bolsas del reparto:** a una tienda con ventas en la tablet, de camino hasta que apunta la reposición (o recuenta esa línea), 7 días como mucho; al apuntarla, lo recibido entra en su stock (§7.9). A las demás, como antes: hasta su siguiente recuento de esa línea o, si no la ha contado nunca en la app, hasta las 23:30. **Los envíos** (Gipuzkoa, Durango): desde que se preparan hasta que la tienda los confirma («Todo bien» o «Falta algo»), 7 días como mucho; al confirmarlos, lo recibido entra en su stock. **Los atascados** para otra tienda: desde la recogida (o, si van por envío, desde que sale) hasta que los recibe (T-0043, §7.11). **Los pedidos de cliente** que se dejan en una tienda: como la bolsa o el envío en que van (T-0040, §7.12; antes no contaban). Mandar cajas a una tienda no cambia el total.
   - necesidad semanal = Σ consumo × gramos.
   - Materia prima: total = sus gramos; necesidad = lo usado al fabricar en 4 semanas ÷ 4 (propietario, 22/12/2026).
   - Las categorías por categoría se suman enteras. Sin recuento: «No puedo calcular X en la app (X: sin recuento).».
5. **Pedidos y almacén ahora:**
   - lo que hay en el almacén = el esperado de la app ahora, sin lo que haya hecho el propio pedido;
   - lo apartado (pendiente de salir) se resta igual;
   - las referencias se buscan en el catálogo, con el nombre de la hoja o del catálogo;
   - `calculo.origen` y el `origen` de `motor.almacen_ahora_de`: «app» u «hoja».
6. **Producción a mano** (duda 1 de §7.7, «sí»; minis y lo que se haga fuera de las listas): «Añadir entrada» de tipo `produccion`, con cajas de un producto y un formato con gramos. Suman cajas y restan del granel cajas × gramos, desde su hora, como una lista.
7. **Nombres de la hoja con gramos:** un nombre puede ir a un producto u otro según los gramos del formato («T BALLS / GELATO DRY» 2g → Temple Balls 2 gr; 4g → Gelato Dry 4 gr). Primero se busca el nombre con los gramos; si no, el nombre solo.

**Casos de prueba** (`supabase/functions/_compartido/app_test.ts`, AP-01 a AP-15, y prueba SQL 58):

| # | Caso | Resultado |
| --- | --- | --- |
| AP-01 | Números de la app (12, 12,5, −3, sin dato) | Como los da la hoja; sin dato, vacío |
| AP-02 | Datos de la app | Productos con nombres del catálogo, cajas del almacén y de cada tienda; la materia prima sin formatos |
| AP-03 | Hash Uno 4 gr: 41,75 a la semana; 11 en el almacén y 3 en las tiendas | Contador 14 − 41,75 = −27,75 → R3 43 cajas; la frase dice de dónde sale |
| AP-04 | Categoría por categoría | Su nombre del catálogo y solo las variedades con granel |
| AP-05 | Sin granel / excluidos | Falta; exclusiones con nombres del catálogo |
| AP-06 | Sin recuento | No se calcula; aviso de la app |
| AP-07 | R4 | Granel + cajas × gramos frente a 2 semanas; la categoría junta; la materia prima |
| AP-08 | R4 sin recuento | «No puedo calcular Crema en la app (Crema: sin recuento).» |
| AP-09 | Sin granel | Las cajas de las otras tiendas salen de la app |
| AP-10 | `leerStockAlmacen` | Ajuste en false (o sin respuesta): la hoja; en true: la app, sin leer la hoja |
| AP-11 | `catalogo` | Productos y formatos del catálogo (también por unidad), sin leer la hoja |
| AP-12 | `guardar_reparto` | «Calcular» con las cajas de la app; la lectura y R4 se guardan con ella |
| AP-13 | Nombre de la hoja en una lista nueva | `REFERENCIA_NO_EXISTE` |
| AP-14 | `guardar_pedido_cliente` | Valida contra el catálogo de la app |
| AP-15 | Ajuste en false | Se lee la hoja, todo igual |
| SQL 58 | Producción a mano (3 cajas de 2 gr) | Cajas 0 → 3; granel 100 → 94; errores de lo que va por unidad, sin formato y 1,5 cajas |
| SQL 58 | `servidor_stock_app` | Granel 94, cajas 3 y 11, tienda 1, consumo 2; total 148 g y necesidad 8 g; MP necesidad 25; exclusiones |
| SQL 58 | Hash Uno 4 gr: 11 en el almacén, 1 en la tienda, 2 a la semana | Contador del +35 % +10; la categoría Flor, 0 |
| SQL 58 | Bolsas de 2 cajas a una tienda / la tienda recuenta después | En camino 2; el total de R4 sigue en 148 y el contador en +10 / en camino 0 |
| SQL 58 | Pedido de 12 con 9 en el almacén | Coge 9, haz 3; recalculado tras hacerlo, igual; con false, origen «hoja» |

### 7.7 Dudas

1. ~~**Producciones fuera de las listas de la app**~~: resuelta (coordinador, 22/12/2026): «producción a mano» en la parte B (§7.6 punto 6).
2. **Tiendas no activas el día del cambio:** el consumo sale solo de las tiendas con ventas en la app. Si falta alguna, el consumo saldrá bajo. Lo decide el propietario en la T-0025.
3. ~~**R4 de la materia prima**, **VAPER → Vapers**, **lo que va en camino** y **lo que va por unidad**~~: resueltas por el propietario el 22/12/2026 (§7.6 punto 4).
4. ~~**Rentería y Donosti**~~: resuelta por el propietario el 22/12/2026, un solo stock (§7.8, T-0026).

### 7.8 Rentería y Donosti, un solo stock (T-0026; propietario, 22/12/2026)

El envío a Gipuzkoa va entero a Rentería y allí se reparte entre las dos tiendas. Para el almacén son **una sola tienda, GIPUZKOA**; cada una sigue con su tablet, sus ventas, sus anulaciones y su cierre de caja.

1. **Stock del grupo** (ajuste `grupo_stock` en Rentería y Donosti: «GIPUZKOA»): la suma de los movimientos de las dos. Cada venta resta del stock común. Lo que se pasen entre ellas no se apunta.
2. **Envío recibido:** al confirmarlo en Rentería, lo recibido entra en el stock: lo enviado (con los pedidos de cliente desde la T-0040, §7.12; sin peticiones) − lo que falta + lo que llega de más (movimiento «envio»). Igual en cualquier envío confirmado (Durango), siempre que la tienda tenga ventas en la tablet.
3. **En camino a GIPUZKOA:** desde que se prepara el envío hasta que Rentería lo confirma (§7.6 punto 4).
4. **Recuento conjunto** (opción A del propietario), cuando las dos tienen ventas en la tablet:
   - las dos ven la misma lista (la del grupo) y cada una cuenta a ciegas lo que hay en su tienda, **sin segunda vuelta**;
   - cuando ha contado la última, la app fija la suma: por línea, lo contado por cada una + lo movido en su tienda desde que contó (ventas, envío recibido), frente al stock del grupo. La diferencia va a la línea de la última que contó;
   - si una no cuenta ese día, no se fija nada: el stock queda como dice la app hasta el siguiente recuento de las dos;
   - lo que se pasen entre ellas entre los dos recuentos puede descuadrar ese día.
   Con una sola de las dos con ventas en la tablet, el recuento es el de siempre (con segunda vuelta).
5. **Correo de tiendas:** un apartado «Gipuzkoa (Donosti + Rentería)»: «- Recuento de cajas: 1 con diferencia: · Amnesia 2g: contadas 5 (Donosti 1 + Rentería 4), la app decía 6 (faltan 1)», o «sin hacer en Donosti», y debajo «- Donosti · Cierre de caja: …» y «- Rentería · Cierre de caja: …».
6. **+35 % y R4:** el consumo y las cajas de las tiendas ya son la suma de todas; en los datos del servidor, las cajas de Rentería y Donosti van juntas como GIPUZKOA.

| Caso | Situación | Esperado |
|---|---|---|
| SQL 59 | Amnesia 3 en Rentería y 2 en Donosti | Stock 5 desde las dos |
| SQL 59 | Envío de 3 Amnesia y un pedido de cliente (1 Kush) | De camino a GIPUZKOA, 3 Amnesia y 1 Kush (T-0040; antes, el pedido no) |
| SQL 59 | Donosti vende 1; Rentería confirma 2 de 3 | Stock 4 → 6 (+2 «envio»); ya no va de camino; confirmar otra vez no suma |
| SQL 59 | Donosti cuenta 1 y 1 Kush, vende la Kush; Rentería cuenta 4 y 0 | Sin segunda vuelta; Amnesia 5 (faltan 1), Kush 0; correo con la suma |
| SQL 59 | Solo Rentería con ventas | Recuento de siempre |

### 7.9 Lo que entra y sale del stock de las tiendas (T-0026, segunda parte; coordinador, 23/12/2026)

Solo en las tiendas con ventas en la tablet; el almacén, solo con `stock_almacen_activo`. Con los dos apagados, nada cambia.

1. **Lo recibido en el reparto:** al apuntar la reposición, entra en el stock de la tienda lo enviado − lo que falta + lo que llega de más (movimiento «reparto»), con la misma regla que el envío (§7.8 punto 2). No hay otro botón de entradas. Las cajas que la bolsa trae de otra tienda (R1e, «Avisa a…») restan en esa tienda a la vez (movimiento «traspaso»).
2. **«Retirar producto»:** por orden de Administración, mal estado o devolución, u otros (con el motivo escrito). Resta del stock de la tienda (movimiento «retirada»).
3. **Atascados entregados** (la tarea de productos atascados; las apartadas y lo que va de camino, §7.11):
   - restan en la tienda de origen (movimiento «atascado»);
   - si el operario los lleva directo a la tienda que los ha pedido, van de camino y suman en ella cuando los recibe (T-0043; antes, al entregarlos);
   - si van al almacén (nadie los pide, o los pide una tienda que recibe por envío), suman en el almacén;
   - los que pidió una tienda por envío salen del almacén con ese envío y entran en la tienda al confirmarlo.
4. **En camino:** la bolsa a una tienda con ventas en la tablet, hasta que apunta la reposición (§7.6 punto 4).

| Caso | Situación | Esperado |
|---|---|---|
| SQL 60 | Bolsa a Basauri: 3 del almacén + 1 de Bilbao; falta 1 | Basauri +3 («reparto»); Bilbao −1 («traspaso»); de camino 3 hasta la reposición |
| SQL 60 | Portugalete sin ventas en la tablet | Sin movimientos; de camino hasta las 23:30 |
| SQL 60 | Retirar 1 (mal estado), «otros» sin motivo, por orden de Administración | −1; `MOTIVO_OBLIGATORIO`; −1 |
| SQL 60 | Atascado de Basauri pedido por Bilbao / al almacén / pedido por Donosti | Basauri −1, de camino, y Bilbao +1 al recibirlo / almacén +1 / almacén +1, sale con el envío y Donosti +1 al confirmarlo |

### 7.10 Ventas después del recuento de la tienda (T-0033; propietario, 30/12/2026)

Por producto y formato, con el recuento de **ese día** de esa tienda (Rentería y Donosti, juntas):

1. **Anular** devuelve siempre lo que restó la venta.
2. **Cubiertas** = lo menor entre las cajas que faltaron y (las vendidas después de contar − las que devolvieron las anulaciones de ventas de antes de contar). Esas no restan. Sin cajas de menos, no hay cubiertas.
3. Las ventas anuladas no cuentan en «vendidas» ni en «cubiertas».

| Caso | Situación | Esperado |
|---|---|---|
| SQL 68 | Venta de 2 antes de contar; contadas 3; se anula y se mete otra vez | 3 → 5 → 3 |
| SQL 68 | Faltaron 2; se apuntan tarde 1, 2 y 1 | 3 → 3 → 2 → 1 |
| SQL 68 | Cuadraba; se vende 1 | 4 → 3 |
| SQL 68 | Faltó 1 y se repite una venta anulada del mismo producto | La repetida resta; la falta sigue libre para otra venta |
| SQL 68 | Donosti cuenta, apunta tarde 1 y después cuenta Rentería (falta 1) | 5, no 4 |

### 7.11 Cajas apartadas y atascados (T-0035 y T-0043; propietario, 30 y 31/12/2026)

Apartada = atascado que espera la recogida del almacén. Solo en tiendas con ventas en la tablet.

1. **Apartar** no mueve el stock.
2. **Recuento:** diferencia = contadas en la estantería + apartadas de esa tienda − stock de la app.
3. **Al recogerla:** la tienda, −cantidad. Si en la app tenía menos (o estaba en negativo), antes se corrige la diferencia (movimiento «recuento») y queda en 0.
4. **Al almacén:** almacén +cantidad.
5. **A otra tienda del reparto:** de camino, 7 días como mucho, hasta «Ha llegado» o hasta un recuento con contadas + apartadas > stock. Entonces suma en esa tienda.
6. **A una tienda por envío:** en el almacén hasta que sale el envío; de camino desde que sale hasta que lo confirma, 7 días como mucho.

| Caso | Situación | Esperado |
|---|---|---|
| SQL 69 | Stock 3, 1 apartada; se cuentan 2 | 3, sin diferencia |
| SQL 69 | Stock 2, 1 apartada; se cuentan 0 | 1 (falta 1) |
| SQL 69 | Se recoge 1 para el almacén | Tienda −1, almacén +1 |
| SQL 69 | Se recoge 1 para Bilbao; luego la recibe | Tienda −1 y de camino 1; después, Bilbao +1 y de camino 0 |
| SQL 69 | La tienda tiene 0 en la app y se recoge 1 | 0, corrección +1 y aviso; el destino, igual |
| SQL 69 | La tienda tiene 1 en la app y se recogen 3 | 0, corrección +2 y aviso |
| SQL 69 | Donosti cuenta 2, Rentería 0 con 1 apartada; stock 3 | 3, sin diferencia |

### 7.12 Pedidos de cliente que se dejan en una tienda (T-0040; propietario, 30/12/2026)

Igual que el reparto. Solo en tiendas con ventas en la tablet. Los de Nacex no cambian: salen del almacén y no van a ninguna tienda.

1. **Al salir del almacén** (bolsas listas o envío preparado): almacén −cantidad y de camino +cantidad a esa tienda (Donosti y Rentería, GIPUZKOA). Cuenta para la producción para el stock y el reparto.
2. **Al recibirlo** (reposición apuntada o envío confirmado): tienda +cantidad, con el mismo movimiento que lo demás («reparto» o «envio»), y deja de ir de camino. Si la tienda marca que falta el pedido, no suma nada de él.
3. **Sin recoger:** es stock de la tienda y se cuenta en el recuento.
4. **Al recogerlo el cliente:** la tienda lo vende y resta como cualquier venta.

| Caso | Situación | Esperado |
|---|---|---|
| SQL 71 | Basauri: 1 Amnesia del reparto y un pedido de 2 Kush y 1 Amnesia; salen las bolsas | De camino, 2 Kush y 2 Amnesia |
| SQL 71 | Basauri apunta la reposición (tenía 3 Amnesia) | Kush 0 → 2, Amnesia 3 → 5; de camino 0 |
| SQL 71 | El cliente recoge el pedido (venta) | Kush 2 → 0, Amnesia 5 → 4 |
| SQL 71 | Bilbao marca que falta el pedido (1 Kush) | Kush 0; lo demás entra |
| SQL 71 | Pedido de Donosti (2 Kush) en el envío; Rentería lo confirma y Donosti lo vende | De camino 2; stock 2; 0 |

### 7.13 Reposición extra a una tienda el mismo día (T-0039; propietario, 30 y 31/12/2026)

Se cuenta como la bolsa del reparto. El máximo que se puede pedir está en §2.11.

1. **Pedida y sin preparar:** no mueve nada. Sus cajas cuentan como comprometidas, junto a las del reparto.
2. **Cajas que faltaban, hechas:** almacén + cajas, granel − gramos, como cualquier producción.
3. **Preparada** (tarea terminada): almacén − lo metido y de camino + lo metido a esa tienda, hasta que la apunta o recuenta esa línea, 7 días como mucho.
4. **Apuntada en «Reposición extra»:** tienda + lo enviado − lo que falta + lo que llega de más (movimiento «reparto»). Solo en tiendas con ventas en la tablet.
5. **Cancelada o sin preparar ese día:** no mueve nada.

| Caso | Situación | Esperado |
|---|---|---|
| SQL 72 | 5 Kush 4g (3 hechas) y 2 Amnesia a Basauri; 100 g de Kush y 20 Amnesia; preparada | Granel 92 g; almacén 0 y 18; de camino 5 y 2; tienda igual |
| SQL 72 | Basauri marca «todo bien» | Kush 1 → 6, Amnesia 0 → 2; de camino 0 |
| SQL 72 | Otras dos el mismo día. De una (2 Kush) llega 1 y 1 Amnesia de más | Kush 6 → 7, Amnesia 2 → 3; incidencia a Administración; la otra sigue de camino |
| SQL 72 | Preparada con la tienda ya cerrada | Le sale al día siguiente |

### 7.14 Lo que vende y lo que tiene cada tienda, para preparar el reparto (T-0047; propietario, 01/01/2027)

Solo para enseñarlo: no entra en ningún cálculo y la app no propone cantidades. `motor.ventas_stock_tiendas_json`.

1. **Vendido:** ventas, regalos y entregas de pendientes, sin las anuladas. Lo mismo que el +35 % (§7.4), pero por tienda.
2. **Reparto y reposición extra:** lo vendido el mismo día de la semana que hoy en las 4 semanas anteriores ÷ los días de esos que la tienda abrió. Un día marcado como cerrado no cuenta ni en la suma ni en la división.
3. **Viernes:** la media de los viernes + la media de los sábados, cada una con sus días abiertos.
4. **Envío:** lo de las 4 semanas anteriores (de hoy − 28 a ayer) ÷ 4. Aquí los días cerrados no cambian nada.
5. **Tiene:** el stock de la tienda según la app, sin lo que va de camino. Donosti y Rentería, juntas (GIPUZKOA).
6. Un decimal, redondeado al final. Sin ventas, o con todos los días cerrados, 0.
7. **Categorías que se producen por categoría** (ampliación; propietario, 01/01/2027): en cada formato, **vende** = la suma de todas sus variedades, también las desactivadas, con los puntos 1 a 4; se suma y luego se redondea. **Tiene** = la suma de las variedades activas. Cada variedad enseña solo lo que tiene. Cuáles son lo dice la marca del catálogo (`se_produce_por_categoria`), no el nombre.

| Caso (SQL 77) | Situación | Esperado |
|---|---|---|
| Lunes | 3, 2, 4 y 2 (un regalo y una entrega) | 11 ÷ 4 = 2,8 |
| Lunes | Una venta anulada, otra de hace 5 lunes, otra de un martes | No cuentan |
| Viernes | Viernes 4, cerrado, 2 y 0; sábados 1, 2, 1 y 1 | 6 ÷ 3 + 5 ÷ 4 = 3,3 |
| Cerrada un lunes | 3, 3 y 3 | 9 ÷ 3 = 3 |
| Gipuzkoa | Donosti 5, Rentería 3 y 2 regalos | 10 ÷ 4 = 2,5 a la semana |

| Caso (SQL 79) | Situación | Esperado |
|---|---|---|
| Lunes | Una desactivada vendió 26, otra 4 y una nueva 0 | 30 ÷ 4 = 7,5 toda la categoría; la nueva, «Tiene 3» |
| Viernes | Viernes 5 (uno cerrado), sábados 3, entre todas | 5 ÷ 3 + 3 ÷ 4 = 2,4 |
| Redondeo | Dos variedades con 1 caja cada una | 0,25 + 0,25 = 0,5 |
| Envío | 30 y 50 en las 4 semanas | 80 ÷ 4 = 20 a la semana |
