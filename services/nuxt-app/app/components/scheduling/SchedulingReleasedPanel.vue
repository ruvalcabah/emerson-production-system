<!-- Órdenes liberadas en el ERP para la línea: origen del plan. Se arrastran al plan (por la manija), se agregan con
     el botón + o se seleccionan varias y se agregan juntas. Búsqueda, filtros rápidos, orden (fecha compromiso, parte,
     orden, cantidad) y grupos (fecha, entrega, número de parte, planner code) con encabezados fijos. Los encabezados no
     tienen la clase sortable-item: no cuentan para el arrastre. -->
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

type SortKey = 'dueDate' | 'partNumber' | 'workOrder' | 'qtyOpen'
type GroupKey = 'none' | 'dueDate' | 'delivery' | 'partNumber' | 'plannerCode'
const sortKey = ref<SortKey>('dueDate')
const sortDesc = ref(false)
const groupKey = ref<GroupKey>('none')
const sortOptions: { value: SortKey, icon: string }[] = [
  { value: 'dueDate', icon: 'mdi-calendar-outline' },
  { value: 'partNumber', icon: 'mdi-barcode' },
  { value: 'workOrder', icon: 'mdi-clipboard-text-outline' },
  { value: 'qtyOpen', icon: 'mdi-counter' },
]
const groupOptions: { value: GroupKey, icon: string }[] = [
  { value: 'none', icon: 'mdi-format-list-bulleted' },
  { value: 'dueDate', icon: 'mdi-calendar-outline' },
  { value: 'delivery', icon: 'mdi-calendar-alert' },
  { value: 'partNumber', icon: 'mdi-barcode' },
  { value: 'plannerCode', icon: 'mdi-account-tie-outline' },
]
function pickSort(key: SortKey) {
  if (sortKey.value === key) sortDesc.value = !sortDesc.value
  else {
    sortKey.value = key
    sortDesc.value = key === 'qtyOpen'
  }
}

const today = localDate()
// Sin fecha al final en cualquier dirección
const compare = (a: ReleasedOrder, b: ReleasedOrder) => {
  const dir = sortDesc.value ? -1 : 1
  if (sortKey.value === 'qtyOpen') return dir * (a.qtyOpen - b.qtyOpen)
  if (sortKey.value === 'dueDate') {
    if (a.dueDate === b.dueDate) return a.workOrder.localeCompare(b.workOrder)
    if (!a.dueDate) return 1
    if (!b.dueDate) return -1
    return dir * a.dueDate.localeCompare(b.dueDate)
  }
  return dir * a[sortKey.value].localeCompare(b[sortKey.value], undefined, { numeric: true })
}
const visible = computed(() => {
  const q = search.value.trim().toLowerCase()
  return props.orders.filter((o) => {
    if (hidePlanned.value && (props.inPlan.has(o.workOrder) || (o.scheduledOn && o.scheduledOn !== props.planDate))) return false
    if (onlyPastDue.value && deliveryOf(o.dueDate, today) !== 'PAST_DUE') return false
    return !q || o.workOrder.toLowerCase().includes(q) || o.partNumber.toLowerCase().includes(q)
  }).sort(compare)
})

