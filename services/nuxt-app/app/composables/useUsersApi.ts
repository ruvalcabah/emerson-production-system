import { useDevUsersStore, type DevUser } from '~/stores/devUsers'
import { useSessionStore } from '~/stores/session'

// Gestión de usuarios (módulo "users"): llama al servidor de Nuxt (/api/users/**), que revisa el permiso
// users.manage y reenvía a Node-RED. Con el selector Dev simulando una estación, todo se simula en el navegador
// (stores/devUsers) con las mismas validaciones que la base (migración 018).
function simError(statusCode: number, code: string, message: string): never {
  throw Object.assign(new Error(message), { statusCode, data: { error: { code, message } } })
}
const delay = <T>(value: T) => new Promise<T>(resolve => setTimeout(() => resolve(JSON.parse(JSON.stringify(value)) as T), 200))
const publicUser = ({ password: _p, ...user }: DevUser): AppUser => user

export const USERNAME_PATTERN = /^[a-z0-9][a-z0-9._-]{2,31}$/
export const EMAIL_PATTERN = /^[^@\s]+@[^@\s]+\.[^@\s]+$/i
export const BADGE_PATTERN = /^[A-Z0-9]{4,32}$/i
export const ROLE_ID_PATTERN = /^[A-Z][A-Z0-9_]{1,31}$/
export const PASSWORD_MIN = 8
export const ALL_PERMISSIONS: Permission[] = ['users.manage', 'scheduling.edit', 'molds.edit', 'bom.edit']

/** Contraseña temporal legible (sin 0/O, 1/l): 10 caracteres */
export function temporaryPassword(): string {
  const chars = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
  return Array.from(crypto.getRandomValues(new Uint8Array(10)), b => chars[b % chars.length]).join('')
}

