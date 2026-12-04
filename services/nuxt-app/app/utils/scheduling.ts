// Production Scheduling / Dispatch: fechas del plan, colores e íconos de estatus y texto de los cambios del plan.
// Los valores vienen en inglés de la base; los textos se traducen con i18n (claves scheduling.* y dispatch.*).
import { formatDate } from '@vueuse/core'

const DAY = 86_400_000

/** Fecha local YYYY-MM-DD (como plan_date), desplazada n días */
export function localDate(offset = 0, from = new Date()): string {
  const d = new Date(from.getTime() + offset * DAY)
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

/** Suma días a una fecha YYYY-MM-DD */
export function shiftDate(date: string, days: number): string {
  const [y, m, d] = date.split('-').map(Number)
  return localDate(days, new Date(y!, m! - 1, d!))
}

/** YYYY-MM-DD → MM/DD/YYYY (formato de la app) */
export function formatPlanDate(date: string | null | undefined): string {
  if (!date) return '—'
  const [y, m, d] = date.split('-').map(Number)
  return formatDate(new Date(y!, m! - 1, d!), DATE_FORMAT)
}

/** Fecha corta para columnas angostas: mes/día (la completa va en el tooltip) */
export function shortDate(date: string | null | undefined): string {
  if (!date) return '—'
  const [, m, d] = date.split('-')
  return `${m}/${d}`
}

/** Color e ícono de cada estatus (Vuetify) */
export const planStatusStyle: Record<PlanStatus, { color: string, icon: string }> = {
  DRAFT: { color: 'grey', icon: 'mdi-pencil-outline' },
  RELEASED: { color: 'success', icon: 'mdi-send-check-outline' },
  CLOSED: { color: 'secondary', icon: 'mdi-lock-outline' },
}

export const orderStatusStyle: Record<PlanOrderStatus, { color: string, icon: string }> = {
  PENDING: { color: 'grey', icon: 'mdi-clock-outline' },
  IN_PROGRESS: { color: 'info', icon: 'mdi-progress-clock' },
  COMPLETED: { color: 'success', icon: 'mdi-check-circle' },
  CARRIED_OVER: { color: 'warning', icon: 'mdi-calendar-arrow-right' },
}

export const stationStatusStyle: Record<StationOrderStatus, { color: string, icon: string }> = {
  IN_PROGRESS: { color: 'info', icon: 'mdi-play-circle-outline' },
  PAUSED: { color: 'warning', icon: 'mdi-pause-circle-outline' },
  CLOSED: { color: 'success', icon: 'mdi-check-circle-outline' },
  CLOSED_PARTIAL: { color: 'orange', icon: 'mdi-circle-half-full' },
}

export const deliveryStyle: Record<Delivery, { color: string, icon: string }> = {
  ON_TIME: { color: 'success', icon: 'mdi-calendar-check-outline' },
  AT_RISK: { color: 'warning', icon: 'mdi-calendar-alert' },
  PAST_DUE: { color: 'error', icon: 'mdi-calendar-remove-outline' },
}

export const priorityStyle: Record<Priority, { color: string, icon: string }> = {
  NORMAL: { color: 'grey', icon: 'mdi-minus' },
  HIGH: { color: 'warning', icon: 'mdi-chevron-up' },
  URGENT: { color: 'error', icon: 'mdi-chevron-double-up' },
}

export const changeTypeIcon: Record<PlanChangeType, string> = {
  RELEASE: 'mdi-send-check-outline',
  REORDER: 'mdi-swap-vertical',
  ADD: 'mdi-plus-circle-outline',
  REMOVE: 'mdi-minus-circle-outline',
  MOVE_LINE: 'mdi-transfer-right',
  EDIT: 'mdi-pencil-outline',
  CARRY_OVER: 'mdi-calendar-arrow-right',
}

/** Entrega según la fecha compromiso (para órdenes del ERP que aún no están en un plan) */
export function deliveryOf(dueDate: string | null, today = localDate()): Delivery | null {
  if (!dueDate) return null
  if (dueDate < today) return 'PAST_DUE'
  if (dueDate === today) return 'AT_RISK'
  return 'ON_TIME'
}

/**
 * Órdenes que se movieron de verdad al reordenar: las que quedan fuera de la subsecuencia más larga que conserva su
 * orden relativo (igual que master.moved_items). Subir una orden al inicio cuenta solo esa.
 */
export function movedItems(oldOrder: string[], newOrder: string[]): Set<string> {
  const pos = newOrder.map(id => oldOrder.indexOf(id))
  const len = pos.map(() => 1)
  const prev = pos.map(() => -1)
  let best = -1
  pos.forEach((p, i) => {
    for (let j = 0; j < i; j++) {
      if (pos[j]! < p && len[j]! + 1 > len[i]!) {
        len[i] = len[j]! + 1
        prev[i] = j
      }
    }
    if (best < 0 || len[i]! > len[best]!) best = i
  })
  const keep = new Set<string>()
  for (let i = best; i >= 0; i = prev[i]!) keep.add(newOrder[i]!)
  return new Set(newOrder.filter(id => !keep.has(id)))
}

type Translate = (key: string, params?: Record<string, unknown>) => string

/** Texto de un cambio del plan para la bitácora y los avisos de la estación */
export function describeChange(change: PlanChange, t: Translate): string {
  const d = (change.detail ?? {}) as Record<string, unknown>
  const wo = change.workOrder ?? ''
  switch (change.changeType) {
    case 'RELEASE': return t('scheduling.change.RELEASE')
    case 'REORDER': return t('scheduling.change.REORDER', { wo, from: d.from ?? '?', to: d.to ?? '?' })
    case 'ADD': return d.from_line
      ? t('scheduling.change.ADD_FROM_LINE', { wo, line: d.from_line })
      : t('scheduling.change.ADD', { wo, to: d.to ?? '?' })
    case 'REMOVE': return t('scheduling.change.REMOVE', { wo })
    case 'MOVE_LINE': return t('scheduling.change.MOVE_LINE', { wo, line: d.to_line ?? '?' })
    case 'CARRY_OVER': return t('scheduling.change.CARRY_OVER', { wo })
    case 'EDIT': {
      const parts: string[] = []
      if (Array.isArray(d.qty_planned)) parts.push(t('scheduling.change.qty', { from: d.qty_planned[0], to: d.qty_planned[1] }))
      if (Array.isArray(d.priority)) {
        parts.push(t('scheduling.change.priority', {
          from: t(`scheduling.priority.${d.priority[0]}`), to: t(`scheduling.priority.${d.priority[1]}`),
        }))
      }
      return t('scheduling.change.EDIT', { wo, what: parts.join(', ') || t('scheduling.change.note') })
    }
  }
}
