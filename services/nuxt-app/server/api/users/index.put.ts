// Alta o cambio de un usuario. Requiere users.manage. El admin (.env) no se gestiona aquí: su nombre está reservado.
export default defineEventHandler(async (event) => {
  const session = await requirePermission(event, 'users.manage')
  const body = await readBody<AppUserInput>(event)
  const { adminUser } = useRuntimeConfig(event)
  if (!body?.userId && adminUser && body?.username?.trim().toLowerCase() === adminUser.toLowerCase()) {
    throw createError({ statusCode: 400, statusMessage: 'Bad Request', data: { error: { code: 'EPS_USERNAME_TAKEN', message: 'Ese nombre de usuario está reservado' } } })
  }
  return nodeRedServer<AppUser>(event, '/api/users', { method: 'PUT', body: { ...body, changedBy: session.user } })
})
