import { useIntervalFn } from '@vueuse/core'

// Estado y acciones del módulo Andon.
// - Datos: GET /api/station/overview y /api/andon/mold.
// - En vivo: WebSocket /ws/andon (Node-RED publica el overview en cada ciclo, scrap, orden, molde o cavidad).
// - Respaldo: si el WebSocket no está abierto, se consulta cada 30 s.
// - Cada acción muestra su resultado (toast) o el error EPS_* del flujo, y recarga los datos.
export function useAndon() {
  const api = useEpsApi()
  const { toast, notify } = useAlert()

  const overview = ref<StationOverview | null>(null)
  const mold = ref<MoldStatus | null>(null)
  const loadError = ref<EpsError | null>(null)
  const loading = ref(true)
  /** Acción en curso (deshabilita botones para evitar dobles registros) */
  const busy = ref(false)

  async function refresh() {
    try {
      const [nextOverview, nextMold] = await Promise.all([api.getOverview(), api.getMold()])
      overview.value = nextOverview
      mold.value = nextMold
      loadError.value = null
    }
    catch (err) {
      loadError.value = toEpsError(err)
    }
    finally {
      loading.value = false
    }
  }

  // En vivo por WebSocket; el molde se recarga cuando cambia algo de él en el overview
  const socket = useNodeRedSocket<AndonSocketMessage>('/ws/andon', 10_000)
  watch(socket.data, async (message) => {
    if (message?.type !== 'overview') return
    const moldChanged = message.data.moldId !== overview.value?.moldId
      || message.data.activeCavities !== overview.value?.activeCavities
    overview.value = message.data
    loadError.value = null
    if (moldChanged) mold.value = await api.getMold().catch(() => mold.value)
  })

  useIntervalFn(() => {
    if (socket.status.value !== 'open') refresh()
  }, 30_000)
  onMounted(refresh)

  /** Ejecuta una escritura: aviso de éxito o del error EPS_*, y recarga. Devuelve true si se registró. */
  async function run(action: () => Promise<unknown>, successText: string): Promise<boolean> {
    busy.value = true
    try {
      await action()
      toast(successText)
      await refresh()
      return true
    }
    catch (err) {
      const epsError = toEpsError(err)
      await notify('No se registró', `${epsError.message} (${epsError.code})`, 'error')
      return false
    }
    finally {
      busy.value = false
    }
  }

  return {
    overview, mold, loadError, loading, busy, socketStatus: socket.status, refresh,

    startWorkOrder: (body: { workOrder: string, partNumber: string, qty?: number }) =>
      run(async () => {
        const result = await api.startWorkOrder(body)
        if (!result.bomAvailable) await notify('Orden activa sin BOM', 'El ERP no respondió; la orden se activó sin copia del BOM.', 'warning')
      }, `Orden ${body.workOrder} activa`),
    endWorkOrder: (reason?: string) => run(() => api.endWorkOrder(reason), 'Orden cerrada'),
    mountMold: (moldId: string) => run(() => api.mountMold(moldId), `Molde ${moldId} montado`),
    unmountMold: (reason?: string) => run(() => api.unmountMold(reason), 'Molde desmontado'),
    setCavity: (cavityNo: number, body: { active: boolean, reason?: CavityReason, note?: string }) =>
      run(() => api.setCavity(cavityNo, body), `Cavidad ${cavityNo} ${body.active ? 'activada' : 'desactivada'}`),
    /** eventId: el mismo en un reintento para no duplicar */
    recordScrap: (body: { qty: number, reasonCode?: string, note?: string, eventId: string }) =>
      run(() => api.recordScrap(body), `Scrap registrado: ${body.qty}`),
  }
}
