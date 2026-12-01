# shellcheck shell=bash
# CV y carta a medida: cv/cv.json + cv/carta.json (o sus .ejemplo.json) → HTML (jq) → PDF (Chrome/Brave headless).

# elegir_perfil ETIQUETAS_JSON → sistemas | fullstack
elegir_perfil() {
  jq -r '((.sys // 0) + (.net // 0) + (.dc // 0) + (.sec // 0) + (.hw // 0) + (.support // 0) + (.cloud // 0)) as $s
         | ((.backend // 0) + (.frontend // 0) + (.mobile // 0) + ((.qa // 0) + (.ai // 0)) / 2) as $f
         | if $s >= $f then "sistemas" else "fullstack" end' <<< "$1"
}

# Nombre para los archivos que se suben: «John Doe» → John-Doe
_nombre_archivo() {
  jq -r '.nombre' "$CV_JSON" | perl -CSD -Mutf8 -pe 'chomp; tr/áéíóúüÁÉÍÓÚÜñÑ/aeiouuAEIOUUnN/; s/\s+/-/g; s/[^A-Za-z0-9-]//g'
}

# _render_cv OFERTA_JSON PERFIL ETIQUETAS LIM salida.html
_render_cv() {
  jq -r --arg perfil "$2" --argjson tags "$3" --argjson lim "$4" --rawfile css "$RAIZ/cv/estilo-cv.css" \
    -f "$RAIZ/lib/cv.jq" "$CV_JSON" > "$5"
}

# _render_carta OFERTA_JSON PERFIL ETIQUETAS LIM PORQUE salida.html
_render_carta() {
  local contacto fecha
  contacto=$(jq -r '[.contacto[].texto] | join(" · ")' "$CV_JSON")
  fecha=$(LC_ALL=en_US.UTF-8 date '+%B %Y')
  jq -r --argjson o "$1" --arg perfil "$2" --argjson tags "$3" --argjson lim "$4" --arg porque "$5" \
    --arg fecha "$fecha" --arg nombre "$(jq -r .nombre "$CV_JSON")" --arg contacto "$contacto" \
    --rawfile css "$RAIZ/cv/estilo-carta.css" -f "$RAIZ/lib/carta.jq" "$CARTA_JSON" > "$6"
}

# _ajustar_1_pagina TIPO HTML PDF LIMITES... → prueba límites de más a menos hasta que quepa en 1 página
_ajustar_1_pagina() {
  local tipo=$1 html=$2 pdf=$3; shift 3
  local lim pag
  for lim in "$@"; do
    if [ "$tipo" = cv ]; then _render_cv "$OFERTA" "$PERFIL" "$TAGS" "$lim" "$html"
    else _render_carta "$OFERTA" "$PERFIL" "$TAGS" "$lim" "$PORQUE" "$html"; fi
    html_a_pdf "$html" "$pdf"
    pag=$(paginas_pdf "$pdf")
    if [ "$pag" = 1 ]; then log "  $tipo: 1 página con $lim"; return 0; fi
    log "  $tipo: $pag páginas con $lim, recorto…"
  done
  aviso "$tipo: no cabe en 1 página ni con el recorte máximo; revísalo a mano"
}

cmd_cv() {
  local q="" perfil="" porque="" sin_carta=0 abrir=0
  while [ $# -gt 0 ]; do
    case $1 in
      --perfil) perfil=$2; shift ;;
      --porque) porque=$2; shift ;;
      --sin-carta) sin_carta=1 ;;
      --abrir) abrir=1 ;;
      -*) morir "Opción desconocida: $1" ;;
      *) q=$1 ;;
    esac
    shift
  done
  [ -n "$q" ] || morir "Uso: js cv ID|URL [--perfil sistemas|fullstack] [--porque \"frase\"] [--sin-carta] [--abrir]"
  aviso_ejemplo

  local id
  id=$(db_resolver "$q")
  if [ -z "$id" ]; then
    [[ $q == http* ]] || morir "No encuentro la oferta $q"
    id=$(importar_url "$q")
  fi

  # Las de Alfreð traen solo la introducción: completa requisitos e idiomas con la ficha.
  if [[ $id == alfred:* ]] && ! db_campo "$id" idioma | grep -q 'alfred-idiomas:'; then
    alfred_completar "$id" "$(db_campo "$id" url | sed 's#.*/starf/##')"
  fi

  # Datos de la oferta y etiquetas recién calculadas
  OFERTA=$(db -json "SELECT empresa, titulo, ubicacion, descripcion AS texto FROM ofertas WHERE id=$(sql_txt "$id")" | jq -c '.[0]')
  TAGS=$(puntuar_oferta "$id" | jq -c '.etiquetas')
  PERFIL=${perfil:-$(elegir_perfil "$TAGS")}
  PORQUE=$porque
  [[ $PERFIL == sistemas || $PERFIL == fullstack ]] || morir "Perfil no válido: $PERFIL"

  local empresa titulo dir base
  empresa=$(jq -r '.empresa' <<< "$OFERTA"); titulo=$(jq -r '.titulo' <<< "$OFERTA")
  dir="$SALIDA/$(a_slug "$empresa" | cut -c1-25)-$(a_slug "$titulo" | cut -c1-35)"
  dir=${dir%-}
  mkdir -p "$dir"
  base=$(_nombre_archivo)

  info "${_N}$empresa — $titulo${_0}"
  info "  perfil: $PERFIL · etiquetas: $(jq -r 'to_entries | sort_by(-.value) | .[:6] | map("\(.key) \(.value)") | join(", ")' <<< "$TAGS")"

  _ajustar_1_pagina cv "$dir/cv.html" "$dir/$base-CV.pdf" \
    '{"proyectos":3,"vinetas":3,"habilidades":8,"otros":true}' \
    '{"proyectos":3,"vinetas":3,"habilidades":8,"otros":false}' \
    '{"proyectos":2,"vinetas":3,"habilidades":7,"otros":false}' \
    '{"proyectos":2,"vinetas":2,"habilidades":6,"otros":false}' \
    '{"proyectos":1,"vinetas":2,"habilidades":5,"otros":false}'

  if [ $sin_carta = 0 ]; then
    _ajustar_1_pagina carta "$dir/carta.html" "$dir/$base-Cover-Letter.pdf" \
      '{"puntos":4,"ejemplo":true,"huecos":3}' \
      '{"puntos":3,"ejemplo":true,"huecos":3}' \
      '{"puntos":3,"ejemplo":true,"huecos":2}' \
      '{"puntos":3,"ejemplo":false,"huecos":2}' \
      '{"puntos":3,"ejemplo":false,"huecos":1}' \
      '{"puntos":2,"ejemplo":false,"huecos":1}'
    # CV delante y carta detrás (para formularios con un solo archivo, como Easy Apply)
    pdfunite "$dir/$base-CV.pdf" "$dir/$base-Cover-Letter.pdf" "$dir/$base-CV-and-Cover-Letter.pdf"
    html_a_texto < "$dir/carta.html" | _quitar_cabecera > "$dir/carta.txt"
  fi
  html_a_texto < "$dir/cv.html" > "$dir/cv.txt"

  # Ficha de la oferta y metadatos (los usa js aplicar)
  {
    printf '%s — %s\n%s\n%s\n\n' "$empresa" "$titulo" "$(db_campo "$id" url)" "$(db_campo "$id" url_aplicar)"
    db_campo "$id" descripcion
  } > "$dir/oferta.txt"
  jq -n --arg id "$id" --arg perfil "$PERFIL" --argjson tags "$TAGS" --arg base "$base" \
    '{id: $id, perfil: $perfil, etiquetas: $tags, cv: "\($base)-CV.pdf", carta: "\($base)-Cover-Letter.pdf",
      combinado: "\($base)-CV-and-Cover-Letter.pdf", carta_txt: "carta.txt", cv_txt: "cv.txt"}' > "$dir/meta.json"

  db "UPDATE ofertas SET carpeta=$(sql_txt "$dir"),
        estado=CASE WHEN estado IN ('nueva','vista','candidata') THEN 'preparada' ELSE estado END
      WHERE id=$(sql_txt "$id")"
  db_historial "$id" "cv" "$PERFIL → $dir"

  ok "Listo en $dir"
  [ $sin_carta = 1 ] || _resumen_carta "$dir/carta.html"
  [ $abrir = 1 ] && abrir_archivo "$dir/$base-CV.pdf" "$dir/$base-Cover-Letter.pdf"
  return 0
}

