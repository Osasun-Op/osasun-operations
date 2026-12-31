// Funciones del servidor del reparto con lista (CONTRATOS.md §3.13 y §3.14):
// `catalogo` y `guardar_reparto`. La lógica va aquí, con la lectura de la hoja
// y las llamadas a la base de datos recibidas desde fuera, para poder probarla
// sin red (reparto_lista_test.ts). Los index.ts solo la conectan.

import { excluidosDe, leerStockAlmacen } from "./app.ts";
import type { Pestanas, ResultadoLectura } from "./google.ts";
import type { Destino, TipoReparto } from "./r1.ts";
import { prepararReparto, referencias, validarLineas, validarPeticiones } from "./lista.ts";
import { type Cajas, listaPedido } from "./pedidos.ts";
import { guardarCobertura } from "./r4.ts";
import { limiteAlmacen, marcarSinGranel, sinGranelEnvio } from "./sin_granel.ts";

export interface Dependencias {
  rpc: <T = unknown>(nombre: string, args: Record<string, unknown>) => Promise<T>;
  leer: (documento: string, pestanas: Pestanas) => Promise<ResultadoLectura>;
  huella: (tipo: string, texto: string) => Promise<string>;
  ahora?: () => Date;
}

interface DestinoCtx extends Destino {
  codigo: string;
}

interface Contexto {
  error?: { codigo: string; mensaje: string };
  rol: string;
  jornada_id: string | null;
  dia: number;
  mes: number;
  fecha: string;
  destinos: DestinoCtx[];
  config: {
    sheets_documento_id: string;
    sheets_pestanas: Pestanas;
    destinos_reparto?: { reparto: string[]; envio: string[] };
    stock_excluidos?: { producto: string; formato: string; motivo: string }[];
  };
  /**
   * Pedidos de cliente para recoger en tienda que esperan. `envio_destino_id` (Tarea 30c): el destino del envío que
   * los lleva (GIPUZKOA para Donosti y Rentería); null si van en el reparto.
   */
  pedidos_tienda?: { id: string; cliente: string; destino_id: string; lineas: Cajas[]; envio_destino_id?: string | null }[];
  /** Lo que aún no ha salido del almacén (R1c). Las reposiciones extra van dentro de `reparto` (T-0039). */
  comprometido?: { reparto?: Cajas[]; envio?: Cajas[]; pedidos_tienda?: Cajas[]; pedidos_nacex?: Cajas[] };
  /** El reparto y el envío aceptados hoy. */
  repartos?: { envio?: { resultado?: { produccion?: { producto: string; formato?: string; pedido: number }[] } } | null };
  /** Tarea 30c: las tiendas que se pueden elegir en «Pedido de cliente» (también las que reciben por envío). */
  tiendas_pedido?: { id: string; codigo: string; nombre: string; va_en: "reparto" | "envio" }[];
}

type Respuesta = Record<string, unknown>;

const error = (codigo: string, mensaje: string, extra: Record<string, unknown> = {}): Respuesta =>
  ({ error: { codigo, mensaje, ...extra } });

const errorHoja = (l: Extract<ResultadoLectura, { ok: false }>) =>
  error(l.codigo, l.codigo === "SHEETS_NO_DISPONIBLE"
    ? "No puedo leer la hoja de stock ahora. Vuelve a intentarlo en un minuto; si sigue, avisa a Administración."
    : "La hoja de stock ha cambiado de forma. Avisa a Administración.", { detalle: l.detalle });

/**
 * Tiendas que se pueden elegir y su orden, el de las hojas de tienda de STOCK
 * OSASUN (configuración `destinos_reparto`): reparto BILBAO, ALGORTA, BARAKALDO,
 * BASAURI, PORTU; envío GIPUZKOA, DURANGO. Donosti y Rentería no entran.
 */
export const tiendasDe = (ctx: Pick<Contexto, "destinos" | "config">, tipo: "reparto" | "envio") =>
  (ctx.config.destinos_reparto?.[tipo] ?? [])
    .map((codigo) => ctx.destinos.find((d) => d.codigo === codigo))
    .filter((d): d is DestinoCtx => d !== undefined);

/** Pedidos de cliente para recoger en tienda del reparto de hoy, en las tiendas del reparto. */
const pedidosDelReparto = (ctx: Pick<Contexto, "pedidos_tienda">, destinos: Destino[]) => {
  const enLista = new Set(destinos.map((x) => x.id));
  return (ctx.pedidos_tienda ?? []).filter((p) => !p.envio_destino_id && enLista.has(p.destino_id));
};

