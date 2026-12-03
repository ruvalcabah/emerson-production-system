import { defineStore } from 'pinia'
import { useDevStationStore } from '~/stores/devStation'

// Sesión del usuario (no se persiste en el navegador: la fuente de verdad es la cookie sellada del servidor).
// Sin iniciar sesión el rol es "operator"; el admin tiene permisos superiores (p. ej. editar el visor de BOM).
export const useSessionStore = defineStore('session', {
  state: () => ({
    role: 'operator' as UserRole,
    user: null as string | null,
    expiresAt: null as string | null,
    loaded: false,
  }),
  getters: {
    isAdmin(state): boolean {
      // Solo en desarrollo: el simulador Dev puede mostrar la interfaz de admin (los permisos son solo de interfaz)
      if (import.meta.dev) {
        const devStation = useDevStationStore()
        if (devStation.enabled && devStation.admin) return true
      }
      return state.role === 'admin'
    },
  },
  actions: {
    apply(info: SessionInfo) {
      this.role = info.role
      this.user = info.user
      this.expiresAt = info.expiresAt
      this.loaded = true
    },
    async refresh() {
      try {
        this.apply(await $fetch<SessionInfo>('/api/auth/session'))
      }
      catch {
        // Sin servidor no hay sesión de admin: operador
        this.apply({ role: 'operator', user: null, expiresAt: null })
      }
    },
    async login(user: string, password: string) {
      this.apply(await $fetch<SessionInfo>('/api/auth/login', { method: 'POST', body: { user, password } }))
    },
    async logout() {
      this.apply(await $fetch<SessionInfo>('/api/auth/logout', { method: 'POST' }))
    },
    async touch() {
      this.apply(await $fetch<SessionInfo>('/api/auth/touch', { method: 'POST' }))
    },
  },
})
