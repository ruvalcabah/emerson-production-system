<!-- Módulo BOM: consulta el BOM extendido de una orden (ERP vía Node-RED) y configura qué componentes muestra el
     visor consolidado para su número de parte final. Cualquiera consulta; solo el admin cambia la configuración. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const api = useEpsApi()
const route = useRoute()
const router = useRouter()
const session = useSessionStore()
const { toast } = useAlert()

// La orden va en la URL (?wo=...) para poder compartir o recargar la consulta
const workOrder = ref(String(route.query.wo ?? ''))
const bom = ref<Bom | null>(null)
const error = ref<EpsError | null>(null)
const loading = ref(false)

// Lista del visor del número de parte final: guardada y borrador
const saved = ref<BomWatchItem[]>([])
const draft = ref<BomWatchItem[]>([])
const watchError = ref<EpsError | null>(null)
const watchLoaded = ref(false)
const saving = ref(false)

const lines = computed(() => bom.value?.lines ?? [])
const endItem = computed(() => bom.value?.endItem ?? '')
const selected = computed(() => draft.value.map(item => item.componentItem))
const dirty = computed(() => JSON.stringify(draft.value) !== JSON.stringify(saved.value))

async function search() {
  const wo = workOrder.value.trim()
  if (!wo) return
  loading.value = true
  error.value = null
  bom.value = null
  watchLoaded.value = false
  try {
    bom.value = await api.getBom(wo)
    await router.replace({ query: { ...route.query, wo } })
    await loadWatch()
  }
  catch (err) {
    error.value = toEpsError(err)
  }
  finally {
    loading.value = false
  }
}

async function loadWatch() {
  watchError.value = null
  saved.value = []
  draft.value = []
  if (!endItem.value) return
  try {
    const result = await api.getBomWatch(endItem.value)
    saved.value = result.items
    draft.value = result.items.map(item => ({ ...item }))
    watchLoaded.value = true
  }
  catch (err) {
    watchError.value = toEpsError(err)
  }
}

function toggle(componentItem: string) {
  if (!session.isAdmin) return
  draft.value = selected.value.includes(componentItem)
    ? draft.value.filter(item => item.componentItem !== componentItem)
    : [...draft.value, { componentItem, label: null }]
}

async function save() {
  saving.value = true
  watchError.value = null
  try {
    const result = await api.saveBomWatch(endItem.value, draft.value)
    saved.value = result.items
    draft.value = result.items.map(item => ({ ...item }))
    toast('Visor guardado')
  }
  catch (err) {
    watchError.value = toEpsError(err)
  }
  finally {
    saving.value = false
  }
}

function discard() {
  draft.value = saved.value.map(item => ({ ...item }))
}

// Al cerrar la sesión de admin se descartan los cambios sin guardar
watch(() => session.isAdmin, (isAdmin) => {
  if (!isAdmin) discard()
})

onMounted(() => {
  if (workOrder.value) search()
})
</script>

<template>
  <div>
    <h1 class="text-headline-small font-weight-bold mb-4">
      BOM
    </h1>

    <v-card variant="flat" class="border mb-4">
      <v-card-text>
        <v-form class="d-flex flex-wrap align-center ga-3" @submit.prevent="search">
          <v-text-field
            v-model.trim="workOrder"
            label="Orden de trabajo"
            prepend-inner-icon="mdi-clipboard-text-outline"
            variant="outlined"
            density="comfortable"
            hide-details
            autofocus
            clearable
            class="wo-field"
          />
          <v-btn type="submit" color="primary" size="large" :loading="loading" :disabled="!workOrder" prepend-icon="mdi-magnify">
            Consultar
          </v-btn>
        </v-form>
      </v-card-text>
    </v-card>

    <EpsErrorAlert v-if="error" :error="error" class="mb-4" />

    <template v-if="bom">
      <div class="d-flex flex-wrap align-center ga-3 mb-3">
        <h2 class="text-title-large font-weight-bold">
          {{ bom.workOrder }}
        </h2>
        <v-chip v-if="bom.endItem" label prepend-icon="mdi-cube-outline">
          {{ bom.endItem }}
        </v-chip>
        <v-spacer />
        <span class="text-medium-emphasis text-body-medium">Consultado {{ formatDateTime(new Date(bom.fetchedAt)) }}</span>
      </div>

      <!-- Sin líneas normalizadas no hay visor: se muestra el JSON tal cual -->
      <template v-if="!lines.length">
        <v-alert
          type="info"
          variant="tonal"
          density="compact"
          class="mb-4"
          text="El flujo aún no entrega las líneas normalizadas (lines); el visor las necesita. Se muestra el BOM tal como llegó."
        />
        <BomPayload :payload="bom.payload" />
      </template>

      <v-row v-else>
        <v-col cols="12" xl="8">
          <BomLinesTable :lines="lines" :selected="selected" :editable="session.isAdmin && watchLoaded" @toggle="toggle" />
        </v-col>
        <v-col cols="12" xl="4" class="d-flex flex-column ga-4">
          <EpsErrorAlert v-if="watchError && !watchLoaded" :error="watchError" hint="No se pudo leer la configuración del visor." />
          <BomWatchEditor
            v-if="session.isAdmin && watchLoaded"
            v-model="draft"
            :end-item="endItem"
            :dirty="dirty"
            :saving="saving"
            :error="watchError"
            @save="save"
            @discard="discard"
          />
          <BomViewer :lines="lines" :watch="draft" :end-item="endItem" title="Vista previa del visor" />
        </v-col>
      </v-row>

      <v-expansion-panels v-if="lines.length" variant="accordion" class="mt-4">
        <v-expansion-panel title="BOM completo (JSON del ERP)" class="border" elevation="0">
          <v-expansion-panel-text>
            <BomPayload :payload="bom.payload" />
          </v-expansion-panel-text>
        </v-expansion-panel>
      </v-expansion-panels>
    </template>

    <v-alert
      v-else-if="!error && !loading"
      type="info"
      variant="tonal"
      density="compact"
      text="Escriba o escanee la orden de trabajo para ver su BOM."
    />
  </div>
</template>

<style scoped>
.wo-field {
  flex: 1 1 280px;
  max-width: 420px;
}
</style>
