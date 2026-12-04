import type { H3Event } from 'h3'

// Sesión de la app en una cookie sellada (useSession de h3: cifrada y firmada con NUXT_SESSION_PASSWORD).
// Sin sesión el rol es "operator". Al iniciar sesión:
// - "admin": el desarrollador (NUXT_ADMIN_USER del .env), con todos los permisos y líneas. No se comparte.
// - "user": usuario de la base (master.app_user, gestión de usuarios), con los permisos de su rol y sus líneas.
// Permisos y líneas se guardan en la cookie al entrar: un cambio hecho por el gestor aplica en el siguiente inicio.
// Expira tras SESSION_IDLE_MS sin actividad: cada petición del usuario la renueva (sesión deslizante).

export const SESSION_IDLE_MS = 4 * 60 * 60 * 1000

export const ALL_PERMISSIONS: Permission[] = ['users.manage', 'scheduling.edit', 'molds.edit', 'bom.edit']

interface SessionData {
  role?: UserRole
  user?: string
  displayName?: string | null
  roleId?: string | null
  roleName?: string | null
  permissions?: Permission[]
  lines?: string[] | null
  mustChangePassword?: boolean
  /** Última actividad (ms) */
  lastSeen?: number
}

export const OPERATOR_SESSION: SessionInfo = {
  role: 'operator', user: null, displayName: null, roleId: null, roleName: null, permissions: [], lines: [],
  mustChangePassword: false, expiresAt: null,
}

export function getAppSession(event: H3Event) {
  const { sessionPassword } = useRuntimeConfig(event)
  if (!sessionPassword || sessionPassword.length < 32) {
    throw createError({ statusCode: 500, statusMessage: 'NUXT_SESSION_PASSWORD falta o tiene menos de 32 caracteres' })
  }
  return useSession<SessionData>(event, {
    name: 'eps-session',
    password: sessionPassword,
    maxAge: SESSION_IDLE_MS / 1000,
    // La app se abre por http://<EPS_HOSTNAME>: cookie sin "secure"; httpOnly para que JavaScript no la lea
    cookie: { httpOnly: true, sameSite: 'lax', secure: false, path: '/' },
  })
}

/** Inicia la sesión del admin (desarrollador) */
export async function startAdminSession(event: H3Event, user: string) {
  const session = await getAppSession(event)
  await session.update({
    role: 'admin', user, displayName: user, roleId: null, roleName: null, permissions: ALL_PERMISSIONS, lines: null,
    mustChangePassword: false, lastSeen: Date.now(),
  })
}

/** Inicia la sesión de un usuario de la base */
export async function startUserSession(event: H3Event, user: AppUser) {
  const session = await getAppSession(event)
  await session.update({
    role: 'user', user: user.username, displayName: user.displayName, roleId: user.roleId, roleName: user.roleName,
    permissions: user.permissions.filter(p => ALL_PERMISSIONS.includes(p)), lines: user.allLines ? null : user.lines,
    mustChangePassword: user.mustChangePassword, lastSeen: Date.now(),
  })
}

/** Lee la sesión vigente; si venció por inactividad la borra. Con touch, renueva la actividad. */
export async function readSession(event: H3Event, touch = false): Promise<SessionInfo> {
  const session = await getAppSession(event)
  const data = session.data
  if ((data.role !== 'admin' && data.role !== 'user') || !data.lastSeen || !data.user) return OPERATOR_SESSION
  const now = Date.now()
  if (now - data.lastSeen > SESSION_IDLE_MS) {
    await session.clear()
    return OPERATOR_SESSION
  }
  let seen = data.lastSeen
  if (touch) {
    seen = now
    await session.update({ lastSeen: now })
  }
  return {
    role: data.role,
    user: data.user,
    displayName: data.displayName ?? data.user,
    roleId: data.roleId ?? null,
    roleName: data.roleName ?? null,
    permissions: data.permissions ?? [],
    lines: data.lines === undefined ? null : data.lines,
    mustChangePassword: Boolean(data.mustChangePassword),
    expiresAt: new Date(seen + SESSION_IDLE_MS).toISOString(),
  }
}

/** Exige sesión con el permiso (403 si no); devuelve la sesión */
export async function requirePermission(event: H3Event, permission: Permission): Promise<SessionInfo> {
  const info = await readSession(event, true)
  if (info.mustChangePassword || !info.permissions.includes(permission)) {
    throw createError({
      statusCode: info.role === 'operator' ? 401 : 403,
      statusMessage: 'Forbidden',
      data: { error: { code: 'EPS_FORBIDDEN', message: 'La sesión no tiene permiso para esta acción' } },
    })
  }
  return info
}
