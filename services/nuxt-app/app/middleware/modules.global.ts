// Bloquea las páginas de módulos que no están activos en esta PC (NUXT_PUBLIC_MODULES)
export default defineNuxtRouteMiddleware((to) => {
  const { isModuleEnabled } = useStation()
  const segment = to.path.split('/')[1] ?? ''
  const module = moduleNavItems.find(item => item.module === segment)

  if (module && !isModuleEnabled(module.module)) {
    return navigateTo('/')
  }
})
