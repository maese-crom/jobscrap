# shellcheck shell=bash
# Base de datos SQLite de ofertas.
#
# Estados: nueva → vista | candidata | descartada | conocida (ya estaba en ofertas.md)
#          candidata → preparada (CV y carta generados) → enviada | pendiente (formulario a medias)

db_init() {
  mkdir -p "$(dirname "$DB")"
  sqlite3 "$DB" >/dev/null <<'SQL'
PRAGMA journal_mode=WAL;
CREATE TABLE IF NOT EXISTS ofertas(
  id          TEXT PRIMARY KEY,   -- fuente:clave (alfred:176194, gh:coreweaveu:4700874006...)
  fuente      TEXT,
  empresa     TEXT,
  titulo      TEXT,
  ubicacion   TEXT,
  url         TEXT,               -- anuncio
  url_aplicar TEXT,               -- formulario (si se conoce)
  plataforma  TEXT,               -- greenhouse, 50skills, umsokn, alfred, linkedin...
  publicada   TEXT,
  plazo       TEXT,
  idioma      TEXT,               -- pistas de idioma (Alfreð, 50skills, anuncio en islandés...)
  descripcion TEXT,
  puntos      INTEGER,
  etiquetas   TEXT,
  avisos      TEXT,
  estado      TEXT DEFAULT 'nueva',
  nota        TEXT,
  carpeta     TEXT,               -- carpeta con el CV y la carta generados
  primera_vez TEXT,
  ultima_vez  TEXT
);
CREATE INDEX IF NOT EXISTS ofertas_estado ON ofertas(estado);
CREATE TABLE IF NOT EXISTS historial(
  fecha   TEXT DEFAULT (datetime('now','localtime')),
  id      TEXT,
  evento  TEXT,
  detalle TEXT
);
SQL
}

db() { sqlite3 -bail "$DB" "$@"; }

# db_ingerir archivo.ndjson TS: mete o actualiza ofertas. Cada línea es un objeto con
# id, fuente, empresa, titulo, ubicacion, url, url_aplicar, plataforma, publicada, plazo, idioma, descripcion.
db_ingerir() {
  local nd=$1 ts=$2 arr
  [ -s "$nd" ] || return 0
  arr=$(mktemp).json
  jq -s '[.[] | select(.id != null and .titulo != null)]' "$nd" > "$arr" || { rm -f "$arr"; return 1; }
  db <<SQL
INSERT INTO ofertas(id,fuente,empresa,titulo,ubicacion,url,url_aplicar,plataforma,publicada,plazo,idioma,descripcion,primera_vez,ultima_vez)
SELECT j->>'id', j->>'fuente', j->>'empresa', j->>'titulo', j->>'ubicacion', j->>'url', j->>'url_aplicar',
       j->>'plataforma', j->>'publicada', j->>'plazo', COALESCE(j->>'idioma',''), COALESCE(j->>'descripcion',''),
       $(sql_txt "$ts"), $(sql_txt "$ts")
FROM (SELECT value AS j FROM json_each(readfile($(sql_txt "$arr"))))
WHERE true
ON CONFLICT(id) DO UPDATE SET
  titulo      = excluded.titulo,
  empresa     = COALESCE(NULLIF(excluded.empresa,''), ofertas.empresa),
  ubicacion   = COALESCE(NULLIF(excluded.ubicacion,''), ofertas.ubicacion),
  url_aplicar = COALESCE(NULLIF(excluded.url_aplicar,''), ofertas.url_aplicar),
  plataforma  = COALESCE(NULLIF(excluded.plataforma,''), ofertas.plataforma),
  plazo       = COALESCE(NULLIF(excluded.plazo,''), ofertas.plazo),
  idioma      = COALESCE(NULLIF(excluded.idioma,''), ofertas.idioma),
  descripcion = CASE WHEN length(excluded.descripcion) > length(COALESCE(ofertas.descripcion,'')) / 2
                     THEN excluded.descripcion ELSE ofertas.descripcion END,
  ultima_vez  = excluded.ultima_vez;
SQL
  rm -f "$arr"
}

# Normaliza una URL para compararla: sin protocolo, www, idioma de 50skills/umsokn, query ni barra final.
_normalizar_urls() {
  sed -E 's#^https?://##; s#^www\.##; s#/(en|is)/#/#; s#[?\#].*$##; s#/apply/?$##; s#/application/?$##; s#/+$##' |
    tr '[:upper:]' '[:lower:]'
}

# Marca como «conocida» toda oferta nueva cuya URL ya esté en ofertas.md.
db_marcar_conocidas() {
  [ -f "$OFERTAS_MD" ] || return 0
  local conocidas
  conocidas=$(mktemp)
  grep -oE 'https?://[^] )>|"`]+' "$OFERTAS_MD" | sed -E 's/[.,;:»*]+$//' | _normalizar_urls | sort -u > "$conocidas"
  db -separator $'\t' "SELECT id, url, COALESCE(url_aplicar,'') FROM ofertas WHERE estado='nueva'" |
    while IFS=$'\t' read -r id url ua; do
      for u in "$url" "$ua"; do
        [ -n "$u" ] || continue
        if grep -qxF "$(printf '%s' "$u" | _normalizar_urls)" "$conocidas"; then
          printf "UPDATE ofertas SET estado='conocida', nota='Ya está en ofertas.md' WHERE id=%s;\n" "$(sql_txt "$id")"
          break
        fi
      done
    done | db
  rm -f "$conocidas"
}

db_historial() { db "INSERT INTO historial(id,evento,detalle) VALUES($(sql_txt "$1"),$(sql_txt "$2"),$(sql_txt "${3:-}"))"; }

db_estado() {
  local id=$1 estado=$2 nota=${3:-}
  local n
  n=$(db "UPDATE ofertas SET estado=$(sql_txt "$estado")$([ -n "$nota" ] && printf ', nota=%s' "$(sql_txt "$nota")") WHERE id=$(sql_txt "$id"); SELECT changes();")
  [ "$n" = 1 ] || morir "No existe la oferta $id"
  db_historial "$id" "estado:$estado" "$nota"
}

# db_campo ID CAMPO
db_campo() { db "SELECT $2 FROM ofertas WHERE id=$(sql_txt "$1")"; }

# db_resolver ID|URL|prefijo → id exacto (acepta un prefijo único o la URL del anuncio)
db_resolver() {
  local q=$1 r
  r=$(db "SELECT id FROM ofertas WHERE id=$(sql_txt "$q")")
  [ -n "$r" ] && { printf '%s' "$r"; return; }
  if [[ $q == http* ]]; then
    local n
    n=$(printf '%s' "$q" | _normalizar_urls)
    db -separator $'\t' "SELECT id, url, COALESCE(url_aplicar,'') FROM ofertas" |
      while IFS=$'\t' read -r id url ua; do
        for u in "$url" "$ua"; do
          [ -n "$u" ] && [ "$(printf '%s' "$u" | _normalizar_urls)" = "$n" ] && { printf '%s' "$id"; exit 0; }
        done
      done
    return
  fi
  r=$(db "SELECT id FROM ofertas WHERE id LIKE $(sql_txt "$q%") OR id LIKE $(sql_txt "%:$q")")
  [ "$(printf '%s\n' "$r" | grep -c .)" = 1 ] && printf '%s' "$r"
}
