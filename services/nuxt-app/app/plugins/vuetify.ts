import '@mdi/font/css/materialdesignicons.css'
import 'vuetify/styles'
import { createVuetify } from 'vuetify'

// Registro de Vuetify; los componentes se importan solos (vite-plugin-vuetify)
export default defineNuxtPlugin((nuxtApp) => {
  const vuetify = createVuetify({
    theme: { defaultTheme: 'dark' },
  })
  nuxtApp.vueApp.use(vuetify)
})
