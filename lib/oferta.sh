# shellcheck shell=bash
# Añadir una oferta suelta a partir de su URL (cualquier web o ATS).

# _jsonld: HTML (stdin) → primer objeto JobPosting de los <script type="application/ld+json">
_jsonld() {
  perl -0777 -ne 'while (/<script[^>]*application\/ld\+json[^>]*>(.*?)<\/script>/sgi) { print "$1\n\x1e" }' |
    awk 'BEGIN{RS="\x1e"} NF' |
    jq -c 'if type == "array" then .[] else . end | (."@graph"? // .) | if type == "array" then .[] else . end
           | select((."@type"? // "") | tostring | test("JobPosting"))' 2>/dev/null | head -1
}

# oferta_desde_url URL → NDJSON de una oferta (fuente «manual», salvo que encaje con una fuente conocida)
oferta_desde_url() {
  local url=$1 p html ld s id
  p=$(plataforma_url "$url")
  case "$p" in
    alfred)
      s=$(printf '%s' "$url" | sed -E 's#.*/(starf|application)/([^/?#]+).*#\2#')
      get "https://alfred.is/starf/$s" | next_data | jq -c --arg s "$s" '
        .props.pageProps.initialJobData.job | {
          id: "alfred:\(.id)", fuente: "alfred", empresa: .brand.name, titulo: .title, ubicacion: "Iceland",
          url: "https://alfred.is/starf/\($s)",
          url_aplicar: (if .applyType == "EXTERNAL" and .applyWeb then .applyWeb else "https://alfred.is/starf/\($s)" end),
          plataforma: (if .applyType == "EXTERNAL" and .applyWeb then "" else "alfred" end),
          publicada: ((.published // "")[0:10]), plazo: ((.deadline // "")[0:10]),
          idioma: ("alfred-idiomas:" + ((.languages // []) | map("\(.languageName):\(if .required then "Nauðsyn" else "Kostur" end)(\(.skillName))") | join(","))),
          descripcion: ((.bodyhtml // .description // "") + ([.customSections[]? | "<h3>\(.title // "")</h3>\(.content // "")"] | join("")))
        }'
      return ;;
    umsokn)
      s=$(printf '%s' "$url" | sed -E 's#https?://([^.]+)\.umsokn\.is.*#\1#')
      id=$(printf '%s' "$url" | sed -E 's#.*/(en|is)/([0-9]+).*#\2#')
      html=$(get "https://$s.umsokn.is/en/$id")
      jq -nc --arg s "$s" --arg id "$id" --arg t "$(printf '%s' "$html" | perl -0777 -ne 'print $1 if /<title>(.*?)\s*-\s*Recruiting web<\/title>/s')" \
        --arg d "$(printf '%s' "$html" | _umsokn_texto)" '{
          id: "umsokn:\($s):\($id)", fuente: "umsokn", empresa: $s, titulo: $t, ubicacion: "Iceland",
          url: "https://\($s).umsokn.is/en/\($id)", url_aplicar: "https://\($s).umsokn.is/en/\($id)/apply",
          plataforma: "umsokn", publicada: "", plazo: "", idioma: "", descripcion: $d }'
      return ;;
    50skills)
      s=$(printf '%s' "$url" | sed -E 's#https?://[^/]+/([^/]+)/.*#\1#')
      id=$(printf '%s' "$url" | grep -oE '/[0-9]+(/apply)?/?$' | grep -oE '[0-9]+')
      get_json "https://static-jobs-api.50skills.app/public/$s/jobs.json" | jq -c --arg s "$s" --arg id "$id" '
        .[] | select((.id | tostring) == $id) |
        ((.languages // []) | (map(select(.language == "en"))[0] // .[0])) as $l | {
          id: "50skills:\($s):\(.id)", fuente: "50skills", empresa: .companyFullName, titulo: $l.title, ubicacion: "Iceland",
          url: "https://jobs.50skills.com/\($s)/\($l.language)/\(.id)",
          url_aplicar: "https://ui-jobs.50skills.app/\($s)/\($l.language)/\(.id)/apply",
          plataforma: "50skills", publicada: "", plazo: (.deadline // ""), idioma: ("50skills:" + ([.languages[].language] | join(","))),
          descripcion: (($l.shortDescriptionHtml // "") + "\n" + ($l.description // "")) }'
      return ;;
    linkedin)
      [ "${LINKEDIN:-0}" = 1 ] || morir "LinkedIn está desactivado (LINKEDIN=0): se activa con LINKEDIN=1 en config/local.env"
      id=$(printf '%s' "$url" | grep -oE '(currentJobId=|/view/)[0-9]+' | grep -oE '[0-9]+' | head -1)
      node "$RAIZ/node/linkedin-buscar.mjs" --oferta "$id" --perfil "$RAIZ/data/navegador"
      return ;;
  esac
  # Genérico: JSON-LD JobPosting (Greenhouse, Lever, Teamtailor, Workable, Workday, BambooHR...) o el texto de la página.
  html=$(get "$url") || morir "No puedo descargar $url"
  ld=$(printf '%s' "$html" | _jsonld)
  if [ -n "$ld" ]; then
    printf '%s' "$ld" | jq -c --arg url "$url" --arg p "${p:-}" '{
      id: ("manual:" + ($url | sub("^https?://(www\\.)?"; "") | sub("[?#].*$"; "") | sub("/+$"; ""))),
      fuente: "manual", empresa: (.hiringOrganization.name? // .hiringOrganization // ""), titulo: .title,
      ubicacion: ([.jobLocation | if type == "array" then .[] else . end | .address? | objects | .addressLocality, .addressCountry]
                  | map(select(. != null) | if type == "object" then .name else tostring end) | join(" · ")),
      url: $url, url_aplicar: $url, plataforma: $p, publicada: ((.datePosted // "")[0:10]),
      plazo: ((.validThrough // "")[0:10]), idioma: "", descripcion: (.description // "") }'
  else
    jq -nc --arg url "$url" --arg p "${p:-}" \
      --arg t "$(printf '%s' "$html" | perl -0777 -ne 'print $1 if /<title[^>]*>(.*?)<\/title>/si')" \
      --arg d "$(printf '%s' "$html" | html_a_texto | head -c 20000)" '{
        id: ("manual:" + ($url | sub("^https?://(www\\.)?"; "") | sub("[?#].*$"; "") | sub("/+$"; ""))),
        fuente: "manual", empresa: "", titulo: $t, ubicacion: "", url: $url, url_aplicar: $url, plataforma: $p,
        publicada: "", plazo: "", idioma: "", descripcion: $d }'
  fi
}

# importar_url URL → mete la oferta en la base de datos y devuelve su id
importar_url() {
  local url=$1 tmp id
  tmp=$(mktemp)
  oferta_desde_url "$url" | limpiar_ndjson > "$tmp"
  [ -s "$tmp" ] || { rm -f "$tmp"; morir "No he podido leer la oferta de $url"; }
  id=$(jq -r '.id' "$tmp" | head -1)
  db_ingerir "$tmp" "$(date '+%Y-%m-%d %H:%M:%S')"
  rm -f "$tmp"
  puntuar "id=$(sql_txt "$id")"
  printf '%s' "$id"
}
