// Alta o cambio de un rol. Requiere users.manage.
export default defineEventHandler(async (event) => {
  const session = await requirePermission(event, 'users.manage')
  const id = getRouterParam(event, 'id') ?? ''
  const body = await readBody<AppRoleInput>(event)
  return nodeRedServer<AppRole>(event, `/api/users/roles/${encodeURIComponent(id)}`, {
    method: 'PUT', body: { ...body, roleId: id, changedBy: session.user },
  })
})
