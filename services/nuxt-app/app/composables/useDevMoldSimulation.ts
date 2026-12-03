// SOLO MODO DESARROLLO. Mold Inventory Control simulado en memoria (racks y moldes de ejemplo mientras llegan los
// reales, docs/05 §7). useEpsApi() lo usa cuando el selector "Dev" simula una estación.
// - Mismas reglas que master.set_mold_status (lugar habitual, posición libre, nota fuera de lugar, molde montado).
// - El molde montado en la estación simulada (useDevSimulation) aparece MOUNTED; al desmontarlo, UNMOUNTED.
// Valores en inglés, como en la base. El estado vive mientras la pestaña está abierta.
import { useDevStationStore } from '~/stores/devStation'
import { useSessionStore } from '~/stores/session'

interface SimMold {
  moldId: string
  description: string
  cavityCount: number
  baseCycles: number
  pmInterval: number | null
  home: [string, number, number] | null
  status: MoldStatusValue
  location: [string, number, number] | null
  stationId: string | null
  runCycles: number
  sincePm: number
  mismatches: number
  disabled: DisabledCavity[]
  history: MoldHistoryEntry[]
  statusNote: string | null
  statusAt: number | null
}

const HOUR = 3_600_000
const racks: MoldRack[] = [
  { rackId: 'R01', name: 'Rack 01', levels: 4, positions: 5, x: 0, y: 0, rotation: 0 },
  { rackId: 'R02', name: 'Rack 02', levels: 4, positions: 5, x: 6, y: 0, rotation: 0 },
  { rackId: 'R03', name: 'Rack 03', levels: 3, positions: 4, x: 0, y: 5, rotation: 0 },
]

function seed(): SimMold[] {
  const now = Date.now()
  const molds: SimMold[] = Array.from({ length: 16 }, (_, i) => {
    const n = String(i + 1).padStart(2, '0')
    const rack = racks[i % 2]!
    const home: [string, number, number] = [rack.rackId, Math.floor(i / 2 / rack.positions) % rack.levels + 1, (Math.floor(i / 2) % rack.positions) + 1]
    const pmInterval = i % 5 === 4 ? null : 150_000
    return {
      moldId: `MOLD-SIM-${n}`, description: `Sample mold ${n}`, cavityCount: [2, 4, 8][i % 3]!,
      baseCycles: 80_000 + i * 9_000, pmInterval, home, status: 'IN_STORAGE', location: home, stationId: null,
      runCycles: 1_000 + i * 700, sincePm: pmInterval ? Math.round(pmInterval * [0.2, 0.5, 0.93, 1.05][i % 4]!) : 0,
      mismatches: 0, disabled: [], history: [], statusNote: null, statusAt: now - (i + 1) * 24 * HOUR,
    }
  })
  const by = (n: number) => molds[n - 1]!
  Object.assign(by(3), { status: 'IN_MAINTENANCE', location: null, statusNote: 'Preventive maintenance' })
  Object.assign(by(5), { status: 'OUT_OF_SERVICE', location: null, statusNote: 'Cracked insert' })
  Object.assign(by(11), { status: 'IN_REPAIR', location: null, statusNote: 'Ejector pin replacement' })
  Object.assign(by(6), { location: ['R03', 1, 2], statusNote: 'Home slot blocked by forklift work' })
  Object.assign(by(12), { status: 'UNMOUNTED', location: null, stationId: null, mismatches: 1 })
  Object.assign(by(2), { status: 'MOUNTED', location: null, stationId: 'COILS-M6-MOLDING-PRESS-2' })
  by(2).disabled = [{ cavityNo: 2, active: false, reason: 'QUALITY', note: 'Flash on parting line', stationId: 'COILS-M6-MOLDING-PRESS-2', changedAt: new Date(now - 5 * HOUR).toISOString() }]
  by(7).disabled = [{ cavityNo: 4, active: false, reason: 'MAINTENANCE', note: null, stationId: 'COILS-M6-MOLDING-PRESS-1', changedAt: new Date(now - 30 * HOUR).toISOString() }]
  for (const mold of molds) {
    mold.history = [{ kind: 'RUN', ts: new Date(now - 48 * HOUR).toISOString(), data: {
      stationId: 'COILS-M6-MOLDING-PRESS-1', mountedAt: new Date(now - 48 * HOUR).toISOString(),
      unmountedAt: new Date(now - 40 * HOUR).toISOString(), counterStart: 52_000, counterEnd: 52_000 + mold.runCycles,
      cycles: mold.runCycles - mold.mismatches * 3, reconciliation: mold.mismatches ? 'CYCLE_MISMATCH' : 'OK',
    } }]
  }
  // MOLD-SIM-08 es el que la estación simulada tiene montado al empezar (useDevSimulation): syncMounted lo marca
  return molds
}

const sim = reactive({ molds: seed(), lastMounted: null as string | null })

function simError(statusCode: number, code: string, message: string): never {
  throw Object.assign(new Error(message), { statusCode, data: { error: { code, message } } })
}
const delay = <T>(value: T) => new Promise<T>(resolve => setTimeout(() => resolve(JSON.parse(JSON.stringify(value)) as T), 200))

