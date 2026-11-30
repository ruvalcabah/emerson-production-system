import '@mdi/font/css/materialdesignicons.css'
import 'vuetify/styles'
import { createVuetify } from 'vuetify'

// Paleta base (azul Emerson en barra superior, footer y botones principales). Ajustar aquí los colores.
const brand = {
  primary: '#0A2E55',
  secondary: '#E4572E',
  success: '#2E9E4F',
  warning: '#F2A900',
  error: '#D32F2F',
  info: '#1976D2',
}

// Registro de Vuetify; los componentes se importan solos (vite-plugin-vuetify)
export default defineNuxtPlugin((nuxtApp) => {
  const vuetify = createVuetify({
    theme: {
      defaultTheme: 'light',
      themes: {
        light: {
          dark: false,
          colors: { ...brand, background: '#F0F2F5', surface: '#FFFFFF' },
        },
        dark: {
          dark: true,
          colors: { ...brand, primary: '#12406F', background: '#121212', surface: '#1E1E1E' },
        },
      },
    },
  })
  nuxtApp.vueApp.use(vuetify)
})
