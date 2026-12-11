#!/usr/bin/env node
/**
 * EL DIBUJO DE LA CASA — la compilación de los diagramas de la bitácora, con su trazo.
 *
 * La bitácora dibuja con el trazo de las propuestas de dev-fran: el modo boceto de `d2`, la
 * línea en tinta, la letra de la página en negrita, las cajas sobre el papel y el color en
 * la entrada y la salida del recorrido. Es un trazo propio, y por eso la compilación viaja
 * con el plugin: el preámbulo que declara las clases, las banderas del compilador y la marca
 * que la hoja de estilos lee (`data-boceto`). La hoja (`globals.css`, «el boceto») termina
 * de pintarlo con los tokens de la página.
 *
 * Corre donde el binario existe, que es la máquina que escribe, desde cualquier proyecto:
 * el shim `bitacora-diagramas` lo expone, `bitacora-api review` lo corre sobre la review
 * antes de subirla, y el repo de la bitácora lo usa en `npm run diagramas`, `redibujar` y
 * `migrar`. La puerta del servidor importa la preparación del bloque y el acabado del SVG
 * (`prepararBloque`, `acabarSvg`, `TRAZO`, `LETRAS`) y compila en WebAssembly el bloque que
 * llega sin su dibujo, con el mismo trazo.
 *
 *   bitacora-diagramas < cuerpo.md > diagramas.json
 *   bitacora-diagramas --idioma en < body.md
 *
 * Imprime `diagramas[]` —la huella de cada bloque, su SVG y su pie— tal como las puertas
 * lo reciben. Un bloque que queda sin compilar —`d2` lo rechazó, o está escrito en otro
 * lenguaje— frena el comando: sale con error nombrando cada bloque y sin imprimir nada,
 * porque un `[]` con éxito se lee igual que un cuerpo sin diagramas y la pieza subía con el
 * código a la vista. Sin dependencias: solo Node y `d2`.
 */
