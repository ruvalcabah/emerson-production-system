<script setup lang="ts">
import type { StateSegment, StationState } from '~/composables/useStationOverview'
import { stationStates } from '~/composables/useStationOverview'

const { t } = useI18n()

// Línea de tiempo de estados del turno: una barra por tramo, ancho proporcional a su duración.
// Lo que falta del turno queda vacío (rayado). Debajo: eje de horas y total por estado.
const props = defineProps<{
  segments: StateSegment[]
  start: Date
  end: Date
}>()

const span = computed(() => props.end.getTime() - props.start.getTime())

function percent(from: Date, to: Date) {
  return ((to.getTime() - from.getTime()) / span.value) * 100
}

const bars = computed(() => props.segments.map(segment => ({
  ...segment,
  ...stationStates[segment.state],
  label: t(`states.${segment.state}`),
  width: percent(segment.start, segment.end),
  duration: formatDuration(segment.end.getTime() - segment.start.getTime()),
})))

// Eje: una marca cada hora en punto dentro del turno
const ticks = computed(() => {
  const result: { label: string, left: number }[] = []
  const tick = new Date(props.start)
  tick.setMinutes(0, 0, 0)
  if (tick < props.start) tick.setHours(tick.getHours() + 1)
  while (tick <= props.end) {
    result.push({ label: formatShortTime(tick), left: percent(props.start, tick) })
    tick.setHours(tick.getHours() + 1)
  }
  return result
})

// Total de tiempo por estado, en el orden de la leyenda
const totals = computed(() => (Object.keys(stationStates) as StationState[]).map((state) => {
  const ms = props.segments
    .filter(segment => segment.state === state)
    .reduce((sum, segment) => sum + segment.end.getTime() - segment.start.getTime(), 0)
  return { state, ...stationStates[state], label: t(`states.${state}`), duration: formatDuration(ms) }
}))
</script>

<template>
  <div class="timeline">
    <div class="timeline__track" role="img" :aria-label="t('dashboard.timelineAria', { start: formatShortTime(start), end: formatShortTime(end) })">
      <v-tooltip v-for="(bar, index) in bars" :key="index" location="top">
        <template #activator="{ props: activator }">
          <div v-bind="activator" class="timeline__bar" :class="`bg-${bar.color}`" :style="{ width: `${bar.width}%` }" />
        </template>
        <strong>{{ bar.label }}</strong><br>
        {{ formatShortTime(bar.start) }} – {{ formatShortTime(bar.end) }} ({{ bar.duration }})
      </v-tooltip>
    </div>

    <div class="timeline__axis" aria-hidden="true">
      <span v-for="tick in ticks" :key="tick.label" class="timeline__tick" :style="{ left: `${tick.left}%` }">
        {{ tick.label }}
      </span>
    </div>

    <ul class="timeline__legend">
      <li v-for="total in totals" :key="total.state">
        <span class="timeline__swatch" :class="`bg-${total.color}`" />
        <span>{{ total.label }}</span>
        <strong>{{ total.duration }}</strong>
      </li>
    </ul>
  </div>
</template>

<style scoped>
.timeline__track {
  display: flex;
  height: 40px;
  border-radius: 8px;
  overflow: hidden;
  /* Resto del turno (aún no transcurre): rayado tenue */
  background: repeating-linear-gradient(
    -45deg,
    rgba(var(--v-theme-on-surface), 0.04) 0 6px,
    rgba(var(--v-theme-on-surface), 0.09) 6px 12px
  );
}

/* Separación fina entre tramos para distinguir dos tramos seguidos del mismo color */
.timeline__bar {
  height: 100%;
  box-shadow: inset -1px 0 0 rgba(var(--v-theme-surface), 0.6);
  transition: filter 0.15s ease;
}

.timeline__bar:hover {
  filter: brightness(1.12);
}

.timeline__axis {
  position: relative;
  height: 22px;
  margin-top: 6px;
}

.timeline__tick {
  position: absolute;
  transform: translateX(-50%);
  font-size: 0.75rem;
  font-variant-numeric: tabular-nums;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
  white-space: nowrap;
}

/* La primera y la última marca no se salen de la barra */
.timeline__tick:first-child { transform: none; }
.timeline__tick:last-child:not(:first-child) { transform: translateX(-100%); }

.timeline__legend {
  display: flex;
  flex-wrap: wrap;
  gap: 8px 24px;
  margin-top: 12px;
  padding: 0;
  list-style: none;
  font-size: 0.875rem;
}

.timeline__legend li {
  display: flex;
  align-items: center;
  gap: 8px;
}

.timeline__legend strong {
  font-variant-numeric: tabular-nums;
}

.timeline__swatch {
  width: 12px;
  height: 12px;
  border-radius: 3px;
}

@media (max-width: 599px) {
  /* En celular, una marca de cada tres (primera, cuarta…) para que no se encimen */
  .timeline__tick:nth-child(3n + 2),
  .timeline__tick:nth-child(3n) { display: none; }
}
</style>
