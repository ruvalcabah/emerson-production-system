// Módulos y rutas de la aplicación.
// Las rutas van por operación (EPS_OPERATION): /<operación> es el índice de módulos y
// /<operación>/<módulo> cada módulo (p. ej. /molding-press/pokayoke). Las páginas de un módulo van en
// app/pages/[operation]/<módulo>/. Solo se muestran los módulos de EPS_MODULES.
export interface ModuleDefinition {
  /** Identificador del módulo (el mismo que en EPS_MODULES y en la ruta) */
  id: string
  title: string
  icon: string
  description: string
}

export interface NavItem {
  title: string
  icon: string
  to: string
}

export const moduleDefinitions: ModuleDefinition[] = [
  {
    id: 'bom',
    title: 'BOM',
    icon: 'mdi-file-tree-outline',
    description: 'Consulta del BOM de una orden de trabajo en el ERP.',
  },
  {
    id: 'pokayoke',
    title: 'Pokayoke',
    icon: 'mdi-barcode-scan',
    description: 'Verificación de material por escaneo contra el BOM de la orden de trabajo.',
  },
  {
    id: 'andon',
    title: 'Andon',
    icon: 'mdi-alarm-light-outline',
    description: 'Orden activa, producción, scrap, molde y cavidades de la estación.',
  },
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
