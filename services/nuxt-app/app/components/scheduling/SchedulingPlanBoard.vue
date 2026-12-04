<!-- Plan del día en secuencia. Se reordena arrastrando por la manija (si la tomada está seleccionada, van todas las
     seleccionadas) y recibe órdenes arrastradas desde las liberadas del ERP. Misma barra de vista que las liberadas
     (filtros, grupos, orden; estado propio): reordenar arrastrando solo con la vista en "Secuencia" sin agrupar.
     Cantidad y prioridad se editan en la fila; menú por orden y barra para las seleccionadas (inicio / final,
     prioridad, hold, quitar). El cambio de número de parte (setup) se marca con su badge.
     Estilos de filas compartidos: "Listas de órdenes" en assets/css/main.scss. -->
<script setup lang="ts">
import { useLocalStorage } from '@vueuse/core'
import type { DraftOrder } from '~/composables/useScheduling'
import type { OrderViewState, ViewOrder, ViewStatus } from '~/composables/useOrderView'

const props = defineProps<{
  orders: DraftOrder[]
  status: PlanStatus
  canEdit: boolean
  setups: number
  totalQty: number
  /** Avance por orden (estatus en el plan liberado) */
  progress: PlanProgress[]
  /** Órdenes del ERP por work order (planner code, fecha de liberación y hold) */
  released: Map<string, ReleasedOrder>
  lines: PlanLine[]
  lineId: string
  onMoveLine: (workOrder: string, toLineId: string, note: string) => Promise<EpsError | null>
  onHold: (workOrders: string[], reason: HoldReason, note: string) => Promise<EpsError | null>
  onClearHold: (workOrders: string[], note: string) => Promise<EpsError | null>
}>()

const emit = defineEmits<{
  drop: [workOrders: string[], beforeId: string | null]
  move: [workOrders: string[], beforeId: string | null]
  update: [workOrders: string[], patch: Partial<Pick<PlanOrderInput, 'qtyPlanned' | 'priority' | 'note'>>]
  remove: [workOrders: string[]]
  /** Nueva secuencia completa (orden de la vista) */
  applyOrder: [workOrders: string[]]
  groupByPart: []
  sortByDue: []
  suggest: []
}>()

const { t } = useI18n()
const progressByWo = computed(() => new Map(props.progress.map(row => [row.workOrder, row])))
const sequenceOf = computed(() => new Map(props.orders.map((o, i) => [o.workOrder, i])))
const priorities: Priority[] = ['NORMAL', 'HIGH', 'URGENT']

const holdOf = (wo: string) => props.released.get(wo)?.hold ?? null
function statusOf(o: DraftOrder): ViewStatus {
  if (holdOf(o.workOrder)) return 'ON_HOLD'
  return progressByWo.value.get(o.workOrder)?.orderStatus ?? 'PENDING'
}
const defaults: OrderViewState = {
  search: '', status: [], delivery: [], plannerCodes: [], group: [], sort: [{ key: 'sequence', desc: false }], dateField: 'dueDate', dateFrom: null, dateTo: null,
}
const { state, items, visibleItems, displayOrder, toggleCollapse, collapseAll, isSequence, bySequence } = useOrderView<DraftOrder>(() => props.orders.map(o => ({
  item: o,
  view: {
    workOrder: o.workOrder, partNumber: o.partNumber, plannerCode: props.released.get(o.workOrder)?.plannerCode ?? null,
    dueDate: o.dueDate, releasedAt: props.released.get(o.workOrder)?.releasedAt ?? null, qty: o.qtyPlanned,
    status: statusOf(o), hold: holdOf(o.workOrder), priority: o.priority,
  } satisfies ViewOrder,
})), defaults)
/** Hay algún grupo expandido (el botón colapsa todo; si no, expande todo) */
const anyExpanded = computed(() => items.value.some(i => i.kind === 'group' && !i.collapsed))
// Campos visibles (engrane): por omisión solo la fecha compromiso; se recuerda en el navegador
const fieldOptions = computed(() => [
  { value: 'plannerCode', title: t('scheduling.field.plannerCode') },
  { value: 'partQty', title: t('scheduling.field.partPlanned') },
  { value: 'releasedAt', title: t('scheduling.field.releasedAt') },
  { value: 'dueDate', title: t('scheduling.field.dueDate') },
])
const fields = useLocalStorage<string[]>('eps.scheduling.fields.plan.v2', ['dueDate'])
/** Piezas planeadas por número de parte en el plan */
const partPlanned = computed(() => {
  const totals = new Map<string, number>()
  for (const o of props.orders) totals.set(o.partNumber, (totals.get(o.partNumber) ?? 0) + o.qtyPlanned)
  return totals
})
// Detalle por fila (colapsable)
const expanded = ref(new Set<string>())
function toggleDetail(wo: string) {
  const next = new Set(expanded.value)
  if (next.has(wo)) next.delete(wo)
  else next.add(wo)
  expanded.value = next
}
const show = (field: string) => fields.value.includes(field)
const plannerCodes = computed(() => [...new Set(props.orders.map(o => props.released.get(o.workOrder)?.plannerCode).filter((c): c is string => Boolean(c)))].sort())

