#!/usr/bin/env bash
#
# El cliente de la bitácora interna: curl con la llave puesta, una llave POR PROYECTO.
#
# Es un envoltorio fino sobre la API de bitacora.dev-fran.com y nada más — ninguna regla
# del dominio vive acá. El número de una decisión, la fecha de una entrada y el reloj de
# la línea los pone el servidor; si algo de eso se calculara de este lado, habría dos
# implementaciones que tarde o temprano dirían cosas distintas.
#
# El proyecto se resuelve solo: del flag `-p <slug>` si viene, o de dónde estás parado —
# bajo ~/ProyectosDev-Local y bajo cada raíz que config.local declare con `raiz=<path>`
# (<raíz>/<proyecto>/… → <proyecto>, y `alias.<carpeta>=<tenant>` traduce la carpeta que
# no se llama como su tenant). El token de ese proyecto sale de
# ~/.config/bitacora/config.local, y el servidor scopea todo al tenant del token: acá no
# viaja ningún parámetro de proyecto.
#
# Se invoca por su shim estable ~/.local/bin/bitacora-api — el hook de sesión del
# plugin lo mantiene apuntando a la versión instalada.
#
# Los cuerpos JSON entran por stdin, que es como se escribe un texto largo sin pelearse
# con las comillas:
#
#   bitacora-api entrada cuenta <<'JSON'
#   {"tipo":"hallazgo","titulo":"…","cuerpo":"…"}
#   JSON
#
set -euo pipefail

# La config vive fuera del plugin: el directorio instalado se pisa entero en cada
# actualización, y las llaves jamás viajan por git. El path viejo se sigue leyendo
# mientras una instalación no haya mudado todavía su config.local.
CONFIG_DIR="$HOME/.config/bitacora"
CONFIG="$CONFIG_DIR/config.local"
[ -f "$CONFIG" ] || CONFIG="$HOME/.claude/skills/bitacora/config.local"
PENDIENTES="$CONFIG_DIR/pendientes.jsonl"

# --- el proyecto y su llave ---------------------------------------------------

# config.local: una línea por proyecto `<slug>=<token>`, más opcional `url=<base>`.
# No se sourcea: un slug con guión no es un nombre de variable de bash.
valor_de() {
  [ -f "$CONFIG" ] || return 1
  grep -E "^$1=" "$CONFIG" | head -1 | cut -d= -f2-
}

# Una clave repetible: todas sus líneas, en el orden en que están declaradas.
valores_de() {
  [ -f "$CONFIG" ] || return 0
  grep -E "^$1=" "$CONFIG" | cut -d= -f2-
}

# Dónde vive el trabajo de esta máquina: `raiz=<path>` en config.local, repetible, más
# ~/ProyectosDev-Local, que es la de siempre y no hace falta declarar.
#
# Es información de la máquina y no del cliente: una raíz nueva es una línea en un archivo
# local, en vez de un cambio del cliente distribuido con su despliegue detrás.
raices() {
  valores_de raiz
  printf '%s\n' "$HOME/ProyectosDev-Local"
}

proyecto_del_cwd() {
  local base resto
  while IFS= read -r base; do
    [ -n "$base" ] || continue
    case "$PWD" in
    "$base"/*)
      resto="${PWD#"$base"/}"
      printf '%s\n' "${resto%%/*}"
      return 0
      ;;
    esac
  done < <(raices)
  return 1
}

# --- el MCP: los objetivos del proyecto, legibles desde Claude Code -------------
#
# Registra en Claude Code, para el usuario, el servidor MCP del proyecto con la llave en
# el header: el agente de quien la tiene lee los objetivos abiertos con su trabajo. El
# registro anterior se reemplaza, así volver a correrlo deja la llave de hoy. `alta`, que
# rota la llave, lo vuelve a correr cuando el registro existe.
registrar_mcp() {
  local proyecto="$1" llave="$2" base="$3" nombre="bitacora-$1"
  command -v claude >/dev/null 2>&1 || {
    echo "No encuentro el CLI de Claude Code (claude) en el PATH: el MCP se registra con él." >&2
    return 1
  }
  claude mcp remove --scope user "$nombre" >/dev/null 2>&1 || true
  claude mcp add --scope user --transport http "$nombre" "$base/api/mcp" \
    --header "Authorization: Bearer $llave" >/dev/null || {
    echo "Claude Code no aceptó el registro de «${nombre}»." >&2
    return 1
  }
  echo "Listo: Claude Code tiene el MCP «${nombre}» con tu llave. En una sesión nueva, preguntale a tu agente en qué se está trabajando en «${proyecto}»."
}

# El MCP del dueño: el mismo servidor, autorizado por OAuth con la sesión de la web, que abre
# todos sus proyectos para leer y escribir. Se registra como «bitacora», y volver a correrlo
# reemplaza el registro anterior.
registrar_mcp_del_dueno() {
  local base="$1" nombre="bitacora"
  command -v claude >/dev/null 2>&1 || {
    echo "No encuentro el CLI de Claude Code (claude) en el PATH: el MCP se registra con él." >&2
    return 1
  }
  claude mcp remove --scope user "$nombre" >/dev/null 2>&1 || true
  claude mcp add --scope user --transport http "$nombre" "$base/api/mcp" >/dev/null || {
    echo "Claude Code no aceptó el registro de «${nombre}»." >&2
    return 1
  }
  echo "Listo: Claude Code tiene el MCP «${nombre}», con todos tus proyectos para leer y escribir. En una sesión nueva, autorizalo con /mcp: se abre la pantalla de permiso con tu sesión de la web."
}

# --- el alta: canjear el código de la invitación por la llave -----------------
#
# Corre antes de resolver proyecto y llave: quien se da de alta todavía no tiene
# ninguna. El código viene del email de invitación, vale una semana y un solo uso;
# el canje lo cambia por la llave y la guarda en config.local — la llave nunca viajó
# por email.
if [ "${1:-}" = "alta" ]; then
  CODIGO="${2:?Falta el código: bitacora-api alta <código>}"
  BASE="${BITACORA_URL:-$(valor_de url || true)}"
  BASE="${BASE:-https://bitacora.dev-fran.com}"
  RESPUESTA="$(curl -fsS --max-time 20 -H "Content-Type: application/json" \
    -d "$(jq -cn --arg c "$CODIGO" '{codigo:$c}')" "$BASE/api/alta")" || {
    echo "El canje falló: código vencido, ya usado o inexistente. Pedí que te reenvíen la invitación." >&2
    exit 1
  }
  PROYECTO_ALTA="$(printf '%s' "$RESPUESTA" | jq -r .proyecto)"
  TOKEN_ALTA="$(printf '%s' "$RESPUESTA" | jq -r .token)"
  TITULAR_ALTA="$(printf '%s' "$RESPUESTA" | jq -r .titular)"
  mkdir -p "$CONFIG_DIR"
  DESTINO="$CONFIG_DIR/config.local"
  touch "$DESTINO"
  chmod 600 "$DESTINO"
  if grep -qE "^$PROYECTO_ALTA=" "$DESTINO"; then
    grep -vE "^$PROYECTO_ALTA=" "$DESTINO" >"$DESTINO.tmp"
    mv "$DESTINO.tmp" "$DESTINO"
    chmod 600 "$DESTINO"
  fi
  printf '%s=%s\n' "$PROYECTO_ALTA" "$TOKEN_ALTA" >>"$DESTINO"
  echo "Listo: la llave de «${PROYECTO_ALTA}» quedó guardada en $DESTINO."
  echo "Firmás como «${TITULAR_ALTA}». Probala:  bitacora-api -p $PROYECTO_ALTA tablero"
  # La llave rotó: el MCP registrado con la anterior pasa a la de hoy.
  if command -v claude >/dev/null 2>&1 && claude mcp get "bitacora-$PROYECTO_ALTA" >/dev/null 2>&1; then
    registrar_mcp "$PROYECTO_ALTA" "$TOKEN_ALTA" "$BASE" || true
  fi
  exit 0
fi

PROYECTO=""
# El idioma de lectura: vacío sirve la capa del proyecto, y lo que no la tenga cae a su
# original. Quien lee en otra lengua lo dice una vez por comando, junto al proyecto.
IDIOMA=""
while true; do
  case "${1:-}" in
  -p)
    PROYECTO="${2:?Falta el slug después de -p}"
    shift 2
    ;;
  -i)
    IDIOMA="${2:?Falta el código de idioma después de -i}"
    shift 2
    ;;
  *) break ;;
  esac
done

# --- el MCP del dueño: todos sus proyectos, por OAuth --------------------------------
#
# Va antes de resolver el proyecto, como la bandeja: abre todos los del dueño, y el dueño lo
# autoriza con `/mcp` desde la sesión de Claude Code.
if [ "${1:-}" = "mcp" ] && [ "${2:-}" = "--dueno" ]; then
  BASE="${BITACORA_URL:-$(valor_de url || true)}"
  BASE="${BASE:-https://bitacora.dev-fran.com}"
  registrar_mcp_del_dueno "$BASE"
  exit $?
fi

# --- la bandeja: el ciclo del encargo en TODOS los proyectos de esta máquina ----------
#
# Va antes de resolver el proyecto porque no es de ninguno: recorre cada llave de
# config.local y junta los planes entregados (esperan firma), en curso (alguien los
# tiene) y encargados (esperan que alguien los tome), los chequeos que esperan unos ojos y
# las consultas en la mano de la persona o del cliente. Es el vistazo del día entre todas
# las sesiones, y sale de acá porque la llave de la API es de un tenant y el servidor no
# cruza tenants. Cada proyecto con algo marcado para reportar suma un renglón con la cifra y
# el enlace a su página Reportes. Una llave vencida o sin red se dice y se sigue con las demás.
if [ "${1:-}" = "bandeja" ]; then
  BASE="${BITACORA_URL:-$(valor_de url || true)}"
  BASE="${BASE:-https://bitacora.dev-fran.com}"
  [ -f "$CONFIG" ] || { echo "No hay config.local con llaves ($CONFIG)." >&2; exit 1; }
  {
    # Una config sin llaves de tenant es una bandeja vacía, y eso es una respuesta.
    { grep -E '^[a-z0-9-]+=' "$CONFIG" | grep -vE '^(url|raiz)=' || true; } | while IFS='=' read -r tenant llave; do
      respuesta="$(curl -fsS --max-time 20 -H "Authorization: Bearer $llave" \
        "$BASE/api/items/planes?abiertos" 2>/dev/null)" || {
        echo "· sin respuesta de «${tenant}» (llave vencida, o sin red)" >&2
        continue
      }
      printf '%s' "$respuesta" | jq -c --arg p "$tenant" \
        '.items[] | select(.estado == "entregado" or .estado == "en-curso" or .estado == "encargado")
         | {proyecto: $p, tipo: "plan", estado, hilo, area, titulo, id, ficha}'
      # Y los chequeos visuales que esperan sus ojos: lo que se aprueba mirando solo lo destraba la
      # persona, y una PR se queda esperando ese sí.
      chequeos="$(curl -fsS --max-time 20 -H "Authorization: Bearer $llave" \
        "$BASE/api/items/chequeos?estado=abierto" 2>/dev/null)" || continue
      printf '%s' "$chequeos" | jq -c --arg p "$tenant" \
        '.items[] | select(((.faltan // []) | length) > 0)
         | {proyecto: $p, tipo: "chequeo", mano: "persona", estado, hilo, area, titulo, id, respuestas, faltan, pidenContexto}'
      # Las consultas, cada una en su mano como la sirve el servidor: la de la persona —decidirla,
      # o llevársela al cliente— va con lo que espera, y la del cliente al final, con los días que
      # lleva y la fecha para la que hace falta. La tanda las junta: cada una dice la suya.
      decisiones="$(curl -fsS --max-time 20 -H "Authorization: Bearer $llave" \
        "$BASE/api/items/decisiones?abiertos" 2>/dev/null)" || continue
      printf '%s' "$decisiones" | jq -c --arg p "$tenant" \
        '.items[] | select(.mano == "persona" or .mano == "cliente")
         | {proyecto: $p, tipo: "decision", mano, falta, estado, decide, hilo, area, titulo, id, tanda, para, diasEnElCliente}'
      # Lo marcado para contarle al cliente: un renglón por proyecto, con la cifra y su página.
      reportes="$(curl -fsS --max-time 20 -H "Authorization: Bearer $llave" \
        "$BASE/api/reportes" 2>/dev/null)" || continue
      printf '%s' "$reportes" | jq -c --arg p "$tenant" --arg base "$BASE" \
        'select(.total > 0) | {proyecto: $p, tipo: "reportes", mano: "persona", total, enlace: "\($base)/\($p)/reportes"}'
    done
  } | jq -s 'sort_by(if .mano == "cliente" then 4 elif .mano == "persona" then 0 elif .estado == "entregado" then 1 elif .estado == "en-curso" then 2 else 3 end)'
  exit 0
fi

# --- los encargos de pieza: lo que los proyectos le encargaron a la productora ---------
#
# Va antes de resolver el proyecto por lo mismo que la bandeja: recorre cada llave de
# config.local y junta los planes en `encargado` con `ficha.para: "productora"` —los que un
# proyecto dejó con `bitacora-api a-la-productora <plan-id>`—, cada uno con su proyecto, su
# título, su enlace y `ficha.produccion` (el enlace de su plan de producción) cuando la
# productora ya lo escribió. El pedido entre proyectos (`contrato: "entre-proyectos"`) nace ya
# con `ficha.para` y sale en la misma lista. Con --json, el arreglo para jq. Una llave vencida o
# sin red se dice por stderr y se sigue con las demás.
if [ "${1:-}" = "encargos-de-pieza" ]; then
  BASE="${BITACORA_URL:-$(valor_de url || true)}"
  BASE="${BASE:-https://bitacora.dev-fran.com}"
  [ -f "$CONFIG" ] || { echo "No hay config.local con llaves ($CONFIG)." >&2; exit 1; }
  COMO_JSON_ENCARGOS=0
  case "${2:-}" in
  --json) COMO_JSON_ENCARGOS=1 ;;
  "") ;;
  *) echo "«$2» no es una opción de encargos-de-pieza — uso: bitacora-api encargos-de-pieza [--json]" >&2 && exit 1 ;;
  esac
  ENCARGOS_DE_PIEZA="$(
    { grep -E '^[a-z0-9-]+=' "$CONFIG" | grep -vE '^(url|raiz)=' || true; } | while IFS='=' read -r tenant llave; do
      respuesta="$(curl -fsS --max-time 20 -H "Authorization: Bearer $llave" \
        "$BASE/api/items/planes?abiertos" 2>/dev/null)" || {
        echo "· sin respuesta de «${tenant}» (llave vencida, o sin red)" >&2
        continue
      }
      printf '%s' "$respuesta" | jq -c --arg p "$tenant" \
        '.items[] | select(.estado == "encargado" and (.ficha.para // "") == "productora")
         | {proyecto: $p, id, titulo, enlace, produccion: (.ficha.produccion // null)}'
    done | jq -s '.'
  )"
  if [ "$COMO_JSON_ENCARGOS" = 1 ]; then
    printf '%s\n' "$ENCARGOS_DE_PIEZA"
  elif [ "$ENCARGOS_DE_PIEZA" = "[]" ]; then
    echo "Ningún proyecto tiene planes encargados a la productora."
  else
    printf '%s' "$ENCARGOS_DE_PIEZA" | jq -r '.[] |
      "\(.proyecto) · \(.titulo)\n  plan en origen: \(.enlace)  (\(.id))\n  plan de producción: \(.produccion // "sin escribir todavía")"'
  fi
  exit 0
fi

# --- el harness de TODAS las cuentas: un reporte por llave ------------------------------
#
# Va antes de resolver el proyecto por lo mismo que la bandeja: la API de harness está atada
# al tenant de la llave, y el centro que juzga el harness lee todas las cuentas de la máquina.
# Junta el reporte de cada llave de config.local con su `cuenta` puesta; la llave que no
# contesta se dice por stderr, con lo que dijo el servidor, y se sigue con las demás.
if [ "${1:-}" = "harness" ] && [[ " $* " == *" --cuentas "* ]]; then
  BASE="${BITACORA_URL:-$(valor_de url || true)}"
  BASE="${BASE:-https://bitacora.dev-fran.com}"
  [ -f "$CONFIG" ] || { echo "No hay config.local con llaves ($CONFIG)." >&2; exit 1; }
  shift
  DESDE_HARNESS=""
  VERSION_HARNESS=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cuentas) shift ;;
    --desde) DESDE_HARNESS="${2:?Falta la fecha después de --desde}" && shift 2 ;;
    --version) VERSION_HARNESS="${2:?Falta la versión después de --version}" && shift 2 ;;
    *) echo "«$1» no es una opción de harness — uso: bitacora-api harness --cuentas [--desde <fecha>] [--version <plugin>@<x.y.z>]" >&2 && exit 1 ;;
    esac
  done
  CONSULTA_HARNESS=""
  [ -z "$DESDE_HARNESS" ] || CONSULTA_HARNESS="desde=$(jq -rn --arg v "$DESDE_HARNESS" '$v|@uri')"
  [ -z "$VERSION_HARNESS" ] || CONSULTA_HARNESS="${CONSULTA_HARNESS:+$CONSULTA_HARNESS&}version=$(jq -rn --arg v "$VERSION_HARNESS" '$v|@uri')"
  [ -z "$IDIOMA" ] || CONSULTA_HARNESS="${CONSULTA_HARNESS:+$CONSULTA_HARNESS&}idioma=$IDIOMA"
  # Va en una función: bash 3.2 no parsea un `case` dentro de `$( )`.
  reportes_de_las_cuentas() {
    { grep -E '^[a-z0-9-]+=' "$CONFIG" | grep -vE '^(url|raiz)=' || true; } | while IFS='=' read -r tenant llave; do
      respuesta="$(curl -sS --max-time 20 -H "Authorization: Bearer $llave" -w $'\n%{http_code}' \
        "$BASE/api/harness${CONSULTA_HARNESS:+?$CONSULTA_HARNESS}" 2>/dev/null || printf '\n000')"
      codigo="${respuesta##*$'\n'}"
      cuerpo="${respuesta%$'\n'*}"
      case "$codigo" in
      2*) printf '%s' "$cuerpo" | jq -c --arg c "$tenant" '{cuenta: $c} + .' ;;
      000) echo "· sin respuesta de «${tenant}» (sin red)" >&2 ;;
      *) echo "· «${tenant}» dijo que no ($codigo): $cuerpo" >&2 ;;
      esac
    done
  }
  REPORTES_HARNESS="$(reportes_de_las_cuentas | jq -s '.')"
  # Que ninguna cuenta conteste es una lectura fallida —el pedido que todas rechazan por su
  # forma, o la máquina sin red—: la cuenta sin nada reportado igual contesta su reporte.
  if [ "$REPORTES_HARNESS" = "[]" ]; then
    echo "Ninguna cuenta contestó el reporte de harness: lo que dijo cada una está arriba." >&2
    exit 1
  fi
  printf '%s\n' "$REPORTES_HARNESS"
  exit 0
fi

if [ -z "$PROYECTO" ]; then
  PROYECTO="$(proyecto_del_cwd || true)"
  # Una carpeta puede no llamarse como su tenant (mi-carpeta → mi-tenant):
  # config.local lo declara con `alias.<carpeta>=<tenant>`.
  if [ -n "$PROYECTO" ]; then
    ALIAS="$(valor_de "alias.$PROYECTO" || true)"
    [ -n "$ALIAS" ] && PROYECTO="$ALIAS"
  fi
  # Y la copia numerada de un tenant resuelve sola: `acme-2` y `acme2` son `acme`. Los
  # frentes de un proyecto son clones con el sufijo `-N`, y cada uno pedía su línea de alias
  # en el archivo de las llaves. La llave exacta manda cuando existe.
  if [ -n "$PROYECTO" ] && [ -z "$(valor_de "$PROYECTO" || true)" ]; then
    BASE_NUMERADA="$(printf '%s' "$PROYECTO" | sed -E 's/-?[0-9]+$//')"
    if [ -n "$BASE_NUMERADA" ] && [ "$BASE_NUMERADA" != "$PROYECTO" ] && [ -n "$(valor_de "$BASE_NUMERADA" || true)" ]; then
      PROYECTO="$BASE_NUMERADA"
    fi
  fi
fi

# --- los alias de carpeta, sin mostrar ninguna llave ------------------------------
#
# Qué carpeta resuelve a qué tenant vive en el mismo archivo que las llaves, y leerlo
# para ver los alias las expone: esto lista solo esa parte, y agrega uno sin abrir el
# archivo. La copia numerada (`acme-2` → `acme`) resuelve sola y no necesita alias.
if [ "${1:-}" = "alias" ]; then
  if [ -n "${2:-}" ]; then
    NUEVO_TENANT="${3:?Falta el tenant: bitacora-api alias <carpeta> <tenant>}"
    mkdir -p "$CONFIG_DIR"
    touch "$CONFIG_DIR/config.local"
    chmod 600 "$CONFIG_DIR/config.local"
    grep -vE "^alias\.$2=" "$CONFIG_DIR/config.local" >"$CONFIG_DIR/config.local.tmp" || true
    mv "$CONFIG_DIR/config.local.tmp" "$CONFIG_DIR/config.local"
    chmod 600 "$CONFIG_DIR/config.local"
    printf 'alias.%s=%s\n' "$2" "$NUEVO_TENANT" >>"$CONFIG_DIR/config.local"
    echo "Listo: la carpeta «$2» resuelve al tenant «${NUEVO_TENANT}»."
    exit 0
  fi
  echo "raíces:"
  raices | sed 's/^/  /'
  echo "alias (carpeta → tenant):"
  { grep -E '^alias\.' "$CONFIG" 2>/dev/null || true; } | sed -E 's/^alias\.([^=]+)=(.*)$/  \1 → \2/'
  echo "tenants con llave:"
  { grep -E '^[a-z0-9-]+=' "$CONFIG" 2>/dev/null | grep -vE '^(url|raiz)=' || true; } | cut -d= -f1 | sed 's/^/  /'
  echo "(la copia numerada de un tenant —acme-2, acme3— resuelve sola a acme)"
  exit 0
fi

if [ -z "$PROYECTO" ]; then
  echo "No sé de qué proyecto es esto: parate en el proyecto o pasá -p <slug>." >&2
  exit 1
fi

# El diagnóstico no necesita llave: dice qué proyecto resolvió y termina.
if [ "${1:-}" = "proyecto" ]; then
  printf '%s\n' "$PROYECTO"
  exit 0
fi

TOKEN="$(valor_de "$PROYECTO" || true)"
if [ -z "$TOKEN" ]; then
  echo "No hay token para «${PROYECTO}». Se declara en $CONFIG:" >&2
  echo "  $PROYECTO=…   (el token de su tenant en la app)" >&2
  exit 1
fi

BASE="${BITACORA_URL:-$(valor_de url || true)}"
BASE="${BASE:-https://bitacora.dev-fran.com}"

# --- la renovación: pedir el código nuevo con la llave actual como prueba ------
#
# Funciona también con la llave VENCIDA — va por su propia puerta, sin Bearer.
# El código llega al email registrado del titular; `bitacora-api alta <código>`
# lo canjea y guarda la llave rotada.
if [ "${1:-}" = "renovar" ]; then
  RESPUESTA="$(curl -fsS --max-time 20 -H "Content-Type: application/json" \
    -d "$(jq -cn --arg t "$TOKEN" '{token:$t}')" "$BASE/api/renovar")" || {
    echo "El pedido falló: la llave fue revocada, o hubo demasiados intentos seguidos." >&2
    exit 1
  }
  EMAIL_RENOVACION="$(printf '%s' "$RESPUESTA" | jq -r .email)"
  echo "Listo: te mandamos el código a $EMAIL_RENOVACION."
  echo "Abrí el email y corré:  bitacora-api alta <código>"
  exit 0
fi

# El MCP del proyecto, registrado en Claude Code con la llave de este proyecto.
if [ "${1:-}" = "mcp" ]; then
  registrar_mcp "$PROYECTO" "$TOKEN" "$BASE"
  exit $?
fi

# --- abrir: el tablero en el navegador, sin fricción de login ------------------
#
# La llave pide un enlace de entrada fresco de un solo uso y lo abre. En la URL viaja
# ese código efímero, jamás la llave; al abrirse queda la cookie de siempre.
if [ "${1:-}" = "abrir" ]; then
  RESPUESTA="$(curl -fsS --max-time 20 -X POST -H "Authorization: Bearer $TOKEN" \
    "$BASE/api/abrir")" || {
    echo "No se pudo pedir el enlace de entrada. ¿La llave sigue viva? Probá: bitacora-api renovar" >&2
    exit 1
  }
  # Con un destino —la ruta o el enlace entero de una pieza— el enlace cae en esa página y
  # no en el tablero: es cómo la sesión abre lo que acaba de escribir. Se reemplaza el
  # destino que el servidor ya puso (la casa del proyecto); el segundo `a=` se ignoraría.
  if [ -n "${2:-}" ]; then
    DESTINO="$(printf '%s' "$2" | sed -E 's#^https?://[^/]+##; s/[#?].*$//')"
    case "$DESTINO" in /*) ;; *) DESTINO="/$DESTINO" ;; esac
    URL_ABRIR="$(printf '%s' "$RESPUESTA" | jq -r --arg a "$DESTINO" '.url | sub("(?<s>[&?])a=[^&]*"; "\(.s)a=\($a)")')"
  else
    URL_ABRIR="$(printf '%s' "$RESPUESTA" | jq -r .url)"
  fi
  if command -v open >/dev/null 2>&1; then
    open "$URL_ABRIR"
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$URL_ABRIR"
  else
    echo "Abrí esto en tu navegador (vale unos minutos, un solo uso):"
    echo "$URL_ABRIR"
    exit 0
  fi
  if [ -n "${2:-}" ]; then
    echo "«${DESTINO}» se está abriendo en tu navegador."
  else
    echo "El tablero de «${PROYECTO}» se está abriendo en tu navegador."
  fi
  exit 0
fi

# --- el transporte ------------------------------------------------------------

# Una lectura que el servidor rechaza imprime lo que el servidor DIJO: sus 404 y 400
# traen la instrucción adentro («se cargan con…», «la puerta es…»), y un `curl -f` la
# tiraba y dejaba solo el código. El mismo trato que da `escribir`.
leer() {
  local ruta="$1" respuesta codigo salida
  # El idioma viaja en la query, y algunas rutas ya traen la suya.
  if [ -n "$IDIOMA" ]; then
    case "$ruta" in
    *\?*) ruta="$ruta&idioma=$IDIOMA" ;;
    *) ruta="$ruta?idioma=$IDIOMA" ;;
    esac
  fi
  respuesta="$(curl -sS --max-time 20 -H "Authorization: Bearer $TOKEN" \
    -w $'\n%{http_code}' "$BASE$ruta" 2>/dev/null || printf '\n000')"
  codigo="${respuesta##*$'\n'}"
  salida="${respuesta%$'\n'*}"
  case "$codigo" in
  2*)
    printf '%s\n' "$salida"
    return 0
    ;;
  000)
    echo "Sin respuesta del servidor ($BASE)." >&2
    return 1
    ;;
  *)
    echo "El servidor dijo que no ($codigo): $salida" >&2
    return 1
    ;;
  esac
}

# Una pieza que se lee para corregirla —las instrucciones, el dominio—, como se escribió: el
# `cuerpo` del sobre, que su `escribir-*` vuelve a guardar igual (el salto final que suma
# `jq -r` lo saca `$(cat)` al escribir). Con `--json`, el sobre entero.
leer_cuerpo() {
  local sobre
  sobre="$(leer "$1")" || return 1
  if [ "${2:-}" = "--json" ]; then
    printf '%s\n' "$sobre"
  else
    printf '%s\n' "$sobre" | jq -r .cuerpo
  fi
}

# Lo que viaja en la URL: un slug con espacios o un texto de búsqueda.
uri() { jq -rn --arg v "$1" '$v|@uri'; }

# Sube un adjunto directo al almacén, en tres pasos: pide a la bitácora una dirección firmada
# de escritura (`POST /api/adjuntos/subida`), manda el archivo a esa dirección con `curl -T` y
# confirma la subida (`POST /api/adjuntos/confirmar`), que es lo que lo registra. Los bytes
# viajan de esta máquina a R2, y el tope es el de una subida al almacén: el pedido lleva lo que
# pesa el archivo, y el que pasa el tope rebota ahí, con su peso y el tope, antes de que viaje
# un byte. Lo usan `capturar`, `adjuntar`, el espejo de una fuente y `refrescar`.
#
# Los campos llegan como `clave=valor` —`linea`, `seccion`, `fuente`, `nombre`, `queEs`,
# `reemplazar`— y viajan en el JSON de los dos pedidos; el `nombre` por omisión es el del
# archivo. No pasa por la cola, como `subir_a`.
subir() {
  local archivo="$1" bytes campos respuesta codigo salida direccion tipo par
  shift
  { [ -f "$archivo" ] && [ -r "$archivo" ]; } || { echo "No se puede leer $archivo (buscado desde $PWD); revisá la ruta." >&2; return 1; }
  # `wc -c` cuenta igual en macOS y en Linux, donde `stat` pide banderas distintas.
  bytes="$(wc -c <"$archivo" | tr -d '[:space:]')"
  campos="$(jq -cn --arg n "${archivo##*/}" --argjson b "$bytes" '{nombre: $n, bytes: $b}')"
  for par in "$@"; do
    case "$par" in
    *=*) campos="$(jq -c --arg k "${par%%=*}" --arg v "${par#*=}" '. + {($k): $v}' <<<"$campos")" ;;
    *) echo "«$par» no es un campo de la subida: va como clave=valor (linea=<slug>, queEs=\"…\", reemplazar=1)." >&2 && return 1 ;;
    esac
  done

  # 1. Pedir: la bitácora valida el lugar, el nombre y el peso, y firma la dirección.
  respuesta="$(pedir POST "$TOKEN" "/api/adjuntos/subida" "$campos")"
  codigo="${respuesta##*$'\n'}"
  salida="${respuesta%$'\n'*}"
  case "$codigo" in
  2*) ;;
  000) echo "Sin respuesta del servidor ($BASE) al pedir la subida de $archivo." >&2 && return 1 ;;
  *) echo "El servidor no aceptó $archivo ($codigo): $salida" >&2 && return 1 ;;
  esac
  direccion="$(jq -r '.direccion' <<<"$salida")"
  tipo="$(jq -r '.tipo' <<<"$salida")"

  # 2. Subir: directo a R2, con el tipo que la dirección firmó. La dirección es la
  # autorización, así que la llave de la bitácora se queda acá. La subida larga corre sin
  # techo de tiempo y se corta cuando se estanca. Cuando curl no llega, su código dice por
  # qué: el certificado que no valida (60, o 35 en el saludo TLS) es una conexión
  # interceptada, como la de los bloqueos de LaLiga a Cloudflare durante los partidos.
  respuesta="$(curl -sS --connect-timeout 20 --speed-limit 1024 --speed-time 60 \
    -T "$archivo" -H "Content-Type: $tipo" -w $'\n%{http_code}' "$direccion" 2>/dev/null)" || {
    case "$?" in
    35 | 60) echo "La conexión al almacén llegó interceptada al subir $archivo: el certificado vino sin firmar. En España pasa cuando juega LaLiga, que bloquea rangos de Cloudflare durante los partidos; el código está sano, y el comando se vuelve a correr cuando termina el partido." >&2 ;;
    *) echo "La subida de $archivo al almacén se cortó o no tuvo respuesta: volvé a correr el comando (si juega LaLiga, es su bloqueo a Cloudflare, y se reintenta al terminar el partido)." >&2 ;;
    esac
    return 1
  }
  codigo="${respuesta##*$'\n'}"
  case "$codigo" in
  2*) ;;
  *) echo "El almacén no aceptó $archivo ($codigo): ${respuesta%$'\n'*}" >&2 && return 1 ;;
  esac

  # 3. Confirmar: la bitácora comprueba el archivo en el almacén y lo registra. El registro
  # es por ruta, así que la confirmación sin respuesta se repite una vez —dos confirmaciones
  # dejan un solo registro— y la respuesta del servidor la frena: el `000` llega también
  # cuando el servidor registró y la respuesta se perdió en el camino.
  respuesta="$(pedir POST "$TOKEN" "/api/adjuntos/confirmar" "$campos")"
  [ "${respuesta##*$'\n'}" = 000 ] && respuesta="$(pedir POST "$TOKEN" "/api/adjuntos/confirmar" "$campos")"
  codigo="${respuesta##*$'\n'}"
  salida="${respuesta%$'\n'*}"
  case "$codigo" in
  2*) printf '%s\n' "$salida" ;;
  000) echo "Sin respuesta del servidor ($BASE) al confirmar $archivo, dos veces: el archivo está en el almacén y queda por saber si se registró. El mismo comando, corrido de nuevo, contesta 409 adjuntoTomado cuando el registro entró, y si no, lo sube y lo registra; con reemplazar=1 (capturar --reemplazar) lo sube y lo registra en los dos casos." >&2 && return 1 ;;
  *) echo "El servidor no registró $archivo ($codigo): $salida" >&2 && return 1 ;;
  esac
}

# El directorio del plugin, resuelto desde el shim: un symlink relativo se resolvería contra
# el cwd, así que se sigue entero.
dir_del_plugin() {
  local sh="${BASH_SOURCE[0]}" destino
  while [ -L "$sh" ]; do
    destino="$(readlink "$sh")"
    case "$destino" in
    /*) sh="$destino" ;;
    *) sh="$(dirname "$sh")/$destino" ;;
    esac
  done
  (cd "$(dirname "$sh")" && pwd)
}

# El nombre con que sube un archivo de un anuncio: su id saneado y cortado, con una huella corta
# del id entero —dos ids que comparten el comienzo dan dos nombres—, el sufijo de lo que es cuando
# el campo es `medio` (`-original` para una imagen, `-audio` para un audio, `-documento` para un pdf,
# `-video` para el resto) o `-miniatura` cuando la `vistaPrevia` es un archivo `…-miniatura.<ext>` de `anuncios-meta.mjs` (con
# ese nombre el refresco reconoce las miniaturas y rehace las vistas previas enteras de antes), y la
# extensión del archivo en minúscula.
nombre_de_archivo() {
  local base
  base="$(printf '%s' "$1" | tr -c 'A-Za-z0-9_-' '-' | cut -c1-80)-$(printf '%s' "$1" | shasum -a 1 | cut -c1-10)"
  local extension
  extension="$(printf '%s' "${3##*.}" | tr '[:upper:]' '[:lower:]')"
  if [ "$2" = vistaPrevia ]; then
    case "${3%.*}" in *-miniatura) base="$base-miniatura" ;; esac
  fi
  if [ "$2" = medio ]; then
    case "$extension" in
    jpg | jpeg | png | webp | gif) base="$base-original" ;;
    mp3 | wav | m4a) base="$base-audio" ;;
    pdf) base="$base-documento" ;;
    *) base="$base-video" ;;
    esac
  fi
  printf '%s.%s' "$base" "$extension"
}

# Hace con ffmpeg la miniatura de una imagen o la portada de un video: un jpg de calidad media de
# 640 px de ancho como mucho, que deja como están las imágenes más chicas, con la imagen aplanada
# sobre fondo blanco (el jpg guarda solo color, y lo transparente sale blanco). Con un tercer
# argumento toma el fotograma de ese segundo. Sale con 1 cuando ffmpeg falla. `anuncios-meta.mjs`
# usa la misma receta.
miniatura_de() {
  ffmpeg -v error ${3:+-ss "$3"} -i "$1" -frames:v 1 \
    -vf "format=rgba,split[fondo][imagen];[fondo]drawbox=c=white:t=fill[blanco];[blanco][imagen]overlay=format=auto,scale='min(640,iw)':-2" \
    -q:v 5 -y "$2" 2>/dev/null
}

# Toma el stock de anuncios de una fuente `meta` y lo guarda como su copia. Lee el stock
# anterior —trae las vistas previas y los videos ya subidos—, corre `anuncios-meta.mjs` con el
# entorno del proyecto donde está parada la sesión (el cargador del root lee su `.env`, donde vive
# `META_SYSTEM_USER_TOKEN`) contra la cuenta de su `ref`, sube cada vista previa y cada video
# nuevos colgados de la fuente y manda el stock a `PUT /api/fuentes/<slug>/anuncios`. La falta de
# credencial sale con el mensaje del lector y el código 1.
tomar_stock() {
  local slug="$1" ficha previas carpeta cuenta cargador id archivo ruta salida
  ficha="$(leer "/api/fuentes/$(uri "$slug")")" || return 1
  previas="$(leer "/api/fuentes/$(uri "$slug")/anuncios")" || return 1
  carpeta="$(mktemp -d)"
  printf '%s' "$previas" >"$carpeta/previas.json"
  cuenta="$(jq -r '.ref // ""' <<<"$ficha")"
  cargador="$HOME/.claude/scripts/load-project-env.js"
  [ -f "$cargador" ] || cargador=""
  if ! node ${cargador:+-r "$cargador"} "$(dir_del_plugin)/anuncios-meta.mjs" \
    --carpeta "$carpeta/stock" --previas "$carpeta/previas.json" ${cuenta:+--cuenta "$cuenta"}; then
    rm -rf "$carpeta"
    return 1
  fi
  echo '{}' >"$carpeta/rutas.json"
  while IFS=$'\t' read -r id campo archivo; do
    if ruta="$(subir "$archivo" "fuente=$slug" "nombre=$(nombre_de_archivo "$id" "$campo" "$archivo")" | jq -r '.ruta')"; then
      jq --arg i "$id" --arg c "$campo" --arg r "$ruta" '.[$i][$c] = $r' "$carpeta/rutas.json" >"$carpeta/rutas.tmp" &&
        mv "$carpeta/rutas.tmp" "$carpeta/rutas.json"
    fi
  done < <(jq -r '.anuncios[] | .id as $i | (.subir // {}) | to_entries[] | [$i, .key, .value] | @tsv' "$carpeta/stock/stock.json")
  salida=0
  jq -c --slurpfile r "$carpeta/rutas.json" '.anuncios |= map(. + ($r[0][.id] // {}) | del(.subir))' \
    "$carpeta/stock/stock.json" | escribir PUT "/api/fuentes/$(uri "$slug")/anuncios" || salida=1
  rm -rf "$carpeta"
  return "$salida"
}

# Sube un archivo a una puerta que lo recibe como multipart: la de la captura de un paso. No
# pasa por la cola: un binario no entra en una línea de JSONL, y reintentar una subida a ciegas
# es peor que volver a escribir el comando.
#
# La subida que el servidor rechaza imprime lo que el servidor DIJO, igual que `leer`: el 400
# de la puerta trae la razón adentro, y el rechazo de la plataforma por tamaño trae el suyo.
subir_a() {
  local puerta="$1" archivo="$2" respuesta codigo salida
  shift 2
  # El archivo se busca antes de mandarlo: con rutas relativas, la carpeta suele ser la causa.
  { [ -f "$archivo" ] && [ -r "$archivo" ]; } || { echo "No se puede leer $archivo (buscado desde $PWD); revisá la ruta." >&2; return 1; }
  local campos=()
  for par in "$@"; do campos+=(-F "$par"); done
  respuesta="$(curl -sS --max-time 120 -H "Authorization: Bearer $TOKEN" \
    -F "archivo=@$archivo" ${campos[@]+"${campos[@]}"} -w $'\n%{http_code}' "$BASE$puerta" \
    2>/dev/null || printf '\n000')"
  codigo="${respuesta##*$'\n'}"
  salida="${respuesta%$'\n'*}"
  case "$codigo" in
  2*)
    printf '%s\n' "$salida"
    ;;
  000)
    echo "Sin respuesta del servidor ($BASE) al subir $archivo." >&2
    return 1
    ;;
  *)
    echo "El servidor no aceptó $archivo ($codigo): $salida" >&2
    return 1
    ;;
  esac
}

# El manifiesto del plugin instalado, al lado del api.sh real: el shim es un symlink, y sin
# manifiesto al lado se busca junto al archivo al que apunta.
manifiesto_instalado() {
  local manifiesto real
  manifiesto="$(dirname "$0")/.claude-plugin/plugin.json"
  if [ ! -f "$manifiesto" ]; then
    real="$(readlink -f "$0" 2>/dev/null || true)"
    [ -n "$real" ] && manifiesto="$(dirname "$real")/.claude-plugin/plugin.json"
  fi
  printf '%s\n' "$manifiesto"
}

# Contesta si la versión del primer argumento es anterior a la del segundo, número por número.
# Una versión que no se lee como números contesta que no.
anterior() {
  jq -en --arg a "$1" --arg b "$2" '($a | split(".") | map(tonumber)) < ($b | split(".") | map(tonumber))' >/dev/null 2>&1
}

# El plugin instalado, como `<nombre>@<versión>`, que `pedir` manda en cada pedido. La forma y
# lo que el servidor hace con él, en `src/server/shared/versionDelPlugin.ts`.
PLUGIN="$(jq -r 'select(.name and .version) | "\(.name)@\(.version)"' "$(manifiesto_instalado)" 2>/dev/null || true)"

# Manda un pedido y devuelve el cuerpo y el código, separados por un salto.
#
# `%{http_code}` vale 000 cuando no hubo respuesta, y esa es toda la diferencia que
# importa: sin respuesta el pedido espera, con respuesta ya está contestado. El quinto
# argumento es el plugin que escribió un pedido de la cola; sin él va el instalado, y vacío
# el pedido sale sin `X-Bitacora-Version`.
pedir() {
  local plugin="${5-$PLUGIN}"
  # El cuerpo entra por la entrada estándar de curl: un argumento tiene tope en el sistema, y
  # un stock de anuncios grande lo pasa.
  printf '%s' "$4" | curl -sS --max-time 20 -X "$1" \
    -H "Authorization: Bearer $2" \
    -H "Content-Type: application/json" \
    ${plugin:+-H "X-Bitacora-Version: $plugin"} \
    --data-binary @- -w $'\n%{http_code}' "$BASE$3" 2>/dev/null || printf '\n000'
}

# Escribe. Si no hubo red, guarda el pedido — CON su proyecto — para el próximo intento.
#
# Perder un hallazgo por un rato sin internet sería perder exactamente lo que la bitácora
# existe para no perder — pero un pedido que el SERVIDOR rechazó no espera nada: ya fue
# contestado, y reintentarlo lo repetiría en cada escritura sin que nunca entre.
escribir() {
  local metodo="$1" ruta="$2" cuerpo respuesta codigo salida
  # El JSON entra canalizado. Con la terminal como stdin, `cat` esperaría un cuerpo que
  # nadie va a tipear: sale diciéndolo.
  if [ -t 0 ]; then
    echo "Falta el JSON: \`$comando\` lo lee por stdin — canalizalo (… | bitacora-api $comando …) o pasalo con un heredoc." >&2
    exit 1
  fi
  cuerpo="$(cat)"
  # El cuerpo viaja como JSON: el que llega roto —un heredoc mal formado, que `jq` dejó vacío—
  # sale acá, antes de un pedido que el servidor rechazaría o que la cola guardaría sin cuerpo.
  jq -e . >/dev/null 2>&1 <<<"$cuerpo" || {
    echo "El cuerpo de \`$comando\` no es JSON: revisá el heredoc o lo que canalizaste." >&2
    exit 1
  }

  respuesta="$(pedir "$metodo" "$TOKEN" "$ruta" "$cuerpo")"
  codigo="${respuesta##*$'\n'}"
  salida="${respuesta%$'\n'*}"

  case "$codigo" in
  2*)
    printf '%s\n' "$salida"
    return 0
    ;;
  000)
    mkdir -p "$CONFIG_DIR"
    # El cuerpo entra a jq por la entrada estándar: un argumento tiene tope en el sistema.
    printf '%s' "$cuerpo" | jq -c --arg p "$PROYECTO" --arg m "$metodo" --arg r "$ruta" \
      --arg v "$PLUGIN" '{proyecto:$p, metodo:$m, ruta:$r, plugin:$v, cuerpo:.}' >>"$PENDIENTES"
    echo "Sin respuesta: queda en la cola ($PENDIENTES). Se sube en la próxima escritura." >&2
    return 1
    ;;
  *)
    # El 400 que junta varias reglas trae `detalles`: una regla por línea, con su clave.
    if jq -e '(.detalles // []) | length > 0' >/dev/null 2>&1 <<<"$salida"; then
      echo "El servidor dijo que no ($codigo): faltan arreglar estas reglas, todas a la vez:" >&2
      jq -r '.detalles[] | "  - [\(.clave)] \(.mensaje | gsub("\n"; "\n    "))"' <<<"$salida" >&2
    else
      echo "El servidor dijo que no ($codigo): $salida" >&2
    fi
    return 1
    ;;
  esac
}

# Sube lo que quedó en la cola, cada pedido con la llave de SU proyecto.
#
# Lo que entra se descuenta; lo que sigue sin respuesta espera otra vuelta; lo que el
# servidor rechaza se descarta diciéndolo, porque un pedido rechazado no mejora con el
# tiempo y quedarse en la cola lo volvería a mandar en cada escritura.
vaciar_cola() {
  [ -s "$PENDIENTES" ] || return 0
  local resto="$PENDIENTES.resto"
  : >"$resto"

  while IFS= read -r fila; do
    local proyecto metodo ruta plugin cuerpo llave respuesta codigo
    proyecto="$(jq -r '.proyecto // empty' <<<"$fila")"
    metodo="$(jq -r '.metodo' <<<"$fila")"
    ruta="$(jq -r '.ruta' <<<"$fila")"
    plugin="$(jq -r '.plugin // empty' <<<"$fila")"
    cuerpo="$(jq -c '.cuerpo' <<<"$fila")"

    llave="$(valor_de "${proyecto:-$PROYECTO}" || true)"
    if [ -z "$llave" ]; then
      echo "Descartado de la cola: no hay token para «${proyecto}» ($metodo $ruta)" >&2
      continue
    fi

    respuesta="$(pedir "$metodo" "$llave" "$ruta" "$cuerpo" "$plugin")"
    codigo="${respuesta##*$'\n'}"

    case "$codigo" in
    2*) echo "Subido de la cola: [$proyecto] $metodo $ruta" >&2 ;;
    000) printf '%s\n' "$fila" >>"$resto" ;;
    *) echo "Descartado de la cola ($codigo): $metodo $ruta — ${respuesta%$'\n'*}" >&2 ;;
    esac
  done <"$PENDIENTES"

  mv "$resto" "$PENDIENTES"
  [ -s "$PENDIENTES" ] || rm -f "$PENDIENTES"
}

comando="${1:-}"
shift || true

# Los argumentos que un comando necesita.
#
# Faltando uno se dice cuál y cómo se escribe: `set -u` cortaba con «$3: unbound
# variable», que nombra una variable interna que quien tipeó el comando nunca vio.
exige() {
  local cuantos="$1" uso="$2"
  shift 2
  if [ "$#" -lt "$cuantos" ]; then
    echo "Faltan argumentos — uso: bitacora-api [-p <proyecto>] $uso" >&2
    exit 1
  fi
}

# El verbo de la consulta de antes sigue respondiendo, y dice en una línea cuál es el de hoy.
aviso_viejo() { echo "· «${comando}» es de la consulta de antes y sigue respondiendo; hoy: $1" >&2; }

case "$comando" in
# La doctrina que la sesión cargó, la versión instalada y la última publicada. El mismo
# push que despliega el servidor publica el plugin, así que el servidor contesta la versión
# de su despliegue. El manifiesto dos niveles arriba de la carpeta de la skill cargada
# dice la doctrina de la sesión, que sigue con la que cargó aunque el comando instalado sea
# de otra versión. Sin carpeta compara la instalada contra la publicada. Sale 0 aunque haya
# versión nueva — estar atrás no corta el trabajo, lo avisa.
version)
  manifiesto="$(manifiesto_instalado)"
  nombre="$(jq -r '.name // "bitacora"' "$manifiesto" 2>/dev/null || echo bitacora)"
  instalada="$(jq -r '.version // empty' "$manifiesto" 2>/dev/null || true)"
  publicada="$(leer "/api/version" 2>/dev/null | jq -r --arg n "$nombre" '.[$n] // empty' || true)"
  cargada=""
  perfil=""
  if [ -n "${1:-}" ]; then
    cargado="$1/../../.claude-plugin/plugin.json"
    if [ -f "$cargado" ]; then
      # El manifiesto de otro plugin —la skill del colaborador con el shim en el del dueño—
      # deja `cargada` vacía, y la versión se compara como sin carpeta.
      cargada="$(jq -r --arg n "$nombre" 'select(.name == $n) | .version // empty' "$cargado" 2>/dev/null || true)"
    else
      echo "No encuentro el manifiesto de la skill cargada en $1; comparo la instalada contra la publicada."
    fi
    # Con la skill en la caché de un perfil (<perfil>/plugins/cache/…), la instalada sale del
    # `installed_plugins.json` de ese perfil: el shim es uno por máquina, en la versión más alta
    # de todos los perfiles (`plugin/hooks/ensure-shim.sh`).
    case "$1" in
      */plugins/cache/*)
        de_perfil="$(jq -r --arg n "$nombre" '(.plugins // .) | to_entries[] | select(.key | startswith($n + "@")) | .value[0].version // empty' \
          "${1%%/plugins/cache/*}/plugins/installed_plugins.json" 2>/dev/null | head -1 || true)"
        if [ -n "$de_perfil" ]; then
          instalada="$de_perfil"
          perfil="${1%%/plugins/cache/*}"
        fi
        ;;
    esac
  fi
  # `/reload-plugins` recarga el plugin y deja en el contexto el texto de la skill que ya se
  # leyó: la doctrina nueva entra al volver a invocarla.
  vieja=""
  if [ -n "$cargada" ] && [ -n "$instalada" ] && anterior "$cargada" "$instalada"; then
    vieja=1
    echo "Esta sesión corre la doctrina $cargada y la instalada es la $instalada: abrí una sesión nueva, o /reload-plugins y volvé a invocar la skill."
  fi
  if [ "$nombre" = "bitacora-colaborador" ]; then
    actualizar="claude plugin marketplace update bitacora-plugin && claude plugin update bitacora-colaborador@bitacora-plugin"
  else
    actualizar="claude plugin marketplace update bitacora && claude plugin update bitacora@bitacora"
  fi
  if [ -z "$publicada" ]; then
    echo "No pude consultar la última versión (sin red, o la llave venció). Seguí con el trabajo:"
    echo "las escrituras se encolan solas, y si la llave venció el camino es  bitacora-api renovar"
  elif [ -z "$instalada" ]; then
    echo "No encuentro el manifiesto instalado; la última publicada es $publicada."
  elif [ -n "$cargada" ] && anterior "$instalada" "$cargada" && ! anterior "$cargada" "$publicada"; then
    # La sesión cargó la publicada o una posterior y el shim apunta a una anterior: lo mueve
    # el próximo SessionStart (`plugin/hooks/ensure-shim.sh`).
    echo "Al día: la doctrina de esta sesión es la $cargada. El comando instalado sigue en la $instalada hasta la próxima sesión."
  elif [ "$instalada" = "$publicada" ]; then
    [ -n "$vieja" ] || echo "Al día: $instalada."
  elif anterior "$publicada" "$instalada"; then
    # La instalada salió en un push cuyo despliegue sigue en camino.
    [ -n "$vieja" ] || echo "Al día: $instalada, posterior a la publicada ($publicada)."
  elif [ -n "$perfil" ] && [ "$nombre" = "bitacora" ]; then
    # El perfil quedó atrás de la publicada y /reload-plugins vuelve a cargar la suya: el aviso
    # manda al `autoUpdate` del marketplace en la próxima sesión, o a /recargar.
    echo "Tu perfil (${perfil/#$HOME/~}) tiene instalada la $instalada y la publicada es la $publicada: la actualización automática la instala en tu próxima sesión, o /recargar la instala ya, cuando Fran lo pida."
  else
    echo "Hay una versión nueva: $publicada (instalada: $instalada)."
    [ -n "$vieja" ] || echo "La doctrina de ESTA sesión es la ${cargada:-instalada}: puede faltarle lo que la nueva cuenta."
    echo "Para traerla:  $actualizar"
    echo "Rige en la próxima sesión, o con /reload-plugins y volviendo a invocar la skill."
  fi
  # Lo que a ESTE proyecto le falta adaptar cuando el modelo de la bitácora cambió, avisado
  # una sola vez por proyecto: lo pide solo el paso cero de /thinking y de /bitacora, y la
  # puerta marca avisado lo que entrega. Después queda a pedido en `adaptacion`. Es un aviso
  # y nunca una puerta: fuera de un proyecto, sin red o sin llave, no dice nada, y nunca se
  # encola.
  carpeta="${1:-}"
  case "${carpeta%/}" in
  */skills/thinking | */skills/bitacora)
    if [ -n "${TOKEN:-}" ]; then
      respuesta="$(pedir POST "$TOKEN" "/api/adaptacion/aviso" '{}')"
      case "${respuesta##*$'\n'}" in
      2*)
        jq -r --arg n "$nombre" '
          (if $n == "bitacora-colaborador" then "en" else "es" end) as $i
          | .pendientes[]?
          | "\n⚠ Adaptación pendiente «\(.clave)» (rige desde \(.desde)):\n  \(.queCambio[$i])\n  → \(.queHacer[$i])"
        ' <<<"${respuesta%$'\n'*}" 2>/dev/null || true
        ;;
      esac
    fi
    ;;
  esac
  ;;
tablero) leer "/api/tablero" ;;
# El ciclo del encargo, leído por escritorio: lo que una sesión /coding puede tomar, lo
# que alguien tiene entre manos, y lo que espera la firma de /thinking. Cada plan trae
# su sub-área y su área; `item planes <id>` lo trae entero, con el handoff y el reporte.
encargados) leer "/api/items/planes?estado=encargado" ;;
en-curso) leer "/api/items/planes?estado=en-curso" ;;
entregados) leer "/api/items/planes?estado=entregado" ;;
# El taller dice SUB-ÁREA —antes «hilo»— y la API dice `lineas`: los tres nombres alcanzan
# lo mismo, para que la palabra que se lee y la que se tipea sean la misma.
subareas | hilos | lineas) leer "/api/lineas" ;;
subarea | hilo | linea)
  exige 1 "subarea <slug|alias>" "$@"
  leer "/api/lineas/$(uri "$1")"
  ;;
# Las adaptaciones de modelo que este proyecto todavía no hizo, con lo que su material
# dice hoy (`senales`), y las que ya cerró. El paso cero de /thinking y de /bitacora
# (`version`) avisa cada una una sola vez; acá quedan a pedido.
adaptacion) leer "/api/adaptacion" ;;
# Cierra una: el servidor comprueba lo comprobable y contesta 400 con lo que falta.
adaptado)
  exige 1 "adaptado <clave>   (p. ej. subareas)" "$@"
  vaciar_cola
  printf '{"clave":"%s"}' "$1" | escribir POST "/api/adaptacion"
  ;;
buscar)
  exige 1 "buscar <texto>" "$@"
  leer "/api/buscar?q=$(uri "$1")"
  ;;
# El sistema del proyecto en una llamada: el dominio, el stack, los flujos y las fuentes, MÁS las
# `verificaciones` que llegaron a su día (las pendientes cuyo `desde` es hoy o antes) y las
# instrucciones del ciclo en este tenant (el markdown crudo, o null). Las skills las trae el
# plugin y viven en el disco de la sesión. /thinking y /coding la hacen en su paso 0 y
# obedecen las instrucciones.
contexto) leer "/api/contexto" ;;
# Cómo se corre el ciclo acá, solas: dónde se para cada sesión, qué gatea un commit, cómo
# sale la PR, dónde se publica la review, cómo se factura, las fuentes, los registros.
# Es material del proyecto: la lee todo miembro. Sin cargar contesta 404.
instrucciones) leer_cuerpo "/api/instrucciones" "${1:-}" ;;
# De qué vive el cliente, con SUS palabras: a qué se dedica, qué vende, a quién llega y qué
# lo distingue. Es la primera lectura del proyecto — el glosario es su vocabulario, no él.
# Sin escribir contesta 404 diciendo qué va adentro.
dominio) leer_cuerpo "/api/dominio" "${1:-}" ;;
# Quiénes hacen a mano las gestiones que ya existen en el proyecto: lee la lista como se escribe, cada nombre
# con sus capas. Una lista canalizada acá sale nombrando `escribir-responsables`.
responsables)
  if [ -p /dev/stdin ] || [ -f /dev/stdin ]; then
    echo "responsables solo lee la lista. Para escribirla:  bitacora-api escribir-responsables < lista.json" >&2
    exit 1
  fi
  leer "/api/responsables"
  ;;
# La lista de responsables se escribe ENTERA por stdin, como JSON (dueño): reemplaza la que
# había, y `[]` la saca. Esta rama y `responsables` cuentan como entrada solo un pipe o un
# archivo: el shell de una sesión deja stdin abierto sin terminal.
#   bitacora-api escribir-responsables < lista.json
escribir-responsables)
  lista_json=""
  if [ -p /dev/stdin ] || [ -f /dev/stdin ]; then lista_json="$(cat)"; fi
  if [ -z "$(printf '%s' "$lista_json" | tr -d '[:space:]')" ]; then
    echo "escribir-responsables lee la lista entera por stdin:  bitacora-api escribir-responsables < lista.json" >&2
    echo '  [{"slug":"merch","nombre":{"es":"Merch","en":"Merch"},"tinta":"violeta","email":"merch@…"}] · [] la saca' >&2
    exit 1
  fi
  vaciar_cola
  printf '%s' "$lista_json" | escribir PUT "/api/responsables"
  ;;
# Los bots activos del dueño que escriben en el proyecto por el conector —los canales de Claude
# Duet—: cada ficha como se escribe, con su nombre, lo que hace y sus lecciones en todas sus capas;
# con un slug, esa, también la del bot retirado.
bots)
  if [ -n "${1:-}" ]; then leer "/api/bots/$(uri "$1")"; else leer "/api/bots"; fi
  ;;
# Da de alta la ficha de un bot, o la corrige (dueño): `{nombre, queHace, escritoEn?, lecciones?}`
# por stdin. El slug es el nombre corto con que firma, y `dueno` queda para el dueño. `lecciones`
# reescribe la lista entera —así se corrige o se retira una— y sin ella queda como estaba.
#   bitacora-api escribir-bot logs <<'JSON'
#   {"nombre":"Logs","queHace":"Revisa los registros de errores y escribe lo que encuentra como bug"}
#   JSON
escribir-bot)
  exige 1 "escribir-bot <slug>   < {\"nombre\",\"queHace\",\"escritoEn\"?,\"lecciones\"?}" "$@"
  vaciar_cola
  escribir PUT "/api/bots/$(uri "$1")"
  ;;
# Da de alta una ficha nueva: `{nombre, queHace, escritoEn?}` por stdin, y el slug que ya tiene la
# suya contesta 409 `botExistente`. Es la ruta con que un bot sin ficha se da de alta él mismo desde
# el conector (`POST /api/bots/<slug>` firmando con ese slug); desde la máquina la firma el dueño.
#   bitacora-api alta-bot ads <<'JSON'
#   {"nombre":"Cliencer Ads","queHace":"Analiza la pauta paga en Meta y escribe el análisis diario"}
#   JSON
alta-bot)
  exige 1 "alta-bot <slug>   < {\"nombre\",\"queHace\",\"escritoEn\"?}" "$@"
  vaciar_cola
  escribir POST "/api/bots/$(uri "$1")"
  ;;
# Retira un bot (dueño): su ficha queda para leer sus firmas con su nombre, y el bot ya no escribe
# ni abre su inbox. `--volver` lo vuelve a activar.
retirar-bot)
  exige 1 "retirar-bot <slug>   ·   retirar-bot <slug> --volver" "$@"
  vaciar_cola
  if [ "${2:-}" = "--volver" ]; then retiro='{"retirado":false}'; else retiro='{"retirado":true}'; fi
  printf '%s' "$retiro" | escribir PATCH "/api/bots/$(uri "$1")"
  ;;
# Thinking le escribe a un bot (dueño): `{texto, pieza?: {tipo, id}, leccion?}` por stdin. La pieza
# es una que firmó ese bot, y la lección entra a su ficha con el número del mensaje.
#   bitacora-api mensaje logs <<'JSON'
#   {"texto":"El pico del 12 era del deploy, no de la base: lo descarté","pieza":{"tipo":"bug","id":"<id>"},
#    "leccion":"Cruzar el pico con los deploys del día antes de abrir el bug"}
#   JSON
mensaje)
  exige 1 "mensaje <bot>   < {\"texto\",\"pieza\"?:{\"tipo\",\"id\"},\"leccion\"?}" "$@"
  vaciar_cola
  escribir POST "/api/bots/$(uri "$1")/mensajes"
  ;;
# El inbox de un bot sin mover su cursor (dueño): los mensajes, lo que pasó con sus piezas y con
# lo que nació de ellas, y sus lecciones, desde su cursor o desde el día que se pide.
inbox)
  exige 1 "inbox <bot> [<desde>]" "$@"
  leer "/api/bots/$(uri "$1")/inbox${2:+?desde=$(uri "${2:-}")}"
  ;;
# Declara si el proyecto se sostiene con tests (dueño), el dato que elige qué corre /coding.
# Antes de cada commit corre, con `sí`, la suite que existe, y con `no`, tipos y lint; el
# proyecto sin declarar vale `sí`. `contexto` lo lee en `proyecto.tests`.
#   bitacora-api escribir-tests no
escribir-tests)
  case "${1:-}" in
  sí | si) tests="sí" ;;
  no) tests="no" ;;
  *)
    echo "escribir-tests lleva sí o no:  bitacora-api escribir-tests no" >&2
    exit 1
    ;;
  esac
  vaciar_cola
  jq -n --arg tests "$tests" '{tests: $tests}' | escribir PUT "/api/tests"
  ;;
glosario) leer "/api/glosario" ;;
termino)
  exige 1 "termino <palabra|alias>" "$@"
  leer "/api/glosario/$(uri "$1")"
  ;;
flujos)
  # flujos [--area <slug>]: con área, los que viven en ella y los que tienen un paso que pasa por ahí.
  area_flujos=""
  while [ $# -gt 0 ]; do
    case "$1" in
    --area) area_flujos="${2:?Falta el área después de --area}"; shift 2 ;;
    *) echo "uso: bitacora-api flujos [--area <slug>]" >&2; exit 1 ;;
    esac
  done
  leer "/api/flujos${area_flujos:+?area=$(uri "$area_flujos")}"
  ;;
flujo)
  exige 1 "flujo <slug>" "$@"
  leer "/api/flujos/$(uri "$1")"
  ;;
# La bandeja de QA: los flujos cuyas pantallas esperan —por renovar primero, después los
# incompletos y los que no tienen ninguna—, cada uno con sus `pantallas` como las dice la lista.
cobertura)
  [ $# -eq 0 ] || { echo "uso: bitacora-api cobertura" >&2; exit 1; }
  salida_cobertura="$(leer "/api/flujos")" || exit 1
  printf '%s' "$salida_cobertura" | jq '
    ["por-renovar", "incompleto", "sin-pantallas"] as $orden
    | [.[] | select(.pantallas.estado != "al-dia")]
    | sort_by(.pantallas.estado as $e | $orden | index($e))
    | map({slug, nombre, url, pantallas})'
  ;;
stack) leer "/api/stack${1:+?flujos=1}" ;;
# ── LAS FUENTES: lo que el cliente entregó, con de cuándo es cada cosa ────────
#
# El registro entero llega en el orden que ES la regla de qué manda: las vivas del cliente
# arriba, las fechadas de la más nueva a la más vieja, las superadas al pie. Antes de decidir
# algo sobre un tema, esto contesta qué material hay y cuál manda.
#
#   bitacora-api fuentes                 (todas)
#   bitacora-api fuentes algolia         (las de ese tema: el slug de un área, de una sub-área o de una pieza)
#   bitacora-api fuentes busqueda,algolia (varios temas por coma: basta con que la fuente lleve uno — el área Y su sub-área)
#   bitacora-api fuentes "" hoja         (solo las hojas)
fuentes)
  ruta="/api/fuentes"
  sep="?"
  if [ -n "${1:-}" ]; then
    ruta="$ruta${sep}tag=$(uri "$1")"
    sep="&"
  fi
  [ -n "${2:-}" ] && ruta="$ruta${sep}clase=$(uri "$2")"
  leer "$ruta"
  ;;
fuente)
  exige 1 "fuente <slug>" "$@"
  leer "/api/fuentes/$(uri "$1")"
  ;;
# Las vivas cuya copia quedó vieja, con lo que hace falta para refrescarla: por dónde se
# lee (`procedencia`), su handle (`ref`), la huella de lo que ya tenemos y de cuándo es.
por-sincronizar)
  leer "/api/fuentes?vigencia=viva" |
    jq '[.[] | select(.esperaRefresco) | {slug, nombre, procedencia, ref, url, hash: (.espejo.hash // null), sincronizadoAt: (.espejo.sincronizadoAt // null)}]'
  ;;
# La lectura curada de una fuente: qué dice a la fecha, qué cambió y qué choca, sellada con
# la copia que se leyó. Pie: de qué copia es, y VIEJA cuando la copia cambió después.
lectura)
  exige 1 "lectura <slug>" "$@"
  leer "/api/fuentes/$(uri "$1")" | jq -r 'if .lectura then .lectura.cuerpo + "\n\n— sobre la copia " + .lectura.sobreHuella + " del " + .lectura.fecha +
    (if .lectura.vieja then " · VIEJA: la copia de hoy es " + (.espejo.hash // "otra") + ", y la reescribe /fuentes" else "" end)
    else "Sin lectura todavía: la escribe /fuentes con `bitacora-api curar " + .slug + " <huella>`, sobre la copia " + (.espejo.hash // "que falta") end,
    (if (.decisiones // []) | length > 0 then "\nLas decisiones que la zanjan:\n" + ([.decisiones[] | "- " + (.punto // .titulo) + ": " +
      (if .estado == "abierta" then "espera a quien decide (" + .url + ")" else (.veredicto // .estado) end)] | join("\n")) else empty end)'
  ;;
# Escribe la lectura curada de una fuente sobre la copia que se leyó: la huella es la de su
# espejo (`fuente <slug> | jq -r .espejo.hash`), y otra contesta 400 `lecturaSobreOtraCopia`.
# El cuerpo, por stdin, lleva «Lo que dice» —su primera oración es el titular—, «Qué cambió»
# cuando reemplaza a otra y «Lo que choca» (400 `lecturaIncompleta`, `seccionLarga`).
#
#   bitacora-api curar attribute-register 3f2a9c0d1e4b5a6f <<'MD'
#   # Lo que dice
#   …
#   # Lo que choca
#   Ninguna
#   MD
curar)
  exige 2 "curar <slug> <huella de la copia leída>   < el cuerpo en markdown" "$@"
  vaciar_cola
  jq -Rsc --arg h "$2" '{cuerpo: ., sobreHuella: $h}' |
    escribir PUT "/api/fuentes/$(uri "$1")/lectura"
  ;;
# Los accesos directos del proyecto: las direcciones de afuera a las que se entra todos
# los días — el engine, el repo, el tablero de tickets, el diseño.
accesos) leer "/api/enlaces" ;;   # con su `usuario`/`clave`, el que la pide
# Qué falta HACER: del proyecto entero, o de una sub-área si se la nombra. El segundo argumento
# filtra por estado — `acciones "" pendiente` es el frente del proyecto sin lo ya cerrado.
# Los nombres anteriores al modelo de tipos. Siguen resolviendo contra su colección vieja
# —una instalación sin actualizar no se queda sin puerta— y avisan por dónde va el trabajo
# hoy, para que quien los lea no aprenda el vocabulario que se fue.
acciones)
  echo "· El trabajo por hacer es un PLAN: bitacora-api abiertos planes" >&2
  ruta="/api/acciones"
  sep="?"
  if [ -n "${1:-}" ]; then
    ruta="$ruta${sep}linea=$(uri "$1")"
    sep="&"
  fi
  [ -n "${2:-}" ] && ruta="$ruta${sep}estado=$(uri "$2")"
  leer "$ruta"
  ;;
pieza)
  exige 1 "pieza <slug|alias>" "$@"
  leer "/api/stack/$(uri "$1")"
  ;;
# Lo que falta traducir: lo que no tiene la capa y lo que la tiene vieja.
por-traducir) leer "/api/traducir?idioma=${1:-en}" ;;
# Las áreas: los mundos del proyecto, con cuántas sub-áreas vive cada uno.
#
# Con un slug detrás contesta por ESA área, sea `areas` o `area`: quien tipeó el plural
# con un slug quiso una sola, y devolverle la lista entera le daba otra cosa sin avisar.
# El área trae su `estado` resumido y sus `objetivos`: los abiertos que la declaran en sus
# `areas` o que nombra alguna pieza abierta de sus lugares, cada uno con su enlace.
areas | area)
  if [ "$#" -ge 1 ]; then
    leer "/api/areas/$(uri "$1")"
  else
    leer "/api/areas"
  fi
  ;;
# La definición del área: la foto de qué es ese mundo hoy, con su historia detrás.
#
# Contesta la vigente entera —su cuerpo con el mundo del área (# Qué es, la sexta cuando la
# lleva, # El mapa; # Dónde estamos en la foto de antes), su `entrada`, su hito, el plan que la
# produjo— más la cadena (`anterior`, `siguiente`, `fotos`) y `desde`: lo que se firmó y qué
# fuente cambió después de tomarla, que es la señal de que toca reescribirla. La foto que trae «Lo que sigue» suma los planes y
# las gestiones abiertas del área que la sección no nombra (`desde.planes`, con su tipo y su
# enlace).
# Con `--version N` contesta una foto anterior. Sin ninguna foto, 404 diciendo cómo se toma.
estado)
  exige 1 "estado <area> [--version N]" "$@"
  if [ "${2:-}" = "--version" ] && [ -n "${3:-}" ]; then
    leer "/api/areas/$(uri "$1")/estado?version=$(uri "$3")"
  else
    leer "/api/areas/$(uri "$1")/estado"
  fi
  ;;
# El libro de un área o de un objetivo: lo que se fue decidiendo y haciendo, lo más reciente
# arriba —la decisión tomada, el plan firmado, el bug arreglado, el análisis escrito, la
# simulación concluida, el client-report entregado y la entrada anotada—. Cada renglón trae
# su `fecha`, su `clase` (`pieza` o `entrada`), su `tipo`, su título y su `enlace`.
libro)
  exige 1 "libro <area>   |   libro objetivo <id>" "$@"
  if [ "$1" = "objetivo" ] || [ "$1" = "objetivos" ]; then
    exige 2 "libro objetivo <id>" "$@"
    leer "/api/libro?objetivo=$(uri "$2")"
  else
    leer "/api/libro?area=$(uri "$1")"
  fi
  ;;
secciones) leer "/api/secciones" ;;
reviews) leer "/api/reviews" ;;
# ─────────────────────────────────────────────────────────────────────────────
# PONER UNA PIEZA AFUERA — se lee sin cuenta, con su contraseña, y nada más que esa pieza.
#
# La respuesta trae lo que se manda: `enlace`, su `contrasena` y `paraMandar`, que son los
# dos juntos listos para pegar en un mensaje. Quien abre el enlace escribe la contraseña
# una vez y lee la página, sin cuenta y sin login. El resto del proyecto —el tablero, el
# hilo, las otras piezas— sigue adentro, y el espejo público no tiene navegación, así que
# de una pieza publicada no se llega a nada más.
#
# `--contrasena <la que quieras>` (6 caracteres o más) pone la tuya; sin el flag la pieza
# conserva la que ya tenía, y la que sale por primera vez recibe la contraseña de la casa,
# la misma para toda pieza nueva. Publicar de nuevo con `--contrasena` es la forma de
# cambiarla.
#
# `--idioma <es|en|…>`, uno de los del proyecto, fija la capa que abre el enlace: afuera la
# pieza se lee en ese idioma solo. Sin el flag conserva el que tenía, y la que sale por
# primera vez abre en la capa de afuera de hoy (el inglés donde el proyecto lo declara). La
# respuesta dice en cuál quedó (`idioma`).
#
# La pieza se nombra como se la lee: `<subarea> <slug>` para lo que cuelga de un hilo,
# `objetivo <id>` para un objetivo y `analisis <id>` para un análisis, que se leen en su
# página del proyecto, y la sección sola
# para una review, que es una sección de un solo documento. Publicar abre también los
# archivos que ese texto muestra —las capturas, el PDF que un client-report entregó— y
# `privado` los cierra con ella. El objetivo abre además cada pieza que lo persigue, con su
# misma contraseña y en su idioma: la respuesta las lista en `piezas`, y en `sinCapa` las
# que se leen en su original porque no tienen la capa de ese idioma.
#
# Es del dueño del proyecto: la llave de un colaborador recibe un 403.
# ─────────────────────────────────────────────────────────────────────────────
publicar | privado)
  exige 1 "$comando <subarea> <slug>   |   $comando objetivo <id>   |   $comando analisis <id>   |   $comando <seccion>   |   $comando <linea|seccion|flujo> <contenedor> <slug>   [--contrasena <…>] [--idioma <…>]" "$@"
  vaciar_cola
  [ "$comando" = publicar ] && afuera=true || afuera=false

  # Los flags salen de los argumentos antes de contarlos: lo que queda es el nombre de la pieza.
  contrasena="" idioma="" nombrada=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --contrasena) contrasena="${2:-}" && shift && shift || true ;;
    --idioma) idioma="${2:-}" && shift && shift || true ;;
    *) nombrada+=("$1") && shift ;;
    esac
  done
  set -- ${nombrada[@]+"${nombrada[@]}"}

  # Las formas de nombrar la pieza: la elige la cantidad de argumentos y, con DOS, la
  # primera palabra:
  #
  #   · con TRES, la explícita: el contenedor con su nombre, igual que `documento` y
  #     `mudar-documento`. Es la que sirve cuando la sección tiene varios documentos, o
  #     archivos propios, o cuando el texto vive en un flujo.
  #   · con DOS, `objetivo` y su id, o `analisis` y su id: la pieza del proyecto, por el id
  #     que su dirección lleva.
  #   · con DOS, el hilo y el slug: la dirección de lo que cuelga de un ticket.
  #   · con UNO, la sección sola: la review, que es una sección de un solo documento.
  #
  # El cuerpo se arma ANTES del pipe: lo que se valida acá tiene que poder cortar el
  # script, y `algo | escribir` corre en un subshell — un `exit` ahí abajo deja pasar un
  # cuerpo vacío y manda el pedido igual.
  campo=hilo
  case "$#:${1:-}" in
  3:linea | 3:hilo) contenedor="$2" pieza="$3" ;;
  3:seccion | 3:flujo) campo="$1" contenedor="$2" pieza="$3" ;;
  3:*)
    echo "El contenedor es linea, seccion o flujo (llegó «$1»)." >&2
    exit 1
    ;;
  2:linea | 2:hilo | 2:seccion | 2:flujo)
    echo "A «$comando $1 $2» le falta el slug de la pieza." >&2
    echo "  · $comando <subarea> <slug>" >&2
    echo "  · $comando objetivo <id>" >&2
    echo "  · $comando analisis <id>" >&2
    echo "  · $comando <seccion>                                 (una review)" >&2
    echo "  · $comando <linea|seccion|flujo> <contenedor> <slug>" >&2
    exit 1
    ;;
  2:objetivo | 2:objetivos | 2:analisis) campo="$1" contenedor="$2" pieza=""
    [ "$campo" = "objetivos" ] && campo=objetivo
    ;;
  2:*) contenedor="$1" pieza="$2" ;;
  1:*) campo=seccion contenedor="$1" pieza="" ;;
  0:*)
    echo "Falta nombrar la pieza. Las formas son:" >&2
    echo "  · $comando <subarea> <slug>" >&2
    echo "  · $comando objetivo <id>" >&2
    echo "  · $comando analisis <id>" >&2
    echo "  · $comando <seccion>                                 (una review)" >&2
    echo "  · $comando <linea|seccion|flujo> <contenedor> <slug>" >&2
    exit 1
    ;;
  # Un argumento de más cae acá, y va al final porque un `case` resuelve en orden: puesto
  # antes tapaba la forma de la sección sola. Sin esta rama, lo que se nombraba pasaba a
  # ser la palabra `linea` y el servidor contestaba sobre una sección que nadie nombró.
  *)
    echo "Sobran argumentos. Las formas son:" >&2
    echo "  · $comando <subarea> <slug>" >&2
    echo "  · $comando objetivo <id>" >&2
    echo "  · $comando analisis <id>" >&2
    echo "  · $comando <seccion>                                 (una review)" >&2
    echo "  · $comando <linea|seccion|flujo> <contenedor> <slug>" >&2
    exit 1
    ;;
  esac

  # El tipo del proyecto viaja como la API lo nombra: su tipo y su id.
  jq -cn --argjson p "$afuera" --arg k "$campo" --arg c "$contenedor" --arg s "$pieza" --arg w "$contrasena" --arg i "$idioma" \
    '{publico:$p}
     + (if $k == "objetivo" or $k == "analisis" then {tipo:$k, id:$c} else {($k): $c} end)
     + (if $s == "" then {} else {slug:$s} end) + (if $w == "" then {} else {contrasena:$w} end)
     + (if $i == "" then {} else {idioma:$i} end)' |
    escribir PUT "/api/publicacion"
  ;;
# Qué está afuera hoy, con el enlace, la contraseña y el idioma de cada uno (`paraMandar`
# trae el enlace y la contraseña juntos): lo que se pregunta antes de mandar una dirección, y
# de un tirón el día que se quiera cerrar todo.
publicados) leer "/api/publicacion" ;;
horas) leer "/api/trabajo" ;;
informes) leer "/api/informes" ;;
informe)
  # informe <AAAA-MM>                  → el informe de horas de ese mes, con los datos que subió su cierre
  # informe <AAAA-MM> <archivo.json>   → lo sube entero, o reemplaza el que había, y contesta los
  #                                      totales que la página va a mostrar: la cuenta se compara ahí
  exige 1 "informe <AAAA-MM> [archivo.json]" "$@"
  if [ -n "${2:-}" ]; then
    [ -f "$2" ] || {
      echo "No encuentro «$2»: el informe se sube desde su archivo JSON." >&2
      exit 1
    }
    vaciar_cola
    escribir PUT "/api/informes/$(uri "$1")" <"$2"
  else
    leer "/api/informes/$(uri "$1")"
  fi
  ;;
publicar-informe | privado-informe)
  # El informe del mes afuera —se lee sin cuenta, con su contraseña— o de vuelta adentro. La
  # respuesta trae `enlace`, `contrasena`, `paraMandar` e `idioma`; `--contrasena <…>` pone la
  # tuya y `--idioma <…>` el idioma en que se lee afuera, como en `publicar`.
  exige 1 "$comando <AAAA-MM> [--contrasena <…>] [--idioma <…>]" "$@"
  vaciar_cola
  [ "$comando" = publicar-informe ] && afuera=true || afuera=false
  periodo="$1" && shift
  contrasena="" idioma=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --contrasena) contrasena="${2:-}" && shift && shift || true ;;
    --idioma) idioma="${2:-}" && shift && shift || true ;;
    *) echo "No conozco «$1». Uso: $comando <AAAA-MM> [--contrasena <…>] [--idioma <…>]" >&2 && exit 1 ;;
    esac
  done
  jq -n --arg p "$periodo" --argjson a "$afuera" --arg w "$contrasena" --arg i "$idioma" \
    '{informe: $p, publico: $a} + (if $w == "" then {} else {contrasena:$w} end)
     + (if $i == "" then {} else {idioma:$i} end)' | escribir PUT "/api/publicacion"
  ;;
publicar-estado | privado-estado)
  # El estado de un área afuera —se lee sin cuenta, con su contraseña— o de vuelta adentro. Se
  # publica el área entera: el enlace abre la foto vigente y las anteriores por `?version=`, y
  # sigue andando cuando el área toma una foto nueva. La respuesta trae `enlace`, `contrasena`,
  # `paraMandar` e `idioma`; `--contrasena <…>` pone la tuya y `--idioma <…>` el idioma en que
  # se lee afuera, como en `publicar`.
  exige 1 "$comando <área> [--contrasena <…>] [--idioma <…>]" "$@"
  vaciar_cola
  [ "$comando" = publicar-estado ] && afuera=true || afuera=false
  area="$1" && shift
  contrasena="" idioma=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --contrasena) contrasena="${2:-}" && shift && shift || true ;;
    --idioma) idioma="${2:-}" && shift && shift || true ;;
    *) echo "No conozco «$1». Uso: $comando <área> [--contrasena <…>] [--idioma <…>]" >&2 && exit 1 ;;
    esac
  done
  jq -n --arg e "$area" --argjson a "$afuera" --arg w "$contrasena" --arg i "$idioma" \
    '{estado: $e, publico: $a} + (if $w == "" then {} else {contrasena:$w} end)
     + (if $i == "" then {} else {idioma:$i} end)' | escribir PUT "/api/publicacion"
  ;;
# Los adjuntos del proyecto, o los de un área; con `--flujo <slug>`, las capturas de los pasos
# de ese flujo: la vigente de cada paso y las anteriores.
adjuntos)
  if [ "${1:-}" = "--flujo" ]; then
    exige 2 "adjuntos --flujo <slug>" "$@"
    leer "/api/adjuntos?flujo=$(uri "$2")"
  else
    leer "/api/adjuntos${1:+?linea=$(uri "${1:-}")}"
  fi
  ;;
# Baja un adjunto con la llave del proyecto: la maqueta que un plan sigue, el «antes» de un
# pedido. Toma la `ruta` que contestan `adjuntos`, `capturar` y `pedido`, o su `url`
# (`/adjunto/…`, ya codificada); sin destino queda con su nombre en la carpeta actual, y un
# destino que es carpeta lo recibe adentro. La llave viaja solo al servidor de la bitácora.
bajar)
  exige 1 "bajar <ruta> [destino]   (la ruta que contestó adjuntos, capturar o pedido; sin destino, a la carpeta actual)" "$@"
  ruta_bajar="$1"
  case "$ruta_bajar" in
  http://* | https://*)
    [ "${ruta_bajar#"$BASE"/adjunto/}" != "$ruta_bajar" ] ||
      { echo "«${ruta_bajar}» es de otro servidor: bajar pide adjuntos de $BASE." >&2; exit 1; }
    camino_bajar="${ruta_bajar#"$BASE"}"
    ;;
  /adjunto/*) camino_bajar="$ruta_bajar" ;;
  *)
    camino_bajar="/adjunto"
    IFS='/' read -r -a tramos_bajar <<<"${ruta_bajar#/}"
    for tramo in "${tramos_bajar[@]}"; do camino_bajar="$camino_bajar/$(uri "$tramo")"; done
    ;;
  esac
  # El nombre del archivo es el último tramo, decodificado.
  nombre_bajar="${camino_bajar##*/}"
  nombre_bajar="$(printf '%b' "${nombre_bajar//%/\\x}")"
  destino_bajar="${2:-.}"
  [ -d "$destino_bajar" ] && destino_bajar="${destino_bajar%/}/$nombre_bajar"
  parcial_bajar="$destino_bajar.parcial"
  # La bajada larga corre sin techo de tiempo y se corta cuando se estanca, como la subida:
  # el archivo que sube entero baja entero. La que se corta a mitad de camino termina en
  # `000`, y su archivo parcial se borra. El servidor decide el permiso y redirige a la
  # dirección firmada del almacén; `curl -L` la sigue, y la llave queda en el servidor de la
  # bitácora, porque curl manda el `Authorization` solo a él.
  codigo="$(curl -sS -L --connect-timeout 20 --speed-limit 1024 --speed-time 60 \
    -H "Authorization: Bearer $TOKEN" -o "$parcial_bajar" \
    -w '%{http_code}' "$BASE$camino_bajar" 2>/dev/null || printf '\n000')"
  codigo="${codigo##*$'\n'}"
  case "$codigo" in
  2*) mv "$parcial_bajar" "$destino_bajar" && echo "$destino_bajar" ;;
  000) rm -f "$parcial_bajar"; echo "La bajada de $camino_bajar se cortó o no tuvo respuesta del servidor ($BASE): volvé a correr el comando." >&2; exit 1 ;;
  *)
    echo "El servidor no dio $camino_bajar ($codigo): $(cat "$parcial_bajar" 2>/dev/null)" >&2
    rm -f "$parcial_bajar"
    exit 1
    ;;
  esac
  ;;
# La pieza en papel: pide a la API su documento de imprenta y lo imprime el Chrome de la
# máquina (plugin/pdf.mjs), con el diseño de la app y los adjuntos incrustados. El idioma es
# el de `-i` —sin él, la capa de afuera de hoy—; sin --salida queda en la carpeta actual.
pdf)
  exige 2 "pdf <tipo> <id> [--salida <carpeta>] [--abrir]   (el tipo en plural, como en la app: pdf analisis <id>)" "$@"
  tipo_pdf="$1"
  id_pdf="$2"
  shift 2
  # El directorio del plugin, resuelto desde el shim: un symlink relativo se resolvería
  # contra el cwd, así que se sigue entero.
  PLUGIN_SH="${BASH_SOURCE[0]}"
  while [ -L "$PLUGIN_SH" ]; do
    destino="$(readlink "$PLUGIN_SH")"
    case "$destino" in
    /*) PLUGIN_SH="$destino" ;;
    *) PLUGIN_SH="$(dirname "$PLUGIN_SH")/$destino" ;;
    esac
  done
  PLUGIN_DIR="$(cd "$(dirname "$PLUGIN_SH")" && pwd)"
  BITACORA_BASE="$BASE" BITACORA_TOKEN="$TOKEN" BITACORA_IDIOMA="$IDIOMA" \
    node "$PLUGIN_DIR/pdf.mjs" "$tipo_pdf" "$id_pdf" "$@"
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# LOS TIPOS DE UNA SUB-ÁREA — analisis · ideas · guiones · planes · bugs · gestiones · verificaciones · solicitudes · client-reports · decisiones · simulaciones · consultas · consultas-cliente · chequeos · objetivos
#
# Una sub-área es el lugar y adentro cuelgan cosas de tipo distinto. El tipo se nombra
# en plural y en la misma palabra que se lee en la app, así lo que se escribe y lo
# que se navega dicen igual.
# ─────────────────────────────────────────────────────────────────────────────
tipo)
  exige 1 "tipo <analisis|briefs|ideas|guiones|planes|bugs|gestiones|verificaciones|solicitudes|client-reports|decisiones|simulaciones|consultas|consultas-cliente|chequeos|objetivos> [estado]" "$@"
  leer "/api/items/$(uri "$1")${2:+?estado=$(uri "${2:-}")}"
  ;;
abiertos)
  # Con la palabra de prioridad deja solo esas: `abiertos bugs critico` son los críticos sin cerrar,
  # y `abiertos planes algun-dia` lo que espera su momento en todas las áreas.
  exige 1 "abiertos <analisis|briefs|ideas|guiones|planes|bugs|gestiones|verificaciones|solicitudes|client-reports|decisiones|simulaciones|consultas|consultas-cliente|chequeos|objetivos> [prioridad]" "$@"
  leer "/api/items/$(uri "$1")?abiertos${2:+&prioridad=$(uri "${2:-}")}"
  ;;
de-la-subarea | del-hilo)
  exige 2 "de-la-subarea <subarea> <tipo>" "$@"
  leer "/api/hilos/$(uri "$1")/$(uri "$2")"
  ;;
# Un ítem entero, con su cuerpo y su historia: es cómo se relee lo que se escribió.
item)
  exige 2 "item <tipo> <id>" "$@"
  leer "/api/items/$(uri "$1")/$(uri "$2")"
  ;;
# La capa traducida de un ítem, con la huella del original que tradujo.
traducir-item)
  exige 2 "traducir-item <tipo> <id>   < {\"traduccion\":{…}}" "$@"
  vaciar_cola
  escribir PATCH "/api/items/$(uri "$1")/$(uri "$2")"
  ;;
# El objetivo es del proyecto y nace sin lugar. El área que todavía escribe la sesión del
# modelo anterior se acepta, y el aviso dice que no se usó.
objetivo)
  if [ -t 0 ] && [[ "${1:-}" =~ ^[0-9a-f]{24}$ ]]; then
    echo "«$1» tiene forma de id, y \`objetivo\` da de alta uno nuevo con su JSON por stdin: la lectura de ese objetivo es \`bitacora-api item objetivo $1\`." >&2
    exit 1
  fi
  [ "$#" -eq 0 ] || echo "El objetivo es del proyecto y nace sin lugar: «$1» no se usa." >&2
  vaciar_cola
  escribir POST "/api/objetivos"
  ;;
# El análisis es del proyecto y nace sin lugar, etiquetado con las áreas que traiga su JSON.
# Con un área en el comando, el alta va por la puerta del lugar —alias de la suya— y esa área
# queda primera entre sus etiquetas.
analisis)
  if [ -t 0 ] && [[ "${1:-}" =~ ^[0-9a-f]{24}$ ]]; then
    echo "«$1» tiene forma de id, y \`analisis\` da de alta uno nuevo con su JSON por stdin: la lectura de ese análisis es \`bitacora-api item analisis $1\`." >&2
    exit 1
  fi
  vaciar_cola
  if [ "$#" -eq 0 ]; then
    escribir POST "/api/analisis"
  else
    escribir POST "/api/hilos/$(uri "$1")/analisis"
  fi
  ;;
brief | idea | guion | plan | bug | gestion | verificacion | solicitud | client-report | simulacion | consulta | consulta-cliente | chequeo)
  exige 1 "$comando <subarea>   < JSON" "$@"
  # Un id donde va la sub-área es la lectura confundida con el alta: se nombra la lectura.
  if [ -t 0 ] && [[ "$1" =~ ^[0-9a-f]{24}$ ]]; then
    echo "«$1» tiene forma de id, y \`$comando <subarea>\` da de alta uno nuevo con su JSON por stdin: la lectura de ese $comando es \`bitacora-api item $comando $1\`." >&2
    exit 1
  fi
  case "$comando" in
    consulta) aviso_viejo "\`decision <área>\` abre una consulta —abierta, con su \`decide\`— y \`tanda <área>\` junta varias" ;;
    consulta-cliente) aviso_viejo "\`decision <área>\` con \`\"decide\":\"cliente\"\`, su \`pregunta\` y su \`urgencia\`, después de revisar las fuentes" ;;
  esac
  vaciar_cola
  case "$comando" in
    brief) ruta_tipo=briefs ;;
    idea) ruta_tipo=ideas ;;
    guion) ruta_tipo=guiones ;;
    plan) ruta_tipo=planes ;;
    bug) ruta_tipo=bugs ;;
    gestion) ruta_tipo=gestiones ;;
    verificacion) ruta_tipo=verificaciones ;;
    solicitud) ruta_tipo=solicitudes ;;
    client-report) ruta_tipo=client-reports ;;
    simulacion) ruta_tipo=simulaciones ;;
    consulta) ruta_tipo=consultas ;;
    consulta-cliente) ruta_tipo=consultas-cliente ;;
    chequeo) ruta_tipo=chequeos ;;
  esac
  escribir POST "/api/hilos/$(uri "$1")/$ruta_tipo"
  ;;
# Retirado el 2026-11-05: el servidor contesta 400 tipoRetirado y dice qué se escribe en su lugar
# (el bloqueo del plan, `corregir planes <id>` con su `bloqueadoPor`).
a-gestion)
  exige 1 "a-gestion <plan-id>   < {\"responsable\":\"<slug>\",\"cuerpo\":{\"es\":\"# Qué hace falta\\n…\\n\\n# Cómo se comprueba\\n…\"}}" "$@"
  vaciar_cola
  escribir POST "/api/items/planes/$(uri "$1")/gestion"
  ;;
# Lo que dejaron las reviews. Sin nada, las clases de FIX: cada una con sus reviews, el
# peldaño que debió frenarla, qué pasó con sus FIX y si se repite (`seRepite`); con una
# clase, esa entera. Con --bandeja, lo que junta
# un acumulador —nit o harness—, cada hallazgo con su id; --review lo acota a una review.
hallazgos)
  bandeja="" review_de=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --bandeja) bandeja="${2:-}" && shift 2 ;;
    --review) review_de="${2:-}" && shift 2 ;;
    *) break ;;
    esac
  done
  if [ -n "$bandeja" ] || [ -n "$review_de" ]; then
    consulta=""
    [ -z "$bandeja" ] || consulta="bandeja=$(uri "$bandeja")"
    [ -z "$review_de" ] || consulta="${consulta:+$consulta&}review=$(uri "$review_de")"
    leer "/api/hallazgos?$consulta"
  elif [ "$#" -ge 1 ]; then
    leer "/api/hallazgos?clase=$(uri "$1")"
  else
    leer "/api/hallazgos"
  fi
  ;;
# El reporte de harness de este proyecto: los hallazgos de la bandeja harness, las filas
# abiertas del área harness y las clases de FIX, cada cosa con su enlace. --desde trae lo que llegó o se movió después de esa fecha; --version,
# los hallazgos y las filas escritos con esa versión del plugin o una posterior; --cuentas
# (más arriba) recorre todas las llaves de la máquina.
harness)
  desde_harness=""
  version_harness=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --desde) desde_harness="${2:?Falta la fecha después de --desde}" && shift 2 ;;
    --version) version_harness="${2:?Falta la versión después de --version}" && shift 2 ;;
    *) echo "«$1» no es una opción de harness — uso: bitacora-api harness [--cuentas] [--desde <fecha>] [--version <plugin>@<x.y.z>]" >&2 && exit 1 ;;
    esac
  done
  consulta_harness=""
  [ -z "$desde_harness" ] || consulta_harness="desde=$(uri "$desde_harness")"
  [ -z "$version_harness" ] || consulta_harness="${consulta_harness:+$consulta_harness&}version=$(uri "$version_harness")"
  leer "/api/harness${consulta_harness:+?$consulta_harness}"
  ;;
# Un hallazgo entero, con su historia; con el JSON de su suerte como segundo argumento, se
# la da: el rol que lo juzga dice qué pasó con él.
hallazgo)
  exige 1 "bitacora-api hallazgo <id> ['{\"suerte\":\"diferido\"}']" "$@"
  if [ "$#" -ge 2 ]; then
    vaciar_cola
    printf '%s' "$2" | escribir PATCH "/api/hallazgos/$(uri "$1")"
  else
    leer "/api/hallazgos/$(uri "$1")"
  fi
  ;;
mover)
  exige 2 "mover <tipo> <id>   < JSON" "$@"
  vaciar_cola
  escribir PATCH "/api/items/$(uri "$1")/$(uri "$2")"
  ;;
# La firma de una propuesta de una idea: las palabras de la persona sobre la propuesta n,
# con la fecha que estampa el servidor. Es el HITL del paso 0 creativo — la idea pasa a
# hecho cuando no falta ninguna.
resolver)
  exige 3 "resolver ideas <id> <n-de-propuesta>   < {\"resolucion\":\"…\"}" "$@"
  vaciar_cola
  escribir PATCH "/api/items/$(uri "$1")/$(uri "$2")/propuestas/$(uri "$3")"
  ;;
# Un campo del brief, contestado o corregido: el valor nuevo con quién lo dice; la fecha la
# estampa el servidor y lo que el campo decía queda en su historia.
campo-del-brief)
  exige 2 "campo-del-brief <id> <campo>   < {\"valor\":\"…\",\"quien\":\"<tenant> · <sesión>\"}" "$@"
  vaciar_cola
  escribir PATCH "/api/items/briefs/$(uri "$1")/campos/$(uri "$2")"
  ;;
# La firma del guion tiene su puerta (`firmar guiones`, abajo, en el `firmar` unificado): el
# veredicto de la persona con los hooks que sí se producen, con el autor y la fecha que
# estampa el servidor. Es el HITL del cómo — el guion pasa a hecho sellado.
# Suma campos a la ficha de una pieza: el servidor la funde con la que tenía, así se agrega
# la review o el entregable sin reescribir lo demás. Los campos van como tercer argumento o
# por stdin.
ficha)
  exige 2 "ficha <tipo> <id> '{\"review\":\"…\"}'   (o el JSON por stdin)" "$@"
  vaciar_cola
  if [ "$#" -ge 3 ]; then campos="$3"; else campos="$(cat)"; fi
  printf '%s' "$campos" | jq -ce 'if type == "object" then {ficha: .} else error("la ficha es un objeto: {\"clave\":\"valor\"}") end' |
    escribir PATCH "/api/items/$(uri "$1")/$(uri "$2")"
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# EL CICLO DEL ENCARGO — el plan lleva el handoff en el cuerpo y el reporte al volver.
#
# /thinking lo escribe con `plan <subarea>` y "estado":"encargado"; /coding lo toma y lo
# entrega; /thinking lo firma, o lo devuelve con la ronda siguiente en el cuerpo. Son
# azúcar sobre `mover planes <id>`: el estado lo pone el verbo, así nadie lo tipea mal.
# El servidor cobra el contrato en las dos puntas: desde que el plan nace —el alta, el cuerpo
# que se reescribe sin empezar, encargarlo y tomarlo—, el cuerpo con sus nueve secciones
# (Qué cambia · Fuente · Tarea · La idea · Destino · Contexto · Patrón a seguir · Alcance · Fuera de
# alcance), su queEs y su visual (ninguna · captura · chequeo: qué se mira de lo que
# entrega); para llegar a entregado, el reporte con sus siete
# (Hecho · Cómo quedó · Evidencia · Decisiones sobre la marcha · Fricciones · Para decidir ·
# Pendientes fuera de alcance; Cómo quedó, Decisiones sobre la marcha y las tres últimas van siempre y dicen «Ninguna»
# cuando no hubo: una sección ausente o vacía rebota como olvido) y adónde volvió el trabajo en la
# ficha: pr, o entregable cuando el encargo es contenido. El plan con `contrato: "produccion"`
# es el encargo de una pieza de contenido: ocho secciones (Qué cambia · Fuente · Tarea · El
# plan en origen · La marca · Restricciones · Lo aprobado · Destino), sin visual, y su reporte de siete
# (Hecho · Cómo quedó · Dónde vive · Gasto · Decisiones sobre la marcha · Fricciones · Para
# decidir) con ficha.entregable. Firmar a hecho espera al chequeo abierto del plan (400
# firmaEsperaElChequeo) y cierra los que lo declaran: el contestado pasa a aplicado, y el
# abierto a descartado solo con el OK de `firmar --sin-chequeo`.
# Un 400 nombra todo lo que falta de una vez, con lo que cada sección afirma.
# La nota va también a `ficha.destino`: las listas —en-curso, bandeja— sirven la ficha y
# no la historia, y quién tiene un plan se pregunta desde una lista.
# El plan de la pieza de un proyecto, encargado a la productora: lo escribe la sesión de marketing en su
# propio proyecto y, con el OK de Fran, este gesto lo pasa a `encargado` con `ficha.para: "productora"`
# en UN solo PATCH (el servidor cobra ahí lo que el estado pide: las secciones del plan). Contesta el
# enlace del plan y la línea para avisarle a CREATOR; CREATOR lo encuentra con `encargos-de-pieza`.
# Con --seco lee el plan y dice lo que haría, sin escribir. Un plan que ya está encargado a la
# productora contesta lo mismo sin repetir la escritura. El pedido entre proyectos
# (`contrato: "entre-proyectos"`) nace `encargado` con `ficha.para` desde el alta, y por eso no
# pasa por este gesto: `encargos-de-pieza` lo lista igual.
#
#   bitacora-api -p cliencer a-la-productora 6b0048f17ecc67005db94923 --seco
#   bitacora-api -p cliencer a-la-productora 6b0048f17ecc67005db94923
a-la-productora)
  exige 1 "a-la-productora <plan-id> [--seco]" "$@"
  plan_productora="$1"
  seco_productora=0
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --seco) seco_productora=1 && shift ;;
    *) echo "«$1» no es una opción de a-la-productora — uso: bitacora-api [-p <proyecto>] a-la-productora <plan-id> [--seco]" >&2 && exit 1 ;;
    esac
  done
  [ "$seco_productora" = 1 ] || vaciar_cola
  datos_productora="$(leer "/api/items/planes/$(uri "${plan_productora}")")" || exit 1
  titulo_productora="$(jq -r .titulo <<<"$datos_productora")"
  enlace_productora="$(jq -r .enlace <<<"$datos_productora")"
  estado_productora="$(jq -r .estado <<<"$datos_productora")"
  case "$estado_productora" in
  pendiente | encargado) ;;
  *) echo "El plan está «${estado_productora}»: a la productora se encarga un plan pendiente o encargado." >&2 && exit 1 ;;
  esac
  cuerpo_productora='{"estado":"encargado","ficha":{"para":"productora"}}'
  ya_productora=0
  if [ "${estado_productora}" = "encargado" ] && [ "$(jq -r '.ficha.para // ""' <<<"$datos_productora")" = "productora" ]; then
    ya_productora=1
  fi
  if [ "$seco_productora" = 1 ]; then
    if [ "$ya_productora" = 1 ]; then
      echo "Ya está encargado a la productora: ${titulo_productora} (${enlace_productora}). No escribiría nada."
    else
      echo "Con --seco no escribo nada. Haría, en «${PROYECTO}», sobre el plan ${titulo_productora} (hoy «${estado_productora}»):"
      echo "  PATCH /api/items/planes/${plan_productora}  $cuerpo_productora"
      echo "y contestaría su enlace (${enlace_productora}) y la línea para avisarle a CREATOR."
    fi
    exit 0
  fi
  if [ "$ya_productora" = 0 ]; then
    printf '%s' "$cuerpo_productora" | escribir PATCH "/api/items/planes/$(uri "${plan_productora}")" >/dev/null || exit 1
  fi
  echo "Encargado a la productora: ${titulo_productora}"
  echo "Plan en origen: ${enlace_productora}"
  echo "Para avisarle a CREATOR: «${PROYECTO} encargó ${titulo_productora}: ${enlace_productora} — corré \`bitacora-api encargos-de-pieza\` y tomalo.»"
  ;;
tomar)
  exige 1 "tomar <id> [nota: el worktree o la copia que lo tiene]" "$@"
  vaciar_cola
  jq -cn --arg n "${2:-}" \
    '{estado:"en-curso"} + (if $n == "" then {} else {nota:$n, ficha:{destino:$n}} end)' |
    escribir PATCH "/api/items/planes/$(uri "$1")"
  ;;
entregar)
  exige 1 "entregar <id>   < {\"reporte\":{\"es\":\"## Hecho\\n…\\n## Cómo quedó\\n…\\n## Evidencia\\n…\\n## Decisiones sobre la marcha\\n…\\n## Fricciones\\n…\\n## Para decidir\\n…\\n## Pendientes fuera de alcance\\n…\"},\"ficha\":{\"pr\":\"…\",\"rama\":\"…\",\"review\":\"…\"},\"consumo\":{\"preciosDe\":\"AAAA-MM-DD\",\"modelos\":[…]},\"nota\":\"…\"}" "$@"
  vaciar_cola
  jq -c '. + {estado:"entregado"}' | escribir PATCH "/api/items/planes/$(uri "$1")"
  ;;
# Retira una tanda del consumo de un plan: la lista crece por entrega y este es su único camino
# de salida. El número cuenta desde 1, en el orden en que se declararon (la lectura del plan las
# lista); el servidor contesta 400 con el rango cuando no nombra ninguna, y deja el movimiento en
# la historia con qué tanda salió y el porqué.
quitar-tanda)
  exige 3 "quitar-tanda <tipo> <id> <n> [porqué]   (la tanda n del consumo, contada desde 1)" "$@"
  case "$3" in
  '' | *[!0-9]* | 0)
    echo "El número de tanda es un entero desde 1 — uso: bitacora-api [-p <proyecto>] quitar-tanda <tipo> <id> <n> [porqué]" >&2
    exit 1
    ;;
  esac
  vaciar_cola
  jq -cn --argjson n "$3" --arg porque "${4:-}" \
    '{quitarTanda:$n} + (if $porque == "" then {} else {nota:$porque} end)' |
    escribir PATCH "/api/items/$(uri "$1")/$(uri "$2")"
  ;;
# Los entregables intermedios del objetivo creativo: material, revisión secuencial y HITL.
# Aprobar registra las palabras de Fran; el gasto lo autoriza la puerta del ensayo, y aprobar el ensayo habilita la producción.
entregable)
  exige 1 "entregable <id>" "$@"
  leer "/api/entregables/$(uri "$1")"
  ;;
aprobar-entregable)
  exige 2 'aprobar-entregable <id> "<palabras de Fran>" [elemento] [--resto] [--ronda <n>]' "$@"
  id_entregable="$1"
  palabras_entregable="$2"
  shift 2
  alcance_entregable="todo"
  elemento_entregable=""
  ronda_aprobacion=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --resto) alcance_entregable="resto"; shift ;;
      --ronda)
        ronda_aprobacion="${2:-}"
        [[ "$ronda_aprobacion" =~ ^[1-9][0-9]*$ ]] || { echo "La ronda es el número del master que Fran aprobó mirando: --ronda 4" >&2; exit 1; }
        shift 2
        ;;
      --*) echo "aprobar-entregable conoce --resto y --ronda; «$1» no es suyo." >&2; exit 1 ;;
      *)
        [ -z "$elemento_entregable" ] || { echo "aprobar-entregable aprueba un elemento por vez." >&2; exit 1; }
        elemento_entregable="$1"
        shift
        ;;
    esac
  done
  jq -cn --arg palabras "$palabras_entregable" --arg alcance "$alcance_entregable" --arg elemento "$elemento_entregable" --arg ronda "$ronda_aprobacion" \
    '{accion:"aprobar",palabras:$palabras,alcance:$alcance,via:"conversacion"}
      + (if $elemento == "" then {} else {elemento:$elemento} end)
      + (if $ronda == "" then {} else {ronda:($ronda|tonumber)} end)' |
    escribir POST "/api/entregables/$(uri "$id_entregable")"
  ;;
feedback-entregable)
  # El feedback de Fran: en un elemento, en un segundo del master vigente (el corte sale de su
  # rango), en un segundo del medio propio de un elemento —una variante, el video o el audio de
  # un entregable sin master— con el elemento y --segundo, sobre el master entero, o como su
  # respuesta en el hilo de un comentario. --ronda dice qué master miraba Fran, y --version qué
  # versión del elemento: si ya llegó otra, la puerta frena con rondaCambiada o versionCambiada.
  exige 3 'feedback-entregable <id> <elemento|--segundo <s>|elemento --segundo <s>|--todo|--comentario <fN>> "<el cambio, con las palabras de Fran>" [--ronda <n>] [--version <n>]' "$@"
  id_entregable="$1"
  shift
  libres=0
  libre_1=""
  libre_2=""
  segundo_feedback=""
  comentario_feedback=""
  ronda_feedback=""
  version_feedback=""
  todo_feedback=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --segundo)
        [ -z "$segundo_feedback" ] || { echo "--segundo va una sola vez." >&2; exit 1; }
        segundo_feedback="${2:-}"
        [[ "$segundo_feedback" =~ ^[0-9]+([.][0-9]+)?$ ]] || { echo "El segundo es un momento del medio que suena —el master, o el archivo del elemento—, en segundos: --segundo 7.3" >&2; exit 1; }
        shift 2
        ;;
      --comentario)
        [ -z "$comentario_feedback" ] || { echo "--comentario va una sola vez." >&2; exit 1; }
        comentario_feedback="${2:-}"
        [ -n "$comentario_feedback" ] || { echo "Falta el comentario después de --comentario: --comentario f12" >&2; exit 1; }
        shift 2
        ;;
      --ronda)
        [ -z "$ronda_feedback" ] || { echo "--ronda va una sola vez." >&2; exit 1; }
        ronda_feedback="${2:-}"
        [[ "$ronda_feedback" =~ ^[1-9][0-9]*$ ]] || { echo "La ronda es el número del master que Fran miraba: --ronda 4" >&2; exit 1; }
        shift 2
        ;;
      --version)
        [ -z "$version_feedback" ] || { echo "--version va una sola vez." >&2; exit 1; }
        version_feedback="${2:-}"
        [[ "$version_feedback" =~ ^[1-9][0-9]*$ ]] || { echo "La versión es el número del elemento que Fran miraba: --version 2" >&2; exit 1; }
        shift 2
        ;;
      --todo)
        todo_feedback="sí"
        shift
        ;;
      --*)
        echo "feedback-entregable conoce --segundo, --todo, --comentario, --ronda y --version; «$1» no es suyo." >&2
        exit 1
        ;;
      *)
        libres=$((libres + 1))
        case "$libres" in
          1) libre_1="$1" ;;
          2) libre_2="$1" ;;
          *) echo "El texto de Fran va entre comillas, en un solo argumento." >&2; exit 1 ;;
        esac
        shift
        ;;
    esac
  done
  # Con un solo argumento libre es el texto; con dos, el elemento y el texto, por su posición.
  elemento_feedback=""
  texto_feedback="$libre_1"
  if [ "$libres" -eq 2 ]; then
    elemento_feedback="$libre_1"
    texto_feedback="$libre_2"
  fi
  [ -n "$texto_feedback" ] || { echo "Falta el texto de Fran — uso: bitacora-api feedback-entregable <id> <elemento|--segundo <s>|--todo|--comentario <fN>> \"<el cambio>\"" >&2; exit 1; }
  [ -n "$elemento_feedback$segundo_feedback$comentario_feedback$todo_feedback" ] || { echo "Falta dónde va: un elemento, --segundo <s>, --todo o --comentario <fN>." >&2; exit 1; }
  [ -z "$todo_feedback" ] || [ -z "$elemento_feedback$segundo_feedback$comentario_feedback" ] || { echo "--todo va solo: sobre el master entero, sin elemento, segundo ni comentario." >&2; exit 1; }
  [ -z "$comentario_feedback" ] || [ -z "$elemento_feedback" ] || { echo "La respuesta en un hilo va sin elemento: --comentario <fN> \"<texto>\"." >&2; exit 1; }
  feedback_entregable="$(jq -cn --arg texto "$texto_feedback" --arg elemento "$elemento_feedback" --arg segundo "$segundo_feedback" \
    --arg comentario "$comentario_feedback" --arg ronda "$ronda_feedback" --arg version "$version_feedback" \
    '{accion:"feedback",texto:$texto}
      + (if $elemento == "" then {} else {elemento:$elemento} end)
      + (if $segundo == "" then {} else {segundo:($segundo|tonumber)} end)
      + (if $comentario == "" then {} else {comentario:$comentario} end)
      + (if $ronda == "" then {} else {ronda:($ronda|tonumber)} end)
      + (if $version == "" then {} else {version:($version|tonumber)} end)')"
  printf '%s' "$feedback_entregable" | escribir POST "/api/entregables/$(uri "$id_entregable")"
  ;;
responder-comentario)
  # La respuesta de quien produce en el hilo de un comentario, con el segundo donde se mira lo
  # corregido: del master vigente, o de la versión vigente del medio propio del elemento cuando
  # el comentario vive en una variante o en un elemento sin master. Lo deja en corrección; solo
  # Fran lo cierra.
  exige 3 'responder-comentario <id> <fN> "<qué se corrigió>" [--segundo <s>] [--ronda <n>] [--version <n>]' "$@"
  id_entregable="$1"
  comentario_entregable="$2"
  shift 2
  texto_comentario=""
  segundo_comentario=""
  ronda_comentario=""
  version_comentario=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --segundo)
        segundo_comentario="${2:-}"
        [[ "$segundo_comentario" =~ ^[0-9]+([.][0-9]+)?$ ]] || { echo "El segundo es un momento del medio vigente —el master, o la versión nueva del elemento—, en segundos: --segundo 7.9" >&2; exit 1; }
        shift 2
        ;;
      --ronda)
        ronda_comentario="${2:-}"
        [[ "$ronda_comentario" =~ ^[1-9][0-9]*$ ]] || { echo "La ronda es el número del master donde se mira lo corregido: --ronda 5" >&2; exit 1; }
        shift 2
        ;;
      --version)
        version_comentario="${2:-}"
        [[ "$version_comentario" =~ ^[1-9][0-9]*$ ]] || { echo "La versión es el número del elemento donde se mira lo corregido: --version 3" >&2; exit 1; }
        shift 2
        ;;
      --*)
        echo "responder-comentario conoce --segundo, --ronda y --version; «$1» no es suyo." >&2
        exit 1
        ;;
      *)
        [ -z "$texto_comentario" ] || { echo "El texto de la respuesta va entre comillas, en un solo argumento." >&2; exit 1; }
        texto_comentario="$1"
        shift
        ;;
    esac
  done
  [ -n "$texto_comentario" ] || { echo "Falta el texto de la respuesta — uso: bitacora-api responder-comentario <id> <fN> \"<qué se corrigió>\" [--segundo <s>]" >&2; exit 1; }
  jq -cn --arg comentario "$comentario_entregable" --arg texto "$texto_comentario" --arg segundo "$segundo_comentario" --arg ronda "$ronda_comentario" \
    --arg version "$version_comentario" \
    '{accion:"responder",comentario:$comentario,texto:$texto}
      + (if $segundo == "" then {} else {segundo:($segundo|tonumber)} end)
      + (if $ronda == "" then {} else {ronda:($ronda|tonumber)} end)
      + (if $version == "" then {} else {version:($version|tonumber)} end)' |
    escribir POST "/api/entregables/$(uri "$id_entregable")"
  ;;
cerrar-comentario)
  # El «ahora sí» de Fran sobre un comentario, con sus palabras: lo cierra y no aprueba el corte.
  exige 3 'cerrar-comentario <id> <fN> "<palabras de Fran>" [--ronda <n>]' "$@"
  ronda_cierre=""
  if [ "$#" -gt 3 ]; then
    [ "$4" = "--ronda" ] && [[ "${5:-}" =~ ^[1-9][0-9]*$ ]] && [ "$#" -eq 5 ] || { echo "Después de las palabras va, si hace falta, --ronda <n>: el master que Fran miraba." >&2; exit 1; }
    ronda_cierre="$5"
  fi
  jq -cn --arg comentario "$2" --arg palabras "$3" --arg ronda "$ronda_cierre" \
    '{accion:"cerrar",comentario:$comentario,palabras:$palabras} + (if $ronda == "" then {} else {ronda:($ronda|tonumber)} end)' |
    escribir POST "/api/entregables/$(uri "$1")"
  ;;
borrar-comentario)
  # Fran borra un comentario suyo que nadie respondió: sale de su corte sin dejar hilo. Solo a pedido de Fran.
  exige 2 'borrar-comentario <id> <fN>' "$@"
  [ "$#" -eq 2 ] || { echo "borrar-comentario lleva el entregable y el comentario, nada más." >&2; exit 1; }
  jq -cn --arg comentario "$2" '{accion:"borrar",comentario:$comentario}' |
    escribir POST "/api/entregables/$(uri "$1")"
  ;;
corregir-entregable)
  exige 3 'corregir-entregable <id> <elemento> "<respuesta>"   < {"cambios":{...}}' "$@"
  id_entregable="$1"
  elemento_entregable="$2"
  respuesta_entregable="$3"
  jq -c --arg elemento "$elemento_entregable" --arg respuesta "$respuesta_entregable" \
    '. + {accion:"corregir",elemento:$elemento,respuesta:$respuesta}' |
    escribir POST "/api/entregables/$(uri "$id_entregable")"
  ;;
material-entregable)
  exige 1 'material-entregable <id>   < {"estado":"en-preparacion","elementos":[...]}' "$@"
  vaciar_cola
  jq -ce '. + {accion:"material"}' | escribir POST "/api/entregables/$(uri "$1")"
  ;;
ensayo-entregable)
  # La preproducción de El ensayo general: keyframes, pedido de gasto y las partes del sonido que el master ya integra.
  exige 1 'ensayo-entregable <id>   < {"keyframes":[{"id","nombre","imagen","va","inicio","fin"}]} | {"gasto":{"motor","genera","costo"}} | {"sonido":["subtitulos","musica","efectos"],"sonidoCerrado":true}' "$@"
  vaciar_cola
  jq -ce '. + {accion:"ensayo"}' | escribir POST "/api/entregables/$(uri "$1")"
  ;;
puerta-entregable)
  # Las puertas de El ensayo general, con las palabras de Fran: su visto de los keyframes y su OK al gasto.
  exige 3 'puerta-entregable <id> keyframes|gasto "<palabras de Fran>" [--cambios] [--ronda <n>]' "$@"
  id_entregable="$1"
  paso_puerta="$2"
  palabras_puerta="$3"
  shift 3
  veredicto_puerta="ok"
  ronda_puerta=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --cambios) veredicto_puerta="cambios"; shift ;;
      --ronda)
        [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || { echo "--ronda lleva la ronda que Fran miró: un entero desde 1." >&2; exit 1; }
        ronda_puerta="$2"; shift 2 ;;
      *) echo "puerta-entregable conoce --cambios y --ronda; «$1» no es suyo." >&2; exit 1 ;;
    esac
  done
  jq -cn --arg paso "$paso_puerta" --arg palabras "$palabras_puerta" --arg veredicto "$veredicto_puerta" --arg ronda "$ronda_puerta" \
    '{accion:"puerta",paso:$paso,veredicto:$veredicto,palabras:$palabras} + (if $ronda == "" then {} else {ronda:($ronda|tonumber)} end)' |
    escribir POST "/api/entregables/$(uri "$id_entregable")"
  ;;
previo-entregable)
  exige 1 'previo-entregable <id>   < {"video":"…"|"audio":"…","resumen":"…","cortes":[{"id":"hook","inicio":0,"fin":5}],"variantes":[{"id":"hook-b","de":"hook"}]}' "$@"
  vaciar_cola
  jq -ce '. + {accion:"previo"}' | escribir POST "/api/entregables/$(uri "$1")"
  ;;
firmar)
  # Un solo verbo para las dos firmas: con «guiones» como primer argumento es la firma del
  # guion —su propia puerta, con el veredicto y los hooks por stdin—; sin él, la del plan.
  if [ "${1:-}" = "guiones" ]; then
    exige 2 "firmar guiones <id>   < {\"veredicto\":\"…\",\"hooks\":[\"a\",\"perdida\"]}" "$@"
    vaciar_cola
    escribir PATCH "/api/items/guiones/$(uri "$2")/firma"
  else
    # La firma del plan espera a su chequeo abierto (400 firmaEsperaElChequeo); con el OK
    # de la persona en el chat para firmar sin él, `--sin-chequeo "<sus palabras>"` la saltea.
    exige 1 "firmar <id> [--sin-chequeo \"<sus palabras>\"] [nota: la PR mergeada] · firmar guiones <id>   < {\"veredicto\":\"…\",\"hooks\":[…]}" "$@"
    id_firma="$1"
    shift
    ok_firma=()
    if [ "${1:-}" = "--sin-chequeo" ]; then
      exige 2 'firmar <id> --sin-chequeo "<sus palabras>" [nota]' "$@"
      ok_firma=(--arg ok "$2")
      shift 2
    fi
    vaciar_cola
    jq -cn --arg n "${1:-}" ${ok_firma[@]+"${ok_firma[@]}"} \
      '{estado:"hecho"} + (if $n == "" then {} else {nota:$n} end) + (if $ARGS.named.ok == null then {} else {okSinChequeo:$ARGS.named.ok} end)' |
      escribir PATCH "/api/items/planes/$(uri "$id_firma")"
  fi
  ;;
devolver)
  exige 1 "devolver <id>   < {\"cuerpo\":{\"es\":\"<el cuerpo entero, con sus nueve secciones y su ## Ronda N>\"},\"nota\":\"…\"}" "$@"
  vaciar_cola
  # Devolver es agregar la ronda: un cuerpo vacío se contesta acá con la forma, porque el
  # verbo pone el estado y el servidor recibiría un movimiento sin ronda que parece válido.
  cuerpo_devuelto="$(cat)"
  if [ -z "$(printf '%s' "$cuerpo_devuelto" | jq -r '.cuerpo // empty' 2>/dev/null)" ]; then
    echo "devolver lleva el cuerpo ENTERO del plan con la ronda nueva al final:" >&2
    echo '  {"cuerpo":{"es":"# Qué cambia\n…\n# Fuente\n…\n# Tarea\n…\n# La idea\n…\n# Destino\n…\n# Contexto\n…\n# Patrón a seguir\n…\n# Alcance\n…\n# Fuera de alcance\n…\n\n## Ronda N\nqué → por qué → corrección propuesta"},"nota":"vuelve: <por qué, en una frase>"}' >&2
    echo "  Se lee con: bitacora-api item planes <id>   (el cuerpo actual, para agregarle la ronda)" >&2
    exit 1
  fi
  printf '%s' "$cuerpo_devuelto" | jq -c '. + {estado:"encargado"}' | escribir PATCH "/api/items/planes/$(uri "$1")"
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# LA SIMULACIÓN — el experimento antes de adoptar un cambio: la sesión produce, la persona
# califica.
#
# Nace `disenada` con su hipótesis, su criterio de éxito, sus brazos, su muestra, su
# rúbrica y lo esperado. La persona aprueba el diseño EN LA WEB (fija todo eso); la
# sesión la pasa a `corriendo`, deja lo que produjo cada brazo para cada ítem (`salidas`),
# declara enlaces y costo por brazo (`brazos`) y la deja `lista` para calificar; la
# persona califica en la web —a ciegas, ítem por ítem— y concluye con su veredicto.
# Aprobar, calificar y concluir contestan 400 por esta puerta: son de la persona.
# ─────────────────────────────────────────────────────────────────────────────
simulaciones) leer "/api/items/simulaciones${1:+?estado=$(uri "${1:-}")}" ;;
# Qué falta correr y qué salidas ya están: la bandeja de la sesión que corre.
faltan)
  exige 1 "faltan <id>" "$@"
  leer "/api/items/simulaciones/$(uri "$1")" | jq '{estado, faltan, salidas: [.salidas[] | {brazo, item, enlace: (.enlace // null)}]}'
  ;;
# La calificación de la persona, para registrar la decisión que tomó: la matriz, las
# elecciones por ítem, lo esperado con su cumplido y el veredicto.
calificacion)
  exige 1 "calificacion <id>" "$@"
  leer "/api/items/simulaciones/$(uri "$1")" | jq '{estado, cumplido, veredicto, matriz, elecciones, esperados}'
  ;;
correr)
  exige 1 "correr <id> [nota]" "$@"
  vaciar_cola
  jq -cn --arg n "${2:-}" '{estado:"corriendo"} + (if $n == "" then {} else {nota:$n} end)' |
    escribir PATCH "/api/items/simulaciones/$(uri "$1")"
  ;;
# brazos <id>  ← [{"clave":"A","enlaces":{"compare":"https://…"},"consumo":{…}}]  (o {"brazos":[…]})
brazos)
  exige 1 "brazos <id>   < [{\"clave\":\"A\",\"enlaces\":{…},\"consumo\":{…}}]" "$@"
  vaciar_cola
  jq -c 'if type == "array" then {brazos: .} else . end' | escribir PATCH "/api/items/simulaciones/$(uri "$1")"
  ;;
# salidas <id>  ← [{"brazo":"A","item":"i1","texto":"…"}]  (o {"salidas":[…]}) — por brazo e ítem; el texto es lo que la persona compara
salidas)
  exige 1 "salidas <id>   < [{\"brazo\":\"A\",\"item\":\"i1\",\"texto\":\"…\",\"enlace\":\"https://…\"}]" "$@"
  vaciar_cola
  jq -c 'if type == "array" then {salidas: .} else . end' | escribir PATCH "/api/items/simulaciones/$(uri "$1")"
  ;;
# La corrida terminó: todas las salidas están y la persona puede calificar. Sin todas, 400.
lista)
  exige 1 "lista <id> [nota]" "$@"
  vaciar_cola
  jq -cn --arg n "${2:-}" '{estado:"calificando"} + (if $n == "" then {} else {nota:$n} end)' |
    escribir PATCH "/api/items/simulaciones/$(uri "$1")"
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# LA CONSULTA — algo que frena algo: una decisión abierta que espera a quien la decide.
#
# La abre `decision <área>` sin veredicto, con su marco y su `decide`: `fran` la decide la
# persona, `cliente` se la lleva al cliente con `pregunta` y `urgencia`, `sesion` la decide la
# sesión. Varias se juntan en una TANDA —`tanda <área>` la abre, y cada decisión la nombra en
# `tanda`—, que se contesta de una vez y ocupa un renglón. La persona contesta en la web, en
# `/punto/{id}` o en su tanda; la sesión lee con `decidido` lo que le toca, decide la suya con
# `decidir`, reescribe con `corregir` la que pidió contexto, y aplica con `aplicar-decision` una
# o con `aplicar` la tanda entera. La mano de cada una la sirve el servidor en `mano`.
#
# Los verbos de la consulta de antes —con sus puntos y sus preguntas— siguen respondiendo
# sobre la tanda, y cada uno avisa en una línea cuál es el gesto de hoy.
# ─────────────────────────────────────────────────────────────────────────────
# Abre la tanda: una consulta sin puntos que junta las decisiones que la nombran en `tanda`.
tanda)
  exige 1 "tanda <área>   < {\"titulo\":\"…\",\"queEs\":\"qué frena y qué se hace con lo decidido, en una o dos frases\"}" "$@"
  vaciar_cola
  escribir POST "/api/hilos/$(uri "$1")/consultas"
  ;;
# Lo que espera a la sesión: las consultas en su mano —las decididas que esperan aplicarse
# primero, con su veredicto y su tanda; las que pidieron más contexto; las que decide ella—, los
# chequeos que la persona ya miró y lo que escribieron los bots sin que nadie lo revisara. Es la
# tercera llamada del paso cero de /thinking.
decidido)
  {
    {
      leer "/api/items/decisiones?abiertos" | jq '[.items[] | select(.mano == "sesion")
        | {id, tipo: "decision", estado, decide, hilo, area, titulo, tanda, ancla, veredicto, respuesta, pedidos, url, actualizado}]'
      # El chequeo visual entra en la misma bandeja: lo que la persona aprobó mirando también
      # espera que la sesión lo tome. Sus `cambiosPedidos` son los pasos aceptados con una línea
      # escrita: trabajo para la sesión.
      leer "/api/items/chequeos?abiertos" | jq '[.items[]
        | select(.estado == "contestado" or ((.pidenContexto // []) | length) > 0)
        | {id, tipo: "chequeo", estado, hilo, area, titulo, respuestas, faltan, pidenContexto, actualizado}
          + (if ((.cambiosPedidos // []) | length) > 0 then {cambiosPedidos} else {} end)]'
    } | jq -s 'add | sort_by(if .estado == "decidida" or .estado == "contestado" then 0 else 1 end)'
    # Y al pie, lo que escribieron los bots y nadie revisó, lo más viejo primero: cada pieza lleva
    # su `bot`, y sale de la bandeja con `revisada <tipo> <id>`.
    leer "/api/sin-revisar" | jq '[.items[] | {id, tipo, estado, bot, titulo, area, url}]'
  } | jq -s 'add'
  ;;
# Lo que escribieron los bots del proyecto y el dueño todavía no revisó, lo más viejo primero;
# con el slug de un bot, lo de ese bot. Cada pieza con su tipo, su id, su bot, su título, su
# área, su escritorio, su dirección y el día en que nació.
sin-revisar)
  leer "/api/sin-revisar${1:+?bot=$(uri "${1:-}")}"
  ;;
# La marca de revisada (dueño): el dueño leyó lo que escribió un bot, y la pieza sale de `sin-revisar`.
# El día y el autor los estampa el servidor; `--sacar` la devuelve a la lista.
revisada)
  exige 2 "revisada <tipo> <id>   ·   revisada <tipo> <id> --sacar" "$@"
  vaciar_cola
  if [ "${3:-}" = "--sacar" ]; then marca='{"revisada":false}'; else marca='{"revisada":true}'; fi
  printf '%s' "$marca" | escribir PATCH "/api/items/$(uri "$1")/$(uri "$2")"
  ;;
# La sesión decide la consulta que es suya (`decide: sesion`), o la que llega a su veredicto.
decidir)
  exige 2 "decidir <id> \"<veredicto>\"" "$@"
  vaciar_cola
  jq -cn --arg v "$2" '{estado:"decidida",veredicto:$v}' | escribir PATCH "/api/decisiones/$(uri "$1")"
  ;;
# La sesión aplicó lo decidido: la decisión cierra con la nota de lo que hizo.
aplicar-decision)
  exige 2 "aplicar-decision <id> \"<nota>\"" "$@"
  vaciar_cola
  jq -cn --arg n "$2" '{estado:"aplicada",nota:$n}' | escribir PATCH "/api/decisiones/$(uri "$1")"
  ;;
# Aplica la tanda entera: cada decidida pasa a aplicada con la nota. Con alguna abierta, 400.
aplicar)
  exige 1 "aplicar <tanda> [nota]" "$@"
  vaciar_cola
  # La tanda es una consulta o una consulta al cliente: se aplica por la ruta de la que es.
  ruta_tanda=consultas
  leer "/api/items/consultas-cliente/$(uri "$1")" >/dev/null 2>&1 && ruta_tanda=consultas-cliente
  jq -cn --arg n "${2:-}" '{estado:"aplicada"} + (if $n == "" then {} else {nota:$n} end)' |
    escribir PATCH "/api/items/$ruta_tanda/$(uri "$1")"
  ;;
# Los verbos de la consulta de antes: responden sobre la tanda, y avisan el gesto de hoy.
consultas)
  aviso_viejo "\`abiertos decisiones\` lista las consultas con su mano, y \`decidido\` lo que espera a la sesión"
  leer "/api/items/consultas${1:+?estado=$(uri "${1:-}")}"
  ;;
contestadas)
  aviso_viejo "\`decidido\` trae las decididas que esperan aplicarse"
  leer "/api/items/consultas?estado=contestada"
  ;;
respuestas)
  exige 1 "respuestas <id>" "$@"
  aviso_viejo "\`decidido\` trae cada decisión con su respuesta y su veredicto, e \`item decisiones <id>\` una entera"
  leer "/api/items/consultas/$(uri "$1")" | jq '{estado, hilo, titulo, respuestas, faltan, pidenContexto, delCliente, puntos: [.puntos[] | {id, titulo, recomendacion: .propuesta, porque, decision: (.respuesta.decision // null), comentario: (.respuesta.texto // null), por: (.respuesta.autor // null), llevadoA: (.consultaCliente // null), pedidos: [(.pedidos // [])[] | .texto // ""]}]}'
  ;;
puntos)
  exige 1 "puntos <id>   < {\"puntos\":[{\"id\":\"p2\",\"queCambia\":\"…\",\"propuesta\":\"…\",\"porque\":\"…\"}]}" "$@"
  aviso_viejo "\`corregir <id>\` reescribe una decisión, y \`decision <área>\` con \`tanda\` suma otra a la tanda"
  vaciar_cola
  escribir PATCH "/api/items/consultas/$(uri "$1")"
  ;;
# La consulta al cliente de antes: lo que decide el cliente es hoy una decisión abierta con
# `decide: cliente`, su `pregunta` y su `urgencia`, escrita después de revisar las fuentes
# (`fuentes <área>` y un subagente por fuente: lo que el cliente ya entregó contesta solo).
consultas-cliente)
  aviso_viejo "\`abiertos decisiones\` lista las consultas con su mano: las del cliente dicen \`mano: cliente\` con sus días"
  leer "/api/items/consultas-cliente${1:+?estado=$(uri "${1:-}")}"
  ;;
lo-que-contesto)
  exige 1 "lo-que-contesto <id>" "$@"
  aviso_viejo "\`decidido\` trae lo que contestó el cliente como la respuesta y el veredicto de cada decisión"
  leer "/api/items/consultas-cliente/$(uri "$1")" | jq '{estado, hilo, titulo, preguntadaAt, diasEnElCliente, para, respuestas, faltan, pidenContexto, preguntas: [.preguntas[] | . as $q | {id, titulo, recomendacion: .propuesta, decision: (.respuesta.decision // null), contesto: (.respuesta.texto // null), eligio: (if (.respuesta.opcion // null) == null then null else $q.opciones[.respuesta.opcion].titulo end), donde: (.respuesta.donde // null), cargo: (.respuesta.autor // null), pedidos: [(.pedidos // [])[] | .texto // ""]}]}'
  ;;
preguntas)
  exige 1 "preguntas <id>   < {\"preguntas\":[{\"id\":\"p2\",\"contexto\":\"…\"}]}" "$@"
  aviso_viejo "\`corregir <id>\` reescribe una decisión del cliente"
  vaciar_cola
  escribir PATCH "/api/items/consultas-cliente/$(uri "$1")"
  ;;
preguntada)
  exige 1 "preguntada <id> [nota]" "$@"
  aviso_viejo "\`corregir <id> <<< '{\"preguntada\":true}'\` marca que la persona se llevó una decisión del cliente"
  vaciar_cola
  jq -cn --arg n "${2:-}" '{estado:"preguntada"} + (if $n == "" then {} else {nota:$n} end)' |
    escribir PATCH "/api/items/consultas-cliente/$(uri "$1")"
  ;;
aplicar-cliente)
  exige 1 "aplicar-cliente <id> [nota]" "$@"
  aviso_viejo "\`aplicar-decision <id> \"<nota>\"\` aplica una decisión, y \`aplicar <tanda>\` la tanda entera"
  vaciar_cola
  jq -cn --arg n "${2:-}" '{estado:"aplicada"} + (if $n == "" then {} else {nota:$n} end)' |
    escribir PATCH "/api/items/consultas-cliente/$(uri "$1")"
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# EL CHEQUEO VISUAL — lo que se aprueba MIRANDO, paso por paso.
#
# Para lo que se decide leyendo está la consulta; esto es para lo que se decide con los
# ojos: una PR que cambia lo que el usuario final ve. El orden es siempre el mismo:
#
#   1. `capturar <subarea> <archivo...>` sube las capturas y devuelve la RUTA de cada una.
#      Nunca se escribe una ruta a mano: la puerta del chequeo verifica que cada captura
#      nombrada exista como archivo de ese hilo, y contesta 400 con la que falta.
#   2. `chequeo <subarea>` lo abre con sus pasos, una pantalla cada uno: el `contexto` que dice
#      cuándo la ve un usuario —quién, en qué momento del recorrido, viniendo de dónde, en
#      palabras de todos los días, hasta 90 caracteres—,
#      el paso del flujo que muestra (`pasoDelFlujo` con su `dispositivo`, obligatorio en la
#      pantalla que nace: su `antes` llega solo de la pantalla vigente de ese paso), la
#      pantalla que se juzga (`despues`) y cómo se llega a ella desde el segundo paso (la
#      dirección directa en `entrada`, o `origen` + `gesto`). `queCuenta` es el detalle
#      opcional (en la web, «Qué muestra»). La pantalla con una duda de verdad la lleva en
#      `duda` —lo que viste en ella y querés que la persona mire, que la web muestra en «Para
#      mirar con atención»—, y puede sumar en `propuesta` el cambio que haría: la `propuesta` va solo junto a la `duda`, y el
#      `porque` no va. Y de qué RECORRIDO es cada pantalla: `flujos` arriba, o el `flujo` de
#      cada paso. El momento que el flujo todavía no tiene lo suma `editar-flujo <slug>`.
#   3. La persona revisa EN LA WEB una pantalla por vez y la APRUEBA o la RECHAZA —o pide más
#      contexto desde «Ver detalle»—, con el antes y el después en el mismo lugar y «Antes |
#      Después» eligiendo cuál se ve. Aprobar (`acepta`) dice «esta pantalla sale así», y la
#      firma del plan deja su `despues` vigente en su paso del flujo; rechazar (`rechaza`) dice
#      «así no sale», con lo que no le cierra, y la firma deja la pantalla anterior. Con la última decisión el chequeo pasa solo a `contestado`.
#   4. `visto <id>` trae lo que dijo de cada paso; los rechazos son la ronda siguiente del
#      plan, sobre la misma rama, y en el paso de un chequeo anterior —el que no tiene
#      `contexto`— también los `cambiosPedidos`, lo aceptado con una línea escrita. Lo
#      rechazado vuelve en el mismo chequeo: `pasos <id>` nombra la recaptura del paso —con un
#      nombre de archivo nuevo—, suma pantallas y retira las que sobran, con el chequeo abierto
#      o contestado.
#      `aplicar-chequeo <id>` lo cierra, y la firma del plan que revisa pasa el contestado a
#      `aplicado`. El OK que la persona da en el chat de la sesión contesta el chequeo:
#      `aplicar-chequeo <id> --en-la-sesion "<sus palabras>"` lo cierra aprobado, con esas
#      palabras en su historia.
#   5. La firma del plan que publica ESPERA a su chequeo: con uno abierto, o sin ninguno,
#      `firmar` contesta 400 firmaEsperaElChequeo con cada abierto y su enlace. Salen la
#      respuesta de la persona, su OK en el chat con `aplicar-chequeo --en-la-sesion`, o su
#      OK para firmar sin mirarlo: `firmar <plan> --sin-chequeo "<sus palabras>"` firma y
#      cierra el abierto como «firmado sin mirar» con esas palabras.
#
# Las capturas de web se toman con Playwright y las de mobile del device o del simulador:
# de dónde salen es de la sesión, y el tipo es indiferente a eso.
# ─────────────────────────────────────────────────────────────────────────────
chequeos) leer "/api/items/chequeos${1:+?estado=$(uri "${1:-}")}" ;;
# Sube capturas al hilo y devuelve la ruta de cada una, que es con lo que el paso la nombra.
capturar)
  # Un nombre que ya existe en la sub-área contesta 409: el paso o la nota que lo nombra
  # mostraría el archivo nuevo. `--reemplazar` es la misma captura rehecha de una pantalla que
  # nadie contestó; la contestada se recaptura con un nombre nuevo, que el parche de `pasos` nombra.
  reemplazar_captura=()
  [ "${1:-}" = "--reemplazar" ] && { reemplazar_captura=("reemplazar=1"); shift; }
  exige 2 "capturar [--reemplazar] <subarea> <archivo...>   (devuelve {archivo: ruta} para nombrarlas en los pasos; un nombre tomado en la sub-área contesta 409)" "$@"
  hilo_captura="$1"
  shift
  # Cada archivo emite su par nombre → ruta y nada más: el `jq -s add` funde los pares en
  # un objeto, así que un dato suelto al lado quedaría como un archivo más cuya ruta es un
  # número — y eso es lo que el paso va a nombrar.
  for archivo in "$@"; do
    subir "$archivo" "linea=$hilo_captura" ${reemplazar_captura[@]+"${reemplazar_captura[@]}"} |
      jq -c --arg a "$archivo" '{(($a | split("/") | last)): .ruta}'
  done | jq -s 'add // empty'
  ;;
# Lo que la persona dijo de cada paso: aceptó («sale así») o rechazó («así no sale», con lo
# que no le cerró en `comentario`) lo que vio, o pidió más contexto (`decision:
# "pide-contexto"`, con qué le faltó en `comentario`). `pedidos` es lo que ya dijo de ese paso y
# la sesión atendió recapturándolo, cada uno con su `decision` y su `comentario`. `retirado` es
# la fecha en que la sesión lo sacó de la página: sigue guardado, y queda fuera de las cuentas.
# Cada paso trae su `contexto`, la `duda` y la
# `propuesta` de la pantalla destacada, el paso del flujo que muestra (`pasoDelFlujo`) y la
# ruta de cada pantalla: el `antes` bajo `flujos/<slug>/` es la vigente de ese paso, que llegó
# sola. El paso de un chequeo anterior trae sin `contexto` su `queCuenta`, su `propuesta` —la
# recomendación— y su `porque`. Cada paso y cada cambio pedido traen el `plan` que cambió la
# pantalla, `{id, titulo, enlace}`: el suyo, o el del chequeo; cada rechazo vuelve a ese plan.
visto)
  exige 1 "visto <id>" "$@"
  leer "/api/items/chequeos/$(uri "$1")" | jq '{estado, hilo, titulo, flujos, respuestas, faltan, pidenContexto, cambiosPedidos: (.cambiosPedidos // []), pasos: [.pasos[] | {id, titulo, contexto, duda, propuesta, queCuenta, porque, flujo, pasoDelFlujo, dispositivo, plan, estrena, despues: .despues.ruta, antes: (.antes.ruta // null), origen: (.origen.ruta // null), entrada, gesto, decision: (.respuesta.decision // null), comentario: (.respuesta.texto // null), por: (.respuesta.autor // null), retirado: (.retirado // null), pedidos: [(.pedidos // [])[] | {decision, comentario: (.texto // null)}]}]}'
  ;;
# Sumar, corregir y retirar pasos mientras el chequeo está abierto o contestado: por id el que
# se corrige, sin id el que nace entero, en la forma nueva —su `contexto` y su `pasoDelFlujo`—,
# y `{"id":"p7","retirar":true}` el que sale de la página, guardado con lo que tenía (sin id,
# 400 `retirarSinId`). La corrección que nombra una captura o el lugar de la pantalla
# (`despues`, `antes`, `origen`, `flujo`, `pasoDelFlujo`, `dispositivo`) la reabre: su respuesta
# pasa a `pedidos` y vuelve a esperar a la persona; la que trae solo texto o el `plan` conserva
# la respuesta, y `"duda":""` le quita la duda a una destacada. El chequeo contestado vuelve a
# abierto cuando aparece una pantalla sin respuesta. El paso guardado conserva su forma: el de
# un chequeo anterior se corrige con los campos que lleva, y sumarle `contexto` o `duda` es 400
# `pasoDeOtraForma`. Es cómo se atiende un pedido de contexto o un rechazo y cómo se arregla un
# chequeo mal armado sin abrir otro que compita por la misma decisión.
pasos)
  exige 1 "pasos <id>   < {\"pasos\":[{\"id\":\"p2\",\"despues\":\"<ruta>\"},{\"id\":\"p3\",\"retirar\":true},{\"titulo\":\"…\",\"contexto\":\"…\",\"despues\":\"<ruta>\",\"origen\":\"<ruta>\",\"gesto\":\"…\",\"pasoDelFlujo\":\"p4\",\"dispositivo\":\"celular\"}]}   (con id se corrige con los campos de su forma, y una captura o su lugar la reabre; retirar la saca; sin id nace entero, con la forma del paso de chequeo <subarea>)" "$@"
  vaciar_cola
  escribir PATCH "/api/items/chequeos/$(uri "$1")"
  ;;
# La sesión tomó lo aprobado, o la persona le dio el OK (`--en-la-sesion`): el chequeo cierra.
# Sin decidir entero y sin ese OK, 400.
aplicar-chequeo)
  exige 1 'aplicar-chequeo <id> [--en-la-sesion "<sus palabras>"] [nota]' "$@"
  id_chequeo="$1"
  shift
  ok_chequeo=()
  if [ "${1:-}" = "--en-la-sesion" ]; then
    exige 2 'aplicar-chequeo <id> --en-la-sesion "<sus palabras>" [nota]' "$@"
    ok_chequeo=(--arg ok "$2")
    shift 2
  fi
  vaciar_cola
  jq -cn --arg n "${1:-}" ${ok_chequeo[@]+"${ok_chequeo[@]}"} \
    '{estado:"aplicado"} + (if $n == "" then {} else {nota:$n} end) + (if $ARGS.named.ok == null then {} else {okEnLaSesion:$ARGS.named.ok} end)' |
    escribir PATCH "/api/items/chequeos/$(uri "$id_chequeo")"
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# EL PEDIDO — la vuelta corta entre especialistas, adentro del plan.
#
# Una sesión que construye necesita VER algo a mitad de trabajo y el aparato lo tiene otro
# frente; al cerrar, el chequeo visual lo produce ese frente sobre la PR; marketing pide
# grabar la app y QA entrega el video. El pedido es ese ida y vuelta, y vive ADENTRO del
# plan —al pie de su página, en ninguna otra lista— para que deje registro sin volverse
# ruido para la persona.
#
#   1. Quien lo necesita: `pedido <plan> < {"rol":"qa","que":"…","sobre":"<rama o PR>","aparato":"…"}`
#      contesta el `numero` y el `enlace` (la página del plan con el ancla del pedido). Le
#      manda al frente de ROL qa —el del bloque de frentes, columna ROL de `bitacora-frentes
#      mapa`, esté libre u ocupado: lo toma cuando termina su turno— UNA línea con el id del
#      plan y el enlace (SendMessage): «Pedido <n> del plan <plan-id> «<título>»: <enlace>».
#      Y sigue con lo que no depende, o pausa.
#   2. El frente que lo toma: `pedidos --rol qa` es su bandeja; `pedido <plan> <n> tomado`
#      lo marca; produce con las herramientas del repo; sube con `capturar`; lo cierra
#      `pedido <plan> <n> listo < {"nota":"…","adjuntos":["<ruta>"],"chequeo":"<id>"}` y
#      contesta una línea con el enlace a quien lo pidió.
#   3. Quien lo pidió: `pedido <plan> <n>` trae la vuelta, con la dirección de cada cosa.
#
# `descartado` es de quien lo pidió, cuando dejó de hacerle falta. Lo cerrado queda: si hace
# falta de nuevo, es un pedido nuevo.
# ─────────────────────────────────────────────────────────────────────────────
pedidos)
  # pedidos [--rol <rol>] [--estado <estado>]: sin estado, los vivos (abiertos y tomados).
  rol_pedidos=""; estado_pedidos=""
  while [ $# -gt 0 ]; do
    case "$1" in
    --rol) rol_pedidos="${2:?Falta el rol después de --rol}"; shift 2 ;;
    --estado) estado_pedidos="${2:?Falta el estado después de --estado}"; shift 2 ;;
    *) echo "uso: bitacora-api pedidos [--rol <rol>] [--estado abierto|tomado|listo|descartado]" >&2; exit 1 ;;
    esac
  done
  leer "/api/pedidos?rol=$(uri "$rol_pedidos")&estado=$(uri "$estado_pedidos")"
  ;;
pedido)
  exige 1 "pedido <plan-id>   < {\"rol\":\"qa\",\"que\":\"…\",\"sobre\":\"<rama o PR>\",\"aparato\":\"…\"}   (abre uno)
  pedido <plan-id> <n>                        (lee uno, con su vuelta)
  pedido <plan-id> <n> tomado [nota] · descartado [nota]
  pedido <plan-id> <n> nota \"<texto>\"      (anota el pedido vivo sin moverlo: un renglón más en su historia)
  pedido <plan-id> <n> listo   < {\"nota\":\"…\",\"adjuntos\":[\"<ruta>\"],\"chequeo\":\"<id>\"}" "$@"
  plan_pedido="$1"
  if [ -z "${2:-}" ]; then
    vaciar_cola
    escribir POST "/api/items/planes/$(uri "$plan_pedido")/pedidos"
  elif [ -z "${3:-}" ]; then
    leer "/api/items/planes/$(uri "$plan_pedido")/pedidos/$(uri "$2")"
  else
    vaciar_cola
    # `listo` lleva lo que volvió, y entra por stdin como toda entrega; `tomado` y
    # `descartado` van sin cuerpo, con la nota como cuarto argumento, así ninguno de los dos
    # espera un stdin que no viene.
    case "$3" in
    listo)
      jq -c --arg e "$3" '. + {estado:$e}' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pedido")/pedidos/$(uri "$2")"
      ;;
    tomado | descartado)
      jq -cn --arg e "$3" --arg n "${4:-}" '{estado:$e} + (if $n == "" then {} else {nota:$n} end)' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pedido")/pedidos/$(uri "$2")"
      ;;
    # La anotación de un pedido vivo que se queda donde está: «espera el arreglo de X». El
    # servidor la suma a su historia en su mismo escritorio.
    nota)
      [ -n "${4:-}" ] || { echo "uso: bitacora-api pedido <plan-id> <n> nota \"<texto>\"" >&2; exit 1; }
      jq -cn --arg n "$4" '{nota:$n}' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pedido")/pedidos/$(uri "$2")"
      ;;
    *) echo "el pedido pasa a tomado, listo o descartado, o se anota con nota: «$3» no es un escritorio del pedido." >&2; exit 1 ;;
    esac
  fi
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# LA PAUSA — el encargo que espera a la persona. Es el pedido del plan dirigido a `fran`.
#
# La sesión que produce (/producing, skill de la productora) frena cuando su ley le pide a la persona una
# aprobación, una decisión o el OK de un gasto: deja su trabajo guardado como manda su ley,
# abre la pausa con lo que presenta, y termina el turno. La sesión que habla con Fran
# (/creator) se lo muestra tal cual y cierra la pausa con su respuesta, con sus palabras.
#
#   1. Quien produce: `pausa <plan> < {"que":"<la pregunta>","presenta":{"es":"<markdown>"},
#      "material":["<ruta que devolvió capturar>"],"punto":"<etapa · ruta del punto guardado>",
#      "etapa":"<hook|idea|guion|imagenes|audio|audiovisual>","de":"<su frente>"}` contesta el
#      `numero` y el `enlace`.
#   2. Quien habla con Fran: `pausa <plan> <n>` la trae entera, con `espera` (fran o creator);
#      `pausa <plan> <n> responder "<las palabras de Fran>"` la cierra con las de Fran, y
#      `pausa <plan> <n> delegar "<la respuesta>"` con la de CREATOR por delegación; las dos
#      con `--cambios` cuando la respuesta pide cambios, y con `--opcion <clave>` cuando la pausa
#      es de elegir —la clave de la opción elegida—. `pausas` lista las vivas, cruzando planes.
#   3. Quien produce, al retomar: `pausa <plan> <n>` trae la respuesta en `nota` y, en la de
#      elegir, la opción en `opcion`.
#
# La pausa declara su forma con `clase`: `elegir` lleva `opciones` (una tarjeta por cada una, con
# su muestra), `confirmar` lleva `partes` (la propuesta parte por parte) y `gasto` lo que pide
# autorizar; cualquier pausa suma `avisos` (lo que la revisión de CREATOR encontró y cómo quedó)
# y `costo` (lo que cuesta seguir, `{"desde","hasta"}` en dólares). Se corrige mientras vive con
# `pausa <plan> <n> corregir < {json}`. Su `enlace` es su página propia, donde Fran ve la
# pregunta sola, lo que mira, la revisión, el costo y la caja para contestar.
#
# La pausa que espera a Fran —una etapa que eligió, o un plan fuera del objetivo creativo— abre
# la página del plan con una franja que lleva a su página (la de gasto, con lo que pide autorizar
# y la caja) y lo pone en «Te espera»; la que espera a CREATOR deja el plan en manos de la sesión.
#
# LA CURADURÍA: en un objetivo creativo, la pausa que espera a Fran —fuera de la de gasto— nace
# en manos de CREATOR (`espera: "creator"`, `curaduria: true`). CREATOR la lee, suma sus avisos
# o la corrige con `corregir`, y entonces:
#   - `pausa <plan> <n> presentar` sella `presentadaAt` y desde ahí espera a Fran: recién ahí le
#     aparece en «Te espera» y su página le muestra la caja;
#   - `pausa <plan> <n> devolver "<qué corregir>"` la cierra con `cambios`, `respondio: creator`
#     y la nota, y quien produce abre otra pausa con lo corregido.
# La pausa de MÉTODO (`"clase":"metodo"`) es la decisión de cómo producir que la ley del clon manda
# preguntar —el motor de composición—: lleva `opciones` como la de elegir y espera siempre a
# CREATOR, que la cierra con `delegar … --opcion <clave>`.
#
# EL GUION GRABADO: la pausa de etapa `guion` que le llega a Fran lleva su grabación —la voz de
# ElevenLabs en `medio`, o en la de elegir la `muestra` de cada opción en audio o video—, y sin ella
# abrirla, corregir su etapa, su medio o sus opciones, y presentarla contestan 400 `guionSinGrabacion`.
#
# LAS ANOTACIONES: la pausa con `medio` —la ruta del audio o el video de la propuesta entera, la
# grabación del guion— ubica cada parte en su segundo con `desde`. Fran anota un segundo de
# cualquier medio que suena en la pausa —`medio`, la muestra de audio o video de una opción o de
# una parte, el audio o el video del material, el video de una escena— desde su página, y CREATOR registra las que Fran
# dicta en el chat:
#   - `pausa <plan> <n> anotar <segundo> "<texto>" [--muestra <ruta>]` (sin `--muestra`, sobre
#     `medio`) la suma mientras la pausa vive, y contesta la pausa con cada anotación y su `id`;
#   - `pausa <plan> <n> desanotar <id>` la saca.
# Quien produce las lee en `pausa <plan> <n>`, en `anotaciones`, cada una con su segundo y su medio.
#
# LA PRE-GRABACIÓN (`"clase":"escenas"`): antes de gastar en video generativo, quien produce abre la
# pausa con `escenas` en orden —una tarjeta por escena, con su partida y su fin en imagen, lo que se
# genera, el tramo de `medio` y el modelo con su gasto; la opcional va en la tarjeta de su escena— y
# espera siempre a Fran (en un objetivo creativo, después de la curaduría de CREATOR). La respuesta es
# POR ESCENA, mientras la pausa vive y espera a Fran, y una escena y sus opcionales se eligen juntas:
#   - `pausa <plan> <n> escena <clave> acepta ["<comentario>"]` elige esa —la de base o una opcional—
#     y deja sin elegir a las otras de su elección; `rechaza ["<porqué>"]` rechaza la de base con su
#     porqué —la puerta lo cobra— o una opcional sin él; `borrar` saca la respuesta de esa escena. Contesta
#     la pausa con cada respuesta;
#   - `pausa <plan> <n> cerrar ["<nota>"]` cierra con cada elección respondida: el veredicto sale de las
#     escenas y la nota es opcional, sin ella la escribe la puerta.
# Quien produce lee en `pausa <plan> <n>`, en cada escena, su `respuesta` —`acepta`, `porque`, `fecha`,
# `autor`—: ahí sabe qué generar, y `porque` en la aceptada es el comentario de Fran. Fran contesta en la
# página de la pausa; CREATOR registra con este gesto lo que Fran dicta en el chat.
# ─────────────────────────────────────────────────────────────────────────────
pausas)
  leer "/api/pedidos?rol=fran&estado=$(uri "${1:-}")"
  ;;
pausa)
  exige 1 "pausa <plan-id>   < {\"que\":\"<la pregunta para Fran>\",\"presenta\":{\"es\":\"<lo que se le presenta, en markdown>\"},\"material\":[\"<ruta>\"],\"punto\":\"<etapa · ruta del punto guardado>\",\"de\":\"<frente>\"}   (la abre)
  pausa <plan-id> <n>                        (la lee, con la respuesta cuando ya está)
  pausa <plan-id> <n> corregir   < {json con lo que cambia}   (corrige la pausa viva: su forma, sus opciones o partes, los avisos, el costo)
  pausa <plan-id> <n> responder \"<las palabras de Fran>\" [--opcion <clave>] [--cambios]   (la cierra con la respuesta de Fran; la de elegir nombra la opción elegida)
  pausa <plan-id> <n> delegar \"<la respuesta de CREATOR>\" [--opcion <clave>] [--cambios]   (la cierra CREATOR por delegación; la que espera a Fran contesta 400 pausaEsperaAFran)
  pausa <plan-id> <n> presentar              (CREATOR presenta a Fran la pausa que curó: desde ahí lo espera a él; en una que no pide curaduría, 400 presentarSinCuraduria; en una del guion sin su grabación, 400 guionSinGrabacion)
  pausa <plan-id> <n> devolver \"<qué corregir>\"   (CREATOR la devuelve a quien produce, con cambios, mientras la cura)
  pausa <plan-id> <n> anotar <segundo> \"<texto>\" [--muestra <ruta>]   (anota un segundo de un medio que suena en la pausa viva; sin --muestra, su medio)
  pausa <plan-id> <n> desanotar <id>         (saca la anotación de ese id mientras la pausa vive)
  pausa <plan-id> <n> escena <clave> acepta [\"<comentario>\"]|rechaza [\"<porqué>\"]|borrar   (responde una escena de la pausa de escenas viva: acepta elige esa entre la escena y sus opcionales, con el comentario de Fran si lo dice; rechazar la de base lleva su porqué; borrar saca la respuesta)
  pausa <plan-id> <n> cerrar [\"<nota>\"]   (cierra la pausa de escenas con cada elección respondida —la aprobada viaja sin respuesta—: el veredicto lo ponen las escenas, y sin nota la escribe la puerta)
  pausa <plan-id> <n> descartar [nota]       (de quien la abrió, cuando dejó de hacerle falta)" "$@"
  plan_pausa="$1"
  numero_pausa="${2:-}"
  gesto_pausa="${3:-}"
  if [ -z "${2:-}" ]; then
    vaciar_cola
    jq -c '. + {rol:"fran"}' |
      escribir POST "/api/items/planes/$(uri "$plan_pausa")/pedidos"
  elif [ -z "${3:-}" ]; then
    leer "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$2")"
  else
    case "$3" in
    corregir)
      vaciar_cola
      jq -c '.' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$2")"
      ;;
    responder | delegar)
      [ -n "${4:-}" ] || { echo "uso: bitacora-api pausa <plan-id> <n> $3 \"<$([ "$3" = responder ] && echo 'las palabras de Fran' || echo 'la respuesta de CREATOR')>\" [--opcion <clave>] [--cambios]" >&2; exit 1; }
      texto_pausa="$4"
      shift 4
      veredicto_pausa=ok
      opcion_pausa=""
      while [ $# -gt 0 ]; do
        case "$1" in
        --cambios) veredicto_pausa=cambios; shift ;;
        --opcion)
          [ -n "${2:-}" ] || { echo "--opcion lleva la clave de la opción elegida: --opcion C" >&2; exit 1; }
          opcion_pausa="$2"; shift 2 ;;
        *) echo "la respuesta conoce --cambios y --opcion <clave>; «$1» no es suyo." >&2; exit 1 ;;
        esac
      done
      vaciar_cola
      jq -cn --arg n "$texto_pausa" --arg r "$([ "$gesto_pausa" = responder ] && echo fran || echo creator)" --arg v "$veredicto_pausa" --arg o "$opcion_pausa" \
        '{estado:"listo",nota:$n,respondio:$r,veredicto:$v} + (if $o == "" then {} else {opcion:$o} end)' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$numero_pausa")"
      ;;
    presentar)
      vaciar_cola
      jq -cn '{presentar:true}' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$2")"
      ;;
    devolver)
      [ -n "${4:-}" ] || { echo "uso: bitacora-api pausa <plan-id> <n> devolver \"<qué corregir>\"" >&2; exit 1; }
      vaciar_cola
      jq -cn --arg n "$4" '{estado:"listo",nota:$n,respondio:"creator",veredicto:"cambios"}' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$2")"
      ;;
    descartar)
      vaciar_cola
      jq -cn --arg n "${4:-}" '{estado:"descartado"} + (if $n == "" then {} else {nota:$n} end)' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$2")"
      ;;
    # Lo que Fran anota sobre un segundo: el segundo va como número —con punto o coma— y el texto
    # entre comillas; `--muestra` nombra el medio cuando es otro que `medio`.
    anotar)
      [ -n "${4:-}" ] && [ -n "${5:-}" ] || { echo "uso: bitacora-api pausa <plan-id> <n> anotar <segundo> \"<texto>\" [--muestra <ruta>]" >&2; exit 1; }
      segundo_pausa="${4/,/.}"
      texto_pausa="$5"
      shift 5
      muestra_pausa=""
      while [ $# -gt 0 ]; do
        case "$1" in
        --muestra)
          [ -n "${2:-}" ] || { echo "--muestra lleva la ruta del medio anotado: --muestra productora/voces/a.mp3" >&2; exit 1; }
          muestra_pausa="$2"; shift 2 ;;
        *) echo "anotar conoce --muestra <ruta>; «$1» no es suyo." >&2; exit 1 ;;
        esac
      done
      printf '%s' "$segundo_pausa" | grep -Eq '^[0-9]+([.][0-9]+)?$' ||
        { echo "el segundo va como número, desde 0: 4.2 o 4,2 —«${segundo_pausa}» no lo es." >&2; exit 1; }
      vaciar_cola
      jq -cn --argjson s "$segundo_pausa" --arg t "$texto_pausa" --arg m "$muestra_pausa" \
        '{anotar:({segundo:$s,texto:$t} + (if $m == "" then {} else {muestra:$m} end))}' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$numero_pausa")"
      ;;
    desanotar)
      [ -n "${4:-}" ] || { echo "uso: bitacora-api pausa <plan-id> <n> desanotar <id>   (el id que trae cada anotación en \`pausa <plan-id> <n>\`)" >&2; exit 1; }
      vaciar_cola
      jq -cn --arg i "$4" '{desanotar:$i}' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$2")"
      ;;
    # El cierre de la pre-grabación: el estado listo con la nota cuando la trae; el veredicto lo
    # escriben las escenas del lado de la puerta.
    cerrar)
      vaciar_cola
      jq -cn --arg n "${4:-}" '{estado:"listo",respondio:"fran"} + (if $n == "" then {} else {nota:$n} end)' |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$numero_pausa")"
      ;;
    # La respuesta de una escena de la pre-grabación: `acepta` la elige —con el comentario de Fran
    # cuando lo trae—, `rechaza` la rechaza —la puerta cobra el porqué a la escena de base, que se
    # rehace, y la opcional va sin él— y `borrar` saca la respuesta. Las palabras viajan en `porque`.
    escena)
      [ -n "${4:-}" ] && [ -n "${5:-}" ] || { echo "uso: bitacora-api pausa <plan-id> <n> escena <clave> acepta [\"<comentario>\"] | rechaza [\"<porqué>\"] | borrar" >&2; exit 1; }
      clave_escena="$4"
      case "$5" in
      acepta | rechaza)
        cuerpo_escena=$(jq -cn --arg c "$clave_escena" --argjson a "$([ "$5" = acepta ] && echo true || echo false)" --arg p "${6:-}" \
          '{escena:({clave:$c,acepta:$a} + (if $p == "" then {} else {porque:$p} end))}') ;;
      borrar) cuerpo_escena=$(jq -cn --arg c "$clave_escena" '{escena:{clave:$c,acepta:null}}') ;;
      *) echo "la escena se acepta, se rechaza o se borra: «$5» no es una respuesta — uso: bitacora-api pausa <plan-id> <n> escena <clave> acepta [\"<comentario>\"] | rechaza [\"<porqué>\"] | borrar" >&2; exit 1 ;;
      esac
      vaciar_cola
      printf '%s' "$cuerpo_escena" |
        escribir PATCH "/api/items/planes/$(uri "$plan_pausa")/pedidos/$(uri "$numero_pausa")"
      ;;
    *) echo "la pausa se corrige, se presenta, se devuelve, se responde, se delega, se anota, se contesta por escena, se cierra con sus escenas o se descarta: «$3» no es un gesto suyo — uso: bitacora-api pausa <plan-id> <n> corregir < {json} | presentar | devolver \"<qué corregir>\" | responder \"<las palabras de Fran>\" | delegar \"<la respuesta de CREATOR>\" | anotar <segundo> \"<texto>\" [--muestra <ruta>] | desanotar <id> | escena <clave> acepta [\"<comentario>\"]|rechaza [\"<porqué>\"]|borrar | cerrar [\"<nota>\"]" >&2; exit 1 ;;
    esac
  fi
  ;;
# ─────────────────────────────────────────────────────────────────────────────
# Los gastos de un encargo de producción: lo que se pagó para producir la pieza, uno por uno.
# Quien produce anota cada gasto en el momento, con lo que su ley cuenta como pago; la
# bitácora suma la pieza y el objetivo contra los topes del objetivo (`presupuesto`), y
# el gasto que deja un tope pasado vuelve con su `aviso`: lo que pasa un tope se pide
# antes, con una pausa de gasto (`pausa <plan>` con "clase":"gasto").
# ─────────────────────────────────────────────────────────────────────────────
gastos)
  exige 1 "gastos <plan-id>   (los gastos del encargo y la cuenta de su pieza y de su objetivo)" "$@"
  leer "/api/items/planes/$(uri "$1")/gastos"
  ;;
gasto)
  exige 1 "gasto <plan-id>   < {\"que\":\"<qué se compró>\",\"proveedor\":\"<a quién>\",\"costo\":<dólares>}   (lo anota; contesta la cuenta y, si pasó un tope, el aviso)" "$@"
  vaciar_cola
  escribir POST "/api/items/planes/$(uri "$1")/gastos"
  ;;
quitar-gasto)
  exige 2 "quitar-gasto <plan-id> <n> [porqué]   (retira el gasto n, el que se anotó mal)" "$@"
  vaciar_cola
  printf '{}' | escribir DELETE "/api/items/planes/$(uri "$1")/gastos/$(uri "$2")?porque=$(uri "${3:-}")"
  ;;
# Sin stdin: un DELETE no lleva cuerpo, y esperarlo colgaría la terminal en un Ctrl-D.
sacar)
  exige 2 "sacar <tipo> <id>" "$@"
  curl -fsS --max-time 20 -X DELETE -H "Authorization: Bearer $TOKEN" \
    "$BASE/api/items/$(uri "$1")/$(uri "$2")"
  ;;

documento)
  exige 3 "documento <linea|seccion|flujo> <contenedor> <slug>" "$@"
  leer "/api/documentos?$1=$(uri "$2")&slug=$(uri "$3")"
  ;;
entrada)
  exige 1 "entrada <slug>   < JSON" "$@"
  vaciar_cola
  escribir POST "/api/lineas/$(uri "$1")/entradas"
  ;;
decision)
  exige 1 "decision <slug>   < JSON" "$@"
  vaciar_cola
  escribir POST "/api/lineas/$(uri "$1")/decisiones"
  ;;
# La puerta vieja de las acciones: el Plan absorbió ese trabajo. Abrir está cerrado y no
# encola —sin red, guardar el pedido sería guardar algo que el servidor va a rechazar
# igual—; `hecha` sigue moviendo las que quedaron de antes, con el mismo aviso.
accion)
  exige 1 "accion <subarea>   (cerrado: el trabajo por hacer es un plan)" "$@"
  echo "El trabajo por hacer es un PLAN, que además lleva su análisis:" >&2
  echo "  bitacora-api plan $1 <<< '{\"titulo\":\"…\",\"queEs\":\"…\",\"cierraEn\":\"…\",\"visual\":\"ninguna\",\"modelo\":\"opus\",\"esfuerzo\":\"high\",\"cuerpo\":{\"es\":\"<las nueve secciones del encargo>\"}}'" >&2
  exit 1
  ;;
hecha)
  exige 1 "hecha <id>   < {\"estado\":\"hecha\",\"nota\":\"…\"}" "$@"
  echo "· Las acciones son lo anterior al Plan: lo de hoy se mueve con bitacora-api mover planes <id>" >&2
  vaciar_cola
  escribir PATCH "/api/acciones/$(uri "$1")"
  ;;
# La decisión nace tomada y no tiene escritorios que mover. `cerrar` queda como la puerta
# de salida de lo HEREDADO: el punto que quedó abierto en el modelo anterior se cierra
# diciendo qué se decidió. La decisión nueva entra ya cerrada por `decision`.
cerrar)
  exige 1 "cerrar <id>   < {\"veredicto\":\"qué se decidió\"}" "$@"
  vaciar_cola
  jq -c '. + {estado:"resuelta"}' | escribir PATCH "/api/decisiones/$(uri "$1")"
  ;;
# La marca de lo que se le cuenta al cliente: el texto la pone o corrige el suyo, y `--quitar`
# la saca. Toda pieza la lleva por su puerta genérica; la decisión, por la suya.
reportar)
  exige 3 "reportar <tipo> <id> \"<cómo se le cuenta al cliente>\"   ·   reportar <tipo> <id> --quitar" "$@"
  vaciar_cola
  if [ "$3" = "--quitar" ]; then
    marca='{"paraReportar":null}'
  else
    marca="$(jq -cn --arg texto "$3" '{paraReportar:{texto:$texto}}')"
  fi
  case "$1" in
  decision | decisiones) ruta="/api/decisiones/$(uri "$2")" ;;
  *) ruta="/api/items/$(uri "$1")/$(uri "$2")" ;;
  esac
  printf '%s' "$marca" | escribir PATCH "$ruta"
  ;;
# Lo que está por reportar: cada pieza marcada, del marcado más nuevo al más viejo, con su
# texto para el cliente; la misma lista que la página Reportes.
reportes) leer "/api/reportes" ;;
diferir)
  exige 1 "diferir <id>   (cerrado: lo que espera su momento es un plan)" "$@"
  echo "Diferir era del modelo anterior. Lo que espera su momento es un PLAN," >&2
  echo "con su gatillo escrito en el cuerpo:" >&2
  echo "  bitacora-api plan <subarea> <<< '{\"titulo\":\"…\",\"queEs\":\"…\",\"cierraEn\":\"…\",\"visual\":\"ninguna\",\"modelo\":\"opus\",\"esfuerzo\":\"high\",\"cuerpo\":{\"es\":\"<las nueve secciones del encargo>\"}}'" >&2
  exit 1
  ;;
# Corregir una decisión registrada: su veredicto, su marco, sus textos — o mudarla de hilo.
# Corregir: con el tipo, cualquier pieza por su puerta genérica; con el id solo, una decisión
# por la suya, que es la única con puerta propia. El objetivo lleva su «El mapa» en el
# cuerpo entero, y con planes o gestiones abiertas que lo nombran la puerta lo cobra desde
# que el proyecto cerró `caminos` o desde que el cuerpo lo trae.
corregir)
  exige 1 "corregir <id>   < {\"veredicto\":\"…\"} (una decisión) · corregir <tipo> <id>   < {\"cuerpo\":{…}} (cualquier otra pieza)" "$@"
  vaciar_cola
  if [ "$#" -ge 2 ]; then
    escribir PATCH "/api/items/$(uri "$1")/$(uri "$2")"
  else
    escribir PATCH "/api/decisiones/$(uri "$1")"
  fi
  ;;
# El parche de una entrada: marcarla superada, o corregirla —su texto, su tipo, el objetivo que
# persigue—. Los dos nombres llegan a la misma puerta.
superar | corregir-entrada)
  exige 2 "superar <linea> <id-de-entrada>   < {\"superadaPor\":\"…\"}   ·   corregir-entrada <linea> <id-de-entrada>   < {\"objetivo\":\"<id>\"}" "$@"
  vaciar_cola
  escribir PATCH "/api/lineas/$(uri "$1")/entradas/$(uri "$2")"
  ;;
editar-subarea | editar-hilo | editar-linea)
  exige 1 "editar-subarea <slug>   < {\"estado\":\"resuelta\"} · {\"area\":\"infra\"} · {\"piso\":true}" "$@"
  vaciar_cola
  escribir PATCH "/api/lineas/$(uri "$1")"
  ;;
# fusionar <sub-área> <destino> — la absorbe en otra sub-área o en su ÁREA (el lugar del
# área). Las piezas guardan el nombre y el brief de la absorbida como su tema, su slug queda
# de alias y quien la veía ve el lugar que la aloja.
fusionar)
  exige 1 "fusionar <sub-área> <área-o-sub-área>   (o {\"en\":\"…\"} por stdin)" "$@"
  vaciar_cola
  if [ "$#" -ge 2 ]; then
    jq -cn --arg en "$2" '{en:$en}' | escribir POST "/api/lineas/$(uri "$1")/fusionar"
  else
    escribir POST "/api/lineas/$(uri "$1")/fusionar"
  fi
  ;;
# ascender <sub-área> [<área>] — la sub-área que es un mundo aparte pasa a ser un ÁREA, con
# ella como su lugar: sus piezas, su cronología y su libro quedan en el mismo slug.
ascender)
  exige 1 "ascender <sub-área> [<slug-del-área-nueva>]" "$@"
  vaciar_cola
  if [ "$#" -ge 2 ]; then jq -cn --arg a "$2" '{area:$a}'; else printf '{}'; fi |
    escribir POST "/api/lineas/$(uri "$1")/ascender"
  ;;
# abrir-flujo  ← {"nombre":"…","queEs":"…","categoria":"runtime|editorial|ciclo-de-vida|migracion","area":"<su casa>",
#                 "pasos":[{"etapa":"…","actor":"…","que":"…","pieza":"<slug del stack>","area":"<otra área>","detalle":"…"}]}
# Los PASOS son el flujo: `que` es la frase que se entiende sin ser técnico y `detalle` lo que
# se abre debajo. La `etapa` agrupa los pasos seguidos que la comparten. `area` es la casa del
# flujo, y la del paso, el área por la que pasa cuando sale de ella; sin la suya, pasa por la casa.
abrir-flujo)
  vaciar_cola
  escribir POST "/api/flujos"
  ;;
# Los pasos viajan con el `id` que trae `flujo <slug>`, y el que nace, sin él: el id es lo que
# deja la pantalla de cada paso con él. El recorrido que cambió mientras se escribía contesta 409.
editar-flujo)
  exige 1 "editar-flujo <slug> [<json>]   < {\"estado\":\"construido\"} · {\"area\":\"<su casa>\"} · {\"sumarStack\":[\"algolia\"]} · {\"pasos\":[{\"id\":\"p1\",\"que\":\"…\",\"area\":\"<otra área>\"},{\"que\":\"el paso nuevo\"}]}" "$@"
  vaciar_cola
  # El JSON entra como segundo argumento o por stdin; el `pasos` que `flujo <slug>` sirvió se devuelve tal cual.
  if [ "$#" -ge 2 ]; then
    printf '%s' "$2" | escribir PATCH "/api/flujos/$(uri "$1")"
  else
    escribir PATCH "/api/flujos/$(uri "$1")"
  fi
  ;;
# La pantalla vigente de un paso: sube la captura a la puerta del paso, que la guarda con un
# nombre nuevo en la carpeta del flujo y la deja vigente en ese dispositivo. `--plan` nombra el
# plan del que sale la pantalla —el después que QA captura al cerrarlo—: su firma la deja al día.
capturar-paso)
  uso_paso='capturar-paso <flujo> <paso> <archivo> --dispositivo <celular|escritorio> [--sobre "<rama, PR o versión>"] [--plan <id>]'
  exige 3 "$uso_paso" "$@"
  flujo_paso="$1"
  id_paso="$2"
  archivo_paso="$3"
  shift 3
  campos_paso=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --dispositivo) campos_paso+=("dispositivo=${2:?Falta el dispositivo después de --dispositivo}") && shift 2 ;;
    --sobre) campos_paso+=("sobre=${2:?Falta la rama, la PR o la versión después de --sobre}") && shift 2 ;;
    --plan) campos_paso+=("plan=${2:?Falta el id del plan después de --plan}") && shift 2 ;;
    *) echo "«$1» no es una opción de capturar-paso — uso: bitacora-api $uso_paso" >&2 && exit 1 ;;
    esac
  done
  case " ${campos_paso[*]-} " in
  *" dispositivo="*) ;;
  *) echo "Falta --dispositivo — uso: bitacora-api $uso_paso" >&2 && exit 1 ;;
  esac
  subir_a "/api/flujos/$(uri "$flujo_paso")/pasos/$(uri "$id_paso")/captura" "$archivo_paso" "${campos_paso[@]}"
  ;;
# anotar-pieza  ← {"nombre":"…","responsabilidad":"…","donde":"…","comoSeEntra":"…"}
# Anota una fuente, o corrige la ficha de la que ya estaba. Upsert por slug, como el stack:
# el espejo se conserva — lo escribe `sincronizada` y no la ficha.
#
#   bitacora-api anotar-fuente <<'JSON'
#   {"nombre":"El excel de atributos",
#    "queEs":"El registro donde el cliente fija el alcance atributo por atributo",
#    "clase":"hoja","procedencia":"google-sheets","producidaPor":"Fran McCann",
#    "lado":"cliente","fecha":"2026-09-08","vigencia":"viva",
#    "url":"https://docs.google.com/spreadsheets/d/1Qc.../edit","ref":"1Qc...",
#    "tags":["algolia","modelo"],"nota":"la hoja que importa es 1-attribute-register"}
#   JSON
#
# `clase`: documento · hoja · canal · tablero · diseno · pagina · anuncios (la cuenta de Meta, con
#   procedencia meta; una biblioteca a mano nace con `crear-stock`)
# `procedencia`: google-sheets · google-docs · slack · jira · figma · miro · email · drive · mano
#   · bitacora (la de un análisis del dueño, que nace con `llevar-a-fuentes`)
# `lado`: cliente · equipo · nuestro · proveedor · dueno (solo con la llave del dueño, 403 `vozDelDueno`)
#   ·   `vigencia`: viva · fechada
anotar-fuente)
  vaciar_cola
  escribir POST "/api/fuentes"
  ;;
# Corrige una fuente: su `queEs`, su fecha, sus tags, la que la superó. `tags` reemplaza la
# lista entera y `sumarTags` agrega a la que había; la cadena vacía borra `superadaPor`,
# `url`, `ref` y `nota`.
#
#   bitacora-api editar-fuente attribute-register <<'JSON'
#   {"sumarTags":["plp-taxonomia"],"fecha":"2026-09-09"}
#   JSON
editar-fuente)
  exige 1 "editar-fuente <slug>   < {\"sumarTags\":[\"algolia\"]}" "$@"
  vaciar_cola
  escribir PATCH "/api/fuentes/$(uri "$1")"
  ;;
# Deja anotada la copia que se acaba de tomar: sube el archivo, calcula su huella y estampa
# el espejo. Con una fecha detrás mueve además la de la fuente, para la viva cuyo original
# se editó.
#
#   bitacora-api sincronizada attribute-register ~/Downloads/_source.xlsx 2026-09-09
sincronizada)
  exige 2 "sincronizada <slug> <archivo> [fecha AAAA-MM-DD]" "$@"
  fuente_slug="$1"
  archivo_espejo="$2"
  [ -f "$archivo_espejo" ] || { echo "No existe $archivo_espejo" >&2; exit 1; }
  ruta_espejo="$(subir "$archivo_espejo" "fuente=$fuente_slug" | jq -r '.ruta')"
  hash_espejo="$(shasum -a 1 "$archivo_espejo" | cut -d" " -f1)"
  jq -cn --arg r "$ruta_espejo" --arg h "$hash_espejo" --arg f "${3:-}" \
    '{ruta:$r, hash:$h} + (if $f == "" then {} else {fecha:$f} end)' |
    escribir POST "/api/fuentes/$(uri "$fuente_slug")/espejo"
  ;;
# Toma el stock de anuncios de una fuente `meta` —una cuenta publicitaria leída por la
# Marketing API— y lo guarda como su copia: cada creativo de la cuenta con su vista previa y cada
# anuncio de Meta que lo usó, con su campaña, sus mercados, su estado, cuándo salió y las cifras de
# toda su vida; lo subido a mano queda. Corre parado en el repo que tiene la credencial
# de Meta (`META_SYSTEM_USER_TOKEN` en su `.env`), y la cuenta sale del `ref` de la fuente.
#
#   bitacora-api anuncios-meta anuncios-de-meta
anuncios-meta)
  exige 1 "anuncios-meta <slug>   (parado en el repo con la credencial de Meta)" "$@"
  tomar_stock "$1"
  ;;
# Lee las bibliotecas del stock del proyecto —lo que produce y pauta—, cada una con su clase,
# cuántos anuncios guarda, su portada y el día de su copia.
#
#   bitacora-api stock | jq -r '.[] | [.slug, .clase, .anuncios] | @tsv'
stock)
  leer "/api/stock"
  ;;
# El enlace para publicar afuera una pieza del stock —el reel en Metricool, el archivo que otro
# servicio descarga—: la familia de la pieza —su raíz y cada variante o pedacito que cuelga de
# ella—, cada una con su enlace fijo, que entrega el archivo sin sesión mientras la pieza siga en
# el stock, su portada y su texto. La pieza va por su id, su nombre o la ruta de su medio; la
# biblioteca, cuando el id se repite entre dos.
#
#   bitacora-api enlace pieza:devie-rubro-comida-redes-reel-v2 | jq -r '.piezas[] | [.formato, .proporcion, .enlace] | @tsv'
enlace)
  exige 1 "enlace <pieza> [biblioteca]" "$@"
  leer "/api/stock/enlace?pieza=$(uri "$1")${2:+&biblioteca=$(uri "$2")}"
  ;;
# Crea una biblioteca del stock, de clase `anuncios` (los creativos terminados con sus datos de
# Meta) o `assets` (las partes de un personaje: sus videos, variantes y pedacitos). Completa la
# ficha —procedencia `mano`, lado `nuestro`, vigencia `fechada`, la fecha de hoy, el proyecto
# como productor y el español— y la escribe sobre `POST /api/fuentes`; después se llena con
# `sumar-anuncio`.
#
#   bitacora-api crear-stock <<'JSON'
#   {"slug":"videos-de-devie","nombre":"Videos de Devie","clase":"assets","tags":["comercial"]}
#   JSON
crear-stock)
  [ -t 0 ] && { echo "Falta el JSON de la biblioteca por stdin (heredoc): {\"slug\",\"nombre\",\"clase\":\"anuncios|assets\",\"tags\"?}" >&2; exit 1; }
  cuerpo_stock="$(cat)"
  jq -e '(.nombre | type == "string" and length > 0) and (.clase == "anuncios" or .clase == "assets")' >/dev/null 2>&1 <<<"$cuerpo_stock" || {
    echo "La biblioteca va con su \"nombre\" y su \"clase\": anuncios | assets (JSON por stdin)." >&2
    exit 1
  }
  vaciar_cola
  jq -c --arg proyecto "$PROYECTO" --arg hoy "$(date +%F)" \
    '{procedencia:"mano", lado:"nuestro", vigencia:"fechada", fecha:$hoy, producidaPor:$proyecto, escritoEn:"es"} + .' \
    <<<"$cuerpo_stock" | escribir POST "/api/fuentes"
  ;;
# Lee el stock de anuncios de una fuente `meta`, del más nuevo al más viejo, con el día de su
# copia: cada anuncio con su campaña, su estado, cuándo se creó y las cifras de toda su vida.
#
#   bitacora-api anuncios anuncios-de-meta | jq -r '.anuncios[] | [.creado[:10], .nombre, .estado, .resultado.cantidad, .impresiones, .gasto] | @tsv'
anuncios)
  exige 1 "anuncios <slug>" "$@"
  leer "/api/fuentes/$(uri "$1")/anuncios"
  ;;
# Suma a una biblioteca un anuncio que sube la sesión —un reel, una historia, un video terminado
# con sus variantes y pedacitos, una imagen o una voz del inventario de un personaje, el anuncio
# de un competidor en la biblioteca de referencia—, o reemplaza el que tiene su mismo `id`. Los
# archivos van con banderas y se suben colgados de la fuente; `--medio` toma el archivo y su
# extensión dice qué es, y `archivos` sale siempre:
#   · video (mp4, mov, webm, m4v): sube como `medio`; con ffmpeg y ffprobe salen la portada
#     (una miniatura, como `vistaPrevia`), la duración y la proporción, cuando el
#     JSON los calla.
#   · imagen (jpg, jpeg, png, webp): el original sube como `medio` y ffmpeg hace su miniatura
#     (jpg de calidad media y ancho chico, las imágenes chicas sin agrandar, lo transparente sobre
#     fondo blanco), que sube como `vistaPrevia`
#     y es lo que la galería muestra en la grilla; la proporción sale con ffprobe. Sin ffmpeg la
#     imagen sube como su propia `vistaPrevia`, sin `medio`, y el comando lo avisa.
#   · audio (mp3, wav, m4a): sube como `medio`; la duración sale con ffprobe, sin portada ni
#     proporción.
#   · documento (pdf): el PDF exacto sube como `medio` y su primera hoja es la miniatura que sube
#     como `vistaPrevia` (`sips` en macOS o `pdftoppm` la rinden como imagen, y ffmpeg la hace
#     miniatura); la proporción es la de la hoja, y sin conversor el documento sube sin vista previa.
# Los campos de asset (`tipo`, `estado`, `motor`, `etiquetas`) viajan en el JSON tal cual, que
# entra por stdin.
#
# Volver a sumar con el mismo `id` conserva el nombre de los archivos (sale del `id` y de su campo), y
# el navegador que ya los tenía los muestra viejos hasta una hora: un archivo que cambió se suma con
# otro `id` o se sube con otro nombre (`editar-anuncio` con `adjuntar … nombre=<otro>`).
#
#   bitacora-api sumar-anuncio videos-de-moli --medio piezas/013-miedo/013-rosario-miedo-4x5.mp4 <<'JSON'
#   {"id":"013-rosario-miedo-4x5","formato":"video","creado":"2026-11-13T14:00:00-03:00",
#    "personaje":"Moli","de":"013-miedo","parte":"variante","tipo":"pieza-final","estado":"aprobado"}
#   JSON
#   bitacora-api sumar-anuncio videos-de-devie --medio voces/devie-saludo.mp3 <<'JSON'
#   {"id":"devie-saludo","formato":"audio","creado":"2026-11-13T14:00:00-03:00","tipo":"voz","estado":"aprobado"}
#   JSON
#   bitacora-api sumar-anuncio tomas-de-la-app --medio tomas/ficha-ruleta.pdf <<'JSON'
#   {"id":"ficha-ruleta","formato":"documento","creado":"2026-11-20T10:00:00-03:00","tipo":"documento","estado":"por-revisar"}
#   JSON
sumar-anuncio)
  exige 1 "sumar-anuncio <slug> [--vista-previa <imagen>] [--medio <video|imagen|audio|pdf>]   < {\"id\":\"…\",\"formato\":\"imagen|video|carrusel|reel|historia|audio|documento\",\"creado\":\"<instante ISO>\",…}" "$@"
  slug_anuncio="$1"
  shift
  [ -t 0 ] && { echo "Falta el JSON del anuncio por stdin (heredoc)." >&2; exit 1; }
  cuerpo_anuncio="$(cat)"
  id_anuncio="$(jq -r '.id // ""' <<<"$cuerpo_anuncio")" || { echo "El anuncio no es JSON: revisá el heredoc." >&2; exit 1; }
  [ -n "$id_anuncio" ] || { echo "El anuncio va con su \"id\": el mismo id lo reemplaza." >&2; exit 1; }
  vista_anuncio=""
  medio_anuncio=""
  while [ $# -gt 0 ]; do
    case "$1" in
    --vista-previa) vista_anuncio="${2:?Falta la imagen de --vista-previa}" && shift 2 ;;
    --medio) medio_anuncio="${2:?Falta el archivo de --medio}" && shift 2 ;;
    *) echo "«$1» no es una bandera de sumar-anuncio: --vista-previa <imagen> · --medio <video|imagen|audio|pdf>" >&2 && exit 1 ;;
    esac
  done
  carpeta_anuncio="$(mktemp -d)"
  if [ -n "$medio_anuncio" ]; then
    [ -f "$medio_anuncio" ] || { echo "No existe $medio_anuncio" >&2; exit 1; }
    # La clase del archivo sale de su extensión; sin una conocida, del `formato` del JSON.
    extension_anuncio="$(printf '%s' "${medio_anuncio##*.}" | tr '[:upper:]' '[:lower:]')"
    case "$extension_anuncio" in
    jpg | jpeg | png | webp) clase_anuncio=imagen ;;
    mp3 | wav | m4a) clase_anuncio=audio ;;
    pdf) clase_anuncio=documento ;;
    mp4 | mov | webm | m4v) clase_anuncio=video ;;
    *) case "$(jq -r '.formato // ""' <<<"$cuerpo_anuncio")" in
      imagen) clase_anuncio=imagen ;;
      audio) clase_anuncio=audio ;;
      *) clase_anuncio=video ;;
      esac ;;
    esac
    # Del archivo sale su nombre, que es el cruce con Meta, siempre; lo demás, con ffmpeg y ffprobe,
    # cuando el JSON lo calla.
    cuerpo_anuncio="$(jq -c --arg n "$(basename "${medio_anuncio%.*}")" 'if .archivos == null then .archivos = [$n] else . end' <<<"$cuerpo_anuncio")"
    case "$clase_anuncio" in
    video)
      command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1 ||
        echo "→ el video sube sin su portada, su duración ni su proporción: los saca ffmpeg (brew install ffmpeg), o van en el JSON y en --vista-previa" >&2
      if [ -z "$vista_anuncio" ] && command -v ffmpeg >/dev/null 2>&1; then
        vista_anuncio="$carpeta_anuncio/portada.jpg"
        miniatura_de "$medio_anuncio" "$vista_anuncio" 1 ||
          miniatura_de "$medio_anuncio" "$vista_anuncio" || vista_anuncio=""
      fi
      ;;
    documento)
      # El PDF exacto sube como `medio`; su primera hoja, hecha imagen (`sips` en macOS, `pdftoppm`
      # donde esté), pasa por `miniatura_de` como una imagen y sube como `vistaPrevia`. Sin conversor,
      # el documento sube sin vista previa.
      if [ -z "$vista_anuncio" ]; then
        hoja_anuncio="$carpeta_anuncio/hoja.png"
        if { command -v sips >/dev/null 2>&1 && sips -s format png --resampleWidth 640 "$medio_anuncio" --out "$hoja_anuncio" >/dev/null 2>&1; } ||
          { command -v pdftoppm >/dev/null 2>&1 && pdftoppm -png -scale-to-x 640 -scale-to-y -1 -f 1 -l 1 -singlefile "$medio_anuncio" "${hoja_anuncio%.png}" >/dev/null 2>&1; }; then
          if command -v ffmpeg >/dev/null 2>&1 && miniatura_de "$hoja_anuncio" "$carpeta_anuncio/miniatura.jpg"; then
            vista_anuncio="$carpeta_anuncio/miniatura.jpg"
          else
            echo "→ el documento sube con su primera hoja como vista previa sin achicar: la miniatura la hace ffmpeg (brew install ffmpeg)" >&2
            vista_anuncio="$hoja_anuncio"
          fi
        else
          echo "→ el documento sube sin vista previa: la primera hoja la rinde sips (macOS) o pdftoppm, o va en --vista-previa" >&2
        fi
      fi
      ;;
    imagen)
      # El original sube como `medio` y su miniatura como `vistaPrevia` (la grilla muestra la miniatura
      # y el diálogo abre el original); una `--vista-previa` explícita manda sobre la miniatura. Sin
      # ffmpeg, o si falla, la imagen es su propia vista previa y queda sin `medio`.
      if [ -z "$vista_anuncio" ]; then
        if command -v ffmpeg >/dev/null 2>&1 && miniatura_de "$medio_anuncio" "$carpeta_anuncio/miniatura.jpg"; then
          vista_anuncio="$carpeta_anuncio/miniatura.jpg"
        else
          echo "→ la imagen sube sin miniatura y la grilla la carga entera: la hace ffmpeg (brew install ffmpeg)" >&2
          vista_anuncio="$medio_anuncio"
          medio_anuncio=""
        fi
      fi
      ;;
    esac
    if command -v ffprobe >/dev/null 2>&1; then
      archivo_ficha="${medio_anuncio:-$vista_anuncio}"
      [ "$clase_anuncio" = documento ] && archivo_ficha="$vista_anuncio"
      ficha_video="$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height:format=duration -of json "$archivo_ficha" 2>/dev/null || echo '{}')"
      cuerpo_anuncio="$(jq -c --arg clase "$clase_anuncio" --argjson f "$ficha_video" '
        def mcd(a; b): if b == 0 then a else mcd(b; a % b) end;
        ($f.streams[0] // {}) as $v | (($f.format.duration // "") | tonumber? // null) as $d
        | (if $clase != "imagen" and $clase != "documento" and .duracion == null and $d != null then .duracion = ($d * 10 | round / 10) else . end)
        | (if $clase != "audio" and .proporcion == null and ($v.width // 0) > 0 then .proporcion = "\($v.width / mcd($v.width; $v.height))x\($v.height / mcd($v.width; $v.height))" else . end)' <<<"$cuerpo_anuncio")"
    fi
  fi
  for par_anuncio in "vistaPrevia:$vista_anuncio" "medio:$medio_anuncio"; do
    campo_anuncio="${par_anuncio%%:*}"
    archivo_anuncio="${par_anuncio#*:}"
    [ -n "$archivo_anuncio" ] || continue
    ruta_anuncio="$(subir "$archivo_anuncio" "fuente=$slug_anuncio" "nombre=$(nombre_de_archivo "$id_anuncio" "$campo_anuncio" "$archivo_anuncio")" | jq -r '.ruta')" ||
      { rm -rf "$carpeta_anuncio"; exit 1; }
    cuerpo_anuncio="$(jq -c --arg c "$campo_anuncio" --arg r "$ruta_anuncio" '. + {($c): $r}' <<<"$cuerpo_anuncio")"
  done
  rm -rf "$carpeta_anuncio"
  printf '%s' "$cuerpo_anuncio" | escribir POST "/api/fuentes/$(uri "$slug_anuncio")/anuncios"
  ;;
# Suma a una biblioteca VARIAS piezas en un pedido y una sola escritura de la biblioteca —la carga
# de muchas piezas—. Cada pieza lleva sus campos de
# `sumar-anuncio` y sus archivos ya subidos con `adjuntar … fuente=<slug>`: las rutas van en su
# `vistaPrevia` y su `medio`. El cuerpo es `{"piezas":[…]}` por stdin; hasta 5000 piezas, cada
# `id` una vez. Cuando la biblioteca ya tiene alguno de los ids, el 400 `anunciosYaEstan` los lista
# y no se escribe nada: se repite mandando solo las nuevas.
#
#   bitacora-api sumar-anuncios tomas-de-la-app <<'JSON'
#   {"piezas":[
#     {"id":"ruleta-giro","formato":"video","creado":"2026-11-20T10:00:00-03:00","tipo":"video","estado":"validada",
#      "vistaPrevia":"fuentes/tomas-de-la-app/ruleta-giro-miniatura.jpg","medio":"fuentes/tomas-de-la-app/ruleta-giro-video.mp4"},
#     {"id":"ficha-ruleta","formato":"documento","creado":"2026-11-20T10:00:00-03:00","tipo":"documento","estado":"por-revisar"}
#   ]}
#   JSON
sumar-anuncios)
  exige 1 "sumar-anuncios <slug>   < {\"piezas\":[{\"id\":\"…\",\"formato\":\"…\",\"creado\":\"<instante ISO>\",\"vistaPrevia\"?,\"medio\"?,…}]}" "$@"
  [ -t 0 ] && { echo "Falta el JSON de la tanda por stdin (heredoc): {\"piezas\":[…]}" >&2; exit 1; }
  cuerpo_tanda="$(cat)"
  jq -e '(.piezas | type == "array" and length > 0)' >/dev/null 2>&1 <<<"$cuerpo_tanda" || {
    echo "La tanda va como {\"piezas\":[…]} con al menos una pieza (JSON por stdin)." >&2
    exit 1
  }
  printf '%s' "$cuerpo_tanda" | escribir POST "/api/fuentes/$(uri "$1")/anuncios"
  ;;
# Saca del stock un anuncio que subió una sesión (el de Meta lo vuelve a traer su refresco).
sacar-anuncio)
  exige 2 "sacar-anuncio <slug> <id>" "$@"
  echo "{}" | escribir DELETE "/api/fuentes/$(uri "$1")/anuncios/$(uri "$2")"
  ;;
# Cambia campos de una pieza del stock que subió una sesión, con sus usos como estaban: nombre,
# texto, tipo, estado, motor, etiquetas, detalle, de y parte, y sus archivos `vistaPrevia` y `medio`
# (rutas ya subidas con `adjuntar … fuente=<slug>`). Cada campo que llega reemplaza entero al que la
# pieza tenía: `detalle` y `etiquetas` sustituyen al objeto y a la lista completos, así que sumar una
# etiqueta o una clave del detalle es mandar la lista o el objeto entero, leído antes con
# `buscar-stock … --json` y fundido con jq. Un campo en null saca la clave, y `de` y `parte` se ponen
# o se sacan juntos. Una imagen sin `medio` guarda su original en `vistaPrevia`: su miniatura nueva
# va con el original como `medio` en el mismo parche (400 originalSinMedio sin él). El JSON entra
# por stdin o como tercer argumento. Se usa cuando Fran dictamina un estado, se corrige un texto, se
# suma el detalle o se cambia una miniatura.
#
#   bitacora-api editar-anuncio videos-de-devie devie-saludo '{"estado":"aprobado"}'
#   bitacora-api editar-anuncio videos-de-devie gesto-baile <<'JSON'
#   {"estado":"con-recorte","detalle":{"entra":1.2,"sale":3.8},"etiquetas":["habla"],"motor":null}
#   JSON
#   # sumar la etiqueta «mudo» a las que la pieza ya lleva:
#   bitacora-api -p cliencer buscar-stock videos-de-devie gesto-baile --json |
#     jq -c '.[] | select(.id == "gesto-baile") | {etiquetas: ((.etiquetas // []) + ["mudo"] | unique)}' |
#     bitacora-api -p cliencer editar-anuncio videos-de-devie gesto-baile
#   # la miniatura de una imagen cargada sin medio: el original pasa a medio en el mismo parche
#   ruta="$(bitacora-api -p cliencer adjuntar mini.jpg fuente=videos-de-devie nombre=02-lluvia-k1-mini.jpg | jq -r .ruta)"
#   bitacora-api -p cliencer buscar-stock videos-de-devie 02-lluvia-k1 --json |
#     jq -c --arg mini "$ruta" '.[] | select(.id == "02-lluvia-k1") | {vistaPrevia: $mini, medio: .vistaPrevia}' |
#     bitacora-api -p cliencer editar-anuncio videos-de-devie 02-lluvia-k1
editar-anuncio)
  exige 2 "editar-anuncio <slug> <id> '{\"estado\":\"aprobado\"}'   (o el JSON por stdin)" "$@"
  if [ "$#" -ge 3 ]; then campos_anuncio="$3"; else campos_anuncio="$(cat)"; fi
  printf '%s' "$campos_anuncio" | escribir PATCH "/api/fuentes/$(uri "$1")/anuncios/$(uri "$2")"
  ;;
# Cambia campos de varias piezas del stock en un pedido y una sola escritura de la biblioteca,
# con la regla de `editar-anuncio` para cada una. Se usa cuando una carga o una corrección toca
# varias piezas: un parche por pieza reescribe la biblioteca entera cada vez. Todo se cobra antes de
# escribir: una pieza que falta (404) o de Meta (400) frena la tanda y el error nombra sus ids. Cada
# campo reemplaza entero al de la pieza (`detalle` y `etiquetas` incluidos): para sumar a lo que ya
# tienen, se lee la pieza con `buscar-stock … --json` y se manda el resultado fundido.
#
#   bitacora-api editar-anuncios videos-de-devie <<'JSON'
#   {"piezas":[{"id":"gesto-baile","detalle":{"entra":1.2,"sale":3.8},"etiquetas":["mudo","baile"]},
#              {"id":"gesto-saludo","estado":"aprobado"}]}
#   JSON
#   # armar la tanda sumando «mudo» a las etiquetas de cada gesto:
#   bitacora-api -p cliencer buscar-stock videos-de-devie gesto --json |
#     jq -c '{piezas: map({id, etiquetas: ((.etiquetas // []) + ["mudo"] | unique)})}' |
#     bitacora-api -p cliencer editar-anuncios videos-de-devie
editar-anuncios)
  exige 1 "editar-anuncios <slug>   < {\"piezas\":[{\"id\":\"…\",\"estado\":\"aprobado\",…}]}" "$@"
  escribir PATCH "/api/fuentes/$(uri "$1")/anuncios"
  ;;
# Mueve piezas del stock a otra biblioteca del mismo proyecto, con sus archivos y sin copiar bytes:
# cada pieza pasa a la biblioteca de destino con su id, sus datos y sus usos, y sus archivos siguen
# siendo los mismos objetos del almacén. Se usa cuando una pieza quedó en la biblioteca que no es
# (el personaje equivocado, la línea de otro año). Un id que el destino tiene con otra pieza, una
# pieza de Meta o un archivo que otra pieza de la biblioteca sigue usando frenan el pedido entero,
# con los ids nombrados y sin mover nada. El mismo pedido repetido después de un corte termina el
# trabajo. Contesta `movidas`, `yaMovidas` (los ids que un pedido anterior ya movió), `huerfanas`
# (los ids cuyo `de` quedó en la otra biblioteca) y las dos bibliotecas con su cuenta.
#
#   bitacora-api -p cliencer mover-anuncios videos-de-devie videos-de-moli gesto-baile gesto-saludo
mover-anuncios)
  exige 3 "mover-anuncios <origen> <destino> <id>…   (las piezas pasan a la biblioteca destino del mismo proyecto)" "$@"
  origen_mover="$1"
  destino_mover="$2"
  shift 2
  jq -cn --arg destino "$destino_mover" '{destino: $destino, ids: $ARGS.positional}' --args "$@" |
    escribir POST "/api/fuentes/$(uri "$origen_mover")/anuncios/mover"
  ;;
# Busca en una biblioteca del stock, del lado del cliente sobre lo que trae `anuncios`: los
# términos se suman con AND, por subcadena y sin acentos ni mayúsculas, contra id, nombre, tipo,
# estado, de, texto, motor, etiquetas y los valores del detalle —todos sus escalares, sin las
# claves— (`corr` encuentra «Corriendo»). Los filtros piden el valor
# entero. Sin términos ni filtros cuenta las piezas por tipo. Cada pieza sale en un renglón con el
# ícono de su estado, su tipo, su duración, su id y la primera línea de su texto; debajo, la
# ruta de su medio (o de su vista previa) para `bitacora-api bajar` y el resto del texto con ⚠.
# Con --json, el arreglo de las piezas que pasan, enteras, para jq.
#
#   bitacora-api -p cliencer buscar-stock videos-de-devie corr aprobado
#   bitacora-api -p cliencer buscar-stock videos-de-devie --tipo voz --estado aprobado
#   bitacora-api -p cliencer buscar-stock videos-de-devie baile --json | jq '.[].detalle'
buscar-stock)
  exige 1 "buscar-stock <biblioteca> [término…] [--tipo <t>] [--estado <e>] [--formato <f>] [--de <id>] [--json]" "$@"
  biblioteca_stock="$1"
  shift
  terminos_stock=()
  tipo_stock=""
  estado_stock=""
  formato_stock=""
  de_stock=""
  como_json_stock=0
  while [ $# -gt 0 ]; do
    case "$1" in
    --tipo) tipo_stock="${2:?Falta el valor de --tipo}" && shift 2 ;;
    --estado) estado_stock="${2:?Falta el valor de --estado}" && shift 2 ;;
    --formato) formato_stock="${2:?Falta el valor de --formato}" && shift 2 ;;
    --de) de_stock="${2:?Falta el id de --de}" && shift 2 ;;
    --json) como_json_stock=1 && shift ;;
    --*) echo "«$1» no es una bandera de buscar-stock: --tipo · --estado · --formato · --de · --json" >&2 && exit 1 ;;
    *) terminos_stock+=("$1") && shift ;;
    esac
  done
  datos_stock="$(leer "/api/fuentes/$(uri "$biblioteca_stock")/anuncios")" || exit 1
  jq -r --argjson json "$como_json_stock" --arg tipo "$tipo_stock" --arg estado "$estado_stock" \
    --arg formato "$formato_stock" --arg de "$de_stock" --arg biblioteca "$biblioteca_stock" '
    def norm: ascii_downcase
      | gsub("[áàäâÁÀÄÂ]"; "a") | gsub("[éèëêÉÈËÊ]"; "e") | gsub("[íìïîÍÌÏÎ]"; "i")
      | gsub("[óòöôÓÒÖÔ]"; "o") | gsub("[úùüûÚÙÜÛ]"; "u") | gsub("[ñÑ]"; "n")
      | gsub("[̀-ͯ]"; "");
    def pajar: [.id, .nombre, .tipo, .estado, .de, .texto, .motor, (.etiquetas // [])[],
        ((.detalle // {}) | [.. | scalars | select(type != "null")] | map(tostring))[]]
      | map(select(. != null)) | join(" ") | norm;
    def icono: {"aprobado":"✅","con-recorte":"✂️","apoyo":"🩹","alternativa":"🅰️","variante":"≈","descartado":"⛔",
      "prueba":"🧪","sin-video":"🖼","referencia":"📎","archivo":"🗂",
      "validada":"✅","no-pasa":"⛔","solo-en-el-corte":"🎞 ","por-revisar":"🔍","por-validar":"🟡"}[. // ""] // "·";
    ($ARGS.positional | map(norm)) as $terminos
    | .sincronizadoAt as $copia
    | .anuncios as $todas
    | ($terminos == [] and $tipo == "" and $estado == "" and $formato == "" and $de == "") as $sin_busqueda
    | [$todas[]
        | select(($tipo == "" or .tipo == $tipo) and ($estado == "" or .estado == $estado)
            and ($formato == "" or .formato == $formato) and ($de == "" or .de == $de))
        | select(pajar as $paja | $terminos | all(. as $t | $paja | contains($t)))] as $pasan
    | if $json == 1 then $pasan
      elif $sin_busqueda then
        "\($todas | length) piezas en \($biblioteca) (copia del \($copia // "?")). Pasá términos o filtros de búsqueda.",
        ($todas | group_by(.tipo // "sin tipo") | map({t: (.[0].tipo // "sin tipo"), n: length})
          | sort_by([-.n, .t])[] | "  \(.t): \(.n)")
      elif ($pasan | length) == 0 then "Sin resultados. Probá un término más corto o sin tilde."
      else
        ($pasan[]
          | ((.texto // .nombre // "") | split("\n")) as $lineas
          | ($lineas[1:] | map(select(length > 0)) | join(" ")) as $resto
          | "\(.estado | icono) [\(.tipo // "sin tipo")\(if .duracion then " · \(.duracion)s" else "" end)] \(.id) — \($lineas[0] // "")",
            ((.medio // .vistaPrevia) | select(. != null) | "     \(.)"),
            (if $resto != "" then "     ⚠ \($resto)" else empty end)),
        "\n\($pasan | length) resultado(s)."
      end' --args -- ${terminos_stock[@]+"${terminos_stock[@]}"} <<<"$datos_stock"
  ;;
# Refresca las vivas: baja el original por su procedencia, compara la huella y estampa el
# espejo. Sin slug recorre las que esperan refresco (`por-sincronizar`); con slug, esa
# fuente aunque esté al día. Lo corre /thinking en su paso cero.
#
# Sheets y Docs se bajan por el export público del documento con su `ref`, sin credencial:
# la única condición es que esté compartido por enlace, y cuando Google contesta una página
# en lugar del archivo el renglón lo dice con qué pedir. La huella decide: igual a la del
# espejo, la copia está al día y se re-estampa la fecha; distinta, sube la copia con el
# nombre del espejo anterior y la fecha de la fuente pasa a la de hoy. Las demás
# procedencias las refresca la skill del perfil que tiene el acceso —/slack, /jira,
# /figma— y el renglón la nombra; una fechada se refresca cuando su autor manda otra. La
# fuente `bitacora` —un análisis del dueño llevado a Fuentes— se vuelve a llevar, y toma la
# huella del análisis de hoy.
#
#   bitacora-api refrescar                     # las vivas que esperan refresco
#   bitacora-api refrescar attribute-register  # esa, aunque esté al día
refrescar)
  if [ -n "${1:-}" ]; then
    lista_refresco="$(leer "/api/fuentes/$(uri "$1")" | jq -c '[.]')"
  else
    lista_refresco="$(leer "/api/fuentes?vigencia=viva" | jq -c '[.[] | select(.esperaRefresco)]')"
  fi
  al_dia=0
  cambiaron=0
  sin_acceso=0
  sin_acceso_lista=""
  por_su_skill=0
  hoy_refresco="$(date +%F)"
  carpeta_refresco="$(mktemp -d)"
  while IFS= read -r ficha_refresco; do
    slug_refresco="$(jq -r '.slug' <<<"$ficha_refresco")"
    procedencia_refresco="$(jq -r '.procedencia' <<<"$ficha_refresco")"
    ref_refresco="$(jq -r '.ref // ""' <<<"$ficha_refresco")"
    url_refresco="$(jq -r '.url // ""' <<<"$ficha_refresco")"
    hash_previo="$(jq -r '.espejo.hash // ""' <<<"$ficha_refresco")"
    adjunto_previo="$(jq -r '.espejo.adjunto // ""' <<<"$ficha_refresco")"
    # El handle sale de la ficha, o de la dirección cuando la ficha no lo trae.
    [ -z "$ref_refresco" ] && ref_refresco="$(sed -n 's|.*/d/\([^/?#]*\).*|\1|p' <<<"$url_refresco")"
    case "$procedencia_refresco" in
    google-sheets)
      export_refresco="https://docs.google.com/spreadsheets/d/$ref_refresco/export?format=xlsx"
      nombre_refresco="_source.xlsx"
      ;;
    google-docs)
      export_refresco="https://docs.google.com/document/d/$ref_refresco/export?format=txt"
      nombre_refresco="$slug_refresco.txt"
      ;;
    meta)
      # La copia es el stock de la cuenta: se toma con la credencial del proyecto donde está
      # parada la sesión, y donde falta, el renglón dice desde dónde se toma.
      if causa_meta="$(tomar_stock "$slug_refresco" 2>&1 >/dev/null)"; then
        cambiaron=$((cambiaron + 1))
        echo "  ↻  $slug_refresco: stock de anuncios nuevo, con las cifras de hoy"
      elif grep -q META_SYSTEM_USER_TOKEN <<<"$causa_meta"; then
        por_su_skill=$((por_su_skill + 1))
        echo "  →  $slug_refresco (meta): la refresca \`bitacora-api anuncios-meta $slug_refresco\` parado en el repo con la credencial de Meta (META_SYSTEM_USER_TOKEN)"
      else
        sin_acceso=$((sin_acceso + 1))
        sin_acceso_lista="$sin_acceso_lista $slug_refresco"
        echo "  ✗  $slug_refresco (meta): $(tail -1 <<<"$causa_meta")"
      fi
      continue
      ;;
    bitacora)
      # La copia es el análisis mismo: volver a llevarlo estampa la huella de hoy, sin bajar nada.
      if echo '{}' | escribir POST "/api/items/analisis/$(uri "$ref_refresco")/fuente" >/dev/null; then
        cambiaron=$((cambiaron + 1))
        echo "  ↻  $slug_refresco: el análisis cambió — la fuente lo sigue con su huella de hoy"
      fi
      continue
      ;;
    slack)
      por_su_skill=$((por_su_skill + 1))
      echo "  →  $slug_refresco (slack): la refresca /slack —los archivos del canal desde el último refresco— y después \`sincronizada $slug_refresco <archivo>\`"
      continue
      ;;
    jira)
      por_su_skill=$((por_su_skill + 1))
      echo "  →  $slug_refresco (jira): la refresca /jira —los adjuntos del proyecto— y después \`sincronizada $slug_refresco <archivo>\`"
      continue
      ;;
    figma)
      por_su_skill=$((por_su_skill + 1))
      echo "  →  $slug_refresco (figma): la refresca /figma con su cupo mensual y después \`sincronizada $slug_refresco <captura>\`"
      continue
      ;;
    *)
      por_su_skill=$((por_su_skill + 1))
      echo "  →  $slug_refresco ($procedencia_refresco): la refresca la persona: cuando llegue otra versión, se anota como fuente nueva que supera a esta"
      continue
      ;;
    esac
    # La copia nueva lleva el nombre de la anterior, así ocupa su misma ruta.
    [ -n "$adjunto_previo" ] && nombre_refresco="${adjunto_previo##*/}"
    archivo_refresco="$carpeta_refresco/$nombre_refresco"
    respuesta_refresco="$(curl -sSL --max-time 120 -o "$archivo_refresco" -w '%{http_code} %{content_type}' "$export_refresco" 2>/dev/null || echo "000")"
    case "$respuesta_refresco" in
    2*html* | 3* | 4* | 5* | 000*)
      sin_acceso=$((sin_acceso + 1))
      sin_acceso_lista="$sin_acceso_lista $slug_refresco"
      echo "  ✗  $slug_refresco: sin acceso al original ($export_refresco). Pedile a quien es dueño del documento que lo comparta por enlace —«Cualquier persona con el enlace», como lector— y volvé a correr \`refrescar $slug_refresco\`."
      continue
      ;;
    esac
    hash_nuevo="$(shasum -a 1 "$archivo_refresco" | cut -d" " -f1)"
    if [ "$hash_nuevo" = "$hash_previo" ] && [ -n "$adjunto_previo" ]; then
      if jq -cn --arg r "$adjunto_previo" --arg h "$hash_nuevo" '{ruta:$r, hash:$h}' |
        escribir POST "/api/fuentes/$(uri "$slug_refresco")/espejo" >/dev/null; then
        al_dia=$((al_dia + 1))
        echo "  ✓  $slug_refresco: al día — la copia coincide con el original"
      fi
    else
      if ruta_refresco="$(subir "$archivo_refresco" "fuente=$slug_refresco" | jq -r '.ruta')" &&
        jq -cn --arg r "$ruta_refresco" --arg h "$hash_nuevo" --arg f "$hoy_refresco" '{ruta:$r, hash:$h, fecha:$f}' |
        escribir POST "/api/fuentes/$(uri "$slug_refresco")/espejo" >/dev/null; then
        cambiaron=$((cambiaron + 1))
        echo "  ↻  $slug_refresco: cambió — espejo nuevo en $ruta_refresco, fecha $hoy_refresco"
      fi
    fi
  done < <(jq -c '.[]' <<<"$lista_refresco")
  rm -rf "$carpeta_refresco"
  echo "Fuentes: $al_dia al día · $cambiaron cambiaron · $sin_acceso sin acceso${sin_acceso_lista:+ (${sin_acceso_lista# })} · $por_su_skill por su skill o su autor"
  ;;
# Lleva un análisis del dueño a Fuentes, con la voz `dueno`: la fuente viva que nombra el
# análisis, lo abre en su página y espera refresco cuando el análisis se reescribe. Es del
# dueño (403 `vozDelDueno`), y una sesión la registra con el OK explícito de Fran. Sus tags,
# sin --tags, son los que ya tenía o las áreas del análisis. Volver a llevarlo la pone al día.
#
#   bitacora-api llevar-a-fuentes 6ae9ae0f22d6957d49dd2773 --tags estrategia,oferta
llevar-a-fuentes)
  exige 1 "llevar-a-fuentes <id del análisis> [--tags a,b]" "$@"
  analisis_fuente="$1"
  shift
  tags_fuente=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --tags) tags_fuente="${2:-}" && shift 2 ;;
    *) echo "No conozco «$1». Uso: bitacora-api llevar-a-fuentes <id del análisis> [--tags a,b]" >&2 && exit 1 ;;
    esac
  done
  vaciar_cola
  jq -cn --arg t "$tags_fuente" 'if $t == "" then {} else {tags: ($t | split(",") | map(select(. != "")))} end' |
    escribir POST "/api/items/analisis/$(uri "$analisis_fuente")/fuente"
  ;;
anotar-pieza)
  vaciar_cola
  escribir POST "/api/stack"
  ;;
editar-pieza)
  exige 1 "editar-pieza <slug>   < {\"responsabilidad\":\"…\"}" "$@"
  vaciar_cola
  escribir PATCH "/api/stack/$(uri "$1")"
  ;;
# traducir  ← un documento {"linea|seccion|flujo":"…","slug":"…","idioma":"en","cuerpo":"…","hash":"…"}
#           ← o una ficha  {"tipo":"hilo|area|seccion|flujo|pieza|termino|entrada|punto",
#                          "llave":"…","idioma":"en","campos":{…},"huella":"…"}
traducir)
  vaciar_cola
  escribir PUT "/api/traducir"
  ;;
# abrir-area  ← {"nombre":"…"}   ·  nace vacía; la persona le abre sub-áreas en la web
abrir-area)
  vaciar_cola
  escribir POST "/api/areas"
  ;;
# El renombre toca un registro y ninguna sub-área: el slug es la dirección, el nombre lo que se lee.
editar-area)
  exige 1 "editar-area <slug>   < {\"nombre\":\"…\"} · {\"orden\":2}" "$@"
  vaciar_cola
  escribir PATCH "/api/areas/$(uri "$1")"
  ;;
seccion)
  vaciar_cola
  escribir POST "/api/secciones"
  ;;
# La foto nueva de la definición de un área, y la corrección de la vigente.
#
# `escribir-estado` toma una foto: el cuerpo con el mundo del área —# Qué es · la sexta
# cuando el área la lleva · # El mapa—, el `hito` que la produjo (el objetivo logrado que
# cambió ese mundo, una fuente que lo redefinió), el `plan` cuya firma fue el
# hito cuando lo hubo, el `objetivo` logrado que la motivó cuando lo hubo —los dos juntos
# valen; un id ajeno es 400 `planDesconocido` u `objetivoDesconocido`—, los `diagramas`
# compilados con `bitacora-diagramas` —el bloque que viaja sin el suyo lo compila la puerta—,
# y `sinRefrescar` con cada fuente viva del área que hoy no se puede traer al día y su porqué
# en una línea.
# El servidor pide antes las vivas del área al día (400 `fuentesSinRefrescar`, que dice cómo
# se trae cada una; `sinRefrescarDeMas` si se declara una que no espera) y cobra el contrato
# —cada sección en su techo y la foto entera en la suma (400 `seccionLarga` y `estadoLargo`,
# que la listan sección por sección), «Qué es» sin código, «El mapa» con su dibujo— y
# sella las fuentes del área; la foto anterior queda como historia. La foto se escribe entera
# sobre la vigente, que se lee antes con `estado <area>`. El orden de los planes va al mapa
# de su objetivo (`corregir objetivos <id>`): en el proyecto que cerró la
# adaptación `caminos`, la foto que trae «En vuelo», «Lo que sigue» o «Lo que espera de
# otros» contesta 400 `caminoEnElArea`. Mientras `caminos` está pendiente, la foto escrita
# con la forma de antes se toma y se corrige con ella: con planes o gestiones abiertas en el
# área, «Lo que sigue» con su dibujo de etapas y cada plan o gestión abierta por su enlace en
# un ítem de checklist, `- [ ] [Título](enlace) — avanza cuando …` (400 `planesSinNombrar`, que los
# lista listos para pegar). Mientras `definicion` está pendiente, la foto que trae «Dónde
# estamos» y ninguna «Qué es» paga esa entrada; con `definicion` cerrada, toda foto abre con
# «Qué es» —la que trae «Dónde estamos» es 400 `entradaDeAntes`— y «Qué cambió» se cobra solo
# en la que la trae.
# `editar-estado` corrige la vigente sin abrir versión: una frase, un diagrama recompilado,
# el hito, su plan u objetivo (`null` los saca), o la capa traducida con la huella del
# original.
#   bitacora-api escribir-estado <area> < estado.json
#   bitacora-api editar-estado <area> <<< '{"hito":"…"}'
escribir-estado)
  exige 1 "escribir-estado <area>   < {\"cuerpo\":{\"es\":\"# Qué es\\n…\"},\"hito\":\"…\",\"plan\":\"<id>\",\"objetivo\":\"<id>\",\"diagramas\":[…],\"sinRefrescar\":[{\"fuente\":\"<slug>\",\"porque\":\"…\"}]}" "$@"
  vaciar_cola
  escribir PUT "/api/areas/$(uri "$1")/estado"
  ;;
editar-estado)
  exige 1 "editar-estado <area>   < {\"cuerpo\":…} · {\"hito\":\"…\"} · {\"objetivo\":\"<id>\"} · {\"traduccion\":{\"idioma\":\"en\",\"cuerpo\":\"…\",\"hash\":\"…\"}}" "$@"
  vaciar_cola
  escribir PATCH "/api/areas/$(uri "$1")/estado"
  ;;
# Las instrucciones del ciclo se escriben ENTERAS y en markdown crudo por stdin: es un
# documento y se reemplaza. La primera vez crea la sección reservada `instrucciones`.
#   bitacora-api escribir-instrucciones < instrucciones.md
# Con `--json` el stdin es el JSON de la puerta ({"cuerpo":{"es":"…","en":"…"},"queEs":"…"}),
# para el proyecto que las escribe en dos idiomas.
escribir-instrucciones)
  vaciar_cola
  if [ "${1:-}" = "--json" ]; then
    escribir PUT "/api/instrucciones"
  else
    cuerpo_md="$(cat)"
    if [ -z "$(printf '%s' "$cuerpo_md" | tr -d '[:space:]')" ]; then
      echo "escribir-instrucciones lee el markdown entero por stdin:  bitacora-api escribir-instrucciones < instrucciones.md" >&2
      echo "  Secciones que las skills esperan: Dónde se para cada sesión · La rama y la PR · Antes de commitear · La review · La facturación · Las fuentes · Los registros" >&2
      exit 1
    fi
    printf '%s' "$cuerpo_md" | jq -Rs '{cuerpo: .}' | escribir PUT "/api/instrucciones"
  fi
  ;;
escribir-dominio)
  vaciar_cola
  if [ "${1:-}" = "--json" ]; then
    escribir PUT "/api/dominio"
  else
    cuerpo_md="$(cat)"
    if [ -z "$(printf '%s' "$cuerpo_md" | tr -d '[:space:]')" ]; then
      echo "escribir-dominio lee el markdown entero por stdin:  bitacora-api escribir-dominio < dominio.md" >&2
      echo "  Va el NEGOCIO del cliente, con su vocabulario: a qué se dedica · Qué vende · A quién · Cómo llega a sus clientes · Qué lo distingue" >&2
      exit 1
    fi
    printf '%s' "$cuerpo_md" | jq -Rs '{cuerpo: .}' | escribir PUT "/api/dominio"
  fi
  ;;
editar-seccion)
  exige 1 "editar-seccion <slug>   < JSON" "$@"
  vaciar_cola
  escribir PATCH "/api/secciones/$(uri "$1")"
  ;;
definir)
  # definir  ← {"termino":"…","definicion":"…"} o una lista de esos
  vaciar_cola
  escribir PUT "/api/glosario"
  ;;
anotar-acceso)
  # anotar-acceso  ← {"nombre":"…","url":"https://…","nota":"staging","usuario":"…","clave":"…"}
  #                  o una lista de esos. `usuario`/`clave` son con qué se entra al lugar.
  vaciar_cola
  escribir PUT "/api/enlaces"
  ;;
review)
  # review  ← {"titulo":"<título del PR>","pr":"…","cuerpo":"…"}
  # review <archivo.md> --pr <owner/repo#n> [--titulo "…"] [--publicar [--contrasena <…>]] [--escrito-en <idioma>]
  #        [--traduccion <archivo.<idioma>.md>] [--hallazgos <hallazgos.json>] [--commit <sha>]
  #
  # La segunda forma sube el documento que /review deja en disco tal cual: el markdown
  # viaja entero sin escaparlo a mano dentro de un JSON, y el título sale de su primer
  # «# Review — PR #n: <título>». Con --publicar queda afuera en el mismo acto y la
  # respuesta trae `publica.enlace`, `publica.contrasena` y `publica.paraMandar` —el enlace
  # y su contraseña juntos, lo que se le manda al autor—; --contrasena pone la que se quiera. Con
  # --traduccion sube también la otra capa, sellada contra el original en el mismo acto: el
  # idioma sale del nombre del archivo (`<doc>.en.md`). Con --hallazgos viaja lo que la
  # review encontró como dato: cada resultado del plan de acción con su tipo, su número y su
  # suerte —el FIX además con su clase, su rule, su archivo y su peldaño—, y la puerta pide la
  # suerte de cada FIX y cada ASK del documento. Los dibujos viajan solos: en la máquina con `d2`,
  # cada bloque d2 del documento y de su traducción se compila acá con el trazo de la casa
  # (diagramas.mjs, al lado de este archivo), que avisa el error de d2 antes de subir; en la
  # máquina sin `d2`, el documento sube con sus bloques y la puerta los compila con el mismo
  # trazo, y su 400 `diagramaNoCompila` nombra el bloque que no compila. Con --commit queda en
  # la ficha del documento el commit que revisó la última vuelta: la ronda siguiente revisa
  # desde él.
  vaciar_cola
  if [ "$#" -ge 1 ] && [ -f "$1" ]; then
    archivo="$1"
    shift
    pr="" titulo="" publicar=false escrito="" traduccion="" hallazgos="" contrasena="" commit=""
    while [ "$#" -gt 0 ]; do
      case "$1" in
      --pr) pr="${2:-}" && shift 2 ;;
      --titulo) titulo="${2:-}" && shift 2 ;;
      --escrito-en) escrito="${2:-}" && shift 2 ;;
      --publicar) publicar=true && shift ;;
      --contrasena) contrasena="${2:-}" && shift 2 ;;
      --traduccion) traduccion="${2:-}" && shift 2 ;;
      --hallazgos) hallazgos="${2:-}" && shift 2 ;;
      --commit) commit="${2:-}" && shift 2 ;;
      *)
        echo "No conozco «$1». Uso: bitacora-api review <archivo.md> --pr <owner/repo#n> [--titulo «…»] [--publicar [--contrasena <…>]] [--escrito-en <idioma>] [--traduccion <archivo.<idioma>.md>] [--hallazgos <hallazgos.json>] [--commit <sha>]" >&2
        exit 1
        ;;
      esac
    done
    [ -z "$traduccion" ] || [ -f "$traduccion" ] || { echo "No encuentro la traducción «${traduccion}»." >&2; exit 1; }
    [ -z "$hallazgos" ] || [ -f "$hallazgos" ] || { echo "No encuentro los hallazgos «${hallazgos}»." >&2; exit 1; }
    idioma_trad=""
    if [ -n "$traduccion" ]; then
      idioma_trad="$(printf '%s' "$traduccion" | sed -nE 's/.*\.([a-z]{2})\.md$/\1/p')"
      [ -n "$idioma_trad" ] || { echo "La traducción se llama <doc>.<idioma>.md —«${traduccion}» no dice su idioma—." >&2; exit 1; }
    fi
    [ -n "$pr" ] || {
      echo "Falta --pr <owner/repo#n>: es con lo que la review se vuelve a encontrar y lo que abre la PR desde la página." >&2
      exit 1
    }
    [ -n "$titulo" ] || titulo="$(grep -m1 '^# ' "$archivo" | sed -E 's/^#[[:space:]]+//; s/^(Review|Revisión)[^:]*:[[:space:]]*//')"
    [ -n "$titulo" ] || {
      echo "El archivo no abre con «# Review — PR #n: <título>»: pasá el título de la PR con --titulo." >&2
      exit 1
    }
    titulo_trad=""
    [ -z "$traduccion" ] || titulo_trad="$(grep -m1 '^# ' "$traduccion" | sed -E 's/^#[[:space:]]+//; s/^(Review|Revisión)[^:]*:[[:space:]]*//')"
    # Los dibujos de la review, compilados con el trazo de la casa cuando la máquina tiene `d2`:
    # el compilador vive al lado de este archivo en el plugin instalado, así que se lo busca
    # siguiendo el shim. Sin `d2`, `diagramas` viaja vacío y la puerta dibuja cada bloque.
    dibujos="$(mktemp)"
    printf '[]' >"$dibujos"
    if grep -q '```d2' "$archivo" ${traduccion:+"$traduccion"}; then
      if ! command -v d2 >/dev/null 2>&1; then
        echo "Sin d2 en esta máquina: la puerta dibuja los bloques d2 de la review." >&2
      else
        real_sh="${BASH_SOURCE[0]}"
        while [ -L "$real_sh" ]; do
          enlace="$(readlink "$real_sh")"
          case "$enlace" in /*) real_sh="$enlace" ;; *) real_sh="$(dirname "$real_sh")/$enlace" ;; esac
        done
        compilador="$(cd "$(dirname "$real_sh")" && pwd)/diagramas.mjs"
        [ -f "$compilador" ] || { echo "La review trae dibujos d2 y este plugin no trae su compilador (${compilador})." >&2; rm -f "$dibujos"; exit 1; }
        node "$compilador" --idioma "${escrito:-es}" <"$archivo" >"$dibujos.orig" || { rm -f "$dibujos" "$dibujos.orig"; exit 1; }
        printf '[]' >"$dibujos.trad"
        if [ -n "$traduccion" ]; then
          node "$compilador" --idioma "$idioma_trad" <"$traduccion" >"$dibujos.trad" || { rm -f "$dibujos" "$dibujos.orig" "$dibujos.trad"; exit 1; }
        fi
        jq -s '.[0] + .[1]' "$dibujos.orig" "$dibujos.trad" >"$dibujos"
        rm -f "$dibujos.orig" "$dibujos.trad"
      fi
    fi
    cuerpo="$(jq -n --rawfile c "$archivo" --arg t "$titulo" --arg p "$pr" --argjson pub "$publicar" --arg e "$escrito" \
      --arg ti "$idioma_trad" --arg tt "$titulo_trad" --arg w "$contrasena" --arg k "$commit" \
      --rawfile tc "${traduccion:-/dev/null}" --slurpfile h "${hallazgos:-/dev/null}" --slurpfile d "$dibujos" \
      '{titulo:$t, pr:$p, cuerpo:$c} + (if $pub then {publicar:true} else {} end) + (if $e == "" then {} else {escritoEn:$e} end)
       + (if $w == "" then {} else {contrasena:$w} end)
       + (if $k == "" then {} else {commit:$k} end)
       + (if $ti == "" then {} else {traduccion: ({idioma:$ti, cuerpo:$tc} + (if $tt == "" then {} else {titulo:$tt} end))} end)
       + (if ($h | length) == 0 then {} else {hallazgos: $h[0]} end)
       + (if ($d[0] | length) == 0 then {} else {diagramas: $d[0]} end)')" || { rm -f "$dibujos"; exit 1; }
    rm -f "$dibujos"
    printf '%s' "$cuerpo" | escribir POST "/api/reviews"
  else
    escribir POST "/api/reviews"
  fi
  ;;
rato)
  # rato  ← {"tarea":"…","tareaEn":"…","reloj":"1:30","epica":"<nombre de la épica>",
  #          "jira":{"clave":"…","url":"…"},"plan":"<id del plan>","pr":"https://…/pull/12"}
  # `tarea` y `reloj` son el piso. `tareaEn` es la fila en inglés, la que se carga;
  # `epica` el nombre bajo el que el panel lo agrupa —un nombre nuevo es una épica nueva—,
  # y el rato que nombra su `plan` toma la de su ficha; `plan` y `pr` dicen de dónde
  # salió: el banco los enlaza. Las instrucciones del tenant dicen cuáles de estos van
  # siempre y con qué reloj.
  vaciar_cola
  escribir POST "/api/trabajo"
  ;;
mover-rato)
  exige 1 "mover-rato <id>   < {\"estado\":\"…\"}" "$@"
  vaciar_cola
  escribir PATCH "/api/trabajo/$(uri "$1")"
  ;;
mudar-documento)
  exige 3 "mudar-documento <linea|seccion|flujo> <contenedor> <slug>   < {\"lineaSlug\":\"otra\"}" "$@"
  vaciar_cola
  escribir PATCH "/api/documentos?$1=$(uri "$2")&slug=$(uri "$3")"
  ;;
adjuntar)
  exige 2 "adjuntar <archivo> linea=<slug> [queEs=\"…\"] [reemplazar=1]   (sube directo al almacén: pide la dirección, sube y confirma)" "$@"
  subir "$@"
  ;;
borrar)
  exige 1 "borrar <ruta-de-la-api>   (el servidor se niega si todavía cuelga algo)" "$@"
  curl -fsS --max-time 20 -X DELETE -H "Authorization: Bearer $TOKEN" "$BASE$1"
  ;;
# Abrir la sub-área que falta: el lugar que ninguna de las que hay aloja. Lo hace la sesión
# que lo descubre escribiendo, y lo dice en su reporte; en la web el mismo gesto vive en la
# página del área.
abrir-subarea | abrir-hilo | abrir-linea)
  vaciar_cola
  escribir POST "/api/lineas"
  ;;
guardar-documento)
  vaciar_cola
  escribir PUT "/api/documentos"
  ;;
pendientes) vaciar_cola ;;
*)
  cat >&2 <<'USO'
Uso: bitacora-api [-p <proyecto>] <comando>
  El proyecto se deduce de dónde estás parado, bajo ~/ProyectosDev-Local y bajo cada
  `raiz=<path>` de config.local (<raíz>/<proyecto> → <proyecto>, y
  `alias.<carpeta>=<tenant>` traduce la que no se llama como su tenant, y la copia
  numerada —acme-2, acme3— resuelve sola a acme); -p lo fija a mano.
  Lo marcado (dueño) contesta 403 con la llave de un colaborador.
  bitacora-api proyecto                      (dice cuál resolvió)
  bitacora-api alias [<carpeta> <tenant>]    (las raíces, los alias y los tenants con llave, sin mostrar ninguna llave; con dos argumentos agrega uno)
  bitacora-api version [<carpeta de la skill>]   (la doctrina que la sesión cargó, la instalada y la última publicada — lo primero de cada invocación)

El sistema del proyecto — la tríada y las instrucciones. Primera lectura al llegar:
  bitacora-api contexto                     (el dominio + el glosario + el stack + los flujos + las fuentes + las instrucciones + las verificaciones que llegaron a su día, de una)
  bitacora-api dominio                      (de qué vive el cliente, con sus palabras, en markdown crudo; 404 si no está escrito)
  bitacora-api instrucciones                (cómo se corre el ciclo del encargo acá, en markdown crudo; 404 si no están cargadas)
        las dos imprimen el texto que su escribir-* vuelve a guardar igual · --json imprime el sobre {cuerpo, escritoEn, actualizado, url}
  bitacora-api responsables                 (quiénes hacen a mano las gestiones existentes, con su tinta: la lista como se escribe)
  bitacora-api escribir-responsables        < lista.json   (la reemplaza entera — dueño; [] la saca)
        [{"slug":"merch","nombre":{"es":"Merch","en":"Merch"},"tinta":"violeta","email":"merch@…"}] · tinta: turquesa · violeta · rosa · ambar · email opcional
  bitacora-api escribir-tests <sí|no>       (si el código se sostiene con tests — dueño; contexto lo lee en proyecto.tests, sí sin declarar)
  bitacora-api bots [<slug>]                (los bots activos del dueño que escriben por el conector, cada ficha como se escribe,
                                             con sus lecciones; con un slug, esa, también la del retirado)
  bitacora-api escribir-bot <slug>          < {"nombre","queHace","escritoEn"?,"lecciones"?}   (da de alta la ficha de un bot o la corrige — dueño;
                                             el slug es con lo que firma: sus piezas salen firmadas bot:<slug>, y `dueno` queda para el dueño;
                                             lecciones es la lista entera, [{"texto","fecha"?,"mensaje"?}], y sin ella queda como estaba)
  bitacora-api alta-bot <slug>              < {"nombre","queHace","escritoEn"?}   (da de alta una ficha nueva:
                                             el slug con ficha contesta 409 botExistente; es la ruta del bot sin ficha, que se da de alta
                                             él mismo por el conector firmando con su slug, y las lecciones quedan en escribir-bot)
  bitacora-api retirar-bot <slug> [--volver]   (retira un bot — dueño: su ficha queda para leer sus firmas, y el bot ya no escribe
                                             ni abre su inbox, 403 botRetirado; sale de bots y de contexto; --volver lo activa)
  bitacora-api mensaje <bot>                < {"texto","pieza"?:{"tipo","id"},"leccion"?}   (Thinking le escribe al bot — dueño;
                                             la pieza es una que firmó ese bot —otra, 400 piezaDeOtroBot—, y la lección entra a su ficha)
  bitacora-api inbox <bot> [<desde>]        (lo que el bot lee al arrancar, sin mover su cursor — dueño: los mensajes, lo que pasó con sus
                                             piezas y con los planes y objetivos que nacieron de ellas, y sus lecciones; desde su cursor,
                                             o desde <desde> (YYYY-MM-DD); el bot lo abre con la herramienta inbox del conector)
  bitacora-api flujos [--area <slug>]       · bitacora-api flujo <slug>
                                            (con --area, los que viven en ella y los que pasan por ahí;
                                             cada flujo trae sus `pantallas`: al-dia, por-renovar, incompleto o sin-pantallas)
  bitacora-api cobertura                    (la bandeja de QA: los flujos cuyas pantallas esperan, por renovar primero)
  bitacora-api stack [flujos]               · bitacora-api pieza <slug|alias>
  bitacora-api glosario                     · bitacora-api termino <palabra>
  bitacora-api accesos                      (las direcciones de afuera, con qué se entra a cada una)
  bitacora-api fuentes [tema] [clase]       (el registro entero —lo que el cliente entregó y las bibliotecas del stock, cada una con su clase—,
                                             en el orden que dice cuál MANDA: la viva del cliente arriba, la del dueño, las otras vivas, las fechadas por fecha, las superadas al pie)
  bitacora-api fuente <slug>                (una entera, con su espejo y de cuándo es)
  bitacora-api por-sincronizar              (las vivas cuya copia quedó vieja, con su handle y su huella)
  bitacora-api refrescar [slug]             (baja las vivas por su procedencia, compara la huella y estampa el espejo;
                                             la que quedó sin acceso la dice con qué pedir — lo corre /thinking al arrancar)
  bitacora-api anuncios-meta <slug>         (toma el stock de anuncios de una fuente meta: cada creativo con su vista previa
                                             y sus usos; parado en el repo con la credencial de Meta)
  bitacora-api stock                        (las bibliotecas del stock del proyecto: clase, cuántos anuncios y portada)
  bitacora-api enlace <pieza> [biblioteca]  (el enlace público y fijo del archivo de cada formato de una pieza del stock,
                                             para publicarla afuera: Metricool lo descarga sin sesión)
  bitacora-api crear-stock                  < {"slug","nombre","clase":"anuncios|assets","tags"?}   (crea una biblioteca del stock)
  bitacora-api anuncios <slug>              (lee ese stock, del más nuevo al más viejo, con el día de su copia)
  bitacora-api sumar-anuncio <slug> [--vista-previa <imagen>] [--medio <video|imagen|audio|pdf>]   < {"id","formato","creado",…}
                                            (suma a una biblioteca del stock un reel, una historia, un video con sus variantes
                                             y pedacitos, una imagen, una voz o el anuncio de un competidor; el mismo id lo reemplaza)
  bitacora-api sacar-anuncio <slug> <id>    (saca uno que subió una sesión)
  bitacora-api editar-anuncio <slug> <id>   < {"estado":"aprobado","detalle":{…},…}   (funde campos de una pieza; null saca la clave)
  bitacora-api editar-anuncios <slug>       < {"piezas":[{"id","estado",…}]}   (la misma fusión en tanda: un pedido, una escritura)
  bitacora-api mover-anuncios <slug> <destino> <id>…   (mueve piezas, con sus archivos, a otra biblioteca del mismo proyecto)
  bitacora-api sumar-anuncios <slug>        < {"piezas":[…]}   (varias piezas de una biblioteca en UNA escritura)
  bitacora-api buscar-stock <biblioteca> [término…] [--tipo t] [--estado e] [--formato f] [--de id] [--json]
                                            (busca en el stock: términos con AND, sin acentos ni mayúsculas)
  bitacora-api lectura <slug>               (la lectura curada: qué dice a la fecha, qué cambió y qué choca, con su copia)
  bitacora-api curar <slug> <huella>        < el markdown de la lectura, sobre la copia de esa huella (lo hace /fuentes)
  bitacora-api llevar-a-fuentes <id> [--tags a,b]   (un análisis del dueño a Fuentes con la voz del dueño, que se lee
                                             después de la viva del cliente; del dueño, y una sesión con el OK de Fran)

El trabajo (en el taller el lugar se llama SUB-ÁREA —antes «hilo»—; la API lo guarda como `lineas`):
  bitacora-api abrir [destino]              (el tablero en tu navegador, sin login: enlace fresco de un solo uso;
                                             con la ruta o el enlace de una pieza, abre esa página)
  bitacora-api tablero                      (las sub-áreas con su área y sus ítems, los objetivos del proyecto en su lista `objetivos` —cada uno con su `dependeDe`, su `destraba` y sus `areas` con su foto cuando los tiene—, las áreas, lo pendiente por escritorio, la tríada contada)
  bitacora-api bandeja                      (sin -p: las consultas en tu mano o en la del cliente —con su `mano` y su `falta`—, los chequeos por mirar,
                                             los planes entregados, en curso y encargados, y un renglón `reportes` con la cifra y el enlace
                                             de cada proyecto que tiene algo por reportar — de TODOS los proyectos)
  bitacora-api encargados · en-curso · entregados   (el ciclo del encargo, por escritorio; cada plan con su sub-área y su área)
  bitacora-api subareas                     (= hilos = lineas: los tres nombres llegan al mismo lugar)
  bitacora-api subarea <slug|alias>         (= hilo = linea)
  bitacora-api adaptacion                   (lo que a este proyecto le falta adaptar cuando el modelo cambió, con sus señales)
  bitacora-api adaptado <clave>             (cierra la adaptación; 400 con lo que falta si el material todavía no está)
  bitacora-api areas                        (los mundos del proyecto, con sus sub-áreas)
  bitacora-api area <slug>                  (un área con las sub-áreas que viven ahí, su `estado` resumido —su definición vigente,
                                             su `entrada` y lo que se firmó y cambió desde que se tomó—, sus `vigentes`, los
                                             análisis vigentes, y sus `objetivos`, los abiertos que la declaran o la cruzan con su `avance`;
                                             `areas <slug>` es lo mismo)
  bitacora-api estado <area> [--version N]  (la definición del área entera: la foto vigente —o una anterior— con su mundo,
                                             su hito, su cadena de anteriores y `desde`: la señal de que toca reescribirla)
  bitacora-api libro <area>                 (el libro del área: lo firme de sus piezas —la decisión tomada, el plan firmado, el bug arreglado,
                                             el análisis escrito— y sus entradas, lo más reciente arriba; `libro objetivo <id>`, el de un objetivo)
  bitacora-api buscar <texto>
  bitacora-api documento <linea|seccion|flujo> <contenedor> <slug>
  bitacora-api secciones · bitacora-api horas (dueño) · bitacora-api adjuntos [linea | --flujo <slug>] · bitacora-api reviews
  bitacora-api publicados                   (lo que está afuera hoy, con el enlace, la contraseña y el idioma de cada uno)
  bitacora-api de-la-subarea <subarea> <tipo>  (= del-hilo: lo que cuelga de una sub-área, de un tipo)
  bitacora-api tipo <tipo> [estado]         (todos los del proyecto, cruzando sub-áreas)
  bitacora-api item <tipo> <id>             (uno entero: su cuerpo y cómo se movió)
  bitacora-api abiertos <tipo> [prioridad]  (los que quedaron sin cerrar; el análisis y la decisión no tienen;
                                             el bug crítico va primero, y `abiertos bugs critico` deja solo esos;
                                             `abiertos planes algun-dia` y `abiertos bugs algun-dia`, lo que espera su momento en todas las áreas)
        tipo = analisis | briefs | ideas | guiones | planes | bugs | gestiones | verificaciones | solicitudes | client-reports | decisiones | simulaciones | consultas | consultas-cliente | chequeos | objetivos
  bitacora-api simulaciones [estado]        (los experimentos del proyecto; `calificando` son los que esperan a la persona)
  bitacora-api chequeos [estado]            (lo que se aprueba MIRANDO; `abierto` espera los ojos de la persona)
  bitacora-api capturar [--reemplazar] <subarea> <archivo...> (sube las capturas y devuelve la ruta de cada una: la nombra el paso de un chequeo, y el texto de un punto la muestra con ![pie](/adjunto/<ruta>);
                                            un nombre ya tomado en la sub-área contesta 409, y --reemplazar sube la misma captura rehecha de una pantalla
                                            que nadie contestó; la pantalla contestada se recaptura con un nombre nuevo, que el parche de `pasos` nombra;
                                            cada archivo sube directo al almacén —pide la dirección, sube y confirma—, y el que pasa
                                            el tope del almacén rebota antes de viajar, con su peso y el tope)
  bitacora-api bajar <ruta> [destino]       (baja un adjunto con la llave del proyecto: la ruta o la url que contestaron adjuntos, capturar o pedido)
  bitacora-api pedidos [--rol qa] [--estado …]  (los pedidos entre sesiones del proyecto, cruzando planes: la bandeja del frente que los toma; sin estado, los vivos)
  bitacora-api pedido <plan-id> <n>         (uno, con su vuelta: la nota, los adjuntos por su dirección, el chequeo)
  bitacora-api pausas                       (las pausas vivas, cruzando planes, cada una con a quién `espera` ahora: fran o creator, y `curaduria` mientras CREATOR la cura) · bitacora-api pausa <plan-id> <n>   (una, entera)
  bitacora-api gastos <plan-id>             (los gastos de un encargo de producción y la cuenta de su presupuesto)
  bitacora-api visto <id>                   (lo que la persona dijo de cada paso del chequeo, con su contexto, su duda y su propuesta, lo que ya dijo antes en pedidos y la fecha del retiro en retirado)
  bitacora-api resolver ideas <id> <n>      < {"resolucion":"…"}  (la firma de la persona sobre la propuesta n de una idea: con todas
                                             firmadas, la idea puede pasar a hecho con su nota — es la puerta del paso 0 creativo)
  bitacora-api campo-del-brief <id> <campo> < {"valor":"…","quien":"<tenant> · <sesión>"}  (contesta o corrige un campo del brief:
                                             el valor en una de sus tres formas, con quién lo dice; lo que decía queda guardado,
                                             y la respuesta trae a quién espera el brief y lo que sigue abierto)
  bitacora-api firmar guiones <id>          < {"veredicto":"…","hooks":["a","perdida"]}  (la firma del guion, del dueño: una llave de
                                             colaborador contesta 403 `firmaDelDueno`; el veredicto con las variantes
                                             de hook que sí se producen; autor y fecha los pone el servidor, y el guion queda hecho y sellado)
  bitacora-api pasos <id>                   < {"pasos":[{"id":"p2","despues":"<ruta>"},{"id":"p3","retirar":true},{"titulo":"…","contexto":"…","despues":"<ruta>","origen":"<ruta>","gesto":"…","pasoDelFlujo":"p4","dispositivo":"celular"}]}
                                            (con id se corrige ese paso con los campos de su forma —el de un chequeo anterior, sin `contexto`, con los que lleva;
                                             sumarle `contexto` o `duda` es 400 pasoDeOtraForma—; sin id nace entero, con la forma del paso de `chequeo <subarea>`)
  bitacora-api aplicar-chequeo <id> [nota]  (la sesión tomó lo aprobado: el chequeo cierra)
  bitacora-api aplicar-chequeo <id> --en-la-sesion "<sus palabras>" [nota]
                                            (la persona dio el OK en la sesión: el chequeo cierra aprobado, con sus palabras en la historia)
  bitacora-api decidido                     (lo que espera a la sesión: las consultas en su mano —las decididas primero, con su veredicto y su tanda;
                                             las que pidieron más contexto; las que decide ella—, los chequeos que la persona ya miró,
                                             y al pie lo que escribieron los bots sin revisar, cada pieza con su `bot`)
  bitacora-api sin-revisar [<bot>]          (lo que escribieron los bots y el dueño no revisó, lo más viejo primero; con el slug, lo de ese bot,
                                             y un slug sin ficha contesta 404 con los válidos)
  bitacora-api revisada <tipo> <id> [--sacar]   (el dueño leyó la pieza que escribió un bot — dueño; sale de sin-revisar; --sacar la devuelve.
                                             La pieza que ningún bot firmó contesta 400 revisadaSinBot, y la escritura firmada por un bot, 403)
  bitacora-api por-traducir [idioma]        (documentos, ítems, fichas y el estado vigente de cada área: lo que falta y lo que quedó viejo,
                                             cada lista con su puerta de vuelta — el estado vuelve por editar-estado con `traduccion`)

Escritura (el cuerpo JSON entra por stdin):
  bitacora-api analisis [<área>]               {"titulo":"…","queEs":"…","cuerpo":{"es":"# …"},"vigente":true,"areas":["<área>"]}
        es del proyecto y nace sin lugar, en su página propia; con <área> en el comando el alta va por la puerta del
        lugar —alias de la suya— y esa área queda primera entre sus etiquetas. "areas" son las áreas que toca, por su
        slug o el de una de sus sub-áreas: se lee adentro de cada una —su página, lo que sabemos, su libro, su
        cronología— y escribirlo toca el reloj de todas; un área retirada es 400 areaRetirada, la que no existe 404
        areaInexistente; `corregir analisis <id>` {"areas":["<área>","<área>"]} reemplaza la lista entera — mudarlo de
        lugar o darle tambienEn contesta 400 sinLugar, porque vive sin lugar —;
        "vigente":true es el que explica algo que dura y le sirve a quien abra el área dentro de unos meses: sigue a la vista hasta que se descarta;
        sin la marca es material de trabajo: el que lleva semanas sin tocarse sale de la lista viva a «Lo anterior», y reescribirlo lo trae arriba
  bitacora-api brief <subarea>                 (el alta está cerrada: el servidor contesta 400 `briefCerrado`. La pieza que un proyecto le pide a la
        productora es un plan del propio proyecto, que se encarga con `bitacora-api a-la-productora <plan-id>`; los briefs que existen se
        leen, se contestan con `campo-del-brief` y se procesan con `mover briefs <id>` como siempre)
  bitacora-api a-la-productora <plan-id> [--seco]   (el plan de una pieza, escrito en el proyecto que la pide, pasa a `encargado` con
        `ficha.para: "productora"` en una sola escritura, y contesta su enlace y la línea para avisarle a CREATOR; con --seco lee el plan
        y dice lo que haría sin escribir; el 400 del servidor llega tal cual, con lo que el plan debe cumplir para quedar encargado)
  bitacora-api encargos-de-pieza [--json]       (sin -p: los planes `encargado` con `ficha.para: "productora"` de TODOS los proyectos de la máquina,
        cada uno con su proyecto, su título, su enlace y `ficha.produccion` —el plan de producción— cuando la productora ya lo escribió;
        el pedido entre proyectos, que nace ya con `ficha.para`, sale en la misma lista)
  bitacora-api idea <subarea>                  {"titulo":"…","queEs":"…","idea":{"subtitulo":"la escena en una frase","momento":[{"texto":"…","imagen":"<ruta de adjunto>"}],"pilares":[{"nombre":"Parar","texto":"…"}],"hooks":[{"letra":"A","frase":"…","mecanismo":"…","evidencia":"…"}],"estructura":[{"tramo":"0–5 s · Hook","que":"…","tecnica":"…"}],"propuestas":[{"decision":"…","propuesta":"…","tipo":"propuesta"}],"audiencia":"…","canal":"…","formato":"…","recursos":[{"k":"…","v":"…"}],"restricciones":[{"k":"…","v":"…"}]},"objetivo":"<id>"}
        el paso 0 del proceso creativo: la idea pre-armada por la sesión, que la persona firma propuesta por propuesta
        ANTES de pensar el cómo; la `resolucion` no viaja con el cuerpo — se firma con `resolver ideas <id> <n>` — y
        con todas firmadas pasa a hecho con su nota; se lee en su página propia, y en el mapa del objetivo como su primera etapa
  bitacora-api guion <subarea>                 {"titulo":"…","queEs":"…","idea":"<id-de-la-idea-hecha>","objetivo":"<id>","guion":{"subtitulo":"la pieza en una frase","lineaDeTiempo":[{"id":"hook","inicio":0,"fin":5,"nombre":"0–5 s · Hook","que":"…","creditos":"pago|sin-creditos","nota":"…"},{"id":"oferta","inicio":5,"fin":25,"nombre":"5–25 s · Oferta","que":"…","creditos":"pago|sin-creditos"}],"hooks":[{"id":"a","etiqueta":"A · Ancla","frase":"…","porQue":"…","origen":"…"}],"tramos":[{"id":"hook","inicio":0,"fin":5,"voz":"la letra hablada, o {\"hooks\":[\"a\",\"perdida\"]}","pantalla":{"titulo":"…","descripcion":"…"}},{"id":"oferta","inicio":5,"fin":25,"voz":"la letra sigue sobre los gráficos","pantalla":{"titulo":"…","descripcion":"…"},"placa":"precio"}],"placas":[{"id":"precio","numero":1,"tramo":"oferta","contenido":{"titular":"…","bajada":"…","destacados":["…"],"accion":"…","imagen":"<ruta de adjunto>"},"tecnica":"…","beats":[{"texto":"…","gatillo":"…"}],"intencion":"…"}],"transiciones":[{"desde":"hook","hasta":"oferta","como":"…","porQue":"…"}]}}
        el cómo de la pieza, que nace de la idea firmada del mismo objetivo (una idea, un guion): la sesión regenera el
        borrador entero mientras no hay firma; los rangos son contiguos desde 0, la línea y los tramos duran lo mismo, y cada
        referencia nombra lo que existe; la `firma` no viaja con el cuerpo — se firma con `firmar guiones <id>` — y firmado
        el contenido queda sellado: es lo que bloquea la producción paga
  bitacora-api plan <subarea>                  {"titulo":"…","queEs":"…","cierraEn":"…","prioridad":"alta","visual":"ninguna","modelo":"opus","esfuerzo":"high","cuerpo":{"es":"<las nueve secciones del encargo>"},"flujos":["…"]}
        "modelo": opus · sonnet · fable · haiku y "esfuerzo": low · medium · high · xhigh · max — con qué se construye, el alias y el nivel
        con que el envío abre la sesión del frente; van siempre, y sin alguno de los dos el alta contesta 400 construccionIncompleta (la que nace encargado, encargoIncompleto);
        "prioridad": alta · media · baja · algun-dia — en qué orden se toma entre los de su escritorio; sin declararla es media;
        algun-dia es el plan que espera su momento en el área de su tema: cuelga al pie y la cifra del área no lo cuenta
        "bloqueadoPor":"<id de un análisis>" es lo que frena al plan desde afuera —una persona que tiene que hacer algo a mano, una release, una
        decisión del cliente, otro equipo—: primero se escribe el análisis que explica el bloqueo y su contexto (`analisis <subarea>`, o `/analisis`) y después se
        nombra, al abrir el plan o con `corregir planes <id>` {"bloqueadoPor":"<id del análisis>"}; {"bloqueadoPor":null} lo destraba; un id que
        no es un análisis del proyecto contesta 404 analisisInexistente; `item planes <id>` lo trae como {"id","titulo","enlace"}; el mapa del
        objetivo pinta la caja en rojo tenue con «Bloqueado» en su esquina, la línea por etapas lo dice en su renglón y la página del plan abre con una franja roja tenue que enlaza el análisis
        "entregable":{"clase":"<paso>"} hace nacer el entregable del plan, pendiente y vacío: el paso de su objetivo creativo que revisa, uno de los
        `pasos` de su motor o, sin motor, diseno · voz · movimiento · ensayo (400 entregableSinObjetivo · pasoInexistente · pasoTomado; en un parche, entregableYaNacido);
        {"clase":"pieza"} es la review de un encargo de producción —una por encargo, fuera del orden del motor—: se comenta y se aprueba con el plan
        entregado (409 piezaSinEntregar), la aprobación lo deja hecho, y en un plan de otro contrato contesta 400 piezaSinEncargo
        "dependeDe":["<id>"] son las gestiones que ya existen y esperan hechas y el guion que espera firmado, del proyecto (404 dependenciaInexistente);
        `item planes <id>` los trae con tipo y escritorio, y la gestión con su responsable; `item gestiones|guiones <id>` trae en `destraba`
        los planes que los esperan; una gestión abierta avisa al encargar sin frenar, y un guion que no está hecho contesta 400 guionSinFirmar
        al entrar a en-curso, también en el alta directa; la caja distingue las dos esperas al pie del mapa
        nace ENTERO en cualquier escritorio, y con "estado":"encargado" nace como ENCARGO: el cuerpo es el handoff y cierraEn el criterio de terminado;
        el servidor exige al nacer, al encargarlo y al tomarlo nueve secciones en el cuerpo —# Qué cambia (el TL;DR para la persona: de dos a cuatro oraciones, sin código) · # Fuente (de dónde salió la necesidad: dos o tres líneas con su enlace, sin código) · # Tarea · # La idea · # Destino · # Contexto · # Patrón a seguir · # Alcance · # Fuera de alcance—, el queEs, la bajada en una línea,
        y "visual": qué se mira de lo que entrega — ninguna (nada cambia en pantalla) · captura (algo en pantalla cambia y lo correcto ya está escrito:
        el frente que mira captura el antes y el después; es también el plan de funcionalidad de una app, cuyas pantallas entran al chequeo de la salida)
        · chequeo (el plan PUBLICA —su firma es la salida a producción: en una web el merge, en una app el lanzamiento o la actualización directa—
        algo de una superficie que las instrucciones ponen bajo chequeo, o deja una decisión de diseño que solo se toma mirando: se abre el chequeo
        visual declarando este plan y la firma lo espera —con uno abierto o sin ninguno, 400 firmaEsperaElChequeo; el OK de la persona en el chat
        la saltea con `aplicar-chequeo <id> --en-la-sesion "<sus palabras>"` o `firmar <id> --sin-chequeo "<sus palabras>"`—)
        "contrato":"produccion" hace del plan un ENCARGO DE PRODUCCIÓN, el que /creator le escribe a la sesión que produce una pieza de contenido
        (/producing; las dos, skills de la productora): mismo ciclo y otras secciones —# Qué cambia · # Fuente · # Tarea · # El plan en origen · # La marca · # Restricciones · # Lo aprobado · # Destino,
        con «Ninguna» en Restricciones y en Lo aprobado cuando no hay—, sin "visual" (lo que se mira de una pieza son sus pausas), con "modelo" y "esfuerzo";
        se entrega con ficha.entregable y el reporte ## Hecho · ## Cómo quedó · ## Dónde vive · ## Gasto · ## Decisiones sobre la marcha · ## Fricciones · ## Para decidir;
        se corrige con `corregir planes <id>` mientras el plan no empezó (después, 400 contratoFijo), y `item planes <id>` lo trae en `contrato`
        "contrato":"entre-proyectos" hace del plan el PEDIDO de una pieza terminada a otro proyecto (hoy la productora): nace "estado":"encargado" con "ficha":{"para":"<proyecto>"}
        (sin destino, 400 pedidoSinDestino), con las secciones # Qué se pide · # Para cuándo · # Formato · # Qué no se toca · # Material —las dos últimas dicen «Ninguno» cuando no hay—,
        sin "visual", "modelo" ni "esfuerzo"; se entrega con ficha.entregable y el reporte ## Notas · ## Dónde está, y descartarlo pide `nota`, el motivo que lee quien pidió (400 cierreSinNota)
  bitacora-api bug <subarea>                   {"titulo":"…","prioridad":"critico","cuerpo":{"es":"# Qué se observa\n…\n\n# Dónde\n…\n\n# Cómo se reproduce\n…"},"flujos":["…"]}
        "prioridad": critico · mayor · menor · algun-dia — en qué orden se toma entre los de su escritorio; sin declararla es mayor,
        el crítico abierto encabeza toda lista, cruzando áreas, y algun-dia espera su momento al pie, como el del plan
        `flujos` son los recorridos que el ítem corta mientras está abierto: de ahí sale la madurez del flujo
  bitacora-api gestion <subarea>               (retirada el 2026-11-05: abrirla contesta 400 tipoRetirado y el mensaje dice qué se escribe en su lugar)
        lo que frena a un plan se escribe como su BLOQUEO: un análisis que explica qué lo frena y su contexto, nombrado en el plan con
        `corregir planes <id>` {"bloqueadoPor":"<id del análisis>"}; las gestiones que ya existen se siguen leyendo, y `mover gestiones <id>`
        {"estado":"hecha","nota":"cómo se comprobó"} o {"estado":"descartada","nota":"por qué"} las cierran (sin nota, 400 cierreSinNota),
        {"estado":"pedida"} cuando el responsable la tiene; `corregir gestiones <id>` las corrige; cuentan en el avance del objetivo como un plan
  bitacora-api verificacion <area>             {"titulo":"La primera lectura de la campaña nueva","queEs":"El costo por charla de cada anuncio a los siete días de prendida","desde":"2026-12-09","cuerpo":{"es":"# Qué se mira\n…\n\n# Cómo se mira\n…"}}
        lo que se mira DESPUÉS de entregar, desde una fecha —la lectura de una campaña a los siete días, el retro semanal de las devoluciones—:
        es del área de su tema y ningún objetivo la cuenta en su avance. `desde` es el día YYYY-MM-DD (UTC) desde el que se mira, obligatorio al abrirla;
        `bitacora-api contexto | jq '.verificaciones'` trae las pendientes que llegaron a su día, la más vieja primero;
        `mover verificaciones <id>` {"estado":"hecha","nota":"lo que se vio"} o {"estado":"descartada","nota":"por qué"} la cierran (sin nota, 400 cierreSinNota);
        `corregir verificaciones <id>` {"desde":"2026-12-16"} corre la fecha
  bitacora-api solicitud <area>                {"titulo":"Avisar el pico de errores antes del corte","queEs":"Lo que el bot de Logs necesita para ver un pico mientras pasa","cuerpo":{"es":"# Qué se pide\n…\n\n# Por qué\n…"}}
        lo que un BOT pide que se construya para hacer su trabajo —un dato que le falta, una alerta que lo avise antes, un cambio en lo que mira—:
        es del área de su tema y nace `abierta`; «Qué se pide» lo dice como para planificarlo y «Por qué», lo que vio que lo pide con su evidencia;
        `mover solicitudes <id>` {"estado":"tomada","tomadaPor":"<id del plan o del objetivo>"} la toma (sin tomadaPor, 400 solicitudSinQuienLaTome;
        con un id que no es ni plan ni objetivo del proyecto, 404 tomadaPorInexistente); {"estado":"hecha","nota":"lo que se hizo"} o
        {"estado":"descartada","nota":"por qué"} la cierran (sin nota, 400 cierreSinNota); `hecha` también pide tomadaPor: la tomada ya lo lleva,
        la que nunca se tomó lo suma en el mismo movimiento; {"estado":"abierta"} la reabre y le saca tomadaPor, con la nota de su historia
        nombrando quién la tenía; la abierta no lleva tomadaPor (400 tomadaPorSinTomarla); `item solicitudes <id>` trae `tomadaPor` como
        {"id","tipo","titulo","estado","enlace"}; `abiertos solicitudes` lista las abiertas y las tomadas
  bitacora-api a-gestion <plan-id>             (retirado el 2026-11-05: pasar un plan a gestión contesta 400 tipoRetirado; el plan que espera a una persona lleva su bloqueo)
  bitacora-api objetivo                        {"titulo":"…","queEs":"…","cuerpo":{"es":"# Qué se busca\n…\n\n# Por qué\n…\n\n# Cuándo está logrado\n…"},"areas":["<área>"],"dependeDe":["<id>"]}
        lo que varias piezas persiguen juntas: es del proyecto y nace sin lugar, `abierto`; sus tres secciones van sin código y en el techo de «Qué cambia»,
        con las palabras de quien lo pide: «Por qué», lo que necesita con el enlace a la pieza que lo desarrolla; «Cuándo está logrado», lo que se ve
        funcionando al final (400 seccionConCodigo · seccionLarga, al abrirlo y en el parche que reescribe una; la que vuelve igual pasa)
        "motor":{"nombre":"OpenMontage","pipeline":"animation","pasos":[{"clave":"scene_plan","nombre":"El plan de escenas","checkpoint":"scene_plan"}]}
        es del objetivo creativo: los pasos que le pide a Fran en su orden, de donde salen el orden y el nombre de sus entregables, y cada `checkpoint`
        la etapa del motor que esa aprobación deja aprobada; `idea` y `guion` nombran a sus tipos; en un parche va entero y null lo saca
        (400 pasoRepetido · pasoSinNombre · pasoConEntregable, cuando deja afuera el paso de un entregable que existe)
        "participacion":{"modo":"autonomo"} o {"modo":"etapas","etapas":["guion","audiovisual"]} es del objetivo creativo: cómo participa Fran —autónomo
        por omisión, CREATOR responde las paradas; por etapas, la pausa de una etapa elegida (hook · idea · guion · imagenes · audio · audiovisual) lo
        espera a él—; en un parche va entera y null vuelve a la autónoma (400 participacionSinCreativo en un objetivo de otro modo)
        "presupuesto":{"porPieza":1.5,"total":5} son los topes del objetivo creativo en dólares —lo libre de cada pieza y del conjunto—; su lectura trae,
        para el dueño, la cuenta de cada pieza en `cuenta`, y lo que pasa un tope se pide con una pausa de gasto; en un parche va entero y null lo saca (400 presupuestoSinCreativo)
        cada pieza lo nombra con "objetivo":"<id>" al abrirla o con `corregir <tipo> <id>` —{"objetivo":null} lo quita—: uno abierto, y nunca desde otro objetivo
        "dependeDe" son los objetivos que este espera, los que se logran antes: al abrirlo, o con `corregir objetivos <id>` {"dependeDe":["<id>","<id>"]},
        la lista entera en su orden, y {"dependeDe":[]} la saca; cada id es OTRO objetivo del proyecto y la lista deja el orden sin ciclos
        (400 dependeDeSiMismo · 404 dependenciaInexistente · 400 dependenciaCircular, que nombra el ciclo por sus títulos); los planes de un objetivo que espera se encargan igual
        "areas" son las áreas que el objetivo cambia, leída antes la foto de cada una con `estado <área>`: al abrirlo, o con `corregir objetivos <id>`
        {"areas":["<área>","<área>"]}, la lista entera en su orden, y {"areas":[]} la saca; cada nombre es el slug de un área viva o el de una de sus
        sub-áreas, que lleva a su área (404 areaInexistente, con las que hay · 400 areaRetirada para compartida y Nice To Have); al leer se le suman
        las áreas de sus piezas, y la que se retiró sale sola
        `item objetivos <id>` lo lee con sus `piezas`, su `avance`, su `camino` —`enVuelo`, `espera`, y `sinNombrar` cuando ordena sus planes—,
        `dependeDe` y `destraba` —los que espera y los que lo esperan, cada uno {id,titulo,estado,enlace}—, y en `camino.espera` cada objetivo esperado
        que todavía lo frena —abierto o descartado; el logrado lo destraba— con "clase":"objetivo" y su `avance`; sus `areas`, cada una
        {area,nombre,url,enlace,foto:{numero,fecha,hito,delObjetivo}} —sin `foto` el área todavía no tiene una; `delObjetivo` dice si la vigente lo lleva de hito—;
        se cierra con `mover objetivos <id>` {"estado":"logrado","nota":"qué se logró"} — sin nota, 400 —, y la respuesta trae `areasPorRenovar`:
        cada área cuya foto vigente todavía no lo lleva de hito, {area,nombre,enlace,foto,comando}, con el comando `escribir-estado <área>` que
        reescribe su definición con "objetivo":"<id>" —y su «Qué cambió» mientras el proyecto no cerró `definicion`—; Harness queda afuera —su foto la pide el dueño— y el campo falta cuando ninguna espera
        el objetivo que produjo una pieza la declara en el mismo `mover` —o con `corregir objetivos <id>`—: {"ficha":{"portada":"<ruta de imagen>",
        "medio":"<ruta de video o de audio>","marca":"…"},"flujos":["<recorrido que la produjo>"]}, cada ruta la `rutaOrigen` de `adjuntos`, sin /adjunto/
        (400 piezaInvalida cuando el adjunto falta o su extensión es de otra clase; null saca la clave); lograrlo sin portada trae `portadaFalta`
        {areas:[{area,nombre}],comando} con las áreas suyas donde otro objetivo logrado ya declara la suya, y el campo falta cuando ninguna la pide
        «El mapa», después de «Cuándo está logrado», ordena sus planes y sus gestiones por etapas: el dibujo de etapas —el bloque d2 abre con `direction: down`
        y `grid-columns: 1`, así cada etapa es una fila y el mapa crece hacia abajo— y debajo, por etapa, su
        negrita con el nombre de lo que trae —«**Etapa 1 · El catálogo de hoy**»— y su checklist «- [ ] [Título](enlace) — avanza cuando …» con
        cada plan y cada gestión, también los que cerraron, y la nota en palabras de todos los días para quien lee la página; se escribe con `corregir objetivos <id>` y el
        cuerpo entero, y la página pinta sobre los dos el estado de hoy —listo en verde, en marcha en ámbar, pendiente en gris— y dibuja la
        checklist como línea de tiempo. Con planes o gestiones abiertas que lo nombran —desde que el proyecto cerró `caminos` o desde que el
        cuerpo la trae— la puerta cobra su dibujo de etapas y cada plan o gestión por su enlace en su checklist y en su caja, en 300 sin los ítems; si no,
        va libre en 600
        (400 caminoIncompleto · seccionSinDibujo · seccionLarga · planesSinNombrar · planesSinCaja, que los lista listos para pegar ·
        mapaAncho cuando el dibujo compilado de «El mapa» es más ancho de lo que el papel admite con su letra legible: se reordena en etapas de una columna)
  bitacora-api client-report <subarea>         {"titulo":"…","cuerpo":{"es":"# …"},"lleva":[{"tipo":"decision","id":"…"}]}
                                             —cada pieza marcada para reportar; 404 piezaInexistente · 400 piezaSinMarcar · piezaYaEnOtraEntrega · entregaSellada
  bitacora-api simulacion <subarea>            {"titulo":"…","hipotesis":"…","criterioExito":"…",
                                             "brazos":[{"clave":"A","nombre":"…","comoCorre":"…"},{"clave":"B","nombre":"…"}],
                                             "muestra":[{"clave":"i1","nombre":"…","queEs":"…"}],
                                             "rubrica":[{"clave":"fidelidad","nombre":"…","escala":{"min":1,"max":5},"mejor":"alto","ancla":"…"}],
                                             "esperados":[{"texto":"…"}],"cuerpo":{"es":"# El diseño\n…"}}
        nace `disenada`; la persona APRUEBA en la web (fija el diseño); después la sesión corre
  La simulación — lo de la sesión (azúcar sobre mover simulaciones; el servidor cobra en cada puerta):
  bitacora-api correr <id> [nota]           → corriendo (sin aprobar, 400)
  bitacora-api brazos <id>                  [{"clave":"A","enlaces":{"compare":"https://…"},"consumo":{"preciosDe":"AAAA-MM-DD","modelos":[…]}}]
                                            (por clave: los enlaces se funden, el consumo se suma como tanda)
  bitacora-api salidas <id>                 [{"brazo":"A","item":"i1","texto":"lo que produjo","enlace":"https://…"}]
                                            (por brazo e ítem; el texto es lo que la persona compara a ciegas en la web)
  bitacora-api faltan <id>                  (qué pares brazo/ítem siguen sin salida)
  bitacora-api lista <id> [nota]            → calificando: la corrida terminó y la persona puede calificar (faltan salidas, 400)
  bitacora-api calificacion <id>            (lo que la persona decidió: matriz, elecciones, esperados con su cumplido, veredicto)
        calificar, elegir, marcar esperados y concluir son DE LA PERSONA y se hacen en la web: por esta puerta, 400
  La consulta —algo que frena algo— es una DECISIÓN ABIERTA, y la tanda junta varias:
  bitacora-api tanda <área>                    {"titulo":"…","queEs":"qué frena y qué se hace con lo decidido, en una o dos frases"}
        abre la tanda vacía y contesta su id: cada decisión que se suma la nombra en "tanda":"<id>", y se contesta toda junta
        en su página; su escritorio sale del de sus decisiones
  bitacora-api chequeo <subarea>               {"titulo":"…","queEs":"qué cambió y qué se le pide al que aprueba","plan":"<id>","flujos":["<slug-del-recorrido>"],
                                             "pasos":[{"titulo":"la pantalla o el momento","contexto":"cuándo ve un usuario esta pantalla —quién, en qué momento, viniendo de dónde— en palabras de todos los días, hasta 90 caracteres",
                                                       "queCuenta":"el detalle, opcional: qué cambió para el usuario",
                                                       "duda":"solo en la pantalla destacada: lo que viste y querés que la persona mire, en una línea — hasta 80",
                                                       "propuesta":"solo junto a duda: el cambio que harías — hasta 120",
                                                       "despues":"<ruta de la captura como queda>","antes":"<ruta en la base — vacía cuando estrena>",
                                                       "origen":"<ruta de la pantalla desde la que se viene>","gesto":"qué se tocó para llegar acá",
                                                       "entrada":"<la dirección directa por la que se abre la pantalla — en lugar de origen y gesto>",
                                                       "flujo":"<slug — cuando el chequeo cruza más de un recorrido>",
                                                       "pasoDelFlujo":"<id del paso del flujo que muestra la pantalla — p1, p2…, los de `flujo <slug>`; obligatorio>",
                                                       "dispositivo":"escritorio | celular — va con pasoDelFlujo",
                                                       "plan":"<id del plan que cambió la pantalla —en el chequeo de una salida, el de funcionalidad—; sin él, la pantalla es del plan del chequeo>"}]}
        lo que se aprueba MIRANDO: las capturas suben antes con `capturar` y el paso las nombra por su ruta, que la puerta verifica;
        desde el segundo paso va cómo se llega —`entrada`, o `origen` con su `gesto`—, y la persona aprueba cada uno EN LA WEB
        con el antes y el después en el mismo lugar: aceptar dice «esta pantalla sale así» y rechazar «así no sale», con lo que no le cierra;
        el momento que el flujo no tiene lo suma `editar-flujo <slug>`; sin `pasoDelFlujo`, 400 sinPasoDelFlujo; sin `contexto` —o con `pregunta` y sin `contexto`—, pasoIncompleto; `contexto` o `duda` en el parche de un paso de un chequeo anterior, pasoDeOtraForma;
        `propuesta` sin `duda` o un `porque`, pasoConRecomendacion; un texto sobre su tope, pasoLargo;
        el `plan` de un paso que el proyecto no tiene, planDelPasoInexistente; `visto` trae el plan de cada pantalla, y cada rechazo vuelve a ese plan;
        en el paso de un chequeo anterior, sin `contexto`, aceptar con una línea escrita es un cambio pedido, que `visto` y `decidido` listan en `cambiosPedidos`;
        "plan":"<id>" es obligatorio y dice qué plan revisa —el que publica, que declara `visual: chequeo`—: el plan lo lista en su tira, y su firma lo espera —con uno abierto o sin ninguno,
        400 firmaEsperaElChequeo—; firmar pasa el contestado a `aplicado`, y `firmar <plan> --sin-chequeo "<sus palabras>"` cierra el abierto como «firmado sin mirar» con esas palabras;
        el paso con `pasoDelFlujo` y sin `antes` lo recibe de la pantalla vigente de ese paso en su dispositivo (sin ella, estrena o trae el suyo),
        y la firma del plan deja vigente en el flujo cada `despues` aprobado tal como se vio —el aceptado, o el que cerró el OK de la sesión; en un chequeo anterior, el aceptado a secas—
  bitacora-api decidir <id> "<veredicto>"   → decidida: la sesión decide la consulta que es suya (`decide: sesion`)
  bitacora-api aplicar-decision <id> "<nota>"  → aplicada: la sesión hizo lo decidido; la abierta, 400
  bitacora-api aplicar <tanda> [nota]       → la tanda entera: cada decidida pasa a aplicada con la nota; con alguna abierta, 400
        la respuesta es DE LA PERSONA y se escribe en la web, en /punto/{id} o en su tanda: por la API, 400
  Los verbos de la consulta de antes —consultas, contestadas, respuestas, puntos, consulta, consulta-cliente, consultas-cliente,
  lo-que-contesto, preguntas, preguntada, aplicar-cliente— siguen respondiendo sobre la tanda y avisan en una línea el gesto de hoy.
  bitacora-api traducir-item <tipo> <id>    {"traduccion":{"idioma":"en","cuerpo":"…","hash":"…"},"diagramas":[…]}
        los dibujos de la capa traducida van en diagramas, compilados con --idioma de esa capa; el bloque d2 sin su dibujo lo compila la puerta, y el que no compila, 400 diagramaNoCompila
  bitacora-api ficha <tipo> <id> '{"review":"…"}'   suma esos campos a la ficha, que el servidor funde con la que tenía
  bitacora-api mover <tipo> <id>            {"estado":"hecho","nota":"cómo cerró"}
                                            · {"hilo":"el-que-corresponde"} lo muda de hilo (acepta el alias)
                                            · {"tambienEn":["mobile"]} la muestra además desde esas sub-áreas (la lista entera; [] la deja en un solo lugar)
        la decisión se mueve por su puerta: decidir, aplicar-decision, y corregir con su `estado`
  El pedido entre sesiones (adentro del plan; la vuelta corta entre especialistas):
  bitacora-api pedido <plan-id>             {"rol":"qa","que":"qué hace falta ver o producir","sobre":"<rama o PR>","aparato":"<cuando importa>"}
                                            → contesta numero y enlace; se le manda UNA línea al frente de ROL qa (columna ROL de `bitacora-frentes mapa`,
                                              libre u ocupado): «Pedido <n> del plan <plan-id> «<título>»: <enlace>» — el id, porque sus comandos nombran el plan así
  bitacora-api pedido <plan-id> <n> tomado [nota]   (el frente del rol lo tiene)
  bitacora-api pedido <plan-id> <n> nota "<texto>"  (anota el pedido vivo sin moverlo: «espera el arreglo de X» queda en su historia)
  bitacora-api pedido <plan-id> <n> listo   {"nota":"…","adjuntos":["<ruta que devolvió capturar>"],"chequeo":"<id del chequeo abierto>"}
                                            (lo que volvió; se contesta con una línea y el enlace a quien lo pidió)
  bitacora-api pedido <plan-id> <n> descartado [nota]   (de quien lo pidió, cuando dejó de hacerle falta)
  La pausa (el encargo que espera a la persona: el pedido del plan dirigido a `fran`):
  bitacora-api pausa <plan-id>              {"que":"<la pregunta para Fran>","presenta":{"es":"<lo que se le presenta, en markdown, tal cual>"},"material":["<ruta que devolvió capturar>"],"punto":"<etapa · ruta del punto guardado>","etapa":"<hook|idea|guion|imagenes|audio|audiovisual>","de":"<frente>"}
                                            → contesta numero y enlace; la abre la sesión que produce (/producing) cuando su ley le pide a la persona una
                                              aprobación, una decisión o el OK de un gasto, y le avisa a la que piensa con UNA línea y el enlace
                                            El enlace es la página propia de la pausa (`/<proyecto>/pausa/<plan-id>/<n>`): Fran ve ahí la pregunta sola, lo que mira,
                                            la revisión de CREATOR, el costo y la caja para contestar, con lo que `presenta` plegado al pie.
  La pausa de elegir (una tarjeta por opción; 2 o más, claves únicas, una `recomendada` como mucho):
  bitacora-api pausa <plan-id>              {"que":"<la pregunta>","clase":"elegir","etapa":"idea","de":"<frente>",
                                             "opciones":[{"clave":"A","nombre":"<cómo se llama>","es":"<qué es, en una o dos líneas>","implica":"<qué trae y qué cuesta>","muestra":"<ruta que devolvió capturar>","recomendada":true},
                                                         {"clave":"B","nombre":"…","es":"…"}],
                                             "avisos":[{"encontro":"<lo que la revisión de CREATOR encontró contra el encargo>","resuelto":"<cómo quedó>"}],
                                             "costo":{"desde":2.35,"hasta":3.15}}
  La pausa de confirmar (la propuesta parte por parte: los planos de un gancho, las láminas de un carrusel, las portadas de cada formato):
  bitacora-api pausa <plan-id>              {"que":"<la pregunta>","clase":"confirmar","etapa":"hook","de":"<frente>",
                                             "partes":[{"muestra":"<ruta>","ve":"<lo que se ve, en una línea>","dice":"<lo que alguien dice>","quien":"Él","dura":1.6},
                                                       {"muestra":"<ruta>","ve":"…","formato":"9:16 · Reels"}]}
                                            (cada texto va como frase o por idioma, {"es":"…","en":"…"}; `avisos` y `costo` valen en cualquier pausa; opciones sin `elegir` o partes sin `confirmar`, 400 formaSinClase;
                                             en un pedido que no es pausa, 400 formaFueraDeLaPausa)
  bitacora-api pausa <plan-id> <n> corregir {"opciones":[…],"partes":[…],"avisos":[…],"costo":{…},"presenta":"…"}   (corrige la pausa viva con lo que cambia: el parche lleva cada campo entero)
  bitacora-api pausa <plan-id> <n>          (la lee entera: lo que presenta, su material por su dirección, el punto guardado, su `etapa`, viva a quién `espera` ahora —fran o creator—, `curaduria` y `presentadaAt`
                                             y, respondida, la respuesta en `nota` con quién la dio en `respondio`, su `veredicto` y, en la de elegir, la `opcion`)
  bitacora-api pausa <plan-id> <n> responder "<las palabras de Fran>" [--opcion <clave>] [--cambios]   (la cierra con la respuesta de Fran; sin las palabras, 400 pausaSinRespuesta;
                                             la de elegir nombra la elegida con --opcion: el `ok` sin ella, 400 eleccionSinOpcion, y una clave que no está, 400 opcionAjena)
  bitacora-api pausa <plan-id> <n> delegar "<la respuesta de CREATOR>" [--opcion <clave>] [--cambios]  (la cierra CREATOR por delegación; la que espera a Fran contesta 400 pausaEsperaAFran)
  bitacora-api pausa <plan-id> <n> descartar [nota]   (de quien la abrió, cuando dejó de hacerle falta)
  La curaduría (en un objetivo creativo, la pausa que espera a Fran —fuera de la de gasto— nace en manos de CREATOR, con `curaduria: true`, y le llega a Fran recién presentada):
  bitacora-api pausa <plan-id> <n> presentar          (CREATOR la presenta a Fran después de sumar sus avisos o corregirla: sella `presentadaAt`, la primera vez; en una que no pide curaduría, 400 presentarSinCuraduria;
                                             en una del guion sin su grabación, 400 guionSinGrabacion: se corrige con su `medio` y después se presenta)
  bitacora-api pausa <plan-id> <n> devolver "<qué corregir>"   (CREATOR la devuelve a quien produce: la cierra con `cambios` y la nota, y quien produce abre otra;
                                             mientras la cura, cerrarla de otra forma —con `ok`, o con la respuesta de Fran— contesta 400 curaduriaSinAprobar)
  La pausa de método (la decisión de cómo producir que la ley del clon manda preguntar, como el motor de composición; espera siempre a CREATOR):
  bitacora-api pausa <plan-id>              {"que":"<la pregunta>","clase":"metodo","etapa":"audiovisual","de":"<frente>","opciones":[{"clave":"A","nombre":"<el motor>","es":"<qué es>","implica":"<qué trae y qué cuesta>"},{"clave":"B","nombre":"…","es":"…","recomendada":true}]}
                                            (sus opciones se cobran como las de elegir; CREATOR la cierra con `delegar "<por qué>" --opcion <clave>`)
  La pausa con su grabación (`medio`: el audio o el video de la propuesta entera; cada parte en el segundo en que empieza, con `desde`):
  bitacora-api pausa <plan-id>              {"que":"<la pregunta>","clase":"confirmar","etapa":"guion","de":"<frente>","medio":"<ruta del audio que devolvió capturar>",
                                             "partes":[{"desde":0,"quien":"Él","dice":"¿Tú no eres…?","ve":"él la reconoce"},{"desde":3.83,"quien":"Él","dice":"¿Me estás espiando?","ve":"…"}]}
                                            (`medio` es una ruta del almacén de un audio o un video; `desde` sin `medio`, 400 desdeSinMedio; la página pone la grabación primero,
                                             con cada parte como una línea del guion que suena desde su segundo)
  El guion le llega a Fran GRABADO: la pausa de etapa `guion` que lo espera —fuera del objetivo creativo, o con el guion entre sus etapas, también en la curaduría— lleva la voz de ElevenLabs
  subida con `capturar` y su ruta en `medio`, como la de arriba; para elegir entre versiones del guion, cada opción trae su `muestra` grabada, en audio o video:
  bitacora-api pausa <plan-id>              {"que":"¿Con qué versión del guion sigo?","clase":"elegir","etapa":"guion","de":"<frente>",
                                             "opciones":[{"clave":"A","nombre":"La voz pausada","es":"…","muestra":"<ruta del audio A>"},{"clave":"B","nombre":"La voz rápida","es":"…","muestra":"<ruta del audio B>"}]}
                                            (sin su grabación, abrirla, corregir su etapa, su medio o sus opciones, y presentarla contestan 400 guionSinGrabacion, con el ejemplo;
                                             la viva abierta sin ella se corrige con `pausa <plan-id> <n> corregir` y su `medio` —o las opciones con su `muestra`— y después se presenta;
                                             la de gasto y la que CREATOR contesta en lo autónomo se arman como pide su clase)
  bitacora-api pausa <plan-id> <n> anotar <segundo> "<texto>" [--muestra <ruta>]   (anota un segundo de un medio que suena en la pausa viva —`medio`, la muestra de audio o video
                                             de una opción o de una parte, el audio o el video del material, el video de una escena—; sin --muestra, sobre `medio`, y sin `medio`, 400 anotacionSinMedio;
                                             una ruta que no suena en la pausa, 400 anotacionAjena; CREATOR registra así lo que Fran dicta en el chat)
  bitacora-api pausa <plan-id> <n> desanotar <id>   (saca una anotación por su id, el que trae `anotaciones`; un id que no está, 400 anotacionInexistente;
                                             corregir el medio que una anotación anota contesta 400 anotacionHuerfana con sus ids: se desanotan antes)
                                            (la lectura trae `anotaciones` en el orden de su segundo, cada una con su `id`, su `muestra` con su dirección, su `segundo` y su `texto`;
                                             con anotaciones, la respuesta con `cambios` vale sin palabras: su nota dice cuántas lleva)
  La pausa de escenas (la pre-grabación: antes de gastar en video generativo, una tarjeta por escena —la opcional, en la tarjeta de su escena, en el lugar del audio de la de base—; espera siempre a Fran, y en un objetivo creativo pasa antes por la curaduría de CREATOR):
  bitacora-api pausa <plan-id>              {"que":"<la pregunta>","clase":"escenas","etapa":"audiovisual","de":"<frente>","medio":"<ruta del audio aprobado>",
                                             "escenas":[{"clave":"4","resumen":"<lo que se genera, una línea>","partida":{"imagen":"<ruta que contestó la subida>"},"fin":{"imagen":"<ruta>"},"video":"<ruta del clip, o la del medio>","desde":12.4,"hasta":16.8,
                                                         "dice":"<lo que dice la voz>","etiquetas":["Pizarrón","Solo en el alta"]},
                                                        {"clave":"K1","opcional":"4","resumen":"<la que reemplaza a la 4>","partida":{"imagen":"<ruta de la imagen de partida>"},"fin":{"imagen":"<ruta de la imagen de fin>"},"desde":12.4,"hasta":16.8,
                                                         "modelo":"Kling 3.0 Pro","proveedor":"Hedra","costo":{"desde":0.64,"hasta":1.31},"creditos":100,
                                                         "porque":"<por qué ese modelo>","recomienda":"<lo que recomienda quien produce>","recomendada":true,"etiquetas":["Extra"]}]}
                                            (cada escena: `clave` única; `resumen` hasta 100 caracteres; `partida` y `fin` son las dos imágenes que el modelo convierte en video, cada una {"imagen":"<ruta>"} con la ruta que contestó
                                             `capturar <área> <archivo.png>`: un cuadro en {"texto"}, 400 cuadroConTexto; la escena con `modelo` lleva su `fin`, sin él 400 escenaSinFin; `video` el de la escena lograda —su clip entero, o el `medio` en el tramo `desde`–`hasta`—, sobre el que Fran anota en el segundo; `desde` y `hasta` sobre `medio`;
                                             `modelo` con `proveedor` y `costo` y/o `creditos` —sin modelo, la escena sale sin generar y no gasta—; `porque` y `recomienda` hasta 160; hasta 4 `etiquetas` de 28 caracteres;
                                             `opcional` con la clave de la escena que reemplaza: se genera solo si Fran la elige; `"recomendada":true` en la que quien produce recomienda entre una escena y sus opcionales, una por elección (dos, 400 recomendadaDeMas);
                                             `"aprobada":true` con su `video` en la que Fran ya aceptó en una pausa anterior del plan, que va en su lugar del audio, junto a las aprobadas que se tocan con ella en el borrador.
                                             400: formaSinClase, escenasSinEscenas, clavesRepetidas, cuadroConTexto, cuadroVacio, escenaSinFin, escenaSinCosto, costoSinModelo, opcionalAjena, opcionalAprobada, recomendadaDeMas, desdeSinMedio, tramoAlReves, videoQueNoSeMira,
                                             aprobadaSinVideo, aprobadaSinRespaldo, escenaLarga)
  bitacora-api pausa <plan-id> <n> escena <clave> acepta ["<comentario>"] | rechaza ["<porqué>"] | borrar   (la respuesta de UNA escena, mientras la pausa vive y espera a Fran; una escena y sus opcionales se eligen juntas:
                                             acepta elige esa —la de base o una opcional— y deja sin elegir a las otras de su elección, con el comentario de Fran cuando lo dice («me encantó, guardala»);
                                             rechaza la de base con su porqué, para que se rehaga, o una opcional sin él, que deja su escena como estaba; borrar saca la respuesta de esa escena;
                                             la de base `aprobada` se elige con acepta sin palabras —viaja sin respuesta propia, y su rechazo o su comentario contestan 400 aprobadaConRespuesta—;
                                             CREATOR registra así lo que Fran dicta en el chat. 400: escenaFueraDeLaPausa, escenaEnCuraduria, escenaInexistente, aprobadaConRespuesta, rechazoSinPorque)
                                            (la lectura trae cada escena con su `respuesta: {acepta, porque, fecha, autor}`: ahí quien produce lee qué generar —`porque` en la aceptada es el comentario de Fran;
                                             la opcional con `acepta:false` sin `porque` quedó sin elegir; la escena que una opcional aceptada reemplaza no se genera, tenga la respuesta que tenga—;
                                             `cerrar ["<nota>"]` cierra con cada elección respondida, 400 escenasSinResponder; el veredicto sale de las escenas —`cambios` si se rechazó una propia sin una opcional aceptada en su lugar—,
                                             400 veredictoDeLasEscenas si se manda otro, y la nota es opcional: sin ella la puerta escribe cuántas aceptó, qué va en cada elección, las rechazadas con su porqué y las aceptadas con su comentario)
  La pausa de gasto (lo que pasaría un tope del presupuesto, pedido antes de pagarlo; espera siempre a Fran):
  bitacora-api pausa <plan-id>              {"que":"<la pregunta>","clase":"gasto","gasto":{"que":"<qué se compra>","proveedor":"<a quién>","costo":<dólares>,"porque":"<por qué la pieza lo necesita>"},"de":"<frente>"}
                                            (400 gastoIncompleto sin su `gasto`; se cierra con `responder` —autoriza— o `responder … --cambios` —devuelve—: sin veredicto, 400 gastoSinVeredicto;
                                             su lectura trae la cuenta del presupuesto, y lo autorizado sube el tope de la pieza y el del objetivo en lo mismo)
  Los gastos del encargo de producción:
  bitacora-api gastos <plan-id>             (la lista y la cuenta: lo gastado, lo autorizado, el tope y lo que queda de la pieza y del objetivo; los costos son del dueño, otro rol 403)
  bitacora-api gasto <plan-id>              {"que":"<qué se compró>","proveedor":"<a quién>","costo":<dólares>}   (en un plan de otro contrato, 400 gastoSinProduccion;
                                             el que deja un tope pasado queda anotado y vuelve con `aviso`: presupuestoSuperado)
  bitacora-api quitar-gasto <plan-id> <n> [porqué]   (retira el que se anotó mal; un número que no está, 400 gastoInexistente)
  bitacora-api pausas                       (las vivas, cruzando planes, cada una con a quién `espera` y su `enlace`, la página de la pausa; la que espera a Fran abre
                                             su plan con una franja que lleva a esa página, lo pone en «Te espera» y pide la mano en el recorrido creativo; la que espera a CREATOR —también la que cura, con `curaduria`— la tiene él)
  El ciclo del encargo (azúcar sobre mover planes; el estado lo pone el verbo):
  bitacora-api tomar <id> [nota]            → en-curso; la nota (y ficha.destino) es el worktree o la copia que lo tiene
  bitacora-api entregar <id>                {"reporte":{"es":"## Hecho\n…"},"ficha":{"pr":"…","rama":"…","review":"…"},"consumo":{…},"nota":"…"} → entregado
                                            (el consumo son los tokens de cada motor con su precio de ese día: se suma a las tandas anteriores)
                                            (el encargo de contenido cierra con ficha.entregable —la dirección de la pieza, el commit o la campaña— en lugar de ficha.pr)
                                            (el servidor exige ficha.pr o ficha.entregable y el reporte con sus siete secciones: ## Hecho · ## Cómo quedó ·
                                             ## Evidencia · ## Decisiones sobre la marcha · ## Fricciones · ## Para decidir · ## Pendientes fuera de alcance —
                                             Cómo quedó, Decisiones sobre la marcha y las tres últimas van siempre y dicen «Ninguna» cuando no hubo, porque ausente o vacía rebota;
                                             la review publicada en la bitácora va en ficha.review)
                                            (el plan con "contrato":"produccion" entrega con ficha.entregable y su reporte de siete: ## Hecho · ## Cómo quedó ·
                                             ## Dónde vive · ## Gasto · ## Decisiones sobre la marcha · ## Fricciones · ## Para decidir)
  bitacora-api quitar-tanda <tipo> <id> <n> [porqué]   retira la tanda n del consumo (desde 1, en el orden en que se declararon); la historia deja
                                            constancia de cuál salió y el porqué, y un número fuera de rango contesta 400 con el rango que hay
  bitacora-api firmar <id> [nota]           → hecho; la nota es la PR mergeada. Cierra sus chequeos y deja vigente en su flujo cada `despues` aprobado
                                            con `pasoDelFlujo`: la respuesta los nombra en `pantallas.vigentes`, en `pantallas.salteadas` el que no pasó, con su `porque`, y en `pantallas.repetidas` el que otro paso de la misma firma dejó vigente.
                                            Espera a su chequeo: con uno abierto, declare lo que declare `visual`, y con `visual: chequeo` también sin ninguno,
                                            400 firmaEsperaElChequeo con cada abierto, su enlace y las dos salidas; el alta de un plan `hecho` con `visual: chequeo` contesta el mismo 400
  bitacora-api firmar <id> --sin-chequeo "<sus palabras>" [nota]   la persona dijo en el chat que se firme sin mirar el chequeo: firma, guarda sus palabras en la historia
                                            del plan y cierra el chequeo abierto como «firmado sin mirar: «<sus palabras>»» (okSinChequeo; vacío, 400 okVacio)
  bitacora-api devolver <id>                {"cuerpo":{"es":"<entero, con sus nueve secciones y su ## Ronda N>"},"nota":"…"} → encargado
                                            (entrar a encargado cobra las nueve secciones del cuerpo y el queEs; sin cuerpo, imprime la forma)
  bitacora-api sacar <tipo> <id>            (el que se abrió por error y el duplicado — dueño)
  bitacora-api entrada <slug>               {"tipo":"hallazgo","titulo":"…","cuerpo":"…"}
        "objetivo":"<id>" la suma al libro del objetivo que persigue —uno abierto—
  bitacora-api corregir-entrada <slug> <id-entrada>  {"objetivo":"<id>"} · {"objetivo":null} lo quita · {"titulo":"…"} (la misma puerta que superar)
  bitacora-api superar <slug> <id-entrada>  {"superadaPor":"…"}
  bitacora-api decision <slug>              con su análisis entero; YA TOMADA con su veredicto, o ABIERTA —la consulta— con quién la decide:
                                            {"titulo":"…","veredicto":"qué se decidió",
                                             "bloquea":"qué se frena","opciones":[{"titulo":"…","implica":"…"},…],
                                             "recomiendo":0,"recomendacion":"por qué esa",
                                             "cierraEn":"…","cuerpo":"…","flujos":["…"]}
        sin "veredicto" nace abierta y lleva "decide": fran (la decide la persona) · cliente (con "pregunta" —el texto listo para mandarle—,
        "urgencia" y "para":"AAAA-MM-DD", escrita después de revisar las fuentes: `fuentes <área>` y un subagente por fuente) · sesion (la decide la sesión);
        "tanda":"<id>" la suma a una tanda. Lo que se decide MIRANDO lleva sus "capturas", que `capturar` sube antes.
        La que zanja una contradicción entre fuentes las nombra: "fuentes":["<slug>","<slug>"] (del registro: 400 fuenteInexistente)
        y "punto":"el lugar en disputa en una línea —el atributo, la celda, el nodo—"; cada fuente la sirve en su ficha y en el aviso
  bitacora-api corregir <id>                {"veredicto":"…"} · {"cuerpo":{…}} · {"lineaSlug":"…"}   (una decisión)
  bitacora-api reportar <tipo> <id> "<texto>"   la marca «Para reportar»: el texto con que se le cuenta al cliente la pone
                                            o lo corrige, y conserva el día en que se marcó; el tipo es el de la pieza (planes, analisis,
                                            bugs, decision…), y la decisión va por su puerta
  bitacora-api reportar <tipo> <id> --quitar   la saca, cuando deja de hacer falta contarlo
  bitacora-api reportes                     la página Reportes servida: {"total":n,"cambios":[{"que","titulo","lesDijimos","ahora"?,
                                            "entrega"}]  (lo entregado que cambió, se descartó o se borró, y la marca que contradice),
                                            "reportes":[{"tipo","id","titulo","area":{"slug","nombre"}|null,"url","enlace","texto",
                                            "marcadoAt","cambia"?,"vaEn"?}]  (lo marcado, del más nuevo al más viejo),
                                            "entregas":[…]  (cada una con su día, su archivo y lo que llevó)  y  "sabenHoy":[…]
                                            (lo último entregado de cada pieza); el total suma lo marcado y los cambios
  bitacora-api corregir <tipo> <id>         {"cuerpo":{…},"diagramas":[…]} · {"titulo":"…"} · {"queEs":"…"}   (cualquier otra pieza;
                                              el cuerpo de un objetivo va entero, con su «El mapa»)
                                            · {"prioridad":"alta"} (su orden entre los de su escritorio, en cualquier escritorio:
                                              un plan alta · media · baja · algun-dia, un bug critico · mayor · menor · algun-dia)
                                            · {"modelo":"sonnet","esfuerzo":"medium"} (un plan: con qué se construye, en cualquier escritorio)
                                            · {"vigente":true} · {"vigente":false} (un análisis: si explica algo que dura; marcar deja quieto
                                              su reloj, así desmarcar uno viejo lo saca de la vista en el acto)
                                            · {"paraReportar":{"texto":"…"}} · {"paraReportar":null} (toda pieza: lo que se le cuenta al
                                              cliente; marcar deja quieto su reloj — `reportar` lo escribe por vos; con "cambia":"<id>"
                                              declara qué pieza ya contada contradice —tiene que haber salido en una entrega— y
                                              "cambia":null lo saca)
                                            · {"dependeDe":["<id>"]} (un plan: las gestiones que ya existen y esperan hechas y el guion que espera firmado,
                                              la lista entera en su orden; {"dependeDe":[]} la saca)
                                            · {"bloqueadoPor":"<id de un análisis>"} (un plan: el análisis que explica qué lo frena;
                                              {"bloqueadoPor":null} lo destraba; 404 analisisInexistente)
  bitacora-api entregable <id>             (el entregable creativo con material, estados y si su revisión está habilitada; trae su
                                            paso —clave, nombre y el checkpoint del motor que su aprobación resuelve—, el motor y las
                                            restricciones del objetivo, gastoAutorizado —qué cubre el OK vigente—, gastosAutorizados y
                                            produccionAutorizada, y en El ensayo general sus pasos)
  bitacora-api aprobar-entregable <id> "<palabras>" [elemento] [--resto]
                                            (registra la aprobación de Fran: solo lo pendiente de este entregable; habilita el siguiente.
                                            Aprobar El ensayo general habilita la producción y la entrega. Con un elemento es el «ahora sí»
                                            de ese punto; --resto deja el feedback abierto)
  bitacora-api ensayo-entregable <id>      < {"keyframes":[{"id","nombre","imagen","va","inicio","fin"}]} | {"gasto":{"motor","genera","costo"}} | {"sonido":[…],"sonidoCerrado":true}
                                            (la preproducción de El ensayo general: keyframes y pedido de gasto distintos abren una ronda
                                            que espera el gesto de Fran; "sonido" es la lista entera de lo que integra el master vigente,
                                            y cada master nuevo lo pide de nuevo. Cierra el paso con las tres partes, o con "sonidoCerrado"
                                            cuando la lista es todo lo que el master integra. El ensayo aprobado queda cerrado: la preproducción, el
                                            material, un master nuevo y las puertas frenan con ensayoAprobado)
  bitacora-api puerta-entregable <id> keyframes|gasto "<palabras de Fran>" [--cambios] [--ronda <n>]
                                            (el visto de Fran a los keyframes o su OK al gasto, sobre la ronda vigente; --cambios registra
                                            el cambio que pide. El OK del gasto va después del visto, y recién con él se generan los clips)
  bitacora-api feedback-entregable <id> <elemento> "<cambio>"   (reabre solo esa escena, audio o variante y conserva las demás aprobaciones)
  bitacora-api feedback-entregable <id> --segundo <s> "<cambio>"   (en ese segundo del master vigente: cae en el corte de su rango, con la ronda)
  bitacora-api feedback-entregable <id> <elemento> --segundo <s> "<cambio>"   (en ese segundo del medio propio de una variante o de un
                                            video o audio sin master: queda en el elemento con su versión vigente)
  bitacora-api feedback-entregable <id> --todo "<cambio>"   (sobre el master entero, sin segundo)
  bitacora-api feedback-entregable <id> --comentario <fN> "<respuesta de Fran>"   (en el hilo de ese comentario: lo reabre sin cerrarlo)
  bitacora-api responder-comentario <id> <fN> "<qué se corrigió>" [--segundo <s>]
                                            (la respuesta de quien produce en ese hilo, con el segundo donde se mira: del master vigente, o
                                            de la versión nueva del elemento con medio propio; lo deja en corrección, sin tocar medios ni versiones)
  bitacora-api cerrar-comentario <id> <fN> "<palabras de Fran>" [--ronda <n>]   (su «ahora sí» sobre ese comentario: lo cierra; aprobar es otro gesto)
  bitacora-api borrar-comentario <id> <fN>   (solo a pedido de Fran: borra su comentario mientras nadie lo respondió;
                                            con la corrección en el hilo frena con comentarioConRespuesta, y se cierra con cerrar-comentario)
                                            (--ronda en feedback-entregable, responder-comentario, cerrar-comentario y aprobar-entregable:
                                            el master que Fran miraba; si la sesión ya cargó otro, la puerta frena con rondaCambiada)
                                            (--version en feedback-entregable y responder-comentario: la versión del elemento con medio
                                            propio que se miraba; si ya llegó otra, la puerta frena con versionCambiada)
  bitacora-api corregir-entregable <id> <elemento> "<respuesta>"   < {"cambios":{…}}
                                            (guarda la respuesta en el hilo y una versión nueva, con el antes para comparar; Fran la cierra con «ahora sí»)
  bitacora-api material-entregable <id>    < {"estado":"espera-revision","elementos":[…]}   (prepara material aunque su revisión venga después)
  bitacora-api previo-entregable <id>      < {"video":"…"|"audio":"…","resumen":"…","pendientes":[…],"tramosPendientes":[{"inicio","fin","va"}],"cortes":[{"id","inicio","fin"}],"variantes":[{"id","de","video"|"audio","inicio","fin"}]}
                                            (el master continuo de arriba: archiva el anterior y sube la ronda; con "cortes" los elementos
                                            quedan apuntando a ese mismo master en una sola escritura —nunca una mezcla—, y "variantes" declara
                                            los que suenan EN LUGAR de un corte con su medio propio («de» nombra ese corte; con "video"/"audio"
                                            estrenan medio, sin ellos conservan el suyo): entre cortes y variantes, cada elemento una vez;
                                            "tecnica":true es el reemplazo idéntico, sin ronda ni historia; "tramosPendientes" reserva en el
                                            master el tramo del video generativo, con qué va; nunca cierra feedback, aprueba ni habilita la etapa siguiente)
  bitacora-api mover analisis <id>          {"estado":"descartado","nota":"por qué dejó de sostenerse"}   (sale de la vista y queda guardado, el vigente también)
  bitacora-api cerrar <id>                  {"veredicto":"qué se decidió"} — la salida del punto HEREDADO que quedó abierto
  Cada pieza va a un ÁREA: `plan <area>`, `analisis <area>`… cae en su lugar, y el servidor lo crea si falta.
  Todo proyecto trae Comercial (`comercial`, alias `marketing`), QA (`qa`) y Harness; SEO (`seo`, alias `posicionamiento`) la abre quien la trabaja.
  Lo que espera su momento va al área de su tema con "prioridad":"algun-dia"; Nice To Have se retiró y se lee mientras tenga algo.
  bitacora-api abrir-area                   {"nombre":"El contrato"}   (nace vacía; se llena nombrándola al escribir)
  bitacora-api editar-area <slug>           {"nombre":"…"} (renombra) · {"orden":2} (su lugar en el menú)
  La sub-área, en el proyecto que todavía no cerró la adaptación sin-subareas:
  bitacora-api fusionar <sub-área> <área>   la funde en el lugar del área; cada pieza guarda su nombre y su brief como tema
  bitacora-api ascender <sub-área> [<slug>] la sub-área que es un mundo aparte pasa a ser un área, con ella como su lugar
  bitacora-api abrir-subarea                {"slug":"…","nombre":"…","area":"…","brief":"…"}   (400 en el proyecto que ya adaptó)
  bitacora-api editar-subarea <slug>        {"estado":"resuelta"} · {"brief":"…"} · {"area":"infra"} · {"piso":true}   (= editar-hilo)
  bitacora-api abrir-flujo                  {"nombre":"…","queEs":"…","categoria":"runtime","area":"<su casa>",
                                             "pasos":[{"etapa":"…","actor":"…","que":"…","pieza":"algolia","area":"<otra área>","detalle":"…"}]}
  bitacora-api editar-flujo <slug> [<json>]  {"estado":"construido"} · {"area":"<su casa>"} · {"sumarStack":[…]} · {"sumarGlosario":[…]}
                                            · {"pasos":[…]} reemplaza el recorrido entero (un paso no se parchea solo):
                                            cada paso viaja con el `id` que trae `flujo <slug>`, y el nuevo sin él;
                                            el recorrido que cambió mientras se escribía contesta 409 flujoCambiado
  bitacora-api capturar-paso <flujo> <paso> <archivo> --dispositivo <celular|escritorio> [--sobre "<rama, PR o versión>"] [--plan <id>]
                                            (la pantalla vigente de ese paso en ese dispositivo: el paso por su id, y la anterior queda guardada;
                                             --plan, el plan del que sale: su firma la deja al día)
  bitacora-api anotar-pieza                 {"nombre":"…","responsabilidad":"…","nivel":"contenedor","tecnologia":"Node · GraphQL · Fargate",
                                             "donde":"…","documentacion":"https://…","notas":"…"}
        nivel = sistema | contenedor | componente | libreria   (sin declararlo, contenedor)
        `dentroDe` es el slug del contenedor: una librería o un componente cuelga de él
  bitacora-api editar-pieza <slug>          {"responsabilidad":"…"} · {"sumarAlias":["el CMS"]}
                                            · {"nivel":"libreria","dentroDe":"engine"} la mete adentro
                                            · {"dentroDe":""} la saca (la cadena vacía borra el campo)
  bitacora-api anotar-fuente                {"nombre":"…","queEs":"…","clase":"hoja","procedencia":"google-sheets",
                                             "producidaPor":"Fran McCann","lado":"cliente","fecha":"2026-09-08",
                                             "vigencia":"viva","url":"https://…","ref":"<doc-id>","tags":["algolia"],"nota":"…"}
        clase = documento | hoja | canal | tablero | diseno | pagina | anuncios (la cuenta de Meta; la biblioteca a mano, crear-stock)
        procedencia = google-sheets | google-docs | slack | jira | figma | miro | email | drive | mano | meta
        lado = cliente | equipo | nuestro | proveedor      vigencia = viva | fechada
        `fecha` es la DE la fuente: cuándo la produjo su autor, no cuándo la anotaste
  bitacora-api editar-fuente <slug>         {"fecha":"2026-09-09"} · {"sumarTags":["plp-taxonomia"]}
                                            · {"superadaPor":"attribute-register"} la marca reemplazada
                                            · {"superadaPor":""} la desmarca (la cadena vacía borra el campo)
  bitacora-api sincronizada <slug> <archivo> [fecha]
        sube la copia, calcula su huella y estampa el espejo — con la fecha, mueve la de la fuente
  bitacora-api refrescar [slug]             sin slug las que esperan refresco; con slug esa. Sheets y Docs por su export
                                            público (sin credencial: compartido por enlace); la de bitácora, volviéndola a
                                            llevar; la de meta, tomando su stock donde está la credencial; las demás, por su skill
  bitacora-api anuncios-meta <slug>         el stock de anuncios de la fuente meta, con la cuenta de su `ref` (act_…):
        lista cada anuncio por la Marketing API, los junta por creativo —el anuncio es el creativo, y cada anuncio de Meta
        un uso suyo con su campaña, sus mercados, su objetivo, su estado y las cifras de toda su vida, con las vistas de
        tres segundos y los cuartos del video—, sube la miniatura de cada vista previa nueva y rehace la vista previa entera
        de antes (hecha con ffmpeg; en un anuncio de imagen, la vista previa bajada sube además como su medio; sin
        ffmpeg, la vista previa entera, con el aviso; el medio y las miniaturas que ya están se conservan) y el video que encuentra en el repo con el nombre que se subió a Meta, y guarda el stock, con lo subido a mano intacto (PUT /api/fuentes/<slug>/anuncios; 400
        stockFueraDeMeta · stockFueraDeLaBiblioteca · archivoAjeno). La fuente se anota una vez con anotar-fuente, procedencia meta y clase anuncios
  bitacora-api anuncios <slug>              el stock, del más nuevo al más viejo (GET /api/fuentes/<slug>/anuncios):
        {slug, sincronizadoAt, anuncios:[{id, origen, formato, creado, vistaPrevia, medio, nombre, texto, marca, enlace,
        personaje, duracion, proporcion, archivos, de, parte, tipo, estado, motor, etiquetas, detalle, usos:[{id, donde, conjunto, mercados, objetivo, estado,
        creado, resultado:{indicador, cantidad, costo}, impresiones, alcance, clics, gasto, moneda, vistas3s,
        cuartos, enlace}]}]} — lo que se lee para curar su lectura
  bitacora-api stock                        las bibliotecas del stock del proyecto (GET /api/stock):
        [{slug, nombre, clase: anuncios|assets, procedencia, tags, anuncios: <cuántos>, portada?, sincronizadoAt?}]
  bitacora-api enlace <pieza> [biblioteca]  el enlace para publicar afuera cada formato de una pieza del stock
        (GET /api/stock/enlace?pieza=<id | nombre | ruta del medio>&biblioteca=<slug>):
        {biblioteca, raiz, piezas:[{id, nombre?, formato, tipo?, parte?, proporcion?, duracion?, enlace?, portada?, texto?}]}
        — la raíz de la pieza, a la que se sube por `de`, y cada pieza que cuelga de ella. `enlace` es
        <servidor>/adjunto/<ruta del medio>?p=<proyecto>&f=<firma>: entrega el archivo mismo, sin sesión, con su tipo, su
        largo y los tramos que pide quien lo baja, mientras la pieza siga en el stock; `portada`, lo mismo para su vista
        previa. Entrega imagen, video, audio y pdf (el pdf, como descarga): la pieza cuyo archivo es de otra clase —un .svg, un
        .html— va sin ese campo, y sinEnlace dice por qué. 404 piezaInexistente · 400 piezaAmbigua (pedila por su id, con la
        biblioteca cuando el id se repite)
  bitacora-api crear-stock                  {"slug":"videos-de-devie","nombre":"Videos de Devie","clase":"assets","tags":["comercial"]}
        crea una biblioteca del stock (POST /api/fuentes): `clase` anuncios —los creativos terminados con sus datos de
        Meta— o assets —las partes de un personaje: sus videos, variantes y pedacitos—; completa procedencia mano, lado
        nuestro, vigencia fechada, la fecha de hoy, el proyecto como productor y el español. Se llena con sumar-anuncio
  bitacora-api sumar-anuncio <slug> [--vista-previa <imagen>] [--medio <video|imagen|audio|pdf>]   < el anuncio en JSON
        suma un anuncio de origen mano a una biblioteca del stock —de clase anuncios o assets: un reel, una historia, un video de
        «Videos de <Personaje>», una imagen o una voz de su inventario, el de un competidor en «Anuncios de referencia»—, o
        reemplaza el de su mismo id (que conserva el nombre de los archivos y hasta una hora puede verse el viejo en un
        navegador que ya lo tenía: un archivo que cambió se suma con otro id o se sube con otro nombre):
        {"id","formato":"imagen|video|carrusel|reel|historia|audio|documento","creado":"<instante ISO>","texto","marca","enlace",
        "personaje","de":"<id de la pieza>","parte":"variante|pedacito",
        "tipo":"<qué es: clip, keyframe, voz, pieza-final…>","estado":"<en qué quedó: aprobado, variante, descartado…>",
        "motor":"<con qué se hizo>","etiquetas":["…"],"detalle":{…lo que las herramientas leen con jq, hasta 20000 caracteres},"usos":[…]}; tipo y estado van en minúsculas con guiones, con el
        vocabulario de la productora, y la galería filtra por ellos. La extensión de --medio dice qué es: un video (mp4, mov,
        webm, m4v) sube como medio y, con ffmpeg y ffprobe, saca portada (una miniatura), duracion y proporcion;
        una imagen (jpg, jpeg, png, webp) sube como medio y su miniatura de ancho chico, hecha con ffmpeg sobre fondo
        blanco, como vista previa —la grilla de la galería muestra la miniatura y el diálogo abre el original—, y saca la proporcion; sin ffmpeg
        sube como su propia vista previa, sin medio, y lo avisa; un audio (mp3, wav, m4a) sube como medio
        y saca la duracion; un documento (pdf) sube exacto como medio y su primera hoja, hecha miniatura con sips o pdftoppm y ffmpeg,
        como vista previa. Los cuatro suman archivos; un anuncio de Meta que pautó uno de esos archivos le suma sus usos
        (400 stockFueraDeLaBiblioteca · archivoAjeno · anuncioDeMeta · bibliotecaLlena: el stock entero de la biblioteca pasó
        su tope en bytes: se sacan piezas que ya no se usan o se parte en dos bibliotecas · 409 stockCambiado: otra escritura
        ganó tres veces seguidas: se repite el pedido una sola vez, y con un segundo 409 se frena y se avisa)
  bitacora-api sacar-anuncio <slug> <id>    saca un anuncio de origen mano con sus archivos (400 anuncioDeMeta · 409 stockCambiado)
  bitacora-api editar-anuncio <slug> <id>   {"estado":"aprobado"} · {"detalle":{"entra":1.2,"sale":3.8},"etiquetas":["habla","mudo"],"motor":null}
        (PATCH /api/fuentes/<slug>/anuncios/<id>; el JSON va como tercer argumento o por stdin) cambia de la pieza
        vistaPrevia, medio, nombre, texto, tipo, estado, motor, etiquetas, detalle, de y parte: cada campo que llega reemplaza entero al que
        la pieza tenía, así que sumar una etiqueta o una clave del detalle es mandar la lista o el objeto completo, leído
        antes con `buscar-stock … --json` —un campo en null saca la clave; de y parte van juntos—, y deja su id, su formato, su duración, su proporción y sus usos como estaban.
        `vistaPrevia` y `medio` son rutas ya subidas con `fuente=<slug>` y el archivo que la pieza deja de usar sale del
        almacén. Una imagen sin `medio` guarda su original en `vistaPrevia`: su miniatura nueva va con el original como
        medio en el mismo parche, {"vistaPrevia":"<ruta de la miniatura>","medio":"<su vistaPrevia de ahora>"}; el video
        cambia su portada con {"vistaPrevia":"<ruta>"}. Contesta lo que el alta más la pieza fundida en `anuncio`
        (404 de la fuente o de la pieza · 400 stockFueraDeLaBiblioteca · anuncioDeMeta · archivoAjeno · originalSinMedio:
        la imagen sin medio perdería su original · bibliotecaLlena · 409 stockCambiado)
  bitacora-api editar-anuncios <slug>       {"piezas":[{"id":"gesto-baile","estado":"aprobado"},{"id":"gesto-saludo","detalle":{…}}]}
        (PATCH /api/fuentes/<slug>/anuncios) la misma fusión para varias piezas en un pedido y una sola escritura de la
        biblioteca, cuando una carga o una corrección toca varias. Cobra todo antes de escribir: los ids que faltan (404)
        y los de Meta (400 anuncioDeMeta) vienen nombrados y la tanda no escribe nada. Cada campo reemplaza entero al de la
        pieza, `detalle` y `etiquetas` incluidos, y `vistaPrevia` y `medio` cambian los archivos con la regla del parche de una
        pieza, originalSinMedio incluido. Contesta lo que el alta más `parcheadas`: cuántas piezas fundió
  bitacora-api mover-anuncios <slug> <destino> <id>…
        (POST /api/fuentes/<slug>/anuncios/mover) mueve las piezas a otra biblioteca del mismo proyecto, con sus archivos y
        sin copiar bytes: se usa cuando una pieza quedó en la biblioteca equivocada. Cobra todo antes de escribir y nombra
        los ids: la biblioteca o el id que faltan (404) y, con 400, una pieza de Meta (anuncioDeMeta), un id que el destino
        tiene con otra pieza (anuncioYaEnElDestino), un archivo que otra pieza de la biblioteca sigue usando
        (archivoCompartido), una ruta que el destino ya ocupa (rutaOcupada), el mismo destino (mismaBiblioteca) o el stock
        entero pasado de su tope (bibliotecaLlena); 409 stockCambiado se repite una sola vez. El mismo pedido repetido
        después de un corte termina el trabajo: la pieza a medio mover se completa y la ya movida se cuenta. Contesta
        `movidas`, `yaMovidas`, `huerfanas` —los ids cuyo `de` quedó en la otra biblioteca: la pieza movida sin su madre, o
        la que se quedó sin la suya— y `origen` y `destino`, cada uno con su cuenta
  bitacora-api sumar-anuncios <slug>        < {"piezas":[{"id","formato","creado","vistaPrevia","medio",…}, …]}
        suma varias piezas a una biblioteca en un pedido y UNA escritura —una carga de muchas piezas—: cada pieza lleva los
        campos de sumar-anuncio y sus archivos ya subidos con `adjuntar … fuente=<slug>` (las rutas, en vistaPrevia y medio);
        hasta 5000 piezas, cada id una vez (400 si se repite); cuando la biblioteca ya tiene alguno de los ids, 400
        anunciosYaEstan los lista y no escribe nada: se repite con solo las nuevas · 400 archivoAjeno · bibliotecaLlena ·
        409 stockCambiado (se repite el pedido una sola vez); contesta `sumadas` con cuántas entraron
  bitacora-api buscar-stock <biblioteca> [término…] [--tipo t] [--estado e] [--formato f] [--de id] [--json]
        busca sobre lo que trae `anuncios`: los términos se suman con AND, por subcadena y sin acentos ni mayúsculas, contra
        id, nombre, tipo, estado, de, texto, motor, etiquetas y los valores del detalle; los filtros piden el valor entero. Sin términos ni filtros,
        las piezas por tipo; con resultados, un renglón por pieza —ícono del estado, tipo, duración, id y primera línea del
        texto— con la ruta de su medio para `bajar` y el resto del texto con ⚠; con --json, las piezas que pasan, enteras
  bitacora-api curar <slug> <huella>        < «# Lo que dice» · «# Qué cambió» (cuando reemplaza a otra) · «# Lo que choca»
        la lectura curada sobre la copia de esa huella; la anterior queda guardada y queda vieja cuando la copia cambia
        (400 lecturaSobreOtraCopia · lecturaSinCopia · lecturaDeLaPieza para la fuente de un análisis · lecturaIncompleta · seccionLarga)
  bitacora-api llevar-a-fuentes <id> [--tags a,b]
        el análisis del dueño entra a Fuentes con la voz `dueno`, viva, y la sigue cuando se reescribe (403 vozDelDueno
        para otra llave; 400 fuenteDeAnalisis para otra pieza); sin --tags, las que tenía o las áreas del análisis
  bitacora-api seccion                      {"tipo":"archivo","nombre":"…","nota":"…"}
  bitacora-api editar-seccion <slug>        {"resumen":"…"} · {"tipo":"fuente"}
  bitacora-api escribir-estado <area>       {"cuerpo":{"es":"# Qué es\n…\n# El mapa\n…"},
                                             "hito":"…","plan":"<id>","objetivo":"<id>","diagramas":[…],
                                             "sinRefrescar":[{"fuente":"<slug>","porque":"<qué lo impide, en una línea>"}]}
        toma la FOTO nueva de la definición del área, cuando un objetivo logrado cambió ese mundo o cambió una de sus
        fuentes, escrita ENTERA sobre la vigente (`estado <area>`) y con las fuentes vivas del área al día (`refrescar`;
        la que no se puede, en sinRefrescar): el mundo del área de lo amplio a lo específico, cada sección en su techo
        —Qué es 500, la sexta de harness, QA y SEO 1200 después de Qué es, El mapa 400 sin el dibujo— y la foto entera en la suma (las tablas cuentan
        como texto; los dibujos, no); el hito que la produjo, el plan firmado cuando fue uno y el objetivo logrado
        que la motivó cuando lo hubo (los dos juntos valen; la página enlaza cada uno); la foto anterior queda
        como historia y se recorre con «Anterior». El camino vive en el objetivo: con `caminos` cerrada, una foto con
        «En vuelo», «Lo que sigue» o «Lo que espera de otros» contesta 400 caminoEnElArea; mientras está pendiente, la
        foto escrita con la forma de antes se toma y se corrige con ella (cada una 600; con planes o gestiones abiertas en el área,
        «Lo que sigue» con su dibujo de etapas y por etapa su checklist, `- [ ] [Título](enlace) — avanza cuando …`,
        en 300 sin los ítems). Mientras `definicion` está pendiente, la foto con «Dónde estamos» y sin «Qué es» paga
        esa entrada; con `definicion` cerrada, la que la trae contesta 400 entradaDeAntes nombrando «Qué es»
  bitacora-api editar-estado <area>         {"cuerpo":…} · {"hito":"…"} · {"objetivo":"<id>"} · {"traduccion":{"idioma":"en","cuerpo":"…","hash":"…"},"diagramas":[…]}
        corrige la foto vigente sin abrir versión, con la forma en que se escribió mientras `caminos` está pendiente
  bitacora-api escribir-instrucciones       < instrucciones.md   (el markdown entero por stdin; reemplaza; crea la sección la primera vez)
  bitacora-api escribir-dominio             < dominio.md          (el negocio del cliente, con sus palabras; reemplaza)
        las dos aceptan · --json < {"cuerpo":{"es":"…","en":"…"},"queEs":"…"}   (en dos idiomas)
  bitacora-api definir                      {"termino":"…","definicion":"…"}  (o una lista)
  bitacora-api anotar-acceso                {"nombre":"Engine API","url":"https://…","nota":"staging"}
                                            · con qué se entra: {"usuario":"…","clave":"…"}
  bitacora-api review                       {"titulo":"<título del PR>","pr":"…","cuerpo":"…","publicar":true}
  bitacora-api review <doc.md> --pr <owner/repo#n> [--traduccion <doc.en.md>] [--hallazgos <hallazgos.json>] [--commit <sha>]
        con --traduccion la otra capa nace sellada en el mismo acto; con --commit, el commit que revisó la última vuelta
        queda en su ficha, y la ronda siguiente revisa desde él; con --hallazgos viaja lo que encontró, cada uno con su suerte:
        [{"tipo":"fix","accion":"1","clase":"<kebab, la misma en cada review>","titulo":"<el título corto de su encabezado>","rule":"…","archivo":"…",
          "peldano":"encargo|bien-de-entrada|mecanico|review","grosero":false,"suerte":"aplicado","commit":"<sha>"},
         {"tipo":"ask","accion":"4","titulo":"…","contexto":"…","opciones":[{"nombre":"…","implica":"…"},{"nombre":"…","implica":"…"}],
          "recomiendo":0,"porque":"…","suerte":"diferido"}]
        suertes: aplicado (+commit: el FIX de la PR propia, va a harness) · diferido (el ASK de la PR propia, va a nit)
                 · al-autor (la PR de otro autor: lo grosero y el ASK) · para-harness (el FIX de estilo en la PR de otro autor)
                 · no-se-sostiene (+porque: la verificación refutó el bloqueante) · plan (+plan) · descartado (+porque)
        grosero: el FIX con su fila Bloqueante (bug · contrato · seguridad · integridad); sin ella es estilo
        el ASK trae qué hacer y su contexto; sus opciones y su posición son opcionales y ayudan a quien lo lee en nit
        cada FIX y cada ASK del plan de acción trae su suerte (400 hallazgosSinSuerte)
        la respuesta cuenta cuántos cayeron en cada acumulador (hallazgos.porBandeja); la repetición de una clase se lee en `hallazgos`
  bitacora-api hallazgos [clase]            las clases de FIX a lo largo de las reviews: sus reviews, sus peldaños, sus suertes y si se repite (seRepite)
  bitacora-api hallazgos --bandeja <nit|harness> [--review <slug>]
        lo que junta cada acumulador, con su id: nit (lo que puede esperar: cada ASK) · harness (todo lo que el proceso aprendió: cada FIX)
        los procesa la sesión que abre /nit o /harness
  bitacora-api harness [--cuentas] [--desde <fecha>] [--version <plugin>@<x.y.z>]
        el reporte de harness: la bandeja harness, las filas abiertas del área Harness y las clases de FIX,
        cada cosa con su enlace · --cuentas: un reporte por llave de la
        máquina, cada uno con su `cuenta` (la llave que no contesta va a stderr, y sin ninguna que conteste sale
        con 1) · --desde 2026-10-07: lo que llegó o se movió después, el cursor con que el centro lee lo nuevo ·
        --version bitacora@4.122.0: los hallazgos y las filas escritos con esa versión del plugin o una posterior
  bitacora-api hallazgo <id> ['{"suerte":"…"}']   uno entero con su historia; con el JSON le da su suerte:
        {"suerte":"plan","plan":"<id>"} · {"suerte":"diferido"} · {"suerte":"no-se-sostiene","porque":"…"} · {"suerte":"descartado","porque":"…"}
        · {"suerte":"aplicado","commit":"<sha>"} (el FIX que se hizo en la rama)
  bitacora-api review <archivo.md> --pr <owner/repo#n> [--titulo «…»] [--publicar [--contrasena <…>]] [--escrito-en <idioma>]
                                             (el documento de /review tal cual; --publicar lo pone afuera y contesta
                                              publica.paraMandar: el enlace y su contraseña, lo que se manda;
                                              sus bloques d2 se compilan acá con d2, y sin d2 en la máquina los dibuja la puerta)
  bitacora-api rato (dueño)                 {"tarea":"…","reloj":"1:30"}   (el banco de horas)
                                            · la fila entera: {"tareaEn":"la fila en inglés, la que se carga","epica":"<el nombre de su épica>",
                                              "jira":{"clave":"<clave del ticket>","url":"…"}} — las instrucciones del tenant dicen cuáles van siempre
                                            · de dónde salió: {"plan":"<id del plan>","pr":"https://…/pull/12"} — el banco lo enlaza
                                              con su PR, su plan y su review (el plan presta a su rato la PR y la review de su ficha, y le copia la épica al escribirlo)
  bitacora-api informes (dueño)             los informes de horas del proyecto, un mes por renglón, con su enlace
  bitacora-api informe <AAAA-MM> [archivo.json] (dueño)   sin archivo lo lee; con archivo lo sube entero y contesta sus totales
                                            (lo arma /reportHours al cerrar el mes; la página lo calcula y lo dibuja en los dos idiomas)
  bitacora-api mover-rato <id> (dueño)      {"estado":"en-holded"} · {"epica":"<otro nombre>"} · {"jira":{"clave":"…","url":"…"}}
                                            · {"plan":"<id>","pr":"…"} (null lo saca; el plan le pone también la épica de su ficha)
  bitacora-api guardar-documento            el documento entero
  bitacora-api traducir                     {"linea":"…","slug":"…","idioma":"en","cuerpo":"…","hash":"…"}
  bitacora-api traducir                     {"tipo":"hilo","llave":"…","idioma":"en","campos":{…},"huella":"…"}
                                            (traduce desde el `escritoEn` del documento)
                                            (acepta linea|seccion|flujo, los nombres que da la cola)
  bitacora-api mudar-documento <linea|seccion|flujo> <contenedor> <slug>   {"lineaSlug":"otra"}

Poner una pieza afuera — se lee sin cuenta, con su contraseña, y nada más que esa pieza (dueño):
  bitacora-api publicar <subarea> <slug>       → devuelve `enlace`, `contrasena` y `paraMandar` (los dos juntos, para pegar)
  bitacora-api publicar objetivo <id>       (un objetivo: abre afuera en /publico/<proyecto>/objetivo/<id>)
  bitacora-api publicar analisis <id>       (un análisis: abre afuera en /publico/<proyecto>/analisis/<id>)
  bitacora-api publicar <seccion>           (una review: es una sección de un solo documento)
  bitacora-api publicar … --contrasena <…>  (la que quieras, 6 caracteres o más; sin el flag conserva la suya o recibe la de la casa)
  bitacora-api publicar … --idioma <es|en>  (uno de los del proyecto: el enlace abre esa capa sola; sin el flag conserva
                                             el suyo o sale en la capa de afuera de hoy)
  bitacora-api publicar objetivo <id> --idioma en
                                            (el objetivo abre también cada pieza que lo persigue, con su contraseña:
                                             `piezas` las lista y `sinCapa` dice cuáles se leen en su original)
  bitacora-api publicar-informe <AAAA-MM> [--contrasena <…>] [--idioma <…>]
                                            (el informe de horas del mes; privado-informe lo trae adentro)
  bitacora-api publicar-estado <área> [--contrasena <…>] [--idioma <…>]
                                            (la definición del área: la foto vigente y sus anteriores; privado-estado lo trae adentro)
  bitacora-api publicar <linea|seccion|flujo> <contenedor> <slug>
                                            (la forma explícita: la sección con varios documentos
                                             o con archivos propios, y el texto de un flujo)
  bitacora-api privado <subarea> <slug>        (la trae de vuelta adentro, con las mismas formas)
                                            publicar abre también los archivos que ese texto muestra
                                            —las capturas, el PDF que un client-report entregó—, y privado los cierra

Archivos y bajas (borrar es del dueño):
  bitacora-api adjuntar <archivo> linea=<slug> [queEs="…"] [reemplazar=1]
                                             (sube directo al almacén como capturar —pide la dirección, sube y confirma— y contesta la ruta;
                                             el que pasa el tope del almacén rebota antes de viajar, con su peso y el tope)
  bitacora-api borrar /api/lineas/<slug>     (se niega si todavía cuelga algo)
  bitacora-api borrar /api/areas/<slug>      (se niega si alguna sub-área vive ahí)
  bitacora-api borrar /api/enlaces/<slug>    (saca un acceso de la columna)
  bitacora-api pendientes                    (sube lo que quedó sin red)

El alta y la renovación de la llave:
  bitacora-api alta <código>                 (canjea el código del email por la llave y la guarda)
  bitacora-api renovar                       (la llave vence sola: esto manda el código nuevo a tu email)

El MCP, para el agente de un compañero y para el del dueño:
  bitacora-api mcp                           (registra en Claude Code el MCP «bitacora-<proyecto>» con tu llave: su
                                             herramienta objetivos_abiertos sirve los objetivos abiertos con sus planes,
                                             bugs, gestiones y fuentes; `alta` lo vuelve a registrar al rotar la llave)
  bitacora-api mcp --dueno                   (registra en Claude Code el MCP «bitacora» del dueño, por OAuth: todos sus
                                             proyectos, para leer y escribir; se autoriza con /mcp desde la sesión)
USO
  exit 1
  ;;
esac
