<!-- Detalle de un molde (panel lateral de Mold Inventory Control): dónde está, ciclos y mantenimiento, cavidades
     desactivadas, acciones de inventario según su estatus (solo admin) e historial de montajes, movimientos y
     cavidades. -->
<script setup lang="ts">
const props = defineProps<{
  mold: MoldInventoryItem
  history: MoldHistoryEntry[]
  historyLoading: boolean
  canEdit: boolean
  busy: boolean
}>()

const emit = defineEmits<{ move: [movement: MoldMovement], close: [] }>()
const { t } = useI18n()

const where = computed(() => {
  const m = props.mold
  if (m.status === 'MOUNTED') return t('molds.whereMounted', { station: m.stationId ?? '—' })
  if (m.status === 'IN_STORAGE') return formatSlot(m.rackId, m.level, m.position) ?? t('molds.noLocation')
  return t(`molds.status.${m.status}`)
})
const pct = computed(() => pmPercent(props.mold))

/** Acciones disponibles según el estatus actual (montado: se desmonta en la prensa) */
const actions = computed<{ movement: MoldMovement, label: string, icon: string, color?: string }[]>(() => {
  const s = props.mold.status
  if (s === 'MOUNTED') return []
  const list: { movement: MoldMovement, label: string, icon: string, color?: string }[] = []
  list.push({ movement: 'IN_STORAGE', label: s === 'IN_STORAGE' ? t('molds.action.relocate') : t('molds.action.store'), icon: 'mdi-warehouse', color: 'success' })
  if (s !== 'IN_MAINTENANCE') list.push({ movement: 'IN_MAINTENANCE', label: t('molds.action.maintenance'), icon: 'mdi-wrench-clock' })
  if (s !== 'IN_REPAIR') list.push({ movement: 'IN_REPAIR', label: t('molds.action.repair'), icon: 'mdi-hammer-wrench' })
  if (s !== 'OUT_OF_SERVICE') list.push({ movement: 'OUT_OF_SERVICE', label: t('molds.action.outOfService'), icon: 'mdi-cancel', color: 'error' })
  return list
})

const fmt = (iso: unknown) => (iso ? formatDateTime(new Date(String(iso))) : '—')
function historyText(entry: MoldHistoryEntry): string {
  const d = entry.data
  if (entry.kind === 'RUN') {
    return t('molds.history.run', { station: d.stationId, cycles: Number(d.cycles ?? 0).toLocaleString() })
  }
  if (entry.kind === 'STATUS') {
    const slot = formatSlot(d.rackId as string | null, d.level as number | null, d.position as number | null)
    return slot
      ? t('molds.history.storedAt', { slot })
      : t(`molds.status.${d.status}`)
  }
  return t(d.active ? 'molds.history.cavityOn' : 'molds.history.cavityOff', { n: d.cavityNo, station: d.stationId })
}
const historyIcon = (entry: MoldHistoryEntry) => (entry.kind === 'RUN'
  ? 'mdi-cog-play-outline'
  : entry.kind === 'CAVITY' ? 'mdi-grid' : moldStatusStyle[(entry.data.status as MoldStatusValue) ?? 'IN_STORAGE'].icon)
</script>

