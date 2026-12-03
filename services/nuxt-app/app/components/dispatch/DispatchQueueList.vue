<!-- Cola de la estación: el plan de la línea en secuencia con el estatus de cada orden EN ESTA estación.
     La siguiente orden a correr se destaca; las fuera de plan llevan un resaltado leve; las arrastradas, urgente.
     Cada fila pendiente tiene "Abrir". -->
<script setup lang="ts">
defineProps<{
  orders: DispatchQueueOrder[]
  nextWorkOrder: string | null
  busy: boolean
}>()

const emit = defineEmits<{ open: [order: DispatchQueueOrder] }>()
const { t } = useI18n()
</script>

<template>
  <v-card variant="flat" class="border">
    <div class="queue__header">
      <v-icon icon="mdi-format-list-numbered" size="20" class="text-medium-emphasis" />
      <span class="text-title-small font-weight-bold">{{ t('dispatch.queueTitle') }}</span>
      <v-chip size="x-small" variant="tonal" label>
        {{ orders.length }}
      </v-chip>
      <v-spacer />
      <slot name="actions" />
    </div>
    <v-divider />

    <div v-if="orders.length">
      <div
        v-for="order in orders"
        :key="order.workOrder"
        class="queue__row"
        :class="{
          'queue__row--next': order.workOrder === nextWorkOrder,
          'queue__row--active': order.active,
          'queue__row--offplan': order.offPlan,
          'queue__row--done': order.stationStatus === 'CLOSED',
        }"
      >
        <span class="queue__seq">{{ order.sequence ?? '—' }}</span>
        <div class="queue__main">
          <div class="d-flex align-center flex-wrap ga-2">
            <span class="font-weight-bold">{{ order.workOrder }}</span>
            <SchedulingPartChip :part-number="order.partNumber" />
            <v-chip v-if="order.workOrder === nextWorkOrder" size="x-small" color="primary" variant="flat" label>
              {{ t('dispatch.next') }}
            </v-chip>
            <v-chip v-if="order.offPlan" v-tooltip:top="t('dispatch.offPlanTip')" size="x-small" color="orange" variant="tonal" prepend-icon="mdi-map-marker-alert-outline" label>
              {{ t('dispatch.offPlan') }}
            </v-chip>
            <v-chip v-if="order.priority !== 'NORMAL'" size="x-small" :color="priorityStyle[order.priority].color" :prepend-icon="priorityStyle[order.priority].icon" variant="tonal" label>
              {{ t(`scheduling.priority.${order.priority}`) }}
            </v-chip>
            <v-chip v-if="order.carriedFrom" size="x-small" color="warning" variant="tonal" prepend-icon="mdi-calendar-arrow-right" label>
              {{ t('scheduling.carried') }}
            </v-chip>
          </div>
          <div class="queue__meta">
            <span v-if="order.qtyPlanned">{{ t('dispatch.planned', { n: order.qtyPlanned.toLocaleString() }) }}</span>
            <span v-if="order.qtyGood !== null">· {{ t('dispatch.good', { n: order.qtyGood.toLocaleString() }) }}</span>
            <span v-if="order.note">· {{ order.note }}</span>
          </div>
        </div>
        <v-icon v-if="order.countMismatch" v-tooltip:top="t('scheduling.mismatchTip')" icon="mdi-alert-outline" color="warning" size="18" />
        <v-chip
          v-if="order.stationStatus"
          size="small"
          variant="tonal"
          :color="stationStatusStyle[order.stationStatus].color"
          :prepend-icon="stationStatusStyle[order.stationStatus].icon"
          label
        >
          {{ t(`scheduling.stationStatus.${order.stationStatus}`) }}
        </v-chip>
        <v-btn
          v-if="!order.active && order.stationStatus !== 'CLOSED'"
          :color="order.workOrder === nextWorkOrder ? 'primary' : undefined"
          :variant="order.workOrder === nextWorkOrder ? 'flat' : 'tonal'"
          size="small"
          prepend-icon="mdi-play"
          :disabled="busy"
          @click="emit('open', order)"
        >
          {{ order.stationStatus === 'CLOSED_PARTIAL' ? t('dispatch.reopen') : t('dispatch.open') }}
        </v-btn>
      </div>
    </div>
    <div v-else class="pa-8 text-center text-medium-emphasis">
      <v-icon icon="mdi-clipboard-text-clock-outline" size="32" class="mb-2" />
      <div>{{ t('dispatch.noPlan') }}</div>
    </div>
  </v-card>
</template>

<style scoped>
.queue__header {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 12px 16px;
}

.queue__row {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 10px 16px 10px 12px;
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}

.queue__row--next {
  box-shadow: inset 3px 0 0 rgb(var(--v-theme-primary));
  background: rgba(var(--v-theme-primary), 0.05);
}

.queue__row--active {
  box-shadow: inset 3px 0 0 rgb(var(--v-theme-info));
}

/* Fuera de plan: resaltado leve */
.queue__row--offplan {
  background: rgba(255, 152, 0, 0.08);
}

.queue__row--done {
  opacity: 0.6;
}

.queue__seq {
  width: 24px;
  text-align: end;
  font-weight: 700;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.queue__main {
  flex: 1;
  min-width: 0;
  font-size: 0.875rem;
}

.queue__meta {
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}
</style>
