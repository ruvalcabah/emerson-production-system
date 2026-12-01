import { defineStore } from 'pinia'

type ThemeName = 'light' | 'dark'
type ModulesView = 'cards' | 'list'

// Preferencias de la interfaz; persist: true las guarda en localStorage
export const useAppStore = defineStore('app', {
  state: () => ({
    theme: 'light' as ThemeName,
    // Índice de módulos: tarjetas o lista
    modulesView: 'cards' as ModulesView,
  }),
  actions: {
    toggleTheme() {
      this.theme = this.theme === 'dark' ? 'light' : 'dark'
    },
    setTheme(theme: ThemeName) {
      this.theme = theme
    },
  },
  persist: true,
})
