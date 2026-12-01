// Rellena (y opcionalmente envía) un formulario de candidatura.
// Uso (lo llama bin/js): node node/aplicar.mjs --url URL --plataforma P --dir salida/x [--submit] [--headless] [--prueba]
// Escribe en stdout un JSON con el resultado: {estado, rellenados, pendientes, errores, captura, url}
//   estado: enviada | pendiente | prueba | manual | sin-sesion | externa | error
import { join } from 'node:path';
import {
  argumentos, leerPerfil, leerReglas, leerDocumentos, abrirNavegador, cookies, esperarCierre, espera, log,
} from './lib/comun.mjs';
import { rellenar, erroresVisibles } from './lib/rellenar.mjs';
import { PLATAFORMAS, EXITO_GENERAL, SIGUIENTE, ENVIO_PROHIBIDO } from './lib/plataformas.mjs';
import { easyApply } from './lib/linkedin.mjs';

const a = argumentos();
const plataforma = a.plataforma || 'web';
const pl = PLATAFORMAS[plataforma] || PLATAFORMAS.web;
const prueba = !!a.prueba;
const headless = !!a.headless || prueba;
const enviar = !!a.submit && !prueba;

const perfil = leerPerfil();
const reglas = leerReglas(perfil);
const docs = { ...leerDocumentos(a.dir), fecha: perfil.FECHA_INICIO };

const salida = (r) => { process.stdout.write(JSON.stringify(r) + '\n'); };
const depurar = (...m) => process.env.JS_DEBUG && log('  ·', ...m);

// Elige el marco (página o iframe) con más campos: Greenhouse o RecruitCRM van a veces en un iframe.
async function marcoConFormulario(page) {
  let mejor = page.mainFrame(), max = -1;
  for (const f of page.frames()) {
    if (/recaptcha|hcaptcha|google\.com\/maps|youtube/.test(f.url())) continue;
    const n = await f.locator('input:not([type=hidden]), textarea, select').count().catch(() => 0);
    if (n > max) { max = n; mejor = f; }
  }
  return mejor;
}

async function hayCaptcha(page) {
  for (const f of page.frames()) {
    const u = f.url();
    if ((/recaptcha\/api2\/anchor/.test(u) && !/size=invisible/.test(u)) || /hcaptcha\.com\/captcha.*checkbox/.test(u)) {
      const el = await f.frameElement().catch(() => null);
      if (el && await el.isVisible().catch(() => false)) return true;
    }
  }
  return false;
}

// boton(objetivo, re, {noEnviar}): con noEnviar descarta cualquier botón que pueda enviar la candidatura.
async function boton(objetivo, re, { noEnviar = false } = {}) {
  for (const rol of ['button', 'link']) {
    const b = objetivo.getByRole(rol, { name: re });
    const n = await b.count().catch(() => 0);
    for (let i = n - 1; i >= 0; i--) {
      if (!(await b.nth(i).isVisible().catch(() => false))) continue;
      if (!(await b.nth(i).isEnabled().catch(() => true))) continue; // p. ej. el botón flotante de Teamtailor
      if (noEnviar) {
        // Por el texto visible y su aria-label (no por type="submit": muchos botones «Apply» lo llevan)
        const t = `${await b.nth(i).innerText().catch(() => '')} ${await b.nth(i).getAttribute('aria-label').catch(() => '') || ''}`;
        if (ENVIO_PROHIBIDO.test(t)) continue;
      }
      return b.nth(i);
    }
  }
  if (noEnviar) return null;
  const inp = objetivo.locator('input[type=submit]').filter({ hasText: re }).first();
  if (await inp.isVisible().catch(() => false)) return inp;
  return null;
}

async function textoPagina(page) {
  const partes = [];
  for (const f of page.frames()) partes.push(await f.locator('body').innerText().catch(() => ''));
  return partes.join('\n');
}

