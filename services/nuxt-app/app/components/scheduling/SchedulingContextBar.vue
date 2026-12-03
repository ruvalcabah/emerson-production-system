<!-- Contexto del plan (Scheduling): qué línea y qué día se está viendo. Barra pegada al contenido:
     líneas del área como pestañas (con sus planner codes) y navegador de día (anterior · fecha con calendario ·
     siguiente · hoy). -->
<script setup lang="ts">
const props = defineProps<{
  lines: PlanLine[]
  lineId: string
  date: string
}>()

const emit = defineEmits<{ 'update:lineId': [lineId: string], 'update:date': [date: string] }>()
const { t, locale } = useI18n()

const isToday = computed(() => props.date === localDate())
const dateObj = computed(() => {
  const [y, m, d] = props.date.split('-').map(Number)
  return new Date(y!, m! - 1, d!)
})
/** "jue 3 dic 2026" / "Thu Dec 3 2026" en el idioma de la interfaz */
const dateLabel = computed(() => {
  const parts = new Intl.DateTimeFormat(locale.value === 'en' ? 'en-US' : 'es-MX', {
    weekday: 'short', day: 'numeric', month: 'short', year: 'numeric',
  }).formatToParts(dateObj.value)
  const part = (type: string) => (parts.find(p => p.type === type)?.value ?? '').replace('.', '')
  return locale.value === 'en'
    ? `${part('weekday')} ${part('month')} ${part('day')} ${part('year')}`
    : `${part('weekday')} ${part('day')} ${part('month')} ${part('year')}`
})

const pickerOpen = ref(false)
function pick(value: unknown) {
  if (value instanceof Date) emit('update:date', localDate(0, value))
  pickerOpen.value = false
}
</script>

<template>
  <div class="context">
    <v-tabs
      :model-value="lineId"
      density="compact"
      color="primary"
      show-arrows
      class="context__lines"
      @update:model-value="value => emit('update:lineId', String(value))"
    >
      <v-tab v-for="line in lines" :key="line.lineId" :value="line.lineId" class="context__line">
        {{ line.name }}
        <span v-if="line.plannerCodes.length" v-tooltip:bottom="line.plannerCodes.join(', ')" class="context__codes">{{ line.plannerCodes.length }}</span>
      </v-tab>
    </v-tabs>

    <div class="context__date">
      <v-btn v-tooltip:bottom="t('scheduling.prevDay')" icon="mdi-chevron-left" variant="text" size="small" density="comfortable" :aria-label="t('scheduling.prevDay')" @click="emit('update:date', shiftDate(date, -1))" />
      <v-menu v-model="pickerOpen" :close-on-content-click="false" location="bottom end">
        <template #activator="{ props: activator }">
          <v-btn v-bind="activator" variant="text" size="small" prepend-icon="mdi-calendar-blank-outline" class="context__day">
            {{ dateLabel }}
          </v-btn>
        </template>
        <v-date-picker :model-value="dateObj" color="primary" show-adjacent-months hide-header @update:model-value="pick" />
      </v-menu>
      <v-btn v-tooltip:bottom="t('scheduling.nextDay')" icon="mdi-chevron-right" variant="text" size="small" density="comfortable" :aria-label="t('scheduling.nextDay')" @click="emit('update:date', shiftDate(date, 1))" />
      <v-btn variant="tonal" size="small" :disabled="isToday" class="ms-1" @click="emit('update:date', localDate())">
        {{ t('scheduling.today') }}
      </v-btn>
    </div>
  </div>
</template>

<style scoped>
.context {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  column-gap: 12px;
  padding-inline-end: 8px;
  border: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
  border-radius: 4px;
  background: rgb(var(--v-theme-surface));
}

.context__lines {
  flex: 1 1 auto;
  min-width: 0;
}

.context__line {
  font-weight: 600;
}

.context__codes {
  margin-inline-start: 6px;
  padding: 0 6px;
  border-radius: 8px;
  font-size: 0.6875rem;
  font-weight: 600;
  line-height: 16px;
  background: rgba(var(--v-theme-on-surface), 0.08);
}

.context__date {
  display: flex;
  align-items: center;
  flex: 0 0 auto;
}

.context__day {
  min-width: 132px;
  font-variant-numeric: tabular-nums;
}
</style>
