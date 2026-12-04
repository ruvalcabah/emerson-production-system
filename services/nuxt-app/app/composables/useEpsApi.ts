// Cliente del contrato Node-RED ↔ frontend (public/openapi/node-red.yaml, /help/api).
// La estación y el hostname los pone Node-RED desde su entorno: aquí nunca se mandan.
//   const api = useEpsApi()
//   const overview = await api.getOverview()
//   try { await api.recordScrap({ qty: 2 }) } catch (error) { const { message } = toEpsError(error) }

import { useSessionStore } from '~/stores/session'

/** Error normalizado para mostrar al operador */
export interface EpsError {
  /** EPS_* de la base/flujo, o uno del frontend: EPS_ENDPOINT_MISSING, EPS_NODE_RED_UNAVAILABLE, EPS_INTERNAL */
  code: string
  message: string
  status?: number
}

interface FetchErrorLike {
  statusCode?: number
  status?: number
  data?: unknown
  message?: string
}

function isEpsErrorBody(data: unknown): data is EpsErrorBody {
  return typeof data === 'object' && data !== null && 'error' in data
    && typeof (data as EpsErrorBody).error?.code === 'string'
}

/** Convierte cualquier error de $fetch en un EpsError con mensaje legible */
export function toEpsError(error: unknown): EpsError {
  const err = (error ?? {}) as FetchErrorLike
  const status = err.statusCode ?? err.status
  if (isEpsErrorBody(err.data)) {
    return { code: err.data.error.code, message: err.data.error.message, status }
  }
  // Errores del servidor de Nuxt (createError): el cuerpo EPS viene dentro de data
  const nested = (err.data as { data?: unknown } | undefined)?.data
  if (isEpsErrorBody(nested)) {
    return { code: nested.error.code, message: nested.error.message, status }
  }
  // 404 sin cuerpo EPS: Node-RED responde "Cannot GET ..." cuando ningún flujo atiende la ruta
  if (status === 404) {
    return { code: 'EPS_ENDPOINT_MISSING', message: 'El flujo de Node-RED aún no expone este endpoint.', status }
  }
  // Sin respuesta o error del proxy: Node-RED caído o reiniciando
  if (!status || status === 502 || status === 503 || status === 504) {
    return { code: 'EPS_NODE_RED_UNAVAILABLE', message: 'Node-RED no responde. Revise que el servicio esté en línea.', status }
  }
  return { code: 'EPS_INTERNAL', message: err.message || `Error inesperado (HTTP ${status}).`, status }
}

/**
 * uuid v4 para idempotencia (un reintento con el mismo eventId no duplica el registro).
 * No usa crypto.randomUUID(): solo existe en contextos seguros (https o localhost) y la app se abre por
 * http://<EPS_HOSTNAME>; crypto.getRandomValues sí está disponible ahí.
 */
