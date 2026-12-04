// Módulos y rutas de la aplicación.
// Las rutas van por operación (EPS_OPERATION): /<operación> es el índice de módulos y
// /<operación>/<módulo> cada módulo (p. ej. /molding-press/pokayoke). Las páginas de un módulo van en
// app/pages/[operation]/<módulo>/. Solo se muestran los módulos de EPS_MODULES.
export interface ModuleDefinition {
  /** Identificador del módulo (el mismo que en EPS_MODULES y en la ruta) */
  id: string
  icon: string
}

/** Módulo con título y descripción en el idioma de la interfaz (i18n: modules.<id>.title / .description) */
export interface LocalizedModule extends ModuleDefinition {
  title: string
  description: string
}

export interface NavItem {
  title: string
  icon: string
  to: string
}

export const moduleDefinitions: ModuleDefinition[] = [
  { id: 'bom', icon: 'mdi-file-tree-outline' },
  { id: 'andon', icon: 'mdi-alarm-light-outline' },
  { id: 'pokayoke', icon: 'mdi-barcode-scan' },
  // Estaciones de operación: órdenes asignadas por el supervisor
  { id: 'dispatch', icon: 'mdi-clipboard-list-outline' },
  // Supervisión de Operations: plan de producción, inventario de moldes y visualización del site
  { id: 'scheduling', icon: 'mdi-calendar-clock-outline' },
  { id: 'mold-inventory', icon: 'mdi-warehouse' },
  { id: 'site-map', icon: 'mdi-floor-plan' },
  // Gestión de usuarios de supervisión (requiere users.manage; el admin del .env no se gestiona aquí)
  { id: 'users', icon: 'mdi-account-group-outline' },
]

/** Documentación de la plataforma (Markdown de content/), común a todas las operaciones */
export const helpPath = '/help'

/** Índice de módulos de la operación: /<operación> */
export function operationPath(operation: string): string {
  return `/${operation}`
}

/** Página de un módulo: /<operación>/<módulo> */
export function modulePath(operation: string, moduleId: string): string {
  return `/${operation}/${moduleId}`
}
