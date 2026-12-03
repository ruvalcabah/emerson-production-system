<!-- Órdenes liberadas en el ERP para la línea: origen del plan. Se arrastran al plan (por la manija), se agregan con
     el botón + o se seleccionan varias y se agregan juntas. Búsqueda, filtros rápidos y agrupación por número de parte
     para armar secuencias con menos cambios de modelo. -->
<script setup lang="ts">
const props = defineProps<{
  orders: ReleasedOrder[]
  /** Órdenes que ya están en el plan del día (se marcan y no se vuelven a agregar) */
  inPlan: Set<string>
  canEdit: boolean
  planDate: string
  error: EpsError | null
}>()

const emit = defineEmits<{ add: [orders: ReleasedOrder[]] }>()
const { t } = useI18n()

const search = ref('')
// Filtros rápidos (selección del grupo de chips)
const filters = ref<string[]>(['hidePlanned'])
const hidePlanned = computed(() => filters.value.includes('hidePlanned'))
const onlyPastDue = computed(() => filters.value.includes('pastDue'))
const selected = ref<string[]>([])

const today = localDate()
const visible = computed(() => {
  const q = search.value.trim().toLowerCase()
  return props.orders.filter((o) => {
    if (hidePlanned.value && (props.inPlan.has(o.workOrder) || (o.scheduledOn && o.scheduledOn !== props.planDate))) return false
    if (onlyPastDue.value && deliveryOf(o.dueDate, today) !== 'PAST_DUE') return false
    return !q || o.workOrder.toLowerCase().includes(q) || o.partNumber.toLowerCase().includes(q)
  })
})
const pastDueCount = computed(() => props.orders.filter(o => deliveryOf(o.dueDate, today) === 'PAST_DUE').length)

const selectable = computed(() => visible.value.filter(o => !props.inPlan.has(o.workOrder)))
const allSelected = computed(() => selectable.value.length > 0 && selectable.value.every(o => selected.value.includes(o.workOrder)))
function toggleAll() {
  selected.value = allSelected.value ? [] : selectable.value.map(o => o.workOrder)
}
function addSelected() {
  emit('add', props.orders.filter(o => selected.value.includes(o.workOrder)))
  selected.value = []
}

// Origen del arrastre: se copia al plan (el ERP no cambia)
const listEl = ref<HTMLElement | null>(null)
useSortableList(listEl, () => ({
  group: { name: 'plan-orders', pull: 'clone', put: false },
  sort: false,
  handle: '.drag-handle',
  disabled: !props.canEdit,
}))
</script>

<template>
  <v-card variant="flat" class="border released">
    <div class="released__header">
      <div class="d-flex align-center ga-2">
        <v-icon icon="mdi-database-arrow-down-outline" size="20" class="text-medium-emphasis" />
        <span class="text-title-small font-weight-bold">{{ t('scheduling.releasedTitle') }}</span>
        <v-chip size="x-small" variant="tonal" label>
          {{ visible.length }}
        </v-chip>
        <v-spacer />
        <v-btn
          v-if="canEdit && selected.length"
          color="primary"
          variant="flat"
          size="small"
          prepend-icon="mdi-playlist-plus"
          @click="addSelected"
        >
          {{ t('scheduling.addSelected', { n: selected.length }) }}
        </v-btn>
      </div>
      <v-text-field
        v-model="search"
        :placeholder="t('scheduling.searchOrders')"
        prepend-inner-icon="mdi-magnify"
        density="compact"
        variant="outlined"
        hide-details
        clearable
        class="mt-3"
      />
      <div class="d-flex flex-wrap align-center ga-2 mt-2">
        <v-checkbox-btn
          v-if="canEdit"
          v-tooltip:top="t('scheduling.selectAll')"
          :model-value="allSelected"
          :indeterminate="selected.length > 0 && !allSelected"
          density="compact"
          class="released__check"
          :aria-label="t('scheduling.selectAll')"
          @update:model-value="toggleAll"
        />
        <v-chip-group v-model="filters" multiple class="py-0" column>
          <v-chip value="hidePlanned" filter size="small" variant="outlined">
            {{ t('scheduling.hidePlanned') }}
          </v-chip>
          <v-chip value="pastDue" filter size="small" variant="outlined" color="error" :disabled="!pastDueCount">
            {{ t('scheduling.onlyPastDue', { n: pastDueCount }) }}
          </v-chip>
        </v-chip-group>
      </div>
    </div>

    <v-divider />

    <EpsErrorAlert v-if="error" :error="error" class="ma-3" />

    <div ref="listEl" class="released__list">
      <div
        v-for="order in visible"
        :key="order.workOrder"
        :data-id="order.workOrder"
        class="sortable-item released__row"
        :class="{ 'released__row--planned': inPlan.has(order.workOrder) }"
      >
        <v-icon v-if="canEdit" icon="mdi-drag-vertical" class="drag-handle" :aria-label="t('scheduling.dragHint')" />
        <v-checkbox-btn
          v-if="canEdit"
          v-model="selected"
          :value="order.workOrder"
          :disabled="inPlan.has(order.workOrder)"
          density="compact"
          class="released__check"
          :aria-label="order.workOrder"
        />
        <div class="released__main">
          <div class="d-flex align-center ga-2">
            <span class="font-weight-bold">{{ order.workOrder }}</span>
            <SchedulingPartChip :part-number="order.partNumber" />
          </div>
          <div class="released__meta">
            <span v-tooltip:top="t('scheduling.qtyOpenTip')">{{ t('scheduling.qtyOpen', { open: order.qtyOpen, total: order.qtyOrdered }) }}</span>
            <span>· {{ order.plannerCode }}</span>
            <span v-if="order.scheduledOn && !inPlan.has(order.workOrder)" class="text-info">
              · {{ t('scheduling.scheduledOn', { date: formatPlanDate(order.scheduledOn) }) }}
            </span>
          </div>
        </div>
        <SchedulingDueChip :due-date="order.dueDate" />
        <v-icon v-if="inPlan.has(order.workOrder)" v-tooltip:top="t('scheduling.alreadyInPlan')" icon="mdi-check-circle" color="success" size="20" />
        <v-btn
          v-else-if="canEdit"
          v-tooltip:top="t('scheduling.addToPlan')"
          icon="mdi-plus"
          size="small"
          variant="text"
          color="primary"
          :aria-label="t('scheduling.addToPlan')"
          @click="emit('add', [order])"
        />
      </div>
      <div v-if="!visible.length" class="released__empty">
        {{ orders.length ? t('scheduling.noMatches') : t('scheduling.noReleased') }}
      </div>
    </div>
  </v-card>
</template>

<style scoped>
.released {
  display: flex;
  flex-direction: column;
  height: 100%;
}

.released__header {
  padding: 12px 16px;
}

.released__list {
  flex: 1;
  overflow-y: auto;
  max-height: 62vh;
}

.released__row {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 8px 12px 8px 4px;
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
  background: rgb(var(--v-theme-surface));
}

.released__check {
  flex: 0 0 auto;
}

.released__row--planned {
  opacity: 0.55;
}

.released__main {
  flex: 1;
  min-width: 0;
  font-size: 0.875rem;
}

.released__meta {
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.released__empty {
  padding: 24px 16px;
  text-align: center;
  font-size: 0.875rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.drag-handle {
  cursor: grab;
  color: rgba(var(--v-theme-on-surface), 0.45);
  touch-action: none;
}
</style>
