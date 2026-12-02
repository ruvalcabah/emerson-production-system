<!-- Andon: orden activa, producción de la orden y del turno, activar y cerrar orden -->
<script setup lang="ts">
const props = defineProps<{
  overview: StationOverview | null
  busy: boolean
  onStart: (body: { workOrder: string, partNumber: string, qty?: number }) => Promise<boolean>
  onEnd: (reason?: string) => Promise<boolean>
}>()

const hasOrder = computed(() => Boolean(props.overview?.workOrder))
const progress = computed(() => {
  const data = props.overview
  if (!data?.qtyOrdered) return null
  return Math.min(100, (data.woGood / data.qtyOrdered) * 100)
})

const rows = computed(() => {
  const data = props.overview
  return [
    { label: 'Orden', cycles: data?.woCycles ?? 0, pieces: data?.woPieces ?? 0, scrap: data?.woScrap ?? 0, good: data?.woGood ?? 0 },
    {
      label: data?.shiftName ? `Turno: ${data.shiftName}` : 'Turno (sin turno definido)',
      cycles: data?.shiftCycles ?? 0,
      pieces: data?.shiftPieces ?? 0,
      scrap: data?.shiftScrap ?? 0,
      good: data?.shiftGood ?? 0,
    },
  ]
})

// Activar orden
const startOpen = ref(false)
const startForm = reactive({ workOrder: '', partNumber: '', qty: undefined as number | undefined })
const required = (value: unknown) => Boolean(String(value ?? '').trim()) || 'Obligatorio'
async function submitStart() {
  if (!startForm.workOrder.trim() || !startForm.partNumber.trim()) return
  const ok = await props.onStart({
    workOrder: startForm.workOrder.trim(),
    partNumber: startForm.partNumber.trim(),
    qty: startForm.qty || undefined,
  })
  if (ok) {
    startOpen.value = false
    Object.assign(startForm, { workOrder: '', partNumber: '', qty: undefined })
  }
}

// Cerrar orden
const endOpen = ref(false)
const endReason = ref('')
async function submitEnd() {
  if (await props.onEnd(endReason.value.trim() || undefined)) {
    endOpen.value = false
    endReason.value = ''
  }
}
</script>

<template>
  <v-card variant="flat" class="border h-100">
    <v-card-item prepend-icon="mdi-clipboard-text-outline" title="Orden de trabajo">
      <template #append>
        <v-btn v-if="!hasOrder" color="primary" size="large" prepend-icon="mdi-play" :disabled="busy" @click="startOpen = true">
          Activar orden
        </v-btn>
        <v-btn v-else color="error" variant="tonal" size="large" prepend-icon="mdi-stop" :disabled="busy" @click="endOpen = true">
          Cerrar orden
        </v-btn>
      </template>
    </v-card-item>

    <v-card-text>
      <div v-if="hasOrder" class="d-flex flex-wrap align-end ga-6 mb-4">
        <div>
          <div class="text-medium-emphasis text-body-small">
            Orden
          </div>
          <div class="wo-number">
            {{ overview!.workOrder }}
          </div>
        </div>
        <div>
          <div class="text-medium-emphasis text-body-small">
            Número de parte
          </div>
          <div class="text-title-large font-weight-bold">
            {{ overview!.partNumber }}
          </div>
        </div>
        <div v-if="overview!.woStartedAt">
          <div class="text-medium-emphasis text-body-small">
            Inicio
          </div>
          <div class="text-title-medium">
            {{ formatDateTime(new Date(overview!.woStartedAt)) }}
          </div>
        </div>
      </div>
      <v-alert v-else type="info" variant="tonal" class="mb-4" text="Sin orden activa. Active una orden para registrar producción y scrap." />

      <div v-if="progress !== null" class="mb-4">
        <div class="d-flex justify-space-between text-body-medium mb-1">
          <span>Buenas: {{ overview!.woGood }} de {{ overview!.qtyOrdered }}</span>
          <span>{{ progress.toFixed(0) }} %</span>
        </div>
        <v-progress-linear :model-value="progress" color="success" height="10" rounded />
      </div>

      <v-table density="comfortable" class="production-table">
        <thead>
          <tr>
            <th />
            <th class="text-end">
              Ciclos
            </th>
            <th class="text-end">
              Piezas
            </th>
            <th class="text-end">
              Scrap
            </th>
            <th class="text-end">
              Buenas
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="row in rows" :key="row.label">
            <td class="font-weight-medium">
              {{ row.label }}
            </td>
            <td class="text-end">
              {{ row.cycles }}
            </td>
            <td class="text-end">
              {{ row.pieces }}
            </td>
            <td class="text-end text-error">
              {{ row.scrap }}
            </td>
            <td class="text-end text-success font-weight-bold">
              {{ row.good }}
            </td>
          </tr>
        </tbody>
      </v-table>
    </v-card-text>

    <v-dialog v-model="startOpen" max-width="480">
      <v-card title="Activar orden de trabajo">
        <v-form @submit.prevent="submitStart">
          <v-card-text class="d-flex flex-column ga-3">
            <v-text-field v-model="startForm.workOrder" label="Orden de trabajo" :rules="[required]" autofocus />
            <v-text-field v-model="startForm.partNumber" label="Número de parte" :rules="[required]" />
            <v-number-input v-model="startForm.qty" label="Cantidad (opcional)" :min="1" control-variant="split" />
            <span class="text-medium-emphasis text-body-small">Node-RED consulta el BOM en el ERP y guarda la copia usada.</span>
          </v-card-text>
          <v-card-actions>
            <v-btn variant="text" @click="startOpen = false">
              Cancelar
            </v-btn>
            <v-btn type="submit" color="primary" variant="flat" :loading="busy">
              Activar
            </v-btn>
          </v-card-actions>
        </v-form>
      </v-card>
    </v-dialog>

    <v-dialog v-model="endOpen" max-width="480">
      <v-card :title="`Cerrar la orden ${overview?.workOrder ?? ''}`">
        <v-card-text>
          <v-text-field v-model="endReason" label="Motivo (opcional)" autofocus />
        </v-card-text>
        <v-card-actions>
          <v-btn variant="text" @click="endOpen = false">
            Cancelar
          </v-btn>
          <v-btn color="error" variant="flat" :loading="busy" @click="submitEnd">
            Cerrar orden
          </v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>
  </v-card>
</template>

<style scoped>
.wo-number {
  font-size: 1.75rem;
  font-weight: 700;
  line-height: 1.2;
}

.production-table {
  font-variant-numeric: tabular-nums;
}

.production-table td,
.production-table th {
  font-size: 1rem;
}
</style>
