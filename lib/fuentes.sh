# shellcheck shell=bash
# Fuentes de ofertas. Cada fuente_X escribe en stdout una oferta por línea (NDJSON) con:
#   id fuente empresa titulo ubicacion url url_aplicar plataforma publicada plazo idioma descripcion
# La descripción puede venir en HTML: limpiar_ndjson la pasa a texto después.

# Lo usa bin/js (cmd_scrap) cuando no se dice qué fuentes leer.
# shellcheck disable=SC2034
FUENTES_TODAS="alfred 50skills umsokn greenhouse ashby lever recruitee workable teamtailor bamboohr workday linkedin"

# empresas ATS → líneas «slug<TAB>nombre» de config/empresas.tsv
empresas() {
  awk -F'\t' -v ats="$1" '$0 !~ /^[[:space:]]*(#|$)/ && $1 == ats { print $2 "\t" ($3 == "" ? $2 : $3) }' \
    "$RAIZ/config/empresas.tsv"
}

# _lote DIR PLANTILLA_URL: lee «slug<TAB>nombre» por stdin y descarga en paralelo cada URL
# (la plantilla lleva {} donde va el slug) a DIR/<slug>.out. Deja también DIR/<slug>.nombre.
_lote() {
  local dir=$1 tpl=$2 slug nombre
  rm -rf "$dir"; mkdir -p "$dir"
  while IFS=$'\t' read -r slug nombre; do
    printf '%s' "$nombre" > "$dir/$slug.nombre"
    printf '%s\n' "$slug"
  done | UA="$UA" xargs -P 8 -I{} sh -c '
      code=$(curl -s -L --compressed -A "$UA" -m 30 -H "Accept: application/json" -o "$1/$2.out" -w "%{http_code}" "$3")
      case "$code" in 2*) ;; *) rm -f "$1/$2.out"; echo "  HTTP $code en $3" >&2 ;; esac
    ' _ "$dir" {} "$tpl"
}

