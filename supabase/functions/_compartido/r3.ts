// R3 · Stock del almacén (+35 %) (REGLAS_CALCULO.md §3). Código puro.
//   objetivo = 35 % del consumo semanal; cajas = objetivo − contador, si es
//   positivo, redondeado hacia arriba (D1). Orden: consumo de mayor a menor.

import type { DatosHoja } from "./hoja.ts";
import { centesimas, divisionArriba, norm, textoNumero } from "./normalizar.ts";
import type { Cajas } from "./pedidos.ts";

export interface ConfigR3 {
  porcentaje: number;                                              // 35
  excluidos: { producto: string; formato: string; motivo: string }[];
}

export interface ElementoStock {
  producto: string;
  formato: string;
  categoria: string | null;
  cajas: number;
  pedidas?: number;          // T-0031: las que pedía el +35 %, si se han recortado por falta de granel
  consumo: string;
  contador: string;
  objetivo: number;          // redondeado hacia arriba, solo para la frase
  en_camino?: number;        // R1c: cajas en camino a las tiendas que la hoja aún no cuenta (sumadas al contador)
  motivo: string;
  variedades?: { nombre: string; granel: string }[];
}

export interface ResultadoR3 {
  lista: ElementoStock[];
  /** «Sin granel no se produce»: X de la tarea «Avisa a Administración: falta X». */
  faltas: string[];
  /** T-0031: hay granel, pero no para todas las cajas: lo que falta de cada producto o categoría. */
  granelCorto: { producto: string; gramos: number; texto: string }[];
  /** Datos que no se han podido calcular (nunca se inventan). */
  avisos: string[];
  excluidos: { producto: string; formato: string; motivo: string }[];
}

const FIFO = "Usa primero el granel más antiguo (FIFO). Mínimo 2 variedades de invernadero y 2 de indoor.";

/** Cajas a hacer en centésimas exactas; 0 si ya está cubierto. */
export function cajasR3(consumo100: number, contador100: number, porcentaje = 35): number {
  const numerador = porcentaje * consumo100 - 100 * contador100; // en diezmilésimas de caja
  return numerador > 0 ? divisionArriba(numerador, 10000) : 0;
}

/** Los gramos de un formato («4 gr», «10g», «2,5 gr»), en centésimas; null si no tiene (como motor.gramos_texto). */
export function gramosFormato(formato: string): number | null {
  const n = /\d+(?:[.,]\d+)?/.exec(formato)?.[0];
  return n === undefined ? null : centesimas(n);
}

/**
 * T-0031 (P-R3a, propietario, 29/12/2026) · Las cajas de cada formato de un producto que salen con el granel disponible.
 * Si llega, las que se piden. Si no, en proporción: cajas × (disponible ÷ pedido), hacia abajo; con lo que sobra, una
 * caja más cada vez al formato con mayor parte decimal que todavía quepa, hasta que no quepa ninguna. Con empate, el
 * primero de la lista. Todo en enteros (gramos en centésimas).
 */
export function repartirGranel(formatos: { cajas: number; gramos: number }[], disponible: number): number[] {
  const pedido = formatos.reduce((s, f) => s + f.cajas * f.gramos, 0);
  if (pedido <= disponible) return formatos.map((f) => f.cajas);
  if (disponible <= 0) return formatos.map(() => 0);
  const dadas = formatos.map((f) => Math.floor(f.cajas * disponible / pedido));
  let sobra = disponible - formatos.reduce((s, f, i) => s + dadas[i] * f.gramos, 0);
  for (;;) {
    let mejor = -1;
    let parte = 0;
    formatos.forEach((f, i) => {
      if (dadas[i] >= f.cajas || f.gramos > sobra) return;
      const p = f.cajas * disponible - dadas[i] * pedido;   // lo que le falta para su parte exacta (× pedido)
      if (mejor < 0 || p > parte) { mejor = i; parte = p; }
    });
    if (mejor < 0) return dadas;
    dadas[mejor]++;
    sobra -= formatos[mejor].gramos;
  }
}

/**
 * R1c · Cajas de todas partes = hoja + lo producido desde el último recuento −
 * lo que ha salido del almacén desde entonces + lo que va en camino a las tiendas
 * (el reparto hasta las 23:30, el envío hasta las 11:59 del día siguiente). Lo
 * que sale en un pedido de Nacex no va a ninguna tienda: sale del stock.
 */
export interface AjusteStock {
  producto: string;
  formato: string;
  hechas?: number;      // producidas y marcadas desde el último recuento
  salidas?: number;     // salidas del almacén desde el último recuento
  en_camino?: number;   // en camino a una tienda
}

type Totales = { hechas: number; salidas: number; en_camino: number };

/**
 * Suma los ajustes por línea de CONTEO DE CAJAS TOTAL: cada referencia a la
 * suya; las variedades de Invernadero e Indoor, al total de su categoría
 * («INVERNADERO TOTAL» / «INDOOR TOTAL» del mismo formato).
 */
