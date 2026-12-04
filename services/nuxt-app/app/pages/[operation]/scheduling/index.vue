<!-- Production Scheduling (Operations): plan del día por línea (docs/04).
     Izquierda, órdenes liberadas del ERP; derecha, el plan en secuencia (arrastrar y soltar). Pestañas de avance
     (orden × estación) y bitácora. Guardar / liberar / publicar cambios / cerrar el día en los controles del encabezado;
     "Sin guardar" como badge junto al título.
     Solo el admin edita; los demás ven el plan, el avance y la bitácora. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const scheduling = useScheduling()
const {
  lines, lineId, date, plan, draft, released, progress, changes, carryOverRows,
  loading, busy, loadError, releasedError, status, canEdit, dirty, inPlan, setups, totalQty, releasedByWo,
} = scheduling

const session = useSessionStore()
const { t } = useI18n()
const { confirm, toast } = useAlert()

const { area } = useStation()
/** Líneas que se planean desde esta estación: las de producción de su área (todas si el área no tiene ninguna) */
const areaLines = computed(() => {
  const production = lines.value.filter(l => l.production)
  const own = production.filter(l => l.areaId === area.value)
  return own.length ? own : production
})
// Sin línea en la URL (o una de otra área): la primera del área
watch(areaLines, (list) => {
  if (list.length && !list.some(l => l.lineId === lineId.value)) lineId.value = list[0]!.lineId
}, { immediate: true })

const tab = ref<'plan' | 'progress' | 'log'>('plan')
// Al abrir Avance o Bitácora se traen los datos al momento (además del refresco cada 30 s)
watch(tab, (value) => {
  if (value !== 'plan') scheduling.loadLive().catch(() => {})
})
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

// Arrastrar desde el ERP (una o varias) y botón agregar
function addOrders(orders: ReleasedOrder[], beforeId: string | null = null) {
  const added = scheduling.addOrders(orders, beforeId)
  if (added) toast(t('scheduling.added', { n: added }), 'success', 1500)
}
/** Quitar del plan (botón, selección o arrastrando de regreso a las liberadas) */
function removeFromPlan(workOrders: string[]) {
  const before = draft.value.length
  scheduling.removeOrders(workOrders)
  const removed = before - draft.value.length
  if (removed) toast(t('scheduling.removed', { n: removed }), 'success', 1500)
  if (removed < workOrders.length) toast(t('scheduling.startedLocked'), 'warning', 2500)
}
function dropFromErp(workOrders: string[], beforeId: string | null) {
  // En el orden en que llegan (el de la selección)
  const byWo = new Map(released.value.map(o => [o.workOrder, o]))
  addOrders(workOrders.map(wo => byWo.get(wo)).filter((o): o is ReleasedOrder => Boolean(o)), beforeId)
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
        <span v-if="plan && plan.revision" v-tooltip:bottom="t('scheduling.revisionTip')" class="text-body-small">
          {{ t('scheduling.revision', { n: plan.revision }) }}
        </span>
        <v-chip v-if="dirty && canEdit" v-tooltip:bottom="t('scheduling.unsaved')" color="warning" variant="tonal" prepend-icon="mdi-content-save-alert-outline" label>
          {{ t('scheduling.unsavedBadge') }}
        </v-chip>
      </template>
      <template #actions>
        <!-- Acciones del plan (solo admin, en la vista Plan) -->
        <template v-if="canEdit && tab === 'plan'">
          <v-btn v-if="dirty" size="small" variant="text" :disabled="busy" @click="scheduling.discard()">
            {{ t('common.discard') }}
          </v-btn>
          <template v-if="status === 'DRAFT'">
            <v-btn v-if="dirty" size="small" variant="tonal" :loading="busy" @click="saveDraft">
              {{ t('scheduling.saveDraft') }}
            </v-btn>
            <v-btn
              v-tooltip:bottom="t('scheduling.draftHint')"
              size="small"
              color="success"
              variant="flat"
              prepend-icon="mdi-send-check-outline"
              :disabled="!draft.length || busy"
              @click="openAction('release')"
            >
              {{ t('scheduling.release') }}
            </v-btn>
          </template>
          <template v-else-if="status === 'RELEASED'">
            <v-btn v-if="dirty" size="small" color="primary" variant="flat" prepend-icon="mdi-send-outline" :disabled="busy" @click="openAction('save')">
              {{ t('scheduling.publish') }}
            </v-btn>
            <v-btn v-else v-tooltip:bottom="t('scheduling.releasedHint')" size="small" variant="tonal" prepend-icon="mdi-lock-outline" :disabled="busy" @click="openAction('close')">
              {{ t('scheduling.closeDay') }}
            </v-btn>
          </template>
          <v-divider vertical class="scheduling__sep" />
        </template>
        <!-- Vista: plan, avance (orden × estación) o bitácora -->
        <v-btn-toggle v-model="tab" mandatory divided variant="outlined" color="primary">
          <v-btn value="plan" prepend-icon="mdi-format-list-numbered" size="small">
            {{ t('scheduling.tabPlan') }}
          </v-btn>
          <v-btn value="progress" prepend-icon="mdi-table-clock" size="small" :disabled="!plan || status === 'DRAFT'">
            {{ t('scheduling.tabProgress') }}
          </v-btn>
          <v-btn value="log" prepend-icon="mdi-history" size="small" :disabled="!plan">
            {{ t('scheduling.tabLog') }}
            <span v-if="changes.length" class="scheduling__count">{{ changes.length }}</span>
          </v-btn>
        </v-btn-toggle>
        <v-btn v-tooltip:bottom="t('common.refresh')" icon="mdi-refresh" variant="text" :aria-label="t('common.refresh')" :loading="loading" @click="scheduling.load()" />
      </template>
    </PageHeader>

    <SchedulingContextBar :lines="areaLines" :line-id="lineId" :date="date" class="mb-3" @update:line-id="setLine" @update:date="setDate" />

    <EpsErrorAlert v-if="loadError" :error="loadError" class="mb-4" />
    <EpsErrorAlert v-if="barError" :error="barError" class="mb-4" />

    <v-alert v-if="!session.can('scheduling.edit') || !session.canLine(lineId)" type="info" variant="tonal" density="compact" class="mb-4" icon="mdi-eye-outline">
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
              :on-hold="scheduling.setHold"
              :on-clear-hold="scheduling.clearHold"
              @add="addOrders"
              @remove="removeFromPlan"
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
              :released="releasedByWo"
              :lines="lines"
              :line-id="lineId"
              :on-move-line="scheduling.moveToLine"
              :on-hold="scheduling.setHold"
              :on-clear-hold="scheduling.clearHold"
              @drop="dropFromErp"
              @move="scheduling.moveOrders"
              @update="scheduling.updateOrders"
              @remove="removeFromPlan"
              @apply-order="scheduling.applyOrder"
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
.scheduling__count {
  margin-inline-start: 6px;
  padding: 0 6px;
  border-radius: 8px;
  font-size: 0.6875rem;
  line-height: 16px;
  background: rgba(var(--v-theme-on-surface), 0.08);
}

.scheduling__sep {
  height: 24px;
  align-self: center;
  margin-inline: 4px;
}
</style>
