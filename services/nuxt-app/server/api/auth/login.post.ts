import bcrypt from 'bcryptjs'

// Inicio de sesión de admin: mismo usuario y hash bcrypt que el editor de Node-RED (NR_ADMIN_USER /
// NR_ADMIN_PASSWORD_HASH, iguales en todas las PCs). Respuesta: la sesión resultante.
export default defineEventHandler(async (event): Promise<SessionInfo> => {
  const { adminUser, adminPasswordHash } = useRuntimeConfig(event)
  if (!adminUser || !adminPasswordHash) {
    throw createError({ statusCode: 500, statusMessage: 'Inicio de sesión no configurado (NUXT_ADMIN_USER / NUXT_ADMIN_PASSWORD_HASH)' })
  }

  const body = await readBody<{ user?: unknown, password?: unknown }>(event)
  const user = typeof body?.user === 'string' ? body.user.trim() : ''
  const password = typeof body?.password === 'string' ? body.password : ''

  // Se compara siempre el hash (aunque el usuario no coincida) para no revelar cuál de los dos falló
  const passwordOk = password.length > 0 && await bcrypt.compare(password, adminPasswordHash)
  if (!passwordOk || user !== adminUser) {
    // Pausa ante un intento fallido: frena pruebas repetidas
    await new Promise(resolve => setTimeout(resolve, 800))
    throw createError({
      statusCode: 401,
      statusMessage: 'Unauthorized',
      data: { error: { code: 'EPS_INVALID_CREDENTIALS', message: 'Usuario o contraseña incorrectos' } },
    })
  }

  const session = await getAppSession(event)
  await session.update({ role: 'admin', user, lastSeen: Date.now() })
  return readSession(event)
})
