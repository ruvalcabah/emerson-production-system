// SOLO MODO DESARROLLO. Estación simulada en memoria para revisar la interfaz sin flujos de Node-RED:
// useEpsApi() la usa en lugar de Node-RED cuando el selector "Dev" simula una estación (stores/devStation).
// - Producción viva: un ciclo cada 45 s desde el montaje del molde; scrap, orden y cavidades editables.
// - Mismas reglas que las funciones de la base (EPS_WO_ALREADY_ACTIVE, EPS_REASON_REQUIRED…), con el mismo formato
//   de error del contrato, para probar los mensajes.
// - NO simula el ERP: el BOM siempre se consulta a Node-RED (CLAUDE.md: sin mocks del MSSQL/ERP).
// El estado vive mientras la pestaña está abierta; al recargar empieza de nuevo.
import { useDevStationStore } from '~/stores/devStation'

const CYCLE_MS = 45_000
const HOUR = 3_600_000

interface SimState {
  workOrder: string | null
  partNumber: string | null
  qtyOrdered: number | null
  woStartedAt: number | null
  moldId: string | null
  moldMountedAt: number | null
  cavityCount: number
  cavities: Record<number, { reason: CavityReason, changedAt: number }>
  woCycles: number
  woPieces: number
  woScrap: number
  shiftCycles: number
  shiftPieces: number
  shiftScrap: number
  moldCycles: number
  /** Totalizador de Node-RED de la prensa y su valor al montar */
  totalizer: number
  counterStart: number
  /** Último momento en que se acumularon los ciclos transcurridos */
  lastFlush: number
}

function initialState(): SimState {
  const now = Date.now()
  return {
    workOrder: 'WO-SIM-0001',
    partNumber: 'PN-SIM-100',
    qtyOrdered: 2400,
    woStartedAt: now - 3 * HOUR,
    moldId: 'MOLD-SIM-08',
    moldMountedAt: now - 4 * HOUR,
    cavityCount: 8,
    cavities: { 3: { reason: 'QUALITY', changedAt: now - 2 * HOUR } },
    woCycles: 236,
    woPieces: 1712,
    woScrap: 17,
    shiftCycles: 371,
    shiftPieces: 2733,
    shiftScrap: 26,
    moldCycles: 318,
    totalizer: 52_318,
    counterStart: 52_000,
    lastFlush: now,
  }
}

const state = reactive<SimState>(initialState())

// BOM real de ejemplo (servidor de Nuxt, solo desarrollo; archivo local fuera de git). Si existe, la orden activa
// simulada usa su end item y el BOM de Andon y del módulo BOM sale de ahí.
interface SampleBom { meta: Record<string, unknown> | null, rows: Record<string, unknown>[] }
let samplePromise: Promise<SampleBom | null> | null = null
function loadSample() {
  // Respuesta sin filas (p. ej. la ruta aún no existe y responde HTML): sin ejemplo
  samplePromise ??= $fetch<SampleBom>('/api/dev/sample-bom')
    .then(s => (s && Array.isArray(s.rows) && s.rows.length ? s : null))
    .catch(() => null)
  return samplePromise
}
const sampleEndItem = (s: SampleBom) => String(s.rows.find(r => Number(r.LEVEL) === 1)?.ASSEMBLY_ITEM ?? s.rows[0]?.ITEM_NUMBER ?? '')
/** Visor de componentes simulado (master.bom_watch) */
const simWatch: Record<string, BomWatchItem[]> = {}

/** Turno simulado de 9 h que contiene la hora actual (inicia en la hora en punto, 5 h antes) */
function simShift() {
  const start = new Date()
  start.setMinutes(0, 0, 0)
  start.setHours(start.getHours() - 5)
  return { start, end: new Date(start.getTime() + 9 * HOUR) }
}

const activeCavities = () => state.cavityCount - Object.keys(state.cavities).length

/** Acumula los ciclos que "ocurrieron" desde la última vez (solo con molde montado) */
function flush() {
  const now = Date.now()
  if (state.moldId) {
    const cycles = Math.floor((now - state.lastFlush) / CYCLE_MS)
    if (cycles > 0) {
      const pieces = cycles * activeCavities()
      state.moldCycles += cycles
      state.totalizer += cycles
      state.shiftCycles += cycles
      state.shiftPieces += pieces
      if (state.workOrder) {
        state.woCycles += cycles
        state.woPieces += pieces
      }
      state.lastFlush += cycles * CYCLE_MS
    }
  }
  else {
    state.lastFlush = now
  }
}

function simError(statusCode: number, code: string, message: string): never {
  // Misma forma que un error de $fetch con cuerpo EPS (lo interpreta toEpsError)
  throw Object.assign(new Error(message), { statusCode, data: { error: { code, message } } })
}

const delay = <T>(value: T) => new Promise<T>(resolve => setTimeout(() => resolve(value), 250))
const iso = (ms: number | null) => (ms === null ? null : new Date(ms).toISOString())

