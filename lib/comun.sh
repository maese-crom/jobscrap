# shellcheck shell=bash
# Utilidades comunes. Requiere que bin/js haya definido $RAIZ y cargado config/ajustes.env.

# --- Mensajes (a stderr, para no ensuciar las tuberías) ---
if [ -t 2 ]; then
  _G=$'\033[2m' _V=$'\033[32m' _R=$'\033[31m' _A=$'\033[33m' _N=$'\033[1m' _0=$'\033[0m'
else
  _G='' _V='' _R='' _A='' _N='' _0=''
fi
log()   { printf '%s%s%s\n' "$_G" "$*" "$_0" >&2; }
info()  { printf '%s\n' "$*" >&2; }
ok()    { printf '%s✓%s %s\n' "$_V" "$_0" "$*" >&2; }
aviso() { printf '%s⚠ %s%s\n' "$_A" "$*" "$_0" >&2; }
error() { printf '%s✗ %s%s\n' "$_R" "$*" "$_0" >&2; }
morir() { error "$*"; exit 1; }

requiere() {
  local c
  for c in "$@"; do command -v "$c" >/dev/null 2>&1 || morir "Falta el comando «${c}»"; done
}

# --- HTTP ---
# get URL [salida]: descarga a stdout (o a un archivo) y devuelve error si el código no es 2xx.
get() {
  local url=$1 out=${2:-} tmp code
  tmp=$(mktemp)
  code=$(curl -s -L --compressed -A "$UA" -m 40 --retry 2 --retry-delay 3 \
    -H 'Accept-Language: en-US,en;q=0.9' -o "$tmp" -w '%{http_code}' "$url") || { rm -f "$tmp"; return 1; }
  if [[ $code != 2* ]]; then rm -f "$tmp"; log "  HTTP $code en $url"; return 1; fi
  if [ -n "$out" ]; then mv "$tmp" "$out"; else cat "$tmp"; rm -f "$tmp"; fi
}

# get_json URL: como get, pero con Accept: application/json.
get_json() {
  local url=$1 tmp code
  tmp=$(mktemp)
  code=$(curl -s -L --compressed -A "$UA" -m 40 --retry 2 --retry-delay 3 \
    -H 'Accept: application/json' -o "$tmp" -w '%{http_code}' "$url") || { rm -f "$tmp"; return 1; }
  if [[ $code == 2* ]]; then cat "$tmp"; rm -f "$tmp"; else rm -f "$tmp"; log "  HTTP $code en $url"; return 1; fi
}

# --- Texto ---
# html_a_texto: HTML (stdin) → texto plano con saltos de línea razonables y entidades decodificadas.
html_a_texto() {
  perl -CSD -Mutf8 -MHTML::Entities -0777 -pe '
    s{<(script|style|noscript|svg)\b.*?</\1>}{ }gsi;
    s{<br\s*/?>}{\n}gi;
    s{</(p|div|li|h[1-6]|tr|ul|ol|section|article)>}{\n}gi;
    s{<li\b[^>]*>}{• }gi;
    s{<[^>]+>}{}g;
    $_ = decode_entities($_);
    s{\x{a0}}{ }g;
    s{[ \t]+}{ }g;
    s{\n[ \t]+}{\n}g;
    s{\n{3,}}{\n\n}g;
    s{^\s+|\s+$}{}g;
  '
}

# next_data: extrae el JSON de <script id="__NEXT_DATA__"> de una página Next.js (stdin).
next_data() {
  perl -0777 -ne 'print $1 if /<script id="__NEXT_DATA__"[^>]*>(.*?)<\/script>/s'
}

# a_slug "Texto Con Ácentos" → texto-con-acentos
a_slug() {
  printf '%s' "$*" | perl -CSD -Mutf8 -pe '
    tr/áàäâãåÁÀÄÂÃÅéèëêÉÈËÊíìïîÍÌÏÎóòöôõÓÒÖÔÕúùüûÚÙÜÛýÝñÑçÇ/aaaaaaaaaaaaeeeeeeeeiiiiiiiioooooooooouuuuuuuuyynncc/;
    s/þ/th/g; s/Þ/th/g; s/ð/d/g; s/Ð/d/g; s/æ/ae/g; s/Æ/ae/g; s/ø/o/g; s/Ø/o/g;
    $_ = lc; s/[^a-z0-9]+/-/g; s/^-+|-+$//g; $_ = substr($_, 0, 60);
  '
}

# sql_txt 'texto' → 'texto' con comillas simples escapadas, listo para meter en SQL.
sql_txt() { local q="'"; printf "'%s'" "${1//$q/$q$q}"; }

