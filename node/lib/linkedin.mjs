// LinkedIn: búsqueda de ofertas (API «guest» desde el navegador) y Easy Apply («Solicitud sencilla»).
// LinkedIn prohíbe automatizar: el script va despacio, con pausas al azar, y tú pones el tope diario.
import { espera, azar, log, cookies } from './comun.mjs';
import { rellenar, erroresVisibles } from './rellenar.mjs';

const BASE = 'https://www.linkedin.com';

// --- Búsqueda: tarjetas de la API guest (HTML) → ofertas ---
async function tarjetas(page, url) {
  const r = await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 30000 }).catch(() => null);
  if (!r || r.status() === 429) return { bloqueado: true, lista: [] };
  const lista = await page.evaluate(() => [...document.querySelectorAll('li')].map((li) => {
    const q = (s) => (li.querySelector(s)?.innerText || '').replace(/\s+/g, ' ').trim();
    const urn = li.querySelector('[data-entity-urn]')?.getAttribute('data-entity-urn') || '';
    const id = (urn.match(/(\d+)$/) || [])[1] || ((li.querySelector('a[href*="/jobs/view/"]')?.href || '').match(/-(\d+)\?|\/(\d+)\/?/) || []).slice(1).find(Boolean);
    return {
      id, titulo: q('.base-search-card__title'), empresa: q('.base-search-card__subtitle'),
      ubicacion: q('.job-search-card__location'),
      publicada: li.querySelector('time')?.getAttribute('datetime') || '',
    };
  }).filter((x) => x.id && x.titulo));
  return { bloqueado: false, lista };
}

export async function detalle(page, id) {
  const r = await page.goto(`${BASE}/jobs-guest/jobs/api/jobPosting/${id}`, { waitUntil: 'domcontentloaded', timeout: 30000 }).catch(() => null);
  if (!r || r.status() === 429) return null;
  return page.evaluate(() => {
    const q = (s) => (document.querySelector(s)?.innerText || '').replace(/[ \t]+/g, ' ').trim();
    const criterios = [...document.querySelectorAll('.description__job-criteria-item')].map((e) => e.innerText.replace(/\s+/g, ' ').trim());
    const aplicar = document.querySelector('a.apply-button, [data-tracking-control-name*="apply"]');
    return {
      titulo: q('.top-card-layout__title, h2'),
      empresa: q('.topcard__org-name-link, .top-card-layout__second-subline a'),
      ubicacion: q('.topcard__flavor--bullet'),
      descripcion: q('.show-more-less-html__markup, .description__text') + (criterios.length ? '\n\n' + criterios.join('\n') : ''),
      easyApply: !!document.querySelector('[data-tracking-control-name*="apply-link-onsite"], .apply-button--onsite') ||
                 /easy apply|solicitud sencilla/i.test(document.body.innerText),
      externa: aplicar?.href || '',
    };
  });
}

// --- Con sesión iniciada (cuando la API guest da 429): la búsqueda normal de LinkedIn ---
async function tarjetasConSesion(page, url) {
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 }).catch(() => null);
  await espera(azar(3000, 5000));
  if (!(await haySesion(page))) return { sinSesion: true, lista: [] };
  // La lista carga las tarjetas al hacer scroll
  const cards = page.locator('li[data-occludable-job-id], div[data-job-id]');
  for (let i = 0; i < 25; i++) {
    const c = cards.nth(i);
    if (!(await c.count())) break;
    await c.scrollIntoViewIfNeeded().catch(() => {});
    await espera(150);
  }
  const lista = await page.evaluate(() => [...document.querySelectorAll('li[data-occludable-job-id], div[data-job-id]')].map((li) => {
    const q = (s) => (li.querySelector(s)?.innerText || '').split('\n')[0].replace(/\s+/g, ' ').trim();
    return {
      id: li.getAttribute('data-occludable-job-id') || li.getAttribute('data-job-id'),
      titulo: q('a[href*="/jobs/view/"] strong') || q('a[href*="/jobs/view/"]'),
      empresa: q('.artdeco-entity-lockup__subtitle, .job-card-container__primary-description'),
      ubicacion: q('.artdeco-entity-lockup__caption, .job-card-container__metadata-wrapper li'),
      publicada: li.querySelector('time')?.getAttribute('datetime') || '',
      easy: /easy apply|solicitud sencilla/i.test(li.innerText || ''),
    };
  }).filter((x) => x.id && x.titulo));
  return { lista };
}