/** La fila inicia un cambio de modelo (setup) respecto a la anterior en la secuencia */
const isSetup = (o: DraftOrder) => {
  const i = sequenceOf.value.get(o.workOrder) ?? 0
  return i > 0 && props.orders[i - 1]!.partNumber !== o.partNumber
}

// Selección
const selected = ref<string[]>([])
const selectAll = computed(() => (props.canEdit
  ? { all: visibleItems.value.length > 0 && visibleItems.value.every(o => selected.value.includes(o.workOrder)), some: selected.value.length > 0 }
  : null))
function toggleAll() {
  selected.value = selectAll.value?.all ? [] : visibleItems.value.map(o => o.workOrder)
}
watch(() => props.orders, (list) => {
  const ok = new Set(list.map(o => o.workOrder))
  if (selected.value.some(wo => !ok.has(wo))) selected.value = selected.value.filter(wo => ok.has(wo))
})
/** Seleccionadas en el orden de la secuencia */
const selectedInSequence = computed(() => props.orders.filter(o => selected.value.includes(o.workOrder)))
const selectedRemovable = computed(() => selectedInSequence.value.filter(o => !o.started).map(o => o.workOrder))
const selectedHeld = computed(() => selectedInSequence.value.filter(o => holdOf(o.workOrder)).map(o => o.workOrder))
/** Selección de un grupo completo */
function groupState(list: DraftOrder[]) {
  const ids = list.map(o => o.workOrder)
  const n = ids.filter(id => selected.value.includes(id)).length
  return { ids, all: ids.length > 0 && n === ids.length, some: n > 0 }
}
function toggleGroup(list: DraftOrder[]) {
  const { ids, all } = groupState(list)
  selected.value = all ? selected.value.filter(id => !ids.includes(id)) : [...new Set([...selected.value, ...ids])]
}

function moveSelected(where: 'top' | 'bottom') {
  const ids = selectedInSequence.value.map(o => o.workOrder)
  const rest = props.orders.filter(o => !ids.includes(o.workOrder))
  emit('move', ids, where === 'top' ? (rest[0]?.workOrder ?? null) : null)
}
function removeSelected() {
  emit('remove', selectedRemovable.value)
  selected.value = []
}

const listEl = ref<HTMLElement | null>(null)
useSortableList(listEl, () => ({
  // pull: se pueden arrastrar de regreso a las liberadas para quitarlas del plan
  group: { name: 'plan-orders', pull: true, put: true },
  handle: '.drag-handle',
  // Reordenar solo viendo la secuencia; soltar desde liberadas siempre
  // Reordenar (órdenes o grupos completos) con la vista en secuencia, agrupada o no
  sort: bySequence.value,
  disabled: !props.canEdit,
}), {
  selected: () => selected.value,
  onMove: (ids, beforeId) => emit('move', ids, beforeId),
  onDrop: (ids, beforeId) => emit('drop', ids, beforeId),
})

// Edición de la cantidad en la fila (una a la vez)
const editingQty = ref<string | null>(null)
const qtyDraft = ref<string | number>('')
function startQty(order: DraftOrder) {
  qtyDraft.value = order.qtyPlanned
  editingQty.value = order.workOrder
}
function commitQty(order: DraftOrder) {
  if (editingQty.value !== order.workOrder) return
  setQty(order, qtyDraft.value)
  editingQty.value = null
}
function setQty(order: DraftOrder, value: string | number) {
  const qty = Math.round(Number(value))
  if (qty > 0 && qty !== order.qtyPlanned) emit('update', [order.workOrder], { qtyPlanned: qty })
}
/** La vista (orden y grupos) pasa a ser la secuencia del plan; la vista (grupos, filtros, orden) no cambia */
function applyViewOrder() {
  emit('applyOrder', displayOrder.value.map(o => o.workOrder))
}
const firstOther = (o: DraftOrder) => props.orders.find(x => x.workOrder !== o.workOrder)?.workOrder ?? null

