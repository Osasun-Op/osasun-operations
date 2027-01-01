// T-0024 · parte B: el stock del almacén de la app en lugar de la hoja (REGLAS_CALCULO.md §7.6).
// Con el ajuste del almacén stock_almacen_activo en true, `servidor_stock_app` da lo que hoy se lee de PRINCIPAL,
// CONTEO DE CAJAS TOTAL y ALMACEN, con los nombres del catálogo y las cifras de la app. Aquí se pone en la misma forma
// (DatosHoja), así R1, R3, R4, sin granel y los pedidos no cambian, ni lo que reciben las pantallas. Con false, se lee
// la hoja como siempre.

import type { ResultadoLectura } from "./google.ts";
import type { Conteo, DatosHoja, Producto } from "./hoja.ts";
import { norm } from "./normalizar.ts";

type Numero = number | null;

export interface DatosApp {
  activo: boolean;
  a_las?: string;
  productos?: {
    nombre: string;
    categoria: string;
    granel: Numero;
    total: Numero;
    necesidad: Numero;
    formatos: {
      formato: string; gramos: Numero; almacen: Numero; consumo: Numero; tiendas: Record<string, number>; en_camino?: number;
    }[];
  }[];
  materias_primas?: { nombre: string; gramos: Numero; necesidad: Numero }[];
  conteo?: {
    producto: string;
    categoria: string;
    por_categoria: boolean;
    formato: string;
    consumo: Numero;
    cajas: Numero;          // las del almacén
    total?: Numero;         // almacén + tiendas + en camino
    contador?: Numero;      // total − una semana de ventas (como «CAJAS TOTALES HECHAS»)
    variedades?: { producto: string }[];
  }[];
  excluidos?: { producto: string; formato: string; motivo: string }[];
}

type Rpc = <T = unknown>(nombre: string, args: Record<string, unknown>) => Promise<T>;

/** Un número de la app como lo da la hoja («12», «12.5», «-3»); sin dato, «». */
export const textoApp = (n: Numero | undefined): string =>
  n === null || n === undefined || !Number.isFinite(Number(n)) ? "" : String(Math.round(Number(n) * 100) / 100);

/** Los datos de la app en la forma de la hoja. */
export function hojaDeApp(a: DatosApp): DatosHoja {
  const productos: Producto[] = [];
  const categorias: Record<string, string> = {};
  let orden = 0;
  for (const p of a.productos ?? []) {
    productos.push({
      nombre: p.nombre,
      granel: textoApp(p.granel),
      formatos: p.formatos.map((f) => ({
        formato: f.formato,
        almacen: textoApp(f.almacen),
        tiendas: Object.fromEntries(Object.entries(f.tiendas ?? {}).map(([k, v]) => [k, textoApp(v)])),
      })),
      conTiendas: false,
      orden: ++orden,
      total: textoApp(p.total),
      necesidad: textoApp(p.necesidad),
      unidad: p.granel !== null || p.formatos.some((f) => f.gramos !== null) ? "g" : "unidades",
    });
    categorias[norm(p.nombre)] = p.categoria;
  }
  // La materia prima: sin formatos (no se reparte ni se produce), solo para R4.
  for (const m of a.materias_primas ?? []) {
    productos.push({
      nombre: m.nombre, granel: textoApp(m.gramos), formatos: [], conTiendas: false, orden: ++orden,
      total: textoApp(m.gramos), necesidad: textoApp(m.necesidad), unidad: "g", materiaPrima: true,
    });
  }
  const rotan: Record<string, string[]> = {};
  const conteo: Conteo[] = (a.conteo ?? []).map((c, i) => {
    if (c.por_categoria) {
      rotan[norm(c.producto)] = (c.variedades ?? []).map((v) => v.producto);
      categorias[norm(c.producto)] = c.categoria;
    }
    return {
      grupo: c.categoria, producto: c.producto, formato: c.formato,
      // R3 como la hoja (propietario, 22/12/2026): el contador es lo de todas partes menos una semana de ventas.
      contador: textoApp(c.contador), consumo: textoApp(c.consumo), orden: i + 1,
      ...(c.total === null || c.total === undefined ? {} : { total: textoApp(c.total) }),
    };
  });
  return {
    productos, conteo, categorias, variedades: { INVERNADERO: [], INDOOR: [] },
    origen: "app", rotan, excluidos: a.excluidos ?? [],
  };
}

/**
 * El stock del almacén: de la app si el ajuste está en true; si no, de la hoja (`leerHoja`). Una sola llamada a la
 * base de datos más; la hoja ni se lee con el ajuste en true. `args`: la producción para el stock pide
 * `p_para_producir`, que cuenta como hecho lo que alguien ya tiene en proceso (T-0030).
 */
export async function leerStockAlmacen(
  rpc: Rpc, leerHoja: () => Promise<ResultadoLectura>, args: Record<string, unknown> = {},
): Promise<ResultadoLectura> {
  const app = await rpc<DatosApp | null>("servidor_stock_app", args);
  if (!app?.activo) return await leerHoja();
  return { ok: true, datos: hojaDeApp(app) };
}

/** Las exclusiones del +35 % y de R4: las de la app (con los nombres del catálogo) o las de la configuración. */
export const excluidosDe = (
  datos: Pick<DatosHoja, "excluidos">, configuracion: { producto: string; formato: string; motivo: string }[] | undefined,
) => datos.excluidos ?? configuracion ?? [];
