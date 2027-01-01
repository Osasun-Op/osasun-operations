// T-0024 · parte B (REGLAS_CALCULO.md §7.6, AP-01 a AP-14): el stock del almacén de la app en lugar de la hoja.
// Con el ajuste del almacén en false, todo igual (la hoja); con true, los mismos cálculos con los datos de la app y los
// nombres del catálogo, sin leer la hoja.
import { assertEquals } from "jsr:@std/assert@1";
import { type DatosApp, excluidosDe, hojaDeApp, leerStockAlmacen, textoApp } from "./app.ts";
import type { ResultadoLectura } from "./google.ts";
import { calcularStock } from "./r3.ts";
import { calcularCobertura } from "./r4.ts";
import { catalogoDe, type Dependencias, guardarRepartoDe } from "./reparto_lista.ts";
import { guardarPedidoClienteDe } from "./pedido_cliente.ts";
import { marcarSinGranel } from "./sin_granel.ts";

const tiendas = (bilbao: number, algorta = 0) => ({ BILBAO: bilbao, ALGORTA: algorta });

/** Un almacén pequeño de la app: Hash (granel) con 4 gr y 10 gr, una crema por unidad y dos variedades de invernadero. */
export const APP: DatosApp = {
  activo: true,
  a_las: "2026-12-23T09:00:00Z",
  productos: [
    { nombre: "Hash Uno", categoria: "Hash CBD", granel: 100, total: 100 + (11 + 3) * 4 + (2 + 1) * 10, necesidad: 41.75 * 4 + 2 * 10,
      formatos: [{ formato: "4 gr", gramos: 4, almacen: 11, consumo: 41.75, tiendas: tiendas(3) },
                 { formato: "10 gr", gramos: 10, almacen: 2, consumo: 2, tiendas: tiendas(1) }] },
    { nombre: "Hash Dos", categoria: "Hash CBD", granel: 0, total: 0, necesidad: 10,
      formatos: [{ formato: "4 gr", gramos: 4, almacen: 0, consumo: 2.5, tiendas: tiendas(0, 2) }] },
    { nombre: "Crema", categoria: "Aceites y cremas", granel: null, total: 9, necesidad: 3,
      formatos: [{ formato: "unidad", gramos: null, almacen: 5, consumo: 3, tiendas: tiendas(4) }] },
    { nombre: "Lemon", categoria: "Invernadero", granel: 300, total: 300, necesidad: 8,
      formatos: [{ formato: "4 gr", gramos: 4, almacen: 0, consumo: 2, tiendas: tiendas(0) }] },
    { nombre: "Haze", categoria: "Invernadero", granel: 0, total: 0, necesidad: 4,
      formatos: [{ formato: "4 gr", gramos: 4, almacen: 0, consumo: 1, tiendas: tiendas(0) }] },
    { nombre: "Minis", categoria: "Exterior", granel: 50, total: 50, necesidad: 30,
      formatos: [{ formato: "10 gr", gramos: 10, almacen: 1, consumo: 3, tiendas: tiendas(0) }] },
  ],
  materias_primas: [{ nombre: "Distillate", gramos: 400, necesidad: 250 }],
  conteo: [
    { producto: "Hash Uno", categoria: "Hash CBD", por_categoria: false, formato: "4 gr", consumo: 41.75, cajas: 11,
      total: 14, contador: 14 - 41.75 },
    { producto: "Hash Uno", categoria: "Hash CBD", por_categoria: false, formato: "10 gr", consumo: 2, cajas: 2, total: 3, contador: 1 },
    { producto: "Hash Dos", categoria: "Hash CBD", por_categoria: false, formato: "4 gr", consumo: 2.5, cajas: 0, total: 2, contador: -0.5 },
    { producto: "Invernadero", categoria: "Invernadero", por_categoria: true, formato: "4 gr", consumo: 3, cajas: 0, total: 0, contador: -3,
      variedades: [{ producto: "Lemon" }, { producto: "Haze" }] },
    { producto: "Minis", categoria: "Exterior", por_categoria: false, formato: "10 gr", consumo: 3, cajas: 1, total: 1, contador: -2 },
  ],
  excluidos: [{ producto: "Minis", formato: "10 gr", motivo: "Minis: fuera de la regla del +35 %" },
              { producto: "Minis", formato: "", motivo: "Minis: fuera de la regla del +35 %" }],
};

Deno.test("AP-01 los números de la app como los da la hoja: enteros, decimales con punto, negativos; sin dato, vacío", () => {
  assertEquals([textoApp(12), textoApp(41.75), textoApp(-3), textoApp(0), textoApp(null), textoApp(1 / 3)],
               ["12", "41.75", "-3", "0", "", "0.33"]);
});

