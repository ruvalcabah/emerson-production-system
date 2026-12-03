<!-- Cierre de la orden activa con reporte de piezas. Se usa para:
     - cerrar (terminó su parte en esta estación) o cierre parcial (inconclusa, con motivo);
     - abrir otra orden con una activa: primero se capturan las piezas de la anterior (nextOrder).
     Muestra lo contado por Andon como referencia y avisa si lo capturado no coincide (no bloquea). -->
<script setup lang="ts">
const open = defineModel<boolean>({ required: true })

const props = defineProps<{
  /** Orden activa */
  workOrder: string
  qtyPlanned: number | null
  /** Piezas buenas y scrap según Andon (referencia) */
  counted: number | null
  scrapCounted: number | null
  /** Tipo de cierre inicial */
  initialStatus: CloseStatus
  /** Al abrir otra orden: cuál (se muestra en el encabezado) */
  nextOrder?: string | null
  loading: boolean
  error: EpsError | null
}>()

const emit = defineEmits<{ confirm: [report: CloseReport] }>()
const { t } = useI18n()

const status = ref<CloseStatus>('CLOSED')
const qtyGood = ref<number | null>(null)
const qtyScrap = ref<number>(0)
const note = ref('')

watch(open, (isOpen) => {
  if (!isOpen) return
  status.value = props.initialStatus
  qtyGood.value = props.counted
  qtyScrap.value = props.scrapCounted ?? 0
  note.value = ''
})

const partial = computed(() => status.value === 'CLOSED_PARTIAL')
const differs = computed(() => props.counted !== null && qtyGood.value !== null && qtyGood.value !== props.counted)
const valid = computed(() => qtyGood.value !== null && qtyGood.value >= 0 && qtyScrap.value >= 0 && (!partial.value || note.value.trim() !== ''))

const title = computed(() => (props.nextOrder
  ? t('dispatch.switchTitle')
  : partial.value ? t('dispatch.closePartialTitle') : t('dispatch.closeTitle')))
const subtitle = computed(() => (props.nextOrder
  ? t('dispatch.switchSubtitle', { from: props.workOrder, to: props.nextOrder })
  : props.workOrder))

function submit() {
  if (!valid.value) return
  emit('confirm', { status: status.value, qtyGood: Number(qtyGood.value), qtyScrap: Number(qtyScrap.value), note: note.value.trim() || undefined })
}
</script>

<template>
  <AppFormDialog
    v-model="open"
    :title="title"
    :subtitle="subtitle"
    :icon="partial ? 'mdi-circle-half-full' : 'mdi-check-circle-outline'"
    :color="partial ? 'warning' : 'primary'"
    :confirm-text="nextOrder ? t('dispatch.closeAndOpen') : t('dispatch.close')"
    :confirm-disabled="!valid"
    :loading="loading"
    :error="error"
    max-width="520"
    @confirm="submit"
  >
    <v-btn-toggle v-model="status" mandatory divided variant="outlined" color="primary" class="mb-4 w-100">
      <v-btn value="CLOSED" prepend-icon="mdi-check-circle-outline" class="flex-grow-1">
        {{ t('dispatch.statusClosed') }}
      </v-btn>
      <v-btn value="CLOSED_PARTIAL" prepend-icon="mdi-circle-half-full" class="flex-grow-1">
        {{ t('dispatch.statusPartial') }}
      </v-btn>
    </v-btn-toggle>
    <p class="text-body-small text-medium-emphasis mb-4">
      {{ partial ? t('dispatch.partialHint') : t('dispatch.closedHint') }}
    </p>

    <v-row density="compact">
      <v-col cols="6">
        <v-number-input
          v-model="qtyGood"
          :label="t('dispatch.qtyGood')"
          :min="0"
          control-variant="split"
          :hint="counted !== null ? t('dispatch.countedRef', { n: counted }) : t('dispatch.noCounter')"
          persistent-hint
          autofocus
        />
      </v-col>
      <v-col cols="6">
        <v-number-input
          v-model="qtyScrap"
          :label="t('dispatch.qtyScrap')"
          :min="0"
          control-variant="split"
          :hint="qtyPlanned ? t('dispatch.plannedRef', { n: qtyPlanned }) : undefined"
          persistent-hint
        />
      </v-col>
    </v-row>

    <v-alert v-if="differs" type="warning" variant="tonal" density="compact" class="mt-4" icon="mdi-alert-outline">
      {{ t('dispatch.differsHint', { counted: counted }) }}
    </v-alert>

    <v-textarea
      v-model="note"
      :label="partial ? t('dispatch.partialReason') : t('common.optional', { label: t('dispatch.closeNote') })"
      rows="2"
      auto-grow
      class="mt-4"
    />
  </AppFormDialog>
</template>
