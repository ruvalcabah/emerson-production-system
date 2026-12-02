import { useIntervalFn } from '@vueuse/core'
import type { Ref } from 'vue'

// Datos del dashboard de inicio.
// - useStationOverview(): datos REALES de Node-RED (GET /api/station/overview, vista local.v_station_overview),
//   cada 30 s mientras la página está abierta.
// - useStateTimelineSample(): línea de tiempo de estados de EJEMPLO. El registro de estados de la estación
//   (produciendo, espera, paro, cambio) es de una fase siguiente; la página lo marca como "ejemplo".

export type StationState = 'running' | 'idle' | 'stopped' | 'changeover'

export interface StateSegment {
  state: StationState
  start: Date
  end: Date
}

/** Nombre, color de Vuetify e ícono de cada estado */
export const stationStates: Record<StationState, { label: string, color: string, icon: string }> = {
  running: { label: 'Produciendo', color: 'success', icon: 'mdi-play-circle-outline' },
  idle: { label: 'En espera', color: 'warning', icon: 'mdi-pause-circle-outline' },
  stopped: { label: 'Paro', color: 'error', icon: 'mdi-stop-circle-outline' },
  changeover: { label: 'Cambio de modelo', color: 'info', icon: 'mdi-swap-horizontal-circle-outline' },
}

export function useStationOverview(intervalMs = 30_000) {
  const api = useEpsApi()
  const overview = ref<StationOverview | null>(null)
  const error = ref<EpsError | null>(null)
  const loading = ref(true)

  async function refresh() {
    try {
      overview.value = await api.getOverview()
      error.value = null
    }
    catch (err) {
      error.value = toEpsError(err)
    }
    finally {
      loading.value = false
    }
  }

  useIntervalFn(refresh, intervalMs, { immediateCallback: true })

  return { overview, error, loading, refresh }
}

const MINUTE = 60_000

/** Estados de ejemplo (minutos de cada tramo), repetidos hasta la hora actual */
const samplePattern: [StationState, number][] = [
  ['changeover', 18], ['running', 74], ['idle', 9], ['running', 52], ['stopped', 14],
  ['running', 61], ['idle', 6], ['running', 38], ['changeover', 12], ['running', 45],
]

/**
 * Línea de tiempo de EJEMPLO entre start y end (hasta la hora actual).
 * Sin turno real, usa uno de ejemplo de 9 h que inicia en la hora en punto, 5 h antes.
 */
export function useStateTimelineSample(shiftStart: Ref<Date | null>, shiftEnd: Ref<Date | null>) {
  return computed(() => {
    const now = new Date()
    let start = shiftStart.value
    let end = shiftEnd.value
    if (!start || !end) {
      start = new Date(now)
      start.setMinutes(0, 0, 0)
      start.setHours(start.getHours() - 5)
      end = new Date(start.getTime() + 9 * 60 * MINUTE)
    }
    const segments: StateSegment[] = []
    let cursor = start.getTime()
    const limit = Math.min(now.getTime(), end.getTime())
    for (let index = 0; cursor < limit; index++) {
      const [state, minutes] = samplePattern[index % samplePattern.length]!
      const segmentEnd = Math.min(cursor + minutes * MINUTE, limit)
      segments.push({ state, start: new Date(cursor), end: new Date(segmentEnd) })
      cursor = segmentEnd
    }
    const last = segments.at(-1)
    return { start, end, segments, current: { state: last?.state ?? 'idle', since: last?.start ?? now } }
  })
}
