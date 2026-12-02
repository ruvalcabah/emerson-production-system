// Datos del dashboard de inicio: métricas del turno y línea de tiempo de estados de la estación.
//
// DATOS DE EJEMPLO. Las métricas reales se desarrollan en fases siguientes: vendrán de Node-RED
// (p. ej. nodeRedFetch('/station/overview')) con esta misma forma. Mientras tanto isSample = true
// y la página lo indica con la etiqueta "Datos de ejemplo".

export type StationState = 'running' | 'idle' | 'stopped' | 'changeover'

export interface StateSegment {
  state: StationState
  start: Date
  end: Date
}

export interface StationOverview {
  isSample: boolean
  shift: { name: string, start: Date, end: Date }
  /** Estado actual de la estación y desde cuándo */
  current: { state: StationState, since: Date }
  /** Línea de tiempo del turno, del inicio hasta ahora */
  timeline: StateSegment[]
  goodParts: number
  rejectedParts: number
  partsTarget: number
  /** First Pass Yield (%) */
  fpy: number
  scans: { accepted: number, rejected: number }
  workOrder: { number: string, partNumber: string, quantity: number, completed: number }
}

/** Nombre, color de Vuetify e ícono de cada estado */
export const stationStates: Record<StationState, { label: string, color: string, icon: string }> = {
  running: { label: 'Produciendo', color: 'success', icon: 'mdi-play-circle-outline' },
  idle: { label: 'En espera', color: 'warning', icon: 'mdi-pause-circle-outline' },
  stopped: { label: 'Paro', color: 'error', icon: 'mdi-stop-circle-outline' },
  changeover: { label: 'Cambio de modelo', color: 'info', icon: 'mdi-swap-horizontal-circle-outline' },
}

const MINUTE = 60_000

/** Turno de ejemplo de 9 h que contiene la hora actual (inicia en la hora en punto, 5 h antes) */
function sampleShift(now: Date) {
  const start = new Date(now)
  start.setMinutes(0, 0, 0)
  start.setHours(start.getHours() - 5)
  return { name: 'Turno de ejemplo', start, end: new Date(start.getTime() + 9 * 60 * MINUTE) }
}

/** Estados de ejemplo (minutos de cada tramo), repetidos hasta la hora actual */
const samplePattern: [StationState, number][] = [
  ['changeover', 18], ['running', 74], ['idle', 9], ['running', 52], ['stopped', 14],
  ['running', 61], ['idle', 6], ['running', 38], ['changeover', 12], ['running', 45],
]

function sampleTimeline(start: Date, now: Date): StateSegment[] {
  const segments: StateSegment[] = []
  let cursor = start.getTime()
  for (let index = 0; cursor < now.getTime(); index++) {
    const [state, minutes] = samplePattern[index % samplePattern.length]!
    const end = Math.min(cursor + minutes * MINUTE, now.getTime())
    segments.push({ state, start: new Date(cursor), end: new Date(end) })
    cursor = end
  }
  return segments
}

export function useStationOverview() {
  // Se arma una vez al abrir la página (los datos de ejemplo no cambian con el reloj)
  const overview = computed<StationOverview>(() => {
    const now = new Date()
    const shift = sampleShift(now)
    const timeline = sampleTimeline(shift.start, now)
    const last = timeline.at(-1)
    return {
      isSample: true,
      shift,
      current: { state: last?.state ?? 'idle', since: last?.start ?? now },
      timeline,
      goodParts: 412,
      rejectedParts: 7,
      partsTarget: 520,
      fpy: 98.3,
      scans: { accepted: 128, rejected: 3 },
      workOrder: { number: 'WO-000000', partNumber: 'PN-EJEMPLO', quantity: 600, completed: 419 },
    }
  })

  return { overview }
}
