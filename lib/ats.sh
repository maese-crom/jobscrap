# shellcheck shell=bash
# Detección de ATS: por URL, por huellas en el HTML y probando slugs en las APIs públicas.

# Huellas en el HTML de una web de empleo → plataforma (si la URL no lo dice).
_HUELLAS='teamtailor|greenhouse\.io|ashbyhq|lever\.co|50skills|umsokn\.is|bamboohr|myworkdayjobs|hibob|rippling|comeet|recruitee|workable|personio|factorial|alfred\.is/starf|recruitcrm|smartrecruiters'

# ats_detectar URL → imprime la plataforma (y, si hace falta, la URL real del formulario)
ats_detectar() {
  local url=$1 p html enlace
  p=$(plataforma_url "$url")
  if [ -n "$p" ]; then printf '%s\t%s\n' "$p" "$url"; return; fi
  html=$(get "$url") || { printf 'desconocida\t%s\n' "$url"; return; }
  # ¿Enlaza a un ATS conocido? (la web de la empresa suele llevar a uno)
  enlace=$(printf '%s' "$html" | grep -oiE "https?://[^\"' <>]*($_HUELLAS)[^\"' <>]*" | head -1)
  if [ -n "$enlace" ]; then
    p=$(plataforma_url "$enlace")
    printf '%s\t%s\n' "${p:-$(printf '%s' "$enlace" | grep -oiE "$_HUELLAS" | head -1)}" "$enlace"
    return
  fi
  p=$(printf '%s' "$html" | grep -oiE "$_HUELLAS" | head -1 | tr '[:upper:]' '[:lower:]' | sed 's/\..*//')
  printf '%s\t%s\n' "${p:-web}" "$url"
}

# _candidatos NOMBRE → slugs probables («Kvikna Medical ehf.» → kviknamedical, kvikna-medical, kvikna...)
_candidatos() {
  local base s
  base=$(a_slug "$1" | sed -E 's/-(is|com|io|net|org|co)$//; s/-(ehf|hf|ohf|ses|inc|ltd|llc|gmbh|ab|as|oy)$//')
  base=${base#www-}
  for s in "$base" "${base//-/}" "${base%%-*}" "${base}iceland" "${base}-iceland" "${base}is" "${base}hf"; do
    [ -n "$s" ] && printf '%s\n' "$s"
  done | awk '!v[$0]++'
}

# _probar SLUG → líneas «ats<TAB>slug<TAB>nº de ofertas» para cada API pública que responda.
# Lanza todas las peticiones a la vez (cada una a su archivo) y luego valida el contenido.
_probar() {
  local s=$1 d a url
  d=$(mktemp -d)
  while IFS=' ' read -r a url; do
    curl -s -L --compressed -A "$UA" -m 15 -H 'Accept: application/json' -o "$d/$a" -w '%{http_code}' "$url" \
      > "$d/$a.code" 2>/dev/null &
  done <<EOF2
50skills https://static-jobs-api.50skills.app/public/$s/jobs.json
greenhouse https://boards-api.greenhouse.io/v1/boards/$s/jobs
ashby https://api.ashbyhq.com/posting-api/job-board/$s
lever https://api.lever.co/v0/postings/$s?mode=json
recruitee https://$s.recruitee.com/api/offers/
workable https://apply.workable.com/api/v1/widget/accounts/$s
bamboohr https://$s.bamboohr.com/careers/list
teamtailor https://$s.teamtailor.com/jobs.rss
umsokn https://$s.umsokn.is/en
EOF2
  wait
  for a in 50skills greenhouse ashby lever recruitee workable bamboohr teamtailor umsokn; do
    [ "$(cat "$d/$a.code" 2>/dev/null)" = 200 ] || continue
    case $a in
      50skills|lever) n=$(jq 'length' "$d/$a" 2>/dev/null) ;;
      greenhouse|ashby|workable) n=$(jq '.jobs | length' "$d/$a" 2>/dev/null) ;;
      recruitee) n=$(jq '.offers | length' "$d/$a" 2>/dev/null) ;;
      bamboohr) n=$(jq '.result | length' "$d/$a" 2>/dev/null) ;;
      teamtailor) n=$(grep -c '<item>' "$d/$a") || true ;;
      umsokn) n=$(grep -oE 'href="/en/[0-9]+"' "$d/$a" | sort -u | grep -c .) || true ;;
    esac
    [ -n "${n:-}" ] || continue
    if [ "$a" = teamtailor ]; then printf '%s\t%s.teamtailor.com\t%s\n' "$a" "$s" "$n"; else printf '%s\t%s\t%s\n' "$a" "$s" "$n"; fi
    n=''
  done
  rm -rf "$d"
}

