# jobscrap: búsqueda de empleo en Islandia sin IA (bash + curl + jq + sqlite3; Playwright para formularios)
#
#   make instalar    instala y comprueba todas las dependencias (macOS con Homebrew o Linux con apt)
#   make comprobar   prueba rápida sin red: sintaxis, reglas y un CV de ejemplo
#   make scrap       busca ofertas en todas las fuentes y enseña las nuevas
#   make nuevas      lista las ofertas nuevas con puntos ≥ UMBRAL
#   make login       abre el navegador del script para iniciar sesión en LinkedIn y Alfreð
#   make enlace      instala el comando «js» en ~/.local/bin
#
# Todo lo demás: bin/js ayuda

.PHONY: claude instalar comprobar scrap nuevas login enlace ayuda

claude:
	claude --resume d16bac7d-cd76-40f1-97cf-b39fee3555c6

instalar:
	@bin/instalar

comprobar:
	@bin/comprobar

scrap:
	@bin/js scrap

nuevas:
	@bin/js nuevas

login:
	@bin/js linkedin-login

enlace:
	@mkdir -p $(HOME)/.local/bin && ln -sf "$(CURDIR)/bin/js" "$(HOME)/.local/bin/js"
	@echo "✓ Comando «js» en ~/.local/bin (añádelo al PATH si no lo está)"

ayuda:
	@bin/js ayuda
