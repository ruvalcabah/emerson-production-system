<!-- Poner en hold (detener) una o varias órdenes con su motivo, o liberarlas. "Otro" exige nota. -->
<script setup lang="ts">
const open = defineModel<boolean>({ required: true })
const props = defineProps<{
  workOrders: string[]
  /** hold: detener (o cambiar motivo); clear: liberar */
  mode: 'hold' | 'clear'
  onConfirm: (reason: HoldReason | null, note: string) => Promise<EpsError | null>
}>()
const { t } = useI18n()

const reasons: { value: HoldReason, icon: string }[] = [
  { value: 'MATERIAL', icon: 'mdi-package-variant-remove' },
  { value: 'QUALITY', icon: 'mdi-shield-alert-outline' },
  { value: 'ENGINEERING', icon: 'mdi-compass-outline' },
  { value: 'EQUIPMENT', icon: 'mdi-wrench-outline' },
  { value: 'CUSTOMER', icon: 'mdi-account-outline' },
  { value: 'OTHER', icon: 'mdi-dots-horizontal' },
]
const reason = ref<HoldReason>('MATERIAL')
const note = ref('')
const error = ref<EpsError | null>(null)
const busy = ref(false)
watch(open, (value) => {
  if (!value) return
  reason.value = 'MATERIAL'
  note.value = ''
  error.value = null
})

const subtitle = computed(() => (props.workOrders.length === 1 ? props.workOrders[0] : t('scheduling.nOrders', { n: props.workOrders.length })))
const disabled = computed(() => props.mode === 'hold' && reason.value === 'OTHER' && !note.value.trim())

async function confirm() {
  busy.value = true
  error.value = await props.onConfirm(props.mode === 'hold' ? reason.value : null, note.value.trim())
  busy.value = false
  if (!error.value) open.value = false
}
</script>

<template>
  <AppFormDialog
    v-model="open"
    :title="mode === 'hold' ? t('scheduling.holdTitle') : t('scheduling.clearHoldTitle')"
    :subtitle="subtitle"
    :icon="mode === 'hold' ? 'mdi-pause-octagon-outline' : 'mdi-play-circle-outline'"
    :color="mode === 'hold' ? 'error' : 'success'"
    :confirm-text="mode === 'hold' ? t('scheduling.hold') : t('scheduling.clearHold')"
    :confirm-disabled="disabled"
    :loading="busy"
    :error="error"
    @confirm="confirm"
  >
    <template v-if="mode === 'hold'">
      <p class="text-body-medium mb-3">
        {{ t('scheduling.holdText') }}
      </p>
      <v-chip-group v-model="reason" mandatory column selected-class="text-error" class="mb-2">
        <v-chip v-for="r in reasons" :key="r.value" :value="r.value" :prepend-icon="r.icon" variant="outlined" filter>
          {{ t(`scheduling.holdReason.${r.value}`) }}
        </v-chip>
      </v-chip-group>
    </template>
    <p v-else class="text-body-medium mb-3">
      {{ t('scheduling.clearHoldText') }}
    </p>
    <v-textarea
      v-model="note"
      :label="mode === 'hold' && reason === 'OTHER' ? t('scheduling.note') : t('common.optional', { label: t('scheduling.note') })"
      rows="2"
      auto-grow
    />
  </AppFormDialog>
</template>
