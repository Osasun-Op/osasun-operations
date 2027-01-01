// R4 · Cobertura a 2 semanas (REGLAS_CALCULO.md §4). Código puro.
//   En cada producto: «LO QUE HAY EN TOTAL» de PRINCIPAL frente a 2 × «1 SEMANA
//   NECESIDADES». Invernadero e Indoor, sumando toda la categoría. Con la hoja
//   tal cual: producir o mandar a una tienda no cambia el total. Una sola cuenta
//   para el panel de Administración y para el aviso del jueves. Cuenta todo bloque
//   de PRINCIPAL con esas dos columnas, también la materia prima y los consumibles
//   (Tarea 44). T-0046: de la misma cuenta, lo que falta para 2 semanas y la lista
//   completa, para la pantalla «Stock» (prevision_stock): se guarda, no se recalcula.

import type { DatosHoja, Producto } from "./hoja.ts";
import { centesimas, divisionArriba, norm, textoNumero } from "./normalizar.ts";

export interface ProductoCobertura {
  producto: string;
  formato: string;            // la hoja da el total por producto: siempre ""
  total: number;
  necesidad_semana: number;
  semanas: number;            // total / necesidad, con un decimal hacia abajo
  motivo: string;
  faltan: number;             // T-0046: lo que falta para 2 semanas (2 × necesidad − total), hacia arriba
  unidad: Unidad;
}

export type Unidad = "g" | "unidades";

/** T-0046 · pantalla «Stock»: todos los grupos de R4, con las mismas cifras. Sin recuento, sin cifras (`null`). */
export interface ProductoPrevision {
  producto: string;
  tipo: "producto" | "materia_prima";
  unidad: Unidad;
  total: number | null;
  necesidad_semana: number | null;
  semanas: number | null;     // null también si no se vende
  faltan: number | null;      // 0 si ya hay para 2 semanas
  avisa: boolean;             // false: fuera de «Productos con menos de 2 semanas» (minis y vapers, `stock_excluidos`)
}

export interface ResultadoR4 {
  /** Solo los que están por debajo de 2 semanas, de menos a más semanas. */
  productos: ProductoCobertura[];
  /** Datos que no se han podido calcular (nunca se inventan). */
  avisos: string[];
  /** Todos, también los que tienen para más de 2 semanas: de menos a más semanas y, al final, lo que no se vende o no tiene recuento. */
  todos: ProductoPrevision[];
}

const SEMANAS = 2;
const numero = (c: number) => c / 100;
const faltan = (total: number, necesidad: number) => divisionArriba(Math.max(SEMANAS * necesidad - total, 0), 100);

/** La app lo dice. Con la hoja: gramos si algún formato va en gramos o si no tiene formatos ni tiendas (la materia prima). */
const esMateriaPrima = (p: Producto) => p.materiaPrima ?? (p.formatos.length === 0 && !p.conTiendas);
const unidadDe = (p: Producto): Unidad =>
  p.unidad ?? (esMateriaPrima(p) || p.formatos.some((f) => /\d\s*g/i.test(f.formato)) ? "g" : "unidades");