Deno.test("AP-02 hojaDeApp: productos con los nombres del catálogo, cajas del almacén y de cada tienda, granel; la materia prima sin formatos", () => {
  const d = hojaDeApp(APP);
  assertEquals(d.origen, "app");
  assertEquals(d.productos.map((p) => p.nombre), ["Hash Uno", "Hash Dos", "Crema", "Lemon", "Haze", "Minis", "Distillate"]);
  assertEquals(d.productos[0].formatos[0], { formato: "4 gr", almacen: "11", tiendas: { BILBAO: "3", ALGORTA: "0" } });
  assertEquals([d.productos[0].granel, d.productos[2].granel, d.productos[6].granel, d.productos[6].formatos.length],
               ["100", "", "400", 0]);
  assertEquals(d.categorias["HASHUNO"], "Hash CBD");
  assertEquals(d.rotan, { INVERNADERO: ["Lemon", "Haze"] });
  assertEquals(d.conteo.map((c) => [c.producto, c.formato, c.contador, c.consumo]), [
    ["Hash Uno", "4 gr", "-27.75", "41.75"], ["Hash Uno", "10 gr", "1", "2"], ["Hash Dos", "4 gr", "-0.5", "2.5"],
    ["Invernadero", "4 gr", "-3", "3"], ["Minis", "10 gr", "-2", "3"]]);
  assertEquals(d.conteo[0].total, "14");
});

Deno.test("AP-03 R3 con la app, como la hoja: Hash Uno 4 gr, 41,75 a la semana y 14 en todas partes (11 + 3) → contador −27,75 → 43 cajas", () => {
  const d = hojaDeApp(APP);
  d.productos[0].granel = "200";   // T-0031: granel para las 43 (172 g)
  const r = calcularStock(d, { porcentaje: 35, excluidos: excluidosDe(d, []) });
  const hash = r.lista.find((e) => e.producto === "Hash Uno" && e.formato === "4 gr")!;
  assertEquals([hash.cajas, hash.categoria], [43, "Hash CBD"]);
  assertEquals(hash.motivo, "Se venden 41,75 cajas a la semana. Tienes -27,75 (hay 14 entre el almacén, las tiendas y lo que " +
    "va de camino, menos una semana de ventas) y el objetivo es +15. Haz 43.");
});

Deno.test("AP-04 R3 con la app: la categoría que se produce por categoría, con su nombre y solo las variedades con granel", () => {
  const r = calcularStock(hojaDeApp(APP), { porcentaje: 35, excluidos: [] });
  const inv = r.lista.find((e) => e.producto === "Invernadero")!;
  assertEquals([inv.cajas, inv.categoria, inv.variedades], [5, "Invernadero", [{ nombre: "Lemon", granel: "300" }]]);
});

Deno.test("AP-05 R3 con la app: sin granel no se produce (falta), y las exclusiones van con los nombres del catálogo", () => {
  const d = hojaDeApp(APP);
  const r = calcularStock(d, { porcentaje: 35, excluidos: excluidosDe(d, [{ producto: "MINI", formato: "10g", motivo: "x" }]) });
  assertEquals(r.faltas, ["Hash Dos"]);
  assertEquals(r.lista.some((e) => e.producto === "Minis"), false);
  assertEquals(r.excluidos.map((e) => e.producto), ["Minis"]);
});

Deno.test("AP-06 R3 con la app: una línea sin recuento no se calcula; el aviso habla de la app", () => {
  const app: DatosApp = { ...APP, conteo: [{ ...APP.conteo![0], cajas: null, total: null, contador: null }] };
  const r = calcularStock(hojaDeApp(app), { porcentaje: 35, excluidos: [] });
  assertEquals(r.avisos, ["No puedo calcular Hash Uno 4 gr: todavía no tiene recuento en la app."]);
});

Deno.test("AP-07 R4 con la app: lo que hay en total (granel + cajas × gramos) frente a 2 semanas; la categoría junta; la materia prima", () => {
  const d = hojaDeApp(APP);
  const r = calcularCobertura(d, excluidosDe(d, []));
  // Hash Uno: 186 g y 187 a la semana; Invernadero: 300 g y 12; Distillate: 400 g y 250; Hash Dos: 0 y 10; Crema: 9 y 3.
  assertEquals(r.productos.map((p) => [p.producto, p.semanas]), [["Hash Dos", 0], ["Hash Uno", 0.9], ["Distillate", 1.6]]);
  assertEquals(r.productos.some((p) => p.producto === "Minis"), false);
  assertEquals(r.avisos, []);
  // T-0046: lo que falta, la unidad y la lista completa («Stock»), con lo que se vende por unidad aparte.
  assertEquals(r.productos.map((p) => [p.faltan, p.unidad]), [[20, "g"], [188, "g"], [100, "g"]]);
  assertEquals(r.todos.map((p) => [p.producto, p.unidad, p.tipo, p.avisa]), [
    ["Hash Dos", "g", "producto", true], ["Hash Uno", "g", "producto", true], ["Minis", "g", "producto", false],
    ["Distillate", "g", "materia_prima", true], ["Crema", "unidades", "producto", true], ["Invernadero", "g", "producto", true]]);
});