export async function detalleConSesion(page, id) {
  await page.goto(`${BASE}/jobs/view/${id}/`, { waitUntil: 'domcontentloaded', timeout: 45000 }).catch(() => null);
  await espera(azar(2500, 4000));
  const mas = page.getByRole('button', { name: /see more|ver más|show more/i }).first();
  if (await mas.isVisible().catch(() => false)) await mas.click().catch(() => {});
  return page.evaluate(() => {
    const q = (s) => (document.querySelector(s)?.innerText || '').replace(/[ \t]+/g, ' ').trim();
    const b = document.querySelector('button.jobs-apply-button, .jobs-apply-button--top-card button');
    const tb = `${b?.innerText || ''} ${b?.getAttribute('aria-label') || ''}`;
    return {
      titulo: q('.job-details-jobs-unified-top-card__job-title, h1'),
      empresa: q('.job-details-jobs-unified-top-card__company-name, .jobs-unified-top-card__company-name'),
      ubicacion: q('.job-details-jobs-unified-top-card__primary-description-container, .jobs-unified-top-card__bullet').split('·')[0].trim(),
      descripcion: q('#job-details, .jobs-description__content, .jobs-box__html-content'),
      easyApply: /easy apply|solicitud sencilla/i.test(tb),
      externa: '',
    };
  }).catch(() => null);
}

export async function buscar(page, { ubicacion = 'Iceland', dias = 7, paginas = 4, palabras = [''], conocidos = new Set() }) {
  const vistos = new Map();
  let conSesion = false;
  for (const kw of palabras) {
    for (let p = 0; p < paginas; p++) {
      const q = `keywords=${encodeURIComponent(kw)}&location=${encodeURIComponent(ubicacion)}&f_TPR=r${dias * 86400}&start=${p * 25}`;
      let r = conSesion ? { bloqueado: true } : await tarjetas(page, `${BASE}/jobs-guest/jobs/api/seeMoreJobPostings/search?${q}`);
      if (r.bloqueado) {
        if (!conSesion) log('  La API pública de LinkedIn da 429: sigo con tu sesión (búsqueda normal).');
        conSesion = true;
        r = await tarjetasConSesion(page, `${BASE}/jobs/search/?${q}`);
        if (r.sinSesion) { log('  No hay sesión de LinkedIn: ejecuta «js linkedin-login».'); return []; }
      }
      for (const t of r.lista) vistos.set(t.id, t);
      if (r.lista.length < 25) break;
      await espera(azar(2500, 5000));
    }
  }
  // Detalle solo de las que no estaban ya en la base de datos
  const ofertas = [];
  for (const t of vistos.values()) {
    let d = null;
    if (!conocidos.has(t.id)) {
      d = conSesion ? await detalleConSesion(page, t.id) : await detalle(page, t.id);
      if (!d && !conSesion) d = await detalleConSesion(page, t.id);
      await espera(azar(1500, 3500));
    }
    ofertas.push({
      id: `linkedin:${t.id}`, fuente: 'linkedin', empresa: d?.empresa || t.empresa, titulo: t.titulo,
      ubicacion: t.ubicacion || d?.ubicacion || '', url: `${BASE}/jobs/view/${t.id}/`,
      url_aplicar: d?.externa && !d.easyApply ? d.externa : `${BASE}/jobs/view/${t.id}/`,
      plataforma: d && !d.easyApply && d.externa ? '' : 'linkedin',
      publicada: t.publicada, plazo: '', idioma: '', descripcion: d?.descripcion || '',
    });
  }
  return ofertas;
}

// --- Easy Apply ---
async function haySesion(page) {
  return !/\/(login|authwall|checkpoint|uas\/login)/.test(page.url()) &&
    !(await page.getByRole('link', { name: /^(sign in|iniciar sesión)$/i }).first().isVisible().catch(() => false));
}