# Para cada archivo descargado: ejecuta el filtro jq con $s (slug), $nombre y $ure (regex de ubicación).
_lote_jq() {
  local dir=$1 filtro=$2 f s
  for f in "$dir"/*.out; do
    [ -e "$f" ] || continue
    s=$(basename "$f" .out)
    jq -c --arg s "$s" --arg nombre "$(cat "$dir/$s.nombre" 2>/dev/null)" --arg ure "$UBICACION_RE" "$filtro" "$f" 2>/dev/null ||
      log "  No entiendo la respuesta de $s"
  done
}

# Filtro jq común: solo ofertas de Islandia, Europa o remoto.
JQ_UBICACION='select(((.ubicacion // "") + " " + .titulo) | test($ure; "i"))'

# --- Alfreð ---------------------------------------------------------------
fuente_alfred() {
  local base="https://userapi.alfred.is/api/v2/jobs?page=1&size=2000&translate=false" sinis
  sinis=$(get_json "$base&excludedLanguages=72" | jq -c '[.jobs[].id]') || sinis='[]'
  get_json "$base" | jq -c --argjson sinis "$sinis" '
    .jobs[] | select(.expired != true) |
    (.applyType == "EXTERNAL" and (.applyWeb // "") != "") as $ext |
    {
      id: "alfred:\(.id)", fuente: "alfred", empresa: .brand.name, titulo: .title,
      ubicacion: "Iceland",
      url: "https://alfred.is/starf/\(.slug)",
      url_aplicar: (if $ext then .applyWeb else "https://alfred.is/starf/\(.slug)" end),
      plataforma: (if $ext then "" else "alfred" end),
      publicada: ((.published // "")[0:10]), plazo: ((.deadline // "")[0:10]),
      idioma: ([ (if (.id | IN($sinis[])) then "alfred:sin-islandes" else empty end),
                 (if .originalLanguage then "anuncio:\(.originalLanguage)" else empty end) ] | join(" ")),
      descripcion: (.bodyhtml // .description // "")
    }'
}

# alfred_detalle SLUG → JSON {idiomas, html}: la ficha trae los idiomas y los requisitos (customSections),
# que el listado de la API no incluye.
alfred_detalle() {
  get "https://alfred.is/starf/$1" | next_data | jq -c '
    .props.pageProps.initialJobData.job | {
      idiomas: ((.languages // []) | map("\(.languageName):\(if .required then "Nauðsyn" else "Kostur" end)(\(.skillName))") | join(",")),
      html: ((.bodyhtml // .description // "")
             + ([.customSections[]? | "<h3>\(.title // "")</h3>\(.content // "")"] | join(""))
             + "<p>\(.address.formatted // "")</p>")
    }'
}

# --- 50skills -------------------------------------------------------------
fuente_50skills() {
  local dir="$CACHE/50skills"
  empresas 50skills | _lote "$dir" "https://static-jobs-api.50skills.app/public/{}/jobs.json"
  _lote_jq "$dir" '
    .[] | select(.visibility != "hidden") |
    ((.languages // []) | (map(select(.language == "en"))[0] // .[0])) as $l | select($l != null) |
    {
      id: "50skills:\($s):\(.id)", fuente: "50skills",
      empresa: (if (.companyFullName // "") != "" then .companyFullName else $nombre end),
      titulo: $l.title, ubicacion: "Iceland",
      url: "https://jobs.50skills.com/\($s)/\($l.language)/\(.id)",
      url_aplicar: "https://ui-jobs.50skills.app/\($s)/\($l.language)/\(.id)/apply",
      plataforma: "50skills", publicada: "", plazo: (.deadline // ""),
      idioma: ("50skills:" + ([.languages[].language] | join(","))),
      descripcion: (($l.shortDescriptionHtml // "") + "\n" + ($l.description // ""))
    }'
}

# --- umsokn.is -----------------------------------------------------------------
# Saca el texto del anuncio del payload de Next.js (RCAdvertAdText → $ref → «ref:T<long>,<texto>»).
_umsokn_texto() {
  perl -CSD -MJSON::PP -MEncode -0777 -ne '
    my $all = "";
    while (/self\.__next_f\.push\(\[1,"((?:[^"\\]|\\.)*)"\]\)/g) {
      $all .= JSON::PP->new->allow_nonref->decode("\"$1\"");
    }
    my ($ref) = $all =~ /\\?"RCAdvertAdText\\?":\\?"\$(\w+)/ or exit;
    my $b = Encode::encode("UTF-8", $all);
    if ($b =~ /(?:^|\n)\Q$ref\E:T([0-9a-f]+),/g) {
      print Encode::decode("UTF-8", substr($b, pos($b), hex($1)));
    }'
}

fuente_umsokn() {
  local s nombre html id titulo plazo
  empresas umsokn | while IFS=$'\t' read -r s nombre; do
    html=$(get "https://$s.umsokn.is/en") || continue
    printf '%s' "$html" | perl -CSD -0777 -ne '
        while (/<a[^>]*href="\/en\/(\d+)"[^>]*>(.*?)<\/a>/sg) {
          my ($id, $t) = ($1, $2); $t =~ s/<[^>]+>/\t/g; $t =~ s/\s*\t[\s\t]*/\t/g; $t =~ s/^\t|\t$//g;
          my @p = split /\t/, $t; my ($dl) = $t =~ /(\d\d\.\d\d\.\d{4})/;
          print join("\t", $id, $p[0], $dl // ""), "\n";
        }' | sort -u -t$'\t' -k1,1 |
      while IFS=$'\t' read -r id titulo plazo; do
        [ -n "$plazo" ] && plazo=$(printf '%s' "$plazo" | awk -F. '{print $3"-"$2"-"$1}')
        jq -nc --arg s "$s" --arg nombre "$nombre" --arg id "$id" --arg t "$titulo" --arg dl "$plazo" \
          --arg d "$(get "https://$s.umsokn.is/en/$id" | _umsokn_texto)" '{
            id: "umsokn:\($s):\($id)", fuente: "umsokn", empresa: $nombre, titulo: $t, ubicacion: "Iceland",
            url: "https://\($s).umsokn.is/en/\($id)", url_aplicar: "https://\($s).umsokn.is/en/\($id)/apply",
            plataforma: "umsokn", publicada: "", plazo: $dl, idioma: "", descripcion: $d }'
      done
  done
}

