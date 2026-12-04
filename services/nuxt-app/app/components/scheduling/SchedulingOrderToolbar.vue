<!-- Barra de vista de una lista de órdenes (liberadas o plan): seleccionar todo, filtros, agrupar y ordenar.
     Los botones tienen etiqueta fija (no cambian de ancho al elegir): lo activo se marca en color, con contador en
     Filtros y en el tooltip. Los filtros van en un panel (estatus, entrega, planner code) para no llenar la fila.
     Agrupar y ordenar admiten hasta 3 niveles: se eligen en orden (1, 2, 3). En agrupar, tocar uno elegido lo quita;
     en ordenar, lo invierte (ascendente / descendente) y la × lo quita. Filtro de fecha: qué fecha (compromiso o
     liberación) y rango, con atajos. -->
<script setup lang="ts">
import { MAX_GROUP_LEVELS, MAX_SORT_LEVELS } from '~/composables/useOrderView'
import type { OrderViewState, ViewGroupKey, ViewSortKey, ViewStatus, DeliveryFilter, ViewDateField } from '~/composables/useOrderView'

const state = defineModel<OrderViewState>('state', { required: true })
/** Campos visibles en cada fila (menú del engrane); sin fieldOptions no se muestra */
const fields = defineModel<string[]>('fields', { default: () => [] })
const props = defineProps<{
  statuses: ViewStatus[]
  sorts: ViewSortKey[]
  groups: ViewGroupKey[]
  plannerCodes?: string[]
  /** Fechas por las que se puede filtrar (la primera es la de omisión) */
  dateFields?: ViewDateField[]
  /** Estado inicial (botón "Restablecer") */
  defaults: OrderViewState
  /** Campos que se pueden mostrar en las filas (clave → texto ya traducido) */
  fieldOptions?: { value: string, title: string }[]
  /** Casilla de seleccionar todo (null: sin selección en esta lista) */
  selectAll?: { all: boolean, some: boolean } | null
}>()
const emit = defineEmits<{ toggleAll: [] }>()
const { t } = useI18n()

const deliveries: DeliveryFilter[] = ['PAST_DUE', 'AT_RISK', 'ON_TIME', 'NONE']
const filterCount = computed(() => activeFilterCount(state.value))
const norm = (v: OrderViewState) => JSON.stringify({ ...v, search: '', sortGroups: Boolean(v.sortGroups) })
const changed = computed(() => norm(state.value) !== norm(props.defaults))

const sortIcon: Record<ViewSortKey, string> = {
  sequence: 'mdi-format-list-numbered', dueDate: 'mdi-calendar-outline', releasedAt: 'mdi-calendar-import-outline',
  workOrder: 'mdi-clipboard-text-outline', partNumber: 'mdi-barcode', qty: 'mdi-counter', status: 'mdi-list-status',
  priority: 'mdi-flag-outline',
}
const groupIcon: Record<ViewGroupKey, string> = {
  dueDate: 'mdi-calendar-outline', releasedAt: 'mdi-calendar-import-outline',
  delivery: 'mdi-calendar-alert', partNumber: 'mdi-barcode', plannerCode: 'mdi-account-tie-outline',
  status: 'mdi-list-status', hold: 'mdi-pause-octagon-outline', priority: 'mdi-flag-outline',
}

const set = (patch: Partial<OrderViewState>) => { state.value = { ...state.value, ...patch } }
// Orden en niveles: tocar uno nuevo lo agrega (hasta 3); tocar uno elegido invierte su dirección.
// La secuencia del plan va sola (es el orden del plan, no un criterio que se combine).
const sortLevel = (key: ViewSortKey) => state.value.sort.findIndex(l => l.key === key)
function pickSort(key: ViewSortKey) {
  const levels = state.value.sort
  const i = sortLevel(key)
  if (key === 'sequence') return set({ sort: [{ key, desc: false }] })
  if (i >= 0) return set({ sort: levels.map((l, j) => (j === i ? { ...l, desc: !l.desc } : l)) })
  const rest = levels.filter(l => l.key !== 'sequence')
  if (rest.length < MAX_SORT_LEVELS) set({ sort: [...rest, { key, desc: key === 'qty' }] })
}
function removeSort(key: ViewSortKey) {
  set({ sort: state.value.sort.filter(l => l.key !== key) })
}
const sortSummary = computed(() => state.value.sort
  .map(l => `${t(`scheduling.sortBy.${l.key}`)} ${l.key === 'sequence' ? '' : l.desc ? '↓' : '↑'}`.trim()).join(' › '))
