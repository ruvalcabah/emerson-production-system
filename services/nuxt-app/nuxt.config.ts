import vuetify, { transformAssetUrls } from 'vite-plugin-vuetify'
import packageJson from './package.json'

// Node-RED al que se reenvía /nodered/** desde el servidor de Nuxt (mismo origen, sin CORS).
// En el contenedor el Dockerfile fija http://node-red:1880; en desarrollo local, Node-RED en localhost.
const nodeRedUrl = process.env.NODE_RED_URL ?? 'http://localhost:1880'

// Desarrollo en contenedor: nombre de la PC y puerto publicado (compose.dev.yaml). El navegador llega por
// http://localhost:<puerto> o http://<EPS_HOSTNAME>:<puerto>, no por el puerto interno 3000.
const devHostName = process.env.EPS_HOSTNAME?.toLowerCase()
const devPublicPort = process.env.EPS_FRONTEND_PORT
const devPublicOrigins = devPublicPort
  ? [`http://localhost:${devPublicPort}`, ...(devHostName ? [`http://${devHostName}:${devPublicPort}`] : [])]
  : []

export default defineNuxtConfig({
  compatibilityDate: '2026-11-30',

  // SPA: interfaz de planta con preferencias persistidas (cookie "app"); no requiere SSR
  ssr: false,

  app: {
    head: {
      title: 'Emerson Production System',
      link: [{ rel: 'icon', type: 'image/x-icon', href: '/favicon.ico' }],
    },
  },

  css: ['~/assets/css/main.scss', '~/assets/css/scalar.css'],

  modules: [
    '@nuxt/eslint',
    // Documentación / ayuda: Markdown en content/, publicado en /help
    '@nuxt/content',
    '@nuxt/fonts', // tipografía local (IBM Plex Sans / Mono)
    '@nuxt/icon', // <Icon> de Iconify
    '@nuxt/image', // <NuxtImg> optimiza imágenes
    '@vueuse/nuxt', // composables de VueUse (useNow, useDateFormat, useStorage…)
    '@formkit/auto-animate/nuxt', // directiva v-auto-animate
    'nuxt-charts', // gráficas (<LineChart>, <BarChart>, <DonutChart>…)
    'nuxt-qrcode', // generar y leer códigos QR
    '@tresjs/nuxt', // escenas 3D (TresJS / three.js)
    'nuxt-pdfmake', // reportes PDF (usePDFMake)
    '@scalar/nuxt', // referencia de la API de Node-RED en /help/api
    '@pinia/nuxt',
    'pinia-plugin-persistedstate/nuxt',
    '@nuxtjs/i18n', // idioma de la interfaz (español / inglés), elegido en Configuración
    // Vuetify con importación automática de componentes. Estilos precompilados (vuetify/styles en el plugin): sin
    // styles.configFile, que compilaba el SASS de cada componente (hasta 40 s por página en frío en desarrollo).
    // Ajustes visuales con variables CSS en assets/css/main.scss (p. ej. --v-font-body)
    (_options, nuxt) => {
      nuxt.hooks.hook('vite:extendConfig', (config) => {
        // Patrón de la guía de Vuetify para Nuxt: el tipo del hook marca plugins como solo lectura
        // @ts-expect-error -- plugins se puede extender en vite:extendConfig
        config.plugins ||= []
        config.plugins.push(vuetify({ autoImport: true }))
      })
    },
  ],

  // Idioma de la interfaz: rutas sin prefijo; el idioma elegido se guarda con las preferencias (stores/app.ts) y no
  // se detecta del navegador (por defecto español). Diccionarios en i18n/locales/. La ayuda (/help) sigue en español.
  i18n: {
    strategy: 'no_prefix',
    defaultLocale: 'es',
    detectBrowserLanguage: false,
    locales: [
      { code: 'es', language: 'es-MX', name: 'Español', file: 'es.json' },
      { code: 'en', language: 'en-US', name: 'English', file: 'en.json' },
    ],
  },

  content: {
    // SQLite incluido en Node 24 (node:sqlite): sin módulos nativos que compilar en la imagen
    experimental: { sqliteConnector: 'native' },
  },

  // Tipografía: se descarga al compilar y se sirve desde la app (las PCs de planta no dependen de internet)
  fonts: {
    families: [
      // IBM Plex Sans: diseñada para interfaces técnicas, trazo firme y cifras de ancho fijo (reloj, cantidades)
      { name: 'IBM Plex Sans', provider: 'google', weights: [400, 500, 600, 700], global: true },
      { name: 'IBM Plex Mono', provider: 'google', weights: [400, 500], global: true },
      // Fuente de íconos de Vuetify: ya viene en @mdi/font, no se busca en ningún proveedor.
      // @nuxt/fonts 1.2.0 lee mal el atajo "font: normal normal normal 24px/1 ..." del CSS de MDI y toma todo
      // como nombre de familia: se excluyen ambos nombres para que el build no falle
      { name: 'Material Design Icons', provider: 'none' },
      { name: 'normal normal normal 24px Material Design Icons', provider: 'none' },
    ],
  },

  // Íconos (<Icon name="mdi:..." />): colección MDI incluida en el servidor, sin consultar la API de Iconify
  icon: {
    serverBundle: { collections: ['mdi'] },
    fallbackToApi: false,
  },

  // PDF: usa IBM Plex Sans de @nuxt/fonts (sin CDN)
  pdfmake: {
    fonts: { nuxtFonts: true, useDefaultRoboto: false },
  },

  // Referencia de la API HTTP de Node-RED (OpenAPI en public/openapi/), dentro de la ayuda
  scalar: {
    url: '/openapi/node-red.yaml',
    pathRouting: { basePath: '/help/api' },
    layout: 'default',
    withDefaultFonts: false,
    hideClientButton: true,
    devtools: false,
    // Tema base de Scalar con los colores de EPS (assets/css/scalar.css). Claro u oscuro según el switch de la app:
    // se oculta el de Scalar (useScalarColorMode). Sin funciones en la nube (herramientas, IA, MCP)
    theme: 'default',
    darkMode: false,
    hideDarkModeToggle: true,
    showDeveloperTools: 'never',
    agent: { disabled: true },
    mcp: { disabled: true },
    metaData: { title: 'API de Node-RED · EPS' },
  },

  build: {
    transpile: ['vuetify'],
  },

  vite: {
    vue: {
      template: { transformAssetUrls },
    },
    server: {
      // Modo desarrollo en contenedor sobre Windows: los cambios se detectan por sondeo (compose.dev.yaml)
      watch: { usePolling: process.env.NUXT_DEV_POLLING === 'true', interval: 300 },
      // El servidor de desarrollo rechaza (403) nombres de host desconocidos: se autoriza el de la PC (EPS_HOSTNAME)
      allowedHosts: devHostName ? [devHostName] : [],
      // En el contenedor, Nuxt DevTools toma de aquí la dirección de su WebSocket (9777): todas las interfaces
      ...(devPublicPort ? { host: '0.0.0.0' } : {}),
    },
    // Nuxt DevTools solo acepta por defecto los orígenes internos (localhost:3000): se agregan los publicados
    ...(devPublicPort ? { devtools: { allowedOrigins: devPublicOrigins } } : {}),
  },

  runtimeConfig: {
    // Solo servidor (NUXT_ADMIN_USER / NUXT_ADMIN_PASSWORD_HASH / NUXT_SESSION_PASSWORD, desde compose.yaml):
    // inicio de sesión de admin con el usuario y hash bcrypt del editor de Node-RED; sesión sellada en cookie
    adminUser: '',
    adminPasswordHash: '',
    sessionPassword: '',
    // Node-RED desde el servidor de Nuxt (inicio de sesión de usuarios y gestión de usuarios)
    nodeRedUrl,
    public: {
      // Versión del frontend (package.json), visible en Configuración
      appVersion: packageJson.version,
      // Puerto de Node-RED en la PC, para WebSocket directo desde el navegador
      // (se sobrescribe con NUXT_PUBLIC_NODE_RED_PORT)
      nodeRedPort: '1880',
      // Estación de esta PC (NUXT_PUBLIC_AREA / _STATION / _PRODUCTION_LINE / _OPERATION, desde EPS_* en .env)
      area: '',
      station: '',
      productionLine: '',
      operation: '',
      // Módulos activos en esta PC, separados por coma (NUXT_PUBLIC_MODULES, desde EPS_MODULES)
      modules: '',
    },
  },

  // HTTP hacia Node-RED a través del servidor de Nuxt: el navegador llama a /nodered/...
  routeRules: {
    '/nodered/**': { proxy: `${nodeRedUrl}/**` },
  },
})