# --- Greenhouse ---------------------------------------------------------------
fuente_greenhouse() {
  local dir="$CACHE/greenhouse"
  empresas greenhouse | _lote "$dir" "https://boards-api.greenhouse.io/v1/boards/{}/jobs?content=true"
  _lote_jq "$dir" '
    .jobs[] | {
      id: "gh:\($s):\(.id)", fuente: "greenhouse", empresa: (if $nombre != "" then $nombre else (.company_name // $s) end),
      titulo: .title, ubicacion: ((.location.name // "") + " " + ([.offices[]?.name] | join(" "))),
      url: .absolute_url, url_aplicar: "https://job-boards.greenhouse.io/\($s)/jobs/\(.id)",
      plataforma: "greenhouse", publicada: ((.first_published // .updated_at // "")[0:10]), plazo: "",
      idioma: "", descripcion: (.content // "")
    } | '"$JQ_UBICACION"
}

# --- Ashby ----------------------------------------------------------------
fuente_ashby() {
  local dir="$CACHE/ashby"
  empresas ashby | _lote "$dir" "https://api.ashbyhq.com/posting-api/job-board/{}"
  _lote_jq "$dir" '
    .jobs[] | select(.isListed != false) | {
      id: "ashby:\($s):\(.id)", fuente: "ashby", empresa: $nombre, titulo: .title,
      ubicacion: ([.location, (.secondaryLocations[]?.location), .address.postalAddress.addressCountry,
                   (if .isRemote then "Remote" else empty end), .workplaceType] | map(select(. != null)) | join(" · ")),
      url: .jobUrl, url_aplicar: (.applyUrl // .jobUrl), plataforma: "ashby",
      publicada: ((.publishedAt // "")[0:10]), plazo: "", idioma: "",
      descripcion: (.descriptionHtml // .descriptionPlain // "")
    } | '"$JQ_UBICACION"
}

# --- Lever ----------------------------------------------------------------
fuente_lever() {
  local dir="$CACHE/lever"
  empresas lever | _lote "$dir" "https://api.lever.co/v0/postings/{}?mode=json"
  _lote_jq "$dir" '
    .[] | {
      id: "lever:\($s):\(.id)", fuente: "lever", empresa: $nombre, titulo: .text,
      ubicacion: ([.categories.location, (.categories.allLocations // [])[], .workplaceType, .country]
                  | map(select(. != null)) | join(" · ")),
      url: .hostedUrl, url_aplicar: (.applyUrl // (.hostedUrl + "/apply")), plataforma: "lever",
      publicada: (if .createdAt then (.createdAt / 1000 | todate | .[0:10]) else "" end), plazo: "", idioma: "",
      descripcion: ((.description // "") + ([.lists[]? | "<h3>\(.text)</h3><ul>\(.content)</ul>"] | join("")) + (.additional // ""))
    } | '"$JQ_UBICACION"
}

# --- Recruitee ------------------------------------------------------------
fuente_recruitee() {
  local dir="$CACHE/recruitee"
  empresas recruitee | _lote "$dir" "https://{}.recruitee.com/api/offers/"
  _lote_jq "$dir" '
    .offers[] | {
      id: "recruitee:\($s):\(.id)", fuente: "recruitee", empresa: (.company_name // $nombre), titulo: .title,
      ubicacion: ([.location, .city, .country, (if .remote then "Remote" else empty end)] | map(select(. != null and . != "")) | join(" · ")),
      url: .careers_url, url_aplicar: (.careers_apply_url // .careers_url), plataforma: "recruitee",
      publicada: ((.published_at // "")[0:10]), plazo: "", idioma: "",
      descripcion: ((.description // "") + (.requirements // ""))
    } | '"$JQ_UBICACION"
}

# --- Workable -------------------------------------------------------------
fuente_workable() {
  local dir="$CACHE/workable"
  empresas workable | _lote "$dir" "https://apply.workable.com/api/v1/widget/accounts/{}?details=true"
  _lote_jq "$dir" '
    .jobs[] | {
      id: "workable:\($s):\(.shortcode)", fuente: "workable", empresa: (.company // $nombre), titulo: .title,
      ubicacion: ([.city, .state, .country, (if .telecommuting then "Remote" else empty end)] | map(select(. != null and . != "")) | join(" · ")),
      url: .url, url_aplicar: (.application_url // .url), plataforma: "workable",
      publicada: (.published_on // ""), plazo: "", idioma: "", descripcion: (.description // "")
    } | '"$JQ_UBICACION"
}

# --- Teamtailor (RSS; en empresas.tsv va el dominio: x.teamtailor.com o atvinna.advania.is) ---
fuente_teamtailor() {
  local dom nombre
  empresas teamtailor | while IFS=$'\t' read -r dom nombre; do
    get "https://$dom/jobs.rss" | perl -CSD -MJSON::PP -0777 -ne '
      BEGIN { ($dom, $nombre, $ure) = splice(@ARGV, 0, 3); $js = JSON::PP->new->canonical }
      while (m{<item>(.*?)</item>}sg) {
        my $i = $1; my %h;
        for my $k (qw(title description link pubDate)) {
          ($h{$k}) = $i =~ m{<$k>(.*?)</$k>}s; $h{$k} //= ""; $h{$k} =~ s/^\s*<!\[CDATA\[|\]\]>\s*$//g;
        }
        my $loc = join(" ", $i =~ m{<tt:(?:city|country)>(.*?)</tt:}sg) || "Iceland";
        my ($id) = $h{link} =~ m{/jobs/(\d+)}; $id //= $h{link};
        next unless "$loc $h{title}" =~ /$ure/i or $dom =~ /\.is$/;
        print $js->encode({ id => "tt:$dom:$id", fuente => "teamtailor", empresa => $nombre, titulo => $h{title},
          ubicacion => $loc, url => $h{link}, url_aplicar => $h{link}, plataforma => "teamtailor",
          publicada => "", plazo => "", idioma => "", descripcion => $h{description} }), "\n";
      }' "$dom" "$nombre" "$UBICACION_RE"
  done
}

# --- BambooHR -------------------------------------------------------------
fuente_bamboohr() {
  local s nombre id
  empresas bamboohr | while IFS=$'\t' read -r s nombre; do
    get_json "https://$s.bamboohr.com/careers/list" | jq -r '.result[]?.id' | while read -r id; do
      get_json "https://$s.bamboohr.com/careers/$id/detail" | jq -c --arg s "$s" --arg nombre "$nombre" --arg id "$id" --arg ure "$UBICACION_RE" '
        .result.jobOpening | {
          id: "bamboohr:\($s):\($id)", fuente: "bamboohr", empresa: $nombre, titulo: (.jobOpeningName | gsub("\\s+$"; "")),
          ubicacion: ([.location.city, .location.addressCountry, .atsLocation.country, (if .isRemote then "Remote" else empty end)]
                      | map(select(. != null and . != "")) | join(" · ")),
          url: "https://\($s).bamboohr.com/careers/\($id)", url_aplicar: "https://\($s).bamboohr.com/careers/\($id)",
          plataforma: "bamboohr", publicada: (.datePosted // ""), plazo: "", idioma: "", descripcion: (.description // "")
        } | '"$JQ_UBICACION"
    done
  done
}

# --- Workday (API JSON pública; en empresas.tsv: tenant.wdN/Sitio, p. ej. alvotech.wd103/Alvotech_Careers) ---
fuente_workday() {
  local ts sitio nombre tenant host base off total tmp
  tmp=$(mktemp)
  empresas workday | while IFS=$'\t' read -r ts nombre; do
    host="${ts%%/*}.myworkdayjobs.com"; tenant=${ts%%.*}; sitio=${ts#*/}
    base="https://$host/wday/cxs/$tenant/$sitio"
    off=0; total=1; : > "$tmp"
    while [ "$off" -lt "$total" ] && [ "$off" -lt 1000 ]; do
      curl -s -A "$UA" -m 30 -X POST -H 'Content-Type: application/json' -H 'Accept: application/json' \
        -d "{\"appliedFacets\":{},\"limit\":20,\"offset\":$off,\"searchText\":\"\"}" "$base/jobs" > "$tmp.p" || break
      total=$(jq '.total // 0' "$tmp.p" 2>/dev/null || echo 0)
      jq -c '.jobPostings[]?' "$tmp.p" >> "$tmp"
      off=$((off + 20)); sleep 0.3
    done
    # Solo pido el detalle (descripción) de las que están en Islandia o en remoto.
    jq -c --arg ure "$UBICACION_RE" 'select(((.locationsText // "") + " " + .title) | test($ure; "i"))' "$tmp" |
      while read -r j; do
        ruta=$(jq -r '.externalPath' <<< "$j")
        curl -s -A "$UA" -m 30 -H 'Accept: application/json' "$base$ruta" |
          jq -c --arg ts "$ts" --arg nombre "$nombre" --arg host "$host" --arg sitio "$sitio" --argjson j "$j" '
            .jobPostingInfo as $i | {
              id: "workday:\($ts):\($i.jobReqId // $j.externalPath)", fuente: "workday", empresa: $nombre,
              titulo: ($i.title // $j.title), ubicacion: ($i.location // $j.locationsText // ""),
              url: ($i.externalUrl // "https://\($host)/en-US/\($sitio)\($j.externalPath)"),
              url_aplicar: (($i.externalUrl // "https://\($host)/en-US/\($sitio)\($j.externalPath)") + "/apply"),
              plataforma: "workday", publicada: ($i.startDate // ""), plazo: ($i.endDate // ""), idioma: "",
              descripcion: ($i.jobDescription // "") }' 2>/dev/null
        sleep 0.3
      done
  done
  rm -f "$tmp" "$tmp.p"
}

# --- LinkedIn (navegador con Playwright; curl recibe 429) --------------------------
fuente_linkedin() {
  local conocidos
  conocidos=$(mktemp)
  # Las que ya están en la base de datos no se vuelven a pedir en detalle (menos peticiones a LinkedIn)
  db "SELECT replace(id,'linkedin:','') FROM ofertas WHERE fuente='linkedin' AND length(descripcion) > 0" > "$conocidos"
  node "$RAIZ/node/linkedin-buscar.mjs" \
    --ubicacion "$LINKEDIN_UBICACION" --dias "$LINKEDIN_DIAS" --paginas "$LINKEDIN_PAGINAS" \
    --conocidos "$conocidos" --perfil "$RAIZ/data/navegador"
  rm -f "$conocidos"
}

# --- Limpieza común ---------------------------------------------------------
# HTML → texto en «descripcion», marca anuncios en islandés y detecta la plataforma por la URL.
limpiar_ndjson() {
  perl -CSD -Mutf8 -MJSON::PP -MHTML::Entities -ne '
    BEGIN { $js = JSON::PP->new->canonical }
    my $o = eval { $js->decode($_) } or next;
    my $d = $o->{descripcion} // "";
    $d = decode_entities($d) if $d =~ /&lt;\/?[a-z]/i;     # HTML escapado (Greenhouse, RSS)
    $d =~ s{<(script|style)\b.*?</\1>}{ }gsi;
    $d =~ s{<br\s*/?>}{\n}gi; $d =~ s{</(p|div|li|h[1-6]|tr|ul|ol)>}{\n}gi; $d =~ s{<li\b[^>]*>}{• }gi;
    $d =~ s{<[^>]+>}{}g; $d = decode_entities($d);
    $d =~ s{\x{a0}}{ }g; $d =~ s{[ \t]+}{ }g; $d =~ s{\n[ \t]+}{\n}g; $d =~ s{\n{3,}}{\n\n}g; $d =~ s{^\s+|\s+$}{}g;
    $o->{descripcion} = $d;
    for my $k (qw(titulo empresa)) { $o->{$k} = decode_entities($o->{$k} // ""); $o->{$k} =~ s/^\s+|\s+$//g }
    # Anuncio en islandés: muchas letras þ ð æ y palabras frecuentes.
    my $t = "$o->{titulo} $d"; my $n = () = $t =~ /[þðæÞÐÆ]|\b(og|við|að|fyrir|með|starf|reynsla)\b/g;
    my $len = length($t) || 1;
    if ($n / $len * 1000 > 12 && ($o->{idioma} // "") !~ /anuncio:/) { $o->{idioma} = join(" ", grep { length } $o->{idioma}, "anuncio:is") }
    print $js->encode($o), "\n";
  ' | jq -c --rawfile plat "$RAIZ/config/plataformas.tsv" '
      def reglas: $plat | split("\n") | map(select(length > 0 and (startswith("#") | not)) | split("\t") | {re: .[0], p: .[1]});
      . as $o | (reglas) as $r |
      if (.plataforma // "") == "" then
        .plataforma = (first($r[] as $x | select(($o.url_aplicar // $o.url // "") | test($x.re; "i")) | $x.p) // "web")
      else . end'
}

# plataforma_url URL → nombre de la plataforma según config/plataformas.tsv ("" si no se sabe)
plataforma_url() {
  jq -nr --arg u "$1" --rawfile plat "$RAIZ/config/plataformas.tsv" '
    $plat | split("\n") | map(select(length > 0 and (startswith("#") | not)) | split("\t")) |
    first(.[] as $x | select($u | test($x[0]; "i")) | $x[1]) // ""'
}