import { createHash } from "node:crypto";
import { execFileSync, spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

/**
 * El ancho que el papel le deja a un diagrama.
 *
 * El papel crece con la pantalla hasta su tope (`globals.css`, `--papel-tope`), y el dibujo
 * se centra a su tamaño natural entre los dos márgenes del papel. Esta medida es el ancho de
 * la figura en ese tope: `--papel-tope` menos los dos `--papel-x` y el borde del papel, medida
 * en la página. Es la medida con que se escribe un dibujo para el papel de un escritorio:
 * hasta ella se lee a su tamaño, y uno más ancho se achica para entrar.
 */
export const PAPEL = 1078;

/**
 * El hash con el que un diagrama se aparea con su bloque en el cuerpo: el mismo que el
 * servidor calcula al leer (`src/server/shared/hash.ts`).
 *
 * @param {string} codigo
 * @returns {string}
 */
export function hashDe(codigo) {
  return createHash("sha1").update(codigo.trim()).digest("hex").slice(0, 16);
}

/**
 * Si la máquina puede compilar diagramas ahora mismo.
 *
 * @returns {boolean}
 */
export function hayCompilador() {
  try {
    execFileSync("which", ["d2"], { stdio: "ignore" });
    return true;
  } catch {
    return false;
  }
}

/**
 * Los bloques de diagrama de un markdown, con su lenguaje y su pie.
 *
 * @param {string} markdown
 * @returns {{ lenguaje: "d2" | "mermaid"; codigo: string; caption?: string }[]}
 */
export function bloquesDeDiagrama(markdown) {
  const bloques = [];
  for (const encontrado of markdown.matchAll(/```(d2|mermaid)[ \t]*\r?\n([\s\S]*?)```/g)) {
    const codigo = encontrado[2];
    const caption = codigo.match(/^#\s*caption:\s*(.+)$/m)?.[1]?.trim();
    bloques.push({
      lenguaje: /** @type {"d2" | "mermaid"} */ (encontrado[1]),
      codigo,
      ...(caption ? { caption } : {}),
    });
  }
  return bloques;
}

/**
 * Las clases que un diagrama usa para organizar, declaradas para que `d2` las mida.
 *
 * - `entrada` y `salida`: dónde empieza el recorrido y dónde aterriza, en el ámbar y el
 *   turquesa de la casa. Es lo único con relleno de color en un recorrido.
 * - `carril`: agrupa por quién, con el marco punteado y su rótulo arriba a la izquierda.
 * - `principal`: el camino que importa; `lateral`: lo que se aparta de él.
 * - `a1`..`a4` y `l1`..`l4`: los acentos de forma y de conexión que los diagramas ya
 *   escritos usan, y que la hoja sigue pintando.
 *
 * Los colores de acá son los que `d2` usa para medir y para el SVG suelto; la página los
 * reemplaza por sus tokens.
 */
export const PREAMBULO = `classes: {
  entrada: { style: { fill: "#f8ecd9"; stroke: "#0b0b0c" } }
  salida: { style: { fill: "#daf3f0"; stroke: "#0b0b0c" } }
  carril: { style.font-size: 12
    style.stroke-dash: 5
    style.fill: transparent
    label.near: top-left }
  principal: { style.stroke-width: 2 }
  lateral: { style.stroke-dash: 4 }
  a1: { style: { fill: "#eafbf9"; stroke: "#20988f"; stroke-width: 1 } }
  l1: { style: { stroke: "#20988f"; stroke-width: 2 } }
  a2: { style: { fill: "#f0efff"; stroke: "#6d5bff"; stroke-width: 1 } }
  l2: { style: { stroke: "#6d5bff"; stroke-width: 2 } }
  a3: { style: { fill: "#fff0f5"; stroke: "#da5f86"; stroke-width: 1 } }
  l3: { style: { stroke: "#da5f86"; stroke-width: 2 } }
  a4: { style: { fill: "#ebebec"; stroke: "#6e6e78"; stroke-width: 1 } }
  l4: { style: { stroke: "#6e6e78"; stroke-width: 2 } }
}
`;

/** Un fondo o unas clases declaradas a nivel raíz mandan: se reconocen sin indentación. */
const FONDO_RAIZ = /^(style\.fill\b|style:\s*\{)/m;
const CLASES_RAIZ = /^classes:\s*\{/m;

/**
 * Un dibujo por tableros —`steps`, `layers` o `scenarios`, que solo valen a nivel raíz—.
 *
 * Sin ritmo declarado, `d2` emite UN SVG por tablero y la bitácora guarda uno por bloque:
 * el destino no aparece y el dibujo «falla sin mensaje». Con `# pasos:` los tableros se
 * empaquetan en un solo SVG que avanza solo.
 */
export const TABLEROS_RAIZ = /^(steps|layers|scenarios)\s*:/m;

/** Las directivas de cabecera: `# caption: …`, `# layout: elk` y `# pasos: 1400`. No llegan al compilador. */
const DIRECTIVA = /^#[ \t]*(caption|layout|pasos):[ \t]*(.+?)[ \t]*$/i;
const LAYOUTS = new Set(["dagre", "elk"]);

/**
 * El trazo de la casa: el modo boceto, el tema de tinta sobre papel y el margen justo.
 *
 * Es lo que `d2` recibe en cada compilación, la del binario (`--sketch --theme=1 --pad=8`) y
 * la de la puerta en WebAssembly (`sketch`, `themeID`, `pad`).
 */
export const TRAZO = { boceto: true, tema: 1, margen: 8 };

/**
 * La letra de la página, una variante por cada letra que `d2` mide.
 *
 * La etiqueta de una flecha es la itálica de d2, y la hoja la pinta derecha en la letra de la
 * página: d2 la mide con esa misma letra (la itálica apunta a la regular), así la etiqueta
 * ocupa lo que se midió y entra entera en el dibujo.
 *
 * @type {readonly ["regular" | "italic" | "bold" | "semibold", string][]}
 */
export const LETRAS = [
  ["regular", "Geist-Regular.ttf"],
  ["italic", "Geist-Regular.ttf"],
  ["bold", "Geist-Bold.ttf"],
  ["semibold", "Geist-SemiBold.ttf"],
];

/**
 * Las banderas `--font-*` del binario para cada Geist que está en `~/Library/Fonts`.
 *
 * La variante que falta queda con la letra de `d2`.
 *
 * @returns {string[]}
 */
function banderasDeLetra() {
  const fuentes = path.join(os.homedir(), "Library", "Fonts");
  return LETRAS.flatMap(([variante, archivo]) => {
    const ruta = path.join(fuentes, archivo);
    return fs.existsSync(ruta) ? [`--font-${variante}`, ruta] : [];
  });
}

/**
 * Separa las directivas de cabecera del código que compila.
 *
 * @param {string} codigo
 * @returns {{ fuente: string; layout: "dagre" | "elk"; pasos?: number }}
 */
export function separarDirectivas(codigo) {
  const renglones = codigo.split("\n");
  let layout = "dagre";
  /** @type {number | undefined} */
  let pasos;
  let i = 0;
  while (i < renglones.length) {
    const directiva = DIRECTIVA.exec(renglones[i]);
    if (!directiva) break;
    if (directiva[1].toLowerCase() === "layout" && LAYOUTS.has(directiva[2].toLowerCase())) {
      layout = directiva[2].toLowerCase();
    }
    if (directiva[1].toLowerCase() === "pasos") {
      const ritmo = Number(directiva[2]);
      if (Number.isInteger(ritmo) && ritmo >= 400) pasos = ritmo;
    }
    i++;
  }
  return { fuente: renglones.slice(i).join("\n"), layout, ...(pasos ? { pasos } : {}) };
}

/**
 * El `renglón:columna` de un mensaje de `d2`, contado sobre el bloque tal como está en el cuerpo.
 *
 * `d2` cuenta sobre el código que compiló —con lo que `prepararBloque` le antepone y sin las
 * directivas de cabecera—, y escribe la posición detrás del archivo: `index` en WebAssembly,
 * `d.d2` en el binario. Restarle el corrimiento la lleva al renglón que quien escribe ve en su
 * bloque; la que cae en lo antepuesto queda sin posición.
 *
 * @param {string} mensaje
 * @param {number} corrimiento Los renglones que `prepararBloque` corrió el bloque.
 * @returns {string}
 */
export function alRenglonDelBloque(mensaje, corrimiento) {
  return mensaje.replace(/(index|d\.d2):(\d+):(\d+):/g, (_, archivo, renglon, columna) => {
    const propio = Number(renglon) - corrimiento;
    return propio >= 1 ? `${archivo}:${propio}:${columna}:` : `${archivo}:`;
  });
}

/**
 * Deja del error del binario de `d2` lo que sirve para arreglar el bloque.
 *
 * Cada renglón sale sin el progreso ni la ruta temporal, y con el renglón del bloque
 * (`alRenglonDelBloque`).
 *
 * @param {string} stderr
 * @param {number} corrimiento Los renglones que `prepararBloque` corrió el bloque.
 * @returns {string}
 */
function errorLimpio(stderr, corrimiento) {
  return stderr
    .split("\n")
    .filter((renglon) => renglon.trim() && !/^(info|success):/i.test(renglon.trim()))
    .map((renglon) =>
      alRenglonDelBloque(renglon, corrimiento)
        .replace(/(\.\.\/)*\/?[^\s:]*\/d\.d2:?/g, "")
        .replace(/^err:\s*/i, "")
        .trim(),
    )
    .join(" · ");
}

/**
 * Prepara un bloque para `d2`: el código que compila, su layout, su ritmo y su corrimiento.
 *
 * El código lleva delante el fondo transparente y las clases de la casa cuando el bloque no
 * declara los suyos. El `corrimiento` son los renglones que ese código tiene delante del
 * bloque —lo antepuesto menos las directivas que salieron—, con los que `alRenglonDelBloque`
 * devuelve el error al renglón del cuerpo.
 *
 * Es la parte pura de la compilación, la misma para el binario de la máquina que escribe y
 * para la puerta del servidor, que compila en WebAssembly.
 *
 * @param {string} codigo El bloque tal como está en el cuerpo, directivas incluidas.
 * @returns {{ fuente: string; layout: "dagre" | "elk"; corrimiento: number; pasos?: number }}
 * @throws Error cuando el dibujo va por tableros sin su ritmo.
 */
export function prepararBloque(codigo) {
  const { fuente, layout, pasos } = separarDirectivas(codigo);
  if (TABLEROS_RAIZ.test(fuente) && !pasos) {
    throw new Error(
      "el dibujo por tableros (steps, layers, scenarios) viaja animado en un solo SVG: " +
        "declará su ritmo con `# pasos: 1400` —los milisegundos entre tablero y tablero— en la cabecera del bloque",
    );
  }
  const fondo = FONDO_RAIZ.test(fuente) ? "" : "style.fill: transparent\n";
  const clases = CLASES_RAIZ.test(fuente) ? "" : PREAMBULO;
  const antepuesto = clases + fondo;
  const directivas = codigo.split("\n").length - fuente.split("\n").length;
  return {
    fuente: antepuesto + fuente,
    layout,
    corrimiento: antepuesto.split("\n").length - 1 - directivas,
    ...(pasos ? { pasos } : {}),
  };
}

/**
 * El elemento entero que lleva un `id`, del `<` de su apertura al cierre de su etiqueta.
 *
 * @param {string} svg
 * @param {string} id
 * @returns {string | null}
 */
function elementoConId(svg, id) {
  const literal = id.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const apertura = new RegExp(`<([a-zA-Z]+)\\b[^>]*?\\sid="${literal}"[^>]*?(/?)>`).exec(svg);
  if (!apertura) return null;
  const [entera, etiqueta, cerrada] = apertura;
  if (cerrada) return entera;
  const etiquetas = new RegExp(`<(/?)${etiqueta}\\b[^>]*?(/?)>`, "g");
  etiquetas.lastIndex = apertura.index + entera.length;
  let profundidad = 1;
  for (let otra = etiquetas.exec(svg); otra; otra = etiquetas.exec(svg)) {
    if (otra[1]) profundidad--;
    else if (!otra[2]) profundidad++;
    if (profundidad === 0) return svg.slice(apertura.index, otra.index + otra[0].length);
  }
  return null;
}

/**
 * Cada `<use>` del dibujo, reemplazado por la forma que nombra.
 *
 * El dibujo animado de `d2` guarda una sola vez la caja o la flecha que se repite entre
 * tableros, en `<defs>`, y la pone en cada tablero con un `<use>`. Lo que un `<use>` clona
 * queda fuera del alcance de las hojas de estilo —las clases de `d2` y «el boceto» de la
 * casa—, así que esa caja sale con el relleno negro por defecto. Con la forma escrita en su
 * lugar, dentro de un `<g>` que lleva los atributos del `<use>` (su clase, su `transform`,
 * su máscara), cada tablero la pinta como a las demás. Los `<use>` de adentro de `<defs>`,
 * como la trama del boceto, quedan como están.
 *
 * @param {string} svg
 * @returns {string}
 */
function sinReusos(svg) {
  const definiciones = [...svg.matchAll(/<defs\b[\s\S]*?<\/defs>/g)].map((d) => [d.index, d.index + d[0].length]);
  const adentroDeDefs = (/** @type {number} */ indice) => definiciones.some(([desde, hasta]) => indice >= desde && indice < hasta);
  return svg.replace(/<use href="#([^"]+)" xlink:href="#\1"([^>]*?)\s*\/>/g, (uso, id, atributos, indice) => {
    if (adentroDeDefs(indice)) return uso;
    const elemento = elementoConId(svg, id)?.replace(` id="${id}"`, "");
    if (!elemento) return uso;
    return atributos.trim() ? `<g ${atributos.trim()}>${elemento}</g>` : elemento;
  });
}

/**
 * El acabado del SVG que `d2` devolvió: el `<svg>` solo, con cada forma escrita en su lugar
 * (`sinReusos`) y la marca con la que la hoja reconoce el trazo de la casa (`data-boceto`).
 *
 * @param {string} salida
 * @returns {string}
 * @throws Error cuando la salida no trae SVG.
 */
export function acabarSvg(salida) {
  const svg = salida.match(/<svg[\s\S]*<\/svg>/)?.[0];
  if (!svg) throw new Error("d2 no devolvió SVG");
  return sinReusos(svg).replace("<svg", '<svg data-boceto=""');
}

/**
 * Compila un bloque `d2` con el trazo de la casa.
 *
 * @param {string} codigo
 * @returns {string}
 */
function compilarBloque(codigo) {
  const { fuente, layout, pasos, corrimiento } = prepararBloque(codigo);

  const carpeta = fs.mkdtempSync(path.join(os.tmpdir(), "bitacora-d2-"));
  try {
    const origen = path.join(carpeta, "d.d2");
    const destino = path.join(carpeta, "d.svg");
    fs.writeFileSync(origen, fuente, "utf8");
    const corrida = spawnSync(
      "d2",
      [
        ...(TRAZO.boceto ? ["--sketch"] : []),
        `--theme=${TRAZO.tema}`,
        `--layout=${layout}`,
        `--pad=${TRAZO.margen}`,
        ...(pasos ? [`--animate-interval=${pasos}`] : []),
        ...banderasDeLetra(),
        origen,
        destino,
      ],
      { encoding: "utf8" },
    );
    if (corrida.status !== 0 || !fs.existsSync(destino)) {
      throw new Error(errorLimpio(corrida.stderr ?? "", corrimiento) || "d2 falló sin mensaje");
    }
    return acabarSvg(fs.readFileSync(destino, "utf8"));
  } finally {
    fs.rmSync(carpeta, { recursive: true, force: true });
  }
}

/**
 * Compila los diagramas de un cuerpo.
 *
 * Cada bloque se pasa solo, y no el documento entero, para poder guardar el SVG por
 * separado: así el cuerpo que se edita conserva su código fuente y el render no tiene que
 * volver a compilar nada. La huella es la del bloque entero, directivas incluidas, que es
 * lo que la página lee al aparear.
 *
 * Un bloque que `d2` rechaza no rompe la corrida — se avisa y ese diagrama queda sin SVG,
 * que la vista muestra como el código que es. El bloque escrito en otro lenguaje se avisa
 * con la regla y sin llamar al compilador: la bitácora compila `d2`, que es el que la
 * página pinta con las clases de la casa.
 *
 * @param {string} markdown
 * @param {(mensaje: string) => void} avisar
 * @returns {{ hash: string; svg: string; caption?: string }[]}
 */
export function compilarDiagramas(markdown, avisar) {
  const compilados = [];

  for (const bloque of bloquesDeDiagrama(markdown)) {
    if (bloque.lenguaje !== "d2") {
      avisar(`un bloque ${bloque.lenguaje} queda como código: el diagrama se escribe en d2, que es lo que la bitácora compila`);
      continue;
    }
    try {
      compilados.push({
        hash: hashDe(bloque.codigo),
        svg: compilarBloque(bloque.codigo),
        ...(bloque.caption ? { caption: bloque.caption } : {}),
      });
    } catch (error) {
      avisar(`no compiló un bloque d2: ${error instanceof Error ? error.message : "error desconocido"}`);
    }
  }

  return compilados;
}

/** El comando: el markdown por stdin, `diagramas[]` por stdout. */
function main() {
  const argumentos = process.argv.slice(2);
  const enIdioma = argumentos.indexOf("--idioma");
  const idioma = enIdioma >= 0 ? argumentos[enIdioma + 1] : "es";
  if (!/^[a-z]{2}$/.test(idioma ?? "")) {
    console.error("--idioma lleva el código de dos letras de la capa: es, en");
    process.exit(1);
  }
  if (!hayCompilador()) {
    console.error("sin compilador de diagramas en esta máquina: hace falta `d2` (brew install d2)");
    process.exit(1);
  }

  const markdown = fs.readFileSync(0, "utf8");
  const sinCompilar = [];
  const diagramas = compilarDiagramas(markdown, (mensaje) => sinCompilar.push(mensaje)).map(
    (diagrama) => ({ idioma, ...diagrama }),
  );

  /**
   * El diagrama que se pasa del papel se avisa con la medida de ESTA casa: un diagrama más
   * ancho que el papel se reduce para entrar, y pasado cierto punto su letra deja de leerse
   * — que es el problema real, y por eso el aviso dice cuánto se pasa y qué lo achica.
   */
  for (const diagrama of diagramas) {
    const ancho = Number(/width="([0-9.]+)"/.exec(diagrama.svg)?.[1] ?? 0);
    if (ancho > PAPEL) {
      console.error(
        `ancho: un diagrama mide ${Math.round(ancho)}px y el papel da ${PAPEL}px —se achica al ` +
          `${Math.round((PAPEL / ancho) * 100)}% para entrar—. Lo ancho lo fija el renglón más largo de ` +
          "una caja y la fila más poblada: acortá ese renglón, o encadená las cajas que hoy salen en abanico.",
      );
    }
  }
  if (sinCompilar.length) {
    for (const motivo of sinCompilar) console.error(`sin compilar: ${motivo}`);
    console.error(
      `${sinCompilar.length} de ${sinCompilar.length + diagramas.length} bloques sin compilar: ` +
        "la pieza se escribe cuando compilan todos",
    );
    process.exit(1);
  }
  process.stdout.write(JSON.stringify(diagramas));
  console.error(`diagramas compilados: ${diagramas.length}`);
}

/**
 * Dice si el archivo corre como comando: llamado directo o por el shim.
 *
 * Importado —por un script del repo o por la puerta del servidor, donde viaja empaquetado y su
 * ruta de origen puede faltar en el disco— contesta `false` y el archivo queda como módulo.
 *
 * @returns {boolean}
 */
function esElComando() {
  if (!process.argv[1]) return false;
  try {
    return fs.realpathSync(fileURLToPath(import.meta.url)) === fs.realpathSync(path.resolve(process.argv[1]));
  } catch {
    return false;
  }
}
if (esElComando()) main();
