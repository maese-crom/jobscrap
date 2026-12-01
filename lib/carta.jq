# Genera la carta en HTML a partir de cv/carta.json (entrada) y la oferta.
# Variables: $o ({empresa, titulo, ubicacion, texto}), $tags, $perfil, $porque, $fecha, $css,
#            $nombre, $contacto, $lim ({puntos, ejemplo, huecos}).

def puntos($x): ([($x.tags // [])[] | $tags[.] // 0] | add // 0);
# Para ordenar los puntos: lo que encaja con la oferta manda; la prioridad desempata y rellena.
def orden($x): puntos($x) + ($x.prioridad // 0);
def lista_y: if length <= 1 then (.[0] // "") else (.[:-1] | join(", ")) + " and " + .[-1] end;

. as $c
| ($o.titulo + "\n" + $o.texto) as $t
| ($o.empresa | sub("[\\s,]+(ehf|hf|ohf|ses|inc|ltd)\\.?$"; ""; "i")) as $emp
| ([$c.ciudades[] as $ci | select((($o.ubicacion // "") + " " + $o.titulo) | test($ci.re; "i")) | $ci.nombre] | .[0] // "") as $ciudad
| (if ($o.titulo | test($c.general_si; "i")) then "general"
   elif (($o.ubicacion // "") | test($c.remoto_si; "i")) then "remoto"
   else "puesto" end) as $tipo
| (reduce ($c.tecnologias.lista[] as $x | select($t | test($x.re; "i")) | $x.nombre) as $n ([]; if index([$n]) then . else . + [$n] end)) as $tecs
| def rep:
    gsub("\\{\\{empresa\\}\\}"; $emp) | gsub("\\{\\{puesto\\}\\}"; $o.titulo) | gsub("\\{\\{ciudad\\}\\}"; $ciudad)
    | gsub("\\{\\{area\\}\\}"; $c.area[$perfil]) | gsub("\\{\\{tecnologias\\}\\}"; ($tecs | lista_y));

  # Puntos: los que más encajan con la oferta, como mucho uno por grupo.
  ([$c.puntos[] | {p: ., s: orden(.)}] | to_entries | sort_by([-.value.s, .key]) | map(.value)
   | reduce .[] as $x ([]; if any(.[]; .p.grupo == $x.p.grupo) then . else . + [$x] end)
   | .[:$lim.puntos] | map(.p.html)) as $puntos
| ([$c.ejemplos[] | {h: .html, s: puntos(.)}] | sort_by(-.s) | .[0]) as $ej
| ([$c.huecos[] as $h | select($t | test($h.si; "i")) | $h.html]
   + (if ($tecs | length) > 0 then [$c.tecnologias.frase | rep] else [] end)
   | .[:$lim.huecos]) as $huecos
| (if ($t | test($c.idiomas.islandes_si; "i")) then $c.idiomas.islandes else $c.idiomas.normal end) as $idiomas
| ([$c.extras_intro[] as $e | select(if $e.si_ciudad then $ciudad != "" else ($t | test($e.si; "i")) end) | $e.texto | rep] | join(" ")) as $extras

| "<!doctype html>
<html lang=\"en\">
<head>
<meta charset=\"utf-8\" />
<title>Cover letter — \($nombre) — \($emp)</title>
<!--
  \($emp) — \($o.titulo)
  Generada por jobscrap (js cv). Perfil: \($perfil). Puedes editar este HTML y rehacer el PDF con «js pdf <carpeta>».
-->
<style>
\($css)
</style>
</head>
<body>

<header>
  <div class=\"name\">\($nombre)</div>
  <div class=\"contact\">\($contacto)</div>
</header>

<div class=\"meta\">\($emp) — \($o.titulo)\(if $ciudad != "" then ", " + $ciudad else "" end)<br />\($fecha)</div>

<p>\($c.saludo | rep)</p>

<p>\($c.intro[$tipo] | rep)\(if $extras != "" then " " + $extras else "" end)</p>

<p>\($c.transicion)</p>
<ul>
\($puntos | map("  <li>\(.)</li>") | join("\n"))
</ul>
\(if $lim.ejemplo and $ej.s > 0 then "\n<p>\($ej.h)</p>\n" else "" end)\($huecos | map("\n<p>\(.)</p>") | join(""))
\(if $porque != "" then "\n<p>\($porque)</p>\n" else "" end)
<p>\($idiomas)</p>

<p>\($c.cierre)</p>

<p>\($c.despedida)<br />\($nombre)</p>

</body>
</html>
"
