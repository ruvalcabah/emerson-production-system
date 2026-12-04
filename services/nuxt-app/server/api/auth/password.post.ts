// El usuario de la base cambia su propia contraseña (obligatorio si es temporal). El admin la cambia en el .env.
export default defineEventHandler(async (event): Promise<SessionInfo> => {
  const info = await readSession(event, true)
  if (info.role !== 'user' || !info.user) {
    throw createError({ statusCode: 403, statusMessage: 'Forbidden', data: { error: { code: 'EPS_FORBIDDEN', message: 'Solo los usuarios de la base cambian su contraseña aquí' } } })
  }
  const body = await readBody<{ current?: unknown, password?: unknown }>(event)
  const current = typeof body?.current === 'string' ? body.current : ''
  const password = typeof body?.password === 'string' ? body.password : ''
  const user = await nodeRedServer<AppUser>(event, '/api/auth/password', { method: 'POST', body: { username: info.user, current, password } })
  await startUserSession(event, user)
  return readSession(event)
})