# Texto plano de la carta sin la cabecera (nombre y contacto), para pegarlo en un campo de texto.
_quitar_cabecera() { awk 'f; /@/ && !f { f = 1 }'; }

# Enseña los avisos honestos que ha metido la carta para que los revises.
_resumen_carta() {
  local avisos
  avisos=$(grep -oE "I (don't|haven't|want to be upfront)[^<]{0,90}|Your posting asks[^<]{0,60}" "$1" || true)
  if [ -n "$avisos" ]; then
    info "  La carta reconoce:"
    printf '%s\n' "$avisos" | sed 's/^/    · /' >&2
  fi
  info "  Revisa la carta: si cambias carta.html, rehaz los PDF con «js pdf $(dirname "$1")»"
}

# js pdf CARPETA: rehace los PDF tras editar cv.html o carta.html
cmd_pdf() {
  local dir=${1:?Falta la carpeta} base
  [ -f "$dir/meta.json" ] || morir "$dir no es una carpeta de js cv"
  base=$(_nombre_archivo)
  html_a_pdf "$dir/cv.html" "$dir/$base-CV.pdf"
  [ "$(paginas_pdf "$dir/$base-CV.pdf")" = 1 ] || aviso "El CV ocupa más de 1 página"
  if [ -f "$dir/carta.html" ]; then
    html_a_pdf "$dir/carta.html" "$dir/$base-Cover-Letter.pdf"
    [ "$(paginas_pdf "$dir/$base-Cover-Letter.pdf")" = 1 ] || aviso "La carta ocupa más de 1 página"
    # CV delante y carta detrás (para formularios con un solo archivo, como Easy Apply)
    pdfunite "$dir/$base-CV.pdf" "$dir/$base-Cover-Letter.pdf" "$dir/$base-CV-and-Cover-Letter.pdf"
    html_a_texto < "$dir/carta.html" | _quitar_cabecera > "$dir/carta.txt"
  fi
  html_a_texto < "$dir/cv.html" > "$dir/cv.txt"
  ok "PDF regenerados en $dir"
}
