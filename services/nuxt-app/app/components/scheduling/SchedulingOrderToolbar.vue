<!-- Barra de vista de una lista de órdenes (liberadas o plan): seleccionar todo, filtros, agrupar y ordenar.
     Los botones tienen etiqueta fija (no cambian de ancho al elegir): lo activo se marca en color, con contador en
     Filtros y en el tooltip. Los filtros van en un panel (estatus, entrega, planner code) para no llenar la fila. -->
<script setup lang="ts">
import type { OrderViewState, ViewGroupKey, ViewSortKey, ViewStatus, DeliveryFilter } from '~/composables/useOrderView'

const state = defineModel<OrderViewState>('state', { required: true })
const props = defineProps<{
  statuses: ViewStatus[]
  sorts: ViewSortKey[]
  groups: ViewGroupKey[]
  plannerCodes?: string[]
  /** Estado inicial (botón "Restablecer") */
  defaults: OrderViewState
  /** Casilla de seleccionar todo (null: sin selección en esta lista) */
  selectAll?: { all: boolean, some: boolean } | null
}>()
const emit = defineEmits<{ toggleAll: [] }>()
const { t } = useI18n()

const deliveries: DeliveryFilter[] = ['PAST_DUE', 'AT_RISK', 'ON_TIME', 'NONE']
const filterCount = computed(() => activeFilterCount(state.value))
const changed = computed(() => JSON.stringify({ ...state.value, search: '' }) !== JSON.stringify({ ...props.defaults, search: '' }))

const sortIcon: Record<ViewSortKey, string> = {
  sequence: 'mdi-format-list-numbered', dueDate: 'mdi-calendar-outline', releasedAt: 'mdi-calendar-import-outline',
  workOrder: 'mdi-clipboard-text-outline', partNumber: 'mdi-barcode', qty: 'mdi-counter', status: 'mdi-list-status',
  priority: 'mdi-flag-outline',
}
const groupIcon: Record<ViewGroupKey, string> = {
  none: 'mdi-format-list-bulleted', dueDate: 'mdi-calendar-outline', releasedAt: 'mdi-calendar-import-outline',
  delivery: 'mdi-calendar-alert', partNumber: 'mdi-barcode', plannerCode: 'mdi-account-tie-outline',
  status: 'mdi-list-status', hold: 'mdi-pause-octagon-outline', priority: 'mdi-flag-outline',
}

const set = (patch: Partial<OrderViewState>) => { state.value = { ...state.value, ...patch } }
function pickSort(key: ViewSortKey) {
  if (state.value.sort === key && key !== 'sequence') set({ desc: !state.value.desc })
  else set({ sort: key, desc: key === 'qty' })
}
const deliveryLabel = (d: DeliveryFilter) => t(d === 'NONE' ? 'scheduling.noDueDate' : `scheduling.delivery.${d}`)
</script>