export function ajustesPorConteo(d: DatosHoja, ajustes: AjusteStock[]): Map<string, Totales> {
  const claves = new Set(d.conteo.map((c) => norm(c.producto + c.formato)));
  // Variedad → la línea de su categoría: en la hoja, «INVERNADERO TOTAL» / «INDOOR TOTAL»; con la app (T-0024 · parte
  // B), la de su categoría (d.rotan).
  const total = new Map<string, string>();
  for (const v of d.variedades.INVERNADERO) total.set(norm(v), "INVERNADERO TOTAL");
  for (const v of d.variedades.INDOOR) total.set(norm(v), "INDOOR TOTAL");
  for (const [linea, variedades] of Object.entries(d.rotan ?? {})) for (const v of variedades) total.set(norm(v), linea);
  const suma = new Map<string, Totales>();
  for (const e of ajustes) {
    let k = norm(e.producto + e.formato);
    if (!claves.has(k)) {
      const linea = total.get(norm(e.producto));
      if (linea !== undefined) k = norm(linea + e.formato);
    }
    if (!claves.has(k)) continue;
    const t = suma.get(k) ?? { hechas: 0, salidas: 0, en_camino: 0 };
    t.hechas += e.hechas ?? 0;
    t.salidas += e.salidas ?? 0;
    t.en_camino += e.en_camino ?? 0;
    suma.set(k, t);
  }
  return suma;
}

/** Ajustes de R3 con los movimientos del almacén y lo que va en camino. */
export function ajustesStock(
  m: { producido: Cajas[]; salido: Cajas[] },
  enCamino: Cajas[],
): AjusteStock[] {
  return [
    ...m.producido.map((c) => ({ producto: c.producto, formato: c.formato, hechas: c.cantidad })),
    ...m.salido.map((c) => ({ producto: c.producto, formato: c.formato, salidas: c.cantidad })),
    ...enCamino.map((c) => ({ producto: c.producto, formato: c.formato, en_camino: c.cantidad })),
  ];
}

/** Cómo se ha llegado al contador, en una frase: «(con 6 hechas desde el recuento y 5 en camino a las tiendas)». */
function explicacion(t: Totales | undefined): string {
  if (!t) return "";
  const partes: string[] = [];
  if (t.hechas > 0) partes.push(`${t.hechas} hechas desde el recuento`);
  const neto = t.en_camino - t.salidas;
  if (neto > 0) partes.push(`${neto} en camino a las tiendas`);
  if (neto < 0) partes.push(`sin ${-neto} que ya han salido`);
  if (partes.length === 0) return "";
  const ultima = partes.pop()!;
  return ` (con ${partes.length > 0 ? partes.join(", ") + " y " : ""}${ultima})`;
}

