<!-- Muestra el BOM tal como lo entrega Node-RED, sin suponer columnas fijas (la estructura del JSON aún no se define):
     - la lista de objetos más grande del JSON (las líneas del BOM, se llame como se llame) → tabla con columnas dinámicas
     - los valores sueltos del primer nivel → datos generales
     - el JSON completo, plegado -->
<script setup lang="ts">
const props = defineProps<{ payload: unknown }>()

type Row = Record<string, unknown>
interface FoundTable { path: string, rows: Row[] }

const isPlainObject = (value: unknown): value is Row =>
  typeof value === 'object' && value !== null && !Array.isArray(value)
const isScalar = (value: unknown) => value === null || ['string', 'number', 'boolean'].includes(typeof value)

// Busca arreglos de objetos hasta 4 niveles de profundidad; se queda con el más largo
function findTable(value: unknown, path: string, depth: number): FoundTable | null {
  if (depth > 4) return null
  const candidates: (FoundTable | null)[] = []
  if (Array.isArray(value)) {
    if (value.length && value.every(isPlainObject)) candidates.push({ path: path || '(raíz)', rows: value as Row[] })
    value.slice(0, 20).forEach((item, index) => candidates.push(findTable(item, `${path}[${index}]`, depth + 1)))
  }
  else if (isPlainObject(value)) {
    for (const [key, child] of Object.entries(value)) candidates.push(findTable(child, path ? `${path}.${key}` : key, depth + 1))
  }
  return candidates.reduce<FoundTable | null>(
    (best, candidate) => (candidate && (!best || candidate.rows.length > best.rows.length) ? candidate : best),
    null,
  )
}

const table = computed(() => findTable(props.payload, '', 0))

// Columnas: llaves con valores simples en las primeras 200 filas, en el orden en que aparecen
const headers = computed(() => {
  const keys: string[] = []
  for (const row of table.value?.rows.slice(0, 200) ?? []) {
    for (const [key, value] of Object.entries(row)) {
      if (isScalar(value) && !keys.includes(key)) keys.push(key)
    }
  }
  return keys.map(key => ({ title: key, key, sortable: true }))
})

// Datos generales: valores simples del primer nivel
const summary = computed(() =>
  isPlainObject(props.payload)
    ? Object.entries(props.payload).filter(([, value]) => isScalar(value)).map(([key, value]) => ({ key, value: String(value ?? '—') }))
    : [],
)

const { t } = useI18n()
const search = ref('')
const rawJson = computed(() => JSON.stringify(props.payload, null, 2))
</script>

<template>
  <div class="d-flex flex-column ga-4">
    <v-card v-if="summary.length" variant="flat" class="border">
      <v-card-item :title="t('bom.payloadGeneral')" />
      <v-card-text>
        <dl class="summary">
          <div v-for="item in summary" :key="item.key">
            <dt>{{ item.key }}</dt>
            <dd>{{ item.value }}</dd>
          </div>
        </dl>
      </v-card-text>
    </v-card>

    <v-card v-if="table" variant="flat" class="border">
      <v-card-item :title="t('bom.payloadLines', { n: table.rows.length })" :subtitle="t('bom.payloadFrom', { path: table.path })">
        <template #append>
          <v-text-field
            v-model="search"
            prepend-inner-icon="mdi-magnify"
            :placeholder="t('common.search')"
            density="compact"
            variant="outlined"
            hide-details
            clearable
            class="search-field"
          />
        </template>
      </v-card-item>
      <v-data-table
        :headers="headers"
        :items="table.rows"
        :search="search"
        :items-per-page="50"
        density="compact"
        fixed-header
        height="60vh"
        class="bom-table"
      />
    </v-card>
    <v-alert
      v-else
      type="info"
      variant="tonal"
      density="compact"
      :text="t('bom.payloadNoTable')"
    />

    <v-expansion-panels variant="accordion">
      <v-expansion-panel :title="t('bom.payloadRaw')" class="border" elevation="0">
        <v-expansion-panel-text>
          <pre class="raw-json">{{ rawJson }}</pre>
        </v-expansion-panel-text>
      </v-expansion-panel>
    </v-expansion-panels>
  </div>
</template>

<style scoped>
.summary {
  display: flex;
  flex-wrap: wrap;
  gap: 8px 32px;
}

.summary dt {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.summary dd {
  margin: 0;
  font-weight: 600;
}

.search-field {
  width: 260px;
}

.bom-table :deep(td) {
  white-space: nowrap;
}

.raw-json {
  max-height: 50vh;
  overflow: auto;
  font-family: 'IBM Plex Mono', monospace;
  font-size: 0.8125rem;
}
</style>
