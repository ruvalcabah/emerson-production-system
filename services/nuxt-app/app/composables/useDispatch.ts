import { useIntervalFn } from '@vueuse/core'

// Estado y acciones de Production Dispatch en la estación (docs/04).
// - Cola: GET /api/dispatch/queue (plan de la línea, estatus en esta estación, avisos y sincronización).
// - En vivo: WebSocket /ws/andon (mensajes "dispatch" con la cola; "overview" con las piezas de la orden activa).
// - Respaldo: si el WebSocket no está abierto, se consulta cada 30 s.
export function useDispatch() {
  const api = useEpsApi()
  const { toast, notify } = useAlert()
  const { $i18n } = useNuxtApp()
  const t = $i18n.t

  const queue = ref<DispatchQueue | null>(null)
  const overview = ref<StationOverview | null>(null)
  const loadError = ref<EpsError | null>(null)
  const loading = ref(true)
  const busy = ref(false)

  const active = computed(() => queue.value?.orders.find(o => o.active) ?? null)
  /** Siguiente orden del plan que esta estación no ha terminado (la que se destaca) */
  const next = computed(() => queue.value?.orders.find(o =>
    !o.offPlan && !o.active && o.stationStatus !== 'CLOSED') ?? null)
  /** Piezas de la orden activa según Andon */
  const activeGood = computed(() => (overview.value?.workOrder && overview.value.workOrder === active.value?.workOrder
    ? overview.value.woGood
    : active.value?.qtyGood ?? 0))
  /** Llegó a la cantidad planeada: se sugiere cerrarla */
  const reachedPlan = computed(() => Boolean(active.value?.qtyPlanned && activeGood.value >= active.value.qtyPlanned))

  async function refresh() {
    try {
      const [nextQueue, nextOverview] = await Promise.all([api.getDispatchQueue(), api.getOverview()])
      queue.value = nextQueue
      overview.value = nextOverview
      loadError.value = null
    }
    catch (err) {
      loadError.value = toEpsError(err)
    }
    finally {
      loading.value = false
    }
  }

  const socket = useNodeRedSocket<AndonSocketMessage>('/ws/andon', 10_000)
  watch(socket.data, (message) => {
    if (message?.type === 'dispatch') queue.value = message.data
    if (message?.type === 'overview') overview.value = message.data
  })
  // Sin WebSocket abierto (Node-RED reiniciando o sin flujo), se consulta todo cada 30 s
  useIntervalFn(() => {
    if (socket.status.value !== 'open') refresh()
  }, 30_000)
  onMounted(refresh)

  /**
   * Ejecuta una escritura: null si salió bien o el EpsError para mostrarlo en línea. Si la acción devuelve un aviso
   * (discrepancia, orden sin BOM), se muestra ese en lugar del aviso breve: SweetAlert muestra uno a la vez.
   */
  async function run(action: () => Promise<unknown>, successText: string): Promise<EpsError | null> {
    busy.value = true
    try {
      const followUp = await action()
      if (typeof followUp === 'function') followUp()
      else toast(successText)
      await refresh()
      return null
    }
    catch (err) {
      return toEpsError(err)
    }
    finally {
      busy.value = false
    }
  }

  /** Aviso de discrepancia (no bloquea: la orden ya se cerró); undefined si no hay */
  function mismatchNotice(result: CloseResult | null | undefined) {
    if (!result?.countMismatch) return undefined
    return () => notify(t('dispatch.mismatchTitle'), t('dispatch.mismatchText', {
      wo: result.workOrder, reported: result.qtyGood, counted: result.qtyCounted ?? '—',
    }), 'warning')
  }

  return {
    queue, overview, active, next, activeGood, reachedPlan, loadError, loading, busy, socketStatus: socket.status, refresh,

    /** Abre una orden; con otra activa, previous lleva sus piezas (se cierra en la misma operación) */
    open: (body: { workOrder: string, partNumber: string, qty?: number, previous?: CloseReport }) =>
      run(async () => {
        const result = await api.openDispatch(body)
        if (!result.bomAvailable) return () => notify(t('andon.noBomTitle'), t('andon.noBomText'), 'warning')
        return mismatchNotice(result.previous)
      }, t('dispatch.opened', { wo: body.workOrder })),

    close: (report: CloseReport) => {
      const wo = active.value?.workOrder ?? ''
      return run(async () => mismatchNotice(await api.closeDispatch(report)),
        t(report.status === 'CLOSED_PARTIAL' ? 'dispatch.closedPartial' : 'dispatch.closed', { wo }))
    },

    pause: (paused: boolean) => run(() => api.pauseDispatch(paused), t(paused ? 'dispatch.paused' : 'dispatch.resumed')),

    ackNotice: (noticeId: string) => run(() => api.ackPlanNotice(noticeId), t('dispatch.noticeAck')),
  }
}
