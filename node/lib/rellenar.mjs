// Rellenador genérico de formularios: etiqueta del campo → regla de config/respuestas.tsv → valor.
// Funciona en una página o en un iframe (Playwright Page o Frame) y opcionalmente dentro de un selector raíz.
import { basename } from 'node:path';
import { buscarRegla, espera, log } from './comun.mjs';

// JS_DEBUG=1 js aplicar ... enseña cada campo, su etiqueta y la regla que se le aplica.
const DEBUG = !!process.env.JS_DEBUG;
const depurar = (c, desc, regla) => DEBUG && log(`  [${c.tipo}${c.requerido ? '*' : ''}] ${desc.slice(0, 70)} → ${regla ? regla.valor.slice(0, 40) : '(sin regla)'}${c.valor ? ` (ya tenía «${c.valor.slice(0, 20)}»)` : ''}`);

// --- Se ejecuta DENTRO del navegador: marca cada campo con data-js y devuelve su descripción ---
function recogerCampos(raizSel) {
  const raiz = raizSel ? document.querySelector(raizSel) : document;
  if (!raiz) return { campos: [], sino: [] };
  // Sin espacios de anchura cero (Material UI los mete en los <legend> vacíos)
  const txt = (n) => (n ? (n.innerText || n.textContent || '') : '').replace(/[\u200b-\u200d\ufeff]/g, '').replace(/\s+/g, ' ').trim();
  const tieneCampo = (n) => !!n.querySelector('input, select, textarea');
  const visible = (el) => {
    const r = el.getBoundingClientRect();
    const s = getComputedStyle(el);
    // opacity 0: inputs «fantasma» de validación (react-select de Greenhouse) que no se pueden rellenar
    return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none' && s.opacity !== '0';
  };
  const porIds = (ids) => ids.split(/\s+/).map((i) => txt(document.getElementById(i))).join(' ').trim();

  // Último recurso: el texto del contenedor más cercano que tenga texto (50skills pone la etiqueta en un div hermano)
  function textoCercano(el) {
    let p = el.parentElement;
    for (let i = 0; i < 4 && p; i++, p = p.parentElement) {
      const t = txt(p);
      if (t) return t.length < 300 ? t : '';
    }
    return '';
  }

  // Texto de la pregunta: elemento de etiqueta del contenedor o hermano anterior (sin campos dentro).
  function textoPregunta(el, niveles = 5) {
    let p = el.parentElement;
    for (let i = 0; i < niveles && p; i++, p = p.parentElement) {
      for (const c of p.querySelectorAll('label, legend, [class*="label" i], [class*="question" i], [class*="title" i]')) {
        if (c.contains(el) || tieneCampo(c)) continue;
        const t = txt(c);
        if (t && t.length < 300) return t;
      }
      const s = p.previousElementSibling;
      if (s && !tieneCampo(s)) { const t = txt(s); if (t && t.length < 300) return t; }
    }
    return '';
  }

  function etiqueta(el) {
    let t = '';
    if (el.labels && el.labels.length) {
      // Con ids repetidos (umsokn.is pone id="select" a todos) un <label for> apunta a varios campos:
      // me quedo con la etiqueta más cercana al campo.
      let ls = [...el.labels];
      if (ls.length > 1) {
        let p = el.parentElement;
        for (let i = 0; i < 4 && p && ls.length > 1; i++, p = p.parentElement) {
          const cerca = ls.filter((l) => p.contains(l));
          if (cerca.length) ls = cerca;
        }
      }
      t = ls.map(txt).join(' ');
    }
    if (!t && el.getAttribute('aria-labelledby')) t = porIds(el.getAttribute('aria-labelledby'));
    if (!t && el.getAttribute('aria-label')) t = el.getAttribute('aria-label');
    if (!t) t = textoPregunta(el);
    const ph = /^(mm|dd|yyyy|\d)/i.test(el.placeholder || '') ? '' : (el.placeholder || ''); // una máscara de fecha no es una etiqueta
    return (t || ph || textoCercano(el) || el.name || el.id || '').trim();
  }

  function pregunta(el) {
    const fs = el.closest('fieldset');
    if (fs) { const lg = fs.querySelector('legend'); if (lg && txt(lg)) return txt(lg); }
    const g = el.closest('[role="radiogroup"], [role="group"]');
    if (g) {
      const t = (g.getAttribute('aria-labelledby') && porIds(g.getAttribute('aria-labelledby'))) || g.getAttribute('aria-label') || '';
      if (t) return t;
      const s = g.previousElementSibling;
      if (s && !tieneCampo(s) && txt(s)) return txt(s);
    }
    // Sube desde el grupo de opciones (no desde el propio radio, cuya etiqueta es «Yes»/«No»)
    return textoPregunta(g || (el.labels && el.labels[0]) || el, 6);
  }

  let n = 0;
  const campos = [];
  for (const el of raiz.querySelectorAll('input, textarea, select')) {
    const type = (el.getAttribute('type') || (el.tagName === 'INPUT' ? 'text' : el.tagName)).toLowerCase();
    if (['hidden', 'submit', 'button', 'image', 'reset', 'search'].includes(type) || el.disabled) continue;
    if (el.closest('[aria-hidden="true"], #onetrust-consent-sdk, #onetrust-pc-sdk, [id*="cookie" i]')) continue;
    const esOpcion = type === 'radio' || type === 'checkbox';
    let vis = type === 'file' || visible(el);
    // Los radios/casillas «bonitos» esconden el input; vale si su etiqueta se ve.
    if (!vis && esOpcion && ((el.labels && el.labels[0] && visible(el.labels[0])) || (el.parentElement && visible(el.parentElement)))) vis = true;
    if (!vis) continue;
    const jid = String(++n);
    el.setAttribute('data-js', jid);
    const et = etiqueta(el);
    const d = {
      jid,
      tipo: el.getAttribute('role') === 'combobox' && el.tagName === 'INPUT' ? 'combobox'
        : el.tagName === 'SELECT' ? 'select' : el.tagName === 'TEXTAREA' ? 'textarea' : type,
      nombre: el.name || '', id: el.id || '', etiqueta: et, placeholder: el.placeholder || '',
      requerido: !!(el.required || el.getAttribute('aria-required') === 'true' || /\*\s*$/.test(et)),
      valor: el.value || '', marcado: !!el.checked,
      numerico: type === 'number' || el.inputMode === 'numeric' || el.getAttribute('inputmode') === 'numeric',
    };
    if (d.tipo === 'select') d.opciones = [...el.options].map((o) => ({ v: o.value, t: txt(o) || o.label || '' }));
    if (esOpcion) {
      d.pregunta = pregunta(el);
      d.opcion = txt(el.labels && el.labels[0]) || el.getAttribute('aria-label') || textoCercano(el) || el.value || '';
    }
    campos.push(d);
  }

  // Botones Sí/No (Ashby y otros): dos botones hermanos «Yes» / «No»
  const sino = [];
  const vistos = new Set();
  for (const b of raiz.querySelectorAll('button')) {
    if (!/^(yes|no|já|nei)$/i.test(txt(b)) || !visible(b)) continue;
    const padre = b.parentElement;
    if (!padre || vistos.has(padre)) continue;
    const bs = [...padre.querySelectorAll(':scope > button')].filter((x) => /^(yes|no|já|nei)$/i.test(txt(x)));
    if (bs.length !== 2) continue;
    vistos.add(padre);
    const id = 'sn' + (++n);
    padre.setAttribute('data-js', id);
    let q = '';
    let p = padre.parentElement;
    for (let i = 0; i < 5 && p && !q; i++, p = p.parentElement) {
      const c = p.querySelector('label, legend, [class*="title" i], [class*="question" i]');
      if (c && !c.contains(padre) && txt(c)) q = txt(c);
    }
    const elegido = bs.some((x) => x.getAttribute('aria-pressed') === 'true' || /selected|active|checked/i.test(x.className));
    sino.push({ jid: id, pregunta: q, elegido });
  }
  return { campos, sino };
}

