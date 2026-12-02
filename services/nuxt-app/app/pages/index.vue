<!-- Inicio: dashboard de entrada de la estación (identidad, estado actual, métricas del turno, estados y módulos) -->
<script setup lang="ts">
import { stationStates } from '~/composables/useStationOverview'

const { area, operation, operationTitle, stationName, enabledModules } = useStation()
const { public: config } = useRuntimeConfig()
const { overview } = useStationOverview()
const { status: nodeRedStatus } = useNodeRedHealth()

const current = computed(() => stationStates[overview.value.current.state])

// Datos de la estación (vacíos se omiten)
const identity = computed(() => [
  { label: 'Área', value: area.value },
  { label: 'Línea', value: String(config.productionLine || '') },
  { label: 'Operación', value: operationTitle.value },
].filter(item => item.value))

const metrics = computed(() => {
  const data = overview.value
  const total = data.goodParts + data.rejectedParts
  return [
    {
      label: 'Piezas buenas',
      value: data.goodParts,
      icon: 'mdi-check-circle-outline',
      color: 'success',
      detail: `Meta del turno: ${data.partsTarget}`,
      progress: Math.min(100, (data.goodParts / data.partsTarget) * 100),
    },
    {
      label: 'Piezas rechazadas',
      value: data.rejectedParts,
      icon: 'mdi-close-circle-outline',
      color: 'error',
      detail: `${((data.rejectedParts / Math.max(total, 1)) * 100).toFixed(1)} % del total (${total})`,
    },
    {
      label: 'FPY',
      value: `${data.fpy.toFixed(1)} %`,
      icon: 'mdi-percent-circle-outline',
      detail: 'Piezas buenas a la primera',
      progress: data.fpy,
    },
    {
      label: 'Escaneos Pokayoke',
      value: data.scans.accepted,
      icon: 'mdi-barcode-scan',
      detail: `${data.scans.rejected} rechazados`,
    },
    {
      label: 'Orden de trabajo',
      value: data.workOrder.number,
      icon: 'mdi-clipboard-text-outline',
      detail: `${data.workOrder.partNumber}: ${data.workOrder.completed} de ${data.workOrder.quantity}`,
      progress: (data.workOrder.completed / data.workOrder.quantity) * 100,
    },
  ]
})

const nodeRed = computed(() => ({
  checking: { text: 'Verificando…', color: 'grey', icon: 'mdi-progress-clock' },
  online: { text: 'En línea', color: 'success', icon: 'mdi-check-circle' },
  offline: { text: 'Sin respuesta', color: 'error', icon: 'mdi-alert-circle' },
}[nodeRedStatus.value]))
</script>

<template>
  <v-alert
    v-if="!operation"
    type="warning"
    variant="tonal"
    title="Operación no configurada"
    text="Defina EPS_OPERATION en el .env de esta PC (p. ej. molding-press) y reinicie el frontend."
  />

  <div v-else class="dashboard">
    <!-- Estación y estado actual: lo primero que se lee al llegar -->
    <v-card variant="flat" class="station-card border mb-4">
      <div class="station-card__accent" :class="`bg-${current.color}`" />
      <v-card-text class="d-flex flex-wrap align-center ga-6 pa-5">
        <div class="flex-grow-1 min-w-0">
          <h1 class="station-card__name">
            {{ stationName }}
          </h1>
          <dl class="station-card__identity">
            <div v-for="item in identity" :key="item.label">
              <dt>{{ item.label }}</dt>
              <dd>{{ item.value }}</dd>
            </div>
          </dl>
        </div>
        <div class="station-card__state">
          <span class="text-medium-emphasis text-body-small">Estado actual</span>
          <span class="station-card__state-value" :class="`text-${current.color}`">
            <v-icon :icon="current.icon" size="28" />{{ current.label }}
          </span>
          <span class="text-medium-emphasis text-body-small">desde {{ formatShortTime(overview.current.since) }}</span>
        </div>
      </v-card-text>
    </v-card>

    <div class="d-flex flex-wrap align-center ga-3 mb-3">
      <h2 class="section-title">
        Turno
      </h2>
      <span class="text-medium-emphasis text-body-medium">
        {{ formatShortTime(overview.shift.start) }} – {{ formatShortTime(overview.shift.end) }}
      </span>
      <v-chip v-if="overview.isSample" size="small" color="warning" variant="tonal" label prepend-icon="mdi-flask-outline">
        Datos de ejemplo
      </v-chip>
    </div>

    <!-- Métricas del turno: 1 columna en celular, 2 en tablet, 5 en escritorio ancho -->
    <div class="metrics mb-4">
      <DashboardMetricTile v-for="metric in metrics" :key="metric.label" v-bind="metric" />
    </div>

    <!-- Línea de tiempo de estados del turno -->
    <v-card variant="flat" class="border mb-6">
      <v-card-item title="Estados de la estación" subtitle="Pase el cursor sobre un tramo para ver horario y duración" />
      <v-card-text>
        <DashboardStateTimeline :segments="overview.timeline" :start="overview.shift.start" :end="overview.shift.end" />
      </v-card-text>
    </v-card>

    <v-row>
      <!-- Módulos habilitados en esta PC -->
      <v-col cols="12" lg="8">
        <div class="d-flex align-center ga-3 mb-3">
          <h2 class="section-title">
            Módulos
          </h2>
          <v-spacer />
          <v-btn :to="operationPath(operation)" variant="text" color="primary" append-icon="mdi-chevron-right" size="small">
            Ver todos
          </v-btn>
        </div>
        <v-alert v-if="!enabledModules.length" type="info" variant="tonal" text="No hay módulos activos en esta PC (EPS_MODULES en .env)." />
        <v-row v-else dense>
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
          Conexiones
        </h2>
        <v-card variant="flat" class="border">
          <v-list density="comfortable" lines="two">
            <v-list-item title="Node-RED" :subtitle="nodeRed.text">
              <template #prepend>
                <v-icon :icon="nodeRed.icon" :color="nodeRed.color" />
              </template>
            </v-list-item>
            <v-list-item title="Base de datos" subtitle="Pendiente: se consulta a través de Node-RED">
              <template #prepend>
                <v-icon icon="mdi-minus-circle-outline" color="grey" />
              </template>
            </v-list-item>
            <v-list-item title="Escáner" subtitle="Pendiente: lo reporta el flujo de la estación">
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