const sortChanged = computed(() => JSON.stringify(state.value.sort) !== JSON.stringify(props.defaults.sort) || Boolean(state.value.sortGroups) !== Boolean(props.defaults.sortGroups))

// Rango de fechas (un solo campo con calendario de rango)
const rangeOpen = ref(false)
const toDate = (iso: string) => {
  const [y, m, d] = iso.split('-').map(Number)
  return new Date(y!, m! - 1, d!)
}
// Lo marcado en el calendario mientras está abierto: el primer clic queda pendiente hasta marcar el fin
const rangeModel = ref<Date[]>([])
watch(rangeOpen, (open) => {
  if (!open) return
  const { dateFrom: from, dateTo: to } = state.value
  rangeModel.value = from && to && from !== to ? [toDate(from), toDate(to)] : []
})
const rangeLabel = computed(() => {
  const { dateFrom: from, dateTo: to } = state.value
  if (!from && !to) return ''
  if (from && to && from === to) return formatPlanDate(from)
  return `${from ? formatPlanDate(from) : '…'} – ${to ? formatPlanDate(to) : '…'}`
})
function pickRange(value: unknown) {
  const dates = (Array.isArray(value) ? value : [value]).filter((d): d is Date => d instanceof Date)
  rangeModel.value = dates
  // Un solo día: falta el fin (para un solo día, tocarlo dos veces)
  if (dates.length < 2) return
  const days = dates.map(d => localDate(0, d)).sort()
  set({ dateField: state.value.dateField ?? props.dateFields?.[0] ?? 'dueDate', dateFrom: days[0]!, dateTo: days.at(-1)! })
  rangeOpen.value = false
}

