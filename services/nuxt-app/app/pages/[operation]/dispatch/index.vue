<!-- Production Dispatch (estación): plan de la línea en secuencia, orden activa con su avance y acciones
     (pausar, cerrar, cierre parcial), avisos de cambio del plan y estado de la sincronización con Operations.
     Abrir una orden con otra activa pide primero las piezas de la anterior. (docs/04) -->
<script setup lang="ts">
const dispatch = useDispatch()
const { queue, overview, active, next, activeGood, reachedPlan, loadError, loading, busy, socketStatus } = dispatch

const { t } = useI18n()

const notices = computed(() => queue.value?.notices ?? [])
const orders = computed(() => queue.value?.orders ?? [])

// Diálogo de cierre: cerrar, cierre parcial o cambio de orden (con la orden siguiente pendiente de abrir)
const closeOpen = ref(false)
const closeStatus = ref<CloseStatus>('CLOSED')
const pendingOpen = ref<{ workOrder: string, partNumber: string, qty?: number } | null>(null)
const closeError = ref<EpsError | null>(null)

function startClose(status: CloseStatus) {
  pendingOpen.value = null
  closeStatus.value = status
  closeError.value = null
  closeOpen.value = true
}

async function openOrder(body: { workOrder: string, partNumber: string, qty?: number }) {
  if (active.value) {
    // Con orden activa: capturar sus piezas y cerrarla en la misma operación
    pendingOpen.value = body
    closeStatus.value = 'CLOSED'
    closeError.value = null
    closeOpen.value = true
    return null
  }
  return dispatch.open(body)
}

async function confirmClose(report: CloseReport) {
  closeError.value = pendingOpen.value
    ? await dispatch.open({ ...pendingOpen.value, previous: report })
    : await dispatch.close(report)
  if (!closeError.value) closeOpen.value = false
}

const queueError = ref<EpsError | null>(null)
async function openFromQueue(order: DispatchQueueOrder) {
  queueError.value = await openOrder({ workOrder: order.workOrder, partNumber: order.partNumber, qty: order.qtyPlanned ?? undefined })
}

// Orden fuera de plan
const offPlanOpen = ref(false)
const offPlan = reactive({ workOrder: '', partNumber: '', qty: null as number | null })
const offPlanError = ref<EpsError | null>(null)
function startOffPlan() {
  Object.assign(offPlan, { workOrder: '', partNumber: '', qty: null })
  offPlanError.value = null
  offPlanOpen.value = true
}
async function confirmOffPlan() {
  const body = { workOrder: offPlan.workOrder.trim(), partNumber: offPlan.partNumber.trim(), qty: offPlan.qty ?? undefined }
  offPlanOpen.value = false
  offPlanError.value = await openOrder(body)
  if (offPlanError.value) offPlanOpen.value = true
}

const pauseError = ref<EpsError | null>(null)
async function togglePause() {
  pauseError.value = await dispatch.pause(active.value?.stationStatus !== 'PAUSED')
}

const live = computed(() => ({
  open: { text: t('andon.liveOpen'), color: 'success', icon: 'mdi-access-point' },
  connecting: { text: t('andon.liveConnecting'), color: 'grey', icon: 'mdi-access-point-network' },
  closed: { text: t('andon.liveClosed'), color: 'warning', icon: 'mdi-access-point-off' },
}[socketStatus.value]))
const pct = computed(() => (active.value?.qtyPlanned ? Math.min(100, Math.round(activeGood.value / active.value.qtyPlanned * 100)) : 0))
</script>

