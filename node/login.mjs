// Abre el navegador del script (perfil en data/navegador) para iniciar sesión a mano en LinkedIn y Alfreð.
// Las sesiones se quedan guardadas para «js scrap linkedin» y «js aplicar».
import { argumentos, abrirNavegador, esperarCierre, log } from './lib/comun.mjs';

const a = argumentos();
const ctx = await abrirNavegador({ perfilDir: a.perfil, headless: false });
const li = ctx.pages()[0] || await ctx.newPage();
await li.goto('https://www.linkedin.com/login');
const alf = await ctx.newPage();
await alf.goto('https://alfred.is/innskraning').catch(() => alf.goto('https://alfred.is'));
log('Inicia sesión en LinkedIn y en Alfreð en las dos pestañas. Cierra el navegador cuando acabes.');
await esperarCierre(ctx);
log('✓ Sesiones guardadas en data/navegador');
