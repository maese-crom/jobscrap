# jobscrap

[![comprobar](https://github.com/maese-crom/jobscrap/actions/workflows/comprobar.yml/badge.svg)](https://github.com/maese-crom/jobscrap/actions/workflows/comprobar.yml)

*[Versión en español](README.es.md)*

Finds job openings in Iceland, tailors the CV and cover letter to each one and fills in the application forms. **No AI involved**: everything is rules, templates and scripts (bash, `curl`, `jq`, `sqlite3`), with Node and Playwright used only for web forms.

I built it as a personal tool for my own job search in Iceland. The command names, messages and code comments are in Spanish.

```
 sources (public APIs)                      rules (TSV)               your data (JSON)
            │                                    │                          │
            ▼                                    ▼                          ▼
   js scrap ──► SQLite ──► scoring ──► js nuevas ──► js cv ──► tailored CV + cover letter (1-page PDFs)
                                                       │
                                                       ▼
                                    js aplicar ──► form filled in ──► you review and submit
```

- **Search.** Reads the public APIs of the Icelandic job portals (Alfreð, 50skills, umsokn.is) and of international applicant tracking systems (Greenhouse, Ashby, Lever, Teamtailor, Recruitee, Workable, BambooHR and Workday), plus LinkedIn if you turn it on. Everything goes into SQLite and is re-read without duplicates.
- **Filter.** Scores each opening with editable rules: keywords, seniority (junior or senior), years of experience required, whether Icelandic is mandatory, location, and whether a remote job hires in Iceland. Each opening gets warnings such as "requires a degree" or "shifts or on-call".
- **CV and cover letter.** Picks one of two CVs (systems or full-stack) to match the opening, orders projects, experience and skills by relevance, and assembles the cover letter from your own paragraphs. If the opening asks for something you don't have (years, a degree, a technology), the letter acknowledges it with an honest sentence that you wrote. It checks that each PDF fits on one page and trims it if not.
- **Detect the ATS.** Tells you which platform an opening or a company uses, including the Icelandic ones and the usual paths (`/storf`, `/laus-storf`, `/atvinna`, `/umsokn`, `/careers`, `/jobs`).
- **Apply.** Opens the form, uploads the PDFs and answers each question from a rules table. By default it **stops so that you review and submit it yourself**.

> It's a personal tool: the CV, cover letter and answers belong to whoever uses it. The repository ships with sample data for a certain **John Doe**.

## Installation

```sh
git clone https://github.com/maese-crom/jobscrap.git && cd jobscrap
make instalar        # dependencies, Playwright and its Chromium, and an offline test
make login           # optional: sign in to Alfreð (and LinkedIn, if enabled) in the script's browser
make enlace          # optional: installs the «js» command in ~/.local/bin
```

`make instalar` uses Homebrew on macOS (`Brewfile`) and apt on Linux, and checks the minimum versions:

| Tool | Minimum | Used for |
|---|---|---|
| bash | 3.2 (the macOS one works) | everything |
| curl | — | downloads |
| jq | 1.7 | JSON, scoring and the CV and cover letter templates |
| sqlite3 | 3.38 | database (`->>` operator, `-json`) |
| perl + HTML::Entities, JSON::PP | — | HTML → text (bundled with macOS; on Linux, `libhtml-parser-perl`) |
| poppler | — | `pdfunite` and `pdfinfo` |
| Node | 20 | Playwright, pinned in `package-lock.json` |
| Chrome, Brave or Chromium | — | HTML → PDF; if none is found, Playwright's Chromium is used |

`make comprobar` runs a quick offline test. It checks the syntax of every script and that the regexes in the rules are valid. Then it generates a CV and a cover letter for a made-up opening, with the sample data and with yours if present.

On every push, GitHub Actions installs everything from scratch on Ubuntu (`make instalar`), runs `shellcheck` and runs that same test (`.github/workflows/comprobar.yml`).

## Your data

Three files hold your personal data and are **never committed** (they are in `.gitignore`):

| File | What it is | Template |
|---|---|---|
| `config/perfil.env` | data for the forms: name, contact details, salary, start date, kennitala… | `config/perfil.ejemplo.env` |
| `cv/cv.json` | the CV content, with versions for the "systems" and "full-stack" profiles | `cv/cv.ejemplo.json` |
| `cv/carta.json` | the bank of cover letter paragraphs | `cv/carta.ejemplo.json` |

```sh
cp config/perfil.ejemplo.env config/perfil.env
cp cv/cv.ejemplo.json cv/cv.json
cp cv/carta.ejemplo.json cv/carta.json
# …and edit them with your own
```

If one is missing, jobscrap uses the template and warns you. That way it works straight after cloning, but `js aplicar` **refuses to submit** with John Doe's data (`--prueba` still lets you test). To move your data to another computer, copy those three files; you can also keep them in a private repository or gist.

`data/` (openings, cache and **browser sessions**) and `salida/` (the generated PDFs) are not committed either. On a new computer, run `make login` again.

## Daily use

```sh
js scrap                 # searches every source and shows the new openings that score
js scrap alfred 50skills # only some sources
js nuevas                # new openings scoring ≥ UMBRAL (--todas, --min N, --estado E, --fuente F)
js ver ID                # full record (ID, unique prefix or URL)
js abrir ID              # opens the posting in the browser
js marcar ID candidata   # or descartada, vista, enviada, rechazada…
js url https://…         # adds a single opening from any website and scores it

js cv ID                 # CV + cover letter in salida/<company>-<role>/ (--perfil, --porque "sentence", --abrir)
js pdf salida/<folder>   # rebuilds the PDFs after editing cv.html or carta.html

js aplicar ID            # fills in the form and waits for you to review and submit
js aplicar ID --submit   # submits only if everything is answered and there is no captcha
js aplicar ID --prueba   # fills in headless, takes a screenshot and NEVER submits
js lote [--submit]       # applies to every «candidata» (--max N); --submit asks for confirmation

js ats URL               # which ATS does this opening use?
js ats buscar empresa.is --guardar   # finds a company's ATS and adds it to config/empresas.tsv
js estado                # summary by status and latest activity
js ayuda                 # every command
```

The sources for `js scrap` are `alfred`, `50skills`, `umsokn`, `greenhouse`, `ashby`, `lever`, `recruitee`, `workable`, `teamtailor`, `bamboohr` and `workday`, plus `linkedin` if you enable it (see [Known limits](#known-limits)).

Each set of generated documents goes to `salida/<company>-<role>/`: the CV, the cover letter and both together as PDFs (`Name-Surname-CV.pdf`, `…-Cover-Letter.pdf`, `…-CV-and-Cover-Letter.pdf`); the editable HTML; the cover letter and CV as plain text, to paste into "why us?" fields; the posting as text; and `meta.json`.

## How it works

### Sources

| Source | How it is read |
|---|---|
| Alfreð | the `userapi.alfred.is` API; requirements and mandatory languages come from the posting page (`__NEXT_DATA__`) |
| 50skills | `static-jobs-api.50skills.app/public/<company>/jobs.json` |
| umsokn.is | the listing HTML, and the posting text from the Next.js payload |
| Greenhouse, Ashby, Lever, Recruitee, Workable | their public job board APIs |
| Teamtailor | `jobs.rss` on the company's domain (custom domains too, such as `atvinna.<company>.is`) |
| BambooHR | `/careers/list` and `/careers/<id>/detail` |
| Workday | the careers site's `cxs` API |
| LinkedIn (off by default) | the public guest API and, if it returns 429, a search with your session in the script's browser |

The companies watched on each ATS are listed in `config/empresas.tsv`. For international ATSs, only openings in Iceland or remote ones are kept (`UBICACION_RE` in `config/ajustes.env`).

### Scoring

`config/palabras.tsv` assigns tags (`sys`, `net`, `dc`, `sec`, `cloud`, `devops`, `db`, `backend`, `frontend`, `mobile`, `qa`, `support`, `ai`, `hw`) based on keywords. The title weighs more than the description. `config/filtros.tsv` adds or subtracts points and leaves warnings. For example:
- senior, management or "4+ years": subtracts;
- junior: adds;
- Alfreð marks Icelandic as mandatory, or the posting is in Icelandic: subtracts;
- remote outside Europe: subtracts;
- outside Reykjavík, kennitala, driving licence or shifts: only leaves a warning.

If you keep a log of your applications in Markdown, put its path in `OFERTAS_MD` (`config/ajustes.env`). Openings whose URL appears there are marked as «conocida» (already known).

### CV and cover letter

`jq` turns `cv/cv.json` and `cv/carta.json` into HTML with the styles in `cv/estilo-*.css`, and headless Chrome, Brave or Chromium prints it to PDF:
- **Profile.** "systems" or "full-stack" is chosen from the opening's tags, or the one you force with `--perfil`.
- **Order.** Projects, bullet points and skills are sorted by the tags they share with the opening, plus their `prioridad`.
- **Cover letter.** It has an introduction (role, general application or remote) and the best paragraphs from `puntos`, at most one per group, followed by an example if there is room. Then come the "gaps" that match the posting (no degree, no data center experience, fewer years than required) and a sentence about the technologies they ask for that you haven't used. It ends with languages, plus another sentence if the posting mentions Icelandic.
- **One page.** If something doesn't fit, it is regenerated with fewer blocks until it does.

### Applying

`node/aplicar.mjs` opens the opening with Playwright in its own browser profile (`data/navegador`). It clicks "Apply" and walks through the form, including iframes and multi-step forms. It answers each field from `config/respuestas.tsv`: question regex → answer. An answer can contain `${VARIABLES}` from `perfil.env` or special values: `@cv`, `@carta`, `@combinado`, `@fecha`, `@marcar`, `@saltar`, `@opcion:X` and `text||number`.

There are three modes:
- **Default:** fills in the form, shows what is still missing and waits for you to submit. It detects the confirmation page and marks the opening as «enviada» (sent).
- **`--submit`:** submits only if no required question is left unanswered and there is no captcha.
- **`--prueba`:** fills in headless, saves a screenshot and **never** submits.

Safeguards:
- While opening the form and moving between steps, it never clicks a button whose text looks like "submit" (`ENVIO_PROHIBIDO` in `node/lib/plataformas.mjs`).
- `js lote --submit` lists the openings and sends nothing until you type «si».
- LinkedIn is off by default. If you enable it, Easy Apply has a daily cap (`LINKEDIN_MAX_DIA`).

Tested with `--prueba` on Greenhouse, Lever, Ashby, 50skills, umsokn.is, Teamtailor and BambooHR. Everything else goes through the same generic form filler.

To see what the form filler decides for each field: `JS_DEBUG=1 js aplicar ID --prueba`.

## Where to change what

| File | What |
|---|---|
| `config/ajustes.env` | paths, score threshold, valid locations, browser, LinkedIn (off, days, pages, daily cap) |
| `config/local.env` | optional and **not committed**: overrides `ajustes.env` on your computer (for example, `LINKEDIN=1`) |
| `config/perfil.env` | your data for the forms (see [Your data](#your-data)) |
| `config/respuestas.tsv` | question (regex) → answer; the first match wins |
| `config/palabras.tsv` | keywords → tag and weight |
| `config/filtros.tsv` | rules that add or subtract points and leave warnings |
| `config/empresas.tsv` | companies to watch on each ATS |
| `config/plataformas.tsv` | URL → platform |
| `cv/cv.json`, `cv/carta.json` | CV content and the bank of cover letter paragraphs |
| `cv/estilo-cv.css`, `cv/estilo-carta.css` | PDF design |
| `node/lib/plataformas.mjs` | how to open and submit on each ATS, and confirmation texts |

## Layout

```
bin/js            main command (js ayuda)
bin/instalar      installs and checks dependencies (make instalar)
bin/comprobar     quick offline test (make comprobar)
lib/*.sh          sources, database, scoring, ATS, CV and applying
lib/*.jq          scoring and the CV and cover letter templates
node/             Playwright: forms, LinkedIn and login
config/           rules and settings (TSV and .env)
cv/               CV and cover letter data, and styles
data/             database, cache and browser sessions (not committed)
salida/           generated CVs, cover letters and screenshots (not committed)
```

## Known limits

- **Workday** requires creating an account: the script opens the opening and stops.
- Visible **reCAPTCHA and hCaptcha** challenges (BambooHR, sometimes Lever) are yours to solve; with `--submit` it won't submit.
- Some 50skills forms validate the **kennitala** (Icelandic ID number) and stay pending until you have one.
- **Alfreð** applications use your Alfreð profile and its "Hæfni" block (0-5), which you decide.
- **Teamtailor** asks you to confirm your email after submitting.
- **LinkedIn** forbids automation in its terms of use, so it is **off** by default. If you enable it (`LINKEDIN=1` in `config/local.env`), the script goes slowly and has a daily cap, but the risk to the account is yours.
- Open questions ("why us?") get the cover letter text. If you want something better, write it before submitting.
- Sources depend on third-party APIs and pages that can change without notice.

## License

[MIT](LICENSE).
