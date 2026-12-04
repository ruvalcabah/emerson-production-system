import { defineStore } from 'pinia'
import { useDevStationStore } from '~/stores/devStation'
import { useDevUsersStore, type DevUser } from '~/stores/devUsers'

// Sesión del usuario (no se persiste en el navegador: la fuente de verdad es la cookie sellada del servidor).
// Sin iniciar sesión el rol es "operator". "user" = usuario de la base con los permisos de su rol y sus líneas;
// "admin" = desarrollador (.env), con todo. Los permisos son de interfaz (decisión del usuario), salvo la gestión de
// usuarios, que también revisa el servidor de Nuxt.
//   session.can('scheduling.edit') && session.canLine(lineId)
const OPERATOR: SessionInfo = {
  role: 'operator', user: null, displayName: null, roleId: null, roleName: null, permissions: [], lines: [],
  mustChangePassword: false, expiresAt: null,
}
const ALL: Permission[] = ['users.manage', 'scheduling.edit', 'molds.edit', 'bom.edit']

/** Solo en desarrollo con el selector Dev: inicia la sesión simulada de un usuario de stores/devUsers */
function simLogin(match: (user: DevUser) => boolean, code: string, message: string): boolean {
  if (!import.meta.dev) return false
  const devStation = useDevStationStore()
  if (!devStation.enabled) return false
  const user = useDevUsersStore().users.find(u => u.active && match(u))
  if (!user) throw Object.assign(new Error(message), { statusCode: 401, data: { error: { code, message } } })
  devStation.simUser = user.username
  return true
}

export const useSessionStore = defineStore('session', {
  state: () => ({
    info: { ...OPERATOR } as SessionInfo,
    loaded: false,
  }),
  getters: {
    /** Sesión vigente; en desarrollo, la del usuario que simula el selector Dev */
    effective(state): SessionInfo {
      if (import.meta.dev) {
        const devStation = useDevStationStore()
        if (devStation.enabled && devStation.simUser) {
          if (devStation.simUser === 'admin') {
            return { ...OPERATOR, role: 'admin', user: 'admin (sim)', displayName: 'Admin (sim)', permissions: ALL, lines: null }
          }
          const user = useDevUsersStore().users.find(u => u.username === devStation.simUser)
          if (user) {
            return {
              role: 'user', user: user.username, displayName: user.displayName, roleId: user.roleId, roleName: user.roleName,
              permissions: user.permissions, lines: user.allLines ? null : user.lines, mustChangePassword: false, expiresAt: null,
            }
          }
        }
      }
      return state.info
    },
    role(): UserRole { return this.effective.role },
    user(): string | null { return this.effective.user },
    displayName(): string | null { return this.effective.displayName ?? this.effective.user },
    expiresAt(): string | null { return this.effective.expiresAt },
    /** Desarrollador (.env): todo, incluida la gestión de cualquier rol */
    isAdmin(): boolean { return this.effective.role === 'admin' },
    isSignedIn(): boolean { return this.effective.role !== 'operator' },
    /** Contraseña temporal pendiente de cambiar: sin permisos hasta cambiarla */
    mustChangePassword(): boolean { return this.effective.mustChangePassword },
    can(): (permission: Permission) => boolean {
      return permission => !this.effective.mustChangePassword && this.effective.permissions.includes(permission)
    },
    /** Línea asignada (null en la sesión = todas) */
    canLine(): (lineId: string) => boolean {
      return lineId => this.effective.lines === null || this.effective.lines.includes(lineId)
    },
  },
  actions: {
    apply(info: SessionInfo) {
      this.info = info
      this.loaded = true
    },
    async refresh() {
      try {
        this.apply(await $fetch<SessionInfo>('/api/auth/session'))
      }
      catch {
        // Sin servidor no hay sesión: operador
        this.apply({ ...OPERATOR })
      }
    },
    async login(user: string, password: string) {
      if (simLogin(u => u.username === user.toLowerCase() && u.password === password, 'EPS_INVALID_CREDENTIALS', 'Usuario o contraseña incorrectos')) return
      this.apply(await $fetch<SessionInfo>('/api/auth/login', { method: 'POST', body: { user, password } }))
    },
    /** Inicio de sesión con gafete RFID */
    async loginBadge(badge: string) {
      if (simLogin(u => u.badgeId === badge.trim(), 'EPS_INVALID_BADGE', 'Gafete no registrado o usuario inactivo')) return
      this.apply(await $fetch<SessionInfo>('/api/auth/login', { method: 'POST', body: { badge } }))
    },
    async logout() {
      if (import.meta.dev && useDevStationStore().simUser) useDevStationStore().simUser = ''
      this.apply(await $fetch<SessionInfo>('/api/auth/logout', { method: 'POST' }))
    },
    async touch() {
      this.apply(await $fetch<SessionInfo>('/api/auth/touch', { method: 'POST' }))
    },
    async changePassword(current: string, password: string) {
      this.apply(await $fetch<SessionInfo>('/api/auth/password', { method: 'POST', body: { current, password } }))
    },
  },
})