// Nota de una orden
const noteDialog = ref(false)
const noteOrder = ref<DraftOrder | null>(null)
const noteText = ref('')
function openNote(order: DraftOrder) {
  noteOrder.value = order
  noteText.value = order.note ?? ''
  noteDialog.value = true
}
function saveNote() {
  if (noteOrder.value) emit('update', [noteOrder.value.workOrder], { note: noteText.value.trim() || null })
  noteDialog.value = false
}

// Mover a otra línea (caso especial, nota obligatoria)
const moveDialog = ref(false)
const moveOrder = ref<DraftOrder | null>(null)
const moveLine = ref<string | null>(null)
const moveNote = ref('')
const moveError = ref<EpsError | null>(null)
const moving = ref(false)
const otherLines = computed(() => props.lines.filter(l => l.lineId !== props.lineId).map(l => ({ title: l.name, value: l.lineId })))
function openMove(order: DraftOrder) {
  moveOrder.value = order
  moveLine.value = null
  moveNote.value = ''
  moveError.value = null
  moveDialog.value = true
}
async function confirmMove() {
  if (!moveOrder.value || !moveLine.value) return
  moving.value = true
  moveError.value = await props.onMoveLine(moveOrder.value.workOrder, moveLine.value, moveNote.value.trim())
  moving.value = false
  if (!moveError.value) moveDialog.value = false
}

// Hold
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
</script>

