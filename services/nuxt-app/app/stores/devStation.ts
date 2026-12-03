import { defineStore } from 'pinia'

// Solo en modo desarrollo: simula ser otra estación (área, línea, operación, módulos) para ver y probar
// cualquier módulo desde la nuxt-app. useStation() lo aplica únicamente si import.meta.dev; en el build de
// producción no tiene efecto. Solo cambia la vista: Node-RED sigue respondiendo como la estación de su .env.
export const useDevStationStore = defineStore('devStation', {
  state: () => ({
    enabled: false,
    station: '',
    area: '',
    productionLine: '',
    operation: '',
    /** Módulos a mostrar; vacío = todos los registrados en moduleDefinitions */
    modules: [] as string[],
    /** Ver la interfaz con permisos de admin sin iniciar sesión (solo la vista; ver stores/session) */
    admin: false,
  }),
  persist: true,
})
