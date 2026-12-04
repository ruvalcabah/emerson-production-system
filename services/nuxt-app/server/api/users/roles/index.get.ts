// Roles con sus permisos y número de usuarios. Requiere users.manage.
export default defineEventHandler(async (event) => {
  await requirePermission(event, 'users.manage')
  return nodeRedServer<AppRole[]>(event, '/api/users/roles')
})
