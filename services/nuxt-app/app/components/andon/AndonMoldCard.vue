<!-- Andon: molde montado y sus cavidades (activar/desactivar con motivo), montar y desmontar.
     Al montar se consulta a Supervisión el aviso del molde (docs/05): dónde estaba, alerta de mantenimiento y cavidades
     desactivadas en otra prensa; el operador elige cuáles desactivar también aquí.
     Desmontar con una orden activa exige motivo (circunstancia especial; la base lo valida: EPS_REASON_REQUIRED).
     Los errores se muestran dentro del diálogo de la acción. -->
<script setup lang="ts">
import { useDebounceFn } from '@vueuse/core'

type ActionResult = Promise<EpsError | null>

const props = defineProps<{
  mold: MoldStatus | null
  hasOrder: boolean
  busy: boolean
  onMount: (moldId: string) => ActionResult
  onUnmount: (reason?: string) => ActionResult
  onSetCavity: (cavityNo: number, body: { active: boolean, reason?: CavityReason, note?: string }) => ActionResult
  /** Aviso del molde desde Supervisión; null si no responde (se monta sin aviso) */
  onNotice?: (moldId: string) => Promise<MoldMountNotice | null>
  /** Catálogo de moldes para elegir al montar */
  onCatalog?: () => Promise<MoldCatalogItem[]>
}>()

const { t } = useI18n()
const reasons = computed<{ title: string, value: CavityReason, icon: string }[]>(() => [
  { title: t('andon.reasons.QUALITY'), value: 'QUALITY', icon: 'mdi-check-decagram-outline' },
  { title: t('andon.reasons.MAINTENANCE'), value: 'MAINTENANCE', icon: 'mdi-wrench-outline' },
  { title: t('andon.reasons.OTHER'), value: 'OTHER', icon: 'mdi-dots-horizontal-circle-outline' },
])
const reasonTitle = (reason: CavityReason | null) => reasons.value.find(item => item.value === reason)?.title ?? ''
const counterStyle: Record<MoldStatus['counterStatus'], { color: string, icon: string }> = {
  OK: { color: 'success', icon: 'mdi-check-circle-outline' },
  CYCLE_MISMATCH: { color: 'error', icon: 'mdi-alert-outline' },
  NO_COUNTER: { color: 'grey', icon: 'mdi-counter' },
}

