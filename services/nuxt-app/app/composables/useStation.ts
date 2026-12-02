// Datos de la estación de esta PC (vienen de .env a través de runtimeConfig.public)
export function useStation() {
  const { public: config } = useRuntimeConfig()

  /** Área de la planta (EPS_AREA, p. ej. COILS) */
  const area = computed(() => String(config.area || ''))

  /** Operación de esta PC (EPS_OPERATION), primer segmento de todas las rutas */
  const operation = computed(() => String(config.operation || ''))
  const operationTitle = computed(() => (operation.value ? slugToTitle(operation.value) : ''))

  /** Módulos activos en esta PC (NUXT_PUBLIC_MODULES, separados por coma) */
  const modules = computed(() =>
    String(config.modules || '')
      .split(',')
      .map(id => id.trim())
      .filter(Boolean),
  )

  function isModuleEnabled(id: string): boolean {
    return modules.value.includes(id)
  }

  /** Definiciones de los módulos activos, en el orden del registro */
  const enabledModules = computed(() => moduleDefinitions.filter(definition => isModuleEnabled(definition.id)))

  /** Texto de la estación: EPS_STATION o, si falta, línea + operación */
  const stationName = computed(() => {
    if (config.station) return String(config.station)
    return [config.productionLine, operationTitle.value].filter(Boolean).join(' ')
  })

  return { area, operation, operationTitle, modules, isModuleEnabled, enabledModules, stationName }
}
