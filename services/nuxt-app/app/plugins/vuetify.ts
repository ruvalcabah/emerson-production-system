import '@mdi/font/css/materialdesignicons.css'
import 'vuetify/styles'
import { createVuetify } from 'vuetify'
import { en, es } from 'vuetify/locale'

// Paleta base. Ajustar aquí los colores.
//   primary: azul Emerson (navegación activa, botones, enlaces)
//   header:  barra superior          footer: pie en gris Emerson claro (Cool Gray 3) con texto oscuro
const brand = {
  primary: '#0A2E55',
  secondary: '#E4572E',
  success: '#2E9E4F',
  warning: '#F2A900',
  error: '#D32F2F',
  info: '#1976D2',
  header: '#0A2E55',
  'footer': '#C8C9C7',
  'on-footer': '#1A1C1E',
}

// Registro de Vuetify; los componentes se importan solos (vite-plugin-vuetify).
// Con nombre: plugins/locale.client.ts lo espera para sincronizar el idioma.
export default defineNuxtPlugin({
  name: 'eps:vuetify',
  setup(nuxtApp) {
  const vuetify = createVuetify({
    // Textos internos de Vuetify (paginación de tablas, "sin datos"…) en el idioma de la app
    locale: { locale: 'es', fallback: 'en', messages: { es, en } },
    theme: {
      defaultTheme: 'light',
      themes: {
        light: {
          dark: false,
          colors: { ...brand, background: '#F0F2F5', surface: '#FFFFFF' },
        },
        dark: {
          dark: true,
          colors: {
            ...brand,
            // Azul de marca aclarado: el navy no contrasta sobre gris oscuro (opción activa, enlaces)
            primary: '#5C9BE0',
            header: '#0D2744',
            // Pie oscuro con texto claro: una franja gris claro deslumbra sobre el tema oscuro
            'footer': '#3A3D40',
            'on-footer': '#FFFFFF',
            background: '#121212',
            surface: '#1E1E1E',
          },
        },
      },
    },
  })
  nuxtApp.vueApp.use(vuetify)
  return { provide: { vuetify } }
  },
})