export function useDevMoldSimulation() {
  const devStation = useDevStationStore()
  const andonSim = useDevSimulation()
  const session = useSessionStore()
  const stationId = () => devStation.station || 'SIM-STATION-1'

  /** El molde montado en la estación simulada manda sobre el estado guardado */
  async function syncMounted() {
    const overview = await andonSim.getOverview()
    const mounted = overview.moldId
    if (sim.lastMounted && sim.lastMounted !== mounted) {
      const prev = sim.molds.find(m => m.moldId === sim.lastMounted)
      if (prev) Object.assign(prev, { status: 'UNMOUNTED', stationId: null, location: null })
    }
    if (mounted) {
      const mold = sim.molds.find(m => m.moldId === mounted)
      if (mold) Object.assign(mold, { status: 'MOUNTED', stationId: stationId(), location: null })
    }
    sim.lastMounted = mounted
  }

  function item(m: SimMold): MoldInventoryItem {
    const total = m.baseCycles + m.runCycles
    const alert: PmAlert = !m.pmInterval ? 'OK' : m.sincePm >= m.pmInterval ? 'OVERDUE' : m.sincePm >= m.pmInterval * 0.9 ? 'DUE_SOON' : 'OK'
    const loc = m.status === 'IN_STORAGE' ? m.location : null
    return {
      moldId: m.moldId, description: m.description, cavityCount: m.cavityCount, enabled: true, status: m.status,
      stationId: m.status === 'MOUNTED' ? m.stationId : null, mountedAt: m.status === 'MOUNTED' ? new Date(Date.now() - 6 * HOUR).toISOString() : null,
      rackId: loc?.[0] ?? null, level: loc?.[1] ?? null, position: loc?.[2] ?? null,
      homeRack: m.home?.[0] ?? null, homeLevel: m.home?.[1] ?? null, homePosition: m.home?.[2] ?? null,
      outOfPlace: Boolean(loc && m.home && loc.join('-') !== m.home.join('-')),
      totalCycles: total, cyclesSincePm: m.sincePm, pmIntervalCycles: m.pmInterval, pmAlert: alert,
      activeCavities: m.cavityCount - m.disabled.length, disabledCavities: m.disabled, mismatches: m.mismatches,
      lastActivity: m.statusAt ? new Date(m.statusAt).toISOString() : null, statusNote: m.statusNote,
      statusAt: m.statusAt ? new Date(m.statusAt).toISOString() : null, statusBy: null,
    }
  }

  function find(moldId: string) {
    return sim.molds.find(m => m.moldId === moldId) ?? simError(404, 'EPS_UNKNOWN_MOLD', `el molde ${moldId} no existe en el catálogo`)
  }

  function setStatus(moldId: string, change: MoldStatusChange): MoldInventoryItem {
    const mold = find(moldId)
    if (mold.status === 'MOUNTED') simError(409, 'EPS_MOLD_MOUNTED', `el molde ${moldId} está montado; desmóntelo primero en su prensa`)
    let location: [string, number, number] | null = null
    if (change.status === 'IN_STORAGE') {
      location = change.rackId ? [change.rackId, change.level ?? 0, change.position ?? 0] : mold.home
      if (!location) simError(400, 'EPS_LOCATION_REQUIRED', `el molde ${moldId} no tiene lugar habitual; indique rack, nivel y posición`)
      const rack = racks.find(r => r.rackId === location![0])
      if (!rack || location[1] < 1 || location[1] > rack.levels || location[2] < 1 || location[2] > rack.positions) {
        simError(400, 'EPS_INVALID_LOCATION', `la posición ${location.join('-')} no existe`)
      }
      if (location.join('-') !== mold.home?.join('-') && !change.note?.trim()) {
        simError(400, 'EPS_NOTE_REQUIRED', 'el molde no va a su lugar habitual; indique el motivo')
      }
      const owner = sim.molds.find(m => m !== mold && m.status === 'IN_STORAGE' && m.location?.join('-') === location!.join('-'))
      if (owner) simError(409, 'EPS_POSITION_TAKEN', `en ${location.join('-')} está el molde ${owner.moldId}`)
    }
    Object.assign(mold, { status: change.status, location, stationId: null, statusNote: change.note?.trim() || null, statusAt: Date.now() })
    if (change.resetsPm) mold.sincePm = 0
    mold.history.unshift({ kind: 'STATUS', ts: new Date().toISOString(), data: {
      status: change.status, rackId: location?.[0] ?? null, level: location?.[1] ?? null, position: location?.[2] ?? null,
      maintenance: change.maintenance ?? null, resetsPm: Boolean(change.resetsPm), note: change.note ?? null, changedBy: session.user,
    } })
    return item(mold)
  }

  return {
    async getMoldInventory() {
      await syncMounted()
      return delay(sim.molds.map(item))
    },
    getMoldRacks: () => delay(racks),
    getMoldCatalog: () => delay(sim.molds.map(m => ({ moldId: m.moldId, description: m.description, cavityCount: m.cavityCount }))),
    getMoldHistory: (moldId: string) => delay(find(moldId).history),
    setMoldStatus: (moldId: string, change: MoldStatusChange) => delay(setStatus(moldId, change)),
    async getMoldNotice(moldId: string): Promise<MoldMountNotice | null> {
      await syncMounted()
      const mold = sim.molds.find(m => m.moldId === moldId)
      if (!mold) return delay(null)
      const i = item(mold)
      return delay({
        moldId: i.moldId, status: i.status, stationId: i.stationId, rackId: i.rackId, level: i.level, position: i.position,
        outOfPlace: i.outOfPlace, homeRack: i.homeRack, homeLevel: i.homeLevel, homePosition: i.homePosition,
        totalCycles: i.totalCycles, pmAlert: i.pmAlert, disabledCavities: i.disabledCavities,
      })
    },
  }
}
