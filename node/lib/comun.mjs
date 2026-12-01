// Utilidades comunes de los scripts de Node (solo los usa bin/js).
import { readFileSync, existsSync, mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';

export const RAIZ = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');

// --- Argumentos: --clave valor y --bandera ---
export function argumentos(argv = process.argv.slice(2)) {
  const a = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const x = argv[i];
    if (x.startsWith('--')) {
      const k = x.slice(2);
      const sig = argv[i + 1];
      if (sig === undefined || sig.startsWith('--')) a[k] = true;
      else { a[k] = sig; i++; }
    } else a._.push(x);
  }
  return a;
}

export const log = (...m) => console.error(...m);
export const espera = (ms) => new Promise((r) => setTimeout(r, ms));
export const azar = (min, max) => Math.floor(min + Math.random() * (max - min));

// --- Datos personales (CLAVE="valor"): bin/js pasa la ruta en JS_PERFIL. Sin ella, config/perfil.env
// o, si no existe, el de ejemplo (John Doe). ---
export function leerPerfil(ruta = process.env.JS_PERFIL
  || [join(RAIZ, 'config', 'perfil.env'), join(RAIZ, 'config', 'perfil.ejemplo.env')].find((f) => existsSync(f))) {
  const p = {};
  for (const l of readFileSync(ruta, 'utf8').split('\n')) {
    const m = l.match(/^\s*([A-Z_][A-Z0-9_]*)\s*=\s*"?(.*?)"?\s*$/);
    if (m) p[m[1]] = m[2];
  }
  return p;
}

// --- config/respuestas.tsv: regex TAB respuesta (con ${VARIABLES}) ---
export function leerReglas(perfil, ruta = join(RAIZ, 'config', 'respuestas.tsv')) {
  const reglas = [];
  for (const l of readFileSync(ruta, 'utf8').split('\n')) {
    if (!l.trim() || l.trim().startsWith('#')) continue;
    const [re, valor] = l.split('\t');
    if (valor === undefined) continue;
    try {
      reglas.push({
        re: new RegExp(re, 'i'),
        fuente: re,
        valor: valor.replace(/\$\{([A-Z_]+)\}/g, (_, k) => perfil[k] ?? ''),
      });
    } catch (e) {
      log(`⚠ Regla mal escrita en respuestas.tsv: ${re} (${e.message})`);
    }
  }
  return reglas;
}

export function buscarRegla(reglas, etiqueta) {
  const t = (etiqueta || '').replace(/\s+/g, ' ').trim();
  if (!t) return null;
  return reglas.find((r) => r.re.test(t)) || null;
}

// --- Documentos generados por «js cv» (salida/<carpeta>/meta.json) ---
export function leerDocumentos(dir) {
  if (!dir) return {};
  const meta = JSON.parse(readFileSync(join(dir, 'meta.json'), 'utf8'));
  const r = (f) => (f && existsSync(join(dir, f)) ? join(dir, f) : null);
  const texto = (f) => (r(f) ? readFileSync(join(dir, f), 'utf8').trim() : '');
  return {
    meta,
    cv: r(meta.cv),
    carta: r(meta.carta),
    combinado: r(meta.combinado),
    cartaTxt: texto(meta.carta_txt),
    cvTxt: texto(meta.cv_txt),
  };
}

// --- Navegador con perfil persistente (data/navegador): guarda las sesiones de LinkedIn y Alfreð ---
export async function abrirNavegador({ perfilDir, headless = false, ejecutable } = {}) {
  const dir = perfilDir || join(RAIZ, 'data', 'navegador');
  mkdirSync(dir, { recursive: true });
  const opciones = {
    headless,
    viewport: { width: 1280, height: 900 },
    locale: 'en-US',
    timezoneId: 'Atlantic/Reykjavik',
    args: ['--disable-blink-features=AutomationControlled'],
  };
  const exe = ejecutable || process.env.NAVEGADOR_AUTOMATIZAR;
  if (exe) opciones.executablePath = exe;
  const ctx = await chromium.launchPersistentContext(dir, opciones);
  ctx.setDefaultTimeout(15000);
  return ctx;
}

// Cierra banners de cookies (prefiere rechazar).
export async function cookies(page) {
  for (const re of [/^(reject all|reject|decline( all)?|only necessary|necessary only|hafna( öllu)?|rechazar)/i,
                    /^(accept all|accept|allow all|samþykkja( allt)?|leyfa allt|aceptar|dismiss|loka)$/i]) {
    const b = page.getByRole('button', { name: re }).first();
    if (await b.isVisible().catch(() => false)) {
      await b.click().catch(() => {});
      await espera(500);
      return;
    }
  }
}

// Espera a que el usuario cierre el navegador (o la pestaña).
export function esperarCierre(ctx, page) {
  return new Promise((ok) => {
    let hecho = false;
    const fin = () => { if (!hecho) { hecho = true; ok(); } };
    ctx.on('close', fin);
    page?.on('close', fin);
  });
}
