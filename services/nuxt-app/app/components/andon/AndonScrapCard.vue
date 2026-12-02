<!-- Andon: captura de scrap (entre ciclos o al final de la orden; cada captura es independiente).
     El eventId se conserva hasta que el registro se confirma: un reintento no duplica el scrap. -->
<script setup lang="ts">
const props = defineProps<{
  disabled: boolean
  busy: boolean
  onRecord: (body: { qty: number, reasonCode?: string, note?: string, eventId: string }) => Promise<EpsError | null>
}>()

const qty = ref(1)
const reasonCode = ref('')
const note = ref('')
let pendingEventId: string | null = null
const error = ref<EpsError | null>(null)

// Si cambia lo capturado, es otro registro: nuevo eventId
watch([qty, reasonCode, note], () => {
  pendingEventId = null
  error.value = null
})

async function submit() {
  if (!qty.value || qty.value < 1) return
  pendingEventId ??= newEventId()
  error.value = await props.onRecord({
    qty: qty.value,
    reasonCode: reasonCode.value.trim() || undefined,
    note: note.value.trim() || undefined,
    eventId: pendingEventId,
  })
  if (!error.value) {
    pendingEventId = null
    qty.value = 1
    reasonCode.value = ''
    note.value = ''
  }
}
</script>

<template>
  <v-card variant="flat" class="border h-100">
    <v-card-item prepend-icon="mdi-delete-alert-outline" title="Scrap" subtitle="Piezas malas, entre ciclos o al final de la orden" />
    <v-card-text>
      <v-alert v-if="disabled" type="info" variant="tonal" density="compact" class="mb-3" text="Requiere una orden activa." />
      <v-form :disabled="disabled" class="d-flex flex-column ga-3" @submit.prevent="submit">
        <v-number-input v-model="qty" label="Cantidad" :min="1" control-variant="split" class="qty-input" />
        <div class="d-flex flex-wrap ga-2">
          <v-btn v-for="quick in [1, 2, 5, 10]" :key="quick" variant="tonal" @click="qty = quick">
            {{ quick }}
          </v-btn>
        </div>
        <v-text-field v-model="reasonCode" label="Motivo (opcional)" placeholder="p. ej. rebaba, burbuja, incompleta" />
        <v-text-field v-model="note" label="Nota (opcional)" />
        <EpsErrorAlert v-if="error" :error="error" hint="Puede reintentar: el mismo registro no se duplica." />
        <v-btn type="submit" color="error" size="x-large" block prepend-icon="mdi-plus" :loading="busy" :disabled="disabled">
          Registrar scrap
        </v-btn>
      </v-form>
    </v-card-text>
  </v-card>
</template>

<style scoped>
.qty-input :deep(input) {
  font-size: 1.5rem;
  font-weight: 700;
  text-align: center;
}
</style>