Deno.test("AP-08 R4 con la app: sin recuento, el aviso dice «sin recuento» y «la app»", () => {
  const app: DatosApp = { ...APP, productos: [{ ...APP.productos![2], total: null }], materias_primas: [] };
  assertEquals(calcularCobertura(hojaDeApp(app), []).avisos, ["No puedo calcular Crema en la app (Crema: sin recuento)."]);
});

Deno.test("AP-09 sin granel con la app: las cajas de las otras tiendas salen de la app", () => {
  const d = hojaDeApp(APP);
  const r = marcarSinGranel(
    [{ producto: "Hash Dos", formato: "4 gr", pedido: 3, en_almacen: 0, apartado_reparto: 0, faltan: 3, aviso: null, orden: 1 }],
    [{ destino_id: "bilbao", destino: "Bilbao", items: [{ producto: "Hash Dos", formato: "4 gr", cantidad: 3, orden: 1 }] },
     { destino_id: "algorta", destino: "Algorta", items: [{ producto: "Hash Uno", formato: "4 gr", cantidad: 1, orden: 1 }] }],
    d, [{ id: "bilbao", nombre: "Bilbao", alias: ["BILBAO"], codigo: "BILBAO" },
        { id: "algorta", nombre: "Algorta", alias: ["ALGORTA"], codigo: "ALGORTA" }]);
  assertEquals(r[0].sin_granel, true);
  assertEquals(r[0].tiendas_con_stock, [{ destino_id: "algorta", destino: "Algorta", cajas: 2 }]);
});

// ---------------------------------------------------------------------------
// Las funciones del servidor, con la base de datos simulada.
// ---------------------------------------------------------------------------
const destino = (id: string, codigo: string, nombre: string) => ({ id, codigo, nombre, tipo: "tienda", activo: true, alias: [codigo] });
const CTX = {
  persona_id: "p", rol: "administracion", jornada_id: "jornada", fecha: "2026-12-23", dia: 23, mes: 12,
  destinos: [destino("bilbao", "BILBAO", "Bilbao"), destino("algorta", "ALGORTA", "Algorta")],
  config: { sheets_documento_id: "doc", sheets_pestanas: { principal: "P", conteo: "C", almacen: "A" },
            destinos_reparto: { reparto: ["BILBAO", "ALGORTA"], envio: [] },
            stock_excluidos: [{ producto: "MINI", formato: "10g", motivo: "Minis" }] },
  comprometido: { reparto: [], pedidos_tienda: [], envio: [], pedidos_nacex: [], en_camino: [] },
  pedidos_tienda: [],
};

function falso(app: DatosApp | null) {
  const llamadas: { nombre: string; args: Record<string, unknown> }[] = [];
  let hoja = 0;
  const d: Dependencias = {
    rpc: <T>(nombre: string, args: Record<string, unknown>) => {
      llamadas.push({ nombre, args });
      const r: Record<string, unknown> = {
        servidor_stock_app: app ?? { activo: false },
        servidor_preparar: CTX,
        servidor_preparar_pedido: { fecha: "2026-12-23", jornada_id: "jornada", reparto_id: null, config: CTX.config },
        servidor_reparto_por_id_cliente: null,
        servidor_guardar_lectura: "lectura-app",
        servidor_guardar_reparto: { reparto_id: "reparto-1", estado: "aceptado", tarea_activa: null },
        servidor_guardar_pedido_cliente: { pedido: { id: "pedido-1" } },
        servidor_guardar_peticiones: { peticiones: [] },
        servidor_reparto_anotar_id_cliente: null,
        servidor_guardar_cobertura: null,
      };
      return Promise.resolve(r[nombre] as T);
    },
    leer: () => { hoja++; return Promise.resolve({ ok: false, codigo: "SHEETS_NO_DISPONIBLE", detalle: "no se lee" } as ResultadoLectura); },
    huella: (tipo, texto) => Promise.resolve(`${tipo}:${texto.length}`),
    ahora: () => new Date("2026-12-23T09:00:00Z"),
  };
  return { d, hoja: () => hoja, args: (n: string) => llamadas.find((l) => l.nombre === n)?.args };
}
const ID = "6b1f7a3e-9c1d-4f2a-8b7e-2d5c9a0e1f34";

