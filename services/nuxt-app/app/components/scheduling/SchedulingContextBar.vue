<!-- Contexto del plan (Scheduling): qué línea y qué día se está viendo. Barra pegada al contenido:
     selector de línea (menú con búsqueda: un supervisor puede tener muchas líneas; cada una con sus planner codes) y
     navegador de día (anterior · fecha con calendario · siguiente · hoy). -->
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

const linesOpen = ref(false)
const lineSearch = ref('')
const current = computed(() => props.lines.find(l => l.lineId === props.lineId) ?? null)
const filteredLines = computed(() => {
  const q = lineSearch.value.trim().toLowerCase()
  return props.lines.filter(l => !q || l.name.toLowerCase().includes(q) || l.plannerCodes.some(c => c.toLowerCase().includes(q)))
})
function pickLine(lineId: string) {
  linesOpen.value = false
  lineSearch.value = ''
  if (lineId !== props.lineId) emit('update:lineId', lineId)
}

const pickerOpen = ref(false)
function pick(value: unknown) {
  if (value instanceof Date) emit('update:date', localDate(0, value))
  pickerOpen.value = false
}
</script>

<template>
  <div class="context">
    <v-menu v-model="linesOpen" location="bottom start" offset="4" :close-on-content-click="false">
      <template #activator="{ props: activator }">
        <button v-bind="activator" type="button" class="context__line-btn" :aria-label="t('scheduling.line')">
          <v-icon icon="mdi-factory" size="18" class="text-medium-emphasis" />
          <span class="context__line-label">{{ t('scheduling.line') }}</span>
          <span class="context__line-name">{{ current?.name ?? '—' }}</span>
          <span v-if="current?.plannerCodes.length" class="context__codes">{{ t('scheduling.plannerCodesN', { n: current.plannerCodes.length }) }}</span>
          <v-icon icon="mdi-chevron-down" size="18" class="text-medium-emphasis" />
        </button>
      </template>
      <v-card width="320" class="context__menu">
        <div v-if="lines.length > 6" class="pa-2 pb-0">
          <v-text-field v-model="lineSearch" :placeholder="t('scheduling.searchLine')" prepend-inner-icon="mdi-magnify" class="eps-slim-field" autofocus clearable />
        </div>
        <v-list class="context__menu-list">
          <v-list-subheader>{{ t('scheduling.linesN', { n: lines.length }) }}</v-list-subheader>
          <v-list-item
            v-for="line in filteredLines"
            :key="line.lineId"
            :title="line.name"
            :subtitle="line.plannerCodes.length ? line.plannerCodes.join(', ') : t('scheduling.noPlannerCodes')"
            :active="line.lineId === lineId"
            color="primary"
            @click="pickLine(line.lineId)"
          >
            <template v-if="line.lineId === lineId" #append>
              <v-icon icon="mdi-check" size="16" />
            </template>
          </v-list-item>
          <v-list-item v-if="!filteredLines.length" :title="t('scheduling.noMatches')" disabled />
        </v-list>
      </v-card>
    </v-menu>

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

.context {
  min-height: 40px;
}

.context__line-btn {
  display: flex;
  align-items: center;
  gap: 8px;
  height: 32px;
  margin: 4px;
  padding: 0 8px;
  border: 0;
  border-radius: 4px;
  font-size: 0.875rem;
  color: rgb(var(--v-theme-on-surface));
  background: transparent;
}

.context__line-btn:focus {
  outline: none;
}

.context__line-btn:hover,
.context__line-btn[aria-expanded='true'] {
  background: rgba(var(--v-theme-on-surface), 0.05);
}

/* Teclado: anillo de enfoque discreto en el color primario */
.context__line-btn:focus-visible {
  box-shadow: 0 0 0 2px rgba(var(--v-theme-primary), 0.5);
}

.context__line-label {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.context__line-name {
  font-weight: 700;
}

.context__codes {
  padding: 0 6px;
  border-radius: 4px;
  font-size: 0.6875rem;
  line-height: 18px;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
  background: rgba(var(--v-theme-on-surface), 0.06);
}

.context__menu-list {
  max-height: 360px;
  overflow-y: auto;
}

.context__menu-list :deep(.v-list-item-subtitle) {
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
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
