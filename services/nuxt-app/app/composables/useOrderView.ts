// Vista de una lista de órdenes en Scheduling: búsqueda, filtros, agrupación y orden. Las dos tarjetas (liberadas del
// ERP y plan del día) usan la misma lógica con su propio estado (independientes).
//   const view = useOrderView(() => rows, { search: '', filters: {...}, group: 'none', sort: 'dueDate', desc: false })
//   view.groups → [{ key, label, delivery, orders, qty }]  (un solo grupo sin título si group = 'none')
// 'sequence' conserva el orden recibido (la secuencia del plan).

export type ViewStatus = 'AVAILABLE' | 'IN_PLAN' | 'SCHEDULED' | 'ON_HOLD' | PlanOrderStatus
export type ViewSortKey = 'sequence' | 'dueDate' | 'releasedAt' | 'workOrder' | 'partNumber' | 'qty' | 'status' | 'priority'
export type ViewGroupKey = 'none' | 'dueDate' | 'releasedAt' | 'delivery' | 'partNumber' | 'plannerCode' | 'status' | 'hold' | 'priority'
export type DeliveryFilter = Delivery | 'NONE'

export interface ViewOrder {
  workOrder: string
  partNumber: string
  plannerCode: string | null
  dueDate: string | null
  releasedAt: string | null
  qty: number
  status: ViewStatus
  hold: OrderHold | null
  priority: Priority | null
}

export interface OrderViewState {
  search: string
  /** Vacío = todos */
  status: ViewStatus[]
  delivery: DeliveryFilter[]
  plannerCodes: string[]
  group: ViewGroupKey
  sort: ViewSortKey
  desc: boolean
}

export interface ViewGroup<T> {
  key: string
  label: string
  /** Ícono de entrega del grupo (fechas y entrega) */
  delivery: Delivery | null
  orders: T[]
  qty: number
}

const STATUS_RANK: Record<ViewStatus, number> = {
  ON_HOLD: 0, IN_PROGRESS: 1, CARRIED_OVER: 2, PENDING: 3, AVAILABLE: 4, IN_PLAN: 5, SCHEDULED: 6, COMPLETED: 7,
}
const PRIORITY_RANK: Record<Priority, number> = { URGENT: 0, HIGH: 1, NORMAL: 2 }
const DELIVERY_RANK: Record<DeliveryFilter, number> = { PAST_DUE: 0, AT_RISK: 1, ON_TIME: 2, NONE: 3 }

/** Cantidad de filtros activos (para el contador del botón) */
export const activeFilterCount = (s: OrderViewState) =>
  s.status.length + s.delivery.length + s.plannerCodes.length

