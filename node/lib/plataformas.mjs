// Ajustes por plataforma (ATS). Lo que no está aquí lo resuelve el rellenador genérico.
//   url(u)   → URL del formulario a partir de la del anuncio
//   abrir    → botones/enlaces que abren el formulario
//   enviar   → botón de enviar
//   exito    → texto que confirma el envío
//   manual   → la plataforma no se puede automatizar: se abre y se para
//   nota     → aviso que se enseña siempre

const EXITO = /thank you for (your )?appl|thanks for applying|application (has been |was )?(successfully )?(received|submitted|sent)|successfully submitted|your application (is|was) (received|submitted)|umsókn (þín )?(hefur verið )?(móttekin|send)|umsókn móttekin|takk fyrir umsókn|sótt um|we('|’)ve received your application|solicitud enviada|tu solicitud se ha enviado/i;
// Botones que ABREN el formulario. Nunca pueden parecerse a «enviar» (ver ENVIO_PROHIBIDO en aplicar.mjs).
const APLICAR = /^\s*(apply|apply now|apply for this (job|position|role)|apply for job|apply here|sækja um( þetta)?( starf(ið)?)?|sækja um núna|i'?m interested)\s*$/i;

export const PLATAFORMAS = {
  greenhouse: {
    // El formulario embebido evita las webs de empresa que lo meten en un iframe (CoreWeave, Asana...)
    url: (u) => {
      const m = u.match(/greenhouse\.io\/([^/?#]+)\/jobs\/(\d+)/);
      return m ? `https://job-boards.greenhouse.io/embed/job_app?for=${m[1]}&token=${m[2]}` : u;
    },
    abrir: [APLICAR],
    enviar: /^\s*submit application\s*$/i,
    nota: 'Greenhouse a veces manda un código de verificación al email antes de enviar: búscalo en Gmail.',
  },
  lever: {
    url: (u) => (/\/apply\/?$/.test(u) ? u : u.replace(/\/?$/, '/apply')),
    enviar: /^\s*submit application\s*$/i,
    nota: 'Lever puede pedir un hCaptcha al enviar.',
  },
  ashby: {
    url: (u) => (/\/application\/?$/.test(u) ? u : u.replace(/\/?$/, '/application')),
    enviar: /^\s*submit application\s*$/i,
  },
  '50skills': {
    url: (u) => (/\/apply\/?$/.test(u) ? u : u.replace('jobs.50skills.com', 'ui-jobs.50skills.app').replace(/\/?$/, '/apply')),
    enviar: /^\s*(senda umsókn|send application|submit application|submit)\s*$/i,
    nota: 'Si la kennitala da «Invalid ssn», escribe a RR. HH. (en Icelandair la quitaron en 40 minutos).',
  },
  umsokn: {
    url: (u) => (/\/apply\/?$/.test(u) ? u : u.replace(/\/?$/, '/apply')),
    enviar: /^\s*(submit|send|senda|senda umsókn|submit application)\s*$/i,
    nota: 'umsokn.is: el país se escribe en islandés (PAIS_IS en perfil.env) y la fecha va en MM/DD/YYYY.',
  },
  bamboohr: {
    abrir: [/apply for this job/i, APLICAR],
    enviar: /^\s*submit application\s*$/i,
    nota: 'BambooHR tiene reCAPTCHA y los archivos subidos caducan: envía justo después de revisar.',
  },
  teamtailor: {
    abrir: [APLICAR],
    enviar: /^\s*(send application|submit application|submit|senda umsókn|sækja um|send)\s*$/i,
    nota: 'Teamtailor pide confirmar el email después de enviar: busca «Ljúka við umsókn» / «Confirm» en Gmail.',
  },
  workday: {
    manual: 'Workday obliga a crear una cuenta (con tu email y contraseña). Abro la oferta y paro: créala tú y sigue a mano. Trucos en notas-islandia.md.',
  },
  alfred: {
    abrir: [/^\s*(sækja um|apply|apply now)\s*$/i],
    enviar: /^\s*(senda umsókn|send application|senda|submit)\s*$/i,
    sesion: true,
    nota: 'Alfreð usa tu perfil: revisa los adjuntos marcados y el bloque «Hæfni» (puntuaciones 0-5, obligatorio y lo decides tú).',
  },
  hibob: { abrir: [APLICAR], enviar: /^\s*(submit|apply|send)\s*$/i, nota: 'HiBob: «Add file» abre un diálogo con su propio selector de archivo.' },
  rippling: { abrir: [APLICAR], enviar: /^\s*(submit|submit application|apply)\s*$/i },
  comeet: { abrir: [APLICAR], enviar: /^\s*(submit|submit application|apply)\s*$/i },
  recruitee: { abrir: [APLICAR], enviar: /^\s*(submit|submit application|send application|apply)\s*$/i },
  workable: { abrir: [APLICAR], enviar: /^\s*(submit|submit application)\s*$/i },
  dover: { enviar: /^\s*(submit|submit application|apply)\s*$/i },
  factorial: { abrir: [APLICAR], enviar: /^\s*(submit|send|apply|send application)\s*$/i },
  recruitcrm: { enviar: /^\s*(submit|send|senda)\s*$/i, nota: 'RecruitCRM lee el CV al subirlo y puede sobrescribir nombre y dirección: revísalos.' },
  personio: { abrir: [APLICAR], enviar: /^\s*(submit|send application)\s*$/i },
  smartrecruiters: { abrir: [/i'?m interested/i, APLICAR], enviar: /^\s*(submit|send)\s*$/i },
  web: { abrir: [APLICAR], enviar: /^\s*(submit|submit application|send|send application|apply|senda|senda umsókn)\s*$/i },
};

export const EXITO_GENERAL = EXITO;
// Salvaguarda: al abrir el formulario o pasar de paso jamás se pulsa un botón con estas palabras.
export const ENVIO_PROHIBIDO = /submit|send|senda|enviar|finish|complete|ljúka/i;
export const SIGUIENTE = /^\s*(next|continue|næsta|áfram|siguiente|continuar|save (and|&) continue)\s*$/i;
