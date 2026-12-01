# shellcheck shell=bash
# Aplicar a ofertas: prepara documentos y lanza node/aplicar.mjs (Playwright).

_requiere_node() {
  requiere node
  [ -d "$RAIZ/node_modules/playwright" ] || morir "Falta Playwright: ejecuta «make instalar»"
}

# Candidaturas enviadas hoy por LinkedIn (para el tope diario)
_linkedin_hoy() {
  db "SELECT count(*) FROM historial h JOIN ofertas o ON o.id = h.id
      WHERE h.evento = 'aplicar:enviada' AND o.plataforma = 'linkedin' AND date(h.fecha) = date('now','localtime')"
}

cmd_aplicar() {
  local q="" submit=0 headless=0 prueba=0 subir=0 perfil_cv="" intento=${APLICAR_INTENTO:-0}
  while [ $# -gt 0 ]; do
    case $1 in
      --submit) submit=1 ;;
      --headless) headless=1 ;;
      --prueba) prueba=1 ;;
      --subir-cv) subir=1 ;;
      --perfil) perfil_cv=$2; shift ;;
      -*) morir "Opción desconocida: $1" ;;
      *) q=$1 ;;
    esac
    shift
  done
  [ -n "$q" ] || morir "Uso: js aplicar ID|URL [--submit] [--headless] [--prueba] [--subir-cv] [--perfil sistemas|fullstack]"
  if [ -n "$DATOS_EJEMPLO" ]; then
    [ $prueba = 1 ] || morir "No aplico con datos de ejemplo (John Doe): faltan ${DATOS_EJEMPLO}— cópialos desde su *.ejemplo.* y pon los tuyos (o usa --prueba)"
    aviso_ejemplo
  fi
  _requiere_node

  local id
  id=$(db_resolver "$q")
  if [ -z "$id" ]; then
    [[ $q == http* ]] || morir "No encuentro la oferta $q"
    id=$(importar_url "$q")
  fi

  # Documentos: si no hay, se generan
  local dir
  dir=$(db_campo "$id" carpeta)
  if [ -z "$dir" ] || [ ! -f "$dir/meta.json" ]; then
    cmd_cv "$id" ${perfil_cv:+--perfil "$perfil_cv"} || morir "No se pudo generar el CV"
    dir=$(db_campo "$id" carpeta)
  fi

  # Plataforma y URL del formulario
  local url plat
  url=$(db_campo "$id" "COALESCE(NULLIF(url_aplicar,''), url)")
  plat=$(db_campo "$id" plataforma)
  if [ -z "$plat" ] || [ "$plat" = web ] || [ "$plat" = desconocida ]; then
    IFS=$'\t' read -r plat url < <(ats_detectar "$url")
    db "UPDATE ofertas SET plataforma=$(sql_txt "$plat"), url_aplicar=$(sql_txt "$url") WHERE id=$(sql_txt "$id")"
  fi
  if [ "$plat" = email ] || [[ $url == mailto:* ]]; then
    info "Esta oferta se solicita por email: ${url#mailto:}"
    info "Adjunta los PDF de $dir (la carta en texto está en carta.txt)."
    db_estado "$id" pendiente "Aplicar por email: ${url#mailto:}"
    return 0
  fi

  # LinkedIn: apagado por defecto (sus condiciones prohíben automatizar); si está activo, tope diario y CV guardado
  local extra=()
  if [ "$plat" = linkedin ] && [ "${LINKEDIN:-0}" != 1 ]; then
    morir "LinkedIn está desactivado (LINKEDIN=0). Ábrela con «js abrir ${id}» y solicítala a mano, o activa LINKEDIN=1 en config/local.env"
  fi
  if [ "$plat" = linkedin ]; then
    if [ $submit = 1 ] && [ "$(_linkedin_hoy)" -ge "$LINKEDIN_MAX_DIA" ]; then
      aviso "Ya van $(_linkedin_hoy) Easy Apply hoy (tope LINKEDIN_MAX_DIA=$LINKEDIN_MAX_DIA): relleno sin enviar."
      submit=0
    fi
    # Nombre del CV ya guardado en LinkedIn (perfil.env); vacío = el que LinkedIn tenga marcado
    local p cv_guardado
    p=$(jq -r .perfil "$dir/meta.json")
    if [ "$p" = sistemas ]; then cv_guardado=$(perfil_valor LINKEDIN_CV_SISTEMAS); else cv_guardado=$(perfil_valor LINKEDIN_CV_FULLSTACK); fi
    [ -n "$cv_guardado" ] && extra+=(--cv-linkedin "$cv_guardado")
    [ $subir = 1 ] && extra+=(--subir-cv)
  fi
  local modo=()
  [ $submit = 1 ] && modo+=(--submit)
  [ $headless = 1 ] && modo+=(--headless)
  [ $prueba = 1 ] && modo+=(--prueba)
  extra+=(${modo[@]+"${modo[@]}"})

  info "${_N}$(db_campo "$id" empresa) — $(db_campo "$id" titulo)${_0}"
  info "  $plat · $url"
  [ $prueba = 1 ] && info "  modo prueba: rellena sin ventana, hace una captura y NO envía"
  [ $submit = 1 ] && info "  modo envío automático: envía solo si no queda nada pendiente"
  [ $submit = 0 ] && [ $prueba = 0 ] && info "  modo revisión: rellena y espera a que revises y envíes tú"

  local res
  res=$(NAVEGADOR_AUTOMATIZAR="${NAVEGADOR_AUTOMATIZAR:-}" node "$RAIZ/node/aplicar.mjs" \
          --url "$url" --plataforma "$plat" --dir "$dir" --perfil "$RAIZ/data/navegador" ${extra[@]+"${extra[@]}"} | tail -1)
  [ -n "$res" ] || morir "El navegador no devolvió resultado"
  printf '%s\n' "$res" > "$dir/aplicar-$(date +%Y%m%d-%H%M%S).json"

  local estado
  estado=$(jq -r .estado <<< "$res")
  jq -r '.rellenados | length | "  rellenados: \(.) campos"' <<< "$res" >&2
  jq -r '.pendientes[]? | "  falta: \(.)"' <<< "$res" >&2
  jq -r '.errores[]? | "  error: \(.)"' <<< "$res" >&2
  jq -r '.notas[]? | "  nota: \(.)"' <<< "$res" >&2
  jq -r 'select(.captura) | "  captura: \(.captura)"' <<< "$res" >&2

  case $estado in
    enviada)
      db_estado "$id" enviada "Enviada por $plat el $(date '+%d/%m/%Y %H:%M')"
      db_historial "$id" "aplicar:enviada" "$plat"
      ok "Enviada" ;;
    externa)
      local ext
      ext=$(jq -r '.externa // empty' <<< "$res")
      if [ -n "$ext" ] && [ "$intento" = 0 ]; then
        IFS=$'\t' read -r plat ext < <(ats_detectar "$ext")
        db "UPDATE ofertas SET url_aplicar=$(sql_txt "$ext"), plataforma=$(sql_txt "$plat") WHERE id=$(sql_txt "$id")"
        info "  La oferta se solicita fuera de LinkedIn ($plat): sigo allí."
        APLICAR_INTENTO=1 cmd_aplicar "$id" ${modo[@]+"${modo[@]}"}
      else
        aviso "Sin Easy Apply y sin enlace externo: ábrela con «js abrir ${id}»"
      fi ;;
    prueba) ok "Prueba hecha (no se ha enviado nada)" ;;
    manual|sin-sesion)
      db_estado "$id" pendiente "$(jq -r '.notas | join(" ")' <<< "$res")"
      aviso "Queda pendiente: $(jq -r '.notas | join(" ")' <<< "$res")" ;;
    *)
      [ $prueba = 1 ] && { aviso "La prueba falló (no cambio el estado de la oferta)"; return 1; }
      db_estado "$id" pendiente "$(jq -r '[.pendientes[]?, .errores[]?] | join("; ")' <<< "$res" | cut -c1-300)"
      aviso "No consta como enviada. Si la enviaste tú, márcala: js marcar $id enviada" ;;
  esac
}

