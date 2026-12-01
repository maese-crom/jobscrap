# shellcheck shell=bash
# Puntuación de ofertas (ver lib/puntuar.jq).

_jq_puntuar() {
  jq "$@" --rawfile palabras "$RAIZ/config/palabras.tsv" --rawfile filtros "$RAIZ/config/filtros.tsv" \
    -f "$RAIZ/lib/puntuar.jq"
}

# puntuar ["condición SQL"]: recalcula puntos, etiquetas y avisos de las ofertas que la cumplan.
puntuar() {
  local cond=${1:-"puntos IS NULL"}
  db -json "SELECT id, titulo, descripcion, ubicacion, idioma FROM ofertas WHERE $cond" |
    _jq_puntuar -r --arg modo sql | db
}

# puntuar_oferta ID → JSON {id, puntos, etiquetas, avisos}
puntuar_oferta() {
  db -json "SELECT id, titulo, descripcion, ubicacion, idioma FROM ofertas WHERE id=$(sql_txt "$1")" |
    _jq_puntuar -c --arg modo json
}
