// R1 · Lectura del texto del reparto o del envío (REGLAS_CALCULO.md §2). Código puro.

import type { Producto } from "./hoja.ts";
import { centesimas, norm } from "./normalizar.ts";

export interface Destino {
  id: string;
  nombre: string;
  alias: string[];
}

export interface EntradaCatalogo {
  producto: string;
  formato: string;
  almacen: string;
  orden: number;
}

export type Clase = "cabecera" | "sale" | "tienda" | "producto" | "peticion" | "vacia" | "no_reconocida";

export interface Linea {
  num: number;
  texto: string;
  clase: Clase;
  destino_id?: string;
  sale?: "operario" | "administracion";   // línea SALE: reconocida
  cantidad?: number;
  producto?: string;
  formato?: string;
  error?: string;
  mensaje?: string;
}

export interface ElementoProduccion {
  producto: string;
  formato: string;
  pedido: number;
  en_almacen: number;          // disponible para este cálculo (ya descontado lo apartado)
  apartado_reparto: number;    // envío y reposición extra con el stock de la app: lo comprometido
  faltan: number;
  aviso: string | null;
  orden: number;
  /** R1e (solo reparto): hay que hacerlo y no hay granel. Se resuelve en la producción (sin_granel.ts). */
  sin_granel?: true;
  para?: { destino_id: string; destino: string; pedido: number; faltan: number }[];
  tiendas_con_stock?: { destino_id: string; destino: string; cajas: number }[];
}

export interface Bolsa {
  destino_id: string;
  destino: string;
  items: { producto: string; formato: string; cantidad: number; orden: number }[];
}

export type Estado = "aceptado" | "con_errores" | "falta_sale" | "fecha_no_es_hoy";

export interface ResultadoR1 {
  estado: Estado;
  lineas: Linea[];
  errores: Linea[];
  sale: "operario" | "administracion" | null;
  /** Lo que dice la línea SALE: del texto, aunque mande el desplegable (para anotar si no coinciden). */
  saleTexto: "operario" | "administracion" | "contradictoria" | null;
  fecha: { dia: number; mes: number } | null;
  produccion: ElementoProduccion[];
  bolsas: Bolsa[];
}

/** Catálogo de PRINCIPAL: una entrada por producto y formato (y los productos sin formato). */
export function catalogo(productos: Producto[]): { entradas: EntradaCatalogo[]; ambiguas: string[] } {
  const entradas: EntradaCatalogo[] = [];
  for (const p of productos) {
    if (p.formatos.length > 0) {
      p.formatos.forEach((f, i) =>
        entradas.push({ producto: p.nombre.trim(), formato: f.formato, almacen: f.almacen, orden: p.orden * 100 + i })
      );
    } else if (p.conTiendas) {
      entradas.push({ producto: p.nombre.trim(), formato: "", almacen: p.granel, orden: p.orden * 100 });
    }
  }
  const vistas = new Map<string, number>();
  for (const e of entradas) vistas.set(norm(e.producto + e.formato), (vistas.get(norm(e.producto + e.formato)) ?? 0) + 1);
  const ambiguas = [...vistas.entries()].filter(([, n]) => n > 1).map(([k]) => k);
  return { entradas, ambiguas };
}

const MENSAJES: Record<string, (l: Linea) => string> = {
  LINEA_NO_RECONOCIDA: (l) => `Línea ${l.num}: no entiendo "${l.texto.trim()}". Corrígela o pregunta a Administración.`,
  PRODUCTO_DESCONOCIDO: (l) => `Línea ${l.num}: "${l.texto.trim()}" no está en el catálogo.`,
  PRODUCTO_SIN_TIENDA: (l) => `Línea ${l.num}: falta la tienda antes de esta línea.`,
  CANTIDAD_NO_VALIDA: (l) => `Línea ${l.num}: la cantidad debe ser 1 o más.`,
  SALE_CONTRADICTORIA: () => "Hay dos líneas SALE: distintas.",
  REPARTO_VACIO: () => "No hay ninguna línea de producto.",
};

function conError(l: Linea, codigo: string): Linea {
  l.error = codigo;
  l.mensaje = MENSAJES[codigo](l);
  return l;
}

/** `extra` (T-0039): la reposición extra a una tienda, sin línea SALE, como el envío. */
export type TipoReparto = "reparto" | "envio" | "extra";

export interface OpcionesR1 {
  tipo: TipoReparto;
  hoy: { dia: number; mes: number };
  sale?: "operario" | "administracion" | null;   // desplegable «¿Quién sale?»: manda sobre la línea SALE: (v1.20)
  confirmarFecha?: boolean;
  /**
   * Solo en el envío y en la reposición extra, con el stock de la app (T-0039): las cajas
   * comprometidas que aún no han salido del almacén, que se apartan antes de calcular.
   * En negativo, las que vuelven (un envío ya preparado que se corrige).
   */
  apartadoReparto?: { producto: string; formato: string; pedido: number }[];
  /** Un reparto sin productos vale si lleva pedidos de cliente para recoger en tienda (Tarea 14). */
  permitirVacio?: boolean;
}

