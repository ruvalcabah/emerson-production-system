import { findPageBreadcrumb } from '@nuxt/content/utils'

export interface Breadcrumb {
  title: string
  to: string
  disabled: boolean
}

// Ruta de navegación de la página actual: cada nivel enlaza a su página padre.
//   /                                → Inicio (solo; el layout no la muestra)
//   /<operación>/<módulo>[/...]      → Inicio › Operación › Módulo › ...
//   /help/<carpeta>/<página>         → Inicio › Ayuda › Carpeta › Página (títulos de content/)
//   /help/api/...                    → Inicio › Ayuda › API de Node-RED
export function useBreadcrumbs() {
  const route = useRoute()
  const { operation, operationTitle, allModules } = useStation()
  const { $i18n } = useNuxtApp()

  // Índice de la ayuda (misma clave que la página /help: se consulta una sola vez)
  const { data: helpNavigation } = useAsyncData('help-navigation', () => queryCollectionNavigation('docs'), { lazy: true })

  return computed<Breadcrumb[]>(() => {
    const path = route.path.replace(/\/$/, '') || '/'
    const segments = path.split('/').filter(Boolean)
    const crumbs: Omit<Breadcrumb, 'disabled'>[] = [{ title: $i18n.t('nav.home'), to: '/' }]

    if (segments[0] === helpPath.slice(1)) {
      crumbs.push({ title: $i18n.t('nav.help'), to: helpPath })
      if (segments[1] === 'api') {
        crumbs.push({ title: $i18n.t('nav.apiDocs'), to: `${helpPath}/api` })
      }
      else {
        // Carpetas y página desde el índice de content/ (sin repetir la raíz /help)
        findPageBreadcrumb(helpNavigation.value ?? [], path, { current: true, indexAsChild: true })
          .filter(item => item.path !== helpPath)
          .forEach(item => crumbs.push({ title: item.title, to: item.path }))
      }
    }
    else if (operation.value && segments[0] === operation.value) {
      crumbs.push({ title: operationTitle.value, to: operationPath(operation.value) })
      // Módulo y, si los hay, niveles debajo de él
      segments.slice(1).forEach((segment, index) => {
        const definition = index === 0 ? allModules.value.find(item => item.id === segment) : undefined
        crumbs.push({
          title: definition?.title ?? slugToTitle(segment),
          to: `/${segments.slice(0, index + 2).join('/')}`,
        })
      })
    }

    // Sin repetidos (una carpeta y su index.md comparten ruta); el último es la página actual y no es enlace
    const unique = crumbs.filter((crumb, index) => crumbs.findIndex(other => other.to === crumb.to) === index)
    return unique.map((crumb, index) => ({ ...crumb, disabled: index === unique.length - 1 }))
  })
}
