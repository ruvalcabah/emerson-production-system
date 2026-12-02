<!-- Andon: molde montado y sus cavidades (activar/desactivar con motivo), montar y desmontar.
     Desmontar con una orden activa exige motivo (circunstancia especial; la base lo valida: EPS_REASON_REQUIRED). -->
<script setup lang="ts">
const props = defineProps<{
  mold: MoldStatus | null
  hasOrder: boolean
  busy: boolean
  onMount: (moldId: string) => Promise<boolean>
  onUnmount: (reason?: string) => Promise<boolean>
  onSetCavity: (cavityNo: number, body: { active: boolean, reason?: CavityReason, note?: string }) => Promise<boolean>
}>()

const reasons: { title: string, value: CavityReason }[] = [
  { title: 'Calidad', value: 'QUALITY' },
  { title: 'Mantenimiento', value: 'MAINTENANCE' },
  { title: 'Otro', value: 'OTHER' },
]
const reasonTitle = (reason: CavityReason | null) => reasons.find(item => item.value === reason)?.title ?? ''

// Montar
const mountOpen = ref(false)
const moldId = ref('')
async function submitMount() {
  if (!moldId.value.trim()) return
  if (await props.onMount(moldId.value.trim())) {
    mountOpen.value = false
    moldId.value = ''
  }
}

// Desmontar
const unmountOpen = ref(false)
const unmountReason = ref('')
const unmountNeedsReason = computed(() => props.hasOrder)
async function submitUnmount() {
  if (unmountNeedsReason.value && !unmountReason.value.trim()) return
  if (await props.onUnmount(unmountReason.value.trim() || undefined)) {
    unmountOpen.value = false
    unmountReason.value = ''
  }
}

// Cavidad: al dar clic se abre el diálogo para desactivar (con motivo) o reactivar
const cavity = ref<MoldCavity | null>(null)
const cavityReason = ref<CavityReason | null>(null)
const cavityNote = ref('')
function openCavity(item: MoldCavity) {
  cavity.value = item
  cavityReason.value = null
  cavityNote.value = ''
}
async function submitCavity() {
  const item = cavity.value
  if (!item) return
  const activate = !item.active
  if (!activate && !cavityReason.value) return
  const ok = await props.onSetCavity(item.cavityNo, {
    active: activate,
    reason: activate ? undefined : cavityReason.value!,
    note: cavityNote.value.trim() || undefined,
  })
  if (ok) cavity.value = null
}
</script>

