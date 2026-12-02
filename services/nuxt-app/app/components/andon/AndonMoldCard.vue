<!-- Andon: molde montado y sus cavidades (activar/desactivar con motivo), montar y desmontar.
     Desmontar con una orden activa exige motivo (circunstancia especial; la base lo valida: EPS_REASON_REQUIRED).
     Los errores se muestran dentro del diálogo de la acción. -->
<script setup lang="ts">
type ActionResult = Promise<EpsError | null>

const props = defineProps<{
  mold: MoldStatus | null
  hasOrder: boolean
  busy: boolean
  onMount: (moldId: string) => ActionResult
  onUnmount: (reason?: string) => ActionResult
  onSetCavity: (cavityNo: number, body: { active: boolean, reason?: CavityReason, note?: string }) => ActionResult
}>()

const reasons: { title: string, value: CavityReason, icon: string }[] = [
  { title: 'Calidad', value: 'QUALITY', icon: 'mdi-check-decagram-outline' },
  { title: 'Mantenimiento', value: 'MAINTENANCE', icon: 'mdi-wrench-outline' },
  { title: 'Otro', value: 'OTHER', icon: 'mdi-dots-horizontal-circle-outline' },
]
const reasonTitle = (reason: CavityReason | null) => reasons.find(item => item.value === reason)?.title ?? ''

// Montar
const mountOpen = ref(false)
const moldId = ref('')
const mountError = ref<EpsError | null>(null)
function openMount() {
  moldId.value = ''
  mountError.value = null
  mountOpen.value = true
}
async function submitMount() {
  mountError.value = await props.onMount(moldId.value.trim())
  if (!mountError.value) mountOpen.value = false
}

// Desmontar
const unmountOpen = ref(false)
const unmountReason = ref('')
const unmountError = ref<EpsError | null>(null)
function openUnmount() {
  unmountReason.value = ''
  unmountError.value = null
  unmountOpen.value = true
}
async function submitUnmount() {
  unmountError.value = await props.onUnmount(unmountReason.value.trim() || undefined)
  if (!unmountError.value) unmountOpen.value = false
}

// Cavidad: al dar clic se abre el diálogo para desactivar (con motivo) o reactivar
const cavityOpen = ref(false)
const cavity = ref<MoldCavity | null>(null)
const cavityReason = ref<CavityReason | null>(null)
const cavityNote = ref('')
const cavityError = ref<EpsError | null>(null)
function openCavity(item: MoldCavity) {
  cavity.value = item
  cavityReason.value = null
  cavityNote.value = ''
  cavityError.value = null
  cavityOpen.value = true
}
async function submitCavity() {
  const item = cavity.value
  if (!item) return
  const activate = !item.active
  cavityError.value = await props.onSetCavity(item.cavityNo, {
    active: activate,
    reason: activate ? undefined : cavityReason.value ?? undefined,
    note: cavityNote.value.trim() || undefined,
  })
  if (!cavityError.value) cavityOpen.value = false
}
</script>

