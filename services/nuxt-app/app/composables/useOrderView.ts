// Vista de una lista de órdenes en Scheduling: búsqueda, filtros, agrupación y orden. Las dos tarjetas (liberadas del
// ERP y plan del día) usan la misma lógica con su propio estado (independientes).
//   const view = useOrderView(() => rows, { search: '', filters: {...}, group: [], sort: [{ key: 'dueDate', desc: false }], ... })
//   view.items → lista plana para dibujar: encabezados de grupo (con su nivel, anidados hasta 3) y órdenes
// group: claves de agrupado en orden de nivel ([] = sin agrupar; p. ej. ['dueDate', 'partNumber']).
// 'sequence' conserva el orden recibido (la secuencia del plan).

export type ViewStatus = 'AVAILABLE' | 'IN_PLAN' | 'SCHEDULED' | 'ON_HOLD' | PlanOrderStatus
export type ViewSortKey = 'sequence' | 'dueDate' | 'releasedAt' | 'workOrder' | 'partNumber' | 'qty' | 'status' | 'priority'
export type ViewGroupKey = 'dueDate' | 'releasedAt' | 'delivery' | 'partNumber' | 'plannerCode' | 'status' | 'hold' | 'priority'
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
  /** Niveles de agrupado (máximo MAX_GROUP_LEVELS) */
  group: ViewGroupKey[]
  /** Niveles de orden (máximo MAX_SORT_LEVELS); 'sequence' va solo */
  sort: ViewSortLevel[]
  /**
   * Ordenar también los grupos con los niveles de orden: cada grupo se ordena por su primera orden (p. ej. por fecha
   * compromiso ascendente, primero el grupo con la fecha más cercana al límite); por cantidad, por el total del grupo.
   */
  sortGroups?: boolean
  /** Filtro de fecha: qué fecha y rango (YYYY-MM-DD, extremos incluidos; null = abierto) */
  dateField: ViewDateField
  dateFrom: string | null
  dateTo: string | null
}

export type ViewDateField = 'dueDate' | 'releasedAt'
export interface ViewSortLevel {
  key: ViewSortKey
  desc: boolean
}
export const MAX_SORT_LEVELS = 3

export const MAX_GROUP_LEVELS = 3

/** Encabezado de grupo en la lista plana */
export interface ViewGroupItem<T> {
  kind: 'group'
  /** Único en la lista: ruta de claves (data-id "group:…") */
  id: string
  depth: number
  field: ViewGroupKey
  key: string
  label: string
  /** Ícono de entrega del grupo (fechas y entrega) */
  delivery: Delivery | null
  /** Todas las órdenes del grupo, incluidas las de sus subgrupos (en el orden en que se ven) */
  orders: T[]
  qty: number
  /** Colapsado: no se dibujan sus subgrupos ni órdenes; el encabezado muestra el resumen */
  collapsed: boolean
  summary: { parts: number, firstDue: string | null, pastDue: number, held: number }
}
export interface ViewOrderItem<T> {
  kind: 'order'
  id: string
  /** Niveles de grupo que la contienen (sangría) */
  depth: number
  order: T
}
export type ViewItem<T> = ViewGroupItem<T> | ViewOrderItem<T>

const STATUS_RANK: Record<ViewStatus, number> = {
  ON_HOLD: 0, IN_PROGRESS: 1, CARRIED_OVER: 2, PENDING: 3, AVAILABLE: 4, IN_PLAN: 5, SCHEDULED: 6, COMPLETED: 7,
}
const PRIORITY_RANK: Record<Priority, number> = { URGENT: 0, HIGH: 1, NORMAL: 2 }
const DELIVERY_RANK: Record<DeliveryFilter, number> = { PAST_DUE: 0, AT_RISK: 1, ON_TIME: 2, NONE: 3 }

/** Cantidad de filtros activos (para el contador del botón) */
export const activeFilterCount = (s: OrderViewState) =>
  s.status.length + s.delivery.length + s.plannerCodes.length + (s.dateFrom || s.dateTo ? 1 : 0)

