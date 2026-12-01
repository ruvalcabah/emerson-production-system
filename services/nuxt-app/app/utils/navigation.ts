// Menú del sidebar.
// - coreNavItems: siempre visibles.
// - moduleNavItems: uno por módulo; solo se muestran si el módulo está en NUXT_PUBLIC_MODULES (EPS_MODULES).
//   La ruta de cada módulo empieza con /<id> (p. ej. /pokayoke) y sus páginas van en app/pages/<id>/.
export interface NavItem {
  title: string
  icon: string
  to: string
}

export interface ModuleNavItem extends NavItem {
  /** Identificador del módulo (el mismo que en EPS_MODULES) */
  module: string
}

export const coreNavItems: NavItem[] = [
  { title: 'Inicio', icon: 'mdi-view-dashboard-outline', to: '/' },
]

export const moduleNavItems: ModuleNavItem[] = [
  { module: 'pokayoke', title: 'Pokayoke', icon: 'mdi-barcode-scan', to: '/pokayoke' },
]