export function newEventId(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  bytes[6] = (bytes[6]! & 0x0F) | 0x40 // versión 4
  bytes[8] = (bytes[8]! & 0x3F) | 0x80 // variante RFC 4122
  const hex = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('')
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`
}

export function useEpsApi() {
  const { nodeRedFetch } = useNodeRed()
  const timeout = 10_000

  const get = <T>(path: string, query?: Record<string, string>) =>
    nodeRedFetch<T>(query ? `${path}?${new URLSearchParams(query)}` : path, { timeout })
  const post = <T>(path: string, body?: object) =>
    nodeRedFetch<T>(path, { method: 'POST', body: body ?? {}, timeout })
  const put = <T>(path: string, body: object) => nodeRedFetch<T>(path, { method: 'PUT', body, timeout })

  // Solo en desarrollo: con el selector "Dev" simulando una estación, todo menos el BOM lo contesta la estación
  // simulada (useDevSimulation). Se decide en cada llamada: activar o quitar la simulación no requiere recargar.
  const { isSimulated } = useStation()
  const sim = import.meta.dev ? useDevSimulation() : null
  const planSim = import.meta.dev ? useDevPlanningSimulation() : null
  const moldSim = import.meta.dev ? useDevMoldSimulation() : null
  const simulated = () => Boolean(sim && isSimulated.value)
  const session = useSessionStore()
  /** Usuario de la sesión para la bitácora del plan */
  const by = () => session.user ?? undefined

  return {
    /** BOM de una orden (Node-RED/ERP). En simulación: el BOM real de ejemplo local (.dev-data, fuera de git) */
    getBom: (workOrder: string) => (simulated() ? sim!.getBom(workOrder) : get<Bom>(`/api/bom/${encodeURIComponent(workOrder)}`)),
    /** Componentes del visor de un número de parte final (en simulación, en memoria) */
    getBomWatch: (endItem: string) => (simulated() ? sim!.getBomWatch(endItem) : get<BomWatch>(`/api/bom/watch/${encodeURIComponent(endItem)}`)),
    /** Guarda la lista completa (admin) */
    saveBomWatch: (endItem: string, items: BomWatchItem[]) => (simulated()
      ? sim!.saveBomWatch(endItem, items)
      : nodeRedFetch<BomWatch>(`/api/bom/watch/${encodeURIComponent(endItem)}`, { method: 'PUT', body: { items }, timeout })),
    /** Copia del BOM de la orden activa */
    getActiveBom: () => (simulated() ? sim!.getActiveBom() : get<ActiveBom | null>('/api/andon/bom')),
    getOverview: () => (simulated() ? sim!.getOverview() : get<StationOverview>('/api/station/overview')),
    getMold: () => (simulated() ? sim!.getMold() : get<MoldStatus | null>('/api/andon/mold')),
    /** Catálogo de moldes para montar (catálogo local de la estación) */
    getMoldCatalog: () => (simulated() ? moldSim!.getMoldCatalog() : get<MoldCatalogItem[]>('/api/andon/molds')),

    startWorkOrder: (body: { workOrder: string, partNumber: string, qty?: number }) =>
      (simulated() ? sim!.startWorkOrder(body) : post<StartWorkOrderResult>('/api/andon/work-order/start', body)),
    endWorkOrder: (reason?: string) =>
      (simulated() ? sim!.endWorkOrder(reason) : post<EventOk>('/api/andon/work-order/end', { reason })),

    mountMold: (moldId: string, reason?: string) =>
      (simulated() ? sim!.mountMold(moldId, reason) : post<EventOk>('/api/andon/mold/mount', { moldId, reason })),
    unmountMold: (reason?: string) =>
      (simulated() ? sim!.unmountMold(reason) : post<EventOk>('/api/andon/mold/unmount', { reason })),
    setCavity: (cavityNo: number, body: { active: boolean, reason?: CavityReason, note?: string }) =>
      (simulated() ? sim!.setCavity(cavityNo, body) : post<EventOk>(`/api/andon/mold/cavities/${cavityNo}`, body)),

    recordScrap: (body: ScrapInput) =>
      (simulated() ? sim!.recordScrap(body) : post<ScrapResult>('/api/andon/scrap', body)),
    /** Códigos de scrap (ICC-8.7-03) y datos de la línea de la estación */
    getScrapContext: () => (simulated() ? sim!.getScrapContext() : get<ScrapContext | null>('/api/andon/scrap-codes')),

    // ─── Production Scheduling (Node-RED de Operations) ─────────────────────────
    getPlanLines: () => (simulated() ? planSim!.getPlanLines() : get<PlanLine[]>('/api/scheduling/lines')),
    getReleasedOrders: (lineId: string) =>
      (simulated() ? planSim!.getReleasedOrders(lineId) : get<ReleasedOrder[]>('/api/scheduling/released-orders', { lineId })),
    getPlan: (date: string, lineId: string) =>
      (simulated() ? planSim!.getPlan(date, lineId) : get<Plan | null>('/api/scheduling/plan', { date, lineId })),
    /** Pone en hold (detiene) órdenes liberadas; con otro motivo, lo cambia */
    setOrderHold: (body: { workOrders: string[], reason: HoldReason, note?: string }) =>
      (simulated() ? planSim!.setOrderHold(body) : post<{ workOrders: string[] }>('/api/scheduling/hold', { ...body, changedBy: by() })),
    /** Libera el hold de las órdenes */
    clearOrderHold: (body: { workOrders: string[], note?: string }) =>
      (simulated() ? planSim!.clearOrderHold(body) : post<{ workOrders: string[] }>('/api/scheduling/hold/clear', { ...body, changedBy: by() })),
    /** Guarda la lista completa en el orden de la secuencia */
    savePlan: (body: { planDate: string, lineId: string, orders: PlanOrderInput[], note?: string }) =>
      (simulated() ? planSim!.savePlan(body) : put<Plan>('/api/scheduling/plan', { ...body, changedBy: by() })),
    releasePlan: (planId: string, note?: string) =>
      (simulated() ? planSim!.releasePlan(planId, { note }) : post<Plan>(`/api/scheduling/plan/${planId}/release`, { note, changedBy: by() })),
    movePlanOrder: (planId: string, body: { workOrder: string, toLineId: string, note: string }) =>
      (simulated()
        ? planSim!.movePlanOrder(planId, body)
        : post<{ source: Plan, target: Plan }>(`/api/scheduling/plan/${planId}/move`, { ...body, changedBy: by() })),
    closePlan: (planId: string) =>
      (simulated() ? planSim!.closePlan(planId) : post<Plan>(`/api/scheduling/plan/${planId}/close`, { changedBy: by() })),
    suggestSequence: (planId: string) =>
      (simulated() ? planSim!.suggestSequence(planId) : get<PlanOrderInput[]>(`/api/scheduling/plan/${planId}/suggest`)),
    getPlanChanges: (planId: string) =>
      (simulated() ? planSim!.getPlanChanges(planId) : get<PlanChange[]>(`/api/scheduling/plan/${planId}/changes`)),
    getPlanProgress: (date: string, lineId: string) =>
      (simulated() ? planSim!.getPlanProgress(date, lineId) : get<PlanProgress[]>('/api/scheduling/progress', { date, lineId })),
    getCarryOver: (date: string, lineId: string) =>
      (simulated() ? planSim!.getCarryOver(date, lineId) : get<PlanProgress[]>('/api/scheduling/carry-over', { date, lineId })),
    carryOver: (body: { fromPlanId: string, toDate: string, workOrders?: string[] }) =>
      (simulated() ? planSim!.carryOver(body) : post<Plan>('/api/scheduling/carry-over', { ...body, changedBy: by() })),

    // ─── Production Dispatch (Node-RED de la estación) ──────────────────────────
    getDispatchQueue: () => (simulated() ? planSim!.getDispatchQueue() : get<DispatchQueue>('/api/dispatch/queue')),
    /** Con otra orden activa, previous (piezas de la anterior) es obligatorio */
    openDispatch: (body: { workOrder: string, partNumber: string, qty?: number, previous?: CloseReport }) =>
      (simulated() ? planSim!.openDispatch(body) : post<OpenDispatchResult>('/api/dispatch/open', body)),
    closeDispatch: (report: CloseReport) =>
      (simulated() ? planSim!.closeDispatch(report) : post<CloseResult>('/api/dispatch/close', report)),
    pauseDispatch: (paused: boolean, note?: string) =>
      (simulated() ? planSim!.pauseDispatch({ paused }) : post<EventOk>('/api/dispatch/pause', { paused, note })),
    ackPlanNotice: (noticeId: string) =>
      (simulated() ? planSim!.ackNotice(noticeId) : post<unknown>(`/api/dispatch/notices/${noticeId}/ack`)),

    // ─── Mold Inventory Control (Node-RED de la estación de supervisión) ─────────
    getMoldInventory: () => (simulated() ? moldSim!.getMoldInventory() : get<MoldInventoryItem[]>('/api/molds/inventory')),
    getMoldRacks: () => (simulated() ? moldSim!.getMoldRacks() : get<MoldRack[]>('/api/molds/racks')),
    getMoldHistory: (moldId: string) =>
      (simulated() ? moldSim!.getMoldHistory(moldId) : get<MoldHistoryEntry[]>(`/api/molds/${encodeURIComponent(moldId)}/history`)),
    setMoldStatus: (moldId: string, change: MoldStatusChange) =>
      (simulated()
        ? moldSim!.setMoldStatus(moldId, change)
        : post<MoldInventoryItem>(`/api/molds/${encodeURIComponent(moldId)}/status`, { ...change, changedBy: by() })),
    /** Aviso al montar en la prensa (Node-RED lo pide a Supervisión; null si no responde) */
    getMoldNotice: (moldId: string) =>
      (simulated() ? moldSim!.getMoldNotice(moldId) : get<MoldMountNotice | null>(`/api/andon/mold/notice/${encodeURIComponent(moldId)}`)),
  }
}