Deno.test("AP-10 leerStockAlmacen: con el ajuste en false (o sin respuesta), la hoja; con true, la app sin leer la hoja", async () => {
  const hoja: ResultadoLectura = { ok: false, codigo: "SHEETS_NO_DISPONIBLE", detalle: "hoja" };
  let leida = 0;
  const leer = () => { leida++; return Promise.resolve(hoja); };
  const rpc = (r: unknown) => <T>() => Promise.resolve(r as T);
  assertEquals(await leerStockAlmacen(rpc({ activo: false }), leer), hoja);
  assertEquals(await leerStockAlmacen(rpc(null), leer), hoja);
  const app = await leerStockAlmacen(rpc(APP), leer);
  assertEquals([app.ok, app.ok && app.datos.origen, leida], [true, "app", 2]);
  // T-0030: la producción para el stock pide que lo que alguien tiene en proceso cuente como hecho; lo demás, no.
  const args: unknown[] = [];
  const anota = <T>(_n: string, a: Record<string, unknown>) => { args.push(a); return Promise.resolve(APP as T); };
  await leerStockAlmacen(anota, leer);
  await leerStockAlmacen(anota, leer, { p_para_producir: true });
  assertEquals(args, [{}, { p_para_producir: true }]);
});

Deno.test("AP-11 catalogo con la app: los productos del catálogo con sus formatos (también lo que va por unidad), sin leer la hoja", async () => {
  const f = falso(APP);
  const r = await catalogoDe(f.d, "p") as { productos: { clave: string; categoria: string }[] };
  assertEquals(r.productos.map((x) => x.clave), ["Hash Uno|4 gr", "Hash Uno|10 gr", "Hash Dos|4 gr", "Crema|unidad",
                                                 "Lemon|4 gr", "Haze|4 gr", "Minis|10 gr"]);
  assertEquals(r.productos[3].categoria, "Aceites y cremas");
  assertEquals(f.hoja(), 0);
});

Deno.test("AP-12 guardar_reparto con la app: «Calcular» con las cajas del almacén de la app; la lectura y R4 se guardan con ella", async () => {
  const f = falso(APP);
  const r = await guardarRepartoDe(f.d, "p", {
    id_cliente: ID, tipo: "reparto", sale: "administracion",
    lineas: [{ destino_id: "bilbao", producto: "Hash Uno", formato: "4 gr", cantidad: 13 },
             { destino_id: "algorta", producto: "Crema", formato: "unidad", cantidad: 2 }],
  }) as Record<string, unknown>;
  assertEquals(r.reparto_id, "reparto-1");
  assertEquals(f.hoja(), 0);
  const produccion = f.args("servidor_guardar_reparto")!.p_produccion as { producto: string; en_almacen: number; faltan: number }[];
  assertEquals(produccion.map((e) => [e.producto, e.en_almacen, e.faltan]), [["Hash Uno", 11, 2], ["Crema", 5, 0]]);
  assertEquals((f.args("servidor_guardar_lectura")!.p_datos as { origen: string }).origen, "app");
  const cobertura = f.args("servidor_guardar_cobertura")!.p_cobertura as { productos: { producto: string }[] };
  assertEquals(cobertura.productos.map((p) => p.producto), ["Hash Dos", "Hash Uno", "Distillate"]);
});

Deno.test("AP-13 guardar_reparto con la app: un nombre de la hoja ya no vale (REFERENCIA_NO_EXISTE): las listas van con el catálogo", async () => {
  const r = await guardarRepartoDe(falso(APP).d, "p", {
    id_cliente: ID, tipo: "reparto", sale: "administracion",
    lineas: [{ destino_id: "bilbao", producto: "HASH UNO", formato: "4g", cantidad: 1 }],
  }) as { error: { codigo: string } };
  assertEquals(r.error.codigo, "REFERENCIA_NO_EXISTE");
});

Deno.test("AP-14 guardar_pedido_cliente con la app: valida contra el catálogo de la app, sin leer la hoja", async () => {
  const f = falso(APP);
  const r = await guardarPedidoClienteDe(f.d, "p", {
    id_cliente: ID, entrega: "nacex", cliente: "Cliente", datos_envio: "Calle 1",
    lineas: [{ producto: "Hash Uno", formato: "10 gr", cantidad: 1 }],
  }) as Record<string, unknown>;
  assertEquals(r.pedido, { id: "pedido-1" });
  assertEquals(f.hoja(), 0);
  assertEquals(f.args("servidor_guardar_pedido_cliente")!.p_lineas, [{ producto: "Hash Uno", formato: "10 gr", cantidad: 1 }]);
});

Deno.test("AP-15 con el ajuste en false todo igual: se lee la hoja (aquí, caída) y no se calcula nada", async () => {
  const f = falso(null);
  const r = await catalogoDe(f.d, "p") as { error: { codigo: string } };
  assertEquals([r.error.codigo, f.hoja()], ["SHEETS_NO_DISPONIBLE", 1]);
});