export function useUsersApi() {
  const { isSimulated } = useStation()
  const sim = import.meta.dev ? useDevUsersStore() : null
  const planSim = import.meta.dev ? useDevPlanningSimulation() : null
  const session = import.meta.dev ? useSessionStore() : null
  const simulated = () => Boolean(sim && isSimulated.value)
  const timeout = 10_000

  async function simLines(): Promise<CatalogLine[]> {
    const lines = await planSim!.getPlanLines()
    return lines.map(line => ({ lineId: line.lineId, name: line.name, areaId: line.areaId }))
  }

  function simRoles(): AppRole[] {
    return sim!.roles.map(role => ({ ...role, userCount: sim!.users.filter(u => u.roleId === role.roleId).length }))
  }

  async function simSaveUser(input: AppUserInput): Promise<AppUser> {
    const role = sim!.roles.find(r => r.roleId === input.roleId)
    if (!input.displayName?.trim()) simError(400, 'EPS_INVALID_INPUT', 'Falta el nombre del usuario')
    if (!role) simError(400, 'EPS_INVALID_ROLE', `Rol no válido (${input.roleId})`)
    const known = new Set((await simLines()).map(l => l.lineId))
    const lines = input.allLines ? [] : input.lines
    const unknown = lines.filter(l => !known.has(l))
    if (unknown.length) simError(400, 'EPS_UNKNOWN_LINE', `Líneas que no existen en el catálogo (${unknown.join(', ')})`)
    const now = new Date().toISOString()
    const email = input.email?.trim().toLowerCase() || null
    if (email && !EMAIL_PATTERN.test(email)) simError(400, 'EPS_INVALID_EMAIL', 'Correo no válido')
    const badgeId = input.badgeId?.trim() || null
    if (badgeId && !BADGE_PATTERN.test(badgeId)) simError(400, 'EPS_INVALID_BADGE', 'Gafete de 4 a 32 letras o números')
    if (badgeId && sim!.users.some(u => u.badgeId === badgeId && u.userId !== input.userId)) simError(400, 'EPS_BADGE_TAKEN', 'El gafete ya está asignado a otro usuario')
    const fields = {
      displayName: input.displayName.trim(), employeeNumber: input.employeeNumber?.trim() || null, email, badgeId, roleId: role.roleId,
      roleName: role.name, permissions: role.permissions, escalationLevel: role.escalationLevel, allLines: input.allLines, lines: [...lines].sort(),
      active: input.active, updatedAt: now,
    }
    if (!input.userId) {
      const username = input.username.trim().toLowerCase()
      if (!USERNAME_PATTERN.test(username)) simError(400, 'EPS_INVALID_USERNAME', 'Usuario de 3 a 32 caracteres: letras, números, punto, guion')
      if (sim!.users.some(u => u.username === username)) simError(400, 'EPS_USERNAME_TAKEN', `El usuario ${username} ya existe`)
      if (!input.password || input.password.length < PASSWORD_MIN) simError(400, 'EPS_PASSWORD_TOO_SHORT', 'La contraseña debe tener al menos 8 caracteres')
      const user: DevUser = {
        ...fields, userId: newEventId(), username, mustChangePassword: true, locked: false, lockedUntil: null,
        lastLoginAt: null, createdAt: now, createdBy: session?.user ?? null, password: input.password,
      }
      sim!.users.push(user)
      return delay(publicUser(user))
    }
    const user = sim!.users.find(u => u.userId === input.userId) ?? simError(404, 'EPS_USER_NOT_FOUND', 'El usuario no existe')
    Object.assign(user, fields)
    return delay(publicUser(user))
  }

  return {
    listUsers: (): Promise<AppUser[]> =>
      (simulated() ? delay(sim!.users.map(publicUser)) : $fetch<AppUser[]>('/api/users', { timeout })),
    listRoles: (): Promise<AppRole[]> =>
      (simulated() ? delay(simRoles()) : $fetch<AppRole[]>('/api/users/roles', { timeout })),
    listLines: (): Promise<CatalogLine[]> =>
      (simulated() ? simLines() : $fetch<CatalogLine[]>('/api/users/lines', { timeout })),
    saveUser: (input: AppUserInput): Promise<AppUser> =>
      (simulated() ? simSaveUser(input) : $fetch<AppUser>('/api/users', { method: 'PUT', body: input, timeout })),
    /** Contraseña temporal: el usuario la cambia al entrar; quita el bloqueo */
    resetPassword: (userId: string, password: string): Promise<AppUser> => {
      if (!simulated()) return $fetch<AppUser>(`/api/users/${encodeURIComponent(userId)}/password`, { method: 'POST', body: { password }, timeout })
      if (password.length < PASSWORD_MIN) simError(400, 'EPS_PASSWORD_TOO_SHORT', 'La contraseña debe tener al menos 8 caracteres')
      const user = sim!.users.find(u => u.userId === userId) ?? simError(404, 'EPS_USER_NOT_FOUND', 'El usuario no existe')
      Object.assign(user, { password, mustChangePassword: true, locked: false, lockedUntil: null })
      return delay(publicUser(user))
    },
    saveRole: (input: AppRoleInput): Promise<AppRole> => {
      if (!simulated()) return $fetch<AppRole>(`/api/users/roles/${encodeURIComponent(input.roleId)}`, { method: 'PUT', body: input, timeout })
      const roleId = input.roleId.trim().toUpperCase()
      if (!ROLE_ID_PATTERN.test(roleId)) simError(400, 'EPS_INVALID_ROLE', 'Clave de rol de 2 a 32 caracteres: letras, números y guion bajo')
      if (!input.name.trim()) simError(400, 'EPS_INVALID_INPUT', 'Falta el nombre del rol')
      if (!(input.escalationLevel >= 1 && input.escalationLevel <= 9)) simError(400, 'EPS_INVALID_INPUT', 'Nivel de escalación de 1 a 9')
      const fields = {
        name: input.name.trim(), description: input.description?.trim() || null, permissions: [...input.permissions],
        escalationLevel: input.escalationLevel, updatedAt: new Date().toISOString(),
      }
      const role = sim!.roles.find(r => r.roleId === roleId)
      if (role) Object.assign(role, fields)
      else sim!.roles.push({ roleId, system: false, userCount: 0, ...fields })
      // Los usuarios del rol toman los permisos nuevos
      sim!.users.filter(u => u.roleId === roleId).forEach(u => Object.assign(u, { permissions: fields.permissions, roleName: fields.name, escalationLevel: fields.escalationLevel }))
      return delay(simRoles().find(r => r.roleId === roleId)!)
    },
    deleteRole: (roleId: string): Promise<{ roleId: string }> => {
      if (!simulated()) return $fetch<{ roleId: string }>(`/api/users/roles/${encodeURIComponent(roleId)}`, { method: 'DELETE', timeout })
      const role = sim!.roles.find(r => r.roleId === roleId) ?? simError(404, 'EPS_INVALID_ROLE', 'El rol no existe')
      if (role.system) simError(400, 'EPS_ROLE_SYSTEM', 'Los roles de sistema no se borran')
      if (sim!.users.some(u => u.roleId === roleId)) simError(400, 'EPS_ROLE_IN_USE', 'Hay usuarios con este rol')
      sim!.roles = sim!.roles.filter(r => r.roleId !== roleId)
      return delay({ roleId })
    },
    /** Siembra los usuarios simulados con las líneas simuladas (solo desarrollo) */
    async seedSimulation() {
      if (simulated()) sim!.seed((await simLines()).map(l => l.lineId))
    },
  }
}
