// Líneas del catálogo para asignar a los usuarios. Requiere users.manage.
export default defineEventHandler(async (event) => {
  await requirePermission(event, 'users.manage')
  return nodeRedServer<CatalogLine[]>(event, '/api/users/lines')
})
