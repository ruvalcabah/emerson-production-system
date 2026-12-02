<!-- Inicio: dashboard de entrada de la estación (identidad, estado actual, métricas del turno, estados y módulos) -->
<script setup lang="ts">
import { stationStates, useStateTimelineSample } from '~/composables/useStationOverview'

const { area, productionLine, operationTitle, stationName, enabledModules, operation } = useStation()
const { overview, error: overviewError, loading } = useStationOverview()
const { status: nodeRedStatus } = useNodeRedHealth()
const { t } = useI18n()

// Turno real del catálogo (si hay); la línea de tiempo de estados es de ejemplo (fase siguiente)
const shiftStart = computed(() => (overview.value?.shiftStartsAt ? new Date(overview.value.shiftStartsAt) : null))
const shiftEnd = computed(() => (overview.value?.shiftEndsAt ? new Date(overview.value.shiftEndsAt) : null))
const timeline = useStateTimelineSample(shiftStart, shiftEnd)
const current = computed(() => ({ ...stationStates[timeline.value.current.state], label: t(`states.${timeline.value.current.state}`) }))

// Nombre del catálogo si Node-RED responde; si no, el de .env
const title = computed(() => overview.value?.stationName || stationName.value)

// Datos de la estación (vacíos se omiten)
const identity = computed(() => [
  { label: t('dashboard.area'), value: area.value },
  { label: t('dashboard.line'), value: productionLine.value },
  { label: t('dashboard.operation'), value: operationTitle.value },
].filter(item => item.value))

interface Metric { label: string, value: string | number, icon: string, color?: string, detail?: string, progress?: number, tooltip?: string }

const metrics = computed<Metric[]>(() => {
  const data = overview.value
  if (!data) {
    return [
      { label: t('dashboard.good'), value: '—', icon: 'mdi-check-circle-outline', color: 'success' },
      { label: t('dashboard.scrap'), value: '—', icon: 'mdi-close-circle-outline', color: 'error' },
      { label: t('dashboard.yield'), value: '—', icon: 'mdi-percent-circle-outline', tooltip: t('dashboard.yieldTip') },
      { label: t('dashboard.cycles'), value: '—', icon: 'mdi-sync' },
      { label: t('dashboard.workOrder'), value: '—', icon: 'mdi-clipboard-text-outline' },
    ]
  }
  const yieldPct = data.shiftPieces ? (data.shiftGood / data.shiftPieces) * 100 : undefined
  return [
    {
      label: t('dashboard.good'),
      value: data.shiftGood,
      icon: 'mdi-check-circle-outline',
      color: 'success',
      detail: t('dashboard.producedInShift', { n: data.shiftPieces }),
    },
    {
      label: t('dashboard.scrap'),
      value: data.shiftScrap,
      icon: 'mdi-close-circle-outline',
      color: 'error',
      detail: data.shiftPieces
        ? t('dashboard.scrapPct', { pct: ((data.shiftScrap / data.shiftPieces) * 100).toFixed(1) })
        : t('dashboard.noProduction'),
    },
    {
      label: t('dashboard.yield'),
      value: yieldPct === undefined ? '—' : `${yieldPct.toFixed(1)} %`,
      icon: 'mdi-percent-circle-outline',
      detail: t('dashboard.yieldDetail'),
      tooltip: t('dashboard.yieldTip'),
      progress: yieldPct,
    },
    {
      label: t('dashboard.cycles'),
      value: data.shiftCycles,
      icon: 'mdi-sync',
      detail: data.moldId
        ? t('dashboard.moldDetail', { mold: data.moldId, active: data.activeCavities ?? 0, total: data.cavityCount ?? 0 })
        : t('dashboard.noMold'),
    },
    {
      label: t('dashboard.workOrder'),
      value: data.workOrder ?? t('dashboard.noOrder'),
      icon: 'mdi-clipboard-text-outline',
      detail: data.workOrder
        ? (data.qtyOrdered
            ? t('dashboard.woDetailQty', { part: data.partNumber ?? '', good: data.woGood, qty: data.qtyOrdered })
            : t('dashboard.woDetail', { part: data.partNumber ?? '', good: data.woGood }))
        : t('dashboard.activateInAndon'),
      progress: data.workOrder && data.qtyOrdered ? Math.min(100, (data.woGood / data.qtyOrdered) * 100) : undefined,
    },
  ]
})