<template>
  <v-card variant="flat" class="border h-100">
    <v-card-item prepend-icon="mdi-cube-scan" title="Molde">
      <template #append>
        <v-btn v-if="!mold" color="primary" size="large" prepend-icon="mdi-download" :disabled="busy" @click="mountOpen = true">
          Montar molde
        </v-btn>
        <v-btn v-else variant="tonal" size="large" prepend-icon="mdi-upload" :disabled="busy" @click="unmountOpen = true">
          Desmontar
        </v-btn>
      </template>
    </v-card-item>

    <v-card-text v-if="mold">
      <div class="d-flex flex-wrap align-end ga-6 mb-4">
        <div>
          <div class="text-medium-emphasis text-body-small">
            Molde
          </div>
          <div class="mold-id">
            {{ mold.moldId }}
          </div>
        </div>
        <div>
          <div class="text-medium-emphasis text-body-small">
            Cavidades activas
          </div>
          <div class="text-title-large font-weight-bold" :class="mold.activeCavities < mold.cavityCount ? 'text-warning' : ''">
            {{ mold.activeCavities }} de {{ mold.cavityCount }}
          </div>
        </div>
        <div>
          <div class="text-medium-emphasis text-body-small">
            Ciclos en esta estación
          </div>
          <div class="text-title-large font-weight-bold">
            {{ mold.cyclesSinceMount }}
          </div>
        </div>
        <div>
          <div class="text-medium-emphasis text-body-small">
            Montado
          </div>
          <div class="text-title-medium">
            {{ formatDateTime(new Date(mold.moldMountedAt)) }}
          </div>
        </div>
      </div>

      <div class="text-medium-emphasis text-body-small mb-2">
        Toque una cavidad para desactivarla o reactivarla
      </div>
      <div class="cavities">
        <v-btn
          v-for="item in mold.cavities"
          :key="item.cavityNo"
          :color="item.active ? 'success' : 'error'"
          :variant="item.active ? 'tonal' : 'flat'"
          :disabled="busy"
          height="64"
          class="cavity"
          :title="item.active ? 'Activa' : `Desactivada: ${reasonTitle(item.reason)}`"
          @click="openCavity(item)"
        >
          <div class="d-flex flex-column align-center">
            <span class="cavity__no">{{ item.cavityNo }}</span>
            <span v-if="!item.active" class="cavity__reason">{{ reasonTitle(item.reason) }}</span>
          </div>
        </v-btn>
      </div>
    </v-card-text>
    <v-card-text v-else>
      <v-alert type="info" variant="tonal" text="Sin molde montado. Los ciclos del PLC se rechazan hasta montar un molde." />
    </v-card-text>

    <v-dialog v-model="mountOpen" max-width="420">
      <v-card title="Montar molde">
        <v-form @submit.prevent="submitMount">
          <v-card-text>
            <v-text-field v-model="moldId" label="Molde (número o serie del dado)" autofocus />
          </v-card-text>
          <v-card-actions>
            <v-btn variant="text" @click="mountOpen = false">
              Cancelar
            </v-btn>
            <v-btn type="submit" color="primary" variant="flat" :loading="busy" :disabled="!moldId.trim()">
              Montar
            </v-btn>
          </v-card-actions>
        </v-form>
      </v-card>
    </v-dialog>

    <v-dialog v-model="unmountOpen" max-width="460">
      <v-card :title="`Desmontar el molde ${mold?.moldId ?? ''}`">
        <v-card-text>
          <v-alert
            v-if="unmountNeedsReason"
            type="warning"
            variant="tonal"
            density="compact"
            class="mb-3"
            text="Hay una orden activa: indique el motivo del desmontaje."
          />
          <v-text-field v-model="unmountReason" :label="unmountNeedsReason ? 'Motivo (obligatorio)' : 'Motivo (opcional)'" autofocus />
        </v-card-text>
        <v-card-actions>
          <v-btn variant="text" @click="unmountOpen = false">
            Cancelar
          </v-btn>
          <v-btn
            color="primary"
            variant="flat"
            :loading="busy"
            :disabled="unmountNeedsReason && !unmountReason.trim()"
            @click="submitUnmount"
          >
            Desmontar
          </v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <v-dialog :model-value="Boolean(cavity)" max-width="420" @update:model-value="cavity = null">
      <v-card v-if="cavity" :title="cavity.active ? `Desactivar la cavidad ${cavity.cavityNo}` : `Reactivar la cavidad ${cavity.cavityNo}`">
        <v-card-text class="d-flex flex-column ga-3">
          <template v-if="cavity.active">
            <v-select v-model="cavityReason" :items="reasons" label="Motivo (obligatorio)" />
            <v-text-field v-model="cavityNote" label="Nota (opcional)" />
            <span class="text-medium-emphasis text-body-small">Los ciclos siguientes contarán una pieza menos por ciclo.</span>
          </template>
          <template v-else>
            <span>Desactivada por: <strong>{{ reasonTitle(cavity.reason) }}</strong></span>
            <v-text-field v-model="cavityNote" label="Nota (opcional)" />
          </template>
        </v-card-text>
        <v-card-actions>
          <v-btn variant="text" @click="cavity = null">
            Cancelar
          </v-btn>
          <v-btn
            :color="cavity.active ? 'error' : 'success'"
            variant="flat"
            :loading="busy"
            :disabled="cavity.active && !cavityReason"
            @click="submitCavity"
          >
            {{ cavity.active ? 'Desactivar' : 'Reactivar' }}
          </v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>
  </v-card>
</template>

<style scoped>
.mold-id {
  font-size: 1.75rem;
  font-weight: 700;
  line-height: 1.2;
}

.cavities {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(72px, 1fr));
  gap: 8px;
}

.cavity__no {
  font-size: 1.375rem;
  font-weight: 700;
}

.cavity__reason {
  font-size: 0.6875rem;
  text-transform: none;
}
</style>
