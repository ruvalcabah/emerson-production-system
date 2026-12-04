import bcrypt from 'bcryptjs'

// Inicio de sesión:
// - Admin (desarrollador): mismo usuario y hash bcrypt que el editor de Node-RED (NR_ADMIN_USER /
//   NR_ADMIN_PASSWORD_HASH). Solo para el desarrollador: no se comparte con supervisores.
// - Usuarios de la base (gestión de usuarios): Node-RED valida con master.authenticate_user (POST /api/auth/verify)
//   o, con gafete RFID, con master.authenticate_badge (POST /api/auth/badge).
// Respuesta: la sesión resultante. Un intento fallido espera 800 ms (frena pruebas repetidas).
interface VerifyResult {
  result: 'OK' | 'INVALID' | 'LOCKED'
  user?: AppUser
  lockedUntil?: string
}

const fail = async (code: string, message: string, statusCode = 401) => {
  await new Promise(resolve => setTimeout(resolve, 800))
  return createError({ statusCode, statusMessage: 'Unauthorized', data: { error: { code, message } } })
}

export default defineEventHandler(async (event): Promise<SessionInfo> => {
  const { adminUser, adminPasswordHash } = useRuntimeConfig(event)
  const body = await readBody<{ user?: unknown, password?: unknown, badge?: unknown }>(event)
  const user = typeof body?.user === 'string' ? body.user.trim() : ''
  const password = typeof body?.password === 'string' ? body.password : ''
  const badge = typeof body?.badge === 'string' ? body.badge.trim() : ''

  // Gafete RFID: el lector escribe el id como teclado (sin contraseña). El admin no entra por gafete.
  if (badge) {
    const verify = await nodeRedServer<VerifyResult>(event, '/api/auth/badge', { method: 'POST', body: { badge } })
    if (verify.result === 'LOCKED') throw await fail('EPS_USER_LOCKED', 'Usuario bloqueado por intentos fallidos', 423)
    if (verify.result !== 'OK' || !verify.user) throw await fail('EPS_INVALID_BADGE', 'Gafete no registrado o usuario inactivo')
    await startUserSession(event, verify.user)
    return readSession(event)
  }

  if (!user || !password) throw await fail('EPS_INVALID_CREDENTIALS', 'Usuario o contraseña incorrectos')

  if (adminUser && user === adminUser) {
    const ok = Boolean(adminPasswordHash) && await bcrypt.compare(password, adminPasswordHash)
    if (!ok) throw await fail('EPS_INVALID_CREDENTIALS', 'Usuario o contraseña incorrectos')
    await startAdminSession(event, user)
    return readSession(event)
  }

  const verify = await nodeRedServer<VerifyResult>(event, '/api/auth/verify', { method: 'POST', body: { username: user, password } })
  if (verify.result === 'LOCKED') {
    throw await fail('EPS_USER_LOCKED', 'Usuario bloqueado por intentos fallidos; espere 15 minutos o pida a su gerente que restablezca la contraseña', 423)
  }
  if (verify.result !== 'OK' || !verify.user) throw await fail('EPS_INVALID_CREDENTIALS', 'Usuario o contraseña incorrectos')
  await startUserSession(event, verify.user)
  return readSession(event)
})