export function analizarReparto(
  texto: string,
  cat: EntradaCatalogo[],
  destinos: Destino[],
  op: OpcionesR1,
): ResultadoR1 {
  const porClave = new Map<string, EntradaCatalogo[]>();
  for (const e of cat) {
    const k = norm(e.producto + e.formato);
    porClave.set(k, [...(porClave.get(k) ?? []), e]);
  }
  const porAlias = new Map<string, Destino>();
  for (const d of destinos) for (const a of d.alias) porAlias.set(norm(a), d);

  const lineas: Linea[] = [];
  const errores: Linea[] = [];
  const sales = new Set<"operario" | "administracion">();
  let fecha: { dia: number; mes: number } | null = null;
  let destino: Destino | null = null;
  const pedidos = new Map<string, { e: EntradaCatalogo; cantidad: number }>();
  const bolsas = new Map<string, Bolsa>();
  let productos = 0;

  texto.split(/\r?\n/).forEach((original, i) => {
    const t = original.trim();
    const l: Linea = { num: i + 1, texto: original, clase: "no_reconocida" };
    lineas.push(l);
    let m: RegExpExecArray | null;

    if (t === "") {
      l.clase = "vacia";
    } else if ((m = /^(?:REPARTO|ENV[IÍ]O|REPOSICI[OÓ]N EXTRA)\s+(\d{1,2})\/(\d{1,2})$/i.exec(t))) {
      l.clase = "cabecera";
      fecha = { dia: Number(m[1]), mes: Number(m[2]) };
    } else if ((m = /^SALE\s*:(.*)$/i.exec(t))) {
      l.clase = "sale";
      const v = norm(m[1]);
      if (v === "ALMACÉN" || v === "ALMACEN") l.sale = "operario";
      else if (v === "YO") l.sale = "administracion";
      if (l.sale) sales.add(l.sale);
    } else if ((m = /^ADEM[AÁ]S\s*:(.*)$/i.exec(t))) {
      // Peticiones especiales de la tienda (R1d): no cuentan como stock ni van a producción.
      if (destino === null || m[1].trim() === "") {
        errores.push(conError(l, "LINEA_NO_RECONOCIDA"));
      } else {
        l.clase = "peticion";
        l.destino_id = destino.id;
      }
    } else if ((m = /^(\d+)\s*[xX]\s*(.+)$/.exec(t))) {
      l.clase = "producto";
      productos++;
      const cantidad = Number(m[1]);
      const candidatas = porClave.get(norm(m[2])) ?? [];
      l.cantidad = cantidad;
      if (candidatas.length !== 1) {
        errores.push(conError(l, "PRODUCTO_DESCONOCIDO"));
      } else if (cantidad < 1) {
        errores.push(conError(l, "CANTIDAD_NO_VALIDA"));
      } else if (destino === null) {
        errores.push(conError(l, "PRODUCTO_SIN_TIENDA"));
      } else {
        const e = candidatas[0];
        l.producto = e.producto;
        l.formato = e.formato;
        l.destino_id = destino.id;
        const k = norm(e.producto + e.formato);
        pedidos.set(k, { e, cantidad: (pedidos.get(k)?.cantidad ?? 0) + cantidad });
        const bolsa = bolsas.get(destino.id) ?? { destino_id: destino.id, destino: destino.nombre, items: [] };
        bolsas.set(destino.id, bolsa);
        const item = bolsa.items.find((x) => x.producto === e.producto && x.formato === e.formato);
        if (item) item.cantidad += cantidad;
        else bolsa.items.push({ producto: e.producto, formato: e.formato, cantidad, orden: e.orden });
      }
    } else if (porAlias.has(norm(t))) {
      l.clase = "tienda";
      destino = porAlias.get(norm(t))!;
      l.destino_id = destino.id;
    } else {
      errores.push(conError(l, "LINEA_NO_RECONOCIDA"));
    }
  });

  if (op.tipo === "reparto" && sales.size > 1 && !op.sale) {
    errores.push(conError({ num: 0, texto: "", clase: "sale" }, "SALE_CONTRADICTORIA"));
  }
  if (productos === 0 && !op.permitirVacio) errores.push(conError({ num: 0, texto: "", clase: "vacia" }, "REPARTO_VACIO"));

  const saleTexto = op.tipo !== "reparto" ? null : sales.size === 1 ? [...sales][0] : sales.size > 1 ? "contradictoria" : null;
  const sale = op.tipo !== "reparto" ? null : (op.sale ?? (sales.size === 1 ? [...sales][0] : null));
  const f = fecha as { dia: number; mes: number } | null;

  const apartados = new Map<string, number>();
  if (op.tipo !== "reparto") {
    for (const a of op.apartadoReparto ?? []) {
      const k = norm(a.producto + a.formato);
      apartados.set(k, (apartados.get(k) ?? 0) + a.pedido);
    }
  }

  const produccion: ElementoProduccion[] = [...pedidos.values()]
    .sort((a, b) => a.e.orden - b.e.orden)
    .map(({ e, cantidad }) => {
      const c = centesimas(e.almacen);
      let aviso: string | null = null;
      let enAlmacen = 0;
      if (c === null) aviso = "Dato de almacén vacío en PRINCIPAL: se cuenta como 0.";
      else if (c < 0) aviso = "Dato de almacén negativo en PRINCIPAL: se cuenta como 0.";
      else enAlmacen = Math.floor(c / 100);
      const apartado = apartados.get(norm(e.producto + e.formato)) ?? 0;
      const disponible = Math.max(0, enAlmacen - apartado);
      return {
        producto: e.producto, formato: e.formato, pedido: cantidad, en_almacen: disponible,
        apartado_reparto: apartado, faltan: Math.max(0, cantidad - disponible), aviso, orden: e.orden,
      };
    });

  let estado: Estado = "aceptado";
  if (errores.length > 0) estado = "con_errores";
  else if (op.tipo === "reparto" && sale === null) estado = "falta_sale";
  else if (f && (f.dia !== op.hoy.dia || f.mes !== op.hoy.mes) && !op.confirmarFecha) estado = "fecha_no_es_hoy";

  return { estado, lineas, errores, sale, saleTexto, fecha: f, produccion, bolsas: [...bolsas.values()] };
}
