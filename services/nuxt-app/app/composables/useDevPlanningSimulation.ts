// SOLO MODO DESARROLLO. Production Scheduling y Dispatch simulados en memoria (docs/04 §9: mockup mientras llegan
// los planner codes y los campos reales del ERP). useEpsApi() la usa cuando el selector "Dev" simula una estación.
// - Dos líneas con planner codes de ejemplo y órdenes liberadas de ejemplo (valores en inglés, como en la base).
// - Mismas reglas que las funciones master.* / local.* (bitácora, revisión, EPS_ORDER_STARTED, cierre parcial…).
// - La estación simulada es la del selector Dev; su línea recibe el plan liberado y los avisos de cambio al instante.
// - Las demás estaciones de la línea avanzan solas para ver la matriz de avance en movimiento.
// El estado vive mientras la pestaña está abierta.
import { useDevStationStore } from '~/stores/devStation'
import { useSessionStore } from '~/stores/session'

interface SimStationOrder {
  status: StationOrderStatus
  qtyGood: number
  qtyScrap: number
  countMismatch: boolean
  offPlan: boolean
  updatedAt: number
}

const PARTS = ['PN-SIM-100', 'PN-SIM-140', 'PN-SIM-220', 'PN-SIM-310', 'PN-SIM-455']

const sim = reactive({
  plans: {} as Record<string, Plan>,
  changes: [] as PlanChange[],
  /** `${stationId}|${workOrder}` → estatus de la orden en esa estación */
  stationOrders: {} as Record<string, SimStationOrder>,
  notices: [] as (PlanNotice & { acknowledged: boolean })[],
  /** workOrder → hold vigente (master.order_hold) */
  holds: {} as Record<string, OrderHold>,
  lastTick: Date.now(),
})

function simError(statusCode: number, code: string, message: string): never {
  throw Object.assign(new Error(message), { statusCode, data: { error: { code, message } } })
}
// Copia (sin proxies reactivos) para que la pantalla no modifique el estado simulado por referencia
const delay = <T>(value: T) => new Promise<T>(resolve => setTimeout(() => resolve(JSON.parse(JSON.stringify(value)) as T), 200))
const uuid = () => newEventId()

