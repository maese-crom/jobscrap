# Puntuación de ofertas sin IA: palabras clave (config/palabras.tsv) + reglas (config/filtros.tsv).
# Entrada: array de ofertas {id, titulo, descripcion, ubicacion, idioma}.
# Variables: $palabras y $filtros (contenido de los TSV), $modo = "sql" | "json".

def tsv($raw): $raw | split("\n") | map(select(length > 0 and (startswith("#") | not)) | split("\t"));
def palabras: tsv($palabras) | map({re: .[0], tag: .[1], w: (.[2] | tonumber)});
def filtros:  tsv($filtros)  | map({re: .[0], campo: .[1], p: (.[2] | tonumber), aviso: .[3]});
def tope($n): if . > $n then $n else . end;

# Puntos por etiqueta en un texto: peso × apariciones (hasta $max por regla), máx. 30 por etiqueta.
def etiquetas($t; $max):
  reduce palabras[] as $r ({};
    ([$t | match($r.re; "gi")] | length | tope($max)) as $n
    | if $n > 0 then .[$r.tag] = ((.[$r.tag] // 0) + $n * $r.w) else . end)
  | map_values(tope(30));

def suma($e): ([$e | to_entries[] | select(.key != "it") | .value] | add // 0);

# Manda el título: la descripción suele traer el texto corporativo de la empresa (Canonical repite
# Ubuntu/Linux/cloud en todos sus anuncios, también en los de contabilidad).
#   puntos = min(2 × título, 40) + min(descripción / 4, 15) + reglas de filtros.tsv
def puntuar:
  . as $o
  | (.titulo // "") as $tit
  | ($tit + "\n" + (.descripcion // "")) as $t
  | etiquetas($tit; 1) as $et
  | etiquetas(.descripcion // ""; 3) as $ed
  | {titulo: $tit, texto: $t, ubicacion: ($o.ubicacion // ""), idioma: ($o.idioma // "")} as $campos
  | [filtros[] as $r | select(($campos[$r.campo] // "") | test($r.re; "i")) | $r] as $f
  | {
      id: $o.id,
      # Si el título no es de IT, los bonus (junior, sin islandés...) no cuentan y la descripción da 10 como mucho.
      puntos: ((suma($et) + ($et.it // 0 | tope(4))) as $pt
               | ($pt * 2 | tope(40))
                 + ((suma($ed) + ($ed.it // 0 | tope(6))) / 4 | floor | tope(if $pt > 0 then 15 else 10 end))
                 + ([$f[].p | select($pt > 0 or . < 0)] | add // 0)),
      # Para elegir CV y párrafos: el título pesa el triple.
      etiquetas: (reduce (($et | to_entries[]), ($ed | to_entries[])) as $x ({}; .[$x.key] += $x.value)
                  | with_entries(.value += (2 * ($et[.key] // 0)))),
      avisos: ([$f[].aviso] | unique)
    };

def sql: gsub("'"; "''");

.[] | puntuar
| if $modo == "sql" then
    "UPDATE ofertas SET puntos=\(.puntos), etiquetas='\(.etiquetas | to_entries | sort_by(-.value) | map("\(.key):\(.value)") | join(",") | sql)', avisos='\(.avisos | join("; ") | sql)' WHERE id='\(.id | sql)';"
  else . end