export function calcularStock(d: DatosHoja, cfg: ConfigR3, ajustes: AjusteStock[] = []): ResultadoR3 {
  const porNombre = new Map(d.productos.map((p) => [norm(p.nombre), p]));
  const excluidos = new Map(cfg.excluidos.map((e) => [norm(e.producto + e.formato), e]));
  const porConteo = ajustesPorConteo(d, ajustes);
  // T-0024 · parte B: con los datos de la app, los avisos hablan de la app, no de las pestañas.
  const app = d.origen === "app";
  const resultado: ResultadoR3 = { lista: [], faltas: [], granelCorto: [], avisos: [], excluidos: [] };
  // disponible: el granel del producto o de la categoría, en centésimas, sin el que necesita la producción del reparto.
  const candidatos: (ElementoStock & { consumo100: number; orden: number; disponible: number })[] = [];
  const reparto = (nombre: string) => Math.round((d.granelReparto?.[norm(nombre)] ?? 0) * 100);

  for (const c of d.conteo) {
    const nombre = c.producto.trim();
    const clave = norm(c.producto + c.formato);
    const excluido = excluidos.get(clave);
    if (excluido) {
      resultado.excluidos.push({ producto: nombre, formato: c.formato, motivo: excluido.motivo });
      continue;
    }
    const consumo100 = centesimas(c.consumo);
    const contadorHoja = centesimas(c.contador);
    const etiqueta = `${nombre}${c.formato ? " " + c.formato : ""}`;
    if (consumo100 === null || contadorHoja === null) {
      resultado.avisos.push(app
        ? `No puedo calcular ${etiqueta}: todavía no tiene recuento en la app.`
        : `No puedo calcular ${etiqueta}: dato vacío o no válido en CONTEO DE CAJAS TOTAL.`);
      continue;
    }
    const ajuste = porConteo.get(clave);
    const enCaminoRef = Math.max((ajuste?.en_camino ?? 0) - (ajuste?.salidas ?? 0), 0);
    const contador100 = contadorHoja + 100 * ((ajuste?.hechas ?? 0) - (ajuste?.salidas ?? 0) + (ajuste?.en_camino ?? 0));
    const cajas = cajasR3(consumo100, contador100, cfg.porcentaje);
    if (cajas <= 0) continue;

    const objetivo = divisionArriba(Math.max(cfg.porcentaje * consumo100, 0), 10000);
    const signo = contador100 >= 0 ? "+" : "";
    let motivo = `Se venden ${textoNumero(consumo100)} cajas a la semana. Tienes ${signo}${textoNumero(contador100)}` +
      explicacion(ajuste) + (app && c.total !== undefined
        ? ` (hay ${textoNumero(centesimas(c.total) ?? 0)} entre el almacén, las tiendas y lo que va de camino, menos una semana de ventas)`
        : "") + ` y el objetivo es +${objetivo}. Haz ${cajas}.`;

    const n = norm(nombre);
    // Las cajas por categoría: en la hoja, «INVERNADERO TOTAL» e «INDOOR TOTAL»; con la app, las categorías que se
    // producen por categoría, con su nombre del catálogo y sus variedades (d.rotan).
    const deApp = d.rotan?.[n];
    const rota = deApp ? null : n === "INVERNADEROTOTAL" ? "INVERNADERO" : n === "INDOORTOTAL" ? "INDOOR" : null;
    let producto = nombre;
    let categoria: string | null = d.categorias[n] ?? null;
    let variedades: { nombre: string; granel: string }[] | undefined;
    let disponible: number;

    if (rota || deApp) {
      producto = deApp ? nombre : rota === "INVERNADERO" ? "Invernadero" : "Indoor";
      categoria = deApp ? (d.categorias[n] ?? nombre) : producto;
      const todas = (deApp ?? d.variedades[rota!]).map((v) => ({ nombre: v.trim(), granel: porNombre.get(norm(v))?.granel ?? "" }));
      const total = todas.reduce((s, v) => s + Math.max(centesimas(v.granel) ?? 0, 0), 0);
      variedades = todas.filter((v) => (centesimas(v.granel) ?? 0) > 0);
      if (total <= 0) {
        if (!resultado.faltas.includes(producto)) resultado.faltas.push(producto);
        continue;
      }
      disponible = todas.reduce((s, v) => s + Math.max((centesimas(v.granel) ?? 0) - reparto(v.nombre), 0), 0) - reparto(producto);
      motivo += ` Variedades con granel: ${variedades.map((v) => v.nombre).join(", ")}. ${FIFO}`;
    } else {
      const p = porNombre.get(n);
      if (!p) {
        resultado.avisos.push(app ? `No puedo calcular ${etiqueta}: no está en el catálogo.`
                                  : `No puedo calcular ${etiqueta}: no está en PRINCIPAL.`);
        continue;
      }
      const granel = centesimas(p.granel);
      if (granel === null) {
        resultado.avisos.push(app
          ? `No puedo calcular ${etiqueta}: el granel no tiene recuento en la app (o el producto no se pesa a granel).`
          : `No puedo calcular ${etiqueta}: el granel está vacío o no es un número en PRINCIPAL.`);
        continue;
      }
      if (granel <= 0) {
        if (!resultado.faltas.includes(nombre)) resultado.faltas.push(nombre);
        continue;
      }
      disponible = granel - reparto(nombre);
    }

    candidatos.push({
      producto, formato: c.formato, categoria, cajas, consumo: c.consumo, contador: c.contador,
      objetivo, ...(enCaminoRef > 0 ? { en_camino: enCaminoRef } : {}), motivo, variedades, consumo100, orden: c.orden, disponible,
    });
  }

  candidatos.sort((a, b) => b.consumo100 - a.consumo100 || a.orden - b.orden);
  // T-0031: con el stock de la app, solo las cajas que salen con el granel que hay. Con la hoja, como siempre.
  if (app) limitarPorGranel(candidatos, resultado);
  resultado.lista = candidatos.filter((e) => e.cajas > 0).map(({ consumo100: _c, orden: _o, disponible: _d, ...e }) => e);
  return resultado;
}

/** Recorta las cajas de cada producto (o categoría) que pide más granel del disponible, y apunta lo que falta. */
function limitarPorGranel(candidatos: (ElementoStock & { disponible: number })[], resultado: ResultadoR3): void {
  for (const producto of new Set(candidatos.map((e) => e.producto))) {
    const suyos = candidatos.filter((e) => e.producto === producto && gramosFormato(e.formato) !== null);
    if (suyos.length === 0) continue;
    const formatos = suyos.map((e) => ({ cajas: e.cajas, gramos: gramosFormato(e.formato)! }));
    const disponible = Math.max(suyos[0].disponible, 0);
    const pedido = formatos.reduce((s, f) => s + f.cajas * f.gramos, 0);
    if (pedido <= disponible) continue;
    repartirGranel(formatos, disponible).forEach((cajas, i) => {
      const e = suyos[i];
      if (cajas === e.cajas) return;
      e.motivo = e.motivo.replace(`Haz ${e.cajas}.`, `Haz ${cajas} (pedía ${e.cajas}, no hay granel para más).`);
      e.pedidas = e.cajas;
      e.cajas = cajas;
    });
    const gramos = divisionArriba(pedido - disponible, 100);
    resultado.granelCorto.push({ producto, gramos, texto: `granel de ${producto} (unos ${gramos} g)` });
  }
}

/** Lo que falta, como sale en «Avisa a Administración: falta …»: lo que no tiene granel y lo que tiene poco. */
export const textosFaltas = (r: ResultadoR3): string[] => [...r.faltas, ...r.granelCorto.map((g) => g.texto)];