<template>
  <div class="view-bar">
    <v-checkbox-btn
      v-if="selectAll"
      v-tooltip:top="t('scheduling.selectAll')"
      :model-value="selectAll.all"
      :indeterminate="selectAll.some && !selectAll.all"
      class="view-bar__check"
      :aria-label="t('scheduling.selectAll')"
      @update:model-value="emit('toggleAll')"
    />

    <!-- Filtros -->
    <v-menu location="bottom start" offset="4" :close-on-content-click="false">
      <template #activator="{ props: activator }">
        <v-btn v-bind="activator" size="small" variant="text" prepend-icon="mdi-filter-variant" class="view-bar__btn" :class="{ 'view-bar__btn--on': filterCount }">
          {{ t('scheduling.filters') }}
          <span v-if="filterCount" class="view-bar__count">{{ filterCount }}</span>
        </v-btn>
      </template>
      <v-card class="view-panel" width="300">
        <div class="view-panel__section">
          <div class="view-panel__title">
            {{ t('scheduling.status') }}
          </div>
          <v-chip-group :model-value="state.status" multiple column @update:model-value="(v: ViewStatus[]) => set({ status: v })">
            <v-chip v-for="s in statuses" :key="s" :value="s" filter variant="outlined" :color="s === 'ON_HOLD' ? 'error' : 'primary'">
              {{ t(`scheduling.viewStatus.${s}`) }}
            </v-chip>
          </v-chip-group>
        </div>
        <div class="view-panel__section">
          <div class="view-panel__title">
            {{ t('scheduling.deliveryTitle') }}
          </div>
          <v-chip-group :model-value="state.delivery" multiple column @update:model-value="(v: DeliveryFilter[]) => set({ delivery: v })">
            <v-chip
              v-for="d in deliveries"
              :key="d"
              :value="d"
              filter
              variant="outlined"
              :color="d === 'NONE' ? 'primary' : deliveryStyle[d].color"
            >
              {{ deliveryLabel(d) }}
            </v-chip>
          </v-chip-group>
        </div>
        <div v-if="plannerCodes && plannerCodes.length > 1" class="view-panel__section">
          <div class="view-panel__title">
            {{ t('scheduling.plannerCode') }}
          </div>
          <v-chip-group :model-value="state.plannerCodes" multiple column @update:model-value="(v: string[]) => set({ plannerCodes: v })">
            <v-chip v-for="code in plannerCodes" :key="code" :value="code" filter variant="outlined" color="primary">
              {{ code }}
            </v-chip>
          </v-chip-group>
        </div>
        <v-divider />
        <div class="view-panel__foot">
          <span class="text-body-small text-medium-emphasis">{{ t('scheduling.filtersHint') }}</span>
          <v-spacer />
          <v-btn size="small" variant="text" :disabled="!filterCount" @click="set({ status: [], delivery: [], plannerCodes: [] })">
            {{ t('scheduling.clearFilters') }}
          </v-btn>
        </div>
      </v-card>
    </v-menu>

    <!-- Agrupar -->
    <v-menu location="bottom start" offset="4">
      <template #activator="{ props: activator }">
        <v-btn
          v-tooltip:top="state.group === 'none' ? t('scheduling.groupTip') : t('scheduling.groupedBy', { by: t(`scheduling.groupBy.${state.group}`) })"
          v-bind="activator"
          size="small"
          variant="text"
          prepend-icon="mdi-format-list-group"
          class="view-bar__btn"
          :class="{ 'view-bar__btn--on': state.group !== 'none' }"
        >
          {{ t('scheduling.group') }}
        </v-btn>
      </template>
      <v-list min-width="210">
        <v-list-subheader>{{ t('scheduling.group') }}</v-list-subheader>
        <v-list-item
          v-for="g in groups"
          :key="g"
          :prepend-icon="groupIcon[g]"
          :title="t(`scheduling.groupBy.${g}`)"
          :active="state.group === g"
          color="primary"
          @click="set({ group: g })"
        >
          <template v-if="state.group === g" #append>
            <v-icon icon="mdi-check" size="16" />
          </template>
        </v-list-item>
      </v-list>
    </v-menu>

    <!-- Ordenar -->
    <v-menu location="bottom start" offset="4" :close-on-content-click="false">
      <template #activator="{ props: activator }">
        <v-btn
          v-tooltip:top="t('scheduling.sortTip', { by: t(`scheduling.sortBy.${state.sort}`), dir: t(state.desc ? 'scheduling.sortDesc' : 'scheduling.sortAsc') })"
          v-bind="activator"
          size="small"
          variant="text"
          :prepend-icon="state.desc ? 'mdi-sort-descending' : 'mdi-sort-ascending'"
          class="view-bar__btn"
          :class="{ 'view-bar__btn--on': state.sort !== defaults.sort || state.desc !== defaults.desc }"
        >
          {{ t('scheduling.arrange') }}
        </v-btn>
      </template>
      <v-list min-width="210">
        <v-list-subheader>{{ t('scheduling.arrange') }}</v-list-subheader>
        <v-list-item
          v-for="s in sorts"
          :key="s"
          :prepend-icon="sortIcon[s]"
          :title="t(`scheduling.sortBy.${s}`)"
          :active="state.sort === s"
          color="primary"
          @click="pickSort(s)"
        >
          <template v-if="state.sort === s && s !== 'sequence'" #append>
            <v-icon :icon="state.desc ? 'mdi-arrow-down' : 'mdi-arrow-up'" size="16" />
          </template>
          <template v-else-if="state.sort === s" #append>
            <v-icon icon="mdi-check" size="16" />
          </template>
        </v-list-item>
      </v-list>
    </v-menu>

    <v-btn
      v-if="changed"
      v-tooltip:top="t('scheduling.resetViewTip')"
      icon="mdi-filter-remove-outline"
      size="x-small"
      variant="text"
      class="view-bar__btn"
      :aria-label="t('scheduling.resetView')"
      @click="state = { ...defaults, search: state.search }"
    />

    <v-spacer />
    <slot />
  </div>
</template>

<style scoped>
.view-bar {
  display: flex;
  align-items: center;
  gap: 2px;
  min-height: 32px;
  padding: 0 12px 4px 4px;
}

.view-bar__check {
  flex: 0 0 auto;
  margin-inline-end: 2px;
}

.view-bar__btn {
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.view-bar__btn--on {
  color: rgb(var(--v-theme-primary));
}

.view-bar__count {
  margin-inline-start: 4px;
  min-width: 16px;
  padding: 0 4px;
  border-radius: 8px;
  font-size: 0.6875rem;
  line-height: 16px;
  color: rgb(var(--v-theme-on-primary));
  background: rgb(var(--v-theme-primary));
}

.view-panel__section {
  padding: 8px 12px 4px;
}

.view-panel__title {
  font-size: 0.6875rem;
  font-weight: 600;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.view-panel__foot {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 4px 4px 4px 12px;
}
</style>