<template>
  <v-card variant="flat" class="border h-100">
    <v-card-item prepend-icon="mdi-cube-scan" title="Molde">
      <template #append>
        <v-btn v-if="!mold" color="primary" prepend-icon="mdi-download" :disabled="busy" @click="openMount">
          Montar molde
        </v-btn>
        <v-btn v-else variant="tonal" prepend-icon="mdi-upload" :disabled="busy" @click="openUnmount">
          Desmontar
        </v-btn>
      </template>
    </v-card-item>

    <v-card-text v-if="mold">
      <dl class="facts mb-5">
        <div>
          <dt>Molde</dt>
          <dd class="facts__main">
            {{ mold.moldId }}
          </dd>
        </div>
        <div>
          <dt>Cavidades activas</dt>
          <dd :class="{ 'text-warning': mold.activeCavities < mold.cavityCount }">
            {{ mold.activeCavities }} de {{ mold.cavityCount }}
          </dd>
        </div>
        <div>
          <dt>Ciclos en esta estación</dt>
          <dd>{{ mold.cyclesSinceMount }}</dd>
        </div>
        <div>
          <dt>Montado</dt>
          <dd class="facts__secondary">
            {{ formatDateTime(new Date(mold.moldMountedAt)) }}
          </dd>
        </div>
      </dl>

      <div class="text-body-small text-medium-emphasis mb-2">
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
      <v-alert type="info" variant="tonal" density="compact" text="Sin molde montado. Los ciclos del PLC se rechazan hasta montar un molde." />
    </v-card-text>

    <AppFormDialog
      v-model="mountOpen"
      title="Montar molde"
      subtitle="El molde debe existir en el catálogo de la planta"
      icon="mdi-download"
      confirm-text="Montar"
      :confirm-disabled="!moldId.trim()"
      :loading="busy"
      :error="mountError"
      @confirm="submitMount"
    >
      <v-text-field
        v-model="moldId"
        label="Molde"
        placeholder="Número o serie del dado"
        prepend-inner-icon="mdi-cube-outline"
        variant="outlined"
        hint="Escríbalo o escanee la etiqueta del dado"
        persistent-hint
        autofocus
        @update:model-value="mountError = null"
      />
    </AppFormDialog>

    <AppFormDialog
      v-model="unmountOpen"
      :title="`Desmontar ${mold?.moldId ?? 'molde'}`"
      :subtitle="hasOrder ? 'Hay una orden activa: el motivo es obligatorio' : 'Los ciclos del PLC se rechazarán hasta montar otro molde'"
      icon="mdi-upload"
      :color="hasOrder ? 'warning' : 'primary'"
      confirm-text="Desmontar"
      :confirm-disabled="hasOrder && !unmountReason.trim()"
      :loading="busy"
      :error="unmountError"
      @confirm="submitUnmount"
    >
      <v-text-field
        v-model="unmountReason"
        :label="hasOrder ? 'Motivo' : 'Motivo (opcional)'"
        placeholder="p. ej. falla del dado, cambio de modelo"
        prepend-inner-icon="mdi-text-short"
        variant="outlined"
        autofocus
      />
    </AppFormDialog>

    <AppFormDialog
      v-model="cavityOpen"
      :title="cavity?.active ? `Desactivar cavidad ${cavity?.cavityNo}` : `Reactivar cavidad ${cavity?.cavityNo}`"
      :subtitle="cavity?.active ? 'Los ciclos siguientes contarán una pieza menos por ciclo' : `Desactivada por ${reasonTitle(cavity?.reason ?? null).toLowerCase()}`"
      :icon="cavity?.active ? 'mdi-close-octagon-outline' : 'mdi-check-circle-outline'"
      :color="cavity?.active ? 'error' : 'success'"
      :confirm-text="cavity?.active ? 'Desactivar' : 'Reactivar'"
      :confirm-disabled="Boolean(cavity?.active) && !cavityReason"
      :loading="busy"
      :error="cavityError"
      @confirm="submitCavity"
    >
      <template v-if="cavity?.active">
        <div class="text-body-medium mb-2">
          Motivo
        </div>
        <v-btn-toggle v-model="cavityReason" divided variant="outlined" color="error" class="reasons mb-4">
          <v-btn v-for="reason in reasons" :key="reason.value" :value="reason.value" :prepend-icon="reason.icon">
            {{ reason.title }}
          </v-btn>
        </v-btn-toggle>
      </template>
      <v-text-field v-model="cavityNote" label="Nota (opcional)" prepend-inner-icon="mdi-note-text-outline" variant="outlined" hide-details />
    </AppFormDialog>
  </v-card>
</template>

<style scoped>
.facts {
  display: flex;
  flex-wrap: wrap;
  gap: 12px 40px;
}

.facts dt {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.facts dd {
  margin: 0;
  font-size: 1.25rem;
  font-weight: 700;
  line-height: 1.3;
}

.facts__main {
  font-size: 1.5rem !important;
}

.facts__secondary {
  font-size: 1rem !important;
  font-weight: 500 !important;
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

.reasons {
  width: 100%;
}

.reasons .v-btn {
  flex: 1 1 0;
}
</style>