export function useDevSimulation() {
  const devStation = useDevStationStore()

  function overview(): StationOverview {
    flush()
    const shift = simShift()
    return {
      stationId: devStation.station || 'SIM-STATION-1',
      // Datos en inglés como en la base (la interfaz indica la simulación con el botón Dev)
      stationName: devStation.station || 'SIM-STATION-1',
      areaId: devStation.area || null,
      lineId: devStation.productionLine || null,
      cellId: null,
      operationId: devStation.operation || null,
      workOrder: state.workOrder,
      partNumber: state.partNumber,
      qtyOrdered: state.qtyOrdered,
      woStartedAt: iso(state.woStartedAt),
      moldId: state.moldId,
      moldMountedAt: iso(state.moldMountedAt),
      cavityCount: state.moldId ? state.cavityCount : null,
      activeCavities: state.moldId ? activeCavities() : null,
      woCycles: state.workOrder ? state.woCycles : 0,
      woPieces: state.workOrder ? state.woPieces : 0,
      woScrap: state.workOrder ? state.woScrap : 0,
      woGood: state.workOrder ? state.woPieces - state.woScrap : 0,
      shiftId: 'SIM-T1',
      shiftName: 'Simulated shift',
      shiftStartsAt: shift.start.toISOString(),
      shiftEndsAt: shift.end.toISOString(),
      shiftCycles: state.shiftCycles,
      shiftPieces: state.shiftPieces,
      shiftScrap: state.shiftScrap,
      shiftGood: state.shiftPieces - state.shiftScrap,
    }
  }

  function mold(): MoldStatus | null {
    flush()
    if (!state.moldId || state.moldMountedAt === null) return null
    return {
      moldId: state.moldId,
      moldMountedAt: iso(state.moldMountedAt)!,
      cavityCount: state.cavityCount,
      activeCavities: activeCavities(),
      cavities: Array.from({ length: state.cavityCount }, (_, index) => {
        const off = state.cavities[index + 1]
        return { cavityNo: index + 1, active: !off, reason: off?.reason ?? null, changedAt: iso(off?.changedAt ?? null) }
      }),
      cyclesSinceMount: state.moldCycles,
      baseCycleCount: 125_000,
      counterStart: state.counterStart,
      counterNow: state.totalizer,
      counterStatus: state.totalizer - state.counterStart === state.moldCycles ? 'OK' : 'CYCLE_MISMATCH',
    }
  }

  const ok = () => delay<EventOk>({ eventId: newEventId() })

  // La orden de ejemplo genérica pasa a ser la del BOM real (antes de la primera respuesta)
  async function ready() {
    const sample = await loadSample()
    const endItem = sample && sampleEndItem(sample)
    if (endItem && state.partNumber === 'PN-SIM-100') Object.assign(state, { workOrder: `SIM-${endItem}`, partNumber: endItem })
  }
  async function sampleBom(workOrder: string, endItem?: string | null) {
    const sample = await loadSample()
    if (!sample) return null
    return {
      workOrder,
      endItem: endItem ?? sampleEndItem(sample),
      fetchedAt: new Date().toISOString(),
      lines: bomLinesFromErpRows(sample.rows),
      payload: { meta: sample.meta, rows: sample.rows },
    }
  }

  return {
    /** BOM de una orden: el de ejemplo (cualquier orden), o EPS_WO_NOT_FOUND si no hay archivo */
    async getBom(workOrder: string): Promise<Bom> {
      const bom = await sampleBom(workOrder)
      if (!bom) simError(404, 'EPS_WO_NOT_FOUND', `la orden ${workOrder} no existe (simulación sin BOM de ejemplo)`)
      return delay(bom)
    },
    /** Copia del BOM de la orden activa */
    async getActiveBom(): Promise<ActiveBom | null> {
      await ready()
      if (!state.workOrder) return delay(null)
      const bom = await sampleBom(state.workOrder, state.partNumber)
      return delay(bom ? { ...bom, endItem: bom.endItem!, qtyOrdered: state.qtyOrdered } : null)
    },
    /** Visor: lo guardado en la simulación; para el end item de ejemplo, de inicio todos sus materiales */
    async getBomWatch(endItem: string): Promise<BomWatch> {
      const sample = await loadSample()
      const defaults = sample && sampleEndItem(sample) === endItem
        ? bomMaterials(bomLinesFromErpRows(sample.rows)).map(m => ({ componentItem: m.componentItem, label: null }))
        : []
      return delay({ endItem, items: simWatch[endItem] ?? defaults })
    },
    saveBomWatch(endItem: string, items: BomWatchItem[]) {
      simWatch[endItem] = items
      return delay<BomWatch>({ endItem, items })
    },
    getOverview: () => ready().then(() => delay(overview())),
    getMold: () => ready().then(() => delay(mold())),

    startWorkOrder(body: { workOrder: string, partNumber: string, qty?: number }): Promise<StartWorkOrderResult> {
      flush()
      if (state.workOrder) simError(409, 'EPS_WO_ALREADY_ACTIVE', `ya hay una orden activa (${state.workOrder}); ciérrela primero`)
      Object.assign(state, {
        workOrder: body.workOrder, partNumber: body.partNumber, qtyOrdered: body.qty ?? null, woStartedAt: Date.now(),
        woCycles: 0, woPieces: 0, woScrap: 0,
      })
      return delay({ eventId: newEventId(), bomSnapshotId: null, bomAvailable: true })
    },
    endWorkOrder(_reason?: string) {
      flush()
      if (!state.workOrder) simError(409, 'EPS_NO_ACTIVE_WO', 'no hay orden activa')
      Object.assign(state, { workOrder: null, partNumber: null, qtyOrdered: null, woStartedAt: null })
      return ok()
    },
    mountMold(moldId: string, _reason?: string) {
      flush()
      if (state.moldId) simError(409, 'EPS_MOLD_ALREADY_MOUNTED', `ya está montado el molde ${state.moldId}; desmóntelo primero`)
      Object.assign(state, { moldId, moldMountedAt: Date.now(), moldCycles: 0, cavities: {}, lastFlush: Date.now(), counterStart: state.totalizer })
      return ok()
    },
    unmountMold(reason?: string) {
      flush()
      if (!state.moldId) simError(409, 'EPS_NO_MOLD_MOUNTED', 'no hay molde montado')
      if (state.workOrder && !reason?.trim()) {
        simError(400, 'EPS_REASON_REQUIRED', `la orden ${state.workOrder} está activa; indique el motivo para desmontar el molde`)
      }
      Object.assign(state, { moldId: null, moldMountedAt: null })
      return ok()
    },
    setCavity(cavityNo: number, body: { active: boolean, reason?: CavityReason, note?: string }) {
      flush()
      if (!state.moldId) simError(409, 'EPS_NO_MOLD_MOUNTED', 'no hay molde montado')
      if (cavityNo < 1 || cavityNo > state.cavityCount) {
        simError(400, 'EPS_INVALID_CAVITY', `la cavidad ${cavityNo} no existe (el molde tiene ${state.cavityCount} cavidades)`)
      }
      if (body.active) {
        const { [cavityNo]: _removed, ...rest } = state.cavities
        state.cavities = rest
      }
      else {
        if (!body.reason) simError(400, 'EPS_INVALID_REASON', 'para desactivar una cavidad el motivo debe ser QUALITY, MAINTENANCE u OTHER')
        state.cavities = { ...state.cavities, [cavityNo]: { reason: body.reason, changedAt: Date.now() } }
      }
      return ok()
    },
    getScrapContext: (): Promise<ScrapContext> => delay({
      catalog: 'COILS', areaCode: 'CO', lineLetter: 'B', lineId: devStation.productionLine || null,
      categories: ['COILS:MOLDING', 'ADDITIONAL'], oracleOperation: 200,
      // Costo estándar de ejemplo del end item (el real lo consulta Node-RED en el ERP al activar la orden)
      unitStdCost: state.workOrder ? 12.5 : null, qualityThreshold: 100,
      // Ejemplo reducido (los reales vienen de master.scrap_code)
      codes: [
        { code: '8', description: 'Cable dañado', category: 'COILS:MOLDING' },
        { code: '13', description: 'Huecos', category: 'COILS:MOLDING' },
        { code: '16', description: 'Burbujas', category: 'COILS:MOLDING' },
        { code: '23', description: 'Coil con epóxico incompleto', category: 'COILS:MOLDING' },
        { code: '29', description: 'Porosidad', category: 'COILS:MOLDING' },
        { code: '86', description: 'Merma', category: 'ADDITIONAL' },
        { code: '87', description: 'Purga', category: 'ADDITIONAL' },
        { code: '99', description: 'Crack en moldeo', category: 'ADDITIONAL' },
        { code: '102', description: 'Fallo de equipo', category: 'ADDITIONAL' },
        { code: '2', description: 'Bobina dañada', category: 'COILS:ASSEMBLY' },
        { code: '34', description: 'Circuito abierto', category: 'COILS:FINALS' },
      ],
    }),
    recordScrap(body: ScrapInput) {
      flush()
      if (!state.workOrder) simError(409, 'EPS_NO_ACTIVE_WO', 'no hay orden activa para registrar scrap')
      if (!(body.qty > 0)) simError(400, 'EPS_INVALID_INPUT', 'la cantidad de scrap debe ser mayor que cero')
      state.woScrap += body.qty
      state.shiftScrap += body.qty
      const oracleReference = body.scrapCode && body.cardFolio ? `CO${body.cardFolio}-${body.scrapCode}-B` : null
      const scrapValue = Math.round(body.qty * 12.5 * 100) / 100
      return delay<ScrapResult>({ eventId: newEventId(), oracleReference, scrapValue, qualityReview: scrapValue >= 100 })
    },
  }
}