export function useOrderView<T>(rows: () => { item: T, view: ViewOrder }[], initial: OrderViewState) {
  const { t } = useI18n()
  const state = ref<OrderViewState>({ ...initial })
  const today = localDate()

  const deliveryKey = (o: ViewOrder): DeliveryFilter => deliveryOf(o.dueDate, today) ?? 'NONE'

  function compare(a: ViewOrder, b: ViewOrder, ia: number, ib: number) {
    const s = state.value
    const dir = s.desc ? -1 : 1
    // Fechas vacías siempre al final
    const byDate = (x: string | null, y: string | null) => (x === y ? 0 : !x ? 1 : !y ? -1 : dir * x.localeCompare(y))
    const primary = (): number => {
      switch (s.sort) {
        case 'sequence': return dir * (ia - ib)
        case 'dueDate': return byDate(a.dueDate, b.dueDate)
        case 'releasedAt': return byDate(a.releasedAt, b.releasedAt)
        case 'qty': return dir * (a.qty - b.qty)
        case 'status': return dir * (STATUS_RANK[a.status] - STATUS_RANK[b.status])
        case 'priority': return dir * (PRIORITY_RANK[a.priority ?? 'NORMAL'] - PRIORITY_RANK[b.priority ?? 'NORMAL'])
        default: return dir * a[s.sort].localeCompare(b[s.sort], undefined, { numeric: true })
      }
    }
    return primary() || a.workOrder.localeCompare(b.workOrder, undefined, { numeric: true })
  }

  const visible = computed(() => {
    const s = state.value
    const q = s.search.trim().toLowerCase()
    return rows()
      .map((row, index) => ({ ...row, index }))
      .filter(({ view: o }) => {
        if (s.status.length && !s.status.includes(o.status)) return false
        if (s.delivery.length && !s.delivery.includes(deliveryKey(o))) return false
        if (s.plannerCodes.length && !s.plannerCodes.includes(o.plannerCode ?? '')) return false
        return !q || o.workOrder.toLowerCase().includes(q) || o.partNumber.toLowerCase().includes(q)
      })
      .sort((a, b) => compare(a.view, b.view, a.index, b.index))
  })

  function groupOf(o: ViewOrder): { key: string, label: string, rank: number | string, delivery: Delivery | null } {
    const g = state.value.group
    const delivery = deliveryOf(o.dueDate, today)
    switch (g) {
      case 'dueDate':
        return { key: o.dueDate ?? '', label: o.dueDate ? formatPlanDate(o.dueDate) : t('scheduling.noDueDate'), rank: o.dueDate ?? '9999', delivery }
      case 'releasedAt':
        return { key: o.releasedAt ?? '', label: o.releasedAt ? formatPlanDate(o.releasedAt) : t('scheduling.noReleaseDate'), rank: o.releasedAt ?? '9999', delivery: null }
      case 'delivery': {
        const k = deliveryKey(o)
        return { key: k, label: t(k === 'NONE' ? 'scheduling.noDueDate' : `scheduling.delivery.${k}`), rank: DELIVERY_RANK[k], delivery }
      }
      case 'status':
        return { key: o.status, label: t(`scheduling.viewStatus.${o.status}`), rank: STATUS_RANK[o.status], delivery: null }
      case 'hold':
        return o.hold
          ? { key: o.hold.reason, label: t(`scheduling.holdReason.${o.hold.reason}`), rank: o.hold.reason, delivery: null }
          : { key: 'NONE', label: t('scheduling.notOnHold'), rank: '~', delivery: null }
      case 'priority': {
        const p = o.priority ?? 'NORMAL'
        return { key: p, label: t(`scheduling.priority.${p}`), rank: PRIORITY_RANK[p], delivery: null }
      }
      case 'partNumber':
      case 'plannerCode':
        return { key: o[g] ?? '', label: o[g] ?? '—', rank: 0, delivery: null }
      default:
        return { key: 'all', label: '', rank: 0, delivery: null }
    }
  }

  const groups = computed<ViewGroup<T>[]>(() => {
    const g = state.value.group
    const map = new Map<string, ViewGroup<T> & { rank: number | string }>()
    for (const { item, view } of visible.value) {
      const info = groupOf(view)
      let group = map.get(info.key)
      if (!group) {
        group = { key: info.key, label: info.label, delivery: info.delivery, rank: info.rank, orders: [], qty: 0 }
        map.set(info.key, group)
      }
      group.orders.push(item)
      group.qty += view.qty
    }
    const list = [...map.values()]
    if (g === 'partNumber' || g === 'plannerCode') {
      // Primero los grupos con más piezas (más producción sin cambio de modelo)
      list.sort((a, b) => b.qty - a.qty || a.key.localeCompare(b.key))
    }
    else if (g !== 'none') {
      list.sort((a, b) => (typeof a.rank === 'number' && typeof b.rank === 'number'
        ? a.rank - b.rank
        : String(a.rank).localeCompare(String(b.rank))))
    }
    return list
  })

  /** Ítems visibles en el orden en que se ven */
  const visibleItems = computed(() => groups.value.flatMap(g => g.orders))
  /** La vista muestra la secuencia tal cual (sin agrupar ni reordenar): se puede reordenar arrastrando */
  const isSequence = computed(() => state.value.sort === 'sequence' && state.value.group === 'none' && !state.value.desc)

  return { state, groups, visibleItems, isSequence }
}