const deliveryRank: Record<string, number> = { PAST_DUE: 0, AT_RISK: 1, ON_TIME: 2, NONE: 3 }
interface Group { key: string, label: string, delivery: Delivery | null, orders: ReleasedOrder[], qty: number }
const groups = computed<Group[]>(() => {
  if (groupKey.value === 'none') return [{ key: 'all', label: '', delivery: null, orders: visible.value, qty: 0 }]
  const map = new Map<string, Group>()
  for (const o of visible.value) {
    const delivery = deliveryOf(o.dueDate, today)
    const key = groupKey.value === 'delivery' ? (delivery ?? 'NONE')
      : groupKey.value === 'dueDate' ? (o.dueDate ?? '')
        : o[groupKey.value]
    let group = map.get(key)
    if (!group) {
      const label = groupKey.value === 'delivery' ? t(delivery ? `scheduling.delivery.${delivery}` : 'scheduling.noDueDate')
        : groupKey.value === 'dueDate' ? (o.dueDate ? formatPlanDate(o.dueDate) : t('scheduling.noDueDate'))
          : key
      group = { key, label, delivery: groupKey.value === 'partNumber' || groupKey.value === 'plannerCode' ? null : delivery, orders: [], qty: 0 }
      map.set(key, group)
    }
    group.orders.push(o)
    group.qty += o.qtyOpen
  }
  const list = [...map.values()]
  if (groupKey.value === 'delivery') return list.sort((a, b) => deliveryRank[a.key]! - deliveryRank[b.key]!)
  if (groupKey.value === 'dueDate') return list.sort((a, b) => (!a.key ? 1 : !b.key ? -1 : a.key.localeCompare(b.key)))
  // Parte o planner code: primero los grupos más grandes (más piezas sin cambio de modelo)
  return list.sort((a, b) => b.qty - a.qty || a.key.localeCompare(b.key))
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
      <v-icon icon="mdi-database-arrow-down-outline" size="20" class="text-medium-emphasis" />
      <span class="text-title-small font-weight-bold">{{ t('scheduling.releasedTitle') }}</span>
      <v-chip variant="tonal" label>
        {{ visible.length }}
      </v-chip>
      <v-spacer />
      <v-text-field
        v-model="search"
        :placeholder="t('scheduling.searchOrdersShort')"
        prepend-inner-icon="mdi-magnify"
        clearable
        class="released__search eps-slim-field"
        :aria-label="t('scheduling.searchOrders')"
      />
    </div>

    <div class="released__toolbar">
      <v-checkbox-btn
        v-if="canEdit"
        v-tooltip:top="t('scheduling.selectAll')"
        :model-value="allSelected"
        :indeterminate="selected.length > 0 && !allSelected"
        class="released__check"
        :aria-label="t('scheduling.selectAll')"
        @update:model-value="toggleAll"
      />
      <v-chip-group v-model="filters" multiple class="py-0">
        <v-chip value="hidePlanned" filter variant="outlined">
          {{ t('scheduling.hidePlanned') }}
        </v-chip>
        <v-chip value="pastDue" filter variant="outlined" color="error" :disabled="!pastDueCount">
          {{ t('scheduling.onlyPastDue', { n: pastDueCount }) }}
        </v-chip>
      </v-chip-group>
      <v-spacer />

      <v-menu location="bottom end" offset="4">
        <template #activator="{ props: activator }">
          <v-btn v-tooltip:top="t('scheduling.groupTip')" v-bind="activator" size="small" variant="text" prepend-icon="mdi-format-list-group" class="released__tool" :class="{ 'text-primary': groupKey !== 'none' }">
            {{ groupKey === 'none' ? t('scheduling.group') : t(`scheduling.groupShort.${groupKey}`) }}
          </v-btn>
        </template>
        <v-list min-width="200">
          <v-list-subheader>{{ t('scheduling.group') }}</v-list-subheader>
          <v-list-item
            v-for="option in groupOptions"
            :key="option.value"
            :prepend-icon="option.icon"
            :title="t(`scheduling.groupBy.${option.value}`)"
            :active="groupKey === option.value"
            color="primary"
            @click="groupKey = option.value"
          >
            <template v-if="groupKey === option.value" #append>
              <v-icon icon="mdi-check" size="16" />
            </template>
          </v-list-item>
        </v-list>
      </v-menu>

      <v-menu location="bottom end" offset="4" :close-on-content-click="false">
        <template #activator="{ props: activator }">
          <v-btn
            v-tooltip:top="t('scheduling.sortTip', { by: t(`scheduling.sortBy.${sortKey}`), dir: t(sortDesc ? 'scheduling.sortDesc' : 'scheduling.sortAsc') })"
            v-bind="activator"
            size="small"
            variant="text"
            :prepend-icon="sortDesc ? 'mdi-sort-descending' : 'mdi-sort-ascending'"
            class="released__tool"
          >
            {{ t(`scheduling.sortShort.${sortKey}`) }}
          </v-btn>
        </template>
        <v-list min-width="200">
          <v-list-subheader>{{ t('scheduling.arrange') }}</v-list-subheader>
          <v-list-item
            v-for="option in sortOptions"
            :key="option.value"
            :prepend-icon="option.icon"
            :title="t(`scheduling.sortBy.${option.value}`)"
            :active="sortKey === option.value"
            color="primary"
            @click="pickSort(option.value)"
          >
            <template v-if="sortKey === option.value" #append>
              <v-icon v-tooltip:top="t(sortDesc ? 'scheduling.sortDesc' : 'scheduling.sortAsc')" :icon="sortDesc ? 'mdi-arrow-down' : 'mdi-arrow-up'" size="16" />
            </template>
          </v-list-item>
        </v-list>
      </v-menu>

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

    <v-divider />

    <EpsErrorAlert v-if="error" :error="error" class="ma-3" />

    <div ref="listEl" class="released__list">
      <template v-for="group in groups" :key="group.key">
        <div v-if="groupKey !== 'none' && group.orders.length" class="released__group">
          <v-icon v-if="group.delivery" :icon="deliveryStyle[group.delivery].icon" :color="deliveryStyle[group.delivery].color" size="14" />
          <SchedulingPartChip v-if="groupKey === 'partNumber'" :part-number="group.key" />
          <span v-else>{{ group.label }}</span>
          <span class="released__group-meta">{{ t('scheduling.groupMeta', { n: group.orders.length, qty: group.qty.toLocaleString() }) }}</span>
        </div>
      <div
        v-for="order in group.orders"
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
      </template>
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
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 8px 12px 4px;
}

.released__search {
  flex: 0 1 200px;
  min-width: 140px;
}

.released__toolbar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 4px 8px;
  padding: 0 12px 6px 2px;
}

.released__tool {
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

/* Encabezado de grupo: fijo al desplazar la lista */
.released__group {
  position: sticky;
  top: 0;
  z-index: 1;
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 4px 12px;
  font-size: 0.75rem;
  font-weight: 600;
  background: rgb(var(--v-theme-background));
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}

.released__group-meta {
  margin-inline-start: auto;
  font-weight: 400;
  font-variant-numeric: tabular-nums;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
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
  padding: 5px 10px 5px 2px;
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
