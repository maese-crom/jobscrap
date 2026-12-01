# jobscrap

[![comprobar](https://github.com/maese-crom/jobscrap/actions/workflows/comprobar.yml/badge.svg)](https://github.com/maese-crom/jobscrap/actions/workflows/comprobar.yml)

*[English version](README.md)*

Busca ofertas de trabajo en Islandia, adapta el CV y la carta a cada una y rellena los formularios de candidatura. **Sin IA**: todo son reglas, plantillas y scripts (bash, `curl`, `jq`, `sqlite3`), con Node y Playwright solo para los formularios web.

```
 fuentes (APIs públicas)                    reglas (TSV)              tus datos (JSON)
            │                                    │                          │
            ▼                                    ▼                          ▼
   js scrap ──► SQLite ──► puntuación ──► js nuevas ──► js cv ──► CV + carta en PDF (1 página)
                                                          │
                                                          ▼
                                       js aplicar ──► formulario relleno ──► revisas y envías
```

- **Buscar.** Lee las APIs públicas de los portales islandeses (Alfreð, 50skills, umsokn.is) y de los ATS internacionales (Greenhouse, Ashby, Lever, Teamtailor, Recruitee, Workable, BambooHR y Workday) y, si lo activas, LinkedIn. Guarda todo en SQLite y vuelve a leerlo sin duplicar.
- **Filtrar.** Puntúa cada oferta con reglas que puedes editar: palabras clave, nivel (junior o senior), años de experiencia que pide, si exige islandés, la ubicación y si el remoto contrata en Islandia. Cada oferta sale con avisos como «pide titulación» o «turnos o guardias».
- **CV y carta.** Elige entre dos CV (sistemas o fullstack) según la oferta, ordena proyectos, experiencia y habilidades por relevancia y monta la carta con tus propios párrafos. Si la oferta pide algo que no tienes (años, titulación, una tecnología), la carta lo reconoce con una frase honesta que tú escribiste. Comprueba que cada PDF ocupa 1 página y, si no, recorta.
- **Detectar el ATS.** Dice qué plataforma usa una oferta o una empresa, incluidos los ATS islandeses y las rutas típicas (`/storf`, `/laus-storf`, `/atvinna`, `/umsokn`, `/careers`, `/jobs`).
- **Aplicar.** Abre el formulario, sube los PDF y responde cada pregunta según una tabla de reglas. Por defecto **se para para que revises y envíes tú**.

> Es una herramienta personal: el CV, la carta y las respuestas son de quien la usa. El repositorio trae datos de ejemplo de un tal **John Doe**.

## Instalación

```sh
git clone https://github.com/maese-crom/jobscrap.git && cd jobscrap
make instalar        # dependencias, Playwright y su Chromium, y una prueba sin red
make login           # opcional: inicia sesión en Alfreð (y en LinkedIn, si lo activas) en el navegador del script
make enlace          # opcional: instala el comando «js» en ~/.local/bin
```

`make instalar` usa Homebrew en macOS (`Brewfile`) y apt en Linux, y comprueba las versiones mínimas:

| Herramienta | Mínimo | Para qué |
|---|---|---|
| bash | 3.2 (vale el de macOS) | todo |
| curl | — | descargas |
| jq | 1.7 | JSON, puntuación y plantillas del CV y la carta |
| sqlite3 | 3.38 | base de datos (operador `->>`, `-json`) |
| perl + HTML::Entities, JSON::PP | — | HTML → texto (vienen con macOS; en Linux, `libhtml-parser-perl`) |
| poppler | — | `pdfunite` y `pdfinfo` |
| Node | 20 | Playwright, con la versión fijada en `package-lock.json` |
| Chrome, Brave o Chromium | — | HTML → PDF; si no hay ninguno, se usa el Chromium de Playwright |

`make comprobar` hace una prueba rápida sin red. Revisa la sintaxis de todos los scripts y que las regex de las reglas sean válidas. Después genera un CV y una carta de una oferta inventada, con los datos de ejemplo y con los tuyos si existen.

En cada push, GitHub Actions instala todo desde cero en Ubuntu (`make instalar`), pasa `shellcheck` y ejecuta esa misma prueba (`.github/workflows/comprobar.yml`).

## Tus datos

Tres archivos tienen tus datos personales y **no se suben a git** (están en `.gitignore`):

| Archivo | Qué es | Plantilla |
|---|---|---|
| `config/perfil.env` | datos para los formularios: nombre, contacto, salario, fecha de inicio, kennitala… | `config/perfil.ejemplo.env` |
| `cv/cv.json` | el contenido del CV, con versiones para los perfiles «sistemas» y «fullstack» | `cv/cv.ejemplo.json` |
| `cv/carta.json` | el banco de párrafos de la carta | `cv/carta.ejemplo.json` |

```sh
cp config/perfil.ejemplo.env config/perfil.env
cp cv/cv.ejemplo.json cv/cv.json
cp cv/carta.ejemplo.json cv/carta.json
# …y edítalos con los tuyos
```

Si falta alguno, jobscrap usa la plantilla y te avisa. Así funciona nada más clonarlo, pero `js aplicar` **se niega a enviar** con los datos de John Doe (con `--prueba` sí deja probar). Para llevarte tus datos a otro PC, copia esos tres archivos; también puedes guardarlos en un repositorio o gist privado.

Tampoco se suben `data/`, con las ofertas, la caché y **las sesiones del navegador**, ni `salida/`, con los PDF generados. En un PC nuevo hay que repetir `make login`.

## Uso diario

```sh
js scrap                 # busca en todas las fuentes y enseña las nuevas que puntúan
js scrap alfred 50skills # solo algunas fuentes
js nuevas                # nuevas con puntos ≥ UMBRAL (--todas, --min N, --estado E, --fuente F)
js ver ID                # ficha completa (ID, prefijo único o URL)
js abrir ID              # abre el anuncio en el navegador
js marcar ID candidata   # o descartada, vista, enviada, rechazada…
js url https://…         # añade una oferta suelta de cualquier web y la puntúa

js cv ID                 # CV + carta en salida/<empresa>-<puesto>/ (--perfil, --porque "frase", --abrir)
js pdf salida/<carpeta>  # rehace los PDF tras editar cv.html o carta.html

js aplicar ID            # rellena el formulario y espera a que revises y envíes tú
js aplicar ID --submit   # envía solo si todo está respondido y no hay captcha
js aplicar ID --prueba   # rellena sin ventana, hace una captura y NO envía nunca
js lote [--submit]       # aplica a todas las «candidata» (--max N); con --submit pide confirmación

js ats URL               # ¿qué ATS usa esta oferta?
js ats buscar empresa.is --guardar   # busca el ATS de una empresa y la añade a config/empresas.tsv
js estado                # resumen por estado y últimos movimientos
js ayuda                 # todos los comandos
```

Las fuentes de `js scrap` son `alfred`, `50skills`, `umsokn`, `greenhouse`, `ashby`, `lever`, `recruitee`, `workable`, `teamtailor`, `bamboohr` y `workday`, más `linkedin` si lo activas (ver [Límites conocidos](#límites-conocidos)).

Cada documento generado se guarda en `salida/<empresa>-<puesto>/`. Son el CV, la carta y los dos juntos en PDF (`Nombre-Apellido-CV.pdf`, `…-Cover-Letter.pdf`, `…-CV-and-Cover-Letter.pdf`); los HTML editables; la carta y el CV en texto, que se pegan en los campos «why us?»; el anuncio en texto; y `meta.json`.

## Cómo funciona

### Fuentes

| Fuente | Cómo se lee |
|---|---|
| Alfreð | API `userapi.alfred.is`; los requisitos y los idiomas exigidos salen de la ficha (`__NEXT_DATA__`) |
| 50skills | `static-jobs-api.50skills.app/public/<empresa>/jobs.json` |
| umsokn.is | HTML del listado y el texto del anuncio del payload de Next.js |
| Greenhouse, Ashby, Lever, Recruitee, Workable | sus APIs públicas de ofertas |
| Teamtailor | `jobs.rss` del dominio de la empresa (también dominios propios, como `atvinna.<empresa>.is`) |
| BambooHR | `/careers/list` y `/careers/<id>/detail` |
| Workday | la API `cxs` del sitio de empleo |
| LinkedIn (apagado por defecto) | API pública de invitado y, si da 429, búsqueda con tu sesión desde el navegador del script |

Las empresas que se vigilan en cada ATS están en `config/empresas.tsv`. En los ATS internacionales solo se guardan las ofertas de Islandia o en remoto (`UBICACION_RE` en `config/ajustes.env`).

### Puntuación

`config/palabras.tsv` asigna etiquetas (`sys`, `net`, `dc`, `sec`, `cloud`, `devops`, `db`, `backend`, `frontend`, `mobile`, `qa`, `support`, `ai`, `hw`) según palabras clave. El título pesa más que la descripción. `config/filtros.tsv` suma o resta puntos y deja avisos. Por ejemplo:
- senior, dirección o «4+ años»: resta;
- junior: suma;
- Alfreð marca el islandés como imprescindible, o el anuncio está en islandés: resta;
- remoto fuera de Europa: resta;
- fuera de Reikiavik, kennitala, carné o turnos: solo deja aviso.

Si llevas un registro de candidaturas en Markdown, pon su ruta en `OFERTAS_MD` (`config/ajustes.env`). Las ofertas cuya URL aparezca ahí se marcan como «conocida».

### CV y carta

`jq` convierte `cv/cv.json` y `cv/carta.json` en HTML con los estilos de `cv/estilo-*.css`, y Chrome, Brave o Chromium en modo headless lo pasa a PDF:
- **Perfil.** Según las etiquetas de la oferta se elige «sistemas» o «fullstack», o el que fuerces con `--perfil`.
- **Orden.** Los proyectos, las viñetas y las habilidades se ordenan por las etiquetas que comparten con la oferta, más su `prioridad`.
- **Carta.** Lleva una introducción (puesto, candidatura general o remoto) y los mejores párrafos de `puntos`, uno por grupo como mucho. Le sigue un ejemplo, si hay sitio. Después van los «huecos» que encajan con el anuncio (sin titulación, sin experiencia en centro de datos, más años de los que tienes) y una frase sobre las tecnologías que piden y no has usado. Termina con los idiomas: si el anuncio menciona el islandés, otra frase.
- **1 página.** Si algo no cabe, se vuelve a generar con menos bloques hasta que entra.

### Aplicar

`node/aplicar.mjs` abre la oferta con Playwright en un perfil de navegador propio (`data/navegador`). Pulsa «Apply» y recorre el formulario, también dentro de iframes y en varios pasos. Responde cada campo con `config/respuestas.tsv`: regex de la pregunta → respuesta. Esa respuesta puede llevar `${VARIABLES}` de `perfil.env` o valores especiales: `@cv`, `@carta`, `@combinado`, `@fecha`, `@marcar`, `@saltar`, `@opcion:X` y `texto||número`.

Hay tres modos:
- **Por defecto:** rellena, enseña lo que queda pendiente y espera a que tú envíes. Detecta la confirmación y marca la oferta como «enviada».
- **`--submit`:** envía solo si no queda ninguna pregunta obligatoria sin responder ni hay captcha.
- **`--prueba`:** rellena sin ventana, guarda una captura y **nunca** envía.

Salvaguardas:
- Al abrir el formulario y al pasar de paso nunca se pulsa un botón cuyo texto parezca «enviar» (`ENVIO_PROHIBIDO` en `node/lib/plataformas.mjs`).
- `js lote --submit` enseña la lista de ofertas y no envía nada hasta que escribes «si».
- LinkedIn viene apagado. Si lo activas, Easy Apply tiene un tope diario (`LINKEDIN_MAX_DIA`).

Probado con `--prueba` en Greenhouse, Lever, Ashby, 50skills, umsokn.is, Teamtailor y BambooHR. En el resto se usa el mismo rellenador genérico.

Para ver qué decide el rellenador en cada campo: `JS_DEBUG=1 js aplicar ID --prueba`.

## Dónde se ajusta cada cosa

| Archivo | Qué |
|---|---|
| `config/ajustes.env` | rutas, umbral de puntos, ubicaciones válidas, navegador, LinkedIn (apagado, días, páginas, tope diario) |
| `config/local.env` | opcional y **no va a git**: sobrescribe `ajustes.env` en tu PC (por ejemplo, `LINKEDIN=1`) |
| `config/perfil.env` | tus datos para los formularios (ver [Tus datos](#tus-datos)) |
| `config/respuestas.tsv` | pregunta (regex) → respuesta; gana la primera que encaja |
| `config/palabras.tsv` | palabras clave → etiqueta y peso |
| `config/filtros.tsv` | reglas que suben o bajan puntos y dejan avisos |
| `config/empresas.tsv` | empresas a vigilar en cada ATS |
| `config/plataformas.tsv` | URL → plataforma |
| `cv/cv.json`, `cv/carta.json` | contenido del CV y banco de párrafos de la carta |
| `cv/estilo-cv.css`, `cv/estilo-carta.css` | diseño de los PDF |
| `node/lib/plataformas.mjs` | cómo abrir y enviar en cada ATS, y textos de confirmación |

## Estructura

```
bin/js            comando principal (js ayuda)
bin/instalar      instala y comprueba dependencias (make instalar)
bin/comprobar     prueba rápida sin red (make comprobar)
lib/*.sh          fuentes, base de datos, puntuación, ATS, CV y aplicar
lib/*.jq          puntuación y plantillas del CV y la carta
node/             Playwright: formularios, LinkedIn y login
config/           reglas y ajustes (TSV y .env)
cv/               datos del CV y la carta, y estilos
data/             base de datos, caché y sesiones del navegador (no va a git)
salida/           CV, cartas y capturas generadas (no va a git)
```

## Límites conocidos

- **Workday** obliga a crear cuenta: el script abre la oferta y para.
- Los **reCAPTCHA y hCaptcha** visibles (BambooHR, a veces Lever) los marcas tú; con `--submit` no envía.
- Algunos formularios de 50skills validan la **kennitala** y quedan pendientes hasta que tengas una.
- **Alfreð** aplica con tu perfil de Alfreð y el bloque «Hæfni» (0-5), que decides tú.
- **Teamtailor** pide confirmar el email después de enviar.
- **LinkedIn** prohíbe automatizar en sus condiciones de uso, así que viene **apagado**. Si lo activas (`LINKEDIN=1` en `config/local.env`), el script va despacio y tiene un tope diario, pero el riesgo para la cuenta es tuyo.
- Las preguntas abiertas («why us?») reciben el texto de la carta. Si quieres algo mejor, escríbelo antes de enviar.
- Las fuentes dependen de APIs y páginas de terceros que pueden cambiar sin aviso.

## Licencia

[MIT](LICENSE).
