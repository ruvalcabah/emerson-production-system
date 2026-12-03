<!-- Mold Inventory Control (estación de supervisión): plano de racks y lista de moldes con estatus, ubicación,
     ciclos, mantenimiento y cavidades; alertas arriba como filtros; detalle del molde en panel lateral con sus
     movimientos de inventario (solo admin). (docs/05) -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const inventory = useMoldInventory()
const { molds, racks, loading, busy, loadError, selectedId, selected, history, historyLoading, occupancy, counts } = inventory
const session = useSessionStore()
const { t } = useI18n()

const tab = ref<'racks' | 'list'>('racks')
const search = ref<string | null>(null)
watch(search, (id) => {
  if (id) selectedId.value = id
})

// Filtros por alerta (chips de arriba)
type Filter = 'overdue' | 'dueSoon' | 'mismatch' | 'outOfPlace' | 'unmounted' | 'mounted'
const filter = ref<Filter | null>(null)
const filters = computed(() => ([
  { id: 'overdue', label: t('molds.filter.overdue'), color: 'error', icon: 'mdi-alert-octagon-outline' },
  { id: 'dueSoon', label: t('molds.filter.dueSoon'), color: 'warning', icon: 'mdi-wrench-clock' },
  { id: 'mismatch', label: t('molds.filter.mismatch'), color: 'error', icon: 'mdi-alert-outline' },
  { id: 'outOfPlace', label: t('molds.filter.outOfPlace'), color: 'orange', icon: 'mdi-map-marker-alert' },
  { id: 'unmounted', label: t('molds.filter.unmounted'), color: 'warning', icon: 'mdi-tray-arrow-up' },
  { id: 'mounted', label: t('molds.filter.mounted'), color: 'info', icon: 'mdi-cog-play-outline' },
] as const).map(f => ({ ...f, n: counts.value[f.id] })))
const matches = (m: MoldInventoryItem, f: Filter | null) => {
  switch (f) {
    case 'overdue': return m.pmAlert === 'OVERDUE'
    case 'dueSoon': return m.pmAlert === 'DUE_SOON'
    case 'mismatch': return m.mismatches > 0
    case 'outOfPlace': return m.outOfPlace
    case 'unmounted': return m.status === 'UNMOUNTED'
    case 'mounted': return m.status === 'MOUNTED'
    default: return true
  }
}
const filtered = computed(() => molds.value.filter(m => matches(m, filter.value)))
function toggleFilter(id: Filter) {
  filter.value = filter.value === id ? null : id
  if (filter.value) tab.value = 'list'
}

/** Moldes que no están en un rack (montados, desmontados, en taller o de baja) */
const offRack = computed(() => molds.value.filter(m => m.status !== 'IN_STORAGE'))

const where = (m: MoldInventoryItem) => (m.status === 'MOUNTED'
  ? m.stationId ?? '—'
  : m.status === 'IN_STORAGE' ? formatSlot(m.rackId, m.level, m.position) ?? '—' : t(`molds.status.${m.status}`))

const headers = computed(() => [
  { title: t('molds.mold'), key: 'moldId' },
  { title: t('molds.statusLabel'), key: 'status' },
  { title: t('molds.where'), key: 'where', sortable: false },
  { title: t('molds.totalCycles'), key: 'totalCycles', align: 'end' as const },
  { title: t('molds.sincePm'), key: 'cyclesSincePm', align: 'end' as const },
  { title: t('molds.cavities'), key: 'activeCavities', align: 'end' as const },
  { title: '', key: 'alerts', sortable: false },
])

const drawer = computed({ get: () => Boolean(selected.value), set: (open) => { if (!open) selectedId.value = null } })

// Movimientos de inventario
const moveOpen = ref(false)
const movement = ref<MoldMovement>('IN_STORAGE')
const moveError = ref<EpsError | null>(null)
function startMove(next: MoldMovement) {
  movement.value = next
  moveError.value = null
  moveOpen.value = true
}
async function confirmMove(change: MoldStatusChange) {
  if (!selected.value) return
  moveError.value = await inventory.setStatus(selected.value.moldId, change)
  if (!moveError.value) moveOpen.value = false
}
</script>

