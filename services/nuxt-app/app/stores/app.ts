import { defineStore } from 'pinia'

type ThemeName = 'light' | 'dark'

// Preferencias de la interfaz; persist: true las guarda en localStorage
export const useAppStore = defineStore('app', {
  state: () => ({
    theme: 'light' as ThemeName,
    // Sidebar en pantallas grandes: true = colapsado (solo íconos)
    sidebarRail: false,
  }),
  actions: {
    toggleTheme() {
      this.theme = this.theme === 'dark' ? 'light' : 'dark'
    },
    toggleSidebarRail() {
      this.sidebarRail = !this.sidebarRail
    },
  },
  persist: true,
})
