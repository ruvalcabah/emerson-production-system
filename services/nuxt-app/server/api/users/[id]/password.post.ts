// Contraseña temporal para un usuario (la cambia al entrar; quita el bloqueo). Requiere users.manage.
export default defineEventHandler(async (event) => {
  const session = await requirePermission(event, 'users.manage')
  const id = getRouterParam(event, 'id') ?? ''
  const body = await readBody<{ password?: string }>(event)
  return nodeRedServer<AppUser>(event, `/api/users/${encodeURIComponent(id)}/password`, {
    method: 'POST', body: { password: body?.password ?? '', changedBy: session.user },
  })
})
