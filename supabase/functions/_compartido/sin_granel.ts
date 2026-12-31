// R1e · Producto sin granel en el reparto (ESTADO_DEL_SISTEMA.md v1.30, §5 R1e;
// REGLAS_CALCULO.md §2.11). Código puro. Al calcular la producción del reparto,
// cada referencia que hay que hacer y cuyo producto no tiene granel (≤ 0 en
// PRINCIPAL, el mismo criterio que R3) se marca `sin_granel`, con las tiendas
// que la reciben (`para`) y las demás tiendas del reparto que tienen cajas
// (`tiendas_con_stock`, de sus columnas en PRINCIPAL). Qué se hace con ella
// (quitarla o cogerla de otra tienda) lo decide el operario en la producción.
// Tarea 45 (24/11/2026): solo cuentan las tiendas que tienen bolsa en el reparto de ese día (las paradas de la ruta:
// productos, peticiones especiales o pedidos de cliente), no todas las de la configuración de la ruta.

import type { DatosHoja } from "./hoja.ts";
import type { Bolsa, Destino, ElementoProduccion } from "./r1.ts";
import { centesimas, norm } from "./normalizar.ts";
import type { Cajas } from "./pedidos.ts";
import { gramosFormato, repartirGranel } from "./r3.ts";

/** Cajas de una tienda según su columna de PRINCIPAL (por su código o sus alias); null si no la hay. */
function cajasEnTienda(tiendas: Record<string, string> | undefined, d: Destino & { codigo?: string }): number | null {
  if (!tiendas) return null;
  const nombres = new Set([d.codigo ?? "", ...d.alias].map(norm));
  const columna = Object.keys(tiendas).find((k) => nombres.has(norm(k)));
  const c = columna === undefined ? null : centesimas(tiendas[columna]);
  return c === null ? null : Math.floor(c / 100);
}

/**
 * Marca las referencias sin granel de la producción del reparto. `destinos`: las
 * tiendas del reparto, en su orden. Lo que hay en el almacén se reparte entre las
 * tiendas que lo reciben en ese orden: a las últimas es a las que les falta.
 * `conBolsa`: las tiendas con bolsa en el reparto de ese día (sin él, las que llevan
 * productos); `tiendas_con_stock` solo sale de ellas (Tarea 45).
 */
export function marcarSinGranel(
  produccion: ElementoProduccion[], bolsas: Bolsa[], datos: Pick<DatosHoja, "productos">,
  destinos: (Destino & { codigo?: string })[], conBolsa?: string[],
): ElementoProduccion[] {
  const porNombre = new Map(datos.productos.map((p) => [norm(p.nombre), p]));
  const paradas = new Set(conBolsa ?? bolsas.map((b) => b.destino_id));
  return produccion.map((e) => {
    const p = porNombre.get(norm(e.producto));
    const granel = p ? centesimas(p.granel) : null;
    if (e.faltan <= 0 || !p || granel === null || granel > 0) return e;

    let queda = e.en_almacen;
    const para: NonNullable<ElementoProduccion["para"]> = [];
    for (const d of destinos) {
      const item = bolsas.find((b) => b.destino_id === d.id)?.items
        .find((i) => i.producto === e.producto && i.formato === e.formato);
      if (!item) continue;
      const delAlmacen = Math.min(queda, item.cantidad);
      queda -= delAlmacen;
      para.push({ destino_id: d.id, destino: d.nombre, pedido: item.cantidad, faltan: item.cantidad - delAlmacen });
    }
    const tiendas = e.formato === "" ? p.tiendas : p.formatos.find((f) => norm(f.formato) === norm(e.formato))?.tiendas;
    const tiendas_con_stock = destinos
      .filter((d) => paradas.has(d.id) && !para.some((x) => x.destino_id === d.id))
      .map((d) => ({ destino_id: d.id, destino: d.nombre, cajas: cajasEnTienda(tiendas, d) ?? 0 }))
      .filter((t) => t.cajas > 0);
    return { ...e, sin_granel: true, para: para.filter((x) => x.faltan > 0), tiendas_con_stock };
  });
}

/** Una referencia del envío que no se puede mandar entera (R1e en el envío). */
export interface SinGranelEnvio {
  destino_id: string;
  destino: string;
  producto: string;
  formato: string;
  pedido: number;
  hay: number;          // lo máximo que se puede mandar con las cajas que hay
  mensaje: string;
}

const cajas = (n: number) => `${n} ${n === 1 ? "caja" : "cajas"}`;

/**
 * R1e en el envío (ESTADO v1.31): se comprueba al calcular, no en la producción,
 * porque no hay ruta que pase por otra tienda. Con la misma cuenta que decide lo
 * que falta (con la cifra de almacén de la hoja, R1c v1.58): lo que hay que hacer sin
 * granel. Las cajas que hay se las llevan los primeros destinos, en su orden.
 */
