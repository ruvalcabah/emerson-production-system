import type { H3Event } from 'h3'

// Sesión de la app en una cookie sellada (useSession de h3: cifrada y firmada con NUXT_SESSION_PASSWORD).
// Sin sesión el rol es "operator"; al iniciar sesión el admin obtiene el rol "admin".
// Expira tras SESSION_IDLE_MS sin actividad: cada petición del usuario la renueva (sesión deslizante).

export const SESSION_IDLE_MS = 4 * 60 * 60 * 1000

interface SessionData {
  role?: UserRole
  user?: string
  /** Última actividad (ms) */
  lastSeen?: number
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

/** Lee la sesión vigente; si venció por inactividad la borra. Con touch, renueva la actividad. */
export async function readSession(event: H3Event, touch = false): Promise<SessionInfo> {
  const session = await getAppSession(event)
  const { role, user, lastSeen } = session.data
  if (role !== 'admin' || !lastSeen) return { role: 'operator', user: null, expiresAt: null }
  const now = Date.now()
  if (now - lastSeen > SESSION_IDLE_MS) {
    await session.clear()
    return { role: 'operator', user: null, expiresAt: null }
  }
  let seen = lastSeen
  if (touch) {
    seen = now
    await session.update({ lastSeen: now })
  }
  return { role, user: user ?? null, expiresAt: new Date(seen + SESSION_IDLE_MS).toISOString() }
}
