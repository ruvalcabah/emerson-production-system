import { fileURLToPath } from 'node:url'
import vuetify, { transformAssetUrls } from 'vite-plugin-vuetify'

// Node-RED al que se reenvía /nodered/** desde el servidor de Nuxt (mismo origen, sin CORS).
// En el contenedor el Dockerfile fija http://node-red:1880; en desarrollo local, Node-RED en localhost.
const nodeRedUrl = process.env.NODE_RED_URL ?? 'http://localhost:1880'

// Variables SASS de Vuetify
const vuetifySettings = fileURLToPath(new URL('./app/assets/styles/settings.scss', import.meta.url))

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
    },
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
