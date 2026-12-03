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
  // Escala compacta de panel de administración para TODA la app (CLAUDE.md, "Interfaz compacta"): los componentes
  // nuevos ya salen proporcionados sin poner density/variant en cada uno. Tamaños de texto en assets/css/main.scss.
  const field = { density: 'compact', variant: 'outlined', color: 'primary', hideDetails: 'auto' } as const
  const vuetify = createVuetify({
    defaults: {
      VTextField: field,
      VSelect: field,
      VAutocomplete: field,
      VCombobox: field,
      VTextarea: { ...field, rows: 2, autoGrow: true },
      VNumberInput: { ...field, controlVariant: 'stacked' },
      VCheckbox: { density: 'compact', color: 'primary', hideDetails: 'auto' },
      VCheckboxBtn: { density: 'compact', color: 'primary' },
      VRadioGroup: { density: 'compact', color: 'primary', hideDetails: 'auto' },
      VRadio: { density: 'compact' },
      VSwitch: { density: 'compact', color: 'primary', hideDetails: 'auto' },
      VBtnToggle: { density: 'compact' },
      VList: { density: 'compact' },
      VTabs: { density: 'compact' },
      VTable: { density: 'compact' },
      VDataTable: { density: 'compact' },
      VAlert: { density: 'compact' },
      VChip: { size: 'small' },
      VProgressLinear: { rounded: true },
    },
    // Textos internos de Vuetify (paginación de tablas, "sin datos"…) en el idioma de la app
    locale: { locale: 'es', fallback: 'en', messages: { es, en } },
    theme: {
      defaultTheme: 'light',
      themes: {
        light: {
          dark: false,
          colors: { ...brand, background: '#F0F2F5', surface: '#FFFFFF', 'surface-overlay': '#FFFFFF' },
        },
        dark: {
          dark: true,
          colors: {
            ...brand,
            // Azul de marca aclarado: el navy no contrasta sobre gris oscuro (opción activa, enlaces)
            primary: '#5C9BE0',
            // Dos tonos más claro que el navy de marca: se distingue del fondo oscuro sin deslumbrar
            header: '#173A5E',
            // Pie oscuro con texto claro: una franja gris claro deslumbra sobre el tema oscuro
            'footer': '#3A3D40',
            'on-footer': '#FFFFFF',
            background: '#121212',
            surface: '#1E1E1E',
            // Diálogos, menús y paneles flotantes: más claros que las tarjetas para despegarse del fondo
            'surface-overlay': '#2A2E34',
          },
        },
      },
    },
  })
  nuxtApp.vueApp.use(vuetify)
  return { provide: { vuetify } }
  },
})
