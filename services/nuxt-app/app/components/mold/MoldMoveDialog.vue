<!-- Movimiento de inventario de un molde (docs/05):
     - Almacenar: el lugar habitual viene propuesto y resaltado; "Otra posición" deja elegir una libre en el plano o en
       las listas y pide el motivo. Si viene de mantenimiento o reparación, se indica el tipo y si reinicia el contador.
     - Mantenimiento, reparación o baja: nota opcional. -->
<script setup lang="ts">
const open = defineModel<boolean>({ required: true })

const props = defineProps<{
  mold: MoldInventoryItem | null
  movement: MoldMovement
  racks: MoldRack[]
  occupancy: { stored: Map<string, MoldInventoryItem>, reserved: Map<string, MoldInventoryItem> }
  loading: boolean
  error: EpsError | null
}>()

const emit = defineEmits<{ confirm: [change: MoldStatusChange] }>()
const { t } = useI18n()

const useHome = ref(true)
const rackId = ref<string | null>(null)
const level = ref<number | null>(null)
const position = ref<number | null>(null)
const maintenance = ref<MaintenanceType>('PREVENTIVE')
const resetsPm = ref(true)
const note = ref('')

const hasHome = computed(() => Boolean(props.mold?.homeRack))
const homeSlot = computed(() => (props.mold ? formatSlot(props.mold.homeRack, props.mold.homeLevel, props.mold.homePosition) : null))
const fromShop = computed(() => props.mold?.status === 'IN_MAINTENANCE' || props.mold?.status === 'IN_REPAIR')

watch(open, (isOpen) => {
  if (!isOpen || !props.mold) return
  useHome.value = hasHome.value
  rackId.value = null
  level.value = null
  position.value = null
  maintenance.value = props.mold.status === 'IN_REPAIR' ? 'CORRECTIVE' : 'PREVENTIVE'
  resetsPm.value = props.mold.status === 'IN_MAINTENANCE'
  note.value = ''
})

const rack = computed(() => props.racks.find(r => r.rackId === rackId.value) ?? null)
const levelItems = computed(() => (rack.value ? Array.from({ length: rack.value.levels }, (_, i) => i + 1) : []))
const positionItems = computed(() => (rack.value ? Array.from({ length: rack.value.positions }, (_, i) => i + 1) : []))
const picked = computed(() => (rackId.value && level.value && position.value ? slotKey(rackId.value, level.value, position.value) : null))
const pickedTaken = computed(() => {
  if (!picked.value) return null
  const owner = props.occupancy.stored.get(picked.value)
  return owner && owner.moldId !== props.mold?.moldId ? owner.moldId : null
})

function onPick(r: string, l: number, p: number) {
  rackId.value = r
  level.value = l
  position.value = p
}

const isStore = computed(() => props.movement === 'IN_STORAGE')
const otherPlace = computed(() => isStore.value && !useHome.value)
const valid = computed(() => {
  if (!isStore.value) return true
  if (useHome.value) return hasHome.value
  return Boolean(picked.value) && !pickedTaken.value && note.value.trim() !== ''
})

const titles = computed(() => ({
  IN_STORAGE: { title: props.mold?.status === 'IN_STORAGE' ? t('molds.action.relocate') : t('molds.action.store'), icon: 'mdi-warehouse', color: 'success' },
  IN_MAINTENANCE: { title: t('molds.action.maintenance'), icon: 'mdi-wrench-clock', color: 'purple' },
  IN_REPAIR: { title: t('molds.action.repair'), icon: 'mdi-hammer-wrench', color: 'orange' },
  OUT_OF_SERVICE: { title: t('molds.action.outOfService'), icon: 'mdi-cancel', color: 'error' },
}[props.movement]))

function submit() {
  if (!valid.value) return
  emit('confirm', {
    status: props.movement,
    ...(otherPlace.value ? { rackId: rackId.value!, level: level.value!, position: position.value! } : {}),
    ...(isStore.value && fromShop.value ? { maintenance: maintenance.value, resetsPm: resetsPm.value } : {}),
    note: note.value.trim() || undefined,
  })
}
</script>

<template>
  <AppFormDialog
    v-model="open"
    :title="titles.title"
    :subtitle="mold?.moldId"
    :icon="titles.icon"
    :color="titles.color"
    :confirm-text="titles.title"
    :confirm-disabled="!valid"
    :loading="loading"
    :error="error"
    :max-width="otherPlace ? 1000 : 520"
    @confirm="submit"
  >
    <template v-if="isStore">
      <v-radio-group v-model="useHome" hide-details class="mb-2">
        <v-radio :value="true" :disabled="!hasHome">
          <template #label>
            <span>{{ t('molds.homePlace') }}: <strong>{{ homeSlot ?? t('molds.noHome') }}</strong></span>
          </template>
        </v-radio>
        <v-radio :value="false" :label="t('molds.otherPlace')" />
      </v-radio-group>

      <template v-if="otherPlace">
        <v-row density="compact">
          <v-col cols="4">
            <v-select v-model="rackId" :items="racks.map(r => ({ title: r.name, value: r.rackId }))" :label="t('molds.rack')" @update:model-value="level = null; position = null" />
          </v-col>
          <v-col cols="4">
            <v-select v-model="level" :items="levelItems" :label="t('molds.level')" :disabled="!rack" />
          </v-col>
          <v-col cols="4">
            <v-select v-model="position" :items="positionItems" :label="t('molds.position')" :disabled="!rack" />
          </v-col>
        </v-row>
        <v-alert v-if="pickedTaken" type="error" variant="tonal" density="compact" class="mb-3">
          {{ t('molds.slotTaken', { mold: pickedTaken }) }}
        </v-alert>
        <p class="text-body-small text-medium-emphasis mb-2">
          {{ t('molds.pickHint') }}
        </p>
        <div class="move__plan">
          <MoldRackPlan :racks="racks" :occupancy="occupancy" mode="pick" :pick-for="mold?.moldId" :picked="picked" :highlight="mold?.moldId" @pick="onPick" />
        </div>
      </template>

      <template v-if="fromShop">
        <v-btn-toggle v-model="maintenance" mandatory divided variant="outlined" color="primary" class="mt-3 mb-2">
          <v-btn value="PREVENTIVE">
            {{ t('molds.maintenanceType.PREVENTIVE') }}
          </v-btn>
          <v-btn value="CORRECTIVE">
            {{ t('molds.maintenanceType.CORRECTIVE') }}
          </v-btn>
        </v-btn-toggle>
        <v-checkbox v-model="resetsPm" :label="t('molds.resetsPm')" :hint="t('molds.resetsPmHint')" persistent-hint density="compact" />
      </template>
    </template>

    <v-textarea
      v-model="note"
      :label="otherPlace ? t('molds.otherPlaceReason') : t('common.optional', { label: t('molds.note') })"
      rows="2"
      auto-grow
      class="mt-3"
    />
  </AppFormDialog>
</template>

<style scoped>
.move__plan {
  max-height: 46vh;
  overflow: auto;
  padding: 4px;
}
</style>