# --- Navegador para PDF ---
navegador_pdf() {
  if [ -n "${NAVEGADOR:-}" ]; then printf '%s' "$NAVEGADOR"; return; fi
  local c
  for c in "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
           "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser" \
           "/Applications/Chromium.app/Contents/MacOS/Chromium" \
           "$(command -v google-chrome 2>/dev/null)" "$(command -v chromium 2>/dev/null)" \
           "$(command -v chromium-browser 2>/dev/null)" "$(command -v brave-browser 2>/dev/null)"; do
    [ -n "$c" ] && [ -x "$c" ] && { printf '%s' "$c"; return; }
  done
  # Último recurso: el Chromium que descarga Playwright (make instalar lo deja puesto).
  c=$(ls -d "$HOME"/Library/Caches/ms-playwright/chromium-*/chrome-mac*/*.app/Contents/MacOS/* \
            "$HOME"/.cache/ms-playwright/chromium-*/chrome-linux*/chrome 2>/dev/null | tail -1)
  [ -n "$c" ] && { printf '%s' "$c"; return; }
  return 1
}

# html_a_pdf entrada.html salida.pdf
html_a_pdf() {
  local html=$1 pdf=$2 nav
  nav=$(navegador_pdf) || morir "No encuentro Chrome, Brave ni Chromium para generar PDFs"
  # En CI (GitHub Actions define CI=true) el sandbox de Chrome puede fallar en Ubuntu 24.04: solo ahí se quita
  "$nav" --headless --disable-gpu --no-pdf-header-footer --virtual-time-budget=5000 ${CI:+--no-sandbox} \
    --print-to-pdf="$pdf" "file://$(cd "$(dirname "$html")" && pwd)/$(basename "$html")" >/dev/null 2>&1
  [ -s "$pdf" ] || morir "No se ha generado $pdf"
}

# abrir_archivo RUTA|URL...: abre con la aplicación por defecto (macOS o Linux)
abrir_archivo() {
  if command -v open >/dev/null 2>&1 && [ "$(uname)" = Darwin ]; then open "$@"
  elif command -v xdg-open >/dev/null 2>&1; then for f in "$@"; do xdg-open "$f" >/dev/null 2>&1 & done
  else info "Ábrelo tú: $*"; fi
}

# huella_archivo RUTA → suma de comprobación (vale en macOS y Linux)
huella_archivo() { cksum < "$1" | awk '{print $1 "-" $2}'; }

paginas_pdf() { pdfinfo "$1" 2>/dev/null | awk '/^Pages:/{print $2}'; }

# --- Datos personales ---------------------------------------------------------------------------
# config/perfil.env, cv/cv.json y cv/carta.json son tuyos y no van a git. Si falta alguno (por ejemplo,
# recién clonado), se usa su versión de ejemplo (*.ejemplo.*, John Doe). JS_EJEMPLO=1 fuerza los de
# ejemplo (lo usa bin/comprobar). Deja en DATOS_EJEMPLO los archivos que faltan.
# CV_JSON y CARTA_JSON los usa lib/cv.sh (shellcheck revisa cada archivo por separado).
# shellcheck disable=SC2034
datos_personales() {
  PERFIL_ENV="$RAIZ/config/perfil.env"
  CV_JSON="$RAIZ/cv/cv.json"
  CARTA_JSON="$RAIZ/cv/carta.json"
  DATOS_EJEMPLO=""
  local v real
  for v in PERFIL_ENV CV_JSON CARTA_JSON; do
    real=${!v}
    if [ "${JS_EJEMPLO:-0}" = 1 ] || [ ! -f "$real" ]; then
      printf -v "$v" '%s' "${real%.*}.ejemplo.${real##*.}"
      DATOS_EJEMPLO+="${real#"$RAIZ"/} "
    fi
  done
  export JS_PERFIL="$PERFIL_ENV"   # para Node (node/lib/comun.mjs)
}

aviso_ejemplo() {
  [ -z "$DATOS_EJEMPLO" ] && return 0
  aviso "Datos de EJEMPLO (John Doe): faltan ${DATOS_EJEMPLO}— cópialos desde su *.ejemplo.* y pon los tuyos"
}

# perfil_valor CLAVE → su valor en perfil.env (mismo formato que lee Node)
perfil_valor() { perl -sne 'print $1 if /^\s*\Q$k\E\s*=\s*"?(.*?)"?\s*$/' -- -k="$1" "$PERFIL_ENV"; }