# js lote: aplica a las ofertas en estado «candidata», de más a menos puntos
cmd_lote() {
  local args=() max=10 ids id n=0
  while [ $# -gt 0 ]; do
    case $1 in
      --max) max=$2; shift ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  ids=$(db "SELECT id FROM ofertas WHERE estado='candidata' ORDER BY puntos DESC LIMIT $max")
  [ -n "$ids" ] || { info "No hay ofertas en estado «candidata». Márcalas con: js marcar ID candidata"; return 0; }
  # Con --submit se envían sin revisión: se enseña la lista y se pide confirmación escrita
  local a enviar=0 resp
  for a in ${args[@]+"${args[@]}"}; do [ "$a" = --submit ] && enviar=1; done
  if [ $enviar = 1 ]; then
    [ -t 0 ] || morir "js lote --submit pide confirmación: ejecútalo en una terminal"
    info "Con --submit se envían estas candidaturas sin que las revises una a una:"
    while read -r id; do
      [ -n "$id" ] && info "  · $id — $(db_campo "$id" empresa) — $(db_campo "$id" titulo)"
    done <<< "$ids"
    read -r -p "Escribe «si» para enviarlas: " resp
    [ "$resp" = si ] || { info "Cancelado: no se ha enviado nada."; return 0; }
  fi
  info "Voy a aplicar a $(printf '%s\n' "$ids" | grep -c .) ofertas."
  while read -r id; do
    [ -n "$id" ] || continue
    n=$((n + 1))
    info ""; info "${_N}[$n] $id${_0}"
    cmd_aplicar "$id" ${args[@]+"${args[@]}"} || aviso "Falló $id"
    # Pausa entre candidaturas (más larga en LinkedIn)
    if [ "$(db_campo "$id" plataforma)" = linkedin ]; then sleep $((45 + RANDOM % 60)); else sleep 5; fi
  done <<< "$ids"
}
