# Genera el CV en HTML a partir de cv/cv.json.
# Variables: $perfil ("sistemas" | "fullstack"), $tags (objeto etiqueta → puntos de la oferta),
#            $lim ({proyectos, vinetas, habilidades, otros}) para recortar hasta que quepa en 1 página.

def txt: if type == "object" then (.[$perfil] // .sistemas // "") else (. // "") end;
def apto: ((.perfiles // [$perfil]) | index($perfil)) != null;
def puntos: ([(.tags // [])[] | $tags[.] // 0] | add // 0) + (.prioridad // 0);
# Ordena por puntos (desc) sin perder el orden original en los empates.
def por_puntos: to_entries | sort_by([-(.value | puntos), .key]) | map(.value);

. as $cv
| $cv.perfiles[$perfil] as $p
| def seccion_perfil: "<section>\n  <h2>Profile</h2>\n  <p class=\"profile\">\($p.resumen)</p>\n</section>";

  def seccion_proyectos:
    ([$cv.proyectos[] | select(apto)] | por_puntos | .[:$lim.proyectos]) as $pr
    | if ($pr | length) == 0 and ($lim.otros | not) then "" else
      "<section>\n  <h2>\($p.titulo_proyectos)</h2>\n"
      + ([$pr[] | "  <div class=\"job proj\">\n    <div class=\"job-header\">\n      <div class=\"job-title\">\(.titulo)</div>\n      <div class=\"job-meta\">\(.meta)</div>\n    </div>\n    <p>\(.texto)</p>\n  </div>\n"] | join(""))
      + (if $lim.otros and ($cv.otros_proyectos | txt) != "" then "  <div class=\"others\"><strong>Other:</strong> \($cv.otros_proyectos | txt)</div>\n" else "" end)
      + "</section>" end;

  def seccion_experiencia:
    "<section>\n  <h2>Professional experience</h2>\n"
    + ([$cv.experiencia[]
        | ([.vinetas[] | select(apto)] | por_puntos | .[:$lim.vinetas]) as $v
        | "  <div class=\"job\">\n    <div class=\"job-header\">\n      <div class=\"job-title\">\(.cargo) · <span class=\"company\">\(.empresa | txt)</span></div>\n      <div class=\"job-meta\">\(.fechas | txt) · \(.lugar)</div>\n    </div>\n"
          + (if (.sub | txt) != "" then "    <div class=\"role-sub\">\(.sub | txt)</div>\n" else "" end)
          + "    <ul>\n" + ([$v[] | "      <li>\(.html)</li>\n"] | join("")) + "    </ul>\n"
          + (if (.stack | txt) != "" then "    <div class=\"stack\"><strong>Stack:</strong> \(.stack | txt)</div>\n" else "" end)
          + "  </div>\n"] | join(""))
    + "</section>";

  def seccion_formacion:
    "<section>\n  <h2>Education</h2>\n"
    + ([$cv.formacion | sort_by(.orden[$perfil] // 9)[]
        | "  <div class=\"job\">\n    <div class=\"job-header\">\n      <div class=\"job-title\">\(.titulo) · <span class=\"company\">\(.centro)</span></div>\n      <div class=\"job-meta\">\(.fechas)</div>\n    </div>\n    <p>\(.texto | txt)</p>\n  </div>\n"] | join(""))
    + "</section>";

  def seccion_habilidades:
    ([$cv.habilidades[] | select(apto)] | por_puntos | .[:$lim.habilidades]) as $h
    | "<section>\n  <h2>Technical skills</h2>\n  <div class=\"skills\">\n"
      + ([$h[] | "    <div class=\"cat\">\(.cat)</div>\n    <div>\(.texto)</div>\n"] | join(""))
      + "    <div class=\"cat\">Languages</div>\n    <div>\($cv.idiomas)</div>\n  </div>\n</section>";

  "<!doctype html>
<html lang=\"en\">
<head>
<meta charset=\"utf-8\" />
<title>CV — \($cv.nombre)</title>
<!-- Generado por jobscrap (js cv). Perfil: \($perfil). Etiquetas de la oferta: \($tags | to_entries | sort_by(-.value) | map("\(.key)=\(.value)") | join(", ")) -->
<style>
\($css)
</style>
</head>
<body>

<header>
  <div>
    <div class=\"name\">\($cv.nombre)</div>
    <div class=\"title\">\($p.titular)</div>
  </div>
  <div class=\"contact\">
\([$cv.contacto[] | if .url then "    <div><a href=\"\(.url)\">\(.texto)</a></div>" else "    <div>\(.texto)</div>" end] | join("\n"))
  </div>
</header>

\([$p.secciones[] | if . == "perfil" then seccion_perfil
                   elif . == "proyectos" then seccion_proyectos
                   elif . == "experiencia" then seccion_experiencia
                   elif . == "formacion" then seccion_formacion
                   elif . == "habilidades" then seccion_habilidades
                   else "" end] | map(select(. != "")) | join("\n\n"))

</body>
</html>
"