const nodeRed = computed(() => ({
  checking: { text: t('dashboard.checking'), color: 'grey', icon: 'mdi-progress-clock' },
  online: { text: t('dashboard.online'), color: 'success', icon: 'mdi-check-circle' },
  offline: { text: t('dashboard.offline'), color: 'error', icon: 'mdi-alert-circle' },
}[nodeRedStatus.value]))

// Base de datos: se sabe a través de Node-RED (el overview sale de TimescaleDB)
const database = computed(() => {
  if (loading.value) return { text: t('dashboard.checking'), color: 'grey', icon: 'mdi-progress-clock' }
  if (overview.value && !overviewError.value) return { text: t('dashboard.dbOnline'), color: 'success', icon: 'mdi-check-circle' }
  if (overviewError.value?.code === 'EPS_DB_UNAVAILABLE') return { text: t('dashboard.offline'), color: 'error', icon: 'mdi-alert-circle' }
  return { text: t('dashboard.dbNoData'), color: 'grey', icon: 'mdi-minus-circle-outline' }
})
</script>

<template>
  <v-alert
    v-if="!operation"
    type="warning"
    variant="tonal"
    :title="t('dashboard.notConfiguredTitle')"
    :text="t('dashboard.notConfiguredText')"
  />

  <div v-else class="dashboard">
    <!-- Estación y estado actual: lo primero que se lee al llegar -->
    <v-card variant="flat" class="station-card border mb-4">
      <div class="station-card__accent" :class="`bg-${current.color}`" />
      <v-card-text class="d-flex flex-wrap align-center ga-6 pa-5">
        <div class="flex-grow-1 min-w-0">
          <h1 class="station-card__name">
            {{ title }}
          </h1>
          <dl class="station-card__identity">
            <div v-for="item in identity" :key="item.label">
              <dt>{{ item.label }}</dt>
              <dd>{{ item.value }}</dd>
            </div>
          </dl>
        </div>
        <div class="station-card__state">
          <span class="text-medium-emphasis text-body-small">{{ t('dashboard.currentState') }}</span>
          <span class="station-card__state-value" :class="`text-${current.color}`">
            <v-icon :icon="current.icon" size="28" />{{ current.label }}
          </span>
          <span v-tooltip:bottom="t('dashboard.sampleTip')" class="text-medium-emphasis text-body-small">{{ t('dashboard.since', { time: formatShortTime(timeline.current.since) }) }} · {{ t('dashboard.sample') }}</span>
        </div>
      </v-card-text>
    </v-card>

    <div class="d-flex flex-wrap align-center ga-3 mb-3">
      <h2 class="section-title">
        {{ t('dashboard.shift') }}
      </h2>
      <span v-if="overview?.shiftName && shiftStart && shiftEnd" class="text-medium-emphasis text-body-medium">
        {{ t('dashboard.shiftRange', { name: overview.shiftName, start: formatShortTime(shiftStart), end: formatShortTime(shiftEnd) }) }}
      </span>
      <span v-else-if="overview" class="text-medium-emphasis text-body-medium">{{ t('dashboard.noShift') }}</span>
    </div>

    <EpsErrorAlert
      v-if="overviewError"
      :error="overviewError"
      :hint="t('dashboard.metricsHint')"
      class="mb-3"
    />

    <!-- Métricas del turno: 1 columna en celular, 2 en tablet, 5 en escritorio ancho -->
    <div class="metrics mb-4">
      <DashboardMetricTile v-for="metric in metrics" :key="metric.label" v-bind="metric" />
    </div>

    <!-- Línea de tiempo de estados del turno -->
    <v-card variant="flat" class="border mb-6">
      <v-card-item :title="t('dashboard.statesTitle')" :subtitle="t('dashboard.statesHint')">
        <template #append>
          <v-chip v-tooltip:bottom="t('dashboard.sampleTip')" size="small" color="warning" variant="tonal" label prepend-icon="mdi-flask-outline">
            {{ t('dashboard.sampleData') }}
          </v-chip>
        </template>
      </v-card-item>
      <v-card-text>
        <DashboardStateTimeline :segments="timeline.segments" :start="timeline.start" :end="timeline.end" />
      </v-card-text>
    </v-card>

    <v-row>
      <!-- Módulos habilitados en esta PC -->
      <v-col cols="12" lg="8">
        <div class="d-flex align-center ga-3 mb-3">
          <h2 class="section-title">
            {{ t('nav.modules') }}
          </h2>
          <v-spacer />
          <v-btn :to="operationPath(operation)" variant="text" color="primary" append-icon="mdi-chevron-right" size="small">
            {{ t('dashboard.viewAll') }}
          </v-btn>
        </div>
        <v-alert v-if="!enabledModules.length" type="info" variant="tonal" density="compact" :text="t('dashboard.noModules')" />
        <v-row v-else density="compact">
          <v-col v-for="definition in enabledModules" :key="definition.id" cols="12" sm="6">
            <v-card :to="modulePath(operation, definition.id)" variant="flat" :ripple="false" class="module-card border h-100">
              <v-card-item :prepend-icon="definition.icon" :title="definition.title" :subtitle="definition.description" />
            </v-card>
          </v-col>
        </v-row>
      </v-col>

      <!-- Conexiones: Node-RED es una consulta real; el resto se agrega con sus flujos -->
      <v-col cols="12" lg="4">
        <h2 class="section-title mb-3">
          {{ t('dashboard.connections') }}
        </h2>
        <v-card variant="flat" class="border">
          <v-list density="comfortable" lines="two">
            <v-list-item title="Node-RED" :subtitle="nodeRed.text">
              <template #prepend>
                <v-icon :icon="nodeRed.icon" :color="nodeRed.color" />
              </template>
            </v-list-item>
            <v-list-item :title="t('dashboard.database')" :subtitle="database.text">
              <template #prepend>
                <v-icon :icon="database.icon" :color="database.color" />
              </template>
            </v-list-item>
            <v-list-item :title="t('dashboard.scanner')" :subtitle="t('dashboard.scannerPending')">
              <template #prepend>
                <v-icon icon="mdi-minus-circle-outline" color="grey" />
              </template>
            </v-list-item>
          </v-list>
        </v-card>
      </v-col>
    </v-row>
  </div>
