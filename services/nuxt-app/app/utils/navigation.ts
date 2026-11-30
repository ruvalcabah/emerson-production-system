// Menú del sidebar. Cada módulo agrega aquí su entrada y su página en app/pages/.
export interface NavItem {
  title: string
  icon: string
  to: string
}

export const navItems: NavItem[] = [
  { title: 'Inicio', icon: 'mdi-view-dashboard-outline', to: '/' },
]
