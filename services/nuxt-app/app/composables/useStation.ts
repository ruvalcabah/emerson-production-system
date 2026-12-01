// Datos de la estación de esta PC (vienen de .env a través de runtimeConfig.public)
export function useStation() {
  const { public: config } = useRuntimeConfig()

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

  /** Texto de la estación: EPS_STATION o, si falta, línea + operación */
  const stationName = computed(() => {
    if (config.station) return String(config.station)
    const operation = config.operation ? slugToTitle(String(config.operation)) : ''
    return [config.productionLine, operation].filter(Boolean).join(' ')
  })

  return { modules, isModuleEnabled, stationName }
}
