import { useIntervalFn } from '@vueuse/core'

// Estado y acciones de Mold Inventory Control (docs/05): inventario, racks, molde seleccionado con su historial y
// movimientos de inventario. Se recarga cada 60 s (los acumulados de las prensas llegan con ese ritmo).
export function useMoldInventory() {
  const api = useEpsApi()
  const { toast } = useAlert()
  const { $i18n } = useNuxtApp()
  const t = $i18n.t

  const molds = ref<MoldInventoryItem[]>([])
  const racks = ref<MoldRack[]>([])
  const loading = ref(true)
  const busy = ref(false)
  const loadError = ref<EpsError | null>(null)

  const selectedId = ref<string | null>(null)
  const selected = computed(() => molds.value.find(m => m.moldId === selectedId.value) ?? null)
  const history = ref<MoldHistoryEntry[]>([])
  const historyLoading = ref(false)

  /** Ocupación de cada posición: molde almacenado ahí o, si está vacía, el molde cuyo lugar habitual es */
  const occupancy = computed(() => {
    const stored = new Map<string, MoldInventoryItem>()
    const reserved = new Map<string, MoldInventoryItem>()
    for (const mold of molds.value) {
      if (mold.status === 'IN_STORAGE' && mold.rackId && mold.level && mold.position) {
        stored.set(slotKey(mold.rackId, mold.level, mold.position), mold)
      }
      if (mold.homeRack && mold.homeLevel && mold.homePosition) {
        reserved.set(slotKey(mold.homeRack, mold.homeLevel, mold.homePosition), mold)
      }
    }
    return { stored, reserved }
  })

  const counts = computed(() => ({
    overdue: molds.value.filter(m => m.pmAlert === 'OVERDUE').length,
    dueSoon: molds.value.filter(m => m.pmAlert === 'DUE_SOON').length,
    mismatch: molds.value.filter(m => m.mismatches > 0).length,
    outOfPlace: molds.value.filter(m => m.outOfPlace).length,
    unmounted: molds.value.filter(m => m.status === 'UNMOUNTED').length,
    mounted: molds.value.filter(m => m.status === 'MOUNTED').length,
  }))

  async function load() {
    try {
      const [nextMolds, nextRacks] = await Promise.all([api.getMoldInventory(), api.getMoldRacks()])
      molds.value = nextMolds
      racks.value = nextRacks
      loadError.value = null
    }
    catch (err) {
      loadError.value = toEpsError(err)
    }
    finally {
      loading.value = false
    }
  }

  async function loadHistory() {
    if (!selectedId.value) return
    historyLoading.value = true
    try {
      history.value = await api.getMoldHistory(selectedId.value)
    }
    catch {
      history.value = []
    }
    finally {
      historyLoading.value = false
    }
  }

  watch(selectedId, (id) => {
    history.value = []
    if (id) loadHistory()
  })
  onMounted(load)
  useIntervalFn(() => {
    if (!busy.value) load()
  }, 60_000)

  /** Movimiento de inventario: null si salió bien (aviso breve) o el EpsError para mostrarlo en el diálogo */
  async function setStatus(moldId: string, change: MoldStatusChange): Promise<EpsError | null> {
    busy.value = true
    try {
      const updated = await api.setMoldStatus(moldId, change)
      molds.value = molds.value.map(m => (m.moldId === moldId ? { ...m, ...updated } : m))
      toast(t(`molds.moved.${change.status}`, { mold: moldId }))
      await Promise.all([load(), selectedId.value === moldId ? loadHistory() : Promise.resolve()])
      return null
    }
    catch (err) {
      return toEpsError(err)
    }
    finally {
      busy.value = false
    }
  }

  return { molds, racks, loading, busy, loadError, selectedId, selected, history, historyLoading, occupancy, counts, load, setStatus }
}
