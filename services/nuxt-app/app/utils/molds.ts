// Mold Inventory Control: colores e íconos de estatus y alertas, y formato de ubicaciones (docs/05).
// Los valores vienen en inglés de la base; los textos se traducen con i18n (claves molds.*).

export const moldStatusStyle: Record<MoldStatusValue, { color: string, icon: string }> = {
  IN_STORAGE: { color: 'success', icon: 'mdi-warehouse' },
  MOUNTED: { color: 'info', icon: 'mdi-cog-play-outline' },
  UNMOUNTED: { color: 'warning', icon: 'mdi-tray-arrow-up' },
  IN_MAINTENANCE: { color: 'purple', icon: 'mdi-wrench-clock' },
  IN_REPAIR: { color: 'orange', icon: 'mdi-hammer-wrench' },
  OUT_OF_SERVICE: { color: 'grey', icon: 'mdi-cancel' },
}

export const pmAlertStyle: Record<PmAlert, { color: string, icon: string }> = {
  OK: { color: 'success', icon: 'mdi-check-circle-outline' },
  DUE_SOON: { color: 'warning', icon: 'mdi-wrench-clock' },
  OVERDUE: { color: 'error', icon: 'mdi-alert-octagon-outline' },
}

export const reconciliationStyle: Record<RunReconciliation, { color: string, icon: string }> = {
  OPEN: { color: 'info', icon: 'mdi-progress-clock' },
  OK: { color: 'success', icon: 'mdi-check-circle-outline' },
  CYCLE_MISMATCH: { color: 'error', icon: 'mdi-alert-outline' },
  NO_COUNTER: { color: 'grey', icon: 'mdi-counter' },
}

/** R01 · 2 · 3 (rack · nivel · posición); null si falta */
export function formatSlot(rack: string | null, level: number | null, position: number | null): string | null {
  return rack && level && position ? `${rack} · ${level} · ${position}` : null
}

/** Clave de una posición para buscar ocupación: R01-2-3 */
export const slotKey = (rack: string, level: number, position: number) => `${rack}-${level}-${position}`

/** % del intervalo de mantenimiento consumido (null sin intervalo) */
export function pmPercent(mold: Pick<MoldInventoryItem, 'cyclesSincePm' | 'pmIntervalCycles'>): number | null {
  return mold.pmIntervalCycles ? Math.round(mold.cyclesSincePm / mold.pmIntervalCycles * 100) : null
}