export function useDevPlanningSimulation() {
  const devStation = useDevStationStore()
  const andonSim = useDevSimulation()
  const session = useSessionStore()

  const stationId = () => devStation.station || 'SIM-STATION-1'
  const stationLine = () => devStation.productionLine || 'SIM-L1'
  const lines = (): PlanLine[] => [
    { lineId: stationLine(), name: `${stationLine()} (sim)`, areaId: devStation.area || 'SIM', countTolerancePct: 2, plannerCodes: [`PC-${stationLine()}-A`, `PC-${stationLine()}-B`], production: true },
    { lineId: 'SIM-L2', name: 'SIM-L2 (sim)', areaId: devStation.area || 'SIM', countTolerancePct: 2, plannerCodes: ['PC-SIM-L2-A'], production: true },
  ]
  /** Estaciones de una línea en orden de proceso; la última es empaque final */
  const lineStations = (lineId: string) => [
    { stationId: lineId === stationLine() ? stationId() : `${lineId}-MOLDING-PRESS-1`, stationName: 'Molding press 1', operationId: devStation.operation || 'molding-press', isFinal: false },
    { stationId: `${lineId}-COIL-ASSEMBLY-1`, stationName: 'Coil assembly 1', operationId: 'coil-assembly', isFinal: false },
    { stationId: `${lineId}-PACKAGING-1`, stationName: 'Packaging 1', operationId: 'packaging', isFinal: true },
  ]

  /** Órdenes liberadas de ejemplo por línea: números de parte repetidos (para agrupar y reducir setups) */
  function releasedOrders(lineId: string): ReleasedOrder[] {
    const line = lines().find(l => l.lineId === lineId)
    if (!line) return []
    const seed = lineId === stationLine() ? 0 : 7
    return Array.from({ length: 14 }, (_, i) => {
      const n = 4100 + seed * 100 + i
      const qty = 150 + ((i * 37 + seed) % 9) * 50
      const workOrder = `WO-SIM-${n}`
      return {
        workOrder,
        partNumber: PARTS[(i * 3 + seed) % PARTS.length]!,
        plannerCode: line.plannerCodes[i % line.plannerCodes.length]!,
        qtyOrdered: qty,
        qtyOpen: i % 5 === 0 ? Math.round(qty * 0.6) : qty,
        dueDate: localDate((i % 9) - 2),
        releasedAt: localDate(-((i * 5 + seed) % 12) - 3),
        scheduledOn: scheduledOn(workOrder),
        // Una orden de ejemplo detenida por falta de material
        hold: sim.holds[workOrder] ?? (i === 6 && !(workOrder in heldCleared) ? { reason: 'MATERIAL' as const, note: 'Waiting for magnet wire', heldAt: new Date().toISOString(), heldBy: 'sim' } : null),
      }
    })
  }

  /** Órdenes de ejemplo cuyo hold inicial ya se liberó */
  const heldCleared: Record<string, true> = {}

  function scheduledOn(workOrder: string): string | null {
    const dates = Object.values(sim.plans)
      .filter(p => p.orders.some(o => o.workOrder === workOrder && !o.removed))
      .map(p => p.planDate)
      .sort()
    return dates.at(-1) ?? null
  }

  const planKey = (date: string, lineId: string) => `${date}|${lineId}`
  const findPlan = (planId: string) => Object.values(sim.plans).find(p => p.planId === planId)
    ?? simError(404, 'EPS_UNKNOWN_PLAN', `el plan ${planId} no existe`)

  function lockPlan(date: string, lineId: string): Plan {
    if (!lines().some(l => l.lineId === lineId)) simError(404, 'EPS_UNKNOWN_LINE', `la línea ${lineId} no existe`)
    sim.plans[planKey(date, lineId)] ??= {
      planId: uuid(), planDate: date, lineId, status: 'DRAFT', revision: 0, releasedAt: null, closedAt: null,
      note: null, updatedAt: new Date().toISOString(), orders: [],
    }
    return sim.plans[planKey(date, lineId)]!
  }

  const statusOf = (station: string, workOrder: string) => sim.stationOrders[`${station}|${workOrder}`]
  const orderStarted = (lineId: string, workOrder: string) =>
    lineStations(lineId).some(s => statusOf(s.stationId, workOrder))
  const orderCompleted = (lineId: string, workOrder: string) =>
    statusOf(lineStations(lineId).at(-1)!.stationId, workOrder)?.status === 'CLOSED'

  function log(plan: Plan, revision: number, changeType: PlanChangeType, workOrder: string | null, detail: Record<string, unknown> | null, note?: string | null) {
    sim.changes.unshift({
      eventId: uuid(), ts: new Date().toISOString(), planId: plan.planId, lineId: plan.lineId, revision, changeType,
      workOrder, detail, note: note ?? null, hostname: 'SIM-OPERATIONS', changedBy: session.user,
    })
  }

  /** "Sincronización": la estación simulada recibe al instante el plan de hoy de su línea con su aviso */
  function notifyStation(plan: Plan) {
    if (plan.lineId !== stationLine() || plan.planDate !== localDate() || plan.status === 'DRAFT') return
    const changes = sim.changes.filter(c => c.planId === plan.planId && c.revision === plan.revision)
    if (changes.length && !sim.notices.some(n => n.planId === plan.planId && n.revision === plan.revision)) {
      sim.notices.push({ noticeId: uuid(), planId: plan.planId, revision: plan.revision, receivedAt: new Date().toISOString(), changes, acknowledged: false })
    }
  }

  // ─── Scheduling ──────────────────────────────────────────────────────────────
  function savePlan(body: { planDate: string, lineId: string, orders: PlanOrderInput[], note?: string }): Plan {
    const seen = new Set<string>()
    for (const o of body.orders) {
      if (!o.workOrder?.trim() || !o.partNumber?.trim()) simError(400, 'EPS_INVALID_INPUT', 'cada orden requiere work_order y part_number')
      if (!(o.qtyPlanned > 0)) simError(400, 'EPS_INVALID_INPUT', `la cantidad de la orden ${o.workOrder} debe ser mayor que cero`)
      if (seen.has(o.workOrder)) simError(409, 'EPS_DUPLICATE_ORDER', `la orden ${o.workOrder} aparece dos veces en el plan`)
      seen.add(o.workOrder)
    }
    const plan = lockPlan(body.planDate, body.lineId)
    if (plan.status === 'CLOSED') simError(409, 'EPS_PLAN_CLOSED', 'el plan ya está cerrado')
    const released = plan.status === 'RELEASED'
    const rev = plan.revision + 1
    let changes = 0
    const current = plan.orders.filter(o => !o.removed)
    const keep = current.filter(o => seen.has(o.workOrder)).map(o => o.workOrder)
    const keepNew = body.orders.filter(o => current.some(c => c.workOrder === o.workOrder)).map(o => o.workOrder)
    const moved = movedItems(keep, keepNew)

    for (const old of current.filter(o => !seen.has(o.workOrder))) {
      if (!released) {
        plan.orders = plan.orders.filter(o => o.workOrder !== old.workOrder)
        continue
      }
      if (orderStarted(plan.lineId, old.workOrder)) simError(409, 'EPS_ORDER_STARTED', `la orden ${old.workOrder} ya se abrió en una estación; no se puede quitar`)
      old.removed = true
      log(plan, rev, 'REMOVE', old.workOrder, null, body.note)
      changes++
    }
    body.orders.forEach((input, index) => {
      const sequence = index + 1
      const old = plan.orders.find(o => o.workOrder === input.workOrder)
      if (!old || old.removed) {
        const row: PlanOrder = { ...input, sequence, removed: false, movedTo: null }
        plan.orders = [...plan.orders.filter(o => o.workOrder !== input.workOrder), row]
        if (released) {
          log(plan, rev, 'ADD', input.workOrder, { to: sequence }, body.note)
          changes++
        }
        return
      }
      if (released && moved.has(input.workOrder)) {
        log(plan, rev, 'REORDER', input.workOrder, { from: old.sequence, to: sequence }, body.note)
        changes++
      }
      if (released && (old.qtyPlanned !== input.qtyPlanned || old.priority !== input.priority || (old.note ?? null) !== (input.note ?? null))) {
        log(plan, rev, 'EDIT', input.workOrder, {
          ...(old.qtyPlanned !== input.qtyPlanned ? { qty_planned: [old.qtyPlanned, input.qtyPlanned] } : {}),
          ...(old.priority !== input.priority ? { priority: [old.priority, input.priority] } : {}),
        }, body.note)
        changes++
      }
      Object.assign(old, { ...input, sequence })
    })
    plan.orders.sort((a, b) => Number(a.removed) - Number(b.removed) || a.sequence - b.sequence)
    if (released && changes) plan.revision = rev
    if (!released && body.note !== undefined) plan.note = body.note || null
    plan.updatedAt = new Date().toISOString()
    notifyStation(plan)
    return { ...plan, changes }
  }

  function releasePlan(planId: string, note?: string): Plan {
    const plan = findPlan(planId)
    if (plan.status !== 'DRAFT') simError(409, 'EPS_PLAN_NOT_DRAFT', `el plan ya está ${plan.status}`)
    if (!plan.orders.some(o => !o.removed)) simError(409, 'EPS_PLAN_EMPTY', 'el plan no tiene órdenes')
    Object.assign(plan, { status: 'RELEASED', releasedAt: new Date().toISOString(), revision: plan.revision + 1 })
    log(plan, plan.revision, 'RELEASE', null, null, note)
    notifyStation(plan)
    return plan
  }

  function movePlanOrder(planId: string, body: { workOrder: string, toLineId: string, note: string }) {
    if (!body.note?.trim()) simError(400, 'EPS_NOTE_REQUIRED', 'mover una orden a otra línea requiere una nota')
    const plan = findPlan(planId)
    if (plan.status === 'CLOSED') simError(409, 'EPS_PLAN_CLOSED', 'el plan ya está cerrado')
    const order = plan.orders.find(o => o.workOrder === body.workOrder && !o.removed)
      ?? simError(404, 'EPS_UNKNOWN_ORDER', `la orden ${body.workOrder} no está en el plan`)
    if (orderStarted(plan.lineId, order.workOrder)) simError(409, 'EPS_ORDER_STARTED', `la orden ${order.workOrder} ya se abrió en una estación; no se puede mover`)
    const target = lockPlan(plan.planDate, body.toLineId)
    if (target.status === 'CLOSED') simError(409, 'EPS_PLAN_CLOSED', 'el plan destino ya está cerrado')
    const sequence = target.orders.filter(o => !o.removed).length + 1
    target.orders = [...target.orders.filter(o => o.workOrder !== order.workOrder), { ...order, sequence, removed: false, movedTo: null }]
    Object.assign(order, { removed: true, movedTo: body.toLineId })
    if (plan.status === 'RELEASED') {
      plan.revision++
      log(plan, plan.revision, 'MOVE_LINE', order.workOrder, { to_line: body.toLineId }, body.note)
      notifyStation(plan)
    }
    if (target.status === 'RELEASED') {
      target.revision++
      log(target, target.revision, 'ADD', order.workOrder, { to: sequence, from_line: plan.lineId }, body.note)
      notifyStation(target)
    }
    return { source: plan, target }
  }

  function closePlan(planId: string): Plan {
    const plan = findPlan(planId)
    if (plan.status !== 'RELEASED') simError(409, 'EPS_PLAN_NOT_RELEASED', `solo se cierra un plan liberado (está ${plan.status})`)
    const carried = plan.orders.filter(o => !o.removed && !orderCompleted(plan.lineId, o.workOrder)).map(o => o.workOrder)
    Object.assign(plan, { status: 'CLOSED', closedAt: new Date().toISOString(), revision: plan.revision + 1 })
    carried.forEach(wo => log(plan, plan.revision, 'CARRY_OVER', wo, null))
    return { ...plan, carriedOver: carried }
  }

  function progressRows(plan: Plan): PlanProgress[] {
    tick()
    return plan.orders.filter(o => !o.removed).map((o) => {
      const completed = orderCompleted(plan.lineId, o.workOrder)
      const today = localDate()
      return {
        planId: plan.planId, planDate: plan.planDate, lineId: plan.lineId, planStatus: plan.status, revision: plan.revision,
        workOrder: o.workOrder, partNumber: o.partNumber, sequence: o.sequence, qtyPlanned: o.qtyPlanned,
        priority: o.priority, dueDate: o.dueDate, carriedFrom: o.carriedFrom, note: o.note,
        orderStatus: completed ? 'COMPLETED' : plan.status === 'CLOSED' ? 'CARRIED_OVER' : orderStarted(plan.lineId, o.workOrder) ? 'IN_PROGRESS' : 'PENDING',
        delivery: !o.dueDate ? null : completed ? 'ON_TIME' : o.dueDate < today ? 'PAST_DUE' : o.dueDate === today ? 'AT_RISK' : 'ON_TIME',
        stations: lineStations(plan.lineId).map((s) => {
          const st = statusOf(s.stationId, o.workOrder)
          return {
            ...s, status: st?.status ?? null, offPlan: st?.offPlan ?? null, countMismatch: st?.countMismatch ?? false,
            qtyGood: st?.qtyGood ?? null, qtyScrap: st?.qtyScrap ?? null, updatedAt: st ? new Date(st.updatedAt).toISOString() : null,
          }
        }),
      }
    })
  }

  /** Las estaciones que no son la simulada avanzan solas sobre los planes liberados de hoy */
  function tick() {
    const steps = Math.floor((Date.now() - sim.lastTick) / 5000)
    if (steps < 1) return
    sim.lastTick += steps * 5000
    for (const plan of Object.values(sim.plans)) {
      if (plan.status !== 'RELEASED' || plan.planDate !== localDate()) continue
      lineStations(plan.lineId).forEach((station, index) => {
        if (station.stationId === stationId()) return
        const order = plan.orders.filter(o => !o.removed).find(o => statusOf(station.stationId, o.workOrder)?.status !== 'CLOSED')
        if (!order) return
        // Las estaciones posteriores esperan a que la anterior lleve piezas (one-piece flow con desfase); la estación
        // simulada solo avanza cuando el operador abre la orden en Dispatch, así que no frena a las demás
        const previous = index === 0 ? null : lineStations(plan.lineId)[index - 1]!
        const upstream = previous && previous.stationId !== stationId() ? statusOf(previous.stationId, order.workOrder) : null
        if (previous && previous.stationId !== stationId() && !(upstream && upstream.qtyGood > 0)) return
        const key = `${station.stationId}|${order.workOrder}`
        const st = sim.stationOrders[key] ??= { status: 'IN_PROGRESS', qtyGood: 0, qtyScrap: 0, countMismatch: false, offPlan: false, updatedAt: Date.now() }
        const limit = upstream ? upstream.qtyGood : order.qtyPlanned
        st.qtyGood = Math.min(limit, order.qtyPlanned, st.qtyGood + steps * Math.ceil(order.qtyPlanned / 40))
        st.qtyScrap += steps % 3 === 0 ? 1 : 0
        st.updatedAt = Date.now()
        if (st.qtyGood >= order.qtyPlanned) st.status = 'CLOSED'
      })
    }
  }

  function carryOverRows(date: string, lineId: string): PlanProgress[] {
    return Object.values(sim.plans)
      .filter(p => p.lineId === lineId && p.planDate < date && p.status === 'CLOSED')
      .flatMap(p => progressRows(p))
      .filter(r => r.orderStatus === 'CARRIED_OVER' && !Object.values(sim.plans).some(p =>
        p.planDate > r.planDate && p.orders.some(o => o.workOrder === r.workOrder && !o.removed)))
  }

  function carryOver(body: { fromPlanId: string, toDate: string, workOrders?: string[] }): Plan {
    const from = findPlan(body.fromPlanId)
    if (from.status !== 'CLOSED') simError(409, 'EPS_PLAN_NOT_CLOSED', 'primero se cierra el plan de origen')
    const target = lockPlan(body.toDate, from.lineId)
    const existing = target.orders.filter(o => !o.removed)
    const carried = from.orders
      .filter(o => !o.removed && (!body.workOrders?.length || body.workOrders.includes(o.workOrder)))
      .filter(o => !orderCompleted(from.lineId, o.workOrder) && !existing.some(e => e.workOrder === o.workOrder))
      .map(o => ({ ...o, priority: 'URGENT' as Priority, carriedFrom: from.planId }))
    return savePlan({ planDate: body.toDate, lineId: from.lineId, orders: [...carried, ...existing] })
  }

  // ─── Dispatch (estación simulada) ────────────────────────────────────────────
  async function queue(): Promise<DispatchQueue> {
    const overview = await andonSim.getOverview()
    const plan = sim.plans[planKey(localDate(), stationLine())]
    const visible = plan && plan.status !== 'DRAFT' ? plan : null
    const orders: DispatchQueueOrder[] = (visible?.orders ?? []).filter(o => !o.removed).map((o) => {
      const st = statusOf(stationId(), o.workOrder)
      return {
        workOrder: o.workOrder, partNumber: o.partNumber, sequence: o.sequence, qtyPlanned: o.qtyPlanned,
        priority: o.priority, dueDate: o.dueDate, carriedFrom: o.carriedFrom, note: o.note, offPlan: false,
        stationStatus: st?.status ?? null, qtyGood: overview.workOrder === o.workOrder ? overview.woGood : st?.qtyGood ?? null,
        qtyScrap: overview.workOrder === o.workOrder ? overview.woScrap : st?.qtyScrap ?? null,
        countMismatch: st?.countMismatch ?? null, active: overview.workOrder === o.workOrder,
      }
    })
    if (overview.workOrder && !orders.some(o => o.workOrder === overview.workOrder)) {
      orders.push({
        workOrder: overview.workOrder, partNumber: overview.partNumber ?? '', sequence: null, qtyPlanned: overview.qtyOrdered,
        priority: 'NORMAL', dueDate: null, carriedFrom: null, note: null, offPlan: true,
        stationStatus: statusOf(stationId(), overview.workOrder)?.status ?? 'IN_PROGRESS',
        qtyGood: overview.woGood, qtyScrap: overview.woScrap, countMismatch: null, active: true,
      })
    }
    return {
      planId: visible?.planId ?? null, planDate: visible?.planDate ?? null, planStatus: visible?.status ?? null,
      revision: visible?.revision ?? null, syncedAt: visible ? new Date().toISOString() : null, pendingEvents: 0,
      lastSentAt: new Date().toISOString(), orders,
      notices: sim.notices.filter(n => !n.acknowledged).map(({ acknowledged: _a, ...n }) => n),
    }
  }

  async function closeActive(report: CloseReport): Promise<CloseResult> {
    const overview = await andonSim.getOverview()
    if (!overview.workOrder) simError(409, 'EPS_NO_ACTIVE_WO', 'no hay orden activa')
    if (!(report.qtyGood >= 0)) simError(400, 'EPS_CLOSE_QTY_REQUIRED', 'capture las piezas buenas (y scrap) de la orden')
    if (report.status === 'CLOSED_PARTIAL' && !report.note?.trim()) simError(400, 'EPS_REASON_REQUIRED', 'el cierre parcial requiere un motivo')
    const counted = overview.woCycles > 0 ? overview.woGood : null
    const countMismatch = counted !== null && Math.abs(report.qtyGood - counted) > Math.max(counted, 1) * 0.02
    const inPlan = Boolean(sim.plans[planKey(localDate(), stationLine())]?.orders.some(o => o.workOrder === overview.workOrder))
    sim.stationOrders[`${stationId()}|${overview.workOrder}`] = {
      status: report.status, qtyGood: report.qtyGood, qtyScrap: report.qtyScrap, countMismatch, offPlan: !inPlan, updatedAt: Date.now(),
    }
    await andonSim.endWorkOrder(report.note)
    return { eventId: uuid(), workOrder: overview.workOrder, status: report.status, qtyGood: report.qtyGood, qtyCounted: counted, countMismatch }
  }

  return {
    getPlanLines: () => delay(lines()),
    getReleasedOrders: (lineId: string) => delay(releasedOrders(lineId)),
    getPlan: (date: string, lineId: string) => delay(sim.plans[planKey(date, lineId)] ?? null),
    setOrderHold(body: { workOrders: string[], reason: HoldReason, note?: string }) {
      if (!body.workOrders.length) simError(400, 'EPS_INVALID_INPUT', 'no se indicaron órdenes')
      if (body.reason === 'OTHER' && !body.note?.trim()) simError(400, 'EPS_NOTE_REQUIRED', 'el motivo "otro" requiere una nota')
      for (const wo of body.workOrders) {
        sim.holds[wo] = { reason: body.reason, note: body.note?.trim() || null, heldAt: new Date().toISOString(), heldBy: session.user ?? 'sim' }
      }
      return delay({ workOrders: body.workOrders })
    },
    clearOrderHold(body: { workOrders: string[] }) {
      sim.holds = Object.fromEntries(Object.entries(sim.holds).filter(([wo]) => !body.workOrders.includes(wo)))
      for (const wo of body.workOrders) heldCleared[wo] = true
      return delay({ workOrders: body.workOrders })
    },
    savePlan: (body: { planDate: string, lineId: string, orders: PlanOrderInput[], note?: string }) => delay(savePlan(body)),
    releasePlan: (planId: string, body: { note?: string }) => delay(releasePlan(planId, body.note)),
    movePlanOrder: (planId: string, body: { workOrder: string, toLineId: string, note: string }) => delay(movePlanOrder(planId, body)),
    closePlan: (planId: string) => delay(closePlan(planId)),
    suggestSequence: (planId: string) => delay(findPlan(planId).orders.filter(o => !o.removed).map(({ sequence: _s, removed: _r, movedTo: _m, ...o }) => o)),
    getPlanChanges: (planId: string) => delay(sim.changes.filter(c => c.planId === planId)),
    getPlanProgress: (date: string, lineId: string) => {
      const plan = sim.plans[planKey(date, lineId)]
      return delay(plan ? progressRows(plan) : [])
    },
    getCarryOver: (date: string, lineId: string) => delay(carryOverRows(date, lineId)),
    carryOver: (body: { fromPlanId: string, toDate: string, workOrders?: string[] }) => delay(carryOver(body)),

    getDispatchQueue: async () => delay(await queue()),
    async openDispatch(body: { workOrder: string, partNumber: string, qty?: number, previous?: CloseReport }): Promise<OpenDispatchResult> {
      const overview = await andonSim.getOverview()
      if (overview.workOrder === body.workOrder) simError(409, 'EPS_WO_ALREADY_ACTIVE', `la orden ${body.workOrder} ya está abierta`)
      let previous: CloseResult | null = null
      if (overview.workOrder) {
        if (!body.previous) simError(400, 'EPS_CLOSE_QTY_REQUIRED', `capture las piezas de la orden activa ${overview.workOrder} antes de abrir otra`)
        previous = await closeActive(body.previous)
      }
      const planOrder = sim.plans[planKey(localDate(), stationLine())]?.orders.find(o => o.workOrder === body.workOrder && !o.removed)
      await andonSim.startWorkOrder({ workOrder: body.workOrder, partNumber: body.partNumber, qty: body.qty ?? planOrder?.qtyPlanned })
      sim.stationOrders[`${stationId()}|${body.workOrder}`] = {
        status: 'IN_PROGRESS', qtyGood: 0, qtyScrap: 0, countMismatch: false, offPlan: !planOrder, updatedAt: Date.now(),
      }
      return delay({ eventId: uuid(), workOrder: body.workOrder, offPlan: !planOrder, planId: planOrder ? sim.plans[planKey(localDate(), stationLine())]!.planId : null, bomAvailable: true, previous })
    },
    closeDispatch: async (report: CloseReport) => delay(await closeActive(report)),
    async pauseDispatch(body: { paused: boolean }) {
      const overview = await andonSim.getOverview()
      if (!overview.workOrder) simError(409, 'EPS_NO_ACTIVE_WO', 'no hay orden activa')
      const key = `${stationId()}|${overview.workOrder}`
      const next: StationOrderStatus = body.paused ? 'PAUSED' : 'IN_PROGRESS'
      const st = sim.stationOrders[key] ??= { status: 'IN_PROGRESS', qtyGood: 0, qtyScrap: 0, countMismatch: false, offPlan: true, updatedAt: Date.now() }
      if (st.status === next) simError(409, 'EPS_INVALID_STATE', `la orden ya está ${next}`)
      st.status = next
      return delay<EventOk>({ eventId: uuid() })
    },
    ackNotice(noticeId: string) {
      const notice = sim.notices.find(n => n.noticeId === noticeId)
      if (notice) notice.acknowledged = true
      return delay({ noticeId, acknowledged: Boolean(notice) })
    },
  }
}