// Filtro de fecha con atajos
const dateLabel = (f: ViewDateField) => t(`scheduling.field.${f}`)
function datePreset(preset: 'pastDue' | 'today' | 'week' | 'month') {
  const today = localDate()
  const ranges = {
    pastDue: { dateFrom: null, dateTo: shiftDate(today, -1) },
    today: { dateFrom: today, dateTo: today },
    week: { dateFrom: today, dateTo: shiftDate(today, 6) },
    month: { dateFrom: `${today.slice(0, 8)}01`, dateTo: localDate(0, new Date(Number(today.slice(0, 4)), Number(today.slice(5, 7)), 0)) },
  }
  set({ dateField: state.value.dateField ?? props.dateFields?.[0] ?? 'dueDate', ...ranges[preset] })
}
/** Agrega el nivel (hasta 3) o lo quita si ya estaba */
function toggleGroupLevel(key: ViewGroupKey) {
  const levels = state.value.group
  if (levels.includes(key)) set({ group: levels.filter(k => k !== key) })
  else if (levels.length < MAX_GROUP_LEVELS) set({ group: [...levels, key] })
}
const groupSummary = computed(() => state.value.group.map(k => t(`scheduling.groupBy.${k}`)).join(' › '))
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
        <div v-if="dateFields?.length" class="view-panel__section">
          <div class="view-panel__title">
            {{ t('scheduling.dateFilter') }}
          </div>
          <v-chip-group
            v-if="dateFields.length > 1"
            :model-value="state.dateField"
            mandatory
            selected-class="text-primary"
            class="py-0"
            @update:model-value="(v: ViewDateField) => set({ dateField: v })"
          >
            <v-chip v-for="f in dateFields" :key="f" :value="f" variant="outlined" size="small">
              {{ dateLabel(f) }}
            </v-chip>
          </v-chip-group>
          <!-- Rango en un solo campo: se marcan inicio y fin en el calendario; los días intermedios con banda suave -->
          <v-menu v-model="rangeOpen" location="bottom start" offset="4" :close-on-content-click="false">
            <template #activator="{ props: activator }">
              <v-text-field
                v-bind="activator"
                :model-value="rangeLabel"
                readonly
                :placeholder="t('scheduling.dateRangePlaceholder')"
                prepend-inner-icon="mdi-calendar-range-outline"
                class="eps-slim-field mt-2"
                :aria-label="t('scheduling.dateFilter')"
              />
            </template>
            <v-card class="view-range">
              <v-date-picker
                :model-value="rangeModel"
                multiple="range"
                color="primary"
                show-adjacent-months
                hide-header
                @update:model-value="pickRange"
              />
            </v-card>
          </v-menu>
          <div class="d-flex flex-wrap ga-1 mt-2">
            <v-chip v-for="p in (['pastDue', 'today', 'week', 'month'] as const)" :key="p" variant="outlined" size="small" @click="datePreset(p)">
              {{ t(`scheduling.datePreset.${p}`) }}
            </v-chip>
            <v-chip v-if="state.dateFrom || state.dateTo" variant="text" size="small" prepend-icon="mdi-close" @click="set({ dateFrom: null, dateTo: null })">
              {{ t('scheduling.clearDates') }}
            </v-chip>
          </div>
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
          <v-btn size="small" variant="text" :disabled="!filterCount" @click="set({ status: [], delivery: [], plannerCodes: [], dateFrom: null, dateTo: null })">
            {{ t('scheduling.clearFilters') }}
          </v-btn>
        </div>
      </v-card>
    </v-menu>

    <!-- Agrupar -->
    <v-menu location="bottom start" offset="4" :close-on-content-click="false">
      <template #activator="{ props: activator }">
        <v-btn
          v-tooltip:top="state.group.length ? t('scheduling.groupedBy', { by: groupSummary }) : t('scheduling.groupTip')"
          v-bind="activator"
          size="small"
          variant="text"
          prepend-icon="mdi-format-list-group"
          class="view-bar__btn"
          :class="{ 'view-bar__btn--on': state.group.length }"
        >
          {{ t('scheduling.group') }}
          <span v-if="state.group.length" class="view-bar__count">{{ state.group.length }}</span>
        </v-btn>
      </template>
      <v-list min-width="230">
        <v-list-subheader>{{ t('scheduling.groupLevels', { n: MAX_GROUP_LEVELS }) }}</v-list-subheader>
        <v-list-item
          v-for="g in groups"
          :key="g"
          :prepend-icon="groupIcon[g]"
          :title="t(`scheduling.groupBy.${g}`)"
          :active="state.group.includes(g)"
          :disabled="!state.group.includes(g) && state.group.length >= MAX_GROUP_LEVELS"
          color="primary"
          @click="toggleGroupLevel(g)"
        >
          <template v-if="state.group.includes(g)" #append>
            <span v-tooltip:top="t('scheduling.groupLevel', { n: state.group.indexOf(g) + 1 })" class="view-bar__level">{{ state.group.indexOf(g) + 1 }}</span>
          </template>
        </v-list-item>
        <v-divider />
        <v-list-item prepend-icon="mdi-format-list-bulleted" :title="t('scheduling.groupBy.none')" :disabled="!state.group.length" @click="set({ group: [] })" />
      </v-list>
    </v-menu>

    <!-- Ordenar (hasta 3 niveles) -->
    <v-menu location="bottom start" offset="4" :close-on-content-click="false">
      <template #activator="{ props: activator }">
        <v-btn
          v-tooltip:top="state.sort.length ? t('scheduling.sortedBy', { by: sortSummary }) : t('scheduling.arrange')"
          v-bind="activator"
          size="small"
          variant="text"
          :prepend-icon="state.sort[0]?.desc ? 'mdi-sort-descending' : 'mdi-sort-ascending'"
          class="view-bar__btn"
          :class="{ 'view-bar__btn--on': sortChanged }"
        >
          {{ t('scheduling.arrange') }}
          <span v-if="state.sort.length" class="view-bar__count">{{ state.sort.length }}</span>
        </v-btn>
      </template>
      <v-list min-width="250">
        <v-list-subheader>{{ t('scheduling.sortLevels', { n: MAX_SORT_LEVELS }) }}</v-list-subheader>
        <v-list-item
          v-for="key in sorts"
          :key="key"
          :prepend-icon="sortIcon[key]"
          :title="t(`scheduling.sortBy.${key}`)"
          :active="sortLevel(key) >= 0"
          :disabled="sortLevel(key) < 0 && key !== 'sequence' && state.sort.filter(l => l.key !== 'sequence').length >= MAX_SORT_LEVELS"
          color="primary"
          @click="pickSort(key)"
        >
          <template v-if="sortLevel(key) >= 0" #append>
            <div class="d-flex align-center ga-1">
              <v-icon
                v-if="key !== 'sequence'"
                v-tooltip:top="t(state.sort[sortLevel(key)]!.desc ? 'scheduling.sortDesc' : 'scheduling.sortAsc')"
                :icon="state.sort[sortLevel(key)]!.desc ? 'mdi-arrow-down' : 'mdi-arrow-up'"
                size="16"
              />
              <span v-tooltip:top="t('scheduling.sortLevel', { n: sortLevel(key) + 1 })" class="view-bar__level">{{ sortLevel(key) + 1 }}</span>
              <v-btn
                v-if="key !== 'sequence' || state.sort.length > 1"
                icon="mdi-close"
                size="x-small"
                variant="text"
                density="comfortable"
                :aria-label="t('scheduling.removeSort')"
                @click.stop="removeSort(key)"
              />
            </div>
          </template>
        </v-list-item>
        <v-divider class="my-1" />
        <v-list-item
          prepend-icon="mdi-format-list-group"
          :title="t('scheduling.sortGroups')"
          :disabled="!state.group.length || !state.sort.length || state.sort[0]?.key === 'sequence'"
          @click="set({ sortGroups: !state.sortGroups })"
        >
          <template #append>
            <div class="d-flex align-center ga-1">
              <v-icon v-tooltip:top="t('scheduling.sortGroupsTip')" icon="mdi-information-outline" size="16" class="text-medium-emphasis" />
              <v-switch :model-value="Boolean(state.sortGroups)" color="primary" density="compact" hide-details inset class="view-bar__switch" @click.stop="set({ sortGroups: !state.sortGroups })" />
            </div>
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

    <!-- Campos visibles de las filas -->
    <v-menu v-if="fieldOptions?.length" location="bottom end" offset="4" :close-on-content-click="false">
      <template #activator="{ props: activator }">
        <v-btn v-tooltip:top="t('scheduling.visibleFields')" v-bind="activator" icon="mdi-cog-outline" size="x-small" variant="text" class="view-bar__btn" :aria-label="t('scheduling.visibleFields')" />
      </template>
      <v-list min-width="220">
        <v-list-subheader>{{ t('scheduling.visibleFields') }}</v-list-subheader>
        <v-list-item
          v-for="f in fieldOptions"
          :key="f.value"
          :title="f.title"
          @click="fields = fields.includes(f.value) ? fields.filter(x => x !== f.value) : [...fields, f.value]"
        >
          <template #prepend>
            <v-checkbox-btn :model-value="fields.includes(f.value)" tabindex="-1" class="me-2" />
          </template>
        </v-list-item>
      </v-list>
    </v-menu>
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

.view-bar__switch {
  flex: 0 0 auto;
}

.view-bar__switch :deep(.v-selection-control) {
  min-height: 24px;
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

.view-bar__level {
  min-width: 18px;
  border-radius: 9px;
  font-size: 0.6875rem;
  font-weight: 700;
  line-height: 18px;
  text-align: center;
  color: rgb(var(--v-theme-on-primary));
  background: rgb(var(--v-theme-primary));
}

.view-range :deep(.v-date-picker) {
  width: 300px;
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
