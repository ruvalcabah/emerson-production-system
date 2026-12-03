<script setup lang="ts">
// Métrica del dashboard: nombre, valor grande y detalle; barra de avance opcional (0–100) y explicación (tooltip)
defineProps<{
  label: string
  value: string | number
  icon: string
  detail?: string
  progress?: number
  color?: string
  /** Explicación de la métrica: ícono de información junto al nombre */
  tooltip?: string
}>()
</script>

<template>
  <v-card variant="flat" class="metric border h-100">
    <v-card-text class="d-flex flex-column ga-1 h-100">
      <div class="d-flex align-center ga-2 text-medium-emphasis">
        <v-icon :icon="icon" size="20" :color="color" />
        <span class="metric__label">{{ label }}</span>
        <v-icon v-if="tooltip" v-tooltip:top="tooltip" icon="mdi-information-outline" size="16" class="ms-auto" :aria-label="tooltip" />
      </div>
      <span class="metric__value" :class="color ? `text-${color}` : undefined">{{ value }}</span>
      <span v-if="detail" class="metric__detail text-medium-emphasis">{{ detail }}</span>
      <v-progress-linear
        v-if="progress !== undefined"
        :model-value="progress"
        :color="color ?? 'primary'"
        height="6"
        rounded
        class="mt-auto"
      />
    </v-card-text>
  </v-card>
</template>

<style scoped>
.metric__label {
  font-size: 0.875rem;
  font-weight: 500;
}

/* Cifra principal: grande, de ancho fijo para que no salte al actualizarse */
.metric__value {
  font-size: 1.5rem;
  font-weight: 700;
  line-height: 1.15;
  font-variant-numeric: tabular-nums;
}

.metric__detail {
  font-size: 0.8125rem;
  margin-bottom: 6px;
}
</style>