# _rutas_empleo DOMINIO → busca la sección de empleo en la web propia y los ATS a los que enlaza
_rutas_empleo() {
  local dom=$1 r d k
  dom=${dom#http://}; dom=${dom#https://}; dom=${dom%%/*}
  d=$(mktemp -d)
  # Teamtailor con dominio propio (atvinna.advania.is, careers.empresa.com...)
  for r in "atvinna.$dom" "careers.$dom" "jobs.$dom" "storf.$dom"; do
    curl -s -L -A "$UA" -m 12 -o "$d/rss_$r" "https://$r/jobs.rss" 2>/dev/null &
  done
  # Rutas típicas de empleo en webs islandesas e internacionales
  k=0
  for r in "" storf laus-storf lausstorf atvinna umsokn starfsumsokn mannaudur careers jobs en/careers en/jobs um-okkur/storf; do
    k=$((k + 1))
    printf '%s' "$r" > "$d/ruta_$k.nombre"
    curl -s -L --compressed -A "$UA" -m 12 -o "$d/ruta_$k" "https://$dom/$r" 2>/dev/null &
  done
  wait
  for r in "atvinna.$dom" "careers.$dom" "jobs.$dom" "storf.$dom"; do
    grep -q '<channel>' "$d/rss_$r" 2>/dev/null && printf 'teamtailor\t%s\t%s\n' "$r" "$(grep -c '<item>' "$d/rss_$r")"
  done
  local re hu
  re=$(grep -vE '^[[:space:]]*(#|$)' "$RAIZ/config/plataformas.tsv" | cut -f1 | grep -v mailto | paste -sd'|' -)
  local vistas=" "
  for f in "$d"/ruta_*[0-9]; do
    [ -s "$f" ] || continue
    # Muchas webs devuelven la portada para cualquier ruta: me salto las páginas repetidas.
    h=$(huella_archivo "$f"); [[ $vistas == *" $h "* ]] && continue; vistas="$vistas$h "
    r="https://$dom/$(cat "$f.nombre")"
    # Enlaces a ofertas o formularios de un ATS conocido (sin CSS, JS ni imágenes del CDN)
    { grep -oE "https?://[^\"' <>]+" "$f" || true; } | sed -E 's/&amp;/\&/g; s/[).,;\\]+$//' |
      { grep -iE "$re" || true; } | { grep -viE '\.(css|js|png|jpe?g|webp|svg|gif|ico|woff2?)([?#]|$)|cdn\.|utm_' || true; } |
      sort -u | head -8 | while read -r e; do printf 'enlace\t%s\t(en %s)\n' "$e" "$r"; done
    # Huella: la propia página la sirve un ATS (p. ej. advania.is/atvinna es Teamtailor)
    hu=$({ grep -oiE "$_HUELLAS" "$f" || true; } | head -1 | tr '[:upper:]' '[:lower:]')
    if [ -n "$hu" ]; then printf 'huella\t%s\t(la página %s usa %s)\n' "${hu%%.*}" "$r" "${hu%%.*}"; fi
  done | awk -F'\t' '!v[$1 FS $2]++'
  rm -rf "$d"
  return 0
}

# ats_buscar NOMBRE|DOMINIO [...]: prueba slugs en todas las APIs y rastrea la web propia.
ats_buscar() {
  local q s
  for q in "$@"; do
    info "${_N}$q${_0}"
    {
      _candidatos "$q" | while read -r s; do _probar "$s" & done; wait
      if [[ $q =~ ^[A-Za-z0-9.-]+\.[a-z]{2,}$ ]]; then _rutas_empleo "$q"; fi
    } | awk -F'\t' '!v[$1 FS $2]++' | while IFS=$'\t' read -r a s n; do
      if [ "$a" = enlace ] || [ "$a" = huella ]; then
        printf '  %-11s %s %s\n' "$a" "$s" "$n"
      else
        printf '  %-11s %-30s %s ofertas\n' "$a" "$s" "$n"
        printf '%s\t%s\t%s\n' "$a" "$s" "$q" >> "${ATS_ENCONTRADOS:-/dev/null}"
      fi
    done
  done
}
