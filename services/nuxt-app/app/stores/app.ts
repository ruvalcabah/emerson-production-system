import { defineStore } from 'pinia'

type ThemeName = 'light' | 'dark'

// Preferencias de la interfaz; persist: true las guarda en localStorage
export const useAppStore = defineStore('app', {
  state: () => ({
    theme: 'dark' as ThemeName,
  }),
  actions: {
    toggleTheme() {
      this.theme = this.theme === 'dark' ? 'light' : 'dark'
    },
  },
  persist: true,
})
