// Usuarios de la app (gestión de usuarios). Requiere users.manage.
export default defineEventHandler(async (event) => {
  await requirePermission(event, 'users.manage')
  return nodeRedServer<AppUser[]>(event, '/api/users')
})
