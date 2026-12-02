import { useDevStationStore } from '~/stores/devStation'

// Datos de la estación de esta PC (vienen de .env a través de runtimeConfig.public).
// En modo desarrollo, el selector de la barra superior puede simular otra estación (stores/devStation).
export function useStation() {
  const { public: config } = useRuntimeConfig()
  // $i18n (no useI18n): useStation también corre en el middleware de rutas, fuera de un componente
  const { $i18n } = useNuxtApp()
  const devStation = import.meta.dev ? useDevStationStore() : null

  /** ¿Se está simulando otra estación? (solo en modo desarrollo) */
  const isSimulated = computed(() => Boolean(devStation?.enabled))

  // Valor simulado si aplica; si no, el de .env
  function pick(simulated: string | undefined, real: unknown): string {
    if (isSimulated.value && simulated) return simulated
    return String(real || '')
  }

  /** Área de la planta (EPS_AREA, p. ej. COILS) */
  const area = computed(() => pick(devStation?.area, config.area))

  /** Línea (EPS_PRODUCTION_LINE, como en el catálogo, p. ej. M6) */
  const productionLine = computed(() => pick(devStation?.productionLine, config.productionLine))

  /** Operación de esta PC (EPS_OPERATION), primer segmento de todas las rutas */
  const operation = computed(() => pick(devStation?.operation, config.operation))
  const operationTitle = computed(() => (operation.value ? slugToTitle(operation.value) : ''))

  /** Clave de la estación en el catálogo (EPS_STATION, p. ej. COILS-M6-MOLDING-PRESS-1) */
  const stationId = computed(() => pick(devStation?.station, config.station))

  /** Módulos activos (NUXT_PUBLIC_MODULES); al simular: los elegidos o, si no hay, todos */
  const modules = computed(() => {
    if (isSimulated.value) {
      return devStation!.modules.length ? [...devStation!.modules] : moduleDefinitions.map(definition => definition.id)
    }
    return String(config.modules || '')
      .split(',')
      .map(id => id.trim())
      .filter(Boolean)
  })

  function isModuleEnabled(id: string): boolean {
    return modules.value.includes(id)
  }

  /** Todos los módulos registrados, con título y descripción en el idioma de la interfaz */
  const allModules = computed<LocalizedModule[]>(() => moduleDefinitions.map(definition => ({
    ...definition,
    title: $i18n.t(`modules.${definition.id}.title`),
    description: $i18n.t(`modules.${definition.id}.description`),
  })))

  /** Módulos activos, en el orden del registro */
  const enabledModules = computed(() => allModules.value.filter(definition => isModuleEnabled(definition.id)))

  /** Texto de la estación: EPS_STATION o, si falta, línea + operación (el nombre del catálogo lo da /api/station/overview) */
  const stationName = computed(() => stationId.value || [productionLine.value, operationTitle.value].filter(Boolean).join(' '))

  return {
    area, productionLine, operation, operationTitle, stationId, stationName,
    modules, isModuleEnabled, allModules, enabledModules, isSimulated,
  }
}