<template>
  <div>
    <PageHeader :title="t('modules.dispatch.title')">
      <template #meta>
        <span v-if="queue?.planDate" class="text-body-large">{{ t('dispatch.planOf', { date: formatPlanDate(queue.planDate) }) }}</span>
        <span v-if="queue?.revision" class="text-body-small">{{ t('scheduling.revision', { n: queue.revision }) }}</span>
      </template>
      <template #actions>
        <v-chip
          v-tooltip:bottom="t('dispatch.syncTip')"
          :color="queue?.pendingEvents ? 'warning' : 'default'"
          variant="tonal"
          label
          prepend-icon="mdi-cloud-sync-outline"
        >
          {{ queue?.syncedAt ? t('dispatch.syncedAt', { time: formatShortTime(new Date(queue.syncedAt)) }) : t('dispatch.neverSynced') }}
          <template v-if="queue?.pendingEvents">
            · {{ t('dispatch.pending', { n: queue.pendingEvents }) }}
          </template>
        </v-chip>
        <v-chip v-tooltip:bottom="t('andon.liveTip')" :color="live.color" :prepend-icon="live.icon" variant="tonal" label>
          {{ live.text }}
        </v-chip>
        <v-btn v-tooltip:bottom="t('common.refresh')" icon="mdi-refresh" variant="text" :aria-label="t('common.refresh')" :loading="loading" @click="dispatch.refresh()" />
      </template>
    </PageHeader>

    <EpsErrorAlert v-if="loadError" :error="loadError" class="mb-4" />

    <!-- Avisos de cambio del plan: visibles hasta que el operador los confirma -->
    <v-alert
      v-for="notice in notices"
      :key="notice.noticeId"
      type="info"
      variant="tonal"
      border="start"
      class="mb-4"
      icon="mdi-bell-ring-outline"
      :title="t('dispatch.noticeTitle', { n: notice.revision })"
    >
      <SchedulingChangeLog :changes="notice.changes" compact class="mt-1" />
      <template #append>
        <v-btn color="info" variant="flat" size="small" :disabled="busy" @click="dispatch.ackNotice(notice.noticeId)">
          {{ t('dispatch.ack') }}
        </v-btn>
      </template>
    </v-alert>

    <v-skeleton-loader v-if="loading && !queue" type="card, list-item-three-line@3" />

    <v-row v-else>
      <!-- Orden activa -->
      <v-col cols="12">
        <v-card variant="flat" class="border active">
          <template v-if="active">
            <div class="active__body">
              <v-avatar :color="active.stationStatus === 'PAUSED' ? 'warning' : 'info'" variant="tonal" size="36" rounded="lg">
                <v-icon :icon="active.stationStatus === 'PAUSED' ? 'mdi-pause' : 'mdi-play'" size="20" />
              </v-avatar>
              <div class="flex-grow-1 min-w-0">
                <div class="text-body-small text-medium-emphasis">
                  {{ t('dispatch.activeOrder') }}
                </div>
                <div class="d-flex align-center flex-wrap ga-2">
                  <span class="text-title-medium font-weight-bold">{{ active.workOrder }}</span>
                  <SchedulingPartChip :part-number="active.partNumber" />
                  <v-chip v-if="active.offPlan" size="x-small" color="orange" variant="tonal" label>
                    {{ t('dispatch.offPlan') }}
                  </v-chip>
                  <v-chip v-if="active.stationStatus" size="small" variant="tonal" :color="stationStatusStyle[active.stationStatus].color" label>
                    {{ t(`scheduling.stationStatus.${active.stationStatus}`) }}
                  </v-chip>
                </div>
                <div class="d-flex align-center ga-3 mt-2">
                  <v-progress-linear :model-value="pct" :color="reachedPlan ? 'success' : 'info'" height="6" class="flex-grow-1" />
                  <span class="active__qty">{{ activeGood.toLocaleString() }} / {{ active.qtyPlanned?.toLocaleString() ?? '—' }}</span>
                </div>
              </div>
              <div class="active__actions">
                <v-btn variant="tonal" size="small" :prepend-icon="active.stationStatus === 'PAUSED' ? 'mdi-play' : 'mdi-pause'" :disabled="busy" @click="togglePause">
                  {{ active.stationStatus === 'PAUSED' ? t('dispatch.resume') : t('dispatch.pause') }}
                </v-btn>
                <v-btn variant="tonal" size="small" color="warning" prepend-icon="mdi-circle-half-full" :disabled="busy" @click="startClose('CLOSED_PARTIAL')">
                  {{ t('dispatch.partial') }}
                </v-btn>
                <v-btn color="primary" variant="flat" size="small" prepend-icon="mdi-check-circle-outline" :disabled="busy" @click="startClose('CLOSED')">
                  {{ t('dispatch.close') }}
                </v-btn>
              </div>
            </div>
            <v-alert v-if="reachedPlan" type="success" variant="tonal" density="compact" class="ma-3 mt-0" icon="mdi-flag-checkered">
              <div class="d-flex flex-wrap align-center ga-2">
                <span>{{ t('dispatch.reachedPlan') }}</span>
                <v-spacer />
                <v-btn size="small" color="success" variant="flat" @click="startClose('CLOSED')">
                  {{ t('dispatch.closeNow') }}
                </v-btn>
              </div>
            </v-alert>
            <EpsErrorAlert v-if="pauseError" :error="pauseError" class="ma-3 mt-0" />
          </template>
          <div v-else class="active__body text-medium-emphasis">
            <v-avatar color="grey" variant="tonal" size="36" rounded="lg">
              <v-icon icon="mdi-stop" size="20" />
            </v-avatar>
            <div class="flex-grow-1">
              <div class="font-weight-medium">
                {{ t('dispatch.noActive') }}
              </div>
              <div v-if="next" class="text-body-small">
                {{ t('dispatch.nextIs', { wo: next.workOrder }) }}
              </div>
            </div>
            <v-btn v-if="next" color="primary" variant="flat" size="small" prepend-icon="mdi-play" :disabled="busy" @click="openFromQueue(next)">
              {{ t('dispatch.openNext') }}
            </v-btn>
          </div>
        </v-card>
      </v-col>

      <v-col cols="12">
        <EpsErrorAlert v-if="queueError" :error="queueError" class="mb-3" />
        <DispatchQueueList :orders="orders" :next-work-order="next?.workOrder ?? null" :busy="busy" @open="openFromQueue">
          <template #actions>
            <v-btn size="small" variant="tonal" prepend-icon="mdi-plus" :disabled="busy" @click="startOffPlan">
              {{ t('dispatch.openOffPlan') }}
            </v-btn>
          </template>
        </DispatchQueueList>
      </v-col>
    </v-row>

    <DispatchCloseDialog
      v-model="closeOpen"
      :work-order="active?.workOrder ?? ''"
      :qty-planned="active?.qtyPlanned ?? null"
      :counted="overview?.workOrder === active?.workOrder && overview?.woCycles ? overview.woGood : null"
      :scrap-counted="overview?.workOrder === active?.workOrder ? overview?.woScrap ?? null : null"
      :initial-status="closeStatus"
      :next-order="pendingOpen?.workOrder ?? null"
      :loading="busy"
      :error="closeError"
      @confirm="confirmClose"
    />

    <AppFormDialog
      v-model="offPlanOpen"
      :title="t('dispatch.offPlanTitle')"
      :subtitle="t('dispatch.offPlanSubtitle')"
      icon="mdi-map-marker-alert-outline"
      color="orange"
      :confirm-text="t('dispatch.open')"
      :confirm-disabled="!offPlan.workOrder.trim() || !offPlan.partNumber.trim()"
      :loading="busy"
      :error="offPlanError"
      @confirm="confirmOffPlan"
    >
      <v-text-field v-model="offPlan.workOrder" :label="t('andon.order')" autofocus />
      <v-text-field v-model="offPlan.partNumber" :label="t('andon.partNumber')" />
      <v-number-input v-model="offPlan.qty" :label="t('common.optional', { label: t('andon.quantity') })" :min="1" control-variant="hidden" />
    </AppFormDialog>
  </div>
</template>

<style scoped>
.active__body {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 12px;
  padding: 10px 12px;
}

.active__qty {
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  white-space: nowrap;
}

.active__actions {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}
</style>