/** Tarea 30c: pedidos de las tiendas que reciben por envío, que van en el envío a su destino (Gipuzkoa, Durango). */
const pedidosDelEnvio = (ctx: Pick<Contexto, "pedidos_tienda">, destinos: Destino[]) => {
  const enLista = new Set(destinos.map((x) => x.id));
  return (ctx.pedidos_tienda ?? []).filter((p) => !!p.envio_destino_id && enLista.has(p.envio_destino_id));
};

/**
 * T-0039 · Las cajas del almacén que no están libres para un envío o una reposición extra. En el envío no cuenta el que
 * se corrige: se vuelve a calcular entero; si ya estaba preparado, sus cajas vuelven (en negativo).
 */
function comprometidoPara(tipo: "envio" | "extra", ctx: Pick<Contexto, "comprometido" | "repartos">): Cajas[] {
  const c = ctx.comprometido ?? {};
  const otros = [...(c.reparto ?? []), ...(c.pedidos_tienda ?? []), ...(c.pedidos_nacex ?? [])];
  if (tipo === "extra") return [...otros, ...(c.envio ?? [])];
  if ((c.envio ?? []).length > 0) return otros;
  const salidas = ctx.repartos?.envio?.resultado?.produccion ?? [];
  return [...otros, ...salidas.map((x) => ({ producto: x.producto, formato: x.formato ?? "", cantidad: -x.pedido }))];
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** catalogo(): tiendas y referencias de PRINCIPAL, con su categoría. */
export async function catalogoDe(d: Dependencias, persona: string): Promise<Respuesta> {
  const ctx = await d.rpc<Contexto>("servidor_preparar", { p_persona: persona });
  if (ctx.error) return ctx as unknown as Respuesta;
  const lectura = await leerStockAlmacen(d.rpc, () => d.leer(ctx.config.sheets_documento_id, ctx.config.sheets_pestanas));
  if (!lectura.ok) return errorHoja(lectura);
  const { referencias: lista, ambiguas } = referencias(lectura.datos);
  if (ambiguas.length > 0) {
    return error("CATALOGO_AMBIGUO", "Hay nombres repetidos en PRINCIPAL. Avisa a Administración.", { claves: ambiguas });
  }
  const tienda = (x: DestinoCtx) => ({ id: x.id, codigo: x.codigo, nombre: x.nombre });
  const reparto = tiendasDe(ctx, "reparto");
  return {
    tiendas: {
      reparto: reparto.map(tienda),
      envio: tiendasDe(ctx, "envio").map(tienda),
      // Tarea 30c: para «Pedido de cliente», las del reparto y las que reciben por envío.
      pedido: ctx.tiendas_pedido ?? reparto.map((x) => ({ ...tienda(x), va_en: "reparto" as const })),
    },
    productos: lista,
    // Pedidos de cliente para recoger en tienda que van en el reparto de hoy:
    // en «Preparar reparto», marcados y fijos en su tienda (Tarea 14).
    pedidos_cliente: pedidosDelReparto(ctx, reparto).map((p) => {
      const destino = reparto.find((x) => x.id === p.destino_id)!.nombre;
      return { id: p.id, cliente: p.cliente, destino_id: p.destino_id, destino, lineas: p.lineas,
               texto: `Pedido de ${p.cliente} a tienda de ${destino}` };
    }),
    datos_leidos_en: (d.ahora?.() ?? new Date()).toISOString(),
  };
}

/** guardar_reparto(id_cliente, tipo, sale?, lineas, peticiones?): calcula y guarda el reparto, el envío o la reposición extra. */
export async function guardarRepartoDe(d: Dependencias, persona: string, cuerpo: Record<string, unknown>): Promise<Respuesta> {
  const pedido = cuerpo.tipo ?? "reparto";
  const tipo: TipoReparto | null = pedido === "reparto" || pedido === "envio" || pedido === "extra" ? pedido : null;
  const idCliente = typeof cuerpo.id_cliente === "string" && UUID.test(cuerpo.id_cliente) ? cuerpo.id_cliente : null;
  if (!tipo || !idCliente) return error("DATOS_NO_VALIDOS", "Faltan datos del reparto (tipo o id_cliente).");
  const sale = cuerpo.sale === "operario" || cuerpo.sale === "administracion" ? cuerpo.sale : null;
  if (tipo === "reparto" && !sale) {
    return error("FALTA_SALE", "¿Quién sale hoy?", { opciones: ["operario", "administracion"] });
  }

  const ctx = await d.rpc<Contexto>("servidor_preparar", { p_persona: persona });
  if (ctx.error) return ctx as unknown as Respuesta;
  if (!ctx.jornada_id) return error("SIN_JORNADA", "Hoy no hay jornada en el almacén.");

  // Reintento de la misma petición: el mismo resultado, sin volver a calcular.
  const previo = await d.rpc<Respuesta | null>("servidor_reparto_por_id_cliente", { p_id_cliente: idCliente });
  if (previo) {
    return { ...previo, ya_guardado: true,
             aviso: { codigo: "REPARTO_YA_GUARDADO", mensaje: "Este reparto ya estaba guardado." } };
  }

  // T-0024 · parte B: con el ajuste del almacén en true, el stock de la app (sin leer la hoja).
  const lectura = await leerStockAlmacen(d.rpc, () => d.leer(ctx.config.sheets_documento_id, ctx.config.sheets_pestanas));
  const lecturaId = await d.rpc<string>("servidor_guardar_lectura", {
    p_persona: persona, p_motivo: tipo === "envio" ? "envio" : "reparto", p_correcto: lectura.ok,
    p_error: lectura.ok ? null : `${lectura.codigo}: ${lectura.detalle}`,
    p_datos: lectura.ok ? lectura.datos : {},
  });
  if (!lectura.ok) return errorHoja(lectura);
  // R4: la cobertura de esta lectura, para el panel de Administración.
  await guardarCobertura(d.rpc, lecturaId, lectura.datos, excluidosDe(lectura.datos, ctx.config.stock_excluidos));

  const { entradas, ambiguas } = referencias(lectura.datos);
  if (ambiguas.length > 0) {
    return error("CATALOGO_AMBIGUO", "Hay nombres repetidos en PRINCIPAL. Avisa a Administración.", { claves: ambiguas });
  }
  // T-0039: la reposición extra va a las tiendas del reparto (las de cerca); las demás reciben por envío.
  const destinos = tiendasDe(ctx, tipo === "envio" ? "envio" : "reparto");
  // Un pedido para recoger en tienda activa el reparto: puede ir solo, sin productos. Los de las tiendas que
  // reciben por envío (Tarea 30c) van en el envío a su destino, pero no lo activan.
  const pedidosReparto = tipo === "reparto" ? pedidosDelReparto(ctx, destinos) : [];
  const activanReparto = pedidosReparto.length > 0;
  const v = validarLineas(cuerpo.lineas, entradas, destinos, activanReparto);
  if (!v.ok) return error(v.codigo, v.mensaje, v.detalle);
  // En el envío, solo los pedidos de los destinos a los que va (Gipuzkoa, Durango o los dos).
  const pedidos = tipo !== "envio" ? pedidosReparto
    : pedidosDelEnvio(ctx, destinos.filter((x) => v.lineas.some((l) => l.destino_id === x.id)));
  const pv = validarPeticiones(cuerpo.peticiones, destinos);
  if (!pv.ok) return error("DATOS_NO_VALIDOS", pv.mensaje, pv.detalle);

  if (tipo === "extra" && new Set([...v.lineas, ...pv.peticiones].map((l) => l.destino_id)).size > 1) {
    return error("DATOS_NO_VALIDOS", "Una reposición extra va a una sola tienda. Haz una para cada tienda.");
  }

  // T-0039: en el envío y en la reposición extra, con el stock de la app, no se cuenta con lo que ya está comprometido.
  const conLimite = tipo !== "reparto" && lectura.datos.origen === "app";
  const comprometido = conLimite ? comprometidoPara(tipo, ctx) : [];
  const { texto, r } = prepararReparto({
    tipo, hoy: { dia: ctx.dia, mes: ctx.mes }, sale, lineas: v.lineas, destinos, peticiones: pv.peticiones,
    // R1c (v1.58, Tarea 29d): «Calcular» usa la cifra de almacén de la hoja leída ahora, tal cual. Sin sumar lo
    // producido ni restar lo salido desde el recuento, y sin apartar lo de otro reparto, envío o pedido.
    entradas,
    apartadoReparto: comprometido.map((c) => ({ producto: c.producto, formato: c.formato, pedido: c.cantidad })),
    permitirVacio: activanReparto,
  });
  // R1e: lo que hay que hacer sin granel se resuelve en la producción (quitarlo o de otra tienda). De otra tienda, solo
  // de las que tienen bolsa en este reparto: productos, peticiones especiales o pedidos de cliente (Tarea 45).
  const conBolsa = [...r.bolsas.map((b) => b.destino_id), ...pv.peticiones.map((p) => p.destino_id),
                    ...pedidos.map((p) => p.destino_id)];
  const produccion = tipo === "reparto" ? marcarSinGranel(r.produccion, r.bolsas, lectura.datos, destinos, conBolsa) : r.produccion;
  if (r.estado !== "aceptado") {
    return error("REPARTO_NO_CALCULADO", "No se ha podido calcular el reparto. Avisa a Administración.",
                 { estado: r.estado, lineas: r.errores.map((l) => ({ num: l.num, texto: l.texto, error: l.error })) });
  }
  // R1e en el envío: lo que hay que hacer sin granel no se guarda; la pantalla
  // ofrece «Dejarlo en N» o «Quitarlo» y vuelve a calcular.
  // T-0039: con el stock de la app, tampoco lo que pasa del máximo (cajas hechas + las que salen del granel).
  if (tipo !== "reparto") {
    const sinGranel = conLimite ? limiteAlmacen(r.bolsas, lectura.datos, destinos, comprometido)
      : sinGranelEnvio(r.produccion, r.bolsas, lectura.datos, destinos);
    if (sinGranel.length > 0) {
      return error("SIN_GRANEL", sinGranel.map((x) => x.mensaje).join("\n"), { referencias: sinGranel });
    }
  }

  const comun = {
    p_persona: persona, p_jornada: ctx.jornada_id, p_texto: texto, p_huella: await d.huella(tipo, texto),
    p_fecha_texto: ctx.fecha, p_lectura: lecturaId, p_lineas: r.lineas, p_produccion: produccion, p_bolsas: r.bolsas,
  };
  // T-0039: la reposición extra es siempre una nueva (no sustituye a la anterior): puede haber varias el mismo día.
  const guardado = tipo === "extra"
    ? await d.rpc<Respuesta>("servidor_guardar_reposicion_extra", { ...comun, p_id_cliente: idCliente })
    : await d.rpc<Respuesta>("servidor_guardar_reparto", { ...comun, p_tipo: tipo, p_sale: r.sale, p_aceptado: true });
  if (guardado.error) return guardado;

  // Peticiones especiales (R1d): en la bolsa de su tienda, sin tocar producción
  // ni stock. También si el reparto no cambia, por si la llamada anterior se cortó.
  const { peticiones } = await d.rpc<{ peticiones: unknown[] }>("servidor_guardar_peticiones", {
    p_persona: persona, p_reparto: guardado.reparto_id, p_peticiones: pv.peticiones,
  });

  // Pedidos de cliente para recoger en tienda (R1b): van en este reparto (o, los de
  // las tiendas que reciben por envío, en este envío; Tarea 30c), con su tarea y su
  // caja aparte («coge / haz» al salir la tarea). También si el reparto no cambia,
  // para no perder un pedido si la llamada anterior se cortó.
  let pedidosCliente: unknown[] = [];
  if (pedidos.length > 0) {
    const asignados = await d.rpc<{ pedidos: unknown[] }>("servidor_asignar_pedidos", {
      p_persona: persona, p_reparto: guardado.reparto_id,
      p_pedidos: pedidos.map((p) => ({ pedido_id: p.id, elementos: listaPedido(p.lineas, entradas, lectura.datos.categorias) })),
    });
    pedidosCliente = asignados.pedidos ?? [];
  }
  await d.rpc("servidor_reparto_anotar_id_cliente", { p_reparto: guardado.reparto_id, p_id_cliente: idCliente });
  // El texto lo da la base de datos: con lo decidido en la producción (R1e) ya aplicado.
  const textoWhatsapp = typeof guardado.texto_whatsapp === "string" ? guardado.texto_whatsapp : texto;
  // Con el mismo reparto, «Calcular» también recalcula con la hoja de ahora (Tarea 23):
  // la base de datos lo sustituye conservando lo hecho; ya no hay «sin cambios».
  return { ...guardado, texto_whatsapp: textoWhatsapp, peticiones, pedidos_cliente: pedidosCliente };
}
