<!-- Órdenes liberadas en el ERP para la línea: origen del plan. Se arrastran al plan (por la manija; si la tomada está
     seleccionada, van todas las seleccionadas), se agregan con + o con la barra de selección. Búsqueda, filtros
     (estatus, entrega, planner code), grupos y orden con SchedulingOrderToolbar (estado propio de esta tarjeta).
     Hold: la orden sigue liberada en el ERP pero está detenida en EPS (falta de material…); no se agrega al plan.
     Cada grupo se selecciona completo con su casilla y se arrastra completo por la manija de su encabezado
     (data-group-ids); los encabezados tienen data-id "group:…" y no cuentan como órdenes al soltar.
     Estilos de filas compartidos con el plan: "Listas de órdenes" en assets/css/main.scss. -->
<script setup lang="ts">
import { useLocalStorage } from '@vueuse/core'
import type { OrderViewState, ViewOrder, ViewStatus } from '~/composables/useOrderView'

const props = defineProps<{
  orders: ReleasedOrder[]
  /** Órdenes que ya están en el plan del día (se marcan y no se vuelven a agregar) */
  inPlan: Set<string>
  canEdit: boolean
  planDate: string
  error: EpsError | null
  onHold: (workOrders: string[], reason: HoldReason, note: string) => Promise<EpsError | null>
  onClearHold: (workOrders: string[], note: string) => Promise<EpsError | null>
}>()

const emit = defineEmits<{
  add: [orders: ReleasedOrder[]]
  /** Órdenes del plan soltadas aquí: se quitan del plan */
  remove: [workOrders: string[]]
}>()
const { t } = useI18n()

function statusOf(o: ReleasedOrder): ViewStatus {
  if (o.hold) return 'ON_HOLD'
  if (props.inPlan.has(o.workOrder)) return 'IN_PLAN'
  if (o.scheduledOn && o.scheduledOn !== props.planDate) return 'SCHEDULED'
  return 'AVAILABLE'
}
const defaults: OrderViewState = {
  search: '', status: ['AVAILABLE', 'ON_HOLD'], delivery: [], plannerCodes: [], group: [], sort: [{ key: 'dueDate', desc: false }], dateField: 'dueDate', dateFrom: null, dateTo: null,
}
const { state, items, visibleItems, toggleCollapse, collapseAll } = useOrderView<ReleasedOrder>(() => props.orders.map(o => ({
  item: o,
  view: {
    workOrder: o.workOrder, partNumber: o.partNumber, plannerCode: o.plannerCode, dueDate: o.dueDate,
    releasedAt: o.releasedAt, qty: o.qtyOpen, status: statusOf(o), hold: o.hold, priority: null,
  } satisfies ViewOrder,
})), defaults)
/** Hay algún grupo expandido (el botón colapsa todo; si no, expande todo) */
const anyExpanded = computed(() => items.value.some(i => i.kind === 'group' && !i.collapsed))
// Campos visibles (engrane): por omisión solo la fecha compromiso; se recuerda en el navegador
const fieldOptions = computed(() => [
  { value: 'dueDate', title: t('scheduling.field.dueDate') },
  { value: 'qtyOpen', title: t('scheduling.field.qtyOpen') },
  { value: 'plannerCode', title: t('scheduling.field.plannerCode') },
  { value: 'releasedAt', title: t('scheduling.field.releasedAt') },
])
const fields = useLocalStorage<string[]>('eps.scheduling.fields.released', ['dueDate'])
const show = (field: string) => fields.value.includes(field)
const plannerCodes = computed(() => [...new Set(props.orders.map(o => o.plannerCode))].sort())

/** Se puede agregar al plan: ni en el plan ni en hold */
const addable = (o: ReleasedOrder) => !props.inPlan.has(o.workOrder) && !o.hold

// Selección
const selected = ref<string[]>([])
const selectable = computed(() => visibleItems.value.filter(o => !props.inPlan.has(o.workOrder)))
const selectAll = computed(() => (props.canEdit
  ? { all: selectable.value.length > 0 && selectable.value.every(o => selected.value.includes(o.workOrder)), some: selected.value.length > 0 }
  : null))
