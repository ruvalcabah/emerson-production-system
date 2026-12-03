<!-- Bitácora de cambios del plan (event.plan_change), del más reciente al más antiguo, agrupada por revisión: qué
     cambió, quién, cuándo y la nota. También la usa Dispatch para el aviso de cambio (compact). -->
<script setup lang="ts">
const props = defineProps<{
  changes: PlanChange[]
  /** Sin agrupar por revisión ni datos de quién/dónde (avisos de la estación) */
  compact?: boolean
}>()

const { t } = useI18n()
const groups = computed(() => {
  const byRevision = new Map<number, PlanChange[]>()
  for (const change of props.changes) byRevision.set(change.revision, [...(byRevision.get(change.revision) ?? []), change])
  return [...byRevision.entries()].sort((a, b) => b[0] - a[0])
})
</script>

<template>
  <div v-if="compact" class="log log--compact">
    <div v-for="change in changes" :key="change.eventId" class="log__item">
      <v-icon :icon="changeTypeIcon[change.changeType]" size="18" class="text-medium-emphasis" />
      <span>{{ describeChange(change, t) }}</span>
      <span v-if="change.note" class="text-medium-emphasis">— {{ change.note }}</span>
    </div>
  </div>

  <v-card v-else variant="flat" class="border">
    <template v-if="changes.length">
      <div v-for="[revision, items] in groups" :key="revision" class="log__group">
        <div class="log__revision">
          <v-chip size="x-small" variant="tonal" label>
            {{ t('scheduling.revision', { n: revision }) }}
          </v-chip>
          <span>{{ formatDateTime(new Date(items[0]!.ts)) }}</span>
          <span v-if="items[0]!.changedBy">· {{ items[0]!.changedBy }}</span>
          <span>· {{ items[0]!.hostname }}</span>
        </div>
        <div v-for="change in items" :key="change.eventId" class="log__item">
          <v-icon :icon="changeTypeIcon[change.changeType]" size="18" class="text-medium-emphasis" />
          <div>
            <div>{{ describeChange(change, t) }}</div>
            <div v-if="change.note" class="text-body-small text-medium-emphasis">
              <v-icon icon="mdi-note-text-outline" size="12" /> {{ change.note }}
            </div>
          </div>
        </div>
      </div>
    </template>
    <div v-else class="pa-8 text-center text-medium-emphasis">
      <v-icon icon="mdi-history" size="32" class="mb-2" />
      <div>{{ t('scheduling.noChanges') }}</div>
    </div>
  </v-card>
</template>

<style scoped>
.log__group {
  padding: 12px 16px;
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}

.log__revision {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
  margin-bottom: 6px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.log__item {
  display: flex;
  align-items: flex-start;
  gap: 8px;
  padding: 3px 0;
  font-size: 0.875rem;
}

.log--compact .log__item {
  padding: 2px 0;
}
</style>