</template>

<style scoped>
.section-title {
  font-size: 1.125rem;
  font-weight: 600;
}

/* Tarjeta de la estación: franja de color con el estado actual a la izquierda */
.station-card {
  position: relative;
  overflow: hidden;
}

.station-card__accent {
  position: absolute;
  inset: 0 auto 0 0;
  width: 6px;
}

.station-card__name {
  font-size: clamp(1.5rem, 1.2rem + 1vw, 2rem);
  font-weight: 700;
  line-height: 1.2;
}

.station-card__identity {
  display: flex;
  flex-wrap: wrap;
  gap: 4px 28px;
  margin-top: 8px;
}

.station-card__identity dt {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.station-card__identity dd {
  margin: 0;
  font-size: 1rem;
  font-weight: 600;
}

.station-card__state {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  min-width: 200px;
}

.station-card__state-value {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 1.5rem;
  font-weight: 700;
  line-height: 1.3;
}

.metrics {
  display: grid;
  gap: 16px;
  grid-template-columns: 1fr;
}

@media (min-width: 600px) {
  .metrics { grid-template-columns: repeat(2, 1fr); }
}

@media (min-width: 1280px) {
  .metrics { grid-template-columns: repeat(5, 1fr); }
}

.module-card {
  transition: border-color 0.15s ease, background-color 0.15s ease;
}

.module-card:hover {
  border-color: rgba(var(--v-theme-primary), 0.45);
  background-color: rgba(var(--v-theme-primary), 0.04);
}

.module-card :deep(.v-card__overlay) {
  display: none;
}

.module-card :deep(.v-card-subtitle) {
  white-space: normal;
}
</style>
