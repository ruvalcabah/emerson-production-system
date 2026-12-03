<!-- Production Scheduling (Operations): plan del día por línea (docs/04).
     Izquierda, órdenes liberadas del ERP; derecha, el plan en secuencia (arrastrar y soltar). Pestañas de avance
     (orden × estación) y bitácora. Barra inferior con guardar / liberar / publicar cambios / cerrar el día.
     Solo el admin edita; los demás ven el plan, el avance y la bitácora. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const scheduling = useScheduling()
const {
  lines, lineId, date, plan, draft, released, progress, changes, carryOverRows,
  loading, busy, loadError, releasedError, status, canEdit, isToday, dirty, inPlan, setups, totalQty,
} = scheduling

const session = useSessionStore()
const { t } = useI18n()
const { confirm, toast } = useAlert()

const tab = ref<'plan' | 'progress' | 'log'>('plan')
// Al abrir Avance o Bitácora se traen los datos al momento (además del refresco cada 30 s)
watch(tab, (value) => {
  if (value !== 'plan') scheduling.loadLive().catch(() => {})
})
const lineItems = computed(() => lines.value.map(l => ({ title: l.name, value: l.lineId, subtitle: l.plannerCodes.join(', ') })))
const stationCount = computed(() => progress.value[0]?.stations.length ?? 0)

// Cambiar de línea o fecha con cambios sin guardar: confirmar
async function guardDirty() {
  return !dirty.value || await confirm(t('scheduling.unsavedTitle'), t('scheduling.unsavedText'), t('common.discard'))
}
async function setLine(value: string) {
  if (value !== lineId.value && await guardDirty()) lineId.value = value
}
async function setDate(value: string) {
  if (value && value !== date.value && await guardDirty()) date.value = value
}
onBeforeRouteLeave(guardDirty)

// Arrastrar desde el ERP y botón agregar
function addOrders(orders: ReleasedOrder[], index?: number) {
  const added = scheduling.addOrders(orders, index)
  if (added) toast(t('scheduling.added', { n: added }), 'success', 1500)
}
function dropFromErp(workOrder: string, index: number) {
  const order = released.value.find(o => o.workOrder === workOrder)
  if (order) addOrders([order], index)
}

// Acciones con diálogo (nota opcional) y error en línea
const actionDialog = ref<'save' | 'release' | 'close' | null>(null)
const actionNote = ref('')
const actionError = ref<EpsError | null>(null)
function openAction(kind: 'save' | 'release' | 'close') {
  actionNote.value = ''
  actionError.value = null
  actionDialog.value = kind
}
const dialogOpen = computed({ get: () => actionDialog.value !== null, set: (open) => { if (!open) actionDialog.value = null } })
const dialogInfo = computed(() => ({
  save: { title: t('scheduling.publishTitle'), text: t('scheduling.publishText', { n: stationCount.value }), icon: 'mdi-send-outline', color: 'primary', confirm: t('scheduling.publish') },
  release: { title: t('scheduling.releaseTitle'), text: t('scheduling.releaseText', { n: draft.value.length, stations: stationCount.value }), icon: 'mdi-send-check-outline', color: 'success', confirm: t('scheduling.release') },
  close: { title: t('scheduling.closeTitle'), text: t('scheduling.closeText'), icon: 'mdi-lock-outline', color: 'secondary', confirm: t('scheduling.closeDay') },
}[actionDialog.value ?? 'save']))

async function confirmAction() {
  const note = actionNote.value.trim() || undefined
  const kind = actionDialog.value
  actionError.value = kind === 'save'
    ? await scheduling.save(note)
    : kind === 'release'
      ? await scheduling.release(note)
      : await scheduling.close()
  if (!actionError.value) actionDialog.value = null
}

// Guardar borrador (sin diálogo)
const barError = ref<EpsError | null>(null)
async function saveDraft() {
  barError.value = await scheduling.save()
}
async function addCarryOver(rows: PlanProgress[]) {
  barError.value = await scheduling.carryOver(rows)
}
async function applySuggestion() {
  barError.value = await scheduling.applySuggestion()
}
</script>

