<!-- Avance del plan: una fila por orden y una columna por estación de la línea (en orden de proceso). Cada celda
     muestra piezas buenas / planeadas y el estatus en esa estación; la columna de empaque final es la que completa la
     orden. Se señalan cierres parciales, órdenes fuera de plan y discrepancias de piezas. -->
<script setup lang="ts">
const props = defineProps<{ rows: PlanProgress[] }>()
const { t } = useI18n()

/** Columnas: estaciones de la primera fila (todas las filas traen las mismas, en el mismo orden) */
const stations = computed(() => props.rows[0]?.stations ?? [])

const pct = (good: number | null, planned: number) => (good && planned ? Math.min(100, Math.round(good / planned * 100)) : 0)
</script>

<template>
  <v-card variant="flat" class="border">
    <v-table v-if="rows.length" class="matrix" fixed-header>
      <thead>
        <tr>
          <th class="matrix__seq">
            #
          </th>
          <th>{{ t('scheduling.order') }}</th>
          <th class="text-end">
            {{ t('scheduling.qtyPlanned') }}
          </th>
          <th>{{ t('scheduling.status') }}</th>
          <th v-for="station in stations" :key="station.stationId" class="matrix__station">
            <div class="d-flex align-center ga-1">
              <v-icon v-if="station.isFinal" v-tooltip:top="t('scheduling.finalStationTip')" icon="mdi-package-variant-closed-check" size="16" color="success" />
              <span>{{ station.stationName }}</span>
            </div>
            <div class="text-body-small text-medium-emphasis">
              {{ slugToTitle(station.operationId) }}
            </div>
          </th>
        </tr>
      </thead>
      <tbody>
        <tr v-for="row in rows" :key="row.workOrder">
          <td class="matrix__seq">
            {{ row.sequence }}
          </td>
          <td>
            <div class="d-flex align-center ga-2">
              <span class="font-weight-bold">{{ row.workOrder }}</span>
              <v-icon v-if="row.priority !== 'NORMAL'" v-tooltip:top="t(`scheduling.priority.${row.priority}`)" :icon="priorityStyle[row.priority].icon" :color="priorityStyle[row.priority].color" size="18" />
            </div>
            <div class="d-flex align-center ga-1 mt-1">
              <SchedulingPartChip :part-number="row.partNumber" />
              <SchedulingDueChip :due-date="row.dueDate" :delivery="row.delivery" />
            </div>
          </td>
          <td class="text-end matrix__num">
            {{ row.qtyPlanned.toLocaleString() }}
          </td>
          <td>
            <v-chip size="small" variant="tonal" :color="orderStatusStyle[row.orderStatus].color" :prepend-icon="orderStatusStyle[row.orderStatus].icon" label>
              {{ t(`scheduling.orderStatus.${row.orderStatus}`) }}
            </v-chip>
          </td>
          <td v-for="cell in row.stations" :key="cell.stationId" class="matrix__cell">
            <template v-if="cell.status">
              <div class="d-flex align-center ga-1">
                <v-icon
                  v-tooltip:top="t(`scheduling.stationStatus.${cell.status}`)"
                  :icon="stationStatusStyle[cell.status].icon"
                  :color="stationStatusStyle[cell.status].color"
                  size="16"
                />
                <span class="matrix__num">{{ (cell.qtyGood ?? 0).toLocaleString() }} / {{ row.qtyPlanned.toLocaleString() }}</span>
                <v-icon v-if="cell.countMismatch" v-tooltip:top="t('scheduling.mismatchTip')" icon="mdi-alert-outline" color="warning" size="16" />
                <v-icon v-if="cell.offPlan" v-tooltip:top="t('scheduling.offPlanTip')" icon="mdi-map-marker-alert-outline" color="orange" size="16" />
              </div>
              <v-progress-linear
                :model-value="pct(cell.qtyGood, row.qtyPlanned)"
                :color="stationStatusStyle[cell.status].color"
                height="6"
                rounded
                class="mt-1"
              />
              <div v-if="cell.qtyScrap" class="text-body-small text-medium-emphasis">
                {{ t('scheduling.scrapN', { n: cell.qtyScrap }) }}
              </div>
            </template>
            <span v-else class="text-body-small text-disabled">{{ t('scheduling.notStarted') }}</span>
          </td>
        </tr>
      </tbody>
    </v-table>
    <div v-else class="pa-8 text-center text-medium-emphasis">
      <v-icon icon="mdi-table-clock" size="32" class="mb-2" />
      <div>{{ t('scheduling.noProgress') }}</div>
    </div>
  </v-card>
</template>

<style scoped>
.matrix {
  font-size: 0.875rem;
}

.matrix__seq {
  width: 40px;
  font-weight: 700;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.matrix__station {
  min-width: 140px;
}

.matrix__cell {
  min-width: 140px;
  padding-block: 6px !important;
  vertical-align: middle;
}

.matrix__num {
  font-variant-numeric: tabular-nums;
}
</style>