<template>
  <div>
    <PageHeader :title="t('modules.mold-inventory.title')">
      <template #meta>
        <span class="text-body-large">{{ t('molds.countMolds', { n: molds.length }) }}</span>
      </template>
      <template #actions>
        <v-autocomplete
          v-model="search"
          :items="molds.map(m => m.moldId)"
          :placeholder="t('molds.findMold')"
          prepend-inner-icon="mdi-magnify"
          density="compact"
          variant="outlined"
          hide-details
          clearable
          class="molds__search"
        />
        <v-btn v-tooltip:bottom="t('common.refresh')" icon="mdi-refresh" variant="text" :aria-label="t('common.refresh')" :loading="loading" @click="inventory.load()" />
      </template>
    </PageHeader>

    <EpsErrorAlert v-if="loadError" :error="loadError" class="mb-4" />

    <!-- Alertas como filtros -->
    <div class="d-flex flex-wrap ga-2 mb-4">
      <v-chip
        v-for="f in filters"
        :key="f.id"
        :color="f.n ? f.color : undefined"
        :variant="filter === f.id ? 'flat' : 'tonal'"
        :prepend-icon="f.icon"
        :disabled="!f.n && filter !== f.id"
        label
        @click="toggleFilter(f.id)"
      >
        {{ f.label }}
        <strong class="ms-2">{{ f.n }}</strong>
      </v-chip>
    </div>

    <v-tabs v-model="tab" density="compact" color="primary" class="mb-3">
      <v-tab value="racks" prepend-icon="mdi-view-grid-outline">
        {{ t('molds.tabRacks') }}
      </v-tab>
      <v-tab value="list" prepend-icon="mdi-format-list-bulleted">
        {{ t('molds.tabList') }}
      </v-tab>
    </v-tabs>

    <v-skeleton-loader v-if="loading && !molds.length" type="card" />

    <v-window v-else v-model="tab">
      <v-window-item value="racks">
        <v-row>
          <v-col cols="12" lg="9">
            <v-card variant="flat" class="border pa-4 molds__plan">
              <MoldRackPlan v-if="racks.length" :racks="racks" :occupancy="occupancy" :highlight="selectedId" @select="m => selectedId = m.moldId" />
              <div v-else class="text-center text-medium-emphasis pa-6">
                {{ t('molds.noRacks') }}
              </div>
            </v-card>
            <div class="d-flex flex-wrap ga-4 mt-2 text-caption text-medium-emphasis">
              <span><v-icon icon="mdi-square-rounded-outline" color="success" size="14" /> {{ t('molds.legendStored') }}</span>
              <span><v-icon icon="mdi-square-rounded-outline" size="14" class="legend-dashed" /> {{ t('molds.legendReserved') }}</span>
              <span><v-icon icon="mdi-map-marker-alert" color="orange" size="14" /> {{ t('molds.outOfPlace') }}</span>
              <span><v-icon icon="mdi-wrench-clock" color="warning" size="14" /> {{ t('molds.pm.DUE_SOON') }}</span>
              <span><v-icon icon="mdi-alert-octagon-outline" color="error" size="14" /> {{ t('molds.pm.OVERDUE') }}</span>
            </div>
          </v-col>
          <v-col cols="12" lg="3">
            <v-card variant="flat" class="border">
              <div class="pa-3 text-title-small font-weight-bold">
                {{ t('molds.offRack', { n: offRack.length }) }}
              </div>
              <v-divider />
              <v-list density="compact" class="py-0">
                <v-list-item
                  v-for="m in offRack"
                  :key="m.moldId"
                  :active="selectedId === m.moldId"
                  :prepend-icon="moldStatusStyle[m.status].icon"
                  :base-color="moldStatusStyle[m.status].color"
                  :title="m.moldId"
                  :subtitle="where(m)"
                  @click="selectedId = m.moldId"
                />
              </v-list>
            </v-card>
          </v-col>
        </v-row>
      </v-window-item>

      <v-window-item value="list">
        <v-card variant="flat" class="border">
          <v-data-table
            :headers="headers"
            :items="filtered"
            item-value="moldId"
            density="comfortable"
            :items-per-page="25"
            hover
            @click:row="(_e: unknown, row: { item: MoldInventoryItem }) => selectedId = row.item.moldId"
          >
            <template #[`item.moldId`]="{ item }">
              <span class="font-weight-bold">{{ item.moldId }}</span>
            </template>
            <template #[`item.status`]="{ item }">
              <v-chip size="small" variant="tonal" :color="moldStatusStyle[item.status].color" :prepend-icon="moldStatusStyle[item.status].icon" label>
                {{ t(`molds.status.${item.status}`) }}
              </v-chip>
            </template>
            <template #[`item.where`]="{ item }">
              {{ where(item) }}
              <v-icon v-if="item.outOfPlace" v-tooltip:top="t('molds.outOfPlace')" icon="mdi-map-marker-alert" color="orange" size="16" />
            </template>
            <template #[`item.totalCycles`]="{ item }">
              <span class="molds__num">{{ item.totalCycles.toLocaleString() }}</span>
            </template>
            <template #[`item.cyclesSincePm`]="{ item }">
              <div class="molds__pm">
                <span class="molds__num">{{ pmPercent(item) !== null ? `${pmPercent(item)} %` : '—' }}</span>
                <v-progress-linear v-if="pmPercent(item) !== null" :model-value="Math.min(pmPercent(item)!, 100)" :color="pmAlertStyle[item.pmAlert].color" height="4" rounded />
              </div>
            </template>
            <template #[`item.activeCavities`]="{ item }">
              <span class="molds__num">{{ item.activeCavities }} / {{ item.cavityCount }}</span>
            </template>
            <template #[`item.alerts`]="{ item }">
              <v-icon v-if="item.pmAlert !== 'OK'" v-tooltip:top="t(`molds.pm.${item.pmAlert}`)" :icon="pmAlertStyle[item.pmAlert].icon" :color="pmAlertStyle[item.pmAlert].color" size="18" />
              <v-icon v-if="item.mismatches" v-tooltip:top="t('molds.mismatchRuns', { n: item.mismatches })" icon="mdi-alert-outline" color="error" size="18" />
            </template>
          </v-data-table>
        </v-card>
      </v-window-item>
    </v-window>

    <v-navigation-drawer v-model="drawer" location="end" temporary width="460">
      <MoldDetailPanel
        v-if="selected"
        :mold="selected"
        :history="history"
        :history-loading="historyLoading"
        :can-edit="session.isAdmin"
        :busy="busy"
        @move="startMove"
        @close="selectedId = null"
      />
    </v-navigation-drawer>

    <MoldMoveDialog
      v-model="moveOpen"
      :mold="selected"
      :movement="movement"
      :racks="racks"
      :occupancy="occupancy"
      :loading="busy"
      :error="moveError"
      @confirm="confirmMove"
    />
  </div>
</template>

<style scoped>
.molds__search {
  min-width: 220px;
}

.molds__plan {
  overflow: auto;
}

.molds__num {
  font-variant-numeric: tabular-nums;
}

.molds__pm {
  min-width: 80px;
}

.legend-dashed {
  opacity: 0.5;
}
</style>
