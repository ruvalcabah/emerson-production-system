<!-- Plan del día en secuencia. Se ordena arrastrando por la manija (mouse o táctil) y recibe órdenes arrastradas desde
     las liberadas del ERP. Cantidad y prioridad se editan en la fila; el menú de cada orden tiene subir/bajar al
     inicio o al final, nota, mover a otra línea y quitar. Cada cambio de número de parte se marca como setup. -->
<script setup lang="ts">
import type { DraftOrder } from '~/composables/useScheduling'

const props = defineProps<{
  orders: DraftOrder[]
  status: PlanStatus
  canEdit: boolean
  setups: number
  totalQty: number
  /** Avance por orden (estatus en el plan liberado) */
  progress: PlanProgress[]
  lines: PlanLine[]
  lineId: string
  onMoveLine: (workOrder: string, toLineId: string, note: string) => Promise<EpsError | null>
}>()

const emit = defineEmits<{
  drop: [workOrder: string, index: number]
  move: [from: number, to: number]
  update: [workOrder: string, patch: Partial<Pick<PlanOrderInput, 'qtyPlanned' | 'priority' | 'note'>>]
  remove: [workOrder: string]
  groupByPart: []
  sortByDue: []
  suggest: []
}>()

const { t } = useI18n()
const progressByWo = computed(() => new Map(props.progress.map(row => [row.workOrder, row])))
const priorities: Priority[] = ['NORMAL', 'HIGH', 'URGENT']

/** La fila inicia un cambio de modelo (setup) */
const isSetup = (index: number) => index > 0 && props.orders[index - 1]!.partNumber !== props.orders[index]!.partNumber

const listEl = ref<HTMLElement | null>(null)
useSortableList(listEl, () => ({
  group: { name: 'plan-orders', pull: false, put: true },
  handle: '.drag-handle',
  disabled: !props.canEdit,
}), {
  onMove: (from, to) => emit('move', from, to),
  onDrop: (workOrder, index) => emit('drop', workOrder, index),
})

function setQty(order: DraftOrder, value: string | number) {
  const qty = Math.round(Number(value))
  if (qty > 0 && qty !== order.qtyPlanned) emit('update', order.workOrder, { qtyPlanned: qty })
}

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
  if (noteOrder.value) emit('update', noteOrder.value.workOrder, { note: noteText.value.trim() || null })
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
</script>

