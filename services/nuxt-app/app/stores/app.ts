import { defineStore } from 'pinia'

export type ThemeName = 'light' | 'dark'
export type LocaleCode = 'es' | 'en'
type ModulesView = 'cards' | 'list'

// Preferencias de la interfaz; persist: true las guarda en la cookie "app" (default del módulo de Nuxt).
// Se leen y cambian a través de composables (useThemeMode, useAppNav) o directo en las páginas.
export const useAppStore = defineStore('app', {
  state: () => ({
    theme: 'light' as ThemeName,
    // Idioma de la interfaz (Configuración); por defecto español
    locale: 'es' as LocaleCode,
    // Índice de módulos: tarjetas o lista
    modulesView: 'cards' as ModulesView,
    // Menú lateral en escritorio: oculto por defecto; el botón de menú lo muestra
    navOpen: false,
  }),
  persist: true,
})
