<!-- Andon: visor de BOM consolidado de la orden activa. Usa la copia del BOM guardada al activar la orden
     (GET /api/andon/bom): funciona aunque el ERP no responda. Se recarga al cambiar de orden. -->
<script setup lang="ts">
const props = defineProps<{ workOrder: string | null }>()

const api = useEpsApi()
const { t } = useI18n()
const bom = ref<ActiveBom | null>(null)
const watchItems = ref<BomWatchItem[]>([])
const error = ref<EpsError | null>(null)
const loading = ref(false)

async function load() {
  bom.value = null
  watchItems.value = []
  error.value = null
  if (!props.workOrder) return
  loading.value = true
  try {
    bom.value = await api.getActiveBom()
    if (bom.value?.endItem) watchItems.value = (await api.getBomWatch(bom.value.endItem)).items
  }
  catch (err) {
    error.value = toEpsError(err)
  }
  finally {
    loading.value = false
  }
}

watch(() => props.workOrder, load, { immediate: true })
</script>

<template>
  <v-card variant="flat" class="border h-100">
    <v-card-item prepend-icon="mdi-file-eye-outline" :title="t('andon.bomTitle')">
      <template #subtitle>
        <span v-if="bom">{{ bom.endItem }}<span v-if="bom.qtyOrdered"> · {{ t('common.pieces', { n: formatQty(bom.qtyOrdered) }) }}</span></span>
        <span v-else>{{ t('andon.bomSubtitle') }}</span>
      </template>
      <template #append>
        <v-btn v-tooltip:bottom="t('common.refresh')" icon="mdi-refresh" variant="text" size="small" :aria-label="t('common.refresh')" :loading="loading" :disabled="!workOrder" @click="load" />
      </template>
    </v-card-item>

    <v-card-text v-if="!workOrder">
      <v-alert type="info" variant="tonal" density="compact" :text="t('andon.bomNoOrder')" />
    </v-card-text>
    <v-card-text v-else-if="error">
      <EpsErrorAlert :error="error" />
    </v-card-text>
    <v-card-text v-else-if="!loading && !bom">
      <v-alert type="info" variant="tonal" density="compact" :text="t('andon.bomNoSnapshot')" />
    </v-card-text>
    <v-card-text v-else-if="bom && !bom.lines?.length">
      <v-alert type="info" variant="tonal" density="compact" :text="t('andon.bomNoLines')" />
    </v-card-text>
    <BomViewer
      v-else-if="bom"
      :lines="bom.lines ?? []"
      :watch="watchItems"
      :end-item="bom.endItem"
      :qty-ordered="bom.qtyOrdered"
      embedded
    />
  </v-card>
</template>