export function sinGranelEnvio(
  produccion: ElementoProduccion[], bolsas: Bolsa[], datos: Pick<DatosHoja, "productos">,
  destinos: (Destino & { codigo?: string })[],
): SinGranelEnvio[] {
  return marcarSinGranel(produccion, bolsas, datos, destinos).flatMap((e) =>
    (e.para ?? []).map((p) => {
      const hay = p.pedido - p.faltan;
      const ref = `${e.producto}${e.formato ? " " + e.formato : ""}`;
      const mensaje = hay > 0
        ? `${ref}: pides ${p.pedido}, en el almacén hay ${cajas(hay)} y no hay granel para hacer ${p.faltan === 1 ? "la otra" : `las otras ${p.faltan}`}.`
        : `${ref}: pides ${p.pedido}, en el almacén no hay cajas y no hay granel para hacer${p.pedido === 1 ? "la" : "las"}.`;
      return { destino_id: p.destino_id, destino: p.destino, producto: e.producto, formato: e.formato,
               pedido: p.pedido, hay, mensaje };
    })
  );
}

/**
 * T-0039 (propietario, 31/12/2026) · Lo máximo que se puede llevar en un envío o una reposición extra, con el stock de
 * la app. No pasan por otra tienda: solo cuentan las cajas hechas del almacén y las que salen del granel, sin lo que ya
 * está comprometido (reparto, envío, pedidos). El granel de un producto se cuenta una sola vez, aunque sirva para varios
 * formatos (si no llega, se reparte entre ellos como en la producción de stock, `repartirGranel`). Lo que se vende por
 * unidad no se hace: como mucho, las que hay. Da una línea por cada referencia que pide más de lo que se puede.
 * Las cajas se las llevan los primeros destinos, en su orden.
 */
export function limiteAlmacen(
  bolsas: Bolsa[], datos: Pick<DatosHoja, "productos">, destinos: Destino[], comprometido: Cajas[],
): SinGranelEnvio[] {
  const apartadas = new Map<string, number>();
  for (const c of comprometido) {
    const k = norm(c.producto + c.formato);
    apartadas.set(k, (apartadas.get(k) ?? 0) + c.cantidad);
  }
  const fuera: SinGranelEnvio[] = [];
  for (const p of datos.productos) {
    const suyas = destinos.flatMap((d) =>
      (bolsas.find((b) => b.destino_id === d.id)?.items ?? []).filter((i) => norm(i.producto) === norm(p.nombre))
        .map((i) => ({ d, i })));
    if (suyas.length === 0) continue;
    const formatos = p.formatos.map((f) => {
      const hay = Math.max(0, Math.floor((centesimas(f.almacen) ?? 0) / 100));
      const apartado = apartadas.get(norm(p.nombre + f.formato)) ?? 0;
      const pedido = suyas.filter((x) => norm(x.i.formato) === norm(f.formato)).reduce((s, x) => s + x.i.cantidad, 0);
      const hechas = Math.max(0, hay - apartado);
      return { formato: f.formato, gramos: gramosFormato(f.formato), hay, apartado, hechas, faltan: Math.max(0, pedido - hechas) };
    });
    // Lo comprometido que aún no está hecho también gasta granel.
    const granel = Math.max(0, centesimas(p.granel) ?? 0)
      - formatos.reduce((s, f) => s + Math.max(0, f.apartado - f.hay) * (f.gramos ?? 0), 0);
    const seHacen = formatos.filter((f) => f.gramos !== null && f.faltan > 0);
    const salen = repartirGranel(seHacen.map((f) => ({ cajas: f.faltan, gramos: f.gramos! })), Math.max(0, granel));
    const queda = new Map(formatos.map((f) =>
      [norm(f.formato), { hechas: f.hechas, porHacer: seHacen.includes(f) ? salen[seHacen.indexOf(f)] : 0,
                          apartadas: Math.min(f.hay, Math.max(0, f.apartado)), seHace: f.gramos !== null }]));
    for (const { d, i } of suyas) {
      const q = queda.get(norm(i.formato));
      if (!q) continue;
      const hechas = Math.min(q.hechas, i.cantidad);
      const porHacer = Math.min(q.porHacer, i.cantidad - hechas);
      q.hechas -= hechas;
      q.porHacer -= porHacer;
      const hay = hechas + porHacer;
      if (hay === i.cantidad) continue;
      const ref = `${i.producto}${i.formato ? " " + i.formato : ""}`;
      const aparte = q.apartadas > 0 ? ` (en el almacén hay ${q.apartadas} más, para lo que ya está pedido)` : "";
      const partes = [hechas > 0 ? `${hechas} ${hechas === 1 ? "hecha" : "hechas"}` : "", porHacer > 0 ? `${porHacer} por hacer` : ""]
        .filter((x) => x !== "").join(" y ");
      fuera.push({
        destino_id: d.id, destino: d.nombre, producto: i.producto, formato: i.formato, pedido: i.cantidad, hay,
        mensaje: hay > 0
          ? `${ref}: pides ${i.cantidad} y puedes llevar ${hay}: ${partes}${aparte}.`
          : `${ref}: pides ${i.cantidad} y ahora no puedes llevar ninguna: no hay cajas${q.seHace ? " ni granel para hacerlas" : ""}${aparte}.`,
      });
    }
  }
  return fuera;
}
