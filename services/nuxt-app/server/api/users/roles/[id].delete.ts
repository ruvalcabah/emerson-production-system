// Borra un rol sin usuarios (los de sistema no se borran). Requiere users.manage.
export default defineEventHandler(async (event) => {
  const session = await requirePermission(event, 'users.manage')
  const id = getRouterParam(event, 'id') ?? ''
  return nodeRedServer<{ roleId: string }>(event, `/api/users/roles/${encodeURIComponent(id)}`, {
    method: 'DELETE', query: { changedBy: session.user ?? '' },
  })
})