export function useOrderView<T>(rows: () => { item: T, view: ViewOrder }[], initial: OrderViewState) {
  const { t } = useI18n()
  const state = ref<OrderViewState>({ ...initial })
  const today = localDate()

  const deliveryKey = (o: ViewOrder): DeliveryFilter => deliveryOf(o.dueDate, today) ?? 'NONE'

  /** Compara por un nivel de orden */
  function compareBy(level: ViewSortLevel, a: ViewOrder, b: ViewOrder, ia: number, ib: number): number {
    const dir = level.desc ? -1 : 1
    // Fechas vacías siempre al final
    const byDate = (x: string | null, y: string | null) => (x === y ? 0 : !x ? 1 : !y ? -1 : dir * x.localeCompare(y))
    switch (level.key) {
      case 'sequence': return dir * (ia - ib)
      case 'dueDate': return byDate(a.dueDate, b.dueDate)
      case 'releasedAt': return byDate(a.releasedAt, b.releasedAt)
      case 'qty': return dir * (a.qty - b.qty)
      case 'status': return dir * (STATUS_RANK[a.status] - STATUS_RANK[b.status])
      case 'priority': return dir * (PRIORITY_RANK[a.priority ?? 'NORMAL'] - PRIORITY_RANK[b.priority ?? 'NORMAL'])
      default: return dir * a[level.key].localeCompare(b[level.key], undefined, { numeric: true })
    }
  }
  /** Niveles en orden; empate final por la secuencia recibida */
  function compare(a: ViewOrder, b: ViewOrder, ia: number, ib: number) {
    for (const level of state.value.sort.slice(0, MAX_SORT_LEVELS)) {
      const r = compareBy(level, a, b, ia, ib)
      if (r) return r
    }
    return ia - ib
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
        if (s.dateFrom || s.dateTo) {
          const d = o[s.dateField]
          if (!d || (s.dateFrom && d < s.dateFrom) || (s.dateTo && d > s.dateTo)) return false
        }
        return !q || o.workOrder.toLowerCase().includes(q) || o.partNumber.toLowerCase().includes(q)
      })
      .sort((a, b) => compare(a.view, b.view, a.index, b.index))
  })

  function groupOf(o: ViewOrder, g: ViewGroupKey): { key: string, label: string, rank: number | string, delivery: Delivery | null } {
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

  type Row = { item: T, view: ViewOrder, index: number }
  /** El primer nivel de orden es la secuencia (ascendente): los grupos siguen la secuencia */
  const bySequence = computed(() => state.value.sort[0]?.key === 'sequence' && !state.value.sort[0]!.desc)
  /** Los grupos siguen los niveles de orden (opción del menú Ordenar) */
  const sortsGroups = computed(() => Boolean(state.value.sortGroups) && !bySequence.value && state.value.sort.length > 0)
  /**
   * Agrupa un nivel y ordena los grupos: en secuencia, por su primera orden en la secuencia (cada grupo es un bloque que
   * se puede mover); si no, parte y planner code primero los de más piezas, y los demás por su rango natural.
   */
  function bucket(rows: Row[], g: ViewGroupKey) {
    const map = new Map<string, { info: ReturnType<typeof groupOf>, rows: Row[], qty: number }>()
    for (const row of rows) {
      const info = groupOf(row.view, g)
      let b = map.get(info.key)
      if (!b) {
        b = { info, rows: [], qty: 0 }
        map.set(info.key, b)
      }
      b.rows.push(row)
      b.qty += row.view.qty
    }
    const list = [...map.values()]
    if (bySequence.value) return list.sort((a, b) => Math.min(...a.rows.map(r => r.index)) - Math.min(...b.rows.map(r => r.index)))
    if (sortsGroups.value) {
      // Las filas ya vienen ordenadas: la primera de cada grupo es su representante
      return list.sort((a, b) => {
        for (const level of state.value.sort.slice(0, MAX_SORT_LEVELS)) {
          const r = level.key === 'qty'
            ? (level.desc ? -1 : 1) * (a.qty - b.qty)
            : compareBy(level, a.rows[0]!.view, b.rows[0]!.view, a.rows[0]!.index, b.rows[0]!.index)
          if (r) return r
        }
        return a.rows[0]!.index - b.rows[0]!.index
      })
    }
    if (g === 'partNumber' || g === 'plannerCode') return list.sort((a, b) => b.qty - a.qty || a.info.key.localeCompare(b.info.key))
    return list.sort((a, b) => (typeof a.info.rank === 'number' && typeof b.info.rank === 'number'
      ? a.info.rank - b.info.rank
      : String(a.info.rank).localeCompare(String(b.info.rank))))
  }

  /** Grupos colapsados (por id); se conservan al cambiar filtros mientras el grupo exista */
  const collapsed = ref(new Set<string>())
  function toggleCollapse(id: string) {
    const next = new Set(collapsed.value)
    if (next.has(id)) next.delete(id)
    else next.add(id)
    collapsed.value = next
  }

  function summaryOf(rows: Row[]) {
    const dues = rows.map(r => r.view.dueDate).filter((d): d is string => Boolean(d)).sort()
    return {
      parts: new Set(rows.map(r => r.view.partNumber)).size,
      firstDue: dues[0] ?? null,
      pastDue: rows.filter(r => deliveryKey(r.view) === 'PAST_DUE').length,
      held: rows.filter(r => r.view.hold).length,
    }
  }

  function build(rows: Row[], levels: ViewGroupKey[], depth: number, path: string, expandAll = false): ViewItem<T>[] {
    if (!levels.length) return rows.map(r => ({ kind: 'order', id: (r.item as { workOrder?: string }).workOrder ?? r.view.workOrder, depth, order: r.item }))
    const [g, ...rest] = levels
    const out: ViewItem<T>[] = []
    for (const b of bucket(rows, g!)) {
      const id = `group:${path}|${g}=${b.info.key}`
      const children = build(b.rows, rest, depth + 1, id, expandAll)
      const isCollapsed = !expandAll && collapsed.value.has(id)
      out.push({
        kind: 'group', id, depth, field: g!, key: b.info.key, label: b.info.label, delivery: b.info.delivery,
        orders: children.filter((c): c is ViewOrderItem<T> => c.kind === 'order').map(c => c.order), qty: b.qty,
        collapsed: isCollapsed, summary: summaryOf(b.rows),
      })
      if (!isCollapsed) out.push(...children)
    }
    return out
  }

  /** Lista plana para dibujar: encabezados (anidados) y órdenes */
  const items = computed<ViewItem<T>[]>(() =>
    build(visible.value, state.value.group.slice(0, MAX_GROUP_LEVELS), 0, ''))

  /** Ítems visibles en el orden en que se ven */
  const visibleItems = computed(() => visible.value.map(r => r.item))
  /** La vista muestra la secuencia tal cual (sin agrupar ni reordenar): se puede reordenar arrastrando */
  const isSequence = computed(() => !state.value.group.length
    && (!state.value.sort.length || (state.value.sort[0]!.key === 'sequence' && !state.value.sort[0]!.desc)))

  /**
   * Orden completo como se ve (grupos y niveles de orden, sin importar lo colapsado); las órdenes que los filtros
   * ocultan van al final en su orden original. Sirve para convertir la vista en la secuencia del plan.
   */
  const displayOrder = computed(() => {
    const shown = build(visible.value, state.value.group.slice(0, MAX_GROUP_LEVELS), 0, '', true)
      .filter((i): i is ViewOrderItem<T> => i.kind === 'order').map(i => i.order)
    const seen = new Set(shown)
    return [...shown, ...rows().map(r => r.item).filter(item => !seen.has(item))]
  })

  /** Colapsar o expandir todos los grupos de primer nivel */
  const groupIds = computed(() => items.value.filter(i => i.kind === 'group').map(i => i.id))
  function collapseAll(value: boolean) {
    collapsed.value = value ? new Set(groupIds.value) : new Set()
  }

  return { state, items, visibleItems, displayOrder, isSequence, bySequence, toggleCollapse, collapseAll }
}
