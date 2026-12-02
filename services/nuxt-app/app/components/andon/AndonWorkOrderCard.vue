<!-- Andon: orden activa, producción de la orden y del turno, activar y cerrar orden -->
<script setup lang="ts">
const props = defineProps<{
  overview: StationOverview | null
  busy: boolean
  onStart: (body: { workOrder: string, partNumber: string, qty?: number }) => Promise<EpsError | null>
  onEnd: (reason?: string) => Promise<EpsError | null>
}>()

const { t } = useI18n()
const hasOrder = computed(() => Boolean(props.overview?.workOrder))
const progress = computed(() => {
  const data = props.overview
  if (!data?.qtyOrdered) return null
  return Math.min(100, (data.woGood / data.qtyOrdered) * 100)
})

const rows = computed(() => {
  const data = props.overview
  return [
    { label: t('andon.rowOrder'), cycles: data?.woCycles ?? 0, pieces: data?.woPieces ?? 0, scrap: data?.woScrap ?? 0, good: data?.woGood ?? 0 },
    {
      label: data?.shiftName ? t('andon.rowShift', { name: data.shiftName }) : t('andon.rowShiftNone'),
      cycles: data?.shiftCycles ?? 0,
      pieces: data?.shiftPieces ?? 0,
      scrap: data?.shiftScrap ?? 0,
      good: data?.shiftGood ?? 0,
    },
  ]
})

// Activar orden
const startOpen = ref(false)
const startForm = reactive({ workOrder: '', partNumber: '', qty: undefined as number | undefined })
const startError = ref<EpsError | null>(null)
const canStart = computed(() => Boolean(startForm.workOrder.trim() && startForm.partNumber.trim()))
function openStart() {
  Object.assign(startForm, { workOrder: '', partNumber: '', qty: undefined })
  startError.value = null
  startOpen.value = true
}
async function submitStart() {
  startError.value = await props.onStart({
    workOrder: startForm.workOrder.trim(),
    partNumber: startForm.partNumber.trim(),
    qty: startForm.qty || undefined,
  })
  if (!startError.value) startOpen.value = false
}

// Cerrar orden
const endOpen = ref(false)
const endReason = ref('')
const endError = ref<EpsError | null>(null)
function openEnd() {
  endReason.value = ''
  endError.value = null
  endOpen.value = true
}
async function submitEnd() {
  endError.value = await props.onEnd(endReason.value.trim() || undefined)
  if (!endError.value) endOpen.value = false
}
</script>

<template>
  <v-card variant="flat" class="border h-100">
    <v-card-item prepend-icon="mdi-clipboard-text-outline" :title="t('andon.woTitle')">
      <template #append>
        <v-btn v-if="!hasOrder" color="primary" prepend-icon="mdi-play" :disabled="busy" @click="openStart">
          {{ t('andon.activate') }}
        </v-btn>
        <v-btn v-else color="error" variant="tonal" prepend-icon="mdi-stop" :disabled="busy" @click="openEnd">
          {{ t('andon.closeOrder') }}
        </v-btn>
      </template>
    </v-card-item>

    <v-card-text>
      <div v-if="hasOrder" class="d-flex flex-wrap align-end ga-6 mb-4">
        <div>
          <div class="text-medium-emphasis text-body-small">
            {{ t('andon.order') }}
          </div>
          <div class="wo-number">
            {{ overview!.workOrder }}
          </div>
        </div>
        <div>
          <div class="text-medium-emphasis text-body-small">
            {{ t('andon.partNumber') }}
          </div>
          <div class="text-title-large font-weight-bold">
            {{ overview!.partNumber }}
          </div>
        </div>
        <div v-if="overview!.woStartedAt">
          <div class="text-medium-emphasis text-body-small">
            {{ t('andon.started') }}
          </div>
          <div class="text-title-medium">
            {{ formatDateTime(new Date(overview!.woStartedAt)) }}
          </div>
        </div>
      </div>
      <v-alert v-else type="info" variant="tonal" density="compact" class="mb-4" :text="t('andon.noOrder')" />

      <div v-if="progress !== null" class="mb-4">
        <div class="d-flex justify-space-between text-body-medium mb-1">
          <span>{{ t('andon.goodOf', { good: overview!.woGood, qty: overview!.qtyOrdered }) }}</span>
          <span>{{ progress.toFixed(0) }} %</span>
        </div>
        <v-progress-linear :model-value="progress" color="success" height="10" rounded />
      </div>

      <v-table density="comfortable" class="production-table">
        <thead>
          <tr>
            <th />
            <th class="text-end">
              {{ t('andon.colCycles') }}
            </th>
            <th class="text-end">
              <span v-tooltip:top="t('andon.piecesTip')">{{ t('andon.colPieces') }}</span>
            </th>
            <th class="text-end">
              {{ t('andon.colScrap') }}
            </th>
            <th class="text-end">
              {{ t('andon.colGood') }}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="row in rows" :key="row.label">
            <td class="font-weight-medium">
              {{ row.label }}
            </td>
            <td class="text-end">
              {{ row.cycles }}
            </td>
            <td class="text-end">
              {{ row.pieces }}
            </td>
            <td class="text-end text-error">
              {{ row.scrap }}
            </td>
            <td class="text-end text-success font-weight-bold">
              {{ row.good }}
            </td>
          </tr>
        </tbody>
      </v-table>
    </v-card-text>

    <AppFormDialog
      v-model="startOpen"
      :title="t('andon.activateTitle')"
      :subtitle="t('andon.activateSubtitle')"
      icon="mdi-play"
      :confirm-text="t('andon.activateButton')"
      :confirm-disabled="!canStart"
      :loading="busy"
      :error="startError"
      @confirm="submitStart"
    >
      <div class="d-flex flex-column ga-4">
        <v-text-field
          v-model="startForm.workOrder"
          :label="t('andon.woTitle')"
          prepend-inner-icon="mdi-clipboard-text-outline"
          variant="outlined"
          hide-details
          autofocus
        />
        <v-text-field
          v-model="startForm.partNumber"
          :label="t('andon.partNumber')"
          prepend-inner-icon="mdi-cube-outline"
          variant="outlined"
          hide-details
        />
        <v-number-input
          v-model="startForm.qty"
          :label="t('common.optional', { label: t('andon.quantity') })"
          :min="1"
          control-variant="split"
          variant="outlined"
          hide-details
        />
      </div>
    </AppFormDialog>

    <AppFormDialog
      v-model="endOpen"
      :title="t('andon.closeTitle', { wo: overview?.workOrder ?? '' })"
      :subtitle="t('andon.closeSubtitle')"
      icon="mdi-stop"
      color="error"
      :confirm-text="t('andon.closeOrder')"
      :loading="busy"
      :error="endError"
      @confirm="submitEnd"
    >
      <v-text-field
        v-model="endReason"
        :label="t('common.optional', { label: t('andon.reason') })"
        prepend-inner-icon="mdi-text-short"
        variant="outlined"
        hide-details
        autofocus
      />
    </AppFormDialog>
  </v-card>
</template>

<style scoped>
.wo-number {
  font-size: 1.75rem;
  font-weight: 700;
  line-height: 1.2;
}

.production-table {
  font-variant-numeric: tabular-nums;
}

.production-table td,
.production-table th {
  font-size: 1rem;
}
</style>