function toggleAll() {
  selected.value = selectAll.value?.all ? [] : selectable.value.map(o => o.workOrder)
}
// Lo que deja de verse o entra al plan sale de la selección
watch(selectable, (list) => {
  const ok = new Set(list.map(o => o.workOrder))
  if (selected.value.some(wo => !ok.has(wo))) selected.value = selected.value.filter(wo => ok.has(wo))
})
// En el orden en que se seleccionaron (orden por orden o grupo por grupo): así llegan al plan
const byWo = computed(() => new Map(props.orders.map(o => [o.workOrder, o])))
const selectedOrders = computed(() => selected.value.map(wo => byWo.value.get(wo)).filter((o): o is ReleasedOrder => Boolean(o)))
const selectedAddable = computed(() => selectedOrders.value.filter(addable))
const selectedHeld = computed(() => selectedOrders.value.filter(o => o.hold))

/** Selección de un grupo completo (las que se pueden seleccionar) */
function groupState(list: ReleasedOrder[]) {
  const ids = list.filter(o => !props.inPlan.has(o.workOrder)).map(o => o.workOrder)
  const n = ids.filter(id => selected.value.includes(id)).length
  return { ids, all: ids.length > 0 && n === ids.length, some: n > 0 }
}
function toggleGroup(list: ReleasedOrder[]) {
  const { ids, all } = groupState(list)
  selected.value = all ? selected.value.filter(id => !ids.includes(id)) : [...new Set([...selected.value, ...ids])]
}

function addSelected() {
  emit('add', selectedAddable.value)
  selected.value = []
}

// Hold (una orden desde su menú o las seleccionadas)
const holdOpen = ref(false)
const holdMode = ref<'hold' | 'clear'>('hold')
const holdTargets = ref<string[]>([])
function openHold(mode: 'hold' | 'clear', workOrders: string[]) {
  holdMode.value = mode
  holdTargets.value = workOrders
  holdOpen.value = true
}
async function confirmHold(reason: HoldReason | null, note: string) {
  const error = reason
    ? await props.onHold(holdTargets.value, reason, note)
    : await props.onClearHold(holdTargets.value, note)
  if (!error) selected.value = []
  return error
}
const holdTip = (hold: OrderHold) => [t(`scheduling.holdReason.${hold.reason}`), hold.note].filter(Boolean).join(': ')

// Origen del arrastre: se copia al plan (el ERP no cambia). Con varias seleccionadas viajan las que se pueden agregar.
const listEl = ref<HTMLElement | null>(null)
useSortableList(listEl, () => ({
  // put: soltar aquí órdenes del plan las quita del plan
  group: { name: 'plan-orders', pull: 'clone', put: true },
  sort: false,
  handle: '.drag-handle',
  disabled: !props.canEdit,
}), {
  selected: () => selectedAddable.value.map(o => o.workOrder),
  onDrop: ids => emit('remove', ids),
})
</script>