/** Cobertura de cada producto; `excluidos`: los de `stock_excluidos` (minis y vapers), por nombre de producto. */
export function calcularCobertura(
  d: Pick<DatosHoja, "productos" | "variedades"> & Partial<Pick<DatosHoja, "origen" | "rotan" | "categorias">>,
  excluidos: { producto: string }[],
): ResultadoR4 {
  const r: ResultadoR4 = { productos: [], avisos: [], todos: [] };
  // T-0024 · parte B: con los datos de la app, los avisos hablan de la app.
  const donde = d.origen === "app" ? "la app" : "PRINCIPAL";
  if (!d.productos.some((p) => p.total !== undefined)) {
    r.avisos.push("No encuentro las columnas «LO QUE HAY EN TOTAL» y «1 SEMANA NECESIDADES» en PRINCIPAL.");
    return r;
  }
  const fuera = new Set(excluidos.map((e) => norm(e.producto)));
  const categoria = new Map<string, string>();
  for (const v of d.variedades.INVERNADERO) categoria.set(norm(v), "Invernadero");
  for (const v of d.variedades.INDOOR) categoria.set(norm(v), "Indoor");
  // Con la app (T-0024 · parte B): las categorías que se producen por categoría, con su nombre del catálogo.
  for (const [linea, variedades] of Object.entries(d.rotan ?? {})) {
    for (const v of variedades) categoria.set(norm(v), d.categorias?.[linea] ?? linea);
  }

  // Grupos: cada bloque de PRINCIPAL con total y necesidad (lo que se reparte, la materia prima y cualquier consumible;
  // decisión del propietario, 23/11/2026, Tarea 44), o su categoría.
  const grupos = new Map<string, { nombre: string; orden: number; total: number; necesidad: number; malos: string[]; unidad: Unidad; tipo: ProductoPrevision["tipo"]; avisa: boolean }>();
  for (const p of d.productos) {
    const nombre = p.nombre.trim();
    const avisa = !fuera.has(norm(nombre));
    // Lo excluido no suma en su categoría: va suelto.
    const clave = (avisa ? categoria.get(norm(nombre)) : undefined) ?? nombre;
    const g = grupos.get(clave) ?? {
      nombre: clave, orden: p.orden, total: 0, necesidad: 0, malos: [], unidad: unidadDe(p),
      tipo: esMateriaPrima(p) ? "materia_prima" as const : "producto" as const, avisa,
    };
    grupos.set(clave, g);
    const total = centesimas(p.total ?? "");
    const necesidad = centesimas(p.necesidad ?? "");
    if (total === null || necesidad === null) g.malos.push(`${nombre}: ${d.origen === "app" ? "sin recuento" : "dato vacío o no válido"}`);
    else if (total < 0) g.malos.push(`${nombre}: el total es negativo (${p.total})`);
    else if (necesidad < 0) g.malos.push(`${nombre}: la necesidad es negativa (${p.necesidad})`);
    else {
      g.total += total;
      g.necesidad += necesidad;
    }
  }

  for (const g of [...grupos.values()].sort((a, b) => a.orden - b.orden)) {
    const fila = { producto: g.nombre, tipo: g.tipo, unidad: g.unidad, avisa: g.avisa };
    if (g.malos.length > 0) {
      if (g.avisa) r.avisos.push(`No puedo calcular ${g.nombre} en ${donde} (${g.malos.join("; ")}).`);
      r.todos.push({ ...fila, total: null, necesidad_semana: null, semanas: null, faltan: null });
      continue;
    }
    const semanas = g.necesidad === 0 ? null : Math.floor((10 * g.total) / g.necesidad) / 10;
    r.todos.push({ ...fila, total: numero(g.total), necesidad_semana: numero(g.necesidad), semanas, faltan: faltan(g.total, g.necesidad) });
    if (!g.avisa || semanas === null || g.total >= SEMANAS * g.necesidad) continue;
    r.productos.push({
      producto: g.nombre, formato: "", total: numero(g.total), necesidad_semana: numero(g.necesidad), semanas,
      motivo: `Hay ${textoNumero(g.total)} en total y se necesitan ${textoNumero(g.necesidad)} a la semana: ` +
        `da para ${String(semanas).replace(".", ",")} semanas.`,
      faltan: faltan(g.total, g.necesidad), unidad: g.unidad,
    });
  }
  r.productos.sort((a, b) => a.semanas - b.semanas);
  r.todos.sort((a, b) => (a.semanas ?? Infinity) === (b.semanas ?? Infinity) ? 0 : (a.semanas ?? Infinity) - (b.semanas ?? Infinity));
  return r;
}

type Rpc = <T = unknown>(nombre: string, args: Record<string, unknown>) => Promise<T>;

/**
 * Guarda la cobertura con la lectura de la hoja (lecturas_sheets.cobertura), para
 * el panel (estado_actual.cobertura_baja). Si falla, no para el reparto ni el
 * stock: el panel enseña la última que haya.
 */
export async function guardarCobertura(
  rpc: Rpc, lectura: string, datos: Parameters<typeof calcularCobertura>[0], excluidos: { producto: string }[],
): Promise<void> {
  try {
    await rpc("servidor_guardar_cobertura", { p_lectura: lectura, p_cobertura: calcularCobertura(datos, excluidos) });
  } catch (e) {
    console.error(e);
  }
}