export async function easyApply(ctx, page, { url, reglas, docs, enviar, prueba, cvGuardado, subir }) {
  const res = { estado: 'pendiente', rellenados: [], pendientes: [], opcionales: [], errores: [], notas: [] };
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 });
  await espera(azar(2500, 4000));
  await cookies(page);
  if (!(await haySesion(page))) {
    res.estado = 'sin-sesion';
    res.notas.push('No hay sesión en LinkedIn: ejecuta «js linkedin-login».');
    return res;
  }
  const boton = page.locator('button.jobs-apply-button, button[aria-label*="Easy Apply" i], button[aria-label*="Solicitud sencilla" i]').first();
  if (!(await boton.isVisible().catch(() => false))) {
    res.estado = 'externa';
    res.notas.push('La oferta no tiene Easy Apply.');
    return res;
  }
  const texto = (await boton.innerText().catch(() => '')) + ' ' + (await boton.getAttribute('aria-label').catch(() => ''));
  if (!/easy apply|solicitud sencilla/i.test(texto)) {
    // Solicitud externa: capturo la URL del ATS para seguir con el flujo genérico
    const [nueva] = await Promise.all([ctx.waitForEvent('page', { timeout: 8000 }).catch(() => null), boton.click()]);
    if (nueva) { await nueva.waitForLoadState('domcontentloaded').catch(() => {}); res.externa = nueva.url(); await nueva.close(); }
    res.estado = 'externa';
    return res;
  }
  await boton.click();
  await espera(azar(1500, 2500));
  const modal = page.locator('[role="dialog"]').first();

  for (let paso = 0; paso < 12; paso++) {
    // CV: elige el guardado (por nombre) o sube el PDF combinado
    const tarjetasCv = modal.locator('.jobs-document-upload-redesign-card__container, [data-test-document-upload-card], .ui-attachment');
    if (await tarjetasCv.count().catch(() => 0)) {
      if (subir && docs.combinado) {
        const f = modal.locator('input[type="file"]').first();
        if (await f.count()) { await f.setInputFiles(docs.combinado); res.rellenados.push({ etiqueta: 'CV', valor: 'PDF con CV y carta (súbelo y bórralo luego de LinkedIn)' }); await espera(3000); }
      } else if (cvGuardado) {
        const t = tarjetasCv.filter({ hasText: cvGuardado }).first();
        if (await t.isVisible().catch(() => false)) {
          await t.click().catch(() => {});
          res.rellenados.push({ etiqueta: 'CV', valor: cvGuardado });
        } else res.notas.push(`No encuentro el CV guardado «${cvGuardado}»; LinkedIn usará el que tenga marcado.`);
      }
    }
    const r = await rellenar(page, { reglas, docs: { ...docs, cv: null, combinado: null, carta: null }, raiz: '[role="dialog"]', plataforma: 'linkedin' });
    res.rellenados.push(...r.rellenados);
    res.opcionales.push(...r.opcionales);
    // «Seguir a la empresa»: fuera
    const seguir = modal.locator('input[type="checkbox"][id*="follow" i]');
    if (await seguir.count().catch(() => 0)) await seguir.first().uncheck({ force: true }).catch(() => {});

    const bEnviar = modal.getByRole('button', { name: /submit application|enviar solicitud/i }).first();
    const bRevisar = modal.getByRole('button', { name: /^(review|revisar)/i }).first();
    const bSig = modal.getByRole('button', { name: /^(next|continue|siguiente|continuar)/i }).first();

    if (await bEnviar.isVisible().catch(() => false)) {
      res.pendientes.push(...r.pendientes);
      if (prueba) { res.estado = 'prueba'; return res; }
      if (enviar && res.pendientes.length === 0) {
        await espera(azar(1500, 3000));
        await bEnviar.click();
        await espera(4000);
        const ok = /application (was )?sent|your application was sent|solicitud enviada|se ha enviado tu solicitud/i
          .test(await page.locator('body').innerText().catch(() => ''));
        res.estado = ok ? 'enviada' : 'pendiente';
        if (!ok) res.notas.push('Pulsé «Enviar solicitud» pero no veo la confirmación.');
        await page.keyboard.press('Escape').catch(() => {});
      }
      res.page = page;
      return res;
    }
    const sig = (await bRevisar.isVisible().catch(() => false)) ? bRevisar : bSig;
    if (!(await sig.isVisible().catch(() => false))) { res.notas.push('No encuentro «Siguiente» ni «Enviar».'); break; }
    if (r.pendientes.length) { res.pendientes.push(...r.pendientes); break; }
    await sig.click();
    await espera(azar(1500, 3000));
    const errores = await erroresVisibles(page);
    if (errores.length) {
      // LinkedIn no ha dejado avanzar: algo obligatorio quedó sin responder
      res.pendientes.push(...errores.map((e) => `LinkedIn dice: ${e}`));
      break;
    }
  }
  res.pendientes = [...new Set(res.pendientes)];
  res.page = page;
  return res;
}
