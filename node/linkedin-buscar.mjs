// Búsqueda de ofertas en LinkedIn con el navegador (a curl le da 429). Escribe NDJSON en stdout.
// Uso: node node/linkedin-buscar.mjs --ubicacion Iceland --dias 7 --paginas 4 [--conocidos archivo] [--palabras "a,b"]
//      node node/linkedin-buscar.mjs --oferta ID     (solo el detalle de una oferta)
import { readFileSync, existsSync } from 'node:fs';
import { argumentos, abrirNavegador, log } from './lib/comun.mjs';
import { buscar, detalle, detalleConSesion } from './lib/linkedin.mjs';

const a = argumentos();
const ctx = await abrirNavegador({ perfilDir: a.perfil, headless: !a.visible });
const page = ctx.pages()[0] || await ctx.newPage();
try {
  if (a.oferta) {
    const d = (await detalle(page, a.oferta)) || (await detalleConSesion(page, a.oferta));
    if (!d || !d.titulo) { log('LinkedIn no devuelve la oferta (429 sin sesión, o no existe). Prueba «js linkedin-login».'); process.exitCode = 1; }
    else {
      process.stdout.write(JSON.stringify({
        id: `linkedin:${a.oferta}`, fuente: 'linkedin', empresa: d.empresa, titulo: d.titulo, ubicacion: d.ubicacion,
        url: `https://www.linkedin.com/jobs/view/${a.oferta}/`,
        url_aplicar: d.externa && !d.easyApply ? d.externa : `https://www.linkedin.com/jobs/view/${a.oferta}/`,
        plataforma: d.externa && !d.easyApply ? '' : 'linkedin', publicada: '', plazo: '', idioma: '', descripcion: d.descripcion,
      }) + '\n');
    }
  } else {
    const conocidos = new Set(a.conocidos && existsSync(a.conocidos)
      ? readFileSync(a.conocidos, 'utf8').split('\n').map((x) => x.trim()).filter(Boolean) : []);
    const palabras = typeof a.palabras === 'string' ? a.palabras.split(',') : [''];
    const ofertas = await buscar(page, {
      ubicacion: a.ubicacion || 'Iceland', dias: Number(a.dias || 7), paginas: Number(a.paginas || 4), palabras, conocidos,
    });
    for (const o of ofertas) process.stdout.write(JSON.stringify(o) + '\n');
  }
} finally {
  await ctx.close();
}