<template>
  <div class="detail">
    <div class="detail__header">
      <v-avatar :color="moldStatusStyle[mold.status].color" variant="tonal" rounded="lg" size="36">
        <v-icon :icon="moldStatusStyle[mold.status].icon" size="20" />
      </v-avatar>
      <div class="flex-grow-1 min-w-0">
        <div class="text-title-medium font-weight-bold">
          {{ mold.moldId }}
        </div>
        <div class="text-body-small text-medium-emphasis">
          {{ mold.description ?? '' }}
        </div>
      </div>
      <v-btn v-tooltip:bottom="t('common.close')" icon="mdi-close" variant="text" size="small" :aria-label="t('common.close')" @click="emit('close')" />
    </div>

    <v-divider />

    <div class="detail__body">
      <div class="detail__row">
        <span class="detail__label">{{ t('molds.statusLabel') }}</span>
        <v-chip size="small" variant="tonal" :color="moldStatusStyle[mold.status].color" label>
          {{ t(`molds.status.${mold.status}`) }}
        </v-chip>
      </div>
      <div class="detail__row">
        <span class="detail__label">{{ t('molds.where') }}</span>
        <span class="font-weight-medium">{{ where }}</span>
        <v-chip v-if="mold.outOfPlace" size="x-small" color="orange" variant="tonal" prepend-icon="mdi-map-marker-alert" label>
          {{ t('molds.outOfPlace') }}
        </v-chip>
      </div>
      <div class="detail__row">
        <span class="detail__label">{{ t('molds.homePlace') }}</span>
        <span>{{ formatSlot(mold.homeRack, mold.homeLevel, mold.homePosition) ?? t('molds.noHome') }}</span>
      </div>
      <div v-if="mold.statusNote" class="detail__row">
        <span class="detail__label">{{ t('molds.note') }}</span>
        <span>{{ mold.statusNote }}</span>
      </div>

      <v-divider class="my-3" />

      <div class="detail__row">
        <span class="detail__label">{{ t('molds.totalCycles') }}</span>
        <span class="font-weight-bold detail__num">{{ mold.totalCycles.toLocaleString() }}</span>
      </div>
      <div class="detail__row align-start">
        <span class="detail__label">{{ t('molds.sincePm') }}</span>
        <div class="flex-grow-1">
          <div class="d-flex align-center ga-2">
            <span class="detail__num">{{ mold.cyclesSincePm.toLocaleString() }}<template v-if="mold.pmIntervalCycles"> / {{ mold.pmIntervalCycles.toLocaleString() }}</template></span>
            <v-chip v-if="mold.pmAlert !== 'OK'" size="x-small" :color="pmAlertStyle[mold.pmAlert].color" variant="tonal" :prepend-icon="pmAlertStyle[mold.pmAlert].icon" label>
              {{ t(`molds.pm.${mold.pmAlert}`) }}
            </v-chip>
          </div>
          <v-progress-linear v-if="pct !== null" :model-value="Math.min(pct, 100)" :color="pmAlertStyle[mold.pmAlert].color" height="6" rounded class="mt-1" />
          <span v-else class="text-body-small text-medium-emphasis">{{ t('molds.noPmInterval') }}</span>
        </div>
      </div>
      <div class="detail__row">
        <span class="detail__label">{{ t('molds.cavities') }}</span>
        <span>{{ t('molds.activeOf', { active: mold.activeCavities, total: mold.cavityCount }) }}</span>
      </div>
      <div v-for="cavity in mold.disabledCavities" :key="cavity.cavityNo" class="detail__cavity">
        <v-icon icon="mdi-close-circle-outline" color="error" size="16" />
        {{ t('molds.cavityDisabled', { n: cavity.cavityNo, reason: cavity.reason ? t(`andon.reasons.${cavity.reason}`) : '—', station: cavity.stationId }) }}
        <span v-if="cavity.note" class="text-medium-emphasis">— {{ cavity.note }}</span>
      </div>
      <v-alert v-if="mold.mismatches" type="error" variant="tonal" density="compact" class="mt-3" icon="mdi-alert-outline">
        {{ t('molds.mismatchRuns', { n: mold.mismatches }) }}
      </v-alert>

      <template v-if="canEdit">
        <v-divider class="my-3" />
        <div class="text-label-small text-uppercase text-medium-emphasis">
          {{ t('molds.actions') }}
        </div>
        <v-alert v-if="mold.status === 'MOUNTED'" type="info" variant="tonal" density="compact">
          {{ t('molds.mountedNoActions', { station: mold.stationId ?? '—' }) }}
        </v-alert>
        <div class="d-flex flex-wrap ga-2">
          <v-btn
            v-for="action in actions"
            :key="action.movement"
            :prepend-icon="action.icon"
            :color="action.color"
            :variant="action.movement === 'IN_STORAGE' ? 'flat' : 'tonal'"
            size="small"
            :disabled="busy"
            @click="emit('move', action.movement)"
          >
            {{ action.label }}
          </v-btn>
        </div>
      </template>

      <v-divider class="my-3" />
      <div class="text-label-small text-uppercase text-medium-emphasis">
        {{ t('molds.historyTitle') }}
      </div>
      <v-progress-linear v-if="historyLoading" indeterminate class="mb-2" />
      <div v-for="(entry, index) in history" :key="index" class="detail__history">
        <v-icon :icon="historyIcon(entry)" size="18" class="text-medium-emphasis" />
        <div class="flex-grow-1 min-w-0">
          <div>{{ historyText(entry) }}</div>
          <div class="text-body-small text-medium-emphasis">
            {{ fmt(entry.ts) }}
            <template v-if="entry.kind === 'RUN' && entry.data.unmountedAt"> → {{ fmt(entry.data.unmountedAt) }}</template>
            <template v-if="entry.data.note"> · {{ entry.data.note }}</template>
          </div>
        </div>
        <v-chip
          v-if="entry.kind === 'RUN'"
          v-tooltip:top="t(`molds.reconciliation.${entry.data.reconciliation}Tip`)"
          size="x-small"
          variant="tonal"
          :color="reconciliationStyle[entry.data.reconciliation as RunReconciliation].color"
          :prepend-icon="reconciliationStyle[entry.data.reconciliation as RunReconciliation].icon"
          label
        >
          {{ t(`molds.reconciliation.${entry.data.reconciliation}`) }}
        </v-chip>
      </div>
      <div v-if="!historyLoading && !history.length" class="text-body-small text-medium-emphasis">
        {{ t('molds.noHistory') }}
      </div>
    </div>
  </div>
</template>

<style scoped>
.detail__header {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 10px 12px;
}

.detail__body {
  padding: 12px;
  font-size: 0.8125rem;
}

.detail__row {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
  padding: 4px 0;
}

.detail__label {
  width: 120px;
  flex: 0 0 120px;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.detail__num {
  font-variant-numeric: tabular-nums;
}

.detail__cavity {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 2px 0 2px 128px;
  font-size: 0.8125rem;
}

.detail__history {
  display: flex;
  align-items: flex-start;
  gap: 8px;
  padding: 6px 0;
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}
</style>
