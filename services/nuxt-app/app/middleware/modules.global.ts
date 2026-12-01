// Rutas por operación: todo vive bajo /<EPS_OPERATION>.
// - /help/** (documentación) queda fuera de las rutas por operación
// - / y cualquier ruta de otra operación → índice de módulos de esta PC (/<operación>)
// - /<operación>/<módulo> de un módulo que no está en EPS_MODULES → índice de módulos
export default defineNuxtRouteMiddleware((to) => {
  const { operation, isModuleEnabled } = useStation()
  // Sin EPS_OPERATION no hay rutas por operación (la página / muestra el aviso)
  if (!operation.value) return

  const [, first = '', second = ''] = to.path.split('/')
  const home = operationPath(operation.value)

  // /help: documentación de la plataforma, común a todas las operaciones
  if (first === helpPath.slice(1)) return

  if (first !== operation.value) {
    return navigateTo(home, { replace: true })
  }
  const isKnownModule = moduleDefinitions.some(definition => definition.id === second)
  if (isKnownModule && !isModuleEnabled(second)) {
    return navigateTo(home, { replace: true })
  }
})