async function main() {
  const ctx = await abrirNavegador({ perfilDir: a.perfil, headless });
  let page = ctx.pages()[0] || await ctx.newPage();
  const res = { estado: 'pendiente', plataforma, url: a.url, rellenados: [], pendientes: [], opcionales: [], errores: [], notas: [] };
  if (pl.nota) res.notas.push(pl.nota);

  try {
    // --- LinkedIn: flujo propio de Easy Apply ---
    if (plataforma === 'linkedin') {
      const r = await easyApply(ctx, page, { url: a.url, reglas, docs, enviar, prueba, perfil, cvGuardado: a['cv-linkedin'], subir: !!a['subir-cv'] });
      Object.assign(res, r);
      if (!headless && r.estado === 'pendiente') await vigilarHastaCierre(ctx, r.page || page, res);
      delete res.page;
      return;
    }

    const url = pl.url ? pl.url(a.url) : a.url;
    res.url = url;
    await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 });
    await espera(2500);
    await cookies(page);

    if (pl.manual) {
      res.estado = 'manual';
      res.notas.push(pl.manual);
      if (!headless) { log(`\n${pl.manual}\nCierra el navegador cuando acabes.`); await vigilarHastaCierre(ctx, page, res); }
      return;
    }
    if (pl.sesion && /\/(login|innskraning|auth)/i.test(page.url())) {
      res.estado = 'sin-sesion';
      res.notas.push('No hay sesión iniciada: ejecuta «js linkedin-login» e inicia sesión también en Alfreð.');
      return;
    }

    // Abrir el formulario si hace falta (botón «Apply»), que a veces abre otra pestaña
    for (const re of pl.abrir || []) {
      // Si el formulario ya está en la página (hay un botón de enviar), no hay nada que abrir.
      const yaEnviar = await boton(await marcoConFormulario(page), pl.enviar || PLATAFORMAS.web.enviar);
      if (yaEnviar) { depurar('formulario ya visible (botón «' + (await yaEnviar.innerText().catch(() => '?')) + '»)'); break; }
      const b = await boton(page, re, { noEnviar: true });
      depurar('abrir', re, '→', b ? await b.innerText().catch(() => '?') : 'no encontrado');
      if (!b) continue;
      const [nueva] = await Promise.all([ctx.waitForEvent('page', { timeout: 4000 }).catch(() => null), b.click().catch(() => {})]);
      if (nueva) { page = nueva; await page.waitForLoadState('domcontentloaded').catch(() => {}); }
      await espera(2500);
      await cookies(page);
      break;
    }

    // Las SPA (50skills, Ashby...) pintan el formulario tarde: espero a que haya campos (hasta 20 s)
    for (let i = 0; i < 20; i++) {
      const f = await marcoConFormulario(page);
      if (await f.locator('input:not([type=hidden]):visible, textarea:visible, select:visible').count().catch(() => 0)) break;
      await espera(1000);
    }
    await cookies(page);

    // Rellenar, pasando de paso si el formulario tiene varios
    let objetivo = await marcoConFormulario(page);
    depurar('marco', objetivo.url().slice(0, 80), 'campos visibles:', await objetivo.locator('input:visible, textarea:visible, select:visible').count().catch(() => '?'));
    for (let paso = 0; paso < 8; paso++) {
      const r = await rellenar(objetivo, { reglas, docs, plataforma });
      res.rellenados.push(...r.rellenados);
      res.pendientes.push(...r.pendientes);
      res.opcionales.push(...r.opcionales);
      if (await boton(objetivo, pl.enviar || PLATAFORMAS.web.enviar)) break;
      const sig = await boton(objetivo, SIGUIENTE, { noEnviar: true });
      if (!sig || r.pendientes.length) break;
      await sig.click().catch(() => {});
      await espera(2500);
      objetivo = await marcoConFormulario(page);
    }
    res.pendientes = [...new Set(res.pendientes)];
    res.opcionales = [...new Set(res.opcionales)];
    const captcha = await hayCaptcha(page);
    if (captcha) res.pendientes.push('captcha (tienes que marcarlo tú)');

    if (prueba) {
      res.estado = 'prueba';
      res.captura = join(a.dir || '.', `captura-${plataforma}.png`);
      await page.screenshot({ path: res.captura, fullPage: true }).catch(() => {});
      return;
    }

    const bEnviar = await boton(objetivo, pl.enviar || PLATAFORMAS.web.enviar);
    if (enviar && bEnviar && res.pendientes.length === 0) {
      await bEnviar.click();
      for (let i = 0; i < 15; i++) {
        await espera(2000);
        if (EXITO_GENERAL.test(await textoPagina(page))) { res.estado = 'enviada'; break; }
      }
      if (res.estado !== 'enviada') {
        res.errores = await erroresVisibles(objetivo);
        res.estado = 'pendiente';
        res.notas.push('Pulsé «enviar» pero no veo la confirmación: revisa la ventana.');
      }
      if (res.estado === 'enviada' || headless) return;
    } else if (enviar && !bEnviar) {
      res.notas.push('No encuentro el botón de enviar.');
    }

    // Modo revisión: el navegador se queda abierto hasta que lo cierres; si envías, lo detecto.
    if (!headless) {
      log('\n──────────────────────────────────────────────');
      log(`Formulario rellenado (${res.rellenados.length} campos).`);
      if (res.pendientes.length) log('Falta por tu parte:\n  · ' + res.pendientes.join('\n  · '));
      for (const n of res.notas) log('Nota: ' + n);
      log('Revisa, envía tú y cierra el navegador cuando acabes.');
      log('──────────────────────────────────────────────');
      await vigilarHastaCierre(ctx, page, res);
    }
  } catch (e) {
    res.estado = 'error';
    res.errores.push(e.message.split('\n')[0]);
  } finally {
    salida(res);
    await ctx.close().catch(() => {});
  }
}

// Espera a que cierres el navegador y mientras tanto mira si aparece la confirmación de envío.
async function vigilarHastaCierre(ctx, page, res) {
  let cerrado = false;
  esperarCierre(ctx, page).then(() => { cerrado = true; });
  // Si el texto de confirmación ya estaba en la página antes de enviar, no sirve como prueba.
  const yaEstaba = EXITO_GENERAL.test(await textoPagina(page).catch(() => ''));
  while (!cerrado) {
    await espera(2000);
    if (cerrado) break;
    const t = await textoPagina(page).catch(() => '');
    if (!yaEstaba && EXITO_GENERAL.test(t) && res.estado !== 'enviada') {
      res.estado = 'enviada';
      log('✓ Veo la confirmación de envío. Ya puedes cerrar el navegador.');
    }
  }
}

main();