<template>
  <v-card variant="flat" class="border orders-card">
    <div class="orders-card__header">
      <v-icon icon="mdi-format-list-numbered" size="20" class="text-medium-emphasis" />
      <span class="text-title-small font-weight-bold">{{ t('scheduling.planTitle') }}</span>
      <v-chip variant="tonal" label>
        {{ orders.length }}
      </v-chip>
      <v-chip v-tooltip:top="t('scheduling.setupsTip')" variant="tonal" color="secondary" prepend-icon="mdi-swap-horizontal" label>
        {{ t('scheduling.setups', { n: setups }) }}
      </v-chip>
      <v-chip variant="tonal" prepend-icon="mdi-counter" label>
        {{ t('common.pieces', { n: totalQty.toLocaleString() }) }}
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
      :date-fields="['releasedAt', 'dueDate']"
      :statuses="['PENDING', 'IN_PROGRESS', 'COMPLETED', 'CARRIED_OVER', 'ON_HOLD']"
      :sorts="['sequence', 'releasedAt', 'dueDate', 'priority', 'workOrder', 'partNumber', 'qty', 'status']"
      :groups="['partNumber', 'priority', 'status', 'dueDate', 'delivery', 'hold', 'plannerCode']"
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
      <!-- Reordenar la secuencia (cambia el plan, no solo la vista) -->
      <v-menu v-if="canEdit" location="bottom end" offset="4">
        <template #activator="{ props: activator }">
          <v-btn
            v-tooltip:top="t('scheduling.resequenceTip')"
            v-bind="activator"
            size="small"
            variant="text"
            prepend-icon="mdi-auto-fix"
            class="view-bar__btn"
            :disabled="orders.length < 2"
          >
            {{ t('scheduling.resequence') }}
          </v-btn>
        </template>
        <v-list min-width="230" class="reseq">
          <v-list-subheader>{{ t('scheduling.reseqFromView') }}</v-list-subheader>
          <v-list-item
            prepend-icon="mdi-sort-variant"
            :title="t('scheduling.applyViewOrder')"
            :disabled="isSequence"
            @click="applyViewOrder"
          >
            <template v-if="isSequence" #append>
              <v-icon v-tooltip:top="t('scheduling.applyViewOrderOff')" icon="mdi-information-outline" size="14" />
            </template>
          </v-list-item>
          <v-divider />
          <v-list-subheader>{{ t('scheduling.reseqByRule') }}</v-list-subheader>
          <v-list-item prepend-icon="mdi-format-list-group" :title="t('scheduling.groupByPart')" @click="emit('groupByPart')">
            <template #append>
              <v-icon v-tooltip:top="t('scheduling.groupByPartHint')" icon="mdi-information-outline" size="14" class="reseq__info" />
            </template>
          </v-list-item>
          <v-list-item prepend-icon="mdi-calendar-arrow-right" :title="t('scheduling.sortByDue')" @click="emit('sortByDue')">
            <template #append>
              <v-icon v-tooltip:top="t('scheduling.sortByDueHint')" icon="mdi-information-outline" size="14" class="reseq__info" />
            </template>
          </v-list-item>
          <v-list-item prepend-icon="mdi-auto-fix" :title="t('scheduling.suggest')" @click="emit('suggest')">
            <template #append>
              <v-icon v-tooltip:top="t('scheduling.suggestHint')" icon="mdi-information-outline" size="14" class="reseq__info" />
            </template>
          </v-list-item>
        </v-list>
      </v-menu>
    </SchedulingOrderToolbar>

    <!-- Acciones sobre la selección -->
    <v-expand-transition>
      <div v-if="canEdit && selected.length" class="orders-card__selection">
        <span class="font-weight-medium">{{ t('scheduling.nSelected', { n: selected.length }) }}</span>
        <v-spacer />
        <v-btn v-tooltip:top="t('scheduling.toTop')" icon="mdi-format-vertical-align-top" size="x-small" variant="text" :aria-label="t('scheduling.toTop')" @click="moveSelected('top')" />
        <v-btn v-tooltip:top="t('scheduling.toBottom')" icon="mdi-format-vertical-align-bottom" size="x-small" variant="text" :aria-label="t('scheduling.toBottom')" @click="moveSelected('bottom')" />
        <v-menu location="bottom end" offset="4">
          <template #activator="{ props: activator }">
            <v-btn v-bind="activator" size="small" variant="text" prepend-icon="mdi-flag-outline">
              {{ t('scheduling.priorityShort') }}
            </v-btn>
          </template>
          <v-list min-width="160">
            <v-list-subheader>{{ t('scheduling.priorityTip') }}</v-list-subheader>
            <v-list-item v-for="p in priorities" :key="p" :title="t(`scheduling.priority.${p}`)" @click="emit('update', selected, { priority: p })">
              <template #prepend>
                <v-icon :icon="priorityStyle[p].icon" :color="priorityStyle[p].color" />
              </template>
            </v-list-item>
          </v-list>
        </v-menu>
        <v-btn size="small" variant="text" color="error" prepend-icon="mdi-pause-octagon-outline" @click="openHold('hold', selected)">
          {{ t('scheduling.hold') }}
        </v-btn>
        <v-btn v-if="selectedHeld.length" size="small" variant="text" color="success" prepend-icon="mdi-play-circle-outline" @click="openHold('clear', selectedHeld)">
          {{ t('scheduling.clearHold') }}
        </v-btn>
        <v-btn v-if="selectedRemovable.length" size="small" variant="text" color="error" prepend-icon="mdi-playlist-remove" @click="removeSelected">
          {{ t('scheduling.removeN', { n: selectedRemovable.length }) }}
        </v-btn>
        <v-btn v-tooltip:top="t('scheduling.clearSelection')" icon="mdi-close" size="x-small" variant="text" :aria-label="t('scheduling.clearSelection')" @click="selected = []" />
      </div>
    </v-expand-transition>

    <!-- Vista agrupada u ordenada: la secuencia no se cambia arrastrando -->
    <div v-if="canEdit && !bySequence && orders.length" class="orders-card__notice">
      <v-icon icon="mdi-information-outline" size="14" />
      <span>{{ t('scheduling.viewNotSequence') }}</span>
      <v-btn size="x-small" variant="text" color="primary" @click="state = { ...state, sort: [{ key: 'sequence', desc: false }], group: [] }">
        {{ t('scheduling.showSequence') }}
      </v-btn>
    </div>

    <v-divider />

    <div ref="listEl" class="orders-card__list" :class="{ 'orders-card__list--empty': !orders.length }">
      <template v-for="item in items" :key="item.id">
        <!-- Encabezado de grupo: con la vista en secuencia se arrastra por su manija y mueve el bloque completo del grupo
             (data-group-ids) antes del grupo donde se suelta. data-group-ids también lleva las órdenes de un grupo
             colapsado al arrastrar la selección. -->
        <div
          v-if="item.kind === 'group'"
          class="orders-group sortable-item"
          :style="{ '--depth': item.depth }"
          :data-id="item.id"
          :data-group-ids="item.orders.map(o => o.workOrder).join('\n')"
        >
          <span class="order-row__grip">
            <v-icon v-if="canEdit && bySequence" v-tooltip:top="t('scheduling.dragGroupPlanTip')" icon="mdi-drag-vertical" class="drag-handle" :aria-label="t('scheduling.dragGroupPlanTip')" />
          </span>
          <v-checkbox-btn
            v-if="canEdit"
            :model-value="groupState(item.orders).all"
            :indeterminate="groupState(item.orders).some && !groupState(item.orders).all"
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
            'order-row--urgent': order.priority === 'URGENT',
            'order-row--held': holdOf(order.workOrder),
            'order-row--selected': selected.includes(order.workOrder),
          }"
        >
          <span class="order-row__grip">
            <v-icon v-if="canEdit" icon="mdi-drag-vertical" class="drag-handle" :aria-label="t('scheduling.dragHint')" />
          </span>
          <v-checkbox-btn v-if="canEdit" v-model="selected" :value="order.workOrder" class="order-row__check" :aria-label="order.workOrder" />
          <span v-tooltip:top="t('scheduling.sequenceTip')" class="order-row__seq">{{ (sequenceOf.get(order.workOrder) ?? 0) + 1 }}</span>
          <!-- Un solo renglón: orden | parte | indicadores | campos opcionales; el resto en el detalle -->
          <div class="order-row__line">
            <span class="order-row__wo">{{ order.workOrder }}</span>
            <SchedulingPartChip :part-number="order.partNumber" class="order-row__pn" />
            <span class="order-row__flags">
              <v-icon v-if="isSetup(order)" v-tooltip:top="t('scheduling.setupTip')" icon="mdi-swap-horizontal" color="secondary" size="15" />
              <v-icon v-if="order.carried" v-tooltip:top="t('scheduling.carried')" icon="mdi-calendar-arrow-right" color="warning" size="15" />
              <v-icon v-if="holdOf(order.workOrder)" v-tooltip:top="`${t('scheduling.onHold')}: ${holdTip(holdOf(order.workOrder)!)}`" icon="mdi-pause-octagon-outline" color="error" size="15" />
              <v-icon v-if="order.note" v-tooltip:top="order.note" icon="mdi-note-text-outline" size="15" class="text-medium-emphasis" />
            </span>
            <span v-if="show('plannerCode') && released.get(order.workOrder)" class="order-row__cell">{{ released.get(order.workOrder)!.plannerCode }}</span>
          </div>
          <!-- Cantidad planeada: texto; se edita con "Editar cantidad" (menú ···) o doble clic -->
          <v-text-field
            v-if="editingQty === order.workOrder"
            v-model="qtyDraft"
            type="number"
            min="1"
            autofocus
            class="order-row__qty eps-num-field"
            :aria-label="t('scheduling.qtyPlanned')"
            @keydown.enter="commitQty(order)"
            @keydown.esc="editingQty = null"
            @blur="commitQty(order)"
          />
          <span
            v-else
            v-tooltip:top="canEdit ? t('scheduling.qtyPlannedEditTip') : t('scheduling.qtyPlanned')"
            class="order-row__amount"
            @dblclick="canEdit && startQty(order)"
          >{{ order.qtyPlanned.toLocaleString() }}</span>
          <span v-if="show('partQty')" v-tooltip:top="t('scheduling.partPlannedTip', { part: order.partNumber })" class="order-row__amount order-row__amount--part">
            Σ {{ (partPlanned.get(order.partNumber) ?? 0).toLocaleString() }}
          </span>

          <span
            v-if="show('releasedAt')"
            v-tooltip:top="released.get(order.workOrder)?.releasedAt ? `${t('scheduling.field.releasedAt')}: ${formatPlanDate(released.get(order.workOrder)!.releasedAt)}` : t('scheduling.field.releasedAt')"
            class="order-row__date"
          >
            {{ released.get(order.workOrder)?.releasedAt ? shortDate(released.get(order.workOrder)!.releasedAt) : '—' }}
          </span>
          <SchedulingDueChip v-if="show('dueDate')" short :due-date="order.dueDate" :delivery="progressByWo.get(order.workOrder)?.delivery" />

          <v-chip
            v-if="status !== 'DRAFT' && progressByWo.get(order.workOrder)"
            variant="tonal"
            :color="orderStatusStyle[progressByWo.get(order.workOrder)!.orderStatus].color"
            :prepend-icon="orderStatusStyle[progressByWo.get(order.workOrder)!.orderStatus].icon"
            label
          >
            {{ t(`scheduling.orderStatus.${progressByWo.get(order.workOrder)!.orderStatus}`) }}
          </v-chip>

          <v-menu :disabled="!canEdit" location="bottom end" offset="4">
            <template #activator="{ props: activator }">
              <v-chip
                v-tooltip:top="t('scheduling.priorityTip')"
                v-bind="activator"
                variant="tonal"
                :color="priorityStyle[order.priority].color"
                :prepend-icon="priorityStyle[order.priority].icon"
                :append-icon="canEdit ? 'mdi-menu-down' : undefined"
                label
                class="order-row__priority"
              >
                {{ t(`scheduling.priority.${order.priority}`) }}
              </v-chip>
            </template>
            <v-list min-width="160">
              <v-list-subheader>{{ t('scheduling.priorityTip') }}</v-list-subheader>
              <v-list-item
                v-for="priority in priorities"
                :key="priority"
                :title="t(`scheduling.priority.${priority}`)"
                :active="priority === order.priority"
                :color="priorityStyle[priority].color"
                @click="emit('update', [order.workOrder], { priority })"
              >
                <template #prepend>
                  <v-icon :icon="priorityStyle[priority].icon" :color="priorityStyle[priority].color" />
                </template>
                <template v-if="priority === order.priority" #append>
                  <v-icon icon="mdi-check" size="16" />
                </template>
              </v-list-item>
            </v-list>
          </v-menu>

          <div class="order-row__actions">
            <v-btn
              v-tooltip:top="expanded.has(order.workOrder) ? t('scheduling.hideDetail') : t('scheduling.showDetail')"
              icon="mdi-chevron-down"
              size="x-small"
              variant="text"
              class="order-row__expand"
              :class="{ 'order-row__expand--open': expanded.has(order.workOrder) }"
              :aria-label="t('scheduling.showDetail')"
              @click="toggleDetail(order.workOrder)"
            />
            <!-- Quitar en un clic (las ya abiertas en una estación no se quitan) -->
            <span v-if="canEdit" v-tooltip:top="order.started ? t('scheduling.startedLocked') : t('scheduling.removeFromPlan')" class="order-row__state">
              <v-btn
                icon="mdi-close"
                size="x-small"
                variant="text"
                class="order-row__remove"
                :disabled="order.started"
                :aria-label="t('scheduling.removeFromPlan')"
                @click="emit('remove', [order.workOrder])"
              />
            </span>
            <v-menu v-if="canEdit" location="bottom end" offset="4">
              <template #activator="{ props: activator }">
                <v-btn v-bind="activator" icon="mdi-dots-horizontal" size="x-small" variant="text" class="order-row__more" :aria-label="t('scheduling.orderActions')" />
              </template>
              <v-list min-width="220">
                <v-list-subheader>{{ order.workOrder }}</v-list-subheader>
                <v-list-item prepend-icon="mdi-format-vertical-align-top" :title="t('scheduling.toTop')" :disabled="sequenceOf.get(order.workOrder) === 0" @click="emit('move', [order.workOrder], firstOther(order))" />
                <v-list-item prepend-icon="mdi-format-vertical-align-bottom" :title="t('scheduling.toBottom')" :disabled="sequenceOf.get(order.workOrder) === orders.length - 1" @click="emit('move', [order.workOrder], null)" />
                <v-list-item prepend-icon="mdi-pencil-outline" :title="t('scheduling.editQty')" @click="startQty(order)" />
                <v-list-item prepend-icon="mdi-note-edit-outline" :title="t(order.note ? 'scheduling.editNote' : 'scheduling.addNote')" @click="openNote(order)" />
                <v-list-item
                  prepend-icon="mdi-pause-octagon-outline"
                  :title="holdOf(order.workOrder) ? t('scheduling.changeHold') : t('scheduling.hold')"
                  @click="openHold('hold', [order.workOrder])"
                />
                <v-list-item v-if="holdOf(order.workOrder)" prepend-icon="mdi-play-circle-outline" base-color="success" :title="t('scheduling.clearHold')" @click="openHold('clear', [order.workOrder])" />
                <v-list-item
                  v-if="status === 'RELEASED'"
                  prepend-icon="mdi-transfer-right"
                  :title="t('scheduling.moveToLine')"
                  :subtitle="order.started ? t('scheduling.startedLocked') : undefined"
                  :disabled="order.started || !otherLines.length"
                  @click="openMove(order)"
                />
                <v-divider />
                <v-list-item
                  prepend-icon="mdi-playlist-remove"
                  base-color="error"
                  :title="t('scheduling.removeFromPlan')"
                  :subtitle="order.started ? t('scheduling.startedLocked') : undefined"
                  :disabled="order.started"
                  @click="emit('remove', [order.workOrder])"
                />
              </v-list>
            </v-menu>
          </div>
          <SchedulingOrderDetail
            v-if="expanded.has(order.workOrder)"
            class="order-row__detail"
            :entries="[
              { label: t('scheduling.field.plannerCode'), value: released.get(order.workOrder)?.plannerCode },
              { label: t('scheduling.qtyPlanned'), value: order.qtyPlanned.toLocaleString() },
              { label: t('scheduling.qtyOrdered'), value: released.get(order.workOrder)?.qtyOrdered?.toLocaleString() },
              { label: t('scheduling.qtyDone'), value: released.get(order.workOrder) ? (released.get(order.workOrder)!.qtyOrdered - released.get(order.workOrder)!.qtyOpen).toLocaleString() : null },
              { label: t('scheduling.field.releasedAt'), value: released.get(order.workOrder)?.releasedAt ? formatPlanDate(released.get(order.workOrder)!.releasedAt) : null },
              { label: t('scheduling.field.dueDate'), value: order.dueDate ? formatPlanDate(order.dueDate) : null },
              { label: t('scheduling.carried'), value: order.carriedFrom ? formatPlanDate(order.carriedFrom) : null, tone: 'info' },
              { label: t('scheduling.onHold'), value: holdOf(order.workOrder) ? holdTip(holdOf(order.workOrder)!) : null, tone: 'error' },
              { label: t('scheduling.note'), value: order.note },
            ]"
          />
        </div>
        </template>
      </template>
      <!-- Fuera de los índices de arrastre (no tiene la clase sortable-item) -->
      <div v-if="!orders.length" class="orders-card__empty">
        <v-icon icon="mdi-gesture-tap-hold" size="28" class="mb-2" />
        <div>{{ canEdit ? t('scheduling.emptyPlanEdit') : t('scheduling.emptyPlan') }}</div>
      </div>
      <div v-else-if="!visibleItems.length" class="orders-card__empty">
        {{ t('scheduling.noMatches') }}
      </div>
    </div>

    <AppFormDialog v-model="noteDialog" :title="t('scheduling.editNote')" :subtitle="noteOrder?.workOrder" icon="mdi-note-edit-outline" @confirm="saveNote">
      <v-textarea v-model="noteText" :label="t('common.optional', { label: t('scheduling.note') })" rows="3" auto-grow autofocus />
    </AppFormDialog>

    <AppFormDialog
      v-model="moveDialog"
      :title="t('scheduling.moveToLine')"
      :subtitle="moveOrder?.workOrder"
      icon="mdi-transfer-right"
      color="warning"
      :confirm-text="t('scheduling.move')"
      :confirm-disabled="!moveLine || !moveNote.trim()"
      :loading="moving"
      :error="moveError"
      @confirm="confirmMove"
    >
      <v-alert type="warning" variant="tonal" density="compact" class="mb-4">
        {{ t('scheduling.moveWarning') }}
      </v-alert>
      <v-select v-model="moveLine" :items="otherLines" :label="t('scheduling.targetLine')" />
      <v-textarea v-model="moveNote" :label="t('scheduling.moveReason')" rows="2" auto-grow />
    </AppFormDialog>

    <SchedulingHoldDialog v-model="holdOpen" :work-orders="holdTargets" :mode="holdMode" :on-confirm="confirmHold" />
  </v-card>
</template>
