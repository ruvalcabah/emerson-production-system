import { useIntervalFn } from '@vueuse/core'

// Estado y acciones del módulo Andon.
// - Datos: GET /api/station/overview y /api/andon/mold.
// - En vivo: WebSocket /ws/andon (Node-RED publica el overview en cada ciclo, scrap, orden, molde o cavidad).
// - Respaldo: si el WebSocket no está abierto, se consulta cada 30 s.
// - Cada acción devuelve null (registrada: aviso breve y recarga) o el EpsError, que la pantalla muestra en línea.
export function useAndon() {
  const api = useEpsApi()
  const { toast, notify } = useAlert()
  // $i18n: el texto se arma al terminar la acción (fuera del setup)
  const { $i18n } = useNuxtApp()
  const t = $i18n.t

  const overview = ref<StationOverview | null>(null)
  /** Códigos de scrap de la estación y costo de la orden activa (sin respuesta: motivo libre) */
  const scrapContext = ref<ScrapContext | null>(null)
  const loadScrapContext = () => api.getScrapContext().then((ctx) => { scrapContext.value = ctx }).catch(() => {})
  onMounted(loadScrapContext)
  const mold = ref<MoldStatus | null>(null)
  const loadError = ref<EpsError | null>(null)
  // El costo estándar es de la orden: se vuelve a pedir cuando cambia la orden activa
  watch(() => overview.value?.workOrder, (next, prev) => {
    if (next !== prev) loadScrapContext()
  })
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

  /**
   * Ejecuta una escritura. Devuelve null si se registró (aviso breve y recarga) o el EpsError para mostrarlo en línea
   * donde se hizo la acción (diálogo o tarjeta). No abre ventanas encima de los diálogos.
   */
  async function run(action: () => Promise<unknown>, successText: string): Promise<EpsError | null> {
    busy.value = true
    try {
      await action()
      toast(successText)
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

  return {
    overview, mold, scrapContext, loadError, loading, busy, socketStatus: socket.status, refresh,
    /** Aviso del molde al montar (Supervisión); null si no responde */
    getMoldNotice: (moldId: string) => api.getMoldNotice(moldId).catch(() => null),
    /** Catálogo de moldes para elegir al montar; vacío si no responde (se puede escribir el número) */
    getMoldCatalog: () => api.getMoldCatalog().catch(() => [] as MoldCatalogItem[]),

    startWorkOrder: (body: { workOrder: string, partNumber: string, qty?: number }) =>
      run(async () => {
        const result = await api.startWorkOrder(body)
        // Aviso sin bloquear: la orden ya quedó activa
        if (!result.bomAvailable) notify(t('andon.noBomTitle'), t('andon.noBomText'), 'warning')
      }, t('andon.woActive', { wo: body.workOrder })),
    endWorkOrder: (reason?: string) => run(() => api.endWorkOrder(reason), t('andon.woClosed')),
    mountMold: (moldId: string) => run(() => api.mountMold(moldId), t('andon.moldMounted', { mold: moldId })),
    unmountMold: (reason?: string) => run(() => api.unmountMold(reason), t('andon.moldUnmounted')),
    setCavity: (cavityNo: number, body: { active: boolean, reason?: CavityReason, note?: string }) =>
      run(() => api.setCavity(cavityNo, body), t(body.active ? 'andon.cavityOn' : 'andon.cavityOff', { n: cavityNo })),
    /** eventId: el mismo en un reintento para no duplicar. Devuelve la referencia de Oracle armada por la base */
    recordScrap: async (body: ScrapInput) => {
      let result: ScrapResult | null = null
      const error = await run(async () => {
        result = await api.recordScrap(body)
      }, t('andon.scrapSaved', { qty: body.qty }))
      return { error, result: result as ScrapResult | null }
    },
  }
}
