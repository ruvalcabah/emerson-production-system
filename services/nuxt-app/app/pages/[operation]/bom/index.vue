<!-- Módulo BOM: consulta del BOM de una orden en el ERP, a través de Node-RED (GET /api/bom/{workOrder}).
     Solo consulta: no guarda nada (la copia se guarda cuando la orden se activa en Andon). -->
<script setup lang="ts">
const api = useEpsApi()
const route = useRoute()
const router = useRouter()

// La orden va en la URL (?wo=...) para poder compartir o recargar la consulta
const workOrder = ref(String(route.query.wo ?? ''))
const bom = ref<Bom | null>(null)
const error = ref<EpsError | null>(null)
const loading = ref(false)

async function search() {
  const wo = workOrder.value.trim()
  if (!wo) return
  loading.value = true
  error.value = null
  bom.value = null
  try {
    bom.value = await api.getBom(wo)
    await router.replace({ query: { ...route.query, wo } })
  }
  catch (err) {
    error.value = toEpsError(err)
  }
  finally {
    loading.value = false
  }
}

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

    <v-alert v-if="error" type="error" variant="tonal" class="mb-4" :title="error.message" :text="error.code" />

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
      <BomPayload :payload="bom.payload" />
    </template>

    <v-alert
      v-else-if="!error && !loading"
      type="info"
      variant="tonal"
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