// Montar
const mountOpen = ref(false)
const moldId = ref<string | null>('')
const mountError = ref<EpsError | null>(null)
const notice = ref<MoldMountNotice | null>(null)
const noticeLoading = ref(false)
/** Cavidades del aviso que el operador decide desactivar también aquí */
const applyCavities = ref<number[]>([])
const catalog = ref<MoldCatalogItem[]>([])
const catalogItems = computed(() => catalog.value.map(m => ({
  title: m.moldId,
  value: m.moldId,
  subtitle: [m.description, t('andon.cavitiesN', { n: m.cavityCount })].filter(Boolean).join(' · '),
})))
function openMount() {
  if (props.onCatalog) props.onCatalog().then((list) => { catalog.value = list })
  moldId.value = ''
  mountError.value = null
  notice.value = null
  applyCavities.value = []
  mountOpen.value = true
}
const fetchNotice = useDebounceFn(async (id: string) => {
  if (!props.onNotice || !id) return
  noticeLoading.value = true
  const result = await props.onNotice(id).catch(() => null)
  // Solo si sigue siendo el molde capturado
  if ((moldId.value ?? '').trim() === id) {
    notice.value = result
    applyCavities.value = []
  }
  noticeLoading.value = false
}, 500)
watch(moldId, (id) => {
  notice.value = null
  fetchNotice((id ?? '').trim())
})
const noticeWhere = computed(() => {
  const n = notice.value
  if (!n) return null
  if (n.status === 'MOUNTED') return t('andon.noticeMountedAt', { station: n.stationId ?? '—' })
  if (n.status === 'IN_STORAGE') return formatSlot(n.rackId, n.level, n.position)
  return t(`molds.status.${n.status}`)
})
async function submitMount() {
  mountError.value = await props.onMount((moldId.value ?? '').trim())
  if (mountError.value) return
  // Cavidades del aviso que el operador eligió desactivar (mismo motivo y nota)
  for (const cavityNo of applyCavities.value) {
    const source = notice.value?.disabledCavities.find(c => c.cavityNo === cavityNo)
    await props.onSetCavity(cavityNo, { active: false, reason: source?.reason ?? 'OTHER', note: source?.note ?? t('andon.noticeNote', { station: source?.stationId ?? '' }) })
  }
  mountOpen.value = false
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
    <v-card-item prepend-icon="mdi-cube-scan" :title="t('andon.moldTitle')">
      <template #append>
        <v-btn v-if="!mold" color="primary" prepend-icon="mdi-download" :disabled="busy" @click="openMount">
          {{ t('andon.mount') }}
        </v-btn>
        <v-btn v-else variant="tonal" prepend-icon="mdi-upload" :disabled="busy" @click="openUnmount">
          {{ t('andon.unmount') }}
        </v-btn>
      </template>
    </v-card-item>

    <v-card-text v-if="mold">
      <dl class="facts mb-5">
        <div>
          <dt>{{ t('andon.mold') }}</dt>
          <dd class="facts__main">
            {{ mold.moldId }}
          </dd>
        </div>
        <div>
          <dt>{{ t('andon.activeCavities') }}</dt>
          <dd :class="{ 'text-warning': mold.activeCavities < mold.cavityCount }">
            {{ t('common.of', { a: mold.activeCavities, b: mold.cavityCount }) }}
          </dd>
        </div>
        <div>
          <dt>
            {{ t('andon.cyclesHere') }}
            <v-icon v-tooltip:top="t('andon.cyclesHereTip')" icon="mdi-information-outline" size="14" :aria-label="t('andon.cyclesHereTip')" />
          </dt>
          <dd>{{ mold.cyclesSinceMount }}</dd>
        </div>
        <div>
          <dt>
            {{ t('andon.moldCounter') }}
            <v-icon v-tooltip:top="t('andon.moldCounterTip')" icon="mdi-information-outline" size="14" :aria-label="t('andon.moldCounterTip')" />
          </dt>
          <dd class="facts__secondary d-flex align-center ga-2">
            <template v-if="mold.counterStatus !== 'NO_COUNTER'">
              <span class="facts__num">{{ mold.counterStart?.toLocaleString() }} → {{ mold.counterNow?.toLocaleString() }}</span>
            </template>
            <v-chip
              v-tooltip:top="t(`andon.counter.${mold.counterStatus}Tip`, { diff: (mold.counterNow ?? 0) - (mold.counterStart ?? 0), cycles: mold.cyclesSinceMount })"
              size="x-small"
              variant="tonal"
              :color="counterStyle[mold.counterStatus].color"
              :prepend-icon="counterStyle[mold.counterStatus].icon"
              label
            >
              {{ t(`andon.counter.${mold.counterStatus}`) }}
            </v-chip>
          </dd>
        </div>
        <div>
          <dt>{{ t('andon.mounted') }}</dt>
          <dd class="facts__secondary">
            {{ formatDateTime(new Date(mold.moldMountedAt)) }}
          </dd>
        </div>
      </dl>

      <div class="text-body-small text-medium-emphasis mb-2">
        {{ t('andon.tapHint') }}
      </div>
      <div class="cavities">
        <v-btn
          v-for="item in mold.cavities"
          :key="item.cavityNo"
          v-tooltip:top="item.active ? t('andon.cavityActiveTip', { n: item.cavityNo }) : t('andon.cavityInactiveTip', { n: item.cavityNo, reason: reasonTitle(item.reason) })"
          :color="item.active ? 'success' : 'error'"
          :variant="item.active ? 'tonal' : 'flat'"
          :disabled="busy"
          height="48"
          class="cavity"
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
      <v-alert type="info" variant="tonal" density="compact" :text="t('andon.noMold')" />
    </v-card-text>

    <AppFormDialog
      v-model="mountOpen"
      :title="t('andon.mount')"
      :subtitle="t('andon.mountSubtitle')"
      icon="mdi-download"
      :confirm-text="t('andon.mountButton')"
      :confirm-disabled="!(moldId ?? '').trim()"
      :loading="busy"
      :error="mountError"
      @confirm="submitMount"
    >
      <!-- Del catálogo de moldes; también se puede escribir o escanear el número -->
      <v-combobox
        v-model="moldId"
        :items="catalogItems"
        :return-object="false"
        :label="t('andon.mold')"
        :placeholder="t('andon.moldPlaceholder')"
        prepend-inner-icon="mdi-cube-outline"
        :hint="t('andon.moldHint')"
        persistent-hint
        autofocus
        item-props
        @update:model-value="mountError = null"
      />
      <v-progress-linear v-if="noticeLoading" indeterminate class="mt-3" />
      <v-card v-if="notice" variant="tonal" color="info" class="mt-4 pa-3 notice">
        <div class="d-flex align-center flex-wrap ga-2">
          <v-icon icon="mdi-map-marker-outline" size="18" />
          <span>{{ t('andon.noticeWhere') }}: <strong>{{ noticeWhere }}</strong></span>
          <v-chip v-if="notice.pmAlert !== 'OK'" size="x-small" :color="pmAlertStyle[notice.pmAlert].color" variant="flat" :prepend-icon="pmAlertStyle[notice.pmAlert].icon" label>
            {{ t(`molds.pm.${notice.pmAlert}`) }}
          </v-chip>
        </div>
        <v-alert v-if="notice.status === 'MOUNTED'" type="warning" variant="tonal" density="compact" class="mt-2">
          {{ t('andon.noticeMountedWarning') }}
        </v-alert>
        <template v-if="notice.disabledCavities.length">
          <div class="text-body-medium font-weight-medium mt-3">
            {{ t('andon.noticeCavities') }}
          </div>
          <div class="text-body-small mb-1">
            {{ t('andon.noticeCavitiesHint') }}
          </div>
          <v-checkbox
            v-for="prior in notice.disabledCavities"
            :key="prior.cavityNo"
            v-model="applyCavities"
            :value="prior.cavityNo"
            density="compact"
            hide-details
            :label="t('molds.cavityDisabled', { n: prior.cavityNo, reason: prior.reason ? reasonTitle(prior.reason) : '—', station: prior.stationId }) + (prior.note ? ` — ${prior.note}` : '')"
          />
        </template>
      </v-card>
    </AppFormDialog>

    <AppFormDialog
      v-model="unmountOpen"
      :title="t('andon.unmountTitle', { mold: mold?.moldId ?? '' })"
      :subtitle="hasOrder ? t('andon.unmountSubtitleRequired') : t('andon.unmountSubtitle')"
      icon="mdi-upload"
      :color="hasOrder ? 'warning' : 'primary'"
      :confirm-text="t('andon.unmount')"
      :confirm-disabled="hasOrder && !unmountReason.trim()"
      :loading="busy"
      :error="unmountError"
      @confirm="submitUnmount"
    >
      <v-text-field
        v-model="unmountReason"
        :label="hasOrder ? t('andon.reason') : t('common.optional', { label: t('andon.reason') })"
        :placeholder="t('andon.unmountPlaceholder')"
        prepend-inner-icon="mdi-text-short"
        variant="outlined"
        autofocus
      />
    </AppFormDialog>

    <AppFormDialog
      v-model="cavityOpen"
      :title="cavity?.active ? t('andon.cavityOffTitle', { n: cavity?.cavityNo }) : t('andon.cavityOnTitle', { n: cavity?.cavityNo })"
      :subtitle="cavity?.active ? t('andon.cavityOffSubtitle') : t('andon.cavityOnSubtitle', { reason: reasonTitle(cavity?.reason ?? null).toLowerCase() })"
      :icon="cavity?.active ? 'mdi-close-octagon-outline' : 'mdi-check-circle-outline'"
      :color="cavity?.active ? 'error' : 'success'"
      :confirm-text="cavity?.active ? t('andon.deactivate') : t('andon.reactivate')"
      :confirm-disabled="Boolean(cavity?.active) && !cavityReason"
      :loading="busy"
      :error="cavityError"
      @confirm="submitCavity"
    >
      <template v-if="cavity?.active">
        <div class="text-body-medium mb-2">
          {{ t('andon.reason') }}
        </div>
        <v-btn-toggle v-model="cavityReason" divided variant="outlined" color="error" class="reasons mb-4">
          <v-btn v-for="reason in reasons" :key="reason.value" :value="reason.value" :prepend-icon="reason.icon">
            {{ reason.title }}
          </v-btn>
        </v-btn-toggle>
      </template>
      <v-text-field v-model="cavityNote" :label="t('common.optional', { label: t('andon.note') })" prepend-inner-icon="mdi-note-text-outline" variant="outlined" hide-details />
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
  font-size: 1rem;
  font-weight: 700;
  line-height: 1.3;
}

.facts__main {
  font-size: 1.125rem !important;
}

.facts__num {
  font-variant-numeric: tabular-nums;
}

.facts__secondary {
  font-size: 0.875rem !important;
  font-weight: 500 !important;
}

.cavities {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(56px, 1fr));
  gap: 8px;
}

.cavity__no {
  font-size: 1.0625rem;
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
