import { fileURLToPath } from 'node:url'
import vuetify, { transformAssetUrls } from 'vite-plugin-vuetify'

// Node-RED al que se reenvía /nodered/** desde el servidor de Nuxt (mismo origen, sin CORS).
// En el contenedor el Dockerfile fija http://node-red:1880; en desarrollo local, Node-RED en localhost.
const nodeRedUrl = process.env.NODE_RED_URL ?? 'http://localhost:1880'

// Variables SASS de Vuetify
const vuetifySettings = fileURLToPath(new URL('./app/assets/styles/settings.scss', import.meta.url))

// Desarrollo en contenedor: nombre de la PC y puerto publicado (compose.dev.yaml). El navegador llega por
// http://localhost:<puerto> o http://<EPS_HOSTNAME>:<puerto>, no por el puerto interno 3000.
const devHostName = process.env.EPS_HOSTNAME?.toLowerCase()
const devPublicPort = process.env.EPS_FRONTEND_PORT
const devPublicOrigins = devPublicPort
  ? [`http://localhost:${devPublicPort}`, ...(devHostName ? [`http://${devHostName}:${devPublicPort}`] : [])]
  : []

export default defineNuxtConfig({
  compatibilityDate: '2026-11-30',

  // SPA: interfaz de planta con estado persistido en localStorage; no requiere SSR
  ssr: false,

  app: {
    head: {
      title: 'Emerson Production System',
      link: [{ rel: 'icon', type: 'image/x-icon', href: '/favicon.ico' }],
    },
  },

  css: ['~/assets/css/main.scss'],

  modules: [
    '@nuxt/eslint',
    // Documentación / ayuda: Markdown en content/, publicado en /help
    '@nuxt/content',
    '@pinia/nuxt',
    'pinia-plugin-persistedstate/nuxt',
    // Vuetify con importación automática de componentes y variables SASS propias
    (_options, nuxt) => {
      nuxt.hooks.hook('vite:extendConfig', (config) => {
        config.plugins ||= []
        config.plugins.push(vuetify({
          autoImport: true,
          styles: { configFile: vuetifySettings },
        }))
      })
    },
  ],

  content: {
    // SQLite incluido en Node 24 (node:sqlite): sin módulos nativos que compilar en la imagen
    experimental: { sqliteConnector: 'native' },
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
    public: {
      // Puerto de Node-RED en la PC, para WebSocket directo desde el navegador
      // (se sobrescribe con NUXT_PUBLIC_NODE_RED_PORT)
      nodeRedPort: '1880',
      // Estación de esta PC (NUXT_PUBLIC_STATION / _PRODUCTION_LINE / _OPERATION, desde EPS_* en .env)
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