<template>
  <div class="scheduling">
    <PageHeader :title="t('modules.scheduling.title')">
      <template #meta>
        <v-chip v-if="plan" size="small" variant="tonal" :color="planStatusStyle[status].color" :prepend-icon="planStatusStyle[status].icon" label>
          {{ t(`scheduling.planStatus.${status}`) }}
        </v-chip>
        <v-chip v-else-if="!loading" size="small" variant="tonal" label prepend-icon="mdi-file-outline">
          {{ t('scheduling.noPlanYet') }}
        </v-chip>
        <span v-if="plan && plan.revision" v-tooltip:bottom="t('scheduling.revisionTip')" class="text-body-small">
          {{ t('scheduling.revision', { n: plan.revision }) }}
        </span>
      </template>
      <template #actions>
        <v-select
          :model-value="lineId"
          :items="lineItems"
          :label="t('scheduling.line')"
          density="compact"
          variant="outlined"
          hide-details
          class="scheduling__line"
          @update:model-value="setLine"
        />
        <div class="d-flex align-center">
          <v-btn v-tooltip:bottom="t('scheduling.prevDay')" icon="mdi-chevron-left" variant="text" size="small" :aria-label="t('scheduling.prevDay')" @click="setDate(shiftDate(date, -1))" />
          <v-text-field
            :model-value="date"
            type="date"
            density="compact"
            variant="outlined"
            hide-details
            class="scheduling__date"
            :aria-label="t('scheduling.date')"
            @update:model-value="setDate"
          />
          <v-btn v-tooltip:bottom="t('scheduling.nextDay')" icon="mdi-chevron-right" variant="text" size="small" :aria-label="t('scheduling.nextDay')" @click="setDate(shiftDate(date, 1))" />
          <v-btn v-if="!isToday" variant="text" size="small" @click="setDate(localDate())">
            {{ t('scheduling.today') }}
          </v-btn>
        </div>
        <v-btn v-tooltip:bottom="t('common.refresh')" icon="mdi-refresh" variant="text" :aria-label="t('common.refresh')" :loading="loading" @click="scheduling.load()" />
      </template>
    </PageHeader>

    <EpsErrorAlert v-if="loadError" :error="loadError" class="mb-4" />

    <v-alert v-if="!session.isAdmin" type="info" variant="tonal" density="compact" class="mb-4" icon="mdi-eye-outline">
      {{ t('scheduling.readOnly') }}
    </v-alert>

    <!-- Arrastre: órdenes no terminadas de días anteriores -->
    <v-alert
      v-if="carryOverRows.length && canEdit"
      type="warning"
      variant="tonal"
      density="compact"
      class="mb-4"
      icon="mdi-calendar-arrow-right"
    >
      <div class="d-flex flex-wrap align-center ga-2">
        <span class="font-weight-medium">{{ t('scheduling.carryOverTitle', { n: carryOverRows.length }) }}</span>
        <span class="text-body-small">{{ carryOverRows.map(r => r.workOrder).join(', ') }}</span>
        <v-spacer />
        <v-btn
          v-tooltip:top="dirty ? t('scheduling.saveFirst') : t('scheduling.carryOverTip')"
          size="small"
          color="warning"
          variant="flat"
          prepend-icon="mdi-playlist-plus"
          :disabled="dirty || busy"
          @click="addCarryOver(carryOverRows)"
        >
          {{ t('scheduling.carryOverAdd') }}
        </v-btn>
      </div>
    </v-alert>

    <v-tabs v-model="tab" density="compact" class="mb-3" color="primary">
      <v-tab value="plan" prepend-icon="mdi-format-list-numbered">
        {{ t('scheduling.tabPlan') }}
      </v-tab>
      <v-tab value="progress" prepend-icon="mdi-table-clock" :disabled="!plan || status === 'DRAFT'">
        {{ t('scheduling.tabProgress') }}
      </v-tab>
      <v-tab value="log" prepend-icon="mdi-history" :disabled="!plan">
        {{ t('scheduling.tabLog') }}
        <v-chip v-if="changes.length" size="x-small" class="ms-2" label>
          {{ changes.length }}
        </v-chip>
      </v-tab>
    </v-tabs>

    <v-skeleton-loader v-if="loading && !lines.length" type="table" />

    <v-window v-else v-model="tab">
      <v-window-item value="plan">
        <v-row>
          <v-col v-if="canEdit" cols="12" md="5">
            <SchedulingReleasedPanel
              :orders="released"
              :in-plan="inPlan"
              :can-edit="canEdit"
              :plan-date="date"
              :error="releasedError"
              @add="addOrders"
            />
          </v-col>
          <v-col cols="12" :md="canEdit ? 7 : 12">
            <SchedulingPlanBoard
              :orders="draft"
              :status="status"
              :can-edit="canEdit"
              :setups="setups"
              :total-qty="totalQty"
              :progress="progress"
              :lines="lines"
              :line-id="lineId"
              :on-move-line="scheduling.moveToLine"
              @drop="dropFromErp"
              @move="scheduling.moveOrder"
              @update="scheduling.updateOrder"
              @remove="scheduling.removeOrder"
              @group-by-part="scheduling.groupByPart"
              @sort-by-due="scheduling.sortByDueDate"
              @suggest="applySuggestion"
            />
          </v-col>
        </v-row>
      </v-window-item>
      <v-window-item value="progress">
        <SchedulingProgressMatrix :rows="progress" />
      </v-window-item>
      <v-window-item value="log">
        <SchedulingChangeLog :changes="changes" />
      </v-window-item>
    </v-window>

    <!-- Barra de acciones: fija abajo mientras hay algo que guardar o liberar -->
    <v-slide-y-reverse-transition>
      <v-card v-if="canEdit && tab === 'plan' && (dirty || status === 'DRAFT' && draft.length || status === 'RELEASED')" class="action-bar" elevation="6" rounded="lg">
        <div class="action-bar__body">
          <v-icon v-if="dirty" icon="mdi-content-save-alert-outline" color="warning" />
          <span class="text-body-medium">
            {{ dirty ? t('scheduling.unsaved') : status === 'RELEASED' ? t('scheduling.releasedHint') : t('scheduling.draftHint') }}
          </span>
          <v-spacer />
          <EpsErrorAlert v-if="barError" :error="barError" class="action-bar__error" />
          <v-btn v-if="dirty" variant="text" :disabled="busy" @click="scheduling.discard()">
            {{ t('common.discard') }}
          </v-btn>
          <template v-if="status === 'DRAFT'">
            <v-btn v-if="dirty" variant="tonal" :loading="busy" @click="saveDraft">
              {{ t('scheduling.saveDraft') }}
            </v-btn>
            <v-btn color="success" variant="flat" prepend-icon="mdi-send-check-outline" :disabled="!draft.length || busy" @click="openAction('release')">
              {{ t('scheduling.release') }}
            </v-btn>
          </template>
          <template v-else-if="status === 'RELEASED'">
            <v-btn v-if="dirty" color="primary" variant="flat" prepend-icon="mdi-send-outline" :disabled="busy" @click="openAction('save')">
              {{ t('scheduling.publish') }}
            </v-btn>
            <v-btn v-else variant="tonal" prepend-icon="mdi-lock-outline" :disabled="busy" @click="openAction('close')">
              {{ t('scheduling.closeDay') }}
            </v-btn>
          </template>
        </div>
      </v-card>
    </v-slide-y-reverse-transition>

    <AppFormDialog
      v-model="dialogOpen"
      :title="dialogInfo.title"
      :subtitle="`${lineId} · ${formatPlanDate(date)}`"
      :icon="dialogInfo.icon"
      :color="dialogInfo.color"
      :confirm-text="dialogInfo.confirm"
      :loading="busy"
      :error="actionError"
      @confirm="confirmAction"
    >
      <p class="text-body-medium mb-4">
        {{ dialogInfo.text }}
      </p>
      <v-textarea
        v-if="actionDialog !== 'close'"
        v-model="actionNote"
        :label="t('common.optional', { label: t('scheduling.changeNote') })"
        :hint="t('scheduling.changeNoteHint')"
        persistent-hint
        rows="2"
        auto-grow
      />
    </AppFormDialog>
  </div>
</template>

<style scoped>
.scheduling {
  padding-bottom: 72px;
}

.scheduling__line {
  min-width: 200px;
  max-width: 260px;
}

.scheduling__date {
  width: 160px;
}

.action-bar {
  position: sticky;
  bottom: 12px;
  z-index: 5;
  margin-top: 16px;
}

.action-bar__body {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
  padding: 10px 16px;
}

.action-bar__error {
  flex: 1 1 100%;
  order: 10;
}
</style>
