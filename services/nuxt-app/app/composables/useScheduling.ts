import { useIntervalFn } from '@vueuse/core'
import { useSessionStore } from '~/stores/session'

// Estado y acciones de Production Scheduling (docs/04).
// - Línea y fecha en la URL (?line=&date=): se puede volver a la misma vista o compartirla.
// - El plan se edita en un borrador local (arrastrar, cantidades, prioridad) y se guarda junto: en DRAFT con
//   "Guardar"; en RELEASED con "Publicar cambios" (cada cambio queda en la bitácora y llega a las estaciones).
// - Avance y bitácora se recargan cada 30 s mientras el plan está liberado.
export interface DraftOrder extends PlanOrderInput {
  /** Ya la abrió alguna estación: no se puede quitar ni mover de línea */
  started: boolean
  /** Viene de un día anterior (arrastre) */
  carried: boolean
}

const toInput = ({ started: _s, carried: _c, ...order }: DraftOrder): PlanOrderInput => order

export function useScheduling() {
  const api = useEpsApi()
  const route = useRoute()
  const router = useRouter()
  const session = useSessionStore()
  const { toast } = useAlert()
  const { $i18n } = useNuxtApp()
  const t = $i18n.t

  const lines = ref<PlanLine[]>([])
  const lineId = computed({
    get: () => String(route.query.line ?? '') || lines.value[0]?.lineId || '',
    set: line => router.replace({ query: { ...route.query, line } }),
  })
  const date = computed({
    get: () => String(route.query.date ?? '') || localDate(),
    set: value => router.replace({ query: { ...route.query, date: value } }),
  })

  const plan = ref<Plan | null>(null)
  const draft = ref<DraftOrder[]>([])
  const released = ref<ReleasedOrder[]>([])
  const progress = ref<PlanProgress[]>([])
  const changes = ref<PlanChange[]>([])
  const carryOverRows = ref<PlanProgress[]>([])

  const loading = ref(true)
  const busy = ref(false)
  const loadError = ref<EpsError | null>(null)
  /** Error de la orden de origen del ERP (no bloquea el resto de la pantalla) */
  const releasedError = ref<EpsError | null>(null)

  const status = computed<PlanStatus>(() => plan.value?.status ?? 'DRAFT')
  // Edita quien tiene scheduling.edit y la línea asignada (admin: todas)
  const canEdit = computed(() => session.can('scheduling.edit') && session.canLine(lineId.value) && status.value !== 'CLOSED')

  // Borrador vs. lo guardado: cambios sin guardar
  const savedSnapshot = ref('[]')
  const snapshot = (orders: DraftOrder[]) => JSON.stringify(orders.map(toInput))
  const dirty = computed(() => snapshot(draft.value) !== savedSnapshot.value)
  const inPlan = computed(() => new Set(draft.value.map(o => o.workOrder)))
  /** Órdenes del ERP por work order (planner code, liberación y hold para el plan) */
  const releasedByWo = computed(() => new Map(released.value.map(o => [o.workOrder, o])))
  /** Cambios de modelo (setups): cada vez que cambia el número de parte en la secuencia, más el primero */
  const setups = computed(() => draft.value.reduce((count, order, index) =>
    count + (index === 0 || draft.value[index - 1]!.partNumber !== order.partNumber ? 1 : 0), 0))
  const totalQty = computed(() => draft.value.reduce((sum, order) => sum + order.qtyPlanned, 0))

  function startedSet() {
    return new Set(progress.value.filter(row => row.orderStatus !== 'PENDING').map(row => row.workOrder))
  }

  function applyPlan(next: Plan | null) {
    plan.value = next
    const started = startedSet()
    draft.value = (next?.orders ?? []).filter(o => !o.removed).map(o => ({
      workOrder: o.workOrder, partNumber: o.partNumber, qtyPlanned: o.qtyPlanned, priority: o.priority,
      dueDate: o.dueDate, note: o.note, carriedFrom: o.carriedFrom,
      started: started.has(o.workOrder), carried: Boolean(o.carriedFrom),
    }))
    savedSnapshot.value = snapshot(draft.value)
  }

  async function loadReleased() {
    try {
      released.value = await api.getReleasedOrders(lineId.value)
      releasedError.value = null
    }
    catch (err) {
      releasedError.value = toEpsError(err)
    }
  }

  /** Avance y bitácora (lo que cambia solo mientras el plan corre) */
  async function loadLive() {
    if (!lineId.value) return
    const [nextProgress, nextChanges] = await Promise.all([
      api.getPlanProgress(date.value, lineId.value),
      plan.value ? api.getPlanChanges(plan.value.planId) : Promise.resolve([]),
    ])
    progress.value = nextProgress
    changes.value = nextChanges
    const started = startedSet()
    draft.value.forEach((order) => { order.started = started.has(order.workOrder) })
  }

  async function load() {
    loading.value = true
    try {
      if (!lines.value.length) {
        // Con líneas asignadas solo se ven esas; sin ninguna asignada se ven todas (consulta)
        const all = await api.getPlanLines()
        const mine = all.filter(line => session.canLine(line.lineId))
        lines.value = mine.length ? mine : all
      }
      if (!lineId.value) return
      const [nextPlan, nextProgress, nextCarry] = await Promise.all([
        api.getPlan(date.value, lineId.value),
        api.getPlanProgress(date.value, lineId.value),
        api.getCarryOver(date.value, lineId.value),
      ])
      progress.value = nextProgress
      carryOverRows.value = nextCarry
      applyPlan(nextPlan)
      changes.value = nextPlan ? await api.getPlanChanges(nextPlan.planId) : []
      loadError.value = null
      await loadReleased()
    }
    catch (err) {
      loadError.value = toEpsError(err)
    }
    finally {
      loading.value = false
    }
  }

  watch([lineId, date], load)
  onMounted(load)
  useIntervalFn(() => {
    if (status.value === 'RELEASED' && !busy.value) loadLive().catch(() => {})
  }, 30_000)

  // ─── Edición del borrador ────────────────────────────────────────────────────
  function fromReleased(order: ReleasedOrder): DraftOrder {
    return {
      workOrder: order.workOrder, partNumber: order.partNumber, qtyPlanned: order.qtyOpen || order.qtyOrdered,
      priority: order.dueDate && order.dueDate < localDate() ? 'HIGH' : 'NORMAL', dueDate: order.dueDate,
      note: null, carriedFrom: null, started: false, carried: false,
    }
  }

  /** Posición de inserción: antes de beforeId (al final si es null o ya no está) */
  const insertIndex = (list: DraftOrder[], beforeId: string | null) => {
    const i = beforeId ? list.findIndex(o => o.workOrder === beforeId) : -1
    return i < 0 ? list.length : i
  }

  /** Agrega órdenes del ERP antes de beforeId (al final si no se indica); ignora las que ya están o están en hold */
  function addOrders(orders: ReleasedOrder[], beforeId: string | null = null) {
    const fresh = orders.filter(o => !inPlan.value.has(o.workOrder) && !o.hold).map(fromReleased)
    draft.value.splice(insertIndex(draft.value, beforeId), 0, ...fresh)
    return fresh.length
  }

  /** Cambia cantidad, prioridad o nota de una o varias órdenes del borrador */
  function updateOrders(workOrders: string[], patch: Partial<Pick<PlanOrderInput, 'qtyPlanned' | 'priority' | 'note'>>) {
    for (const order of draft.value) {
      if (workOrders.includes(order.workOrder)) Object.assign(order, patch)
    }
  }

  /** Quita del borrador (las ya abiertas en una estación no se quitan) */
  function removeOrders(workOrders: string[]) {
    draft.value = draft.value.filter(o => o.started || !workOrders.includes(o.workOrder))
  }

  /** Nueva secuencia completa en el orden indicado (p. ej. el de la vista); las que falten quedan al final */
  function applyOrder(workOrders: string[]) {
    const byWo = new Map(draft.value.map(o => [o.workOrder, o]))
    const ordered = workOrders.map(wo => byWo.get(wo)).filter((o): o is DraftOrder => Boolean(o))
    draft.value = [...ordered, ...draft.value.filter(o => !workOrders.includes(o.workOrder))]
  }

  /** Mueve una o varias órdenes (en el orden indicado) antes de beforeId, o al final */
  function moveOrders(workOrders: string[], beforeId: string | null) {
    const byWo = new Map(draft.value.map(o => [o.workOrder, o]))
    const moving = workOrders.map(wo => byWo.get(wo)).filter((o): o is DraftOrder => Boolean(o))
    if (!moving.length) return
    const rest = draft.value.filter(o => !workOrders.includes(o.workOrder))
    rest.splice(insertIndex(rest, beforeId), 0, ...moving)
    draft.value = rest
  }

  /** Agrupa por número de parte (en el orden en que aparece cada parte) para reducir setups; las urgentes primero */
  function groupByPart() {
    const rank = (p: Priority) => ({ URGENT: 0, HIGH: 1, NORMAL: 2 })[p]
    const firstSeen = new Map<string, number>()
    draft.value.forEach((o, i) => { if (!firstSeen.has(o.partNumber)) firstSeen.set(o.partNumber, i) })
    const partRank = new Map<string, number>()
    for (const o of draft.value) {
      partRank.set(o.partNumber, Math.min(partRank.get(o.partNumber) ?? 9, rank(o.priority)))
    }
    draft.value = [...draft.value].sort((a, b) =>
      partRank.get(a.partNumber)! - partRank.get(b.partNumber)!
      || firstSeen.get(a.partNumber)! - firstSeen.get(b.partNumber)!
      || rank(a.priority) - rank(b.priority))
  }

  /** Ordena por fecha compromiso (sin fecha al final); a igual fecha, por prioridad */
  function sortByDueDate() {
    const rank = (p: Priority) => ({ URGENT: 0, HIGH: 1, NORMAL: 2 })[p]
    draft.value = [...draft.value].sort((a, b) =>
      (a.dueDate ?? '9999').localeCompare(b.dueDate ?? '9999') || rank(a.priority) - rank(b.priority))
  }

  function discard() {
    applyPlan(plan.value)
  }

  // ─── Escrituras ──────────────────────────────────────────────────────────────
  /** Ejecuta una escritura: null si salió bien (aviso breve) o el EpsError para mostrarlo en línea */
  async function run(action: () => Promise<unknown>, successText: string | (() => string)): Promise<EpsError | null> {
    busy.value = true
    try {
      await action()
      toast(typeof successText === 'function' ? successText() : successText)
      return null
    }
    catch (err) {
      return toEpsError(err)
    }
    finally {
      busy.value = false
    }
  }

  async function persist(note?: string) {
    const saved = await api.savePlan({ planDate: date.value, lineId: lineId.value, orders: draft.value.map(toInput), note })
    applyPlan(saved)
    await loadLive()
    await loadReleased()
    return saved
  }

  return {
    lines, lineId, date, plan, draft, released, progress, changes, carryOverRows,
    loading, busy, loadError, releasedError, status, canEdit, dirty, inPlan, setups, totalQty,
    releasedByWo,
    load, loadLive, addOrders, updateOrders, removeOrders, moveOrders, applyOrder, groupByPart, sortByDueDate, discard,

    /** Hold: detener órdenes liberadas (o cambiar el motivo); se recargan las liberadas para ver el estado */
    setHold: (workOrders: string[], reason: HoldReason, note: string) => run(async () => {
      await api.setOrderHold({ workOrders, reason, note: note || undefined })
      await loadReleased()
    }, t('scheduling.heldOk', { n: workOrders.length })),

    clearHold: (workOrders: string[], note: string) => run(async () => {
      await api.clearOrderHold({ workOrders, note: note || undefined })
      await loadReleased()
    }, t('scheduling.holdClearedOk', { n: workOrders.length })),

    save: (note?: string) => {
      let published: number | null = null
      return run(async () => {
        const saved = await persist(note)
        if (saved.status === 'RELEASED') published = saved.changes ?? 0
      }, () => (published === null ? t('scheduling.saved') : t('scheduling.published', { n: published })))
    },

    /** Guarda lo pendiente y libera el plan */
    release: (note?: string) => run(async () => {
      if (dirty.value || !plan.value) await persist()
      applyPlan(await api.releasePlan(plan.value!.planId, note))
      await loadLive()
    }, t('scheduling.releasedOk')),

    close: () => run(async () => {
      const closed = await api.closePlan(plan.value!.planId)
      applyPlan(closed)
      await loadLive()
    }, t('scheduling.closedOk')),

    moveToLine: (workOrder: string, toLineId: string, note: string) => run(async () => {
      const { source } = await api.movePlanOrder(plan.value!.planId, { workOrder, toLineId, note })
      applyPlan(source)
      await loadLive()
    }, t('scheduling.movedOk', { wo: workOrder, line: toLineId })),

    /** Agrega las órdenes arrastradas (todas o las indicadas) al inicio del plan de esta fecha, como urgentes */
    carryOver: (rows: PlanProgress[]) => run(async () => {
      const byPlan = new Map<string, string[]>()
      for (const row of rows) byPlan.set(row.planId, [...(byPlan.get(row.planId) ?? []), row.workOrder])
      for (const [fromPlanId, workOrders] of byPlan) {
        applyPlan(await api.carryOver({ fromPlanId, toDate: date.value, workOrders }))
      }
      carryOverRows.value = await api.getCarryOver(date.value, lineId.value)
      await loadLive()
    }, t('scheduling.carriedOk', { n: rows.length })),

    /** Secuencia sugerida por reglas (hoy devuelve la actual: el algoritmo se define después) */
    applySuggestion: () => run(async () => {
      if (!plan.value) return
      const suggested = await api.suggestSequence(plan.value.planId)
      const byWo = new Map(draft.value.map(o => [o.workOrder, o]))
      draft.value = suggested.map(s => byWo.get(s.workOrder)).filter((o): o is DraftOrder => Boolean(o))
    }, t('scheduling.suggestApplied')),
  }
}