<template>
  <v-card variant="flat" class="border board">
    <div class="board__header">
      <v-icon icon="mdi-format-list-numbered" size="20" class="text-medium-emphasis" />
      <span class="text-title-small font-weight-bold">{{ t('scheduling.planTitle') }}</span>
      <v-chip size="x-small" variant="tonal" label>
        {{ orders.length }}
      </v-chip>
      <v-chip v-tooltip:top="t('scheduling.setupsTip')" size="small" variant="tonal" color="secondary" prepend-icon="mdi-swap-horizontal" label>
        {{ t('scheduling.setups', { n: setups }) }}
      </v-chip>
      <v-chip size="small" variant="tonal" prepend-icon="mdi-counter" label>
        {{ t('common.pieces', { n: totalQty.toLocaleString() }) }}
      </v-chip>
      <v-spacer />
      <v-menu v-if="canEdit" location="bottom end">
        <template #activator="{ props: activator }">
          <v-btn v-bind="activator" size="small" variant="tonal" prepend-icon="mdi-sort" :disabled="orders.length < 2">
            {{ t('scheduling.arrange') }}
          </v-btn>
        </template>
        <v-list density="compact">
          <v-list-item prepend-icon="mdi-group" :title="t('scheduling.groupByPart')" :subtitle="t('scheduling.groupByPartHint')" @click="emit('groupByPart')" />
          <v-list-item prepend-icon="mdi-calendar-arrow-left" :title="t('scheduling.sortByDue')" @click="emit('sortByDue')" />
          <v-list-item prepend-icon="mdi-auto-fix" :title="t('scheduling.suggest')" :subtitle="t('scheduling.suggestHint')" @click="emit('suggest')" />
        </v-list>
      </v-menu>
    </div>

    <v-divider />

    <div ref="listEl" class="board__list" :class="{ 'board__list--empty': !orders.length }">
      <div
        v-for="(order, index) in orders"
        :key="order.workOrder"
        :data-id="order.workOrder"
        class="sortable-item board__row"
        :class="{ 'board__row--setup': isSetup(index), 'board__row--urgent': order.priority === 'URGENT' }"
      >
        <v-icon v-if="canEdit" icon="mdi-drag-vertical" class="drag-handle" :aria-label="t('scheduling.dragHint')" />
        <span class="board__seq">{{ index + 1 }}</span>
        <div class="board__main">
          <div class="d-flex align-center flex-wrap ga-2">
            <span class="font-weight-bold">{{ order.workOrder }}</span>
            <SchedulingPartChip :part-number="order.partNumber" />
            <v-chip v-if="isSetup(index)" v-tooltip:top="t('scheduling.setupTip')" size="x-small" color="secondary" variant="text" prepend-icon="mdi-swap-horizontal" class="px-0">
              {{ t('scheduling.setup') }}
            </v-chip>
            <v-chip v-if="order.carried" size="x-small" color="warning" variant="tonal" prepend-icon="mdi-calendar-arrow-right" label>
              {{ t('scheduling.carried') }}
            </v-chip>
          </div>
          <div v-if="order.note" class="board__note">
            <v-icon icon="mdi-note-text-outline" size="14" /> {{ order.note }}
          </div>
        </div>

        <SchedulingDueChip :due-date="order.dueDate" :delivery="progressByWo.get(order.workOrder)?.delivery" />

        <v-chip
          v-if="status !== 'DRAFT' && progressByWo.get(order.workOrder)"
          size="x-small"
          variant="tonal"
          :color="orderStatusStyle[progressByWo.get(order.workOrder)!.orderStatus].color"
          :prepend-icon="orderStatusStyle[progressByWo.get(order.workOrder)!.orderStatus].icon"
          label
        >
          {{ t(`scheduling.orderStatus.${progressByWo.get(order.workOrder)!.orderStatus}`) }}
        </v-chip>

        <v-text-field
          :model-value="order.qtyPlanned"
          type="number"
          min="1"
          density="compact"
          variant="outlined"
          hide-details
          :readonly="!canEdit"
          class="board__qty"
          :aria-label="t('scheduling.qtyPlanned')"
          @update:model-value="setQty(order, $event)"
        />

        <v-menu :disabled="!canEdit">
          <template #activator="{ props: activator }">
            <v-btn
              v-tooltip:top="t('scheduling.priorityTip')"
              v-bind="activator"
              size="small"
              variant="tonal"
              :color="priorityStyle[order.priority].color"
              :prepend-icon="priorityStyle[order.priority].icon"
              class="board__priority"
            >
              {{ t(`scheduling.priority.${order.priority}`) }}
            </v-btn>
          </template>
          <v-list density="compact">
            <v-list-item
              v-for="priority in priorities"
              :key="priority"
              :prepend-icon="priorityStyle[priority].icon"
              :title="t(`scheduling.priority.${priority}`)"
              :active="priority === order.priority"
              @click="emit('update', order.workOrder, { priority })"
            />
          </v-list>
        </v-menu>

        <v-menu v-if="canEdit" location="bottom end">
          <template #activator="{ props: activator }">
            <v-btn v-bind="activator" icon="mdi-dots-vertical" size="small" variant="text" :aria-label="t('scheduling.orderActions')" />
          </template>
          <v-list density="compact">
            <v-list-item prepend-icon="mdi-arrow-collapse-up" :title="t('scheduling.toTop')" :disabled="index === 0" @click="emit('move', index, 0)" />
            <v-list-item prepend-icon="mdi-arrow-collapse-down" :title="t('scheduling.toBottom')" :disabled="index === orders.length - 1" @click="emit('move', index, orders.length - 1)" />
            <v-list-item prepend-icon="mdi-note-edit-outline" :title="t('scheduling.editNote')" @click="openNote(order)" />
            <v-list-item
              v-if="status === 'RELEASED'"
              prepend-icon="mdi-transfer-right"
              :title="t('scheduling.moveToLine')"
              :disabled="order.started || !otherLines.length"
              @click="openMove(order)"
            />
            <v-divider />
            <v-list-item
              prepend-icon="mdi-close"
              base-color="error"
              :title="t('scheduling.removeFromPlan')"
              :subtitle="order.started ? t('scheduling.startedLocked') : undefined"
              :disabled="order.started"
              @click="emit('remove', order.workOrder)"
            />
          </v-list>
        </v-menu>
      </div>
      <!-- Fuera de los índices de arrastre (no tiene la clase sortable-item) -->
      <div v-if="!orders.length" class="board__empty">
        <v-icon icon="mdi-gesture-tap-hold" size="32" class="mb-2" />
        <div>{{ canEdit ? t('scheduling.emptyPlanEdit') : t('scheduling.emptyPlan') }}</div>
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
  </v-card>
</template>

<style scoped>
.board__header {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
  padding: 12px 16px;
}

.board__list {
  min-height: 72px;
  max-height: 62vh;
  overflow-y: auto;
}

/* Sin órdenes: la lista queda como zona para soltar */
.board__list--empty {
  margin: 12px;
  border: 2px dashed rgba(var(--v-border-color), 0.3);
  border-radius: 8px;
}

.board__empty {
  padding: 16px;
  text-align: center;
  font-size: 0.875rem;
  pointer-events: none;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.board__row {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 8px 12px 8px 4px;
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
  background: rgb(var(--v-theme-surface));
}

/* Cambio de número de parte: línea superior marcada */
.board__row--setup {
  border-top: 2px solid rgba(var(--v-theme-secondary), 0.6);
}

.board__row--urgent {
  box-shadow: inset 3px 0 0 rgb(var(--v-theme-error));
}

.board__seq {
  width: 24px;
  text-align: end;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.board__main {
  flex: 1;
  min-width: 0;
  font-size: 0.875rem;
}

.board__note {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.board__qty {
  flex: 0 0 96px;
}

.board__qty :deep(input) {
  text-align: end;
  font-variant-numeric: tabular-nums;
}

.board__priority {
  min-width: 104px;
}

.drag-handle {
  cursor: grab;
  color: rgba(var(--v-theme-on-surface), 0.45);
  touch-action: none;
}

:deep(.sortable-ghost) {
  opacity: 0.4;
  background: rgba(var(--v-theme-primary), 0.12);
}
</style>