// --- Utilidades de valores ---
const sinAcentos = (s) => (s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();
const alternativas = (v) => v.split('|').map((x) => x.trim()).filter(Boolean);
const AFIRMATIVO = /^(yes|i agree|agree|accept|i accept|i consent|consent|confirm|i confirm|acknowledge|já|samþykk|i have read)/i;

function elegirOpcion(opciones, valor) {
  const validas = opciones.filter((o) => o.t && !/^(select|choose|please select|veldu|--)/i.test(o.t) && o.v !== '');
  const alts = valor === '@marcar' ? null : alternativas(valor);
  if (!alts) return validas.find((o) => AFIRMATIVO.test(o.t)) || null;
  for (const a of alts) {
    const x = sinAcentos(a);
    const o = validas.find((o) => sinAcentos(o.t) === x)
      || validas.find((o) => sinAcentos(o.t).startsWith(x))
      || validas.find((o) => x.length > 3 && sinAcentos(o.t).includes(x));
    if (o) return o;
  }
  return null;
}

function formatoFecha(c, iso, plataforma) {
  const [y, m, d] = iso.split('-');
  const pista = `${c.placeholder} ${c.etiqueta}`.toLowerCase();
  if (c.tipo === 'date') return iso;
  if (/mm\/dd/.test(pista) || plataforma === 'umsokn' || plataforma === 'bamboohr') return `${m}/${d}/${y}`;
  if (/dd\/mm/.test(pista)) return `${d}/${m}/${y}`;
  if (/dd\.mm/.test(pista)) return `${d}.${m}.${y}`;
  if (/yyyy-mm-dd/.test(pista)) return iso;
  const meses = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return `${Number(d)} ${meses[Number(m) - 1]} ${y}`;
}

// Combobox con búsqueda (react-select de Greenhouse, autocompletados).
// 1) abre el menú sin escribir y busca entre todas las opciones; 2) si no está, escribe para filtrar.
// Devuelve {ok, texto} o {ok: false, vistas} con las opciones que había, para explicar qué faltó.
async function opcionesVisibles(objetivo, loc) {
  const lista = await loc.getAttribute('aria-controls').catch(() => null);
  const ops = lista ? objetivo.locator(`[id="${lista}"] [role="option"]`) : objetivo.locator('[role="option"]:visible');
  const out = [];
  const n = Math.min(await ops.count().catch(() => 0), 400);
  for (let i = 0; i < n; i++) {
    const o = ops.nth(i);
    if (await o.isVisible().catch(() => false)) out.push({ o, t: (await o.innerText().catch(() => '')).trim() });
  }
  return out;
}

function mejorOpcion(lista, valor) {
  if (valor === '@marcar') return lista.find((x) => AFIRMATIVO.test(x.t)) || null;
  for (const a of alternativas(valor)) {
    const x = sinAcentos(a);
    const o = lista.find((y) => sinAcentos(y.t) === x)
      || lista.find((y) => sinAcentos(y.t).startsWith(x))
      || lista.find((y) => x.length > 3 && sinAcentos(y.t).includes(x));
    if (o) return o;
  }
  return null;
}

async function elegirCombobox(objetivo, loc, valor) {
  await loc.click().catch(() => {});
  await loc.press('ArrowDown').catch(() => {});
  await espera(600);
  let vistas = await opcionesVisibles(objetivo, loc);
  let o = mejorOpcion(vistas, valor);
  if (!o && valor !== '@marcar') {
    for (const a of alternativas(valor)) {
      await loc.fill('').catch(() => {});
      await loc.pressSequentially(a, { delay: 40 }).catch(() => {});
      await espera(900);
      const filtradas = await opcionesVisibles(objetivo, loc);
      if (filtradas.length) vistas = filtradas;
      o = mejorOpcion(filtradas, a);
      if (o) break;
    }
  }
  if (o) {
    await o.o.click().catch(() => {});
    await espera(200);
    return { ok: true, texto: o.t };
  }
  await loc.press('Escape').catch(() => {});
  return { ok: false, vistas: vistas.map((x) => x.t) };
}

// Marca un radio o una casilla y COMPRUEBA que ha quedado marcado. Prueba, por orden:
// check() normal, clic en su <label> visible, clic en el contenedor visible y clic por JavaScript.
async function marcar_(loc) {
  const marcado = () => loc.evaluate((el) => el.checked).catch(() => false);
  if (await marcado()) return true;
  await loc.check({ timeout: 3000 }).catch(() => {});
  if (await marcado()) return true;
  for (const sel of ['xpath=ancestor::label[1]', 'xpath=..']) {
    const l = loc.locator(sel).first();
    if (await l.isVisible().catch(() => false)) { await l.click({ timeout: 3000 }).catch(() => {}); if (await marcado()) return true; }
  }
  const lab = await loc.evaluate((el) => !!(el.labels && el.labels[0])).catch(() => false);
  if (lab) {
    await loc.evaluate((el) => el.labels[0].click()).catch(() => {});
    if (await marcado()) return true;
  }
  await loc.evaluate((el) => { if (!el.checked) el.click(); }).catch(() => {});
  return marcado();
}

/**
 * Rellena el formulario.
 * @param objetivo  Page o Frame de Playwright
 * @param opciones  { reglas, docs, raiz (selector CSS opcional), plataforma, sobrescribir }
 * @returns { rellenados: [{etiqueta, valor}], pendientes: [etiqueta], opcionales: [etiqueta] }
 */
export async function rellenar(objetivo, { reglas, docs = {}, raiz = null, plataforma = '', sobrescribir = false }) {
  const res = { rellenados: [], pendientes: [], opcionales: [] };
  const loc = (jid) => objetivo.locator(`[data-js="${jid}"]`);
  const hecho = (etiqueta, valor) => res.rellenados.push({ etiqueta: etiqueta.slice(0, 80), valor: String(valor).slice(0, 60) });
  // Recorta la pregunta, no el motivo (las preguntas de consentimiento son larguísimas)
  const corta = (s) => (s.length > 90 ? s.slice(0, 87) + '…' : s);
  const falta = (c, etiqueta, motivo = '') => (c.requerido ? res.pendientes : res.opcionales).push(corta(etiqueta) + (motivo ? ` → ${motivo}` : ''));

  // 1) Archivos primero: algunos ATS leen el CV y sobrescriben otros campos.
  //    Tras cada subida vuelvo a leer el formulario: Ashby, por ejemplo, lo repinta («Autofill from resume»).
  let { campos } = await objetivo.evaluate(recogerCampos, raiz);
  const esCarta = (c) => /cover|letter|kynningarbr|motivation/i.test(`${c.etiqueta} ${c.nombre} ${c.id}`);
  const hayCarta = campos.some((c) => (c.tipo === 'file' || c.tipo === 'textarea') && esCarta(c));
  const nArchivos = campos.filter((c) => c.tipo === 'file').length;
  const clave = (c) => `${c.id}|${c.nombre}|${c.etiqueta}`;
  const hechos = new Set();
  let cvSubido = false;
  for (let vuelta = 0; vuelta < 6; vuelta++) {
    // Los que ya tienen archivo (valor «C:\\fakepath\\…») no se vuelven a subir
    const c = campos.find((x) => x.tipo === 'file' && !x.valor && !hechos.has(clave(x)));
    if (!c) break;
    hechos.add(clave(c));
    const desc = `${c.etiqueta} ${c.nombre} ${c.id}`.replace(/\s+/g, ' ').trim();
    const r = buscarRegla(reglas, desc);
    let archivo = null;
    if (r?.valor !== '@saltar') {
      if (r?.valor === '@carta' || (!r && esCarta(c))) archivo = docs.carta;
      else if (r?.valor === '@combinado') archivo = docs.combinado;
      else if (r?.valor === '@cv' || nArchivos === 1) archivo = hayCarta ? docs.cv : (docs.combinado || docs.cv);
    }
    depurar(c, desc, r);
    if (r?.valor === '@saltar') continue;
    if (!archivo) { falta(c, desc || 'archivo'); continue; }
    try {
      await loc(c.jid).setInputFiles(archivo, { timeout: 8000 });
      if (archivo === docs.cv || archivo === docs.combinado) cvSubido = true;
      hecho(desc || 'archivo', basename(archivo));
      await espera(2500);
    } catch (e) {
      falta({ requerido: true }, desc, `no pude subir el archivo: ${e.message.split('\n')[0]}`);
    }
    ({ campos } = await objetivo.evaluate(recogerCampos, raiz));
  }

  // 2) El resto, con los campos recién leídos (la subida puede haber cambiado el formulario).
  const r2 = await objetivo.evaluate(recogerCampos, raiz);
  campos = r2.campos;
  const grupos = new Map();
  for (const c of campos) {
    if (c.tipo === 'file') continue;
    if (c.tipo === 'radio' || c.tipo === 'checkbox') {
      const k = c.nombre || c.pregunta || c.jid;
      if (!grupos.has(k)) grupos.set(k, []);
      grupos.get(k).push(c);
      continue;
    }
    const desc = c.etiqueta || c.placeholder || c.nombre;
    const regla = buscarRegla(reglas, desc);
    depurar(c, desc, regla);
    if (!regla) { if (!c.valor) falta(c, desc); continue; }
    let valor = regla.valor;
    if (valor === '@saltar') continue;
    // «@opcion:…» solo vale para desplegables (diversidad, etc.); en texto libre se deja vacío
    if (valor.startsWith('@opcion:')) {
      if (c.tipo !== 'select' && c.tipo !== 'combobox') { if (c.requerido && !c.valor) falta(c, desc); continue; }
      valor = valor.slice(8);
    }
    if (c.valor && !sobrescribir && c.tipo !== 'select') continue; // ya relleno (p. ej. LinkedIn)
    try {
      if (c.tipo === 'select') {
        if (c.valor && !sobrescribir && c.opciones.find((o) => o.v === c.valor && !/^(select|choose|veldu|--)/i.test(o.t) && o.v !== '')) continue;
        const o = elegirOpcion(c.opciones, valor);
        if (!o) { falta(c, desc, `no hay opción para «${valor}» (opciones: ${c.opciones.map((x) => x.t).filter(Boolean).slice(0, 6).join(' | ')})`); continue; }
        await loc(c.jid).selectOption(o.v);
        hecho(desc, o.t);
      } else if (c.tipo === 'combobox') {
        if (valor === '@fecha') valor = formatoFecha(c, docs.fecha || '2027-02-01', plataforma);
        const r = await elegirCombobox(objetivo, loc(c.jid), valor);
        if (r.ok) hecho(desc, r.texto);
        else falta(c, desc, `no encuentro «${valor}»${r.vistas.length ? ` (opciones: ${r.vistas.slice(0, 6).join(' | ')})` : ''}`);
      } else {
        if (valor === '@fecha') valor = formatoFecha(c, docs.fecha || '2027-02-01', plataforma);
        else if (valor === '@carta') valor = c.tipo === 'textarea' ? docs.cartaTxt : '';
        else if (valor === '@cv') { if (cvSubido || c.tipo !== 'textarea') continue; valor = docs.cvTxt; }
        else if (valor === '@combinado' || valor === '@marcar') { falta(c, desc); continue; }
        else if (valor.includes('||')) {
          // «texto||número»: en campos numéricos se usa lo de después (vacío = dejarlo en blanco)
          const [txtV, numV] = valor.split('||');
          valor = c.numerico ? numV.trim() : alternativas(txtV)[0] || '';
          if (!valor) { if (c.requerido) falta(c, desc, 'campo numérico sin valor numérico'); continue; }
        } else valor = alternativas(valor)[0] || '';
        if (c.numerico) valor = valor.replace(/[^\d]/g, '') || valor;
        if (!valor) { falta(c, desc); continue; }
        await loc(c.jid).fill(valor);
        await loc(c.jid).blur().catch(() => {}); // que el formulario vuelva a validar el campo
        hecho(desc, valor);
      }
      await espera(150);
    } catch (e) {
      falta({ requerido: c.requerido }, desc, `error: ${e.message.split('\n')[0]}`);
    }
  }

  // 3) Grupos de radios y casillas
  for (const [, g] of grupos) {
    const c0 = g[0];
    const solo = g.length === 1 && c0.tipo === 'checkbox';
    const preg = solo ? `${c0.opcion} ${c0.pregunta}`.trim() : (c0.pregunta || c0.opcion);
    if (g.some((c) => c.marcado) && !solo) continue;
    const regla = buscarRegla(reglas, preg) || (solo ? buscarRegla(reglas, c0.opcion) : null);
    depurar(c0, `${preg} {${g.map((c) => c.opcion).join('/').slice(0, 40)}}`, regla);
    if (!regla || regla.valor === '@saltar') {
      if (!regla && g.some((c) => c.requerido)) res.pendientes.push(preg.slice(0, 120));
      if (solo && regla?.valor === '@saltar' && c0.marcado) await loc(c0.jid).uncheck({ force: true }).catch(() => {});
      continue;
    }
    try {
      if (solo) {
        const marcar = regla.valor === '@marcar' || AFIRMATIVO.test(regla.valor);
        if (marcar && !c0.marcado) {
          if (await marcar_(loc(c0.jid))) hecho(preg, '✓');
          else falta({ requerido: true }, preg, 'no consigo marcar la casilla');
        }
        continue;
      }
      const o = elegirOpcion(g.map((c) => ({ v: c.jid, t: c.opcion })), regla.valor.replace(/^@opcion:/, ''));
      if (!o) { falta({ requerido: g.some((c) => c.requerido) }, preg, `no hay opción para «${regla.valor}» (opciones: ${g.map((c) => c.opcion).slice(0, 6).join(' | ')})`); continue; }
      if (await marcar_(loc(o.v))) hecho(preg, o.t);
      else falta({ requerido: g.some((c) => c.requerido) }, preg, `no consigo marcar «${o.t}»`);
    } catch (e) {
      res.pendientes.push(`${preg.slice(0, 100)} (error: ${e.message.split('\n')[0]})`);
    }
  }

  // 4) Botones Sí/No
  for (const s of r2.sino) {
    if (s.elegido) continue;
    const regla = buscarRegla(reglas, s.pregunta);
    if (!regla || regla.valor === '@saltar') { res.pendientes.push(`${s.pregunta.slice(0, 100)} (Sí/No)`); continue; }
    const si = regla.valor === '@marcar' || /^(yes|já)/i.test(alternativas(regla.valor)[0] || '');
    const b = objetivo.locator(`[data-js="${s.jid}"] > button`).filter({ hasText: si ? /^(yes|já)$/i : /^(no|nei)$/i });
    await b.first().click().catch(() => {});
    hecho(s.pregunta, si ? 'Yes' : 'No');
  }

  res.pendientes = [...new Set(res.pendientes)];
  res.opcionales = [...new Set(res.opcionales)];
  return res;
}

// Mensajes de error visibles del formulario (validación).
export async function erroresVisibles(objetivo) {
  return objetivo.evaluate(() => {
    const out = [];
    for (const e of document.querySelectorAll('[role="alert"], [aria-live="assertive"], .error, .errors, [class*="error-message" i], [class*="field-error" i], [class*="inline-feedback--error" i]')) {
      const r = e.getBoundingClientRect();
      const t = (e.innerText || '').replace(/\s+/g, ' ').trim();
      if (r.width > 0 && r.height > 0 && t && t.length < 200) out.push(t);
    }
    return [...new Set(out)].slice(0, 10);
  }).catch(() => []);
}