<template>
  <v-card variant="flat" class="border orders-card">
    <div class="orders-card__header">
      <v-icon icon="mdi-database-arrow-down-outline" size="20" class="text-medium-emphasis" />
      <span class="text-title-small font-weight-bold">{{ t('scheduling.releasedTitle') }}</span>
      <v-chip variant="tonal" label>
        {{ visibleItems.length }}
      </v-chip>
      <v-spacer />
      <v-text-field
        v-model="state.search"
        :placeholder="t('scheduling.searchOrdersShort')"
        prepend-inner-icon="mdi-magnify"
        clearable
        class="orders-card__search eps-slim-field"
        :aria-label="t('scheduling.searchOrders')"
      />
    </div>

    <SchedulingOrderToolbar
      v-model:state="state"
      v-model:fields="fields"
      :date-fields="['dueDate', 'releasedAt']"
      :statuses="['AVAILABLE', 'ON_HOLD', 'IN_PLAN', 'SCHEDULED']"
      :sorts="['dueDate', 'releasedAt', 'workOrder', 'partNumber', 'qty', 'status']"
      :groups="['dueDate', 'releasedAt', 'delivery', 'status', 'hold', 'partNumber', 'plannerCode']"
      :planner-codes="plannerCodes"
      :field-options="fieldOptions"
      :defaults="defaults"
      :select-all="selectAll"
      @toggle-all="toggleAll"
    >
      <v-btn
        v-if="state.group.length"
        v-tooltip:top="anyExpanded ? t('scheduling.collapseAll') : t('scheduling.expandAll')"
        :icon="anyExpanded ? 'mdi-unfold-less-horizontal' : 'mdi-unfold-more-horizontal'"
        size="x-small"
        variant="text"
        class="view-bar__btn"
        :aria-label="anyExpanded ? t('scheduling.collapseAll') : t('scheduling.expandAll')"
        @click="collapseAll(anyExpanded)"
      />
    </SchedulingOrderToolbar>

    <!-- Acciones sobre la selección -->
    <v-expand-transition>
      <div v-if="canEdit && selected.length" class="orders-card__selection">
        <span class="font-weight-medium">{{ t('scheduling.nSelected', { n: selected.length }) }}</span>
        <v-spacer />
        <v-btn v-if="selectedAddable.length" size="small" variant="flat" color="primary" prepend-icon="mdi-playlist-plus" @click="addSelected">
          {{ t('scheduling.addSelected', { n: selectedAddable.length }) }}
        </v-btn>
        <v-btn size="small" variant="text" color="error" prepend-icon="mdi-pause-octagon-outline" @click="openHold('hold', selected)">
          {{ t('scheduling.hold') }}
        </v-btn>
        <v-btn v-if="selectedHeld.length" size="small" variant="text" color="success" prepend-icon="mdi-play-circle-outline" @click="openHold('clear', selectedHeld.map(o => o.workOrder))">
          {{ t('scheduling.clearHold') }}
        </v-btn>
        <v-btn v-tooltip:top="t('scheduling.clearSelection')" icon="mdi-close" size="x-small" variant="text" :aria-label="t('scheduling.clearSelection')" @click="selected = []" />
      </div>
    </v-expand-transition>

    <v-divider />

    <EpsErrorAlert v-if="error" :error="error" class="ma-3" />

    <div ref="listEl" class="orders-card__list">
      <template v-for="item in items" :key="item.id">
        <div
          v-if="item.kind === 'group'"
          :style="{ '--depth': item.depth }"
          class="orders-group sortable-item"
          :data-id="item.id"
          :data-group-ids="item.orders.filter(addable).map(o => o.workOrder).join('\n')"
        >
          <span class="order-row__grip">
            <v-icon v-if="canEdit && item.orders.some(addable)" v-tooltip:top="t('scheduling.dragGroupTip')" icon="mdi-drag-vertical" class="drag-handle" :aria-label="t('scheduling.dragGroupTip')" />
          </span>
          <v-checkbox-btn
            v-if="canEdit"
            :model-value="groupState(item.orders).all"
            :indeterminate="groupState(item.orders).some && !groupState(item.orders).all"
            :disabled="!groupState(item.orders).ids.length"
            class="order-row__check"
            :aria-label="t('scheduling.selectGroup', { group: item.label })"
            @update:model-value="toggleGroup(item.orders)"
          />
          <v-btn
            :icon="item.collapsed ? 'mdi-chevron-right' : 'mdi-chevron-down'"
            size="x-small"
            variant="text"
            class="orders-group__toggle"
            :aria-label="item.collapsed ? t('scheduling.expandGroup') : t('scheduling.collapseGroup')"
            @click="toggleCollapse(item.id)"
          />
          <v-icon v-if="item.delivery" :icon="deliveryStyle[item.delivery].icon" :color="deliveryStyle[item.delivery].color" size="14" />
          <SchedulingPartChip v-if="item.field === 'partNumber'" :part-number="item.key" />
          <span v-else>{{ item.label }}</span>
          <span class="orders-group__meta">
            <!-- Colapsado: resumen del grupo -->
            <template v-if="item.collapsed">
              <span v-if="item.summary.parts > 1">{{ t('scheduling.summaryParts', { n: item.summary.parts }) }} ·</span>
              <span v-if="item.summary.firstDue">{{ t('scheduling.summaryDue', { date: formatPlanDate(item.summary.firstDue) }) }} ·</span>
              <span v-if="item.summary.pastDue" class="text-error">{{ t('scheduling.summaryPastDue', { n: item.summary.pastDue }) }} ·</span>
              <span v-if="item.summary.held" class="text-error">{{ t('scheduling.summaryHeld', { n: item.summary.held }) }} ·</span>
            </template>
            {{ t('scheduling.groupMeta', { n: item.orders.length, qty: item.qty.toLocaleString() }) }}
          </span>
        </div>
        <template v-else>
          <div
          v-for="order in [item.order]"
          :key="order.workOrder"
          :style="{ '--depth': item.depth }"
          :data-id="order.workOrder"
          class="sortable-item order-row"
          :class="{
            'order-row--muted': inPlan.has(order.workOrder),
            'order-row--held': order.hold,
            'order-row--selected': selected.includes(order.workOrder),
          }"
        >
          <span class="order-row__grip">
            <v-icon v-if="canEdit && addable(order)" icon="mdi-drag-vertical" class="drag-handle" :aria-label="t('scheduling.dragHint')" />
          </span>
          <v-checkbox-btn
            v-if="canEdit"
            v-model="selected"
            :value="order.workOrder"
            :disabled="inPlan.has(order.workOrder)"
            class="order-row__check"
            :aria-label="order.workOrder"
          />
          <div class="order-row__main">
            <div class="order-row__title">
              <span class="font-weight-bold">{{ order.workOrder }}</span>
              <SchedulingPartChip :part-number="order.partNumber" />
              <v-chip v-if="order.hold" v-tooltip:top="holdTip(order.hold)" color="error" variant="tonal" prepend-icon="mdi-pause-octagon-outline" label>
                {{ t('scheduling.onHold') }}
              </v-chip>
            </div>
            <div v-if="show('qtyOpen') || show('plannerCode') || (show('releasedAt') && order.releasedAt) || (order.scheduledOn && !inPlan.has(order.workOrder))" class="order-row__meta order-row__meta--dots">
              <span v-if="show('qtyOpen')" v-tooltip:top="t('scheduling.qtyOpenTip')">{{ t('scheduling.qtyOpen', { open: order.qtyOpen, total: order.qtyOrdered }) }}</span>
              <span v-if="show('plannerCode')">{{ order.plannerCode }}</span>
              <span v-if="show('releasedAt') && order.releasedAt" v-tooltip:top="t('scheduling.releasedAtTip')">{{ t('scheduling.releasedOn', { date: formatPlanDate(order.releasedAt) }) }}</span>
              <span v-if="order.scheduledOn && !inPlan.has(order.workOrder)" class="text-info">
                {{ t('scheduling.scheduledOn', { date: formatPlanDate(order.scheduledOn) }) }}
              </span>
            </div>
          </div>
          <SchedulingDueChip v-if="show('dueDate')" :due-date="order.dueDate" />
          <div class="order-row__actions">
            <v-icon v-if="inPlan.has(order.workOrder)" v-tooltip:top="t('scheduling.alreadyInPlan')" icon="mdi-check-circle" color="success" size="18" class="order-row__state" />
            <v-btn
              v-else-if="canEdit && addable(order)"
              v-tooltip:top="t('scheduling.addToPlan')"
              icon="mdi-plus"
              size="x-small"
              variant="text"
              color="primary"
              :aria-label="t('scheduling.addToPlan')"
              @click="emit('add', [order])"
            />
            <span v-else class="order-row__state" />
            <v-menu v-if="canEdit && !inPlan.has(order.workOrder)" location="bottom end" offset="4">
              <template #activator="{ props: activator }">
                <v-btn v-bind="activator" icon="mdi-dots-horizontal" size="x-small" variant="text" class="order-row__more" :aria-label="t('scheduling.orderActions')" />
              </template>
              <v-list min-width="200">
                <v-list-subheader>{{ order.workOrder }}</v-list-subheader>
                <v-list-item
                  prepend-icon="mdi-pause-octagon-outline"
                  :title="order.hold ? t('scheduling.changeHold') : t('scheduling.hold')"
                  :subtitle="order.hold ? holdTip(order.hold) : undefined"
                  @click="openHold('hold', [order.workOrder])"
                />
                <v-list-item v-if="order.hold" prepend-icon="mdi-play-circle-outline" base-color="success" :title="t('scheduling.clearHold')" @click="openHold('clear', [order.workOrder])" />
              </v-list>
            </v-menu>
            <span v-else class="order-row__state" />
          </div>
        </div>
        </template>
      </template>
      <div v-if="!visibleItems.length" class="orders-card__empty">
        {{ orders.length ? t('scheduling.noMatches') : t('scheduling.noReleased') }}
      </div>
    </div>

    <SchedulingHoldDialog v-model="holdOpen" :work-orders="holdTargets" :mode="holdMode" :on-confirm="confirmHold" />
  </v-card>
</template>
