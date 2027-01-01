// lista_stock (CONTRATOS.md §3.9): lista de producción para el stock del almacén
// (R3, cola de tiempo libre A). Se guarda en la
// tarea «Producción para el stock del almacén». Administración puede consultarla
// sin guardar nada. Con el stock de la app, la base de datos la pide cada vez que
// llega la tarea (T-0031, motor.pedir_lista_stock); con la hoja, una vez por turno.

import { excluidosDe, leerStockAlmacen } from "../_compartido/app.ts";
import { leerStock, type Pestanas } from "../_compartido/google.ts";
import { ajustesStock, calcularStock, type ConfigR3, textosFaltas } from "../_compartido/r3.ts";
import { guardarCobertura } from "../_compartido/r4.ts";
import type { Cajas } from "../_compartido/pedidos.ts";
import { CORS, error, quienLlama, responder, rpc } from "../_compartido/servidor.ts";

interface Contexto {
  error?: { codigo: string; mensaje: string };
  rol: string;
  jornada_id: string | null;
  turno: string;
  config: {
    sheets_documento_id: string;
    sheets_pestanas: Pestanas;
    stock_objetivo_pct: number;
    stock_excluidos: ConfigR3["excluidos"];
  };
  stock: Record<string, unknown> | null;
  /** R1c: lo que va en camino a las tiendas (reparto hasta las 23:30, envío hasta las 11:59 del día siguiente). */
  comprometido?: { en_camino: Cajas[] };
  /** R1c: lo producido y lo salido del almacén desde el último recuento. */
  almacen?: { producido: Cajas[]; salido: Cajas[] };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const persona = await quienLlama(req, "lista_stock");
    if (!persona) return responder(error("NO_AUTENTICADO", "Tienes que iniciar sesión."), 401);

    const ctx = await rpc<Contexto>("servidor_preparar", { p_persona: persona });
    if (ctx.error) return responder(ctx);
    if (ctx.rol === "operario" && ctx.stock) {
      return responder({ tarea: ctx.stock, ya_calculado: true, lote: ctx.turno });
    }

    // T-0024 · parte B: con el ajuste del almacén en true, el stock de la app (sin leer la hoja).
    // T-0030: las referencias que alguien tiene en proceso cuentan como hechas; solo se recalcula lo libre.
    const lectura = await leerStockAlmacen(rpc, () => leerStock(
      Deno.env.get("GOOGLE_CUENTA_TECNICA"), ctx.config.sheets_documento_id, ctx.config.sheets_pestanas,
    ), { p_para_producir: true });
    const lecturaId = await rpc<string>("servidor_guardar_lectura", {
      p_persona: persona, p_motivo: "stock", p_correcto: lectura.ok,
      p_error: lectura.ok ? null : `${lectura.codigo}: ${lectura.detalle}`,
      p_datos: lectura.ok ? lectura.datos : {},
    });
    if (!lectura.ok) {
      return responder(error(lectura.codigo, lectura.codigo === "SHEETS_NO_DISPONIBLE"
        ? "No puedo leer el stock ahora: la lista de stock no está disponible. El resto de tareas sigue igual."
        : "La hoja de stock ha cambiado de forma: no hay lista de stock. Avisa a Administración.", { detalle: lectura.detalle }));
    }
    const excluidos = excluidosDe(lectura.datos, ctx.config.stock_excluidos);
    // R4: la cobertura de esta lectura, para el panel de Administración.
    await guardarCobertura(rpc, lecturaId, lectura.datos, excluidos);

    // R1c: con la hoja, lo producido y lo salido desde el recuento y lo que va en camino. Con la app (T-0024 · parte
    // B), las cajas son el stock del almacén de la app, que ya lo lleva todo (decisión del propietario, 22/12/2026).
    const ajustes = lectura.datos.origen === "app"
      ? []
      : ajustesStock(ctx.almacen ?? { producido: [], salido: [] }, ctx.comprometido?.en_camino ?? []);
    const r = calcularStock(lectura.datos, { porcentaje: Number(ctx.config.stock_objetivo_pct ?? 50), excluidos }, ajustes);
    const leidoEn = new Date().toISOString();

    if (ctx.rol !== "operario") {
      return responder({ lista: r.lista, faltas: textosFaltas(r), avisos: r.avisos, excluidos: r.excluidos, datos_leidos_en: leidoEn });
    }
    const guardado = await rpc<Record<string, unknown>>("servidor_guardar_stock", {
      p_persona: persona, p_jornada: ctx.jornada_id, p_lote: ctx.turno, p_lectura: lecturaId,
      p_lista: r.lista,
      // T-0031: lo que tiene poco granel va con su producto, para que el aviso sea uno por producto y día.
      p_faltas: [...r.faltas, ...r.granelCorto.map((g) => ({ producto: g.producto, texto: g.texto }))],
    });
    if (guardado.error) return responder(guardado);
    return responder({ ...guardado, lote: ctx.turno, faltas: textosFaltas(r), avisos: r.avisos, excluidos: r.excluidos, datos_leidos_en: leidoEn });
  } catch (e) {
    console.error(e);
    return responder(error("ERROR_INTERNO", "Algo ha fallado en el servidor. Vuelve a intentarlo; si sigue, avisa a Administración."), 500);
  }
});
